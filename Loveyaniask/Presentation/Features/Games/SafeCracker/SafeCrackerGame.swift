//
//  SafeCrackerGame.swift
//  Loveyaniask
//
//  "Kasa Kırıcı" — ikiniz de birer gizli sayı belirlersiniz, sonra sırayla
//  karşınızdakinin sayısını tahmin edersiniz. Tahminler ikinize de görünür.
//  Her tahminde: yeşil = doğru rakam doğru yerde, sarı = rakam var, yeri yanlış.
//
//  Kurallar:
//  - Hane sayısını daveti gönderen seçer (4-10). Aynı rakam tekrar edebilir.
//  - Başta şifre belirleme süresi var; ikiniz de kilitleyince beklemeden başlar.
//    Süre biterse şifresi olmayana rastgele şifre verilir.
//  - Önce daveti gönderen tahmin eder; her tahmin 20 sn. Süre dolarsa sıra geçer.
//  - Hak sınırı yok; karşısındakinin sayısını ilk bulan kazanır.
//
//  Şifreler kilitlenince rakibin telefonuna da gider (ekranda gösterilmez);
//  böylece iki telefon da her tahminin sonucunu anında aynı hesaplar.
//  Sıra zamanlaması: her hamle kaç ms sürdüğünü taşır, iki telefon aynı saati
//  hesaplar. Süre aşımına sıradakinin telefonu karar verir ("pas" gönderir).
//

import SwiftUI
import Observation

enum SafeCrackerGame: GameModule {
    static let key = "safe-cracker"

    static func makeController(session: GameSession) -> GameController {
        SafeCrackerController(session: session)
    }
}

/// Kilitlenen şifre (rakibe gider, ekranında gösterilmez).
nonisolated struct SafeSecret: Codable, Sendable, Equatable {
    let s: String
    /// Maç başından kaç ms sonra kilitlendi.
    let ms: Int
}

/// Bir hamle: tahmin ya da süre dolduğu için pas (g = nil).
nonisolated struct SafeMove: Codable, Sendable, Equatable {
    let k: Int
    let g: String?
    /// Sıranın başından kaç ms sonra.
    let ms: Int
}

// MARK: - Oyun mantığı

@Observable
final class SafeCrackerController: GameController {
    static let defaultDigits = 5
    static let digitRange = 4...10
    static let turnTime: TimeInterval = 20
    /// Şifreler kilitlendikten sonra ilk tahmine kadar kısa ara.
    static let playLeadIn: TimeInterval = 0.8

    static func setupTime(digits: Int) -> TimeInterval {
        TimeInterval(15 + digits)
    }

    enum Stage: Equatable {
        case setup
        case play
        case decided
    }

    struct Move: Identifiable, Equatable {
        let k: Int
        let by: UserProfile
        /// nil = pas (süre doldu).
        let guess: [Int]?
        let green: Int
        let yellow: Int
        let ms: Int
        var id: Int { k }
    }

    let me: UserProfile
    let opponent: UserProfile
    let digits: Int
    let firstPlayer: UserProfile

    private(set) var stage: Stage = .setup
    private(set) var mySecret: [Int]?
    private(set) var opponentSecret: [Int]?
    private(set) var entry: [Int] = []
    private(set) var moves: [Move] = []
    private(set) var winner: UserProfile?
    /// Şu an rakam girilebilir mi (döngü günceller).
    private(set) var canType = false

    @ObservationIgnored private weak var session: GameSession?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var secretMs: [UserProfile: Int] = [:]
    @ObservationIgnored private var passSentFor: Int?
    private let fallbackStart: Date

    init(session: GameSession) {
        self.session = session
        self.me = session.me
        self.opponent = session.opponent
        self.fallbackStart = session.localStartDate
        let requested = session.match.option("digits") ?? SafeCrackerController.defaultDigits
        self.digits = min(max(requested, SafeCrackerController.digitRange.lowerBound), SafeCrackerController.digitRange.upperBound)
        self.firstPlayer = session.match.inviter

        let opponent = self.opponent
        session.on("secret", as: SafeSecret.self) { [weak self] secret in
            self?.receiveSecret(secret, from: opponent)
        }
        session.on("move", as: SafeMove.self) { [weak self] move in
            self?.receiveMove(move, from: opponent)
        }
        tasks.append(Task { [weak self] in await self?.runLoop() })
    }

    deinit {
        tasks.forEach { $0.cancel() }
    }

    // MARK: GameController

    func makeView() -> AnyView {
        AnyView(SafeCrackerView(controller: self))
    }

    var currentScores: [UserProfile: Int] {
        [me: bestGreen(of: me), opponent: bestGreen(of: opponent)]
    }

    /// Bir oyuncunun en iyi tahmindeki yeşil sayısı (sonuç ekranındaki puan).
    func bestGreen(of user: UserProfile) -> Int {
        moves.filter { $0.by == user }.map(\.green).max() ?? 0
    }

    func guessCount(of user: UserProfile) -> Int {
        moves.filter { $0.by == user && $0.guess != nil }.count
    }

    // MARK: Saat

    var startDate: Date { session?.localStartDate ?? fallbackStart }
    var setupDeadline: Date { startDate.addingTimeInterval(Self.setupTime(digits: digits)) }

    /// İki şifre de kilitlendiyse ilk tahminin başladığı an.
    var playStart: Date? {
        guard let a = secretMs[me], let b = secretMs[opponent] else { return nil }
        return startDate.addingTimeInterval(Double(max(a, b)) / 1000 + Self.playLeadIn)
    }

    var turn: Int { moves.count }

    func player(forTurn k: Int) -> UserProfile {
        k % 2 == 0 ? firstPlayer : firstPlayer.partner
    }

    var mover: UserProfile { player(forTurn: turn) }
    var isMyTurn: Bool { stage == .play && mover == me }

    func turnStart() -> Date? {
        guard let playStart else { return nil }
        let total = moves.reduce(0) { $0 + $1.ms }
        return playStart.addingTimeInterval(Double(total) / 1000)
    }

    /// Şifre belirleme ya da sıradaki tahmin için kalan süre.
    func remaining(at date: Date) -> TimeInterval {
        switch stage {
        case .setup:
            return max(0, setupDeadline.timeIntervalSince(date))
        case .play:
            guard let start = turnStart() else { return Self.turnTime }
            return max(0, min(Self.turnTime, Self.turnTime - date.timeIntervalSince(start)))
        case .decided:
            return 0
        }
    }

    // MARK: Puanlama

    /// (yeşil, sarı) — tekrar eden rakamlar doğru sayılır.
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

    private static func parse(_ text: String, length: Int) -> [Int]? {
        let values = text.compactMap { $0.wholeNumberValue }
        guard values.count == length, text.count == length else { return nil }
        return values
    }

    // MARK: Giriş

    func type(_ digit: Int) {
        guard canType, entry.count < digits, (0...9).contains(digit) else { return }
        entry.append(digit)
    }

    func deleteLast() {
        guard canType, !entry.isEmpty else { return }
        entry.removeLast()
    }

    /// Kurulumda şifreyi kilitler, oyunda tahmini gönderir.
    func submit() {
        guard canType, entry.count == digits else { return }
        switch stage {
        case .setup:
            lockSecret(entry, at: Date())
        case .play:
            sendGuess(entry, at: Date())
        case .decided:
            break
        }
        entry = []
        refresh(Date())
    }

    private func lockSecret(_ secret: [Int], at now: Date) {
        guard mySecret == nil else { return }
        let ms = min(max(0, Int((now.timeIntervalSince(startDate) * 1000).rounded())),
                     Int(Self.setupTime(digits: digits) * 1000))
        mySecret = secret
        secretMs[me] = ms
        session?.send("secret", SafeSecret(s: secret.map(String.init).joined(), ms: ms))
    }

    private func sendGuess(_ guess: [Int], at now: Date) {
        guard isMyTurn, let target = opponentSecret, let start = turnStart() else { return }
        let elapsed = now.timeIntervalSince(start)
        guard elapsed >= 0, elapsed < Self.turnTime else { return }
        let ms = min(Int((elapsed * 1000).rounded()), Int(Self.turnTime * 1000))
        let k = turn
        record(Move(k: k, by: me, guess: guess, green: 0, yellow: 0, ms: ms), target: target)
        session?.send("move", SafeMove(k: k, g: guess.map(String.init).joined(), ms: ms))
    }

    private func receiveSecret(_ secret: SafeSecret, from user: UserProfile) {
        guard opponentSecret == nil, let value = Self.parse(secret.s, length: digits) else { return }
        opponentSecret = value
        secretMs[user] = min(max(0, secret.ms), Int(Self.setupTime(digits: digits) * 1000))
        refresh(Date())
    }

    private func receiveMove(_ move: SafeMove, from user: UserProfile) {
        guard stage != .decided, move.k == turn, player(forTurn: move.k) == user, let target = mySecret else { return }
        let ms = min(max(0, move.ms), Int(Self.turnTime * 1000))
        let guess = move.g.flatMap { Self.parse($0, length: digits) }
        record(Move(k: move.k, by: user, guess: guess, green: 0, yellow: 0, ms: ms), target: target)
    }

    /// Hamleyi sonucuyla kaydeder; şifre bulunduysa maç biter.
    private func record(_ move: Move, target: [Int]) {
        guard let guess = move.guess else {
            moves.append(move)
            refresh(Date())
            return
        }
        let result = Self.score(guess, against: target)
        moves.append(Move(k: move.k, by: move.by, guess: guess, green: result.green, yellow: result.yellow, ms: move.ms))
        if result.green == digits {
            decide(winner: move.by)
        } else {
            refresh(Date())
        }
    }

    // MARK: Döngü

    private func runLoop() async {
        while !Task.isCancelled {
            tick(Date())
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private func tick(_ now: Date) {
        guard let session, session.phase == .playing, stage != .decided else { return }
        // Şifre süresi bitti, kilitlenmedi → rastgele şifre.
        if mySecret == nil, now >= setupDeadline {
            lockSecret((0..<digits).map { _ in Int.random(in: 0...9) }, at: now)
            entry = []
        }
        // Sıra bendeyken süre doldu → pas.
        if stage == .play, mover == me, let start = turnStart(),
           now.timeIntervalSince(start) >= Self.turnTime, passSentFor != turn {
            passSentFor = turn
            let k = turn
            let ms = Int(Self.turnTime * 1000)
            entry = []
            moves.append(Move(k: k, by: me, guess: nil, green: 0, yellow: 0, ms: ms))
            session.send("move", SafeMove(k: k, g: nil, ms: ms))
        }
        refresh(now)
    }

    private func refresh(_ now: Date) {
        guard stage != .decided else {
            if canType { canType = false }
            return
        }
        let next: Stage = (playStart.map { now >= $0 } ?? false) ? .play : .setup
        if next != stage {
            stage = next
            entry = []
        }
        let open: Bool
        switch stage {
        case .setup:
            open = mySecret == nil && now >= startDate && now < setupDeadline
        case .play:
            open = isMyTurn && remaining(at: now) > 0
        case .decided:
            open = false
        }
        if open != canType { canType = open }
    }

    private func decide(winner: UserProfile) {
        guard stage != .decided else { return }
        self.winner = winner
        stage = .decided
        canType = false
        entry = []
        guard let session else { return }
        let grace: TimeInterval = me == session.match.inviter ? 0.6 : 3
        tasks.append(Task { [weak self] in
            try? await Task.sleep(for: .seconds(grace))
            self?.finishNow()
        })
    }

    private func finishNow() {
        guard let session, session.phase == .playing, let winner else { return }
        session.finish(
            scores: currentScores,
            winner: winner,
            details: [
                "digits": Double(digits),
                "\(me.rawValue)_guesses": Double(guessCount(of: me)),
                "\(opponent.rawValue)_guesses": Double(guessCount(of: opponent))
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

    /// Hane sayısına göre kutu genişliği (10 haneye kadar tek satıra sığsın).
    static func slotWidth(_ digits: Int) -> CGFloat {
        switch digits {
        case ...5: return 50
        case 6: return 44
        case 7: return 40
        case 8: return 35
        default: return 30
        }
    }
}

struct SafeCrackerView: View {
    let controller: SafeCrackerController

    var body: some View {
        VStack(spacing: 14) {
            SafeHeader(controller: controller)
            SafeTurnBanner(controller: controller)
            if controller.stage == .setup {
                SafeSetupPanel(controller: controller)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                SafeMoveList(controller: controller)
                    .transition(.opacity)
            }
            SafeEntrySlots(controller: controller)
            SafeKeypad(controller: controller)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .animation(.spring(response: 0.45, dampingFraction: 0.82), value: controller.stage)
        .overlay {
            if controller.stage == .decided {
                SafeDoneView(controller: controller)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .sensoryFeedback(trigger: controller.moves.count) { _, _ in
            guard let last = controller.moves.last else { return nil }
            if last.green == controller.digits { return .success }
            return last.by == controller.me ? .impact(weight: .medium) : .impact(weight: .light)
        }
        .sensoryFeedback(trigger: controller.isMyTurn) { _, mine in
            mine ? .impact(weight: .heavy) : nil
        }
        .sensoryFeedback(.success, trigger: controller.mySecret != nil)
    }
}

// MARK: Üst kısım

private struct SafeHeader: View {
    let controller: SafeCrackerController

    var body: some View {
        HStack(spacing: 10) {
            chip(controller.me)
            Spacer(minLength: 0)
            Text("\(controller.digits) HANE")
                .font(.system(size: 12, weight: .heavy))
                .tracking(1.2)
                .foregroundStyle(AppColors.textSecondary)
            Spacer(minLength: 0)
            chip(controller.opponent)
        }
    }

    private func chip(_ user: UserProfile) -> some View {
        let best = controller.bestGreen(of: user)
        let active = controller.stage == .play && controller.mover == user
        return HStack(spacing: 8) {
            Text(user.initials)
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(AppColors.ink)
                .frame(width: 30, height: 30)
                .background(Circle().fill(SafeStyle.tint(user)))
            Circle()
                .fill(SafeStyle.green)
                .frame(width: 10, height: 10)
            Text("\(best)")
                .font(.system(size: 18, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(AppColors.textPrimary)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.4, dampingFraction: 0.7), value: best)
        }
        .padding(.leading, 5)
        .padding(.trailing, 14)
        .padding(.vertical, 5)
        .glassEffect(.regular, in: Capsule())
        .overlay(Capsule().strokeBorder(SafeStyle.tint(user), lineWidth: active ? 2 : 0))
        .scaleEffect(active ? 1.05 : 1)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: active)
    }
}

/// Kimin sırası + süre çubuğu.
private struct SafeTurnBanner: View {
    let controller: SafeCrackerController

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15)) { context in
            let left = controller.remaining(at: context.date)
            let total = controller.stage == .setup
                ? SafeCrackerController.setupTime(digits: controller.digits)
                : SafeCrackerController.turnTime
            let urgent = left <= 5
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    title
                    Spacer(minLength: 0)
                    Text("\(Int(left.rounded(.up)))")
                        .font(.system(size: 17, weight: .heavy))
                        .monospacedDigit()
                        .foregroundStyle(urgent ? AppColors.coral : AppColors.textSecondary)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: Int(left.rounded(.up)))
                }
                GeometryReader { geo in
                    Capsule()
                        .fill(AppColors.textPrimary.opacity(0.1))
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(urgent ? AnyShapeStyle(AppColors.coral) : AnyShapeStyle(AppColors.sunsetGradient))
                                .frame(width: geo.size.width * max(0, min(1, left / total)))
                        }
                }
                .frame(height: 6)
            }
        }
    }

    @ViewBuilder
    private var title: some View {
        Group {
            switch controller.stage {
            case .setup:
                if controller.mySecret == nil {
                    Label("Şifreni belirle", systemImage: "lock.fill")
                } else {
                    HStack(spacing: 6) {
                        WaitingDots()
                        Text("\(controller.opponent.firstName) şifresini belirliyor")
                    }
                }
            case .play:
                if controller.isMyTurn {
                    Label("Sıra sende", systemImage: "hand.point.right.fill")
                } else {
                    HStack(spacing: 6) {
                        WaitingDots()
                        Text("\(controller.mover.firstName) tahmin ediyor")
                    }
                }
            case .decided:
                EmptyView()
            }
        }
        .font(.system(size: 17, weight: .heavy))
        .foregroundStyle(AppColors.textPrimary)
        .id("\(controller.stage)-\(controller.turn)-\(controller.mySecret != nil)")
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

// MARK: Kurulum

private struct SafeSetupPanel: View {
    let controller: SafeCrackerController

    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [SafeStyle.metalTop, SafeStyle.metalBottom], startPoint: .top, endPoint: .bottom))
                    .frame(width: 120, height: 120)
                    .overlay(Circle().strokeBorder(AppColors.apricot.opacity(0.6), lineWidth: 3))
                    .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
                Image(systemName: controller.mySecret == nil ? "lock.open.fill" : "lock.fill")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(controller.mySecret == nil ? AppColors.apricot : SafeStyle.green)
                    .contentTransition(.symbolEffect(.replace))
            }
            if let secret = controller.mySecret {
                Text("Şifren: \(secret.map(String.init).joined())")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppColors.textPrimary)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Text("\(controller.opponent.firstName) bu sayıyı bulmaya çalışacak")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppColors.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
        .animation(.spring(response: 0.45, dampingFraction: 0.7), value: controller.mySecret != nil)
    }
}

// MARK: Hamleler

private struct SafeMoveList: View {
    let controller: SafeCrackerController

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    if let secret = controller.mySecret {
                        Text("Senin şifren: \(secret.map(String.init).joined())")
                            .font(.system(size: 12, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(AppColors.textTertiary)
                            .padding(.bottom, 4)
                    }
                    ForEach(controller.moves) { move in
                        row(move)
                            .id(move.k)
                            .transition(.asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .opacity
                            ))
                    }
                }
                .padding(.vertical, 4)
                .animation(.spring(response: 0.4, dampingFraction: 0.78), value: controller.moves.count)
            }
            .scrollIndicators(.hidden)
            .onChange(of: controller.moves.count) { _, _ in
                guard let last = controller.moves.last else { return }
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                    proxy.scrollTo(last.k, anchor: .bottom)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func row(_ move: SafeCrackerController.Move) -> some View {
        let mine = move.by == controller.me
        let solved = move.green == controller.digits
        return HStack {
            if mine { Spacer(minLength: 24) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 6) {
                Text(mine ? "Sen" : move.by.firstName)
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(SafeStyle.tint(move.by))
                if let guess = move.guess {
                    HStack(spacing: 10) {
                        Text(guess.map(String.init).joined())
                            .font(.system(size: 22, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .tracking(2)
                            .foregroundStyle(AppColors.textPrimary)
                        badge(move.green, SafeStyle.green)
                        badge(move.yellow, SafeStyle.yellow)
                    }
                } else {
                    Text("Süre doldu, pas")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppColors.textTertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(mine ? SafeStyle.tint(move.by).opacity(0.18) : AppColors.glassFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(solved ? SafeStyle.green : AppColors.glassStroke, lineWidth: solved ? 2 : 1)
            )
            if !mine { Spacer(minLength: 24) }
        }
        .accessibilityElement(children: .combine)
    }

    private func badge(_ value: Int, _ color: Color) -> some View {
        Text("\(value)")
            .font(.system(size: 14, weight: .heavy))
            .monospacedDigit()
            .foregroundStyle(AppColors.ink)
            .frame(width: 26, height: 26)
            .background(Circle().fill(color.opacity(value == 0 ? 0.35 : 1)))
    }
}

// MARK: Giriş kutuları

private struct SafeEntrySlots: View {
    let controller: SafeCrackerController

    var body: some View {
        let width = SafeStyle.slotWidth(controller.digits)
        let entry = controller.entry
        HStack(spacing: 6) {
            ForEach(0..<controller.digits, id: \.self) { i in
                let digit: Int? = i < entry.count ? entry[i] : nil
                let isCursor = controller.canType && i == entry.count
                Text(digit.map { "\($0)" } ?? "")
                    .font(.system(size: width * 0.62, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppColors.ink)
                    .frame(width: width, height: width * 1.2)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(digit == nil ? AnyShapeStyle(AppColors.textPrimary.opacity(0.07)) : AnyShapeStyle(AppColors.paper))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(isCursor ? AppColors.apricot : AppColors.glassStroke, lineWidth: isCursor ? 2 : 1)
                    )
                    .scaleEffect(digit == nil ? 0.94 : 1)
                    .animation(.spring(response: 0.22, dampingFraction: 0.6), value: digit)
            }
        }
        .opacity(controller.canType ? 1 : 0.5)
    }
}

// MARK: Tuş takımı

private struct SafeKeypad: View {
    let controller: SafeCrackerController

    var body: some View {
        let enabled = controller.canType
        let full = controller.entry.count >= controller.digits
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow { digit(1, enabled && !full); digit(2, enabled && !full); digit(3, enabled && !full) }
            GridRow { digit(4, enabled && !full); digit(5, enabled && !full); digit(6, enabled && !full) }
            GridRow { digit(7, enabled && !full); digit(8, enabled && !full); digit(9, enabled && !full) }
            GridRow {
                key("delete.left.fill", enabled: enabled && !controller.entry.isEmpty) {
                    controller.deleteLast()
                }
                digit(0, enabled && !full)
                submitKey(ready: enabled && full)
            }
        }
        .opacity(enabled ? 1 : 0.45)
        .animation(.easeOut(duration: 0.2), value: enabled)
        .sensoryFeedback(.selection, trigger: controller.entry)
    }

    private func digit(_ value: Int, _ active: Bool) -> some View {
        Text("\(value)")
            .font(.system(size: 26, weight: .bold, design: .rounded))
            .foregroundStyle(AppColors.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .instantPress(enabled: active, scale: 0.9) { controller.type(value) }
    }

    private func key(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(AppColors.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .instantPress(enabled: enabled, scale: 0.9, action: action)
    }

    private func submitKey(ready: Bool) -> some View {
        Image(systemName: controller.stage == .setup ? "lock.fill" : "key.fill")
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
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: ready)
            .instantPress(enabled: ready, scale: 0.92) { controller.submit() }
    }
}

// MARK: - Bitiş

private struct SafeDoneView: View {
    let controller: SafeCrackerController

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.open.fill")
                .font(.system(size: 48, weight: .bold))
                .foregroundStyle(SafeStyle.green)
            if let winner = controller.winner {
                Text(winner == controller.me ? "Kasayı açtın!" : "\(winner.firstName) kasayı açtı")
                    .font(.system(size: 26, weight: .heavy))
                    .foregroundStyle(AppColors.textPrimary)
            }
            HStack(spacing: 18) {
                secretCard(controller.me, controller.mySecret)
                secretCard(controller.opponent, controller.opponentSecret)
            }
            HStack(spacing: 8) {
                ProgressView().tint(AppColors.apricot)
                Text("Sonuçlar yazılıyor…")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColors.plum.opacity(0.9))
    }

    private func secretCard(_ user: UserProfile, _ secret: [Int]?) -> some View {
        VStack(spacing: 6) {
            Text(user == controller.me ? "Senin şifren" : "\(user.genitiveName) şifresi")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(SafeStyle.tint(user))
            Text(secret.map { $0.map(String.init).joined() } ?? "—")
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AppColors.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AppColors.paper))
            Text("\(controller.guessCount(of: user)) tahmin")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppColors.textSecondary)
        }
    }
}
