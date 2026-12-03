import SwiftData
import XCTest
@testable import HabitCalendar

final class HabitMapperTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        container = try ModelContainer(
            for: HabitRecord.self, HabitEntryRecord.self,
            configurations: config
        )
        context = ModelContext(container)
    }

    override func tearDownWithError() throws {
        context = nil
        container = nil
        try super.tearDownWithError()
    }

    func testMakeRecordAndToDomainRoundTripAcrossGoalSchedulesAndReminders() {
        let day = DayKey(year: 2026, month: 10, day: 15)

        let binaryDailyWithReminder = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            reminder: HabitReminder(isEnabled: true, hour: 8, minute: 30),
            createdAt: day,
            isArchived: false,
            sortOrder: 0
        )

        let counterWeekdaysNoReminder = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            schedule: .weekdays([.monday, .wednesday, .friday]),
            reminder: nil,
            createdAt: day,
            isArchived: false,
            sortOrder: 1
        )

        let binaryWeeklyTargetArchived = Habit(
            title: "Тренировка",
            emoji: "🏋️",
            theme: .coral,
            goalType: .binary,
            schedule: .weeklyTarget(daysPerWeek: 4),
            reminder: nil,
            createdAt: day,
            isArchived: true,
            sortOrder: 2
        )

        for habit in [binaryDailyWithReminder, counterWeekdaysNoReminder, binaryWeeklyTargetArchived] {
            let record = HabitMapper.makeRecord(from: habit)
            let restored = HabitMapper.toDomain(record)
            XCTAssertEqual(restored, habit)
        }

        // Отключённое напоминание (isEnabled == false) маппится обратно в nil.
        let disabledReminderHabit = Habit(
            title: "Вода",
            emoji: "💧",
            theme: .mint,
            goalType: .counter(target: 8, unit: "стак"),
            schedule: .daily,
            reminder: HabitReminder(isEnabled: false, hour: 12, minute: 0),
            createdAt: day
        )
        let disabledRecord = HabitMapper.makeRecord(from: disabledReminderHabit)
        let restoredDisabled = HabitMapper.toDomain(disabledRecord)
        XCTAssertNil(restoredDisabled.reminder)
    }

    func testEncodeAndDecodeWeekdaysRoundTrip() {
        let testSets: [Set<Weekday>] = [
            [],
            [.sunday],
            [.monday],
            [.monday, .wednesday, .friday],
            [.saturday, .sunday],
            Set(Weekday.allCases)
        ]

        XCTAssertEqual(HabitMapper.encodeWeekdays([]), 0)

        for weekdays in testSets {
            let mask = HabitMapper.encodeWeekdays(weekdays)
            let decoded = HabitMapper.decodeWeekdays(mask)
            XCTAssertEqual(decoded, weekdays)
        }
    }

    func testEntryToDomainValidatesHabitDayIntAndPositiveValue() {
        let habit = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        let habitRecord = HabitMapper.makeRecord(from: habit)
        context.insert(habitRecord)

        let validDay = DayKey(year: 2026, month: 10, day: 21)
        let validEntry = HabitEntry(habitID: habit.id, dayKey: validDay, value: 5)
        let validRecord = HabitMapper.makeEntryRecord(from: validEntry)
        context.insert(validRecord)
        validRecord.habit = habitRecord
        XCTAssertEqual(HabitMapper.toDomain(validRecord), validEntry)

        // Без связи с привычкой -> nil.
        let orphanRecord = HabitEntryRecord(dayInt: validDay.compactInt, value: 1, habit: nil)
        context.insert(orphanRecord)
        XCTAssertNil(HabitMapper.toDomain(orphanRecord))

        // Некорректный dayInt (31 февраля / 0 / вне диапазона) -> nil.
        for invalidDayInt in [20260231, 0, 18000101] {
            let badDateRecord = HabitEntryRecord(dayInt: invalidDayInt, value: 1)
            context.insert(badDateRecord)
            badDateRecord.habit = habitRecord
            XCTAssertNil(HabitMapper.toDomain(badDateRecord), "Expected nil for dayInt \(invalidDayInt)")
        }

        // Значение <= 0 -> nil.
        for nonPositiveValue in [0, -1, -50] {
            let nonPositiveRecord = HabitEntryRecord(dayInt: validDay.compactInt, value: nonPositiveValue)
            context.insert(nonPositiveRecord)
            nonPositiveRecord.habit = habitRecord
            XCTAssertNil(HabitMapper.toDomain(nonPositiveRecord), "Expected nil for value \(nonPositiveValue)")
        }
    }
}
