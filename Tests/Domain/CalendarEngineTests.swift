import XCTest
@testable import HabitCalendar

final class CalendarEngineTests: XCTestCase {
    private var engine: CalendarEngine!

    override func setUp() {
        super.setUp()
        let utc = TimeZone(secondsFromGMT: 0)!
        let calendar = CalendarEngine.makeDefaultCalendar(timeZone: utc, locale: Locale(identifier: "ru_RU"))
        engine = CalendarEngine(calendar: calendar)
    }

    func testLeadingEmptySlotsMondayFirst() {
        // 1 октября 2026 — четверг (Пн, Вт, Ср пустые = 3 слота)
        XCTAssertEqual(engine.leadingEmptySlots(year: 2026, month: 10), 3)
        // 1 июня 2026 — понедельник (0 пустых слотов)
        XCTAssertEqual(engine.leadingEmptySlots(year: 2026, month: 6), 0)
        // 1 ноября 2026 — воскресенье (6 пустых слотов)
        XCTAssertEqual(engine.leadingEmptySlots(year: 2026, month: 11), 6)
    }

    func testDaysInMonthHandlesLeapYears() {
        XCTAssertEqual(engine.daysInMonth(year: 2024, month: 2), 29)
        XCTAssertEqual(engine.daysInMonth(year: 2026, month: 2), 28)
        XCTAssertEqual(engine.daysInMonth(year: 2026, month: 10), 31)
    }

    func testPureIntegerCivilDateMathMatchesFoundationAcrossCenturyAndLeapBoundaries() {
        var reference = Calendar(identifier: .gregorian)
        reference.timeZone = TimeZone(secondsFromGMT: 0)!
        reference.firstWeekday = 2
        reference.minimumDaysInFirstWeek = 4

        XCTAssertNil(DayKey.validated(year: 1900, month: 2, day: 29))
        XCTAssertNil(DayKey.validated(year: 2100, month: 2, day: 29))
        XCTAssertEqual(DayKey.validated(year: 2000, month: 2, day: 29), DayKey(year: 2000, month: 2, day: 29))
        XCTAssertEqual(DayKey.validated(year: 2024, month: 2, day: 29), DayKey(year: 2024, month: 2, day: 29))

        func referenceDayKey(for date: Date) -> DayKey {
            let components = reference.dateComponents([.year, .month, .day], from: date)
            return DayKey(year: components.year!, month: components.month!, day: components.day!)
        }

        let days = [
            DayKey(year: 1900, month: 2, day: 28),
            DayKey(year: 2000, month: 2, day: 29),
            DayKey(year: 2024, month: 2, day: 29),
            DayKey(year: 2026, month: 10, day: 21),
            DayKey(year: 2100, month: 2, day: 28)
        ]
        for day in days {
            let date = reference.date(from: DateComponents(
                year: day.year, month: day.month, day: day.day, hour: 12
            ))!
            XCTAssertEqual(engine.weekday(for: day).rawValue, reference.component(.weekday, from: date), day.isoString)

            for offset in [-1, 1, 365] {
                let expected = reference.date(byAdding: .day, value: offset, to: date)!
                XCTAssertEqual(engine.addingDays(offset, to: day), referenceDayKey(for: expected), "\(day.isoString), days: \(offset)")
            }

            XCTAssertEqual(engine.daysInMonth(year: day.year, month: day.month), reference.range(of: .day, in: .month, for: date)!.count, day.isoString)
            let weekStart = reference.dateInterval(of: .weekOfYear, for: date)!.start
            XCTAssertEqual(engine.startOfWeek(containing: day), referenceDayKey(for: weekStart), day.isoString)

            for offset in [-13, -1, 1, 13] {
                let expected = reference.date(byAdding: .month, value: offset, to: date)!
                let components = reference.dateComponents([.year, .month], from: expected)
                let shifted = engine.shiftMonth(year: day.year, month: day.month, by: offset)
                XCTAssertEqual(shifted.year, components.year, "\(day.isoString), months: \(offset)")
                XCTAssertEqual(shifted.month, components.month, "\(day.isoString), months: \(offset)")
            }
        }
    }

    func testShiftMonthAcrossYearBoundaries() {
        let prev = engine.shiftMonth(year: 2026, month: 1, by: -1)
        XCTAssertEqual(prev.year, 2025)
        XCTAssertEqual(prev.month, 12)

        let next = engine.shiftMonth(year: 2026, month: 12, by: 1)
        XCTAssertEqual(next.year, 2027)
        XCTAssertEqual(next.month, 1)
    }

    func testStartOfWeekAndTrailingDays() {
        let wednesday = DayKey(year: 2026, month: 10, day: 21)
        XCTAssertEqual(engine.startOfWeek(containing: wednesday), DayKey(year: 2026, month: 10, day: 19))

        let trailing = engine.trailingDays(endingAt: wednesday, count: 7)
        XCTAssertEqual(trailing.count, 7)
        XCTAssertEqual(trailing.first, DayKey(year: 2026, month: 10, day: 15))
        XCTAssertEqual(trailing.last, wednesday)
    }

    func testMonthTitleUsesRussianNominativeCapitalized() {
        XCTAssertEqual(engine.monthTitle(year: 2026, month: 10), "Октябрь 2026")
    }

    func testNonUTCTimeZonesResolveDayKeysAndISOStringAccurately() throws {
        let tokyoZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let newYorkZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))

        let tokyoEngine = CalendarEngine(
            calendar: CalendarEngine.makeDefaultCalendar(timeZone: tokyoZone, locale: Locale(identifier: "ru_RU"))
        )
        let newYorkEngine = CalendarEngine(
            calendar: CalendarEngine.makeDefaultCalendar(timeZone: newYorkZone, locale: Locale(identifier: "ru_RU"))
        )

        // 2026-10-21T20:00:00Z -> в Токио уже 22 октября 05:00 JST, в Нью-Йорке 21 октября 16:00 EDT.
        let instant = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-10-21T20:00:00Z"))

        XCTAssertEqual(tokyoEngine.dayKey(for: instant), DayKey(year: 2026, month: 10, day: 22))
        XCTAssertEqual(tokyoEngine.isoDateString(for: instant), "2026-10-22")

        XCTAssertEqual(newYorkEngine.dayKey(for: instant), DayKey(year: 2026, month: 10, day: 21))
        XCTAssertEqual(newYorkEngine.isoDateString(for: instant), "2026-10-21")

        let sampleDay = DayKey(year: 2026, month: 10, day: 21)
        XCTAssertEqual(tokyoEngine.dayKey(for: tokyoEngine.noonDate(for: sampleDay)), sampleDay)
        XCTAssertEqual(newYorkEngine.dayKey(for: newYorkEngine.noonDate(for: sampleDay)), sampleDay)
        XCTAssertEqual(tokyoEngine.weekday(for: sampleDay), .wednesday)
        XCTAssertEqual(newYorkEngine.weekday(for: sampleDay), .wednesday)
    }

    func testAddingDaysAcrossDSTSpringForwardAndFallBack() throws {
        let newYorkZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let nyEngine = CalendarEngine(
            calendar: CalendarEngine.makeDefaultCalendar(timeZone: newYorkZone, locale: Locale(identifier: "ru_RU"))
        )

        // Переход на летнее время в Нью-Йорке: 8 марта 2026 (23-часовой день).
        let mar7 = DayKey(year: 2026, month: 3, day: 7)
        let mar8 = DayKey(year: 2026, month: 3, day: 8)
        let mar9 = DayKey(year: 2026, month: 3, day: 9)
        XCTAssertEqual(nyEngine.addingDays(1, to: mar7), mar8)
        XCTAssertEqual(nyEngine.addingDays(1, to: mar8), mar9)
        XCTAssertEqual(nyEngine.addingDays(2, to: mar7), mar9)
        XCTAssertEqual(nyEngine.addingDays(-1, to: mar9), mar8)
        XCTAssertEqual(nyEngine.addingDays(-2, to: mar9), mar7)

        // Переход на зимнее время в Нью-Йорке: 1 ноября 2026 (25-часовой день).
        let oct31 = DayKey(year: 2026, month: 10, day: 31)
        let nov1 = DayKey(year: 2026, month: 11, day: 1)
        let nov2 = DayKey(year: 2026, month: 11, day: 2)
        XCTAssertEqual(nyEngine.addingDays(1, to: oct31), nov1)
        XCTAssertEqual(nyEngine.addingDays(1, to: nov1), nov2)
        XCTAssertEqual(nyEngine.addingDays(2, to: oct31), nov2)
        XCTAssertEqual(nyEngine.addingDays(-1, to: nov2), nov1)
        XCTAssertEqual(nyEngine.addingDays(-2, to: nov2), oct31)

        let trailingAcrossFallBack = nyEngine.trailingDays(endingAt: nov2, count: 4)
        XCTAssertEqual(
            trailingAcrossFallBack,
            [
                DayKey(year: 2026, month: 10, day: 30),
                oct31,
                nov1,
                nov2
            ]
        )
    }

    func testDayMonthTitleAndISODateStringFormatting() {
        let oct21 = DayKey(year: 2026, month: 10, day: 21)
        let feb5 = DayKey(year: 2026, month: 2, day: 5)

        XCTAssertEqual(engine.dayMonthTitle(for: oct21), "21 октября")
        XCTAssertEqual(engine.dayMonthTitle(for: feb5), "5 февраля")
        XCTAssertEqual(engine.isoDateString(for: engine.noonDate(for: feb5)), "2026-02-05")
        XCTAssertEqual(engine.isoDateString(for: engine.noonDate(for: oct21)), "2026-10-21")
    }

    func testRepeatedMonthTitleCallsRemainConsistent() {
        let first = engine.monthTitle(year: 2026, month: 10)
        let second = engine.monthTitle(year: 2026, month: 10)
        let january = engine.monthTitle(year: 2026, month: 1)
        let third = engine.monthTitle(year: 2026, month: 10)

        XCTAssertEqual(first, "Октябрь 2026")
        XCTAssertEqual(second, first)
        XCTAssertEqual(january, "Январь 2026")
        XCTAssertEqual(third, first)
    }
}
