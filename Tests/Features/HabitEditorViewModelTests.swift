import SwiftData
import XCTest
@testable import HabitCalendar

@MainActor
final class HabitEditorViewModelTests: XCTestCase {

    // MARK: - Tests

    func testCreateHabitPersistsAndSyncsReminder() async throws {
        let context = try makeTestContext()
        let existing = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            createdAt: context.referenceDay,
            sortOrder: 2
        )
        try context.repository.saveHabit(existing)

        let viewModel = HabitEditorViewModel(mode: .create, container: context.appContainer)
        XCTAssertFalse(viewModel.isEditing)
        XCTAssertEqual(viewModel.navigationTitle, "Новая привычка")
        XCTAssertFalse(viewModel.canSave)

        viewModel.title = "  Пить воду  "
        viewModel.emoji = "💧"
        viewModel.theme = .mint
        viewModel.goalKind = .counter
        viewModel.counterTarget = 8
        viewModel.counterUnit = " стак "
        viewModel.scheduleKind = .weekdays
        viewModel.selectedWeekdays = [.monday, .wednesday, .friday]

        await viewModel.toggleReminder(true)
        XCTAssertTrue(viewModel.reminderEnabled)
        viewModel.reminderTime = makeTime(hour: 8, minute: 30, calendar: context.calendarEngine.calendar)

        XCTAssertTrue(viewModel.canSave)
        let saved = await viewModel.save()
        XCTAssertTrue(saved)
        XCTAssertNil(viewModel.validationError)
        XCTAssertEqual(context.appContainer.dataRevision, 1)

        let habits = try context.repository.fetchHabits(includeArchived: true)
        XCTAssertEqual(habits.count, 2)

        let created = try XCTUnwrap(habits.first { $0.id != existing.id })
        XCTAssertEqual(created.title, "Пить воду")
        XCTAssertEqual(created.emoji, "💧")
        XCTAssertEqual(created.theme, .mint)
        XCTAssertEqual(created.goalType, .counter(target: 8, unit: "стак"))
        XCTAssertEqual(created.schedule, .weekdays([.monday, .wednesday, .friday]))
        XCTAssertEqual(created.reminder, HabitReminder(isEnabled: true, hour: 8, minute: 30))
        XCTAssertEqual(created.createdAt, context.referenceDay)
        XCTAssertFalse(created.isArchived)
        XCTAssertEqual(created.sortOrder, 3)

        XCTAssertTrue(context.notifications.pendingHabitIDsSnapshot().contains(created.id))
        XCTAssertEqual(context.notifications.syncedHabitsSnapshot().last?.id, created.id)
    }

    func testValidationRejectsEmptyTitleAndEmptyWeekdays() async throws {
        let context = try makeTestContext()
        let viewModel = HabitEditorViewModel(mode: .create, container: context.appContainer)

        viewModel.title = "   \n  "
        XCTAssertFalse(viewModel.canSave)
        let emptyTitleSaved = await viewModel.save()
        XCTAssertFalse(emptyTitleSaved)
        XCTAssertNotNil(viewModel.validationError)
        XCTAssertTrue(try context.repository.fetchHabits(includeArchived: true).isEmpty)
        XCTAssertEqual(context.appContainer.dataRevision, 0)

        viewModel.title = "Медитация"
        viewModel.scheduleKind = .weekdays
        viewModel.selectedWeekdays = []
        XCTAssertFalse(viewModel.canSave)

        let emptyWeekdaysSaved = await viewModel.save()
        XCTAssertFalse(emptyWeekdaysSaved)
        XCTAssertNotNil(viewModel.validationError)
        XCTAssertTrue(try context.repository.fetchHabits(includeArchived: true).isEmpty)
        XCTAssertEqual(context.appContainer.dataRevision, 0)
    }

    func testEditExistingHabitPreservesIdentityAndUpdatesFields() async throws {
        let context = try makeTestContext()
        let createdAt = DayKey(year: 2026, month: 10, day: 1)
        let existing = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            reminder: nil,
            createdAt: createdAt,
            isArchived: false,
            sortOrder: 5
        )
        try context.repository.saveHabit(existing)

        let viewModel = HabitEditorViewModel(mode: .edit(existing), container: context.appContainer)
        XCTAssertTrue(viewModel.isEditing)
        XCTAssertEqual(viewModel.navigationTitle, "Изменить привычку")
        XCTAssertEqual(viewModel.title, "Зарядка")
        XCTAssertEqual(viewModel.goalKind, .binary)
        XCTAssertEqual(viewModel.scheduleKind, .daily)
        XCTAssertFalse(viewModel.reminderEnabled)

        viewModel.title = "Бег по вечерам"
        viewModel.emoji = "🏃"
        viewModel.theme = .coral
        viewModel.goalKind = .counter
        viewModel.counterTarget = 30
        viewModel.counterUnit = "мин"
        viewModel.scheduleKind = .weeklyTarget
        viewModel.weeklyTarget = 4

        await viewModel.toggleReminder(true)
        viewModel.reminderTime = makeTime(hour: 21, minute: 45, calendar: context.calendarEngine.calendar)

        let saved = await viewModel.save()
        XCTAssertTrue(saved)
        XCTAssertEqual(context.appContainer.dataRevision, 1)

        let fetched = try context.repository.fetchHabits(includeArchived: true)
        XCTAssertEqual(fetched.count, 1)

        let updated = try XCTUnwrap(fetched.first)
        XCTAssertEqual(updated.id, existing.id)
        XCTAssertEqual(updated.createdAt, createdAt)
        XCTAssertEqual(updated.sortOrder, 5)
        XCTAssertEqual(updated.title, "Бег по вечерам")
        XCTAssertEqual(updated.emoji, "🏃")
        XCTAssertEqual(updated.theme, .coral)
        XCTAssertEqual(updated.goalType, .counter(target: 30, unit: "мин"))
        XCTAssertEqual(updated.schedule, .weeklyTarget(daysPerWeek: 4))
        XCTAssertEqual(updated.reminder, HabitReminder(isEnabled: true, hour: 21, minute: 45))
        XCTAssertTrue(context.notifications.pendingHabitIDsSnapshot().contains(updated.id))
    }

    func testArchiveRemovesPendingNotificationAndUnarchiveRestoresIt() async throws {
        let context = try makeTestContext()
        let habit = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            schedule: .daily,
            reminder: HabitReminder(isEnabled: true, hour: 9, minute: 0),
            createdAt: context.referenceDay,
            isArchived: false,
            sortOrder: 0
        )
        try context.repository.saveHabit(habit)
        await context.notifications.syncReminder(for: habit)
        XCTAssertTrue(context.notifications.pendingHabitIDsSnapshot().contains(habit.id))

        let viewModel = HabitEditorViewModel(mode: .edit(habit), container: context.appContainer)
        let archivedResult = await viewModel.toggleArchive()
        XCTAssertTrue(archivedResult)
        XCTAssertTrue(viewModel.isArchived)
        XCTAssertEqual(context.appContainer.dataRevision, 1)

        let storedAfterArchive = try XCTUnwrap(
            try context.repository.fetchHabits(includeArchived: true).first
        )
        XCTAssertTrue(storedAfterArchive.isArchived)
        XCTAssertFalse(context.notifications.pendingHabitIDsSnapshot().contains(habit.id))
        XCTAssertTrue(context.notifications.removedHabitIDsSnapshot().contains(habit.id))

        let unarchivedResult = await viewModel.toggleArchive()
        XCTAssertTrue(unarchivedResult)
        XCTAssertFalse(viewModel.isArchived)
        XCTAssertEqual(context.appContainer.dataRevision, 2)
        XCTAssertTrue(context.notifications.pendingHabitIDsSnapshot().contains(habit.id))
    }

    func testDeleteHabitRemovesHabitAndNotification() async throws {
        let context = try makeTestContext()
        let habit = Habit(
            title: "Без сладкого",
            emoji: "🍩",
            theme: .violet,
            reminder: HabitReminder(isEnabled: true, hour: 20, minute: 0),
            createdAt: context.referenceDay
        )
        try context.repository.saveHabit(habit)
        try context.repository.upsertEntry(habitID: habit.id, dayKey: context.referenceDay, value: 1)
        await context.notifications.syncReminder(for: habit)

        let viewModel = HabitEditorViewModel(mode: .edit(habit), container: context.appContainer)
        let deleted = await viewModel.deleteHabit()
        XCTAssertTrue(deleted)
        XCTAssertEqual(context.appContainer.dataRevision, 1)

        XCTAssertTrue(try context.repository.fetchHabits(includeArchived: true).isEmpty)
        XCTAssertTrue(try context.repository.fetchEntries(for: habit.id).isEmpty)
        XCTAssertTrue(context.notifications.removedHabitIDsSnapshot().contains(habit.id))
        XCTAssertFalse(context.notifications.pendingHabitIDsSnapshot().contains(habit.id))
    }

    func testToggleReminderHandlesAuthorizationStates() async throws {
        let context = try makeTestContext()
        let viewModel = HabitEditorViewModel(mode: .create, container: context.appContainer)

        context.notifications.setAuthStatus(.notDetermined, requestResult: true)
        await viewModel.toggleReminder(true)
        XCTAssertTrue(viewModel.reminderEnabled)
        XCTAssertFalse(viewModel.showNotificationDeniedAlert)
        XCTAssertEqual(context.notifications.requestAuthorizationCountSnapshot(), 1)

        await viewModel.toggleReminder(false)
        XCTAssertFalse(viewModel.reminderEnabled)

        context.notifications.setAuthStatus(.notDetermined, requestResult: false)
        await viewModel.toggleReminder(true)
        XCTAssertFalse(viewModel.reminderEnabled)
        XCTAssertTrue(viewModel.showNotificationDeniedAlert)
        XCTAssertEqual(context.notifications.requestAuthorizationCountSnapshot(), 2)

        viewModel.showNotificationDeniedAlert = false
        context.notifications.setAuthStatus(.denied, requestResult: false)
        await viewModel.toggleReminder(true)
        XCTAssertFalse(viewModel.reminderEnabled)
        XCTAssertTrue(viewModel.showNotificationDeniedAlert)
        XCTAssertEqual(context.notifications.requestAuthorizationCountSnapshot(), 2)
    }

    func testApplyTemplatePreFillsFieldsInCreateMode() throws {
        let context = try makeTestContext()
        let viewModel = HabitEditorViewModel(mode: .create, container: context.appContainer)

        let readingTemplate = try XCTUnwrap(
            StarterTemplates.quickTemplates.first { $0.id == "reading" }
        )
        viewModel.applyTemplate(readingTemplate)
        XCTAssertEqual(viewModel.title, "Читать 20 страниц")
        XCTAssertEqual(viewModel.emoji, "📖")
        XCTAssertEqual(viewModel.theme, .blue)
        XCTAssertEqual(viewModel.goalKind, .counter)
        XCTAssertEqual(viewModel.counterTarget, 20)
        XCTAssertEqual(viewModel.counterUnit, "стр")
        XCTAssertEqual(viewModel.scheduleKind, .daily)

        let focusTemplate = try XCTUnwrap(
            StarterTemplates.quickTemplates.first { $0.id == "focus" }
        )
        viewModel.applyTemplate(focusTemplate)
        XCTAssertEqual(viewModel.goalKind, .binary)
        XCTAssertEqual(viewModel.scheduleKind, .weekdays)
        XCTAssertEqual(
            viewModel.selectedWeekdays,
            [.monday, .tuesday, .wednesday, .thursday, .friday]
        )
    }

    func testToggleArchivePreservesUnsavedFormEdits() async throws {
        let context = try makeTestContext()
        let existing = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            reminder: nil,
            createdAt: context.referenceDay,
            isArchived: false,
            sortOrder: 3
        )
        try context.repository.saveHabit(existing)

        let viewModel = HabitEditorViewModel(mode: .edit(existing), container: context.appContainer)
        viewModel.title = "  Утренняя пробежка  "
        viewModel.emoji = "🏃"
        viewModel.theme = .coral
        viewModel.goalKind = .counter
        viewModel.counterTarget = 15
        viewModel.counterUnit = "мин"
        viewModel.scheduleKind = .weeklyTarget
        viewModel.weeklyTarget = 4

        let archived = await viewModel.toggleArchive()
        XCTAssertTrue(archived)
        XCTAssertTrue(viewModel.isArchived)

        let stored = try XCTUnwrap(try context.repository.fetchHabit(id: existing.id))
        XCTAssertTrue(stored.isArchived)
        XCTAssertEqual(stored.title, "Утренняя пробежка")
        XCTAssertEqual(stored.emoji, "🏃")
        XCTAssertEqual(stored.theme, .coral)
        XCTAssertEqual(stored.goalType, .counter(target: 15, unit: "мин"))
        XCTAssertEqual(stored.schedule, .weeklyTarget(daysPerWeek: 4))
        XCTAssertEqual(stored.sortOrder, 3)

        // Если поле названия очищено, архивация/восстановление безопасно сохраняет прежнее название.
        viewModel.title = "   "
        let unarchived = await viewModel.toggleArchive()
        XCTAssertTrue(unarchived)
        XCTAssertFalse(viewModel.isArchived)

        let restored = try XCTUnwrap(try context.repository.fetchHabit(id: existing.id))
        XCTAssertFalse(restored.isArchived)
        XCTAssertEqual(restored.title, existing.title)
    }

    func testReminderToggleTitleMatchesScheduleKind() throws {
        let context = try makeTestContext()
        let viewModel = HabitEditorViewModel(mode: .create, container: context.appContainer)

        viewModel.scheduleKind = .daily
        XCTAssertEqual(viewModel.reminderToggleTitle, "Ежедневное напоминание")

        viewModel.scheduleKind = .weekdays
        XCTAssertEqual(viewModel.reminderToggleTitle, "Напоминание по выбранным дням")

        viewModel.scheduleKind = .weeklyTarget
        XCTAssertEqual(viewModel.reminderToggleTitle, "Ежедневное напоминание")
    }

    func testSanitizeEmojiInputAcceptsEmojiRejectsPlainTextAndAllowsEmpty() {
        XCTAssertEqual(HabitEditorViewModel.sanitizeEmojiInput("🏃", fallback: "💪"), "🏃")
        XCTAssertEqual(HabitEditorViewModel.sanitizeEmojiInput("💪🏃", fallback: "💧"), "🏃")
        XCTAssertEqual(HabitEditorViewModel.sanitizeEmojiInput("abc💧", fallback: "💪"), "💧")

        XCTAssertEqual(HabitEditorViewModel.sanitizeEmojiInput("a", fallback: "💪"), "💪")
        XCTAssertEqual(HabitEditorViewModel.sanitizeEmojiInput("123", fallback: "💪"), "💪")
        XCTAssertEqual(HabitEditorViewModel.sanitizeEmojiInput("привет", fallback: "💪"), "💪")

        XCTAssertEqual(HabitEditorViewModel.sanitizeEmojiInput("", fallback: "💪"), "")
        XCTAssertEqual(HabitEditorViewModel.sanitizeEmojiInput("   ", fallback: "💪"), "")
    }

    func testSanitizeEmojiInputNeverReturnsNonEmojiFallbackAndAcceptsVariationSelectorEmojis() {
        XCTAssertEqual(HabitEditorViewModel.sanitizeEmojiInput("abc", fallback: "abc"), "")
        XCTAssertEqual(HabitEditorViewModel.sanitizeEmojiInput("123", fallback: "xyz"), "")
        XCTAssertEqual(HabitEditorViewModel.sanitizeEmojiInput("☀️", fallback: "💪"), "☀️")
        XCTAssertEqual(HabitEditorViewModel.sanitizeEmojiInput("1️⃣", fallback: "💪"), "1️⃣")
    }

    func testEditAndDeleteHabitSyncsSocialCircleMetadataAndRemoval() async throws {
        let context = try makeTestContext()
        let habit = Habit(
            title: "Зарядка", emoji: "💪", theme: .amber, createdAt: context.referenceDay
        )
        try context.repository.saveHabit(habit)
        let originalCircle = try context.appContainer.socialRepository.createCircle(for: habit)
        defer { try? context.appContainer.socialRepository.removeCircle(for: habit.id) }

        let viewModel = HabitEditorViewModel(mode: .edit(habit), container: context.appContainer)
        viewModel.title = "Утренняя пробежка"
        viewModel.emoji = "🏃"
        let saved = await viewModel.save()
        XCTAssertTrue(saved)
        XCTAssertNil(viewModel.validationError)

        let updatedHabit = try XCTUnwrap(try context.repository.fetchHabit(id: habit.id))
        XCTAssertEqual(updatedHabit.title, viewModel.title)
        XCTAssertEqual(updatedHabit.emoji, viewModel.emoji)
        let updatedCircle = try XCTUnwrap(try context.appContainer.socialRepository.circle(for: habit.id))
        XCTAssertEqual(updatedCircle.id, originalCircle.id)
        XCTAssertEqual(updatedCircle.habitTitle, viewModel.title)
        XCTAssertEqual(updatedCircle.habitEmoji, viewModel.emoji)

        let deleteViewModel = HabitEditorViewModel(mode: .edit(updatedHabit), container: context.appContainer)
        let deleted = await deleteViewModel.deleteHabit()
        XCTAssertTrue(deleted)
        XCTAssertNil(deleteViewModel.validationError)
        XCTAssertNil(try context.repository.fetchHabit(id: habit.id))
        XCTAssertNil(try context.appContainer.socialRepository.circle(for: habit.id))
    }

    func testRefreshNotificationStatusUpdatesStatusAndClearsDeniedAlertWhenAuthorized() async throws {
        let context = try makeTestContext()
        let viewModel = HabitEditorViewModel(mode: .create, container: context.appContainer)

        context.notifications.setAuthStatus(.denied, requestResult: false)
        await viewModel.toggleReminder(true)
        XCTAssertEqual(viewModel.notificationAuthStatus, .denied)
        XCTAssertTrue(viewModel.showNotificationDeniedAlert)

        context.notifications.setAuthStatus(.authorized, requestResult: true)
        await viewModel.refreshNotificationStatus()
        XCTAssertEqual(viewModel.notificationAuthStatus, .authorized)
        XCTAssertFalse(viewModel.showNotificationDeniedAlert)

        context.notifications.setAuthStatus(.notDetermined, requestResult: false)
        await viewModel.refreshNotificationStatus()
        XCTAssertEqual(viewModel.notificationAuthStatus, .notDetermined)
    }

    // MARK: - Helpers

    private struct TestContext {
        let appContainer: AppContainer
        let repository: SwiftDataHabitRepository
        let notifications: SpyNotificationService
        let calendarEngine: CalendarEngine
        let referenceDay: DayKey
    }

    private func makeTestContext() throws -> TestContext {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let modelContainer = try ModelContainer(
            for: HabitRecord.self, HabitEntryRecord.self,
            configurations: config
        )
        let repository = SwiftDataHabitRepository(container: modelContainer)
        let calendar = CalendarEngine.makeDefaultCalendar(
            timeZone: TimeZone(secondsFromGMT: 0) ?? .gmt,
            locale: Locale(identifier: "ru_RU")
        )
        let calendarEngine = CalendarEngine(calendar: calendar)
        let referenceDay = DayKey(year: 2026, month: 10, day: 21)
        let fixedClock = FixedClock(now: calendarEngine.noonDate(for: referenceDay))
        let notifications = SpyNotificationService()

        let appContainer = AppContainer(
            modelContainer: modelContainer,
            swiftDataRepository: repository,
            calendarEngine: calendarEngine,
            clock: fixedClock,
            notifications: notifications,
            haptics: NoOpHapticService()
        )

        return TestContext(
            appContainer: appContainer,
            repository: repository,
            notifications: notifications,
            calendarEngine: calendarEngine,
            referenceDay: referenceDay
        )
    }

    private func makeTime(hour: Int, minute: Int, calendar: Calendar) -> Date {
        let components = DateComponents(
            calendar: calendar,
            timeZone: calendar.timeZone,
            year: 2026,
            month: 10,
            day: 21,
            hour: hour,
            minute: minute,
            second: 0
        )
        return calendar.date(from: components) ?? Date()
    }
}

private struct FixedClock: ClockProviding {
    let now: Date
}

fileprivate final class SpyNotificationService: NotificationScheduling, @unchecked Sendable {
    private let lock = NSLock()
    private var authStatus: NotificationAuthStatus = .authorized
    private var requestAuthorizationResult: Bool = true
    private var requestAuthorizationCount: Int = 0
    private var syncedHabits: [Habit] = []
    private var removedHabitIDs: [UUID] = []
    private var pendingHabitIDs: Set<UUID> = []

    func setAuthStatus(_ status: NotificationAuthStatus, requestResult: Bool) {
        lock.withLock {
            authStatus = status
            requestAuthorizationResult = requestResult
        }
    }

    func requestAuthorizationCountSnapshot() -> Int {
        lock.withLock { requestAuthorizationCount }
    }

    func syncedHabitsSnapshot() -> [Habit] {
        lock.withLock { syncedHabits }
    }

    func removedHabitIDsSnapshot() -> [UUID] {
        lock.withLock { removedHabitIDs }
    }

    func pendingHabitIDsSnapshot() -> Set<UUID> {
        lock.withLock { pendingHabitIDs }
    }

    func authorizationStatus() async -> NotificationAuthStatus {
        lock.withLock { authStatus }
    }

    func requestAuthorization() async -> Bool {
        lock.withLock {
            requestAuthorizationCount += 1
            return requestAuthorizationResult
        }
    }

    func syncReminder(for habit: Habit) async {
        lock.withLock {
            syncedHabits.append(habit)
            if !habit.isArchived, let reminder = habit.reminder, reminder.isEnabled {
                pendingHabitIDs.insert(habit.id)
            } else {
                pendingHabitIDs.remove(habit.id)
            }
        }
    }

    func syncAllReminders(for habits: [Habit]) async {
        lock.withLock {
            pendingHabitIDs.removeAll()
        }

        for habit in habits {
            await syncReminder(for: habit)
        }
    }

    func removeReminder(for habitID: UUID) async {
        lock.withLock {
            removedHabitIDs.append(habitID)
            pendingHabitIDs.remove(habitID)
        }
    }
}
