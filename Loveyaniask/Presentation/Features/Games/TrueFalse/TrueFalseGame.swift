//
//  TrueFalseGame.swift
//  Loveyaniask
//
//  "Doğru mu Yanlış mı?" — ikinize aynı anda aynı bilim iddiası gelir.
//  10 soru; her soruda 10 sn cevap (ikisi de cevaplayınca beklemeden geçer),
//  ardından 4,5 sn açıklama.
//  Doğru cevap 10 puan + hıza göre 0-5 bonus; yanlış ya da boş 0.
//
//  Zamanlama sunucu saatinden: tur sırası iki telefonda da başlangıç anından
//  hesaplanır, mesajla tur ilerletilmez. Kanaldan sadece cevaplar gider.
//  Sorular sunucuda maça bağlanır (iki telefon aynı listeyi alır).
//  Bitişte önce davet eden, birkaç sn sonra yedek olarak diğeri sonucu yazar
//  (sunucuda ilk gelen geçerli).
//

import SwiftUI
import Observation

enum TrueFalseGame: GameModule {
    static let key = "true-false"

    static func makeController(session: GameSession) -> GameController {
        TrueFalseController(session: session)
    }
}

/// Bir cevap (kanaldan rakibe gider).
nonisolated struct TrueFalseAnswer: Codable, Sendable, Equatable {
    /// Soru sırası (0'dan).
    let q: Int
    let choice: Bool
    /// Soru açıldıktan kaç milisaniye sonra cevaplandı.
    let ms: Int
}

// MARK: - Oyun mantığı

@Observable
final class TrueFalseController: GameController {
    static let questionCount = 10
    static let answerTime: TimeInterval = 10
    static let revealTime: TimeInterval = 4.5
    static var roundTime: TimeInterval { answerTime + revealTime }
    static let basePoints = 10
    static let maxBonus = 5

    enum LoadState: Equatable {
        case loading
        case retrying
        case empty
        case ready
    }

    /// Belli bir andaki durum (saatten hesaplanır).
    enum Stage {
        case waiting
        case round(index: Int, remaining: TimeInterval, reveal: Bool)
        case done
    }

    let me: UserProfile
    let opponent: UserProfile

    private(set) var questions: [TriviaQuestion] = []
    private(set) var loadState: LoadState = .loading
    private(set) var answers: [UserProfile: [Int: TrueFalseAnswer]] = [:]

    @ObservationIgnored private weak var session: GameSession?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []

    init(session: GameSession) {
        self.session = session
        self.me = session.me
        self.opponent = session.opponent

        let opponent = self.opponent
        session.on("answer", as: TrueFalseAnswer.self) { [weak self] answer in
            self?.record(answer, by: opponent)
        }
        tasks.append(Task { [weak self] in await self?.load() })
    }

    deinit {
        tasks.forEach { $0.cancel() }
    }

    // MARK: GameController

    func makeView() -> AnyView {
        AnyView(TrueFalseView(controller: self))
    }

    var currentScores: [UserProfile: Int] {
        [me: totalScore(of: me), opponent: totalScore(of: opponent)]
    }

    // MARK: Zaman çizelgesi

    var rounds: Int { questions.count }

    /// İkisi de cevapladıysa açıklamaya bu kadar sonra geçilir (son dokunuş görünsün).
    static let bothAnsweredPause: TimeInterval = 0.4

    /// Bir sorunun cevap süresi: ikisi de cevapladıysa son cevabın anı (+kısa ara),
    /// yoksa tam süre. İki telefon aynı ms değerlerini kullandığı için aynı sonucu bulur.
    private func answerWindow(_ index: Int) -> TimeInterval {
        guard let a = answers[me]?[index], let b = answers[opponent]?[index] else { return Self.answerTime }
        let last = Double(max(a.ms, b.ms)) / 1000
        return min(Self.answerTime, last + Self.bothAnsweredPause)
    }

    func stage(at date: Date) -> Stage {
        guard loadState == .ready, rounds > 0, let start = session?.localStartDate else { return .waiting }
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

    /// Son açıklamanın bittiği an (şu ana kadarki cevaplara göre).
    private func endDate() -> Date? {
        guard let start = session?.localStartDate, rounds > 0 else { return nil }
        let total = (0..<rounds).reduce(0.0) { $0 + answerWindow($1) + Self.revealTime }
        return start.addingTimeInterval(total)
    }

    // MARK: Cevap

    func answer(_ choice: Bool) {
        guard case .round(let index, let remaining, false) = stage(at: Date()),
              answers[me]?[index] == nil else { return }
        let ms = Int(((Self.answerTime - remaining) * 1000).rounded())
        let answer = TrueFalseAnswer(q: index, choice: choice, ms: ms)
        record(answer, by: me)
        session?.send("answer", answer)
    }

    func answerOf(_ user: UserProfile, question index: Int) -> TrueFalseAnswer? {
        answers[user]?[index]
    }

    private func record(_ answer: TrueFalseAnswer, by user: UserProfile) {
        guard answer.q >= 0, answer.q < Self.questionCount, answers[user]?[answer.q] == nil else { return }
        let ms = min(max(answer.ms, 0), Int(Self.answerTime * 1000))
        answers[user, default: [:]][answer.q] = TrueFalseAnswer(q: answer.q, choice: answer.choice, ms: ms)
    }

    // MARK: Puan

    /// Bir sorudan alınan puan; cevap yoksa nil.
    func points(of user: UserProfile, question index: Int) -> Int? {
        guard index >= 0, index < questions.count, let answer = answers[user]?[index] else { return nil }
        guard answer.choice == questions[index].answer else { return 0 }
        let speed = max(0, 1 - Double(answer.ms) / (Self.answerTime * 1000))
        return Self.basePoints + Int((Double(Self.maxBonus) * speed).rounded())
    }

    /// İlk `count` sorudan toplanan puan.
    func score(of user: UserProfile, firstQuestions count: Int) -> Int {
        let upper = min(count, questions.count)
        guard upper > 0 else { return 0 }
        return (0..<upper).reduce(0) { $0 + (points(of: user, question: $1) ?? 0) }
    }

    func totalScore(of user: UserProfile) -> Int {
        score(of: user, firstQuestions: questions.count)
    }

    func correctCount(of user: UserProfile) -> Int {
        questions.indices.filter { (points(of: user, question: $0) ?? 0) > 0 }.count
    }

    // MARK: Yükleme + bitiş

    private func load() async {
        while !Task.isCancelled {
            guard let session, session.phase == .countdown || session.phase == .playing else { return }
            do {
                let list = try await session.loadTriviaQuestions(count: Self.questionCount)
                questions = list
                loadState = list.isEmpty ? .empty : .ready
                if !list.isEmpty { scheduleFinish() }
                return
            } catch {
                loadState = .retrying
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func scheduleFinish() {
        guard let session else { return }
        // Davet eden hemen yazar; diğeri yedek (gecikmiş cevaplar da gelsin).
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
                "\(me.rawValue)_correct": Double(correctCount(of: me)),
                "\(opponent.rawValue)_correct": Double(correctCount(of: opponent)),
                "questions": Double(rounds)
            ]
        )
    }
}

// MARK: - Ekran

private enum TFColors {
    static let yes = Color(hex: "5CC98A")
    static let no = AppColors.coral
    static let yesInk = Color(hex: "23864F")
    static let noInk = Color(hex: "C93A52")

    static func tint(_ user: UserProfile) -> Color {
        user == .sevval ? AppColors.lilac : AppColors.peach
    }
}

struct TrueFalseView: View {
    let controller: TrueFalseController

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let stage = controller.stage(at: context.date)
            Group {
                switch stage {
                case .waiting:
                    TrueFalseWaitingView(state: controller.loadState)
                        .transition(.opacity)
                case .round(let index, let remaining, let reveal):
                    TrueFalseRoundView(controller: controller, index: index, remaining: remaining, reveal: reveal)
                        .transition(.opacity)
                case .done:
                    TrueFalseDoneView(controller: controller)
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }
            }
        }
    }
}

private struct TrueFalseWaitingView: View {
    let state: TrueFalseController.LoadState

    var body: some View {
        VStack(spacing: 16) {
            if state == .empty {
                Text("🫙").font(.system(size: 56))
                Text("Soru bulunamadı")
                    .font(.system(size: 22, weight: .heavy))
                    .foregroundStyle(AppColors.textPrimary)
            } else {
                ProgressView().tint(AppColors.apricot).scaleEffect(1.3)
                Text(state == .retrying ? "Sorular yüklenemedi, tekrar deneniyor…" : "Sorular hazırlanıyor…")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppColors.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TrueFalseRoundView: View {
    let controller: TrueFalseController
    let index: Int
    let remaining: TimeInterval
    let reveal: Bool

    private var question: TriviaQuestion { controller.questions[index] }
    private var me: UserProfile { controller.me }
    private var opponent: UserProfile { controller.opponent }
    private var myAnswer: TrueFalseAnswer? { controller.answerOf(me, question: index) }
    private var myPoints: Int { controller.points(of: me, question: index) ?? 0 }

    var body: some View {
        VStack(spacing: 18) {
            scoreHeader
            timeBar
            questionCard
            Spacer(minLength: 0)
            if reveal {
                revealRows
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                VStack(spacing: 14) {
                    opponentStatus
                    HStack(spacing: 12) {
                        choiceButton(true)
                        choiceButton(false)
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 24)
        .animation(.spring(response: 0.5, dampingFraction: 0.82), value: index)
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: reveal)
        .sensoryFeedback(trigger: reveal) { _, isReveal in
            guard isReveal else { return nil }
            return myPoints > 0 ? .success : .error
        }
    }

    // MARK: Skor

    private var scoreHeader: some View {
        // Rakibin puanı açıklamada görünür (cevabını önceden ele vermesin).
        let shown = reveal ? index + 1 : index
        return HStack(spacing: 10) {
            scoreChip(me, controller.score(of: me, firstQuestions: shown))
            Spacer(minLength: 0)
            Text("\(index + 1) / \(controller.rounds)")
                .font(.system(size: 15, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(AppColors.textSecondary)
                .contentTransition(.numericText())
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
                .background(Circle().fill(TFColors.tint(user)))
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

    // MARK: Süre

    private var timeBar: some View {
        let fraction = reveal ? 0 : max(0, min(1, remaining / TrueFalseController.answerTime))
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

    // MARK: Soru kartı

    private var questionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text((question.category ?? "Bilim").uppercased())
                .font(.system(size: 11, weight: .heavy))
                .tracking(1.2)
                .foregroundStyle(AppColors.inkSoft)

            Text(question.statement)
                .font(.system(size: 23, weight: .bold))
                .foregroundStyle(AppColors.ink)
                .fixedSize(horizontal: false, vertical: true)

            if reveal {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: question.answer ? "checkmark.circle.fill" : "xmark.circle.fill")
                        Text(question.answer ? "DOĞRU" : "YANLIŞ")
                            .tracking(1)
                    }
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundStyle(question.answer ? TFColors.yesInk : TFColors.noInk)

                    Text(question.explanation)
                        .font(.system(size: 15))
                        .foregroundStyle(AppColors.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(AppColors.paper)
                .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(revealBorder, lineWidth: reveal ? 3 : 0)
        )
        .id(index)
        .transition(.asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .move(edge: .leading).combined(with: .opacity)
        ))
    }

    private var revealBorder: Color {
        guard reveal else { return .clear }
        return myPoints > 0 ? TFColors.yes : TFColors.no
    }

    // MARK: Cevap düğmeleri

    private var opponentStatus: some View {
        HStack(spacing: 8) {
            if controller.answerOf(opponent, question: index) != nil {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(TFColors.tint(opponent))
                Text("\(opponent.firstName) cevapladı")
            } else {
                WaitingDots()
                Text("\(opponent.firstName) düşünüyor")
            }
        }
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(AppColors.textSecondary)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: controller.answerOf(opponent, question: index) != nil)
    }

    private func choiceButton(_ value: Bool) -> some View {
        let color = value ? TFColors.yes : TFColors.no
        let locked = myAnswer != nil
        let selected = myAnswer?.choice == value
        return Button {
            controller.answer(value)
        } label: {
            VStack(spacing: 8) {
                Image(systemName: value ? "checkmark" : "xmark")
                    .font(.system(size: 30, weight: .heavy))
                Text(value ? "Doğru" : "Yanlış")
                    .font(.system(size: 18, weight: .heavy))
            }
            .foregroundStyle(selected ? AppColors.ink : AppColors.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 112)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(selected ? color : color.opacity(0.2))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(color.opacity(selected ? 0 : 0.55), lineWidth: 1.5)
            )
            .shadow(color: color.opacity(selected ? 0.5 : 0), radius: 16, y: 8)
            .scaleEffect(selected ? 1.04 : (locked ? 0.95 : 1))
            .opacity(locked && !selected ? 0.4 : 1)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.94))
        .disabled(locked)
        .animation(.spring(response: 0.35, dampingFraction: 0.6), value: selected)
        .sensoryFeedback(.impact(weight: .medium), trigger: selected)
    }

    // MARK: Açıklama satırları

    private var revealRows: some View {
        VStack(spacing: 10) {
            resultRow(me)
            resultRow(opponent)
        }
    }

    private func resultRow(_ user: UserProfile) -> some View {
        let answer = controller.answerOf(user, question: index)
        let points = controller.points(of: user, question: index) ?? 0
        let said: String = {
            guard let answer else { return "Süre doldu" }
            return answer.choice ? "Doğru dedi" : "Yanlış dedi"
        }()
        return HStack(spacing: 12) {
            Text(user.initials)
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(AppColors.ink)
                .frame(width: 34, height: 34)
                .background(Circle().fill(TFColors.tint(user)))
            VStack(alignment: .leading, spacing: 2) {
                Text(user == me ? "Sen" : user.firstName)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
                Text(said)
                    .font(.system(size: 13))
                    .foregroundStyle(AppColors.textSecondary)
            }
            Spacer(minLength: 0)
            Text(points > 0 ? "+\(points)" : "0")
                .font(.system(size: 22, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(points > 0 ? TFColors.yes : AppColors.textTertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(AppColors.glassFill))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(AppColors.glassStroke, lineWidth: 1))
    }
}

private struct TrueFalseDoneView: View {
    let controller: TrueFalseController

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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func total(_ user: UserProfile) -> some View {
        VStack(spacing: 4) {
            Text("\(controller.totalScore(of: user))")
                .font(.system(size: 34, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(TFColors.tint(user))
            Text(user == controller.me ? "Sen" : user.firstName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppColors.textSecondary)
        }
    }
}
