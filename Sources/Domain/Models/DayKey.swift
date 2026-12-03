import Foundation

/// Календарный день без привязки к времени суток и смещениям часовых поясов.
struct DayKey: Hashable, Comparable, Codable, Sendable, Identifiable {
    enum CodingKeys: String, CodingKey {
        case year
        case month
        case day
    }

    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let year = try container.decode(Int.self, forKey: .year)
        let month = try container.decode(Int.self, forKey: .month)
        let day = try container.decode(Int.self, forKey: .day)
        guard let valid = DayKey.validated(year: year, month: month, day: day) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Некорректная календарная дата DayKey: \(year)-\(month)-\(day)"
                )
            )
        }
        self = valid
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(year, forKey: .year)
        try container.encode(month, forKey: .month)
        try container.encode(day, forKey: .day)
    }

    var id: Int { compactInt }

    /// Компактное числовое представление вида YYYYMMDD для сортировки и индексации.
    var compactInt: Int {
        year * 10_000 + month * 100 + day
    }

    /// Строковое представление вида YYYY-MM-DD.
    var isoString: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    static func < (lhs: DayKey, rhs: DayKey) -> Bool {
        lhs.compactInt < rhs.compactInt
    }

    static func from(compactInt: Int) -> DayKey? {
        guard compactInt >= 1900_01_01, compactInt <= 9999_12_31 else { return nil }
        let year = compactInt / 10_000
        let month = (compactInt / 100) % 100
        let day = compactInt % 100
        return validated(year: year, month: month, day: day)
    }

    static func from(isoString: String) -> DayKey? {
        let parts = isoString.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return nil
        }
        return validated(year: year, month: month, day: day)
    }

    static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
    }

    static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12:
            return 31
        case 4, 6, 9, 11:
            return 30
        case 2:
            return isLeapYear(year) ? 29 : 28
        default:
            return 30
        }
    }

    /// Количество дней от 1970-01-01 по пролептическому григорианскому календарю.
    var epochDays: Int {
        let adjustedYear = year - (month <= 2 ? 1 : 0)
        let era = (adjustedYear >= 0 ? adjustedYear : adjustedYear - 399) / 400
        let yearOfEra = adjustedYear - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    static func from(epochDays: Int) -> DayKey {
        let shifted = epochDays + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let baseYear = yearOfEra + era * 400
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let mp = (5 * dayOfYear + 2) / 153
        let resolvedDay = dayOfYear - (153 * mp + 2) / 5 + 1
        let resolvedMonth = mp + (mp < 10 ? 3 : -9)
        let resolvedYear = baseYear + (resolvedMonth <= 2 ? 1 : 0)
        return DayKey(year: resolvedYear, month: resolvedMonth, day: resolvedDay)
    }

    static func validated(year: Int, month: Int, day: Int) -> DayKey? {
        guard (1900...9999).contains(year),
              (1...12).contains(month),
              day >= 1,
              day <= daysInMonth(year: year, month: month) else {
            return nil
        }
        return DayKey(year: year, month: month, day: day)
    }
}
