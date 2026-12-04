//
//  HeartEffects.swift
//  Loveyaniask
//
//  Yeni tasarımın hareketli parçaları:
//  - HeartShape: taslaklardaki kalp çizimi.
//  - FloatingHearts: ekranın altından yavaşça süzülen soluk kalpler (tek Canvas,
//    görünüm ağacı yok → ucuz). Sadece `isActive` iken akar.
//  - .heartBurst(trigger:): değer her değiştiğinde dokunulan yerden kalp patlaması.
//  - PressableButtonStyle: basınca yaylanarak küçülen buton.
//

import SwiftUI

// MARK: - Kalp şekli

struct HeartShape: Shape {
    func path(in rect: CGRect) -> Path {
        // Taslaktaki 24x22 kalp yolu, rect'e ölçeklenir.
        let sx = rect.width / 24
        let sy = rect.height / 22
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }
        var path = Path()
        path.move(to: p(12, 21.6))
        path.addLine(to: p(10.3, 20))
        path.addCurve(to: p(0, 6.1), control1: p(4.2, 14.5), control2: p(0, 10.7))
        path.addCurve(to: p(6.2, 0), control1: p(0, 2.6), control2: p(2.7, 0))
        path.addCurve(to: p(12, 2.4), control1: p(8.2, 0), control2: p(10.1, 0.9))
        path.addCurve(to: p(17.8, 0), control1: p(13.9, 0.9), control2: p(15.8, 0))
        path.addCurve(to: p(24, 6.1), control1: p(21.3, 0), control2: p(24, 2.6))
        path.addCurve(to: p(13.7, 20), control1: p(24, 10.7), control2: p(19.8, 14.5))
        path.closeSubpath()
        return path
    }
}

enum HeartPalette {
    static let colors: [Color] = [AppColors.coral, AppColors.peach, AppColors.apricot, AppColors.rose]
}

/// Tohumdan tekrarlanabilir 0..<1 sayı (her kalp her karede aynı yolu izlesin).
private func seeded(_ index: Int, _ salt: Int) -> Double {
    var x = UInt64(bitPattern: Int64(index &* 73_856_093 ^ salt &* 19_349_663))
    x ^= x >> 33
    x &*= 0xff51_afd7_ed55_8ccd
    x ^= x >> 33
    x &*= 0xc4ce_b9fe_1a85_ec53
    x ^= x >> 33
    return Double(x % 10_000) / 10_000
}

// MARK: - Süzülen kalpler

struct FloatingHearts: View {
    var isActive: Bool = true
    /// Kaç saniyede bir yeni kalp doğar.
    var period: Double = 1.1

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isActive)) { context in
            Canvas { ctx, size in
                draw(in: &ctx, size: size, time: context.date.timeIntervalSinceReferenceDate)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }

    private func draw(in ctx: inout GraphicsContext, size: CGSize, time: Double) {
        let newest = Int(time / period)
        let heart = HeartShape()
        for back in 0..<16 {
            let index = newest - back
            let birth = Double(index) * period
            let duration = 9 + seeded(index, 1) * 7
            let age = time - birth
            guard age >= 0, age <= duration else { continue }
            let p = age / duration

            let peak = 0.18 + seeded(index, 2) * 0.35
            let fade = p < 0.1 ? p / 0.1 : (p > 0.9 ? (1 - p) / 0.1 : 1)
            let side = 8 + seeded(index, 3) * 16
            let sway = (seeded(index, 4) * 60 - 30) * sin(p * .pi * 2)
            let x = seeded(index, 5) * size.width + sway
            let y = size.height + 30 - p * (size.height + 80)
            let color = HeartPalette.colors[Int(seeded(index, 6) * 4) % 4]

            var layer = ctx
            layer.opacity = peak * fade
            layer.translateBy(x: x, y: y)
            layer.rotate(by: .degrees(sin(p * .pi * 2) * 12))
            let rect = CGRect(x: -side / 2, y: -side / 2, width: side, height: side * 22 / 24)
            layer.fill(heart.path(in: rect), with: .color(color))
        }
    }
}

// MARK: - Kalp patlaması

private struct HeartBurstModifier: ViewModifier {
    let trigger: Int
    @State private var bursts: [UUID] = []

    func body(content: Content) -> some View {
        content
            .overlay {
                ZStack {
                    ForEach(bursts, id: \.self) { id in
                        BurstView()
                            .id(id)
                    }
                }
                .allowsHitTesting(false)
            }
            .onChange(of: trigger) { _, _ in
                let id = UUID()
                bursts.append(id)
                Task {
                    try? await Task.sleep(for: .seconds(2.8))
                    bursts.removeAll { $0 == id }
                }
            }
    }
}

private struct BurstView: View {
    private struct Particle: Identifiable {
        let id: Int
        let dx: CGFloat
        let rise: CGFloat
        let side: CGFloat
        let color: Color
        let duration: Double
    }

    @State private var go = false
    private let particles: [Particle] = (0..<10).map { i in
        Particle(
            id: i,
            dx: CGFloat.random(in: -40...40),
            rise: CGFloat.random(in: 120...220),
            side: CGFloat.random(in: 10...24),
            color: HeartPalette.colors[i % 3],
            duration: Double.random(in: 1.6...2.4)
        )
    }

    var body: some View {
        ZStack {
            ForEach(particles) { part in
                HeartShape()
                    .fill(part.color)
                    .frame(width: part.side, height: part.side * 22 / 24)
                    .scaleEffect(go ? 1 : 0.4)
                    .rotationEffect(.degrees(go ? Double(part.dx) / 3 : 0))
                    .offset(x: go ? part.dx : part.dx / 6, y: go ? -part.rise : 0)
                    .opacity(go ? 0 : 0.95)
                    .animation(.easeOut(duration: part.duration).delay(Double(part.id) * 0.04), value: go)
            }
        }
        .onAppear { go = true }
    }
}

extension View {
    /// `trigger` her değiştiğinde görünümün ortasından kalpler fışkırır.
    func heartBurst(trigger: Int) -> some View {
        modifier(HeartBurstModifier(trigger: trigger))
    }
}

// MARK: - Basınca yaylanan buton

struct PressableButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

// MARK: - Yazı tipleri

extension Font {
    /// Taslaktaki el yazısı (Caveat) yerine iOS'ta hazır gelen el yazısı.
    /// Font bulunamazsa sistem fontuna düşer, çökmez.
    static func handwritten(_ size: CGFloat) -> Font {
        .custom("BradleyHandITCTT-Bold", size: size)
    }
}

// MARK: - Giriş animasyonu (taslaktaki .in sınıfı)

private struct EnterModifier: ViewModifier {
    let delay: Double
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 18)
            .scaleEffect(shown ? 1 : 0.98)
            .onAppear {
                guard !shown else { return }
                withAnimation(.spring(response: 0.7, dampingFraction: 0.72).delay(delay)) {
                    shown = true
                }
            }
    }
}

// MARK: - Cam kart (taslaktaki .card)

private struct SunsetCardModifier: ViewModifier {
    var cornerRadius: CGFloat
    var padding: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(padding)
            .background(
                shape
                    .fill(AppColors.glassFill)
                    .overlay(
                        shape.fill(
                            LinearGradient(
                                stops: [
                                    .init(color: AppColors.textPrimary.opacity(0.10), location: 0),
                                    .init(color: .clear, location: 0.35)
                                ],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            )
                        )
                    )
            )
            .overlay(shape.stroke(AppColors.glassStroke, lineWidth: 1))
    }
}

extension View {
    /// Yukarı kayarak belirme (sırayla gecikmeli).
    func enter(_ delay: Double = 0) -> some View {
        modifier(EnterModifier(delay: delay))
    }

    /// Krem camlı gün batımı kartı.
    func sunsetCard(cornerRadius: CGFloat = 28, padding: CGFloat = 16) -> some View {
        modifier(SunsetCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}

/// Taslaktaki bölüm başlığı: büyük başlık + sağda şeftali renkli küçük yazı/aksiyon.
struct SunsetSectionHeader: View {
    let title: String
    var trailing: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 22, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(AppColors.textPrimary)
            Spacer()
            if let trailing {
                if let action {
                    Button(action: action) {
                        Text(trailing)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppColors.peach)
                    }
                    .buttonStyle(PressableButtonStyle())
                } else {
                    Text(trailing)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppColors.peach)
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
        .padding(.bottom, 12)
    }
}
