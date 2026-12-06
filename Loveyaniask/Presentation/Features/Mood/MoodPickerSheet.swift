//
//  MoodPickerSheet.swift
//  Loveyaniask
//
//  Ruh hali seçme ızgarası: bütün haller tek ekranda, gruplar sadece ince
//  başlık. Dokununca seçilir ve kapanır. Yatay kaydırma yok.
//

import SwiftUI

struct MoodPickerSheet: View {
    let selected: Mood?
    let onPick: (Mood) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var appeared = false

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 8)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(Array(Mood.Group.allCases.enumerated()), id: \.element) { index, group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.title.uppercased())
                                .font(.system(size: 12, weight: .bold))
                                .tracking(1.2)
                                .foregroundStyle(group.tint.opacity(0.9))
                                .padding(.leading, 4)

                            LazyVGrid(columns: columns, spacing: 8) {
                                ForEach(group.moods) { mood in
                                    tile(mood)
                                }
                            }
                        }
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 14)
                        .animation(.spring(response: 0.5, dampingFraction: 0.85).delay(Double(index) * 0.04), value: appeared)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(AppColors.background)
            .navigationTitle("Nasıl hissediyorsun?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") { dismiss() }
                }
            }
        }
        .onAppear { appeared = true }
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func tile(_ mood: Mood) -> some View {
        let isSelected = mood == selected
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button {
            onPick(mood)
            dismiss()
        } label: {
            HStack(spacing: 10) {
                MoodIcon(mood: mood, size: 32)
                Text(mood.label)
                    .font(.system(size: 14, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(AppColors.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(shape.fill(isSelected ? mood.tint.opacity(0.22) : AppColors.textPrimary.opacity(0.05)))
            .overlay(shape.stroke(isSelected ? mood.tint.opacity(0.7) : AppColors.textPrimary.opacity(0.08), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.95))
    }
}
