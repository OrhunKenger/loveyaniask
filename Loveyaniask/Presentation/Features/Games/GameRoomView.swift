//
//  GameRoomView.swift
//  Loveyaniask
//
//  Canlı oda (tam ekran, RootView'da sekmelerin üstünde):
//  geri sayım 3-2-1-💥 → oyun → sonuç (kazandın/kaybettin, ödül, rövanş).
//  Bütün oyunlar için ortak; ortadaki oyun ekranı GameController'dan gelir.
//  Rakip koparsa üstte "bağlantı bekleniyor" sayacı çıkar; 20 sn dolarsa
//  maç sunucuda kazanana yazılır ve sonuç ekranı açılır.
//

import SwiftUI

struct GameRoomView: View {
    @Bindable var viewModel: GamesViewModel
    let session: GameSession

    @State private var confirmLeave = false

    private var game: GameInfo? { GameInfo.find(session.match.gameKey) }

    var body: some View {
        ZStack {
            // GlowBackground dokunuşları geçirir; bu katman alttaki sekmelere
            // dokunulmasını engeller (oyun sırasında arkadaki kartlar açılmasın).
            AppColors.plum
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {}
            GlowBackground()

            Group {
                switch session.phase {
                case .countdown:
                    CountdownStage(session: session, game: game)
                        .transition(.opacity)
                case .playing:
                    playing
                        .transition(.opacity.combined(with: .scale(scale: 1.04)))
                case .finished:
                    if session.controller?.holdsFinishedScreen == true {
                        playing
                    } else {
                        GameResultView(viewModel: viewModel, session: session, game: game)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                case .abandoned:
                    abandoned
                        .transition(.opacity)
                }
            }
            .animation(.spring(response: 0.5, dampingFraction: 0.85), value: session.phase)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            topBar
        }
        .confirmationDialog("Pes etmek istiyor musun?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Pes et", role: .destructive) {
                Task { await viewModel.leaveSession() }
            }
        } message: {
            Text("Maç \(session.opponent.dativeName) yazılır.")
        }
    }

    // MARK: - Üst çubuk + bağlantı uyarıları

    private var topBar: some View {
        VStack(spacing: 8) {
            HStack {
                Text("\(game?.emoji ?? "🎮") \(game?.name ?? "Oyun")")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AppColors.textSecondary)
                    .lineLimit(1)
                Spacer()
                if session.phase == .countdown || session.phase == .playing {
                    Button {
                        confirmLeave = true
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(AppColors.textPrimary)
                            .frame(width: 36, height: 36)
                            .glassEffect(.regular.interactive(), in: Circle())
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            }
            .frame(height: 40)

            if session.phase == .countdown || session.phase == .playing {
                if !session.isOnline {
                    banner("wifi.exclamationmark", "Bağlantın koptu, yeniden bağlanıyor…")
                } else if !session.opponentConnected {
                    let left = max(0, Int((GameSession.forfeitAfter - session.opponentSilence).rounded(.up)))
                    banner("antenna.radiowaves.left.and.right.slash",
                           "\(session.opponent.genitiveName) bağlantısı koptu · \(left) sn")
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: session.opponentConnected)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: session.isOnline)
    }

    private func banner(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
            Text(text)
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(AppColors.ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Capsule().fill(AppColors.apricot))
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: - Oyun

    @ViewBuilder
    private var playing: some View {
        if let controller = session.controller {
            controller.makeView()
        } else {
            // Rakibin uygulaması daha yeni: bu oyun bu sürümde yok.
            ComingSoonView(
                symbol: "arrow.down.app.fill",
                title: "Bu oyun bu sürümde yok",
                message: "Uygulamayı güncelleyince oynayabilirsin."
            )
            .padding(32)
        }
    }

    private var abandoned: some View {
        VStack(spacing: 14) {
            Text("🫥").font(.system(size: 64))
            Text("Maç yarım kaldı")
                .font(.system(size: 26, weight: .heavy))
                .foregroundStyle(AppColors.textPrimary)
            Text("İkiniz de ayrıldınız, bu maç sayılmadı.")
                .font(.system(size: 14))
                .foregroundStyle(AppColors.textSecondary)
            Button {
                Task { await viewModel.leaveSession() }
            } label: {
                Text("Kapat")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
                    .padding(.horizontal, 34)
                    .padding(.vertical, 13)
                    .glassEffect(.regular.interactive(), in: Capsule())
            }
            .buttonStyle(PressableButtonStyle())
            .padding(.top, 10)
        }
        .padding(30)
    }
}

// MARK: - Geri sayım

private struct CountdownStage: View {
    let session: GameSession
    let game: GameInfo?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                avatar(session.me)
                Text("vs")
                    .font(.handwritten(34))
                    .foregroundStyle(AppColors.apricot)
                avatar(session.opponent)
            }
            .padding(.top, 30)

            if let prize = session.match.prize {
                Text("🎁 \(prize)")
                    .font(.handwritten(22))
                    .foregroundStyle(AppColors.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AppColors.paper))
                    .rotationEffect(.degrees(-2))
                    .padding(.top, 22)
                    .padding(.horizontal, 30)
            }

            Spacer()

            TimelineView(.animation(minimumInterval: 1 / 20)) { context in
                let remaining = session.localStartDate.timeIntervalSince(context.date)
                let step = Int(remaining.rounded(.up))
                CountdownNumber(step: step)
            }
            .frame(height: 200)

            Spacer()

            Text("Hazır ol…")
                .font(.handwritten(26))
                .foregroundStyle(AppColors.textSecondary)
                .padding(.bottom, 60)
        }
        .frame(maxWidth: .infinity)
    }

    private func avatar(_ user: UserProfile) -> some View {
        VStack(spacing: 6) {
            Text(user.initials)
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(AppColors.ink)
                .frame(width: 76, height: 76)
                .background(Circle().fill(AppColors.sunsetGradient))
                .overlay(Circle().stroke(AppColors.plum, lineWidth: 3))
                .shadow(color: AppColors.coral.opacity(0.4), radius: 16, y: 8)
            Text(user == session.me ? "Sen" : user.firstName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppColors.textSecondary)
        }
    }
}

/// 3 → 2 → 1 → 💥 ; her rakam büyükten küçülerek düşer, her adımda titreşim.
private struct CountdownNumber: View {
    let step: Int

    private var label: String {
        if step > 3 { return "3" }
        if step <= 0 { return "💥" }
        return "\(step)"
    }

    var body: some View {
        ZStack {
            Text(label)
                .font(.system(size: 150, weight: .black))
                .foregroundStyle(AppColors.sunsetGradient)
                .shadow(color: AppColors.coral.opacity(0.5), radius: 30)
                .id(label)
                .transition(.asymmetric(
                    insertion: .scale(scale: 2.2).combined(with: .opacity),
                    removal: .scale(scale: 0.6).combined(with: .opacity)
                ))
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.6), value: label)
        .sensoryFeedback(.impact(weight: .heavy), trigger: label)
    }
}

// MARK: - Sonuç

private struct GameResultView: View {
    @Bindable var viewModel: GamesViewModel
    let session: GameSession
    let game: GameInfo?

    @State private var shown = false
    @State private var burst = 0

    private var match: GameMatch { session.match }
    private var me: UserProfile { session.me }
    private var isCoop: Bool { game?.isCoop ?? false }

    private var title: String {
        if isCoop { return match.score(of: me) > 0 ? "Beraber başardınız!" : "Bu sefer olmadı" }
        if match.winner == me { return "Kazandın!" }
        if match.winner == nil { return "Berabere" }
        return "Kaybettin"
    }

    private var emoji: String {
        if isCoop { return match.score(of: me) > 0 ? "💞" : "🌊" }
        if match.winner == me { return "🏆" }
        if match.winner == nil { return "🤝" }
        return "🥲"
    }

    private var reason: String? {
        let loser = match.winner.map { $0.partner }
        switch match.endReason {
        case .forfeit: return loser.map { $0 == me ? "Bağlantın koptu" : "\($0.genitiveName) bağlantısı koptu" }
        case .resign: return loser.map { $0 == me ? "Pes ettin" : "\($0.firstName) pes etti" }
        default: return nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 20)

            Text(emoji)
                .font(.system(size: 78))
                .scaleEffect(shown ? 1 : 0.3)
                .rotationEffect(.degrees(shown ? 0 : -30))

            Text(title)
                .font(.system(size: 38, weight: .heavy))
                .tracking(-0.8)
                .foregroundStyle(match.winner == me || isCoop ? AnyShapeStyle(AppColors.sunsetGradient) : AnyShapeStyle(AppColors.textPrimary))
                .padding(.top, 6)

            if let reason {
                Text(reason)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(AppColors.textSecondary)
                    .padding(.top, 4)
            }

            HStack(spacing: 16) {
                scoreColumn(me)
                Text("–")
                    .font(.system(size: 34, weight: .heavy))
                    .foregroundStyle(AppColors.textTertiary)
                scoreColumn(me.partner)
            }
            .padding(.top, 26)
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 20)

            if let prize = match.prize, let winner = match.winner {
                VStack(spacing: 2) {
                    Text("🎁 \(prize)")
                        .font(.handwritten(23))
                        .foregroundStyle(AppColors.ink)
                        .multilineTextAlignment(.center)
                    Text(winner == me ? "Ödül senin" : "Ödül \(winner.genitiveName)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppColors.inkSoft)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppColors.paper))
                .rotationEffect(.degrees(-2))
                .padding(.top, 24)
                .padding(.horizontal, 30)
                .opacity(shown ? 1 : 0)
            }

            Spacer(minLength: 20)

            TimelineView(.periodic(from: .now, by: 1)) { _ in
                VStack(spacing: 12) {
                    rematchArea
                }
            }
            .padding(.horizontal, 24)

            Button {
                Task { await viewModel.leaveSession() }
            } label: {
                Text("Kapat")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppColors.textSecondary)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)

            if let error = viewModel.errorMessage {
                Text(error)
                    .font(.system(size: 12.5))
                    .foregroundStyle(AppColors.coral)
                    .padding(.bottom, 10)
            }
        }
        .frame(maxWidth: .infinity)
        .heartBurst(trigger: burst)
        .sensoryFeedback(match.winner == me || isCoop ? .success : .warning, trigger: shown)
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.6).delay(0.1)) { shown = true }
            if match.winner == me || isCoop {
                Task {
                    try? await Task.sleep(for: .seconds(0.35))
                    burst += 1
                    try? await Task.sleep(for: .seconds(0.6))
                    burst += 1
                }
            }
        }
    }

    @ViewBuilder
    private var rematchArea: some View {
        if let offer = viewModel.rematchOffer {
            Text("\(offer.inviter.firstName) rövanş istiyor · \(GameTime.clock(viewModel.remaining(offer)))")
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(AppColors.apricot)
            HStack(spacing: 10) {
                Button {
                    Task { await viewModel.dismiss(offer) }
                } label: {
                    Text("Hayır")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(AppColors.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .glassEffect(.regular.interactive(), in: Capsule())
                }
                .buttonStyle(PressableButtonStyle(scale: 0.96))
                Button {
                    Task { await viewModel.accept(offer) }
                } label: {
                    primaryLabel("Rövanşa varım 🔥")
                }
                .buttonStyle(PressableButtonStyle(scale: 0.96))
            }
            .disabled(viewModel.isBusy)
        } else if let request = viewModel.myRematchRequest {
            HStack(spacing: 8) {
                WaitingDots()
                Text("\(request.invitee.firstName) bekleniyor · \(GameTime.clock(viewModel.remaining(request)))")
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(AppColors.textPrimary)
            }
            .padding(.vertical, 15)
            Button("Vazgeç") {
                Task { await viewModel.dismiss(request) }
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(AppColors.peach)
        } else {
            Button {
                Task { await viewModel.requestRematch() }
            } label: {
                primaryLabel(viewModel.isBusy ? "Gönderiliyor…" : "Rövanş 🔁")
            }
            .buttonStyle(PressableButtonStyle(scale: 0.96))
            .disabled(viewModel.isBusy || !(game?.isPlayable ?? false))
        }
    }

    private func primaryLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 17, weight: .heavy))
            .foregroundStyle(AppColors.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(Capsule().fill(AppColors.sunsetGradient))
            .shadow(color: AppColors.coral.opacity(0.4), radius: 14, y: 8)
    }

    private func scoreColumn(_ user: UserProfile) -> some View {
        VStack(spacing: 2) {
            Text("\(match.score(of: user))")
                .font(.system(size: 52, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(match.winner == user ? AppColors.apricot : AppColors.textPrimary)
            Text(user == me ? "Sen" : user.firstName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppColors.textSecondary)
        }
        .frame(minWidth: 90)
    }
}
