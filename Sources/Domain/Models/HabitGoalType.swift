import Foundation

/// Тип цели привычки: бинарная (выполнено / не выполнено) или количественный счётчик.
enum HabitGoalType: Codable, Hashable, Sendable {
    case binary
    case counter(target: Int, unit: String)

    var targetValue: Int {
        switch self {
        case .binary:
            return 1
        case .counter(let target, _):
            return max(1, target)
        }
    }

    var unitTitle: String {
        switch self {
        case .binary:
            return ""
        case .counter(_, let unit):
            return unit
        }
    }

    var isCounter: Bool {
        if case .counter = self { return true }
        return false
    }

    func isCompleted(value: Int) -> Bool {
        value >= targetValue
    }

    func clampedProgress(value: Int) -> Double {
        let safeValue = max(0, value)
        return min(1.0, Double(safeValue) / Double(targetValue))
    }
}
