//
//  LaunchContainer.swift
//  Loveyaniask
//
//  Açılış animasyonu (gün batımı teması):
//  1) Sistem açılış ekranıyla aynı erik zemin — geçişte hiç parlama yok.
//  2) Işımalar yavaşça doğar, kalp ucu aşağıdan iki yana çizilerek oluşur.
//  3) Kalp gün batımı rengiyle dolar, iki kez atar ("güm-güm"), halka yayılır.
//  4) "loveyaniask" el yazısıyla bulanıktan netleşerek belirir.
//  5) Kalp büyüyüp ekranı yutar, uygulama arkadan hafifçe yerine oturur.
//  Tüm uygulamayı (AuthGateView) sarmalar; soğuk açılışta bir kez oynar.
//  "Hareketi azalt" açıksa sadece yumuşak bir geçiş yapılır.
//

import SwiftUI

struct LaunchContainer<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Açılış bitti, overlay kaldırıldı mı?
    @State private var revealed = false
    @State private var overlayOpacity: Double = 1
    /// Uygulama içeriği hafif yakınlaşıp (1.06) yerine otursun (derinlik hissi).
    @State private var contentScale: CGFloat = 1.06

    @State private var glowOpacity: Double = 0
    /// Kalbin dış çizgisi ne kadar çizildi (0…1).
    @State private var drawProgress: CGFloat = 0
    @State private var outlineOpacity: Double = 1
    @State private var fillOpacity: Double = 0
    @State private var fillScale: CGFloat = 0.86
    /// Kalp atışı tetikleyicisi.
    @State private var beat = 0
    @State private var ringScale: CGFloat = 1
    @State private var ringOpacity: Double = 0
    @State private var wordShown = false
    @State private var exitScale: CGFloat = 1
    @State private var exiting = false

    private let heartWidth: CGFloat = 96
    private var heartHeight: CGFloat { heartWidth * 22 / 24 }

    var body: some View {
        ZStack {
            content
                .scaleEffect(revealed ? 1 : contentScale)

            if !revealed {
                launchScreen
                    .opacity(overlayOpacity)
                    .allowsHitTesting(false)
            }
        }
        .task { await playOpening() }
    }

    // MARK: - Görünüm

    private var launchScreen: some View {
        ZStack {
            AppColors.plum

            GlowBackground()
                .opacity(glowOpacity)

            VStack(spacing: 26) {
                heart
                wordmark
            }
            .offset(y: -10)
        }
        .ignoresSafeArea()
    }

    private var heart: some View {
        ZStack {
            // Atışta dışa yayılan ince halka.
            HeartShape()
                .stroke(AppColors.peach, lineWidth: 1.5)
                .frame(width: heartWidth, height: heartHeight)
                .scaleEffect(ringScale)
                .opacity(ringOpacity)

            // Uçtan başlayıp iki yana aynı anda çizilen dış çizgi.
            ZStack {
                HeartShape()
                    .trim(from: 0, to: drawProgress / 2)
                    .stroke(AppColors.sunsetGradient, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                HeartShape()
                    .trim(from: 1 - drawProgress / 2, to: 1)
                    .stroke(AppColors.sunsetGradient, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
            .frame(width: heartWidth, height: heartHeight)
            .opacity(outlineOpacity)

            // Dolu kalp: gün batımı gradyanı + parlama + üstte yumuşak ışık.
            HeartShape()
                .fill(AppColors.sunsetGradient)
                .overlay(
                    HeartShape()
                        .fill(
                            LinearGradient(colors: [.white.opacity(0.35), .clear],
                                           startPoint: .top, endPoint: .center)
                        )
                )
                .frame(width: heartWidth, height: heartHeight)
                .shadow(color: AppColors.coral.opacity(0.55), radius: 26, y: 8)
                .scaleEffect(fillScale)
                .opacity(fillOpacity)
        }
        .keyframeAnimator(initialValue: CGFloat(1), trigger: beat) { view, scale in
            view.scaleEffect(scale)
        } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(1.14, duration: 0.13)
                CubicKeyframe(0.97, duration: 0.13)
                CubicKeyframe(1.08, duration: 0.11)
                SpringKeyframe(1, duration: 0.4, spring: .bouncy)
            }
        }
        .scaleEffect(exitScale)
    }

    private var wordmark: some View {
        Text("loveyaniask")
            .font(.handwritten(40))
            .foregroundStyle(AppColors.sunsetGradient)
            .shadow(color: AppColors.coral.opacity(0.35), radius: 14)
            .blur(radius: wordShown ? 0 : 10)
            .opacity(wordShown ? 1 : 0)
            .offset(y: wordShown ? 0 : 12)
            .scaleEffect(wordShown ? 1 : 0.96)
            .opacity(exiting ? 0 : 1)
    }

    // MARK: - Zamanlama

    private func playOpening() async {
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.3)) { glowOpacity = 1; fillOpacity = 1; fillScale = 1; outlineOpacity = 0; wordShown = true }
            try? await Task.sleep(for: .seconds(0.8))
            withAnimation(.easeInOut(duration: 0.4)) { overlayOpacity = 0; contentScale = 1 }
            try? await Task.sleep(for: .seconds(0.4))
            revealed = true
            return
        }

        // 1) Işımalar doğar, kalp çizilir.
        withAnimation(.easeOut(duration: 1.0)) { glowOpacity = 1 }
        try? await Task.sleep(for: .seconds(0.1))
        withAnimation(.easeInOut(duration: 0.7)) { drawProgress = 1 }

        // 2) Kalp dolar.
        try? await Task.sleep(for: .seconds(0.6))
        withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) {
            fillOpacity = 1
            fillScale = 1
        }
        withAnimation(.easeOut(duration: 0.35)) { outlineOpacity = 0 }

        // 3) Güm-güm + halka, yazı belirir.
        try? await Task.sleep(for: .seconds(0.25))
        beat += 1
        ringOpacity = 0.7
        withAnimation(.easeOut(duration: 0.9)) {
            ringScale = 2.3
            ringOpacity = 0
        }
        withAnimation(.spring(response: 0.7, dampingFraction: 0.85)) { wordShown = true }

        // 4) Kısa nefes, sonra kalp ekranı yutar.
        try? await Task.sleep(for: .seconds(0.95))
        withAnimation(.easeOut(duration: 0.2)) { exiting = true }
        withAnimation(.easeIn(duration: 0.55)) {
            exitScale = 16
            overlayOpacity = 0
        }
        withAnimation(.spring(response: 0.7, dampingFraction: 0.9)) { contentScale = 1 }
        try? await Task.sleep(for: .seconds(0.6))
        revealed = true
    }
}
