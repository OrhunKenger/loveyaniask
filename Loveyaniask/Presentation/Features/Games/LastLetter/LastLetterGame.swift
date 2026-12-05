//
//  LastLetterGame.swift
//  Loveyaniask
//
//  "Son Harf Zinciri" — sırayla kelime yazılır; her kelime bir öncekinin son
//  harfiyle başlar. İlk harf ve ilk başlayan maçın tohumundan (iki telefonda aynı).
//
//  Kurallar:
//  - Her hamle 10 sn; kelime gönderilince sıra hemen rakibe geçer.
//  - Kelime sözlükte olmalı, daha önce kullanılmamış olmalı, "ğ" ile bitmemeli.
//    Geçersiz kelimede süre içinde tekrar denenebilir.
//  - Süresi biten kaybeder.
//
//  Zamanlama: n. hamlenin başlangıcı = maç başlangıcı + önceki hamlelerin süreleri
//  (ms değerleri kanaldan gider, iki telefon aynı saati hesaplar).
//  Süre aşımına sıradaki oyuncunun telefonu karar verir ve "timeout" gönderir;
//  o mesaj hiç gelmezse rakip telefon 4 sn sonra kendisi karar verir.
//

import SwiftUI
import Observation

enum LastLetterGame: GameModule {
    static let key = "last-letter"

    static func makeController(session: GameSession) -> GameController {
        LastLetterController(session: session)
    }
}

/// Bir hamle (kanaldan rakibe gider).
nonisolated struct ChainWord: Codable, Sendable, Equatable {
    /// Hamle sırası (0'dan).
    let k: Int
    let w: String
    /// Hamlenin başından kaç ms sonra gönderildi.
    let ms: Int
}

/// Sıradaki oyuncunun süresi doldu.
nonisolated struct ChainTimeout: Codable, Sendable, Equatable {
    let k: Int
}

// MARK: - Oyun mantığı

@Observable
final class LastLetterController: GameController {
    static let turnTime: TimeInterval = 10
    /// Rakibin "süre doldu" mesajı gelmezse beklenecek ek süre.
    static let fallbackWait: TimeInterval = 4
    /// İlk harf bunlardan biri olur (her biriyle başlayan yüzlerce kelime var).
    static let startLetters: [Character] = Array("abcçdefghiklmnoprsştuyz")

    struct Entry: Identifiable, Equatable {
        let k: Int
        let by: UserProfile
        let word: String
        let ms: Int
        var id: Int { k }
    }

    enum Problem: Equatable {
        case tooShort
        case wrongStart(Character)
        case used
        case endsWithSoftG
        case unknown
        case loading

        var message: String {
            switch self {
            case .tooShort: return "En az 2 harf"
            case .wrongStart(let letter): return "\(WordBook.upper(String(letter))) ile başlamalı"
            case .used: return "Bu kelime kullanıldı"
            case .endsWithSoftG: return "Ğ ile biten kelime olmaz"
            case .unknown: return "Sözlükte yok"
            case .loading: return "Sözlük yükleniyor…"
            }
        }
    }

    struct Rejection: Equatable {
        let problem: Problem
        let id: Int
    }

    let me: UserProfile
    let opponent: UserProfile
    let firstPlayer: UserProfile
    let startLetter: Character

    private(set) var entries: [Entry] = []
    private(set) var isReady = false
    private(set) var rejection: Rejection?
    private(set) var loser: UserProfile?
    private(set) var isDecided = false

    @ObservationIgnored private weak var session: GameSession?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var dictionary: Set<String> = []
    @ObservationIgnored private var used: Set<String> = []
    @ObservationIgnored private var rejectionCounter = 0
    @ObservationIgnored private var sentTimeoutFor: Int?
    private let fallbackStart: Date

    init(session: GameSession) {
        self.session = session
        self.me = session.me
        self.opponent = session.opponent
        self.fallbackStart = session.localStartDate

        var rng = session.makeRandom(stream: 3)
        let letters = LastLetterController.startLetters
        self.startLetter = letters[Int(rng.next() % UInt64(letters.count))]
        let match = session.match
        self.firstPlayer = rng.next() % 2 == 0 ? match.inviter : match.invitee

        let opponent = self.opponent
        session.on("word", as: ChainWord.self) { [weak self] word in
            self?.receive(word, from: opponent)
        }
        session.on("timeout", as: ChainTimeout.self) { [weak self] timeout in
            self?.receiveTimeout(timeout, from: opponent)
        }
        tasks.append(Task { [weak self] in
            let words = await WordBook.load()
            guard let self else { return }
            self.dictionary = words ?? []
            self.isReady = words != nil
        })
        tasks.append(Task { [weak self] in await self?.runLoop() })
    }

    deinit {
        tasks.forEach { $0.cancel() }
    }

    // MARK: GameController

    func makeView() -> AnyView {
        AnyView(LastLetterView(controller: self))
    }

    var currentScores: [UserProfile: Int] {
        [me: wordCount(of: me), opponent: wordCount(of: opponent)]
    }

    func wordCount(of user: UserProfile) -> Int {
        entries.filter { $0.by == user }.count
    }

    // MARK: Sıra + saat

    var turn: Int { entries.count }

    func player(forTurn k: Int) -> UserProfile {
        k % 2 == 0 ? firstPlayer : firstPlayer.partner
    }

    var mover: UserProfile { player(forTurn: turn) }
    var isMyTurn: Bool { mover == me && !isDecided }

    var requiredLetter: Character {
        entries.last?.word.last ?? startLetter
    }

    var startDate: Date { session?.localStartDate ?? fallbackStart }

    func turnStart() -> Date {
        let total = entries.reduce(0) { $0 + $1.ms }
        return startDate.addingTimeInterval(Double(total) / 1000)
    }

    func remaining(at date: Date) -> TimeInterval {
        max(0, min(Self.turnTime, Self.turnTime - date.timeIntervalSince(turnStart())))
    }

    // MARK: Hamle

    /// Kelimeyi dener; kabul edilirse true.
    @discardableResult
    func submit(_ raw: String) -> Bool {
        let now = Date()
        guard isMyTurn, now >= startDate else { return false }
        let elapsed = now.timeIntervalSince(turnStart())
        guard elapsed < Self.turnTime else { return false }

        let word = WordBook.normalize(raw)
        if let problem = check(word) {
            rejectionCounter += 1
            rejection = Rejection(problem: problem, id: rejectionCounter)
            return false
        }
        let ms = min(max(0, Int((elapsed * 1000).rounded())), Int(Self.turnTime * 1000))
        let k = turn
        append(Entry(k: k, by: me, word: word, ms: ms))
        session?.send("word", ChainWord(k: k, w: word, ms: ms))
        rejection = nil
        return true
    }

    private func check(_ word: String) -> Problem? {
        guard isReady else { return .loading }
        guard word.count >= 2 else { return .tooShort }
        guard word.first == requiredLetter else { return .wrongStart(requiredLetter) }
        guard !used.contains(word) else { return .used }
        guard word.last != "ğ" else { return .endsWithSoftG }
        guard dictionary.contains(word) else { return .unknown }
        return nil
    }

    private func append(_ entry: Entry) {
        entries.append(entry)
        used.insert(entry.word)
    }

    private func receive(_ word: ChainWord, from user: UserProfile) {
        guard !isDecided, word.k == turn, player(forTurn: word.k) == user, !word.w.isEmpty else { return }
        let ms = min(max(0, word.ms), Int(Self.turnTime * 1000))
        append(Entry(k: word.k, by: user, word: word.w, ms: ms))
    }

    private func receiveTimeout(_ timeout: ChainTimeout, from user: UserProfile) {
        guard !isDecided, timeout.k == turn, player(forTurn: timeout.k) == user else { return }
        decide(loser: user)
    }

    // MARK: Süre + sonuç

    private func runLoop() async {
        while !Task.isCancelled {
            tick(Date())
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private func tick(_ now: Date) {
        guard !isDecided, let session, session.phase == .playing else { return }
        let over = now.timeIntervalSince(turnStart())
        if mover == me, over >= Self.turnTime {
            if sentTimeoutFor != turn {
                sentTimeoutFor = turn
                session.send("timeout", ChainTimeout(k: turn))
            }
            decide(loser: me)
        } else if mover == opponent, over >= Self.turnTime + Self.fallbackWait {
            decide(loser: opponent)
        }
    }

    private func decide(loser: UserProfile) {
        guard !isDecided else { return }
        self.loser = loser
        isDecided = true
        guard let session else { return }
        let grace: TimeInterval = me == session.match.inviter ? 0.6 : 3
        tasks.append(Task { [weak self] in
            try? await Task.sleep(for: .seconds(grace))
            self?.finishNow()
        })
    }

    private func finishNow() {
        guard let session, session.phase == .playing, let loser else { return }
        session.finish(
            scores: currentScores,
            winner: loser.partner,
            details: ["words": Double(entries.count)]
        )
    }
}

// MARK: - Ekran

private enum ChainStyle {
    static let error = AppColors.coral

    static func tint(_ user: UserProfile) -> Color {
        user == .sevval ? AppColors.lilac : AppColors.peach
    }
}

struct LastLetterView: View {
    let controller: LastLetterController

    @State private var text = ""
    @State private var shakes = 0
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 14) {
            ChainHeader(controller: controller)
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                ChainLetterDial(controller: controller, now: context.date)
            }
            ChainList(controller: controller)
            inputBar
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .overlay {
            if controller.isDecided {
                ChainDoneView(controller: controller)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: controller.isDecided)
        .onAppear {
            focused = true
            prepareTurn()
        }
        .onChange(of: controller.turn) { _, _ in prepareTurn() }
        .onChange(of: controller.rejection) { _, new in
            if new != nil { shakes += 1 }
        }
        .onChange(of: controller.isDecided) { _, decided in
            if decided { focused = false }
        }
        .sensoryFeedback(trigger: controller.turn) { _, _ in
            controller.isMyTurn ? .impact(weight: .medium) : .selection
        }
        .sensoryFeedback(.error, trigger: controller.rejection)
    }

    /// Sıra bana geçince alan gereken harfle dolar.
    private func prepareTurn() {
        guard controller.isMyTurn else { return }
        text = String(controller.requiredLetter)
    }

    private var inputBar: some View {
        let myTurn = controller.isMyTurn
        return VStack(spacing: 8) {
            if let rejection = controller.rejection, myTurn {
                Text(rejection.problem.message)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(ChainStyle.error)
                    .id(rejection.id)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            HStack(spacing: 10) {
                TextField(
                    myTurn ? "\(WordBook.upper(String(controller.requiredLetter))) ile başlayan kelime" : "\(controller.opponent.firstName) yazıyor…",
                    text: $text
                )
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(AppColors.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.send)
                .focused($focused)
                .onSubmit(send)
                .padding(.horizontal, 18)
                .frame(height: 54)
                .glassEffect(.regular, in: Capsule())

                Button(action: send) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 20, weight: .heavy))
                        .foregroundStyle(myTurn ? AppColors.ink : AppColors.textTertiary)
                        .frame(width: 54, height: 54)
                        .background(Circle().fill(myTurn ? AnyShapeStyle(AppColors.sunsetGradient) : AnyShapeStyle(AppColors.glassFill)))
                }
                .buttonStyle(PressableButtonStyle(scale: 0.9))
                .disabled(!myTurn)
            }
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
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: controller.rejection)
        .opacity(myTurn ? 1 : 0.6)
    }

    private func send() {
        if controller.submit(text) {
            text = ""
        }
        focused = true
    }
}

// MARK: Üst kısım

private struct ChainHeader: View {
    let controller: LastLetterController

    var body: some View {
        HStack {
            chip(controller.me)
            Spacer(minLength: 0)
            Image(systemName: "link")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(AppColors.apricot)
            Spacer(minLength: 0)
            chip(controller.opponent)
        }
    }

    private func chip(_ user: UserProfile) -> some View {
        let count = controller.wordCount(of: user)
        let active = controller.mover == user && !controller.isDecided
        return HStack(spacing: 8) {
            Text(user.initials)
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(AppColors.ink)
                .frame(width: 30, height: 30)
                .background(Circle().fill(ChainStyle.tint(user)))
            Text("\(count)")
                .font(.system(size: 20, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(AppColors.textPrimary)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.4, dampingFraction: 0.7), value: count)
        }
        .padding(.leading, 5)
        .padding(.trailing, 14)
        .padding(.vertical, 5)
        .glassEffect(.regular, in: Capsule())
        .overlay(Capsule().strokeBorder(ChainStyle.tint(user), lineWidth: active ? 2 : 0))
        .scaleEffect(active ? 1.05 : 1)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: active)
    }
}

/// Ortadaki büyük harf + sıradakinin süre halkası.
private struct ChainLetterDial: View {
    let controller: LastLetterController
    let now: Date

    var body: some View {
        let mover = controller.mover
        let left = controller.remaining(at: now)
        let fraction = left / LastLetterController.turnTime
        let urgent = left <= 3
        let letter = WordBook.upper(String(controller.requiredLetter))
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(AppColors.textPrimary.opacity(0.1), lineWidth: 7)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(urgent ? ChainStyle.error : ChainStyle.tint(mover),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(letter)
                    .font(.system(size: 52, weight: .black, design: .rounded))
                    .foregroundStyle(AppColors.sunsetGradient)
                    .id(letter + "\(controller.turn)")
                    .transition(.asymmetric(
                        insertion: .scale(scale: 1.8).combined(with: .opacity),
                        removal: .scale(scale: 0.5).combined(with: .opacity)
                    ))
            }
            .frame(width: 104, height: 104)
            .animation(.spring(response: 0.45, dampingFraction: 0.6), value: controller.turn)

            HStack(spacing: 6) {
                if controller.isMyTurn {
                    Text("Sıra sende")
                } else if !controller.isDecided {
                    WaitingDots()
                    Text("\(mover.firstName) düşünüyor")
                }
                if !controller.isDecided {
                    Text("· \(Int(left.rounded(.up)))")
                        .monospacedDigit()
                        .foregroundStyle(urgent ? ChainStyle.error : AppColors.textSecondary)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: Int(left.rounded(.up)))
                }
            }
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(AppColors.textPrimary)
        }
    }
}

// MARK: Zincir

private struct ChainList: View {
    let controller: LastLetterController

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    if controller.entries.isEmpty {
                        Text("İlk kelime \(controller.firstPlayer == controller.me ? "senden" : controller.firstPlayer.ablativeName)")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppColors.textTertiary)
                            .padding(.top, 20)
                    }
                    ForEach(controller.entries) { entry in
                        bubble(entry)
                            .id(entry.k)
                            .transition(.asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.8)),
                                removal: .opacity
                            ))
                    }
                }
                .padding(.vertical, 6)
                .animation(.spring(response: 0.4, dampingFraction: 0.75), value: controller.entries.count)
            }
            .scrollIndicators(.hidden)
            .onChange(of: controller.entries.count) { _, _ in
                guard let last = controller.entries.last else { return }
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                    proxy.scrollTo(last.k, anchor: .bottom)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func bubble(_ entry: LastLetterController.Entry) -> some View {
        let mine = entry.by == controller.me
        return HStack {
            if mine { Spacer(minLength: 40) }
            Text(styled(entry.word))
                .font(.system(size: 19, weight: .bold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(mine ? ChainStyle.tint(entry.by).opacity(0.28) : AppColors.glassFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(ChainStyle.tint(entry.by).opacity(0.5), lineWidth: 1)
                )
            if !mine { Spacer(minLength: 40) }
        }
    }

    /// Son harf vurgulu.
    private func styled(_ word: String) -> AttributedString {
        var head = AttributedString(String(word.dropLast()))
        head.foregroundColor = AppColors.textPrimary
        var tail = AttributedString(String(word.suffix(1)))
        tail.foregroundColor = AppColors.apricot
        return head + tail
    }
}

// MARK: - Bitiş

private struct ChainDoneView: View {
    let controller: LastLetterController

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "hourglass.bottomhalf.filled")
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(AppColors.apricot)
            if let loser = controller.loser {
                Text(loser == controller.me ? "Süren doldu" : "\(loser.genitiveName) süresi doldu")
                    .font(.system(size: 24, weight: .heavy))
                    .foregroundStyle(AppColors.textPrimary)
            }
            Text("\(controller.entries.count) kelimelik zincir")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AppColors.textSecondary)
            HStack(spacing: 8) {
                ProgressView().tint(AppColors.apricot)
                Text("Sonuçlar yazılıyor…")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
            }
            .padding(.top, 6)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColors.plum.opacity(0.88))
    }
}
