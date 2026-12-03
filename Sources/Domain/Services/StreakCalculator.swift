import Foundation

/// Расчёт текущей и лучшей серии с учётом расписания привычки.
struct StreakCalculator: Sendable {
    let calendarEngine: CalendarEngine

    init(calendarEngine: CalendarEngine = CalendarEngine()) {
        self.calendarEngine = calendarEngine
    }

    func calculate(
        habit: Habit,
        entriesByDay: [DayKey: Int],
        referenceDay: DayKey
    ) -> HabitStreakSummary {
        switch habit.schedule {
        case .daily, .weekdays:
            return calculateDailyOrWeekdayStreak(
                habit: habit,
                entriesByDay: entriesByDay,
                referenceDay: referenceDay
            )
        case .weeklyTarget(let daysPerWeek):
            return calculateWeeklyTargetStreak(
                habit: habit,
                daysPerWeek: min(7, max(1, daysPerWeek)),
                entriesByDay: entriesByDay,
                referenceDay: referenceDay
            )
        }
    }

    private func calculateDailyOrWeekdayStreak(
        habit: Habit,
        entriesByDay: [DayKey: Int],
        referenceDay: DayKey
    ) -> HabitStreakSummary {
        let earliestCompleted = entriesByDay
            .filter { dayKey, value in
                dayKey <= referenceDay
                    && habit.goalType.isCompleted(value: value)
                    && habit.schedule.isScheduled(on: calendarEngine.weekday(for: dayKey))
            }
            .map(\.key)
            .min()

        let startDay = min(habit.createdAt, earliestCompleted ?? habit.createdAt)
        guard startDay <= referenceDay else {
            return HabitStreakSummary(current: 0, best: 0, unit: .days)
        }

        var running = 0
        var best = 0
        var cursor = startDay

        while cursor <= referenceDay {
            let isScheduled = habit.schedule.isScheduled(on: calendarEngine.weekday(for: cursor))

            if isScheduled {
                let value = entriesByDay[cursor] ?? 0
                let completed = habit.goalType.isCompleted(value: value)
                if completed {
                    running += 1
                    best = max(best, running)
                } else if cursor < referenceDay {
                    running = 0
                }
            }

            let nextCursor = calendarEngine.addingDays(1, to: cursor)
            guard nextCursor > cursor else { break }
            cursor = nextCursor
        }

        return HabitStreakSummary(current: running, best: best, unit: .days)
    }

    private func calculateWeeklyTargetStreak(
        habit: Habit,
        daysPerWeek: Int,
        entriesByDay: [DayKey: Int],
        referenceDay: DayKey
    ) -> HabitStreakSummary {
        let earliestCompleted = entriesByDay
            .filter { $0.key <= referenceDay && habit.goalType.isCompleted(value: $0.value) }
            .map(\.key)
            .min()

        let startDay = min(habit.createdAt, earliestCompleted ?? habit.createdAt)
        let firstWeekStart = calendarEngine.startOfWeek(containing: startDay)
        let currentWeekStart = calendarEngine.startOfWeek(containing: referenceDay)

        guard firstWeekStart <= currentWeekStart else {
            return HabitStreakSummary(current: 0, best: 0, unit: .weeks)
        }

        var running = 0
        var best = 0
        var weekStart = firstWeekStart

        while weekStart <= currentWeekStart {
            var completedInWeek = 0
            for offset in 0..<7 {
                let day = calendarEngine.addingDays(offset, to: weekStart)
                guard day <= referenceDay else { break }
                if habit.goalType.isCompleted(value: entriesByDay[day] ?? 0) {
                    completedInWeek += 1
                }
            }

            if completedInWeek >= daysPerWeek {
                running += 1
                best = max(best, running)
            } else if weekStart < currentWeekStart {
                running = 0
            }

            let nextWeekStart = calendarEngine.addingDays(7, to: weekStart)
            guard nextWeekStart > weekStart else { break }
            weekStart = nextWeekStart
        }

        return HabitStreakSummary(current: running, best: best, unit: .weeks)
    }
}
