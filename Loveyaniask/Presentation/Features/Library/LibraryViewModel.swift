//
//  LibraryViewModel.swift
//  Loveyaniask
//
//  Kütüphane: gerçek zamanlı öğeler, tür filtresi, arama, durum & ikili puan.
//

import Foundation
import Observation

@Observable
final class LibraryViewModel {
    private(set) var items: [LibraryItem] = []
    var selectedKind: LibraryKind = .film
    var showingAdd = false
    var selectedItem: LibraryItem?

    // Arama
    var query = ""
    private(set) var searchResults: [LibrarySearchResult] = []
    private(set) var isSearching = false
    private(set) var lastError: String?

    let currentUser: UserProfile
    private let observeUseCase: ObserveLibraryUseCase
    private let addUseCase: AddLibraryItemUseCase
    private let updateUseCase: UpdateLibraryItemUseCase
    private let deleteUseCase: DeleteLibraryItemUseCase
    private let searchService: LibrarySearch
    private let pushSender: PushNotificationSender

    init(
        currentUser: UserProfile,
        observe: ObserveLibraryUseCase,
        add: AddLibraryItemUseCase,
        update: UpdateLibraryItemUseCase,
        delete: DeleteLibraryItemUseCase,
        search: LibrarySearch,
        pushSender: PushNotificationSender
    ) {
        self.currentUser = currentUser
        self.observeUseCase = observe
        self.addUseCase = add
        self.updateUseCase = update
        self.deleteUseCase = delete
        self.searchService = search
        self.pushSender = pushSender
        observe.execute { [weak self] items in
            self?.items = items.sorted { $0.addedAt > $1.addedAt }
        }
    }

    // MARK: - Filtreleme

    var itemsForSelectedKind: [LibraryItem] {
        items.filter { $0.kind == selectedKind }
    }

    func items(status: LibraryStatus) -> [LibraryItem] {
        // Tek geçişte filtrele (ara dizi oluşturmadan; raf döngüsünde 3 kez çağrılıyor).
        items.filter { $0.kind == selectedKind && $0.status == status }
    }

    var isEmptyForSelectedKind: Bool { itemsForSelectedKind.isEmpty }

    // MARK: - Raflar (yeni tasarım: Hepsi / Film / Dizi / Kitap)

    /// Raf filtresi; nil = Hepsi.
    var filter: LibraryKind? = nil

    /// Filtreye uyan, verilen durumdaki öğeler (en yeni önce).
    func shelfItems(status: LibraryStatus) -> [LibraryItem] {
        items.filter { $0.status == status && (filter == nil || $0.kind == filter) }
    }

    var isEmptyForFilter: Bool {
        !items.contains { filter == nil || $0.kind == filter }
    }

    /// "Bu akşam ne izlesek?" çarkı: sıradaki, posterli film/diziler (en fazla 12).
    var tonightPool: [LibraryItem] {
        Array(items.filter { $0.status == .want && $0.kind != .kitap && ($0.posterURL?.isEmpty == false) }.prefix(12))
    }

    /// + butonu: ekleme ekranı açık filtrenin türüyle başlasın.
    func startAdd() {
        selectedKind = filter ?? .film
        showingAdd = true
    }

    // MARK: - Arama

    @MainActor
    func runSearch() async {
        let q = query
        guard q.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 else {
            searchResults = []
            return
        }
        isSearching = true
        do {
            let results = try await searchService.search(query: q, kind: selectedKind)
            if q == query {
                searchResults = results
                lastError = nil
            }
        } catch {
            searchResults = []
            lastError = error.localizedDescription
        }
        isSearching = false
    }

    func clearSearch() {
        query = ""
        searchResults = []
    }

    // MARK: - Aksiyonlar

    func add(_ result: LibrarySearchResult) {
        let kind = selectedKind
        let id = addUseCase.execute(
            title: result.title,
            kind: kind,
            posterURL: result.posterURL,
            overview: result.overview,
            addedBy: currentUser.rawValue
        )
        pushSender.send(
            to: currentUser.partner,
            title: "\(currentUser.firstName) yeni bir \(kind.label.lowercased(with: Locale(identifier: "tr_TR"))) ekledi \(kind.emoji)",
            body: "\(result.title) · hemen puanla",
            dedupeKey: "add.library.\(id.uuidString)",
            link: "library/\(id.uuidString)"
        )
    }

    func setStatus(_ item: LibraryItem, _ status: LibraryStatus) {
        var updated = item
        updated.status = status
        updateUseCase.execute(updated)
        if selectedItem?.id == item.id { selectedItem = updated }
    }

    func setMyRating(_ item: LibraryItem, rating: Int) {
        var updated = item
        updated.ratings[currentUser.rawValue] = rating
        updateUseCase.execute(updated)
        if selectedItem?.id == item.id { selectedItem = updated }
        pushSender.send(
            to: currentUser.partner,
            title: "\(currentUser.firstName) bir şey puanladı",
            body: "\(item.title) — sen de puanla",
            dedupeKey: "rating.library.\(currentUser.rawValue)"
        )
    }

    func delete(_ item: LibraryItem) {
        deleteUseCase.execute(id: item.id)
        if selectedItem?.id == item.id { selectedItem = nil }
    }

    // MARK: - Yardımcılar

    func myRating(for item: LibraryItem) -> Int { item.ratings[currentUser.rawValue] ?? 0 }
    func rating(of profile: UserProfile, for item: LibraryItem) -> Int { item.ratings[profile.rawValue] ?? 0 }

    func ratingText(for item: LibraryItem) -> String {
        let avg = item.averageRating
        return avg <= 0 ? "" : String(format: "%.1f/10", avg)
    }
}
