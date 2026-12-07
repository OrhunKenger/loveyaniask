//
//  FoodSwipeView.swift
//  Loveyaniask
//
//  Kart destesi: sağa = isterim, sola = olmaz. İkiniz de aynı yeri
//  sağa kaydırınca eşleşme ekranı açılır.
//

import SwiftUI

struct FoodSwipeView: View {
    @Bindable var viewModel: FoodViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var drag: CGSize = .zero
    @State private var flying = false

    private let threshold: CGFloat = 110

    var body: some View {
        ZStack {
            GlowBackground()

            VStack(spacing: 18) {
                header
                deck
                    .frame(maxHeight: .infinity)
                buttons
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)

            if viewModel.showMatchOverlay, let place = viewModel.matchedSession?.matchedPlace {
                FoodMatchOverlay(
                    place: place,
                    onDirections: {
                        if let url = FoodStyle.directionsURL(place) { openURL(url) }
                    },
                    onClose: {
                        viewModel.dismissMatch()
                        dismiss()
                    }
                )
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: viewModel.showMatchOverlay)
        .sensoryFeedback(.impact(weight: .light), trigger: viewModel.swipedCount(of: viewModel.me))
        .sensoryFeedback(trigger: viewModel.showMatchOverlay) { _, shown in shown ? .success : nil }
    }

    // MARK: Üst

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular.interactive(), in: Circle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text("Ne yiyoruz?")
                    .font(.system(size: 22, weight: .heavy))
                    .foregroundStyle(AppColors.textPrimary)
                if viewModel.total > 0 {
                    Text("\(viewModel.swipedCount(of: viewModel.me)) / \(viewModel.total)")
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(AppColors.textSecondary)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: viewModel.swipedCount(of: viewModel.me))
                }
            }
            Spacer(minLength: 0)

            if viewModel.total > 0 {
                let partner = viewModel.partner
                HStack(spacing: 6) {
                    Text(partner.initials)
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(AppColors.ink)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(partner == .sevval ? AppColors.lilac : AppColors.peach))
                    Text("\(viewModel.swipedCount(of: partner))/\(viewModel.total)")
                        .font(.system(size: 13, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(AppColors.textPrimary)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: viewModel.swipedCount(of: partner))
                }
                .padding(.leading, 4)
                .padding(.trailing, 12)
                .padding(.vertical, 4)
                .background(Capsule().fill(AppColors.glassFill))
                .overlay(Capsule().strokeBorder(AppColors.glassStroke, lineWidth: 1))
            }
        }
    }

    // MARK: Deste

    @ViewBuilder
    private var deck: some View {
        let upcoming = viewModel.upcoming(3)
        if let session = viewModel.activeSession {
            if upcoming.isEmpty {
                finished
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            } else {
                ZStack {
                    ForEach(Array(upcoming.enumerated().reversed()), id: \.element) { depth, index in
                        card(session.places[index], index: index, depth: depth)
                    }
                }
                .animation(.spring(response: 0.45, dampingFraction: 0.75), value: upcoming)
            }
        } else if viewModel.matchedSession == nil {
            VStack(spacing: 14) {
                ProgressView().tint(AppColors.apricot).scaleEffect(1.3)
                Text("Yükleniyor…")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppColors.textSecondary)
            }
        }
    }

    private func card(_ place: FoodPlace, index: Int, depth: Int) -> some View {
        let isTop = depth == 0
        return FoodCardView(place: place)
            .overlay(alignment: .topLeading) {
                if isTop { stamp("İSTERİM", color: Color(hex: "5CC98A"), angle: -14).opacity(Double(max(0, drag.width / threshold))) }
            }
            .overlay(alignment: .topTrailing) {
                if isTop { stamp("OLMAZ", color: AppColors.coral, angle: 14).opacity(Double(max(0, -drag.width / threshold))) }
            }
            .scaleEffect(isTop ? 1 : 1 - CGFloat(depth) * 0.05)
            .offset(y: isTop ? 0 : CGFloat(depth) * 16)
            .offset(isTop ? drag : .zero)
            .rotationEffect(.degrees(isTop ? Double(drag.width / 18) : 0), anchor: .bottom)
            .allowsHitTesting(isTop)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        guard isTop, !flying else { return }
                        drag = value.translation
                    }
                    .onEnded { value in
                        guard isTop, !flying else { return }
                        let predicted = value.predictedEndTranslation.width
                        if value.translation.width > threshold || predicted > 320 {
                            fly(index, liked: true)
                        } else if value.translation.width < -threshold || predicted < -320 {
                            fly(index, liked: false)
                        } else {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { drag = .zero }
                        }
                    }
            )
    }

    private func stamp(_ text: String, color: Color, angle: Double) -> some View {
        Text(text)
            .font(.system(size: 30, weight: .black))
            .tracking(2)
            .foregroundStyle(color)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(color, lineWidth: 4))
            .rotationEffect(.degrees(angle))
            .padding(26)
    }

    private func fly(_ index: Int, liked: Bool) {
        guard !flying else { return }
        flying = true
        withAnimation(.easeIn(duration: 0.24)) {
            drag = CGSize(width: liked ? 700 : -700, height: drag.height + 60)
        } completion: {
            viewModel.swipe(index: index, liked: liked)
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { drag = .zero }
            flying = false
        }
    }

    // MARK: Bitti

    private var finished: some View {
        let both = viewModel.bothFinishedWithoutMatch
        let partner = viewModel.partner
        return VStack(spacing: 16) {
            Image(systemName: both ? "heart.slash.fill" : "hourglass")
                .font(.system(size: 54, weight: .bold))
                .foregroundStyle(AppColors.sunsetGradient)
                .symbolEffect(.pulse, isActive: !both)
            Text(both ? "Ortak bir yer çıkmadı" : "Kartlar bitti")
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(AppColors.textPrimary)
            if both {
                Text("Yeni tur")
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundStyle(AppColors.ink)
                    .frame(width: 200, height: 50)
                    .background(Capsule().fill(AppColors.sunsetGradient))
                    .instantPress(scale: 0.95) {
                        dismiss()
                        viewModel.start()
                    }
            } else {
                HStack(spacing: 8) {
                    WaitingDots()
                    Text("\(partner.firstName) kaydırıyor · \(viewModel.swipedCount(of: partner))/\(viewModel.total)")
                        .monospacedDigit()
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppColors.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Düğmeler

    private var buttons: some View {
        let top = viewModel.nextIndex
        return HStack(spacing: 34) {
            roundButton("xmark", color: AppColors.coral, enabled: top != nil) {
                if let top { fly(top, liked: false) }
            }
            roundButton("heart.fill", color: Color(hex: "5CC98A"), enabled: top != nil) {
                if let top { fly(top, liked: true) }
            }
        }
        .opacity(top == nil ? 0 : 1)
        .animation(.easeOut(duration: 0.2), value: top == nil)
    }

    private func roundButton(_ symbol: String, color: Color, enabled: Bool, action: @escaping () -> Void) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 28, weight: .heavy))
            .foregroundStyle(color)
            .frame(width: 72, height: 72)
            .glassEffect(.regular.interactive(), in: Circle())
            .instantPress(enabled: enabled && !flying, scale: 0.85, action: action)
    }
}

// MARK: - Tek kart

struct FoodCardView: View {
    let place: FoodPlace
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                LinearGradient(colors: FoodStyle.colors(place.c), startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: FoodStyle.symbol(place.c))
                    .font(.system(size: compact ? 58 : 96, weight: .bold))
                    .foregroundStyle(.white.opacity(0.92))
                    .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
                    .phaseAnimator([0.0, 1.0]) { content, phase in
                        content.offset(y: phase * -6)
                    } animation: { _ in .easeInOut(duration: 1.8) }
            }
            .frame(maxWidth: .infinity)
            .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 8) {
                Text(FoodStyle.label(place.c).uppercased(with: Locale(identifier: "tr_TR")))
                    .font(.system(size: 11, weight: .heavy))
                    .tracking(1.3)
                    .foregroundStyle(AppColors.inkSoft)
                Text(place.n)
                    .font(.system(size: compact ? 22 : 28, weight: .heavy))
                    .foregroundStyle(AppColors.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 6) {
                    Image(systemName: "location.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text(FoodStyle.distance(place.d))
                        .font(.system(size: 14, weight: .bold))
                    if !place.a.isEmpty {
                        Text("· \(place.a)")
                            .font(.system(size: 14))
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(AppColors.inkSoft)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColors.paper)
        }
        .frame(maxWidth: .infinity)
        .frame(height: compact ? 300 : nil)
        .frame(maxHeight: compact ? 300 : 540)
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 12)
    }
}

// MARK: - Eşleşme ekranı

struct FoodMatchOverlay: View {
    let place: FoodPlace
    let onDirections: () -> Void
    let onClose: () -> Void

    @State private var appeared = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()

            ForEach(0..<16, id: \.self) { i in
                let angle = Double(i) / 16 * 2 * .pi
                Image(systemName: i.isMultiple(of: 2) ? "heart.fill" : "sparkle")
                    .font(.system(size: i.isMultiple(of: 3) ? 22 : 15, weight: .bold))
                    .foregroundStyle(i.isMultiple(of: 2) ? AppColors.coral : AppColors.apricot)
                    .offset(x: appeared ? cos(angle) * 190 : 0, y: appeared ? sin(angle) * 260 : 0)
                    .opacity(appeared ? 0 : 1)
                    .scaleEffect(appeared ? 1.4 : 0.3)
                    .animation(.easeOut(duration: 1.3).delay(Double(i % 4) * 0.05), value: appeared)
            }

            VStack(spacing: 22) {
                Text("Eşleştiniz!")
                    .font(.system(size: 44, weight: .black))
                    .foregroundStyle(AppColors.sunsetGradient)
                    .scaleEffect(appeared ? 1 : 0.4)
                    .rotationEffect(.degrees(appeared ? 0 : -8))

                FoodCardView(place: place, compact: true)
                    .padding(.horizontal, 30)
                    .offset(y: appeared ? 0 : 80)
                    .opacity(appeared ? 1 : 0)

                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                        Text("Yol tarifi")
                    }
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(AppColors.ink)
                    .frame(width: 240, height: 54)
                    .background(Capsule().fill(AppColors.sunsetGradient))
                    .instantPress(scale: 0.95, action: onDirections)

                    Text("Tamam")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(AppColors.textPrimary)
                        .frame(width: 240, height: 48)
                        .glassEffect(.regular.interactive(), in: Capsule())
                        .instantPress(scale: 0.95, action: onClose)
                }
                .opacity(appeared ? 1 : 0)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.6)) { appeared = true }
        }
    }
}
