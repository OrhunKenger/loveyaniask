//
//  MoodHomeSection.swift
//  Loveyaniask
//
//  Ana sayfada bugünün ruh hali: iki yarım kart (Sen · partner). Kendi kartına
//  ya da alttaki düğmeye dokununca bütün haller ızgarada açılır; seçince ikon
//  zıplayarak değişir, kalpler fışkırır. "Takvim" aylık takvimi açar.
//

import SwiftUI

struct MoodHomeSection: View {
    @Bindable var viewModel: MoodViewModel
    @State private var showingCalendar = false
    @State private var showingPicker = false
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
                        mood: myMood,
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
                    .contentShape(Rectangle())
                    .onTapGesture { showingPicker = true }

                    whoCell(
                        mood: partnerMood,
                        name: viewModel.partnerLabel,
                        label: partnerMood?.label ?? "Henüz paylaşmadı",
                        highlighted: false
                    )
                }

                Button {
                    showingPicker = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: myMood == nil ? "plus" : "arrow.triangle.2.circlepath")
                            .font(.system(size: 14, weight: .bold))
                        Text(myMood == nil ? "Nasıl hissediyorsun?" : "Değiştir")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(myMood == nil ? AppColors.ink : AppColors.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background {
                        if myMood == nil {
                            Capsule().fill(AppColors.sunsetGradient)
                        } else {
                            Capsule().fill(AppColors.textPrimary.opacity(0.07))
                        }
                    }
                }
                .buttonStyle(PressableButtonStyle())
            }
            .sunsetCard()
            .padding(.bottom, 22)
        }
        .sheet(isPresented: $showingPicker) {
            MoodPickerSheet(selected: myMood) { mood in
                withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) {
                    viewModel.setMood(date: today, partner: .me, mood: mood)
                }
                popTrigger += 1
                burst += 1
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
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

    private func whoCell(mood: Mood?, name: String, label: String, highlighted: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(spacing: 0) {
            MoodIcon(mood: mood, size: 54)
            Text(name)
                .font(.system(size: 13))
                .foregroundStyle(AppColors.textSecondary)
                .padding(.top, 6)
            Text(label)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AppColors.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.75)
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
}
