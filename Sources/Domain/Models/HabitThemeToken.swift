import Foundation

/// Идентификатор цветовой темы привычки (без зависимости от SwiftUI).
enum HabitThemeToken: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case amber
    case blue
    case violet
    case mint
    case coral
    case indigo

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .amber: return "Янтарный"
        case .blue: return "Синий"
        case .violet: return "Фиолетовый"
        case .mint: return "Мятный"
        case .coral: return "Коралловый"
        case .indigo: return "Индиго"
        }
    }
}
