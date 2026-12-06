//
//  InstantPress.swift
//  Loveyaniask
//
//  Oyun düğmeleri için dokunur dokunmaz tetiklenen basma (Button parmağın
//  kalkmasını bekler; hızlı oyunlarda bu gecikme ve kaçan dokunuş hissi verir).
//  Basılıyken küçülür. Kapalıyken de dokunuşu yutar (alttaki ekrana geçmez).
//

import SwiftUI

private struct InstantPress: ViewModifier {
    let enabled: Bool
    let scale: CGFloat
    let action: () -> Void

    @State private var pressed = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(pressed && enabled ? scale : 1)
            .animation(.spring(response: 0.18, dampingFraction: 0.6), value: pressed)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !pressed else { return }
                        pressed = true
                        if enabled { action() }
                    }
                    .onEnded { _ in pressed = false }
            )
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                if enabled { action() }
            }
    }
}

extension View {
    /// Dokunma anında tetiklenen oyun düğmesi.
    func instantPress(enabled: Bool = true, scale: CGFloat = 0.9, action: @escaping () -> Void) -> some View {
        modifier(InstantPress(enabled: enabled, scale: scale, action: action))
    }
}
