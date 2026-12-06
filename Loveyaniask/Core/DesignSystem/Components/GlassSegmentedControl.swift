//
//  GlassSegmentedControl.swift
//  Loveyaniask
//
//  Alt sekme çubuğu hissinde seçim çubuğu (Liquid Glass):
//  - Dokununca seçim kapsülü büyür, parmakla sürüklenebilir; geçtiği seçenek
//    yanar ve her geçişte hafif titreşim olur.
//  - Bırakınca en yakın seçeneğe yaylanarak oturur, yolda esner.
//

import SwiftUI

struct GlassSegmentedControl<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let title: String
        var badge: String? = nil
        var id: String { title }
    }

    let options: [Option]
    let selection: Value
    var height: CGFloat = 34
    let onSelect: (Value) -> Void

    /// Parmağın x konumu (sürüklerken kapsül onu takip eder).
    @State private var fingerX: CGFloat?
    @State private var pressed = false
    @State private var hoverIndex: Int?
    @State private var stretches = 0

    var body: some View {
        GeometryReader { geo in
            let count = max(options.count, 1)
            let width = geo.size.width
            let segment = width / CGFloat(count)
            let selectedIndex = options.firstIndex { $0.value == selection } ?? 0
            let activeIndex = hoverIndex ?? selectedIndex
            let knobX = fingerX.map { min(max($0 - segment / 2, 0), width - segment) }
                ?? CGFloat(selectedIndex) * segment

            ZStack(alignment: .leading) {
                knob(width: segment, height: geo.size.height)
                    .offset(x: knobX)
                    .animation(
                        fingerX == nil
                            ? .spring(response: 0.42, dampingFraction: 0.66)
                            : .interactiveSpring(response: 0.16, dampingFraction: 0.86),
                        value: knobX
                    )

                HStack(spacing: 0) {
                    ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                        label(option, active: index == activeIndex)
                            .frame(width: segment, height: geo.size.height)
                    }
                }
                .animation(.easeOut(duration: 0.18), value: activeIndex)
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !pressed { pressed = true }
                        if abs(value.translation.width) > 6 {
                            fingerX = value.location.x
                        }
                        let index = clampedIndex(value.location.x, segment: segment)
                        if hoverIndex != index { hoverIndex = index }
                    }
                    .onEnded { value in
                        let index = clampedIndex(value.location.x, segment: segment)
                        let changed = options.indices.contains(index) && options[index].value != selection
                        pressed = false
                        fingerX = nil
                        hoverIndex = nil
                        guard changed else { return }
                        stretches += 1
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.75)) {
                            onSelect(options[index].value)
                        }
                    }
            )
            .sensoryFeedback(.selection, trigger: activeIndex)
        }
        .frame(height: height)
        .padding(4)
        .glassEffect(.regular.interactive(), in: Capsule())
    }

    private func clampedIndex(_ x: CGFloat, segment: CGFloat) -> Int {
        guard segment > 0 else { return 0 }
        return min(max(Int(x / segment), 0), options.count - 1)
    }

    private func knob(width: CGFloat, height: CGFloat) -> some View {
        Capsule()
            .fill(AppColors.textPrimary.opacity(pressed ? 0.22 : 0.15))
            .overlay(
                Capsule().stroke(
                    LinearGradient(colors: [.white.opacity(pressed ? 0.45 : 0.28), .clear], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            )
            .shadow(color: .black.opacity(pressed ? 0.25 : 0), radius: 10, y: 4)
            .frame(width: width, height: height)
            .scaleEffect(x: pressed ? 1.1 : 1, y: pressed ? 1.2 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.55), value: pressed)
            // Yeni seçeneğe giderken esneme.
            .keyframeAnimator(initialValue: CGFloat(1), trigger: stretches) { content, stretch in
                content.scaleEffect(x: stretch, y: 1 / max(stretch, 0.01) * 0.5 + 0.5)
            } keyframes: { _ in
                KeyframeTrack {
                    SpringKeyframe(CGFloat(1.22), duration: 0.16, spring: .snappy)
                    SpringKeyframe(CGFloat(1), duration: 0.4, spring: .bouncy)
                }
            }
    }

    private func label(_ option: Option, active: Bool) -> some View {
        HStack(spacing: 4) {
            Text(option.title)
                .font(.system(size: 14, weight: .semibold))
            if let badge = option.badge {
                Text(badge)
                    .font(.system(size: 12, weight: .semibold))
                    .opacity(0.7)
                    .contentTransition(.numericText())
            }
        }
        .foregroundStyle(active ? AppColors.textPrimary : AppColors.textSecondary)
        .scaleEffect(active && pressed ? 1.06 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: active && pressed)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}
