//
//  SpecialDaysSection.swift
//  Loveyaniask
//
//  Ana sayfada özel günler: bantla yapıştırılmış, hafif eğik polaroidler.
//  Dokununca kart kalkar, kalpler fışkırır, sonra detay açılır.
//  Yaklaşan (≤20 gün) günün fotoğraf alanı yavaşça parlar.
//  Basılı tutunca (eklenen günlerde) düzenle / sil.
//

import SwiftUI

struct SpecialDaysSection: View {
    @Bindable var viewModel: SpecialDaysViewModel

    private let rotations: [Double] = [-4, 3, -2, 4]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SunsetSectionHeader(title: "Özel Günler", trailing: "＋ Ekle") {
                viewModel.startNew()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(Array(viewModel.days.enumerated()), id: \.element.id) { index, day in
                        let remaining = viewModel.daysRemaining(for: day)
                        PolaroidCard(
                            emoji: day.emoji,
                            title: day.title,
                            caption: remaining == 0 ? "Bugün" : "\(remaining) gün",
                            gradient: PolaroidCard.gradient(index),
                            rotation: rotations[index % rotations.count],
                            isSoon: remaining <= 20
                        ) {
                            viewModel.select(day)
                        }
                        .contextMenu {
                            if !day.isBuiltIn {
                                Button {
                                    viewModel.startEdit(day)
                                } label: {
                                    Label("Düzenle", systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    viewModel.delete(day)
                                } label: {
                                    Label("Sil", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 22)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
            .padding(.horizontal, -18)
        }
        .sheet(item: $viewModel.selectedDay) { day in
            SpecialDayDetailSheet(
                day: day,
                daysRemaining: viewModel.daysRemaining(for: day),
                dateText: viewModel.nextDateText(for: day)
            )
        }
        .sheet(item: $viewModel.formTarget) { target in
            AddSpecialDaySheet(viewModel: viewModel, editing: target.day)
        }
    }
}

/// Krem kâğıtlı polaroid: üstte bant, fotoğraf alanında emoji, altta el yazısı.
struct PolaroidCard: View {
    let emoji: String
    let title: String
    let caption: String
    let gradient: LinearGradient
    let rotation: Double
    var isSoon: Bool = false
    var width: CGFloat = 156
    var photoHeight: CGFloat = 132
    var onTap: () -> Void = {}

    @State private var lifted = false
    @State private var burst = 0
    @State private var shimmer = false

    static func gradient(_ index: Int) -> LinearGradient {
        let pairs: [[Color]] = [
            [AppColors.coral, AppColors.rose],
            [AppColors.apricot, AppColors.coral],
            [AppColors.peach, AppColors.violet]
        ]
        return LinearGradient(colors: pairs[index % pairs.count], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Rectangle().fill(gradient)
                Text(emoji)
                    .font(.system(size: photoHeight * 0.41))
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0.35), location: 0),
                        .init(color: .clear, location: 0.4)
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            }
            .frame(height: photoHeight)
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            .brightness(shimmer ? 0.08 : 0)
            .saturation(shimmer ? 1.2 : 1)

            Text(title)
                .font(.handwritten(19))
                .foregroundStyle(AppColors.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.top, 8)
                .padding(.bottom, 2)

            Text(caption)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppColors.inkSoft)
                .padding(.bottom, 10)
        }
        .padding(.horizontal, 9)
        .padding(.top, 9)
        .frame(width: width)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(AppColors.paper)
                .shadow(color: .black.opacity(0.45), radius: 15, y: 14)
        )
        .overlay(alignment: .top) {
            Rectangle()
                .fill(AppColors.apricot.opacity(0.55))
                .frame(width: 58, height: 18)
                .rotationEffect(.degrees(-3))
                .offset(y: -9)
        }
        .rotationEffect(.degrees(lifted ? 0 : rotation))
        .scaleEffect(lifted ? 1.04 : 1)
        .offset(y: lifted ? -8 : 0)
        .heartBurst(trigger: burst)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { lifted = true }
            burst += 1
            Task {
                try? await Task.sleep(for: .seconds(0.45))
                onTap()
                try? await Task.sleep(for: .seconds(0.3))
                withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) { lifted = false }
            }
        }
        .onAppear {
            guard isSoon, !shimmer else { return }
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                shimmer = true
            }
        }
    }
}
