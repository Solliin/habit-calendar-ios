import XCTest
@testable import HabitCalendar

final class StreakCalculatorTests: XCTestCase {
    private var engine: CalendarEngine!
    private var calculator: StreakCalculator!

    override func setUp() {
        super.setUp()
        let utc = TimeZone(secondsFromGMT: 0)!
        engine = CalendarEngine(
            calendar: CalendarEngine.makeDefaultCalendar(timeZone: utc, locale: Locale(identifier: "ru_RU"))
        )
        calculator = StreakCalculator(calendarEngine: engine)
    }

    func testDailyStreakPreservesLiveStreakBeforeTodayCompleted() {
        let habit = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        let ref = DayKey(year: 2026, month: 10, day: 21)
        let entries: [DayKey: Int] = [
            DayKey(year: 2026, month: 10, day: 18): 1,
            DayKey(year: 2026, month: 10, day: 19): 1,
            DayKey(year: 2026, month: 10, day: 20): 1
        ]

        let summary = calculator.calculate(habit: habit, entriesByDay: entries, referenceDay: ref)
        XCTAssertEqual(summary, HabitStreakSummary(current: 3, best: 3, unit: .days))

        var withToday = entries
        withToday[ref] = 1
        let updated = calculator.calculate(habit: habit, entriesByDay: withToday, referenceDay: ref)
        XCTAssertEqual(updated, HabitStreakSummary(current: 4, best: 4, unit: .days))
    }

    func testDailyStreakResetsCurrentOnMissedPastDayWhileKeepingBest() {
        let habit = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 15)
        )
        let ref = DayKey(year: 2026, month: 10, day: 21)
        let entries: [DayKey: Int] = [
            DayKey(year: 2026, month: 10, day: 15): 1,
            DayKey(year: 2026, month: 10, day: 16): 1,
            DayKey(year: 2026, month: 10, day: 17): 1,
            DayKey(year: 2026, month: 10, day: 18): 1,
            // 19 пропущен
            DayKey(year: 2026, month: 10, day: 20): 1,
            DayKey(year: 2026, month: 10, day: 21): 1
        ]

        let summary = calculator.calculate(habit: habit, entriesByDay: entries, referenceDay: ref)
        XCTAssertEqual(summary, HabitStreakSummary(current: 2, best: 4, unit: .days))
    }

    func testWeekdayScheduleSkipsWeekendsWithoutBreakingStreak() {
        let weekdays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
        let habit = Habit(
            title: "Работа без сладкого",
            emoji: "🥗",
            theme: .mint,
            goalType: .binary,
            schedule: .weekdays(weekdays),
            createdAt: DayKey(year: 2026, month: 10, day: 12)
        )
        let mondayNextWeek = DayKey(year: 2026, month: 10, day: 19)
        let entries: [DayKey: Int] = [
            DayKey(year: 2026, month: 10, day: 12): 1,
            DayKey(year: 2026, month: 10, day: 13): 1,
            DayKey(year: 2026, month: 10, day: 14): 1,
            DayKey(year: 2026, month: 10, day: 15): 1,
            DayKey(year: 2026, month: 10, day: 16): 1
            // 17 Сб и 18 Вс — выходные, 19 Пн ещё не отмечен
        ]

        let summary = calculator.calculate(habit: habit, entriesByDay: entries, referenceDay: mondayNextWeek)
        XCTAssertEqual(summary, HabitStreakSummary(current: 5, best: 5, unit: .days))
    }

    func testWeeklyTargetCountsConsecutiveCompletedWeeks() {
        let habit = Habit(
            title: "Спортзал",
            emoji: "🏋️",
            theme: .coral,
            goalType: .binary,
            schedule: .weeklyTarget(daysPerWeek: 3),
            createdAt: DayKey(year: 2026, month: 10, day: 5)
        )
        let ref = DayKey(year: 2026, month: 10, day: 21) // Среда 3-й недели
        let entries: [DayKey: Int] = [
            // Неделя 1 (5..11): 3 дня
            DayKey(year: 2026, month: 10, day: 5): 1,
            DayKey(year: 2026, month: 10, day: 7): 1,
            DayKey(year: 2026, month: 10, day: 9): 1,
            // Неделя 2 (12..18): 4 дня
            DayKey(year: 2026, month: 10, day: 12): 1,
            DayKey(year: 2026, month: 10, day: 14): 1,
            DayKey(year: 2026, month: 10, day: 16): 1,
            DayKey(year: 2026, month: 10, day: 18): 1,
            // Неделя 3 (в процессе): 1 день
            DayKey(year: 2026, month: 10, day: 19): 1
        ]

        let inProgress = calculator.calculate(habit: habit, entriesByDay: entries, referenceDay: ref)
        XCTAssertEqual(inProgress, HabitStreakSummary(current: 2, best: 2, unit: .weeks))

        var completedWeek3 = entries
        completedWeek3[DayKey(year: 2026, month: 10, day: 20)] = 1
        completedWeek3[DayKey(year: 2026, month: 10, day: 21)] = 1
        let closed = calculator.calculate(habit: habit, entriesByDay: completedWeek3, referenceDay: ref)
        XCTAssertEqual(closed, HabitStreakSummary(current: 3, best: 3, unit: .weeks))
    }

    func testCounterGoalRequiresReachingTargetValue() {
        let habit = Habit(
            title: "Вода",
            emoji: "💧",
            theme: .blue,
            goalType: .counter(target: 8, unit: "стаканов"),
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 19)
        )
        let ref = DayKey(year: 2026, month: 10, day: 21)
        let entries: [DayKey: Int] = [
            DayKey(year: 2026, month: 10, day: 19): 8,
            DayKey(year: 2026, month: 10, day: 20): 7, // не достигнута цель
            DayKey(year: 2026, month: 10, day: 21): 9
        ]

        let summary = calculator.calculate(habit: habit, entriesByDay: entries, referenceDay: ref)
        XCTAssertEqual(summary, HabitStreakSummary(current: 1, best: 1, unit: .days))
    }

    func testWeekdayScheduleCompletionOnUnscheduledDayNeitherBreaksNorInflatesStreak() {
        let weekdays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
        let habit = Habit(
            title: "Фокус по будням",
            emoji: "🧘",
            theme: .indigo,
            goalType: .binary,
            schedule: .weekdays(weekdays),
            createdAt: DayKey(year: 2026, month: 10, day: 12) // Пн
        )
        let ref = DayKey(year: 2026, month: 10, day: 19) // Пн следующей недели
        let entries: [DayKey: Int] = [
            DayKey(year: 2026, month: 10, day: 11): 1, // Вс до createdAt — вне расписания
            DayKey(year: 2026, month: 10, day: 12): 1, // Пн
            DayKey(year: 2026, month: 10, day: 13): 1, // Вт
            DayKey(year: 2026, month: 10, day: 14): 1, // Ср
            DayKey(year: 2026, month: 10, day: 15): 1, // Чт
            DayKey(year: 2026, month: 10, day: 16): 1, // Пт
            DayKey(year: 2026, month: 10, day: 17): 1, // Сб — вне расписания
            DayKey(year: 2026, month: 10, day: 18): 1, // Вс — вне расписания
            DayKey(year: 2026, month: 10, day: 19): 1  // Пн
        ]

        let summary = calculator.calculate(habit: habit, entriesByDay: entries, referenceDay: ref)
        XCTAssertEqual(summary, HabitStreakSummary(current: 6, best: 6, unit: .days))
    }

    func testWeeklyTargetBrokenStreakPreservesBest() {
        let habit = Habit(
            title: "Спортзал",
            emoji: "🏋️",
            theme: .coral,
            goalType: .binary,
            schedule: .weeklyTarget(daysPerWeek: 3),
            createdAt: DayKey(year: 2026, month: 10, day: 5)
        )
        let entries: [DayKey: Int] = [
            // Неделя 1 (5..11 окт): 3 дня — выполнена
            DayKey(year: 2026, month: 10, day: 5): 1,
            DayKey(year: 2026, month: 10, day: 7): 1,
            DayKey(year: 2026, month: 10, day: 9): 1,
            // Неделя 2 (12..18 окт): 3 дня — выполнена
            DayKey(year: 2026, month: 10, day: 12): 1,
            DayKey(year: 2026, month: 10, day: 14): 1,
            DayKey(year: 2026, month: 10, day: 16): 1,
            // Неделя 3 (19..25 окт): 1 день — сорвана
            DayKey(year: 2026, month: 10, day: 19): 1,
            // Неделя 4 (26 окт..1 ноя): 1 день в процессе
            DayKey(year: 2026, month: 10, day: 26): 1
        ]

        let midWeek4 = calculator.calculate(
            habit: habit,
            entriesByDay: entries,
            referenceDay: DayKey(year: 2026, month: 10, day: 28)
        )
        XCTAssertEqual(midWeek4, HabitStreakSummary(current: 0, best: 2, unit: .weeks))

        var completedWeek4 = entries
        completedWeek4[DayKey(year: 2026, month: 10, day: 28)] = 1
        completedWeek4[DayKey(year: 2026, month: 10, day: 30)] = 1
        let closedWeek4 = calculator.calculate(
            habit: habit,
            entriesByDay: completedWeek4,
            referenceDay: DayKey(year: 2026, month: 10, day: 30)
        )
        XCTAssertEqual(closedWeek4, HabitStreakSummary(current: 1, best: 2, unit: .weeks))
    }

    func testYearBoundaryDec31ToJan1MaintainsStreakContinuity() {
        let habit = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2025, month: 12, day: 29)
        )
        let ref = DayKey(year: 2026, month: 1, day: 2)
        let entries: [DayKey: Int] = [
            DayKey(year: 2025, month: 12, day: 29): 1,
            DayKey(year: 2025, month: 12, day: 30): 1,
            DayKey(year: 2025, month: 12, day: 31): 1,
            DayKey(year: 2026, month: 1, day: 1): 1,
            DayKey(year: 2026, month: 1, day: 2): 1
        ]

        let summary = calculator.calculate(habit: habit, entriesByDay: entries, referenceDay: ref)
        XCTAssertEqual(summary, HabitStreakSummary(current: 5, best: 5, unit: .days))
    }

    func testStreakSummaryComparableDaysNormalizesWeeksToDays() {
        let threeWeeks = HabitStreakSummary(current: 3, best: 3, unit: .weeks)
        let fourDays = HabitStreakSummary(current: 4, best: 10, unit: .days)

        XCTAssertEqual(threeWeeks.comparableDays, 21)
        XCTAssertEqual(fourDays.comparableDays, 4)
        XCTAssertGreaterThan(threeWeeks.comparableDays, fourDays.comparableDays)
    }
}
