import XCTest
@testable import HabitCalendar

final class HabitFormattingAndModelsTests: XCTestCase {
    private var engine: CalendarEngine!

    override func setUp() {
        super.setUp()
        let utc = TimeZone(secondsFromGMT: 0)!
        engine = CalendarEngine(
            calendar: CalendarEngine.makeDefaultCalendar(timeZone: utc, locale: Locale(identifier: "ru_RU"))
        )
    }

    func testPluralDaysWeeksAndPluralRuAcrossRussianEdgeCases() {
        let dayExpectations: [(Int, String)] = [
            (0, "дней"),
            (1, "день"),
            (2, "дня"),
            (4, "дня"),
            (5, "дней"),
            (11, "дней"),
            (12, "дней"),
            (14, "дней"),
            (21, "день"),
            (22, "дня"),
            (25, "дней"),
            (111, "дней")
        ]

        for (count, expected) in dayExpectations {
            XCTAssertEqual(HabitFormatting.pluralDays(count), expected, "pluralDays(\(count))")
        }

        let weekExpectations: [(Int, String)] = [
            (0, "недель"),
            (1, "неделя"),
            (2, "недели"),
            (4, "недели"),
            (5, "недель"),
            (11, "недель"),
            (12, "недель"),
            (14, "недель"),
            (21, "неделя"),
            (22, "недели"),
            (25, "недель"),
            (111, "недель")
        ]

        for (count, expected) in weekExpectations {
            XCTAssertEqual(HabitFormatting.pluralWeeks(count), expected, "pluralWeeks(\(count))")
        }

        let genericExpectations: [(Int, String)] = [
            (0, "шагов"),
            (1, "шаг"),
            (2, "шага"),
            (4, "шага"),
            (5, "шагов"),
            (11, "шагов"),
            (12, "шагов"),
            (14, "шагов"),
            (21, "шаг"),
            (22, "шага"),
            (25, "шагов"),
            (111, "шагов"),
            (-1, "шаг"),
            (-12, "шагов")
        ]

        for (count, expected) in genericExpectations {
            XCTAssertEqual(
                HabitFormatting.pluralRu(count, one: "шаг", few: "шага", many: "шагов"),
                expected,
                "pluralRu(\(count))"
            )
        }

        XCTAssertEqual(
            HabitFormatting.streakText(for: HabitStreakSummary(current: 1, best: 1, unit: .days)),
            "1 день подряд"
        )
        XCTAssertEqual(
            HabitFormatting.streakText(for: HabitStreakSummary(current: 3, best: 3, unit: .weeks)),
            "3 недели подряд"
        )
        XCTAssertEqual(HabitFormatting.streakUnitMultilineLabel(for: .days), "Дней\nподряд")
        XCTAssertEqual(HabitFormatting.streakUnitMultilineLabel(for: .weeks), "Недель\nподряд")
    }

    func testMonthFractionTextAndSummarySentenceNormalVsOverachievement() {
        let normal = HabitMonthSummary(
            year: 2026,
            month: 10,
            completedCount: 12,
            scheduledCount: 20,
            completionPercent: 60,
            leadingEmptySlots: 3,
            days: []
        )
        XCTAssertEqual(HabitFormatting.monthFractionText(for: normal), "12 из 20 за месяц")
        XCTAssertEqual(
            HabitFormatting.monthSummarySentence(for: normal),
            "Завершено на 60% за месяц (12 из 20)"
        )

        let overachieved = HabitMonthSummary(
            year: 2026,
            month: 10,
            completedCount: 15,
            scheduledCount: 12,
            completionPercent: 100,
            leadingEmptySlots: 3,
            days: []
        )
        XCTAssertEqual(
            HabitFormatting.monthFractionText(for: overachieved),
            "выполнено 15 (цель 12) за месяц"
        )
        XCTAssertEqual(
            HabitFormatting.monthSummarySentence(for: overachieved),
            "Завершено на 100% за месяц (выполнено 15, цель 12)"
        )

        let zeroScheduled = HabitMonthSummary(
            year: 2026,
            month: 11,
            completedCount: 0,
            scheduledCount: 0,
            completionPercent: 0,
            leadingEmptySlots: 6,
            days: []
        )
        XCTAssertEqual(HabitFormatting.monthFractionText(for: zeroScheduled), "0 из 0 за месяц")
        XCTAssertEqual(
            HabitFormatting.monthSummarySentence(for: zeroScheduled),
            "Завершено на 0% за месяц (0 из 0)"
        )
    }

    func testDayHeaderLabelForTodayYesterdayAndEarlierDates() {
        let today = DayKey(year: 2026, month: 10, day: 21)
        let yesterday = DayKey(year: 2026, month: 10, day: 20)
        let earlier = DayKey(year: 2026, month: 10, day: 15)

        XCTAssertEqual(
            HabitFormatting.dayHeaderLabel(for: today, today: today, calendarEngine: engine),
            "Сегодня"
        )
        XCTAssertEqual(
            HabitFormatting.dayHeaderLabel(for: yesterday, today: today, calendarEngine: engine),
            "Вчера"
        )
        XCTAssertEqual(
            HabitFormatting.dayHeaderLabel(for: earlier, today: today, calendarEngine: engine),
            "15 октября"
        )

        // Граница месяца: 1 ноября -> вчера = 31 октября.
        let nov1 = DayKey(year: 2026, month: 11, day: 1)
        let oct31 = DayKey(year: 2026, month: 10, day: 31)
        XCTAssertEqual(
            HabitFormatting.dayHeaderLabel(for: oct31, today: nov1, calendarEngine: engine),
            "Вчера"
        )
    }

    func testCounterProgressTextWithAndWithoutUnit() {
        XCTAssertNil(HabitFormatting.counterProgressText(value: 1, goalType: .binary))

        XCTAssertEqual(
            HabitFormatting.counterProgressText(value: 12, goalType: .counter(target: 20, unit: "стр")),
            "12 / 20 стр"
        )
        XCTAssertEqual(
            HabitFormatting.counterProgressText(value: 12, goalType: .counter(target: 20, unit: "")),
            "12 / 20"
        )
        XCTAssertEqual(
            HabitFormatting.counterProgressText(value: 5, goalType: .counter(target: 20, unit: "   ")),
            "5 / 20"
        )
        XCTAssertEqual(
            HabitFormatting.counterProgressText(value: -4, goalType: .counter(target: 0, unit: "мин")),
            "0 / 1 мин"
        )
    }

    func testHabitScheduleSummaryTitle() {
        XCTAssertEqual(HabitSchedule.daily.summaryTitle, "Каждый день")
        XCTAssertEqual(HabitSchedule.weekdays(Set(Weekday.allCases)).summaryTitle, "Каждый день")
        XCTAssertEqual(HabitSchedule.weekdays([]).summaryTitle, "Дни не выбраны")
        XCTAssertEqual(
            HabitSchedule.weekdays([.friday, .monday, .wednesday]).summaryTitle,
            "Пн, Ср, Пт"
        )
        XCTAssertEqual(HabitSchedule.weeklyTarget(daysPerWeek: 1).summaryTitle, "1 раз в неделю")
        XCTAssertEqual(HabitSchedule.weeklyTarget(daysPerWeek: 3).summaryTitle, "3 раза в неделю")
        XCTAssertEqual(HabitSchedule.weeklyTarget(daysPerWeek: 5).summaryTitle, "5 раз в неделю")
        XCTAssertEqual(HabitSchedule.weeklyTarget(daysPerWeek: 0).summaryTitle, "1 раз в неделю")
        XCTAssertEqual(HabitSchedule.weeklyTarget(daysPerWeek: 9).summaryTitle, "7 раз в неделю")
    }

    func testHabitDisplayTitleWithAndWithoutEmoji() {
        let day = DayKey(year: 2026, month: 10, day: 21)

        let withEmoji = Habit(title: "Зарядка", emoji: "💪", theme: .amber, createdAt: day)
        XCTAssertEqual(withEmoji.displayTitle, "Зарядка 💪")

        let trimmedEmoji = Habit(title: "Зарядка", emoji: " 💪 ", theme: .amber, createdAt: day)
        XCTAssertEqual(trimmedEmoji.displayTitle, "Зарядка 💪")

        let withoutEmoji = Habit(title: "Зарядка", emoji: "", theme: .amber, createdAt: day)
        XCTAssertEqual(withoutEmoji.displayTitle, "Зарядка")

        let whitespaceEmoji = Habit(title: "Зарядка", emoji: "   ", theme: .amber, createdAt: day)
        XCTAssertEqual(whitespaceEmoji.displayTitle, "Зарядка")
    }

    func testHabitReminderClampsHourAndMinute() {
        let low = HabitReminder(isEnabled: true, hour: -5, minute: -10)
        XCTAssertEqual(low.hour, 0)
        XCTAssertEqual(low.minute, 0)
        XCTAssertEqual(low.formattedTime, "00:00")

        let high = HabitReminder(isEnabled: true, hour: 29, minute: 99)
        XCTAssertEqual(high.hour, 23)
        XCTAssertEqual(high.minute, 59)
        XCTAssertEqual(high.formattedTime, "23:59")

        let valid = HabitReminder(isEnabled: false, hour: 8, minute: 5)
        XCTAssertEqual(valid.hour, 8)
        XCTAssertEqual(valid.minute, 5)
        XCTAssertEqual(valid.formattedTime, "08:05")
    }
}
