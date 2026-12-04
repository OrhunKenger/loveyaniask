//
//  AuthViewModel.swift
//  Loveyaniask
//
//  Giriş akışının mantığı: profil seçimi → (şifresiz) Supabase oturumu.
//  Oturum kalıcı olduğundan, daha önce profil seçilmiş bir cihazda
//  açılışta `currentUser` doğrudan dolu gelir ve giriş ekranı atlanır.
//

import Foundation
import Observation

enum AuthStage: Equatable {
    case splash
    case selectProfile
}

@Observable
final class AuthViewModel {
    // Açılış splash'i LaunchContainer'da; doğrudan profil seçiminden başlıyoruz.
    var stage: AuthStage = .selectProfile
    private(set) var currentUser: UserProfile?
    var errorMessage: String?
    private(set) var isSubmitting = false

    private let auth: any AuthService

    init(auth: any AuthService) {
        self.auth = auth
        // Kalıcı oturum varsa açılışta doğrudan girili başla.
        self.currentUser = auth.currentUser
    }

    var isAuthenticated: Bool { currentUser != nil }

    func finishSplash() {
        if currentUser != nil { return }
        stage = .selectProfile
    }

    func select(_ profile: UserProfile) {
        guard !isSubmitting else { return }
        errorMessage = nil
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            do {
                try await auth.signIn(profile: profile)
                currentUser = profile
            } catch {
                errorMessage = "Giriş yapılamadı. İnternet bağlantını kontrol edip tekrar dene."
            }
        }
    }

    func signOut() {
        try? auth.signOut()
        currentUser = nil
        errorMessage = nil
        stage = .selectProfile
    }
}
