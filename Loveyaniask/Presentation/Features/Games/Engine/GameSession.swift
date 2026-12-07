//
//  GameSession.swift
//  Loveyaniask
//
//  Bir maçın canlı odası. Bütün oyunlar için ortak:
//  - Saat: sunucu saatine göre ortak başlangıç (geri sayım iki telefonda aynı).
//  - Hamleler: sıra numaralı; kaybolan/karışan mesaj tamamlanır, tekrar eden atlanır.
//    Uygulama arkaya gidip dönünce eksikler rakipten yeniden istenir.
//  - Kopma: rakipten 20 sn hiç ses gelmezse sunucudan galibiyet istenir
//    (sunucu kendi sinyal kaydıyla doğrular; rakip aslında oradaysa reddeder).
//  - Bitiş / pes: sunucu fonksiyonları; ilk gelen yazar.
//

import Foundation
import Observation
import UIKit

@Observable
final class GameSession {
    enum Phase: Equatable {
        case countdown   // kabul edildi, ortak başlangıç bekleniyor
        case playing
        case finished    // match.winner / scores dolu
        case abandoned   // sayılmayan maç
    }

    private(set) var match: GameMatch
    let me: UserProfile
    var opponent: UserProfile { match.opponent(of: me) }

    private(set) var phase: Phase = .countdown
    /// Rakipten son 8 sn içinde ses geldi mi.
    private(set) var opponentConnected = true
    /// Rakip sessizse kaç saniyedir (arayüzde "bağlantı bekleniyor 12…").
    private(set) var opponentSilence: TimeInterval = 0
    /// Kendi bağlantımız (sunucu sinyali başarılı mı).
    private(set) var isOnline = true
    private(set) var controller: GameController?
    private(set) var lastError: GameError?

    /// Sunucu saati − cihaz saati.
    private var clockOffset: TimeInterval

    private let repository: GameRepository
    private let channel: GameChannel

    // Hamle akışı
    private var mySeq = 0
    private var outbox: [GameEnvelope] = []
    private var opponentSeq = 0
    private var pending: [Int: GameEnvelope] = [:]
    private var inbox: [GameEnvelope] = []
    private var handlers: [String: [(GameEnvelope) -> Void]] = [:]

    // Zamanlayıcılar
    private var lastHeard: Date
    private var loops: [Task<Void, Never>] = []
    private var foregroundObserver: NSObjectProtocol?
    private var nextForfeitAttempt = Date.distantPast
    private var isFinishing = false
    private var isClosed = false

    static let forfeitAfter: TimeInterval = 20
    private static let pingInterval: TimeInterval = 3
    private static let heartbeatInterval: TimeInterval = 4
    private static let connectedWindow: TimeInterval = 8

    init(match: GameMatch, me: UserProfile, repository: GameRepository, clockOffset: TimeInterval) {
        self.match = match
        self.me = me
        self.repository = repository
        self.clockOffset = clockOffset
        self.channel = repository.makeChannel(matchId: match.id, me: me)
        self.lastHeard = Date()
        recomputePhase()
    }

    // MARK: - Yaşam döngüsü

    func start() {
        channel.onEnvelope = { [weak self] envelope in
            self?.receive(envelope)
        }
        channel.onConnected = { [weak self] in
            self?.sendNeed()
        }
        channel.connect()

        if let module = GameCatalog.module(for: match.gameKey) {
            controller = module.makeController(session: self)
        }

        loops.append(Task { [weak self] in await self?.pingLoop() })
        loops.append(Task { [weak self] in await self?.heartbeatLoop() })
        loops.append(Task { [weak self] in await self?.watchLoop() })

        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.sendNeed()
                Task { await self.beat() }
            }
        }
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        loops.forEach { $0.cancel() }
        loops.removeAll()
        if let foregroundObserver {
            NotificationCenter.default.removeObserver(foregroundObserver)
        }
        foregroundObserver = nil
        channel.close()
        handlers.removeAll()
    }

    /// Liste güncellendiğinde (rakip bitirdi, pes etti, kopma vb.).
    func update(match updated: GameMatch) {
        guard updated.id == match.id, updated != match else { return }
        match = updated
        recomputePhase()
    }

    // MARK: - Oyunların kullandığı API

    /// Sunucu saatine göre "şimdi" (iki telefonda aynı).
    var serverNow: Date { Date().addingTimeInterval(clockOffset) }

    /// Ortak başlangıç anının bu cihazdaki karşılığı.
    var localStartDate: Date {
        (match.startsAt ?? serverNow).addingTimeInterval(-clockOffset)
    }

    /// İki telefonda aynı sırayı veren rastgele üretici.
    func makeRandom(stream: UInt64 = 0) -> SeededRandom {
        SeededRandom(seed: match.seed, stream: stream)
    }

    /// Hamle gönder. Sıra numarası ve tekrar gönderim altyapıda.
    func send<T: Encodable>(_ type: String, _ value: T) {
        guard !type.hasPrefix("_"), let body = try? JSONEncoder().encode(value),
              let text = String(data: body, encoding: .utf8) else { return }
        mySeq += 1
        let envelope = GameEnvelope(from: me.rawValue, seq: mySeq, type: type, body: text)
        outbox.append(envelope)
        channel.send(envelope)
    }

    /// Rakibin bu türdeki hamlelerini dinle. Daha önce gelmiş olanlar da
    /// sırayla hemen verilir (ekran yeniden kurulsa bile hiçbir hamle kaçmaz).
    func on<T: Decodable>(_ type: String, as _: T.Type, _ handler: @escaping (T) -> Void) {
        let wrapped: (GameEnvelope) -> Void = { envelope in
            guard let data = envelope.body.data(using: .utf8),
                  let value = try? JSONDecoder().decode(T.self, from: data) else { return }
            handler(value)
        }
        handlers[type, default: []].append(wrapped)
        for envelope in inbox where envelope.type == type {
            wrapped(envelope)
        }
    }

    /// Soru oyunları için maçın soruları (iki telefonda aynı liste).
    func loadTriviaQuestions(count: Int) async throws -> [TriviaQuestion] {
        try await repository.triviaQuestions(match.id, count: count)
    }

    func loadEstimateQuestions(count: Int) async throws -> [EstimateQuestion] {
        try await repository.estimateQuestions(match.id, count: count)
    }

    func loadSameWaveWord() async throws -> String {
        try await repository.sameWaveWord(match.id)
    }

    /// Maçı bitir. İki telefon da çağırabilir; sunucuda ilk gelen yazılır.
    func finish(scores: [UserProfile: Int], winner: UserProfile?, details: [String: Double] = [:]) {
        guard phase == .playing, !isFinishing else { return }
        isFinishing = true
        let id = match.id
        Task {
            defer { isFinishing = false }
            for attempt in 0..<3 {
                do {
                    let result = try await repository.finish(id, scores: scores, winner: winner, details: details)
                    update(match: result)
                    return
                } catch let error as GameError {
                    lastError = error
                    if error != .network { repository.refresh(); return }
                } catch {
                    lastError = .network
                }
                try? await Task.sleep(for: .seconds(Double(attempt + 1)))
            }
            repository.refresh()
        }
    }

    /// Pes et (çağıran kaybeder).
    func resign() async {
        guard phase == .countdown || phase == .playing else { return }
        do {
            let result = try await repository.resign(match.id, scores: controller?.currentScores)
            update(match: result)
        } catch let error as GameError {
            lastError = error
            repository.refresh()
        } catch {
            lastError = .network
        }
    }

    // MARK: - Mesajlar

    private func receive(_ envelope: GameEnvelope) {
        guard envelope.from == opponent.rawValue else { return }
        lastHeard = Date()
        if !opponentConnected { opponentConnected = true }
        opponentSilence = 0

        if envelope.seq == 0 {
            handleControl(envelope)
            return
        }
        if envelope.seq <= opponentSeq { return }             // tekrar
        if envelope.seq == opponentSeq + 1 {
            deliver(envelope)
            while let next = pending.removeValue(forKey: opponentSeq + 1) {
                deliver(next)
            }
        } else {
            pending[envelope.seq] = envelope                   // arada eksik var
            sendNeed()
        }
    }

    private func deliver(_ envelope: GameEnvelope) {
        opponentSeq = envelope.seq
        inbox.append(envelope)
        handlers[envelope.type]?.forEach { $0(envelope) }
    }

    private func handleControl(_ envelope: GameEnvelope) {
        switch envelope.type {
        case "_need":
            // Rakip `have`e kadar almış; sonrasını yeniden gönder.
            let have = Int(envelope.body) ?? 0
            for item in outbox where item.seq > have {
                channel.send(item)
            }
        default:
            break   // "_ping": sadece "buradayım"
        }
    }

    private func sendNeed() {
        channel.send(GameEnvelope(from: me.rawValue, seq: 0, type: "_need", body: String(opponentSeq)))
    }

    // MARK: - Döngüler

    private func pingLoop() async {
        while !Task.isCancelled {
            if phase == .countdown || phase == .playing {
                channel.send(GameEnvelope(from: me.rawValue, seq: 0, type: "_ping", body: String(mySeq)))
            }
            try? await Task.sleep(for: .seconds(Self.pingInterval))
        }
    }

    private func heartbeatLoop() async {
        while !Task.isCancelled {
            if phase == .countdown || phase == .playing {
                await beat()
            }
            try? await Task.sleep(for: .seconds(Self.heartbeatInterval))
        }
    }

    /// Sunucuya "buradayım" + saat eşitleme (gidiş-dönüşün yarısı düzeltilir).
    private func beat() async {
        let sent = Date()
        do {
            let server = try await repository.heartbeat(match.id)
            let received = Date()
            let roundTrip = received.timeIntervalSince(sent)
            if roundTrip < 1.5 {
                clockOffset = server.timeIntervalSince(sent.addingTimeInterval(roundTrip / 2))
            }
            if !isOnline { isOnline = true }
        } catch {
            if isOnline { isOnline = false }
        }
    }

    /// Her saniye: faz geçişi + rakip sessizliği + gerekirse kopma galibiyeti.
    private func watchLoop() async {
        while !Task.isCancelled {
            recomputePhase()
            if phase == .countdown || phase == .playing {
                let silence = Date().timeIntervalSince(lastHeard)
                opponentSilence = silence
                let connected = silence < Self.connectedWindow
                if connected != opponentConnected { opponentConnected = connected }
                if silence >= Self.forfeitAfter, Date() >= localStartDate, Date() >= nextForfeitAttempt {
                    await claimForfeit()
                }
            }
            // Başlangıca 1 sn'den az kaldıysa tam o ana uyan (iki telefon aynı anda başlasın).
            let untilStart = localStartDate.timeIntervalSinceNow
            let wait = phase == .countdown && untilStart > 0 && untilStart < 1 ? untilStart : 1
            try? await Task.sleep(for: .seconds(wait))
        }
    }

    private func claimForfeit() async {
        nextForfeitAttempt = Date().addingTimeInterval(5)
        do {
            let result = try await repository.claimForfeit(match.id, scores: controller?.currentScores)
            update(match: result)
        } catch GameError.opponentPresent {
            // Sunucuya göre rakip hâlâ sinyal veriyor (kanal sorunu); beklemeye devam.
        } catch let error as GameError {
            lastError = error
            if error != .network { repository.refresh() }
        } catch {
            lastError = .network
        }
    }

    private func recomputePhase() {
        let next: Phase
        switch match.status {
        case .finished:
            next = .finished
        case .active:
            next = serverNow < (match.startsAt ?? serverNow) ? .countdown : .playing
        default:
            next = .abandoned
        }
        if next != phase { phase = next }
    }
}
