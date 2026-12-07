//
//  SameWaveGame.swift
//  Loveyaniask
//
//  "Aynı Dalga" — ortak oyun. Bir başlangıç kelimesi gelir ("beyaz").
//  İkiniz aynı anda, birbirinizi görmeden bir kelime yazarsınız (süt / yoğurt).
//  Farklıysa ikisi açılır; sonraki turda bu iki kelimeyi birleştiren bir
//  kelime yazarsınız. Aynı kelimeyi yazdığınız an kazanırsınız.
//
//  Kurallar: tur 10 sn (ikisi de yazınca beklemeden açılır), en fazla 10 tur,
//  söylenmiş kelime tekrar yazılamaz. Puan = 11 − bulunan tur (1. turda 10,
//  10. turda 1, bulunamazsa 0); "en iyi" puan = rekor.
//
//  Başlangıç kelimesi Supabase'de (same_wave_words); zamanlama Doğru mu
//  Yanlış mı ile aynı: başlangıç anından ve kanaldan gelen ms değerlerinden.
//

import SwiftUI
import Observation

enum SameWaveGame: GameModule {
    static let key = "same-wave"

    static func makeController(session: GameSession) -> GameController {
        SameWaveController(session: session)
    }
}

/// Bir turda yazılan kelime (kanaldan diğer telefona gider).
nonisolated struct SameWaveEntry: Codable, Sendable, Equatable {
    let r: Int
    let w: String
    let ms: Int
}

// MARK: - Oyun mantığı

@Observable
final class SameWaveController: GameController {
    static let maxRounds = 10
    static let answerTime: TimeInterval = 10
    static let revealTime: TimeInterval = 3.5
    static let bothAnsweredPause: TimeInterval = 0.4
    static let maxLength = 30

    enum Stage: Equatable {
        case waiting
        case answering(round: Int, remaining: TimeInterval)
        case reveal(round: Int)
        case done(won: Bool, rounds: Int)
    }

    let me: UserProfile
    let opponent: UserProfile

    private(set) var startWord: String?
    private(set) var retrying = false
    private(set) var entries: [UserProfile: [Int: SameWaveEntry]] = [:]
    private(set) var summaryDismissed = false

    @ObservationIgnored private weak var session: GameSession?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []

    init(session: GameSession) {
        self.session = session
        self.me = session.me
        self.opponent = session.opponent

        let opponent = self.opponent
        session.on("word", as: SameWaveEntry.self) { [weak self] entry in
            self?.record(entry, by: opponent)
        }
        tasks.append(Task { [weak self] in await self?.load() })
    }

    deinit {
        tasks.forEach { $0.cancel() }
    }

    func makeView() -> AnyView {
        AnyView(SameWaveView(controller: self))
    }

    var currentScores: [UserProfile: Int] {
        let score: Int
        if case .done(true, let rounds) = stage(at: Date()) {
            score = Self.points(forRounds: rounds)
        } else {
            score = 0
        }
        return [me: score, opponent: score]
    }

    var holdsFinishedScreen: Bool {
        guard case .done = stage(at: Date()) else { return false }
        return !summaryDismissed
    }

    func dismissSummary() {
        summaryDismissed = true
    }

    static func points(forRounds rounds: Int) -> Int {
        max(0, maxRounds + 1 - rounds)
    }

    /// Kayıtlı en iyi puandan "rekor N. tur" metni.
    static func recordText(bestScore: Int) -> String? {
        guard bestScore > 0 else { return nil }
        return "rekor \(maxRounds + 1 - bestScore). tur"
    }

    // MARK: Kelime karşılaştırma

    private static let turkish = Locale(identifier: "tr_TR")

    static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(with: turkish)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// Karşılaştırma anahtarı: küçük harf, Türkçe harfler sadeleşmiş
    /// ("Keçi" = "keci").
    static func key(_ text: String) -> String {
        let map: [Character: Character] = ["ç": "c", "ğ": "g", "ı": "i", "ö": "o", "ş": "s", "ü": "u", "â": "a", "î": "i", "û": "u"]
        return String(clean(text).map { map[$0] ?? $0 })
    }

    // MARK: Turlar

    func entry(_ user: UserProfile, round: Int) -> SameWaveEntry? {
        entries[user]?[round]
    }

    func isMatch(round: Int) -> Bool {
        guard let a = entry(me, round: round), let b = entry(opponent, round: round) else { return false }
        return Self.key(a.w) == Self.key(b.w)
    }

    /// Bu turda ekranda düşünülecek kelimeler: 1. turda başlangıç kelimesi,
    /// sonra bir önceki turun iki kelimesi (yazılmayan atlanır).
    func prompt(round: Int) -> [String] {
        guard round > 0 else { return startWord.map { [$0] } ?? [] }
        let words = [entry(me, round: round - 1), entry(opponent, round: round - 1)].compactMap { $0?.w }
        return words.isEmpty ? prompt(round: round - 1) : words
    }

    /// Bu turdan önce söylenmiş kelimeler (karşılaştırma anahtarı).
    func usedKeys(before round: Int) -> Set<String> {
        var keys = Set<String>()
        if let startWord { keys.insert(Self.key(startWord)) }
        for r in 0..<max(0, round) {
            for user in [me, opponent] {
                if let e = entry(user, round: r) { keys.insert(Self.key(e.w)) }
            }
        }
        return keys
    }

    // MARK: Zaman çizelgesi

    private func answerWindow(_ round: Int) -> TimeInterval {
        guard let a = entry(me, round: round), let b = entry(opponent, round: round) else { return Self.answerTime }
        let last = Double(max(a.ms, b.ms)) / 1000
        return min(Self.answerTime, last + Self.bothAnsweredPause)
    }

    func stage(at date: Date) -> Stage {
        guard startWord != nil, let start = session?.localStartDate else { return .waiting }
        if date < start { return .answering(round: 0, remaining: Self.answerTime) }
        var roundStart = start
        for round in 0..<Self.maxRounds {
            let window = answerWindow(round)
            let t = date.timeIntervalSince(roundStart)
            if t < window { return .answering(round: round, remaining: Self.answerTime - t) }
            if t < window + Self.revealTime { return .reveal(round: round) }
            if isMatch(round: round) { return .done(won: true, rounds: round + 1) }
            roundStart = roundStart.addingTimeInterval(window + Self.revealTime)
        }
        return .done(won: false, rounds: Self.maxRounds)
    }

    // MARK: Yazma

    enum SubmitError: Equatable {
        case empty, tooLong, used
    }

    /// Gönderir; olmuyorsa nedenini döner.
    @discardableResult
    func submit(_ text: String) -> SubmitError? {
        let word = Self.clean(text)
        guard !word.isEmpty else { return .empty }
        guard word.count <= Self.maxLength else { return .tooLong }
        guard case .answering(let round, let remaining) = stage(at: Date()),
              entry(me, round: round) == nil else { return nil }
        guard !usedKeys(before: round).contains(Self.key(word)) else { return .used }
        let ms = Int(((Self.answerTime - remaining) * 1000).rounded())
        let entry = SameWaveEntry(r: round, w: word, ms: ms)
        record(entry, by: me)
        session?.send("word", entry)
        return nil
    }

    private func record(_ entry: SameWaveEntry, by user: UserProfile) {
        let word = Self.clean(entry.w)
        guard entry.r >= 0, entry.r < Self.maxRounds, !word.isEmpty, word.count <= Self.maxLength,
              entries[user]?[entry.r] == nil else { return }
        let ms = min(max(entry.ms, 0), Int(Self.answerTime * 1000))
        entries[user, default: [:]][entry.r] = SameWaveEntry(r: entry.r, w: word, ms: ms)
    }

    // MARK: Yükleme + bitiş

    private func load() async {
        while !Task.isCancelled {
            guard let session, session.phase == .countdown || session.phase == .playing else { return }
            do {
                let word = try await session.loadSameWaveWord()
                startWord = Self.clean(word)
                retrying = false
                scheduleFinish()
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
                guard let self else { return }
                if case .done(let won, let rounds) = self.stage(at: Date().addingTimeInterval(-grace)) {
                    self.finishNow(won: won, rounds: rounds)
                    return
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        })
    }

    private func finishNow(won: Bool, rounds: Int) {
        guard let session, session.phase == .playing else { return }
        let score = won ? Self.points(forRounds: rounds) : 0
        session.finish(
            scores: [me: score, opponent: score],
            winner: nil,
            details: [
                "won": won ? 1 : 0,
                "rounds": Double(rounds)
            ]
        )
    }
}

// MARK: - Ekran

private enum SameWaveColors {
    static let match = Color(hex: "5CC98A")
    static func tint(_ user: UserProfile) -> Color {
        user == .sevval ? AppColors.lilac : AppColors.peach
    }
}

struct SameWaveView: View {
    let controller: SameWaveController

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let stage = controller.stage(at: context.date)
            Group {
                switch stage {
                case .waiting:
                    VStack(spacing: 16) {
                        ProgressView().tint(AppColors.apricot).scaleEffect(1.3)
                        Text(controller.retrying ? "Kelime yüklenemedi, tekrar deneniyor…" : "Kelime geliyor…")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppColors.textSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .answering(let round, let remaining):
                    SameWaveRoundView(controller: controller, round: round, remaining: remaining, reveal: false)
                        .id(round)
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .move(edge: .leading).combined(with: .opacity)
                        ))
                case .reveal(let round):
                    SameWaveRoundView(controller: controller, round: round, remaining: 0, reveal: true)
                        .id(round)
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .move(edge: .leading).combined(with: .opacity)
                        ))
                case .done(let won, let rounds):
                    if controller.summaryDismissed {
                        VStack(spacing: 18) {
                            ProgressView().tint(AppColors.apricot).scaleEffect(1.3)
                            Text("Sonuç yazılıyor…")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(AppColors.textPrimary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        SameWaveSummaryView(controller: controller, won: won, rounds: rounds)
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                    }
                }
            }
            .animation(.spring(response: 0.5, dampingFraction: 0.85), value: stageKey(stage))
        }
    }

    private func stageKey(_ stage: SameWaveController.Stage) -> Int {
        switch stage {
        case .waiting: return -1
        case .answering(let round, _), .reveal(let round): return round
        case .done: return 1000
        }
    }
}

// MARK: Tur

private struct SameWaveRoundView: View {
    let controller: SameWaveController
    let round: Int
    let remaining: TimeInterval
    let reveal: Bool

    @State private var text = ""
    @State private var error: SameWaveController.SubmitError?
    @State private var shake = 0
    @FocusState private var focused: Bool

    private var me: UserProfile { controller.me }
    private var opponent: UserProfile { controller.opponent }
    private var mine: SameWaveEntry? { controller.entry(me, round: round) }
    private var theirs: SameWaveEntry? { controller.entry(opponent, round: round) }

    var body: some View {
        VStack(spacing: 18) {
            header
            promptCard
            Spacer(minLength: 0)
            if reveal {
                revealArea
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            } else if let mine {
                locked(mine)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            } else {
                inputArea
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .animation(.spring(response: 0.45, dampingFraction: 0.78), value: reveal)
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: mine != nil)
        .sensoryFeedback(trigger: reveal) { _, isReveal in
            guard isReveal else { return nil }
            return controller.isMatch(round: round) ? .success : .impact(weight: .light)
        }
        .onAppear { if !reveal && mine == nil { focused = true } }
    }

    private var header: some View {
        let fraction = reveal ? 0 : max(0, min(1, remaining / SameWaveController.answerTime))
        let urgent = !reveal && remaining <= 3
        return VStack(spacing: 10) {
            HStack {
                Text("Tur \(round + 1) / \(SameWaveController.maxRounds)")
                    .font(.system(size: 15, weight: .heavy))
                    .monospacedDigit()
                    .foregroundStyle(AppColors.textSecondary)
                Spacer()
                Text(reveal ? "—" : "\(Int(remaining.rounded(.up)))")
                    .font(.system(size: 15, weight: .heavy))
                    .monospacedDigit()
                    .foregroundStyle(urgent ? AppColors.coral : AppColors.textSecondary)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: Int(remaining.rounded(.up)))
            }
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
        }
    }

    private var promptCard: some View {
        let words = controller.prompt(round: round)
        return VStack(spacing: 10) {
            Text(round == 0 ? "BAŞLANGIÇ" : "BİRLEŞTİR")
                .font(.system(size: 11, weight: .heavy))
                .tracking(1.4)
                .foregroundStyle(AppColors.inkSoft)
            HStack(spacing: 12) {
                ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                    if index > 0 {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .heavy))
                            .foregroundStyle(AppColors.inkSoft)
                    }
                    Text(word)
                        .font(.system(size: words.count > 1 ? 28 : 38, weight: .heavy))
                        .foregroundStyle(AppColors.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
            }
        }
        .padding(.vertical, 26)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(AppColors.paper)
                .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        )
    }

    // MARK: Yazma

    private var inputArea: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                TextField("", text: $text, prompt: Text("Kelimen").foregroundStyle(AppColors.textTertiary))
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .focused($focused)
                    .onSubmit(send)
                    .onChange(of: text) { _, _ in error = nil }
                    .padding(.horizontal, 18)
                    .frame(height: 58)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(AppColors.glassFill))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(error == nil ? AppColors.glassStroke : AppColors.coral, lineWidth: error == nil ? 1 : 2)
                    )
                    .keyframeAnimator(initialValue: 0.0, trigger: shake) { content, x in
                        content.offset(x: x)
                    } keyframes: { _ in
                        KeyframeTrack {
                            LinearKeyframe(-10, duration: 0.06)
                            LinearKeyframe(10, duration: 0.06)
                            LinearKeyframe(-6, duration: 0.06)
                            LinearKeyframe(0, duration: 0.06)
                        }
                    }

                Image(systemName: "arrow.up")
                    .font(.system(size: 22, weight: .heavy))
                    .foregroundStyle(AppColors.ink)
                    .frame(width: 58, height: 58)
                    .background(Circle().fill(AppColors.sunsetGradient))
                    .opacity(SameWaveController.clean(text).isEmpty ? 0.4 : 1)
                    .instantPress(enabled: !SameWaveController.clean(text).isEmpty, scale: 0.9, action: send)
            }
            if let error {
                Text(errorText(error))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColors.coral)
                    .transition(.opacity)
            }
            partnerStatus
        }
        .sensoryFeedback(.error, trigger: shake)
    }

    private func send() {
        if let failure = controller.submit(text) {
            error = failure
            shake += 1
            focused = true
        }
    }

    private func errorText(_ error: SameWaveController.SubmitError) -> String {
        switch error {
        case .empty: return "Bir kelime yaz"
        case .tooLong: return "En fazla \(SameWaveController.maxLength) harf"
        case .used: return "Bu kelime söylendi"
        }
    }

    private var partnerStatus: some View {
        HStack(spacing: 8) {
            if theirs != nil {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(SameWaveColors.tint(opponent))
                Text("\(opponent.firstName) yazdı")
            } else {
                WaitingDots()
                Text("\(opponent.firstName) düşünüyor")
            }
        }
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(AppColors.textSecondary)
        .animation(.snappy, value: theirs != nil)
    }

    private func locked(_ entry: SameWaveEntry) -> some View {
        VStack(spacing: 14) {
            wordBubble(entry.w, user: me, highlight: false)
            partnerStatus
        }
    }

    // MARK: Açılış

    private var revealArea: some View {
        let matched = controller.isMatch(round: round)
        return VStack(spacing: 18) {
            HStack(spacing: 12) {
                wordBubble(mine?.w, user: me, highlight: matched)
                wordBubble(theirs?.w, user: opponent, highlight: matched)
            }
            if matched {
                Text("Aynı dalga! 💞")
                    .font(.system(size: 30, weight: .black))
                    .foregroundStyle(AppColors.sunsetGradient)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            } else if round + 1 < SameWaveController.maxRounds {
                Text("Yaklaşıyorsunuz…")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppColors.textSecondary)
            }
        }
    }

    private func wordBubble(_ word: String?, user: UserProfile, highlight: Bool) -> some View {
        VStack(spacing: 8) {
            Text(user.initials)
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(AppColors.ink)
                .frame(width: 30, height: 30)
                .background(Circle().fill(SameWaveColors.tint(user)))
            Text(word ?? "—")
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(word == nil ? AppColors.textTertiary : AppColors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .padding(.horizontal, 10)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(AppColors.glassFill))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(highlight ? SameWaveColors.match : AppColors.glassStroke, lineWidth: highlight ? 2 : 1)
        )
        .scaleEffect(highlight ? 1.04 : 1)
    }
}

// MARK: Özet

private struct SameWaveSummaryView: View {
    let controller: SameWaveController
    let won: Bool
    let rounds: Int

    @State private var appeared = false

    var body: some View {
        VStack(spacing: 18) {
            Text(won ? "💞" : "🌊")
                .font(.system(size: 70))
                .scaleEffect(appeared ? 1 : 0.3)
                .rotationEffect(.degrees(appeared ? 0 : -25))
            Text(won ? "Aynı dalgadasınız!" : "Bu sefer olmadı")
                .font(.system(size: 32, weight: .heavy))
                .foregroundStyle(won ? AnyShapeStyle(AppColors.sunsetGradient) : AnyShapeStyle(AppColors.textPrimary))
            Text(won ? "\(rounds). turda buldunuz" : "\(SameWaveController.maxRounds) turda buluşamadınız")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AppColors.textSecondary)

            ScrollView {
                VStack(spacing: 8) {
                    if let start = controller.startWord {
                        chainRow(label: "Başlangıç", left: start, right: nil, matched: false)
                    }
                    ForEach(0..<rounds, id: \.self) { round in
                        chainRow(
                            label: "\(round + 1). tur",
                            left: controller.entry(controller.me, round: round)?.w ?? "—",
                            right: controller.entry(controller.opponent, round: round)?.w ?? "—",
                            matched: controller.isMatch(round: round)
                        )
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 16)
                        .animation(.spring(response: 0.5, dampingFraction: 0.8).delay(0.15 + Double(round) * 0.06), value: appeared)
                    }
                }
            }
            .scrollIndicators(.hidden)

            Text("Devam")
                .font(.system(size: 17, weight: .heavy))
                .foregroundStyle(AppColors.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(Capsule().fill(AppColors.sunsetGradient))
                .instantPress(scale: 0.95) { controller.dismissSummary() }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 20)
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.6)) { appeared = true }
        }
    }

    private func chainRow(label: String, left: String, right: String?, matched: Bool) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(AppColors.textTertiary)
                .frame(width: 70, alignment: .leading)
            Text(left)
                .foregroundStyle(matched ? SameWaveColors.match : SameWaveColors.tint(controller.me))
            if let right {
                Text("·").foregroundStyle(AppColors.textTertiary)
                Text(right)
                    .foregroundStyle(matched ? SameWaveColors.match : SameWaveColors.tint(controller.opponent))
            }
            Spacer(minLength: 0)
            if matched {
                Image(systemName: "heart.fill").foregroundStyle(SameWaveColors.match)
            }
        }
        .font(.system(size: 16, weight: .bold))
        .lineLimit(1)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppColors.glassFill))
    }
}
