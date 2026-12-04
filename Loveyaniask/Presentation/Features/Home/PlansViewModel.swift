//
//  PlansViewModel.swift
//  Loveyaniask
//
//  Yaklaşan planlar: gerçek zamanlı dinleme, en yakın üstte, geri sayım, bildirim.
//

import Foundation
import Observation

/// Ekleme/düzenleme sheet hedefi (plan = nil ise yeni).
struct PlanFormTarget: Identifiable {
    let id = UUID()
    let plan: Plan?
}

@Observable
final class PlansViewModel {
    private(set) var plans: [Plan] = []   // sadece yaklaşanlar, en yakın en üstte
    var formTarget: PlanFormTarget?

    private let calendar = Calendar.current
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMMM EEEE · HH:mm"
        return f
    }()

    private let currentUser: UserProfile
    private let observePlansUseCase: ObservePlansUseCase
    private let addPlanUseCase: AddPlanUseCase
    private let updatePlanUseCase: UpdatePlanUseCase
    private let deletePlanUseCase: DeletePlanUseCase
    private let scheduler: PlanReminderScheduler

    init(
        currentUser: UserProfile,
        observePlans: ObservePlansUseCase,
        addPlan: AddPlanUseCase,
        updatePlan: UpdatePlanUseCase,
        deletePlan: DeletePlanUseCase,
        scheduler: PlanReminderScheduler
    ) {
        self.currentUser = currentUser
        self.observePlansUseCase = observePlans
        self.addPlanUseCase = addPlan
        self.updatePlanUseCase = updatePlan
        self.deletePlanUseCase = deletePlan
        self.scheduler = scheduler
        scheduler.requestAuthorization()

        observePlans.execute { [weak self] all in
            guard let self else { return }
            let startOfToday = Calendar.current.startOfDay(for: Date())
            self.plans = all
                .filter { $0.date >= startOfToday }
                .sorted { $0.date < $1.date }
            self.scheduler.reschedule(all)
        }
    }

    func add(title: String, date: Date, note: String, remindEnabled: Bool) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        addPlanUseCase.execute(
            title: trimmed, date: date, note: note,
            remindEnabled: remindEnabled, authorKey: currentUser.rawValue
        )
    }

    func update(_ plan: Plan, title: String, date: Date, note: String, remindEnabled: Bool) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let updated = Plan(
            id: plan.id, title: trimmed, date: date, note: note,
            remindEnabled: remindEnabled, authorKey: plan.authorKey
        )
        updatePlanUseCase.execute(updated)
    }

    func startNew() { formTarget = PlanFormTarget(plan: nil) }
    func startEdit(_ plan: Plan) { formTarget = PlanFormTarget(plan: plan) }

    func delete(_ plan: Plan) {
        deletePlanUseCase.execute(id: plan.id)
    }

    // MARK: - Görüntü yardımcıları

    func countdownText(for plan: Plan) -> String {
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: Date()),
            to: calendar.startOfDay(for: plan.date)
        ).day ?? 0
        if days <= 0 { return "Bugün" }
        if days == 1 { return "Yarın" }
        return "\(days) gün"
    }

    func dateText(for plan: Plan) -> String {
        Self.dateFormatter.string(from: plan.date)
    }

    func authorName(for plan: Plan) -> String {
        (UserProfile(rawValue: plan.authorKey) ?? .orhun).firstName
    }

    // MARK: - Tarih karosu (yeni tasarım)

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d"
        return f
    }()
    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "MMM"
        return f
    }()
    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "EEEE"
        return f
    }()
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "HH:mm"
        return f
    }()

    /// Karodaki gün numarası (örn. "6").
    func dayNumber(for plan: Plan) -> String { Self.dayFormatter.string(from: plan.date) }

    /// Karodaki kısa ay (örn. "Ara").
    func monthShort(for plan: Plan) -> String {
        Self.monthFormatter.string(from: plan.date).replacingOccurrences(of: ".", with: "")
    }

    /// "Cumartesi · 20:30" (bugün/yarın için "Bugün · 20:30").
    func whenText(for plan: Plan) -> String {
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: Date()),
            to: calendar.startOfDay(for: plan.date)
        ).day ?? 0
        let dayText: String
        switch days {
        case ...0: dayText = "Bugün"
        case 1: dayText = "Yarın"
        default: dayText = Self.weekdayFormatter.string(from: plan.date)
        }
        return "\(dayText) · \(Self.timeFormatter.string(from: plan.date))"
    }

    func authorInitials(for plan: Plan) -> String {
        (UserProfile(rawValue: plan.authorKey) ?? .orhun).initials
    }
}
