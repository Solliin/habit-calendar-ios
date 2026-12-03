import Foundation
import Observation
import SwiftData
import UserNotifications

/// Главный DI-контейнер приложения с зависимостями для всех экранов.
@Observable
@MainActor
final class AppContainer {
    let modelContainer: ModelContainer
    let repository: HabitRepositoryProtocol
    let swiftDataRepository: SwiftDataHabitRepository
    let backupManager: HabitBackupManaging
    let calendarEngine: CalendarEngine
    let streakCalculator: StreakCalculator
    let progressCalculator: ProgressCalculator
    let overallStatsCalculator: OverallStatsCalculator
    let aiPayloadBuilder: AIAnalyticsPayloadBuilder
    let aiInsightsService: AIInsightsProviding
    let socialRepository: SocialCircleRepositoryProtocol
    let subscriptionManager: SubscriptionManaging
    let clock: ClockProviding
    let notifications: NotificationScheduling
    let haptics: HapticsProviding
    let backupService: JSONBackupService
    let seedService: SeedDataService
    let isUsingInMemoryFallback: Bool
    let storageFallbackMessage: String?

    private let userDefaults: UserDefaults
    private var notificationDelegate: NotificationResponseDelegate?
    private var storedAppearanceMode: AppAppearanceMode = .system
    private var storedListDensity: HabitListDensity = .cards
    private var storedHapticsEnabled: Bool = true

    /// Инкрементируется при любых изменениях привычек или отметок для синхронизации экранов.
    private(set) var dataRevision: Int = 0

    /// Текущий режим оформления интерфейса (системный, светлый или тёмный).
    var appearanceMode: AppAppearanceMode {
        get { storedAppearanceMode }
        set {
            guard storedAppearanceMode != newValue else { return }
            storedAppearanceMode = newValue
            userDefaults.set(newValue.rawValue, forKey: AppAppearanceMode.storageKey)
        }
    }

    /// Плотность отображения списка привычек (карточки или компактный режим).
    var listDensity: HabitListDensity {
        get { storedListDensity }
        set {
            guard storedListDensity != newValue else { return }
            storedListDensity = newValue
            userDefaults.set(newValue.rawValue, forKey: HabitListDensity.storageKey)
        }
    }

    /// Включён ли тактильный отклик в интерфейсе приложения.
    var hapticsEnabled: Bool {
        get { storedHapticsEnabled }
        set {
            guard storedHapticsEnabled != newValue else { return }
            storedHapticsEnabled = newValue
            userDefaults.set(newValue, forKey: UIKitHapticService.enabledStorageKey)
            haptics.setEnabled(newValue)
        }
    }

    /// Ожидающий обработки идентификатор привычки из нажатия на локальное уведомление.
    var pendingDeepLinkHabitID: UUID?

    /// Ожидающий обработки код приглашения в круг друзей из deep link.
    var pendingInviteCode: String?

    init(
        modelContainer: ModelContainer,
        swiftDataRepository: SwiftDataHabitRepository,
        repository: HabitRepositoryProtocol? = nil,
        backupManager: HabitBackupManaging? = nil,
        calendarEngine: CalendarEngine = CalendarEngine(),
        clock: ClockProviding = SystemClock(),
        notifications: NotificationScheduling = LocalNotificationService(),
        haptics: HapticsProviding = UIKitHapticService(),
        backupService: JSONBackupService = JSONBackupService(),
        seedService: SeedDataService = SeedDataService(),
        socialRepository: SocialCircleRepositoryProtocol? = nil,
        aiInsightsService: AIInsightsProviding? = nil,
        subscriptionManager: SubscriptionManaging? = nil,
        userDefaults: UserDefaults = .standard,
        isUsingInMemoryFallback: Bool = false,
        storageFallbackMessage: String? = nil
    ) {
        self.modelContainer = modelContainer
        self.swiftDataRepository = swiftDataRepository
        self.repository = repository ?? swiftDataRepository
        self.backupManager = backupManager ?? swiftDataRepository
        self.calendarEngine = calendarEngine
        self.streakCalculator = StreakCalculator(calendarEngine: calendarEngine)
        self.progressCalculator = ProgressCalculator(calendarEngine: calendarEngine)
        self.overallStatsCalculator = OverallStatsCalculator(calendarEngine: calendarEngine)
        let payloadBuilder = AIAnalyticsPayloadBuilder(calendarEngine: calendarEngine)
        self.aiPayloadBuilder = payloadBuilder
        self.aiInsightsService = aiInsightsService ?? HybridAIInsightsService(
            userDefaults: userDefaults,
            builder: payloadBuilder
        )
        self.socialRepository = socialRepository ?? LocalSocialCircleRepository(userDefaults: userDefaults)
        self.subscriptionManager = subscriptionManager ?? StoreKitSubscriptionManager(userDefaults: userDefaults)
        self.clock = clock
        self.notifications = notifications
        self.haptics = haptics
        self.backupService = backupService
        self.seedService = seedService
        self.userDefaults = userDefaults
        self.isUsingInMemoryFallback = isUsingInMemoryFallback
        self.storageFallbackMessage = storageFallbackMessage

        if let storedRawValue = userDefaults.string(forKey: AppAppearanceMode.storageKey),
           let storedMode = AppAppearanceMode(rawValue: storedRawValue) {
            self.storedAppearanceMode = storedMode
        } else {
            self.storedAppearanceMode = .system
        }

        if let storedDensityRawValue = userDefaults.string(forKey: HabitListDensity.storageKey),
           let storedDensity = HabitListDensity(rawValue: storedDensityRawValue) {
            self.storedListDensity = storedDensity
        } else {
            self.storedListDensity = .cards
        }

        let resolvedHapticsEnabled = userDefaults.object(forKey: UIKitHapticService.enabledStorageKey) as? Bool ?? true
        self.storedHapticsEnabled = resolvedHapticsEnabled
        self.haptics.setEnabled(resolvedHapticsEnabled)
    }

    var todayDayKey: DayKey {
        calendarEngine.dayKey(for: clock.now)
    }

    func notifyDataChanged() {
        dataRevision &+= 1
    }

    func consumePendingDeepLinkHabitID() -> UUID? {
        guard let habitID = pendingDeepLinkHabitID else { return nil }
        pendingDeepLinkHabitID = nil
        return habitID
    }

    func consumePendingInviteCode() -> String? {
        guard let code = pendingInviteCode else { return nil }
        pendingInviteCode = nil
        return code
    }

    func configureNotificationDelegate() {
        let delegate = NotificationResponseDelegate { [weak self] habitID in
            self?.pendingDeepLinkHabitID = habitID
        }
        self.notificationDelegate = delegate
        UNUserNotificationCenter.current().delegate = delegate
    }

    func prepareInitialData() {
        try? seedService.seedIfNeeded(
            into: repository,
            referenceDay: todayDayKey,
            calendarEngine: calendarEngine
        )
        if let habits = try? repository.fetchHabits(includeArchived: false) {
            try? socialRepository.seedDemoCircleIfNeeded(for: habits)
            let today = todayDayKey
            for habit in habits {
                guard (try? socialRepository.circle(for: habit.id)) != nil else { continue }
                let entries = (try? repository.fetchEntries(for: habit.id)) ?? []
                let entriesByDay = Dictionary(
                    entries.map { ($0.dayKey, max(0, $0.value)) },
                    uniquingKeysWith: { max($0, $1) }
                )
                let streak = streakCalculator.calculate(
                    habit: habit,
                    entriesByDay: entriesByDay,
                    referenceDay: today
                )
                let todayValue = entriesByDay[today] ?? 0
                try? socialRepository.syncLocalCheckIn(
                    habitID: habit.id,
                    completedToday: habit.goalType.isCompleted(value: todayValue),
                    streakDays: streak.comparableDays
                )
            }
        }
    }

    func syncAllReminders() async {
        guard let habits = try? repository.fetchHabits(includeArchived: true) else { return }
        await notifications.syncAllReminders(for: habits)
    }

    static func makeLive() -> AppContainer {
        let schema = Schema(versionedSchema: HabitSchemaV1.self)
        let container: ModelContainer
        let isUsingInMemoryFallback: Bool
        let storageFallbackMessage: String?

        do {
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
            container = try ModelContainer(
                for: schema,
                migrationPlan: HabitMigrationPlan.self,
                configurations: [config]
            )
            isUsingInMemoryFallback = false
            storageFallbackMessage = nil
        } catch {
            // Запасной вариант, чтобы приложение не падало при повреждении локальной базы.
            let fallbackConfig = ModelConfiguration(isStoredInMemoryOnly: true)
            container = (try? ModelContainer(
                for: HabitRecord.self, HabitEntryRecord.self,
                configurations: fallbackConfig
            )) ?? {
                preconditionFailure("Unable to create SwiftData ModelContainer: \(error)")
            }()
            isUsingInMemoryFallback = true
            storageFallbackMessage = "Не удалось открыть локальное хранилище. Данные работают в памяти и не сохранятся после перезапуска."
        }

        let repo = SwiftDataHabitRepository(container: container)
        let subscriptionManager = StoreKitSubscriptionManager(
            userDefaults: .standard,
            listenForUpdates: false,
            defaultIsPro: true
        )
        let appContainer = AppContainer(
            modelContainer: container,
            swiftDataRepository: repo,
            subscriptionManager: subscriptionManager,
            isUsingInMemoryFallback: isUsingInMemoryFallback,
            storageFallbackMessage: storageFallbackMessage
        )
        appContainer.prepareInitialData()
        appContainer.configureNotificationDelegate()
        return appContainer
    }

    static func makePreview() -> AppContainer {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try! ModelContainer(
            for: HabitRecord.self, HabitEntryRecord.self,
            configurations: config
        )
        let repo = SwiftDataHabitRepository(container: container)
        let engine = CalendarEngine()
        let today = engine.dayKey(for: Date())
        let seed = StarterTemplates.starterSeed(referenceDay: today, calendarEngine: engine)
        try? repo.replaceAll(habits: seed.habits, entries: seed.entries)

        let previewDefaults = UserDefaults(suiteName: "habit_calendar.preview") ?? .standard
        let previewSocial = LocalSocialCircleRepository(userDefaults: previewDefaults)
        try? previewSocial.seedDemoCircleIfNeeded(for: seed.habits)

        return AppContainer(
            modelContainer: container,
            swiftDataRepository: repo,
            calendarEngine: engine,
            notifications: NoOpNotificationService(),
            haptics: NoOpHapticService(),
            socialRepository: previewSocial,
            subscriptionManager: MockSubscriptionManager(isPro: true, activePlanTitle: "Годовой"),
            userDefaults: previewDefaults
        )
    }
}
