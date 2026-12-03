import Foundation

/// Период расчёта общей статистики привычек.
enum StatsPeriod: Int, CaseIterable, Identifiable, Sendable {
    case week = 7
    case month = 30

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .week:
            return "7 дней"
        case .month:
            return "30 дней"
        }
    }
}

/// Точка одного дня для 12-недельной тепловой карты активности.
struct HeatmapDayPoint: Identifiable, Hashable, Sendable {
    let dayKey: DayKey
    let completedCount: Int
    let scheduledCount: Int
    let intensity: Double
    let isToday: Bool

    var id: Int { dayKey.compactInt }
}

/// Статистика успешности выполнения привычек по конкретному дню недели.
struct WeekdaySuccessPoint: Identifiable, Hashable, Sendable {
    let weekday: Weekday
    let completedCount: Int
    let scheduledCount: Int
    let rate: Double

    var id: Int { weekday.rawValue }

    var percent: Int {
        min(100, max(0, Int((rate * 100.0).rounded())))
    }
}

/// Элемент рейтинга активных привычек по текущей серии и месячному прогрессу.
struct HabitStreakRankItem: Identifiable, Hashable, Sendable {
    let habit: Habit
    let streakSummary: HabitStreakSummary
    let completionPercent: Int

    var id: UUID { habit.id }
}

/// Агрегированная сводка общей статистики по всем активным привычкам.
struct OverallStatsSummary: Equatable, Sendable {
    let periodDays: Int
    let overallCompletionPercent: Int
    let totalCompletedCheckIns: Int
    let perfectDaysCount: Int
    let heatmapDays: [HeatmapDayPoint]
    let weekdaySuccess: [WeekdaySuccessPoint]
    let topHabits: [HabitStreakRankItem]
}
