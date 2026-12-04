//
//  PushTokenRegistry.swift
//  Loveyaniask
//
//  Cihazın APNs token'ını Supabase'e (push_tokens) kaydeder; send-push
//  fonksiyonu partnere bildirim gönderirken token'ı oradan bulur.
//  Token Apple'dan her açılışta gelir; profil seçilince de tekrar kaydedilir.
//  Çıkışta bu cihazın token'ı silinir, eski profile bildirim gitmesin.
//

import Foundation
import Supabase

nonisolated struct PushTokenRow: Codable, Sendable {
    let apnsToken: String
    let memberKey: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case apnsToken = "apns_token"
        case memberKey = "member_key"
        case updatedAt = "updated_at"
    }
}

final class PushTokenRegistry {
    static let shared = PushTokenRegistry()

    private static let tokenKey = "apnsDeviceToken"
    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseService.client) {
        self.client = client
    }

    private var token: String? {
        UserDefaults.standard.string(forKey: Self.tokenKey)
    }

    /// Apple yeni token verdiğinde (AppDelegate).
    func didReceive(deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(hex, forKey: Self.tokenKey)
        upload()
    }

    /// Token ve girili profil varsa kaydeder (aynı token tekrar yazılırsa güncellenir).
    func upload() {
        guard let token,
              client.auth.currentSession != nil,
              let memberKey = UserDefaults.standard.string(forKey: SupabaseAuthService.profileKey) else { return }
        let row = PushTokenRow(
            apnsToken: token,
            memberKey: memberKey,
            updatedAt: DBDate.timestampString(Date())
        )
        let client = self.client
        runSupabaseWrite("bildirim token'ı") {
            try await client.from("push_tokens")
                .upsert(row, onConflict: "apns_token", returning: .minimal)
                .execute()
        }
    }

    /// Çıkıştan önce: bu cihazın token kaydını sil.
    func removeCurrent() async {
        guard let token else { return }
        _ = try? await client.from("push_tokens")
            .delete(returning: .minimal)
            .eq("apns_token", value: token)
            .execute()
    }
}
