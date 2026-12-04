//
//  RootView.swift
//  Loveyaniask
//
//  Uygulamanın kök kabuğu: Apple'ın Liquid Glass sekme çubuğu (iOS 26 TabView).
//  Sekmeler: Arşiv · Kütüphane · Ana Sayfa · Oyunlar · Harita.
//

import SwiftUI

struct RootView: View {
    /// DİKKAT: ViewModel'ler burada YARATILMAZ. Bu struct üstündeki view her
    /// çizildiğinde yeniden kurulur; eskiden init içinde 11 ViewModel + 17
    /// Firebase dinleyicisi baştan bağlanıyor ve uygulama 1-2 fps'e düşüyordu.
    /// Hazır grafiği alıyoruz (bkz. AppViewModels).
    private let vm: AppViewModels
    @State private var selectedTab: AppTab = .home

    private let onSignOut: () -> Void

    init(dependencies: AppDependencies, currentUser: UserProfile, onSignOut: @escaping () -> Void) {
        self.onSignOut = onSignOut
        self.vm = dependencies.viewModels(for: currentUser)
        // Siri kısayolu (App Intent) hangi kullanıcı adına ekleyeceğini bilsin diye sakla.
        UserDefaults.standard.set(currentUser.rawValue, forKey: "currentUserKey")
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(AppTab.archive.title, systemImage: AppTab.archive.systemImage, value: AppTab.archive) {
                ArchiveView()
            }

            Tab(AppTab.library.title, systemImage: AppTab.library.systemImage, value: AppTab.library) {
                LibraryView(viewModel: vm.library, isActive: selectedTab == .library)
            }

            Tab(AppTab.home.title, systemImage: AppTab.home.systemImage, value: AppTab.home) {
                HomeView(viewModel: vm.home, quickNotesViewModel: vm.quickNotes, profileViewModel: vm.profile, specialDaysViewModel: vm.specialDays, moodViewModel: vm.mood, plansViewModel: vm.plans, jarViewModel: vm.jar, isActive: selectedTab == .home, onSignOut: onSignOut)
            }

            Tab(AppTab.games.title, systemImage: AppTab.games.systemImage, value: AppTab.games) {
                GamesView(currentUser: vm.profile.currentUser, isActive: selectedTab == .games)
            }

            Tab(AppTab.places.title, systemImage: AppTab.places.systemImage, value: AppTab.places) {
                PlacesView(viewModel: vm.places, isActive: selectedTab == .places)
            }
        }
        .tint(AppColors.apricot)
        .background(AppColors.background.ignoresSafeArea())
    }
}
