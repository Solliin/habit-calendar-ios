import XCTest
@testable import HabitCalendar

final class ProgressCalculatorTests: XCTestCase {
    private var engine: CalendarEngine!
    private var calculator: ProgressCalculator!

    override func setUp() {
        super.setUp()
        let utc = TimeZone(secondsFromGMT: 0)!
        engine = CalendarEngine(
            calendar: CalendarEngine.makeDefaultCalendar(timeZone: utc, locale: Locale(identifier: "ru_RU"))
        )
        calculator = ProgressCalculator(calendarEngine: engine)
    }

    func testMonthSummaryRespectsCreatedDateAndFutureMonths() {
        let habit = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 17)
        )
        let ref = DayKey(year: 2026, month: 10, day: 21)
        let entries: [DayKey: Int] = [
            DayKey(year: 2026, month: 10, day: 17): 1,
            DayKey(year: 2026, month: 10, day: 18): 1,
            DayKey(year: 2026, month: 10, day: 20): 1,
            DayKey(year: 2026, month: 10, day: 21): 1
        ]

        let oct = calculator.monthSummary(habit: habit, year: 2026, month: 10, entriesByDay: entries, referenceDay: ref)
        XCTAssertEqual(oct.completedCount, 4)
        XCTAssertEqual(oct.scheduledCount, 5)
        XCTAssertEqual(oct.completionPercent, 80)
        XCTAssertEqual(oct.leadingEmptySlots, 3)
        XCTAssertEqual(oct.days.count, 31)

        let nov = calculator.monthSummary(habit: habit, year: 2026, month: 11, entriesByDay: entries, referenceDay: ref)
        XCTAssertEqual(nov.completedCount, 0)
        XCTAssertEqual(nov.scheduledCount, 0)
        XCTAssertEqual(nov.completionPercent, 0)
        XCTAssertTrue(nov.days.allSatisfy(\.isFuture))
    }

    func testBackfilledEntryExpandsTrackableMonthRange() {
        let habit = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 20)
        )
        let ref = DayKey(year: 2026, month: 10, day: 21)
        let entries: [DayKey: Int] = [
            DayKey(year: 2026, month: 10, day: 10): 1,
            DayKey(year: 2026, month: 10, day: 20): 1,
            DayKey(year: 2026, month: 10, day: 21): 1
        ]

        let summary = calculator.monthSummary(habit: habit, year: 2026, month: 10, entriesByDay: entries, referenceDay: ref)
        // С 10 по 21 октября включительно = 12 дней, выполнено 3 -> 25%
        XCTAssertEqual(summary.completedCount, 3)
        XCTAssertEqual(summary.scheduledCount, 12)
        XCTAssertEqual(summary.completionPercent, 25)
    }

    func testWeekStripMarksTodayAndProgress() {
        let habit = Habit(
            title: "Страницы",
            emoji: "📚",
            theme: .violet,
            goalType: .counter(target: 20, unit: "стр"),
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        let ref = DayKey(year: 2026, month: 10, day: 21)
        let entries: [DayKey: Int] = [
            DayKey(year: 2026, month: 10, day: 20): 10,
            DayKey(year: 2026, month: 10, day: 21): 20
        ]

        let strip = calculator.weekStrip(habit: habit, entriesByDay: entries, referenceDay: ref)
        XCTAssertEqual(strip.count, 7)
        XCTAssertEqual(strip.filter(\.isToday).map(\.dayKey), [ref])
        XCTAssertEqual(strip[5].progress, 0.5, accuracy: 0.001)
        XCTAssertFalse(strip[5].isCompleted)
        XCTAssertTrue(strip[6].isCompleted)
    }

    func testWeekdayScheduleIgnoresWeekendsInScheduledAndCompletedCounts() {
        let habit = Habit(
            title: "Фокус по будням",
            emoji: "🧘",
            theme: .indigo,
            goalType: .binary,
            schedule: .weekdays([.monday, .tuesday, .wednesday, .thursday, .friday]),
            createdAt: DayKey(year: 2026, month: 10, day: 12) // Пн
        )
        let ref = DayKey(year: 2026, month: 10, day: 18) // Вс
        let entries: [DayKey: Int] = [
            DayKey(year: 2026, month: 10, day: 12): 1, // Пн
            DayKey(year: 2026, month: 10, day: 13): 1, // Вт
            DayKey(year: 2026, month: 10, day: 14): 1, // Ср
            DayKey(year: 2026, month: 10, day: 15): 1, // Чт
            DayKey(year: 2026, month: 10, day: 17): 1  // Сб — не входит в расписание
        ]

        let summary = calculator.monthSummary(
            habit: habit,
            year: 2026,
            month: 10,
            entriesByDay: entries,
            referenceDay: ref
        )
        // С 12 по 18 октября: 5 будних дней, из них выполнено 4; суббота игнорируется.
        XCTAssertEqual(summary.scheduledCount, 5)
        XCTAssertEqual(summary.completedCount, 4)
        XCTAssertEqual(summary.completionPercent, 80)

        let saturdayState = summary.days.first { $0.dayKey == DayKey(year: 2026, month: 10, day: 17) }
        let sundayState = summary.days.first { $0.dayKey == DayKey(year: 2026, month: 10, day: 18) }
        XCTAssertEqual(saturdayState?.isScheduled, false)
        XCTAssertEqual(sundayState?.isScheduled, false)
    }

    func testWeeklyTargetOverachievementExceedsScheduledCountAndCapsPercentAt100() {
        let habit = Habit(
            title: "Тренировка",
            emoji: "🏋️",
            theme: .coral,
            goalType: .binary,
            schedule: .weeklyTarget(daysPerWeek: 3),
            createdAt: DayKey(year: 2026, month: 10, day: 5) // Пн
        )
        let ref = DayKey(year: 2026, month: 10, day: 11) // Вс (ровно 1 полная неделя)
        let entries: [DayKey: Int] = [
            DayKey(year: 2026, month: 10, day: 5): 1,
            DayKey(year: 2026, month: 10, day: 6): 1,
            DayKey(year: 2026, month: 10, day: 7): 1,
            DayKey(year: 2026, month: 10, day: 8): 1,
            DayKey(year: 2026, month: 10, day: 9): 1
        ]

        let summary = calculator.monthSummary(
            habit: habit,
            year: 2026,
            month: 10,
            entriesByDay: entries,
            referenceDay: ref
        )
        XCTAssertEqual(summary.scheduledCount, 3)
        XCTAssertEqual(summary.completedCount, 5)
        XCTAssertGreaterThan(summary.completedCount, summary.scheduledCount)
        XCTAssertEqual(summary.completionPercent, 100)
    }

    func testPartialCounterEntryBeforeCreatedAtDoesNotExpandTrackableRangeWhileCompletedDoes() {
        let habit = Habit(
            title: "Читать 20 страниц",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 20)
        )
        let ref = DayKey(year: 2026, month: 10, day: 21)

        // Частичный прогресс 1/20 до createdAt не должен расширять trackableStart.
        let partialEntries: [DayKey: Int] = [
            DayKey(year: 2026, month: 10, day: 10): 1,
            DayKey(year: 2026, month: 10, day: 20): 20,
            DayKey(year: 2026, month: 10, day: 21): 20
        ]
        let withPartial = calculator.monthSummary(
            habit: habit,
            year: 2026,
            month: 10,
            entriesByDay: partialEntries,
            referenceDay: ref
        )
        XCTAssertEqual(withPartial.scheduledCount, 2)
        XCTAssertEqual(withPartial.completedCount, 2)
        XCTAssertEqual(withPartial.completionPercent, 100)

        // Полностью выполненный день 20/20 до createdAt расширяет trackableStart до 10 октября.
        let completedEntries: [DayKey: Int] = [
            DayKey(year: 2026, month: 10, day: 10): 20,
            DayKey(year: 2026, month: 10, day: 20): 20,
            DayKey(year: 2026, month: 10, day: 21): 20
        ]
        let withCompleted = calculator.monthSummary(
            habit: habit,
            year: 2026,
            month: 10,
            entriesByDay: completedEntries,
            referenceDay: ref
        )
        XCTAssertEqual(withCompleted.scheduledCount, 12)
        XCTAssertEqual(withCompleted.completedCount, 3)
        XCTAssertEqual(withCompleted.completionPercent, 25)
    }
}
