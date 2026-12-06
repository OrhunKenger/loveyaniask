//
//  MoodView.swift
//  Loveyaniask
//
//  Aylık ruh hali takvimi. Her gün, ikinizin hâlinin renginde yumuşak bir
//  geçişle boyanır (sol: sen, sağ: partnerin) ve altında iki küçük ikon
//  durur. Ay, oklarla ya da sağa-sola kaydırarak değişir. Altta o ayın en
//  sık hâlleri.
//

import SwiftUI

struct MoodView: View {
    @State private var viewModel: MoodViewModel
    /// Ay geçişinin yönü (1: ileri, -1: geri).
    @State private var direction: CGFloat = 1

    init(viewModel: MoodViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)

    var body: some View {
        @Bindable var viewModel = viewModel

        ZStack {
            GlowBackground()

            ScrollView {
                VStack(spacing: 18) {
                    monthHeader
                    calendarCard
                    legend
                    monthSummary
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .sheet(item: $viewModel.selectedDay) { day in
            MoodDayEditorSheet(viewModel: viewModel, date: day.date)
        }
    }

    // MARK: - Ay başlığı

    private var monthHeader: some View {
        HStack(spacing: 12) {
            navButton("chevron.left") { changeMonth(-1) }

            Spacer()

            Text(viewModel.monthTitle)
                .font(.system(size: 24, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(AppColors.textPrimary)
                .contentTransition(.numericText(countsDown: direction < 0))
                .id(viewModel.monthTitle)
                .transition(.asymmetric(
                    insertion: .move(edge: direction > 0 ? .trailing : .leading).combined(with: .opacity),
                    removal: .opacity
                ))

            Spacer()

            navButton("chevron.right") { changeMonth(1) }
        }
    }

    private func navButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(AppColors.textPrimary)
                .frame(width: 40, height: 40)
                .glassEffect(.regular.interactive(), in: Circle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.88))
    }

    private func changeMonth(_ step: Int) {
        direction = CGFloat(step)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
            if step > 0 { viewModel.goToNextMonth() } else { viewModel.goToPreviousMonth() }
        }
    }

    // MARK: - Takvim

    private var calendarCard: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(viewModel.weekdaySymbols, id: \.self) { symbol in
                    Text(symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AppColors.textTertiary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Array(viewModel.dayCells().enumerated()), id: \.offset) { _, date in
                    if let date {
                        dayCell(for: date)
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    } else {
                        Color.clear.frame(height: 58)
                    }
                }
            }
            .id(viewModel.monthTitle)
            .transition(.asymmetric(
                insertion: .move(edge: direction > 0 ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: direction > 0 ? .leading : .trailing).combined(with: .opacity)
            ))
        }
        .padding(12)
        .glassCard(cornerRadius: 24, padding: 0)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height),
                          abs(value.translation.width) > 50 else { return }
                    changeMonth(value.translation.width < 0 ? 1 : -1)
                }
        )
        .sensoryFeedback(.selection, trigger: viewModel.monthTitle)
    }

    private func dayCell(for date: Date) -> some View {
        let meMood = viewModel.mood(for: date, partner: .me)
        let partnerMood = viewModel.mood(for: date, partner: .partner)
        let isToday = viewModel.isToday(date)
        let isFuture = viewModel.isFuture(date)
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        return VStack(spacing: 4) {
            Text("\(viewModel.dayNumber(for: date))")
                .font(.system(size: 14, weight: isToday ? .heavy : .semibold))
                .foregroundStyle(AppColors.textPrimary.opacity(isFuture ? 0.35 : 1))

            HStack(spacing: 3) {
                miniIcon(meMood)
                miniIcon(partnerMood)
            }
            .frame(height: 14)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 58)
        .background(shape.fill(cellFill(meMood, partnerMood)))
        .background(shape.fill(AppColors.textPrimary.opacity(isFuture ? 0.02 : 0.04)))
        .overlay(
            shape.stroke(
                isToday ? AppColors.coral : AppColors.textPrimary.opacity(0.06),
                lineWidth: isToday ? 1.6 : 1
            )
        )
        .shadow(color: isToday ? AppColors.coral.opacity(0.35) : .clear, radius: 8)
        .contentShape(shape)
        .onTapGesture {
            // Bugün düzenlenir, geçmiş günler salt-okunur açılır; gelecek kapalı.
            if !isFuture { viewModel.select(date) }
        }
    }

    /// Sol sen, sağ partnerin: iki hâlin rengi arasında yumuşak geçiş.
    private func cellFill(_ me: Mood?, _ partner: Mood?) -> LinearGradient {
        let left = me?.tint.opacity(0.38) ?? .clear
        let right = partner?.tint.opacity(0.38) ?? .clear
        return LinearGradient(colors: [left, right], startPoint: .leading, endPoint: .trailing)
    }

    @ViewBuilder
    private func miniIcon(_ mood: Mood?) -> some View {
        if let mood {
            Image(systemName: mood.symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(AppColors.textPrimary.opacity(0.9))
                .frame(width: 13)
        } else {
            Circle()
                .fill(AppColors.textPrimary.opacity(0.12))
                .frame(width: 4, height: 4)
                .frame(width: 13)
        }
    }

    // MARK: - Açıklama

    private var legend: some View {
        HStack(spacing: 10) {
            legendChip(viewModel.meLabel, icon: "arrow.left")
            legendChip(viewModel.partnerLabel, icon: "arrow.right")
        }
    }

    private func legendChip(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
            Text(title)
                .font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(AppColors.textSecondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: Capsule())
    }

    // MARK: - Bu ayın özeti

    @ViewBuilder
    private var monthSummary: some View {
        let mine = viewModel.topMoods(partner: .me)
        let theirs = viewModel.topMoods(partner: .partner)
        if !mine.isEmpty || !theirs.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("Bu ay en çok")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)

                summaryRow(viewModel.meLabel, items: mine)
                summaryRow(viewModel.partnerLabel, items: theirs)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .glassCard(cornerRadius: 24, padding: 0)
            .id("summary-\(viewModel.monthTitle)")
            .transition(.opacity)
        }
    }

    private func summaryRow(_ title: String, items: [MoodCount]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppColors.textTertiary)
            if items.isEmpty {
                Text("Bu ay paylaşılmadı")
                    .font(.system(size: 14))
                    .foregroundStyle(AppColors.textSecondary)
            } else {
                ForEach(items, id: \.mood) { item in
                    HStack(spacing: 10) {
                        MoodIcon(mood: item.mood, size: 30)
                        Text(item.mood.label)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AppColors.textPrimary)
                        Spacer()
                        Text("\(item.count) gün")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AppColors.textSecondary)
                    }
                }
            }
        }
    }
}
