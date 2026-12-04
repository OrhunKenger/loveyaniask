//
//  SupabaseLibraryRepository.swift
//  Loveyaniask
//
//  LibraryRepository'nin Supabase implementasyonu.
//  Tablolar: library_items + library_ratings (kişi başı puan, 0...10).
//  Okurken puanlar tek sorguda ilişki üzerinden birlikte gelir.
//

import Foundation
import Supabase

nonisolated struct MemberRatingRow: Codable, Sendable {
    let memberKey: String
    let rating: Int

    enum CodingKeys: String, CodingKey {
        case rating
        case memberKey = "member_key"
    }
}

nonisolated struct LibraryItemRow: Codable, Sendable {
    let id: UUID
    let title: String
    let kind: String
    let status: String
    let posterUrl: String?
    let overview: String
    let note: String
    let addedBy: String
    let addedAt: String?
    /// Sadece okurken dolu (ilişkili tablo); yazarken gönderilmez.
    var libraryRatings: [MemberRatingRow]? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, kind, status, overview, note
        case posterUrl = "poster_url"
        case addedBy = "added_by"
        case addedAt = "added_at"
        case libraryRatings = "library_ratings"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(kind, forKey: .kind)
        try c.encode(status, forKey: .status)
        try c.encode(posterUrl, forKey: .posterUrl)
        try c.encode(overview, forKey: .overview)
        try c.encode(note, forKey: .note)
        try c.encode(addedBy, forKey: .addedBy)
        try c.encodeIfPresent(addedAt, forKey: .addedAt)
    }
}

nonisolated struct LibraryRatingRow: Codable, Sendable {
    let itemId: UUID
    let memberKey: String
    let rating: Int

    enum CodingKeys: String, CodingKey {
        case rating
        case itemId = "item_id"
        case memberKey = "member_key"
    }
}

final class SupabaseLibraryRepository: LibraryRepository {
    private let client: SupabaseClient
    private var cache: [LibraryItem] = []
    private var onChange: (([LibraryItem]) -> Void)?
    private var watcher: SupabaseTableWatcher?

    init(client: SupabaseClient = SupabaseService.client) {
        self.client = client
        watcher = SupabaseTableWatcher(
            name: "library",
            tables: ["library_items", "library_ratings"],
            client: client
        ) { [weak self] in
            await self?.reload()
        }
    }

    private func reload() async {
        do {
            let rows: [LibraryItemRow] = try await client.from("library_items")
                .select("*, library_ratings(member_key, rating)")
                .execute().value
            cache = rows.compactMap(Self.decode)
            onChange?(cache)
        } catch {
            print("SupabaseLibraryRepository: okunamadı — \(error)")
        }
    }

    func observe(_ onChange: @escaping ([LibraryItem]) -> Void) {
        self.onChange = onChange
        onChange(cache)
    }

    func add(_ item: LibraryItem) {
        if !cache.contains(where: { $0.id == item.id }) { cache.append(item) }
        onChange?(cache)
        save(item)
    }

    func update(_ item: LibraryItem) {
        if let i = cache.firstIndex(where: { $0.id == item.id }) { cache[i] = item }
        onChange?(cache)
        save(item)
    }

    func delete(id: UUID) {
        cache.removeAll { $0.id == id }
        onChange?(cache)
        let client = self.client
        // Puanlar veritabanında "on delete cascade" ile birlikte silinir.
        runSupabaseWrite("kütüphane sil", onFailure: { [weak self] in self?.watcher?.trigger() }) {
            try await client.from("library_items").delete(returning: .minimal).eq("id", value: id.uuidString).execute()
        }
    }

    private func save(_ item: LibraryItem) {
        let row = LibraryItemRow(
            id: item.id,
            title: item.title,
            kind: item.kind.rawValue,
            status: item.status.rawValue,
            posterUrl: item.posterURL,
            overview: item.overview,
            note: item.note,
            addedBy: item.addedBy,
            addedAt: DBDate.timestampString(item.addedAt)
        )
        let ratings = item.ratings
            .filter { UserProfile(rawValue: $0.key) != nil }
            .map { LibraryRatingRow(itemId: item.id, memberKey: $0.key, rating: min(10, max(0, $0.value))) }
        let removed = UserProfile.allCases.map(\.rawValue).filter { item.ratings[$0] == nil }
        let id = item.id
        let client = self.client
        runSupabaseWrite("kütüphane kaydet", onFailure: { [weak self] in self?.watcher?.trigger() }) {
            try await client.from("library_items").upsert(row, returning: .minimal).execute()
            if !ratings.isEmpty {
                try await client.from("library_ratings")
                    .upsert(ratings, onConflict: "item_id,member_key", returning: .minimal)
                    .execute()
            }
            for key in removed {
                try await client.from("library_ratings")
                    .delete(returning: .minimal)
                    .eq("item_id", value: id.uuidString)
                    .eq("member_key", value: key)
                    .execute()
            }
        }
    }

    private static func decode(_ r: LibraryItemRow) -> LibraryItem? {
        guard let kind = LibraryKind(rawValue: r.kind) else { return nil }
        var ratings: [String: Int] = [:]
        for rating in r.libraryRatings ?? [] { ratings[rating.memberKey] = rating.rating }
        return LibraryItem(
            id: r.id,
            title: r.title,
            kind: kind,
            status: LibraryStatus(rawValue: r.status) ?? .want,
            posterURL: r.posterUrl,
            overview: r.overview,
            ratings: ratings,
            note: r.note,
            addedBy: r.addedBy,
            addedAt: DBDate.timestamp(r.addedAt) ?? Date()
        )
    }
}
