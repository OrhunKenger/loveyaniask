//
//  SupabaseJarRepository.swift
//  Loveyaniask
//
//  JarRepository'nin Supabase implementasyonu.
//  Tablolar: jar_cycles (her ay bir dönem), jar_approvals (açma onayları),
//  jar_notes (notlar). Geçerli kapsül = en son başlayan dönem.
//  Yeni dönem başlayınca eski notlar SİLİNMEZ, eski dönemde arşivde kalır.
//

import Foundation
import Supabase

nonisolated struct JarCycleRow: Codable, Sendable {
    let id: UUID
    let startedAt: String?
    let openedAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case startedAt = "started_at"
        case openedAt = "opened_at"
    }

    // opened_at boşken de alan gönderilsin (null) diye elle kodlanıyor.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(startedAt, forKey: .startedAt)
        try c.encode(openedAt, forKey: .openedAt)
    }
}

nonisolated struct JarApprovalRow: Codable, Sendable {
    let cycleId: UUID
    let memberKey: String
    let approved: Bool

    enum CodingKeys: String, CodingKey {
        case approved
        case cycleId = "cycle_id"
        case memberKey = "member_key"
    }
}

nonisolated struct JarNoteRow: Codable, Sendable {
    let id: UUID
    let cycleId: UUID
    let text: String
    let authorKey: String
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, text
        case cycleId = "cycle_id"
        case authorKey = "author_key"
        case createdAt = "created_at"
    }
}

nonisolated struct JarOpenedPatch: Encodable, Sendable {
    let openedAt: String
    enum CodingKeys: String, CodingKey { case openedAt = "opened_at" }
}

final class SupabaseJarRepository: JarRepository {
    private let client: SupabaseClient
    private var watcher: SupabaseTableWatcher?
    private var onCapsule: ((JarCapsule) -> Void)?
    private var onNotes: (([JarNote]) -> Void)?
    /// Geçerli dönem; yazma işlemleri bu döneme gider.
    private var currentCycleId: UUID?
    private var isCreatingCycle = false

    init(client: SupabaseClient = SupabaseService.client) {
        self.client = client
    }

    func observeCapsule(_ onChange: @escaping (JarCapsule) -> Void) {
        onCapsule = onChange
        startWatching()
    }

    func observeNotes(_ onChange: @escaping ([JarNote]) -> Void) {
        onNotes = onChange
        startWatching()
    }

    private func startWatching() {
        if let watcher {
            watcher.trigger()
            return
        }
        watcher = SupabaseTableWatcher(
            name: "jar",
            tables: ["jar_cycles", "jar_approvals", "jar_notes"],
            client: client
        ) { [weak self] in
            await self?.reload()
        }
    }

    private func reload() async {
        do {
            let cycles: [JarCycleRow] = try await client.from("jar_cycles")
                .select()
                .order("started_at", ascending: false)
                .limit(1)
                .execute().value

            guard let cycle = cycles.first else {
                // Hiç dönem yoksa ilkini başlat (izleyici tekrar okuyacak).
                createFirstCycle()
                return
            }
            currentCycleId = cycle.id

            let approvals: [JarApprovalRow] = try await client.from("jar_approvals")
                .select()
                .eq("cycle_id", value: cycle.id.uuidString)
                .execute().value
            let notes: [JarNoteRow] = try await client.from("jar_notes")
                .select()
                .eq("cycle_id", value: cycle.id.uuidString)
                .execute().value

            var approvalMap: [String: Bool] = [:]
            for a in approvals { approvalMap[a.memberKey] = a.approved }

            onCapsule?(JarCapsule(
                cycleStart: DBDate.timestamp(cycle.startedAt) ?? Date(),
                approvals: approvalMap,
                openedAt: DBDate.timestamp(cycle.openedAt)
            ))
            onNotes?(notes
                .map { n in
                    JarNote(
                        id: n.id, text: n.text, authorKey: n.authorKey,
                        createdAt: DBDate.timestamp(n.createdAt) ?? Date()
                    )
                }
                .sorted { $0.createdAt < $1.createdAt })
        } catch {
            print("SupabaseJarRepository: okunamadı — \(error)")
        }
    }

    private func createFirstCycle() {
        guard !isCreatingCycle else { return }
        isCreatingCycle = true
        let row = JarCycleRow(id: UUID(), startedAt: DBDate.timestampString(Date()), openedAt: nil)
        let client = self.client
        Task { [weak self] in
            do {
                try await client.from("jar_cycles").insert(row, returning: .minimal).execute()
            } catch {
                print("SupabaseJarRepository: ilk dönem açılamadı — \(error)")
            }
            self?.isCreatingCycle = false
            self?.watcher?.trigger()
        }
    }

    func addNote(text: String, authorKey: String) {
        guard let cycleId = currentCycleId else { return }
        let row = JarNoteRow(
            id: UUID(), cycleId: cycleId, text: text, authorKey: authorKey,
            createdAt: DBDate.timestampString(Date())
        )
        let client = self.client
        runSupabaseWrite("kavanoz notu ekle") {
            try await client.from("jar_notes").insert(row, returning: .minimal).execute()
        }
    }

    func setApproval(_ approved: Bool, for authorKey: String) {
        guard let cycleId = currentCycleId else { return }
        let row = JarApprovalRow(cycleId: cycleId, memberKey: authorKey, approved: approved)
        let client = self.client
        runSupabaseWrite("kavanoz onayı") {
            try await client.from("jar_approvals")
                .upsert(row, onConflict: "cycle_id,member_key", returning: .minimal)
                .execute()
        }
    }

    func markOpened(at date: Date) {
        guard let cycleId = currentCycleId else { return }
        let patch = JarOpenedPatch(openedAt: DBDate.timestampString(date))
        let client = self.client
        runSupabaseWrite("kavanozu aç") {
            try await client.from("jar_cycles")
                .update(patch, returning: .minimal)
                .eq("id", value: cycleId.uuidString)
                .execute()
        }
    }

    func startNewCycle(at date: Date) {
        let row = JarCycleRow(id: UUID(), startedAt: DBDate.timestampString(date), openedAt: nil)
        currentCycleId = row.id
        let client = self.client
        runSupabaseWrite("yeni kavanoz dönemi") {
            try await client.from("jar_cycles").insert(row, returning: .minimal).execute()
        }
    }

    func stop() {
        watcher?.stop()
        watcher = nil
    }
}
