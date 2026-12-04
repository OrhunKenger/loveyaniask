//
//  MemoryJarSection.swift
//  Loveyaniask
//
//  Ana sayfada YÜZEN, sürüklenebilir kavanoz (AssistiveTouch gibi).
//  Tut-sürükle ile istediğin yere taşırsın, bıraktığın yer hatırlanır.
//  Kısa dokunuş = duruma göre aç (not ekle / onayla / oku).
//

import SwiftUI

struct MemoryJarSection: View {
    @Bindable var viewModel: JarViewModel

    @State private var center: CGPoint? = nil
    @State private var dragStart: CGPoint? = nil
    @State private var isDragging = false

    private let posXKey = "jarPosX"
    private let posYKey = "jarPosY"

    var body: some View {
        GeometryReader { geo in
            jarContent
                .scaleEffect(isDragging ? 1.08 : 1)
                .position(center ?? defaultCenter(geo))
                .gesture(dragGesture(geo))
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isDragging)
                .onAppear {
                    if center == nil { center = loadCenter(geo) }
                }
        }
        .sheet(isPresented: $viewModel.showingAdd) {
            AddJarNoteSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showingReveal) {
            JarRevealSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showingApprove) {
            JarApproveSheet(viewModel: viewModel)
        }
    }

    // MARK: - Kavanoz + durum

    private var jarContent: some View {
        VStack(spacing: 6) {
            Text(statusText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(statusColor)
                .padding(.horizontal, AppSpacing.sm)
                .padding(.vertical, 3)
                .background(AppColors.plum.opacity(0.85))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(AppColors.glassStroke, lineWidth: 1))
                .shadow(color: .black.opacity(0.08), radius: 3, y: 1)

            MemoryJarView(count: viewModel.count, isReady: viewModel.isReady, scale: 0.42)
        }
        .contentShape(Rectangle())
        .shadow(color: .black.opacity(isDragging ? 0.2 : 0), radius: 12, y: 8)
    }

    // MARK: - Sürükleme + dokunma

    private func dragGesture(_ geo: GeometryProxy) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStart == nil {
                    dragStart = center ?? defaultCenter(geo)
                    isDragging = true
                }
                var c = dragStart ?? defaultCenter(geo)
                c.x += value.translation.width
                c.y += value.translation.height
                center = clamp(c, in: geo.size)
            }
            .onEnded { value in
                let start = dragStart ?? defaultCenter(geo)
                let distance = hypot(value.translation.width, value.translation.height)
                dragStart = nil
                isDragging = false

                if distance < 10 {
                    center = start
                    primaryTap()
                } else {
                    // Momentum: parmağın hızıyla biraz daha kayıp yumuşakça dursun.
                    var c = start
                    c.x += value.predictedEndTranslation.width
                    c.y += value.predictedEndTranslation.height
                    c = clamp(c, in: geo.size)
                    withAnimation(.spring(response: 0.55, dampingFraction: 0.72)) {
                        center = c
                    }
                    saveCenter(c)
                }
            }
    }

    private func primaryTap() {
        switch viewModel.state {
        case .collecting: viewModel.showingAdd = true
        case .ready:      viewModel.showingApprove = true
        case .opened:     viewModel.showingReveal = true
        }
    }

    // MARK: - Konum yardımcıları

    private func defaultCenter(_ geo: GeometryProxy) -> CGPoint {
        // Taslaktaki gibi sağ alt köşe (sekme çubuğunun hemen üstü).
        CGPoint(x: geo.size.width - 70, y: geo.size.height - 90)
    }

    private func clamp(_ point: CGPoint, in size: CGSize) -> CGPoint {
        let marginX: CGFloat = 70
        let marginY: CGFloat = 90
        return CGPoint(
            x: min(max(point.x, marginX), size.width - marginX),
            y: min(max(point.y, marginY), size.height - marginY)
        )
    }

    private func loadCenter(_ geo: GeometryProxy) -> CGPoint {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: posXKey) != nil,
              defaults.object(forKey: posYKey) != nil else {
            return defaultCenter(geo)
        }
        let p = CGPoint(x: defaults.double(forKey: posXKey),
                        y: defaults.double(forKey: posYKey))
        return clamp(p, in: geo.size)
    }

    private func saveCenter(_ point: CGPoint) {
        UserDefaults.standard.set(Double(point.x), forKey: posXKey)
        UserDefaults.standard.set(Double(point.y), forKey: posYKey)
    }

    // MARK: - Durum metni

    private var statusText: String {
        switch viewModel.state {
        case .collecting:
            let d = viewModel.daysLeft
            return d == 0
                ? "\(viewModel.count) not · bugün açılabilir"
                : "\(viewModel.count) not · \(d) gün kaldı"
        case .ready:
            return "Açılmaya hazır 🎉 · dokun"
        case .opened:
            return "Açıldı 💖 · oku"
        }
    }

    private var statusColor: Color {
        viewModel.state == .collecting ? AppColors.apricot : AppColors.coral
    }
}
