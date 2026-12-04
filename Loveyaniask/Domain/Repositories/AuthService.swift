//
//  AuthService.swift
//  Loveyaniask
//
//  Kimlik doğrulama için Domain sözleşmesi. Giriş şifresiz: sadece profil seçilir.
//  Oturumun nasıl tutulduğu (Supabase, Keychain vb.) Data katmanının işi.
//

import Foundation

protocol AuthService {
    /// O an girili kullanıcı. Oturum kalıcıysa uygulama açılışında dolu gelir
    /// (cihazda bir kez profil seçilince hep girili kalır).
    var currentUser: UserProfile? { get }

    /// Bu cihazı seçilen profille girili yapar. Başarısızsa hata fırlatır.
    func signIn(profile: UserProfile) async throws

    /// Oturumu kapatır (cihazdaki kalıcı oturumu siler).
    func signOut() throws
}
