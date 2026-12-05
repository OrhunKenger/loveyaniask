//
//  AnagramGame.swift
//  Loveyaniask
//
//  "Anagram Sprint" — ikinize aynı 7 harf gelir (sözlükten seçilen 7 harfli bir
//  kelimenin karıştırılmış hâli; seçim maçın tohumundan, iki telefonda aynı).
//  60 sn içinde bu harflerle olabildiğince çok kelime yazılır.
//
//  Kurallar:
//  - Kelime en az 3 harf ve sözlükte olmalı; her harf bir kelimede bir kez kullanılır.
//  - Puan: 3 harf = 1, her fazla harf +1; 7 harfin hepsi +5 bonus.
//  - Rakibin puanı canlı görünür, kelimeleri maç sonunda.
//  - İkisi de "Bitti" derse süre beklenmez. Çok puan alan kazanır.
//

import SwiftUI
import Observation

enum AnagramGame: GameModule {
    static let key = "anagram"

    static func makeController(session: GameSession) -> GameController {
        AnagramController(session: session)
    }
}

/// Bulunan kelime (kanaldan rakibe gider; rakip ekranında maç sonuna kadar gizli).
nonisolated struct AnagramFound: Codable, Sendable, Equatable {
    let w: String
    let ms: Int
}

/// Oyuncu "Bitti" dedi.
nonisolated struct AnagramDone: Codable, Sendable, Equatable {
    let ms: Int
}

// MARK: - Oyun mantığı

@Observable
final class AnagramController: GameController {
    static let duration: TimeInterval = 60
    static let minLength = 3
    static let fullBonus = 5
    static let settleTime: TimeInterval = 1.5

    enum Problem: Equatable {
        case tooShort
        case already
        case unknown

        var message: String {
            switch self {
            case .tooShort: return "En az 3 harf"
            case .already: return "Bunu zaten buldun"
            case .unknown: return "Sözlükte yok"
            }
        }
    }

    enum LoadState: Equatable {
        case loading
        case failed
        case ready
    }

    struct Rejection: Equatable {
        let problem: Problem
        let id: Int
    }

    struct Accepted: Equatable {
        let word: String
        let points: Int
        let id: Int
    }

    let me: UserProfile
    let opponent: UserProfile

    private(set) var loadState: LoadState = .loading
    private(set) var seedWord = ""
    /// Ekrandaki harf sırası (karıştır düğmesi değiştirir).
    private(set) var letters: [Character] = []
    /// Seçilen harflerin `letters` içindeki sıraları.
    private(set) var picked: [Int] = []
    private(set) var found: [UserProfile: [String]] = [:]
    private(set) var finishedEarly: Set<UserProfile> = []
    private(set) var rejection: Rejection?
    private(set) var accepted: Accepted?
    private(set) var winner: UserProfile?
    private(set) var isDecided = false

    @ObservationIgnored private weak var session: GameSession?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var dictionary: Set<String> = []
    @ObservationIgnored private var feedbackCounter = 0
    private let fallbackStart: Date
    private let seed: SeededRandom

    init(session: GameSession) {
        self.session = session
        self.me = session.me
        self.opponent = session.opponent
        self.fallbackStart = session.localStartDate
        self.seed = session.makeRandom(stream: 4)
        found = [session.me: [], session.opponent: []]

        let opponent = self.opponent
        session.on("found", as: AnagramFound.self) { [weak self] item in
            self?.receive(item, from: opponent)
        }
        session.on("done", as: AnagramDone.self) { [weak self] _ in
            self?.receiveDone(from: opponent)
        }
        tasks.append(Task { [weak self] in await self?.load() })
        tasks.append(Task { [weak self] in await self?.runLoop() })
    }

    deinit {
        tasks.forEach { $0.cancel() }
    }

    private func load() async {
        async let words = WordBook.load()
        async let seeds = WordBook.anagramSeeds()
        let (dictionary, candidates) = await (words, seeds)
        guard let dictionary, !candidates.isEmpty else {
            loadState = .failed
            return
        }
        var rng = seed
        let word = candidates[Int(rng.next() % UInt64(candidates.count))]
        var chars = Array(word)
        for i in stride(from: chars.count - 1, to: 0, by: -1) {
            let j = Int(rng.next() % UInt64(i + 1))
            chars.swapAt(i, j)
        }
        self.dictionary = dictionary
        seedWord = word
        letters = chars
        loadState = .ready
    }

    // MARK: GameController

    func makeView() -> AnyView {
        AnyView(AnagramView(controller: self))
    }

    var currentScores: [UserProfile: Int] {
        [me: score(of: me), opponent: score(of: opponent)]
    }

    // MARK: Puan

    func points(_ word: String) -> Int {
        let n = word.count
        guard n >= Self.minLength else { return 0 }
        return n - 2 + (n >= max(letters.count, 7) ? Self.fullBonus : 0)
    }

    func words(of user: UserProfile) -> [String] {
        found[user] ?? []
    }

    func score(of user: UserProfile) -> Int {
        words(of: user).reduce(0) { $0 + points($1) }
    }

    // MARK: Zaman

    var startDate: Date { session?.localStartDate ?? fallbackStart }
    var deadline: Date { startDate.addingTimeInterval(Self.duration) }

    func remaining(at date: Date) -> TimeInterval {
        max(0, min(Self.duration, deadline.timeIntervalSince(date)))
    }

    func canPlay(at date: Date) -> Bool {
        loadState == .ready && !isDecided && !finishedEarly.contains(me) && date >= startDate && date < deadline
    }

    // MARK: Giriş

    var currentWord: String {
        String(picked.map { letters[$0] })
    }

    func tapLetter(_ index: Int) {
        guard canPlay(at: Date()), letters.indices.contains(index), !picked.contains(index) else { return }
        picked.append(index)
    }

    func deleteLast() {
        guard !picked.isEmpty else { return }
        picked.removeLast()
    }

    func shuffle() {
        guard loadState == .ready, !isDecided else { return }
        picked = []
        letters.shuffle()
    }

    func submit() {
        let now = Date()
        guard canPlay(at: now) else { return }
        let word = currentWord
        let problem: Problem? = {
            if word.count < Self.minLength { return .tooShort }
            if words(of: me).contains(word) { return .already }
            if !dictionary.contains(word) { return .unknown }
            return nil
        }()
        feedbackCounter += 1
        if let problem {
            rejection = Rejection(problem: problem, id: feedbackCounter)
            picked = []
            return
        }
        found[me, default: []].append(word)
        accepted = Accepted(word: word, points: points(word), id: feedbackCounter)
        rejection = nil
        picked = []
        let ms = Int((now.timeIntervalSince(startDate) * 1000).rounded())
        session?.send("found", AnagramFound(w: word, ms: ms))
    }

    func finishEarly() {
        let now = Date()
        guard canPlay(at: now) else { return }
        finishedEarly.insert(me)
        picked = []
        session?.send("done", AnagramDone(ms: Int((now.timeIntervalSince(startDate) * 1000).rounded())))
        decideIfPossible(now)
    }

    private func receive(_ item: AnagramFound, from user: UserProfile) {
        let word = WordBook.normalize(item.w)
        guard !isDecided, word.count >= Self.minLength, word.count <= 7,
              item.ms <= Int((Self.duration + 1) * 1000),
              !words(of: user).contains(word) else { return }
        found[user, default: []].append(word)
    }

    private func receiveDone(from user: UserProfile) {
        finishedEarly.insert(user)
        decideIfPossible(Date())
    }

    // MARK: Sonuç

    private func runLoop() async {
        while !Task.isCancelled {
            decideIfPossible(Date())
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func decideIfPossible(_ now: Date) {
        guard !isDecided, let session, session.phase == .playing else { return }
        let bothDone = finishedEarly.contains(me) && finishedEarly.contains(opponent)
        guard bothDone || now >= deadline.addingTimeInterval(Self.settleTime) else { return }
        let mine = score(of: me)
        let theirs = score(of: opponent)
        winner = mine == theirs ? nil : (mine > theirs ? me : opponent)
        isDecided = true
        picked = []
        let grace: TimeInterval = me == session.match.inviter ? 0.6 : 4
        tasks.append(Task { [weak self] in
            try? await Task.sleep(for: .seconds(grace))
            self?.finishNow()
        })
    }

    private func finishNow() {
        guard let session, session.phase == .playing, isDecided else { return }
        session.finish(
            scores: currentScores,
            winner: winner,
            details: [
                "\(me.rawValue)_words": Double(words(of: me).count),
                "\(opponent.rawValue)_words": Double(words(of: opponent).count)
            ]
        )
    }
}

// MARK: - Ekran

private enum AnagramStyle {
    static let good = Color(hex: "5CC98A")
    static let bad = AppColors.coral

    static func tint(_ user: UserProfile) -> Color {
        user == .sevval ? AppColors.lilac : AppColors.peach
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct AnagramView: View {
    let controller: AnagramController

    @State private var shakes = 0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 10)) { context in
            let now = context.date
            let playable = controller.canPlay(at: now)
            VStack(spacing: 14) {
                AnagramHeader(controller: controller, now: now)
                if controller.loadState == .ready {
                    AnagramFoundList(controller: controller)
                    feedbackLine
                    currentWordRow
                        .keyframeAnimator(initialValue: CGFloat(0), trigger: shakes) { content, x in
                            content.offset(x: x)
                        } keyframes: { _ in
                            KeyframeTrack {
                                LinearKeyframe(-12, duration: 0.06)
                                LinearKeyframe(10, duration: 0.07)
                                LinearKeyframe(-6, duration: 0.07)
                                LinearKeyframe(3, duration: 0.06)
                                LinearKeyframe(0, duration: 0.06)
                            }
                        }
                    letterTiles(enabled: playable)
                    controls(enabled: playable)
                } else {
                    Spacer()
                    if controller.loadState == .failed {
                        Text("Sözlük açılamadı")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(AppColors.textPrimary)
                    } else {
                        ProgressView().tint(AppColors.apricot).scaleEffect(1.3)
                    }
                    Spacer()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 18)
        }
        .overlay {
            if controller.isDecided {
                AnagramDoneView(controller: controller)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: controller.isDecided)
        .onChange(of: controller.rejection) { _, new in
            if new != nil { shakes += 1 }
        }
        .sensoryFeedback(.error, trigger: controller.rejection)
        .sensoryFeedback(.success, trigger: controller.accepted)
        .sensoryFeedback(.selection, trigger: controller.picked)
    }

    // MARK: Geri bildirim

    @ViewBuilder
    private var feedbackLine: some View {
        ZStack {
            if let accepted = controller.accepted, controller.rejection == nil {
                Text("+\(accepted.points)  \(WordBook.upper(accepted.word))")
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(AnagramStyle.good)
                    .id("ok\(accepted.id)")
                    .transition(.asymmetric(
                        insertion: .scale(scale: 1.4).combined(with: .opacity),
                        removal: .move(edge: .top).combined(with: .opacity)
                    ))
            } else if let rejection = controller.rejection {
                Text(rejection.problem.message)
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(AnagramStyle.bad)
                    .id("no\(rejection.id)")
                    .transition(.opacity)
            }
        }
        .frame(height: 22)
        .animation(.spring(response: 0.35, dampingFraction: 0.65), value: controller.accepted)
        .animation(.spring(response: 0.35, dampingFraction: 0.65), value: controller.rejection)
    }

    // MARK: Kelime satırı

    private var currentWordRow: some View {
        let word = Array(WordBook.upper(controller.currentWord))
        return HStack(spacing: 6) {
            ForEach(0..<max(controller.letters.count, 7), id: \.self) { i in
                let char: Character? = i < word.count ? word[i] : nil
                Text(char.map { String($0) } ?? "")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(AppColors.ink)
                    .frame(width: 38, height: 46)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(char == nil ? AnyShapeStyle(AppColors.textPrimary.opacity(0.06)) : AnyShapeStyle(AppColors.paper))
                    )
                    .scaleEffect(char == nil ? 0.92 : 1)
                    .animation(.spring(response: 0.25, dampingFraction: 0.6), value: char)
            }
        }
    }

    // MARK: Harf taşları

    private func letterTiles(enabled: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(controller.letters.enumerated()), id: \.offset) { index, letter in
                let used = controller.picked.contains(index)
                Button {
                    controller.tapLetter(index)
                } label: {
                    Text(WordBook.upper(String(letter)))
                        .font(.system(size: 24, weight: .heavy, design: .rounded))
                        .foregroundStyle(used ? AppColors.textTertiary : AppColors.ink)
                        .frame(maxWidth: .infinity)
                        .aspectRatio(1, contentMode: .fit)
                        .background(
                            Circle().fill(used ? AnyShapeStyle(AppColors.glassFill) : AnyShapeStyle(AppColors.sunsetGradient))
                        )
                        .shadow(color: AppColors.coral.opacity(used ? 0 : 0.35), radius: 10, y: 5)
                        .scaleEffect(used ? 0.86 : 1)
                        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: used)
                }
                .buttonStyle(PressableButtonStyle(scale: 0.88))
                .disabled(!enabled || used)
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.75), value: controller.letters)
    }

    // MARK: Düğmeler

    private func controls(enabled: Bool) -> some View {
        let ready = enabled && controller.currentWord.count >= AnagramController.minLength
        return HStack(spacing: 10) {
            iconButton("arrow.triangle.2.circlepath", enabled: enabled) { controller.shuffle() }
            iconButton("delete.left.fill", enabled: enabled && !controller.picked.isEmpty) { controller.deleteLast() }
            Button {
                controller.submit()
            } label: {
                Text("Gönder")
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(ready ? AppColors.ink : AppColors.textTertiary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(
                        Capsule().fill(ready ? AnyShapeStyle(AppColors.sunsetGradient) : AnyShapeStyle(AppColors.glassFill))
                    )
                    .shadow(color: AppColors.coral.opacity(ready ? 0.4 : 0), radius: 12, y: 6)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.94))
            .disabled(!ready)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: ready)
            Button {
                controller.finishEarly()
            } label: {
                Text("Bitti")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
                    .padding(.horizontal, 16)
                    .frame(height: 54)
                    .glassEffect(.regular.interactive(), in: Capsule())
            }
            .buttonStyle(PressableButtonStyle(scale: 0.94))
            .disabled(!enabled)
        }
    }

    private func iconButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(AppColors.textPrimary.opacity(enabled ? 1 : 0.35))
                .frame(width: 54, height: 54)
                .glassEffect(.regular.interactive(), in: Circle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.9))
        .disabled(!enabled)
    }
}

// MARK: Üst kısım

private struct AnagramHeader: View {
    let controller: AnagramController
    let now: Date

    var body: some View {
        let left = controller.remaining(at: now)
        let urgent = left <= 10
        HStack(spacing: 10) {
            chip(controller.me)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Image(systemName: "timer")
                Text(AnagramStyle.clock(left))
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
        let score = controller.score(of: user)
        let done = controller.finishedEarly.contains(user)
        return HStack(spacing: 8) {
            Text(user.initials)
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(AppColors.ink)
                .frame(width: 30, height: 30)
                .background(Circle().fill(AnagramStyle.tint(user)))
            Text("\(score)")
                .font(.system(size: 20, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(AppColors.textPrimary)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.4, dampingFraction: 0.7), value: score)
            if done {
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
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: done)
    }
}

// MARK: Bulunanlar

private struct AnagramFoundList: View {
    let controller: AnagramController

    var body: some View {
        let list = Array(controller.words(of: controller.me).reversed())
        ScrollView {
            if list.isEmpty {
                Text("Harflere dokunarak kelime kur")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppColors.textTertiary)
                    .padding(.top, 24)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                ForEach(list, id: \.self) { word in
                    HStack(spacing: 6) {
                        Text(WordBook.upper(word))
                            .font(.system(size: 14, weight: .heavy))
                            .foregroundStyle(AppColors.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text("+\(controller.points(word))")
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(AnagramStyle.good)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(Capsule().fill(AppColors.glassFill))
                    .overlay(Capsule().strokeBorder(AppColors.glassStroke, lineWidth: 1))
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.7), value: list.count)
        }
        .scrollIndicators(.hidden)
        .frame(maxHeight: .infinity)
    }
}

// MARK: - Bitiş

private struct AnagramDoneView: View {
    let controller: AnagramController

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Text("7 HARFLİ KELİME")
                    .font(.system(size: 12, weight: .heavy))
                    .tracking(1.5)
                    .foregroundStyle(AppColors.textTertiary)
                Text(WordBook.upper(controller.seedWord))
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(AppColors.ink)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AppColors.paper))
            }
            HStack(alignment: .top, spacing: 14) {
                column(controller.me)
                column(controller.opponent)
            }
            .frame(maxHeight: 360)
            HStack(spacing: 8) {
                ProgressView().tint(AppColors.apricot)
                Text("Sonuçlar yazılıyor…")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColors.plum.opacity(0.92))
    }

    private func column(_ user: UserProfile) -> some View {
        let list = controller.words(of: user).sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
        return VStack(spacing: 8) {
            Text(user == controller.me ? "Sen" : user.firstName)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(AnagramStyle.tint(user))
            Text("\(controller.score(of: user))")
                .font(.system(size: 30, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(AppColors.textPrimary)
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(list, id: \.self) { word in
                        HStack {
                            Text(WordBook.upper(word))
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(AppColors.textPrimary)
                            Spacer(minLength: 4)
                            Text("+\(controller.points(word))")
                                .font(.system(size: 12, weight: .heavy))
                                .foregroundStyle(AnagramStyle.good)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(AppColors.glassFill))
    }
}
