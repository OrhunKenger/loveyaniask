//
//  TimeTogetherCard.swift
//  Loveyaniask
//
//  Ana sayfanın sol üstündeki küçük canlı sayaç: atan kalp + "X gün" + SS:DD:SN.
//  TimelineView ile saniye saniye ilerler; sekme görünmüyorken durur.
//

import SwiftUI

struct TimeTogetherCompact: View {
    let viewModel: HomeViewModel
    var isActive: Bool = true

    var body: some View {
        if isActive {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                content(for: viewModel.timeTogether(at: context.date))
            }
        } else {
            content(for: viewModel.timeTogether(at: Date()))
        }
    }

    private func content(for time: TimeTogether) -> some View {
        HStack(spacing: 10) {
            BeatingHeart(isActive: isActive)

            Text("\(time.days) gün")
                .font(.system(size: 17, weight: .bold))
                .tracking(-0.2)
                .foregroundStyle(AppColors.textPrimary)

            Text(String(format: "%02d:%02d:%02d", time.hours, time.minutes, time.seconds))
                .font(.system(size: 12, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(AppColors.textSecondary)
                .contentTransition(.numericText())
                .padding(.leading, 2)
        }
        .padding(.leading, 10)
        .padding(.trailing, 14)
        .padding(.vertical, 8)
        .background(Capsule().fill(AppColors.glassFill))
        .overlay(Capsule().stroke(AppColors.glassStroke, lineWidth: 1))
    }
}

/// Kalp atışı gibi iki vuruşlu nabız (taslaktaki .beat).
private struct BeatingHeart: View {
    var isActive: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(AppColors.sunsetGradient)
                .frame(width: 26, height: 26)
            HeartShape()
                .fill(AppColors.ink)
                .frame(width: 13, height: 12)
        }
        .keyframeAnimator(initialValue: CGFloat(1), repeating: isActive) { content, scale in
            content.scaleEffect(scale)
        } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(1.18, duration: 0.19)
                CubicKeyframe(1.0, duration: 0.19)
                CubicKeyframe(1.1, duration: 0.19)
                CubicKeyframe(1.0, duration: 0.19)
                LinearKeyframe(1.0, duration: 0.64)
            }
        }
    }
}
