import Foundation
import XCTest
@testable import HabitCalendar

final class SocialCircleRepositoryTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var repository: LocalSocialCircleRepository!
    private let today = DayKey(year: 2026, month: 11, day: 30)

    override func setUpWithError() throws {
        try super.setUpWithError()
        suiteName = "SocialCircleRepositoryTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        repository = LocalSocialCircleRepository(userDefaults: defaults)
    }

    override func tearDown() {
        repository = nil
        if let suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testInviteParserNormalizesRawCodesAndDeepLinks() {
        let inputs = [
            ("hc-7k4m", "HC-7K4M"),
            ("habitcalendar://join/hc-9a2b", "HC-9A2B"),
            ("habitcalendar://join?code=HC-READ", "HC-READ")
        ]
        for (input, expected) in inputs {
            XCTAssertEqual(HabitCircleInviteParser.extractInviteCode(from: input), expected)
        }
    }

    func testInviteParserRejectsInvalidInputs() {
        for input in ["", "ab", "bad code!", "https://other.com/abc"] {
            XCTAssertNil(HabitCircleInviteParser.extractInviteCode(from: input), input)
        }
    }

    func testInviteParserMakesNormalizedInviteURL() {
        let url = HabitCircleInviteParser.makeInviteURL(code: "  hc-7k4m ")
        XCTAssertEqual(url, "habitcalendar://join/HC-7K4M")
        XCTAssertEqual(HabitCircleInviteParser.extractInviteCode(from: url), "HC-7K4M")
    }

    func testCreateCirclePersistsAndIsIdempotentForSameHabit() throws {
        let habit = makeHabit()
        XCTAssertTrue(try repository.fetchCircles().isEmpty)
        let circle = try repository.createCircle(for: habit)
        XCTAssertEqual(circle.habitID, habit.id)
        XCTAssertEqual(circle.habitTitle, habit.title)
        XCTAssertEqual(circle.habitEmoji, habit.emoji)
        XCTAssertTrue(circle.createdByCurrentUser)
        XCTAssertEqual(HabitCircleInviteParser.extractInviteCode(from: circle.inviteCode), circle.inviteCode)
        XCTAssertEqual(circle.members.count, 1)
        let member = try XCTUnwrap(circle.members.first)
        XCTAssertTrue(member.isCurrentUser)
        XCTAssertFalse(member.completedToday)
        XCTAssertEqual(member.streakDays, 0)
        XCTAssertEqual(try repository.createCircle(for: habit), circle)
        XCTAssertEqual(try reloadedRepository().fetchCircles(), [circle])
        XCTAssertEqual(try repository.circle(for: habit.id), circle)
    }

    func testJoinCircleReturnsMatchingHabitTemplateAndPersists() throws {
        let result = try repository.joinCircle(codeOrURL: "habitcalendar://join/hc-read", today: today)
        XCTAssertEqual(result.circle.inviteCode, "HC-READ")
        XCTAssertFalse(result.circle.createdByCurrentUser)
        XCTAssertEqual(result.circle.habitID, result.habitTemplate.id)
        XCTAssertEqual(result.circle.habitTitle, result.habitTemplate.title)
        XCTAssertEqual(result.circle.habitEmoji, result.habitTemplate.emoji)
        XCTAssertEqual(result.habitTemplate.title, "Читать 20 страниц")
        XCTAssertEqual(result.habitTemplate.createdAt, today)
        XCTAssertEqual(result.habitTemplate.goalType, .binary)
        XCTAssertEqual(result.habitTemplate.schedule, .daily)
        XCTAssertEqual(result.circle.members.filter(\.isCurrentUser).count, 1)
        XCTAssertEqual(result.circle.members.filter { !$0.isCurrentUser }.count, 3)
        XCTAssertEqual(try reloadedRepository().fetchCircles(), [result.circle])
    }

    func testDuplicateJoinThrowsAlreadyJoinedWithoutChangingStorage() throws {
        let joined = try repository.joinCircle(codeOrURL: "HC-7K4M", today: today)
        XCTAssertThrowsError(try repository.joinCircle(codeOrURL: "habitcalendar://join/hc-7k4m", today: today)) {
            XCTAssertEqual($0 as? SocialCircleError, .alreadyJoined)
        }
        XCTAssertEqual(try repository.fetchCircles(), [joined.circle])
    }

    func testInvalidJoinThrowsInvalidInviteCodeWithoutSavingCircle() throws {
        XCTAssertThrowsError(try repository.joinCircle(codeOrURL: "bad code!", today: today)) {
            XCTAssertEqual($0 as? SocialCircleError, .invalidInviteCode)
        }
        XCTAssertTrue(try repository.fetchCircles().isEmpty)
    }

    func testSyncLocalCheckInUpdatesOnlyCurrentUserAndClampsStreak() throws {
        let joined = try repository.joinCircle(codeOrURL: "HC-7K4M", today: today)
        try repository.syncLocalCheckIn(habitID: joined.habitTemplate.id, completedToday: true, streakDays: 8)
        let updated = try XCTUnwrap(reloadedRepository().circle(for: joined.habitTemplate.id))
        let member = try XCTUnwrap(updated.members.first(where: \.isCurrentUser))
        XCTAssertTrue(member.completedToday)
        XCTAssertEqual(member.streakDays, 8)
        XCTAssertEqual(member.statusNote, "Отметка за сегодня выполнена ✓")
        XCTAssertEqual(updated.members.filter { !$0.isCurrentUser }, joined.circle.members.filter { !$0.isCurrentUser })

        try repository.syncLocalCheckIn(habitID: joined.habitTemplate.id, completedToday: false, streakDays: -3)
        let reset = try XCTUnwrap(reloadedRepository().circle(for: joined.habitTemplate.id))
        let resetMember = try XCTUnwrap(reset.members.first(where: \.isCurrentUser))
        XCTAssertFalse(resetMember.completedToday)
        XCTAssertEqual(resetMember.streakDays, 0)
        XCTAssertEqual(resetMember.statusNote, "В круге привычки")
    }

    func testSendingCheersIncrementsAndPersistsFriendCount() throws {
        let joined = try repository.joinCircle(codeOrURL: "HC-7K4M", today: today)
        let friend = try XCTUnwrap(joined.circle.members.first { !$0.isCurrentUser })
        for increment in 1...2 {
            let updated = try repository.sendCheer(circleID: joined.circle.id, memberID: friend.id)
            XCTAssertEqual(updated.members.first { $0.id == friend.id }?.cheersCount, friend.cheersCount + increment)
            XCTAssertEqual(try reloadedRepository().circle(for: joined.habitTemplate.id), updated)
        }
        let story = try XCTUnwrap(repository.friendStoriesToday().first { $0.memberID == friend.id })
        XCTAssertEqual(story.cheersCount, friend.cheersCount + 2)
    }

    func testLeaveCircleRemovesOnlyRequestedCircleAndPersists() throws {
        let first = try repository.joinCircle(codeOrURL: "HC-7K4M", today: today)
        let second = try repository.joinCircle(codeOrURL: "HC-READ", today: today)
        try repository.leaveCircle(id: first.circle.id)
        XCTAssertNil(try repository.circle(for: first.habitTemplate.id))
        XCTAssertEqual(try reloadedRepository().fetchCircles(), [second.circle])
        XCTAssertFalse(try repository.friendStoriesToday().contains { $0.circleID == first.circle.id })
    }

    func testDemoCircleSeedsOnceEvenAfterLeavingAndReinitializing() throws {
        let habit = makeHabit()
        try repository.seedDemoCircleIfNeeded(for: [])
        XCTAssertFalse(defaults.bool(forKey: LocalSocialCircleRepository.defaultSeededKey))
        try repository.seedDemoCircleIfNeeded(for: [habit])
        let seeded = try repository.fetchCircles()
        XCTAssertEqual(seeded.count, 1)
        let circle = try XCTUnwrap(seeded.first)
        XCTAssertEqual(circle.habitID, habit.id)
        XCTAssertEqual(circle.inviteCode, "HC-7K4M")
        XCTAssertEqual(circle.members.count, 4)
        XCTAssertTrue(defaults.bool(forKey: LocalSocialCircleRepository.defaultSeededKey))
        try reloadedRepository().seedDemoCircleIfNeeded(for: [habit, makeHabit()])
        XCTAssertEqual(try repository.fetchCircles(), seeded)
        try repository.leaveCircle(id: circle.id)
        try reloadedRepository().seedDemoCircleIfNeeded(for: [habit])
        XCTAssertTrue(try repository.fetchCircles().isEmpty)
    }

    func testUpdateHabitMetadataRemoveCircleAndClearAllCircles() throws {
        let habit1 = makeHabit()
        let habit2 = makeHabit()
        let circle1 = try repository.createCircle(for: habit1)
        let circle2 = try repository.createCircle(for: habit2)

        try repository.updateHabitMetadata(habitID: habit1.id, title: "Новое имя", emoji: "🔥")
        var expectedCircle1 = circle1
        expectedCircle1.habitTitle = "Новое имя"
        expectedCircle1.habitEmoji = "🔥"
        XCTAssertEqual(try repository.circle(for: habit1.id), expectedCircle1)
        XCTAssertEqual(try repository.circle(for: habit2.id), circle2)
        XCTAssertEqual(try reloadedRepository().circle(for: habit1.id), expectedCircle1)
        XCTAssertEqual(try reloadedRepository().circle(for: habit2.id), circle2)

        try repository.removeCircle(for: habit1.id)
        XCTAssertNil(try repository.circle(for: habit1.id))
        XCTAssertEqual(try repository.circle(for: habit2.id), circle2)
        XCTAssertEqual(try reloadedRepository().fetchCircles(), [circle2])

        try repository.clearAllCircles()
        XCTAssertTrue(try reloadedRepository().fetchCircles().isEmpty)
    }

    private func reloadedRepository() -> LocalSocialCircleRepository {
        LocalSocialCircleRepository(userDefaults: defaults)
    }

    private func makeHabit() -> Habit {
        Habit(title: "Зарядка", emoji: "💪", theme: .coral, createdAt: today)
    }
}
