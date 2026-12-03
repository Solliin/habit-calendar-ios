import Foundation

/// Расписание выполнения привычки.
enum HabitSchedule: Codable, Hashable, Sendable {
    case daily
    case weekdays(Set<Weekday>)
    case weeklyTarget(daysPerWeek: Int)

    func isScheduled(on weekday: Weekday) -> Bool {
        switch self {
        case .daily:
            return true
        case .weekdays(let days):
            return days.contains(weekday)
        case .weeklyTarget:
            return true
        }
    }

    var normalizedWeeklyTarget: Int? {
        guard case .weeklyTarget(let daysPerWeek) = self else { return nil }
        return min(7, max(1, daysPerWeek))
    }

    var summaryTitle: String {
        switch self {
        case .daily:
            return "Каждый день"
        case .weekdays(let days):
            let ordered = Weekday.mondayFirstOrder.filter { days.contains($0) }
            if ordered.count == 7 { return "Каждый день" }
            if ordered.isEmpty { return "Дни не выбраны" }
            return ordered.map(\.shortTitle).joined(separator: ", ")
        case .weeklyTarget(let daysPerWeek):
            let count = min(7, max(1, daysPerWeek))
            return "\(count) \(pluralDays(count)) в неделю"
        }
    }

    private func pluralDays(_ count: Int) -> String {
        switch count {
        case 1: return "раз"
        case 2, 3, 4: return "раза"
        default: return "раз"
        }
    }
}
