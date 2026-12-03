import Foundation
import SwiftData
import XCTest
@testable import HabitCalendar

@MainActor
private final class TrackingHapticsService: HapticsProviding {
    private(set) var isEnabled = true
    private(set) var lightImpactCount = 0
    private(set) var rigidCalls: [CGFloat] = []
    private(set) var successCount = 0
    private(set) var milestoneCount = 0
    private(set) var selectionCount = 0

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
    }

    func impactLight() {
        lightImpactCount += 1
    }

    func impactRigid(intensity: CGFloat) {
        rigidCalls.append(intensity)
    }

    func notifySuccess() {
        successCount += 1
    }

    func notifyMilestone() {
        milestoneCount += 1
    }

    func selectionChanged() {
        selectionCount += 1
    }
}

@MainActor
final class SettingsViewModelTests: XCTestCase {
    private struct FixedClock: ClockProviding {
        let now: Date
    }

    private actor MockNotificationService: NotificationScheduling {
        var status: NotificationAuthStatus
        var requestAuthorizationResult: Bool
        private(set) var syncedHabitIDs: [UUID] = []
        private(set) var syncAllCalls: [[Habit]] = []
        private(set) var removedHabitIDs: [UUID] = []

        init(
            status: NotificationAuthStatus = .notDetermined,
            requestAuthorizationResult: Bool = true
        ) {
            self.status = status
            self.requestAuthorizationResult = requestAuthorizationResult
        }

        func authorizationStatus() async -> NotificationAuthStatus {
            status
        }

        func requestAuthorization() async -> Bool {
            status = requestAuthorizationResult ? .authorized : .denied
            return requestAuthorizationResult
        }

        func syncReminder(for habit: Habit) async {
            syncedHabitIDs.append(habit.id)
        }

        func syncAllReminders(for habits: [Habit]) async {
            syncAllCalls.append(habits)
        }

        func removeReminder(for habitID: UUID) async {
            removedHabitIDs.append(habitID)
        }
    }

    private struct SUT {
        let modelContainer: ModelContainer
        let repository: SwiftDataHabitRepository
        let notifications: MockNotificationService
        let userDefaults: UserDefaults
        let appContainer: AppContainer
        let viewModel: SettingsViewModel
    }

    private func makeIsolatedUserDefaults() throws -> UserDefaults {
        let suiteName = "SettingsViewModelTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }
        return defaults
    }

    private func makeSUT(
        referenceDay: DayKey = DayKey(year: 2026, month: 10, day: 21),
        notificationStatus: NotificationAuthStatus = .notDetermined,
        requestAuthorizationResult: Bool = true,
        userDefaults: UserDefaults? = nil,
        haptics: HapticsProviding = NoOpHapticService()
    ) throws -> SUT {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let modelContainer = try ModelContainer(
            for: HabitRecord.self, HabitEntryRecord.self,
            configurations: config
        )
        let repository = SwiftDataHabitRepository(container: modelContainer)
        let engine = CalendarEngine(
            calendar: CalendarEngine.makeDefaultCalendar(
                timeZone: TimeZone(secondsFromGMT: 0)!,
                locale: Locale(identifier: "ru_RU")
            )
        )
        let fixedDate = engine.noonDate(for: referenceDay)
        let notifications = MockNotificationService(
            status: notificationStatus,
            requestAuthorizationResult: requestAuthorizationResult
        )
        let defaults = try userDefaults ?? makeIsolatedUserDefaults()
        let appContainer = AppContainer(
            modelContainer: modelContainer,
            swiftDataRepository: repository,
            calendarEngine: engine,
            clock: FixedClock(now: fixedDate),
            notifications: notifications,
            haptics: haptics,
            userDefaults: defaults
        )
        let viewModel = SettingsViewModel(container: appContainer)
        return SUT(
            modelContainer: modelContainer,
            repository: repository,
            notifications: notifications,
            userDefaults: defaults,
            appContainer: appContainer,
            viewModel: viewModel
        )
    }

    func testHapticsEnabledUpdatesContainerPersistsAndTogglesService() throws {
        let isolatedDefaults = try makeIsolatedUserDefaults()
        let trackingHaptics = TrackingHapticsService()
        let sut = try makeSUT(userDefaults: isolatedDefaults, haptics: trackingHaptics)

        XCTAssertTrue(sut.viewModel.hapticsEnabled)
        XCTAssertTrue(sut.appContainer.hapticsEnabled)
        XCTAssertTrue(trackingHaptics.isEnabled)

        sut.viewModel.hapticsEnabled = false

        XCTAssertFalse(sut.viewModel.hapticsEnabled)
        XCTAssertFalse(sut.appContainer.hapticsEnabled)
        XCTAssertFalse(trackingHaptics.isEnabled)
        XCTAssertEqual(isolatedDefaults.object(forKey: UIKitHapticService.enabledStorageKey) as? Bool, false)
        XCTAssertTrue(trackingHaptics.rigidCalls.isEmpty)

        let reloadedHaptics = TrackingHapticsService()
        let reloadedContainer = AppContainer(
            modelContainer: sut.modelContainer,
            swiftDataRepository: sut.repository,
            calendarEngine: sut.appContainer.calendarEngine,
            clock: sut.appContainer.clock,
            notifications: sut.notifications,
            haptics: reloadedHaptics,
            userDefaults: isolatedDefaults
        )
        let reloadedVM = SettingsViewModel(container: reloadedContainer)

        XCTAssertFalse(reloadedContainer.hapticsEnabled)
        XCTAssertFalse(reloadedVM.hapticsEnabled)
        XCTAssertFalse(reloadedHaptics.isEnabled)

        reloadedVM.hapticsEnabled = true

        XCTAssertTrue(reloadedVM.hapticsEnabled)
        XCTAssertTrue(reloadedContainer.hapticsEnabled)
        XCTAssertTrue(reloadedHaptics.isEnabled)
        XCTAssertEqual(isolatedDefaults.object(forKey: UIKitHapticService.enabledStorageKey) as? Bool, true)
        XCTAssertEqual(reloadedHaptics.rigidCalls.count, 1)
        XCTAssertEqual(try XCTUnwrap(reloadedHaptics.rigidCalls.last), 0.65, accuracy: 0.001)
    }

    func testLoadCountsActiveAndArchivedHabitsAndNotificationStatus() async throws {
        let sut = try makeSUT(notificationStatus: .authorized)
        let day = DayKey(year: 2026, month: 10, day: 20)

        let active1 = Habit(title: "Зарядка", emoji: "💪", theme: .amber, createdAt: day, isArchived: false, sortOrder: 0)
        let active2 = Habit(title: "Вода", emoji: "💧", theme: .mint, createdAt: day, isArchived: false, sortOrder: 1)
        let archived = Habit(title: "Медитация", emoji: "🧘", theme: .indigo, createdAt: day, isArchived: true, sortOrder: 2)

        try sut.repository.saveHabit(active1)
        try sut.repository.saveHabit(active2)
        try sut.repository.saveHabit(archived)

        await sut.viewModel.load()

        XCTAssertEqual(sut.viewModel.activeCount, 2)
        XCTAssertEqual(sut.viewModel.archivedCount, 1)
        XCTAssertEqual(sut.viewModel.notificationStatus, .authorized)
        XCTAssertEqual(sut.viewModel.archivedHabits, [archived])
        XCTAssertEqual(sut.viewModel.fetchArchivedHabits(), [archived])
    }

    func testRestoreArchivedHabitUnarchivesResyncsReminderAndNotifies() async throws {
        let sut = try makeSUT()
        let day = DayKey(year: 2026, month: 10, day: 20)

        let active = Habit(title: "Зарядка", emoji: "💪", theme: .amber, createdAt: day, isArchived: false, sortOrder: 0)
        let archived = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            schedule: .weekdays([.monday, .wednesday, .friday]),
            reminder: HabitReminder(isEnabled: true, hour: 21, minute: 0),
            createdAt: day,
            isArchived: true,
            sortOrder: 1
        )

        try sut.repository.saveHabit(active)
        try sut.repository.saveHabit(archived)
        await sut.viewModel.load()

        let initialRevision = sut.appContainer.dataRevision

        await sut.viewModel.restoreHabit(archived)

        XCTAssertEqual(sut.appContainer.dataRevision, initialRevision + 1)
        XCTAssertEqual(sut.viewModel.activeCount, 2)
        XCTAssertEqual(sut.viewModel.archivedCount, 0)
        XCTAssertTrue(sut.viewModel.archivedHabits.isEmpty)

        let activeHabits = try sut.repository.fetchHabits(includeArchived: false)
        XCTAssertEqual(activeHabits.count, 2)
        let restored = try XCTUnwrap(activeHabits.first { $0.id == archived.id })
        XCTAssertFalse(restored.isArchived)
        XCTAssertEqual(restored.reminder, archived.reminder)

        let syncedIDs = await sut.notifications.syncedHabitIDs
        XCTAssertEqual(syncedIDs, [archived.id])
    }

    func testDeleteHabitPermanentlyRemovesHabitEntriesAndReminder() async throws {
        let sut = try makeSUT()
        let day1 = DayKey(year: 2026, month: 10, day: 19)
        let day2 = DayKey(year: 2026, month: 10, day: 20)

        let active = Habit(title: "Вода", emoji: "💧", theme: .mint, createdAt: day1, isArchived: false, sortOrder: 0)
        let archived = Habit(title: "Старая цель", emoji: "📦", theme: .coral, createdAt: day1, isArchived: true, sortOrder: 1)

        try sut.repository.saveHabit(active)
        try sut.repository.saveHabit(archived)
        try sut.repository.upsertEntry(habitID: active.id, dayKey: day1, value: 1)
        try sut.repository.upsertEntry(habitID: archived.id, dayKey: day1, value: 1)
        try sut.repository.upsertEntry(habitID: archived.id, dayKey: day2, value: 1)

        await sut.viewModel.load()
        let initialRevision = sut.appContainer.dataRevision

        await sut.viewModel.deleteHabitPermanently(id: archived.id)

        XCTAssertEqual(sut.appContainer.dataRevision, initialRevision + 1)
        XCTAssertEqual(sut.viewModel.activeCount, 1)
        XCTAssertEqual(sut.viewModel.archivedCount, 0)
        XCTAssertTrue(sut.viewModel.archivedHabits.isEmpty)

        XCTAssertEqual(try sut.repository.fetchHabits(includeArchived: true), [active])
        XCTAssertTrue(try sut.repository.fetchEntries(for: archived.id).isEmpty)
        XCTAssertEqual(try sut.repository.fetchAllEntries().count, 1)

        let removedIDs = await sut.notifications.removedHabitIDs
        XCTAssertEqual(removedIDs, [archived.id])
    }

    func testPrepareExportAndImportBackupRoundTrip() async throws {
        let sut = try makeSUT()
        let day1 = DayKey(year: 2026, month: 10, day: 18)
        let day2 = DayKey(year: 2026, month: 10, day: 19)

        let habit1 = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            reminder: HabitReminder(isEnabled: true, hour: 8, minute: 30),
            createdAt: day1,
            isArchived: false,
            sortOrder: 0
        )
        let habit2 = Habit(
            title: "Архивная",
            emoji: "📚",
            theme: .violet,
            goalType: .counter(target: 10, unit: "стр"),
            schedule: .weeklyTarget(daysPerWeek: 4),
            createdAt: day1,
            isArchived: true,
            sortOrder: 1
        )

        try sut.repository.saveHabit(habit1)
        try sut.repository.saveHabit(habit2)
        try sut.repository.upsertEntry(habitID: habit1.id, dayKey: day1, value: 1)
        try sut.repository.upsertEntry(habitID: habit2.id, dayKey: day2, value: 7)

        sut.viewModel.prepareExport()

        XCTAssertTrue(sut.viewModel.isShowingExporter)
        let document = try XCTUnwrap(sut.viewModel.exportDocument)
        XCTAssertFalse(document.data.isEmpty)

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("habit-backup-\(UUID().uuidString).json")
        try document.data.write(to: tempURL, options: .atomic)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: tempURL)
        }

        try sut.repository.clearAll()
        await sut.viewModel.load()
        XCTAssertEqual(sut.viewModel.activeCount, 0)
        XCTAssertEqual(sut.viewModel.archivedCount, 0)

        let revisionBeforeImport = sut.appContainer.dataRevision

        await sut.viewModel.importBackup(from: tempURL)

        XCTAssertEqual(sut.appContainer.dataRevision, revisionBeforeImport + 1)
        XCTAssertEqual(sut.viewModel.activeCount, 1)
        XCTAssertEqual(sut.viewModel.archivedCount, 1)
        XCTAssertEqual(try sut.repository.fetchHabits(includeArchived: true), [habit1, habit2])
        XCTAssertEqual(try sut.repository.fetchAllEntries().count, 2)
        XCTAssertEqual(sut.viewModel.statusAlertTitle, "Импорт завершён")
        XCTAssertEqual(sut.viewModel.statusAlertMessage, "Восстановлено привычек: 2, отметок: 2.")

        let syncCalls = await sut.notifications.syncAllCalls
        XCTAssertEqual(syncCalls.count, 1)
        XCTAssertEqual(syncCalls.first?.count, 2)
    }

    func testImportBackupRejectsInvalidJSONAndPreservesExistingData() async throws {
        let sut = try makeSUT()
        let existing = Habit(
            title: "Пить воду",
            emoji: "💧",
            theme: .mint,
            createdAt: DayKey(year: 2026, month: 10, day: 20)
        )
        try sut.repository.saveHabit(existing)
        await sut.viewModel.load()

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("invalid-backup-\(UUID().uuidString).json")
        try Data("not valid json".utf8).write(to: tempURL, options: .atomic)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: tempURL)
        }

        await sut.viewModel.importBackup(from: tempURL)

        XCTAssertEqual(try sut.repository.fetchHabits(includeArchived: true), [existing])
        XCTAssertEqual(sut.viewModel.activeCount, 1)
        XCTAssertEqual(sut.viewModel.statusAlertTitle, "Ошибка импорта")
    }

    func testResetAllDataClearsRepositoryRemovesRemindersAndRefreshesCounts() async throws {
        let sut = try makeSUT()
        let day = DayKey(year: 2026, month: 10, day: 20)

        let active = Habit(title: "Зарядка", emoji: "💪", theme: .amber, createdAt: day, isArchived: false, sortOrder: 0)
        let archived = Habit(title: "Архив", emoji: "📦", theme: .blue, createdAt: day, isArchived: true, sortOrder: 1)

        try sut.repository.saveHabit(active)
        try sut.repository.saveHabit(archived)
        try sut.repository.upsertEntry(habitID: active.id, dayKey: day, value: 1)
        await sut.viewModel.load()

        let initialRevision = sut.appContainer.dataRevision

        await sut.viewModel.resetAllData()

        XCTAssertTrue(try sut.repository.fetchHabits(includeArchived: true).isEmpty)
        XCTAssertTrue(try sut.repository.fetchAllEntries().isEmpty)
        XCTAssertEqual(sut.viewModel.activeCount, 0)
        XCTAssertEqual(sut.viewModel.archivedCount, 0)
        XCTAssertTrue(sut.viewModel.archivedHabits.isEmpty)
        XCTAssertEqual(sut.appContainer.dataRevision, initialRevision + 1)

        let syncCalls = await sut.notifications.syncAllCalls
        XCTAssertEqual(syncCalls.last, [])
    }

    func testAddStarterTemplatesAppendsMissingTemplatesWithoutDuplication() async throws {
        let sut = try makeSUT()
        let existing = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            createdAt: DayKey(year: 2026, month: 10, day: 15),
            sortOrder: 0
        )
        try sut.repository.saveHabit(existing)

        await sut.viewModel.addStarterTemplates()

        let afterFirstAdd = try sut.repository.fetchHabits(includeArchived: true)
        XCTAssertEqual(afterFirstAdd.count, StarterTemplates.quickTemplates.count)
        XCTAssertEqual(sut.viewModel.activeCount, StarterTemplates.quickTemplates.count)
        XCTAssertEqual(sut.viewModel.statusAlertTitle, "Шаблоны добавлены")

        await sut.viewModel.addStarterTemplates()

        let afterSecondAdd = try sut.repository.fetchHabits(includeArchived: true)
        XCTAssertEqual(afterSecondAdd.count, StarterTemplates.quickTemplates.count)
        XCTAssertEqual(sut.viewModel.statusAlertTitle, "Шаблоны уже добавлены")
    }

    func testRequestNotificationsSyncsRemindersWhenAuthorized() async throws {
        let sut = try makeSUT(notificationStatus: .notDetermined, requestAuthorizationResult: true)
        let habit = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            reminder: HabitReminder(isEnabled: true, hour: 9, minute: 0),
            createdAt: DayKey(year: 2026, month: 10, day: 20)
        )
        try sut.repository.saveHabit(habit)

        await sut.viewModel.requestNotifications()

        XCTAssertEqual(sut.viewModel.notificationStatus, .authorized)
        let syncCalls = await sut.notifications.syncAllCalls
        XCTAssertEqual(syncCalls, [[habit]])
    }

    func testTwoStepConfirmedImportPrepareCancelAndConfirm() async throws {
        let sut = try makeSUT()
        let day1 = DayKey(year: 2026, month: 10, day: 18)
        let day2 = DayKey(year: 2026, month: 10, day: 19)

        let existing = Habit(
            title: "Текущая привычка",
            emoji: "✨",
            theme: .amber,
            createdAt: day1,
            isArchived: false,
            sortOrder: 0
        )
        try sut.repository.saveHabit(existing)
        await sut.viewModel.load()
        XCTAssertEqual(sut.viewModel.activeCount, 1)
        XCTAssertEqual(sut.viewModel.archivedCount, 0)

        let importedActive = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            createdAt: day1,
            isArchived: false,
            sortOrder: 0
        )
        let importedArchived = Habit(
            title: "Архивная цель",
            emoji: "📦",
            theme: .violet,
            createdAt: day1,
            isArchived: true,
            sortOrder: 1
        )
        let snapshot = HabitBackupSnapshot(
            exportedAt: Date(timeIntervalSince1970: 1_792_584_000),
            habits: [importedActive, importedArchived],
            entries: [
                HabitEntry(habitID: importedActive.id, dayKey: day1, value: 10),
                HabitEntry(habitID: importedActive.id, dayKey: day2, value: 20),
                HabitEntry(habitID: importedArchived.id, dayKey: day1, value: 1)
            ]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let backupData = try encoder.encode(snapshot)

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("two-step-backup-\(UUID().uuidString).json")
        try backupData.write(to: tempURL, options: .atomic)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: tempURL)
        }

        // Шаг 1: prepareImport проверяет файл и заполняет pendingImport БЕЗ изменения репозитория.
        await sut.viewModel.prepareImport(from: tempURL)

        let pending = try XCTUnwrap(sut.viewModel.pendingImport)
        XCTAssertEqual(pending.habitsCount, 2)
        XCTAssertEqual(pending.entriesCount, 3)
        XCTAssertTrue(sut.viewModel.isShowingImportConfirmation)
        XCTAssertEqual(try sut.repository.fetchHabits(includeArchived: true), [existing])
        XCTAssertEqual(sut.viewModel.activeCount, 1)
        XCTAssertEqual(sut.viewModel.archivedCount, 0)

        // Шаг 2: отмена оставляет существующие данные нетронутыми.
        sut.viewModel.cancelPendingImport()
        XCTAssertNil(sut.viewModel.pendingImport)
        XCTAssertFalse(sut.viewModel.isShowingImportConfirmation)
        XCTAssertEqual(try sut.repository.fetchHabits(includeArchived: true), [existing])
        XCTAssertEqual(sut.viewModel.activeCount, 1)
        XCTAssertEqual(sut.viewModel.archivedCount, 0)

        // Шаг 3: подтверждение заменяет данные и обновляет счётчики.
        await sut.viewModel.prepareImport(from: tempURL)
        XCTAssertNotNil(sut.viewModel.pendingImport)
        let revisionBeforeConfirm = sut.appContainer.dataRevision

        await sut.viewModel.confirmPendingImport()

        XCTAssertNil(sut.viewModel.pendingImport)
        XCTAssertFalse(sut.viewModel.isShowingImportConfirmation)
        XCTAssertEqual(sut.appContainer.dataRevision, revisionBeforeConfirm + 1)
        XCTAssertEqual(sut.viewModel.activeCount, 1)
        XCTAssertEqual(sut.viewModel.archivedCount, 1)
        XCTAssertEqual(
            try sut.repository.fetchHabits(includeArchived: true),
            [importedActive, importedArchived]
        )
        XCTAssertEqual(try sut.repository.fetchAllEntries().count, 3)
        XCTAssertEqual(sut.viewModel.statusAlertTitle, "Импорт завершён")
        XCTAssertEqual(sut.viewModel.statusAlertMessage, "Восстановлено привычек: 2, отметок: 3.")
    }

    func testAppearanceModeUpdatesContainerAndPersistsToIsolatedUserDefaults() throws {
        let isolatedDefaults = try makeIsolatedUserDefaults()
        let sut = try makeSUT(userDefaults: isolatedDefaults)

        XCTAssertEqual(sut.viewModel.appearanceMode, .system)
        XCTAssertEqual(sut.appContainer.appearanceMode, .system)

        sut.viewModel.appearanceMode = .dark
        XCTAssertEqual(sut.appContainer.appearanceMode, .dark)
        XCTAssertEqual(
            isolatedDefaults.string(forKey: AppAppearanceMode.storageKey),
            AppAppearanceMode.dark.rawValue
        )

        // Пересозданный контейнер с тем же UserDefaults восстанавливает сохранённую тему.
        let reloadedSUT = try makeSUT(userDefaults: isolatedDefaults)
        XCTAssertEqual(reloadedSUT.appContainer.appearanceMode, .dark)
        XCTAssertEqual(reloadedSUT.viewModel.appearanceMode, .dark)

        reloadedSUT.viewModel.appearanceMode = .light
        XCTAssertEqual(
            isolatedDefaults.string(forKey: AppAppearanceMode.storageKey),
            AppAppearanceMode.light.rawValue
        )
    }

    func testListDensityUpdatesContainerAndPersistsToIsolatedUserDefaults() throws {
        let isolatedDefaults = try makeIsolatedUserDefaults()
        let sut = try makeSUT(userDefaults: isolatedDefaults)

        XCTAssertEqual(sut.viewModel.listDensity, .cards)
        XCTAssertEqual(sut.appContainer.listDensity, .cards)

        sut.viewModel.listDensity = .compact
        XCTAssertEqual(sut.appContainer.listDensity, .compact)
        XCTAssertEqual(
            isolatedDefaults.string(forKey: HabitListDensity.storageKey),
            HabitListDensity.compact.rawValue
        )

        // Пересозданный контейнер с тем же UserDefaults восстанавливает сохранённую плотность.
        let reloadedSUT = try makeSUT(userDefaults: isolatedDefaults)
        XCTAssertEqual(reloadedSUT.appContainer.listDensity, .compact)
        XCTAssertEqual(reloadedSUT.viewModel.listDensity, .compact)

        reloadedSUT.viewModel.listDensity = .cards
        XCTAssertEqual(reloadedSUT.appContainer.listDensity, .cards)
        XCTAssertEqual(
            isolatedDefaults.string(forKey: HabitListDensity.storageKey),
            HabitListDensity.cards.rawValue
        )
    }

    func testHandleExportResultAndImportErrorIgnoreUserCancelled() throws {
        let sut = try makeSUT()

        sut.viewModel.handleExportResult(.failure(CocoaError(.userCancelled)))
        XCTAssertNil(sut.viewModel.statusAlertTitle)
        XCTAssertNil(sut.viewModel.statusAlertMessage)

        sut.viewModel.handleImportError(CocoaError(.userCancelled))
        XCTAssertNil(sut.viewModel.statusAlertTitle)
        XCTAssertNil(sut.viewModel.statusAlertMessage)

        let bridgedCancel = NSError(
            domain: CocoaError.errorDomain,
            code: CocoaError.userCancelled.rawValue
        )
        sut.viewModel.handleExportResult(.failure(bridgedCancel))
        sut.viewModel.handleImportError(bridgedCancel)
        XCTAssertNil(sut.viewModel.statusAlertTitle)
        XCTAssertNil(sut.viewModel.statusAlertMessage)

        // Обычная ошибка экспорта отображает алерт.
        sut.viewModel.handleExportResult(.failure(CocoaError(.fileWriteNoPermission)))
        XCTAssertEqual(sut.viewModel.statusAlertTitle, "Ошибка экспорта")
        XCTAssertNotNil(sut.viewModel.statusAlertMessage)

        sut.viewModel.clearStatusAlert()
        XCTAssertNil(sut.viewModel.statusAlertTitle)

        // Обычная ошибка импорта отображает алерт.
        sut.viewModel.handleImportError(CocoaError(.fileReadNoPermission))
        XCTAssertEqual(sut.viewModel.statusAlertTitle, "Ошибка импорта")
        XCTAssertNotNil(sut.viewModel.statusAlertMessage)

        // Успешный экспорт очищает документ и показывает подтверждение.
        sut.viewModel.exportDocument = HabitBackupDocument(data: Data("{}".utf8))
        sut.viewModel.handleExportResult(.success(URL(fileURLWithPath: "/tmp/backup.json")))
        XCTAssertNil(sut.viewModel.exportDocument)
        XCTAssertEqual(sut.viewModel.statusAlertTitle, "Экспорт завершён")
    }

    func testDefaultExportFilenameFormat() throws {
        let sutOct = try makeSUT(referenceDay: DayKey(year: 2026, month: 10, day: 21))
        XCTAssertEqual(sutOct.viewModel.defaultExportFilename, "HabitCalendar-2026-10-21")

        let sutMar = try makeSUT(referenceDay: DayKey(year: 2026, month: 3, day: 5))
        XCTAssertEqual(sutMar.viewModel.defaultExportFilename, "HabitCalendar-2026-03-05")
    }

    func testRequestNotificationsDeniedStatusDoesNotSyncReminders() async throws {
        let sut = try makeSUT(notificationStatus: .notDetermined, requestAuthorizationResult: false)
        let habit = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            reminder: HabitReminder(isEnabled: true, hour: 9, minute: 0),
            createdAt: DayKey(year: 2026, month: 10, day: 20)
        )
        try sut.repository.saveHabit(habit)

        await sut.viewModel.requestNotifications()

        XCTAssertEqual(sut.viewModel.notificationStatus, .denied)
        let syncCalls = await sut.notifications.syncAllCalls
        XCTAssertTrue(syncCalls.isEmpty)

        // Повторный вызов при уже отклонённом статусе также не планирует напоминания.
        let deniedSUT = try makeSUT(notificationStatus: .denied, requestAuthorizationResult: false)
        await deniedSUT.viewModel.load()
        XCTAssertEqual(deniedSUT.viewModel.notificationStatus, .denied)
        await deniedSUT.viewModel.requestNotifications()
        XCTAssertEqual(deniedSUT.viewModel.notificationStatus, .denied)
        let deniedSyncCalls = await deniedSUT.notifications.syncAllCalls
        XCTAssertTrue(deniedSyncCalls.isEmpty)
    }
}
