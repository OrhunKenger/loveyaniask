//
//  AppDelegate.swift
//  Loveyaniask
//
//  Push bildirimleri için köprü: Apple'dan gelen APNs token'ını Supabase'e
//  (push_tokens) kaydettirir. Partnere bildirim gönderen send-push fonksiyonu
//  "hangi cihaza" bilgisini oradan bulur.
//

import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        DailyNudges.registerCategories()
        application.registerForRemoteNotifications()
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        PushTokenRegistry.shared.didReceive(deviceToken: deviceToken)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        print("AppDelegate: APNs kaydı başarısız — \(error.localizedDescription)")
    }

    /// Uygulama açıkken push gelirse de banner + ses göster.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    /// Bildirimin içinden seçilen ruh hali / yazılan not (uygulama açılmadan).
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let link = response.notification.request.content.userInfo["link"] as? String,
           let deepLink = DeepLink(link) {
            DeepLinkRouter.shared.pending = deepLink
        }
        await DailyNudges.handle(response)
    }
}
