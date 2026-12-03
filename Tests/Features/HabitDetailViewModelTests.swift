import SwiftData
import XCTest
@testable import HabitCalendar

fileprivate final class MutableClock: ClockProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var currentDate: Date

    init(now: Date) {
        self.currentDate = now
    }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return currentDate
    }

    func setNow(_ newDate: Date) {
        lock.lock()
        defer { lock.unlock() }
        currentDate = newDate
    }
}

@MainActor
private final class SpyHaptics: HapticsProviding {
    private(set) var impactLightCount = 0
    private(set) var notifySuccessCount = 0
    private(set) var selectionChangedCount = 0

    nonisolated init() {}

    func impactLight() {
        impactLightCount += 1
    }

    func notifySuccess() {
        notifySuccessCount += 1
    }

    func selectionChanged() {
        selectionChangedCount += 1
    }
}

@MainActor
final class HabitDetailViewModelTests: XCTestCase {
    private struct TestFixture {
        let modelContainer: ModelContainer
        let repository: SwiftDataHabitRepository
        let clock: MutableClock
        let haptics: SpyHaptics
        let appContainer: AppContainer
        let referenceDay: DayKey
    }

    func testMonthNavigationRespectsCurrentMonthLimitAndReloadsSummary() throws {
        let jan15 = DayKey(year: 2026, month: 1, day: 15)
        let dec20 = DayKey(year: 2025, month: 12, day: 20)
        let fixture = try makeFixture(referenceDay: jan15)

        let habit = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: dec20
        )
        try fixture.repository.saveHabit(habit)
        try fixture.repository.upsertEntry(habitID: habit.id, dayKey: dec20, value: 1)
        try fixture.repository.upsertEntry(habitID: habit.id, dayKey: jan15, value: 1)

        let viewModel = HabitDetailViewModel(habitID: habit.id, container: fixture.appContainer)
        viewModel.load()

        XCTAssertEqual(viewModel.displayedYear, 2026)
        XCTAssertEqual(viewModel.displayedMonth, 1)
        XCTAssertEqual(viewModel.monthTitle, "Январь 2026")
        XCTAssertFalse(viewModel.canGoNextMonth)
        XCTAssertEqual(viewModel.monthSummary?.completedCount, 1)

        // Нельзя уйти дальше текущего месяца
        viewModel.nextMonth()
        XCTAssertEqual(viewModel.displayedYear, 2026)
        XCTAssertEqual(viewModel.displayedMonth, 1)

        // Переход через границу года назад
        viewModel.previousMonth()
        XCTAssertEqual(viewModel.displayedYear, 2025)
        XCTAssertEqual(viewModel.displayedMonth, 12)
        XCTAssertEqual(viewModel.monthTitle, "Декабрь 2025")
        XCTAssertTrue(viewModel.canGoNextMonth)
        XCTAssertEqual(viewModel.monthSummary?.year, 2025)
        XCTAssertEqual(viewModel.monthSummary?.month, 12)
        XCTAssertEqual(viewModel.monthSummary?.completedCount, 1)

        // Возврат к текущему месяцу
        viewModel.nextMonth()
        XCTAssertEqual(viewModel.displayedYear, 2026)
        XCTAssertEqual(viewModel.displayedMonth, 1)
        XCTAssertFalse(viewModel.canGoNextMonth)
    }

    func testToggleOrIncrementBinaryPastAndTodayDays() throws {
        let oct19 = DayKey(year: 2026, month: 10, day: 19)
        let oct21 = DayKey(year: 2026, month: 10, day: 21)
        let fixture = try makeFixture(referenceDay: oct21)

        let habit = Habit(
            title: "Медитация",
            emoji: "🧘",
            theme: .violet,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        try fixture.repository.saveHabit(habit)

        let viewModel = HabitDetailViewModel(habitID: habit.id, container: fixture.appContainer)
        viewModel.load()
        let initialRevision = fixture.appContainer.dataRevision

        // Отметка прошедшего дня
        viewModel.toggleOrIncrement(dayKey: oct19)
        XCTAssertEqual(fixture.appContainer.dataRevision, initialRevision + 1)
        XCTAssertEqual(fixture.haptics.notifySuccessCount, 1)
        XCTAssertEqual(
            try fixture.repository.fetchEntries(for: habit.id).first(where: { $0.dayKey == oct19 })?.value,
            1
        )
        XCTAssertEqual(
            viewModel.monthSummary?.days.first(where: { $0.dayKey == oct19 })?.isCompleted,
            true
        )

        // Повторное нажатие снимает отметку
        viewModel.toggleOrIncrement(dayKey: oct19)
        XCTAssertEqual(fixture.appContainer.dataRevision, initialRevision + 2)
        XCTAssertEqual(fixture.haptics.impactLightCount, 1)
        XCTAssertNil(
            try fixture.repository.fetchEntries(for: habit.id).first(where: { $0.dayKey == oct19 })
        )

        // Отметка сегодняшнего дня
        viewModel.toggleOrIncrement(dayKey: oct21)
        XCTAssertEqual(viewModel.todayValue, 1)
        XCTAssertEqual(fixture.haptics.notifySuccessCount, 2)
        XCTAssertEqual(
            viewModel.monthSummary?.days.first(where: { $0.dayKey == oct21 })?.isCompleted,
            true
        )
    }

    func testToggleOrIncrementCounterIncrementsWithoutResetAndCapsAtMax() throws {
        let oct21 = DayKey(year: 2026, month: 10, day: 21)
        let fixture = try makeFixture(referenceDay: oct21)

        let habit = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 3, unit: "стр"),
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        try fixture.repository.saveHabit(habit)

        let viewModel = HabitDetailViewModel(habitID: habit.id, container: fixture.appContainer)
        viewModel.load()

        viewModel.toggleOrIncrement(dayKey: oct21)
        XCTAssertEqual(viewModel.todayValue, 1)
        XCTAssertEqual(viewModel.todayCounterText, "1 / 3 стр")
        XCTAssertEqual(fixture.haptics.impactLightCount, 1)
        XCTAssertEqual(fixture.haptics.notifySuccessCount, 0)

        viewModel.toggleOrIncrement(dayKey: oct21)
        XCTAssertEqual(viewModel.todayValue, 2)
        XCTAssertEqual(fixture.haptics.impactLightCount, 2)

        viewModel.toggleOrIncrement(dayKey: oct21)
        XCTAssertEqual(viewModel.todayValue, 3)
        XCTAssertEqual(viewModel.todayCounterText, "3 / 3 стр")
        XCTAssertEqual(fixture.haptics.notifySuccessCount, 1)
        XCTAssertEqual(
            viewModel.monthSummary?.days.first(where: { $0.dayKey == oct21 })?.isCompleted,
            true
        )

        // В v1.1 при значении >= target следующее нажатие продолжает +1 и не сбрасывает день в 0.
        viewModel.toggleOrIncrement(dayKey: oct21)
        XCTAssertEqual(viewModel.todayValue, 4)
        XCTAssertEqual(viewModel.todayCounterText, "4 / 3 стр")
        XCTAssertEqual(fixture.haptics.impactLightCount, 3)
        XCTAssertEqual(fixture.haptics.notifySuccessCount, 1)
        XCTAssertEqual(
            try fixture.repository.fetchEntries(for: habit.id).first(where: { $0.dayKey == oct21 })?.value,
            4
        )

        // Ограничение сверху на 9999.
        try fixture.repository.upsertEntry(habitID: habit.id, dayKey: oct21, value: 9999)
        viewModel.load()
        let revisionAtMax = fixture.appContainer.dataRevision
        let impactBeforeMaxTap = fixture.haptics.impactLightCount
        let successBeforeMaxTap = fixture.haptics.notifySuccessCount

        viewModel.toggleOrIncrement(dayKey: oct21)

        XCTAssertEqual(viewModel.todayValue, 9999)
        XCTAssertEqual(fixture.appContainer.dataRevision, revisionAtMax)
        XCTAssertEqual(fixture.haptics.impactLightCount, impactBeforeMaxTap)
        XCTAssertEqual(fixture.haptics.notifySuccessCount, successBeforeMaxTap)
    }

    func testToggleOrIncrementIgnoresFutureDays() throws {
        let oct21 = DayKey(year: 2026, month: 10, day: 21)
        let oct22 = DayKey(year: 2026, month: 10, day: 22)
        let nov01 = DayKey(year: 2026, month: 11, day: 1)
        let fixture = try makeFixture(referenceDay: oct21)

        let habit = Habit(
            title: "Вода",
            emoji: "💧",
            theme: .mint,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        try fixture.repository.saveHabit(habit)

        let viewModel = HabitDetailViewModel(habitID: habit.id, container: fixture.appContainer)
        viewModel.load()
        let revisionBefore = fixture.appContainer.dataRevision

        viewModel.toggleOrIncrement(dayKey: oct22)
        viewModel.toggleOrIncrement(dayKey: nov01)

        XCTAssertEqual(fixture.appContainer.dataRevision, revisionBefore)
        XCTAssertEqual(fixture.haptics.impactLightCount, 0)
        XCTAssertEqual(fixture.haptics.notifySuccessCount, 0)
        XCTAssertTrue(try fixture.repository.fetchEntries(for: habit.id).isEmpty)
    }

    func testAdjustTodayCounterIncrementsDecrementsAndClampsAtZero() throws {
        let oct21 = DayKey(year: 2026, month: 10, day: 21)
        let fixture = try makeFixture(referenceDay: oct21)

        let habit = Habit(
            title: "Отжимания",
            emoji: "🔥",
            theme: .coral,
            goalType: .counter(target: 5, unit: "раз"),
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        try fixture.repository.saveHabit(habit)

        let viewModel = HabitDetailViewModel(habitID: habit.id, container: fixture.appContainer)
        viewModel.load()
        let initialRevision = fixture.appContainer.dataRevision

        // Уменьшение ниже 0 не уходит в минус
        viewModel.adjustToday(delta: -1)
        XCTAssertEqual(viewModel.todayValue, 0)
        XCTAssertEqual(fixture.appContainer.dataRevision, initialRevision)
        XCTAssertTrue(try fixture.repository.fetchEntries(for: habit.id).isEmpty)

        viewModel.adjustToday(delta: 2)
        XCTAssertEqual(viewModel.todayValue, 2)
        XCTAssertEqual(viewModel.todayCounterText, "2 / 5 раз")
        XCTAssertEqual(fixture.haptics.impactLightCount, 1)

        viewModel.adjustToday(delta: 3)
        XCTAssertEqual(viewModel.todayValue, 5)
        XCTAssertEqual(viewModel.todayCounterText, "5 / 5 раз")
        XCTAssertEqual(fixture.haptics.notifySuccessCount, 1)
        XCTAssertEqual(viewModel.streakSummary?.current, 1)

        viewModel.adjustToday(delta: -2)
        XCTAssertEqual(viewModel.todayValue, 3)
        XCTAssertEqual(fixture.haptics.impactLightCount, 2)

        viewModel.adjustToday(delta: -10)
        XCTAssertEqual(viewModel.todayValue, 0)
        XCTAssertTrue(try fixture.repository.fetchEntries(for: habit.id).isEmpty)
    }

    func testAdjustTodayBinaryClamping() throws {
        let oct21 = DayKey(year: 2026, month: 10, day: 21)
        let fixture = try makeFixture(referenceDay: oct21)

        let habit = Habit(
            title: "Без сахара",
            emoji: "🥗",
            theme: .indigo,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        try fixture.repository.saveHabit(habit)

        let viewModel = HabitDetailViewModel(habitID: habit.id, container: fixture.appContainer)
        viewModel.load()

        // От 0 вниз остаётся 0
        viewModel.adjustToday(delta: -1)
        XCTAssertEqual(viewModel.todayValue, 0)

        // Первый + переводит в 1
        viewModel.adjustToday(delta: 1)
        XCTAssertEqual(viewModel.todayValue, 1)
        XCTAssertEqual(fixture.haptics.notifySuccessCount, 1)
        let revisionAfterComplete = fixture.appContainer.dataRevision

        // Повторный + зажимается в 1 и не дублирует запись
        viewModel.adjustToday(delta: 1)
        viewModel.adjustToday(delta: 5)
        XCTAssertEqual(viewModel.todayValue, 1)
        XCTAssertEqual(fixture.appContainer.dataRevision, revisionAfterComplete)
        XCTAssertEqual(
            try fixture.repository.fetchEntries(for: habit.id).first(where: { $0.dayKey == oct21 })?.value,
            1
        )

        // Минус возвращает в 0, повторный минус остаётся 0
        viewModel.adjustToday(delta: -1)
        XCTAssertEqual(viewModel.todayValue, 0)
        XCTAssertEqual(fixture.haptics.impactLightCount, 1)
        XCTAssertTrue(try fixture.repository.fetchEntries(for: habit.id).isEmpty)

        viewModel.adjustToday(delta: -3)
        XCTAssertEqual(viewModel.todayValue, 0)
        XCTAssertTrue(try fixture.repository.fetchEntries(for: habit.id).isEmpty)

        // Завышенное значение из хранилища тоже нормализуется к 1 при +
        try fixture.repository.upsertEntry(habitID: habit.id, dayKey: oct21, value: 4)
        viewModel.load()
        viewModel.adjustToday(delta: 1)
        XCTAssertEqual(viewModel.todayValue, 1)
        XCTAssertEqual(
            try fixture.repository.fetchEntries(for: habit.id).first(where: { $0.dayKey == oct21 })?.value,
            1
        )
    }

    func testLoadSupportsArchivedHabitAndComputesBestStreakText() throws {
        let oct21 = DayKey(year: 2026, month: 10, day: 21)
        let fixture = try makeFixture(referenceDay: oct21)

        let habit = Habit(
            title: "Архивная цель",
            emoji: "📦",
            theme: .mint,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 15),
            isArchived: true
        )
        try fixture.repository.saveHabit(habit)
        try fixture.repository.upsertEntry(habitID: habit.id, dayKey: DayKey(year: 2026, month: 10, day: 15), value: 1)
        try fixture.repository.upsertEntry(habitID: habit.id, dayKey: DayKey(year: 2026, month: 10, day: 16), value: 1)
        try fixture.repository.upsertEntry(habitID: habit.id, dayKey: DayKey(year: 2026, month: 10, day: 17), value: 1)
        try fixture.repository.upsertEntry(habitID: habit.id, dayKey: oct21, value: 1)

        let viewModel = HabitDetailViewModel(habitID: habit.id, container: fixture.appContainer)
        viewModel.load()

        XCTAssertEqual(viewModel.habit?.id, habit.id)
        XCTAssertEqual(viewModel.streakSummary?.current, 1)
        XCTAssertEqual(viewModel.streakSummary?.best, 3)
        XCTAssertEqual(viewModel.bestStreakText, "Рекорд: 3 дня")
    }

    func testHandleDayTapOnCounterHabitSelectsFirstThenIncrements() throws {
        let oct19 = DayKey(year: 2026, month: 10, day: 19)
        let oct21 = DayKey(year: 2026, month: 10, day: 21)
        let fixture = try makeFixture(referenceDay: oct21)

        let habit = Habit(
            title: "Отжимания",
            emoji: "🔥",
            theme: .coral,
            goalType: .counter(target: 5, unit: "раз"),
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        try fixture.repository.saveHabit(habit)

        let viewModel = HabitDetailViewModel(habitID: habit.id, container: fixture.appContainer)
        viewModel.load()
        XCTAssertEqual(viewModel.selectedDayForCounter, oct21)

        // Первое нажатие на другой день только выбирает его без изменения значения.
        viewModel.handleDayTap(oct19)
        XCTAssertEqual(viewModel.selectedDayForCounter, oct19)
        XCTAssertEqual(viewModel.activeSelectedDay, oct19)
        XCTAssertEqual(viewModel.selectedDayValue, 0)
        XCTAssertEqual(fixture.haptics.selectionChangedCount, 1)
        XCTAssertEqual(fixture.haptics.impactLightCount, 0)
        XCTAssertTrue(try fixture.repository.fetchEntries(for: habit.id).isEmpty)

        // Повторное нажатие на уже выбранный день увеличивает счётчик на +1.
        viewModel.handleDayTap(oct19)
        XCTAssertEqual(viewModel.selectedDayForCounter, oct19)
        XCTAssertEqual(viewModel.selectedDayValue, 1)
        XCTAssertEqual(fixture.haptics.impactLightCount, 1)
        XCTAssertEqual(
            try fixture.repository.fetchEntries(for: habit.id).first(where: { $0.dayKey == oct19 })?.value,
            1
        )

        // Третье нажатие продолжает инкремент.
        viewModel.handleDayTap(oct19)
        XCTAssertEqual(viewModel.selectedDayValue, 2)

        // Нажатие на другой день (сегодня) переключает выбор, не меняя сегодняшнее значение.
        viewModel.handleDayTap(oct21)
        XCTAssertEqual(viewModel.selectedDayForCounter, oct21)
        XCTAssertEqual(viewModel.todayValue, 0)
        XCTAssertEqual(viewModel.selectedDayValue, 0)
        XCTAssertEqual(fixture.haptics.selectionChangedCount, 2)
    }

    func testSelectDayAdjustCompleteResetAndHeaderText() throws {
        let oct18 = DayKey(year: 2026, month: 10, day: 18)
        let oct20 = DayKey(year: 2026, month: 10, day: 20)
        let oct21 = DayKey(year: 2026, month: 10, day: 21)
        let oct22 = DayKey(year: 2026, month: 10, day: 22)
        let fixture = try makeFixture(referenceDay: oct21)

        let habit = Habit(
            title: "Пить воду",
            emoji: "💧",
            theme: .mint,
            goalType: .counter(target: 5, unit: "стак"),
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        try fixture.repository.saveHabit(habit)

        let viewModel = HabitDetailViewModel(habitID: habit.id, container: fixture.appContainer)
        viewModel.load()

        XCTAssertEqual(viewModel.selectedDayHeaderText, "Сегодня")
        XCTAssertTrue(viewModel.isSelectedDayToday)

        // Будущий день игнорируется.
        viewModel.selectDay(oct22)
        XCTAssertEqual(viewModel.activeSelectedDay, oct21)
        XCTAssertEqual(viewModel.selectedDayHeaderText, "Сегодня")

        // Вчерашний день.
        viewModel.selectDay(oct20)
        XCTAssertEqual(viewModel.activeSelectedDay, oct20)
        XCTAssertEqual(viewModel.selectedDayHeaderText, "Вчера")
        XCTAssertFalse(viewModel.isSelectedDayToday)

        // Более ранний день отображает дату.
        viewModel.selectDay(oct18)
        XCTAssertEqual(viewModel.activeSelectedDay, oct18)
        XCTAssertEqual(
            viewModel.selectedDayHeaderText,
            fixture.appContainer.calendarEngine.dayMonthTitle(for: oct18)
        )
        XCTAssertNotEqual(viewModel.selectedDayHeaderText, "Сегодня")
        XCTAssertNotEqual(viewModel.selectedDayHeaderText, "Вчера")

        // Изменение значения для выбранного дня.
        viewModel.adjustSelectedDay(delta: 2)
        XCTAssertEqual(viewModel.selectedDayValue, 2)
        XCTAssertEqual(viewModel.selectedDayCounterText, "2 / 5 стак")
        XCTAssertFalse(viewModel.isSelectedDayCompleted)
        XCTAssertEqual(viewModel.todayValue, 0)

        viewModel.adjustSelectedDay(delta: -5)
        XCTAssertEqual(viewModel.selectedDayValue, 0)

        // Доведение до цели и защита от уменьшения сверх цели.
        viewModel.completeSelectedDay()
        XCTAssertEqual(viewModel.selectedDayValue, 5)
        XCTAssertTrue(viewModel.isSelectedDayCompleted)

        viewModel.adjustSelectedDay(delta: 2)
        XCTAssertEqual(viewModel.selectedDayValue, 7)
        let revisionBeforeCompleteNoOp = fixture.appContainer.dataRevision
        viewModel.completeSelectedDay()
        XCTAssertEqual(viewModel.selectedDayValue, 7)
        XCTAssertEqual(fixture.appContainer.dataRevision, revisionBeforeCompleteNoOp)

        // Сброс выбранного дня в 0.
        viewModel.resetSelectedDay()
        XCTAssertEqual(viewModel.selectedDayValue, 0)
        XCTAssertFalse(viewModel.isSelectedDayCompleted)
        XCTAssertNil(
            try fixture.repository.fetchEntries(for: habit.id).first(where: { $0.dayKey == oct18 })
        )

        // Возврат выбора на сегодня.
        viewModel.selectToday()
        XCTAssertEqual(viewModel.activeSelectedDay, oct21)
        XCTAssertEqual(viewModel.selectedDayHeaderText, "Сегодня")
    }

    func testQuickCounterIncrementsForTargets() throws {
        let oct21 = DayKey(year: 2026, month: 10, day: 21)
        let fixture = try makeFixture(referenceDay: oct21)

        let target3Habit = Habit(
            title: "Подходы",
            emoji: "💪",
            theme: .amber,
            goalType: .counter(target: 3, unit: "раз"),
            createdAt: oct21
        )
        let target8Habit = Habit(
            title: "Вода",
            emoji: "💧",
            theme: .mint,
            goalType: .counter(target: 8, unit: "стак"),
            createdAt: oct21
        )
        let target20Habit = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            createdAt: oct21
        )
        let binaryHabit = Habit(
            title: "Медитация",
            emoji: "🧘",
            theme: .violet,
            goalType: .binary,
            createdAt: oct21
        )

        try fixture.repository.saveHabit(target3Habit)
        try fixture.repository.saveHabit(target8Habit)
        try fixture.repository.saveHabit(target20Habit)
        try fixture.repository.saveHabit(binaryHabit)

        let vm3 = HabitDetailViewModel(habitID: target3Habit.id, container: fixture.appContainer)
        vm3.load()
        XCTAssertEqual(vm3.quickCounterIncrements, [1])

        let vm8 = HabitDetailViewModel(habitID: target8Habit.id, container: fixture.appContainer)
        vm8.load()
        XCTAssertEqual(vm8.quickCounterIncrements, [1, 5])

        let vm20 = HabitDetailViewModel(habitID: target20Habit.id, container: fixture.appContainer)
        vm20.load()
        XCTAssertEqual(vm20.quickCounterIncrements, [1, 5, 10])

        let vmBinary = HabitDetailViewModel(habitID: binaryHabit.id, container: fixture.appContainer)
        vmBinary.load()
        XCTAssertEqual(vmBinary.quickCounterIncrements, [1])
    }

    func testSyncIfNeededSkipsRedundantLoadAndReloadsOnDayChange() throws {
        let oct21 = DayKey(year: 2026, month: 10, day: 21)
        let nov01 = DayKey(year: 2026, month: 11, day: 1)
        let fixture = try makeFixture(referenceDay: oct21)

        let habit = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        try fixture.repository.saveHabit(habit)

        let viewModel = HabitDetailViewModel(habitID: habit.id, container: fixture.appContainer)
        viewModel.load()
        XCTAssertTrue(viewModel.hasLoaded)
        XCTAssertEqual(viewModel.todayValue, 0)
        XCTAssertEqual(viewModel.displayedMonth, 10)

        // Записываем изменение напрямую в репозиторий БЕЗ notifyDataChanged -> syncIfNeeded пропускает повторную загрузку.
        try fixture.repository.upsertEntry(habitID: habit.id, dayKey: oct21, value: 1)
        viewModel.syncIfNeeded()
        XCTAssertEqual(viewModel.todayValue, 0)

        // После notifyDataChanged syncIfNeeded перечитывает данные.
        fixture.appContainer.notifyDataChanged()
        viewModel.syncIfNeeded()
        XCTAssertEqual(viewModel.todayValue, 1)

        // При смене календарного дня (и месяца) syncIfNeeded перезагружает состояние без изменения dataRevision.
        fixture.clock.setNow(fixture.appContainer.calendarEngine.noonDate(for: nov01))
        viewModel.syncIfNeeded()
        XCTAssertEqual(viewModel.displayedYear, 2026)
        XCTAssertEqual(viewModel.displayedMonth, 11)
        XCTAssertEqual(viewModel.selectedDayForCounter, nov01)
        XCTAssertEqual(viewModel.todayValue, 0)
    }

    func testSetSelectedDayValuePersistsClampsAndTriggersHaptics() throws {
        let oct19 = DayKey(year: 2026, month: 10, day: 19)
        let oct21 = DayKey(year: 2026, month: 10, day: 21)
        let fixture = try makeFixture(referenceDay: oct21)

        let counterHabit = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        try fixture.repository.saveHabit(counterHabit)

        let viewModel = HabitDetailViewModel(habitID: counterHabit.id, container: fixture.appContainer)
        viewModel.load()
        let initialRevision = fixture.appContainer.dataRevision

        // Частичное точное значение на сегодня -> impactLight
        viewModel.setSelectedDayValue(12)
        XCTAssertEqual(viewModel.selectedDayValue, 12)
        XCTAssertEqual(viewModel.todayValue, 12)
        XCTAssertEqual(fixture.appContainer.dataRevision, initialRevision + 1)
        XCTAssertEqual(fixture.haptics.impactLightCount, 1)
        XCTAssertEqual(fixture.haptics.notifySuccessCount, 0)
        XCTAssertEqual(
            try fixture.repository.fetchEntries(for: counterHabit.id).first(where: { $0.dayKey == oct21 })?.value,
            12
        )

        // Повторная установка того же значения — без лишней записи и тактильного отклика
        viewModel.setSelectedDayValue(12)
        XCTAssertEqual(fixture.appContainer.dataRevision, initialRevision + 1)
        XCTAssertEqual(fixture.haptics.impactLightCount, 1)

        // Достижение цели -> notifySuccess
        viewModel.setSelectedDayValue(25)
        XCTAssertEqual(viewModel.selectedDayValue, 25)
        XCTAssertTrue(viewModel.isSelectedDayCompleted)
        XCTAssertEqual(fixture.haptics.notifySuccessCount, 1)

        // Ограничение сверху до 9999
        viewModel.setSelectedDayValue(50_000)
        XCTAssertEqual(viewModel.selectedDayValue, 9999)
        XCTAssertEqual(
            try fixture.repository.fetchEntries(for: counterHabit.id).first(where: { $0.dayKey == oct21 })?.value,
            9999
        )

        // Ограничение снизу до 0 удаляет запись за выбранный день
        viewModel.setSelectedDayValue(-42)
        XCTAssertEqual(viewModel.selectedDayValue, 0)
        XCTAssertEqual(viewModel.todayValue, 0)
        XCTAssertNil(
            try fixture.repository.fetchEntries(for: counterHabit.id).first(where: { $0.dayKey == oct21 })
        )

        // Установка точного значения для выбранного прошедшего дня не затрагивает сегодня
        viewModel.selectDay(oct19)
        viewModel.setSelectedDayValue(20)
        XCTAssertEqual(viewModel.selectedDayValue, 20)
        XCTAssertEqual(viewModel.todayValue, 0)
        XCTAssertEqual(
            try fixture.repository.fetchEntries(for: counterHabit.id).first(where: { $0.dayKey == oct19 })?.value,
            20
        )

        // Для бинарной привычки значение нормализуется к 0 или 1
        let binaryHabit = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        try fixture.repository.saveHabit(binaryHabit)
        let binaryVM = HabitDetailViewModel(habitID: binaryHabit.id, container: fixture.appContainer)
        binaryVM.load()

        binaryVM.setSelectedDayValue(7)
        XCTAssertEqual(binaryVM.selectedDayValue, 1)
        binaryVM.setSelectedDayValue(-3)
        XCTAssertEqual(binaryVM.selectedDayValue, 0)
    }

    func testHandleMonthSwipeNavigatesRespectsLimitsAndUpdatesDirection() throws {
        let jan15 = DayKey(year: 2026, month: 1, day: 15)
        let fixture = try makeFixture(referenceDay: jan15)

        let habit = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2025, month: 11, day: 1)
        )
        try fixture.repository.saveHabit(habit)

        let viewModel = HabitDetailViewModel(habitID: habit.id, container: fixture.appContainer)
        viewModel.load()
        XCTAssertEqual(viewModel.displayedYear, 2026)
        XCTAssertEqual(viewModel.displayedMonth, 1)
        XCTAssertEqual(viewModel.lastMonthDirection, .forward)

        // Свайп влево на текущем месяце заблокирован
        XCTAssertFalse(viewModel.handleMonthSwipe(translationWidth: -64))
        XCTAssertEqual(viewModel.displayedYear, 2026)
        XCTAssertEqual(viewModel.displayedMonth, 1)
        XCTAssertEqual(fixture.haptics.selectionChangedCount, 0)

        // Небольшие сдвиги ниже порога 48pt игнорируются
        XCTAssertFalse(viewModel.handleMonthSwipe(translationWidth: -47))
        XCTAssertFalse(viewModel.handleMonthSwipe(translationWidth: 0))
        XCTAssertFalse(viewModel.handleMonthSwipe(translationWidth: 47))
        XCTAssertEqual(viewModel.displayedYear, 2026)
        XCTAssertEqual(viewModel.displayedMonth, 1)
        XCTAssertEqual(fixture.haptics.selectionChangedCount, 0)

        // Свайп вправо (>= 48) переходит на предыдущий месяц
        XCTAssertTrue(viewModel.handleMonthSwipe(translationWidth: 48))
        XCTAssertEqual(viewModel.displayedYear, 2025)
        XCTAssertEqual(viewModel.displayedMonth, 12)
        XCTAssertEqual(viewModel.lastMonthDirection, .backward)
        XCTAssertTrue(viewModel.canGoNextMonth)
        XCTAssertEqual(fixture.haptics.selectionChangedCount, 1)

        // Свайп влево (<= -48) с предыдущего месяца возвращает на текущий месяц
        XCTAssertTrue(viewModel.handleMonthSwipe(translationWidth: -48))
        XCTAssertEqual(viewModel.displayedYear, 2026)
        XCTAssertEqual(viewModel.displayedMonth, 1)
        XCTAssertEqual(viewModel.lastMonthDirection, .forward)
        XCTAssertFalse(viewModel.canGoNextMonth)
        XCTAssertEqual(fixture.haptics.selectionChangedCount, 2)
    }

    // MARK: - Helpers

    private func makeFixture(referenceDay: DayKey) throws -> TestFixture {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let modelContainer = try ModelContainer(
            for: HabitRecord.self, HabitEntryRecord.self,
            configurations: config
        )
        let repository = SwiftDataHabitRepository(container: modelContainer)
        let utc = TimeZone(secondsFromGMT: 0)!
        let calendarEngine = CalendarEngine(
            calendar: CalendarEngine.makeDefaultCalendar(
                timeZone: utc,
                locale: Locale(identifier: "ru_RU")
            )
        )
        let clock = MutableClock(now: calendarEngine.noonDate(for: referenceDay))
        let haptics = SpyHaptics()
        let appContainer = AppContainer(
            modelContainer: modelContainer,
            swiftDataRepository: repository,
            calendarEngine: calendarEngine,
            clock: clock,
            notifications: NoOpNotificationService(),
            haptics: haptics
        )

        return TestFixture(
            modelContainer: modelContainer,
            repository: repository,
            clock: clock,
            haptics: haptics,
            appContainer: appContainer,
            referenceDay: referenceDay
        )
    }
}
