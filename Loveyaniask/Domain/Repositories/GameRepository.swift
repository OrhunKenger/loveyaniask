//
//  GameRepository.swift
//  Loveyaniask
//
//  Oyun altyapısının Domain sözleşmeleri:
//  - GameRepository: maç listesi + davet/kabul/bitiş gibi durum değişiklikleri
//    (hepsi sunucu fonksiyonu; iki telefon farklı şey yazamaz).
//  - GameChannel: oyun sırasındaki canlı kanal (hamle mesajları + kim odada).
//

import Foundation

enum GameError: Error, Equatable {
    case notMember
    case openMatchExists
    case notFound
    case notAllowed
    case expired
    case badState
    case tooEarly
    case opponentPresent
    case badInput
    case network

    /// Sunucu fonksiyonlarının makine okunur hata mesajından.
    init(serverMessage: String) {
        switch serverMessage {
        case "not_member": self = .notMember
        case "open_match_exists": self = .openMatchExists
        case "not_found": self = .notFound
        case "not_allowed": self = .notAllowed
        case "expired": self = .expired
        case "bad_state": self = .badState
        case "too_early": self = .tooEarly
        case "opponent_present": self = .opponentPresent
        case "bad_input": self = .badInput
        default: self = .network
        }
    }

    var userMessage: String {
        switch self {
        case .openMatchExists: return "Zaten açık bir maç ya da davet var."
        case .expired: return "Davetin süresi dolmuş."
        case .notFound, .badState: return "Bu maç artık geçerli değil."
        case .network: return "Bağlantı sorunu, tekrar dene."
        default: return "Bir şeyler ters gitti, tekrar dene."
        }
    }
}

protocol GameRepository: AnyObject {
    /// Bütün maçlar (en yeni önce). Her değişiklikte tekrar çağrılır.
    func observe(_ onChange: @escaping ([GameMatch]) -> Void)
    /// Listeyi hemen yeniden okur (bir fonksiyon çağrısından sonra).
    func refresh()

    func serverTime() async throws -> Date
    /// `options`: oyuna özel ayarlar (ör. ["digits": 6]); rövanşta boş verilirse sunucu öncekini kullanır.
    func invite(gameKey: String, prize: String?, rematchOf: UUID?, options: [String: Double]) async throws -> GameMatch
    func accept(_ matchId: UUID) async throws -> GameMatch
    /// Davet edilen için "reddet", davet eden için "geri çek".
    func dismiss(_ matchId: UUID) async throws -> GameMatch
    /// Oyunda "buradayım" sinyali; sunucu saatini döner.
    func heartbeat(_ matchId: UUID) async throws -> Date
    func finish(_ matchId: UUID, scores: [UserProfile: Int], winner: UserProfile?, details: [String: Double]) async throws -> GameMatch
    func resign(_ matchId: UUID, scores: [UserProfile: Int]?) async throws -> GameMatch
    func claimForfeit(_ matchId: UUID, scores: [UserProfile: Int]?) async throws -> GameMatch

    func makeChannel(matchId: UUID, me: UserProfile) -> GameChannel

    /// Soru oyunları: maçın soruları (ilk çağrıda sunucu seçer, sonra hep aynı liste).
    func triviaQuestions(_ matchId: UUID, count: Int) async throws -> [TriviaQuestion]
    /// Tahmin Ustası: maçın sayısal soruları (sunucu seçer, iki telefona aynı liste).
    func estimateQuestions(_ matchId: UUID, count: Int) async throws -> [EstimateQuestion]
    /// Aynı Dalga: maçın başlangıç kelimesi (sunucu seçer, iki telefona aynı kelime).
    func sameWaveWord(_ matchId: UUID) async throws -> String
}

/// Canlı kanaldan geçen tek mesaj. Hamleler sıra numaralıdır (seq ≥ 1);
/// seq 0 kontrol mesajıdır (merhaba / eksikleri tekrar gönder).
nonisolated struct GameEnvelope: Codable, Sendable, Equatable {
    let from: String
    let seq: Int
    let type: String
    /// Hamle içeriği (JSON metni) — her oyun kendi tipini kodlar.
    let body: String
}

protocol GameChannel: AnyObject {
    /// Rakipten gelen mesajlar (kendi mesajlarımız gelmez).
    /// Rakibin odada olup olmadığı da buradan anlaşılır: her 3 sn'de bir
    /// "_ping" gönderilir (Presence yerine; kaçan "ayrıldı" olayı oyunu kilitlemesin).
    var onEnvelope: ((GameEnvelope) -> Void)? { get set }
    /// Kanal (yeniden) bağlandığında — eksikleri istemek için.
    var onConnected: (() -> Void)? { get set }

    func connect()
    func send(_ envelope: GameEnvelope)
    func close()
}
