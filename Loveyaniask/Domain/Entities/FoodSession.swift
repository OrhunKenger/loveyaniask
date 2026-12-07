//
//  FoodSession.swift
//  Loveyaniask
//
//  "Ne yiyoruz?" oturumu: biri başlatır, yakındaki yerler kart kart gelir,
//  ikisi de aynı yeri beğenince eşleşir.
//

import Foundation

/// Kartta gösterilen yer (sunucuda places dizisinin bir öğesi).
nonisolated struct FoodPlace: Codable, Equatable, Hashable, Sendable {
    /// Ad
    let n: String
    /// Tür anahtarı (restaurant, cafe, bakery, ...)
    let c: String
    /// Kısa adres
    let a: String
    let lat: Double
    let lon: Double
    /// Başlatana uzaklık (metre)
    let d: Int
}

enum FoodSessionStatus: String, Sendable {
    case active, matched, closed
}

struct FoodSession: Identifiable, Equatable {
    let id: UUID
    let starter: UserProfile
    let places: [FoodPlace]
    let status: FoodSessionStatus
    let matchedIndex: Int?
    let createdAt: Date
    let matchedAt: Date?

    var matchedPlace: FoodPlace? {
        guard let i = matchedIndex, places.indices.contains(i) else { return nil }
        return places[i]
    }
}

struct FoodSwipe: Equatable {
    let member: UserProfile
    let index: Int
    let liked: Bool
}
