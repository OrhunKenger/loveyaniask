//
//  SupabaseSync.swift
//  Loveyaniask
//
//  Supabase depolarının ortak parçaları:
//  - SupabaseTableWatcher: bir veya birkaç tabloyu gerçek zamanlı dinler,
//    herhangi bir değişiklikte (ve uygulama öne gelince) `reload` çağırır.
//    Veri küçük olduğu için olay içeriğiyle uğraşmak yerine tablo yeniden
//    okunur: hem basit hem kaçan olaya karşı güvenli.
//  - DBDate: Postgres tarih metinlerini Date'e çevirir (ve tersi).
//

import Foundation
import Supabase
import UIKit

final class SupabaseTableWatcher {
    private let client: SupabaseClient
    private let reload: () async -> Void
    private var channel: RealtimeChannelV2?
    private var tasks: [Task<Void, Never>] = []
    private var foregroundObserver: NSObjectProtocol?
    private var isReloading = false
    private var reloadAgain = false

    init(
        name: String,
        tables: [String],
        client: SupabaseClient = SupabaseService.client,
        reload: @escaping () async -> Void
    ) {
        self.client = client
        self.reload = reload

        let channel = client.channel("db-\(name)-\(UUID().uuidString.prefix(8))")
        self.channel = channel
        for table in tables {
            let changes = channel.postgresChange(AnyAction.self, schema: "public", table: table)
            tasks.append(Task { [weak self] in
                for await _ in changes {
                    self?.trigger()
                }
            })
        }
        tasks.append(Task { [weak self] in
            do {
                try await channel.subscribeWithError()
            } catch {
                print("SupabaseTableWatcher(\(name)): abonelik kurulamadı — \(error)")
            }
            self?.trigger()
        })

        // Arka plandayken kaçan değişiklikler için öne gelince tazele.
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.trigger() }
        }
    }

    /// Yeniden okumayı başlatır; zaten sürüyorsa bittiğinde bir kez daha okur.
    func trigger() {
        if isReloading {
            reloadAgain = true
            return
        }
        isReloading = true
        Task { [weak self] in
            guard let self else { return }
            repeat {
                self.reloadAgain = false
                await self.reload()
            } while self.reloadAgain
            self.isReloading = false
        }
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
        if let foregroundObserver {
            NotificationCenter.default.removeObserver(foregroundObserver)
        }
        foregroundObserver = nil
        if let channel {
            let client = self.client
            Task { await client.removeChannel(channel) }
        }
        channel = nil
    }

    deinit {
        tasks.forEach { $0.cancel() }
        if let channel {
            let client = self.client
            Task { await client.removeChannel(channel) }
        }
    }
}

/// Postgres tarih biçimleri:
///   timestamptz → "2026-10-10T16:45:00+00:00" veya "2026-10-10T16:45:00.123456+00:00"
///   date        → "2026-10-10"
enum DBDate {
    private static let internet: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// timestamptz metnini çözer. Kesirli saniye (6 haneye kadar) elle eklenir;
    /// ISO8601DateFormatter mikro saniyeyi her sürümde çözemiyor.
    static func timestamp(_ text: String?) -> Date? {
        guard var s = text, !s.isEmpty else { return nil }
        var fraction = 0.0
        if let dot = s.firstIndex(of: "."), let t = s.firstIndex(of: "T"), dot > t {
            var end = s.index(after: dot)
            while end < s.endIndex, s[end].isNumber { end = s.index(after: end) }
            fraction = Double("0" + String(s[dot..<end])) ?? 0
            s.removeSubrange(dot..<end)
        }
        guard let base = internet.date(from: s) else { return nil }
        return base.addingTimeInterval(fraction)
    }

    static func timestampString(_ date: Date) -> String {
        // Milisaniye kaybolmasın diye kesirli saniyeyle yaz.
        let whole = floor(date.timeIntervalSince1970)
        let millis = Int(((date.timeIntervalSince1970 - whole) * 1000).rounded())
        let base = internet.string(from: Date(timeIntervalSince1970: whole))
        guard millis > 0, millis < 1000, base.hasSuffix("Z") else { return base }
        return String(base.dropLast()) + String(format: ".%03dZ", millis)
    }

    /// "yyyy-MM-dd" → o günün cihaz saatine göre gece yarısı.
    static func day(_ text: String?) -> Date? {
        guard let text else { return nil }
        return dayFormatter.date(from: text)
    }

    static func dayString(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }
}

/// Depoların yazma işlemleri (protokoller fırlatmıyor): arka planda yazar,
/// hata olursa kaydeder ve `onFailure` ile ekranı sunucudaki hâle geri çeker.
func runSupabaseWrite(
    _ label: String,
    onFailure: (() -> Void)? = nil,
    _ operation: @escaping () async throws -> Void
) {
    Task {
        do {
            try await operation()
        } catch {
            print("Supabase yazma hatası (\(label)): \(error)")
            onFailure?()
        }
    }
}

/// Supabase Edge Function'ını girili oturumun anahtarıyla çağırır, yanıt baytlarını döner.
/// 200 dışındaki yanıtlar hata sayılır.
enum SupabaseFunctions {
    struct HTTPError: Error {
        let status: Int
    }

    static func call(
        _ name: String,
        body: [String: String],
        client: SupabaseClient = SupabaseService.client
    ) async throws -> Data {
        let token = try await client.auth.session.accessToken
        guard let url = URL(string: SupabaseConfig.urlString + "/functions/v1/" + name) else {
            throw HTTPError(status: 0)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw HTTPError(status: status) }
        return data
    }
}
