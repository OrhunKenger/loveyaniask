//
//  DailyNudges.swift
//  Loveyaniask
//
//  Uygulamaya geri çağıran günlük yerel bildirimler:
//  - Ruh hali: o gün paylaşılmadıysa 13:00, 17:00, 21:00. Paylaşınca o günün
//    kalanları iptal. Bildirime basılı tutunca hazır ruh halleri çıkar; birine
//    dokununca uygulama açılmadan kaydedilir ve partnere push gider.
//  - Not: günde bir kez 14:00–18:59 arası (güne göre sabit "rastgele" saat).
//    Bildirimin içinden yazılan not hızlı notlara düşer, partnere push gider.
//  Önümüzdeki birkaç gün kurulur; uygulama her öne geldiğinde yenilenir.
//

import Foundation
import Supabase
import UserNotifications

nonisolated struct NudgeMoodRow: Codable, Sendable {
    let day: String
    let memberKey: String
    let mood: String?

    // Sadece bu üç sütun gönderilir; günün fotoğrafına dokunulmaz.
    enum CodingKeys: String, CodingKey {
        case day, mood
        case memberKey = "member_key"
    }
}

nonisolated struct NudgeIdRow: Decodable, Sendable {
    let id: UUID
}

enum DailyNudges {
    static let moodCategory = "nudge.mood"
    static let noteCategory = "nudge.note"
    static let noteAction = "nudge.note.send"
    private static let moodActionPrefix = "nudge.mood."
    static let moodHours = [13, 17, 21]
    /// Bildirimden tek dokunuşla seçilebilen ruh halleri.
    static let quickMoods: [Mood] = [.chill, .happy, .tired, .mindFull, .stressed, .longing]
    /// 64 bekleyen bildirim sınırını plan/özel gün hatırlatmalarıyla paylaşıyoruz.
    private static let daysAhead = 4

    // MARK: - Kurulum

    static func registerCategories() {
        let moodActions = quickMoods.map { mood in
            UNNotificationAction(
                identifier: moodActionPrefix + mood.rawValue,
                title: mood.label,
                options: [.authenticationRequired]
            )
        }
        let other = UNNotificationAction(identifier: moodActionPrefix + "open", title: "Başka bir şey…", options: [.foreground])
        let moodCat = UNNotificationCategory(identifier: moodCategory, actions: moodActions + [other], intentIdentifiers: [])

        let write = UNTextInputNotificationAction(
            identifier: noteAction,
            title: "Not yaz",
            options: [.authenticationRequired],
            textInputButtonTitle: "Gönder",
            textInputPlaceholder: "Notun…"
        )
        let noteCat = UNNotificationCategory(identifier: noteCategory, actions: [write], intentIdentifiers: [])

        UNUserNotificationCenter.current().setNotificationCategories([moodCat, noteCat])
    }

    /// Bugün ruh hali / not bırakılmış mı sunucudan bakar, bildirimleri yeniden kurar.
    /// Sunucuya ulaşılamazsa mevcut bildirimlere dokunmaz.
    static func refresh() async {
        guard let me = currentUser() else { return }
        let client = SupabaseService.client
        guard client.auth.currentSession != nil else { return }

        let today = DayKey.make(Date())
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let moodDone: Bool
        let noteDone: Bool
        do {
            let moods: [NudgeMoodRow] = try await client.from("mood_entries")
                .select("day,member_key,mood")
                .eq("day", value: today)
                .eq("member_key", value: me.rawValue)
                .execute().value
            moodDone = moods.contains { $0.mood != nil }

            let notes: [NudgeIdRow] = try await client.from("quick_notes")
                .select("id")
                .eq("author_key", value: me.rawValue)
                .gte("created_at", value: DBDate.timestampString(startOfDay))
                .execute().value
            noteDone = !notes.isEmpty
        } catch {
            print("DailyNudges: durum okunamadı — \(error)")
            return
        }
        await schedule(for: me, moodDoneToday: moodDone, noteDoneToday: noteDone)
    }

    /// Bugünün bekleyen ve ekranda duran hatırlatmalarını kaldırır.
    static func clearToday(mood: Bool) {
        let key = DayKey.make(Date())
        let ids = mood ? moodHours.map { "nudge.mood.\(key).\($0)" } : ["nudge.note.\(key)"]
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    private static func schedule(for me: UserProfile, moodDoneToday: Bool, noteDoneToday: Bool) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let old = pending.map(\.identifier).filter { $0.hasPrefix("nudge.") }
        center.removePendingNotificationRequests(withIdentifiers: old)
        if moodDoneToday { clearToday(mood: true) }
        if noteDoneToday { clearToday(mood: false) }

        let calendar = Calendar.current
        let now = Date()
        let partner = me.partner
        let firstDay = calendar.startOfDay(for: now)

        for offset in 0..<daysAhead {
            guard let day = calendar.date(byAdding: .day, value: offset, to: firstDay) else { continue }
            let key = DayKey.make(day)

            if !(offset == 0 && moodDoneToday) {
                for hour in moodHours {
                    guard let fire = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), fire > now else { continue }
                    await add(center,
                              id: "nudge.mood.\(key).\(hour)",
                              category: moodCategory,
                              day: key,
                              title: "Bugün ruh halini paylaşmadın",
                              body: "\(partner.firstName) merak ediyor 💭",
                              at: fire)
                }
            }

            if !(offset == 0 && noteDoneToday) {
                let minute = noteMinute(for: key)
                if let fire = calendar.date(bySettingHour: 14 + minute / 60, minute: minute % 60, second: 0, of: day), fire > now {
                    await add(center,
                              id: "nudge.note.\(key)",
                              category: noteCategory,
                              day: key,
                              title: "\(partner.dativeName) bir not bırakmak ister misin?",
                              body: "Tek cümle bile yeter 💌",
                              at: fire)
                }
            }
        }
    }

    private static func add(
        _ center: UNUserNotificationCenter,
        id: String, category: String, day: String,
        title: String, body: String, at date: Date
    ) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = category
        content.userInfo = ["day": day]

        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        } catch {
            print("DailyNudges: kurulamadı \(id) — \(error)")
        }
    }

    /// Güne göre sabit dakika (0–299): yeniden kurulumda saat kaymasın.
    private static func noteMinute(for key: String) -> Int {
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in key.utf8 {
            hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return Int(hash % 300)
    }

    // MARK: - Bildirimden gelen cevap

    static func handle(_ response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        guard action.hasPrefix(moodActionPrefix) || action == noteAction else { return }
        guard let me = currentUser() else { return }
        let client = SupabaseService.client
        guard client.auth.currentSession != nil else { return }

        let today = DayKey.make(Date())
        let day = response.notification.request.content.userInfo["day"] as? String ?? today

        if action == noteAction {
            guard let text = (response as? UNTextInputNotificationResponse)?.userText
                .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
            let row = QuickNoteRow(
                id: UUID(), text: text, authorKey: me.rawValue,
                createdAt: DBDate.timestampString(Date())
            )
            do {
                try await client.from("quick_notes").insert(row, returning: .minimal).execute()
            } catch {
                print("DailyNudges: not yazılamadı — \(error)")
                return
            }
            clearToday(mood: false)
            await push(to: me.partner, title: "\(me.firstName) sana bir not bıraktı 💌", body: text, dedupeKey: "note.\(me.rawValue)")
            return
        }

        guard let mood = Mood(rawValue: String(action.dropFirst(moodActionPrefix.count))) else { return }
        let row = NudgeMoodRow(day: day, memberKey: me.rawValue, mood: mood.rawValue)
        do {
            try await client.from("mood_entries")
                .upsert(row, onConflict: "day,member_key", returning: .minimal)
                .execute()
        } catch {
            print("DailyNudges: ruh hali yazılamadı — \(error)")
            return
        }
        if day == today {
            clearToday(mood: true)
            await push(to: me.partner, title: "\(me.firstName) ruh halini paylaştı", body: mood.label, dedupeKey: "mood.\(me.rawValue)")
        }
    }

    private static func push(to target: UserProfile, title: String, body: String, dedupeKey: String) async {
        let payload = ["targetKey": target.rawValue, "title": title, "body": body, "dedupeKey": dedupeKey]
        do {
            _ = try await SupabaseFunctions.call("send-push", body: payload)
        } catch {
            print("DailyNudges: push gönderilemedi — \(error)")
        }
    }

    private static func currentUser() -> UserProfile? {
        UserDefaults.standard.string(forKey: SupabaseAuthService.profileKey).flatMap(UserProfile.init(rawValue:))
    }
}
