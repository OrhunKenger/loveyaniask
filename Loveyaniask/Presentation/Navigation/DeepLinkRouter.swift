//
//  DeepLinkRouter.swift
//  Loveyaniask
//
//  Push bildirimine dokununca açılacak ekran. AppDelegate bildirimdeki
//  "link" alanını buraya yazar; RootView sekmeyi değiştirir, ilgili ekran
//  öğe yüklenince detayını açıp bağlantıyı tüketir.
//

import Foundation
import Observation

enum DeepLink: Equatable {
    case library(UUID)
    case place(UUID)
    case food(UUID)

    init?(_ string: String) {
        let parts = string.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[1]) else { return nil }
        switch parts[0] {
        case "library": self = .library(id)
        case "place": self = .place(id)
        case "food": self = .food(id)
        default: return nil
        }
    }

    var tab: AppTab {
        switch self {
        case .library: return .library
        case .place: return .places
        case .food: return .home
        }
    }
}

@Observable
final class DeepLinkRouter {
    static let shared = DeepLinkRouter()
    var pending: DeepLink?
    private init() {}
}
