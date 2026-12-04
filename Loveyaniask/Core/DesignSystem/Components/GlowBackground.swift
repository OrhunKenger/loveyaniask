//
//  GlowBackground.swift
//  Loveyaniask
//
//  Uygulama geneli arka plan: erik zemin + yavaşça süzülen gün batımı
//  ışımaları (gül, mor, mercan). Işımalar bulanık daire yerine radyal
//  gradyan — aynı görüntü, canlı blur maliyeti yok.
//

import SwiftUI

struct GlowBackground: View {
    /// Eski çağrı yerleri için korunuyor (artık ışımalar sabit yerleşimli).
    var glowCenter: UnitPoint = .top
    /// Işıma yoğunluğu çarpanı (1 = taslaktaki gibi).
    var intensity: Double = 1

    @State private var drift = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                AppColors.plum

                glow(AppColors.rose, size: 460)
                    .position(x: w * 0.08, y: h * 0.02)
                    .offset(x: drift ? 60 : 0, y: drift ? 50 : 0)

                glow(AppColors.violet, size: 420)
                    .position(x: w * 1.05, y: h * 0.5)
                    .offset(x: drift ? -50 : 0, y: drift ? -40 : 0)

                glow(AppColors.coral.opacity(0.35), size: 340)
                    .position(x: w * 0.12, y: h * 0.98)
                    .offset(x: drift ? 40 : 0, y: drift ? -30 : 0)
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 17).repeatForever(autoreverses: true)) {
                drift = true
            }
        }
    }

    private func glow(_ color: Color, size: CGFloat) -> some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [color.opacity(0.75 * min(intensity * 4, 1)), color.opacity(0)],
                    center: .center, startRadius: 0, endRadius: size / 2
                )
            )
            .frame(width: size, height: size)
    }
}
