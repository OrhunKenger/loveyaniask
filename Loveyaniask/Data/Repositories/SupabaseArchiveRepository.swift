//
//  SupabaseArchiveRepository.swift
//  Loveyaniask
//
//  ArchiveRepository'nin Supabase implementasyonu.
//  - archive_photos (gizlenmemişler)
//  - jar_notes: sadece AÇILMIŞ kavanoz dönemlerinin notları (açılmamış
//    kapsülün notları sürpriz kalsın diye arşive girmez).
//  Görüntüler photos Edge Function'ından gelir; önce bellek, sonra disk
//  önbelleğine bakılır (Caches/archive/<driveId>).
//

import Foundation
import Supabase
import UIKit

nonisolated struct ArchivePhotoRow: Decodable, Sendable {
    let id: UUID
    let driveFileId: String
    let thumbDriveFileId: String
    let takenAt: String
    let placeName: String?
    let width: Int?
    let height: Int?
    let addedBy: String

    enum CodingKeys: String, CodingKey {
        case id, width, height
        case driveFileId = "drive_file_id"
        case thumbDriveFileId = "thumb_drive_file_id"
        case takenAt = "taken_at"
        case placeName = "place_name"
        case addedBy = "added_by"
    }
}

nonisolated private struct ArchiveCycleRow: Decodable, Sendable {
    let id: UUID
}

nonisolated private struct ArchiveHideRow: Encodable, Sendable {
    let hidden: Bool
}

final class SupabaseArchiveRepository: ArchiveRepository {
    private let client: SupabaseClient
    private var photos: [ArchivePhoto] = []
    private var notes: [ArchiveNote] = []
    private var hiddenLocally: Set<UUID> = []
    private var onChange: (([ArchivePhoto], [ArchiveNote]) -> Void)?
    private var watcher: SupabaseTableWatcher?
    private let memoryCache = NSCache<NSString, NSData>()
    private var inFlight: [String: Task<Data, Error>] = [:]

    init(client: SupabaseClient = SupabaseService.client) {
        self.client = client
        memoryCache.totalCostLimit = 120 * 1024 * 1024
        watcher = SupabaseTableWatcher(name: "archive", tables: ["archive_photos", "jar_cycles", "jar_notes"], client: client) { [weak self] in
            await self?.reload()
        }
    }

    func observe(_ onChange: @escaping ([ArchivePhoto], [ArchiveNote]) -> Void) {
        self.onChange = onChange
        onChange(visiblePhotos, notes)
    }

    private var visiblePhotos: [ArchivePhoto] {
        photos.filter { !hiddenLocally.contains($0.id) }
    }

    private func reload() async {
        do {
            let photoRows: [ArchivePhotoRow] = try await client
                .from("archive_photos")
                .select("id,drive_file_id,thumb_drive_file_id,taken_at,place_name,width,height,added_by")
                .eq("hidden", value: false)
                .order("taken_at", ascending: false)
                .execute()
                .value
            photos = photoRows.compactMap { r in
                guard let date = DBDate.timestamp(r.takenAt), let by = UserProfile(rawValue: r.addedBy) else { return nil }
                return ArchivePhoto(
                    id: r.id, driveFileId: r.driveFileId, thumbDriveFileId: r.thumbDriveFileId,
                    takenAt: date, placeName: r.placeName, width: r.width, height: r.height, addedBy: by
                )
            }

            let cycles: [ArchiveCycleRow] = try await client
                .from("jar_cycles")
                .select("id")
                .not("opened_at", operator: .is, value: "null")
                .execute()
                .value
            if cycles.isEmpty {
                notes = []
            } else {
                let rows: [JarNoteRow] = try await client
                    .from("jar_notes")
                    .select()
                    .in("cycle_id", values: cycles.map { $0.id.uuidString })
                    .execute()
                    .value
                notes = rows.compactMap { r in
                    guard let author = UserProfile(rawValue: r.authorKey) else { return nil }
                    return ArchiveNote(id: r.id, text: r.text, author: author, createdAt: DBDate.timestamp(r.createdAt) ?? Date())
                }
            }
            onChange?(visiblePhotos, notes)
        } catch {
            print("SupabaseArchiveRepository: okunamadı — \(error)")
        }
    }

    func hide(photoId: UUID) {
        hiddenLocally.insert(photoId)
        onChange?(visiblePhotos, notes)
        let client = self.client
        runSupabaseWrite("arşivden çıkar", onFailure: { [weak self] in
            self?.hiddenLocally.remove(photoId)
            self?.watcher?.trigger()
        }) {
            try await client.from("archive_photos")
                .update(ArchiveHideRow(hidden: true), returning: .minimal)
                .eq("id", value: photoId.uuidString)
                .execute()
        }
    }

    // MARK: Görüntüler

    private static var diskFolder: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("archive", isDirectory: true)
    }

    func imageData(driveFileId id: String) async throws -> Data {
        if let cached = memoryCache.object(forKey: id as NSString) { return cached as Data }
        let file = Self.diskFolder.appendingPathComponent(id)
        if let data = try? Data(contentsOf: file) {
            memoryCache.setObject(data as NSData, forKey: id as NSString, cost: data.count)
            return data
        }
        if let task = inFlight[id] { return try await task.value }
        let task = Task<Data, Error> {
            try await SupabaseFunctions.call("photos", body: ["action": "get", "id": id])
        }
        inFlight[id] = task
        defer { inFlight[id] = nil }
        let data = try await task.value
        memoryCache.setObject(data as NSData, forKey: id as NSString, cost: data.count)
        try? FileManager.default.createDirectory(at: Self.diskFolder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return data
    }
}
