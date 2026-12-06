//
//  GamesViewModel.swift
//  Loveyaniask
//
//  Oyunlar sekmesinin beyni: maç listesi, davet/kabul/ret, rövanş, skor
//  tablosu ve canlı oda (GameSession). Bir maç "active" olunca iki telefonda
//  da oda kendiliğinden açılır.
//

import Foundation
import Observation

@Observable
final class GamesViewModel {
    let currentUser: UserProfile

    private(set) var matches: [GameMatch] = []
    private(set) var session: GameSession?
    private(set) var isBusy = false
    var errorMessage: String?
    var period: GameStatsPeriod = .all

    /// Sunucu saati − cihaz saati (davet geri sayımı için).
    private var clockOffset: TimeInterval = 0
    /// Kullanıcının sonuç ekranını kapattığı maçlar (oda tekrar açılmasın).
    private var closedSessionIds: Set<UUID> = []

    private let repository: GameRepository
    private let pushSender: PushNotificationSender

    init(currentUser: UserProfile, repository: GameRepository, pushSender: PushNotificationSender) {
        self.currentUser = currentUser
        self.repository = repository
        self.pushSender = pushSender
        repository.observe { [weak self] matches in
            self?.apply(matches)
        }
        Task { await syncClock() }
    }

    // MARK: - Durum

    var serverNow: Date { Date().addingTimeInterval(clockOffset) }

    var stats: GameStats { GameStats(allMatches: matches, period: period) }

    /// Bana gelen, hâlâ geçerli davet (rövanş teklifleri hariç: onlar sonuç ekranında).
    var incomingInvite: GameMatch? {
        matches.first {
            $0.invitee == currentUser && $0.isPendingInvite(serverNow: serverNow) && !isRematchInSession($0)
        }
    }

    /// Benim attığım, cevap bekleyen davet.
    var outgoingInvite: GameMatch? {
        matches.first { $0.inviter == currentUser && $0.isPendingInvite(serverNow: serverNow) }
    }

    /// Oturumdaki biten maça karşı taraftan gelen rövanş teklifi.
    var rematchOffer: GameMatch? {
        guard let session, session.phase == .finished else { return nil }
        return matches.first {
            $0.rematchOf == session.match.id && $0.invitee == currentUser && $0.isPendingInvite(serverNow: serverNow)
        }
    }

    /// Benim gönderdiğim, bekleyen rövanş isteği.
    var myRematchRequest: GameMatch? {
        guard let session, session.phase == .finished else { return nil }
        return matches.first {
            $0.rematchOf == session.match.id && $0.inviter == currentUser && $0.isPendingInvite(serverNow: serverNow)
        }
    }

    /// Son biten maçlar (en yeni önce).
    var recentMatches: [GameMatch] {
        Array(matches.filter { $0.status == .finished }.prefix(20))
    }

    /// Davet kalan süre (sn).
    func remaining(_ invite: GameMatch) -> TimeInterval {
        max(0, invite.expiresAt.timeIntervalSince(serverNow))
    }

    private func isRematchInSession(_ match: GameMatch) -> Bool {
        guard let session, let parent = match.rematchOf else { return false }
        return parent == session.match.id
    }

    // MARK: - Eylemler

    /// Davet at. Başarılıysa true.
    @discardableResult
    func invite(game: GameInfo, prize: String?, options: [String: Double] = [:]) async -> Bool {
        await perform {
            let match = try await repository.invite(gameKey: game.id, prize: prize, rematchOf: nil, options: options)
            pushSender.send(
                to: currentUser.partner,
                title: "🎮 \(currentUser.firstName) seni oyuna çağırıyor",
                body: "\(game.name) · 5 dakika içinde kabul et" + (match.prize.map { "\n🎁 \($0)" } ?? ""),
                dedupeKey: "game.invite.\(match.id.uuidString)"
            )
        }
    }

    func accept(_ invite: GameMatch) async {
        await perform {
            let match = try await repository.accept(invite.id)
            pushSender.send(
                to: match.inviter,
                title: "✅ \(currentUser.firstName) kabul etti",
                body: "\(Self.gameName(match.gameKey)) başlıyor, hemen gel!",
                dedupeKey: "game.accept.\(match.id.uuidString)"
            )
        }
    }

    /// Reddet (gelen) ya da geri çek (giden).
    func dismiss(_ invite: GameMatch) async {
        await perform {
            _ = try await repository.dismiss(invite.id)
        }
    }

    /// Biten maçın rövanşını iste (aynı oyun, aynı ödül).
    func requestRematch() async {
        guard let finished = session?.match, finished.status == .finished else { return }
        await perform {
            let match = try await repository.invite(gameKey: finished.gameKey, prize: finished.prize, rematchOf: finished.id, options: finished.options)
            pushSender.send(
                to: currentUser.partner,
                title: "🔁 \(currentUser.firstName) rövanş istiyor",
                body: Self.gameName(finished.gameKey),
                dedupeKey: "game.invite.\(match.id.uuidString)"
            )
        }
    }

    /// Odadan çık. Oyun sürüyorsa önce pes edilir (arayüz onay ister).
    func leaveSession() async {
        guard let session else { return }
        if session.phase == .countdown || session.phase == .playing {
            await session.resign()
        }
        // Bekleyen rövanş isteğimi de geri çek.
        if let request = myRematchRequest {
            _ = try? await repository.dismiss(request.id)
        }
        closedSessionIds.insert(session.match.id)
        session.close()
        self.session = nil
        repository.refresh()
    }

    // MARK: - İç işler

    private func apply(_ matches: [GameMatch]) {
        self.matches = matches

        // Süren oturumu güncelle.
        if let session, let updated = matches.first(where: { $0.id == session.match.id }) {
            session.update(match: updated)
        }

        // Benim oynadığım aktif bir maç varsa odayı aç (rövanş kabul edilince
        // eski sonuç ekranı yerini yenisine bırakır).
        if let active = matches.first(where: { $0.status == .active && $0.involves(currentUser) }),
           session?.match.id != active.id,
           !closedSessionIds.contains(active.id) {
            openSession(for: active)
        }
    }

    private func openSession(for match: GameMatch) {
        session?.close()
        let newSession = GameSession(match: match, me: currentUser, repository: repository, clockOffset: clockOffset)
        session = newSession
        newSession.start()
    }

    private func syncClock() async {
        let sent = Date()
        guard let server = try? await repository.serverTime() else { return }
        let roundTrip = Date().timeIntervalSince(sent)
        clockOffset = server.timeIntervalSince(sent.addingTimeInterval(roundTrip / 2))
    }

    @discardableResult
    private func perform(_ operation: () async throws -> Void) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            try await operation()
            return true
        } catch let error as GameError {
            errorMessage = error.userMessage
            repository.refresh()
            return false
        } catch {
            errorMessage = GameError.network.userMessage
            return false
        }
    }

    static func gameName(_ key: String) -> String {
        GameInfo.all.first { $0.id == key }?.name ?? "Oyun"
    }
}
