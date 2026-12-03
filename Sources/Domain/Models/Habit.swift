import Foundation

/// Чистая доменная сущность привычки без привязки к UI и хранилищу.
struct Habit: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var title: String
    var emoji: String
    var theme: HabitThemeToken
    var goalType: HabitGoalType
    var schedule: HabitSchedule
    var reminder: HabitReminder?
    var createdAt: DayKey
    var isArchived: Bool
    var sortOrder: Int

    init(
        id: UUID = UUID(),
        title: String,
        emoji: String,
        theme: HabitThemeToken,
        goalType: HabitGoalType = .binary,
        schedule: HabitSchedule = .daily,
        reminder: HabitReminder? = nil,
        createdAt: DayKey,
        isArchived: Bool = false,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.title = title
        self.emoji = emoji
        self.theme = theme
        self.goalType = goalType
        self.schedule = schedule
        self.reminder = reminder
        self.createdAt = createdAt
        self.isArchived = isArchived
        self.sortOrder = sortOrder
    }

    var displayTitle: String {
        let trimmedEmoji = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmoji.isEmpty else { return title }
        return "\(title) \(trimmedEmoji)"
    }
}
