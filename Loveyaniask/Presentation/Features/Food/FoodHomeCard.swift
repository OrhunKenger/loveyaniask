//
//  FoodHomeCard.swift
//  Loveyaniask
//
//  Ana sayfada planların üstündeki "Ne yiyoruz?" kartı:
//  boşta → mesafe + başlat, açık oturum → ilerleme + kaydır,
//  eşleşme → yer + yol tarifi.
//

import SwiftUI

// MARK: - Ortak görünüm yardımcıları

enum FoodStyle {
    static func symbol(_ category: String) -> String {
        switch category {
        case "cafe": return "cup.and.saucer.fill"
        case "bakery": return "birthday.cake.fill"
        case "brewery": return "mug.fill"
        case "winery": return "wineglass.fill"
        case "nightlife": return "music.note"
        default: return "fork.knife"
        }
    }

    static func label(_ category: String) -> String {
        switch category {
        case "cafe": return "Kafe"
        case "bakery": return "Fırın · Tatlı"
        case "brewery": return "Bira evi"
        case "winery": return "Şarap evi"
        case "nightlife": return "Gece"
        default: return "Restoran"
        }
    }

    static func colors(_ category: String) -> [Color] {
        switch category {
        case "cafe": return [AppColors.apricot, AppColors.peach]
        case "bakery": return [AppColors.peach, AppColors.lilac]
        case "brewery": return [AppColors.apricot, AppColors.rose]
        case "winery": return [AppColors.lilac, AppColors.violet]
        case "nightlife": return [AppColors.violet, AppColors.lilac]
        default: return [AppColors.coral, AppColors.rose]
        }
    }

    static func distance(_ meters: Int) -> String {
        if meters < 1000 { return "\(max(meters / 10 * 10, 10)) m" }
        let km = Double(meters) / 1000
        return km.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "tr_TR"))) + " km"
    }

    static func directionsURL(_ place: FoodPlace) -> URL? {
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [
            URLQueryItem(name: "daddr", value: "\(place.lat),\(place.lon)"),
            URLQueryItem(name: "q", value: place.n)
        ]
        return components?.url
    }
}

struct FoodIconTile: View {
    let category: String
    var size: CGFloat = 52

    var body: some View {
        Image(systemName: FoodStyle.symbol(category))
            .font(.system(size: size * 0.42, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                    .fill(LinearGradient(colors: FoodStyle.colors(category), startPoint: .topLeading, endPoint: .bottomTrailing))
            )
    }
}

// MARK: - Kart

struct FoodHomeCard: View {
    @Bindable var viewModel: FoodViewModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SunsetSectionHeader(title: "Ne yiyoruz?")

            Group {
                if let matched = viewModel.matchedSession, let place = matched.matchedPlace {
                    matchedContent(place)
                        .transition(.scale(scale: 0.95).combined(with: .opacity))
                } else if let active = viewModel.activeSession {
                    activeContent(active)
                        .transition(.scale(scale: 0.95).combined(with: .opacity))
                } else {
                    idleContent
                        .transition(.scale(scale: 0.95).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.8), value: stateKey)
            .sunsetCard()
            .padding(.bottom, 22)
        }
        .fullScreenCover(isPresented: $viewModel.showingSwipe) {
            FoodSwipeView(viewModel: viewModel)
        }
        .onChange(of: DeepLinkRouter.shared.pending, initial: true) { _, link in
            guard case .food = link else { return }
            DeepLinkRouter.shared.pending = nil
            viewModel.showingSwipe = true
        }
    }

    private var stateKey: String {
        if let m = viewModel.matchedSession { return "m\(m.id)" }
        if let a = viewModel.activeSession { return "a\(a.id)" }
        return "idle"
    }

    // MARK: Boşta

    private var idleContent: some View {
        VStack(spacing: 14) {
            GlassSegmentedControl<Int>(
                options: FoodViewModel.radiusOptions.map { GlassSegmentedControl<Int>.Option(value: $0, title: "\($0) km") },
                selection: viewModel.radiusKm,
                onSelect: { viewModel.radiusKm = $0 }
            )
            startButton(title: "Başlat")
            failureText
        }
    }

    private func startButton(title: String) -> some View {
        let busy = viewModel.startState == .locating || viewModel.startState == .searching
        return HStack(spacing: 10) {
            if busy {
                ProgressView().tint(AppColors.ink)
                Text(viewModel.startState == .locating ? "Konum alınıyor…" : "Yerler aranıyor…")
            } else {
                Image(systemName: "fork.knife")
                Text(title)
            }
        }
        .font(.system(size: 16, weight: .heavy))
        .foregroundStyle(AppColors.ink)
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .background(Capsule().fill(AppColors.sunsetGradient))
        .contentTransition(.opacity)
        .animation(.snappy, value: viewModel.startState)
        .instantPress(enabled: !busy, scale: 0.96) { viewModel.start() }
    }

    @ViewBuilder
    private var failureText: some View {
        if case .failed(let message) = viewModel.startState {
            Text(message)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppColors.coral)
                .transition(.opacity)
        }
    }

    // MARK: Açık oturum

    private func activeContent(_ session: FoodSession) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                FoodIconTile(category: "restaurant", size: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.starter == viewModel.me ? "Sen başlattın" : "\(session.starter.firstName) başlattı")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(AppColors.textPrimary)
                    Text("\(viewModel.total) yer")
                        .font(.system(size: 13))
                        .foregroundStyle(AppColors.textSecondary)
                }
                Spacer(minLength: 0)
                Button {
                    viewModel.closeSession()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AppColors.textSecondary)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(AppColors.glassFill))
                }
                .buttonStyle(PressableButtonStyle())
            }

            progressRow(viewModel.me, title: "Sen")
            progressRow(viewModel.partner, title: viewModel.partner.firstName)

            HStack(spacing: 8) {
                Image(systemName: "hand.draw.fill")
                Text(viewModel.nextIndex == nil ? "Kartları gör" : "Kaydır")
            }
            .font(.system(size: 16, weight: .heavy))
            .foregroundStyle(AppColors.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Capsule().fill(AppColors.sunsetGradient))
            .instantPress(scale: 0.96) { viewModel.showingSwipe = true }
        }
    }

    private func progressRow(_ user: UserProfile, title: String) -> some View {
        let done = viewModel.swipedCount(of: user)
        let total = max(viewModel.total, 1)
        return HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppColors.textSecondary)
                .frame(width: 58, alignment: .leading)
            GeometryReader { geo in
                Capsule()
                    .fill(AppColors.textPrimary.opacity(0.1))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(user == .sevval ? AppColors.lilac : AppColors.peach)
                            .frame(width: geo.size.width * CGFloat(min(done, total)) / CGFloat(total))
                    }
            }
            .frame(height: 7)
            .animation(.spring(response: 0.5, dampingFraction: 0.8), value: done)
            Text("\(done)/\(viewModel.total)")
                .font(.system(size: 12, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(AppColors.textSecondary)
                .contentTransition(.numericText())
                .frame(width: 44, alignment: .trailing)
        }
    }

    // MARK: Eşleşme

    private func matchedContent(_ place: FoodPlace) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                FoodIconTile(category: place.c, size: 58)
                VStack(alignment: .leading, spacing: 4) {
                    Text("EŞLEŞTİNİZ")
                        .font(.system(size: 11, weight: .heavy))
                        .tracking(1.4)
                        .foregroundStyle(AppColors.apricot)
                    Text(place.n)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(AppColors.textPrimary)
                        .lineLimit(2)
                    Text("\(FoodStyle.label(place.c)) · \(FoodStyle.distance(place.d))")
                        .font(.system(size: 13))
                        .foregroundStyle(AppColors.textSecondary)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                    Text("Yol tarifi")
                }
                .font(.system(size: 15, weight: .heavy))
                .foregroundStyle(AppColors.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(Capsule().fill(AppColors.sunsetGradient))
                .instantPress(scale: 0.96) {
                    if let url = FoodStyle.directionsURL(place) { openURL(url) }
                }

                Group {
                    if viewModel.startState == .locating || viewModel.startState == .searching {
                        ProgressView().tint(AppColors.textPrimary)
                    } else {
                        Text("Yeni tur")
                    }
                }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
                    .frame(width: 110, height: 46)
                    .background(Capsule().fill(AppColors.glassFill))
                    .overlay(Capsule().strokeBorder(AppColors.glassStroke, lineWidth: 1))
                    .instantPress(enabled: viewModel.startState != .locating && viewModel.startState != .searching, scale: 0.95) {
                        viewModel.start()
                    }
            }
            failureText
        }
    }
}
