//
//  FoodViewModel.swift
//  Loveyaniask
//
//  "Ne yiyoruz?": oturum başlat (konum → yakındaki yerler → sunucu),
//  kart kaydır, eşleşmeyi göster. Kaydırma ekranda hemen işlenir,
//  sunucu sonra onaylar.
//

import CoreLocation
import Foundation
import Observation

@Observable
final class FoodViewModel {
    enum StartState: Equatable {
        case idle
        case locating
        case searching
        case failed(String)
    }

    /// Mesafe seçenekleri (km).
    static let radiusOptions = [1, 3, 5]
    /// Açık oturum bu kadar saat sonra eskimiş sayılır.
    static let sessionLifetime: TimeInterval = 12 * 3600

    let me: UserProfile
    var radiusKm = 3
    var startState: StartState = .idle
    var showingSwipe = false

    private(set) var session: FoodSession?
    private(set) var swipes: [FoodSwipe] = []
    /// Sunucuya giden ama henüz geri okunmamış kaydırmalar (oturum id → index → beğendi mi).
    private var localSwipes: [UUID: [Int: Bool]] = [:]
    /// Ekranda kapatılan eşleşme kutusu.
    private(set) var dismissedMatchId: UUID?

    private let repository: FoodRepository
    private let pushSender: PushNotificationSender

    init(currentUser: UserProfile, repository: FoodRepository, pushSender: PushNotificationSender) {
        self.me = currentUser
        self.repository = repository
        self.pushSender = pushSender
        repository.observe { [weak self] session, swipes in
            guard let self else { return }
            if session?.id != self.session?.id { self.localSwipes = [:] }
            self.session = session
            self.swipes = swipes
        }
    }

    var partner: UserProfile { me.partner }

    // MARK: Durum

    /// Gösterilecek oturum (eski ve kapalı olanlar sayılmaz).
    var current: FoodSession? {
        guard let session, session.status != .closed else { return nil }
        let reference = session.matchedAt ?? session.createdAt
        guard Date().timeIntervalSince(reference) < Self.sessionLifetime else { return nil }
        return session
    }

    var activeSession: FoodSession? {
        current?.status == .active ? current : nil
    }

    var matchedSession: FoodSession? {
        current?.status == .matched ? current : nil
    }

    var showMatchOverlay: Bool {
        guard let matched = matchedSession else { return false }
        return matched.id != dismissedMatchId
    }

    private func swipedIndices(of user: UserProfile) -> Set<Int> {
        guard let id = session?.id else { return [] }
        var set = Set(swipes.filter { $0.member == user }.map(\.index))
        if user == me { set.formUnion(localSwipes[id, default: [:]].keys) }
        return set
    }

    func swipedCount(of user: UserProfile) -> Int {
        swipedIndices(of: user).count
    }

    var total: Int { session?.places.count ?? 0 }

    /// Sıradaki kartın index'i (hepsi kaydırıldıysa nil).
    var nextIndex: Int? {
        guard let session = activeSession else { return nil }
        let done = swipedIndices(of: me)
        return session.places.indices.first { !done.contains($0) }
    }

    /// Sıradaki birkaç kart (en üstteki ilk).
    func upcoming(_ count: Int) -> [Int] {
        guard let session = activeSession else { return [] }
        let done = swipedIndices(of: me)
        return Array(session.places.indices.filter { !done.contains($0) }.prefix(count))
    }

    var bothFinishedWithoutMatch: Bool {
        guard activeSession != nil else { return false }
        return swipedCount(of: me) >= total && swipedCount(of: partner) >= total
    }

    // MARK: Başlat

    func start() {
        guard startState != .locating, startState != .searching else { return }
        let radius = Double(radiusKm * 1000)
        Task {
            do {
                startState = .locating
                let location = try await NearbyFoodSearch.currentLocation()
                startState = .searching
                let places = await NearbyFoodSearch.search(center: location.coordinate, radius: radius)
                guard !places.isEmpty else { throw NearbyFoodError.empty }
                let started = try await repository.start(
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude,
                    places: places
                )
                localSwipes = [:]
                dismissedMatchId = nil
                startState = .idle
                showingSwipe = true
                pushSender.send(
                    to: partner,
                    title: "\(me.firstName) “Ne yiyoruz?” başlattı 🍽️",
                    body: "Yakında \(places.count) yer var · gel kaydır",
                    dedupeKey: "food.start",
                    link: "food/\(started.id.uuidString)"
                )
            } catch NearbyFoodError.denied {
                startState = .failed("Konum izni kapalı · Ayarlar'dan aç")
            } catch NearbyFoodError.empty {
                startState = .failed("Bu mesafede yer bulunamadı")
            } catch NearbyFoodError.unavailable {
                startState = .failed("Konum alınamadı")
            } catch {
                startState = .failed("Bağlantı hatası")
            }
        }
    }

    // MARK: Kaydır

    func swipe(index: Int, liked: Bool) {
        guard let session = activeSession, session.places.indices.contains(index),
              !swipedIndices(of: me).contains(index) else { return }
        localSwipes[session.id, default: [:]][index] = liked
        let place = session.places[index]
        Task {
            do {
                let matched = try await repository.swipe(session: session.id, index: index, liked: liked)
                if matched {
                    pushSender.send(
                        to: partner,
                        title: "Eşleştiniz! 🎉",
                        body: "\(place.n) · ikiniz de istediniz",
                        dedupeKey: "food.match",
                        link: "food/\(session.id.uuidString)"
                    )
                }
            } catch {
                localSwipes[session.id]?[index] = nil
            }
        }
    }

    func dismissMatch() {
        dismissedMatchId = matchedSession?.id
    }

    func closeSession() {
        guard let id = activeSession?.id else { return }
        Task { try? await repository.close(session: id) }
    }
}
