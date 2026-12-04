//
//  SupabaseAuthService.swift
//  Loveyaniask
//
//  AuthService'in Supabase implementasyonu — ŞİFRESİZ.
//  Cihaz isimsiz (anonymous) bir Supabase oturumu açar ve seçilen profile
//  bağlanır (claim_member). Veritabanı kuralları (RLS) sadece orhun / sevval
//  profiline bağlı oturumlara veri açar.
//  Oturum Supabase SDK tarafından Keychain'de kalıcı tutulur; seçilen profil
//  UserDefaults'ta ("currentUserKey", Siri kısayolu da bunu okur).
//

import Foundation
import Supabase

final class SupabaseAuthService: AuthService {
    static let profileKey = "currentUserKey"

    private let client: SupabaseClient
    /// Çıkış arka planda sürerken yeni giriş gelirse önce onun bitmesini bekle.
    private var pendingSignOut: Task<Void, Never>?

    init(client: SupabaseClient = SupabaseService.client) {
        self.client = client
    }

    var currentUser: UserProfile? {
        guard client.auth.currentSession != nil,
              let raw = UserDefaults.standard.string(forKey: Self.profileKey) else { return nil }
        return UserProfile(rawValue: raw)
    }

    func signIn(profile: UserProfile) async throws {
        await pendingSignOut?.value
        pendingSignOut = nil

        if client.auth.currentSession == nil {
            try await client.auth.signInAnonymously()
        }
        try await client.rpc("claim_member", params: ["p_key": profile.rawValue]).execute()
        UserDefaults.standard.set(profile.rawValue, forKey: Self.profileKey)
        // Bu cihaza bildirim gidebilsin diye token'ı yeni profille kaydet.
        PushTokenRegistry.shared.upload()
    }

    func signOut() throws {
        UserDefaults.standard.removeObject(forKey: Self.profileKey)
        let client = self.client
        pendingSignOut = Task {
            await PushTokenRegistry.shared.removeCurrent()
            _ = try? await client.rpc("release_member").execute()
            try? await client.auth.signOut()
        }
    }
}
