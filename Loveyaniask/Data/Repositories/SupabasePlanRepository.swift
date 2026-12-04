//
//  SupabasePlanRepository.swift
//  Loveyaniask
//
//  PlanRepository'nin Supabase implementasyonu (tablo: plans, gerçek zamanlı).
//  Yazınca ekran hemen güncellenir (iyimser önbellek), sonra sunucuya yazılır.
//

import Foundation
import Supabase

nonisolated struct PlanRow: Codable, Sendable {
    let id: UUID
    let title: String
    let startsAt: String
    let note: String
    let remindEnabled: Bool
    let authorKey: String

    enum CodingKeys: String, CodingKey {
        case id, title, note
        case startsAt = "starts_at"
        case remindEnabled = "remind_enabled"
        case authorKey = "author_key"
    }
}

final class SupabasePlanRepository: PlanRepository {
    private let client: SupabaseClient
    private var cache: [Plan] = []
    private var onChange: (([Plan]) -> Void)?
    private var watcher: SupabaseTableWatcher?

    init(client: SupabaseClient = SupabaseService.client) {
        self.client = client
        watcher = SupabaseTableWatcher(name: "plans", tables: ["plans"], client: client) { [weak self] in
            await self?.reload()
        }
    }


    private func reload() async {
        do {
            let rows: [PlanRow] = try await client.from("plans").select().execute().value
            cache = rows.compactMap(Self.decode)
            onChange?(cache)
        } catch {
            print("SupabasePlanRepository: okunamadı — \(error)")
        }
    }

    func observe(_ onChange: @escaping ([Plan]) -> Void) {
        self.onChange = onChange
        onChange(cache)
    }

    func add(_ plan: Plan) {
        if !cache.contains(where: { $0.id == plan.id }) { cache.append(plan) }
        onChange?(cache)
        save(plan)
    }

    func update(_ plan: Plan) {
        if let i = cache.firstIndex(where: { $0.id == plan.id }) { cache[i] = plan }
        onChange?(cache)
        save(plan)
    }

    func delete(id: UUID) {
        cache.removeAll { $0.id == id }
        onChange?(cache)
        let client = self.client
        runSupabaseWrite("plan sil", onFailure: { [weak self] in self?.watcher?.trigger() }) {
            try await client.from("plans").delete(returning: .minimal).eq("id", value: id.uuidString).execute()
        }
    }

    private func save(_ plan: Plan) {
        let row = PlanRow(
            id: plan.id,
            title: plan.title,
            startsAt: DBDate.timestampString(plan.date),
            note: plan.note,
            remindEnabled: plan.remindEnabled,
            authorKey: plan.authorKey
        )
        let client = self.client
        runSupabaseWrite("plan kaydet", onFailure: { [weak self] in self?.watcher?.trigger() }) {
            try await client.from("plans").upsert(row, returning: .minimal).execute()
        }
    }

    private static func decode(_ r: PlanRow) -> Plan? {
        guard let date = DBDate.timestamp(r.startsAt) else { return nil }
        return Plan(
            id: r.id, title: r.title, date: date,
            note: r.note, remindEnabled: r.remindEnabled, authorKey: r.authorKey
        )
    }
}
