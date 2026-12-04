//
//  GamesView.swift
//  Loveyaniask
//
//  Oyunlar sekmesi (taslak: taslaklar/oyunlar.html, v1).
//  ŞİMDİLİK SADECE GÖRÜNÜM: oyunların kendisi (canlı karşılıklı oynama, davet,
//  puan, ödül, maç geçmişi) henüz yazılmadı. Skorlar 0, ödül ve maç listeleri
//  boş; oyuna dokununca davet sayfası açılır ama "Yakında" der.
//  Uydurma skor/maç gösterilmez.
//

import SwiftUI

struct GamesView: View {
    let currentUser: UserProfile
    var isActive: Bool = true

    @State private var selectedGame: GameInfo?
    @State private var showingCoop = false
    @State private var period = 0

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ZStack {
            GlowBackground()
            FloatingHearts(isActive: isActive, period: 1.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Oyunlar")
                        .font(.system(size: 34, weight: .heavy))
                        .tracking(-0.8)
                        .foregroundStyle(AppColors.textPrimary)
                        .padding(.horizontal, 2)
                        .padding(.top, 8)
                        .padding(.bottom, 14)
                        .enter(0)

                    scoreboard
                        .enter(0.06)

                    header("Beraber", trailing: "bugünün bulmacası")
                        .enter(0.18)
                    coopCard
                        .enter(0.22)

                    header("Kapışma", trailing: "\(GameInfo.all.count) oyun")
                        .enter(0.28)
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(Array(GameInfo.all.enumerated()), id: \.element.id) { index, game in
                            GameTile(game: game, floatDelay: Double(index) * 0.3)
                                .onTapGesture { selectedGame = game }
                        }
                    }
                    .enter(0.32)

                    header("Bekleyen ödüller", trailing: "0")
                        .enter(0.38)
                    emptyCard("🎁", "Henüz ödül yok", "Kazanan, maçtan önce yazılan ödülü buradan alacak.")
                        .enter(0.42)

                    header("Son maçlar", trailing: nil)
                        .enter(0.48)
                    emptyCard("🏁", "Henüz maç yok", "İlk kapışmadan sonra skorlar burada görünecek.")
                        .enter(0.52)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .sheet(item: $selectedGame) { game in
            GameInviteSheet(game: game, partner: currentUser.partner)
        }
        .sheet(isPresented: $showingCoop) {
            ComingSoonSheet(
                symbol: "square.grid.3x3.fill",
                title: "Çengel Bulmaca",
                message: "İkiniz aynı tahtada beraber çözeceksiniz; ikiniz de puan alacaksınız."
            )
        }
    }

    // MARK: - Skor tablosu

    private var scoreboard: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                player(.orhun, gradient: AppColors.sunsetGradient)
                Text("vs")
                    .font(.handwritten(30))
                    .foregroundStyle(AppColors.apricot)
                    .padding(.horizontal, 8)
                player(.sevval, gradient: LinearGradient(colors: [AppColors.lilac, AppColors.coral], startPoint: .topLeading, endPoint: .bottomTrailing))
            }

            // Puan çubuğu (henüz maç yok → yarı yarıya)
            GeometryReader { geo in
                HStack(spacing: 2) {
                    UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 6)
                        .fill(AppColors.sunsetGradient)
                        .frame(width: (geo.size.width - 2) / 2)
                    UnevenRoundedRectangle(bottomTrailingRadius: 6, topTrailingRadius: 6)
                        .fill(LinearGradient(colors: [AppColors.coral, AppColors.lilac], startPoint: .leading, endPoint: .trailing))
                }
            }
            .frame(height: 10)
            .background(Capsule().fill(AppColors.textPrimary.opacity(0.1)))
            .padding(.horizontal, 4)
            .padding(.top, 14)
            .padding(.bottom, 10)

            HStack {
                miniStat("0", " galibiyet")
                Spacer()
                miniStat("seri ", "0")
                Spacer()
                miniStat("0", " galibiyet")
            }
            .padding(.horizontal, 4)

            HStack(spacing: 6) {
                ForEach(Array(["Bu hafta", "Bu ay", "Tüm zamanlar"].enumerated()), id: \.offset) { index, title in
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(period == index ? AppColors.textPrimary : AppColors.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(AppColors.textPrimary.opacity(period == index ? 0.16 : 0.06)))
                        .onTapGesture {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { period = index }
                        }
                }
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 16)
        .sunsetCard(padding: 0)
        .overlay(alignment: .topTrailing) {
            Text("Yakında")
                .font(.handwritten(18))
                .foregroundStyle(AppColors.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(Capsule().fill(AppColors.sunsetGradient))
                .rotationEffect(.degrees(6))
                .offset(x: -10, y: -8)
        }
    }

    private func player(_ profile: UserProfile, gradient: LinearGradient) -> some View {
        VStack(spacing: 0) {
            Text(profile.initials)
                .font(.system(size: 19, weight: .heavy))
                .foregroundStyle(AppColors.ink)
                .frame(width: 62, height: 62)
                .background(Circle().fill(gradient))
                .overlay(Circle().stroke(AppColors.plum, lineWidth: 3))
                .shadow(color: AppColors.coral.opacity(0.3), radius: 12, y: 6)
            Text(profile.firstName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppColors.textSecondary)
                .padding(.top, 8)
            Text("0")
                .font(.system(size: 30, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(AppColors.textPrimary)
        }
        .frame(maxWidth: .infinity)
    }

    private func miniStat(_ a: String, _ b: String) -> some View {
        HStack(spacing: 0) {
            Text(a).foregroundStyle(a.first?.isNumber == true ? AppColors.textPrimary : AppColors.textSecondary)
            Text(b).foregroundStyle(b.first?.isNumber == true ? AppColors.textPrimary : AppColors.textSecondary)
        }
        .font(.system(size: 12.5, weight: .medium))
    }

    // MARK: - Beraber: çengel bulmaca

    private var coopCard: some View {
        Button {
            showingCoop = true
        } label: {
            HStack(spacing: 14) {
                MiniCrossword()
                VStack(alignment: .leading, spacing: 0) {
                    Text("Çengel Bulmaca")
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundStyle(AppColors.textPrimary)
                    Text("Yakında · ikiniz aynı tahtada")
                        .font(.system(size: 13))
                        .foregroundStyle(AppColors.textSecondary)
                        .padding(.top, 2)
                    Capsule()
                        .fill(AppColors.textPrimary.opacity(0.1))
                        .frame(width: 180, height: 7)
                        .padding(.top, 9)
                }
                Spacer(minLength: 0)
            }
            .sunsetCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }

    // MARK: - Ortak

    private func header(_ title: String, trailing: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 21, weight: .bold))
                .tracking(-0.3)
                .foregroundStyle(AppColors.textPrimary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColors.textTertiary)
            }
        }
        .padding(.horizontal, 2)
        .padding(.top, 24)
        .padding(.bottom, 12)
    }

    private func emptyCard(_ emoji: String, _ title: String, _ message: String) -> some View {
        HStack(spacing: 14) {
            Text(emoji).font(.system(size: 26))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppColors.textPrimary)
                Text(message)
                    .font(.system(size: 12.5))
                    .foregroundStyle(AppColors.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .sunsetCard(cornerRadius: 24, padding: 14)
    }
}

// MARK: - Oyun listesi

struct GameInfo: Identifiable, Hashable {
    let id: String
    let emoji: String
    let name: String
    let category: String
    let color1: Color
    let color2: Color
    var isCoop: Bool = false

    static let all: [GameInfo] = [
        GameInfo(id: "lastLetter", emoji: "🔗", name: "Son Harf Zinciri", category: "Kelime", color1: AppColors.rose, color2: AppColors.violet),
        GameInfo(id: "anagram", emoji: "🌀", name: "Anagram Sprint", category: "Kelime", color1: AppColors.coral.opacity(0.6), color2: AppColors.violet),
        GameInfo(id: "quiz", emoji: "🧠", name: "Bilgi Yarışması", category: "Bilgi", color1: AppColors.violet, color2: AppColors.rose),
        GameInfo(id: "estimate", emoji: "📏", name: "Tahmin Ustası", category: "Bilim", color1: AppColors.peach.opacity(0.53), color2: AppColors.violet),
        GameInfo(id: "whereAreWe", emoji: "📍", name: "Neredeyiz?", category: "Bilgi", color1: AppColors.rose, color2: AppColors.plum),
        GameInfo(id: "trueFalse", emoji: "🔬", name: "Doğru mu Yanlış mı?", category: "Bilim", color1: AppColors.violet, color2: AppColors.coral.opacity(0.4)),
        GameInfo(id: "knowMe", emoji: "💞", name: "Beni Ne Kadar Tanıyorsun?", category: "Biz", color1: AppColors.coral.opacity(0.53), color2: AppColors.rose),
        GameInfo(id: "sameWave", emoji: "🧲", name: "Aynı Dalga", category: "Biz", color1: AppColors.rose, color2: AppColors.apricot.opacity(0.33), isCoop: true),
        GameInfo(id: "memoryLadder", emoji: "🪜", name: "Hafıza Merdiveni", category: "Refleks", color1: AppColors.violet, color2: AppColors.rose),
        GameInfo(id: "safeCracker", emoji: "🔐", name: "Kasa Kırıcı", category: "Zeka", color1: AppColors.apricot.opacity(0.4), color2: AppColors.violet)
    ]
}

private struct GameTile: View {
    let game: GameInfo
    let floatDelay: Double

    @State private var float = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(game.emoji)
                .font(.system(size: 30))
                .offset(y: float ? -4 : 0)
                .rotationEffect(.degrees(float ? -4 : 2))
            Text(game.name)
                .font(.system(size: 15.5, weight: .heavy))
                .foregroundStyle(AppColors.textPrimary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            Text(game.isCoop ? "Ortak · yakında" : "Yakında")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppColors.textSecondary)
                .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .padding(14)
        .background(
            LinearGradient(colors: [game.color1, game.color2], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .overlay(
            LinearGradient(
                stops: [.init(color: .white.opacity(0.14), location: 0), .init(color: .clear, location: 0.4)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .allowsHitTesting(false)
        )
        .overlay(alignment: .topTrailing) {
            Text(game.category)
                .font(.system(size: 10.5, weight: .heavy))
                .foregroundStyle(AppColors.textPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(AppColors.plum.opacity(0.45)))
                .padding(12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(AppColors.glassStroke, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onAppear {
            guard !float else { return }
            withAnimation(.easeInOut(duration: 1.75).repeatForever(autoreverses: true).delay(floatDelay)) {
                float = true
            }
        }
    }
}

/// Coop kartındaki minik bulmaca deseni (taslaktaki 5x5).
private struct MiniCrossword: View {
    // a = şeftali (Orhun), b = leylak (Şevval), k = boş kare, . = beyaz
    private let pattern = Array("aaakbb.abbbka.kaa..bkbbb.")

    var body: some View {
        let rows = (0..<5).map { r in Array(pattern[(r * 5)..<(r * 5 + 5)]) }
        VStack(spacing: 2) {
            ForEach(0..<5, id: \.self) { r in
                HStack(spacing: 2) {
                    ForEach(0..<5, id: \.self) { c in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(color(rows[r][c]))
                            .frame(width: 15, height: 15)
                    }
                }
            }
        }
        .rotationEffect(.degrees(-4))
    }

    private func color(_ ch: Character) -> Color {
        switch ch {
        case "a": return AppColors.peach
        case "b": return AppColors.lilac
        case "k": return .clear
        default: return AppColors.paper
        }
    }
}

// MARK: - Oyun sayfası (davet)

private struct GameInviteSheet: View {
    let game: GameInfo
    let partner: UserProfile

    @State private var bet = "Kazanırsam akşam yemeği senden"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Text(game.emoji).font(.system(size: 44))
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.name)
                        .font(.system(size: 24, weight: .heavy))
                        .tracking(-0.4)
                        .foregroundStyle(AppColors.textPrimary)
                    Text(game.category)
                        .font(.system(size: 13))
                        .foregroundStyle(AppColors.textSecondary)
                }
            }

            HStack(spacing: 8) {
                record("0", UserProfile.orhun.firstName)
                record("—", "En iyi skor")
                record("0", UserProfile.sevval.firstName)
            }
            .padding(.vertical, 16)

            HStack(spacing: 10) {
                Text("🎁").font(.system(size: 20))
                TextField("Ödülü yaz", text: $bet)
                    .font(.handwritten(20))
                    .foregroundStyle(AppColors.ink)
                    .tint(AppColors.coral)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(AppColors.paper))

            Text("\(partner.firstName)'i davet et · Yakında")
                .font(.system(size: 17, weight: .heavy))
                .foregroundStyle(AppColors.ink)
                .frame(maxWidth: .infinity)
                .padding(16)
                .background(Capsule().fill(AppColors.sunsetGradient))
                .opacity(0.55)
                .padding(.top, 14)

            Text("Oyunlar hazır olunca davet buradan gidecek.")
                .font(.system(size: 12.5))
                .foregroundStyle(AppColors.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 10)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AppColors.plum)
        .presentationDetents([.height(430)])
        .presentationDragIndicator(.visible)
    }

    private func record(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(AppColors.textPrimary)
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(AppColors.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(AppColors.textPrimary.opacity(0.07)))
    }
}
