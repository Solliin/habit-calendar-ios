import Foundation

/// Калькулятор общей статистики, тепловой карты за 12 недель, дней недели и рейтинга серий.
struct OverallStatsCalculator: Sendable {
    static let heatmapDayCount = 84

    let calendarEngine: CalendarEngine
    let streakCalculator: StreakCalculator
    let progressCalculator: ProgressCalculator

    init(calendarEngine: CalendarEngine = CalendarEngine()) {
        self.calendarEngine = calendarEngine
        self.streakCalculator = StreakCalculator(calendarEngine: calendarEngine)
        self.progressCalculator = ProgressCalculator(calendarEngine: calendarEngine)
    }

    func calculate(
        habits: [Habit],
        entriesByHabit: [UUID: [DayKey: Int]],
        referenceDay: DayKey,
        periodDays: Int
    ) -> OverallStatsSummary {
        let safePeriodDays = max(1, periodDays)
        let activeHabits = habits.filter { !$0.isArchived }

        let periodDayKeys = calendarEngine.trailingDays(
            endingAt: referenceDay,
            count: safePeriodDays
        )
        let heatmapDayKeys = calendarEngine.trailingDays(
            endingAt: referenceDay,
            count: Self.heatmapDayCount
        )

        var periodScheduledTotal = 0
        var periodCompletedScheduledTotal = 0
        var totalCompletedCheckIns = 0
        var perfectDaysCount = 0

        var weekdayScheduled: [Weekday: Int] = [:]
        var weekdayCompleted: [Weekday: Int] = [:]

        for dayKey in periodDayKeys {
            let dayMetrics = evaluateDay(
                dayKey: dayKey,
                activeHabits: activeHabits,
                entriesByHabit: entriesByHabit
            )

            periodScheduledTotal += dayMetrics.scheduledCount
            periodCompletedScheduledTotal += dayMetrics.completedScheduledCount
            totalCompletedCheckIns += dayMetrics.completedCount

            if dayMetrics.scheduledCount > 0 && dayMetrics.completedScheduledCount == dayMetrics.scheduledCount {
                perfectDaysCount += 1
            }

            weekdayScheduled[dayMetrics.weekday, default: 0] += dayMetrics.scheduledCount
            weekdayCompleted[dayMetrics.weekday, default: 0] += dayMetrics.completedScheduledCount
        }

        let overallCompletionPercent: Int
        if periodScheduledTotal > 0 {
            let ratio = Double(periodCompletedScheduledTotal) / Double(periodScheduledTotal)
            overallCompletionPercent = min(100, max(0, Int((ratio * 100.0).rounded())))
        } else if totalCompletedCheckIns > 0 {
            overallCompletionPercent = 100
        } else {
            overallCompletionPercent = 0
        }

        let heatmapDays: [HeatmapDayPoint] = heatmapDayKeys.map { dayKey in
            let dayMetrics = evaluateDay(
                dayKey: dayKey,
                activeHabits: activeHabits,
                entriesByHabit: entriesByHabit
            )

            let intensity: Double
            if dayMetrics.scheduledCount > 0 {
                intensity = min(1.0, Double(dayMetrics.completedCount) / Double(dayMetrics.scheduledCount))
            } else {
                intensity = dayMetrics.completedCount > 0 ? 1.0 : 0.0
            }

            return HeatmapDayPoint(
                dayKey: dayKey,
                completedCount: dayMetrics.completedCount,
                scheduledCount: dayMetrics.scheduledCount,
                intensity: intensity,
                isToday: dayKey == referenceDay
            )
        }

        let weekdaySuccess: [WeekdaySuccessPoint] = Weekday.mondayFirstOrder.map { weekday in
            let scheduled = weekdayScheduled[weekday] ?? 0
            let completed = weekdayCompleted[weekday] ?? 0
            let rate: Double
            if scheduled > 0 {
                rate = min(1.0, max(0.0, Double(completed) / Double(scheduled)))
            } else {
                rate = 0.0
            }
            return WeekdaySuccessPoint(
                weekday: weekday,
                completedCount: completed,
                scheduledCount: scheduled,
                rate: rate
            )
        }

        let topHabits: [HabitStreakRankItem] = activeHabits
            .map { habit in
                let habitEntries = entriesByHabit[habit.id] ?? [:]
                let streakSummary = streakCalculator.calculate(
                    habit: habit,
                    entriesByDay: habitEntries,
                    referenceDay: referenceDay
                )
                let monthSummary = progressCalculator.monthSummary(
                    habit: habit,
                    year: referenceDay.year,
                    month: referenceDay.month,
                    entriesByDay: habitEntries,
                    referenceDay: referenceDay
                )
                return HabitStreakRankItem(
                    habit: habit,
                    streakSummary: streakSummary,
                    completionPercent: monthSummary.completionPercent
                )
            }
            .sorted { lhs, rhs in
                if lhs.streakSummary.comparableDays != rhs.streakSummary.comparableDays {
                    return lhs.streakSummary.comparableDays > rhs.streakSummary.comparableDays
                }
                if lhs.completionPercent != rhs.completionPercent {
                    return lhs.completionPercent > rhs.completionPercent
                }
                if lhs.streakSummary.best != rhs.streakSummary.best {
                    return lhs.streakSummary.best > rhs.streakSummary.best
                }
                if lhs.habit.sortOrder != rhs.habit.sortOrder {
                    return lhs.habit.sortOrder < rhs.habit.sortOrder
                }
                return lhs.habit.id.uuidString < rhs.habit.id.uuidString
            }

        return OverallStatsSummary(
            periodDays: safePeriodDays,
            overallCompletionPercent: overallCompletionPercent,
            totalCompletedCheckIns: totalCompletedCheckIns,
            perfectDaysCount: perfectDaysCount,
            heatmapDays: heatmapDays,
            weekdaySuccess: weekdaySuccess,
            topHabits: topHabits
        )
    }

    // MARK: - Helpers

    private struct DayEvaluation {
        let weekday: Weekday
        let scheduledCount: Int
        let completedCount: Int
        let completedScheduledCount: Int
    }

    private func evaluateDay(
        dayKey: DayKey,
        activeHabits: [Habit],
        entriesByHabit: [UUID: [DayKey: Int]]
    ) -> DayEvaluation {
        let weekday = calendarEngine.weekday(for: dayKey)
        var scheduledCount = 0
        var completedCount = 0
        var completedScheduledCount = 0

        for habit in activeHabits {
            let value = max(0, entriesByHabit[habit.id]?[dayKey] ?? 0)
            let isCompleted = habit.goalType.isCompleted(value: value)

            // Дни до создания привычки игнорируются, если в этот день не было ранней отметки выполнения.
            guard dayKey >= habit.createdAt || isCompleted else {
                continue
            }

            let isScheduled = habit.schedule.isScheduled(on: weekday)
            if isScheduled {
                scheduledCount += 1
                if isCompleted {
                    completedScheduledCount += 1
                }
            }
            if isCompleted {
                completedCount += 1
            }
        }

        return DayEvaluation(
            weekday: weekday,
            scheduledCount: scheduledCount,
            completedCount: completedCount,
            completedScheduledCount: completedScheduledCount
        )
    }
}
