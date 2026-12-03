import Foundation

/// Двусторонний маппер между доменными сущностями и моделями хранения SwiftData.
enum HabitMapper {
    private enum GoalKind {
        static let binary = "binary"
        static let counter = "counter"
    }

    private enum ScheduleKind {
        static let daily = "daily"
        static let weekdays = "weekdays"
        static let weeklyTarget = "weeklyTarget"
    }

    private static let fallbackDayKey = DayKey(year: 2026, month: 1, day: 1)

    static func makeRecord(from habit: Habit) -> HabitRecord {
        let record = HabitRecord(
            id: habit.id,
            title: habit.title,
            emoji: habit.emoji,
            themeRaw: habit.theme.rawValue,
            goalTypeKind: GoalKind.binary,
            goalTarget: 1,
            goalUnit: "",
            scheduleKind: ScheduleKind.daily,
            scheduleWeekdaysMask: 0,
            scheduleWeeklyTarget: 0,
            reminderEnabled: false,
            reminderHour: 0,
            reminderMinute: 0,
            createdAtInt: habit.createdAt.compactInt,
            isArchived: habit.isArchived,
            sortOrder: habit.sortOrder
        )
        update(record, from: habit)
        return record
    }

    static func update(_ record: HabitRecord, from habit: Habit) {
        record.title = habit.title
        record.emoji = habit.emoji
        record.themeRaw = habit.theme.rawValue

        switch habit.goalType {
        case .binary:
            record.goalTypeKind = GoalKind.binary
            record.goalTarget = 1
            record.goalUnit = ""
        case .counter(let target, let unit):
            record.goalTypeKind = GoalKind.counter
            record.goalTarget = max(1, target)
            record.goalUnit = unit
        }

        switch habit.schedule {
        case .daily:
            record.scheduleKind = ScheduleKind.daily
            record.scheduleWeekdaysMask = 0
            record.scheduleWeeklyTarget = 0
        case .weekdays(let days):
            record.scheduleKind = ScheduleKind.weekdays
            record.scheduleWeekdaysMask = encodeWeekdays(days)
            record.scheduleWeeklyTarget = 0
        case .weeklyTarget(let daysPerWeek):
            record.scheduleKind = ScheduleKind.weeklyTarget
            record.scheduleWeekdaysMask = 0
            record.scheduleWeeklyTarget = min(7, max(1, daysPerWeek))
        }

        if let reminder = habit.reminder {
            record.reminderEnabled = reminder.isEnabled
            record.reminderHour = min(23, max(0, reminder.hour))
            record.reminderMinute = min(59, max(0, reminder.minute))
        } else {
            record.reminderEnabled = false
            record.reminderHour = 0
            record.reminderMinute = 0
        }

        record.createdAtInt = habit.createdAt.compactInt
        record.isArchived = habit.isArchived
        record.sortOrder = habit.sortOrder
    }

    static func toDomain(_ record: HabitRecord) -> Habit {
        let theme = HabitThemeToken(rawValue: record.themeRaw) ?? .amber

        let goalType: HabitGoalType
        if record.goalTypeKind == GoalKind.counter {
            goalType = .counter(target: max(1, record.goalTarget), unit: record.goalUnit)
        } else {
            goalType = .binary
        }

        let schedule: HabitSchedule
        switch record.scheduleKind {
        case ScheduleKind.weekdays:
            schedule = .weekdays(decodeWeekdays(record.scheduleWeekdaysMask))
        case ScheduleKind.weeklyTarget:
            schedule = .weeklyTarget(daysPerWeek: min(7, max(1, record.scheduleWeeklyTarget)))
        default:
            schedule = .daily
        }

        let reminder: HabitReminder?
        if record.reminderEnabled {
            reminder = HabitReminder(
                isEnabled: true,
                hour: record.reminderHour,
                minute: record.reminderMinute
            )
        } else {
            reminder = nil
        }

        let createdAt = DayKey.from(compactInt: record.createdAtInt) ?? fallbackDayKey

        return Habit(
            id: record.id,
            title: record.title,
            emoji: record.emoji,
            theme: theme,
            goalType: goalType,
            schedule: schedule,
            reminder: reminder,
            createdAt: createdAt,
            isArchived: record.isArchived,
            sortOrder: record.sortOrder
        )
    }

    static func makeEntryRecord(from entry: HabitEntry, habit: HabitRecord? = nil) -> HabitEntryRecord {
        HabitEntryRecord(
            id: entry.id,
            dayInt: entry.dayKey.compactInt,
            value: max(0, entry.value),
            habit: habit
        )
    }

    static func toDomain(_ record: HabitEntryRecord) -> HabitEntry? {
        guard record.value > 0,
              let habitID = record.habit?.id,
              let dayKey = DayKey.from(compactInt: record.dayInt) else {
            return nil
        }

        return HabitEntry(
            id: record.id,
            habitID: habitID,
            dayKey: dayKey,
            value: record.value
        )
    }

    static func encodeWeekdays(_ weekdays: Set<Weekday>) -> Int {
        weekdays.reduce(0) { mask, weekday in
            mask | (1 << weekday.rawValue)
        }
    }

    static func decodeWeekdays(_ mask: Int) -> Set<Weekday> {
        Set(Weekday.allCases.filter { (mask & (1 << $0.rawValue)) != 0 })
    }
}
