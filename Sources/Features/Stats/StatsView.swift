import SwiftUI

/// Экран общей статистики прогресса по всем активным привычкам.
@MainActor
struct StatsView: View {
    private let container: AppContainer
    private let onSelectHabit: (UUID) -> Void

    @State private var viewModel: StatsViewModel
    @State private var isShowingAIInsights = false
    @State private var paywallTrigger: ProPaywallTrigger?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    init(container: AppContainer, onSelectHabit: @escaping (UUID) -> Void) {
        self.container = container
        self.onSelectHabit = onSelectHabit
        self._viewModel = State(initialValue: StatsViewModel(container: container))
    }

    var body: some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)

        ZStack {
            WarmAmbientBackground(colorScheme: colorScheme)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    headerSection(surface: surface)

                    if viewModel.hasActiveHabits, let summary = viewModel.summary {
                        summaryMetricsRow(summary: summary, surface: surface)

                        if let report = viewModel.aiReport {
                            aiWeeklyReviewCard(report: report, surface: surface)
                        }

                        heatmapCard(summary: summary, surface: surface)
                        weekdayChartCard(summary: summary, surface: surface)
                        topHabitsCard(items: summary.topHabits, surface: surface)
                    } else {
                        EmptyStateView(
                            title: "Пока нет статистики",
                            subtitle: "Добавьте привычку и начните отмечать дни, чтобы видеть общий прогресс и серии.",
                            systemImage: "chart.bar.xaxis"
                        )
                        .padding(.top, 28)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 106)
            }
        }
        .onAppear {
            viewModel.syncIfNeeded()
        }
        .task(id: container.dataRevision) {
            viewModel.syncIfNeeded()
            if viewModel.hasActiveHabits {
                await viewModel.refreshAIReport(force: false)
            }
        }
        .onChange(of: container.dataRevision) { _, _ in
            viewModel.syncIfNeeded()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                viewModel.syncIfNeeded()
            }
        }
        .sheet(isPresented: $isShowingAIInsights) {
            if let report = viewModel.aiReport {
                AIInsightsSheetView(
                    report: report,
                    isRefreshing: viewModel.isRefreshingAI,
                    onRefresh: {
                        await viewModel.refreshAIReport(force: true)
                    }
                )
            }
        }
        .sheet(item: $paywallTrigger) { trigger in
            PaywallView(trigger: trigger, container: container)
        }
        .alert("Ошибка", isPresented: isErrorPresented) {
            Button("Понятно", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    // MARK: - Header

    private func headerSection(surface: AppSurfacePalette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Статистика")
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(surface.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            periodPicker(surface: surface)
        }
    }

    private func periodPicker(surface: AppSurfacePalette) -> some View {
        HStack(spacing: 4) {
            ForEach(StatsPeriod.allCases) { period in
                let isSelected = viewModel.selectedPeriod == period

                Button {
                    withAnimation(.snappy(duration: 0.22)) {
                        viewModel.selectPeriod(period)
                    }
                } label: {
                    Text(period.title)
                        .font(.system(.subheadline, design: .rounded, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.white : surface.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(
                            Capsule()
                                .fill(isSelected ? surface.warmAccent : Color.clear)
                                .shadow(
                                    color: isSelected
                                        ? surface.warmAccent.opacity(colorScheme == .dark ? 0.25 : 0.24)
                                        : .clear,
                                    radius: 6,
                                    x: 0,
                                    y: 2
                                )
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .liquidGlassCapsule(colorScheme: colorScheme)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Период статистики")
    }

    // MARK: - Summary Metrics

    private func summaryMetricsRow(
        summary: OverallStatsSummary,
        surface: AppSurfacePalette
    ) -> some View {
        HStack(spacing: 10) {
            summaryMetricCard(
                title: "Выполнение",
                value: "\(summary.overallCompletionPercent)%",
                valueColor: surface.warmAccent,
                surface: surface
            )

            summaryMetricCard(
                title: "Отметок",
                value: "\(summary.totalCompletedCheckIns)",
                valueColor: surface.primaryText,
                surface: surface
            )

            summaryMetricCard(
                title: "Идеальные дни",
                value: "\(summary.perfectDaysCount)",
                valueColor: surface.primaryText,
                surface: surface
            )
        }
    }

    private func summaryMetricCard(
        title: String,
        value: String,
        valueColor: Color,
        surface: AppSurfacePalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(value)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())

            Text(title)
                .font(.system(.caption, design: .rounded, weight: .medium))
                .foregroundStyle(surface.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .liquidGlassCard(cornerRadius: 24, colorScheme: colorScheme)
        .accessibilityElement(children: .combine)
    }

    // MARK: - AI Weekly Review Card

    private func aiWeeklyReviewCard(
        report: AIWeeklyReport,
        surface: AppSurfacePalette
    ) -> some View {
        Button {
            container.haptics.selectionChanged()
            if ProAccessPolicy.canAccessFullAIReport(isPro: container.subscriptionManager.isPro) {
                isShowingAIInsights = true
            } else {
                paywallTrigger = .aiInsights
            }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 8) {
                    Text("✨ ИИ-разбор недели")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(surface.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer(minLength: 8)

                    if let risk = report.slipRisk {
                        Text(risk.badgeText)
                            .font(.system(.caption2, design: .rounded, weight: .bold))
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule()
                                    .fill(Color.orange.opacity(colorScheme == .dark ? 0.22 : 0.14))
                                    .overlay(
                                        Capsule()
                                            .stroke(Color.orange.opacity(0.28), lineWidth: 1)
                                    )
                            )
                    }
                }

                Text(report.summaryText)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(surface.secondaryText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2)

                HStack(spacing: 8) {
                    Text("\(report.rhythmScore)/100 · Индекс ритма")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(surface.secondaryText)

                    Spacer(minLength: 8)

                    Text("Открыть разбор →")
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .foregroundStyle(surface.warmAccent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(surface.warmAccent.opacity(colorScheme == .dark ? 0.18 : 0.14))
                        )
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .aiIridescentGlassCard(cornerRadius: 26, colorScheme: colorScheme)
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("ИИ-разбор недели. \(report.summaryText). Открыть разбор")
    }

    // MARK: - 12-Week Heatmap

    private func heatmapCard(
        summary: OverallStatsSummary,
        surface: AppSurfacePalette
    ) -> some View {
        let matrix = buildHeatmapMatrix(from: summary.heatmapDays)
        let canAccessHeatmap = ProAccessPolicy.canAccessHeatmap(isPro: container.subscriptionManager.isPro)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 8) {
                Text("Активность за 12 недель")
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                    .foregroundStyle(surface.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Spacer(minLength: 8)

                heatmapLegend(surface: surface)
            }

            ZStack {
                Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                    ForEach(0..<Weekday.mondayFirstOrder.count, id: \.self) { rowIndex in
                        let weekday = Weekday.mondayFirstOrder[rowIndex]
                        GridRow {
                            Text(weekday.shortTitle)
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundStyle(surface.secondaryText)
                                .frame(width: 20, alignment: .leading)

                            ForEach(0..<12, id: \.self) { columnIndex in
                                let point = matrix[rowIndex][columnIndex]
                                heatmapCell(point: point, surface: surface)
                            }
                        }
                    }
                }
                .blur(radius: canAccessHeatmap ? 0 : 3)
                .allowsHitTesting(canAccessHeatmap)
                .accessibilityHidden(!canAccessHeatmap)

                if !canAccessHeatmap {
                    Button {
                        container.haptics.selectionChanged()
                        paywallTrigger = .advancedStats
                    } label: {
                        Text("✨ Открыть Heatmap за 12 нед. в Pro")
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .foregroundStyle(surface.primaryText)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .liquidGlassCapsule(colorScheme: colorScheme)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(18)
        .liquidGlassCard(cornerRadius: 24, colorScheme: colorScheme)
    }

    private func heatmapLegend(surface: AppSurfacePalette) -> some View {
        let levels: [Double] = [0.0, 0.25, 0.5, 0.75, 1.0]

        return HStack(spacing: 3) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(heatmapFillColor(intensity: level, surface: surface))
                    .frame(width: 9, height: 9)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func heatmapCell(
        point: HeatmapDayPoint?,
        surface: AppSurfacePalette
    ) -> some View {
        if let point {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(heatmapFillColor(intensity: point.intensity, surface: surface))
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if point.isToday {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(surface.primaryText.opacity(0.55), lineWidth: 1.5)
                    }
                }
                .accessibilityLabel(heatmapAccessibilityLabel(for: point))
        } else {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(surface.secondarySurface.opacity(colorScheme == .dark ? 0.35 : 0.45))
                .aspectRatio(1, contentMode: .fit)
                .accessibilityHidden(true)
        }
    }

    private func heatmapFillColor(
        intensity: Double,
        surface: AppSurfacePalette
    ) -> Color {
        if intensity <= 0.001 {
            return surface.secondarySurface
        }
        if intensity <= 0.25 {
            return surface.warmAccent.opacity(colorScheme == .dark ? 0.28 : 0.24)
        }
        if intensity <= 0.5 {
            return surface.warmAccent.opacity(colorScheme == .dark ? 0.48 : 0.45)
        }
        if intensity <= 0.75 {
            return surface.warmAccent.opacity(colorScheme == .dark ? 0.72 : 0.70)
        }
        return surface.warmAccent
    }

    /// Строит матрицу 7 строк (Пн–Вс) × 12 столбцов (12 календарных недель),
    /// завершающуюся текущей неделей, с пустыми ячейками для будущих дней.
    private func buildHeatmapMatrix(from points: [HeatmapDayPoint]) -> [[HeatmapDayPoint?]] {
        let referenceDay = points.last?.dayKey ?? container.todayDayKey
        let currentWeekStart = container.calendarEngine.startOfWeek(containing: referenceDay)
        let firstWeekStart = container.calendarEngine.addingDays(-77, to: currentWeekStart)

        let pointsByDay = Dictionary(
            points.map { ($0.dayKey, $0) },
            uniquingKeysWith: { _, latest in latest }
        )

        var rows = Array(repeating: Array<HeatmapDayPoint?>(repeating: nil, count: 12), count: 7)
        for weekIndex in 0..<12 {
            let weekStart = container.calendarEngine.addingDays(weekIndex * 7, to: firstWeekStart)
            for weekdayIndex in 0..<7 {
                let dayKey = container.calendarEngine.addingDays(weekdayIndex, to: weekStart)
                if dayKey <= referenceDay {
                    rows[weekdayIndex][weekIndex] = pointsByDay[dayKey]
                }
            }
        }
        return rows
    }

    private func heatmapAccessibilityLabel(for point: HeatmapDayPoint) -> String {
        let dayLabel = container.calendarEngine.dayMonthTitle(for: point.dayKey)
        if point.scheduledCount > 0 {
            return "\(dayLabel): выполнено \(point.completedCount) из \(point.scheduledCount)"
        }
        if point.completedCount > 0 {
            return "\(dayLabel): выполнено \(point.completedCount)"
        }
        return "\(dayLabel): нет отметок"
    }

    // MARK: - Weekday Bar Chart

    private func weekdayChartCard(
        summary: OverallStatsSummary,
        surface: AppSurfacePalette
    ) -> some View {
        let maxRate = summary.weekdaySuccess.map(\.rate).max() ?? 0
        let barHeight: CGFloat = 92

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("По дням недели")
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                    .foregroundStyle(surface.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Spacer(minLength: 8)

                Text(viewModel.selectedPeriod.title)
                    .font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(surface.secondaryText)
            }

            HStack(alignment: .bottom, spacing: 10) {
                ForEach(summary.weekdaySuccess) { point in
                    let isTopBar = maxRate > 0 && abs(point.rate - maxRate) < 0.001
                    let filledHeight: CGFloat = point.rate > 0 ? max(8, barHeight * CGFloat(point.rate)) : 0

                    VStack(spacing: 8) {
                        Text("\(point.percent)%")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(point.rate > 0 ? surface.primaryText : surface.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)

                        ZStack(alignment: .bottom) {
                            Capsule()
                                .fill(surface.secondarySurface)
                                .frame(height: barHeight)

                            if filledHeight > 0 {
                                Capsule()
                                    .fill(
                                        isTopBar
                                            ? surface.warmAccent
                                            : surface.warmAccent.opacity(colorScheme == .dark ? 0.62 : 0.65)
                                    )
                                    .frame(height: filledHeight)
                            }
                        }
                        .frame(maxWidth: 26)
                        .animation(.snappy(duration: 0.25), value: point.rate)

                        Text(point.weekday.shortTitle)
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(surface.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(point.weekday.shortTitle): \(point.percent)%")
                }
            }
        }
        .padding(18)
        .liquidGlassCard(cornerRadius: 24, colorScheme: colorScheme)
    }

    // MARK: - Top Habits Ranking

    private func topHabitsCard(
        items: [HabitStreakRankItem],
        surface: AppSurfacePalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Серии привычек")
                .font(.system(.headline, design: .rounded, weight: .semibold))
                .foregroundStyle(surface.primaryText)

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    habitRankRow(item: item, surface: surface)

                    if index < items.count - 1 {
                        Rectangle()
                            .fill(surface.divider)
                            .frame(height: 1)
                            .padding(.leading, 48)
                    }
                }
            }
        }
        .padding(18)
        .liquidGlassCard(cornerRadius: 24, colorScheme: colorScheme)
    }

    private func habitRankRow(
        item: HabitStreakRankItem,
        surface: AppSurfacePalette
    ) -> some View {
        let palette = HabitPalette.resolve(item.habit.theme, colorScheme: colorScheme)
        let trimmedEmoji = item.habit.emoji.trimmingCharacters(in: .whitespacesAndNewlines)

        return Button {
            container.haptics.selectionChanged()
            onSelectHabit(item.habit.id)
        } label: {
            HStack(spacing: 12) {
                Text(trimmedEmoji.isEmpty ? "✨" : trimmedEmoji)
                    .font(.system(size: 18))
                    .frame(width: 36, height: 36)
                    .background(
                        Circle()
                            .fill(palette.cardBackground)
                            .overlay(
                                Circle()
                                    .stroke(surface.divider, lineWidth: 1)
                            )
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.habit.title)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(surface.primaryText)
                        .lineLimit(1)

                    if item.streakSummary.best > 0 {
                        Text("Рекорд: \(item.streakSummary.best)")
                            .font(.system(.caption, design: .rounded, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(surface.secondaryText)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                Text(HabitFormatting.streakText(for: item.streakSummary))
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(palette.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(palette.subCardBackground)
                    )

                Text("\(item.completionPercent)%")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(surface.secondaryText)
                    .frame(minWidth: 38, alignment: .trailing)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(surface.secondaryText.opacity(0.6))
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "\(item.habit.title), \(HabitFormatting.streakText(for: item.streakSummary)), \(item.completionPercent)% за месяц"
        )
    }

    // MARK: - Bindings

    private var isErrorPresented: Binding<Bool> {
        Binding(
            get: { viewModel.errorMessage != nil },
            set: { presented in
                if !presented {
                    viewModel.errorMessage = nil
                }
            }
        )
    }
}

@MainActor
private func makeFreeTierStatsPreviewContainer() -> AppContainer {
    let container = AppContainer.makePreview()
    container.subscriptionManager.setDebugOverridePro(false)
    return container
}

#Preview("Светлая тема · Pro") {
    StatsView(container: AppContainer.makePreview(), onSelectHabit: { _ in })
        .preferredColorScheme(.light)
}

#Preview("Тёмная тема · Pro") {
    StatsView(container: AppContainer.makePreview(), onSelectHabit: { _ in })
        .preferredColorScheme(.dark)
}

#Preview("Бесплатная версия") {
    StatsView(container: makeFreeTierStatsPreviewContainer(), onSelectHabit: { _ in })
        .preferredColorScheme(.light)
}
