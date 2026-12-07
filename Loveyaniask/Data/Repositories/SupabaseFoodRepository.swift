//
//  SupabaseFoodRepository.swift
//  Loveyaniask
//
//  FoodRepository'nin Supabase implementasyonu (food_sessions, food_swipes).
//  Yazma sadece fonksiyonlarla: food_start / food_swipe / food_close.
//

import Foundation
import Supabase

nonisolated struct FoodSessionRow: Decodable, Sendable {
    let id: UUID
    let starterKey: String
    let places: [FoodPlace]
    let status: String
    let matchedIndex: Int?
    let createdAt: String
    let matchedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, places, status
        case starterKey = "starter_key"
        case matchedIndex = "matched_index"
        case createdAt = "created_at"
        case matchedAt = "matched_at"
    }
}

nonisolated struct FoodSwipeRow: Decodable, Sendable {
    let memberKey: String
    let idx: Int
    let liked: Bool

    enum CodingKeys: String, CodingKey {
        case idx, liked
        case memberKey = "member_key"
    }
}

nonisolated private struct FoodStartParams: Encodable, Sendable {
    let p_latitude: Double
    let p_longitude: Double
    let p_places: [FoodPlace]
}

nonisolated private struct FoodSwipeParams: Encodable, Sendable {
    let p_session: UUID
    let p_index: Int
    let p_liked: Bool
}

nonisolated private struct FoodCloseParams: Encodable, Sendable {
    let p_session: UUID
}

final class SupabaseFoodRepository: FoodRepository {
    private let client: SupabaseClient
    private var session: FoodSession?
    private var swipes: [FoodSwipe] = []
    private var onChange: ((FoodSession?, [FoodSwipe]) -> Void)?
    private var watcher: SupabaseTableWatcher?

    init(client: SupabaseClient = SupabaseService.client) {
        self.client = client
        watcher = SupabaseTableWatcher(name: "food", tables: ["food_sessions", "food_swipes"], client: client) { [weak self] in
            await self?.reload()
        }
    }

    func observe(_ onChange: @escaping (FoodSession?, [FoodSwipe]) -> Void) {
        self.onChange = onChange
        onChange(session, swipes)
    }

    private func reload() async {
        do {
            let rows: [FoodSessionRow] = try await client
                .from("food_sessions")
                .select()
                .order("created_at", ascending: false)
                .limit(1)
                .execute()
                .value
            guard let row = rows.first, let latest = Self.decode(row) else {
                session = nil
                swipes = []
                onChange?(nil, [])
                return
            }
            let swipeRows: [FoodSwipeRow] = try await client
                .from("food_swipes")
                .select("member_key,idx,liked")
                .eq("session_id", value: latest.id.uuidString)
                .execute()
                .value
            session = latest
            swipes = swipeRows.compactMap { r in
                UserProfile(rawValue: r.memberKey).map { FoodSwipe(member: $0, index: r.idx, liked: r.liked) }
            }
            onChange?(session, swipes)
        } catch {
            print("SupabaseFoodRepository: okunamadı — \(error)")
        }
    }

    func start(latitude: Double, longitude: Double, places: [FoodPlace]) async throws -> FoodSession {
        let row: FoodSessionRow = try await client
            .rpc("food_start", params: FoodStartParams(p_latitude: latitude, p_longitude: longitude, p_places: places))
            .execute()
            .value
        guard let started = Self.decode(row) else { throw URLError(.cannotParseResponse) }
        session = started
        swipes = []
        onChange?(session, swipes)
        return started
    }

    func swipe(session id: UUID, index: Int, liked: Bool) async throws -> Bool {
        let matched: Bool = try await client
            .rpc("food_swipe", params: FoodSwipeParams(p_session: id, p_index: index, p_liked: liked))
            .execute()
            .value
        if matched { watcher?.trigger() }
        return matched
    }

    func close(session id: UUID) async throws {
        try await client.rpc("food_close", params: FoodCloseParams(p_session: id)).execute()
        watcher?.trigger()
    }

    private static func decode(_ r: FoodSessionRow) -> FoodSession? {
        guard let starter = UserProfile(rawValue: r.starterKey),
              let status = FoodSessionStatus(rawValue: r.status),
              let created = DBDate.timestamp(r.createdAt) else { return nil }
        return FoodSession(
            id: r.id,
            starter: starter,
            places: r.places,
            status: status,
            matchedIndex: r.matchedIndex,
            createdAt: created,
            matchedAt: DBDate.timestamp(r.matchedAt)
        )
    }
}
