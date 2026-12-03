import XCTest
@testable import HabitCalendar

final class DayKeyTests: XCTestCase {
    func testCompactIntAndISOFormatting() {
        let day = DayKey(year: 2026, month: 2, day: 5)
        XCTAssertEqual(day.compactInt, 20260205)
        XCTAssertEqual(day.isoString, "2026-02-05")
    }

    func testValidationRejectsInvalidDatesAndAcceptsLeapDay() {
        XCTAssertEqual(DayKey.from(compactInt: 20240229), DayKey(year: 2024, month: 2, day: 29))
        XCTAssertNil(DayKey.from(compactInt: 20260229))
        XCTAssertNil(DayKey.from(isoString: "2026-13-01"))
        XCTAssertNil(DayKey.from(isoString: "invalid"))
        XCTAssertEqual(DayKey.from(isoString: "2026-10-21"), DayKey(year: 2026, month: 10, day: 21))
    }

    func testComparableOrdering() {
        let sep30 = DayKey(year: 2026, month: 9, day: 30)
        let oct01 = DayKey(year: 2026, month: 10, day: 1)
        XCTAssertLessThan(sep30, oct01)
    }

    func testCodableDecodingAcceptsValidDatesIncludingLeapDay() throws {
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()

        let leapJSON = Data(#"{"year":2024,"month":2,"day":29}"#.utf8)
        let decodedLeap = try decoder.decode(DayKey.self, from: leapJSON)
        XCTAssertEqual(decodedLeap, DayKey(year: 2024, month: 2, day: 29))

        let encoded = try encoder.encode(decodedLeap)
        let roundTrip = try decoder.decode(DayKey.self, from: encoded)
        XCTAssertEqual(roundTrip, decodedLeap)
    }

    func testCodableDecodingRejectsInvalidDatesAndOutOfRangeYears() {
        let decoder = JSONDecoder()

        let invalidPayloads = [
            #"{"year":2026,"month":2,"day":31}"#,
            #"{"year":2026,"month":2,"day":29}"#,
            #"{"year":1800,"month":1,"day":1}"#,
            #"{"year":10000,"month":1,"day":1}"#,
            #"{"year":2026,"month":4,"day":31}"#,
            #"{"year":2026,"month":0,"day":10}"#
        ]

        for payload in invalidPayloads {
            XCTAssertThrowsError(
                try decoder.decode(DayKey.self, from: Data(payload.utf8)),
                "Expected decoding failure for payload: \(payload)"
            ) { error in
                XCTAssertTrue(error is DecodingError)
            }
        }
    }
}
