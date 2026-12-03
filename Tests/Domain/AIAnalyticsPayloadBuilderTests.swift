import Foundation
import XCTest
@testable import HabitCalendar

final class AIAnalyticsPayloadBuilderTests: XCTestCase {
    private let referenceDay = DayKey(year: 2026, month: 11, day: 30)
    private let engine = CalendarEngine(calendar: CalendarEngine.makeDefaultCalendar(
        timeZone: TimeZone(secondsFromGMT: 0)!, locale: Locale(identifier: "ru_RU")
    ))

    func testEmptyHabitsProduceEmptyAnalytics() {
        let payload = AIAnalyticsPayloadBuilder(calendarEngine: engine).buildPayload(
            habits: [], entriesByHabit: [:], referenceDay: referenceDay
        )
        XCTAssertEqual(payload.activeHabitsCount, 0)
        XCTAssertEqual(payload.rhythmScore, 0)
        XCTAssertEqual(payload.overall30DaysPercent, 0)
        XCTAssertEqual(payload.overall7DaysPercent, 0)
        XCTAssertTrue(payload.habitSnapshots.isEmpty)
        XCTAssertTrue(payload.correlations.isEmpty)
        XCTAssertNil(payload.slipRisk)
    }

    func testPairwiseCorrelationUsesTwentyEligibleDays() throws {
        let days = engine.trailingDays(endingAt: referenceDay, count: 20)
        let start = try XCTUnwrap(days.first)
        let trigger = makeHabit(title: "A", start: start)
        let target = makeHabit(title: "B", start: start)
        var triggerEntries: [DayKey: Int] = [:]
        var targetEntries: [DayKey: Int] = [:]
        for (index, day) in days.enumerated() {
            triggerEntries[day] = index < 10 ? 1 : 0
            targetEntries[day] = index < 9 || index == 10 ? 1 : 0
        }
        let payload = AIAnalyticsPayloadBuilder(calendarEngine: engine).buildPayload(
            habits: [trigger, target],
            entriesByHabit: [trigger.id: triggerEntries, target.id: targetEntries],
            referenceDay: referenceDay
        )
        let correlation = try XCTUnwrap(payload.correlations.first {
            $0.triggerTitle == "A" && $0.targetTitle == "B"
        })
        XCTAssertEqual(correlation.withTriggerPercent, 90)
        XCTAssertEqual(correlation.withoutTriggerPercent, 10)
        XCTAssertGreaterThanOrEqual(correlation.multiplier, 4.0)
    }

    func testCorrelationsRequireAtLeastFourDaysInEachGroup() throws {
        let days = engine.trailingDays(endingAt: referenceDay, count: 10)
        let start = try XCTUnwrap(days.first)
        // Identical completions would otherwise produce a strong correlation in both directions.
        for completedCount in [3, 7] {
            let trigger = makeHabit(title: "A", start: start)
            let target = makeHabit(title: "B", start: start)
            let entries = Dictionary(uniqueKeysWithValues: days.enumerated().map {
                ($0.element, $0.offset < completedCount ? 1 : 0)
            })
            let payload = AIAnalyticsPayloadBuilder(calendarEngine: engine).buildPayload(
                habits: [trigger, target],
                entriesByHabit: [trigger.id: entries, target.id: entries],
                referenceDay: referenceDay
            )
            XCTAssertEqual(payload.correlations.count, 0, "Completed group: \(completedCount)")
        }
    }

    func testThursdayIsDetectedAsWeakestWeekday() throws {
        let days = engine.trailingDays(endingAt: referenceDay, count: 30)
        let habit = makeHabit(title: "Зарядка", start: try XCTUnwrap(days.first))
        let entries = Dictionary(uniqueKeysWithValues: days.map {
            ($0, engine.weekday(for: $0) == .thursday ? 0 : 1)
        })
        let payload = AIAnalyticsPayloadBuilder(calendarEngine: engine).buildPayload(
            habits: [habit], entriesByHabit: [habit.id: entries], referenceDay: referenceDay
        )
        for snapshot in payload.weekdaySnapshots where snapshot.weekday != .thursday {
            XCTAssertGreaterThanOrEqual(snapshot.completionPercent, 85)
        }
        let alert = try XCTUnwrap(payload.slipRisk)
        XCTAssertEqual(alert.weekday, .thursday)
        XCTAssertEqual(alert.completionPercent, 0)
        XCTAssertEqual(alert.badgeText, "Чт · риск срыва")
        XCTAssertFalse(alert.explanation.isEmpty)
    }

    func testOnDeviceReportContainsRussianTextAndPreservesAnalytics() {
        let builder = AIAnalyticsPayloadBuilder(calendarEngine: engine)
        let habit = makeHabit(title: "Зарядка", start: referenceDay)
        let payloads = [
            builder.buildPayload(habits: [], entriesByHabit: [:], referenceDay: referenceDay),
            builder.buildPayload(
                habits: [habit], entriesByHabit: [habit.id: [referenceDay: 1]], referenceDay: referenceDay
            )
        ]
        let now = engine.noonDate(for: referenceDay)
        for payload in payloads {
            let report = builder.buildOnDeviceReport(from: payload, now: now)
            XCTAssertFalse(report.isCloudGenerated)
            XCTAssertEqual(report.generatedAt, now)
            XCTAssertEqual(report.rhythmScore, payload.rhythmScore)
            XCTAssertEqual(report.correlations, payload.correlations)
            XCTAssertEqual(report.slipRisk, payload.slipRisk)
            for text in [report.headline, report.summaryText, report.actionTip] {
                XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                XCTAssertNotNil(text.range(of: "[А-Яа-яЁё]", options: .regularExpression))
            }
        }
    }

    private func makeHabit(title: String, start: DayKey) -> Habit {
        Habit(title: title, emoji: "💪", theme: .coral, createdAt: start)
    }
}
