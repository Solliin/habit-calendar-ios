import Foundation

/// Общие текстовые форматтеры для карточек, детального экрана и статистики.
enum HabitFormatting {
    static func streakText(for summary: HabitStreakSummary) -> String {
        switch summary.unit {
        case .days:
            return "\(summary.current) \(pluralDays(summary.current)) подряд"
        case .weeks:
            return "\(summary.current) \(pluralWeeks(summary.current)) подряд"
        }
    }

    static func streakUnitMultilineLabel(for unit: StreakUnit) -> String {
        switch unit {
        case .days:
            return "Дней\nподряд"
        case .weeks:
            return "Недель\nподряд"
        }
    }

    static func monthFractionText(for summary: HabitMonthSummary) -> String {
        if summary.scheduledCount > 0 && summary.completedCount > summary.scheduledCount {
            return "выполнено \(summary.completedCount) (цель \(summary.scheduledCount)) за месяц"
        }
        return "\(summary.completedCount) из \(summary.scheduledCount) за месяц"
    }

    static func monthSummarySentence(for summary: HabitMonthSummary) -> String {
        if summary.scheduledCount > 0 && summary.completedCount > summary.scheduledCount {
            return "Завершено на \(summary.completionPercent)% за месяц (выполнено \(summary.completedCount), цель \(summary.scheduledCount))"
        }
        return "Завершено на \(summary.completionPercent)% за месяц (\(summary.completedCount) из \(summary.scheduledCount))"
    }

    static func dayHeaderLabel(
        for dayKey: DayKey,
        today: DayKey,
        calendarEngine: CalendarEngine
    ) -> String {
        if dayKey == today {
            return "Сегодня"
        }
        if dayKey == calendarEngine.addingDays(-1, to: today) {
            return "Вчера"
        }
        return calendarEngine.dayMonthTitle(for: dayKey)
    }

    static func counterProgressText(value: Int, goalType: HabitGoalType) -> String? {
        guard case .counter(let target, let unit) = goalType else { return nil }
        let safeValue = max(0, value)
        let safeTarget = max(1, target)
        let trimmedUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedUnit.isEmpty {
            return "\(safeValue) / \(safeTarget)"
        }
        return "\(safeValue) / \(safeTarget) \(trimmedUnit)"
    }

    static func pluralDays(_ count: Int) -> String {
        pluralRu(count, one: "день", few: "дня", many: "дней")
    }

    static func pluralWeeks(_ count: Int) -> String {
        pluralRu(count, one: "неделя", few: "недели", many: "недель")
    }

    static func pluralRu(_ count: Int, one: String, few: String, many: String) -> String {
        let absCount = abs(count) % 100
        if (11...14).contains(absCount) {
            return many
        }
        switch absCount % 10 {
        case 1: return one
        case 2, 3, 4: return few
        default: return many
        }
    }
}
