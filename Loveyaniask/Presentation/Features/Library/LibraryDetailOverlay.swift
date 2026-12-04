//
//  LibraryDetailOverlay.swift
//  Loveyaniask
//
//  Kapağa dokununca: arka plan bulanıklaşır, kapak raftan uçup ortada büyür,
//  altında iki puan halkası yan yana (kendi puanını noktalara dokunarak ver),
//  durum seçici, özet ve sil. Boşluğa ya da kapağa dokununca geri döner.
//

import SwiftUI

struct LibraryDetailOverlay: View {
    @Bindable var viewModel: LibraryViewModel
    let item: LibraryItem
    let namespace: Namespace.ID
    var onClose: () -> Void

    @State private var shown = false
    @State private var confirmDelete = false

    var body: some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color(hex: "0E0712").opacity(0.55))
                .ignoresSafeArea()
                .opacity(shown ? 1 : 0)
                .onTapGesture(perform: onClose)

            ScrollView {
                VStack(spacing: 0) {
                    CoverArt(item: item)
                        .matchedGeometryEffect(id: item.id, in: namespace)
                        .frame(width: 200, height: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .shadow(color: .black.opacity(0.6), radius: 30, y: 30)
                        .onTapGesture(perform: onClose)
                        .padding(.top, 30)

                    details
                        .opacity(shown ? 1 : 0)
                        .offset(y: shown ? 0 : 30)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)

            HStack {
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(AppColors.textPrimary)
                        .frame(width: 36, height: 36)
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(PressableButtonStyle())
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .opacity(shown ? 1 : 0)
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.8).delay(0.15)) {
                shown = true
            }
        }
        .confirmationDialog("\(item.title) silinsin mi?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Sil", role: .destructive) {
                viewModel.delete(item)
                onClose()
            }
        }
    }

    private var details: some View {
        VStack(spacing: 0) {
            Text(item.title)
                .font(.system(size: 24, weight: .heavy))
                .tracking(-0.4)
                .foregroundStyle(AppColors.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.top, 26)

            Text(item.kind.label)
                .font(.system(size: 14))
                .foregroundStyle(AppColors.textSecondary)
                .padding(.top, 4)
                .padding(.bottom, 16)

            HStack(spacing: 12) {
                ForEach(UserProfile.allCases) { profile in
                    ScoreCard(
                        name: profile.firstName,
                        value: item.ratings[profile.rawValue] ?? 0,
                        isEditable: profile == viewModel.currentUser,
                        animate: shown
                    ) { value in
                        viewModel.setMyRating(item, rating: value)
                    }
                }
            }

            HStack(spacing: 8) {
                ForEach([LibraryStatus.want, .inProgress, .done]) { status in
                    let selected = item.status == status
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                            viewModel.setStatus(item, status)
                        }
                    } label: {
                        Text(statusTitle(status))
                            .font(.system(size: 13, weight: selected ? .bold : .regular))
                            .foregroundStyle(selected ? AppColors.ink : AppColors.textSecondary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .background {
                                if selected {
                                    Capsule().fill(AppColors.sunsetGradient)
                                } else {
                                    Capsule().fill(AppColors.textPrimary.opacity(0.07))
                                }
                            }
                            .overlay(Capsule().stroke(selected ? Color.clear : AppColors.glassStroke, lineWidth: 1))
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            }
            .padding(.top, 16)

            if !item.overview.isEmpty {
                Text(item.overview)
                    .font(.system(size: 14))
                    .foregroundStyle(AppColors.textSecondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .sunsetCard(cornerRadius: 22, padding: 14)
                    .padding(.top, 18)
            }

            Button(role: .destructive) {
                confirmDelete = true
            } label: {
                Label("Kütüphaneden sil", systemImage: "trash")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColors.coral)
            }
            .padding(.top, 22)
        }
    }

    private func statusTitle(_ status: LibraryStatus) -> String {
        switch status {
        case .want: return "Sırada"
        case .inProgress: return "Devam"
        case .done: return "Bitti"
        }
    }
}

/// Puan kartı: halka (0-10) + büyük sayı + isim + 10 nokta.
/// Kendi kartında noktaya dokununca puan verilir; partnerinki sadece görünür.
struct ScoreCard: View {
    let name: String
    let value: Int
    let isEditable: Bool
    var animate: Bool = true
    var ringSize: CGFloat = 74
    var onRate: (Int) -> Void = { _ in }

    @State private var burst = 0

    var body: some View {
        VStack(spacing: 0) {
            ScoreRing(value: value, size: ringSize, lineWidth: 7, animate: animate)
                .padding(.bottom, 6)

            Text(name)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppColors.textSecondary)

            HStack(spacing: 3) {
                ForEach(1...10, id: \.self) { index in
                    Circle()
                        .fill(index <= value ? AppColors.peach : AppColors.textPrimary.opacity(0.14))
                        .frame(width: 8, height: 8)
                        .scaleEffect(index <= value ? 1.15 : 1)
                        .frame(width: 14, height: 22)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard isEditable else { return }
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                                onRate(index)
                            }
                            burst += 1
                        }
                }
            }
            .padding(.top, 4)
            .opacity(isEditable ? 1 : 0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(AppColors.glassFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(isEditable ? AppColors.peach.opacity(0.35) : AppColors.glassStroke, lineWidth: 1)
        )
        .heartBurst(trigger: burst)
    }
}

/// Gün batımı gradyanlı puan halkası; ortasında sayı ("–" = puan yok).
struct ScoreRing: View {
    let value: Int
    var size: CGFloat = 74
    var lineWidth: CGFloat = 7
    var animate: Bool = true

    var body: some View {
        ZStack {
            Circle()
                .stroke(AppColors.textPrimary.opacity(0.12), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: animate ? CGFloat(value) / 10 : 0)
                .stroke(
                    LinearGradient(colors: [AppColors.coral, AppColors.apricot], startPoint: .leading, endPoint: .trailing),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 1.1, dampingFraction: 0.85), value: animate)
                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: value)
            Text(value > 0 ? "\(value)" : "–")
                .font(.system(size: size * 0.35, weight: .heavy))
                .foregroundStyle(AppColors.textPrimary)
                .contentTransition(.numericText())
        }
        .frame(width: size, height: size)
        .padding(lineWidth / 2)
    }
}
