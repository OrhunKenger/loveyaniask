//
//  GameModule.swift
//  Loveyaniask
//
//  Yeni oyun eklemenin sözleşmesi. Bir oyun = bir GameModule + bir
//  GameController. Davet, geri sayım, kopma, sonuç ve rövanş ortak
//  altyapıda (GameSession); oyun sadece kendi kuralını ve ekranını yazar.
//
//  Yeni oyun eklemek:
//    1) `Games/<Oyun>/` altında modülü yaz:
//         enum TrueFalseGame: GameModule {
//             static let key = "true-false"          // GameInfo.id ile aynı
//             static func makeController(session: GameSession) -> GameController {
//                 TrueFalseController(session: session)
//             }
//         }
//    2) GameCatalog.modules listesine ekle.
//  Controller içinde:
//    - session.makeRandom()           → iki telefonda aynı soru/harf sırası
//    - session.send("answer", value)  → hamle gönder (Codable)
//    - session.on("answer", as: T.self) { value in … }  → rakibin hamlesi
//    - session.serverNow              → iki telefonda aynı saat (süreli turlar)
//    - session.finish(scores:winner:details:) → maçı bitir
//

import SwiftUI

protocol GameController: AnyObject {
    /// Oyun ekranı (oyun sürerken gösterilir).
    func makeView() -> AnyView
    /// Pes etme / kopma anında sunucuya yazılacak anlık puanlar.
    var currentScores: [UserProfile: Int] { get }
    /// Maç bittikten sonra oyun ekranı açık kalsın mı (oyuncu "Devam" deyene kadar).
    var holdsFinishedScreen: Bool { get }
}

extension GameController {
    var holdsFinishedScreen: Bool { false }
}

protocol GameModule {
    /// Veritabanındaki game_key ve GameInfo.id (küçük harf, tire).
    static var key: String { get }
    static func makeController(session: GameSession) -> GameController
}

enum GameCatalog {
    /// Oynanabilir oyunlar. Listede olmayan oyun "Yakında" görünür.
    static let modules: [any GameModule.Type] = [
        TrueFalseGame.self,
        MemoryLadderGame.self,
        SafeCrackerGame.self,
        LastLetterGame.self,
        AnagramGame.self,
        EstimateGame.self,
        SameWaveGame.self
    ]

    static func module(for key: String) -> (any GameModule.Type)? {
        modules.first { $0.key == key }
    }

    static func isPlayable(_ key: String) -> Bool {
        module(for: key) != nil
    }
}
