//
//  EstimateGame.swift
//  Loveyaniask
//
//  "Tahmin Ustası" — ikinize aynı sayısal soru gelir ("Everest kaç metre?").
//  10 soru; her soruda 10 sn tahmin (ikisi de girince beklemeden geçer),
//  ardından cevap + açıklama. Gerçeğe yakın olan 10 puan, eşitse ikisine 5;
//  %1'den yakın tahmin "tam isabet" sayılır, +5 bonus.
//
//  Sorular Supabase'de (estimate_questions); maç başında sunucu 10 soru seçip
//  maça bağlar (3 kolay, 5 orta, 2 zor; önce hiç çıkmamışlar), iki telefon
//  aynı listeyi alır. Zamanlama Doğru mu Yanlış mı ile aynı: başlangıç
//  anından ve kanaldan gelen ms değerlerinden hesaplanır.
//

import SwiftUI
import Observation

enum EstimateGame: GameModule {
    static let key = "estimate"

    static func makeController(session: GameSession) -> GameController {
        EstimateController(session: session)
    }
}

/// Bir tahmin (kanaldan rakibe gider).
nonisolated struct EstimateGuess: Codable, Sendable, Equatable {
    let q: Int
    let v: Double
    let ms: Int
}

// MARK: - Oyun mantığı

@Observable
final class EstimateController: GameController {
    static let questionCount = 10
    static let answerTime: TimeInterval = 10
    static let revealTime: TimeInterval = 6
    static let bothAnsweredPause: TimeInterval = 0.4
    static let winPoints = 10
    static let tiePoints = 5
    static let exactBonus = 5
    /// Gerçek cevaba bu orandan yakınsa tam isabet.
    static let exactTolerance = 0.01

    enum Stage {
        case waiting
        case round(index: Int, remaining: TimeInterval, reveal: Bool)
        case done
    }

    let me: UserProfile
    let opponent: UserProfile

    private(set) var questions: [EstimateQuestion] = []
    private(set) var loaded = false
    private(set) var retrying = false
    private(set) var guesses: [UserProfile: [Int: EstimateGuess]] = [:]

    @ObservationIgnored private weak var session: GameSession?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []

    init(session: GameSession) {
        self.session = session
        self.me = session.me
        self.opponent = session.opponent

        let opponent = self.opponent
        session.on("guess", as: EstimateGuess.self) { [weak self] guess in
            self?.record(guess, by: opponent)
        }
        tasks.append(Task { [weak self] in await self?.load() })
    }

    deinit {
        tasks.forEach { $0.cancel() }
    }

    func makeView() -> AnyView {
        AnyView(EstimateView(controller: self))
    }

    var currentScores: [UserProfile: Int] {
        [me: totalScore(of: me), opponent: totalScore(of: opponent)]
    }

    var rounds: Int { questions.count }

    // MARK: Zaman çizelgesi

    private func answerWindow(_ index: Int) -> TimeInterval {
        guard let a = guesses[me]?[index], let b = guesses[opponent]?[index] else { return Self.answerTime }
        let last = Double(max(a.ms, b.ms)) / 1000
        return min(Self.answerTime, last + Self.bothAnsweredPause)
    }

    func stage(at date: Date) -> Stage {
        guard loaded, rounds > 0, let start = session?.localStartDate else { return .waiting }
        if date < start {
            return .round(index: 0, remaining: Self.answerTime, reveal: false)
        }
        var roundStart = start
        for index in 0..<rounds {
            let window = answerWindow(index)
            let inRound = date.timeIntervalSince(roundStart)
            if inRound < window {
                return .round(index: index, remaining: Self.answerTime - inRound, reveal: false)
            }
            if inRound < window + Self.revealTime {
                return .round(index: index, remaining: 0, reveal: true)
            }
            roundStart = roundStart.addingTimeInterval(window + Self.revealTime)
        }
        return .done
    }

    private func endDate() -> Date? {
        guard let start = session?.localStartDate, rounds > 0 else { return nil }
        let total = (0..<rounds).reduce(0.0) { $0 + answerWindow($1) + Self.revealTime }
        return start.addingTimeInterval(total)
    }

    // MARK: Tahmin

    func submit(_ value: Double) {
        guard value.isFinite,
              case .round(let index, let remaining, false) = stage(at: Date()),
              guesses[me]?[index] == nil else { return }
        let ms = Int(((Self.answerTime - remaining) * 1000).rounded())
        let guess = EstimateGuess(q: index, v: value, ms: ms)
        record(guess, by: me)
        session?.send("guess", guess)
    }

    func guessOf(_ user: UserProfile, question index: Int) -> EstimateGuess? {
        guesses[user]?[index]
    }

    private func record(_ guess: EstimateGuess, by user: UserProfile) {
        guard guess.q >= 0, guess.q < max(rounds, Self.questionCount), guess.v.isFinite,
              guesses[user]?[guess.q] == nil else { return }
        let ms = min(max(guess.ms, 0), Int(Self.answerTime * 1000))
        guesses[user, default: [:]][guess.q] = EstimateGuess(q: guess.q, v: guess.v, ms: ms)
    }

    // MARK: Puan

    /// Gerçek cevaptan oransal uzaklık (0 = tam).
    func error(of user: UserProfile, question index: Int) -> Double? {
        guard index >= 0, index < questions.count, let guess = guesses[user]?[index] else { return nil }
        let answer = questions[index].a
        let scale = max(abs(answer), 1e-9)
        return abs(guess.v - answer) / scale
    }

    func isExact(_ user: UserProfile, question index: Int) -> Bool {
        (error(of: user, question: index) ?? .infinity) <= Self.exactTolerance
    }

    func points(of user: UserProfile, question index: Int) -> Int {
        guard let mine = error(of: user, question: index) else { return 0 }
        let other = user == me ? opponent : me
        let theirs = error(of: other, question: index) ?? .infinity
        var points = 0
        if mine < theirs {
            points = Self.winPoints
        } else if mine == theirs {
            points = Self.tiePoints
        }
        if mine <= Self.exactTolerance { points += Self.exactBonus }
        return points
    }

    func score(of user: UserProfile, firstQuestions count: Int) -> Int {
        let upper = min(count, questions.count)
        guard upper > 0 else { return 0 }
        return (0..<upper).reduce(0) { $0 + points(of: user, question: $1) }
    }

    func totalScore(of user: UserProfile) -> Int {
        score(of: user, firstQuestions: questions.count)
    }

    func roundWins(of user: UserProfile) -> Int {
        let other = user == me ? opponent : me
        return questions.indices.filter {
            (error(of: user, question: $0) ?? .infinity) < (error(of: other, question: $0) ?? .infinity)
        }.count
    }

    // MARK: Yükleme + bitiş

    private func load() async {
        while !Task.isCancelled {
            guard let session, session.phase == .countdown || session.phase == .playing else { return }
            do {
                let list = try await session.loadEstimateQuestions(count: Self.questionCount)
                questions = list
                loaded = true
                retrying = false
                if !list.isEmpty { scheduleFinish() }
                return
            } catch {
                retrying = true
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func scheduleFinish() {
        guard let session else { return }
        let grace: TimeInterval = me == session.match.inviter ? 1.5 : 6
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let end = self.endDate()?.addingTimeInterval(grace) else { return }
                let wait = end.timeIntervalSinceNow
                if wait <= 0 {
                    self.finishNow()
                    return
                }
                try? await Task.sleep(for: .seconds(min(wait, 1)))
            }
        })
    }

    private func finishNow() {
        guard let session, session.phase == .playing else { return }
        let mine = totalScore(of: me)
        let theirs = totalScore(of: opponent)
        let winner: UserProfile? = mine == theirs ? nil : (mine > theirs ? me : opponent)
        session.finish(
            scores: [me: mine, opponent: theirs],
            winner: winner,
            details: [
                "\(me.rawValue)_wins": Double(roundWins(of: me)),
                "\(opponent.rawValue)_wins": Double(roundWins(of: opponent)),
                "questions": Double(rounds)
            ]
        )
    }
}

// MARK: - Sayı biçimi

enum EstimateFormat {
    private static let formatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 2
        return f
    }()

    static func string(_ value: Double) -> String {
        formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// "%12 uzak" gibi kısa uzaklık metni.
    static func distance(_ error: Double) -> String {
        if error <= EstimateController.exactTolerance { return "Tam isabet!" }
        if error >= 10 { return "\(Int((error).rounded())) kat uzak" }
        return "%\(Int((error * 100).rounded())) uzak"
    }
}

// MARK: - Ekran

private enum EstimateColors {
    static let win = Color(hex: "5CC98A")
    static func tint(_ user: UserProfile) -> Color {
        user == .sevval ? AppColors.lilac : AppColors.peach
    }
}

struct EstimateView: View {
    let controller: EstimateController

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let stage = controller.stage(at: context.date)
            Group {
                switch stage {
                case .waiting:
                    VStack(spacing: 16) {
                        ProgressView().tint(AppColors.apricot).scaleEffect(1.3)
                        Text(controller.loaded ? "Soru bulunamadı" : (controller.retrying ? "Sorular yüklenemedi, tekrar deneniyor…" : "Sorular hazırlanıyor…"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppColors.textSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .round(let index, let remaining, let reveal):
                    EstimateRoundView(controller: controller, index: index, remaining: remaining, reveal: reveal)
                        .id(index)
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .move(edge: .leading).combined(with: .opacity)
                        ))
                case .done:
                    VStack(spacing: 18) {
                        ProgressView().tint(AppColors.apricot).scaleEffect(1.3)
                        Text("Sonuçlar yazılıyor…")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(AppColors.textPrimary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .animation(.spring(response: 0.5, dampingFraction: 0.85), value: stageKey(stage))
        }
    }

    private func stageKey(_ stage: EstimateController.Stage) -> Int {
        switch stage {
        case .waiting: return -1
        case .round(let index, _, _): return index
        case .done: return 1000
        }
    }
}

private struct EstimateRoundView: View {
    let controller: EstimateController
    let index: Int
    let remaining: TimeInterval
    let reveal: Bool

    @State private var entry = ""
    @State private var negative = false

    private var question: EstimateQuestion { controller.questions[index] }
    private var me: UserProfile { controller.me }
    private var opponent: UserProfile { controller.opponent }
    private var myGuess: EstimateGuess? { controller.guessOf(me, question: index) }

    var body: some View {
        VStack(spacing: 14) {
            header
            timeBar
            questionCard
            Spacer(minLength: 0)
            if reveal {
                revealRows
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if myGuess != nil {
                lockedView
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            } else {
                entryPanel
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: reveal)
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: myGuess != nil)
        .sensoryFeedback(trigger: reveal) { _, isReveal in
            guard isReveal else { return nil }
            return controller.points(of: me, question: index) > 0 ? .success : .error
        }
    }

    // MARK: Üst

    private var header: some View {
        let shown = reveal ? index + 1 : index
        return HStack(spacing: 10) {
            scoreChip(me, controller.score(of: me, firstQuestions: shown))
            Spacer(minLength: 0)
            Text("\(index + 1) / \(controller.rounds)")
                .font(.system(size: 15, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(AppColors.textSecondary)
            Spacer(minLength: 0)
            scoreChip(opponent, controller.score(of: opponent, firstQuestions: shown))
        }
    }

    private func scoreChip(_ user: UserProfile, _ score: Int) -> some View {
        HStack(spacing: 8) {
            Text(user.initials)
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(AppColors.ink)
                .frame(width: 30, height: 30)
                .background(Circle().fill(EstimateColors.tint(user)))
            Text("\(score)")
                .font(.system(size: 20, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(AppColors.textPrimary)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.4, dampingFraction: 0.7), value: score)
        }
        .padding(.leading, 5)
        .padding(.trailing, 14)
        .padding(.vertical, 5)
        .background(Capsule().fill(AppColors.glassFill))
        .overlay(Capsule().strokeBorder(AppColors.glassStroke, lineWidth: 1))
    }

    private var timeBar: some View {
        let fraction = reveal ? 0 : max(0, min(1, remaining / EstimateController.answerTime))
        let urgent = !reveal && remaining <= 3
        return HStack(spacing: 10) {
            GeometryReader { geo in
                Capsule()
                    .fill(AppColors.textPrimary.opacity(0.1))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(urgent ? AnyShapeStyle(AppColors.coral) : AnyShapeStyle(AppColors.sunsetGradient))
                            .frame(width: geo.size.width * fraction)
                    }
            }
            .frame(height: 8)
            Text(reveal ? "—" : "\(Int(remaining.rounded(.up)))")
                .font(.system(size: 15, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(urgent ? AppColors.coral : AppColors.textSecondary)
                .frame(width: 26, alignment: .trailing)
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy, value: Int(remaining.rounded(.up)))
        }
    }

    // MARK: Soru

    private var questionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text(question.c.uppercased(with: Locale(identifier: "tr_TR")))
                    .tracking(1.2)
                if question.w {
                    Text("· SAÇMA AMA GERÇEK")
                        .tracking(1.2)
                }
            }
            .font(.system(size: 11, weight: .heavy))
            .foregroundStyle(AppColors.inkSoft)

            Text(question.q)
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(AppColors.ink)
                .fixedSize(horizontal: false, vertical: true)

            if reveal {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(EstimateFormat.string(question.a))
                            .font(.system(size: 32, weight: .heavy))
                            .monospacedDigit()
                        Text(question.u)
                            .font(.system(size: 16, weight: .bold))
                    }
                    .foregroundStyle(AppColors.rose)
                    Text(question.e)
                        .font(.system(size: 14))
                        .foregroundStyle(AppColors.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(AppColors.paper)
                .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        )
    }

    // MARK: Giriş

    private var entryValue: Double? {
        guard !entry.isEmpty else { return nil }
        let normalized = entry.replacingOccurrences(of: ",", with: ".")
        guard let v = Double(normalized) else { return nil }
        return negative ? -v : v
    }

    private var entryDisplay: String {
        guard !entry.isEmpty else { return "?" }
        let parts = entry.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
        let whole = Double(String(parts[0])).map { EstimateFormat.string($0.rounded(.down)) } ?? String(parts[0])
        let body = parts.count > 1 ? whole + "," + parts[1] : whole
        return (negative ? "−" : "") + body
    }

    private var entryPanel: some View {
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entryDisplay)
                    .font(.system(size: 38, weight: .heavy))
                    .monospacedDigit()
                    .foregroundStyle(entry.isEmpty ? AppColors.textTertiary : AppColors.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.2), value: entryDisplay)
                Text(question.u)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(AppColors.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)

            HStack(spacing: 8) {
                multiplierKey("bin", zeros: 3)
                multiplierKey("milyon", zeros: 6)
                multiplierKey("milyar", zeros: 9)
            }

            let keys: [[String]] = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["±", "0", ","]]
            ForEach(keys, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { key in
                        padKey(key)
                    }
                }
            }

            HStack(spacing: 8) {
                keyBase(Image(systemName: "delete.left").font(.system(size: 20, weight: .bold)), height: 52)
                    .instantPress(scale: 0.92) { deleteLast() }
                    .frame(width: 90)
                Text("Gönder")
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundStyle(AppColors.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Capsule().fill(AppColors.sunsetGradient))
                    .opacity(entryValue == nil ? 0.4 : 1)
                    .instantPress(enabled: entryValue != nil, scale: 0.95) {
                        if let v = entryValue { controller.submit(v) }
                    }
            }
        }
        .sensoryFeedback(.selection, trigger: entry)
    }

    private func keyBase<Label: View>(_ label: Label, height: CGFloat = 48) -> some View {
        label
            .foregroundStyle(AppColors.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppColors.glassFill))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AppColors.glassStroke, lineWidth: 1))
    }

    private func padKey(_ key: String) -> some View {
        keyBase(Text(key == "±" ? "−" : key).font(.system(size: 24, weight: .bold)))
            .overlay {
                if key == "±" && negative {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(AppColors.apricot, lineWidth: 2)
                }
            }
            .instantPress(scale: 0.9) { press(key) }
    }

    private func multiplierKey(_ title: String, zeros: Int) -> some View {
        keyBase(Text(title).font(.system(size: 15, weight: .bold)), height: 40)
            .instantPress(enabled: !entry.isEmpty && !entry.contains(","), scale: 0.92) {
                appendZeros(zeros)
            }
            .opacity(entry.isEmpty || entry.contains(",") ? 0.4 : 1)
    }

    private func press(_ key: String) {
        switch key {
        case "±":
            negative.toggle()
        case ",":
            guard !entry.contains(",") else { return }
            entry = (entry.isEmpty ? "0" : entry) + ","
        default:
            guard entry.count < 15 else { return }
            if entry == "0" { entry = key } else { entry += key }
        }
    }

    private func appendZeros(_ zeros: Int) {
        guard !entry.isEmpty, entry != "0", entry.count + zeros <= 15 else { return }
        entry += String(repeating: "0", count: zeros)
    }

    private func deleteLast() {
        guard !entry.isEmpty else { return }
        entry.removeLast()
    }

    private var lockedView: some View {
        VStack(spacing: 12) {
            if let myGuess {
                Text("Tahminin")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColors.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(EstimateFormat.string(myGuess.v))
                        .font(.system(size: 34, weight: .heavy))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(question.u)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(AppColors.textSecondary)
                }
                .foregroundStyle(EstimateColors.tint(me))
            }
            HStack(spacing: 8) {
                if controller.guessOf(opponent, question: index) != nil {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(EstimateColors.tint(opponent))
                    Text("\(opponent.firstName) de tahmin etti")
                } else {
                    WaitingDots()
                    Text("\(opponent.firstName) düşünüyor")
                }
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(AppColors.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(AppColors.glassFill))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(AppColors.glassStroke, lineWidth: 1))
    }

    // MARK: Sonuç

    private var revealRows: some View {
        VStack(spacing: 10) {
            resultRow(me)
            resultRow(opponent)
        }
    }

    private func resultRow(_ user: UserProfile) -> some View {
        let guess = controller.guessOf(user, question: index)
        let points = controller.points(of: user, question: index)
        let error = controller.error(of: user, question: index)
        let exact = controller.isExact(user, question: index)
        return HStack(spacing: 12) {
            Text(user.initials)
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(AppColors.ink)
                .frame(width: 34, height: 34)
                .background(Circle().fill(EstimateColors.tint(user)))
            VStack(alignment: .leading, spacing: 2) {
                Text(guess.map { "\(EstimateFormat.string($0.v)) \(question.u)" } ?? "Süre doldu")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let error {
                    Text(EstimateFormat.distance(error))
                        .font(.system(size: 13, weight: exact ? .bold : .regular))
                        .foregroundStyle(exact ? AppColors.apricot : AppColors.textSecondary)
                }
            }
            Spacer(minLength: 0)
            Text(points > 0 ? "+\(points)" : "0")
                .font(.system(size: 22, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(points > 0 ? EstimateColors.win : AppColors.textTertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(AppColors.glassFill))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(points >= EstimateController.winPoints ? EstimateColors.win.opacity(0.7) : AppColors.glassStroke, lineWidth: points >= EstimateController.winPoints ? 1.5 : 1)
        )
    }
}
