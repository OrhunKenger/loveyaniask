//
//  MoodViewModel.swift
//  Loveyaniask
//
//  Ruh hali ekranının sunum mantığı: kayıtları okur, ayar yapar,
//  takvim ızgarasını hazırlar.
//

import Foundation
import Observation
import UIKit

/// Sheet'i tarihe göre açmak için Identifiable sarmalayıcı.
struct MoodCount: Hashable {
    let mood: Mood
    let count: Int
}

struct CalendarDay: Identifiable {
    let id: String
    let date: Date
}

@Observable
final class MoodViewModel {
    /// Dosya adına göre çözülmüş fotoğraflar (bkz. `photo(for:partner:)`).
    @ObservationIgnored private var photoCache: [String: UIImage] = [:]

    private(set) var entries: [MoodEntry] = []
    private(set) var analysis: MoodAnalysis?
    var displayedMonth: Date
    var selectedDay: CalendarDay?

    private let getEntries: GetMoodEntriesUseCase
    private let observeEntriesUseCase: ObserveMoodEntriesUseCase
    private let setMoodUseCase: SetMoodUseCase
    private let setPhotoUseCase: SetMoodPhotoUseCase
    private let getPhotoUseCase: GetMoodPhotoUseCase
    private let observeAnalysisUseCase: ObserveMoodAnalysisUseCase
    private let pushSender: PushNotificationSender
    private let currentUser: UserProfile

    let weekdaySymbols = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]

    private let calendar = Calendar.current
    private static let monthYearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "LLLL yyyy"
        return f
    }()
    private static let dayMonthWeekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMMM EEEE"
        return f
    }()

    init(
        getEntries: GetMoodEntriesUseCase,
        observeEntries: ObserveMoodEntriesUseCase,
        setMoodUseCase: SetMoodUseCase,
        setPhotoUseCase: SetMoodPhotoUseCase,
        getPhotoUseCase: GetMoodPhotoUseCase,
        observeAnalysisUseCase: ObserveMoodAnalysisUseCase,
        pushSender: PushNotificationSender,
        currentUser: UserProfile
    ) {
        self.getEntries = getEntries
        self.observeEntriesUseCase = observeEntries
        self.setMoodUseCase = setMoodUseCase
        self.setPhotoUseCase = setPhotoUseCase
        self.getPhotoUseCase = getPhotoUseCase
        self.observeAnalysisUseCase = observeAnalysisUseCase
        self.pushSender = pushSender
        self.currentUser = currentUser
        self.displayedMonth = Calendar.current.startOfDay(for: Date())
        // Firebase'den gerçek zamanlı dinle.
        observeEntries.execute { [weak self] entries in
            self?.entries = entries
        }
        observeAnalysisUseCase.execute { [weak self] analysis in
            self?.analysis = analysis
        }
    }

    // MARK: - Kişiye göre etiketler

    /// Giriş yapan "Ben", karşı taraf takma adıyla görünür.
    func title(for partner: Partner) -> String {
        switch partner {
        case .me: return "Ben"
        case .partner: return currentUser.partner.petName
        }
    }

    var meLabel: String { "Ben" }
    var partnerLabel: String { currentUser.partner.petName }

    func reload() {
        entries = getEntries.execute()
    }

    // MARK: - Sorgular

    func entry(for date: Date, partner: Partner) -> MoodEntry? {
        let key = DayKey.make(date)
        return entries.first { $0.dayKey == key && $0.partner == partner }
    }

    func mood(for date: Date, partner: Partner) -> Mood? {
        entry(for: date, partner: partner)?.mood
    }

    func hasPhoto(for date: Date, partner: Partner) -> Bool {
        entry(for: date, partner: partner)?.photoFileName != nil
    }

    /// Gün fotoğrafı — diskten okuma ve JPEG çözme dosya başına BİR KEZ.
    /// Eskiden çağıran taraf her çizimde `UIImage(data:)` çağırıyordu.
    func photo(for date: Date, partner: Partner) -> UIImage? {
        guard let name = entry(for: date, partner: partner)?.photoFileName else { return nil }
        if let cached = photoCache[name] { return cached }
        guard let data = getPhotoUseCase.execute(fileName: name),
              let image = UIImage(data: data) else { return nil }
        let prepared = image.preparingForDisplay() ?? image
        photoCache[name] = prepared
        return prepared
    }

    // MARK: - Aksiyonlar

    func setMood(date: Date, partner: Partner, mood: Mood) {
        // Repository optimistik olarak önbelleği güncelleyip observer'ı tetikler;
        // ayrıca reload() çağırmaya gerek yok (çift güncelleme olurdu).
        setMoodUseCase.execute(date: date, partner: partner, mood: mood)
        if partner == .me, calendar.isDateInToday(date) {
            DailyNudges.clearToday(mood: true)
            pushSender.send(
                to: currentUser.partner,
                title: "\(currentUser.firstName) ruh halini paylaştı",
                body: mood.label,
                dedupeKey: "mood.\(currentUser.rawValue)"
            )
        }
    }

    func setPhoto(date: Date, partner: Partner, imageData: Data) {
        // Dosya adı gün+kişiye göre sabit olabildiği için önbelleği temizliyoruz,
        // yoksa değiştirilen fotoğrafın eski hâli ekranda kalır.
        photoCache.removeAll()
        setPhotoUseCase.execute(date: date, partner: partner, imageData: imageData)
    }

    func select(_ date: Date) {
        selectedDay = CalendarDay(id: DayKey.make(date), date: date)
    }

    func goToPreviousMonth() {
        if let date = calendar.date(byAdding: .month, value: -1, to: displayedMonth) {
            displayedMonth = date
        }
    }

    func goToNextMonth() {
        if let date = calendar.date(byAdding: .month, value: 1, to: displayedMonth) {
            displayedMonth = date
        }
    }

    /// Gösterilen ayda en sık seçilen 3 hâl (gün sayısıyla).
    func topMoods(partner: Partner) -> [MoodCount] {
        let c = calendar.dateComponents([.year, .month], from: displayedMonth)
        let prefix = String(format: "%04d-%02d-", c.year ?? 0, c.month ?? 0)
        var counts: [Mood: Int] = [:]
        for entry in entries where entry.partner == partner && entry.dayKey.hasPrefix(prefix) {
            if let mood = entry.mood { counts[mood, default: 0] += 1 }
        }
        return counts
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.label < $1.key.label }
            .prefix(3)
            .map { MoodCount(mood: $0.key, count: $0.value) }
    }

    // MARK: - Takvim ızgarası

    func dayCells() -> [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: displayedMonth) else { return [] }
        let firstOfMonth = interval.start
        let daysInMonth = calendar.range(of: .day, in: .month, for: firstOfMonth)?.count ?? 30
        let weekday = calendar.component(.weekday, from: firstOfMonth)
        let leadingEmpty = (weekday + 5) % 7

        var cells: [Date?] = Array(repeating: nil, count: leadingEmpty)
        for offset in 0..<daysInMonth {
            cells.append(calendar.date(byAdding: .day, value: offset, to: firstOfMonth))
        }
        return cells
    }

    var monthTitle: String {
        Self.monthYearFormatter.string(from: displayedMonth).capitalized
    }

    func dayNumber(for date: Date) -> Int {
        calendar.component(.day, from: date)
    }

    func isToday(_ date: Date) -> Bool {
        calendar.isDateInToday(date)
    }

    /// Gelecek bir gün mü? (bugünden sonrası — kayıt girilemez)
    func isFuture(_ date: Date) -> Bool {
        calendar.startOfDay(for: date) > calendar.startOfDay(for: Date())
    }

    /// Sadece bugün düzenlenebilir; geçmiş günler salt-okunur görüntülenir.
    func canEdit(_ date: Date) -> Bool {
        isToday(date)
    }

    func dayTitle(for date: Date) -> String {
        Self.dayMonthWeekdayFormatter.string(from: date)
    }
}
