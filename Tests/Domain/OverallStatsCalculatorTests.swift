import XCTest
@testable import HabitCalendar

final class OverallStatsCalculatorTests: XCTestCase {
    private var engine: CalendarEngine!
    private var calculator: OverallStatsCalculator!

    override func setUp() {
        super.setUp()
        let utc = TimeZone(secondsFromGMT: 0)!
        engine = CalendarEngine(
            calendar: CalendarEngine.makeDefaultCalendar(timeZone: utc, locale: Locale(identifier: "ru_RU"))
        )
        calculator = OverallStatsCalculator(calendarEngine: engine)
    }

    func testEmptyAndArchivedOnlyHabitsReturnZeroSummaryAnd84EmptyHeatmapDays() {
        let ref = DayKey(year: 2026, month: 10, day: 25)

        let emptySummary = calculator.calculate(
            habits: [],
            entriesByHabit: [:],
            referenceDay: ref,
            periodDays: StatsPeriod.month.rawValue
        )

        XCTAssertEqual(emptySummary.periodDays, 30)
        XCTAssertEqual(emptySummary.overallCompletionPercent, 0)
        XCTAssertEqual(emptySummary.totalCompletedCheckIns, 0)
        XCTAssertEqual(emptySummary.perfectDaysCount, 0)
        XCTAssertEqual(emptySummary.heatmapDays.count, 84)
        XCTAssertEqual(emptySummary.heatmapDays.last?.dayKey, ref)
        XCTAssertEqual(emptySummary.heatmapDays.last?.isToday, true)
        XCTAssertEqual(emptySummary.heatmapDays.filter(\.isToday).count, 1)
        XCTAssertTrue(emptySummary.heatmapDays.allSatisfy { $0.intensity == 0 && $0.completedCount == 0 && $0.scheduledCount == 0 })
        XCTAssertEqual(emptySummary.weekdaySuccess.map(\.weekday), Weekday.mondayFirstOrder)
        XCTAssertTrue(emptySummary.weekdaySuccess.allSatisfy { $0.rate == 0 && $0.completedCount == 0 && $0.scheduledCount == 0 })
        XCTAssertTrue(emptySummary.topHabits.isEmpty)

        // Архивные привычки и их отметки должны полностью игнорироваться.
        let archived = Habit(
            title: "Архивная",
            emoji: "📦",
            theme: .indigo,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 9, day: 1),
            isArchived: true
        )
        let archivedSummary = calculator.calculate(
            habits: [archived],
            entriesByHabit: [archived.id: [ref: 1]],
            referenceDay: ref,
            periodDays: StatsPeriod.week.rawValue
        )

        XCTAssertEqual(archivedSummary.periodDays, 7)
        XCTAssertEqual(archivedSummary.overallCompletionPercent, 0)
        XCTAssertEqual(archivedSummary.totalCompletedCheckIns, 0)
        XCTAssertEqual(archivedSummary.perfectDaysCount, 0)
        XCTAssertTrue(archivedSummary.topHabits.isEmpty)
        XCTAssertTrue(archivedSummary.heatmapDays.allSatisfy { $0.intensity == 0 })
    }

    func testPerfectDaysAndOverallCompletionAcrossPeriod() {
        // 19..25 октября 2026 — ровно одна неделя (Пн..Вс).
        let ref = DayKey(year: 2026, month: 10, day: 25)
        let createdAt = DayKey(year: 2026, month: 10, day: 1)

        let workout = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: createdAt
        )
        let reading = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            schedule: .daily,
            createdAt: createdAt
        )

        // 3 идеальных дня (19, 20, 21), 2 частичных дня (22, 23 — только одна привычка, причём у чтения 10/20 не засчитывается),
        // 2 пустых дня (24, 25).
        let entries: [UUID: [DayKey: Int]] = [
            workout.id: [
                DayKey(year: 2026, month: 10, day: 19): 1,
                DayKey(year: 2026, month: 10, day: 20): 1,
                DayKey(year: 2026, month: 10, day: 21): 1,
                DayKey(year: 2026, month: 10, day: 22): 1
            ],
            reading.id: [
                DayKey(year: 2026, month: 10, day: 19): 20,
                DayKey(year: 2026, month: 10, day: 20): 25,
                DayKey(year: 2026, month: 10, day: 21): 20,
                DayKey(year: 2026, month: 10, day: 22): 10, // Не достигнута цель 20
                DayKey(year: 2026, month: 10, day: 23): 20
            ]
        ]

        let summary = calculator.calculate(
            habits: [workout, reading],
            entriesByHabit: entries,
            referenceDay: ref,
            periodDays: 7
        )

        // Запланировано: 7 * 2 = 14, выполнено: 4 + 4 = 8 -> round(8 / 14 * 100) = 57%.
        XCTAssertEqual(summary.overallCompletionPercent, 57)
        XCTAssertEqual(summary.totalCompletedCheckIns, 8)
        XCTAssertEqual(summary.perfectDaysCount, 3)

        // Проверяем интенсивность на тепловой карте для идеального, частичного и пустого дней.
        let oct20 = summary.heatmapDays.first { $0.dayKey == DayKey(year: 2026, month: 10, day: 20) }
        let oct22 = summary.heatmapDays.first { $0.dayKey == DayKey(year: 2026, month: 10, day: 22) }
        let oct25 = summary.heatmapDays.first { $0.dayKey == DayKey(year: 2026, month: 10, day: 25) }
        XCTAssertEqual(oct20?.completedCount, 2)
        XCTAssertEqual(oct20?.scheduledCount, 2)
        XCTAssertEqual(oct20?.intensity ?? -1, 1.0, accuracy: 0.001)

        XCTAssertEqual(oct22?.completedCount, 1)
        XCTAssertEqual(oct22?.scheduledCount, 2)
        XCTAssertEqual(oct22?.intensity ?? -1, 0.5, accuracy: 0.001)

        XCTAssertEqual(oct25?.completedCount, 0)
        XCTAssertEqual(oct25?.scheduledCount, 2)
        XCTAssertEqual(oct25?.intensity ?? -1, 0.0, accuracy: 0.001)
        XCTAssertEqual(oct25?.isToday, true)
    }

    func testIgnoresDaysBeforeCreatedAtUnlessCompletedEarlier() {
        let ref = DayKey(year: 2026, month: 10, day: 25)
        let habit = Habit(
            title: "Медитация",
            emoji: "🧘",
            theme: .violet,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 23) // последние 3 дня из 7
        )

        // Без ранних отметок учитываются только 23, 24, 25 октября (3 дня).
        let basicEntries: [UUID: [DayKey: Int]] = [
            habit.id: [
                DayKey(year: 2026, month: 10, day: 23): 1,
                DayKey(year: 2026, month: 10, day: 24): 1
            ]
        ]
        let basic = calculator.calculate(
            habits: [habit],
            entriesByHabit: basicEntries,
            referenceDay: ref,
            periodDays: 7
        )
        // 2 из 3 = 67%, 2 идеальных дня.
        XCTAssertEqual(basic.totalCompletedCheckIns, 2)
        XCTAssertEqual(basic.overallCompletionPercent, 67)
        XCTAssertEqual(basic.perfectDaysCount, 2)

        // С ранней выполненной отметкой до createdAt (20 октября) она включается в статистику,
        // а неотмеченные дни до createdAt по-прежнему игнорируются.
        let backfilledEntries: [UUID: [DayKey: Int]] = [
            habit.id: [
                DayKey(year: 2026, month: 10, day: 20): 1,
                DayKey(year: 2026, month: 10, day: 23): 1,
                DayKey(year: 2026, month: 10, day: 24): 1
            ]
        ]
        let backfilled = calculator.calculate(
            habits: [habit],
            entriesByHabit: backfilledEntries,
            referenceDay: ref,
            periodDays: 7
        )
        // 3 выполненных из 4 активных дней (20, 23, 24, 25) = 75%, 3 идеальных дня.
        XCTAssertEqual(backfilled.totalCompletedCheckIns, 3)
        XCTAssertEqual(backfilled.overallCompletionPercent, 75)
        XCTAssertEqual(backfilled.perfectDaysCount, 3)
    }

    func testWeekdayScheduleAndUnscheduledCompletionHeatmapAndPerfectDays() {
        // 24 окт = Сб, 25 окт = Вс.
        let ref = DayKey(year: 2026, month: 10, day: 25)
        let weekdayHabit = Habit(
            title: "Работа без соцсетей",
            emoji: "📵",
            theme: .mint,
            goalType: .binary,
            schedule: .weekdays([.monday, .tuesday, .wednesday, .thursday, .friday]),
            createdAt: DayKey(year: 2026, month: 10, day: 19)
        )
        let weekendEntries: [UUID: [DayKey: Int]] = [
            weekdayHabit.id: [
                DayKey(year: 2026, month: 10, day: 24): 1 // Сб — вне расписания
            ]
        ]

        let summary = calculator.calculate(
            habits: [weekdayHabit],
            entriesByHabit: weekendEntries,
            referenceDay: ref,
            periodDays: 2 // только Сб и Вс
        )

        // Запланировано 0, но в субботу есть 1 внеплановая отметка.
        XCTAssertEqual(summary.totalCompletedCheckIns, 1)
        XCTAssertEqual(summary.perfectDaysCount, 0) // Ни в один день не было >= 1 запланированной привычки
        XCTAssertEqual(summary.overallCompletionPercent, 100)

        let sat = summary.heatmapDays.first { $0.dayKey == DayKey(year: 2026, month: 10, day: 24) }
        let sun = summary.heatmapDays.first { $0.dayKey == DayKey(year: 2026, month: 10, day: 25) }
        XCTAssertEqual(sat?.scheduledCount, 0)
        XCTAssertEqual(sat?.completedCount, 1)
        XCTAssertEqual(sat?.intensity ?? -1, 1.0, accuracy: 0.001)
        XCTAssertEqual(sun?.intensity ?? -1, 0.0, accuracy: 0.001)
    }

    func testWeekdayRatesAndPeriodSwitch7Vs30Days() {
        // 25 октября 2026 — воскресенье.
        // 30-дневный период: 26 сен .. 25 окт (4 понедельника: 28 сен, 5 окт, 12 окт, 19 окт; 4 пятницы: 2, 9, 16, 23 окт).
        // 7-дневный период: 19 окт .. 25 окт (1 понедельник: 19 окт; 1 пятница: 23 окт).
        let ref = DayKey(year: 2026, month: 10, day: 25)
        let habit = Habit(
            title: "Прогулка",
            emoji: "🚶",
            theme: .mint,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 9, day: 1)
        )

        let entries: [UUID: [DayKey: Int]] = [
            habit.id: [
                // Все 4 понедельника выполнены -> 100% за 30 дней и 100% за 7 дней.
                DayKey(year: 2026, month: 9, day: 28): 1,
                DayKey(year: 2026, month: 10, day: 5): 1,
                DayKey(year: 2026, month: 10, day: 12): 1,
                DayKey(year: 2026, month: 10, day: 19): 1,
                // Только 2 из 4 пятниц выполнены (2 и 9 окт), на последней неделе пятница (23 окт) пропущена.
                DayKey(year: 2026, month: 10, day: 2): 1,
                DayKey(year: 2026, month: 10, day: 9): 1
            ]
        ]

        let monthStats = calculator.calculate(
            habits: [habit],
            entriesByHabit: entries,
            referenceDay: ref,
            periodDays: StatsPeriod.month.rawValue
        )
        let weekStats = calculator.calculate(
            habits: [habit],
            entriesByHabit: entries,
            referenceDay: ref,
            periodDays: StatsPeriod.week.rawValue
        )

        XCTAssertEqual(monthStats.periodDays, 30)
        XCTAssertEqual(monthStats.totalCompletedCheckIns, 6)
        XCTAssertEqual(monthStats.overallCompletionPercent, 20) // 6 / 30 = 20%
        XCTAssertEqual(monthStats.perfectDaysCount, 6)
        XCTAssertEqual(monthStats.weekdaySuccess.map(\.weekday), Weekday.mondayFirstOrder)

        let monthMonday = monthStats.weekdaySuccess.first { $0.weekday == .monday }
        let monthFriday = monthStats.weekdaySuccess.first { $0.weekday == .friday }
        XCTAssertEqual(monthMonday?.scheduledCount, 4)
        XCTAssertEqual(monthMonday?.completedCount, 4)
        XCTAssertEqual(monthMonday?.rate ?? -1, 1.0, accuracy: 0.001)
        XCTAssertEqual(monthFriday?.scheduledCount, 4)
        XCTAssertEqual(monthFriday?.completedCount, 2)
        XCTAssertEqual(monthFriday?.rate ?? -1, 0.5, accuracy: 0.001)

        XCTAssertEqual(weekStats.periodDays, 7)
        XCTAssertEqual(weekStats.totalCompletedCheckIns, 1)
        XCTAssertEqual(weekStats.overallCompletionPercent, 14) // round(1 / 7 * 100) = 14%
        XCTAssertEqual(weekStats.perfectDaysCount, 1)

        let weekMonday = weekStats.weekdaySuccess.first { $0.weekday == .monday }
        let weekFriday = weekStats.weekdaySuccess.first { $0.weekday == .friday }
        XCTAssertEqual(weekMonday?.rate ?? -1, 1.0, accuracy: 0.001)
        XCTAssertEqual(weekFriday?.rate ?? -1, 0.0, accuracy: 0.001)
    }

    func testTopHabitsSortedByComparableDaysThenCompletionPercent() {
        // 21 октября 2026 — среда.
        let ref = DayKey(year: 2026, month: 10, day: 21)
        let oct1 = DayKey(year: 2026, month: 10, day: 1)

        let weeklyHabit = Habit(
            title: "Бег 2 раза в неделю",
            emoji: "🏃",
            theme: .coral,
            goalType: .binary,
            schedule: .weeklyTarget(daysPerWeek: 2),
            createdAt: DayKey(year: 2026, month: 10, day: 5),
            sortOrder: 3
        )
        let dailyLong = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: oct1,
            sortOrder: 2
        )
        let dailyEqualHighPct = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .binary,
            schedule: .daily,
            createdAt: oct1,
            sortOrder: 1
        )
        let dailyEqualLowPct = Habit(
            title: "Вода",
            emoji: "💧",
            theme: .mint,
            goalType: .binary,
            schedule: .daily,
            createdAt: oct1,
            sortOrder: 0
        )

        var entries: [UUID: [DayKey: Int]] = [:]
        // Недельная: 2 недели подряд (недели 12 и 19 окт) -> comparableDays == 14.
        entries[weeklyHabit.id] = [
            DayKey(year: 2026, month: 10, day: 12): 1,
            DayKey(year: 2026, month: 10, day: 13): 1,
            DayKey(year: 2026, month: 10, day: 19): 1,
            DayKey(year: 2026, month: 10, day: 20): 1
        ]
        // Ежедневная длинная: 5 дней подряд (17..21) -> comparableDays == 5.
        entries[dailyLong.id] = Dictionary(
            uniqueKeysWithValues: (17...21).map { (DayKey(year: 2026, month: 10, day: $0), 1) }
        )
        // Обе ежедневные со серией 3 дня (19..21), но у dailyEqualHighPct больше отметок в начале месяца.
        var highPctMap: [DayKey: Int] = [:]
        for day in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 19, 20, 21] {
            highPctMap[DayKey(year: 2026, month: 10, day: day)] = 1
        }
        entries[dailyEqualHighPct.id] = highPctMap
        entries[dailyEqualLowPct.id] = [
            DayKey(year: 2026, month: 10, day: 19): 1,
            DayKey(year: 2026, month: 10, day: 20): 1,
            DayKey(year: 2026, month: 10, day: 21): 1
        ]

        let summary = calculator.calculate(
            habits: [dailyEqualLowPct, dailyEqualHighPct, dailyLong, weeklyHabit],
            entriesByHabit: entries,
            referenceDay: ref,
            periodDays: 30
        )

        XCTAssertEqual(
            summary.topHabits.map(\.habit.id),
            [weeklyHabit.id, dailyLong.id, dailyEqualHighPct.id, dailyEqualLowPct.id]
        )
        XCTAssertEqual(summary.topHabits[0].streakSummary.comparableDays, 14)
        XCTAssertEqual(summary.topHabits[1].streakSummary.comparableDays, 5)
        XCTAssertEqual(summary.topHabits[2].streakSummary.comparableDays, 3)
        XCTAssertEqual(summary.topHabits[3].streakSummary.comparableDays, 3)
        XCTAssertGreaterThan(summary.topHabits[2].completionPercent, summary.topHabits[3].completionPercent)
    }

    func testHeatmapSpanIsExactly84DaysEndingAtReferenceDay() {
        let ref = DayKey(year: 2026, month: 10, day: 21)
        let summary = calculator.calculate(
            habits: [],
            entriesByHabit: [:],
            referenceDay: ref,
            periodDays: 7
        )

        XCTAssertEqual(summary.heatmapDays.count, 84)
        XCTAssertEqual(summary.heatmapDays.first?.dayKey, engine.addingDays(-83, to: ref))
        XCTAssertEqual(summary.heatmapDays.last?.dayKey, ref)
        XCTAssertEqual(summary.heatmapDays.last?.isToday, true)
    }
}
