//
//  SupabaseQuickNoteRepository.swift
//  Loveyaniask
//
//  QuickNoteRepository'nin Supabase implementasyonu (tablo: quick_notes).
//  Kural (RLS): herkes sadece kendi adıyla not ekler; ikisi de okur/siler.
//

import Foundation
import Supabase

nonisolated struct QuickNoteRow: Codable, Sendable {
    let id: UUID
    let text: String
    let authorKey: String
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, text
        case authorKey = "author_key"
        case createdAt = "created_at"
    }
}

final class SupabaseQuickNoteRepository: QuickNoteRepository {
    private let client: SupabaseClient
    private var watcher: SupabaseTableWatcher?
    private var onChange: (([QuickNote]) -> Void)?

    init(client: SupabaseClient = SupabaseService.client) {
        self.client = client
    }

    func observeNotes(_ onChange: @escaping ([QuickNote]) -> Void) {
        self.onChange = onChange
        watcher?.stop()
        watcher = SupabaseTableWatcher(name: "quick_notes", tables: ["quick_notes"], client: client) { [weak self] in
            await self?.reload()
        }
    }

    private func reload() async {
        do {
            let rows: [QuickNoteRow] = try await client.from("quick_notes").select().execute().value
            let notes = rows.map { r in
                QuickNote(
                    id: r.id, text: r.text, authorKey: r.authorKey,
                    createdAt: DBDate.timestamp(r.createdAt) ?? Date()
                )
            }
            onChange?(notes.sorted { $0.createdAt > $1.createdAt })
        } catch {
            print("SupabaseQuickNoteRepository: okunamadı — \(error)")
        }
    }

    func addNote(text: String, authorKey: String) {
        let row = QuickNoteRow(
            id: UUID(), text: text, authorKey: authorKey,
            createdAt: DBDate.timestampString(Date())
        )
        let client = self.client
        runSupabaseWrite("hızlı not ekle") {
            try await client.from("quick_notes").insert(row, returning: .minimal).execute()
        }
    }

    func deleteNote(id: UUID) {
        let client = self.client
        runSupabaseWrite("hızlı not sil") {
            try await client.from("quick_notes").delete(returning: .minimal).eq("id", value: id.uuidString).execute()
        }
    }

    func stop() {
        watcher?.stop()
        watcher = nil
    }

}
