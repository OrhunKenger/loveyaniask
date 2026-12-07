//
//  PushNotificationSender.swift
//  Loveyaniask
//
//  Partnere anlık (push) bildirim göndermek için Domain sözleşmesi.
//  link verilirse bildirime dokununca uygulama o ekrana açılır
//  (örn. "library/<uuid>", "place/<uuid>", "food/<uuid>"; bkz. DeepLinkRouter).
//

import Foundation

protocol PushNotificationSender {
    /// dedupeKey: aynı türden bildirimlerin art arda spam olmasını önler
    /// (örn. "mood.orhun", "moment.sevval", "rating.place"). Aynı key için
    /// son gönderimden kısa süre geçtiyse yeni istek sessizce atlanır.
    func send(to targetUser: UserProfile, title: String, body: String, dedupeKey: String, link: String?)
}

extension PushNotificationSender {
    func send(to targetUser: UserProfile, title: String, body: String, dedupeKey: String) {
        send(to: targetUser, title: title, body: body, dedupeKey: dedupeKey, link: nil)
    }
}
