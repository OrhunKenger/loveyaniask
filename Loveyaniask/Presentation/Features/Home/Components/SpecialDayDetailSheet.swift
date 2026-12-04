//
//  SpecialDayDetailSheet.swift
//  Loveyaniask
//
//  Polaroide dokununca açılan küçük detay: kaç gün kaldığı ve tarihi.
//

import SwiftUI

struct SpecialDayDetailSheet: View {
    let day: SpecialDay
    let daysRemaining: Int
    let dateText: String

    var body: some View {
        VStack(spacing: AppSpacing.md) {
            EmojiIcon(emoji: day.emoji, size: 56)

            Text(day.title)
                .font(.handwritten(30))
                .foregroundStyle(AppColors.textPrimary)

            Text(daysRemaining == 0 ? "Bugün! 🎉" : "\(daysRemaining) gün kaldı")
                .font(.system(size: 38, weight: .heavy, design: .rounded))
                .foregroundStyle(AppColors.sunsetGradient)

            Text(dateText)
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)
        }
        .padding(AppSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColors.plum)
        .presentationDetents([.height(300)])
        .presentationDragIndicator(.visible)
    }
}
