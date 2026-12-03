import UserNotifications
import XCTest
@testable import HabitCalendar

private final class MockNotificationCenterClient: NotificationCenterClient, @unchecked Sendable {
    private let lock = NSLock()
    private var authStatusValue: NotificationAuthStatus = .authorized
    private var requestAuthResultValue = true
    private var pendingByID: [String: UNNotificationRequest] = [:]
    private var pendingOrder: [String] = []
    private var removedBatches: [[String]] = []
    private var addCallsCount = 0

    func setPendingRequests(_ requests: [UNNotificationRequest]) {
        lock.withLock {
            pendingByID.removeAll()
            pendingOrder.removeAll()
            for request in requests {
                pendingByID[request.identifier] = request
                pendingOrder.append(request.identifier)
            }
        }
    }

    func snapshotPendingRequests() -> [UNNotificationRequest] {
        lock.withLock {
            pendingOrder.compactMap { pendingByID[$0] }
        }
    }

    func snapshotRemovedBatches() -> [[String]] {
        lock.withLock { removedBatches }
    }

    func snapshotAddCallsCount() -> Int {
        lock.withLock { addCallsCount }
    }

    func authorizationStatus() async -> NotificationAuthStatus {
        readAuthorizationStatus()
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        readRequestAuthorizationResult()
    }

    func add(_ request: UNNotificationRequest) async throws {
        lock.withLock { addCallsCount += 1 }
        storeRequest(request)
    }

    func pendingNotificationRequests() async -> [UNNotificationRequest] {
        snapshotPendingRequests()
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        lock.withLock {
            removedBatches.append(identifiers)
            let idSet = Set(identifiers)
            for id in idSet {
                pendingByID.removeValue(forKey: id)
            }
            pendingOrder.removeAll { idSet.contains($0) }
        }
    }

    private func readAuthorizationStatus() -> NotificationAuthStatus {
        lock.withLock { authStatusValue }
    }

    private func readRequestAuthorizationResult() -> Bool {
        lock.withLock { requestAuthResultValue }
    }

    private func storeRequest(_ request: UNNotificationRequest) {
        lock.withLock {
            if pendingByID[request.identifier] == nil {
                pendingOrder.append(request.identifier)
            }
            pendingByID[request.identifier] = request
        }
    }
}

final class LocalNotificationServiceTests: XCTestCase {
    private var mockClient: MockNotificationCenterClient!
    private var service: LocalNotificationService!

    override func setUp() {
        super.setUp()
        mockClient = MockNotificationCenterClient()
        service = LocalNotificationService(client: mockClient)
    }

    override func tearDown() {
        service = nil
        mockClient = nil
        super.tearDown()
    }

    func testDailyScheduleCreatesSingleDailyRepeatingRequestWithHabitID() async throws {
        let habit = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            schedule: .daily,
            reminder: HabitReminder(isEnabled: true, hour: 8, minute: 30),
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )

        await service.syncReminder(for: habit)

        let pending = mockClient.snapshotPendingRequests()
        XCTAssertEqual(pending.count, 1)

        let request = try XCTUnwrap(pending.first)
        XCTAssertEqual(request.identifier, LocalNotificationService.baseIdentifier(for: habit.id))
        XCTAssertEqual(request.content.title, habit.displayTitle)
        XCTAssertEqual(LocalNotificationService.habitID(from: request.content.userInfo), habit.id)

        let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertTrue(trigger.repeats)
        XCTAssertEqual(trigger.dateComponents.hour, 8)
        XCTAssertEqual(trigger.dateComponents.minute, 30)
        XCTAssertNil(trigger.dateComponents.weekday)
    }

    func testWeeklyTargetCreatesSingleDailyRepeatingRequest() async throws {
        let habit = Habit(
            title: "Тренировка",
            emoji: "🏋️",
            theme: .coral,
            schedule: .weeklyTarget(daysPerWeek: 3),
            reminder: HabitReminder(isEnabled: true, hour: 19, minute: 45),
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )

        await service.syncReminder(for: habit)

        let pending = mockClient.snapshotPendingRequests()
        XCTAssertEqual(pending.count, 1)

        let request = try XCTUnwrap(pending.first)
        XCTAssertEqual(request.identifier, LocalNotificationService.baseIdentifier(for: habit.id))
        XCTAssertEqual(LocalNotificationService.habitID(from: request.content.userInfo), habit.id)

        let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertTrue(trigger.repeats)
        XCTAssertEqual(trigger.dateComponents.hour, 19)
        XCTAssertEqual(trigger.dateComponents.minute, 45)
        XCTAssertNil(trigger.dateComponents.weekday)
    }

    func testWeekdaysSubsetCreatesMatchingWeekdayRequests() async throws {
        let days: Set<Weekday> = [.monday, .wednesday, .friday]
        let habit = Habit(
            title: "Бег",
            emoji: "🏃",
            theme: .mint,
            schedule: .weekdays(days),
            reminder: HabitReminder(isEnabled: true, hour: 7, minute: 15),
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )

        await service.syncReminder(for: habit)

        let pending = mockClient.snapshotPendingRequests()
        XCTAssertEqual(pending.count, 3)

        let expectedIDs = [
            LocalNotificationService.weekdayIdentifier(for: habit.id, weekdayRawValue: Weekday.monday.rawValue),
            LocalNotificationService.weekdayIdentifier(for: habit.id, weekdayRawValue: Weekday.wednesday.rawValue),
            LocalNotificationService.weekdayIdentifier(for: habit.id, weekdayRawValue: Weekday.friday.rawValue)
        ]
        XCTAssertEqual(pending.map(\.identifier), expectedIDs)

        var scheduledWeekdays: Set<Int> = []
        for request in pending {
            XCTAssertEqual(LocalNotificationService.habitID(from: request.content.userInfo), habit.id)
            let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
            XCTAssertTrue(trigger.repeats)
            XCTAssertEqual(trigger.dateComponents.hour, 7)
            XCTAssertEqual(trigger.dateComponents.minute, 15)
            scheduledWeekdays.insert(try XCTUnwrap(trigger.dateComponents.weekday))
        }
        XCTAssertEqual(
            scheduledWeekdays,
            Set([Weekday.monday.rawValue, Weekday.wednesday.rawValue, Weekday.friday.rawValue])
        )
    }

    func testWeekdaysWithAllSevenDaysCollapsesIntoSingleDailyRequest() async throws {
        let habit = Habit(
            title: "Медитация",
            emoji: "🧘",
            theme: .indigo,
            schedule: .weekdays(Set(Weekday.allCases)),
            reminder: HabitReminder(isEnabled: true, hour: 21, minute: 0),
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )

        await service.syncReminder(for: habit)

        let pending = mockClient.snapshotPendingRequests()
        XCTAssertEqual(pending.count, 1)

        let request = try XCTUnwrap(pending.first)
        XCTAssertEqual(request.identifier, LocalNotificationService.baseIdentifier(for: habit.id))
        let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertTrue(trigger.repeats)
        XCTAssertEqual(trigger.dateComponents.hour, 21)
        XCTAssertEqual(trigger.dateComponents.minute, 0)
        XCTAssertNil(trigger.dateComponents.weekday)
    }

    func testWeekdaysEmptySetCreatesNoRequests() async {
        let habit = Habit(
            title: "Пустое расписание",
            emoji: "🗓️",
            theme: .blue,
            schedule: .weekdays([]),
            reminder: HabitReminder(isEnabled: true, hour: 9, minute: 0),
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )

        await service.syncReminder(for: habit)

        XCTAssertTrue(mockClient.snapshotPendingRequests().isEmpty)
    }

    func testArchivedHabitOrDisabledReminderRemovesPendingAndSchedulesNothing() async {
        var habit = Habit(
            title: "Вода",
            emoji: "💧",
            theme: .mint,
            schedule: .daily,
            reminder: HabitReminder(isEnabled: true, hour: 10, minute: 0),
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )

        await service.syncReminder(for: habit)
        XCTAssertEqual(mockClient.snapshotPendingRequests().count, 1)

        // Архивирование удаляет активное напоминание и не планирует новое.
        habit.isArchived = true
        await service.syncReminder(for: habit)
        XCTAssertTrue(mockClient.snapshotPendingRequests().isEmpty)

        // Повторно активируем, затем отключаем напоминание.
        habit.isArchived = false
        await service.syncReminder(for: habit)
        XCTAssertEqual(mockClient.snapshotPendingRequests().count, 1)

        habit.reminder = HabitReminder(isEnabled: false, hour: 10, minute: 0)
        await service.syncReminder(for: habit)
        XCTAssertTrue(mockClient.snapshotPendingRequests().isEmpty)
    }

    func testSyncAllRemindersCleansUpOrphansWhileIgnoringUnrelatedRequests() async {
        let activeHabit = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            schedule: .daily,
            reminder: HabitReminder(isEnabled: true, hour: 20, minute: 30),
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        let orphanBaseID = LocalNotificationService.baseIdentifier(for: UUID())
        let orphanWeekdayID = LocalNotificationService.weekdayIdentifier(for: UUID(), weekdayRawValue: 2)
        let unrelatedID = "external-app-notification-1"
        let staleActiveWeekdayID = LocalNotificationService.weekdayIdentifier(for: activeHabit.id, weekdayRawValue: 4)

        mockClient.setPendingRequests([
            makeStubRequest(identifier: orphanBaseID),
            makeStubRequest(identifier: orphanWeekdayID),
            makeStubRequest(identifier: unrelatedID),
            makeStubRequest(identifier: staleActiveWeekdayID)
        ])

        await service.syncAllReminders(for: [activeHabit])

        let pendingIDs = Set(mockClient.snapshotPendingRequests().map(\.identifier))
        XCTAssertEqual(
            pendingIDs,
            Set([unrelatedID, LocalNotificationService.baseIdentifier(for: activeHabit.id)])
        )
        XCTAssertFalse(pendingIDs.contains(orphanBaseID))
        XCTAssertFalse(pendingIDs.contains(orphanWeekdayID))
        XCTAssertFalse(pendingIDs.contains(staleActiveWeekdayID))

        let allRemoved = mockClient.snapshotRemovedBatches().flatMap { $0 }
        XCTAssertFalse(allRemoved.contains(unrelatedID))
    }

    func testSyncAllRemindersSkipsRedundantIPCWhenPendingRequestsAlreadyMatchAndUpdatesOnChange() async {
        var habit1 = Habit(
            title: "Read",
            emoji: "📖",
            theme: .blue,
            schedule: .daily,
            reminder: HabitReminder(isEnabled: true, hour: 20, minute: 30),
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        let habit2 = Habit(
            title: "Run",
            emoji: "🏃",
            theme: .mint,
            schedule: .weekdays([.monday, .friday]),
            reminder: HabitReminder(isEnabled: true, hour: 7, minute: 15),
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )

        await service.syncAllReminders(for: [habit1, habit2])
        XCTAssertEqual(mockClient.snapshotAddCallsCount(), 3)
        let expectedIDs = Set([
            LocalNotificationService.baseIdentifier(for: habit1.id),
            LocalNotificationService.weekdayIdentifier(for: habit2.id, weekdayRawValue: Weekday.monday.rawValue),
            LocalNotificationService.weekdayIdentifier(for: habit2.id, weekdayRawValue: Weekday.friday.rawValue)
        ])
        XCTAssertEqual(Set(mockClient.snapshotPendingRequests().map(\.identifier)), expectedIDs)

        let removedCountBefore = mockClient.snapshotRemovedBatches().count
        let addsBefore = mockClient.snapshotAddCallsCount()
        await service.syncAllReminders(for: [habit1, habit2])
        XCTAssertEqual(mockClient.snapshotRemovedBatches().count, removedCountBefore)
        XCTAssertEqual(mockClient.snapshotAddCallsCount(), addsBefore)

        habit1.title = "Read a chapter"
        await service.syncAllReminders(for: [habit1, habit2])
        XCTAssertEqual(mockClient.snapshotAddCallsCount(), addsBefore + 1)
        XCTAssertEqual(mockClient.snapshotRemovedBatches().count, removedCountBefore + 1)
        XCTAssertEqual(mockClient.snapshotRemovedBatches().last, [LocalNotificationService.baseIdentifier(for: habit1.id)])
        let pending = mockClient.snapshotPendingRequests()
        XCTAssertEqual(Set(pending.map(\.identifier)), expectedIDs)
        XCTAssertEqual(pending.first(where: { $0.identifier == LocalNotificationService.baseIdentifier(for: habit1.id) })?.content.title, habit1.displayTitle)
    }

    func testHabitIDExtractionFromUserInfo() {
        let validID = UUID()
        XCTAssertEqual(
            LocalNotificationService.habitID(from: [LocalNotificationService.habitIDUserInfoKey: validID.uuidString]),
            validID
        )
        XCTAssertNil(
            LocalNotificationService.habitID(from: [LocalNotificationService.habitIDUserInfoKey: "not-a-valid-uuid"])
        )
        XCTAssertNil(
            LocalNotificationService.habitID(from: [LocalNotificationService.habitIDUserInfoKey: 12345])
        )
        XCTAssertNil(LocalNotificationService.habitID(from: [:]))
    }

    private func makeStubRequest(identifier: String) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "Stub"
        var components = DateComponents()
        components.hour = 9
        components.minute = 0
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }
}
