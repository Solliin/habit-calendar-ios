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

fileprivate actor SpyNotificationService: NotificationScheduling {
    private(set) var syncedHabitIDs: [UUID] = []
    private(set) var removedHabitIDs: [UUID] = []

    func authorizationStatus() async -> NotificationAuthStatus {
        .authorized
    }

    func requestAuthorization() async -> Bool {
        true
    }

    func syncReminder(for habit: Habit) async {
        syncedHabitIDs.append(habit.id)
    }

    func syncAllReminders(for habits: [Habit]) async {
        syncedHabitIDs.append(contentsOf: habits.map(\.id))
    }

    func removeReminder(for habitID: UUID) async {
        removedHabitIDs.append(habitID)
    }
}

@MainActor
fileprivate final class SpyHapticsService: HapticsProviding {
    private(set) var lightImpactCount = 0
    private(set) var successCount = 0
    private(set) var selectionCount = 0
    private(set) var counterStepProgresses: [Double] = []
    private(set) var softIntensities: [CGFloat] = []
    private(set) var rigidIntensities: [CGFloat] = []
    private(set) var milestoneCount = 0

    func impactLight() {
        lightImpactCount += 1
    }

    func impactSoft(intensity: CGFloat) {
        softIntensities.append(intensity)
        impactLight()
    }

    func impactRigid(intensity: CGFloat) {
        rigidIntensities.append(intensity)
        impactLight()
    }

    func impactCounterStep(progress: Double) {
        counterStepProgresses.append(progress)
        impactLight()
    }

    func notifyMilestone() {
        milestoneCount += 1
        notifySuccess()
    }

    func notifySuccess() {
        successCount += 1
    }

    func selectionChanged() {
        selectionCount += 1
    }
}

@MainActor
final class HabitsListViewModelTests: XCTestCase {
    private func makeSUT(
        referenceDay: DayKey = DayKey(year: 2026, month: 10, day: 21),
        haptics: HapticsProviding = NoOpHapticService()
    ) throws -> (
        container: AppContainer,
        viewModel: HabitsListViewModel,
        clock: MutableClock,
        notifications: SpyNotificationService,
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
        let clock = MutableClock(now: engine.noonDate(for: referenceDay))
        let notifications = SpyNotificationService()
        let container = AppContainer(
            modelContainer: modelContainer,
            swiftDataRepository: repository,
            calendarEngine: engine,
            clock: clock,
            notifications: notifications,
            haptics: haptics
        )
        let viewModel = HabitsListViewModel(container: container)
        return (container, viewModel, clock, notifications, referenceDay)
    }

    func testRichHapticsDispatchOnCounterMilestonePerfectDayAndReorder() throws {
        let haptics = SpyHapticsService()
        let (container, viewModel, _, _, today) = try makeSUT(haptics: haptics)
        let habitA = Habit(
            title: "A",
            emoji: "A",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: today,
            sortOrder: 0
        )
        let habitB = Habit(
            title: "B",
            emoji: "B",
            theme: .mint,
            goalType: .counter(target: 4, unit: "steps"),
            schedule: .daily,
            createdAt: today,
            sortOrder: 1
        )
        try container.repository.saveHabit(habitA)
        try container.repository.saveHabit(habitB)
        viewModel.load()

        viewModel.adjustTodayCounter(habitID: habitB.id, delta: 2)
        XCTAssertEqual(haptics.counterStepProgresses, [0.5])

        viewModel.adjustTodayCounter(habitID: habitB.id, delta: -1)
        XCTAssertEqual(try XCTUnwrap(haptics.softIntensities.last), 0.5, accuracy: 0.001)

        viewModel.completeToday(habitID: habitB.id)
        XCTAssertEqual(haptics.milestoneCount, 0)
        XCTAssertEqual(haptics.successCount, 1)

        viewModel.tapDay(habitID: habitA.id, dayKey: today)
        XCTAssertEqual(haptics.milestoneCount, 1)

        viewModel.tapDay(habitID: habitA.id, dayKey: today)
        XCTAssertEqual(try XCTUnwrap(haptics.softIntensities.last), 0.55, accuracy: 0.001)

        XCTAssertTrue(viewModel.reorderInMemory(sourceID: habitB.id, destinationID: habitA.id))
        viewModel.persistManualOrder()
        XCTAssertEqual(try XCTUnwrap(haptics.rigidIntensities.last), 0.70, accuracy: 0.001)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testLoadBuildsPresentationsAndExcludesArchivedHabits() throws {
        let (container, viewModel, _, _, today) = try makeSUT()
        let createdAt = container.calendarEngine.addingDays(-5, to: today)

        let activeHabit = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: createdAt,
            isArchived: false,
            sortOrder: 0
        )
        let archivedHabit = Habit(
            title: "Архивная",
            emoji: "📦",
            theme: .indigo,
            goalType: .binary,
            schedule: .daily,
            createdAt: createdAt,
            isArchived: true,
            sortOrder: 1
        )

        try container.repository.saveHabit(activeHabit)
        try container.repository.saveHabit(archivedHabit)

        let yesterday = container.calendarEngine.addingDays(-1, to: today)
        let twoDaysAgo = container.calendarEngine.addingDays(-2, to: today)
        try container.repository.upsertEntry(habitID: activeHabit.id, dayKey: twoDaysAgo, value: 1)
        try container.repository.upsertEntry(habitID: activeHabit.id, dayKey: yesterday, value: 1)

        viewModel.load()

        XCTAssertEqual(viewModel.cards.count, 1)
        let card = try XCTUnwrap(viewModel.cards.first)
        XCTAssertEqual(card.habit.id, activeHabit.id)
        XCTAssertEqual(card.weekDays.count, 7)
        XCTAssertEqual(card.streakSummary, HabitStreakSummary(current: 2, best: 2, unit: .days))
        XCTAssertEqual(card.streakText, "2 дня подряд")
        XCTAssertEqual(card.todayValue, 0)
        XCTAssertFalse(card.isCompletedToday)
        XCTAssertNil(card.counterProgressText)
    }

    func testIncrementalSingleHabitReloadUpdatesOnlyTargetedCardAndPreservesOthers() throws {
        let (container, viewModel, _, _, today) = try makeSUT()
        let habitA = Habit(
            title: "Exercise",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: today,
            sortOrder: 0
        )
        let habitB = Habit(
            title: "Water",
            emoji: "💧",
            theme: .mint,
            goalType: .counter(target: 5, unit: ""),
            schedule: .daily,
            createdAt: today,
            sortOrder: 1
        )
        try container.repository.saveHabit(habitA)
        try container.repository.saveHabit(habitB)
        viewModel.load()
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.cards.map(\.id), [habitA.id, habitB.id])
        let cardBInitial = try XCTUnwrap(viewModel.cards.first { $0.id == habitB.id })
        let revision0 = container.dataRevision

        viewModel.tapDay(habitID: habitA.id, dayKey: today)
        XCTAssertEqual(container.dataRevision, revision0 + 1)
        let cardACompleted = try XCTUnwrap(viewModel.cards.first { $0.id == habitA.id })
        XCTAssertEqual(cardACompleted.todayValue, 1)
        XCTAssertTrue(cardACompleted.isCompletedToday)
        XCTAssertEqual(viewModel.cards.first { $0.id == habitB.id }, cardBInitial)

        viewModel.adjustTodayCounter(habitID: habitB.id, delta: 2)
        XCTAssertEqual(container.dataRevision, revision0 + 2)
        let cardBUpdated = try XCTUnwrap(viewModel.cards.first { $0.id == habitB.id })
        XCTAssertEqual(cardBUpdated.todayValue, 2)
        XCTAssertEqual(cardBUpdated.counterProgressText, "2 / 5")
        XCTAssertFalse(cardBUpdated.isCompletedToday)
        XCTAssertEqual(cardBUpdated.habit, cardBInitial.habit)
        XCTAssertEqual(viewModel.cards.first { $0.id == habitA.id }, cardACompleted)

        viewModel.tapDay(habitID: habitA.id, dayKey: today)
        XCTAssertEqual(container.dataRevision, revision0 + 3)
        let cardAUnchecked = try XCTUnwrap(viewModel.cards.first { $0.id == habitA.id })
        XCTAssertEqual(cardAUnchecked.todayValue, 0)
        XCTAssertFalse(cardAUnchecked.isCompletedToday)
        XCTAssertEqual(viewModel.undoAction?.kind, .entryValue(habitID: habitA.id, dayKey: today, previousValue: 1))
        XCTAssertEqual(viewModel.cards.first { $0.id == habitB.id }, cardBUpdated)

        viewModel.performUndo()
        XCTAssertEqual(container.dataRevision, revision0 + 4)
        XCTAssertEqual(viewModel.cards.first { $0.id == habitA.id }, cardACompleted)
        XCTAssertEqual(viewModel.cards.first { $0.id == habitB.id }, cardBUpdated)
        XCTAssertEqual(viewModel.cards.map(\.id), [habitA.id, habitB.id])
        XCTAssertNil(viewModel.undoAction)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(try container.repository.fetchEntries(for: habitA.id).first { $0.dayKey == today }?.value, 1)
        XCTAssertEqual(try container.repository.fetchEntries(for: habitB.id).first { $0.dayKey == today }?.value, 2)
    }

    func testTapDayTogglesBinaryHabitAndIgnoresFutureDays() throws {
        let (container, viewModel, _, _, today) = try makeSUT()
        let habit = Habit(
            title: "Без сладкого",
            emoji: "🍩",
            theme: .violet,
            goalType: .binary,
            schedule: .daily,
            createdAt: today
        )
        try container.repository.saveHabit(habit)
        viewModel.load()

        let futureDay = container.calendarEngine.addingDays(1, to: today)
        let initialRevision = container.dataRevision

        viewModel.tapDay(habitID: habit.id, dayKey: futureDay)
        XCTAssertEqual(container.dataRevision, initialRevision)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 0)

        viewModel.tapDay(habitID: habit.id, dayKey: today)
        XCTAssertEqual(container.dataRevision, initialRevision + 1)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 1)
        XCTAssertEqual(viewModel.cards.first?.isCompletedToday, true)
        XCTAssertNil(viewModel.undoAction)
        XCTAssertEqual(try container.repository.fetchEntries(for: habit.id).count, 1)

        viewModel.tapDay(habitID: habit.id, dayKey: today)
        XCTAssertEqual(container.dataRevision, initialRevision + 2)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 0)
        XCTAssertEqual(viewModel.cards.first?.isCompletedToday, false)
        XCTAssertEqual(
            viewModel.undoAction?.kind,
            .entryValue(habitID: habit.id, dayKey: today, previousValue: 1)
        )
        XCTAssertTrue(try container.repository.fetchEntries(for: habit.id).isEmpty)
    }

    func testTapDayIncrementsCounterWithoutResettingOnCompletion() throws {
        let (container, viewModel, _, _, today) = try makeSUT()
        let habit = Habit(
            title: "Пить воду",
            emoji: "💧",
            theme: .mint,
            goalType: .counter(target: 3, unit: "стак"),
            schedule: .daily,
            createdAt: today
        )
        try container.repository.saveHabit(habit)
        viewModel.load()

        XCTAssertEqual(viewModel.cards.first?.counterProgressText, "0 / 3 стак")

        viewModel.tapDay(habitID: habit.id, dayKey: today)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 1)
        XCTAssertEqual(viewModel.cards.first?.counterProgressText, "1 / 3 стак")
        XCTAssertEqual(viewModel.cards.first?.isCompletedToday, false)

        viewModel.tapDay(habitID: habit.id, dayKey: today)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 2)
        XCTAssertEqual(viewModel.cards.first?.counterProgressText, "2 / 3 стак")

        viewModel.tapDay(habitID: habit.id, dayKey: today)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 3)
        XCTAssertEqual(viewModel.cards.first?.counterProgressText, "3 / 3 стак")
        XCTAssertEqual(viewModel.cards.first?.isCompletedToday, true)

        // В v1.1 повторное нажатие после достижения цели продолжает +1 и не сбрасывает счётчик в 0.
        viewModel.tapDay(habitID: habit.id, dayKey: today)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 4)
        XCTAssertEqual(viewModel.cards.first?.counterProgressText, "4 / 3 стак")
        XCTAssertEqual(viewModel.cards.first?.isCompletedToday, true)
        XCTAssertNil(viewModel.undoAction)
        XCTAssertEqual(
            try container.repository.fetchEntries(for: habit.id).first(where: { $0.dayKey == today })?.value,
            4
        )

        // Ограничение сверху на 9999.
        try container.repository.upsertEntry(habitID: habit.id, dayKey: today, value: 9999)
        viewModel.load()
        let revisionAtMax = container.dataRevision
        viewModel.tapDay(habitID: habit.id, dayKey: today)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 9999)
        XCTAssertEqual(container.dataRevision, revisionAtMax)
    }

    func testAdjustTodayCounterClampsAtZero() throws {
        let (container, viewModel, _, _, today) = try makeSUT()
        let habit = Habit(
            title: "Читать",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            schedule: .daily,
            createdAt: today
        )
        try container.repository.saveHabit(habit)
        viewModel.load()

        let startRevision = container.dataRevision
        viewModel.adjustTodayCounter(habitID: habit.id, delta: -1)
        XCTAssertEqual(container.dataRevision, startRevision)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 0)

        viewModel.adjustTodayCounter(habitID: habit.id, delta: 5)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 5)
        XCTAssertEqual(viewModel.cards.first?.counterProgressText, "5 / 20 стр")

        viewModel.adjustTodayCounter(habitID: habit.id, delta: -2)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 3)
        XCTAssertEqual(viewModel.cards.first?.counterProgressText, "3 / 20 стр")
    }

    func testAdjustTodayCounterMidnightRolloverUsesNewDayValue() throws {
        let day1 = DayKey(year: 2026, month: 10, day: 21)
        let day2 = DayKey(year: 2026, month: 10, day: 22)
        let (container, viewModel, clock, _, _) = try makeSUT(referenceDay: day1)

        let habit = Habit(
            title: "Пить воду",
            emoji: "💧",
            theme: .mint,
            goalType: .counter(target: 8, unit: "стак"),
            schedule: .daily,
            createdAt: day1
        )
        try container.repository.saveHabit(habit)
        try container.repository.upsertEntry(habitID: habit.id, dayKey: day1, value: 5)
        viewModel.load()

        XCTAssertEqual(viewModel.cards.first?.todayValue, 5)

        // Переводим часы на следующий день БЕЗ предварительного вызова load().
        clock.setNow(container.calendarEngine.noonDate(for: day2))
        viewModel.adjustTodayCounter(habitID: habit.id, delta: 1)

        XCTAssertEqual(viewModel.cards.first?.todayValue, 1)
        let entries = try container.repository.fetchEntries(for: habit.id)
        XCTAssertEqual(entries.first(where: { $0.dayKey == day1 })?.value, 5)
        XCTAssertEqual(entries.first(where: { $0.dayKey == day2 })?.value, 1)
    }

    func testSearchAndFilter() throws {
        // 21 октября 2026 — среда.
        let (container, viewModel, _, _, today) = try makeSUT()

        let workout = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: today,
            sortOrder: 0
        )
        let reading = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            schedule: .daily,
            createdAt: today,
            sortOrder: 1
        )
        let running = Habit(
            title: "Бег",
            emoji: "🏃",
            theme: .coral,
            goalType: .binary,
            schedule: .weekdays([.monday, .friday]),
            createdAt: today,
            sortOrder: 2
        )

        try container.repository.saveHabit(workout)
        try container.repository.saveHabit(reading)
        try container.repository.saveHabit(running)
        try container.repository.upsertEntry(habitID: workout.id, dayKey: today, value: 1)

        viewModel.load()

        XCTAssertEqual(viewModel.filteredCards.map(\.habit.title), ["Зарядка", "Чтение", "Бег"])

        viewModel.filter = .dueToday
        XCTAssertEqual(viewModel.filteredCards.map(\.habit.title), ["Зарядка", "Чтение"])

        viewModel.filter = .incompleteToday
        XCTAssertEqual(viewModel.filteredCards.map(\.habit.title), ["Чтение"])

        viewModel.filter = .all
        viewModel.searchText = "чте"
        XCTAssertEqual(viewModel.filteredCards.map(\.habit.title), ["Чтение"])

        viewModel.searchText = "💪"
        XCTAssertEqual(viewModel.filteredCards.map(\.habit.title), ["Зарядка"])

        viewModel.toggleSearch()
        XCTAssertTrue(viewModel.isSearchVisible)
        viewModel.toggleSearch()
        XCTAssertFalse(viewModel.isSearchVisible)
        XCTAssertEqual(viewModel.searchText, "")
    }

    func testSortingByStreakDescendingAndIncompleteTodayFirst() throws {
        let (container, viewModel, _, _, today) = try makeSUT()
        let createdAt = container.calendarEngine.addingDays(-10, to: today)

        let habitA = Habit(
            title: "Привычка A",
            emoji: "🅰️",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: createdAt,
            sortOrder: 0
        )
        let habitB = Habit(
            title: "Привычка B",
            emoji: "🅱️",
            theme: .blue,
            goalType: .binary,
            schedule: .daily,
            createdAt: createdAt,
            sortOrder: 1
        )
        let habitC = Habit(
            title: "Привычка C",
            emoji: "©️",
            theme: .mint,
            goalType: .binary,
            schedule: .daily,
            createdAt: createdAt,
            sortOrder: 2
        )

        try container.repository.saveHabit(habitA)
        try container.repository.saveHabit(habitB)
        try container.repository.saveHabit(habitC)

        // Привычка A: выполнена сегодня + вчера (серия 2).
        try container.repository.upsertEntry(habitID: habitA.id, dayKey: today, value: 1)
        try container.repository.upsertEntry(
            habitID: habitA.id,
            dayKey: container.calendarEngine.addingDays(-1, to: today),
            value: 1
        )

        // Привычка B: не выполнена сегодня, но выполнена за 5 предыдущих дней (живая серия 5).
        for offset in (-5)...(-1) {
            try container.repository.upsertEntry(
                habitID: habitB.id,
                dayKey: container.calendarEngine.addingDays(offset, to: today),
                value: 1
            )
        }

        // Привычка C: не выполнена ни разу (серия 0).
        viewModel.load()

        viewModel.sortOrder = .manual
        XCTAssertEqual(viewModel.filteredCards.map(\.habit.id), [habitA.id, habitB.id, habitC.id])

        viewModel.sortOrder = .streakDescending
        XCTAssertEqual(viewModel.filteredCards.map(\.habit.id), [habitB.id, habitA.id, habitC.id])

        viewModel.sortOrder = .incompleteTodayFirst
        XCTAssertEqual(viewModel.filteredCards.map(\.habit.id), [habitB.id, habitC.id, habitA.id])
    }

    func testSortingByStreakDescendingComparesWeeklyAndDailyByComparableDays() throws {
        // 21 октября 2026 — среда. Начало текущей недели: 19 октября (понедельник).
        let (container, viewModel, _, _, _) = try makeSUT(
            referenceDay: DayKey(year: 2026, month: 10, day: 21)
        )

        let dailyHabit = Habit(
            title: "Ежедневная",
            emoji: "☀️",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 1),
            sortOrder: 0
        )
        let weeklyHabit = Habit(
            title: "Недельная",
            emoji: "🏃",
            theme: .coral,
            goalType: .binary,
            schedule: .weeklyTarget(daysPerWeek: 2),
            createdAt: DayKey(year: 2026, month: 10, day: 5),
            sortOrder: 1
        )

        try container.repository.saveHabit(dailyHabit)
        try container.repository.saveHabit(weeklyHabit)

        // Ежедневная привычка: 5 дней подряд (17..21 октября) -> comparableDays == 5.
        for day in 17...21 {
            try container.repository.upsertEntry(
                habitID: dailyHabit.id,
                dayKey: DayKey(year: 2026, month: 10, day: day),
                value: 1
            )
        }

        // Недельная привычка (2 раза в неделю): 3 недели подряд (недели 5 окт, 12 окт, 19 окт) -> comparableDays == 21.
        for day in [5, 6, 12, 13, 19, 20] {
            try container.repository.upsertEntry(
                habitID: weeklyHabit.id,
                dayKey: DayKey(year: 2026, month: 10, day: day),
                value: 1
            )
        }

        viewModel.load()

        let weeklyCard = try XCTUnwrap(viewModel.cards.first(where: { $0.habit.id == weeklyHabit.id }))
        let dailyCard = try XCTUnwrap(viewModel.cards.first(where: { $0.habit.id == dailyHabit.id }))
        XCTAssertEqual(weeklyCard.streakSummary, HabitStreakSummary(current: 3, best: 3, unit: .weeks))
        XCTAssertEqual(weeklyCard.streakSummary.comparableDays, 21)
        XCTAssertEqual(dailyCard.streakSummary, HabitStreakSummary(current: 5, best: 5, unit: .days))
        XCTAssertEqual(dailyCard.streakSummary.comparableDays, 5)

        viewModel.sortOrder = .streakDescending
        XCTAssertEqual(viewModel.filteredCards.map(\.habit.id), [weeklyHabit.id, dailyHabit.id])
    }

    func testSortingByCompletionDescendingOrdersByMonthCompletionPercent() throws {
        let (container, viewModel, _, _, _) = try makeSUT(
            referenceDay: DayKey(year: 2026, month: 10, day: 21)
        )
        let oct1 = DayKey(year: 2026, month: 10, day: 1)

        let lowHabit = Habit(
            title: "Низкий процент",
            emoji: "🌱",
            theme: .mint,
            goalType: .binary,
            schedule: .daily,
            createdAt: oct1,
            sortOrder: 0
        )
        let highHabit = Habit(
            title: "Высокий процент",
            emoji: "🔥",
            theme: .coral,
            goalType: .binary,
            schedule: .daily,
            createdAt: oct1,
            sortOrder: 1
        )
        let midHabit = Habit(
            title: "Средний процент",
            emoji: "⚡️",
            theme: .blue,
            goalType: .binary,
            schedule: .daily,
            createdAt: oct1,
            sortOrder: 2
        )

        try container.repository.saveHabit(lowHabit)
        try container.repository.saveHabit(highHabit)
        try container.repository.saveHabit(midHabit)

        for day in 1...2 {
            try container.repository.upsertEntry(habitID: lowHabit.id, dayKey: DayKey(year: 2026, month: 10, day: day), value: 1)
        }
        for day in 1...15 {
            try container.repository.upsertEntry(habitID: highHabit.id, dayKey: DayKey(year: 2026, month: 10, day: day), value: 1)
        }
        for day in 1...8 {
            try container.repository.upsertEntry(habitID: midHabit.id, dayKey: DayKey(year: 2026, month: 10, day: day), value: 1)
        }

        viewModel.load()
        viewModel.sortOrder = .completionDescending

        XCTAssertEqual(
            viewModel.filteredCards.map(\.habit.id),
            [highHabit.id, midHabit.id, lowHabit.id]
        )
    }

    func testMoveHabitsUpdatesSortOrderPersistsAndRespectsCanReorderManually() throws {
        let (container, viewModel, _, _, today) = try makeSUT()

        let habitA = Habit(title: "Первая", emoji: "1️⃣", theme: .amber, createdAt: today, sortOrder: 0)
        try container.repository.saveHabit(habitA)
        viewModel.load()

        // Для одной привычки ручная перестановка недоступна.
        XCTAssertFalse(viewModel.canReorderManually)

        let habitB = Habit(title: "Вторая", emoji: "2️⃣", theme: .blue, createdAt: today, sortOrder: 1)
        let habitC = Habit(title: "Третья", emoji: "3️⃣", theme: .mint, createdAt: today, sortOrder: 2)
        try container.repository.saveHabit(habitB)
        try container.repository.saveHabit(habitC)
        viewModel.load()

        XCTAssertTrue(viewModel.canReorderManually)

        // При активной сортировке, фильтре или поиске ручная перестановка блокируется.
        viewModel.sortOrder = .streakDescending
        XCTAssertFalse(viewModel.canReorderManually)
        viewModel.sortOrder = .manual

        viewModel.filter = .dueToday
        XCTAssertFalse(viewModel.canReorderManually)
        viewModel.moveHabits(from: IndexSet(integer: 2), to: 0)
        XCTAssertEqual(viewModel.cards.map(\.habit.id), [habitA.id, habitB.id, habitC.id])
        viewModel.filter = .all

        viewModel.searchText = "Перв"
        XCTAssertFalse(viewModel.canReorderManually)
        viewModel.searchText = ""

        XCTAssertTrue(viewModel.canReorderManually)

        // Перемещаем третью привычку на первую позицию.
        viewModel.moveHabits(from: IndexSet(integer: 2), to: 0)

        XCTAssertEqual(viewModel.cards.map(\.habit.id), [habitC.id, habitA.id, habitB.id])
        XCTAssertEqual(viewModel.cards.map(\.habit.sortOrder), [0, 1, 2])

        // Проверяем сохранение нового порядка после полной перезагрузки.
        let reloadedViewModel = HabitsListViewModel(container: container)
        reloadedViewModel.load()
        XCTAssertEqual(reloadedViewModel.cards.map(\.habit.id), [habitC.id, habitA.id, habitB.id])
        XCTAssertEqual(reloadedViewModel.cards.map(\.habit.sortOrder), [0, 1, 2])
    }

    func testReorderInMemoryAndPersistManualOrder() throws {
        let (container, viewModel, _, _, today) = try makeSUT()
        let habitA = Habit(title: "Первая", emoji: "1️⃣", theme: .amber, createdAt: today, sortOrder: 0)
        let habitB = Habit(title: "Вторая", emoji: "2️⃣", theme: .blue, createdAt: today, sortOrder: 1)
        let habitC = Habit(title: "Третья", emoji: "3️⃣", theme: .mint, createdAt: today, sortOrder: 2)
        try container.repository.saveHabits([habitA, habitB, habitC])
        viewModel.load()

        let originalIDs = [habitA.id, habitB.id, habitC.id]
        let initialRevision = container.dataRevision
        XCTAssertEqual(viewModel.cards.map(\.id), originalIDs)

        // При автоматической сортировке перестановка запрещена.
        viewModel.sortOrder = .streakDescending
        XCTAssertFalse(viewModel.canReorderManually)
        XCTAssertFalse(viewModel.reorderInMemory(sourceID: habitC.id, destinationID: habitA.id))
        XCTAssertEqual(viewModel.cards.map(\.id), originalIDs)
        XCTAssertEqual(container.dataRevision, initialRevision)

        viewModel.sortOrder = .manual
        XCTAssertTrue(viewModel.canReorderManually)
        XCTAssertFalse(viewModel.reorderInMemory(sourceID: habitA.id, destinationID: habitA.id))
        XCTAssertEqual(viewModel.cards.map(\.id), originalIDs)
        XCTAssertEqual(viewModel.cards.map(\.habit.sortOrder), [0, 1, 2])
        XCTAssertEqual(container.dataRevision, initialRevision)
        XCTAssertEqual(try container.repository.fetchHabits(includeArchived: false).map(\.id), originalIDs)
        viewModel.persistManualOrder()
        XCTAssertEqual(container.dataRevision, initialRevision)

        // Перетаскивание меняет только карточки до явного сохранения.
        XCTAssertTrue(viewModel.reorderInMemory(sourceID: habitC.id, destinationID: habitA.id))
        let reorderedIDs = [habitC.id, habitA.id, habitB.id]
        XCTAssertEqual(viewModel.cards.map(\.id), reorderedIDs)
        XCTAssertEqual(viewModel.cards.map(\.habit.sortOrder), [0, 1, 2])
        XCTAssertEqual(container.dataRevision, initialRevision)
        let beforeSave = try container.repository.fetchHabits(includeArchived: false)
        XCTAssertEqual(beforeSave.map(\.id), originalIDs)
        XCTAssertEqual(beforeSave.map(\.sortOrder), [0, 1, 2])

        viewModel.persistManualOrder()

        XCTAssertEqual(container.dataRevision, initialRevision + 1)
        XCTAssertEqual(viewModel.cards.map(\.id), reorderedIDs)
        let persisted = try container.repository.fetchHabits(includeArchived: false)
        XCTAssertEqual(persisted.map(\.id), reorderedIDs)
        XCTAssertEqual(persisted.map(\.sortOrder), [0, 1, 2])
        XCTAssertNil(viewModel.errorMessage)

        // Повторное сохранение без новой перестановки ничего не меняет.
        viewModel.persistManualOrder()
        XCTAssertEqual(container.dataRevision, initialRevision + 1)
        XCTAssertEqual(viewModel.cards.map(\.id), reorderedIDs)
        XCTAssertEqual(try container.repository.fetchHabits(includeArchived: false).map(\.id), reorderedIDs)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testMoveHabitByOffset() throws {
        let (container, viewModel, _, _, today) = try makeSUT()
        let habitA = Habit(title: "Первая", emoji: "1️⃣", theme: .amber, createdAt: today, sortOrder: 0)
        let habitB = Habit(title: "Вторая", emoji: "2️⃣", theme: .blue, createdAt: today, sortOrder: 1)
        let habitC = Habit(title: "Третья", emoji: "3️⃣", theme: .mint, createdAt: today, sortOrder: 2)
        try container.repository.saveHabits([habitA, habitB, habitC])
        viewModel.load()

        XCTAssertTrue(viewModel.canReorderManually)
        XCTAssertEqual(viewModel.cards.map(\.id), [habitA.id, habitB.id, habitC.id])
        let initialRevision = container.dataRevision

        // Кнопка перемещения сразу сохраняет новый порядок.
        viewModel.moveHabit(id: habitA.id, offset: 1)
        XCTAssertEqual(viewModel.cards.map(\.id), [habitB.id, habitA.id, habitC.id])
        XCTAssertEqual(viewModel.cards.map(\.habit.sortOrder), [0, 1, 2])
        XCTAssertEqual(container.dataRevision, initialRevision + 1)
        XCTAssertEqual(
            try container.repository.fetchHabits(includeArchived: false).map(\.id),
            [habitB.id, habitA.id, habitC.id]
        )
        XCTAssertNil(viewModel.errorMessage)

        viewModel.moveHabit(id: habitA.id, offset: 1)
        XCTAssertEqual(viewModel.cards.map(\.id), [habitB.id, habitC.id, habitA.id])
        XCTAssertEqual(viewModel.cards.map(\.habit.sortOrder), [0, 1, 2])
        XCTAssertEqual(container.dataRevision, initialRevision + 2)
        XCTAssertEqual(
            try container.repository.fetchHabits(includeArchived: false).map(\.id),
            [habitB.id, habitC.id, habitA.id]
        )
        XCTAssertNil(viewModel.errorMessage)

        // Выход за верхнюю границу не меняет карточки, репозиторий и ревизию.
        viewModel.moveHabit(id: habitB.id, offset: -1)
        XCTAssertEqual(viewModel.cards.map(\.id), [habitB.id, habitC.id, habitA.id])
        XCTAssertEqual(viewModel.cards.map(\.habit.sortOrder), [0, 1, 2])
        XCTAssertEqual(container.dataRevision, initialRevision + 2)
        XCTAssertEqual(
            try container.repository.fetchHabits(includeArchived: false).map(\.id),
            [habitB.id, habitC.id, habitA.id]
        )

        viewModel.moveHabit(id: habitC.id, offset: -1)
        XCTAssertEqual(viewModel.cards.map(\.id), [habitC.id, habitB.id, habitA.id])
        XCTAssertEqual(viewModel.cards.map(\.habit.sortOrder), [0, 1, 2])
        XCTAssertEqual(container.dataRevision, initialRevision + 3)
        let persisted = try container.repository.fetchHabits(includeArchived: false)
        XCTAssertEqual(persisted.map(\.id), [habitC.id, habitB.id, habitA.id])
        XCTAssertEqual(persisted.map(\.sortOrder), [0, 1, 2])
        XCTAssertNil(viewModel.errorMessage)
    }

    func testCompleteTodayResetTodayAndPerformUndo() throws {
        let (container, viewModel, _, _, today) = try makeSUT()

        let counterHabit = Habit(
            title: "Пить воду",
            emoji: "💧",
            theme: .mint,
            goalType: .counter(target: 5, unit: "стак"),
            schedule: .daily,
            createdAt: today,
            sortOrder: 0
        )
        let binaryHabit = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: today,
            sortOrder: 1
        )
        try container.repository.saveHabit(counterHabit)
        try container.repository.saveHabit(binaryHabit)
        viewModel.load()

        // Счётчик: частичный прогресс -> completeToday доводит до цели.
        viewModel.adjustTodayCounter(habitID: counterHabit.id, delta: 2)
        viewModel.completeToday(habitID: counterHabit.id)
        XCTAssertEqual(viewModel.cards.first(where: { $0.habit.id == counterHabit.id })?.todayValue, 5)
        XCTAssertEqual(viewModel.cards.first(where: { $0.habit.id == counterHabit.id })?.isCompletedToday, true)

        // Если значение уже выше цели, completeToday его не уменьшает.
        viewModel.adjustTodayCounter(habitID: counterHabit.id, delta: 1)
        let revisionBeforeNoOp = container.dataRevision
        viewModel.completeToday(habitID: counterHabit.id)
        XCTAssertEqual(viewModel.cards.first(where: { $0.habit.id == counterHabit.id })?.todayValue, 6)
        XCTAssertEqual(container.dataRevision, revisionBeforeNoOp)

        // Сброс счётчика за сегодня сохраняет undoAction и откатывается через performUndo.
        viewModel.resetToday(habitID: counterHabit.id)
        XCTAssertEqual(viewModel.cards.first(where: { $0.habit.id == counterHabit.id })?.todayValue, 0)
        XCTAssertEqual(
            viewModel.undoAction?.kind,
            .entryValue(habitID: counterHabit.id, dayKey: today, previousValue: 6)
        )

        viewModel.performUndo()
        XCTAssertNil(viewModel.undoAction)
        XCTAssertEqual(viewModel.cards.first(where: { $0.habit.id == counterHabit.id })?.todayValue, 6)
        XCTAssertEqual(
            try container.repository.fetchEntries(for: counterHabit.id).first(where: { $0.dayKey == today })?.value,
            6
        )

        // Бинарная привычка: completeToday -> resetToday -> performUndo.
        viewModel.completeToday(habitID: binaryHabit.id)
        XCTAssertEqual(viewModel.cards.first(where: { $0.habit.id == binaryHabit.id })?.todayValue, 1)

        viewModel.resetToday(habitID: binaryHabit.id)
        XCTAssertEqual(viewModel.cards.first(where: { $0.habit.id == binaryHabit.id })?.todayValue, 0)
        XCTAssertEqual(
            viewModel.undoAction?.kind,
            .entryValue(habitID: binaryHabit.id, dayKey: today, previousValue: 1)
        )

        viewModel.performUndo()
        XCTAssertNil(viewModel.undoAction)
        XCTAssertEqual(viewModel.cards.first(where: { $0.habit.id == binaryHabit.id })?.todayValue, 1)
    }

    func testArchiveHabitAndPerformUndoRestoresHabit() async throws {
        let (container, viewModel, _, notifications, today) = try makeSUT()

        let habit = Habit(
            title: "Медитация",
            emoji: "🧘",
            theme: .violet,
            goalType: .binary,
            schedule: .daily,
            reminder: HabitReminder(isEnabled: true, hour: 9, minute: 0),
            createdAt: today,
            sortOrder: 0
        )
        try container.repository.saveHabit(habit)
        viewModel.load()

        await viewModel.archiveHabit(habitID: habit.id)

        XCTAssertTrue(viewModel.cards.isEmpty)
        XCTAssertEqual(try container.repository.fetchHabit(id: habit.id)?.isArchived, true)
        let removedIDs = await notifications.removedHabitIDs
        XCTAssertEqual(removedIDs, [habit.id])
        XCTAssertEqual(viewModel.undoAction?.kind, .archive(habitID: habit.id))

        viewModel.performUndo()

        XCTAssertNil(viewModel.undoAction)
        XCTAssertEqual(viewModel.cards.map(\.habit.id), [habit.id])
        XCTAssertEqual(try container.repository.fetchHabit(id: habit.id)?.isArchived, false)

        // dismissUndo очищает активный баннер отмены.
        await viewModel.archiveHabit(habitID: habit.id)
        XCTAssertNotNil(viewModel.undoAction)
        viewModel.dismissUndo()
        XCTAssertNil(viewModel.undoAction)
    }

    func testCreateFromStarterTemplateAssignsNextSortOrderAndSavesHabit() throws {
        let (container, viewModel, _, _, today) = try makeSUT()
        let existing = Habit(
            title: "Существующая",
            emoji: "✨",
            theme: .amber,
            createdAt: today,
            sortOrder: 2
        )
        try container.repository.saveHabit(existing)
        viewModel.load()

        let template = StarterTemplates.quickTemplates[1] // Читать 20 страниц
        let revisionBefore = container.dataRevision

        viewModel.createFromTemplate(template)

        XCTAssertEqual(container.dataRevision, revisionBefore + 1)
        XCTAssertEqual(viewModel.cards.count, 2)

        let createdCard = try XCTUnwrap(viewModel.cards.last)
        XCTAssertEqual(createdCard.habit.title, template.title)
        XCTAssertEqual(createdCard.habit.emoji, template.emoji)
        XCTAssertEqual(createdCard.habit.goalType, template.goalType)
        XCTAssertEqual(createdCard.habit.sortOrder, 3)
        XCTAssertEqual(createdCard.habit.createdAt, today)

        let persisted = try container.repository.fetchHabits(includeArchived: false)
        XCTAssertEqual(persisted.count, 2)
        XCTAssertEqual(persisted.last?.sortOrder, 3)
    }

    func testTodayHeaderSubtitleReflectsScheduledAndCompletedCounts() throws {
        // 21 октября 2026 — среда.
        let (container, viewModel, _, _, today) = try makeSUT()

        let unscheduledHabit = Habit(
            title: "Бег по выходным",
            emoji: "🏃",
            theme: .coral,
            goalType: .binary,
            schedule: .weekdays([.saturday, .sunday]),
            createdAt: today,
            sortOrder: 0
        )
        try container.repository.saveHabit(unscheduledHabit)
        viewModel.load()

        // Когда на сегодня ничего не запланировано, показывается количество выполненных.
        XCTAssertEqual(viewModel.todayScheduledCount, 0)
        XCTAssertEqual(viewModel.todayCompletedCount, 0)
        XCTAssertEqual(viewModel.todayHeaderSubtitle, "Сегодня · 0 выполнено")

        viewModel.completeToday(habitID: unscheduledHabit.id)
        XCTAssertEqual(viewModel.todayScheduledCount, 0)
        XCTAssertEqual(viewModel.todayCompletedCount, 0)
        XCTAssertEqual(viewModel.todayHeaderSubtitle, "Сегодня · 1 выполнено")

        let dailyA = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: today,
            sortOrder: 1
        )
        let dailyB = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            schedule: .daily,
            createdAt: today,
            sortOrder: 2
        )
        try container.repository.saveHabit(dailyA)
        try container.repository.saveHabit(dailyB)
        viewModel.load()

        XCTAssertEqual(viewModel.todayScheduledCount, 2)
        XCTAssertEqual(viewModel.todayCompletedCount, 0)
        XCTAssertEqual(viewModel.todayHeaderSubtitle, "Сегодня · 0 из 2")

        viewModel.completeToday(habitID: dailyA.id)
        XCTAssertEqual(viewModel.todayCompletedCount, 1)
        XCTAssertEqual(viewModel.todayHeaderSubtitle, "Сегодня · 1 из 2")

        viewModel.setCounterValue(habitID: dailyB.id, dayKey: today, value: 20)
        XCTAssertEqual(viewModel.todayCompletedCount, 2)
        XCTAssertEqual(viewModel.todayHeaderSubtitle, "Сегодня · 2 из 2")
    }

    func testSetCounterValueClampsPersistsTriggersHapticsAndUndoOnZeroReset() throws {
        let haptics = SpyHapticsService()
        let (container, viewModel, _, _, today) = try makeSUT(haptics: haptics)

        let habit = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            schedule: .daily,
            createdAt: today,
            sortOrder: 0
        )
        try container.repository.saveHabit(habit)
        viewModel.load()

        // Будущий день игнорируется.
        let futureDay = container.calendarEngine.addingDays(1, to: today)
        let initialRevision = container.dataRevision
        viewModel.setCounterValue(habitID: habit.id, dayKey: futureDay, value: 15)
        XCTAssertEqual(container.dataRevision, initialRevision)
        XCTAssertEqual(haptics.lightImpactCount, 0)
        XCTAssertEqual(haptics.successCount, 0)

        // Частичное значение -> impactLight, без undo.
        viewModel.setCounterValue(habitID: habit.id, dayKey: today, value: 12)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 12)
        XCTAssertEqual(viewModel.cards.first?.counterProgressText, "12 / 20 стр")
        XCTAssertEqual(viewModel.cards.first?.isCompletedToday, false)
        XCTAssertNil(viewModel.undoAction)
        XCTAssertEqual(haptics.lightImpactCount, 1)
        XCTAssertEqual(haptics.successCount, 0)

        // Повторное выставление того же значения — no-op.
        let revisionBeforeSame = container.dataRevision
        viewModel.setCounterValue(habitID: habit.id, dayKey: today, value: 12)
        XCTAssertEqual(container.dataRevision, revisionBeforeSame)
        XCTAssertEqual(haptics.lightImpactCount, 1)
        XCTAssertEqual(haptics.successCount, 0)

        // Достижение цели -> notifySuccess.
        viewModel.setCounterValue(habitID: habit.id, dayKey: today, value: 25)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 25)
        XCTAssertEqual(viewModel.cards.first?.isCompletedToday, true)
        XCTAssertNil(viewModel.undoAction)
        XCTAssertEqual(haptics.successCount, 1)

        // Значение выше 9999 ограничивается сверху до 9999 и вызывает impactLight (уже было выполнено).
        viewModel.setCounterValue(habitID: habit.id, dayKey: today, value: 50_000)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 9999)
        XCTAssertEqual(haptics.lightImpactCount, 2)
        XCTAssertEqual(haptics.successCount, 1)

        // Сброс в 0 (или отрицательное значение -> 0) записывает undoAction и откатывается.
        viewModel.setCounterValue(habitID: habit.id, dayKey: today, value: -10)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 0)
        XCTAssertEqual(
            viewModel.undoAction?.kind,
            .entryValue(habitID: habit.id, dayKey: today, previousValue: 9999)
        )
        XCTAssertEqual(haptics.lightImpactCount, 3)

        viewModel.performUndo()
        XCTAssertNil(viewModel.undoAction)
        XCTAssertEqual(viewModel.cards.first?.todayValue, 9999)
    }
}
