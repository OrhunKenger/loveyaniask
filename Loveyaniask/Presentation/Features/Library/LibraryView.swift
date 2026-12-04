//
//  LibraryView.swift
//  Loveyaniask
//
//  Kütüphane (onaylı taslak: taslaklar/kutuphane.html):
//  büyük başlık + cam + butonu, Hepsi/Film/Dizi/Kitap seçici (kayan cam topuz),
//  "Bu akşam ne izlesek?" çarkı, raflar (Devam Ediyoruz / Sırada / Bitti).
//  Kitaplar sırtı ve sayfa kenarı görünen 3D kitap, film/dizi DVD kutusu.
//  Kapağa dokununca kapak büyüyerek ortaya gelir, iki puan yan yana.
//

import SwiftUI

struct LibraryView: View {
    @State private var viewModel: LibraryViewModel
    let isActive: Bool

    @Namespace private var coverNS
    @Namespace private var segmentNS
    @State private var detailId: UUID?

    init(viewModel: LibraryViewModel, isActive: Bool) {
        _viewModel = State(initialValue: viewModel)
        self.isActive = isActive
    }

    private var detailItem: LibraryItem? {
        guard let detailId else { return nil }
        return viewModel.items.first { $0.id == detailId }
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        ZStack {
            GlowBackground()
            FloatingHearts(isActive: isActive && detailId == nil, period: 1.6)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                        .enter(0)
                    segment
                        .enter(0.06)

                    if viewModel.tonightPool.count >= 3 {
                        TonightPicker(pool: viewModel.tonightPool)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 26)
                            .enter(0.12)
                    }

                    if viewModel.isEmptyForFilter {
                        emptyState
                    } else {
                        ForEach(Array(shelves.enumerated()), id: \.element.status) { index, shelf in
                            shelfView(shelf)
                                .enter(0.18 + Double(index) * 0.08)
                        }
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)

            if let item = detailItem {
                LibraryDetailOverlay(
                    viewModel: viewModel,
                    item: item,
                    namespace: coverNS,
                    onClose: closeDetail
                )
                .zIndex(10)
            }
        }
        .sheet(isPresented: $viewModel.showingAdd) {
            LibraryAddSheet(viewModel: viewModel)
        }
        .onChange(of: viewModel.items) { _, items in
            // Detaydaki öğe silindiyse kapat.
            if let detailId, !items.contains(where: { $0.id == detailId }) {
                self.detailId = nil
            }
        }
    }

    // MARK: - Başlık + seçici

    private var header: some View {
        HStack {
            Text("Kütüphane")
                .font(.system(size: 34, weight: .heavy))
                .tracking(-0.8)
                .foregroundStyle(AppColors.textPrimary)
            Spacer()
            Button {
                viewModel.startAdd()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: Circle())
            }
            .buttonStyle(PressableButtonStyle(scale: 0.88))
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private struct FilterOption: Identifiable {
        let kind: LibraryKind?
        let title: String
        var id: String { title }
    }

    private let filterOptions: [FilterOption] = [
        FilterOption(kind: nil, title: "Hepsi"),
        FilterOption(kind: .film, title: "Film"),
        FilterOption(kind: .dizi, title: "Dizi"),
        FilterOption(kind: .kitap, title: "Kitap")
    ]

    private var segment: some View {
        HStack(spacing: 0) {
            ForEach(filterOptions) { option in
                let selected = viewModel.filter == option.kind
                Text(option.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(selected ? AppColors.textPrimary : AppColors.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if selected {
                            Capsule()
                                .fill(AppColors.textPrimary.opacity(0.15))
                                .overlay(
                                    Capsule()
                                        .stroke(
                                            LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom),
                                            lineWidth: 1
                                        )
                                )
                                .matchedGeometryEffect(id: "knob", in: segmentNS)
                        }
                    }
                    .contentShape(Capsule())
                    .onTapGesture {
                        withAnimation(.spring(response: 0.5, dampingFraction: 0.68)) {
                            viewModel.filter = option.kind
                        }
                    }
            }
        }
        .padding(4)
        .glassEffect(.regular, in: Capsule())
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 18)
    }

    // MARK: - Raflar

    private struct Shelf {
        let status: LibraryStatus
        let title: String
        let items: [LibraryItem]
    }

    private var shelves: [Shelf] {
        let defs: [(LibraryStatus, String)] = [
            (.inProgress, "Devam Ediyoruz"),
            (.want, viewModel.filter == .kitap ? "Okuyacağız" : "Sırada"),
            (.done, "Bitti")
        ]
        return defs.compactMap { status, title in
            let items = viewModel.shelfItems(status: status)
            return items.isEmpty ? nil : Shelf(status: status, title: title, items: items)
        }
    }

    private func shelfView(_ shelf: Shelf) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(shelf.title)
                    .font(.system(size: 21, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(AppColors.textPrimary)
                Spacer()
                Text("\(shelf.items.count)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColors.textTertiary)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .bottom, spacing: 16) {
                    ForEach(shelf.items) { item in
                        ShelfCover(
                            item: item,
                            isLifted: detailId == item.id,
                            namespace: coverNS
                        )
                        .onTapGesture { openDetail(item) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
            }
            .scrollClipDisabled()

            ShelfPlank()
                .padding(.horizontal, 12)
                .padding(.bottom, 30)
        }
    }

    private var emptyState: some View {
        VStack(spacing: AppSpacing.md) {
            Text("📚")
                .font(.system(size: 56))
            Text("Bu rafta henüz bir şey yok")
                .font(.headline)
                .foregroundStyle(AppColors.textPrimary)
            Text("Sağ üstteki + ile arayıp ekleyin")
                .font(.caption)
                .foregroundStyle(AppColors.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 50)
    }

    // MARK: - Detay

    private func openDetail(_ item: LibraryItem) {
        withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) {
            detailId = item.id
        }
    }

    private func closeDetail() {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
            detailId = nil
        }
    }
}

// MARK: - Raf tahtası

private struct ShelfPlank: View {
    var body: some View {
        ZStack(alignment: .top) {
            // Tahtanın altına düşen sıcak ışık.
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [AppColors.peach.opacity(0.25), .clear],
                        center: .top, startRadius: 0, endRadius: 150
                    )
                )
                .frame(height: 30)
                .padding(.horizontal, 30)
                .offset(y: 16)

            UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [AppColors.apricot.opacity(0.32), AppColors.coral.opacity(0.08)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .frame(height: 16)
                .overlay(alignment: .top) {
                    Rectangle().fill(AppColors.apricot.opacity(0.55)).frame(height: 1)
                }
                .shadow(color: AppColors.coral.opacity(0.12), radius: 15, y: 14)
        }
        .frame(height: 46, alignment: .top)
    }
}

// MARK: - Raftaki kapak (3D kitap / DVD kutusu)

struct ShelfCover: View {
    let item: LibraryItem
    /// Detayda açıkken raftaki kapak boş yer tutar (kapak ortaya "uçmuştur").
    let isLifted: Bool
    let namespace: Namespace.ID

    private let width: CGFloat = 132
    private let height: CGFloat = 198
    private let rim: CGFloat = 11

    var body: some View {
        Group {
            if item.kind == .kitap {
                book
            } else {
                dvd
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var front: some View {
        if isLifted {
            Color.clear
        } else {
            CoverArt(item: item)
                .matchedGeometryEffect(id: item.id, in: namespace)
        }
    }

    // Film / dizi: posterin solunda ince DVD kutusu sırtı + plastik parıltı.
    private var dvd: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: "140B18"), Color(hex: "24142B")], startPoint: .leading, endPoint: .trailing))

            front
                .frame(width: width - rim, height: height)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 2, bottomTrailingRadius: 5, topTrailingRadius: 5, style: .continuous))
                .offset(x: rim)

            // Kutu sırtı
            ZStack {
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0.05), location: 0),
                        .init(color: .white.opacity(0.22), location: 0.45),
                        .init(color: .black.opacity(0.4), location: 1)
                    ],
                    startPoint: .leading, endPoint: .trailing
                )
                VStack {
                    RoundedRectangle(cornerRadius: 2).fill(AppColors.textPrimary.opacity(0.08)).frame(height: 22)
                    Spacer()
                    RoundedRectangle(cornerRadius: 2).fill(AppColors.textPrimary.opacity(0.08)).frame(height: 22)
                }
                .padding(.horizontal, 3)
                .padding(.vertical, 14)
            }
            .frame(width: rim, height: height)

            // Plastik parıltı
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.22), location: 0),
                            .init(color: .white.opacity(0.05), location: 0.22),
                            .init(color: .clear, location: 0.4),
                            .init(color: .clear, location: 0.7),
                            .init(color: .white.opacity(0.07), location: 0.85),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(.white.opacity(0.12), lineWidth: 1))
                .allowsHitTesting(false)
                .opacity(isLifted ? 0 : 1)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(alignment: .topLeading) {
            ratingBadges.padding(.leading, rim + 8).padding(.top, 8)
        }
        .shadow(color: .black.opacity(0.55), radius: 13, y: 18)
    }

    // Kitap: sırtı ve sayfa kenarı görünen, hafif dönük 3D kitap.
    private var book: some View {
        ZStack(alignment: .leading) {
            // Sayfa kenarı (sağda)
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: "FBF1E6")))
                var x: CGFloat = 1
                while x < size.width {
                    ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(Color(hex: "D8C5B2")))
                    x += 2
                }
            }
            .frame(width: 13, height: height - 10)
            .clipShape(UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3))
            .offset(x: width - 2)

            // Sırt (solda)
            UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 3)
                .fill(LinearGradient(colors: [AppColors.ink, AppColors.rose], startPoint: .leading, endPoint: .trailing))
                .frame(width: 12, height: height)
                .offset(x: -12)

            // Ön kapak
            front
                .frame(width: width, height: height)
                .overlay(alignment: .leading) {
                    // Cilt kıvrımı gölgesi
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.45), location: 0),
                            .init(color: .white.opacity(0.18), location: 0.3),
                            .init(color: .black.opacity(0.25), location: 0.55),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .leading, endPoint: .trailing
                    )
                    .frame(width: 14)
                    .opacity(isLifted ? 0 : 1)
                }
                .overlay(
                    LinearGradient(colors: [.white.opacity(isLifted ? 0 : 0.18), .clear], startPoint: .topLeading, endPoint: .center)
                        .allowsHitTesting(false)
                )
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 2, bottomTrailingRadius: 7, topTrailingRadius: 7, style: .continuous))
                .overlay(alignment: .topLeading) {
                    ratingBadges.padding(8)
                }
                .shadow(color: .black.opacity(0.55), radius: 13, x: 14, y: 18)
        }
        .frame(width: width, height: height, alignment: .leading)
        .rotation3DEffect(.degrees(-16), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.8)
        .padding(.leading, 12)
        .padding(.trailing, 10)
    }

    /// "Bitti" rafında iki kişinin puanı: O 4 · Ş 3
    @ViewBuilder
    private var ratingBadges: some View {
        if item.status == .done, !isLifted {
            HStack(spacing: 4) {
                ForEach(UserProfile.allCases) { profile in
                    let value = item.ratings[profile.rawValue] ?? 0
                    Text("\(String(profile.firstName.prefix(1))) \(value > 0 ? "\(value)" : "–")")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(AppColors.textPrimary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(AppColors.plum.opacity(0.75)))
                        .overlay(Capsule().stroke(AppColors.glassStroke, lineWidth: 1))
                }
            }
        }
    }
}

/// Kapak görseli: poster varsa o, yoksa gün batımı gradyanı üstünde başlık.
struct CoverArt: View {
    let item: LibraryItem

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            fallback
            if let url = item.posterURL, !url.isEmpty, let parsed = URL(string: url) {
                AsyncImage(url: parsed) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Color.clear
                    }
                }
            }
        }
        .clipped()
    }

    private var fallback: some View {
        let gradients: [[Color]] = [
            [AppColors.coral, AppColors.violet],
            [AppColors.apricot, AppColors.rose],
            [AppColors.peach, AppColors.plum]
        ]
        let index = Int(item.id.uuid.0) % gradients.count
        let title = item.title.components(separatedBy: " — ").first ?? item.title
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: gradients[index], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(title)
                .font(.system(size: 15, weight: .heavy))
                .foregroundStyle(AppColors.textPrimary)
                .lineLimit(4)
                .padding(12)
        }
    }
}

// MARK: - Poster görseli (ekleme ekranındaki arama sonuçları kullanır)

struct PosterImage: View {
    let url: String?
    let kind: LibraryKind
    var width: CGFloat = 144

    var body: some View {
        let height = width * 1.5
        let radius = max(8, width * 0.1)
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [AppColors.rose, AppColors.violet],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .overlay(
                    EmojiIcon(emoji: kind.emoji, size: width * 0.34)
                )

            if let url, let parsed = URL(string: url) {
                AsyncImage(url: parsed) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else if phase.error != nil {
                        Color.clear
                    } else {
                        ProgressView().tint(.white)
                    }
                }
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 10, x: 0, y: 7)
    }
}
