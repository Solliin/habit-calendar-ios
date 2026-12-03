import Foundation
import SwiftData
import XCTest
@testable import HabitCalendar

final class AppRouterAndContainerTests: XCTestCase {
    private let suiteLock = NSLock()
    private var createdSuiteNames: [String] = []

    override func tearDown() {
        suiteLock.lock()
        let suites = createdSuiteNames
        createdSuiteNames.removeAll()
        suiteLock.unlock()

        for suiteName in suites {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }
        super.tearDown()
    }

    @MainActor
    func testAppRouterTransitionsAndSheetRouteIdentifiers() {
        let router = AppRouter()
        let habitID = UUID()
        let habit = Habit(
            id: habitID,
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            createdAt: DayKey(year: 2026, month: 10, day: 21)
        )

        XCTAssertNil(router.activeSheet)

        router.openDetail(habitID: habitID)
        XCTAssertEqual(router.activeSheet, .detail(habitID))
        XCTAssertEqual(router.activeSheet?.id, "detail-\(habitID.uuidString)")

        router.openCreateHabit()
        XCTAssertEqual(router.activeSheet, .editor(.create))
        XCTAssertEqual(router.activeSheet?.id, "editor-create")

        router.openEditHabit(habit)
        XCTAssertEqual(router.activeSheet, .editor(.edit(habit)))
        XCTAssertEqual(router.activeSheet?.id, "editor-edit-\(habit.id.uuidString)")

        router.openSettings()
        XCTAssertEqual(router.activeSheet, .settings)
        XCTAssertEqual(router.activeSheet?.id, "settings")

        router.dismissSheet()
        XCTAssertNil(router.activeSheet)
    }

    @MainActor
    func testAppContainerAppearanceModeDefaultAndPersistenceAcrossReInit() throws {
        let defaults = try makeIsolatedUserDefaults()

        let container1 = try makeContainer(userDefaults: defaults)
        XCTAssertEqual(container1.appearanceMode, .system)

        container1.appearanceMode = .dark
        XCTAssertEqual(container1.appearanceMode, .dark)
        XCTAssertEqual(
            defaults.string(forKey: AppAppearanceMode.storageKey),
            AppAppearanceMode.dark.rawValue
        )

        let container2 = try makeContainer(userDefaults: defaults)
        XCTAssertEqual(container2.appearanceMode, .dark)

        container2.appearanceMode = .light
        XCTAssertEqual(container2.appearanceMode, .light)

        let container3 = try makeContainer(userDefaults: defaults)
        XCTAssertEqual(container3.appearanceMode, .light)

        // Неизвестное сохранённое значение безопасно откатывается к системной теме.
        defaults.set("unknown_mode", forKey: AppAppearanceMode.storageKey)
        let containerWithInvalidRaw = try makeContainer(userDefaults: defaults)
        XCTAssertEqual(containerWithInvalidRaw.appearanceMode, .system)
    }

    @MainActor
    func testAppContainerListDensityDefaultAndPersistenceAcrossReInit() throws {
        let defaults = try makeIsolatedUserDefaults()

        let container1 = try makeContainer(userDefaults: defaults)
        XCTAssertEqual(container1.listDensity, .cards)

        container1.listDensity = .compact
        XCTAssertEqual(container1.listDensity, .compact)
        XCTAssertEqual(
            defaults.string(forKey: HabitListDensity.storageKey),
            HabitListDensity.compact.rawValue
        )

        let container2 = try makeContainer(userDefaults: defaults)
        XCTAssertEqual(container2.listDensity, .compact)

        container2.listDensity = .cards
        XCTAssertEqual(container2.listDensity, .cards)
        XCTAssertEqual(
            defaults.string(forKey: HabitListDensity.storageKey),
            HabitListDensity.cards.rawValue
        )

        let container3 = try makeContainer(userDefaults: defaults)
        XCTAssertEqual(container3.listDensity, .cards)

        // Неизвестное сохранённое значение безопасно откатывается к режиму карточек.
        defaults.set("unknown_density", forKey: HabitListDensity.storageKey)
        let containerWithInvalidRaw = try makeContainer(userDefaults: defaults)
        XCTAssertEqual(containerWithInvalidRaw.listDensity, .cards)
    }

    @MainActor
    func testAppContainerPendingDeepLinkHabitIDConsumedOnce() throws {
        let defaults = try makeIsolatedUserDefaults()
        let container = try makeContainer(userDefaults: defaults)
        let habitID = UUID()

        XCTAssertNil(container.pendingDeepLinkHabitID)
        XCTAssertNil(container.consumePendingDeepLinkHabitID())

        container.pendingDeepLinkHabitID = habitID
        XCTAssertEqual(container.pendingDeepLinkHabitID, habitID)

        let firstConsumed = container.consumePendingDeepLinkHabitID()
        XCTAssertEqual(firstConsumed, habitID)
        XCTAssertNil(container.pendingDeepLinkHabitID)

        let secondConsumed = container.consumePendingDeepLinkHabitID()
        XCTAssertNil(secondConsumed)
    }

    @MainActor
    func testAppContainerInMemoryFallbackFlagsAndMessage() throws {
        let defaults = try makeIsolatedUserDefaults()

        let standardContainer = try makeContainer(userDefaults: defaults)
        XCTAssertFalse(standardContainer.isUsingInMemoryFallback)
        XCTAssertNil(standardContainer.storageFallbackMessage)

        let fallbackMessage = "Не удалось открыть локальное хранилище. Данные работают в памяти."
        let fallbackContainer = try makeContainer(
            userDefaults: defaults,
            isUsingInMemoryFallback: true,
            storageFallbackMessage: fallbackMessage
        )
        XCTAssertTrue(fallbackContainer.isUsingInMemoryFallback)
        XCTAssertEqual(fallbackContainer.storageFallbackMessage, fallbackMessage)
    }

    @MainActor
    func testAppContainerNotifyDataChangedIncrementsRevision() throws {
        let defaults = try makeIsolatedUserDefaults()
        let container = try makeContainer(userDefaults: defaults)

        XCTAssertEqual(container.dataRevision, 0)
        container.notifyDataChanged()
        XCTAssertEqual(container.dataRevision, 1)
        container.notifyDataChanged()
        XCTAssertEqual(container.dataRevision, 2)
    }

    // MARK: - Helpers

    private func registerSuiteForTeardown(_ suiteName: String) {
        suiteLock.lock()
        createdSuiteNames.append(suiteName)
        suiteLock.unlock()
    }

    @MainActor
    private func makeIsolatedUserDefaults() throws -> UserDefaults {
        let suiteName = "AppRouterAndContainerTests.\(UUID().uuidString)"
        registerSuiteForTeardown(suiteName)
        return try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    @MainActor
    private func makeContainer(
        userDefaults: UserDefaults,
        isUsingInMemoryFallback: Bool = false,
        storageFallbackMessage: String? = nil
    ) throws -> AppContainer {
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
        return AppContainer(
            modelContainer: modelContainer,
            swiftDataRepository: repository,
            calendarEngine: engine,
            notifications: NoOpNotificationService(),
            haptics: NoOpHapticService(),
            userDefaults: userDefaults,
            isUsingInMemoryFallback: isUsingInMemoryFallback,
            storageFallbackMessage: storageFallbackMessage
        )
    }
}
