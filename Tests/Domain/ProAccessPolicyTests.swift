import XCTest
@testable import HabitCalendar

final class ProAccessPolicyTests: XCTestCase {
    func testFreeTierLimits() {
        XCTAssertEqual(FreeTierLimits.maxActiveHabits, 4)
        XCTAssertEqual(FreeTierLimits.maxJoinedCircles, 1)
    }

    func testHabitCreationBelowAndAtOrAboveFreeLimit() {
        for count in 0..<4 {
            XCTAssertTrue(ProAccessPolicy.canCreateHabit(activeCount: count, isPro: false))
            XCTAssertTrue(ProAccessPolicy.canCreateHabit(activeCount: count, isPro: true))
        }
        for count in [4, 5, 20, Int.max] {
            XCTAssertFalse(ProAccessPolicy.canCreateHabit(activeCount: count, isPro: false))
            XCTAssertTrue(ProAccessPolicy.canCreateHabit(activeCount: count, isPro: true))
        }
    }

    func testCircleCreationAndJoiningAccess() {
        XCTAssertFalse(ProAccessPolicy.canCreateCircle(isPro: false))
        XCTAssertTrue(ProAccessPolicy.canCreateCircle(isPro: true))
        XCTAssertTrue(ProAccessPolicy.canJoinCircle(joinedCirclesCount: 0, isPro: false))
        for count in [0, 1, 2, 20, Int.max] {
            XCTAssertEqual(
                ProAccessPolicy.canJoinCircle(joinedCirclesCount: count, isPro: false),
                count == 0
            )
            XCTAssertTrue(ProAccessPolicy.canJoinCircle(joinedCirclesCount: count, isPro: true))
        }
    }

    func testAIReportAndHeatmapRequirePro() {
        for isPro in [false, true] {
            XCTAssertEqual(ProAccessPolicy.canAccessFullAIReport(isPro: isPro), isPro)
            XCTAssertEqual(ProAccessPolicy.canAccessHeatmap(isPro: isPro), isPro)
        }
    }

    func testPaywallTriggerIdentifiersAndSubtitles() {
        let cases: [(ProPaywallTrigger, String, String)] = [
            (.habitLimit, "habitLimit", "В бесплатной версии доступно до 4 активных привычек"),
            (.sharedCircles, "sharedCircles", "Приглашайте друзей и идите в одном ритме"),
            (.aiInsights, "aiInsights", "Персональный ИИ-разбор связей и рисков срыва"),
            (.advancedStats, "advancedStats", "12-недельный Heatmap и полная аналитика"),
            (.settingsBanner, "settingsBanner", "Спокойный ритм с друзьями и ИИ")
        ]
        for (trigger, identifier, subtitle) in cases {
            XCTAssertEqual(trigger.id, identifier)
            XCTAssertEqual(trigger.subtitle, subtitle)
        }
        XCTAssertEqual(Set(cases.map { $0.0.id }).count, cases.count)
    }

    func testSubscriptionPlanProductIDsAndBadges() {
        XCTAssertEqual(SubscriptionPlanKind.yearly.id, "yearly")
        XCTAssertEqual(SubscriptionPlanKind.monthly.id, "monthly")
        XCTAssertEqual(SubscriptionPlanKind.yearly.productID, "com.test.habitcalendar.pro.yearly")
        XCTAssertEqual(SubscriptionPlanKind.monthly.productID, "com.test.habitcalendar.pro.monthly")
        XCTAssertEqual(SubscriptionPlanKind.yearly.badge, "-40%")
        XCTAssertNil(SubscriptionPlanKind.monthly.badge)
    }
}
