import Foundation

/// Построитель аналитического среза и локального ИИ-отчёта без зависимости от UI и сети.
struct AIAnalyticsPayloadBuilder: Sendable {
    let calendarEngine: CalendarEngine
    let streakCalculator: StreakCalculator

    init(calendarEngine: CalendarEngine = CalendarEngine()) {
        self.calendarEngine = calendarEngine
        self.streakCalculator = StreakCalculator(calendarEngine: calendarEngine)
    }

    func buildPayload(
        habits: [Habit],
        entriesByHabit: [UUID: [DayKey: Int]],
        referenceDay: DayKey
    ) -> AIAnalyticsPayload {
        let activeHabits = habits.filter { !$0.isArchived }
        let window30 = calendarEngine.trailingDays(endingAt: referenceDay, count: 30)
        let window7 = calendarEngine.trailingDays(endingAt: referenceDay, count: 7)

        let effectiveStarts = Dictionary(uniqueKeysWithValues: activeHabits.map { habit in
            let habitEntries = entriesByHabit[habit.id] ?? [:]
            return (habit.id, effectiveStartDay(for: habit, entriesByDay: habitEntries, referenceDay: referenceDay))
        })

        let overall30 = evaluateOverallWindow(
            days: window30,
            activeHabits: activeHabits,
            entriesByHabit: entriesByHabit,
            effectiveStarts: effectiveStarts
        )
        let overall7 = evaluateOverallWindow(
            days: window7,
            activeHabits: activeHabits,
            entriesByHabit: entriesByHabit,
            effectiveStarts: effectiveStarts
        )

        let habitSnapshots = activeHabits.map { habit in
            let habitEntries = entriesByHabit[habit.id] ?? [:]
            let startDay = effectiveStarts[habit.id] ?? habit.createdAt
            let percent30 = completionPercent(
                for: habit,
                days: window30,
                entriesByDay: habitEntries,
                effectiveStart: startDay
            ).percent
            let percent7 = completionPercent(
                for: habit,
                days: window7,
                entriesByDay: habitEntries,
                effectiveStart: startDay
            ).percent
            let streak = streakCalculator.calculate(
                habit: habit,
                entriesByDay: habitEntries,
                referenceDay: referenceDay
            )
            return AIAnalyticsHabitSnapshot(
                title: habit.title,
                emoji: habit.emoji,
                last30DaysPercent: percent30,
                last7DaysPercent: percent7,
                currentStreakDays: streak.comparableDays
            )
        }

        let weekdaySnapshots = buildWeekdaySnapshots(
            days: window30,
            activeHabits: activeHabits,
            entriesByHabit: entriesByHabit,
            effectiveStarts: effectiveStarts
        )

        let correlations = computeCorrelations(
            days: window30,
            activeHabits: activeHabits,
            entriesByHabit: entriesByHabit,
            effectiveStarts: effectiveStarts
        )

        let slipRisk = detectSlipRisk(from: weekdaySnapshots)

        let rhythmScore: Int
        if overall30.scheduled == 0 && overall7.scheduled == 0 {
            rhythmScore = 0
        } else {
            let weighted = Double(overall30.percent) * 0.55 + Double(overall7.percent) * 0.45
            rhythmScore = min(100, max(0, Int(weighted.rounded())))
        }

        return AIAnalyticsPayload(
            referenceDay: referenceDay,
            activeHabitsCount: activeHabits.count,
            overall30DaysPercent: overall30.percent,
            overall7DaysPercent: overall7.percent,
            rhythmScore: rhythmScore,
            habitSnapshots: habitSnapshots,
            weekdaySnapshots: weekdaySnapshots,
            correlations: correlations,
            slipRisk: slipRisk
        )
    }

    func buildOnDeviceReport(
        from payload: AIAnalyticsPayload,
        now: Date = Date()
    ) -> AIWeeklyReport {
        let headline = makeHeadline(for: payload)
        let summaryText = makeSummaryText(for: payload)
        let actionTip = makeActionTip(for: payload)

        return AIWeeklyReport(
            generatedAt: now,
            rhythmScore: payload.rhythmScore,
            headline: headline,
            summaryText: summaryText,
            correlations: payload.correlations,
            slipRisk: payload.slipRisk,
            actionTip: actionTip,
            isCloudGenerated: false
        )
    }

    // MARK: - Private Calculation Helpers

    private func effectiveStartDay(
        for habit: Habit,
        entriesByDay: [DayKey: Int],
        referenceDay: DayKey
    ) -> DayKey {
        let earliestCompleted = entriesByDay
            .filter { dayKey, value in
                dayKey <= referenceDay && habit.goalType.isCompleted(value: value)
            }
            .map(\.key)
            .min()

        return min(habit.createdAt, earliestCompleted ?? habit.createdAt)
    }

    private func isEligible(
        habit: Habit,
        on dayKey: DayKey,
        weekday: Weekday,
        effectiveStart: DayKey
    ) -> Bool {
        guard dayKey >= effectiveStart else { return false }
        return habit.schedule.isScheduled(on: weekday)
    }

    private func isCompleted(
        habit: Habit,
        on dayKey: DayKey,
        entriesByDay: [DayKey: Int]
    ) -> Bool {
        let value = max(0, entriesByDay[dayKey] ?? 0)
        return habit.goalType.isCompleted(value: value)
    }

    private func completionPercent(
        for habit: Habit,
        days: [DayKey],
        entriesByDay: [DayKey: Int],
        effectiveStart: DayKey
    ) -> (completed: Int, scheduled: Int, percent: Int) {
        var scheduled = 0
        var completed = 0

        for dayKey in days {
            let weekday = calendarEngine.weekday(for: dayKey)
            guard isEligible(habit: habit, on: dayKey, weekday: weekday, effectiveStart: effectiveStart) else {
                continue
            }
            scheduled += 1
            if isCompleted(habit: habit, on: dayKey, entriesByDay: entriesByDay) {
                completed += 1
            }
        }

        let percent = roundedPercent(completed: completed, scheduled: scheduled)
        return (completed, scheduled, percent)
    }

    private func evaluateOverallWindow(
        days: [DayKey],
        activeHabits: [Habit],
        entriesByHabit: [UUID: [DayKey: Int]],
        effectiveStarts: [UUID: DayKey]
    ) -> (completed: Int, scheduled: Int, percent: Int) {
        var totalScheduled = 0
        var totalCompleted = 0

        for dayKey in days {
            let weekday = calendarEngine.weekday(for: dayKey)
            for habit in activeHabits {
                let startDay = effectiveStarts[habit.id] ?? habit.createdAt
                guard isEligible(habit: habit, on: dayKey, weekday: weekday, effectiveStart: startDay) else {
                    continue
                }
                totalScheduled += 1
                let habitEntries = entriesByHabit[habit.id] ?? [:]
                if isCompleted(habit: habit, on: dayKey, entriesByDay: habitEntries) {
                    totalCompleted += 1
                }
            }
        }

        let percent = roundedPercent(completed: totalCompleted, scheduled: totalScheduled)
        return (totalCompleted, totalScheduled, percent)
    }

    private func buildWeekdaySnapshots(
        days: [DayKey],
        activeHabits: [Habit],
        entriesByHabit: [UUID: [DayKey: Int]],
        effectiveStarts: [UUID: DayKey]
    ) -> [AIAnalyticsWeekdaySnapshot] {
        var scheduledByWeekday: [Weekday: Int] = [:]
        var completedByWeekday: [Weekday: Int] = [:]

        for dayKey in days {
            let weekday = calendarEngine.weekday(for: dayKey)
            for habit in activeHabits {
                let startDay = effectiveStarts[habit.id] ?? habit.createdAt
                guard isEligible(habit: habit, on: dayKey, weekday: weekday, effectiveStart: startDay) else {
                    continue
                }
                scheduledByWeekday[weekday, default: 0] += 1
                let habitEntries = entriesByHabit[habit.id] ?? [:]
                if isCompleted(habit: habit, on: dayKey, entriesByDay: habitEntries) {
                    completedByWeekday[weekday, default: 0] += 1
                }
            }
        }

        return Weekday.mondayFirstOrder.map { weekday in
            let scheduled = scheduledByWeekday[weekday] ?? 0
            let completed = completedByWeekday[weekday] ?? 0
            let percent = roundedPercent(completed: completed, scheduled: scheduled)
            return AIAnalyticsWeekdaySnapshot(
                weekday: weekday,
                scheduledCount: scheduled,
                completedCount: completed,
                completionPercent: percent
            )
        }
    }

    private func computeCorrelations(
        days: [DayKey],
        activeHabits: [Habit],
        entriesByHabit: [UUID: [DayKey: Int]],
        effectiveStarts: [UUID: DayKey]
    ) -> [HabitCorrelation] {
        guard activeHabits.count >= 2 else { return [] }

        let dayWeekdays = days.map { ($0, calendarEngine.weekday(for: $0)) }
        var discovered: [HabitCorrelation] = []

        for trigger in activeHabits {
            let triggerStart = effectiveStarts[trigger.id] ?? trigger.createdAt
            let triggerEntries = entriesByHabit[trigger.id] ?? [:]

            for target in activeHabits where target.id != trigger.id {
                let targetStart = effectiveStarts[target.id] ?? target.createdAt
                let targetEntries = entriesByHabit[target.id] ?? [:]

                var withDays: [DayKey] = []
                var withoutDays: [DayKey] = []

                for (dayKey, weekday) in dayWeekdays {
                    guard isEligible(habit: trigger, on: dayKey, weekday: weekday, effectiveStart: triggerStart),
                          isEligible(habit: target, on: dayKey, weekday: weekday, effectiveStart: targetStart) else {
                        continue
                    }
                    if isCompleted(habit: trigger, on: dayKey, entriesByDay: triggerEntries) {
                        withDays.append(dayKey)
                    } else {
                        withoutDays.append(dayKey)
                    }
                }

                guard withDays.count >= 4, withoutDays.count >= 4 else {
                    continue
                }

                let targetWithCount = withDays.filter {
                    isCompleted(habit: target, on: $0, entriesByDay: targetEntries)
                }.count
                let targetWithoutCount = withoutDays.filter {
                    isCompleted(habit: target, on: $0, entriesByDay: targetEntries)
                }.count

                let rateWith = Double(targetWithCount) / Double(withDays.count)
                let rateWithout = Double(targetWithoutCount) / Double(withoutDays.count)

                guard rateWith - rateWithout >= 0.18, rateWith >= 0.5 else {
                    continue
                }

                let rawMultiplier = min(4.9, max(1.2, rateWith / max(0.15, rateWithout)))
                let roundedMultiplier = (rawMultiplier * 10.0).rounded() / 10.0

                discovered.append(
                    HabitCorrelation(
                        triggerTitle: trigger.title,
                        triggerEmoji: trigger.emoji,
                        targetTitle: target.title,
                        targetEmoji: target.emoji,
                        multiplier: roundedMultiplier,
                        withTriggerPercent: min(100, max(0, Int((rateWith * 100.0).rounded()))),
                        withoutTriggerPercent: min(100, max(0, Int((rateWithout * 100.0).rounded())))
                    )
                )
            }
        }

        return Array(
            discovered
                .sorted { lhs, rhs in
                    if lhs.multiplier != rhs.multiplier {
                        return lhs.multiplier > rhs.multiplier
                    }
                    let lhsDelta = lhs.withTriggerPercent - lhs.withoutTriggerPercent
                    let rhsDelta = rhs.withTriggerPercent - rhs.withoutTriggerPercent
                    if lhsDelta != rhsDelta {
                        return lhsDelta > rhsDelta
                    }
                    if lhs.triggerTitle != rhs.triggerTitle {
                        return lhs.triggerTitle < rhs.triggerTitle
                    }
                    return lhs.targetTitle < rhs.targetTitle
                }
                .prefix(3)
        )
    }

    private func detectSlipRisk(from weekdaySnapshots: [AIAnalyticsWeekdaySnapshot]) -> SlipRiskAlert? {
        let candidates = weekdaySnapshots.filter {
            $0.scheduledCount >= 2 && $0.completionPercent < 75
        }
        guard let weakest = candidates.min(by: { lhs, rhs in
            if lhs.completionPercent != rhs.completionPercent {
                return lhs.completionPercent < rhs.completionPercent
            }
            return lhs.scheduledCount > rhs.scheduledCount
        }) else {
            return nil
        }

        return SlipRiskAlert(
            weekday: weakest.weekday,
            completionPercent: weakest.completionPercent,
            badgeText: "\(weakest.weekday.shortTitle) · риск срыва",
            explanation: "По статистике в \(weakest.weekday.shortTitle) выполнение снижается до \(weakest.completionPercent)%."
        )
    }

    private func roundedPercent(completed: Int, scheduled: Int) -> Int {
        guard scheduled > 0 else { return 0 }
        let ratio = Double(completed) / Double(scheduled)
        return min(100, max(0, Int((ratio * 100.0).rounded())))
    }

    // MARK: - On-Device Report Text Builders

    private func makeHeadline(for payload: AIAnalyticsPayload) -> String {
        guard payload.activeHabitsCount > 0 else {
            return "Добавьте первую привычку для анализа ритма"
        }
        switch payload.rhythmScore {
        case 85...:
            return "Устойчивый и спокойный ритм недели"
        case 65..<85:
            return "Хороший темп — ключевые опоры работают"
        case 40..<65:
            return "Мягко выравниваем недельный ритм"
        default:
            return "Фокус на самом важном без перегруза"
        }
    }

    private func makeSummaryText(for payload: AIAnalyticsPayload) -> String {
        guard payload.activeHabitsCount > 0 else {
            return "Отмечайте привычки хотя бы несколько дней, чтобы увидеть связки между ними и прогноз риска срыва."
        }

        let base = "Ваш индекс ритма — \(payload.rhythmScore) из 100 (за 7 дней: \(payload.overall7DaysPercent)%, за 30 дней: \(payload.overall30DaysPercent)%)."

        if let top = payload.correlations.first {
            let formattedMultiplier = String(format: "%.1f", top.multiplier)
            return "\(base) В дни с \(top.triggerTitle) привычка «\(top.targetTitle)» выполняется в \(formattedMultiplier)× чаще."
        }

        if payload.overall7DaysPercent > payload.overall30DaysPercent {
            return "\(base) За последнюю неделю динамика заметно выше месячной — связки постепенно закрепляются."
        }

        return "\(base) Стабильные небольшие шаги в одни и те же часы уже формируют устойчивый паттерн."
    }

    private func makeActionTip(for payload: AIAnalyticsPayload) -> String {
        guard payload.activeHabitsCount > 0 else {
            return "Начните с 1–2 простых ежедневных привычек и отмечайте их в одно и то же время."
        }

        if let risk = payload.slipRisk {
            return "В \(risk.weekday.shortTitle) заранее упростите цель до 5 минут и привяжите её к утреннему триггеру, чтобы не терять серию."
        }

        if payload.overall7DaysPercent + 8 < payload.overall30DaysPercent {
            return "За последние 7 дней темп чуть снизился: выберите одну главную привычку на завтра и закройте её в первой половине дня."
        }

        if let top = payload.correlations.first {
            return "Объедините «\(top.triggerTitle)» и «\(top.targetTitle)» в одну короткую связку, чтобы удерживать серию без лишнего усилия."
        }

        return "Берегите привычное время выполнения: спокойное постоянство важнее редких рывков."
    }
}
