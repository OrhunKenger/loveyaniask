//
//  MoodDayEditorSheet.swift
//  Loveyaniask
//
//  Bir gün için ruh hali + fotoğraf. Sadece KENDİ kartın düzenlenebilir,
//  partnerinki salt-okunur (görüntülenir).
//

import SwiftUI
import PhotosUI

struct MoodDayEditorSheet: View {
    let viewModel: MoodViewModel
    let date: Date
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppSpacing.lg) {
                    if !viewModel.canEdit(date) {
                        Text("Geçmiş gün — sadece bakıyorsun")
                            .font(.caption)
                            .foregroundStyle(AppColors.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    ForEach(Partner.allCases) { partner in
                        PartnerMoodCard(
                            viewModel: viewModel,
                            date: date,
                            partner: partner,
                            editable: partner == .me && viewModel.canEdit(date)
                        )
                    }
                }
                .padding(AppSpacing.md)
            }
            .background(AppColors.background)
            .navigationTitle(viewModel.dayTitle(for: date))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bitti") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}

private struct PartnerMoodCard: View {
    let viewModel: MoodViewModel
    let date: Date
    let partner: Partner
    let editable: Bool

    @State private var pickerItem: PhotosPickerItem?
    @State private var showingMoodPicker = false

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text(viewModel.title(for: partner))
                .font(.headline)
                .foregroundStyle(AppColors.textPrimary)

            if editable {
                moodMenu
                photoArea
            } else {
                readOnlyMood
                readOnlyPhoto
            }
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
    }

    // MARK: - Düzenlenebilir (kendi kartın)

    private var moodMenu: some View {
        Button {
            showingMoodPicker = true
        } label: {
            HStack(spacing: 10) {
                let mood = viewModel.mood(for: date, partner: partner)
                MoodIcon(mood: mood, size: 30)
                Text(mood?.label ?? "Ruh hali seç")
                    .foregroundStyle(mood == nil ? AppColors.textSecondary : AppColors.textPrimary)
                Spacer()
                Image(systemName: "square.grid.2x2")
                    .font(.subheadline)
                    .foregroundStyle(AppColors.textSecondary)
            }
            .padding()
            .background(AppColors.background)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
        .sheet(isPresented: $showingMoodPicker) {
            MoodPickerSheet(selected: viewModel.mood(for: date, partner: partner)) { mood in
                viewModel.setMood(date: date, partner: partner, mood: mood)
            }
            .presentationDetents([.large])
        }
    }

    private var photoArea: some View {
        VStack(spacing: AppSpacing.sm) {
            if let uiImage = viewModel.photo(for: date, partner: partner) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 180)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label(
                    viewModel.hasPhoto(for: date, partner: partner) ? "Fotoğrafı değiştir" : "Fotoğraf ekle",
                    systemImage: "photo"
                )
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppColors.primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, AppSpacing.sm)
                .background(AppColors.primary.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .onChange(of: pickerItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self) {
                        viewModel.setPhoto(date: date, partner: partner, imageData: data)
                    }
                }
            }
        }
    }

    // MARK: - Salt-okunur (partnerin kartı)

    private var readOnlyMood: some View {
        HStack {
            if let mood = viewModel.mood(for: date, partner: partner) {
                MoodIcon(mood: mood, size: 30)
                Text(mood.label)
                    .foregroundStyle(AppColors.textPrimary)
            } else {
                Text("Henüz bir şey paylaşmadı")
                    .font(.subheadline)
                    .foregroundStyle(AppColors.textSecondary)
            }
            Spacer()
        }
        .padding()
        .background(AppColors.background)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private var readOnlyPhoto: some View {
        if let uiImage = viewModel.photo(for: date, partner: partner) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .frame(height: 180)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}
