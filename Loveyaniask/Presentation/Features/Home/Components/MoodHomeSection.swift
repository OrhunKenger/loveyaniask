//
//  MoodHomeSection.swift
//  Loveyaniask
//
//  Ana sayfada bugünün ruh hali: iki yarım kart (Sen · partner) + altta yana
//  kayan çipler. Çipe dokununca emoji zıplayarak değişir, kalpler fışkırır.
//  "Takvim" tam aylık ruh hali takvimini açar.
//

import SwiftUI

struct MoodHomeSection: View {
    @Bindable var viewModel: MoodViewModel
    @State private var showingCalendar = false
    @State private var popTrigger = 0
    @State private var burst = 0

    private var today: Date { Date() }

    var body: some View {
        let myMood = viewModel.mood(for: today, partner: .me)
        let partnerMood = viewModel.mood(for: today, partner: .partner)

        VStack(alignment: .leading, spacing: 0) {
            SunsetSectionHeader(title: "Ruh Hali", trailing: "Takvim") {
                showingCalendar = true
            }

            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    whoCell(
                        emoji: myMood?.emoji ?? "🫥",
                        name: "Sen",
                        label: myMood?.label ?? "Seçmedin",
                        highlighted: true
                    )
                    .keyframeAnimator(initialValue: CGFloat(1), trigger: popTrigger) { content, scale in
                        content.scaleEffect(scale)
                    } keyframes: { _ in
                        KeyframeTrack {
                            SpringKeyframe(0.6, duration: 0.12)
                            SpringKeyframe(1.12, duration: 0.22)
                            SpringKeyframe(1.0, duration: 0.25)
                        }
                    }
                    .heartBurst(trigger: burst)

                    whoCell(
                        emoji: partnerMood?.emoji ?? "🫥",
                        name: viewModel.partnerLabel,
                        label: partnerMood?.label ?? "Henüz paylaşmadı",
                        highlighted: false
                    )
                }

                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Mood.displayOrder) { mood in
                                chip(mood, selected: myMood == mood)
                                    .id(mood)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 4)
                    }
                    .padding(.horizontal, -16)
                    .onAppear {
                        if let myMood { proxy.scrollTo(myMood, anchor: .center) }
                    }
                }
            }
            .sunsetCard()
            .padding(.bottom, 22)
        }
        .sheet(isPresented: $showingCalendar) {
            NavigationStack {
                MoodView(viewModel: viewModel)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Kapat") { showingCalendar = false }
                        }
                    }
            }
            .presentationDetents([.large, .medium])
            .presentationDragIndicator(.visible)
        }
    }

    private func whoCell(emoji: String, name: String, label: String, highlighted: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(spacing: 0) {
            Text(emoji)
                .font(.system(size: 46))
            Text(name)
                .font(.system(size: 13))
                .foregroundStyle(AppColors.textSecondary)
                .padding(.top, 6)
            Text(label)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AppColors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .padding(.horizontal, 12)
        .background {
            if highlighted {
                shape.fill(
                    LinearGradient(
                        colors: [AppColors.coral.opacity(0.22), AppColors.peach.opacity(0.08)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
            } else {
                shape.fill(AppColors.textPrimary.opacity(0.05))
            }
        }
        .overlay(shape.stroke(AppColors.textPrimary.opacity(0.08), lineWidth: 1))
    }

    private func chip(_ mood: Mood, selected: Bool) -> some View {
        Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) {
                viewModel.setMood(date: today, partner: .me, mood: mood)
            }
            popTrigger += 1
            burst += 1
        } label: {
            HStack(spacing: 6) {
                Text(mood.emoji)
                Text(mood.label)
                    .fontWeight(selected ? .bold : .regular)
            }
            .font(.system(size: 14))
            .foregroundStyle(selected ? AppColors.ink : AppColors.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background {
                if selected {
                    Capsule()
                        .fill(AppColors.sunsetGradient)
                        .shadow(color: AppColors.coral.opacity(0.4), radius: 9, y: 6)
                } else {
                    Capsule().fill(AppColors.textPrimary.opacity(0.06))
                }
            }
            .overlay(
                Capsule().stroke(selected ? Color.clear : AppColors.textPrimary.opacity(0.1), lineWidth: 1)
            )
        }
        .buttonStyle(PressableButtonStyle())
    }
}
