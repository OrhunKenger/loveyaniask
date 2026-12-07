//
//  AppDependencies.swift
//  Loveyaniask
//
//  Composition Root: tüm katmanların birbirine bağlandığı tek yer.
//  Gerçek (live) implementasyonları kurar ve hazır ViewModel'ler sunar.
//  Bağımlılıkları buradan enjekte ediyoruz (Dependency Injection).
//

import Foundation

final class AppDependencies {
    /// Kullanıcıya göre BİR KEZ kurulan ViewModel grafiği.
    ///
    /// Bunlar view init'inde yaratılmamalı: SwiftUI view struct'ları sık sık
    /// yeniden kurulur ve her kurulumda repository'ler + gerçek zamanlı dinleyiciler
    /// baştan bağlanır. Ayrıntılı açıklama AppViewModels dosyasının başında.
    private var cachedViewModels: [String: AppViewModels] = [:]

    func viewModels(for currentUser: UserProfile) -> AppViewModels {
        if let existing = cachedViewModels[currentUser.rawValue] { return existing }
        let created = AppViewModels(dependencies: self, currentUser: currentUser)
        cachedViewModels[currentUser.rawValue] = created
        return created
    }

    func makeAuthViewModel() -> AuthViewModel {
        // Şifresiz giriş: profil seçilir, Supabase oturumu cihazda kalıcı.
        AuthViewModel(auth: SupabaseAuthService())
    }

    func makeHomeViewModel() -> HomeViewModel {
        let dataSource = UserDefaultsCoupleDataSource()
        let repository = CoupleRepositoryImpl(localDataSource: dataSource)
        return HomeViewModel(
            getDaysTogether: GetDaysTogetherUseCase(repository: repository),
            getTimeTogether: GetTimeTogetherUseCase(repository: repository)
        )
    }

    func makeQuickNotesViewModel(currentUser: UserProfile) -> QuickNotesViewModel {
        let repository = SupabaseQuickNoteRepository()
        return QuickNotesViewModel(currentUser: currentUser, repository: repository)
    }

    func makeProfileViewModel(currentUser: UserProfile) -> ProfileViewModel {
        // Bio veritabanında, fotoğraf Drive'da (photos fonksiyonu üzerinden).
        let repository = SupabaseProfileRepository()
        return ProfileViewModel(currentUser: currentUser, repository: repository, auth: SupabaseAuthService())
    }

    func makeSpecialDaysViewModel() -> SpecialDaysViewModel {
        let repository = SupabaseSpecialDayRepository()
        return SpecialDaysViewModel(
            getDays: GetSpecialDaysUseCase(repository: repository),
            observeDays: ObserveSpecialDaysUseCase(repository: repository),
            addDay: AddSpecialDayUseCase(repository: repository),
            updateDay: UpdateSpecialDayUseCase(repository: repository),
            deleteDay: DeleteSpecialDayUseCase(repository: repository),
            reminderScheduler: LocalSpecialDayReminderScheduler()
        )
    }

    func makeLibraryViewModel(currentUser: UserProfile) -> LibraryViewModel {
        let repository = SupabaseLibraryRepository()
        let search = RemoteLibrarySearchService()
        return LibraryViewModel(
            currentUser: currentUser,
            observe: ObserveLibraryUseCase(repository: repository),
            add: AddLibraryItemUseCase(repository: repository),
            update: UpdateLibraryItemUseCase(repository: repository),
            delete: DeleteLibraryItemUseCase(repository: repository),
            search: search,
            pushSender: SupabasePushNotificationSender()
        )
    }

    func makeArchiveViewModel() -> ArchiveViewModel {
        ArchiveViewModel(
            repository: SupabaseArchiveRepository(),
            relationshipStart: UserDefaultsCoupleDataSource().loadStartDate()
        )
    }

    func makeFoodViewModel(currentUser: UserProfile) -> FoodViewModel {
        FoodViewModel(
            currentUser: currentUser,
            repository: SupabaseFoodRepository(),
            pushSender: SupabasePushNotificationSender()
        )
    }

    func makePlansViewModel(currentUser: UserProfile) -> PlansViewModel {
        let repository = SupabasePlanRepository()
        let scheduler = LocalPlanReminderScheduler()
        return PlansViewModel(
            currentUser: currentUser,
            observePlans: ObservePlansUseCase(repository: repository),
            addPlan: AddPlanUseCase(repository: repository),
            updatePlan: UpdatePlanUseCase(repository: repository),
            deletePlan: DeletePlanUseCase(repository: repository),
            scheduler: scheduler
        )
    }

    func makeJarViewModel(currentUser: UserProfile) -> JarViewModel {
        let repository = SupabaseJarRepository()
        return JarViewModel(currentUser: currentUser, repository: repository)
    }

    func makePlacesViewModel(currentUser: UserProfile) -> PlacesViewModel {
        let repository = SupabasePlaceRepository()
        let photoStore = FilePlacePhotoStore()   // fotoğraflar şimdilik cihazda yerel
        return PlacesViewModel(
            currentUser: currentUser,
            getPlaces: GetPlacesUseCase(repository: repository),
            observePlaces: ObservePlacesUseCase(repository: repository),
            addPlace: AddPlaceUseCase(repository: repository, photoStore: photoStore),
            deletePlace: DeletePlaceUseCase(repository: repository, photoStore: photoStore),
            getPhoto: GetPlacePhotoUseCase(photoStore: photoStore),
            setRating: SetPlaceRatingUseCase(repository: repository),
            setVisited: SetPlaceVisitedUseCase(repository: repository),
            pushSender: SupabasePushNotificationSender()
        )
    }

    func makeMoodViewModel(currentUser: UserProfile) -> MoodViewModel {
        // Fotoğraflar şimdilik cihazda yerel (Drive'a taşıma ayrı adım).
        let repository = SupabaseMoodRepository(currentUser: currentUser)
        let photoStore = FileMoodPhotoStore()
        let analysisRepository = SupabaseMoodAnalysisRepository()
        return MoodViewModel(
            getEntries: GetMoodEntriesUseCase(repository: repository),
            observeEntries: ObserveMoodEntriesUseCase(repository: repository),
            setMoodUseCase: SetMoodUseCase(repository: repository),
            setPhotoUseCase: SetMoodPhotoUseCase(repository: repository, photoStore: photoStore),
            getPhotoUseCase: GetMoodPhotoUseCase(photoStore: photoStore),
            observeAnalysisUseCase: ObserveMoodAnalysisUseCase(repository: analysisRepository),
            pushSender: SupabasePushNotificationSender(),
            currentUser: currentUser
        )
    }

    func makeGamesViewModel(currentUser: UserProfile) -> GamesViewModel {
        // Maçlar ve kurallar sunucuda (game_* fonksiyonları), hamleler canlı kanalda.
        GamesViewModel(
            currentUser: currentUser,
            repository: SupabaseGameRepository(),
            pushSender: SupabasePushNotificationSender()
        )
    }

}
