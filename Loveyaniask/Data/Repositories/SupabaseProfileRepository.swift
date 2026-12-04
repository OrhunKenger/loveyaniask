//
//  SupabaseProfileRepository.swift
//  Loveyaniask
//
//  ProfileRepository'nin Supabase implementasyonu (tablo: members).
//  Profil fotoğrafı Google Drive'da; uygulama "photos" Edge Function'ı
//  üzerinden yükler/indirir. İndirilen fotoğraf Drive kimliğiyle cihazda
//  önbelleğe alınır, aynı fotoğraf bir daha indirilmez.
//

import Foundation
import Supabase

nonisolated struct MemberRow: Codable, Sendable {
    let key: String
    let bio: String
    let photoDriveId: String?

    enum CodingKeys: String, CodingKey {
        case key, bio
        case photoDriveId = "photo_drive_id"
    }
}

nonisolated struct DriveUploadResult: Decodable, Sendable {
    let id: String
}

nonisolated struct MemberBioPatch: Encodable, Sendable {
    let bio: String
}

nonisolated struct MemberProfilePatch: Encodable, Sendable {
    let bio: String
    let photoDriveId: String

    enum CodingKeys: String, CodingKey {
        case bio
        case photoDriveId = "photo_drive_id"
    }
}

final class SupabaseProfileRepository: ProfileRepository {
    private let client: SupabaseClient
    private let photos: DrivePhotoClient
    private var watcher: SupabaseTableWatcher?
    private var onChange: (([String: PartnerProfile]) -> Void)?
    private var currentPhotoIds: [String: String] = [:]

    init(client: SupabaseClient = SupabaseService.client) {
        self.client = client
        self.photos = DrivePhotoClient(client: client)
    }

    func observeProfiles(_ onChange: @escaping ([String: PartnerProfile]) -> Void) {
        self.onChange = onChange
        watcher?.stop()
        watcher = SupabaseTableWatcher(name: "members", tables: ["members"], client: client) { [weak self] in
            await self?.reload()
        }
    }

    private func reload() async {
        do {
            let rows: [MemberRow] = try await client.from("members")
                .select("key, bio, photo_drive_id")
                .execute().value
            var result: [String: PartnerProfile] = [:]
            var ids: [String: String] = [:]
            for row in rows {
                var base64: String?
                if let id = row.photoDriveId {
                    ids[row.key] = id
                    base64 = await photos.data(for: id)?.base64EncodedString()
                }
                result[row.key] = PartnerProfile(userKey: row.key, bio: row.bio, photoBase64: base64)
            }
            currentPhotoIds = ids
            onChange?(result)
        } catch {
            print("SupabaseProfileRepository: okunamadı — \(error)")
        }
    }

    func save(userKey: String, bio: String, photoBase64: String?) {
        let client = self.client
        let photos = self.photos
        let oldPhotoId = currentPhotoIds[userKey]
        runSupabaseWrite("profil kaydet", onFailure: { [weak self] in self?.watcher?.trigger() }) {
            guard let photoBase64 else {
                try await client.from("members")
                    .update(MemberBioPatch(bio: bio), returning: .minimal)
                    .eq("key", value: userKey)
                    .execute()
                return
            }
            let newId = try await photos.upload(base64: photoBase64, folder: "profiles")
            try await client.from("members")
                .update(MemberProfilePatch(bio: bio, photoDriveId: newId), returning: .minimal)
                .eq("key", value: userKey)
                .execute()
            // Eski fotoğraf artık kullanılmıyor; silinemezse sorun değil.
            if let oldPhotoId, oldPhotoId != newId {
                await photos.delete(id: oldPhotoId)
            }
        }
    }

    func stop() {
        watcher?.stop()
        watcher = nil
    }
}

/// "photos" Edge Function istemcisi (Drive köprüsü). Oturum anahtarıyla çağrılır;
/// sunucu sadece orhun / sevval profiline bağlı oturumları kabul eder.
final class DrivePhotoClient {
    private let client: SupabaseClient
    private let cacheDir: URL

    init(client: SupabaseClient) {
        self.client = client
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cacheDir = caches.appendingPathComponent("drive-photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    /// Fotoğrafın baytları: önce cihaz önbelleği, yoksa Drive'dan indirir.
    func data(for id: String) async -> Data? {
        let file = cacheDir.appendingPathComponent(id)
        if let cached = try? Data(contentsOf: file) { return cached }
        do {
            let data = try await call(["action": "get", "id": id])
            try? data.write(to: file, options: .atomic)
            return data
        } catch {
            print("DrivePhotoClient: indirilemedi (\(id)) — \(error)")
            return nil
        }
    }

    /// JPEG fotoğrafı Drive'a yükler, Drive kimliğini döner.
    func upload(base64: String, folder: String) async throws -> String {
        let data = try await call([
            "action": "upload",
            "folder": folder,
            "mimeType": "image/jpeg",
            "data": base64
        ])
        let id = try JSONDecoder().decode(DriveUploadResult.self, from: data).id
        // Yüklenen fotoğrafı önbelleğe de koy, geri indirmeye gerek kalmasın.
        if let bytes = Data(base64Encoded: base64) {
            try? bytes.write(to: cacheDir.appendingPathComponent(id), options: .atomic)
        }
        return id
    }

    func delete(id: String) async {
        _ = try? await call(["action": "delete", "id": id])
        try? FileManager.default.removeItem(at: cacheDir.appendingPathComponent(id))
    }

    private func call(_ body: [String: String]) async throws -> Data {
        try await SupabaseFunctions.call("photos", body: body, client: client)
    }
}
