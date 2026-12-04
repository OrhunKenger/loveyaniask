//
//  AppTab.swift
//  Loveyaniask
//
//  Alt bardaki sekmeler, soldan sağa: Arşiv · Kütüphane · Ana Sayfa · Oyunlar · Harita.
//  Alt bar Apple'ın kendi Liquid Glass TabView'ı (iOS 26); özel bar kaldırıldı.
//

import Foundation

enum AppTab: Int, CaseIterable, Identifiable, Hashable {
    case archive
    case library
    case home
    case games
    case places

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .archive: return "Arşiv"
        case .library: return "Kütüphane"
        case .home: return "Ana Sayfa"
        case .games: return "Oyunlar"
        case .places: return "Harita"
        }
    }

    /// SF Symbol — sistem seçiliyken dolu sürümünü kendisi kullanır.
    var systemImage: String {
        switch self {
        case .archive: return "photo.stack"
        case .library: return "books.vertical"
        case .home: return "heart"
        case .games: return "gamecontroller"
        case .places: return "map"
        }
    }
}
