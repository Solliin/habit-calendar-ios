import Foundation
import SwiftData
import XCTest
@testable import HabitCalendar

@MainActor
final class ProAndSocialFlowTests: XCTestCase {
    // XCTest's synchronous tearDown is nonisolated, including on a MainActor test class.
    nonisolated private let defaultsCleanup = ProFlowDefaultsCleanup()
    nonisolated private let modelCleanup = ProFlowModelCleanup()
    private let today = DayKey(year: 2026, month: 11, day: 30)

    nonisolated override func tearDown() async throws {
        await modelCleanup.removeAll()
        try await super.tearDown()
    }

    nonisolated override func tearDown() {
        defaultsCleanup.removeSuites()
        super.tearDown()
    }

    func testFreeFourthHabitSucceedsFifthIsRejectedAndProAllowsMore() throws {
        let subscription = MockSubscriptionManager(isPro: false)
        let container = try makeContainer(subscription: subscription)
        let template = try XCTUnwrap(StarterTemplates.quickTemplates.first)
        for index in 0..<3 {
            try container.repository.saveHabit(template.makeHabit(createdAt: today, sortOrder: index))
        }
        let viewModel = HabitsListViewModel(container: container)
        viewModel.load()
        XCTAssertEqual(viewModel.cards.count, 3)
        XCTAssertTrue(viewModel.canCreateNewHabit)
        XCTAssertTrue(viewModel.attemptCreateFromTemplate(template))
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.cards.count, 4)
        XCTAssertEqual(try container.repository.fetchHabits(includeArchived: false).count, 4)
        XCTAssertFalse(viewModel.canCreateNewHabit)
        let revisionBeforeRejection = container.dataRevision
        XCTAssertFalse(viewModel.attemptCreateFromTemplate(template))
        XCTAssertEqual(viewModel.cards.count, 4)
        XCTAssertEqual(try container.repository.fetchHabits(includeArchived: false).count, 4)
        XCTAssertEqual(container.dataRevision, revisionBeforeRejection)

        subscription.setDebugOverridePro(true)
        XCTAssertTrue(subscription.isPro)
        for expectedCount in 5...6 {
            XCTAssertTrue(viewModel.canCreateNewHabit)
            XCTAssertTrue(viewModel.attemptCreateFromTemplate(template))
            XCTAssertNil(viewModel.errorMessage)
            XCTAssertEqual(viewModel.cards.count, expectedCount)
            XCTAssertEqual(try container.repository.fetchHabits(includeArchived: false).count, expectedCount)
        }
    }

    func testArchivedHabitsDoNotCountTowardFreeLimit() throws {
        let subscription = MockSubscriptionManager(isPro: false)
        let container = try makeContainer(subscription: subscription)
        let template = try XCTUnwrap(StarterTemplates.quickTemplates.first)

        for index in 0..<3 {
            try container.repository.saveHabit(template.makeHabit(createdAt: today, sortOrder: index))
        }
        for index in 3..<5 {
            var archived = template.makeHabit(createdAt: today, sortOrder: index)
            archived.isArchived = true
            try container.repository.saveHabit(archived)
        }

        let viewModel = HabitsListViewModel(container: container)
        viewModel.load()
        XCTAssertEqual(viewModel.cards.count, 3)
        XCTAssertTrue(viewModel.canCreateNewHabit)

        // 4th active habit succeeds despite 2 archived habits in repository.
        XCTAssertTrue(viewModel.attemptCreateFromTemplate(template))
        XCTAssertEqual(viewModel.cards.count, 4)
        XCTAssertEqual(try container.repository.fetchHabits(includeArchived: false).count, 4)
        XCTAssertEqual(try container.repository.fetchHabits(includeArchived: true).count, 6)

        // 5th active habit is rejected on Free tier.
        XCTAssertFalse(viewModel.canCreateNewHabit)
        XCTAssertFalse(viewModel.attemptCreateFromTemplate(template))
        XCTAssertEqual(viewModel.cards.count, 4)
    }

    func testHabitsListCheerUpdatesFriendStoryAndRepository() throws {
        let container = try makeContainer()
        let joined = try container.socialRepository.joinCircle(codeOrURL: "HC-READ", today: today)
        try container.repository.saveHabit(joined.habitTemplate)
        let viewModel = HabitsListViewModel(container: container)
        viewModel.load()
        let story = try XCTUnwrap(viewModel.friendStories.first)
        viewModel.sendCheer(to: story)
        let updated = try XCTUnwrap(viewModel.friendStories.first { $0.memberID == story.memberID })
        XCTAssertEqual(updated.cheersCount, story.cheersCount + 1)
        let persisted = try XCTUnwrap(container.socialRepository.circle(for: joined.habitTemplate.id))
        XCTAssertEqual(persisted.members.first { $0.id == story.memberID }?.cheersCount, updated.cheersCount)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testHabitDetailCreatesCircleAndSynchronizesCompletedToday() throws {
        let container = try makeContainer(subscription: MockSubscriptionManager(isPro: true))
        let habit = makeHabit()
        try container.repository.saveHabit(habit)
        try container.repository.upsertEntry(habitID: habit.id, dayKey: today, value: 1)
        let viewModel = HabitDetailViewModel(habitID: habit.id, container: container)
        viewModel.load()
        XCTAssertNil(viewModel.circle)
        let revision = container.dataRevision
        let created = try XCTUnwrap(viewModel.createSharingCircle())
        XCTAssertEqual(viewModel.circle, created)
        XCTAssertEqual(created.habitID, habit.id)
        XCTAssertTrue(created.createdByCurrentUser)
        let currentUser = try XCTUnwrap(created.members.first(where: \.isCurrentUser))
        XCTAssertTrue(currentUser.completedToday)
        XCTAssertEqual(currentUser.streakDays, try XCTUnwrap(viewModel.streakSummary).current)
        XCTAssertEqual(try container.socialRepository.circle(for: habit.id), created)
        XCTAssertEqual(container.dataRevision, revision + 1)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testHabitDetailCheersFriendAndUpdatesCircle() throws {
        let container = try makeContainer()
        let joined = try container.socialRepository.joinCircle(codeOrURL: "HC-7K4M", today: today)
        try container.repository.saveHabit(joined.habitTemplate)
        let viewModel = HabitDetailViewModel(habitID: joined.habitTemplate.id, container: container)
        viewModel.load()
        let original = try XCTUnwrap(viewModel.circle)
        let friend = try XCTUnwrap(original.members.first { !$0.isCurrentUser })
        let revision = container.dataRevision
        viewModel.cheerMember(friend.id)
        let updated = try XCTUnwrap(viewModel.circle)
        XCTAssertEqual(updated.id, original.id)
        XCTAssertEqual(updated.members.first { $0.id == friend.id }?.cheersCount, friend.cheersCount + 1)
        XCTAssertEqual(updated.members.filter { $0.id != friend.id }, original.members.filter { $0.id != friend.id })
        XCTAssertEqual(try container.socialRepository.circle(for: joined.habitTemplate.id), updated)
        XCTAssertEqual(container.dataRevision, revision + 1)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testHabitDetailToggleOrIncrementTodaySyncsCheckInToCircle() throws {
        let container = try makeContainer(subscription: MockSubscriptionManager(isPro: true))
        let habit = makeHabit()
        try container.repository.saveHabit(habit)

        let viewModel = HabitDetailViewModel(habitID: habit.id, container: container)
        viewModel.load()
        _ = try XCTUnwrap(viewModel.createSharingCircle())
        XCTAssertEqual(viewModel.circle?.members.first(where: \.isCurrentUser)?.completedToday, false)
        XCTAssertEqual(viewModel.circle?.members.first(where: \.isCurrentUser)?.streakDays, 0)

        viewModel.toggleOrIncrement(dayKey: today)
        XCTAssertEqual(viewModel.todayValue, 1)
        let syncedMember = try XCTUnwrap(viewModel.circle?.members.first(where: \.isCurrentUser))
        XCTAssertTrue(syncedMember.completedToday)
        XCTAssertEqual(syncedMember.streakDays, 1)
        let persistedAfterComplete = try XCTUnwrap(container.socialRepository.circle(for: habit.id))
        XCTAssertEqual(persistedAfterComplete.members.first(where: \.isCurrentUser)?.completedToday, true)
        XCTAssertEqual(persistedAfterComplete.members.first(where: \.isCurrentUser)?.streakDays, 1)

        viewModel.toggleOrIncrement(dayKey: today)
        XCTAssertEqual(viewModel.todayValue, 0)
        let resetMember = try XCTUnwrap(viewModel.circle?.members.first(where: \.isCurrentUser))
        XCTAssertFalse(resetMember.completedToday)
        XCTAssertEqual(resetMember.streakDays, 0)
        let persistedAfterReset = try XCTUnwrap(container.socialRepository.circle(for: habit.id))
        XCTAssertEqual(persistedAfterReset.members.first(where: \.isCurrentUser)?.completedToday, false)
        XCTAssertEqual(persistedAfterReset.members.first(where: \.isCurrentUser)?.streakDays, 0)
    }

    func testStatsLoadProducesImmediateLocalReportAndForcedRefreshReplacesIt() async throws {
        let service = ProFlowRecordingAIService()
        let container = try makeContainer(aiService: service)
        let habit = makeHabit()
        try container.repository.saveHabit(habit)
        try container.repository.upsertEntry(habitID: habit.id, dayKey: today, value: 1)
        let viewModel = StatsViewModel(container: container)
        viewModel.load()
        // Check the local report before the first suspension point.
        let immediate = try XCTUnwrap(viewModel.aiReport)
        XCTAssertFalse(immediate.isCloudGenerated)
        XCTAssertEqual(immediate.generatedAt, container.clock.now)
        XCTAssertEqual(immediate.rhythmScore, 100)
        XCTAssertFalse(immediate.headline.isEmpty)
        XCTAssertTrue(viewModel.hasActiveHabits)
        XCTAssertFalse(viewModel.isRefreshingAI)
        let callsBeforeRefresh = await service.requests
        XCTAssertTrue(callsBeforeRefresh.isEmpty)

        await viewModel.refreshAIReport(force: true)

        let calls = await service.requests
        XCTAssertEqual(calls.count, 1)
        let request = try XCTUnwrap(calls.first)
        XCTAssertTrue(request.forceRefresh)
        XCTAssertEqual(request.payload.referenceDay, today)
        XCTAssertEqual(request.payload.activeHabitsCount, 1)
        XCTAssertEqual(request.payload.habitSnapshots.first?.title, habit.title)
        let refreshed = try XCTUnwrap(viewModel.aiReport)
        XCTAssertEqual(refreshed, ProFlowRecordingAIService.report(for: request.payload))
        XCTAssertTrue(refreshed.isCloudGenerated)
        XCTAssertNotEqual(refreshed, immediate)
        XCTAssertFalse(viewModel.isRefreshingAI)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testDebugProOverridePersistsTrueFalseAndRemoval() throws {
        let defaults = try makeDefaults()
        let manager = StoreKitSubscriptionManager(userDefaults: defaults, listenForUpdates: false)
        XCTAssertNil(manager.debugOverridePro)
        XCTAssertFalse(manager.isPro)
        manager.setDebugOverridePro(true)
        XCTAssertTrue(manager.isPro)
        XCTAssertEqual(manager.debugOverridePro, true)
        XCTAssertEqual(defaults.object(forKey: StoreKitSubscriptionManager.debugOverrideKey) as? Bool, true)
        let enabledReload = StoreKitSubscriptionManager(userDefaults: defaults, listenForUpdates: false)
        XCTAssertTrue(enabledReload.isPro)
        XCTAssertEqual(enabledReload.debugOverridePro, true)

        manager.setDebugOverridePro(false)
        XCTAssertFalse(manager.isPro)
        XCTAssertEqual(manager.debugOverridePro, false)
        XCTAssertEqual(defaults.object(forKey: StoreKitSubscriptionManager.debugOverrideKey) as? Bool, false)
        let disabledReload = StoreKitSubscriptionManager(userDefaults: defaults, listenForUpdates: false)
        XCTAssertFalse(disabledReload.isPro)
        XCTAssertEqual(disabledReload.debugOverridePro, false)

        manager.setDebugOverridePro(nil)
        XCTAssertNil(manager.debugOverridePro)
        XCTAssertNil(defaults.object(forKey: StoreKitSubscriptionManager.debugOverrideKey))
        XCTAssertEqual(manager.isPro, manager.hasActiveStoreKitEntitlement)
        let clearedReload = StoreKitSubscriptionManager(userDefaults: defaults, listenForUpdates: false)
        XCTAssertNil(clearedReload.debugOverridePro)
        XCTAssertFalse(clearedReload.isPro)
    }

    func testDefaultIsProStartsProAndSupportsFreeDebugOverride() throws {
        let defaults = try makeDefaults()
        let manager = StoreKitSubscriptionManager(
            userDefaults: defaults, listenForUpdates: false, defaultIsPro: true
        )
        XCTAssertTrue(manager.isPro)
        XCTAssertEqual(manager.activePlanTitle, "Pro")
        XCTAssertNil(manager.debugOverridePro)

        manager.setDebugOverridePro(false)
        XCTAssertFalse(manager.isPro)
        XCTAssertNil(manager.activePlanTitle)
        XCTAssertEqual(manager.debugOverridePro, false)
        let disabledReload = StoreKitSubscriptionManager(
            userDefaults: defaults, listenForUpdates: false, defaultIsPro: true
        )
        XCTAssertFalse(disabledReload.isPro)
        XCTAssertNil(disabledReload.activePlanTitle)
        XCTAssertEqual(disabledReload.debugOverridePro, false)

        manager.setDebugOverridePro(nil)
        XCTAssertTrue(manager.isPro)
        XCTAssertEqual(manager.activePlanTitle, "Pro")
        XCTAssertNil(manager.debugOverridePro)
        let clearedReload = StoreKitSubscriptionManager(
            userDefaults: defaults, listenForUpdates: false, defaultIsPro: true
        )
        XCTAssertTrue(clearedReload.isPro)
        XCTAssertEqual(clearedReload.activePlanTitle, "Pro")
        XCTAssertNil(clearedReload.debugOverridePro)
    }

    func testHybridAIInsightsCacheInvalidatesWhen7DayOrRhythmScoreChanges() async throws {
        let defaults = try makeDefaults()
        let payload1 = AIAnalyticsPayload(
            referenceDay: today,
            activeHabitsCount: 2,
            overall30DaysPercent: 60,
            overall7DaysPercent: 40,
            rhythmScore: 51,
            habitSnapshots: [],
            weekdaySnapshots: [],
            correlations: [],
            slipRisk: nil
        )
        let payload2 = AIAnalyticsPayload(
            referenceDay: today,
            activeHabitsCount: 2,
            overall30DaysPercent: 60,
            overall7DaysPercent: 80,
            rhythmScore: 69,
            habitSnapshots: [],
            weekdaySnapshots: [],
            correlations: [],
            slipRisk: nil
        )
        let service = HybridAIInsightsService(
            userDefaults: defaults, cacheKey: "test_ai_cache_\(UUID().uuidString)"
        )

        let firstReport = try await service.fetchWeeklyReport(payload: payload1, forceRefresh: false)
        let secondReport = try await service.fetchWeeklyReport(payload: payload2, forceRefresh: false)

        XCTAssertEqual(firstReport.rhythmScore, payload1.rhythmScore)
        XCTAssertEqual(secondReport.rhythmScore, payload2.rhythmScore)
        XCTAssertNotEqual(secondReport.rhythmScore, firstReport.rhythmScore)
    }

    func testPaywallJoinRoutesAndPendingInviteConsumption() throws {
        let router = AppRouter()
        XCTAssertNil(router.activeSheet)
        router.openPaywall(.habitLimit)
        XCTAssertEqual(router.activeSheet, .paywall(.habitLimit))
        XCTAssertEqual(router.activeSheet?.id, "paywall-habitLimit")
        router.openJoinCircle()
        XCTAssertEqual(router.activeSheet, .joinCircle)
        XCTAssertEqual(router.activeSheet?.id, "join-circle")
        router.dismissSheet()
        XCTAssertNil(router.activeSheet)

        let container = try makeContainer()
        XCTAssertNil(container.consumePendingInviteCode())
        container.pendingInviteCode = "HC-READ"
        XCTAssertEqual(container.consumePendingInviteCode(), "HC-READ")
        XCTAssertNil(container.pendingInviteCode)
        XCTAssertNil(container.consumePendingInviteCode())
    }

    func testPendingDeepLinkHabitIDIsConsumedExactlyOnce() throws {
        let container = try makeContainer()
        container.pendingInviteCode = "HC-READ"
        let initialRevision = container.dataRevision

        // Пустое ожидание не меняет состояние контейнера.
        XCTAssertNil(container.pendingDeepLinkHabitID)
        XCTAssertNil(container.consumePendingDeepLinkHabitID())
        XCTAssertNil(container.pendingDeepLinkHabitID)
        XCTAssertEqual(container.pendingInviteCode, "HC-READ")
        XCTAssertEqual(container.dataRevision, initialRevision)

        let habitID = UUID()
        container.pendingDeepLinkHabitID = habitID
        XCTAssertEqual(container.consumePendingDeepLinkHabitID(), habitID)
        XCTAssertNil(container.pendingDeepLinkHabitID)

        // Идентификатор выдаётся только один раз, приглашение остаётся нетронутым.
        XCTAssertNil(container.consumePendingDeepLinkHabitID())
        XCTAssertNil(container.pendingDeepLinkHabitID)
        XCTAssertEqual(container.pendingInviteCode, "HC-READ")
        XCTAssertEqual(container.dataRevision, initialRevision)
    }

    private func makeDefaults() throws -> UserDefaults {
        let suite = "ProAndSocialFlowTests.\(UUID().uuidString)"
        defaultsCleanup.register(suite)
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    private func makeContainer(
        subscription: SubscriptionManaging? = nil,
        aiService: AIInsightsProviding? = nil
    ) throws -> AppContainer {
        let defaults = try makeDefaults()
        // Retain the in-memory stores until actor-isolated teardown; no files are created.
        let modelContainer = try ModelContainer(
            for: HabitRecord.self, HabitEntryRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let repository = SwiftDataHabitRepository(container: modelContainer)
        modelCleanup.register(modelContainer)
        let engine = CalendarEngine(calendar: CalendarEngine.makeDefaultCalendar(
            timeZone: try XCTUnwrap(TimeZone(secondsFromGMT: 0)), locale: Locale(identifier: "ru_RU")
        ))
        return AppContainer(
            modelContainer: modelContainer,
            swiftDataRepository: repository,
            calendarEngine: engine,
            clock: FixedProClock(now: engine.noonDate(for: today)),
            notifications: NoOpNotificationService(),
            haptics: NoOpHapticService(),
            socialRepository: LocalSocialCircleRepository(userDefaults: defaults),
            aiInsightsService: aiService,
            subscriptionManager: subscription ?? MockSubscriptionManager(isPro: false),
            userDefaults: defaults
        )
    }

    private func makeHabit() -> Habit {
        Habit(title: "Зарядка", emoji: "💪", theme: .coral, createdAt: today)
    }
}

private struct FixedProClock: ClockProviding {
    let now: Date
}

@MainActor
private final class ProFlowModelCleanup {
    private var containers: [ModelContainer] = []

    nonisolated init() {}

    func register(_ container: ModelContainer) {
        containers.append(container)
    }

    func removeAll() {
        containers.removeAll()
    }
}

private actor ProFlowRecordingAIService: AIInsightsProviding {
    private(set) var requests: [(payload: AIAnalyticsPayload, forceRefresh: Bool)] = []

    func fetchWeeklyReport(payload: AIAnalyticsPayload, forceRefresh: Bool) async throws -> AIWeeklyReport {
        requests.append((payload, forceRefresh))
        return Self.report(for: payload)
    }

    nonisolated static func report(for payload: AIAnalyticsPayload) -> AIWeeklyReport {
        AIWeeklyReport(
            generatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            rhythmScore: payload.rhythmScore,
            headline: "Облачный анализ ритма",
            summaryText: "Проанализировано привычек: \(payload.activeHabitsCount).",
            correlations: payload.correlations,
            slipRisk: payload.slipRisk,
            actionTip: "Сохраняйте привычное время выполнения.",
            isCloudGenerated: true
        )
    }
}

private final class ProFlowDefaultsCleanup: @unchecked Sendable {
    private let lock = NSLock()
    private var suites: [String] = []

    func register(_ suite: String) {
        lock.withLock { suites.append(suite) }
    }

    func removeSuites() {
        let registered = lock.withLock {
            let registered = suites
            suites.removeAll()
            return registered
        }
        for suite in registered {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }
    }
}
