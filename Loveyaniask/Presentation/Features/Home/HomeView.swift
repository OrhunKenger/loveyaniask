//
//  HomeView.swift
//  Loveyaniask
//
//  Ana Sayfa (onaylı taslak: taslaklar/ana-sayfa.html):
//  sayaç + profil → özel günler (polaroid) → ruh hali → planlar → Döngü.
//  Arkada süzülen gün batımı ışımaları ve kalpler; kavanoz üstte yüzer.
//

import SwiftUI

struct HomeView: View {
    @State private var viewModel: HomeViewModel
    @State private var quickNotesViewModel: QuickNotesViewModel
    @State private var profileViewModel: ProfileViewModel
    @State private var specialDaysViewModel: SpecialDaysViewModel
    @State private var moodViewModel: MoodViewModel
    @State private var plansViewModel: PlansViewModel
    @State private var foodViewModel: FoodViewModel
    @State private var jarViewModel: JarViewModel
    /// Home sekmesi seçili mi? Canlı sayaç ve kalpler sadece görünürken çalışsın.
    var isActive: Bool = true
    /// Çıkış yap (oturumu kapat) aksiyonu.
    var onSignOut: () -> Void = {}

    @State private var showingProfile = false
    @State private var showingCycle = false

    init(viewModel: HomeViewModel, quickNotesViewModel: QuickNotesViewModel, profileViewModel: ProfileViewModel, specialDaysViewModel: SpecialDaysViewModel, moodViewModel: MoodViewModel, plansViewModel: PlansViewModel, foodViewModel: FoodViewModel, jarViewModel: JarViewModel, isActive: Bool = true, onSignOut: @escaping () -> Void = {}) {
        _viewModel = State(initialValue: viewModel)
        _quickNotesViewModel = State(initialValue: quickNotesViewModel)
        _profileViewModel = State(initialValue: profileViewModel)
        _specialDaysViewModel = State(initialValue: specialDaysViewModel)
        _moodViewModel = State(initialValue: moodViewModel)
        _plansViewModel = State(initialValue: plansViewModel)
        _foodViewModel = State(initialValue: foodViewModel)
        _jarViewModel = State(initialValue: jarViewModel)
        self.isActive = isActive
        self.onSignOut = onSignOut
    }

    var body: some View {
        ZStack {
            GlowBackground()
            FloatingHearts(isActive: isActive)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        TimeTogetherCompact(viewModel: viewModel, isActive: isActive)
                        Spacer()
                        Button {
                            showingProfile = true
                        } label: {
                            avatar
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                    .padding(.bottom, 22)
                    .enter(0.05)

                    SpecialDaysSection(viewModel: specialDaysViewModel)
                        .enter(0.12)

                    MoodHomeSection(viewModel: moodViewModel)
                        .enter(0.26)

                    FoodHomeCard(viewModel: foodViewModel)
                        .enter(0.33)

                    PlansSection(viewModel: plansViewModel)
                        .enter(0.4)

                    CycleCard { showingCycle = true }
                        .enter(0.54)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)

            // Yüzen, sürüklenebilir kavanoz (her şeyin üstünde).
            MemoryJarSection(viewModel: jarViewModel)
        }
        .onAppear {
            viewModel.onAppear()
        }
        .sheet(isPresented: $showingProfile) {
            ProfileView(viewModel: profileViewModel, onSignOut: onSignOut)
        }
        .sheet(isPresented: $showingCycle) {
            ComingSoonSheet(
                symbol: "drop.fill",
                title: "Döngü",
                message: "Regl takvimi baştan yazılıyor; hazır olunca buradan açılacak."
            )
        }
    }

    /// Profil: fotoğraf varsa o, yoksa gün batımı üstünde baş harfler; kayısı halka.
    private var avatar: some View {
        let user = profileViewModel.currentUser
        return ZStack {
            if let img = profileViewModel.image(for: user) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                AppColors.sunsetGradient
                Text(user.initials)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AppColors.ink)
            }
        }
        .frame(width: 40, height: 40)
        .clipShape(Circle())
        .padding(2)
        .background(Circle().fill(AppColors.plum))
        .overlay(Circle().stroke(AppColors.apricot.opacity(0.6), lineWidth: 1.5).padding(-0.5))
    }
}

/// Ana sayfanın en altındaki Döngü kartı. Regl bölümü yazılana kadar "Yakında".
private struct CycleCard: View {
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                Text("🌸")
                    .font(.system(size: 22))
                    .frame(width: 42, height: 42)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(AppColors.textPrimary.opacity(0.1))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text("Döngü")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(AppColors.textPrimary)
                    Text("Takvim yeniden hazırlanıyor")
                        .font(.system(size: 13))
                        .foregroundStyle(AppColors.textSecondary)
                }

                Spacer()

                Text("Yakında")
                    .font(.handwritten(22))
                    .foregroundStyle(AppColors.sunsetGradient)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [AppColors.rose.opacity(0.55), AppColors.violet.opacity(0.55)],
                            startPoint: .leading, endPoint: .trailing
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(AppColors.peach.opacity(0.22), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
        .padding(.bottom, 22)
    }
}

#Preview {
    let dependencies = AppDependencies()
    return HomeView(
        viewModel: dependencies.makeHomeViewModel(),
        quickNotesViewModel: dependencies.makeQuickNotesViewModel(currentUser: .orhun),
        profileViewModel: dependencies.makeProfileViewModel(currentUser: .orhun),
        specialDaysViewModel: dependencies.makeSpecialDaysViewModel(),
        moodViewModel: dependencies.makeMoodViewModel(currentUser: .orhun),
        plansViewModel: dependencies.makePlansViewModel(currentUser: .orhun),
        foodViewModel: dependencies.makeFoodViewModel(currentUser: .orhun),
        jarViewModel: dependencies.makeJarViewModel(currentUser: .orhun)
    )
}
