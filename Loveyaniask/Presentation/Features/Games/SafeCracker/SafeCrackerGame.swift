//
//  SafeCrackerGame.swift
//  Loveyaniask
//
//  "Kasa Kırıcı" — kasanın 4 haneli gizli şifresi (birbirinden farklı rakamlar)
//  iki telefonda aynıdır (maçın tohumundan). Her tahminden sonra:
//  yeşil = doğru rakam doğru yerde, sarı = rakam var ama yeri yanlış.
//
//  Kurallar:
//  - 10 tahmin hakkı, toplam 3 dakika (sunucu saatinden, iki telefonda aynı).
//  - Şifreyi açan, açamayanı yener. İkisi de açarsa daha az tahmin kazanır;
//    eşitse daha erken açan. İkisi de açamazsa berabere.
//  - Biri açtığında diğeri artık onu geçemiyorsa maç hemen biter.
//
//  Kanaldan rakibe sadece tahminin sonucu gider (rakamlar gitmez).
//  Önce davet eden, birkaç sn sonra yedek olarak diğeri sonucu yazar.
//

import SwiftUI
import Observation

enum SafeCrackerGame: GameModule {
    static let key = "safe-cracker"

    static func makeController(session: GameSession) -> GameController {
        SafeCrackerController(session: session)
    }
}

/// Bir tahminin sonucu (kanaldan rakibe gider; rakamlar gitmez).
nonisolated struct SafeGuessReport: Codable, Sendable, Equatable {
    /// Kaçıncı tahmin (1'den).
    let n: Int
    let g: Int
    let y: Int
    /// Başlangıçtan kaç ms sonra.
    let ms: Int
}

// MARK: - Oyun mantığı

@Observable
final class SafeCrackerController: GameController {
    static let codeLength = 4
    static let maxGuesses = 10
    static let timeLimit: TimeInterval = 180
    /// Süre bitiminden sonra geç gelen tahminler için bekleme.
    static let settleTime: TimeInterval = 1.5

    struct Guess: Identifiable, Equatable {
        let n: Int
        /// Sadece kendi tahminlerimizde dolu.
        let digits: [Int]?
        let green: Int
        let yellow: Int
        let ms: Int

        var id: Int { n }
        var solved: Bool { green == SafeCrackerController.codeLength }
    }

    struct Standing: Equatable {
        var count = 0
        var solved = false
        /// Son tahminin (açtıysa açtığı anın) süresi.
        var ms = 0
        var done = false
    }

    let me: UserProfile
    let opponent: UserProfile
    let secret: [Int]

    private(set) var entry: [Int] = []
    private(set) var guesses: [UserProfile: [Guess]] = [:]
    /// Süre doldu ve geç tahminler için beklendi.
    private(set) var timeUp = false
    private(set) var winner: UserProfile?
    private(set) var isDecided = false

    @ObservationIgnored private weak var session: GameSession?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    private let fallbackStart: Date

    init(session: GameSession) {
        self.session = session
        self.me = session.me
        self.opponent = session.opponent
        self.secret = SafeCrackerController.makeSecret(session.makeRandom(stream: 2))
        self.fallbackStart = session.localStartDate
        guesses = [session.me: [], session.opponent: []]

        let opponent = self.opponent
        session.on("guess", as: SafeGuessReport.self) { [weak self] report in
            self?.record(report, by: opponent)
        }
        tasks.append(Task { [weak self] in await self?.runLoop() })
    }

    deinit {
        tasks.forEach { $0.cancel() }
    }

    private static func makeSecret(_ seed: SeededRandom) -> [Int] {
        var rng = seed
        var digits = Array(0...9)
        for i in stride(from: digits.count - 1, to: 0, by: -1) {
            let j = Int(rng.next() % UInt64(i + 1))
            digits.swapAt(i, j)
        }
        return Array(digits.prefix(codeLength))
    }

    /// (yeşil, sarı)
    static func score(_ guess: [Int], against secret: [Int]) -> (green: Int, yellow: Int) {
        var green = 0
        var guessCounts = [Int](repeating: 0, count: 10)
        var secretCounts = [Int](repeating: 0, count: 10)
        for i in 0..<min(guess.count, secret.count) {
            if guess[i] == secret[i] {
                green += 1
            } else {
                guessCounts[guess[i]] += 1
                secretCounts[secret[i]] += 1
            }
        }
        let yellow = (0..<10).reduce(0) { $0 + min(guessCounts[$1], secretCounts[$1]) }
        return (green, yellow)
    }

    // MARK: GameController

    func makeView() -> AnyView {
        AnyView(SafeCrackerView(controller: self))
    }

    var currentScores: [UserProfile: Int] {
        [me: points(of: me), opponent: points(of: opponent)]
    }

    /// Sonuç ekranındaki puan: açtıysa 11 − tahmin sayısı, açamadıysa 0.
    func points(of user: UserProfile) -> Int {
        let current = standing(user)
        return current.solved ? Self.maxGuesses + 1 - current.count : 0
    }

    // MARK: Zaman

    var startDate: Date { session?.localStartDate ?? fallbackStart }
    var deadline: Date { startDate.addingTimeInterval(Self.timeLimit) }

    func remaining(at date: Date) -> TimeInterval {
        max(0, min(Self.timeLimit, deadline.timeIntervalSince(date)))
    }

    // MARK: Durum

    func list(_ user: UserProfile) -> [Guess] {
        guesses[user] ?? []
    }

    func standing(_ user: UserProfile) -> Standing {
        let items = list(user)
        let solved = items.last?.solved ?? false
        return Standing(
            count: items.count,
            solved: solved,
            ms: items.last?.ms ?? 0,
            done: solved || items.count >= Self.maxGuesses || timeUp
        )
    }

    func canInput(at date: Date) -> Bool {
        let mine = standing(me)
        return !isDecided && !mine.solved && mine.count < Self.maxGuesses && date < deadline && date >= startDate
    }

    // MARK: Giriş

    func type(_ digit: Int) {
        guard canInput(at: Date()), entry.count < Self.codeLength, !entry.contains(digit), (0...9).contains(digit) else { return }
        entry.append(digit)
    }

    func deleteLast() {
        guard !entry.isEmpty else { return }
        entry.removeLast()
    }

    func submit() {
        let now = Date()
        guard canInput(at: now), entry.count == Self.codeLength else { return }
        let result = Self.score(entry, against: secret)
        let ms = min(max(0, Int((now.timeIntervalSince(startDate) * 1000).rounded())), Int(Self.timeLimit * 1000))
        let n = list(me).count + 1
        guesses[me, default: []].append(Guess(n: n, digits: entry, green: result.green, yellow: result.yellow, ms: ms))
        entry = []
        session?.send("guess", SafeGuessReport(n: n, g: result.green, y: result.yellow, ms: ms))
        decideIfPossible()
    }

    private func record(_ report: SafeGuessReport, by user: UserProfile) {
        let current = list(user)
        guard report.n == current.count + 1,
              report.n <= Self.maxGuesses,
              current.last?.solved != true,
              (0...Self.codeLength).contains(report.g),
              (0...Self.codeLength).contains(report.y),
              report.g + report.y <= Self.codeLength
        else { return }
        let ms = min(max(0, report.ms), Int(Self.timeLimit * 1000))
        guesses[user, default: []].append(Guess(n: report.n, digits: nil, green: report.g, yellow: report.y, ms: ms))
        decideIfPossible()
    }

    // MARK: Akış + sonuç

    private func runLoop() async {
        while !Task.isCancelled {
            if !timeUp, Date() >= deadline.addingTimeInterval(Self.settleTime) {
                timeUp = true
                decideIfPossible()
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func decideIfPossible() {
        guard !isDecided else { return }
        let a = standing(me)
        let b = standing(opponent)
        let result: UserProfile??
        if a.solved && !b.solved && (b.done || b.count >= a.count) {
            result = .some(me)
        } else if b.solved && !a.solved && (a.done || a.count >= b.count) {
            result = .some(opponent)
        } else if a.done && b.done {
            if a.solved && b.solved {
                if a.count != b.count {
                    result = .some(a.count < b.count ? me : opponent)
                } else if a.ms != b.ms {
                    result = .some(a.ms < b.ms ? me : opponent)
                } else {
                    result = .some(nil)
                }
            } else {
                result = .some(nil)
            }
        } else {
            result = nil
        }
        guard let decided = result else { return }
        winner = decided
        isDecided = true
        entry = []
        scheduleFinish()
    }

    private func scheduleFinish() {
        guard let session else { return }
        let grace: TimeInterval = me == session.match.inviter ? 0.6 : 5
        tasks.append(Task { [weak self] in
            try? await Task.sleep(for: .seconds(grace))
            self?.finishNow()
        })
    }

    private func finishNow() {
        guard let session, session.phase == .playing, isDecided else { return }
        let a = standing(me)
        let b = standing(opponent)
        session.finish(
            scores: [me: points(of: me), opponent: points(of: opponent)],
            winner: winner,
            details: [
                "\(me.rawValue)_guesses": Double(a.count),
                "\(opponent.rawValue)_guesses": Double(b.count),
                "\(me.rawValue)_ms": Double(a.ms),
                "\(opponent.rawValue)_ms": Double(b.ms)
            ]
        )
    }
}

// MARK: - Ekran

private enum SafeStyle {
    static let green = Color(hex: "5CC98A")
    static let yellow = Color(hex: "FFC94D")
    static let metalTop = Color(hex: "3A2A42")
    static let metalBottom = Color(hex: "1E1424")

    static func tint(_ user: UserProfile) -> Color {
        user == .sevval ? AppColors.lilac : AppColors.peach
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct SafeCrackerView: View {
    let controller: SafeCrackerController

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 10)) { context in
            let now = context.date
            VStack(spacing: 14) {
                SafeHeader(controller: controller, now: now)
                SafeVault(controller: controller, now: now)
                SafeHistory(controller: controller)
                SafeOpponentStrip(controller: controller)
                SafeKeypad(controller: controller, enabled: controller.canInput(at: now))
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 18)
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: controller.isDecided)
        .sensoryFeedback(trigger: controller.list(controller.me).count) { _, _ in
            guard let last = controller.list(controller.me).last else { return nil }
            return last.solved ? .success : .impact(weight: .medium)
        }
        .overlay {
            if controller.isDecided {
                SafeDoneView(controller: controller)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
    }
}

// MARK: Üst kısım

private struct SafeHeader: View {
    let controller: SafeCrackerController
    let now: Date

    var body: some View {
        let left = controller.remaining(at: now)
        let urgent = left <= 30
        HStack(spacing: 10) {
            chip(controller.me)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Image(systemName: "timer")
                Text(SafeStyle.clock(left))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: Int(left.rounded(.up)))
            }
            .font(.system(size: 17, weight: .heavy))
            .foregroundStyle(urgent ? AppColors.coral : AppColors.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: Capsule())
            Spacer(minLength: 0)
            chip(controller.opponent)
        }
    }

    private func chip(_ user: UserProfile) -> some View {
        let standing = controller.standing(user)
        return HStack(spacing: 8) {
            Text(user.initials)
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(AppColors.ink)
                .frame(width: 30, height: 30)
                .background(Circle().fill(SafeStyle.tint(user)))
            if standing.solved {
                Image(systemName: "lock.open.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(SafeStyle.green)
                    .transition(.scale.combined(with: .opacity))
            }
            Text("\(standing.count)/\(SafeCrackerController.maxGuesses)")
                .font(.system(size: 15, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(AppColors.textPrimary)
                .contentTransition(.numericText())
        }
        .padding(.leading, 5)
        .padding(.trailing, 12)
        .padding(.vertical, 5)
        .glassEffect(.regular, in: Capsule())
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: standing)
    }
}

// MARK: Kasa kapağı

private struct SafeVault: View {
    let controller: SafeCrackerController
    let now: Date

    private var mine: SafeCrackerController.Standing { controller.standing(controller.me) }
    private var locked: Bool { !mine.solved && !controller.canInput(at: now) && now >= controller.startDate }

    var body: some View {
        HStack(spacing: 16) {
            dial
            VStack(alignment: .leading, spacing: 10) {
                statusLine
                slots
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(LinearGradient(colors: [SafeStyle.metalTop, SafeStyle.metalBottom], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.4), radius: 18, y: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(mine.solved ? SafeStyle.green : AppColors.glassStroke, lineWidth: mine.solved ? 2.5 : 1)
        )
        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: mine.solved)
    }

    /// Kadran: her girilen rakamda döner, açılınca yeşile döner.
    private var dial: some View {
        let turns = Double(controller.entry.count + mine.count * SafeCrackerController.codeLength)
        return ZStack {
            Circle()
                .fill(LinearGradient(colors: [Color(hex: "4A3854"), SafeStyle.metalBottom], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle()
                .strokeBorder(mine.solved ? SafeStyle.green : AppColors.apricot.opacity(0.6), lineWidth: 3)
            ZStack {
                ForEach(0..<12, id: \.self) { i in
                    Capsule()
                        .fill(AppColors.textPrimary.opacity(i % 3 == 0 ? 0.7 : 0.3))
                        .frame(width: 2, height: i % 3 == 0 ? 9 : 5)
                        .offset(y: -28)
                        .rotationEffect(.degrees(Double(i) * 30))
                }
            }
            .rotationEffect(.degrees(turns * 36))
            .animation(.spring(response: 0.5, dampingFraction: 0.6), value: turns)
            Image(systemName: mine.solved ? "lock.open.fill" : "lock.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(mine.solved ? SafeStyle.green : (locked ? AppColors.coral : AppColors.textPrimary))
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: 76, height: 76)
    }

    @ViewBuilder
    private var statusLine: some View {
        let text: String = {
            if mine.solved { return "Açıldı! · \(mine.count) tahmin" }
            if locked { return mine.count >= SafeCrackerController.maxGuesses ? "Hakların bitti" : "Süre doldu" }
            return "\(SafeCrackerController.maxGuesses - mine.count) hak · 4 farklı rakam"
        }()
        Text(text)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(mine.solved ? SafeStyle.green : (locked ? AppColors.coral : AppColors.textSecondary))
            .contentTransition(.opacity)
    }

    private var slots: some View {
        let digits = mine.solved ? (controller.list(controller.me).last?.digits ?? []) : controller.entry
        let active = controller.canInput(at: now)
        return HStack(spacing: 8) {
            ForEach(0..<SafeCrackerController.codeLength, id: \.self) { i in
                let digit = i < digits.count ? digits[i] : nil
                let isCursor = active && i == digits.count
                Text(digit.map { "\($0)" } ?? "")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(mine.solved ? SafeStyle.green : AppColors.textPrimary)
                    .frame(width: 46, height: 56)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(AppColors.textPrimary.opacity(digit == nil ? 0.05 : 0.12))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(isCursor ? AppColors.apricot : AppColors.glassStroke, lineWidth: isCursor ? 2 : 1)
                    )
                    .contentTransition(.numericText())
                    .animation(.spring(response: 0.3, dampingFraction: 0.6), value: digit)
            }
        }
    }
}

// MARK: Tahmin geçmişi

private struct SafeHistory: View {
    let controller: SafeCrackerController

    var body: some View {
        let list = controller.list(controller.me)
        ScrollView {
            VStack(spacing: 8) {
                if list.isEmpty {
                    Text("İlk tahminini gir")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppColors.textTertiary)
                        .padding(.top, 18)
                }
                ForEach(Array(list.reversed())) { guess in
                    row(guess)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.8), value: list.count)
        }
        .scrollIndicators(.hidden)
        .frame(maxHeight: .infinity)
    }

    private func row(_ guess: SafeCrackerController.Guess) -> some View {
        HStack(spacing: 12) {
            Text("\(guess.n)")
                .font(.system(size: 12, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(AppColors.textTertiary)
                .frame(width: 20)
            HStack(spacing: 6) {
                ForEach(Array((guess.digits ?? []).enumerated()), id: \.offset) { _, digit in
                    Text("\(digit)")
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                        .foregroundStyle(AppColors.textPrimary)
                        .frame(width: 26)
                }
            }
            Spacer(minLength: 0)
            SafePegs(green: guess.green, yellow: guess.yellow, size: 12)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(AppColors.glassFill))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(guess.solved ? SafeStyle.green : AppColors.glassStroke, lineWidth: guess.solved ? 2 : 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(guess.n). tahmin, \(guess.green) yeşil, \(guess.yellow) sarı")
    }
}

/// 4 işaret: önce yeşiller, sonra sarılar, kalanı boş.
private struct SafePegs: View {
    let green: Int
    let yellow: Int
    let size: CGFloat

    var body: some View {
        HStack(spacing: size * 0.45) {
            ForEach(0..<SafeCrackerController.codeLength, id: \.self) { i in
                Circle()
                    .fill(color(i))
                    .overlay(Circle().strokeBorder(AppColors.textPrimary.opacity(i < green + yellow ? 0 : 0.25), lineWidth: 1))
                    .frame(width: size, height: size)
            }
        }
    }

    private func color(_ i: Int) -> Color {
        if i < green { return SafeStyle.green }
        if i < green + yellow { return SafeStyle.yellow }
        return .clear
    }
}

// MARK: Rakip şeridi

private struct SafeOpponentStrip: View {
    let controller: SafeCrackerController

    var body: some View {
        let opponent = controller.opponent
        let list = controller.list(opponent)
        HStack(spacing: 10) {
            Text(opponent.firstName)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(SafeStyle.tint(opponent))
            if list.isEmpty {
                HStack(spacing: 6) {
                    WaitingDots()
                    Text("düşünüyor")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppColors.textSecondary)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(list) { guess in
                            SafePegs(green: guess.green, yellow: guess.yellow, size: 7)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(guess.solved ? SafeStyle.green.opacity(0.25) : AppColors.glassFill))
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .animation(.spring(response: 0.4, dampingFraction: 0.7), value: list.count)
                }
                .scrollIndicators(.hidden)
                .defaultScrollAnchor(.trailing)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 30)
    }
}

// MARK: Tuş takımı

private struct SafeKeypad: View {
    let controller: SafeCrackerController
    let enabled: Bool

    var body: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow { digit(1); digit(2); digit(3) }
            GridRow { digit(4); digit(5); digit(6) }
            GridRow { digit(7); digit(8); digit(9) }
            GridRow {
                key(symbol: "delete.left.fill", active: enabled && !controller.entry.isEmpty) {
                    controller.deleteLast()
                }
                digit(0)
                submitKey
            }
        }
        .opacity(enabled ? 1 : 0.4)
        .animation(.easeOut(duration: 0.25), value: enabled)
    }

    private func digit(_ value: Int) -> some View {
        let used = controller.entry.contains(value)
        let active = enabled && !used && controller.entry.count < SafeCrackerController.codeLength
        return Button {
            controller.type(value)
        } label: {
            Text("\(value)")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(AppColors.textPrimary.opacity(used ? 0.3 : 1))
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.92))
        .disabled(!active)
        .sensoryFeedback(.selection, trigger: used)
    }

    private func key(symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(AppColors.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.92))
        .disabled(!active)
    }

    private var submitKey: some View {
        let ready = enabled && controller.entry.count == SafeCrackerController.codeLength
        return Button {
            controller.submit()
        } label: {
            Image(systemName: "key.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(ready ? AppColors.ink : AppColors.textTertiary)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(ready ? AnyShapeStyle(AppColors.sunsetGradient) : AnyShapeStyle(AppColors.glassFill))
                )
                .shadow(color: AppColors.coral.opacity(ready ? 0.45 : 0), radius: 12, y: 6)
                .symbolEffect(.bounce, value: ready)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.92))
        .disabled(!ready)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: ready)
    }
}

// MARK: - Bitiş

private struct SafeDoneView: View {
    let controller: SafeCrackerController

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 8) {
                Text("ŞİFRE")
                    .font(.system(size: 12, weight: .heavy))
                    .tracking(1.5)
                    .foregroundStyle(AppColors.textTertiary)
                HStack(spacing: 8) {
                    ForEach(Array(controller.secret.enumerated()), id: \.offset) { _, digit in
                        Text("\(digit)")
                            .font(.system(size: 34, weight: .heavy, design: .rounded))
                            .foregroundStyle(AppColors.ink)
                            .frame(width: 50, height: 62)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AppColors.paper))
                    }
                }
            }
            HStack(spacing: 28) {
                total(controller.me)
                total(controller.opponent)
            }
            HStack(spacing: 8) {
                ProgressView().tint(AppColors.apricot)
                Text("Sonuçlar yazılıyor…")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
            }
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColors.plum.opacity(0.88))
    }

    private func total(_ user: UserProfile) -> some View {
        let standing = controller.standing(user)
        return VStack(spacing: 4) {
            Image(systemName: standing.solved ? "lock.open.fill" : "lock.fill")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(standing.solved ? SafeStyle.green : AppColors.textTertiary)
            Text(user == controller.me ? "Sen" : user.firstName)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(SafeStyle.tint(user))
            Text(standing.solved
                 ? "\(standing.count) tahmin · \(SafeStyle.clock(Double(standing.ms) / 1000))"
                 : "Açamadı")
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(AppColors.textSecondary)
        }
    }
}
