//
//  ArchiveViewers.swift
//  Loveyaniask
//
//  Arşivin tam ekranları: fotoğraf (sağa-sola kaydırarak gezilir),
//  kavanoz notu ve anı modu (fotoğraflar kendiliğinden akar).
//

import SwiftUI

// MARK: - Fotoğraf

struct ArchivePhotoViewer: View {
    let viewModel: ArchiveViewModel
    let startPhoto: ArchivePhoto

    @Environment(\.dismiss) private var dismiss
    @State private var selection: UUID?
    @State private var confirmRemove = false
    @State private var showInfo = false

    private var photos: [ArchivePhoto] { viewModel.photos }
    private var current: ArchivePhoto? {
        photos.first { $0.id == selection } ?? photos.first { $0.id == startPhoto.id }
    }

    var body: some View {
        ZStack {
            Color(hex: "0B060D").ignoresSafeArea()

            TabView(selection: $selection) {
                ForEach(photos) { photo in
                    ArchiveImageView(
                        viewModel: viewModel,
                        driveFileId: photo.driveFileId,
                        placeholderId: photo.thumbDriveFileId,
                        contentMode: .fit
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .padding(.horizontal, 14)
                    .tag(Optional(photo.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .padding(.top, 70)
            .padding(.bottom, 120)

            VStack {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(AppColors.textPrimary)
                            .frame(width: 44, height: 44)
                            .glassEffect(.regular.interactive(), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Kapat")

                    Spacer()

                    if let current, let index = photos.firstIndex(of: current) {
                        Text("\(index + 1) / \(photos.count)")
                            .font(.system(size: 13, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(AppColors.textSecondary)
                            .contentTransition(.numericText())
                    }

                    Spacer()

                    Button { confirmRemove = true } label: {
                        Text("Arşivden çıkar")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(AppColors.coral)
                            .padding(.horizontal, 16)
                            .frame(height: 44)
                            .background(Capsule().fill(AppColors.coral.opacity(0.16)))
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.95))
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)

                Spacer()

                if let current {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(viewModel.fullDateText(current.takenAt))
                            .font(.system(size: 30, weight: .regular, design: .serif))
                            .foregroundStyle(AppColors.textPrimary)
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        if let place = current.placeName, !place.isEmpty {
                            Label(place, systemImage: "mappin.and.ellipse")
                                .font(.system(size: 14))
                                .foregroundStyle(AppColors.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 26)
                    .padding(.bottom, 30)
                    .id(current.id)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .opacity(showInfo ? 1 : 0)
                }
            }
            .animation(.easeOut(duration: 0.35), value: selection)
        }
        .onAppear {
            selection = startPhoto.id
            withAnimation(.easeOut(duration: 0.8).delay(0.25)) { showInfo = true }
        }
        .onChange(of: photos) { _, list in
            if list.isEmpty { dismiss() }
        }
        .confirmationDialog("Bu fotoğraf arşivden çıkarılsın mı?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Arşivden çıkar", role: .destructive) { remove() }
            Button("Vazgeç", role: .cancel) {}
        }
        .statusBarHidden()
    }

    private func remove() {
        guard let current, let index = photos.firstIndex(of: current) else { return }
        let next = photos.indices.contains(index + 1) ? photos[index + 1] : (index > 0 ? photos[index - 1] : nil)
        viewModel.hide(current)
        if let next { selection = next.id } else { dismiss() }
    }
}

// MARK: - Not

struct ArchiveNoteViewer: View {
    let viewModel: ArchiveViewModel
    let note: ArchiveNote

    @Environment(\.dismiss) private var dismiss
    @State private var appeared = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            RadialGradient(
                colors: [Color(hex: "3A1E3F"), Color(hex: "0B060D")],
                center: UnitPoint(x: 0.5, y: 0.3), startRadius: 0, endRadius: 520
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("“")
                        .font(.system(size: 90, design: .serif))
                        .foregroundStyle(AppColors.apricot.opacity(0.35))
                        .frame(height: 50, alignment: .top)
                    Text(note.text)
                        .font(.system(size: 32, design: .serif))
                        .italic()
                        .foregroundStyle(AppColors.textPrimary)
                        .lineSpacing(4)
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 16)
                        .blur(radius: appeared ? 0 : 6)
                    HStack(spacing: 10) {
                        ArchiveAuthorChip(user: note.author, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.author.firstName)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(AppColors.textPrimary)
                            Text("\(viewModel.fullDateText(note.createdAt)) · kavanozdan")
                                .font(.system(size: 13))
                                .foregroundStyle(AppColors.textSecondary)
                        }
                    }
                    .opacity(appeared ? 1 : 0)
                }
                .padding(.horizontal, 34)
                .padding(.top, 150)
                .padding(.bottom, 80)
            }
            .scrollIndicators(.hidden)

            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Kapat")
            .padding(.leading, 18)
            .padding(.top, 8)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.9).delay(0.2)) { appeared = true }
        }
    }
}

// MARK: - Anı modu

struct ArchiveMemoryMode: View {
    let viewModel: ArchiveViewModel

    static let slideDuration: TimeInterval = 3.2

    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var progress: CGFloat = 0
    @State private var drift = false

    private var photos: [ArchivePhoto] { viewModel.photos }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if photos.indices.contains(index) {
                let photo = photos[index]
                ArchiveImageView(viewModel: viewModel, driveFileId: photo.driveFileId, placeholderId: photo.thumbDriveFileId)
                    .scaleEffect(drift ? 1.16 : 1.04)
                    .ignoresSafeArea()
                    .id(photo.id)
                    .transition(.opacity)
            }

            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.5), location: 0),
                    .init(color: .clear, location: 0.25),
                    .init(color: .clear, location: 0.6),
                    .init(color: .black.opacity(0.75), location: 1)
                ],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle()).onTapGesture { step(-1) }
                Color.clear.contentShape(Rectangle()).onTapGesture { step(1) }
            }

            VStack(alignment: .leading) {
                HStack(spacing: 4) {
                    ForEach(photos.indices, id: \.self) { i in
                        GeometryReader { geo in
                            Capsule().fill(.white.opacity(0.28))
                                .overlay(alignment: .leading) {
                                    Capsule().fill(AppColors.textPrimary)
                                        .frame(width: geo.size.width * (i < index ? 1 : (i == index ? progress : 0)))
                                }
                        }
                        .frame(height: 3)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)

                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(AppColors.textPrimary)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(.black.opacity(0.3)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Anı modunu kapat")
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                Spacer()

                if photos.indices.contains(index) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("ANI MODU")
                            .font(.system(size: 12, weight: .bold))
                            .tracking(2)
                            .foregroundStyle(AppColors.apricot)
                        Text(viewModel.dayText(photos[index].takenAt))
                            .font(.system(size: 44, weight: .regular, design: .serif))
                            .foregroundStyle(AppColors.textPrimary)
                            .id(index)
                            .transition(.opacity.combined(with: .offset(y: 12)))
                        Text(viewModel.year(photos[index].takenAt))
                            .font(.system(size: 18, design: .serif))
                            .italic()
                            .foregroundStyle(AppColors.textSecondary)
                    }
                    .padding(.horizontal, 26)
                    .padding(.bottom, 40)
                }
            }
        }
        .statusBarHidden()
        .task(id: index) {
            progress = 0
            withAnimation(.linear(duration: Self.slideDuration)) { progress = 1 }
            try? await Task.sleep(for: .seconds(Self.slideDuration))
            guard !Task.isCancelled else { return }
            step(1)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) { drift = true }
        }
    }

    private func step(_ delta: Int) {
        let next = index + delta
        if next >= photos.count { dismiss(); return }
        withAnimation(.easeInOut(duration: 1.1)) { index = max(0, next) }
    }
}
