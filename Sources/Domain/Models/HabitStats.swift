import Foundation

/// Состояние одного дня на 7-дневной ленте карточки привычки.
struct HabitWeekDayState: Identifiable, Hashable, Sendable {
    let dayKey: DayKey
    let weekday: Weekday
    let dayNumberText: String
    let value: Int
    let targetValue: Int
    let isScheduled: Bool
    let isCompleted: Bool
    let isToday: Bool

    var id: DayKey { dayKey }

    var progress: Double {
        let safeTarget = max(1, targetValue)
        return min(1.0, Double(max(0, value)) / Double(safeTarget))
    }
}

/// Состояние одного дня в месячной сетке календаря.
struct HabitMonthDayState: Identifiable, Hashable, Sendable {
    let dayKey: DayKey
    let dayNumber: Int
    let label: String
    let value: Int
    let targetValue: Int
    let isScheduled: Bool
    let isCompleted: Bool
    let isToday: Bool
    let isFuture: Bool

    var id: DayKey { dayKey }

    var progress: Double {
        let safeTarget = max(1, targetValue)
        return min(1.0, Double(max(0, value)) / Double(safeTarget))
    }
}

enum StreakUnit: Hashable, Sendable {
    case days
    case weeks
}

/// Сводка по текущей и лучшей сериям привычки.
struct HabitStreakSummary: Hashable, Sendable {
    let current: Int
    let best: Int
    let unit: StreakUnit

    /// Нормализованное значение текущей серии в днях для корректного сравнения дневных и недельных привычек.
    var comparableDays: Int {
        switch unit {
        case .days: return current
        case .weeks: return current * 7
        }
    }
}

/// Сводка выполнения привычки за выбранный месяц.
struct HabitMonthSummary: Hashable, Sendable {
    let year: Int
    let month: Int
    let completedCount: Int
    let scheduledCount: Int
    let completionPercent: Int
    let leadingEmptySlots: Int
    let days: [HabitMonthDayState]
}
