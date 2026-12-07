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
    @Environment(\.scenePhase) private var scenePhase

    private let onSignOut: () -> Void

    init(dependencies: AppDependencies, currentUser: UserProfile, onSignOut: @escaping () -> Void) {
        self.onSignOut = onSignOut
        self.vm = dependencies.viewModels(for: currentUser)
        // Siri kısayolu (App Intent) hangi kullanıcı adına ekleyeceğini bilsin diye sakla.
        UserDefaults.standard.set(currentUser.rawValue, forKey: "currentUserKey")
    }

    var body: some View {
        ZStack {
            tabs

            // Canlı oyun odası: maç kabul edilince hangi sekmede olursan ol açılır.
            if let session = vm.games.session {
                GameRoomView(viewModel: vm.games, session: session)
                    .id(session.match.id)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 1.08).combined(with: .opacity),
                        removal: .opacity
                    ))
                    .zIndex(1)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: vm.games.session?.match.id)
        .onChange(of: DeepLinkRouter.shared.pending, initial: true) { _, link in
            if let link { selectedTab = link.tab }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                Task { await DailyNudges.refresh() }
            }
        }
    }

    private var tabs: some View {
        TabView(selection: $selectedTab) {
            Tab(AppTab.archive.title, systemImage: AppTab.archive.systemImage, value: AppTab.archive) {
                ArchiveView(viewModel: vm.archive)
            }

            Tab(AppTab.library.title, systemImage: AppTab.library.systemImage, value: AppTab.library) {
                LibraryView(viewModel: vm.library, isActive: selectedTab == .library)
            }

            Tab(AppTab.home.title, systemImage: AppTab.home.systemImage, value: AppTab.home) {
                HomeView(viewModel: vm.home, quickNotesViewModel: vm.quickNotes, profileViewModel: vm.profile, specialDaysViewModel: vm.specialDays, moodViewModel: vm.mood, plansViewModel: vm.plans, foodViewModel: vm.food, jarViewModel: vm.jar, isActive: selectedTab == .home, onSignOut: onSignOut)
            }

            Tab(AppTab.games.title, systemImage: AppTab.games.systemImage, value: AppTab.games) {
                GamesView(viewModel: vm.games, isActive: selectedTab == .games)
            }
            .badge(vm.games.incomingInvite == nil ? 0 : 1)

            Tab(AppTab.places.title, systemImage: AppTab.places.systemImage, value: AppTab.places) {
                PlacesView(viewModel: vm.places, isActive: selectedTab == .places)
            }
        }
        .tint(AppColors.apricot)
        .background(AppColors.background.ignoresSafeArea())
    }
}
