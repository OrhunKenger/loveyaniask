//
//  SupabaseSpecialDayRepository.swift
//  Loveyaniask
//
//  SpecialDayRepository'nin Supabase implementasyonu (tablo: special_days).
//  Sabit günler (yıldönümü, doğum günleri) kodda; eklenenler veritabanında.
//

import Foundation
import Supabase

nonisolated struct SpecialDayRow: Codable, Sendable {
    let id: UUID
    let title: String
    let emoji: String
    let date: String
    let repeatsYearly: Bool

    enum CodingKeys: String, CodingKey {
        case id, title, emoji, date
        case repeatsYearly = "repeats_yearly"
    }
}

final class SupabaseSpecialDayRepository: SpecialDayRepository {
    private let client: SupabaseClient
    private var custom: [SpecialDay] = []
    private var onChange: (([SpecialDay]) -> Void)?
    private var watcher: SupabaseTableWatcher?

    private let builtIn: [SpecialDay] = {
        func make(_ title: String, _ emoji: String, _ month: Int, _ day: Int) -> SpecialDay {
            var c = DateComponents()
            c.year = 2026; c.month = month; c.day = day
            let date = Calendar.current.date(from: c) ?? Date()
            return SpecialDay(id: UUID(), title: title, date: date, emoji: emoji, repeatsYearly: true, isBuiltIn: true)
        }
        return [
            make("Yıldönümümüz", "❤️", 5, 10),
            make("Şevval'in Doğum Günü", "🎂", 9, 28),
            make("Orhun'un Doğum Günü", "🎂", 4, 19)
        ]
    }()

    init(client: SupabaseClient = SupabaseService.client) {
        self.client = client
        watcher = SupabaseTableWatcher(name: "special_days", tables: ["special_days"], client: client) { [weak self] in
            await self?.reload()
        }
    }


    private func reload() async {
        do {
            let rows: [SpecialDayRow] = try await client.from("special_days").select().execute().value
            custom = rows.compactMap { r in
                guard let date = DBDate.day(r.date) else { return nil }
                return SpecialDay(
                    id: r.id, title: r.title, date: date,
                    emoji: r.emoji, repeatsYearly: r.repeatsYearly, isBuiltIn: false
                )
            }
            onChange?(all())
        } catch {
            print("SupabaseSpecialDayRepository: okunamadı — \(error)")
        }
    }

    func all() -> [SpecialDay] { builtIn + custom }

    func observe(_ onChange: @escaping ([SpecialDay]) -> Void) {
        self.onChange = onChange
        onChange(all())
    }

    func add(_ day: SpecialDay) {
        if !custom.contains(where: { $0.id == day.id }) { custom.append(day) }
        onChange?(all())
        save(day)
    }

    func update(_ day: SpecialDay) {
        if let i = custom.firstIndex(where: { $0.id == day.id }) { custom[i] = day }
        onChange?(all())
        save(day)
    }

    func delete(id: UUID) {
        custom.removeAll { $0.id == id }
        onChange?(all())
        let client = self.client
        runSupabaseWrite("özel gün sil", onFailure: { [weak self] in self?.watcher?.trigger() }) {
            try await client.from("special_days").delete(returning: .minimal).eq("id", value: id.uuidString).execute()
        }
    }

    private func save(_ day: SpecialDay) {
        let row = SpecialDayRow(
            id: day.id, title: day.title, emoji: day.emoji,
            date: DBDate.dayString(day.date), repeatsYearly: day.repeatsYearly
        )
        let client = self.client
        runSupabaseWrite("özel gün kaydet", onFailure: { [weak self] in self?.watcher?.trigger() }) {
            try await client.from("special_days").upsert(row, returning: .minimal).execute()
        }
    }
}
