//
//  GamesView.swift
//  Loveyaniask
//
//  Oyunlar sekmesi (taslak: taslaklar/oyunlar.html, v1).
//  Skor tablosu (galibiyet, dönem seçimi), gelen/giden davet, Beraber,
//  Kapışma oyunları, kazanılan ödüller ve son maçlar — hepsi gerçek maçlardan.
//  Canlı oda (geri sayım, oyun, sonuç) RootView'da tam ekran açılır.
//  Henüz yazılmamış oyunlar "Yakında" görünür (GameCatalog'da olmayanlar).
//

import SwiftUI

struct GamesView: View {
    @Bindable var viewModel: GamesViewModel
    var isActive: Bool = true

    @State private var selectedGame: GameInfo?
    @State private var showingCoop = false

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    private var me: UserProfile { viewModel.currentUser }

    var body: some View {
        let stats = viewModel.stats
        let allTime = GameStats(allMatches: viewModel.matches, period: .all)

        ZStack {
            GlowBackground()
            FloatingHearts(isActive: isActive, period: 1.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Oyunlar")
                        .font(.system(size: 34, weight: .heavy))
                        .tracking(-0.8)
                        .foregroundStyle(AppColors.textPrimary)
                        .padding(.horizontal, 2)
                        .padding(.top, 8)
                        .padding(.bottom, 14)
                        .enter(0)

                    scoreboard(stats)
                        .enter(0.06)

                    inviteArea
                        .enter(0.12)

                    header("Beraber", trailing: "bugünün bulmacası")
                        .enter(0.18)
                    coopCard
                        .enter(0.22)

                    header("Kapışma", trailing: "\(GameInfo.all.count) oyun")
                        .enter(0.28)
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(Array(GameInfo.all.enumerated()), id: \.element.id) { index, game in
                            Button {
                                selectedGame = game
                            } label: {
                                GameTile(game: game, record: allTime.record(for: game.id), floatDelay: Double(index) * 0.3)
                            }
                            .buttonStyle(PressableButtonStyle(scale: 0.96))
                        }
                    }
                    .enter(0.32)

                    let prizes = viewModel.recentMatches.filter { $0.prize != nil && $0.winner != nil }
                    header("Kazanılan ödüller", trailing: prizes.isEmpty ? nil : "\(prizes.count)")
                        .enter(0.38)
                    if prizes.isEmpty {
                        emptyCard("🎁", "Henüz ödül yok", "Davette ödül yazılırsa kazananın ödülü burada görünür.")
                            .enter(0.42)
                    } else {
                        VStack(spacing: 10) {
                            ForEach(prizes.prefix(5)) { match in
                                PrizeTicket(match: match)
                            }
                        }
                        .enter(0.42)
                    }

                    header("Son maçlar", trailing: nil)
                        .enter(0.48)
                    if viewModel.recentMatches.isEmpty {
                        emptyCard("🏁", "Henüz maç yok", "İlk kapışmadan sonra skorlar burada görünecek.")
                            .enter(0.52)
                    } else {
                        historyCard
                            .enter(0.52)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .sheet(item: $selectedGame) { game in
            GameInviteSheet(game: game, viewModel: viewModel)
        }
        .sheet(isPresented: $showingCoop) {
            ComingSoonSheet(
                symbol: "square.grid.3x3.fill",
                title: "Çengel Bulmaca",
                message: "İkiniz aynı tahtada beraber çözeceksiniz; ikiniz de puan alacaksınız."
            )
        }
    }

    // MARK: - Skor tablosu

    private func scoreboard(_ stats: GameStats) -> some View {
        let orhunWins = stats.wins(of: .orhun)
        let sevvalWins = stats.wins(of: .sevval)
        let share = stats.winShare(of: .orhun)
        let orhunStreak = stats.currentStreak(of: .orhun)
        let sevvalStreak = stats.currentStreak(of: .sevval)
        let streak = max(orhunStreak, sevvalStreak)
        let streakOwner: UserProfile? = streak == 0 ? nil : (orhunStreak > sevvalStreak ? .orhun : .sevval)

        return VStack(spacing: 0) {
            HStack(alignment: .center) {
                player(.orhun, wins: orhunWins, leads: orhunWins > sevvalWins, gradient: AppColors.sunsetGradient)
                Text("vs")
                    .font(.handwritten(30))
                    .foregroundStyle(AppColors.apricot)
                    .padding(.horizontal, 8)
                player(.sevval, wins: sevvalWins, leads: sevvalWins > orhunWins,
                       gradient: LinearGradient(colors: [AppColors.lilac, AppColors.coral], startPoint: .topLeading, endPoint: .bottomTrailing))
            }

            // Galibiyet payı çubuğu (maç yoksa yarı yarıya).
            GeometryReader { geo in
                let usable = geo.size.width - 2
                HStack(spacing: 2) {
                    UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 6)
                        .fill(AppColors.sunsetGradient)
                        .frame(width: max(6, usable * CGFloat(share)))
                    UnevenRoundedRectangle(bottomTrailingRadius: 6, topTrailingRadius: 6)
                        .fill(LinearGradient(colors: [AppColors.coral, AppColors.lilac], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, usable * CGFloat(1 - share)))
                }
                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: share)
            }
            .frame(height: 10)
            .background(Capsule().fill(AppColors.textPrimary.opacity(0.1)))
            .padding(.horizontal, 4)
            .padding(.top, 14)
            .padding(.bottom, 10)

            HStack {
                miniStat("\(orhunWins)", " galibiyet")
                Spacer()
                miniStat("seri ", streakOwner.map { "\(streak) · \($0.firstName)" } ?? "0")
                Spacer()
                miniStat("\(sevvalWins)", " galibiyet")
            }
            .padding(.horizontal, 4)

            HStack(spacing: 6) {
                ForEach(GameStatsPeriod.allCases) { period in
                    let selected = viewModel.period == period
                    Text(period.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(selected ? AppColors.textPrimary : AppColors.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(AppColors.textPrimary.opacity(selected ? 0.16 : 0.06)))
                        .contentShape(Capsule())
                        .onTapGesture {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { viewModel.period = period }
                        }
                }
            }
            .padding(.top, 14)
            .sensoryFeedback(.selection, trigger: viewModel.period)
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 16)
        .sunsetCard(padding: 0)
    }

    private func player(_ profile: UserProfile, wins: Int, leads: Bool, gradient: LinearGradient) -> some View {
        VStack(spacing: 0) {
            Text(profile.initials)
                .font(.system(size: 19, weight: .heavy))
                .foregroundStyle(AppColors.ink)
                .frame(width: 62, height: 62)
                .background(Circle().fill(gradient))
                .overlay(Circle().stroke(AppColors.plum, lineWidth: 3))
                .shadow(color: AppColors.coral.opacity(0.3), radius: 12, y: 6)
                .overlay(alignment: .top) {
                    if leads {
                        Text("👑")
                            .font(.system(size: 22))
                            .rotationEffect(.degrees(-12))
                            .offset(x: -18, y: -16)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            Text(profile.firstName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppColors.textSecondary)
                .padding(.top, 8)
            Text("\(wins)")
                .font(.system(size: 30, weight: .heavy))
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(AppColors.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: wins)
        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: leads)
    }

    private func miniStat(_ a: String, _ b: String) -> some View {
        HStack(spacing: 0) {
            Text(a).foregroundStyle(a.first?.isNumber == true ? AppColors.textPrimary : AppColors.textSecondary)
            Text(b).foregroundStyle(b.first?.isNumber == true ? AppColors.textPrimary : AppColors.textSecondary)
        }
        .font(.system(size: 12.5, weight: .medium))
    }

    // MARK: - Davetler

    @ViewBuilder
    private var inviteArea: some View {
        // Davet varken her saniye yenile (kalan süre, süresi dolunca kaybolma).
        if viewModel.matches.contains(where: { $0.status == .invited }) {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                if let invite = viewModel.incomingInvite {
                    IncomingInviteCard(
                        invite: invite,
                        remaining: viewModel.remaining(invite),
                        isBusy: viewModel.isBusy,
                        onAccept: { Task { await viewModel.accept(invite) } },
                        onDecline: { Task { await viewModel.dismiss(invite) } }
                    )
                    .padding(.top, 14)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                } else if let invite = viewModel.outgoingInvite, selectedGame == nil {
                    OutgoingInviteCard(
                        invite: invite,
                        remaining: viewModel.remaining(invite),
                        onCancel: { Task { await viewModel.dismiss(invite) } }
                    )
                    .padding(.top, 14)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
        }
    }

    // MARK: - Beraber: çengel bulmaca

    private var coopCard: some View {
        Button {
            showingCoop = true
        } label: {
            HStack(spacing: 14) {
                MiniCrossword()
                VStack(alignment: .leading, spacing: 0) {
                    Text("Çengel Bulmaca")
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundStyle(AppColors.textPrimary)
                    Text("Yakında · ikiniz aynı tahtada")
                        .font(.system(size: 13))
                        .foregroundStyle(AppColors.textSecondary)
                        .padding(.top, 2)
                    Capsule()
                        .fill(AppColors.textPrimary.opacity(0.1))
                        .frame(width: 180, height: 7)
                        .padding(.top, 9)
                }
                Spacer(minLength: 0)
            }
            .sunsetCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }

    // MARK: - Son maçlar

    private var historyCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(viewModel.recentMatches.prefix(8).enumerated()), id: \.element.id) { index, match in
                if index > 0 {
                    Rectangle().fill(AppColors.textPrimary.opacity(0.07)).frame(height: 1)
                }
                HistoryRow(match: match)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous).fill(AppColors.glassFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(AppColors.glassStroke, lineWidth: 1)
        )
    }

    // MARK: - Ortak

    private func header(_ title: String, trailing: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 21, weight: .bold))
                .tracking(-0.3)
                .foregroundStyle(AppColors.textPrimary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColors.textTertiary)
            }
        }
        .padding(.horizontal, 2)
        .padding(.top, 24)
        .padding(.bottom, 12)
    }

    private func emptyCard(_ emoji: String, _ title: String, _ message: String) -> some View {
        HStack(spacing: 14) {
            Text(emoji).font(.system(size: 26))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppColors.textPrimary)
                Text(message)
                    .font(.system(size: 12.5))
                    .foregroundStyle(AppColors.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .sunsetCard(cornerRadius: 24, padding: 14)
    }
}

// MARK: - Oyun listesi

/// id = veritabanındaki game_key (küçük harf, tire) ve GameCatalog anahtarı.
struct GameInfo: Identifiable, Hashable {
    let id: String
    let emoji: String
    let name: String
    let category: String
    let color1: Color
    let color2: Color
    var isCoop: Bool = false

    var isPlayable: Bool { GameCatalog.isPlayable(id) }

    static func find(_ key: String) -> GameInfo? {
        all.first { $0.id == key }
    }

    static let all: [GameInfo] = [
        GameInfo(id: "last-letter", emoji: "🔗", name: "Son Harf Zinciri", category: "Kelime", color1: AppColors.rose, color2: AppColors.violet),
        GameInfo(id: "anagram", emoji: "🌀", name: "Anagram Sprint", category: "Kelime", color1: AppColors.coral.opacity(0.6), color2: AppColors.violet),
        GameInfo(id: "quiz", emoji: "🧠", name: "Bilgi Yarışması", category: "Bilgi", color1: AppColors.violet, color2: AppColors.rose),
        GameInfo(id: "estimate", emoji: "📏", name: "Tahmin Ustası", category: "Bilim", color1: AppColors.peach.opacity(0.53), color2: AppColors.violet),
        GameInfo(id: "where-are-we", emoji: "📍", name: "Neredeyiz?", category: "Bilgi", color1: AppColors.rose, color2: AppColors.plum),
        GameInfo(id: "true-false", emoji: "🔬", name: "Doğru mu Yanlış mı?", category: "Bilim", color1: AppColors.violet, color2: AppColors.coral.opacity(0.4)),
        GameInfo(id: "know-me", emoji: "💞", name: "Beni Ne Kadar Tanıyorsun?", category: "Biz", color1: AppColors.coral.opacity(0.53), color2: AppColors.rose),
        GameInfo(id: "same-wave", emoji: "🧲", name: "Aynı Dalga", category: "Biz", color1: AppColors.rose, color2: AppColors.apricot.opacity(0.33), isCoop: true),
        GameInfo(id: "memory-ladder", emoji: "🪜", name: "Hafıza Merdiveni", category: "Refleks", color1: AppColors.violet, color2: AppColors.rose),
        GameInfo(id: "safe-cracker", emoji: "🔐", name: "Kasa Kırıcı", category: "Zeka", color1: AppColors.apricot.opacity(0.4), color2: AppColors.violet)
    ]
}

private struct GameTile: View {
    let game: GameInfo
    let record: GameRecord
    let floatDelay: Double

    @State private var float = false

    private var subtitle: String {
        guard game.isPlayable else { return game.isCoop ? "Ortak · yakında" : "Yakında" }
        guard record.played > 0 else { return game.isCoop ? "Ortak · oyna" : "Oyna" }
        if game.id == SameWaveGame.key {
            let best = SameWaveController.recordText(bestScore: record.bestScore(of: .orhun))
            return "\(record.played) maç" + (best.map { " · \($0)" } ?? "")
        }
        if game.isCoop { return "\(record.played) maç · en iyi \(record.bestScore(of: .orhun))" }
        return "O \(record.wins(of: .orhun)) – \(record.wins(of: .sevval)) Ş"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(game.emoji)
                .font(.system(size: 30))
                .offset(y: float ? -4 : 0)
                .rotationEffect(.degrees(float ? -4 : 2))
            Text(game.name)
                .font(.system(size: 15.5, weight: .heavy))
                .foregroundStyle(AppColors.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            Text(subtitle)
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(game.isPlayable ? AppColors.apricot : AppColors.textSecondary)
                .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .padding(14)
        .background(
            LinearGradient(colors: [game.color1, game.color2], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .overlay(
            LinearGradient(
                stops: [.init(color: .white.opacity(0.14), location: 0), .init(color: .clear, location: 0.4)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .allowsHitTesting(false)
        )
        .overlay(alignment: .topTrailing) {
            Text(game.category)
                .font(.system(size: 10.5, weight: .heavy))
                .foregroundStyle(AppColors.textPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(AppColors.plum.opacity(0.45)))
                .padding(12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(AppColors.glassStroke, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onAppear {
            guard !float else { return }
            withAnimation(.easeInOut(duration: 1.75).repeatForever(autoreverses: true).delay(floatDelay)) {
                float = true
            }
        }
    }
}

/// Coop kartındaki minik bulmaca deseni (taslaktaki 5x5).
private struct MiniCrossword: View {
    // a = şeftali (Orhun), b = leylak (Şevval), k = boş kare, . = beyaz
    private let pattern = Array("aaakbb.abbbka.kaa..bkbbb.")

    var body: some View {
        let rows = (0..<5).map { r in Array(pattern[(r * 5)..<(r * 5 + 5)]) }
        VStack(spacing: 2) {
            ForEach(0..<5, id: \.self) { r in
                HStack(spacing: 2) {
                    ForEach(0..<5, id: \.self) { c in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(color(rows[r][c]))
                            .frame(width: 15, height: 15)
                    }
                }
            }
        }
        .rotationEffect(.degrees(-4))
    }

    private func color(_ ch: Character) -> Color {
        switch ch {
        case "a": return AppColors.peach
        case "b": return AppColors.lilac
        case "k": return .clear
        default: return AppColors.paper
        }
    }
}

// MARK: - Davet kartları

/// Bana gelen davet: sallanan emoji, nabız gibi parlayan çerçeve, kalan süre.
private struct IncomingInviteCard: View {
    let invite: GameMatch
    let remaining: TimeInterval
    let isBusy: Bool
    var onAccept: () -> Void
    var onDecline: () -> Void

    @State private var glow = false
    @State private var burst = 0

    private var game: GameInfo? { GameInfo.find(invite.gameKey) }

    var body: some View {
        HStack(spacing: 12) {
            Text(game?.emoji ?? "🎮")
                .font(.system(size: 26))
                .keyframeAnimator(initialValue: 0.0, repeating: true) { view, angle in
                    view.rotationEffect(.degrees(angle))
                } keyframes: { _ in
                    KeyframeTrack {
                        CubicKeyframe(-14, duration: 0.18)
                        CubicKeyframe(12, duration: 0.18)
                        CubicKeyframe(0, duration: 0.18)
                        LinearKeyframe(0, duration: 1.26)
                    }
                }

            VStack(alignment: .leading, spacing: 2) {
                Text("\(invite.inviter.firstName) seni \(game?.name ?? "oyuna") çağırıyor")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
                    .lineLimit(2)
                Text(invite.prize.map { "Ödül: \($0)" } ?? "Kalan \(GameTime.clock(remaining))")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(AppColors.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button(action: onDecline) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AppColors.textSecondary)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(AppColors.textPrimary.opacity(0.08)))
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(isBusy)

            Button {
                burst += 1
                onAccept()
            } label: {
                Group {
                    if isBusy {
                        ProgressView().tint(AppColors.ink)
                    } else {
                        Text("Kabul")
                    }
                }
                .font(.system(size: 14, weight: .heavy))
                .foregroundStyle(AppColors.ink)
                .frame(minWidth: 52)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Capsule().fill(AppColors.sunsetGradient))
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(isBusy)
            .heartBurst(trigger: burst)
        }
        .padding(.vertical, 12)
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [AppColors.coral.opacity(0.3), AppColors.violet.opacity(0.55)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(AppColors.peach.opacity(0.35), lineWidth: 1)
        )
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(AppColors.coral.opacity(glow ? 0.14 : 0), lineWidth: 12)
        )
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { glow = true }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: invite.id)
    }
}

/// Benim attığım, cevap bekleyen davet.
private struct OutgoingInviteCard: View {
    let invite: GameMatch
    let remaining: TimeInterval
    var onCancel: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text("💌").font(.system(size: 24))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("\(invite.invitee.firstName) bekleniyor")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(AppColors.textPrimary)
                    WaitingDots()
                }
                Text("\(GameInfo.find(invite.gameKey)?.name ?? "Oyun") · \(GameTime.clock(remaining))")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(AppColors.textSecondary)
            }
            Spacer(minLength: 4)
            Button("Geri çek", action: onCancel)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppColors.peach)
        }
        .sunsetCard(cornerRadius: 24, padding: 14)
    }
}

/// Üç zıplayan nokta ("bekleniyor").
struct WaitingDots: View {
    var color: Color = AppColors.apricot

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(color)
                        .frame(width: 5, height: 5)
                        .offset(y: -3 * max(0, sin((t * 5) - Double(i) * 0.7)))
                }
            }
        }
        .frame(height: 10)
    }
}

// MARK: - Ödül bileti ve maç satırı

private struct PrizeTicket: View {
    let match: GameMatch

    var body: some View {
        HStack(spacing: 0) {
            Text("🎁")
                .font(.system(size: 26))
                .frame(width: 62)
                .frame(maxHeight: .infinity)
                .background(AppColors.sunsetGradient)
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .stroke(style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
                        .foregroundStyle(AppColors.ink.opacity(0.25))
                        .frame(width: 1)
                        .padding(.vertical, 6)
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(match.prize ?? "")
                    .font(.handwritten(21))
                    .foregroundStyle(AppColors.ink)
                    .lineLimit(2)
                Text("\(match.winner?.firstName ?? "") kazandı · \(GameInfo.find(match.gameKey)?.name ?? "Oyun") · \(GameTime.shortDate(match.finishedAt ?? match.createdAt))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColors.inkSoft)
                    .lineLimit(1)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(AppColors.paper)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 11, y: 10)
    }
}

private struct HistoryRow: View {
    let match: GameMatch

    var body: some View {
        HStack(spacing: 12) {
            Text(GameInfo.find(match.gameKey)?.emoji ?? "🎮")
                .font(.system(size: 20))
            VStack(alignment: .leading, spacing: 1) {
                Text(GameInfo.find(match.gameKey)?.name ?? "Oyun")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(AppColors.textPrimary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppColors.textTertiary)
            }
            Spacer(minLength: 6)
            Text("\(match.score(of: .orhun)) – \(match.score(of: .sevval))")
                .font(.system(size: 15, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(AppColors.textPrimary)
            Text(match.winner.map { String($0.firstName.prefix(1)) } ?? "=")
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(AppColors.apricot)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(AppColors.apricot.opacity(0.18)))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var subtitle: String {
        let date = GameTime.shortDate(match.finishedAt ?? match.createdAt)
        switch match.endReason {
        case .forfeit: return "\(date) · bağlantı koptu"
        case .resign: return "\(date) · pes edildi"
        default: return date
        }
    }
}

// MARK: - Zaman metinleri

enum GameTime {
    /// 272 → "4:32"
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// "Bugün 22:14" / "Dün 22:14" / "30 Kas"
    static func shortDate(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Bugün " + time.string(from: date) }
        if calendar.isDateInYesterday(date) { return "Dün " + time.string(from: date) }
        return day.string(from: date).replacingOccurrences(of: ".", with: "")
    }

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMM"
        return f
    }()
}

// MARK: - Türkçe ekler

extension UserProfile {
    /// "Orhun'u" / "Şevval'i" (davet et)
    var accusativeName: String {
        switch self {
        case .orhun: return "Orhun'u"
        case .sevval: return "Şevval'i"
        }
    }

    /// "Orhun'un" / "Şevval'in" (bağlantısı, daveti)
    var genitiveName: String {
        switch self {
        case .orhun: return "Orhun'un"
        case .sevval: return "Şevval'in"
        }
    }

    /// "Orhun'a" / "Şevval'e" (yazılır)
    var dativeName: String {
        switch self {
        case .orhun: return "Orhun'a"
        case .sevval: return "Şevval'e"
        }
    }

    /// "Orhun'dan", "Şevval'den"
    var ablativeName: String {
        switch self {
        case .orhun: return "Orhun'dan"
        case .sevval: return "Şevval'den"
        }
    }
}
