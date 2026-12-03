import SwiftData
import XCTest
@testable import HabitCalendar

final class SwiftDataHabitRepositoryTests: XCTestCase {
    private var container: ModelContainer!
    private var repository: SwiftDataHabitRepository!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        container = try ModelContainer(
            for: HabitRecord.self, HabitEntryRecord.self,
            configurations: config
        )
        repository = SwiftDataHabitRepository(container: container)
    }

    override func tearDownWithError() throws {
        repository = nil
        container = nil
        try super.tearDownWithError()
    }

    func testSaveFetchUpdateAndSorting() throws {
        let day1 = DayKey(year: 2026, month: 10, day: 1)
        let day2 = DayKey(year: 2026, month: 10, day: 5)

        let habitC = Habit(
            title: "Прогулка",
            emoji: "🚶",
            theme: .mint,
            goalType: .counter(target: 8000, unit: "шагов"),
            schedule: .weekdays([.monday, .wednesday, .friday]),
            reminder: HabitReminder(isEnabled: true, hour: 19, minute: 15),
            createdAt: day2,
            isArchived: false,
            sortOrder: 1
        )
        let habitB = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            schedule: .weeklyTarget(daysPerWeek: 4),
            reminder: nil,
            createdAt: day2,
            isArchived: false,
            sortOrder: 0
        )
        let habitA = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            reminder: nil,
            createdAt: day1,
            isArchived: false,
            sortOrder: 0
        )

        try repository.saveHabit(habitC)
        try repository.saveHabit(habitB)
        try repository.saveHabit(habitA)

        let fetched = try repository.fetchHabits(includeArchived: true)
        XCTAssertEqual(fetched, [habitA, habitB, habitC])

        var updatedA = habitA
        updatedA.title = "Утренняя зарядка"
        updatedA.goalType = .counter(target: 15, unit: "мин")
        updatedA.schedule = .weekdays([.tuesday, .thursday])
        updatedA.reminder = HabitReminder(isEnabled: true, hour: 8, minute: 0)
        updatedA.sortOrder = 5

        try repository.saveHabit(updatedA)

        let refetched = try repository.fetchHabits(includeArchived: true)
        XCTAssertEqual(refetched, [habitB, habitC, updatedA])
    }

    func testArchiveFiltering() throws {
        let day = DayKey(year: 2026, month: 10, day: 10)
        let active = Habit(
            title: "Вода",
            emoji: "💧",
            theme: .mint,
            createdAt: day,
            isArchived: false,
            sortOrder: 0
        )
        let archived = Habit(
            title: "Старая привычка",
            emoji: "📦",
            theme: .indigo,
            createdAt: day,
            isArchived: true,
            sortOrder: 1
        )

        try repository.saveHabit(active)
        try repository.saveHabit(archived)

        let onlyActive = try repository.fetchHabits(includeArchived: false)
        XCTAssertEqual(onlyActive, [active])

        let all = try repository.fetchHabits(includeArchived: true)
        XCTAssertEqual(all, [active, archived])
    }

    func testUpsertEntryInsertsUpdatesAndDeletesOnZero() throws {
        let day1 = DayKey(year: 2026, month: 10, day: 18)
        let day2 = DayKey(year: 2026, month: 10, day: 19)
        let habit = Habit(
            title: "Читать 20 страниц",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            createdAt: day1
        )
        try repository.saveHabit(habit)

        try repository.upsertEntry(habitID: habit.id, dayKey: day1, value: 10)
        var entries = try repository.fetchEntries(for: habit.id)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.dayKey, day1)
        XCTAssertEqual(entries.first?.value, 10)

        try repository.upsertEntry(habitID: habit.id, dayKey: day1, value: 20)
        entries = try repository.fetchEntries(for: habit.id)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.value, 20)

        try repository.upsertEntry(habitID: habit.id, dayKey: day1, value: 0)
        XCTAssertTrue(try repository.fetchEntries(for: habit.id).isEmpty)

        try repository.upsertEntry(habitID: habit.id, dayKey: day2, value: 5)
        try repository.upsertEntry(habitID: habit.id, dayKey: day2, value: -1)
        XCTAssertTrue(try repository.fetchEntries(for: habit.id).isEmpty)

        // Удаление для несуществующей привычки не падает, а вставка — сообщает об ошибке.
        XCTAssertNoThrow(try repository.upsertEntry(habitID: UUID(), dayKey: day1, value: 0))
        XCTAssertThrowsError(try repository.upsertEntry(habitID: UUID(), dayKey: day1, value: 1)) { error in
            XCTAssertNotNil(error as? HabitRepositoryError)
        }
    }

    func testFetchEntriesByDateRange() throws {
        let oct10 = DayKey(year: 2026, month: 10, day: 10)
        let oct15 = DayKey(year: 2026, month: 10, day: 15)
        let oct20 = DayKey(year: 2026, month: 10, day: 20)
        let oct25 = DayKey(year: 2026, month: 10, day: 25)

        let habit = Habit(title: "Зарядка", emoji: "💪", theme: .amber, createdAt: oct10)
        try repository.saveHabit(habit)

        try repository.upsertEntry(habitID: habit.id, dayKey: oct25, value: 1)
        try repository.upsertEntry(habitID: habit.id, dayKey: oct10, value: 1)
        try repository.upsertEntry(habitID: habit.id, dayKey: oct20, value: 1)
        try repository.upsertEntry(habitID: habit.id, dayKey: oct15, value: 1)

        let rangeEntries = try repository.fetchEntries(from: oct15, to: oct20)
        XCTAssertEqual(rangeEntries.map(\.dayKey), [oct15, oct20])

        let reversedRange = try repository.fetchEntries(from: oct20, to: oct15)
        XCTAssertTrue(reversedRange.isEmpty)
    }

    func testDeleteHabitCascadesEntries() throws {
        let day1 = DayKey(year: 2026, month: 10, day: 19)
        let day2 = DayKey(year: 2026, month: 10, day: 20)

        let habitA = Habit(title: "Зарядка", emoji: "💪", theme: .amber, createdAt: day1, sortOrder: 0)
        let habitB = Habit(title: "Без сладкого", emoji: "🍩", theme: .violet, createdAt: day1, sortOrder: 1)

        try repository.saveHabit(habitA)
        try repository.saveHabit(habitB)

        try repository.upsertEntry(habitID: habitA.id, dayKey: day1, value: 1)
        try repository.upsertEntry(habitID: habitA.id, dayKey: day2, value: 1)
        try repository.upsertEntry(habitID: habitB.id, dayKey: day1, value: 1)

        try repository.deleteHabit(id: habitA.id)

        XCTAssertEqual(try repository.fetchHabits(includeArchived: true), [habitB])
        XCTAssertTrue(try repository.fetchEntries(for: habitA.id).isEmpty)

        let remainingEntries = try repository.fetchAllEntries()
        XCTAssertEqual(remainingEntries.count, 1)
        XCTAssertEqual(remainingEntries.first?.habitID, habitB.id)

        let verifyContext = ModelContext(container)
        let rawEntryCount = try verifyContext.fetchCount(FetchDescriptor<HabitEntryRecord>())
        XCTAssertEqual(rawEntryCount, 1)
    }

    func testSeedDataServiceSeedsOnceAndDoesNotReseedAfterDeletion() throws {
        let suiteName = "HabitCalendarTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let engine = CalendarEngine(
            calendar: CalendarEngine.makeDefaultCalendar(
                timeZone: TimeZone(secondsFromGMT: 0)!,
                locale: Locale(identifier: "ru_RU")
            )
        )
        let referenceDay = DayKey(year: 2026, month: 10, day: 21)
        let seedService = SeedDataService(userDefaults: defaults)

        try seedService.seedIfNeeded(into: repository, referenceDay: referenceDay, calendarEngine: engine)
        let seededHabits = try repository.fetchHabits(includeArchived: true)
        XCTAssertEqual(seededHabits.count, 3)
        XCTAssertFalse(try repository.fetchAllEntries().isEmpty)

        for habit in seededHabits {
            try repository.deleteHabit(id: habit.id)
        }
        XCTAssertTrue(try repository.fetchHabits(includeArchived: true).isEmpty)

        try seedService.seedIfNeeded(into: repository, referenceDay: referenceDay, calendarEngine: engine)
        XCTAssertTrue(try repository.fetchHabits(includeArchived: true).isEmpty)
    }

    func testFetchHabitByIDReturnsMatchingHabitOrNil() throws {
        let day = DayKey(year: 2026, month: 10, day: 15)
        let active = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            createdAt: day,
            isArchived: false,
            sortOrder: 0
        )
        let archived = Habit(
            title: "Архивная",
            emoji: "📦",
            theme: .indigo,
            createdAt: day,
            isArchived: true,
            sortOrder: 1
        )

        try repository.saveHabit(active)
        try repository.saveHabit(archived)

        XCTAssertEqual(try repository.fetchHabit(id: active.id), active)
        XCTAssertEqual(try repository.fetchHabit(id: archived.id), archived)
        XCTAssertNil(try repository.fetchHabit(id: UUID()))
    }

    func testSaveHabitsPerformsAtomicBatchReorder() throws {
        let day = DayKey(year: 2026, month: 10, day: 10)
        var habitA = Habit(title: "Первая", emoji: "1️⃣", theme: .amber, createdAt: day, sortOrder: 0)
        var habitB = Habit(title: "Вторая", emoji: "2️⃣", theme: .blue, createdAt: day, sortOrder: 1)
        var habitC = Habit(title: "Третья", emoji: "3️⃣", theme: .mint, createdAt: day, sortOrder: 2)

        try repository.saveHabits([habitA, habitB, habitC])
        XCTAssertEqual(try repository.fetchHabits(includeArchived: true), [habitA, habitB, habitC])

        // Пустой пакет не должен менять данные или выбрасывать ошибку.
        XCTAssertNoThrow(try repository.saveHabits([]))

        habitC.sortOrder = 0
        habitB.sortOrder = 1
        habitA.sortOrder = 2

        try repository.saveHabits([habitC, habitB, habitA])

        let reordered = try repository.fetchHabits(includeArchived: true)
        XCTAssertEqual(reordered, [habitC, habitB, habitA])
    }

    func testReplaceAllDeduplicatesHabitsAndEntriesAndFiltersInvalidOrOrphanEntries() throws {
        let day1 = DayKey(year: 2026, month: 10, day: 18)
        let day2 = DayKey(year: 2026, month: 10, day: 19)

        // Предварительно сохраняем старую привычку, чтобы убедиться в полной замене.
        let staleHabit = Habit(title: "Старая", emoji: "🧹", theme: .coral, createdAt: day1)
        try repository.saveHabit(staleHabit)
        try repository.upsertEntry(habitID: staleHabit.id, dayKey: day1, value: 1)

        let sharedID = UUID()
        let firstVersion = Habit(
            id: sharedID,
            title: "Чтение (старое)",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            createdAt: day1,
            sortOrder: 0
        )
        let latestVersion = Habit(
            id: sharedID,
            title: "Чтение (актуальное)",
            emoji: "📚",
            theme: .violet,
            goalType: .counter(target: 25, unit: "стр"),
            createdAt: day1,
            sortOrder: 0
        )
        let secondHabit = Habit(
            title: "Вода",
            emoji: "💧",
            theme: .mint,
            goalType: .counter(target: 8, unit: "стак"),
            createdAt: day1,
            sortOrder: 1
        )

        let orphanHabitID = UUID()
        let entries: [HabitEntry] = [
            // Дубликат (sharedID, day1): 5 -> 18 -> 12, должно остаться максимальное значение 18.
            HabitEntry(habitID: sharedID, dayKey: day1, value: 5),
            HabitEntry(habitID: sharedID, dayKey: day1, value: 18),
            HabitEntry(habitID: sharedID, dayKey: day1, value: 12),
            // Нулевое и отрицательное (сжимается в 0) значения должны игнорироваться.
            HabitEntry(habitID: sharedID, dayKey: day2, value: 0),
            HabitEntry(habitID: secondHabit.id, dayKey: day2, value: -3),
            // Валидная запись для второй привычки.
            HabitEntry(habitID: secondHabit.id, dayKey: day1, value: 8),
            // Запись-сирота без соответствующей привычки.
            HabitEntry(habitID: orphanHabitID, dayKey: day1, value: 1)
        ]

        try repository.replaceAll(habits: [firstVersion, secondHabit, latestVersion], entries: entries)

        let storedHabits = try repository.fetchHabits(includeArchived: true)
        XCTAssertEqual(storedHabits, [latestVersion, secondHabit])

        let storedEntries = try repository.fetchAllEntries()
        XCTAssertEqual(storedEntries.count, 2)

        let firstHabitEntries = try repository.fetchEntries(for: sharedID)
        XCTAssertEqual(firstHabitEntries.count, 1)
        XCTAssertEqual(firstHabitEntries.first?.dayKey, day1)
        XCTAssertEqual(firstHabitEntries.first?.value, 18)

        let secondHabitEntries = try repository.fetchEntries(for: secondHabit.id)
        XCTAssertEqual(secondHabitEntries.count, 1)
        XCTAssertEqual(secondHabitEntries.first?.dayKey, day1)
        XCTAssertEqual(secondHabitEntries.first?.value, 8)
    }
}
