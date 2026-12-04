//
//  SupabasePlaceRepository.swift
//  Loveyaniask
//
//  PlaceRepository'nin Supabase implementasyonu.
//  Tablolar: places + place_ratings (kişi başı puan, 0...10).
//  Fotoğraf şimdilik eskisi gibi cihazda: dosya adı legacy_photo_file
//  sütununda. Drive'a taşıma ayrı adımda yapılacak.
//

import Foundation
import Supabase

nonisolated struct PlaceRow: Codable, Sendable {
    let id: UUID
    let name: String
    let lat: Double
    let lon: Double
    let note: String
    let visited: Bool
    let visitedAt: String
    let legacyPhotoFile: String?
    /// Sadece okurken dolu (ilişkili tablo); yazarken gönderilmez.
    var placeRatings: [MemberRatingRow]? = nil

    enum CodingKeys: String, CodingKey {
        case id, name, lat, lon, note, visited
        case visitedAt = "visited_at"
        case legacyPhotoFile = "legacy_photo_file"
        case placeRatings = "place_ratings"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(lat, forKey: .lat)
        try c.encode(lon, forKey: .lon)
        try c.encode(note, forKey: .note)
        try c.encode(visited, forKey: .visited)
        try c.encode(visitedAt, forKey: .visitedAt)
        try c.encode(legacyPhotoFile, forKey: .legacyPhotoFile)
    }
}

nonisolated struct PlaceRatingRow: Codable, Sendable {
    let placeId: UUID
    let memberKey: String
    let rating: Int

    enum CodingKeys: String, CodingKey {
        case rating
        case placeId = "place_id"
        case memberKey = "member_key"
    }
}

final class SupabasePlaceRepository: PlaceRepository {
    private let client: SupabaseClient
    private var cache: [Place] = []
    private var onChange: (([Place]) -> Void)?
    private var watcher: SupabaseTableWatcher?

    init(client: SupabaseClient = SupabaseService.client) {
        self.client = client
        watcher = SupabaseTableWatcher(
            name: "places",
            tables: ["places", "place_ratings"],
            client: client
        ) { [weak self] in
            await self?.reload()
        }
    }

    private func reload() async {
        do {
            let rows: [PlaceRow] = try await client.from("places")
                .select("*, place_ratings(member_key, rating)")
                .execute().value
            cache = rows.map(Self.decode)
            onChange?(cache)
        } catch {
            print("SupabasePlaceRepository: okunamadı — \(error)")
        }
    }

    func observe(_ onChange: @escaping ([Place]) -> Void) {
        self.onChange = onChange
        onChange(cache)
    }

    func all() -> [Place] { cache }

    func add(_ place: Place) {
        if !cache.contains(where: { $0.id == place.id }) { cache.append(place) }
        onChange?(cache)
        save(place)
    }

    func update(_ place: Place) {
        if let i = cache.firstIndex(where: { $0.id == place.id }) { cache[i] = place }
        onChange?(cache)
        save(place)
    }

    func delete(id: UUID) {
        cache.removeAll { $0.id == id }
        onChange?(cache)
        let client = self.client
        // Puanlar veritabanında "on delete cascade" ile birlikte silinir.
        runSupabaseWrite("mekan sil", onFailure: { [weak self] in self?.watcher?.trigger() }) {
            try await client.from("places").delete(returning: .minimal).eq("id", value: id.uuidString).execute()
        }
    }

    func photoFileName(for id: UUID) -> String? {
        cache.first { $0.id == id }?.photoFileName
    }

    private func save(_ place: Place) {
        let row = PlaceRow(
            id: place.id,
            name: place.name,
            lat: place.latitude,
            lon: place.longitude,
            note: place.note,
            visited: place.visited,
            visitedAt: DBDate.timestampString(place.dateVisited),
            legacyPhotoFile: place.photoFileName
        )
        let ratings = place.ratings
            .filter { UserProfile(rawValue: $0.key) != nil }
            .map { PlaceRatingRow(placeId: place.id, memberKey: $0.key, rating: min(10, max(0, $0.value))) }
        let removed = UserProfile.allCases.map(\.rawValue).filter { place.ratings[$0] == nil }
        let id = place.id
        let client = self.client
        runSupabaseWrite("mekan kaydet", onFailure: { [weak self] in self?.watcher?.trigger() }) {
            try await client.from("places").upsert(row, returning: .minimal).execute()
            if !ratings.isEmpty {
                try await client.from("place_ratings")
                    .upsert(ratings, onConflict: "place_id,member_key", returning: .minimal)
                    .execute()
            }
            for key in removed {
                try await client.from("place_ratings")
                    .delete(returning: .minimal)
                    .eq("place_id", value: id.uuidString)
                    .eq("member_key", value: key)
                    .execute()
            }
        }
    }

    private static func decode(_ r: PlaceRow) -> Place {
        var ratings: [String: Int] = [:]
        for rating in r.placeRatings ?? [] { ratings[rating.memberKey] = rating.rating }
        return Place(
            id: r.id, name: r.name, latitude: r.lat, longitude: r.lon,
            ratings: ratings, note: r.note,
            dateVisited: DBDate.timestamp(r.visitedAt) ?? Date(),
            photoFileName: r.legacyPhotoFile, visited: r.visited
        )
    }
}
