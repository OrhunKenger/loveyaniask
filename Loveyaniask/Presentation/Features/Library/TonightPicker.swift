//
//  TonightPicker.swift
//  Loveyaniask
//
//  "Bu akşam ne izlesek?" — sıradaki film/dizi posterleri 3D bir çarkta durur.
//  "Çevir" ile çark 3 tur + rastgele hedefe kadar yavaşlayarak döner; kazanan
//  kayısı halkayla parlar, adı el yazısıyla çıkar, kalpler fışkırır.
//

import SwiftUI

struct TonightPicker: View {
    let pool: [LibraryItem]

    @State private var angle: Double = 0
    @State private var winner: Int?
    @State private var spinning = false
    @State private var burst = 0

    private let cardWidth: CGFloat = 110
    private let cardHeight: CGFloat = 165

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("Bu akşam ")
                    .foregroundStyle(AppColors.textPrimary)
                Text("ne izlesek?")
                    .foregroundStyle(AppColors.sunsetGradient)
            }
            .font(.system(size: 20, weight: .heavy))
            .tracking(-0.3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)

            ZStack {
                ForEach(Array(pool.enumerated()), id: \.element.id) { index, item in
                    card(item, isWinner: winner == index)
                        .modifier(CarouselPlacement(theta: Double(index) * step + angle, radius: 120))
                }
            }
            .frame(height: 210)
            .frame(maxWidth: .infinity)
            .heartBurst(trigger: burst)
            .padding(.top, 6)

            Button(action: spin) {
                Text(spinning ? "Dönüyor…" : "Çevir")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(AppColors.ink)
                    .padding(.horizontal, 34)
                    .padding(.vertical, 13)
                    .background(
                        Capsule()
                            .fill(AppColors.sunsetGradient)
                            .shadow(color: AppColors.coral.opacity(0.45), radius: 13, y: 10)
                    )
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(spinning)

            Text(winner.map { pool[$0].title } ?? " ")
                .font(.handwritten(24))
                .foregroundStyle(AppColors.apricot)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 18)
                .frame(height: 32)
                .padding(.top, 8)
                .opacity(winner == nil ? 0 : 1)
                .offset(y: winner == nil ? 8 : 0)
        }
        .padding(.vertical, 18)
        .background(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [AppColors.coral.opacity(0.28), AppColors.violet.opacity(0.5)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .stroke(AppColors.peach.opacity(0.25), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }

    private var step: Double { 360 / Double(max(pool.count, 1)) }

    private func card(_ item: LibraryItem, isWinner: Bool) -> some View {
        CoverArt(item: item)
            .frame(width: cardWidth, height: cardHeight)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(AppColors.apricot, lineWidth: isWinner ? 3 : 0)
            )
            .shadow(color: isWinner ? AppColors.apricot.opacity(0.6) : .black.opacity(0.5), radius: isWinner ? 20 : 12, y: isWinner ? 0 : 10)
    }

    private func spin() {
        guard !spinning, !pool.isEmpty else { return }
        spinning = true
        withAnimation(.easeOut(duration: 0.3)) { winner = nil }

        let target = Int.random(in: 0..<pool.count)
        let current = ((-angle).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        var delta = Double(target) * step - current
        if delta < 0 { delta += 360 }

        withAnimation(.timingCurve(0.15, 0.85, 0.12, 1, duration: 4.2)) {
            angle -= 360 * 3 + delta
        }

        Task {
            try? await Task.sleep(for: .seconds(4.25))
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                winner = target
            }
            burst += 1
            spinning = false
        }
    }
}

/// Çarktaki kartın yeri: açı (derece) → yatay konum, derinlik ölçeği, saydamlık.
/// Animatable olduğu için dönüşte kartlar düz çizgide değil çember üstünde kayar.
private nonisolated struct CarouselPlacement: ViewModifier, Animatable {
    var theta: Double
    let radius: CGFloat

    var animatableData: Double {
        get { theta }
        set { theta = newValue }
    }

    @MainActor
    func body(content: Content) -> some View {
        let radians = theta * .pi / 180
        let depth = (cos(radians) + 1) / 2   // 1 = önde, 0 = arkada
        return content
            .rotation3DEffect(.degrees(-sin(radians) * 40), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            .scaleEffect(0.55 + 0.45 * depth)
            .offset(x: sin(radians) * radius)
            .opacity(0.25 + 0.75 * depth)
            .zIndex(depth)
    }
}
