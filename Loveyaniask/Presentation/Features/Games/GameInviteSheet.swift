//
//  GameInviteSheet.swift
//  Loveyaniask
//
//  Oyuna dokununca açılan sayfa: bu oyundaki kayıt (galibiyetler, en iyi skor),
//  isteğe bağlı ödül, davet gönder → 💌 uçar → "bekleniyor" + kalan süre.
//  Karşı taraf kabul edince oda açılır ve bu sayfa kendiliğinden kapanır.
//

import SwiftUI

struct GameInviteSheet: View {
    let game: GameInfo
    @Bindable var viewModel: GamesViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var prize = ""
    /// Kasa Kırıcı: şifrenin hane sayısı.
    @State private var digits = SafeCrackerController.defaultDigits
    @State private var planeFlying = false
    @State private var planeVisible = false
    @FocusState private var prizeFocused: Bool

    private var partner: UserProfile { viewModel.currentUser.partner }

    var body: some View {
        let record = GameStats(allMatches: viewModel.matches, period: .all).record(for: game.id)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Text(game.emoji).font(.system(size: 44))
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.name)
                        .font(.system(size: 24, weight: .heavy))
                        .tracking(-0.4)
                        .foregroundStyle(AppColors.textPrimary)
                    Text(game.isCoop ? "\(game.category) · ortak oyun" : game.category)
                        .font(.system(size: 13))
                        .foregroundStyle(AppColors.textSecondary)
                }
            }

            HStack(spacing: 8) {
                recordBox("\(record.wins(of: .orhun))", UserProfile.orhun.firstName)
                recordBox(bestScoreText(record), "En iyi skor")
                recordBox("\(record.wins(of: .sevval))", UserProfile.sevval.firstName)
            }
            .padding(.vertical, 16)

            HStack(spacing: 10) {
                Text("🎁").font(.system(size: 20))
                TextField("Ödül yaz (isteğe bağlı)", text: $prize)
                    .font(.handwritten(20))
                    .foregroundStyle(AppColors.ink)
                    .tint(AppColors.coral)
                    .focused($prizeFocused)
                    .submitLabel(.done)
                    .onChange(of: prize) { _, new in
                        if new.count > 140 { prize = String(new.prefix(140)) }
                    }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(AppColors.paper))
            .disabled(viewModel.outgoingInvite != nil)

            if game.id == SafeCrackerGame.key {
                digitPicker
                    .padding(.top, 12)
                    .disabled(viewModel.outgoingInvite != nil)
            }

            TimelineView(.periodic(from: .now, by: 1)) { _ in
                VStack(spacing: 0) {
                    actionArea
                }
            }
            .padding(.top, 14)

            if let error = viewModel.errorMessage {
                Text(error)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(AppColors.coral)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            if planeVisible {
                Text("💌")
                    .font(.system(size: 30))
                    .rotationEffect(.degrees(planeFlying ? 25 : 0))
                    .scaleEffect(planeFlying ? 0.4 : 1)
                    .offset(x: planeFlying ? 150 : 0, y: planeFlying ? -380 : -150)
                    .opacity(planeFlying ? 0 : 1)
                    .allowsHitTesting(false)
            }
        }
        .background(AppColors.plum)
        .presentationDetents([.height(game.id == SafeCrackerGame.key ? 520 : 450)])
        .presentationDragIndicator(.visible)
        .onAppear { viewModel.errorMessage = nil }
        // Davet kabul edildi → oda açıldı; sayfa yolu açsın.
        .onChange(of: viewModel.session?.match.id) { _, id in
            if id != nil { dismiss() }
        }
    }

    // MARK: - Alt alan: gönder / bekleniyor / engelli

    @ViewBuilder
    private var actionArea: some View {
        if let invite = viewModel.outgoingInvite, invite.gameKey == game.id {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    WaitingDots()
                    Text("\(partner.firstName) bekleniyor")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppColors.textPrimary)
                    Text(GameTime.clock(viewModel.remaining(invite)))
                        .font(.system(size: 15, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(AppColors.apricot)
                        .contentTransition(.numericText(countsDown: true))
                }
                Button("Daveti geri çek") {
                    Task { await viewModel.dismiss(invite) }
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppColors.peach)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .transition(.opacity.combined(with: .scale(scale: 0.95)))
        } else if !game.isPlayable {
            sendLabel("\(partner.accusativeName) davet et · Yakında", enabled: false)
            note("Bu oyun henüz hazır değil.")
        } else if viewModel.incomingInvite != nil {
            sendLabel("\(partner.accusativeName) davet et", enabled: false)
            note("Önce \(partner.genitiveName) davetini yanıtla.")
        } else if viewModel.outgoingInvite != nil || viewModel.session != nil {
            sendLabel("\(partner.accusativeName) davet et", enabled: false)
            note("Açık bir davet ya da maç var.")
        } else {
            Button(action: send) {
                sendLabel(viewModel.isBusy ? "Gönderiliyor…" : "\(partner.accusativeName) davet et", enabled: true)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.96))
            .disabled(viewModel.isBusy)
            note("\(partner.firstName) 5 dakika içinde kabul ederse başlarsınız.")
        }
    }

    private func send() {
        prizeFocused = false
        let trimmed = prize.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            let options: [String: Double] = game.id == SafeCrackerGame.key ? ["digits": Double(digits)] : [:]
            let ok = await viewModel.invite(game: game, prize: trimmed.isEmpty ? nil : trimmed, options: options)
            guard ok else { return }
            planeVisible = true
            withAnimation(.timingCurve(0.5, 0, 0.3, 1, duration: 1.1)) { planeFlying = true }
            try? await Task.sleep(for: .seconds(1.2))
            planeVisible = false
            planeFlying = false
        }
    }

    // MARK: - Parçalar

    private var digitPicker: some View {
        HStack(spacing: 12) {
            Image(systemName: "number")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AppColors.apricot)
            Text("Hane sayısı")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AppColors.textPrimary)
            Spacer(minLength: 0)
            stepButton("minus", enabled: digits > SafeCrackerController.digitRange.lowerBound) { digits -= 1 }
            Text("\(digits)")
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AppColors.textPrimary)
                .contentTransition(.numericText())
                .animation(.snappy, value: digits)
                .frame(minWidth: 30)
            stepButton("plus", enabled: digits < SafeCrackerController.digitRange.upperBound) { digits += 1 }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(AppColors.textPrimary.opacity(0.07)))
        .sensoryFeedback(.selection, trigger: digits)
    }

    private func stepButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .heavy))
                .foregroundStyle(AppColors.textPrimary.opacity(enabled ? 1 : 0.3))
                .frame(width: 36, height: 36)
                .glassEffect(.regular.interactive(), in: Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(!enabled)
    }

    private func sendLabel(_ title: String, enabled: Bool) -> some View {
        Text(title)
            .font(.system(size: 17, weight: .heavy))
            .foregroundStyle(AppColors.ink)
            .frame(maxWidth: .infinity)
            .padding(16)
            .background(Capsule().fill(AppColors.sunsetGradient))
            .shadow(color: AppColors.coral.opacity(enabled ? 0.4 : 0), radius: 14, y: 8)
            .opacity(enabled ? 1 : 0.5)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5))
            .foregroundStyle(AppColors.textSecondary)
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
            .padding(.top, 10)
    }

    private func bestScoreText(_ record: GameRecord) -> String {
        let best = max(record.bestScore(of: .orhun), record.bestScore(of: .sevval))
        return record.played == 0 ? "—" : "\(best)"
    }

    private func recordBox(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 22, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(AppColors.textPrimary)
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(AppColors.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(AppColors.textPrimary.opacity(0.07)))
    }
}
