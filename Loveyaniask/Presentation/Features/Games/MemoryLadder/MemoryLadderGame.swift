//
//  MemoryLadderGame.swift
//  Loveyaniask
//
//  "Hafıza Merdiveni" — 3×3 karede bir dizi yanıp söner, oyuncu aynı sırayla
//  basar. Her basamakta dizi bir adım uzar. Dizi iki telefonda aynıdır
//  (maçın tohumundan), ikiniz aynı anda kendi hızınızda tırmanırsınız.
//
//  Kurallar:
//  - Yanlış kare ya da 5 sn dokunmamak → düşersin.
//  - Daha çok basamak tamamlayan kazanır; eşitse tamamlanan basamaklardaki
//    toplam tekrar süresi kısa olan kazanır.
//  - Biri düştükten sonra diğeri onun basamağını geçerse maç hemen biter.
//
//  Kanaldan sadece ilerleme gider (tamamlanan basamak, toplam süre, düştü mü).
//  Sonuç iki telefonda aynı verilerle hesaplanır; önce davet eden, birkaç sn
//  sonra yedek olarak diğeri yazar (sunucuda ilk gelen geçerli).
//

import SwiftUI
import Observation

enum MemoryLadderGame: GameModule {
    static let key = "memory-ladder"

    static func makeController(session: GameSession) -> GameController {
        MemoryLadderController(session: session)
    }
}

/// Bir oyuncunun ilerlemesi (kanaldan rakibe gider).
nonisolated struct LadderProgress: Codable, Sendable, Equatable {
    /// Tamamlanan basamak sayısı.
    let l: Int
    /// Tamamlanan basamaklardaki toplam tekrar süresi (ms).
    let ms: Int
    /// Artık oynamıyor (düştü ya da zirveye çıktı).
    let out: Bool
}

// MARK: - Oyun mantığı

@Observable
final class MemoryLadderController: GameController {
    static let tileCount = 9
    static let maxLevel = 30
    static let tapTimeout: TimeInterval = 5
    static let leadIn: TimeInterval = 0.9
    static let clearPause: TimeInterval = 1.0

    /// Bir basamakta karenin yanık kalma süresi (basamak yükseldikçe hızlanır).
    static func flashDuration(level: Int) -> TimeInterval {
        max(0.32, 0.6 - Double(level - 1) * 0.02)
    }

    static func flashStep(level: Int) -> TimeInterval {
        flashDuration(level: level) * 1.55
    }

    enum OutReason: Equatable {
        case wrongTile
        case timeout
    }

    enum Phase: Equatable {
        /// Dizi gösteriliyor.
        case watching(level: Int, start: Date)
        /// Sıra oyuncuda.
        case repeating(level: Int)
        /// Basamak tamamlandı, kısa kutlama.
        case cleared(level: Int)
        /// Düştü (`level`: düştüğü basamak).
        case out(level: Int, reason: OutReason)
        /// En üst basamağa çıktı.
        case topped
    }

    struct Standing: Equatable {
        var cleared = 0
        var ms = 0
        var out = false
    }

    /// Son dokunuşun geri bildirimi.
    struct TapFlash: Equatable {
        let tile: Int
        let correct: Bool
        let id: Int
    }

    let me: UserProfile
    let opponent: UserProfile
    let sequence: [Int]

    private(set) var phase: Phase
    /// Bu basamakta doğru basılan adım sayısı.
    private(set) var entered = 0
    /// Bir sonraki dokunuş için son an.
    private(set) var deadline = Date.distantFuture
    private(set) var flash: TapFlash?
    private(set) var standings: [UserProfile: Standing] = [:]
    /// Maç sonucu belli olduysa kazanan (berabere için nil) — `isDecided` ile birlikte.
    private(set) var winner: UserProfile?
    private(set) var isDecided = false

    @ObservationIgnored private weak var session: GameSession?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var inputStart = Date()
    @ObservationIgnored private var clearedUntil = Date.distantFuture
    @ObservationIgnored private var flashCounter = 0

    init(session: GameSession) {
        self.session = session
        self.me = session.me
        self.opponent = session.opponent
        self.sequence = MemoryLadderController.makeSequence(session.makeRandom(stream: 1))
        self.phase = .watching(level: 1, start: session.localStartDate)
        standings = [session.me: Standing(), session.opponent: Standing()]

        let opponent = self.opponent
        session.on("progress", as: LadderProgress.self) { [weak self] progress in
            self?.record(progress, by: opponent)
        }
        tasks.append(Task { [weak self] in await self?.runLoop() })
    }

    deinit {
        tasks.forEach { $0.cancel() }
    }

    /// Art arda aynı kare gelmez (aynı karenin iki kez yanması ekranda fark edilmez).
    private static func makeSequence(_ seed: SeededRandom) -> [Int] {
        var rng = seed
        var result: [Int] = []
        while result.count < maxLevel {
            let tile = Int(rng.next() % UInt64(tileCount))
            if tile != result.last { result.append(tile) }
        }
        return result
    }

    // MARK: GameController

    func makeView() -> AnyView {
        AnyView(MemoryLadderView(controller: self))
    }

    var currentScores: [UserProfile: Int] {
        [me: standing(me).cleared, opponent: standing(opponent).cleared]
    }

    func standing(_ user: UserProfile) -> Standing {
        standings[user] ?? Standing()
    }

    // MARK: Gösterim

    /// O anda yanan kare: (dizideki sıra, kare). Yoksa nil.
    func lit(at date: Date) -> (index: Int, tile: Int)? {
        guard case .watching(let level, let start) = phase else { return nil }
        let t = date.timeIntervalSince(start) - Self.leadIn
        guard t >= 0 else { return nil }
        let step = Self.flashStep(level: level)
        let i = Int(t / step)
        guard i < level, t - Double(i) * step < Self.flashDuration(level: level) else { return nil }
        return (i, sequence[i])
    }

    private func watchEnd(level: Int, start: Date) -> Date {
        start.addingTimeInterval(Self.leadIn + Double(level) * Self.flashStep(level: level))
    }

    // MARK: Akış

    private func runLoop() async {
        while !Task.isCancelled {
            tick(Date())
            try? await Task.sleep(for: .milliseconds(80))
        }
    }

    private func tick(_ now: Date) {
        guard let session, session.phase == .countdown || session.phase == .playing else { return }
        guard !isDecided else { return }
        switch phase {
        case .watching(let level, let start):
            if now >= watchEnd(level: level, start: start) {
                entered = 0
                inputStart = now
                deadline = now.addingTimeInterval(Self.tapTimeout)
                phase = .repeating(level: level)
            }
        case .repeating(let level):
            if now >= deadline { fall(at: level, reason: .timeout) }
        case .cleared(let level):
            if now >= clearedUntil {
                phase = .watching(level: level + 1, start: now)
            }
        case .out, .topped:
            break
        }
    }

    func tap(_ tile: Int) {
        guard !isDecided, case .repeating(let level) = phase, entered < level else { return }
        let now = Date()
        flashCounter += 1
        guard sequence[entered] == tile else {
            flash = TapFlash(tile: tile, correct: false, id: flashCounter)
            fall(at: level, reason: .wrongTile)
            return
        }
        flash = TapFlash(tile: tile, correct: true, id: flashCounter)
        entered += 1
        deadline = now.addingTimeInterval(Self.tapTimeout)
        guard entered == level else { return }

        var mine = standing(me)
        mine.cleared = level
        mine.ms += Int((now.timeIntervalSince(inputStart) * 1000).rounded())
        if level >= Self.maxLevel {
            mine.out = true
            phase = .topped
        } else {
            clearedUntil = now.addingTimeInterval(Self.clearPause)
            phase = .cleared(level: level)
        }
        standings[me] = mine
        broadcast()
        decideIfPossible()
    }

    private func fall(at level: Int, reason: OutReason) {
        var mine = standing(me)
        mine.out = true
        standings[me] = mine
        phase = .out(level: level, reason: reason)
        broadcast()
        decideIfPossible()
    }

    private func broadcast() {
        let mine = standing(me)
        session?.send("progress", LadderProgress(l: mine.cleared, ms: mine.ms, out: mine.out))
    }

    private func record(_ progress: LadderProgress, by user: UserProfile) {
        var current = standing(user)
        guard progress.l >= current.cleared, progress.l <= Self.maxLevel else { return }
        current.cleared = progress.l
        current.ms = max(0, progress.ms)
        current.out = current.out || progress.out
        standings[user] = current
        decideIfPossible()
    }

    // MARK: Sonuç

    private func decideIfPossible() {
        guard !isDecided else { return }
        let a = standing(me)
        let b = standing(opponent)
        let result: UserProfile??
        if a.out && b.out {
            result = .some(Self.compare(a, me, b, opponent))
        } else if b.out && a.cleared > b.cleared {
            result = .some(me)
        } else if a.out && b.cleared > a.cleared {
            result = .some(opponent)
        } else {
            result = nil
        }
        guard let decided = result else { return }
        winner = decided
        isDecided = true
        scheduleFinish()
    }

    private static func compare(_ a: Standing, _ userA: UserProfile, _ b: Standing, _ userB: UserProfile) -> UserProfile? {
        if a.cleared != b.cleared { return a.cleared > b.cleared ? userA : userB }
        if a.ms != b.ms { return a.ms < b.ms ? userA : userB }
        return nil
    }

    private func scheduleFinish() {
        guard let session else { return }
        // Davet eden hemen yazar; diğeri yedek.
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
            scores: [me: a.cleared, opponent: b.cleared],
            winner: winner,
            details: [
                "\(me.rawValue)_ms": Double(a.ms),
                "\(opponent.rawValue)_ms": Double(b.ms)
            ]
        )
    }
}

// MARK: - Ekran

private enum LadderStyle {
    static let tiles: [(color: Color, symbol: String)] = [
        (AppColors.coral, "heart.fill"),
        (Color(hex: "FFB84D"), "sun.max.fill"),
        (AppColors.lilac, "moon.fill"),
        (Color(hex: "5CC98A"), "leaf.fill"),
        (Color(hex: "6FB7FF"), "drop.fill"),
        (Color(hex: "FF8FC8"), "star.fill"),
        (Color(hex: "8E7CFF"), "bolt.fill"),
        (Color(hex: "4FD1C5"), "cloud.fill"),
        (AppColors.peach, "flame.fill")
    ]

    static let wrong = AppColors.coral

    static func tint(_ user: UserProfile) -> Color {
        user == .sevval ? AppColors.lilac : AppColors.peach
    }
}

struct MemoryLadderView: View {
    let controller: MemoryLadderController

    @State private var shakes = 0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let lit = controller.lit(at: context.date)
            VStack(spacing: 18) {
                LadderHeader(controller: controller)
                LadderRace(controller: controller)
                Spacer(minLength: 0)
                statusArea(now: context.date)
                tileGrid(lit: lit?.tile)
                    .keyframeAnimator(initialValue: CGFloat(0), trigger: shakes) { content, x in
                        content.offset(x: x)
                    } keyframes: { _ in
                        KeyframeTrack {
                            LinearKeyframe(-14, duration: 0.06)
                            LinearKeyframe(11, duration: 0.07)
                            LinearKeyframe(-7, duration: 0.07)
                            LinearKeyframe(4, duration: 0.06)
                            LinearKeyframe(0, duration: 0.06)
                        }
                    }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .sensoryFeedback(trigger: lit?.index) { _, new in
                new == nil ? nil : .impact(weight: .light, intensity: 0.7)
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: controller.phase)
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: controller.isDecided)
        .sensoryFeedback(trigger: controller.flash) { _, new in
            guard let new else { return nil }
            return new.correct ? .selection : .error
        }
        .sensoryFeedback(trigger: controller.phase) { _, new in
            switch new {
            case .cleared, .topped: return .success
            default: return nil
            }
        }
        .onChange(of: controller.flash) { _, new in
            if new?.correct == false { shakes += 1 }
        }
        .overlay {
            if controller.isDecided {
                LadderDoneView(controller: controller)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
    }

    // MARK: Durum satırı

    @ViewBuilder
    private func statusArea(now: Date) -> some View {
        VStack(spacing: 10) {
            switch controller.phase {
            case .watching(let level, _):
                statusTitle("eye.fill", "İzle", subtitle: "\(level). basamak")
            case .repeating(let level):
                statusTitle("hand.tap.fill", "Sıra sende", subtitle: "\(controller.entered) / \(level)")
                tapTimer(now: now)
            case .cleared(let level):
                statusTitle("checkmark.circle.fill", "Harika!", subtitle: "\(level). basamak tamam")
            case .out(let level, let reason):
                statusTitle(
                    reason == .timeout ? "hourglass" : "xmark.circle.fill",
                    reason == .timeout ? "Süre doldu" : "Yanlış kare",
                    subtitle: "\(level). basamakta düştün"
                )
                spectatorLine
            case .topped:
                statusTitle("crown.fill", "Zirvedesin!", subtitle: "\(MemoryLadderController.maxLevel) basamağın hepsi")
                spectatorLine
            }
        }
        .frame(height: 96)
    }

    private func statusTitle(_ symbol: String, _ title: String, subtitle: String) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .symbolEffect(.bounce, value: title)
                Text(title)
            }
            .font(.system(size: 26, weight: .heavy))
            .foregroundStyle(AppColors.textPrimary)
            Text(subtitle)
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(AppColors.textSecondary)
                .contentTransition(.numericText())
        }
        .id(title)
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }

    private func tapTimer(now: Date) -> some View {
        let left = max(0, controller.deadline.timeIntervalSince(now))
        let fraction = min(1, left / MemoryLadderController.tapTimeout)
        let urgent = left <= 2
        return Capsule()
            .fill(AppColors.textPrimary.opacity(0.1))
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    Capsule()
                        .fill(urgent ? AnyShapeStyle(LadderStyle.wrong) : AnyShapeStyle(AppColors.sunsetGradient))
                        .frame(width: geo.size.width * fraction)
                }
            }
            .frame(width: 160, height: 6)
    }

    @ViewBuilder
    private var spectatorLine: some View {
        let opponent = controller.opponent
        let theirs = controller.standing(opponent)
        if !theirs.out {
            HStack(spacing: 8) {
                WaitingDots()
                Text("\(opponent.firstName) tırmanıyor · \(theirs.cleared) basamak")
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(AppColors.textSecondary)
        }
    }

    // MARK: Kareler

    private func tileGrid(lit: Int?) -> some View {
        let canTap: Bool = {
            if case .repeating = controller.phase { return !controller.isDecided }
            return false
        }()
        let dimmed: Bool = {
            switch controller.phase {
            case .out, .topped: return true
            default: return false
            }
        }()
        return Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            ForEach(0..<3, id: \.self) { row in
                GridRow {
                    ForEach(0..<3, id: \.self) { column in
                        let tile = row * 3 + column
                        LadderTile(
                            index: tile,
                            isLit: lit == tile,
                            flash: controller.flash?.tile == tile ? controller.flash : nil,
                            enabled: canTap
                        ) {
                            controller.tap(tile)
                        }
                    }
                }
            }
        }
        .opacity(dimmed ? 0.45 : 1)
        .saturation(dimmed ? 0.4 : 1)
        .frame(maxWidth: 380)
    }
}

/// Tek kare: sönükken yarı saydam renk, yanınca parlar ve büyür.
private struct LadderTile: View {
    let index: Int
    let isLit: Bool
    let flash: MemoryLadderController.TapFlash?
    let enabled: Bool
    let action: () -> Void

    @State private var pulse = false

    private var style: (color: Color, symbol: String) { LadderStyle.tiles[index] }
    private var isWrong: Bool { flash?.correct == false }
    private var glowing: Bool { isLit || pulse }

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(style.color.opacity(glowing ? 1 : 0.22))
                .overlay {
                    Image(systemName: style.symbol)
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(glowing ? AppColors.ink.opacity(0.75) : style.color.opacity(0.9))
                        .scaleEffect(glowing ? 1.15 : 1)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(isWrong ? LadderStyle.wrong : style.color.opacity(glowing ? 0 : 0.45),
                                      lineWidth: isWrong ? 4 : 1.5)
                }
                .aspectRatio(1, contentMode: .fit)
                .shadow(color: style.color.opacity(glowing ? 0.75 : 0), radius: glowing ? 22 : 0)
                .scaleEffect(glowing ? 1.06 : 1)
                .animation(.spring(response: 0.22, dampingFraction: 0.6), value: glowing)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.92))
        .allowsHitTesting(enabled)
        .onChange(of: flash?.id) { _, new in
            guard new != nil, flash?.correct == true else { return }
            pulse = true
            Task {
                try? await Task.sleep(for: .seconds(0.18))
                pulse = false
            }
        }
    }
}

// MARK: - Üst kısım

private struct LadderHeader: View {
    let controller: MemoryLadderController

    var body: some View {
        HStack(spacing: 10) {
            chip(controller.me)
            Spacer(minLength: 0)
            Image(systemName: "stairs")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(AppColors.apricot)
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
                .background(Circle().fill(LadderStyle.tint(user)))
            Text("\(standing.cleared)")
                .font(.system(size: 20, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(AppColors.textPrimary)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.4, dampingFraction: 0.7), value: standing.cleared)
            if standing.out {
                Image(systemName: "flag.checkered")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(AppColors.textTertiary)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.leading, 5)
        .padding(.trailing, 14)
        .padding(.vertical, 5)
        .glassEffect(.regular, in: Capsule())
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: standing.out)
    }
}

/// İki oyuncunun basamak yarışı: basamak çizgileri üzerinde iki işaret.
private struct LadderRace: View {
    let controller: MemoryLadderController

    var body: some View {
        let mine = controller.standing(controller.me).cleared
        let theirs = controller.standing(controller.opponent).cleared
        let top = max(10, max(mine, theirs) + 3)
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(AppColors.textPrimary.opacity(0.08))
                    .frame(height: 6)
                HStack(spacing: 0) {
                    ForEach(0..<top, id: \.self) { _ in
                        Rectangle()
                            .fill(AppColors.textPrimary.opacity(0.18))
                            .frame(width: 1.5, height: 12)
                            .frame(maxWidth: .infinity)
                    }
                }
                Capsule()
                    .fill(AppColors.sunsetGradient)
                    .frame(width: max(6, width * CGFloat(max(mine, theirs)) / CGFloat(top)), height: 6)
                marker(controller.opponent, level: theirs, top: top, width: width, lifted: mine == theirs)
                marker(controller.me, level: mine, top: top, width: width, lifted: false)
            }
            .frame(height: geo.size.height)
        }
        .frame(height: 40)
        .animation(.spring(response: 0.55, dampingFraction: 0.75), value: mine)
        .animation(.spring(response: 0.55, dampingFraction: 0.75), value: theirs)
    }

    private func marker(_ user: UserProfile, level: Int, top: Int, width: CGFloat, lifted: Bool) -> some View {
        let x = width * CGFloat(level) / CGFloat(top)
        return Text(user.initials)
            .font(.system(size: 10, weight: .heavy))
            .foregroundStyle(AppColors.ink)
            .frame(width: 24, height: 24)
            .background(Circle().fill(LadderStyle.tint(user)))
            .overlay(Circle().stroke(AppColors.plum, lineWidth: 2))
            .offset(x: min(max(0, x - 12), width - 24), y: lifted ? -14 : 0)
    }
}

// MARK: - Bitiş

private struct LadderDoneView: View {
    let controller: MemoryLadderController

    var body: some View {
        VStack(spacing: 18) {
            ProgressView().tint(AppColors.apricot).scaleEffect(1.3)
            Text("Sonuçlar yazılıyor…")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(AppColors.textPrimary)
            HStack(spacing: 28) {
                total(controller.me)
                total(controller.opponent)
            }
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColors.plum.opacity(0.85))
    }

    private func total(_ user: UserProfile) -> some View {
        let standing = controller.standing(user)
        return VStack(spacing: 4) {
            Text("\(standing.cleared)")
                .font(.system(size: 34, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(LadderStyle.tint(user))
            Text(user == controller.me ? "Sen" : user.firstName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppColors.textSecondary)
            Text(String(format: "%.1f sn", Double(standing.ms) / 1000))
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(AppColors.textTertiary)
        }
    }
}
