//
//  ArchiveViewModel.swift
//  Loveyaniask
//
//  Arşiv: fotoğraflar + açılmış kavanoz notları, aylara göre gruplanmış.
//

import Foundation
import Observation
import UIKit

@Observable
final class ArchiveViewModel {
    private(set) var photos: [ArchivePhoto] = []
    private(set) var notes: [ArchiveNote] = []
    private(set) var months: [ArchiveMonth] = []
    private(set) var loaded = false

    let relationshipStart: Date
    private let repository: ArchiveRepository
    private let calendar = Calendar.current

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "LLLL"
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMMM"
        return f
    }()

    private static let fullFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMMM yyyy, EEEE"
        return f
    }()

    init(repository: ArchiveRepository, relationshipStart: Date) {
        self.repository = repository
        self.relationshipStart = relationshipStart
        repository.observe { [weak self] photos, notes in
            guard let self else { return }
            self.photos = photos.sorted { $0.takenAt > $1.takenAt }
            self.notes = notes
            self.months = self.group(photos: self.photos, notes: notes)
            self.loaded = true
        }
    }

    private func group(photos: [ArchivePhoto], notes: [ArchiveNote]) -> [ArchiveMonth] {
        let items = photos.map(ArchiveItem.photo) + notes.map(ArchiveItem.note)
        let byMonth = Dictionary(grouping: items) { item -> Date in
            calendar.date(from: calendar.dateComponents([.year, .month], from: item.date)) ?? item.date
        }
        return byMonth
            .map { start, items in
                let c = calendar.dateComponents([.year, .month], from: start)
                return ArchiveMonth(
                    id: String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0),
                    monthStart: start,
                    items: items.sorted { $0.date > $1.date }
                )
            }
            .sorted { $0.monthStart > $1.monthStart }
    }

    // MARK: Metinler

    var daysTogether: Int {
        let start = calendar.startOfDay(for: relationshipStart)
        let today = calendar.startOfDay(for: Date())
        return max(0, (calendar.dateComponents([.day], from: start, to: today).day ?? 0) + 1)
    }

    var latestPhoto: ArchivePhoto? { photos.first }

    func monthName(_ date: Date) -> String {
        Self.monthFormatter.string(from: date).capitalized(with: Locale(identifier: "tr_TR"))
    }

    func year(_ date: Date) -> String {
        String(calendar.component(.year, from: date))
    }

    func dayText(_ date: Date) -> String {
        Self.dayFormatter.string(from: date)
    }

    func fullDateText(_ date: Date) -> String {
        Self.fullFormatter.string(from: date)
    }

    func countText(_ month: ArchiveMonth) -> String {
        var parts: [String] = []
        if month.photoCount > 0 { parts.append("\(month.photoCount) an") }
        if month.noteCount > 0 { parts.append("\(month.noteCount) not") }
        return parts.joined(separator: " · ")
    }

    // MARK: Aksiyonlar

    func hide(_ photo: ArchivePhoto) {
        repository.hide(photoId: photo.id)
    }

    func image(_ driveFileId: String) async -> UIImage? {
        guard let data = try? await repository.imageData(driveFileId: driveFileId) else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> UIImage? in
            UIImage(data: data)?.preparingForDisplay()
        }.value
    }
}
