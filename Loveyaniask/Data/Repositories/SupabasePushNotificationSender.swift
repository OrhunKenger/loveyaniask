//
//  SupabasePushNotificationSender.swift
//  Loveyaniask
//
//  PushNotificationSender'ın Supabase implementasyonu: "send-push" Edge
//  Function'ını çağırır. Fonksiyon gönderenin iki üyeden biri olduğunu
//  doğrular, aynı dedupeKey için 10 dakikada bir bildirim yollar (spam
//  önleme) ve partnerin cihazlarına APNs ile anında iletir.
//

import Foundation

final class SupabasePushNotificationSender: PushNotificationSender {
    func send(to targetUser: UserProfile, title: String, body: String, dedupeKey: String, link: String?) {
        var payload = [
            "targetKey": targetUser.rawValue,
            "title": title,
            "body": body,
            "dedupeKey": dedupeKey
        ]
        if let link { payload["link"] = link }
        Task {
            do {
                _ = try await SupabaseFunctions.call("send-push", body: payload)
            } catch {
                print("SupabasePushNotificationSender: gönderilemedi — \(error)")
            }
        }
    }
}
