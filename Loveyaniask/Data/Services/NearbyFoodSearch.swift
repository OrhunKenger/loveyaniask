//
//  NearbyFoodSearch.swift
//  Loveyaniask
//
//  "Ne yiyoruz?" için konum + yakındaki yeme-içme yerleri (Apple Haritalar,
//  ücretsiz, anahtar yok). Zincir/zincir değil hepsi gelir. Tek arama en
//  fazla ~25 sonuç döndüğü için birkaç aramanın sonucu birleştirilir.
//

import CoreLocation
import MapKit

enum NearbyFoodError: Error {
    case denied
    case unavailable
    case empty
}

enum NearbyFoodSearch {
    /// Kart destesindeki en fazla yer sayısı.
    static let maxPlaces = 80
    /// Birleştirilen aramalar (nil = kategoriye göre yakındaki yerler).
    static let queries: [String?] = [nil, "restoran", "kafe", "yemek", "tatlı", "kebap", "burger", "pizza", "balık", "kahvaltı", "lokanta"]
    nonisolated static let categories: [MKPointOfInterestCategory] = [.restaurant, .cafe, .bakery, .brewery, .winery, .nightlife]

    // MARK: Konum

    static func currentLocation() async throws -> CLLocation {
        let status = CLLocationManager().authorizationStatus
        if status == .denied || status == .restricted { throw NearbyFoodError.denied }

        // İzin penceresini bu oturum açar (iOS 18+).
        let serviceSession = CLServiceSession(authorization: .whenInUse)
        defer { serviceSession.invalidate() }

        return try await withThrowingTaskGroup(of: CLLocation.self) { group in
            group.addTask {
                for try await update in CLLocationUpdate.liveUpdates() {
                    if update.authorizationDenied || update.authorizationDeniedGlobally {
                        throw NearbyFoodError.denied
                    }
                    if let location = update.location,
                       location.horizontalAccuracy >= 0, location.horizontalAccuracy < 1000 {
                        return location
                    }
                }
                throw NearbyFoodError.unavailable
            }
            group.addTask {
                try await Task.sleep(for: .seconds(20))
                throw NearbyFoodError.unavailable
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw NearbyFoodError.unavailable }
            return first
        }
    }

    // MARK: Arama

    static func search(center: CLLocationCoordinate2D, radius: CLLocationDistance) async -> [FoodPlace] {
        var all: [FoodPlace] = []
        await withTaskGroup(of: [FoodPlace].self) { group in
            for query in queries {
                group.addTask { await run(query: query, center: center, radius: radius) }
            }
            for await list in group { all += list }
        }

        var seen = Set<String>()
        let unique = all.filter { place in
            guard place.d <= Int(radius) else { return false }
            let key = "\(place.n.lowercased(with: Locale(identifier: "tr_TR")))|\((place.lat * 1000).rounded())|\((place.lon * 1000).rounded())"
            return seen.insert(key).inserted
        }
        return Array(unique.shuffled().prefix(maxPlaces))
    }

    nonisolated private static func run(query: String?, center: CLLocationCoordinate2D, radius: CLLocationDistance) async -> [FoodPlace] {
        let filter = MKPointOfInterestFilter(including: categories)
        let search: MKLocalSearch
        if let query {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.region = MKCoordinateRegion(center: center, latitudinalMeters: radius * 2, longitudinalMeters: radius * 2)
            request.resultTypes = .pointOfInterest
            request.pointOfInterestFilter = filter
            search = MKLocalSearch(request: request)
        } else {
            let request = MKLocalPointsOfInterestRequest(center: center, radius: radius)
            request.pointOfInterestFilter = filter
            search = MKLocalSearch(request: request)
        }
        guard let response = try? await search.start() else { return [] }

        let origin = CLLocation(latitude: center.latitude, longitude: center.longitude)
        return response.mapItems.compactMap { item in
            guard let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
            let placemark = item.placemark
            let coordinate = placemark.coordinate
            let distance = origin.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
            let address = [placemark.thoroughfare, placemark.subLocality ?? placemark.locality]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
            return FoodPlace(
                n: String(name.prefix(80)),
                c: categoryKey(item.pointOfInterestCategory),
                a: String(address.prefix(120)),
                lat: coordinate.latitude,
                lon: coordinate.longitude,
                d: Int(distance.rounded())
            )
        }
    }

    nonisolated private static func categoryKey(_ category: MKPointOfInterestCategory?) -> String {
        switch category {
        case .cafe?: return "cafe"
        case .bakery?: return "bakery"
        case .brewery?: return "brewery"
        case .winery?: return "winery"
        case .nightlife?: return "nightlife"
        default: return "restaurant"
        }
    }
}
