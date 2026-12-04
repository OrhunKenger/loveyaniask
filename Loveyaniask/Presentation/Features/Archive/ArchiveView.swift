//
//  ArchiveView.swift
//  Loveyaniask
//
//  Arşiv sekmesi — henüz yazılmadı, "Yakında" ekranı.
//  Planlanan: beraber çekilen fotoğraflar (cihaz içi tanıma) + kadranlı
//  şifreyle kilitlenen notlar.
//

import SwiftUI

struct ArchiveView: View {
    var body: some View {
        ZStack {
            GlowBackground()
            ComingSoonView(
                symbol: "photo.stack",
                title: "Arşiv",
                message: "Beraber çektiğiniz fotoğraflar ve şifreyle kilitlenen notlar burada olacak."
            )
            .padding(.horizontal, 32)
        }
    }
}

/// Henüz hazır olmayan bölümler için ortak "Yakında" görünümü.
struct ComingSoonView: View {
    let symbol: String
    let title: String
    let message: String

    @State private var float = false

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(AppColors.sunsetGradient)
                    .frame(width: 112, height: 112)
                    .shadow(color: AppColors.coral.opacity(0.45), radius: 24, y: 10)
                Image(systemName: symbol)
                    .font(.system(size: 46, weight: .semibold))
                    .foregroundStyle(AppColors.ink)
            }
            .offset(y: float ? -6 : 0)
            .rotationEffect(.degrees(float ? -2 : 1))

            Text(title)
                .font(.system(size: 30, weight: .heavy))
                .foregroundStyle(AppColors.textPrimary)

            Text("Yakında")
                .font(.handwritten(26))
                .foregroundStyle(AppColors.apricot)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)
                .multilineTextAlignment(.center)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) {
                float = true
            }
        }
    }
}

/// Sheet olarak açılan "Yakında" (regl butonu, oyun daveti vb.).
struct ComingSoonSheet: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        ComingSoonView(symbol: symbol, title: title, message: message)
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppColors.plum)
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
    }
}
