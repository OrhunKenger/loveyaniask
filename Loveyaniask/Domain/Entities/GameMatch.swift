//
//  GameMatch.swift
//  Loveyaniask
//
//  Bir oyun maçı (tablo: game_matches). Davetten bitişe bütün yaşam döngüsü
//  sunucuda tutulur; uygulama sadece okur, değişiklikleri fonksiyonlarla ister.
//

import Foundation

enum GameMatchStatus: String {
    case invited      // davet bekliyor (5 dk)
    case declined     // davet edilen reddetti
    case cancelled    // davet eden geri çekti
    case expired      // 5 dk içinde kabul edilmedi
    case active       // geri sayım / oyun sürüyor
    case finished     // bitti (normal, pes, kopma)
    case abandoned    // ikisi de kayboldu, sayılmaz
}

enum GameEndReason: String {
    case completed    // oyun normal bitti
    case forfeit      // rakip 20 sn dönmedi
    case resign       // pes edildi
}

struct GameMatch: Identifiable, Equatable {
    let id: UUID
    let gameKey: String
    let inviter: UserProfile
    let invitee: UserProfile
    let status: GameMatchStatus
    let prize: String?
    /// İki telefonda aynı içeriğin (soru, harf, sayı) üretilmesi için ortak tohum.
    let seed: UInt64
    let rematchOf: UUID?
    let createdAt: Date
    let expiresAt: Date
    let acceptedAt: Date?
    /// Sunucu saatine göre ortak başlangıç anı.
    let startsAt: Date?
    let finishedAt: Date?
    /// finished + nil = berabere (ya da ortak oyun).
    let winner: UserProfile?
    let scores: [UserProfile: Int]
    /// Oyuna özel sayısal istatistikler (doğru sayısı, süre vb.).
    let details: [String: Double]
    let endReason: GameEndReason?
    /// Oyuna özel ayarlar (daveti gönderen seçer), ör. ["digits": 6].
    let options: [String: Double]

    func option(_ key: String) -> Int? {
        options[key].map { Int($0) }
    }

    func involves(_ user: UserProfile) -> Bool {
        inviter == user || invitee == user
    }

    func opponent(of user: UserProfile) -> UserProfile {
        inviter == user ? invitee : inviter
    }

    func score(of user: UserProfile) -> Int {
        scores[user] ?? 0
    }

    var isFinished: Bool { status == .finished }
    var isDraw: Bool { status == .finished && winner == nil }

    /// Davet hâlâ geçerli mi (sunucu henüz "expired" yazmamış olabilir).
    func isPendingInvite(serverNow: Date) -> Bool {
        status == .invited && expiresAt > serverNow
    }
}
