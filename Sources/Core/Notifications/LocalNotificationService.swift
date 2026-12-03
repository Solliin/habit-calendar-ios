import Foundation
import UserNotifications

/// Статус разрешения на отправку локальных уведомлений.
enum NotificationAuthStatus: Equatable, Sendable {
    case notDetermined
    case denied
    case authorized
}

/// Контракт планирования и синхронизации локальных напоминаний для привычек.
protocol NotificationScheduling: Sendable {
    func authorizationStatus() async -> NotificationAuthStatus
    func requestAuthorization() async -> Bool
    func syncReminder(for habit: Habit) async
    func syncAllReminders(for habits: [Habit]) async
    func removeReminder(for habitID: UUID) async
}

/// Абстракция системного центра уведомлений для изолированного unit-тестирования.
protocol NotificationCenterClient: Sendable {
    func authorizationStatus() async -> NotificationAuthStatus
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func add(_ request: UNNotificationRequest) async throws
    func pendingNotificationRequests() async -> [UNNotificationRequest]
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
}

/// Боевая обёртка над `UNUserNotificationCenter`.
final class LiveNotificationCenterClient: NotificationCenterClient, @unchecked Sendable {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func authorizationStatus() async -> NotificationAuthStatus {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .authorized, .provisional, .ephemeral:
            return .authorized
        @unknown default:
            return .notDetermined
        }
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        try await center.requestAuthorization(options: options)
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }

    func pendingNotificationRequests() async -> [UNNotificationRequest] {
        await center.pendingNotificationRequests()
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }
}

/// Планировщик локальных уведомлений поверх `NotificationCenterClient`.
final class LocalNotificationService: NotificationScheduling, Sendable {
    static let habitIDUserInfoKey = "habitID"

    private static let identifierPrefix = "habit-reminder-"
    private let client: NotificationCenterClient

    init(client: NotificationCenterClient) {
        self.client = client
    }

    convenience init(center: UNUserNotificationCenter = .current()) {
        self.init(client: LiveNotificationCenterClient(center: center))
    }

    func authorizationStatus() async -> NotificationAuthStatus {
        await client.authorizationStatus()
    }

    func requestAuthorization() async -> Bool {
        do {
            return try await client.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    func syncReminder(for habit: Habit) async {
        await removeReminder(for: habit.id)

        guard !habit.isArchived,
              let reminder = habit.reminder,
              reminder.isEnabled else {
            return
        }

        let requests = makeNotificationRequests(for: habit, reminder: reminder)
        for request in requests {
            do {
                try await client.add(request)
            } catch {
                // Ошибка регистрации отдельного запроса не должна прерывать остальные напоминания.
                continue
            }
        }
    }

    func syncAllReminders(for habits: [Habit]) async {
        var desiredByID: [String: UNNotificationRequest] = [:]
        for habit in habits where !habit.isArchived {
            guard let reminder = habit.reminder, reminder.isEnabled else { continue }
            for request in makeNotificationRequests(for: habit, reminder: reminder) {
                desiredByID[request.identifier] = request
            }
        }

        let pendingRequests = await client.pendingNotificationRequests()
        var pendingHabitRequests: [String: UNNotificationRequest] = [:]
        for request in pendingRequests where request.identifier.hasPrefix(Self.identifierPrefix) {
            pendingHabitRequests[request.identifier] = request
        }

        var identifiersToRemove: [String] = []
        for (identifier, pending) in pendingHabitRequests {
            if let desired = desiredByID[identifier], Self.requestsMatch(pending, desired) {
                continue
            }
            identifiersToRemove.append(identifier)
        }

        if !identifiersToRemove.isEmpty {
            client.removePendingNotificationRequests(withIdentifiers: identifiersToRemove)
        }

        let sortedDesiredIDs = desiredByID.keys.sorted()
        for identifier in sortedDesiredIDs {
            guard let desired = desiredByID[identifier] else { continue }
            if let existing = pendingHabitRequests[identifier], Self.requestsMatch(existing, desired) {
                continue
            }
            do {
                try await client.add(desired)
            } catch {
                // Ошибка регистрации отдельного запроса не должна прерывать остальные напоминания.
                continue
            }
        }
    }

    private static func requestsMatch(_ lhs: UNNotificationRequest, _ rhs: UNNotificationRequest) -> Bool {
        guard lhs.identifier == rhs.identifier,
              lhs.content.title == rhs.content.title,
              lhs.content.body == rhs.content.body,
              habitID(from: lhs.content.userInfo) == habitID(from: rhs.content.userInfo) else {
            return false
        }

        guard let lhsTrigger = lhs.trigger as? UNCalendarNotificationTrigger,
              let rhsTrigger = rhs.trigger as? UNCalendarNotificationTrigger else {
            return false
        }

        return lhsTrigger.repeats == rhsTrigger.repeats
            && lhsTrigger.dateComponents.year == rhsTrigger.dateComponents.year
            && lhsTrigger.dateComponents.month == rhsTrigger.dateComponents.month
            && lhsTrigger.dateComponents.day == rhsTrigger.dateComponents.day
            && lhsTrigger.dateComponents.hour == rhsTrigger.dateComponents.hour
            && lhsTrigger.dateComponents.minute == rhsTrigger.dateComponents.minute
            && lhsTrigger.dateComponents.weekday == rhsTrigger.dateComponents.weekday
    }

    func removeReminder(for habitID: UUID) async {
        client.removePendingNotificationRequests(withIdentifiers: Self.allIdentifiers(for: habitID))
    }

    // MARK: - Helpers

    static func habitID(from userInfo: [AnyHashable: Any]) -> UUID? {
        guard let rawValue = userInfo[habitIDUserInfoKey] as? String else {
            return nil
        }
        return UUID(uuidString: rawValue)
    }

    func makeNotificationRequests(
        for habit: Habit,
        reminder: HabitReminder
    ) -> [UNNotificationRequest] {
        let hour = min(23, max(0, reminder.hour))
        let minute = min(59, max(0, reminder.minute))

        switch habit.schedule {
        case .daily, .weeklyTarget:
            return [makeDailyRequest(for: habit, hour: hour, minute: minute)]

        case .weekdays(let days):
            guard !days.isEmpty else {
                return []
            }
            if days.count == Weekday.allCases.count {
                return [makeDailyRequest(for: habit, hour: hour, minute: minute)]
            }

            let orderedDays = days.sorted { $0.rawValue < $1.rawValue }
            return orderedDays.map { weekday in
                var components = DateComponents()
                components.weekday = weekday.rawValue
                components.hour = hour
                components.minute = minute
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
                return UNNotificationRequest(
                    identifier: Self.weekdayIdentifier(for: habit.id, weekdayRawValue: weekday.rawValue),
                    content: makeContent(for: habit),
                    trigger: trigger
                )
            }
        }
    }

    private func makeDailyRequest(
        for habit: Habit,
        hour: Int,
        minute: Int
    ) -> UNNotificationRequest {
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        return UNNotificationRequest(
            identifier: Self.baseIdentifier(for: habit.id),
            content: makeContent(for: habit),
            trigger: trigger
        )
    }

    private func makeContent(for habit: Habit) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = habit.displayTitle
        content.body = "Время отметить привычку"
        content.sound = .default
        content.userInfo = [Self.habitIDUserInfoKey: habit.id.uuidString]
        return content
    }

    static func baseIdentifier(for habitID: UUID) -> String {
        "\(identifierPrefix)\(habitID.uuidString)"
    }

    static func weekdayIdentifier(for habitID: UUID, weekdayRawValue: Int) -> String {
        "\(baseIdentifier(for: habitID))-\(weekdayRawValue)"
    }

    static func allIdentifiers(for habitID: UUID) -> [String] {
        let base = baseIdentifier(for: habitID)
        let weekdayIDs = (1...7).map { "\(base)-\($0)" }
        return [base] + weekdayIDs
    }
}

/// Делегат центра уведомлений для отображения баннеров в foreground и deep-link навигации по тапу.
final class NotificationResponseDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    private let onOpenHabit: @MainActor @Sendable (UUID) -> Void

    init(onOpenHabit: @escaping @MainActor @Sendable (UUID) -> Void) {
        self.onOpenHabit = onOpenHabit
        super.init()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let habitID = LocalNotificationService.habitID(
            from: response.notification.request.content.userInfo
        ) {
            let onOpenHabit = self.onOpenHabit
            Task { @MainActor in
                onOpenHabit(habitID)
            }
        }
        completionHandler()
    }
}

/// Заглушка сервиса уведомлений для SwiftUI-превью.
struct NoOpNotificationService: NotificationScheduling {
    init() {}

    func authorizationStatus() async -> NotificationAuthStatus {
        .notDetermined
    }

    func requestAuthorization() async -> Bool {
        false
    }

    func syncReminder(for habit: Habit) async {}

    func syncAllReminders(for habits: [Habit]) async {}

    func removeReminder(for habitID: UUID) async {}
}
