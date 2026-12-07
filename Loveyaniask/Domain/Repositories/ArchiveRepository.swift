//
//  ArchiveRepository.swift
//  Loveyaniask
//

import Foundation

protocol ArchiveRepository: AnyObject {
    /// Görünen fotoğraflar + açılmış kavanoz dönemlerinin notları (gerçek zamanlı).
    func observe(_ onChange: @escaping ([ArchivePhoto], [ArchiveNote]) -> Void)
    /// "Arşivden çıkar": fotoğrafı gizler (yeniden taramada geri gelmez).
    func hide(photoId: UUID)
    /// Drive'daki görüntünün baytları (önbellekli).
    func imageData(driveFileId: String) async throws -> Data
}
