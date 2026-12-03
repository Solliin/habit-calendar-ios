import Foundation
import Observation

/// ViewModel экрана общей статистики по всем активным привычкам.
@Observable
@MainActor
final class StatsViewModel {
    let container: AppContainer

    var selectedPeriod: StatsPeriod = .month
    private(set) var summary: OverallStatsSummary?
    private(set) var heatmapMatrix: [[HeatmapDayPoint?]] = Array(
        repeating: Array(repeating: nil, count: 12),
        count: 7
    )
    private(set) var heatmapAccessibilityLabels: [Int: String] = [:]
    private(set) var hasActiveHabits: Bool = false
    private(set) var aiReport: AIWeeklyReport?
    private(set) var isRefreshingAI: Bool = false
    var errorMessage: String?

    private var latestPayload: AIAnalyticsPayload?
    private var lastLoadedRevision: Int = -1
    private var lastLoadedDay: DayKey?
    private var lastLoadedPeriod: StatsPeriod?

    init(container: AppContainer) {
        self.container = container
    }

    /// Перезагружает статистику только при изменении данных, календарного дня или выбранного периода.
    func syncIfNeeded() {
        if summary == nil
            || container.dataRevision != lastLoadedRevision
            || container.todayDayKey != lastLoadedDay
            || selectedPeriod != lastLoadedPeriod {
            load()
        }
    }

    /// Переключает анализируемый период и обновляет сводку.
    func selectPeriod(_ period: StatsPeriod) {
        guard selectedPeriod != period else { return }
        selectedPeriod = period
        container.haptics.selectionChanged()
        load()
    }

    /// Загружает активные привычки и историю отметок, пересчитывая общую статистику.
    func load() {
        errorMessage = nil
        do {
            let today = container.todayDayKey
            let habits = try container.repository.fetchHabits(includeArchived: false)
            hasActiveHabits = !habits.isEmpty

            var entriesByHabit: [UUID: [DayKey: Int]] = [:]
            if !habits.isEmpty {
                let activeHabitIDs = Set(habits.map(\.id))
                let entries = try container.repository.fetchEntries(
                    from: DayKey(year: 1970, month: 1, day: 1),
                    to: today
                )
                entriesByHabit.reserveCapacity(activeHabitIDs.count)
                for entry in entries where activeHabitIDs.contains(entry.habitID) {
                    var habitMap = entriesByHabit[entry.habitID, default: [:]]
                    habitMap[entry.dayKey] = max(habitMap[entry.dayKey] ?? 0, entry.value)
                    entriesByHabit[entry.habitID] = habitMap
                }
            }

            let computedSummary = container.overallStatsCalculator.calculate(
                habits: habits,
                entriesByHabit: entriesByHabit,
                referenceDay: today,
                periodDays: selectedPeriod.rawValue
            )
            summary = computedSummary
            heatmapMatrix = buildHeatmapMatrix(from: computedSummary.heatmapDays, referenceDay: today)
            heatmapAccessibilityLabels = buildHeatmapAccessibilityLabels(from: computedSummary.heatmapDays)

            if habits.isEmpty {
                latestPayload = nil
                aiReport = nil
            } else {
                let payload = container.aiPayloadBuilder.buildPayload(
                    habits: habits,
                    entriesByHabit: entriesByHabit,
                    referenceDay: today
                )
                latestPayload = payload
                aiReport = container.aiPayloadBuilder.buildOnDeviceReport(
                    from: payload,
                    now: container.clock.now
                )
            }

            lastLoadedRevision = container.dataRevision
            lastLoadedDay = today
            lastLoadedPeriod = selectedPeriod
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Обновляет еженедельный ИИ-отчёт (локальный или облачный) без блокировки UI.
    func refreshAIReport(force: Bool = false) async {
        if latestPayload == nil {
            load()
        }
        guard let payload = latestPayload else { return }
        guard !isRefreshingAI else { return }

        isRefreshingAI = true
        defer { isRefreshingAI = false }

        do {
            let report = try await container.aiInsightsService.fetchWeeklyReport(
                payload: payload,
                forceRefresh: force
            )
            aiReport = report
        } catch {
            if aiReport == nil {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Heatmap Precomputation

    private func buildHeatmapMatrix(
        from points: [HeatmapDayPoint],
        referenceDay: DayKey
    ) -> [[HeatmapDayPoint?]] {
        let resolvedReference = points.last?.dayKey ?? referenceDay
        let currentWeekStart = container.calendarEngine.startOfWeek(containing: resolvedReference)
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
                if dayKey <= resolvedReference {
                    rows[weekdayIndex][weekIndex] = pointsByDay[dayKey]
                }
            }
        }
        return rows
    }

    private func buildHeatmapAccessibilityLabels(from points: [HeatmapDayPoint]) -> [Int: String] {
        var labels: [Int: String] = [:]
        labels.reserveCapacity(points.count)
        for point in points {
            let dayLabel = container.calendarEngine.dayMonthTitle(for: point.dayKey)
            let label: String
            if point.scheduledCount > 0 {
                label = "\(dayLabel): выполнено \(point.completedCount) из \(point.scheduledCount)"
            } else if point.completedCount > 0 {
                label = "\(dayLabel): выполнено \(point.completedCount)"
            } else {
                label = "\(dayLabel): нет отметок"
            }
            labels[point.id] = label
        }
        return labels
    }
}
