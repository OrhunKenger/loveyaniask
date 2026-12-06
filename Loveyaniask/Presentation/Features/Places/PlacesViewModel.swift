//
//  PlacesViewModel.swift
//  Loveyaniask
//
//  Gidilen mekanlar: liste, harita bölgesi, ekleme/silme, ikili puan.
//

import Foundation
import Observation
import SwiftUI
import MapKit

@Observable
final class PlacesViewModel {
    private(set) var places: [Place] = []
    var showingAdd = false
    var selectedPlace: Place?

    /// Dosya adına göre çözülmüş fotoğraflar (bkz. `photo(for:)`).
    @ObservationIgnored private var photoCache: [String: UIImage] = [:]

    let currentUser: UserProfile

    private let getPlaces: GetPlacesUseCase
    private let observePlacesUseCase: ObservePlacesUseCase
    private let addPlaceUseCase: AddPlaceUseCase
    private let deletePlaceUseCase: DeletePlaceUseCase
    private let getPhotoUseCase: GetPlacePhotoUseCase
    private let setRatingUseCase: SetPlaceRatingUseCase
    private let setVisitedUseCase: SetPlaceVisitedUseCase
    private let pushSender: PushNotificationSender

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMMM yyyy"
        return f
    }()

    init(
        currentUser: UserProfile,
        getPlaces: GetPlacesUseCase,
        observePlaces: ObservePlacesUseCase,
        addPlace: AddPlaceUseCase,
        deletePlace: DeletePlaceUseCase,
        getPhoto: GetPlacePhotoUseCase,
        setRating: SetPlaceRatingUseCase,
        setVisited: SetPlaceVisitedUseCase,
        pushSender: PushNotificationSender
    ) {
        self.currentUser = currentUser
        self.getPlaces = getPlaces
        self.observePlacesUseCase = observePlaces
        self.addPlaceUseCase = addPlace
        self.deletePlaceUseCase = deletePlace
        self.getPhotoUseCase = getPhoto
        self.setRatingUseCase = setRating
        self.setVisitedUseCase = setVisited
        self.pushSender = pushSender
        // Firebase'den gerçek zamanlı dinle.
        observePlaces.execute { [weak self] places in
            self?.places = places.sorted { $0.dateVisited > $1.dateVisited }
        }
    }

    /// Gittiğimiz mekanlar.
    var visitedPlaces: [Place] { places.filter { $0.visited } }
    /// Gitmek istediğimiz mekanlar (hayal listesi).
    var wishlistPlaces: [Place] { places.filter { !$0.visited } }

    func reload() {
        places = getPlaces.execute()
    }

    func place(by id: UUID) -> Place? {
        places.first { $0.id == id }
    }

    /// Bu mekan (ada göre) ilgili listede zaten ekli mi? Tekrar eklemeyi önlemek için.
    /// wishlist = true → hayal listesi, false → gittiğimiz mekanlar.
    func isAdded(name: String, wishlist: Bool) -> Bool {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return false }
        let list = wishlist ? wishlistPlaces : visitedPlaces
        return list.contains {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key
        }
    }

    // MARK: - Ekleme / silme / puan

    func add(name: String, latitude: Double, longitude: Double, rating: Int, note: String, dateVisited: Date, imageData: Data?, visited: Bool = true) {
        let id = addPlaceUseCase.execute(
            name: name,
            latitude: latitude,
            longitude: longitude,
            raterKey: currentUser.rawValue,
            rating: rating,
            note: note,
            dateVisited: dateVisited,
            imageData: imageData,
            visited: visited
        )
        // Repository optimistik güncelleyip observer'ı tetikler; reload() gereksiz.
        pushSender.send(
            to: currentUser.partner,
            title: "\(currentUser.firstName) haritaya bir yer ekledi 📍",
            body: "\(name) · sen de puanla",
            dedupeKey: "add.place.\(id.uuidString)",
            link: "place/\(id.uuidString)"
        )
    }

    /// "Gittik ✓" — hayal listesindeki mekanı gittiğimize taşır.
    func markVisited(_ place: Place) {
        setVisitedUseCase.execute(placeId: place.id, visited: true, dateVisited: Date())
    }

    func delete(_ place: Place) {
        deletePlaceUseCase.execute(id: place.id)
    }

    func setMyRating(_ place: Place, rating: Int) {
        setRatingUseCase.execute(placeId: place.id, userKey: currentUser.rawValue, rating: rating)
        pushSender.send(
            to: currentUser.partner,
            title: "\(currentUser.firstName) bir yeri puanladı",
            body: "\(place.name) — sen de puanla",
            dedupeKey: "rating.place.\(currentUser.rawValue)"
        )
    }

    func myRating(for place: Place) -> Int {
        place.ratings[currentUser.rawValue] ?? 0
    }

    func rating(of profile: UserProfile, for place: Place) -> Int {
        place.ratings[profile.rawValue] ?? 0
    }

    // MARK: - Görsel yardımcılar

    /// Mekan fotoğrafı — diskten okuma ve JPEG çözme dosya başına BİR KEZ.
    /// Eskiden çağıran taraf her çizimde `UIImage(data:)` çağırıyordu; kaydırılan
    /// bir listede bu, görünen her kart için her karede disk + decode demekti.
    func photo(for place: Place) -> UIImage? {
        guard let name = place.photoFileName else { return nil }
        if let cached = photoCache[name] { return cached }
        guard let data = getPhotoUseCase.execute(fileName: name),
              let image = UIImage(data: data) else { return nil }
        let prepared = image.preparingForDisplay() ?? image
        photoCache[name] = prepared
        return prepared
    }

    func coordinate(for place: Place) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
    }

    /// Ortalama puana göre kırmızıdan yeşile akıcı bir geçiş — 3 sabit renk
    /// yerine 10 seviyenin her biri kendi tonunda görünür (trafik ışığı gibi
    /// kademeli, ama pürüzsüz bir geçişle).
    func pinColor(for place: Place) -> Color {
        let avg = place.averageRating
        guard avg > 0 else { return .gray }
        let t = min(max(avg / 10, 0), 1)

        let red = (r: 255.0, g: 59.0, b: 48.0)
        let orange = (r: 255.0, g: 204.0, b: 0.0)
        let green = (r: 52.0, g: 199.0, b: 89.0)

        let start = t < 0.5 ? red : orange
        let end = t < 0.5 ? orange : green
        let localT = t < 0.5 ? t / 0.5 : (t - 0.5) / 0.5

        let r = start.r + (end.r - start.r) * localT
        let g = start.g + (end.g - start.g) * localT
        let b = start.b + (end.b - start.b) * localT
        return Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: 1)
    }

    func averageText(for place: Place) -> String {
        let avg = place.averageRating
        return avg <= 0 ? "Puan yok" : String(format: "%.1f/10", avg)
    }

    func dateText(for place: Place) -> String {
        Self.dateFormatter.string(from: place.dateVisited)
    }

    var initialRegion: MKCoordinateRegion {
        if let first = places.first {
            return MKCoordinateRegion(
                center: coordinate(for: first),
                span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
            )
        }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 39.0, longitude: 35.0),
            span: MKCoordinateSpan(latitudeDelta: 8, longitudeDelta: 8)
        )
    }
}
