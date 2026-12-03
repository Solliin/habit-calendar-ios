import Foundation
import SwiftData

/// Модель SwiftData для хранения привычки в виде примитивных колонок без Codable-блобов.
@Model
final class HabitRecord {
    var id: UUID
    var title: String
    var emoji: String
    var themeRaw: String
    var goalTypeKind: String
    var goalTarget: Int
    var goalUnit: String
    var scheduleKind: String
    var scheduleWeekdaysMask: Int
    var scheduleWeeklyTarget: Int
    var reminderEnabled: Bool
    var reminderHour: Int
    var reminderMinute: Int
    var createdAtInt: Int
    var isArchived: Bool
    var sortOrder: Int

    @Relationship(deleteRule: .cascade, inverse: \HabitEntryRecord.habit)
    var entries: [HabitEntryRecord] = []

    init(
        id: UUID = UUID(),
        title: String,
        emoji: String,
        themeRaw: String,
        goalTypeKind: String,
        goalTarget: Int,
        goalUnit: String,
        scheduleKind: String,
        scheduleWeekdaysMask: Int,
        scheduleWeeklyTarget: Int,
        reminderEnabled: Bool,
        reminderHour: Int,
        reminderMinute: Int,
        createdAtInt: Int,
        isArchived: Bool,
        sortOrder: Int
    ) {
        self.id = id
        self.title = title
        self.emoji = emoji
        self.themeRaw = themeRaw
        self.goalTypeKind = goalTypeKind
        self.goalTarget = goalTarget
        self.goalUnit = goalUnit
        self.scheduleKind = scheduleKind
        self.scheduleWeekdaysMask = scheduleWeekdaysMask
        self.scheduleWeeklyTarget = scheduleWeeklyTarget
        self.reminderEnabled = reminderEnabled
        self.reminderHour = reminderHour
        self.reminderMinute = reminderMinute
        self.createdAtInt = createdAtInt
        self.isArchived = isArchived
        self.sortOrder = sortOrder
    }
}
