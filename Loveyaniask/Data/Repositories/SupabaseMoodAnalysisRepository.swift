//
//  SupabaseMoodAnalysisRepository.swift
//  Loveyaniask
//
//  MoodAnalysisRepository'nin Supabase implementasyonu (tablo: mood_analyses).
//  Uygulama sadece okur; en son üretilen analiz gösterilir.
//

import Foundation
import Supabase

nonisolated struct MoodAnalysisRow: Codable, Sendable {
    let text: String
    let generatedAt: String?

    enum CodingKeys: String, CodingKey {
        case text
        case generatedAt = "generated_at"
    }
}

final class SupabaseMoodAnalysisRepository: MoodAnalysisRepository {
    private let client: SupabaseClient
    private var watcher: SupabaseTableWatcher?
    private var onChange: ((MoodAnalysis?) -> Void)?

    init(client: SupabaseClient = SupabaseService.client) {
        self.client = client
    }

    func observe(_ onChange: @escaping (MoodAnalysis?) -> Void) {
        self.onChange = onChange
        watcher?.stop()
        watcher = SupabaseTableWatcher(name: "mood_analyses", tables: ["mood_analyses"], client: client) { [weak self] in
            await self?.reload()
        }
    }

    private func reload() async {
        do {
            let rows: [MoodAnalysisRow] = try await client.from("mood_analyses")
                .select("text, generated_at")
                .order("generated_at", ascending: false)
                .limit(1)
                .execute().value
            onChange?(rows.first.map {
                MoodAnalysis(text: $0.text, generatedAt: DBDate.timestamp($0.generatedAt) ?? Date())
            })
        } catch {
            print("SupabaseMoodAnalysisRepository: okunamadı — \(error)")
        }
    }
}
