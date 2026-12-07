//
//  ArchiveItem.swift
//  Loveyaniask
//
//  Arşiv: ikimizin birlikte olduğu fotoğraflar + açılmış kavanoz notları,
//  aylara göre tek zaman akışında.
//

import Foundation

struct ArchivePhoto: Identifiable, Equatable, Hashable {
    let id: UUID
    let driveFileId: String
    let thumbDriveFileId: String
    let takenAt: Date
    let placeName: String?
    let width: Int?
    let height: Int?
    let addedBy: UserProfile
}

struct ArchiveNote: Identifiable, Equatable, Hashable {
    let id: UUID
    let text: String
    let author: UserProfile
    let createdAt: Date
}

enum ArchiveItem: Identifiable, Equatable, Hashable {
    case photo(ArchivePhoto)
    case note(ArchiveNote)

    var id: UUID {
        switch self {
        case .photo(let p): return p.id
        case .note(let n): return n.id
        }
    }

    var date: Date {
        switch self {
        case .photo(let p): return p.takenAt
        case .note(let n): return n.createdAt
        }
    }
}

/// Bir ayın arşivi (en yeni öğe önce).
struct ArchiveMonth: Identifiable, Equatable {
    /// "2026-12"
    let id: String
    let monthStart: Date
    let items: [ArchiveItem]

    var photoCount: Int { items.filter { if case .photo = $0 { return true } else { return false } }.count }
    var noteCount: Int { items.count - photoCount }
}
