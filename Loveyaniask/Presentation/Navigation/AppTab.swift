//
//  AppTab.swift
//  Loveyaniask
//
//  Alt bardaki sekmeler. Sıra: Ruh Hali · Ana Sayfa · Gittiğimiz.
//  Yeni sekme eklemek için buraya bir case eklemek yeterli.
//
//  NOT: "Gitmek İstediğimiz" (wishlist) sekmesi buradan kaldırıldı.
//  Wishlist verisi hâlâ Firebase'de duruyor (PlacesViewModel üzerinden,
//  PlacesView ile paylaşılan aynı repository) — sadece ayrı bir sekme olarak
//  gösterilmiyor. Haritanın olduğu (Gittiğimiz) sayfa güncellenince oraya taşınacak.
//

import Foundation

enum AppTab: Int, CaseIterable, Identifiable {
    case library
    case home
    case places

    var id: Int { rawValue }

    /// Seçili değilken gösterilen ikon.
    var icon: String {
        switch self {
        case .library: return "books.vertical"
        case .home: return "house"
        case .places: return "map"
        }
    }

    /// Seçiliyken gösterilen (dolu) ikon.
    var selectedIcon: String {
        switch self {
        case .library: return "books.vertical.fill"
        case .home: return "house.fill"
        case .places: return "map.fill"
        }
    }
}
