//
//  GameStats.swift
//  Loveyaniask
//
//  Skor tablosu ve oyun istatistikleri, biten maçlardan hesaplanır
//  (ayrı bir sayaç tutulmaz → hiçbir zaman maçlarla çelişmez).
//  Genel tablo = galibiyet sayısı; her oyunun kendi kaydı da ayrıca:
//  oynanan, galibiyet, beraberlik, toplam ve en iyi puan.
//

import Foundation

enum GameStatsPeriod: Int, CaseIterable, Identifiable {
    case week
    case month
    case all

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .week: return "Bu hafta"
        case .month: return "Bu ay"
        case .all: return "Tüm zamanlar"
        }
    }

    /// Dönemin başlangıcı (nil = sınırsız).
    func start(now: Date, calendar: Calendar) -> Date? {
        switch self {
        case .week: return calendar.dateInterval(of: .weekOfYear, for: now)?.start
        case .month: return calendar.dateInterval(of: .month, for: now)?.start
        case .all: return nil
        }
    }
}

/// Tek bir oyunun iki kişilik kaydı.
struct GameRecord: Equatable {
    var played = 0
    var draws = 0
    var wins: [UserProfile: Int] = [:]
    var totalScore: [UserProfile: Int] = [:]
    var bestScore: [UserProfile: Int] = [:]
    var lastPlayed: Date?

    func wins(of user: UserProfile) -> Int { wins[user] ?? 0 }
    func totalScore(of user: UserProfile) -> Int { totalScore[user] ?? 0 }
    func bestScore(of user: UserProfile) -> Int { bestScore[user] ?? 0 }

    /// Bu oyunda kim önde (eşitse nil).
    var leader: UserProfile? {
        let o = wins(of: .orhun), s = wins(of: .sevval)
        if o == s { return nil }
        return o > s ? .orhun : .sevval
    }
}

struct GameStats {
    /// Döneme düşen biten maçlar, en yeni önce.
    let matches: [GameMatch]

    init(allMatches: [GameMatch], period: GameStatsPeriod, now: Date = Date(), calendar: Calendar = .current) {
        let start = period.start(now: now, calendar: calendar)
        matches = allMatches
            .filter { $0.status == .finished }
            .filter { match in
                guard let start else { return true }
                return (match.finishedAt ?? match.createdAt) >= start
            }
            .sorted { ($0.finishedAt ?? $0.createdAt) > ($1.finishedAt ?? $1.createdAt) }
    }

    var played: Int { matches.count }

    func wins(of user: UserProfile) -> Int {
        matches.filter { $0.winner == user }.count
    }

    var draws: Int { matches.filter { $0.winner == nil }.count }

    /// Galibiyet payı (0…1); hiç kararlı maç yoksa 0.5.
    func winShare(of user: UserProfile) -> Double {
        let mine = wins(of: user)
        let theirs = wins(of: user.partner)
        guard mine + theirs > 0 else { return 0.5 }
        return Double(mine) / Double(mine + theirs)
    }

    /// En yeni maçtan geriye art arda kazanılanlar (berabere/kayıp seriyi bozar).
    func currentStreak(of user: UserProfile) -> Int {
        var streak = 0
        for match in matches {
            guard match.winner == user else { break }
            streak += 1
        }
        return streak
    }

    func record(for gameKey: String) -> GameRecord {
        var record = GameRecord()
        for match in matches where match.gameKey == gameKey {
            record.played += 1
            if let winner = match.winner {
                record.wins[winner, default: 0] += 1
            } else {
                record.draws += 1
            }
            for user in UserProfile.allCases {
                let score = match.score(of: user)
                record.totalScore[user, default: 0] += score
                record.bestScore[user] = max(record.bestScore[user] ?? 0, score)
            }
            let date = match.finishedAt ?? match.createdAt
            if record.lastPlayed.map({ date > $0 }) ?? true { record.lastPlayed = date }
        }
        return record
    }
}
