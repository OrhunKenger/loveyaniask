//
//  AddPlanIntent.swift
//  Loveyaniask
//
//  Siri / Kısayollar ile yeni plan ekleme (App Intents).
//  "Hey Siri, Loveyaniask plan ekle" → başlık ve tarih sorar, Supabase'e yazar.
//

import AppIntents
import Foundation
import Supabase

struct AddPlanIntent: AppIntent {
    static var title: LocalizedStringResource = "Plan Ekle"
    static var description = IntentDescription("Loveyaniask'a yeni bir yaklaşan plan ekler.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Plan", requestValueDialog: "Hangi plan?")
    var planTitle: String

    @Parameter(title: "Tarih ve saat", requestValueDialog: "Ne zaman?")
    var date: Date

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$planTitle) planını \(\.$date) tarihine ekle")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        // Oturum uygulamayla ortak (Keychain); profil seçilmemişse yazamayız.
        let client = SupabaseService.client
        guard client.auth.currentSession != nil,
              let authorKey = UserDefaults.standard.string(forKey: SupabaseAuthService.profileKey) else {
            return .result(dialog: "Önce uygulamayı açıp profilini seç.")
        }
        let row = PlanRow(
            id: UUID(),
            title: planTitle,
            startsAt: DBDate.timestampString(date),
            note: "",
            remindEnabled: true,
            authorKey: authorKey
        )
        try await client.from("plans").insert(row, returning: .minimal).execute()
        return .result(dialog: "\(planTitle) planı eklendi 💕")
    }
}

struct LoveyaniaskShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddPlanIntent(),
            phrases: [
                "\(.applicationName) plan ekle",
                "\(.applicationName)'a plan ekle",
                "\(.applicationName) hatırlat"
            ],
            shortTitle: "Plan Ekle",
            systemImageName: "calendar.badge.plus"
        )
    }
}
