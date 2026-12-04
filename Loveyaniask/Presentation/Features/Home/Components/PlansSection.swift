//
//  PlansSection.swift
//  Loveyaniask
//
//  Ana sayfada yaklaşan planlar: gün batımı tarih karosu + başlık + "Cumartesi · 20:30"
//  + ekleyenin baş harfleri. Altta kesik çizgili "＋ Plan ekle".
//  Dokun = düzenle, basılı tut = düzenle / sil.
//

import SwiftUI

struct PlansSection: View {
    @Bindable var viewModel: PlansViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SunsetSectionHeader(
                title: "Planlar",
                trailing: viewModel.plans.isEmpty ? nil : "\(viewModel.plans.count)"
            )

            VStack(spacing: 0) {
                ForEach(Array(viewModel.plans.enumerated()), id: \.element.id) { index, plan in
                    if index > 0 {
                        Rectangle()
                            .fill(AppColors.textPrimary.opacity(0.07))
                            .frame(height: 1)
                    }
                    planRow(plan)
                }

                if viewModel.plans.isEmpty {
                    Text("Henüz plan yok")
                        .font(.subheadline)
                        .foregroundStyle(AppColors.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }

                Button {
                    viewModel.startNew()
                } label: {
                    Text("＋ Plan ekle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppColors.apricot)
                        .frame(maxWidth: .infinity)
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(
                                    AppColors.apricot.opacity(0.35),
                                    style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                                )
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle(scale: 0.96))
                .padding(.top, 8)
            }
            .sunsetCard()
            .padding(.bottom, 22)
        }
        .sheet(item: $viewModel.formTarget) { target in
            AddPlanSheet(viewModel: viewModel, editing: target.plan)
        }
    }

    private func planRow(_ plan: Plan) -> some View {
        Button {
            viewModel.startEdit(plan)
        } label: {
            HStack(spacing: 14) {
                VStack(spacing: 0) {
                    Text(viewModel.dayNumber(for: plan))
                        .font(.system(size: 21, weight: .bold))
                    Text(viewModel.monthShort(for: plan).uppercased(with: Locale(identifier: "tr_TR")))
                        .font(.system(size: 11, weight: .bold))
                        .tracking(0.5)
                }
                .foregroundStyle(AppColors.ink)
                .frame(width: 54, height: 58)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(AppColors.sunsetGradient)
                        .shadow(color: AppColors.coral.opacity(0.3), radius: 10, y: 8)
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(plan.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppColors.textPrimary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Text(viewModel.whenText(for: plan))
                        if !plan.remindEnabled {
                            Image(systemName: "bell.slash")
                                .font(.system(size: 10))
                        }
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(AppColors.textSecondary)
                    if !plan.note.isEmpty {
                        Text(plan.note)
                            .font(.system(size: 12))
                            .foregroundStyle(AppColors.textTertiary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                Text(viewModel.authorInitials(for: plan))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(AppColors.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(AppColors.textPrimary.opacity(0.1)))
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
        .contextMenu {
            Button {
                viewModel.startEdit(plan)
            } label: {
                Label("Düzenle", systemImage: "pencil")
            }
            Button(role: .destructive) {
                viewModel.delete(plan)
            } label: {
                Label("Sil", systemImage: "trash")
            }
        }
    }
}
