//
//  SupabaseGameRepository.swift
//  Loveyaniask
//
//  GameRepository'nin Supabase implementasyonu.
//  - Maç listesi: game_matches tablosu, gerçek zamanlı (SupabaseTableWatcher).
//  - Durum değişiklikleri: sunucu fonksiyonları (game_invite, game_accept, ...).
//    Tabloya doğrudan yazma yetkisi yok; kurallar sunucuda.
//  - Canlı kanal: "game:<maç id>" özel broadcast kanalı (sadece iki üye girebilir).
//

import Foundation
import Supabase

// MARK: - Satır ve parametreler

nonisolated struct GameMatchRow: Decodable, Sendable {
    let id: UUID
    let gameKey: String
    let inviterKey: String
    let inviteeKey: String
    let status: String
    let prize: String?
    let seed: Int64
    let rematchOf: UUID?
    let createdAt: String
    let expiresAt: String
    let acceptedAt: String?
    let startsAt: String?
    let finishedAt: String?
    let winnerKey: String?
    let scores: [String: Int]
    let details: [String: Double]
    let endReason: String?
    let options: [String: Double]?

    enum CodingKeys: String, CodingKey {
        case id, status, prize, seed, scores, details, options
        case gameKey = "game_key"
        case inviterKey = "inviter_key"
        case inviteeKey = "invitee_key"
        case rematchOf = "rematch_of"
        case createdAt = "created_at"
        case expiresAt = "expires_at"
        case acceptedAt = "accepted_at"
        case startsAt = "starts_at"
        case finishedAt = "finished_at"
        case winnerKey = "winner_key"
        case endReason = "end_reason"
    }
}

nonisolated private struct MatchParam: Encodable, Sendable {
    let p_match: UUID
}

nonisolated private struct InviteParams: Encodable, Sendable {
    let p_game_key: String
    let p_prize: String?
    let p_rematch_of: UUID?
    let p_options: [String: Double]
}

nonisolated private struct FinishParams: Encodable, Sendable {
    let p_match: UUID
    let p_scores: [String: Int]
    let p_winner: String?
    let p_details: [String: Double]

    enum CodingKeys: String, CodingKey {
        case p_match, p_scores, p_winner, p_details
    }

    // p_winner'ın varsayılanı yok: berabere için açıkça null gönderilmeli.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_match, forKey: .p_match)
        try c.encode(p_scores, forKey: .p_scores)
        if let p_winner { try c.encode(p_winner, forKey: .p_winner) } else { try c.encodeNil(forKey: .p_winner) }
        try c.encode(p_details, forKey: .p_details)
    }
}

nonisolated private struct ScoresParams: Encodable, Sendable {
    let p_match: UUID
    let p_scores: [String: Int]?
}

nonisolated private struct TriviaParams: Encodable, Sendable {
    let p_match: UUID
    let p_count: Int
}

nonisolated private struct MatchParams: Encodable, Sendable {
    let p_match: UUID
}

nonisolated struct EstimateQuestionRow: Decodable, Sendable {
    let ord: Int
    let category: String
    let difficulty: Int
    let question: String
    let answer: Double
    let unit: String
    let explanation: String
    let weird: Bool
}

nonisolated struct TriviaQuestionRow: Decodable, Sendable {
    let ord: Int
    let questionId: UUID
    let statement: String
    let answer: Bool
    let explanation: String
    let category: String?

    enum CodingKeys: String, CodingKey {
        case ord, statement, answer, explanation, category
        case questionId = "question_id"
    }
}

// MARK: - Depo

final class SupabaseGameRepository: GameRepository {
    private let client: SupabaseClient
    private var cache: [GameMatch] = []
    private var onChange: (([GameMatch]) -> Void)?
    private var watcher: SupabaseTableWatcher?

    init(client: SupabaseClient = SupabaseService.client) {
        self.client = client
        watcher = SupabaseTableWatcher(name: "games", tables: ["game_matches"], client: client) { [weak self] in
            await self?.reload()
        }
    }

    private func reload() async {
        do {
            let rows: [GameMatchRow] = try await client.from("game_matches")
                .select()
                .order("created_at", ascending: false)
                .limit(1000)
                .execute()
                .value
            cache = rows.compactMap(Self.decode)
            onChange?(cache)
        } catch {
            print("SupabaseGameRepository: okunamadı — \(error)")
        }
    }

    func observe(_ onChange: @escaping ([GameMatch]) -> Void) {
        self.onChange = onChange
        onChange(cache)
    }

    func refresh() {
        watcher?.trigger()
    }

    // MARK: Sunucu fonksiyonları

    func serverTime() async throws -> Date {
        try await mapErrors {
            let text: String = try await client.rpc("game_server_time").execute().value
            guard let date = DBDate.timestamp(text) else { throw GameError.network }
            return date
        }
    }

    func invite(gameKey: String, prize: String?, rematchOf: UUID?, options: [String: Double]) async throws -> GameMatch {
        try await callMatch("game_invite", InviteParams(p_game_key: gameKey, p_prize: prize, p_rematch_of: rematchOf, p_options: options))
    }

    func accept(_ matchId: UUID) async throws -> GameMatch {
        try await callMatch("game_accept", MatchParam(p_match: matchId))
    }

    func dismiss(_ matchId: UUID) async throws -> GameMatch {
        try await callMatch("game_dismiss", MatchParam(p_match: matchId))
    }

    func heartbeat(_ matchId: UUID) async throws -> Date {
        try await mapErrors {
            let text: String = try await client.rpc("game_heartbeat", params: MatchParam(p_match: matchId)).execute().value
            guard let date = DBDate.timestamp(text) else { throw GameError.network }
            return date
        }
    }

    func finish(_ matchId: UUID, scores: [UserProfile: Int], winner: UserProfile?, details: [String: Double]) async throws -> GameMatch {
        try await callMatch("game_finish", FinishParams(
            p_match: matchId,
            p_scores: Self.encodeScores(scores),
            p_winner: winner?.rawValue,
            p_details: details
        ))
    }

    func resign(_ matchId: UUID, scores: [UserProfile: Int]?) async throws -> GameMatch {
        try await callMatch("game_resign", ScoresParams(p_match: matchId, p_scores: scores.map(Self.encodeScores)))
    }

    func claimForfeit(_ matchId: UUID, scores: [UserProfile: Int]?) async throws -> GameMatch {
        try await callMatch("game_claim_forfeit", ScoresParams(p_match: matchId, p_scores: scores.map(Self.encodeScores)))
    }

    func makeChannel(matchId: UUID, me: UserProfile) -> GameChannel {
        SupabaseGameChannel(client: client, topic: "game:\(matchId.uuidString.lowercased())", me: me)
    }

    func triviaQuestions(_ matchId: UUID, count: Int) async throws -> [TriviaQuestion] {
        try await mapErrors {
            let rows: [TriviaQuestionRow] = try await client
                .rpc("trivia_questions_for_match", params: TriviaParams(p_match: matchId, p_count: count))
                .execute()
                .value
            return rows
                .sorted { $0.ord < $1.ord }
                .map {
                    TriviaQuestion(
                        id: $0.questionId,
                        order: $0.ord,
                        statement: $0.statement,
                        answer: $0.answer,
                        explanation: $0.explanation,
                        category: $0.category
                    )
                }
        }
    }

    func estimateQuestions(_ matchId: UUID, count: Int) async throws -> [EstimateQuestion] {
        try await mapErrors {
            let rows: [EstimateQuestionRow] = try await client
                .rpc("estimate_questions_for_match", params: TriviaParams(p_match: matchId, p_count: count))
                .execute()
                .value
            return rows
                .sorted { $0.ord < $1.ord }
                .map {
                    EstimateQuestion(
                        c: $0.category, d: $0.difficulty, q: $0.question, a: $0.answer,
                        u: $0.unit, e: $0.explanation, w: $0.weird
                    )
                }
        }
    }

    func sameWaveWord(_ matchId: UUID) async throws -> String {
        try await mapErrors {
            let word: String = try await client
                .rpc("same_wave_word_for_match", params: MatchParams(p_match: matchId))
                .execute()
                .value
            return word
        }
    }

    // MARK: Yardımcılar

    private func callMatch(_ function: String, _ params: some Encodable & Sendable) async throws -> GameMatch {
        let match = try await mapErrors {
            let row: GameMatchRow = try await client.rpc(function, params: params).execute().value
            guard let match = Self.decode(row) else { throw GameError.badState }
            return match
        }
        // Listeyi hemen güncelle (gerçek zamanlı olay gelmeden de).
        if let i = cache.firstIndex(where: { $0.id == match.id }) {
            cache[i] = match
        } else {
            cache.insert(match, at: 0)
        }
        onChange?(cache)
        return match
    }

    private func mapErrors<T>(_ operation: () async throws -> T) async throws -> T {
        do {
            return try await operation()
        } catch let error as GameError {
            throw error
        } catch let error as PostgrestError {
            print("SupabaseGameRepository: sunucu hatası — \(error.message)")
            throw GameError(serverMessage: error.message)
        } catch {
            print("SupabaseGameRepository: bağlantı hatası — \(error)")
            throw GameError.network
        }
    }

    private static func encodeScores(_ scores: [UserProfile: Int]) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: scores.map { ($0.key.rawValue, $0.value) })
    }

    private static func decode(_ r: GameMatchRow) -> GameMatch? {
        guard
            let inviter = UserProfile(rawValue: r.inviterKey),
            let invitee = UserProfile(rawValue: r.inviteeKey),
            let status = GameMatchStatus(rawValue: r.status),
            let createdAt = DBDate.timestamp(r.createdAt),
            let expiresAt = DBDate.timestamp(r.expiresAt)
        else { return nil }

        var scores: [UserProfile: Int] = [:]
        for (key, value) in r.scores {
            if let user = UserProfile(rawValue: key) { scores[user] = value }
        }

        return GameMatch(
            id: r.id,
            gameKey: r.gameKey,
            inviter: inviter,
            invitee: invitee,
            status: status,
            prize: r.prize,
            seed: UInt64(bitPattern: r.seed),
            rematchOf: r.rematchOf,
            createdAt: createdAt,
            expiresAt: expiresAt,
            acceptedAt: DBDate.timestamp(r.acceptedAt),
            startsAt: DBDate.timestamp(r.startsAt),
            finishedAt: DBDate.timestamp(r.finishedAt),
            winner: r.winnerKey.flatMap(UserProfile.init(rawValue:)),
            scores: scores,
            details: r.details,
            endReason: r.endReason.flatMap(GameEndReason.init(rawValue:)),
            options: r.options ?? [:]
        )
    }
}

// MARK: - Canlı kanal

/// "game:<id>" özel broadcast kanalı. Bütün mesajlar tek olay adıyla ("env")
/// GameEnvelope olarak gider; sıralama/eksik tamamlama GameSession'da.
final class SupabaseGameChannel: GameChannel {
    var onEnvelope: ((GameEnvelope) -> Void)?
    var onConnected: (() -> Void)?

    private let client: SupabaseClient
    private let topic: String
    private let me: UserProfile
    private var channel: RealtimeChannelV2?
    private var tasks: [Task<Void, Never>] = []

    private static let event = "env"

    init(client: SupabaseClient, topic: String, me: UserProfile) {
        self.client = client
        self.topic = topic
        self.me = me
    }

    func connect() {
        guard channel == nil else { return }
        let channel = client.channel(topic) { config in
            config.isPrivate = true
        }
        self.channel = channel

        // Dinleyiciler abonelikten ÖNCE kurulmalı.
        let messages = channel.broadcastStream(event: Self.event)
        let statuses = channel.statusChange
        let myKey = me.rawValue

        tasks.append(Task { [weak self] in
            for await json in messages {
                guard
                    let payload = json["payload"]?.objectValue,
                    let envelope = try? payload.decode(as: GameEnvelope.self),
                    envelope.from != myKey
                else { continue }
                self?.onEnvelope?(envelope)
            }
        })
        tasks.append(Task { [weak self] in
            for await status in statuses where status == .subscribed {
                // İlk bağlantı ve her yeniden bağlanma.
                self?.onConnected?()
            }
        })
        tasks.append(Task { [topic] in
            do {
                try await channel.subscribeWithError()
            } catch {
                print("SupabaseGameChannel(\(topic)): abonelik kurulamadı — \(error)")
            }
        })
    }

    func send(_ envelope: GameEnvelope) {
        guard let channel else { return }
        let topic = self.topic
        Task {
            do {
                try await channel.broadcast(event: Self.event, message: envelope)
            } catch {
                print("SupabaseGameChannel(\(topic)): gönderilemedi — \(error)")
            }
        }
    }

    func close() {
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
        onEnvelope = nil
        onConnected = nil
        if let channel {
            let client = self.client
            Task { await client.removeChannel(channel) }
        }
        channel = nil
    }

    deinit {
        tasks.forEach { $0.cancel() }
    }
}
