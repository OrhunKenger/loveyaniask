//
//  PlacesView.swift
//  Loveyaniask
//
//  Harita (onaylı taslak: taslaklar/harita.html):
//  tam ekran pembe Mapbox haritası, üstte cam seçici (Gittiğimiz · Gideceğiz)
//  + liste + ekle. Pinler gün batımı damlası (ortalama puan yazılı),
//  gidilecekler koyu + kayısı yıldız. Altta polaroidli "En sevdiklerimiz".
//  Pine/karta dokununca harita oraya uçar, yer kartı aşağıdan çıkar.
//

import SwiftUI
import MapboxMaps
import CoreLocation

struct PlacesView: View {
    @State private var viewModel: PlacesViewModel
    /// Harita ancak bu sekme açıkken çizilsin (arka planda sürekli render = ısınma/kasma).
    let isActive: Bool

    @State private var showVisited = true
    @State private var showingList = false
    @State private var viewport: Viewport = .camera(
        center: CLLocationCoordinate2D(latitude: 41.08, longitude: 28.93),
        zoom: 9.6,
        pitch: 30
    )
    @Namespace private var segmentNS

    init(viewModel: PlacesViewModel, isActive: Bool) {
        _viewModel = State(initialValue: viewModel)
        self.isActive = isActive
    }

    private var modePlaces: [Place] {
        showVisited ? viewModel.visitedPlaces : viewModel.wishlistPlaces
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        ZStack(alignment: .top) {
            if isActive {
                Map(viewport: $viewport) {
                    ForEvery(Array(modePlaces.enumerated()), id: \.element.id) { index, place in
                        MapViewAnnotation(coordinate: viewModel.coordinate(for: place)) {
                            PlacePin(
                                label: pinLabel(place),
                                isWish: !place.visited,
                                isSelected: viewModel.selectedPlace?.id == place.id,
                                dropDelay: Double(index) * 0.025
                            ) {
                                open(place)
                            }
                        }
                        .allowOverlap(true)
                    }
                }
                .mapStyle(MapStyle(uri: StyleURI(rawValue: "mapbox://styles/orhunkenger/cmpzrdoxo003701r2c0e17cpo")!))
                .ignoresSafeArea()
            } else {
                AppColors.background
                    .ignoresSafeArea()
            }

            // Üstte okunabilirlik için koyu geçiş.
            LinearGradient(colors: [AppColors.plum.opacity(0.85), AppColors.plum.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 130)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)

            topBar
                .padding(.horizontal, 16)
                .padding(.top, 6)
        }
        .overlay(alignment: .bottom) {
            Group {
                if let place = viewModel.selectedPlace.flatMap({ viewModel.place(by: $0.id) }) {
                    PlaceCard(viewModel: viewModel, place: place, onClose: closePlace)
                        .id(place.id)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    favoritesSheet
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
        .sheet(isPresented: $viewModel.showingAdd) {
            AddPlaceSheet(viewModel: viewModel, wishlist: !showVisited)
        }
        .sheet(isPresented: $showingList) {
            PlacesListSheet(viewModel: viewModel) { place in
                showingList = false
                if place.visited != showVisited {
                    showVisited = place.visited
                }
                open(place)
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Üst çubuk

    private var topBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                segmentOption(title: "Gittiğimiz", count: viewModel.visitedPlaces.count, value: true)
                segmentOption(title: "Gideceğiz", count: viewModel.wishlistPlaces.count, value: false)
            }
            .padding(4)
            .glassEffect(.regular, in: Capsule())

            roundButton("list.bullet") { showingList = true }
            roundButton("plus") { viewModel.showingAdd = true }
        }
    }

    private func segmentOption(title: String, count: Int, value: Bool) -> some View {
        let selected = showVisited == value
        return HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
            Text("\(count)")
                .font(.system(size: 12, weight: .semibold))
                .opacity(0.7)
        }
        .foregroundStyle(selected ? AppColors.textPrimary : AppColors.textSecondary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background {
            if selected {
                Capsule()
                    .fill(AppColors.textPrimary.opacity(0.16))
                    .matchedGeometryEffect(id: "knob", in: segmentNS)
            }
        }
        .contentShape(Capsule())
        .onTapGesture {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.68)) {
                showVisited = value
                viewModel.selectedPlace = nil
            }
        }
    }

    private func roundButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(AppColors.textPrimary)
                .frame(width: 44, height: 44)
                .glassEffect(.regular.interactive(), in: Circle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.86))
    }

    // MARK: - Alt kart: en sevdiklerimiz / sıradaki yerler

    private var favoritesSheet: some View {
        let list = modePlaces
            .sorted { $0.averageRating > $1.averageRating }
            .prefix(12)
        let rotations: [Double] = [-3, 2, -1.5, 3]

        return VStack(alignment: .leading, spacing: 0) {
            Capsule()
                .fill(AppColors.textPrimary.opacity(0.35))
                .frame(width: 38, height: 5)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 10)

            HStack(alignment: .firstTextBaseline) {
                Text(showVisited ? "En sevdiklerimiz" : "Sıradaki yerler")
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundStyle(AppColors.textPrimary)
                Spacer()
                Text("\(modePlaces.count)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColors.textSecondary)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 10)

            if list.isEmpty {
                Text(showVisited ? "Henüz yer eklenmedi" : "Gitmek istediğiniz yerleri + ile ekleyin")
                    .font(.subheadline)
                    .foregroundStyle(AppColors.textSecondary)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 8)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { index, place in
                            MiniPolaroid(
                                photo: viewModel.photo(for: place),
                                emoji: PlaceEmoji.for(place.name),
                                gradient: PolaroidCard.gradient(index),
                                name: place.name,
                                score: scoreText(place),
                                rotation: rotations[index % rotations.count]
                            )
                            .onTapGesture { open(place) }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
                }
                .scrollClipDisabled()
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 14)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
    }

    // MARK: - Yardımcılar

    private func pinLabel(_ place: Place) -> String {
        guard place.visited else { return "★" }
        let avg = place.averageRating
        return avg > 0 ? "\(Int(avg.rounded()))" : "♥"
    }

    private func scoreText(_ place: Place) -> String {
        guard place.visited else { return "★" }
        let avg = place.averageRating
        return avg > 0 ? "♥ " + String(format: "%.1f", avg) : "♥"
    }

    private func open(_ place: Place) {
        withAnimation(.spring(response: 0.55, dampingFraction: 0.8)) {
            viewModel.selectedPlace = place
        }
        // Yer, alttaki kartın üstünde kalsın diye merkez biraz güneye kayar.
        let center = CLLocationCoordinate2D(latitude: place.latitude - 0.0055, longitude: place.longitude)
        withViewportAnimation(.fly) {
            viewport = .camera(center: center, zoom: 14.5, pitch: 50)
        }
    }

    private func closePlace() {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
            viewModel.selectedPlace = nil
        }
    }
}

// MARK: - Pin

/// Gün batımı damlası. Ucu tam koordinata otursun diye görünüm iki kat yüksek,
/// damla üst yarıda: ortası = damlanın ucu.
private struct PlacePin: View {
    let label: String
    let isWish: Bool
    let isSelected: Bool
    let dropDelay: Double
    var onTap: () -> Void

    @State private var dropped = false

    var body: some View {
        ZStack {
            UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 0, bottomTrailingRadius: 20, topTrailingRadius: 20)
                .fill(isWish ? AnyShapeStyle(AppColors.plum.opacity(0.85)) : AnyShapeStyle(AppColors.sunsetGradient))
                .overlay(
                    UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 0, bottomTrailingRadius: 20, topTrailingRadius: 20)
                        .stroke(isWish ? AppColors.apricot : AppColors.textPrimary.opacity(0.9), lineWidth: isWish ? 2 : 3)
                )
                .frame(width: 40, height: 40)
                .rotationEffect(.degrees(-45))
                .shadow(color: isWish ? .black.opacity(0.4) : AppColors.rose.opacity(0.55), radius: 8, y: 6)

            Text(label)
                .font(.system(size: isWish ? 16 : 13, weight: .heavy))
                .foregroundStyle(isWish ? AppColors.apricot : AppColors.ink)
        }
        .frame(width: 44, height: 52)
        .scaleEffect(isSelected ? 1.25 : 1, anchor: .bottom)
        .animation(.spring(response: 0.35, dampingFraction: 0.55), value: isSelected)
        .scaleEffect(dropped ? 1 : 0.4, anchor: .bottom)
        .offset(y: dropped ? 0 : -40)
        .opacity(dropped ? 1 : 0)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .frame(width: 44, height: 104, alignment: .top)
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.6).delay(min(dropDelay, 1.2))) {
                dropped = true
            }
        }
    }
}

// MARK: - Küçük polaroid (alt kart)

private struct MiniPolaroid: View {
    let photo: UIImage?
    let emoji: String
    let gradient: LinearGradient
    let name: String
    let score: String
    let rotation: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                if let photo {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                } else {
                    Rectangle().fill(gradient)
                    Text(emoji).font(.system(size: 30))
                }
            }
            .frame(height: 84)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 2))

            Text(name)
                .font(.handwritten(16))
                .foregroundStyle(AppColors.ink)
                .lineLimit(1)
                .padding(.top, 6)
                .padding(.horizontal, 2)

            Text(score)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(AppColors.inkSoft)
                .padding(.top, 2)
                .padding(.bottom, 7)
                .padding(.horizontal, 2)
        }
        .padding(.horizontal, 7)
        .padding(.top, 7)
        .frame(width: 118)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(AppColors.paper)
                .shadow(color: .black.opacity(0.4), radius: 10, y: 10)
        )
        .rotationEffect(.degrees(rotation))
        .contentShape(Rectangle())
    }
}

// MARK: - Yer kartı (pine dokununca)

private struct PlaceCard: View {
    let viewModel: PlacesViewModel
    let place: Place
    var onClose: () -> Void

    @State private var shown = false
    @State private var confirmDelete = false
    @State private var burst = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                // Polaroid
                VStack(spacing: 0) {
                    ZStack {
                        if let photo = viewModel.photo(for: place) {
                            Image(uiImage: photo).resizable().scaledToFill()
                        } else {
                            Rectangle().fill(PolaroidCard.gradient(Int(place.id.uuid.1)))
                            Text(PlaceEmoji.for(place.name)).font(.system(size: 30))
                        }
                    }
                    .frame(width: 76, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                    Spacer().frame(height: 9)
                }
                .padding(5)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(AppColors.paper)
                        .shadow(color: .black.opacity(0.45), radius: 10, y: 10)
                )
                .rotationEffect(.degrees(-5))

                VStack(alignment: .leading, spacing: 4) {
                    Text(place.name)
                        .font(.system(size: 19, weight: .heavy))
                        .tracking(-0.3)
                        .foregroundStyle(AppColors.textPrimary)
                        .lineLimit(2)
                    Text(place.visited ? viewModel.dateText(for: place) : "Gideceğiz")
                        .font(.system(size: 13))
                        .foregroundStyle(AppColors.textSecondary)
                }
                .padding(.trailing, 30)

                Spacer(minLength: 0)
            }

            if place.visited {
                HStack(spacing: 10) {
                    ForEach(UserProfile.allCases) { profile in
                        HStack(spacing: 10) {
                            ScoreRing(value: viewModel.rating(of: profile, for: place), size: 42, lineWidth: 5, animate: shown)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(profile.firstName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(AppColors.textPrimary)
                                Text(viewModel.rating(of: profile, for: place) > 0 ? "/10" : "puan yok")
                                    .font(.system(size: 12))
                                    .foregroundStyle(AppColors.textTertiary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(AppColors.textPrimary.opacity(0.07)))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AppColors.textPrimary.opacity(0.1), lineWidth: 1))
                    }
                }
                .padding(.top, 14)
                .heartBurst(trigger: burst)

                Text("Senin puanın")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColors.textSecondary)
                    .padding(.top, 12)
                    .padding(.bottom, 6)
                RatingChipsPicker(current: viewModel.myRating(for: place)) { value in
                    viewModel.setMyRating(place, rating: value)
                    burst += 1
                }
            } else {
                Button {
                    viewModel.markVisited(place)
                    burst += 1
                } label: {
                    Text("Gittik ✓")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(AppColors.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Capsule().fill(AppColors.sunsetGradient))
                }
                .buttonStyle(PressableButtonStyle(scale: 0.96))
                .padding(.top, 14)
                .heartBurst(trigger: burst)
            }

            if !place.note.isEmpty {
                Text(place.note)
                    .font(.system(size: 14))
                    .foregroundStyle(AppColors.textPrimary)
                    .padding(.top, 12)
            }
        }
        .padding(16)
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 8) {
                circleButton("trash") { confirmDelete = true }
                circleButton("xmark", action: onClose)
            }
            .padding(12)
        }
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .onAppear {
            withAnimation(.spring(response: 1, dampingFraction: 0.85).delay(0.35)) { shown = true }
        }
        .confirmationDialog("\(place.name) silinsin mi?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Sil", role: .destructive) {
                viewModel.delete(place)
                onClose()
            }
        }
    }

    private func circleButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(AppColors.textPrimary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(AppColors.textPrimary.opacity(0.1)))
        }
        .buttonStyle(PressableButtonStyle())
    }
}

// MARK: - Yer adından emoji (fotoğraf yoksa polaroidde görünür)

enum PlaceEmoji {
    static func `for`(_ name: String) -> String {
        let n = name.lowercased(with: Locale(identifier: "tr_TR"))
        func has(_ words: [String]) -> Bool { words.contains { n.contains($0) } }
        if has(["coffee", "kahve", "espresso", "starbucks", "waffle"]) { return "☕" }
        if has(["burger", "kahvalt", "şarküteri", "sarkuteri"]) { return "🍔" }
        if has(["sahil", "plaj", "beach"]) { return "🌊" }
        if has(["cine", "sinema"]) { return "🎬" }
        if has(["park", "alışveriş", "outlet", "avm", "cevahir"]) { return "🛍️" }
        if has(["cami", "saray", "müze", "muze"]) { return "🏛️" }
        return "💗"
    }
}
