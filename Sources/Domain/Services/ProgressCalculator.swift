import Foundation

/// Расчёт недельной ленты и месячной статистики привычки.
struct ProgressCalculator: Sendable {
    let calendarEngine: CalendarEngine

    init(calendarEngine: CalendarEngine = CalendarEngine()) {
        self.calendarEngine = calendarEngine
    }

    func weekStrip(
        habit: Habit,
        entriesByDay: [DayKey: Int],
        referenceDay: DayKey,
        length: Int = 7
    ) -> [HabitWeekDayState] {
        let target = habit.goalType.targetValue
        return calendarEngine.trailingDays(endingAt: referenceDay, count: length).map { dayKey in
            let weekday = calendarEngine.weekday(for: dayKey)
            let value = max(0, entriesByDay[dayKey] ?? 0)
            return HabitWeekDayState(
                dayKey: dayKey,
                weekday: weekday,
                dayNumberText: String(format: "%02d", dayKey.day),
                value: value,
                targetValue: target,
                isScheduled: habit.schedule.isScheduled(on: weekday),
                isCompleted: habit.goalType.isCompleted(value: value),
                isToday: dayKey == referenceDay
            )
        }
    }

    func monthSummary(
        habit: Habit,
        year: Int,
        month: Int,
        entriesByDay: [DayKey: Int],
        referenceDay: DayKey
    ) -> HabitMonthSummary {
        let target = habit.goalType.targetValue
        let monthKeys = calendarEngine.monthDays(year: year, month: month)
        let leadingSlots = calendarEngine.leadingEmptySlots(year: year, month: month)

        let days: [HabitMonthDayState] = monthKeys.map { dayKey in
            let weekday = calendarEngine.weekday(for: dayKey)
            let value = max(0, entriesByDay[dayKey] ?? 0)
            return HabitMonthDayState(
                dayKey: dayKey,
                dayNumber: dayKey.day,
                label: String(format: "%02d", dayKey.day),
                value: value,
                targetValue: target,
                isScheduled: habit.schedule.isScheduled(on: weekday),
                isCompleted: habit.goalType.isCompleted(value: value),
                isToday: dayKey == referenceDay,
                isFuture: dayKey > referenceDay
            )
        }

        let (completedCount, scheduledCount) = computeMonthTotals(
            habit: habit,
            monthKeys: monthKeys,
            entriesByDay: entriesByDay,
            referenceDay: referenceDay
        )

        let percent: Int
        if scheduledCount == 0 {
            percent = completedCount > 0 ? 100 : 0
        } else {
            percent = min(100, Int((Double(completedCount) / Double(scheduledCount) * 100.0).rounded()))
        }

        return HabitMonthSummary(
            year: year,
            month: month,
            completedCount: completedCount,
            scheduledCount: scheduledCount,
            completionPercent: percent,
            leadingEmptySlots: leadingSlots,
            days: days
        )
    }

    private func computeMonthTotals(
        habit: Habit,
        monthKeys: [DayKey],
        entriesByDay: [DayKey: Int],
        referenceDay: DayKey
    ) -> (completed: Int, scheduled: Int) {
        guard let firstDay = monthKeys.first,
              let lastDay = monthKeys.last,
              firstDay <= referenceDay else {
            return (0, 0)
        }

        let periodEnd = min(lastDay, referenceDay)
        let earliestEntry = entriesByDay.keys
            .filter {
                $0 >= firstDay
                    && $0 <= periodEnd
                    && habit.goalType.isCompleted(value: entriesByDay[$0] ?? 0)
            }
            .min()

        let baseStart = max(firstDay, habit.createdAt)
        let trackableStart = earliestEntry.map { min(baseStart, $0) } ?? baseStart

        guard trackableStart <= periodEnd else {
            return (0, 0)
        }

        let trackableDays = monthKeys.filter { $0 >= trackableStart && $0 <= periodEnd }

        switch habit.schedule {
        case .daily, .weekdays:
            let scheduledDays = trackableDays.filter {
                habit.schedule.isScheduled(on: calendarEngine.weekday(for: $0))
            }
            let completedOnScheduled = scheduledDays.filter {
                habit.goalType.isCompleted(value: entriesByDay[$0] ?? 0)
            }.count
            return (completedOnScheduled, scheduledDays.count)

        case .weeklyTarget(let daysPerWeek):
            let weeklyCap = min(7, max(1, daysPerWeek))
            let completedTotal = trackableDays.filter {
                habit.goalType.isCompleted(value: entriesByDay[$0] ?? 0)
            }.count
            let expectedTotal = expectedWeeklyTargetCount(
                in: trackableDays,
                weeklyTarget: weeklyCap
            )
            return (completedTotal, expectedTotal)
        }
    }

    private func expectedWeeklyTargetCount(in days: [DayKey], weeklyTarget: Int) -> Int {
        guard !days.isEmpty else { return 0 }
        var daysPerWeekBucket: [DayKey: Int] = [:]
        for day in days {
            let weekStart = calendarEngine.startOfWeek(containing: day)
            daysPerWeekBucket[weekStart, default: 0] += 1
        }
        return daysPerWeekBucket.values.reduce(0) { partial, overlapDays in
            partial + min(overlapDays, weeklyTarget)
        }
    }
}
