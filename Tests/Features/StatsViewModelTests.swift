import SwiftData
import XCTest
@testable import HabitCalendar

fileprivate final class StatsMutableClock: ClockProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var currentDate: Date

    init(now: Date) {
        self.currentDate = now
    }

    var now: Date {
        lock.withLock { currentDate }
    }

    func setNow(_ newDate: Date) {
        lock.withLock { currentDate = newDate }
    }
}

@MainActor
final class StatsViewModelTests: XCTestCase {
    private func makeSUT(
        referenceDay: DayKey = DayKey(year: 2026, month: 10, day: 25)
    ) throws -> (
        container: AppContainer,
        viewModel: StatsViewModel,
        clock: StatsMutableClock,
        today: DayKey
    ) {
        let utc = TimeZone(secondsFromGMT: 0)!
        let engine = CalendarEngine(
            calendar: CalendarEngine.makeDefaultCalendar(timeZone: utc, locale: Locale(identifier: "ru_RU"))
        )
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let modelContainer = try ModelContainer(
            for: HabitRecord.self, HabitEntryRecord.self,
            configurations: config
        )
        let repository = SwiftDataHabitRepository(container: modelContainer)
        let clock = StatsMutableClock(now: engine.noonDate(for: referenceDay))
        let container = AppContainer(
            modelContainer: modelContainer,
            swiftDataRepository: repository,
            calendarEngine: engine,
            clock: clock,
            notifications: NoOpNotificationService(),
            haptics: NoOpHapticService()
        )
        let viewModel = StatsViewModel(container: container)
        return (container, viewModel, clock, referenceDay)
    }

    func testLoadWithEmptyRepositorySetsHasActiveHabitsFalse() throws {
        let (_, viewModel, _, _) = try makeSUT()

        viewModel.load()

        XCTAssertFalse(viewModel.hasActiveHabits)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.selectedPeriod, .month)
        XCTAssertEqual(viewModel.summary?.periodDays, 30)
        XCTAssertEqual(viewModel.summary?.totalCompletedCheckIns, 0)
        XCTAssertEqual(viewModel.summary?.perfectDaysCount, 0)
        XCTAssertEqual(viewModel.summary?.heatmapDays.count, 84)
        XCTAssertEqual(viewModel.summary?.topHabits.isEmpty, true)
    }

    func testLoadExcludesArchivedHabitsAndComputesStreakRanking() throws {
        let (container, viewModel, _, today) = try makeSUT()
        let createdAt = DayKey(year: 2026, month: 10, day: 1)

        let strongHabit = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: createdAt,
            sortOrder: 0
        )
        let weakHabit = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .binary,
            schedule: .daily,
            createdAt: createdAt,
            sortOrder: 1
        )
        let archivedHabit = Habit(
            title: "Архив",
            emoji: "📦",
            theme: .indigo,
            goalType: .binary,
            schedule: .daily,
            createdAt: createdAt,
            isArchived: true,
            sortOrder: 2
        )

        try container.repository.saveHabit(strongHabit)
        try container.repository.saveHabit(weakHabit)
        try container.repository.saveHabit(archivedHabit)

        for offset in (-4)...0 {
            let day = container.calendarEngine.addingDays(offset, to: today)
            try container.repository.upsertEntry(habitID: strongHabit.id, dayKey: day, value: 1)
            try container.repository.upsertEntry(habitID: archivedHabit.id, dayKey: day, value: 1)
        }
        try container.repository.upsertEntry(habitID: weakHabit.id, dayKey: today, value: 1)

        viewModel.load()

        XCTAssertTrue(viewModel.hasActiveHabits)
        let summary = try XCTUnwrap(viewModel.summary)
        XCTAssertEqual(summary.totalCompletedCheckIns, 6)
        XCTAssertEqual(summary.perfectDaysCount, 1) // Только сегодня выполнены обе активные привычки
        XCTAssertEqual(summary.topHabits.map(\.habit.id), [strongHabit.id, weakHabit.id])
        XCTAssertEqual(summary.topHabits.first?.streakSummary.current, 5)
    }

    func testSelectPeriodSwitchesBetweenWeekAndMonth() throws {
        let (container, viewModel, _, today) = try makeSUT()
        let habit = Habit(
            title: "Вода",
            emoji: "💧",
            theme: .mint,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 9, day: 1)
        )
        try container.repository.saveHabit(habit)

        // 1 отметка в последние 7 дней (сегодня) и 2 более ранние в 30-дневном окне.
        try container.repository.upsertEntry(habitID: habit.id, dayKey: today, value: 1)
        try container.repository.upsertEntry(
            habitID: habit.id,
            dayKey: container.calendarEngine.addingDays(-12, to: today),
            value: 1
        )
        try container.repository.upsertEntry(
            habitID: habit.id,
            dayKey: container.calendarEngine.addingDays(-20, to: today),
            value: 1
        )

        viewModel.load()
        XCTAssertEqual(viewModel.selectedPeriod, .month)
        XCTAssertEqual(viewModel.summary?.periodDays, 30)
        XCTAssertEqual(viewModel.summary?.totalCompletedCheckIns, 3)

        viewModel.selectPeriod(.week)
        XCTAssertEqual(viewModel.selectedPeriod, .week)
        XCTAssertEqual(viewModel.summary?.periodDays, 7)
        XCTAssertEqual(viewModel.summary?.totalCompletedCheckIns, 1)

        // Повторный выбор того же периода безопасен и сохраняет состояние.
        viewModel.selectPeriod(.week)
        XCTAssertEqual(viewModel.selectedPeriod, .week)
        XCTAssertEqual(viewModel.summary?.totalCompletedCheckIns, 1)

        viewModel.selectPeriod(.month)
        XCTAssertEqual(viewModel.summary?.periodDays, 30)
        XCTAssertEqual(viewModel.summary?.totalCompletedCheckIns, 3)
    }

    func testSyncIfNeededReloadsOnDataRevisionChangeAndMidnightRollover() throws {
        let day1 = DayKey(year: 2026, month: 10, day: 25)
        let day2 = DayKey(year: 2026, month: 10, day: 26)
        let (container, viewModel, clock, _) = try makeSUT(referenceDay: day1)

        let habit = Habit(
            title: "Медитация",
            emoji: "🧘",
            theme: .violet,
            goalType: .binary,
            schedule: .daily,
            createdAt: day1
        )
        try container.repository.saveHabit(habit)

        // Первичная загрузка через syncIfNeeded.
        viewModel.syncIfNeeded()
        XCTAssertTrue(viewModel.hasActiveHabits)
        XCTAssertEqual(viewModel.summary?.totalCompletedCheckIns, 0)
        XCTAssertEqual(viewModel.summary?.heatmapDays.last?.dayKey, day1)

        // Добавляем отметку и повышаем ревизию контейнера -> syncIfNeeded обновляет сводку.
        try container.repository.upsertEntry(habitID: habit.id, dayKey: day1, value: 1)
        container.notifyDataChanged()

        viewModel.syncIfNeeded()
        XCTAssertEqual(viewModel.summary?.totalCompletedCheckIns, 1)
        XCTAssertEqual(viewModel.summary?.perfectDaysCount, 1)

        // Переводим часы на следующий день без изменения dataRevision -> syncIfNeeded видит смену дня.
        clock.setNow(container.calendarEngine.noonDate(for: day2))
        viewModel.syncIfNeeded()
        XCTAssertEqual(viewModel.summary?.heatmapDays.last?.dayKey, day2)
        XCTAssertEqual(viewModel.summary?.heatmapDays.last?.isToday, true)
    }
}
