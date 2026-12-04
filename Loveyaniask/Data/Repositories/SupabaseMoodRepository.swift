//
//  SupabaseMoodRepository.swift
//  Loveyaniask
//
//  MoodRepository'nin Supabase implementasyonu (tablo: mood_entries,
//  anahtar: gün + kişi). "Ben / partnerim" ayrımı girili kullanıcıya göre.
//  Fotoğraf şimdilik eskisi gibi cihazda: dosya adı legacy_photo_file
//  sütununda. Drive'a taşıma ayrı adımda yapılacak.
//

import Foundation
import Supabase

nonisolated struct MoodEntryRow: Codable, Sendable {
    let day: String
    let memberKey: String
    let mood: String?
    let legacyPhotoFile: String?

    enum CodingKeys: String, CodingKey {
        case day, mood
        case memberKey = "member_key"
        case legacyPhotoFile = "legacy_photo_file"
    }

    // Boş alanlar da (null) gönderilsin ki silinen ruh hali/fotoğraf sunucuda da silinsin.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(day, forKey: .day)
        try c.encode(memberKey, forKey: .memberKey)
        try c.encode(mood, forKey: .mood)
        try c.encode(legacyPhotoFile, forKey: .legacyPhotoFile)
    }
}

final class SupabaseMoodRepository: MoodRepository {
    private let client: SupabaseClient
    private let currentUser: UserProfile
    private var cache: [MoodEntry] = []
    private var onChange: (([MoodEntry]) -> Void)?
    private var watcher: SupabaseTableWatcher?

    init(currentUser: UserProfile, client: SupabaseClient = SupabaseService.client) {
        self.currentUser = currentUser
        self.client = client
        watcher = SupabaseTableWatcher(name: "mood", tables: ["mood_entries"], client: client) { [weak self] in
            await self?.reload()
        }
    }

    private func reload() async {
        do {
            let rows: [MoodEntryRow] = try await client.from("mood_entries").select().execute().value
            let me = currentUser.rawValue
            cache = rows.map { r in
                MoodEntry(
                    id: UUID(),
                    dayKey: r.day,
                    partner: r.memberKey == me ? .me : .partner,
                    mood: r.mood.flatMap { Mood(rawValue: $0) },
                    photoFileName: r.legacyPhotoFile
                )
            }
            onChange?(cache)
        } catch {
            print("SupabaseMoodRepository: okunamadı — \(error)")
        }
    }

    func observe(_ onChange: @escaping ([MoodEntry]) -> Void) {
        self.onChange = onChange
        onChange(cache)
    }

    func allEntries() -> [MoodEntry] { cache }

    func entry(dayKey: String, partner: Partner) -> MoodEntry? {
        cache.first { $0.dayKey == dayKey && $0.partner == partner }
    }

    func upsert(_ entry: MoodEntry) {
        if let i = cache.firstIndex(where: { $0.dayKey == entry.dayKey && $0.partner == entry.partner }) {
            cache[i] = entry
        } else {
            cache.append(entry)
        }
        onChange?(cache)

        let ownerKey = (entry.partner == .me) ? currentUser.rawValue : currentUser.partner.rawValue
        let row = MoodEntryRow(
            day: entry.dayKey,
            memberKey: ownerKey,
            mood: entry.mood?.rawValue,
            legacyPhotoFile: entry.photoFileName
        )
        let client = self.client
        runSupabaseWrite("ruh hali kaydet", onFailure: { [weak self] in self?.watcher?.trigger() }) {
            try await client.from("mood_entries")
                .upsert(row, onConflict: "day,member_key", returning: .minimal)
                .execute()
        }
    }
}
