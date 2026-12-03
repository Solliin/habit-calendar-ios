import Foundation

/// Параметры локального напоминания для привычки.
struct HabitReminder: Codable, Hashable, Sendable {
    var isEnabled: Bool
    var hour: Int
    var minute: Int

    init(isEnabled: Bool, hour: Int, minute: Int) {
        self.isEnabled = isEnabled
        self.hour = min(23, max(0, hour))
        self.minute = min(59, max(0, minute))
    }

    var formattedTime: String {
        String(format: "%02d:%02d", hour, minute)
    }
}
