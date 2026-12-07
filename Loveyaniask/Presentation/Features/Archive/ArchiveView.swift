//
//  ArchiveView.swift
//  Loveyaniask
//
//  Arşiv sekmesi (onaylı taslak: sinematik koyu sürüm).
//  Açılış: son fotoğraf tam ekran, yavaşça yaklaşır; ay + birlikte geçen gün.
//  Aşağıda aylar: fotoğraflar mozaik, kavanoz notları aralarında kart.
//  Fotoğrafa / nota dokununca yerinden büyüyerek tam ekran açılır.
//  "Anı modu": fotoğraflar kendiliğinden akar.
//

import SwiftUI

struct ArchiveView: View {
    @State private var viewModel: ArchiveViewModel
    @Namespace private var zoom

    @State private var openPhoto: ArchivePhoto?
    @State private var openNote: ArchiveNote?
    @State private var showingMemories = false

    init(viewModel: ArchiveViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ScrollView {
                VStack(spacing: 0) {
                    ArchiveHero(
                        viewModel: viewModel,
                        height: max(geo.size.height * 0.76, 520),
                        onMemories: { showingMemories = true },
                        onLatest: { openPhoto = viewModel.latestPhoto }
                    )

                    if viewModel.loaded && viewModel.months.isEmpty {
                        Text("Henüz arşivde bir şey yok")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppColors.textSecondary)
                            .padding(.top, 30)
                    }

                    LazyVStack(spacing: 0) {
                        ForEach(viewModel.months) { month in
                            ArchiveMonthSection(
                                viewModel: viewModel,
                                month: month,
                                width: width,
                                zoom: zoom,
                                onPhoto: { openPhoto = $0 },
                                onNote: { openNote = $0 }
                            )
                        }
                    }
                    Color.clear.frame(height: 120)
                }
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
        }
        .background(AppColors.plum.ignoresSafeArea())
        .fullScreenCover(item: $openPhoto) { photo in
            ArchivePhotoViewer(viewModel: viewModel, startPhoto: photo)
                .navigationTransition(.zoom(sourceID: photo.id, in: zoom))
        }
        .fullScreenCover(item: $openNote) { note in
            ArchiveNoteViewer(viewModel: viewModel, note: note)
                .navigationTransition(.zoom(sourceID: note.id, in: zoom))
        }
        .fullScreenCover(isPresented: $showingMemories) {
            ArchiveMemoryMode(viewModel: viewModel)
        }
    }
}

// MARK: - Açılış

private struct ArchiveHero: View {
    let viewModel: ArchiveViewModel
    let height: CGFloat
    let onMemories: () -> Void
    let onLatest: () -> Void

    @State private var drift = false
    @State private var appeared = false

    var body: some View {
        let latest = viewModel.latestPhoto
        let date = latest?.takenAt ?? Date()
        ZStack(alignment: .bottomLeading) {
            Group {
                if let latest {
                    ArchiveImageView(viewModel: viewModel, driveFileId: latest.driveFileId, placeholderId: latest.thumbDriveFileId)
                } else {
                    LinearGradient(
                        colors: [AppColors.apricot, AppColors.peach, AppColors.rose, AppColors.plum],
                        startPoint: .topLeading, endPoint: .bottom
                    )
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .scaleEffect(drift ? 1.18 : 1.04)
            .offset(x: drift ? -10 : 0, y: drift ? -8 : 0)
            .clipped()

            LinearGradient(
                stops: [
                    .init(color: AppColors.plum.opacity(0.55), location: 0),
                    .init(color: .clear, location: 0.22),
                    .init(color: .clear, location: 0.5),
                    .init(color: AppColors.plum.opacity(0.92), location: 0.86),
                    .init(color: AppColors.plum, location: 1)
                ],
                startPoint: .top, endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 10) {
                Text("BİRLİKTE · \(viewModel.daysTogether). GÜN")
                    .font(.system(size: 13, weight: .semibold))
                    .tracking(2)
                    .foregroundStyle(AppColors.apricot)

                VStack(alignment: .leading, spacing: -6) {
                    Text(viewModel.monthName(date))
                        .font(.system(size: 66, weight: .regular, design: .serif))
                        .foregroundStyle(AppColors.textPrimary)
                    Text(viewModel.year(date))
                        .font(.system(size: 66, weight: .regular, design: .serif))
                        .italic()
                        .foregroundStyle(AppColors.peach)
                }
                .minimumScaleFactor(0.6)
                .lineLimit(1)

                HStack(spacing: 10) {
                    Button(action: onMemories) {
                        HStack(spacing: 10) {
                            Image(systemName: "play.fill")
                            Text("Anı modu")
                        }
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(AppColors.ink)
                        .padding(.horizontal, 22)
                        .frame(height: 48)
                        .background(Capsule().fill(AppColors.textPrimary))
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.95))
                    .disabled(viewModel.photos.isEmpty)
                    .opacity(viewModel.photos.isEmpty ? 0.5 : 1)

                    if latest != nil {
                        Button(action: onLatest) {
                            Text("Son anı")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AppColors.textPrimary)
                                .padding(.horizontal, 20)
                                .frame(height: 48)
                                .glassEffect(.regular.interactive(), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 12)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 14)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 34)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 14)
            .blur(radius: appeared ? 0 : 6)
        }
        .overlay(alignment: .top) {
            HStack {
                Text("ARŞİV")
                    .font(.system(size: 12, weight: .heavy))
                    .tracking(3)
                Spacer()
                if !viewModel.photos.isEmpty {
                    Text("\(viewModel.photos.count) an")
                        .font(.system(size: 12, weight: .semibold))
                }
            }
            .foregroundStyle(AppColors.textPrimary.opacity(0.85))
            .padding(.horizontal, 24)
            .padding(.top, 62)
        }
        .frame(height: height)
        .clipped()
        .onAppear {
            withAnimation(.easeInOut(duration: 16).repeatForever(autoreverses: true)) { drift = true }
            withAnimation(.easeOut(duration: 1.4)) { appeared = true }
        }
    }
}

// MARK: - Ay bölümü

private enum ArchiveRow: Identifiable {
    case feature(ArchivePhoto, ArchivePhoto, ArchivePhoto)
    case photos([ArchivePhoto])
    case note(ArchiveNote, ArchivePhoto?)

    var id: String {
        switch self {
        case .feature(let a, _, _): return "f-\(a.id)"
        case .photos(let list): return "p-\(list.first?.id.uuidString ?? "")"
        case .note(let n, _): return "n-\(n.id)"
        }
    }

    /// Ayın öğelerini satırlara dizer: ilk üç fotoğraf büyük + iki küçük,
    /// sonra üçlü sıralar; not, yanında bir fotoğrafla iki sütun kaplar.
    static func make(_ items: [ArchiveItem]) -> [ArchiveRow] {
        var rows: [ArchiveRow] = []
        var buffer: [ArchivePhoto] = []
        var featured = false

        func flush(all: Bool) {
            while buffer.count >= 3 {
                if !featured {
                    rows.append(.feature(buffer[0], buffer[1], buffer[2]))
                    featured = true
                } else {
                    rows.append(.photos(Array(buffer[0..<3])))
                }
                buffer.removeFirst(3)
            }
            if all, !buffer.isEmpty {
                rows.append(.photos(buffer))
                buffer.removeAll()
            }
        }

        for item in items {
            switch item {
            case .photo(let p):
                buffer.append(p)
                flush(all: false)
            case .note(let n):
                let partner = buffer.isEmpty ? nil : buffer.removeFirst()
                rows.append(.note(n, partner))
            }
        }
        flush(all: true)
        return rows
    }
}

private struct ArchiveMonthSection: View {
    let viewModel: ArchiveViewModel
    let month: ArchiveMonth
    let width: CGFloat
    let zoom: Namespace.ID
    let onPhoto: (ArchivePhoto) -> Void
    let onNote: (ArchiveNote) -> Void

    private let gap: CGFloat = 6
    private let side: CGFloat = 18

    var body: some View {
        let cell = (width - side * 2 - gap * 2) / 3
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                (Text(viewModel.monthName(month.monthStart) + " ")
                    .font(.system(size: 40, weight: .regular, design: .serif))
                 + Text(viewModel.year(month.monthStart))
                    .font(.system(size: 26, weight: .regular, design: .serif))
                    .italic()
                    .foregroundStyle(AppColors.textPrimary.opacity(0.45)))
                    .foregroundStyle(AppColors.textPrimary)
                Spacer()
                Text(viewModel.countText(month))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColors.textSecondary)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 12)

            FilmStrip()
                .padding(.horizontal, 6)
                .padding(.bottom, 12)

            VStack(spacing: gap) {
                ForEach(ArchiveRow.make(month.items)) { row in
                    rowView(row, cell: cell)
                        .scrollTransition(.animated(.smooth(duration: 0.6))) { content, phase in
                            content
                                .opacity(phase.isIdentity ? 1 : 0)
                                .scaleEffect(phase.isIdentity ? 1 : 0.94)
                                .blur(radius: phase.isIdentity ? 0 : 10)
                                .offset(y: phase.isIdentity ? 0 : 40 * phase.value)
                        }
                }
            }
        }
        .padding(.horizontal, side)
        .padding(.top, 30)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func rowView(_ row: ArchiveRow, cell: CGFloat) -> some View {
        switch row {
        case .feature(let big, let a, let b):
            HStack(spacing: gap) {
                photoTile(big, w: cell * 2 + gap, h: cell * 2 + gap)
                VStack(spacing: gap) {
                    photoTile(a, w: cell, h: cell)
                    photoTile(b, w: cell, h: cell)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .photos(let list):
            HStack(spacing: gap) {
                ForEach(list) { photoTile($0, w: cell, h: cell) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .note(let note, let photo):
            HStack(spacing: gap) {
                noteTile(note, w: photo == nil ? cell * 3 + gap * 2 : cell * 2 + gap, h: cell)
                if let photo { photoTile(photo, w: cell, h: cell) }
            }
        }
    }

    private func photoTile(_ photo: ArchivePhoto, w: CGFloat, h: CGFloat) -> some View {
        Button { onPhoto(photo) } label: {
            ArchiveImageView(viewModel: viewModel, driveFileId: photo.thumbDriveFileId, placeholderId: nil)
                .frame(width: w, height: h)
                .clipped()
                .overlay(alignment: .bottomLeading) {
                    Text(viewModel.dayText(photo.takenAt))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                        .shadow(color: .black.opacity(0.45), radius: 6)
                        .padding(.leading, 10)
                        .padding(.bottom, 8)
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.96))
        .matchedTransitionSource(id: photo.id, in: zoom)
        .accessibilityLabel("Fotoğraf, \(viewModel.dayText(photo.takenAt))")
    }

    private func noteTile(_ note: ArchiveNote, w: CGFloat, h: CGFloat) -> some View {
        Button { onNote(note) } label: {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(LinearGradient(
                        colors: [AppColors.textPrimary.opacity(0.10), AppColors.textPrimary.opacity(0.04)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(AppColors.glassStroke, lineWidth: 1)
                    )
                Text("”")
                    .font(.system(size: 54, design: .serif))
                    .foregroundStyle(AppColors.apricot.opacity(0.22))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 12)
                    .padding(.top, 4)
                VStack(alignment: .leading, spacing: 0) {
                    Text(note.text)
                        .font(.system(size: 17, design: .serif))
                        .italic()
                        .foregroundStyle(AppColors.textPrimary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                    Spacer(minLength: 6)
                    HStack(spacing: 8) {
                        ArchiveAuthorChip(user: note.author, size: 24)
                        Text(viewModel.dayText(note.createdAt))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(AppColors.textSecondary)
                    }
                }
                .padding(14)
            }
            .frame(width: w, height: h)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
        .matchedTransitionSource(id: note.id, in: zoom)
        .accessibilityLabel("Kavanoz notu, \(note.author.firstName), \(viewModel.dayText(note.createdAt))")
    }
}

private struct FilmStrip: View {
    var body: some View {
        Canvas { context, size in
            var x: CGFloat = 0
            while x < size.width {
                context.fill(
                    Path(roundedRect: CGRect(x: x, y: 0, width: 10, height: size.height), cornerRadius: 2),
                    with: .color(AppColors.textPrimary.opacity(0.16))
                )
                x += 20
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}

// MARK: - Ortak parçalar

struct ArchiveAuthorChip: View {
    let user: UserProfile
    var size: CGFloat = 24

    var body: some View {
        Text(user.initials)
            .font(.system(size: size * 0.38, weight: .heavy))
            .foregroundStyle(AppColors.ink)
            .frame(width: size, height: size)
            .background(Circle().fill(user == .sevval ? AppColors.lilac : AppColors.peach))
    }
}

/// Drive'daki fotoğrafı yükler; gelene kadar koyu bir yer tutucu,
/// gelince yumuşakça belirir. placeholderId verilirse önce o (küçük
/// sürüm) gösterilir.
struct ArchiveImageView: View {
    let viewModel: ArchiveViewModel
    let driveFileId: String
    let placeholderId: String?
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?
    @State private var placeholder: UIImage?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [AppColors.surface, AppColors.backgroundElevated],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            if let shown = image ?? placeholder {
                Image(uiImage: shown)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.5), value: image != nil)
        .animation(.easeOut(duration: 0.5), value: placeholder != nil)
        .task(id: driveFileId) {
            if let placeholderId, placeholder == nil {
                placeholder = await viewModel.image(placeholderId)
            }
            image = await viewModel.image(driveFileId)
        }
    }
}
