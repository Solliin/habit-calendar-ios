import Foundation

/// Единый движок календарной математики (неделя с понедельника, без смещений от времени суток).
struct CalendarEngine: Sendable {
    let calendar: Calendar

    init(calendar: Calendar = CalendarEngine.makeDefaultCalendar()) {
        var normalized = calendar
        normalized.firstWeekday = Weekday.monday.rawValue
        normalized.minimumDaysInFirstWeek = 4
        self.calendar = normalized
    }

    static func makeDefaultCalendar(
        timeZone: TimeZone = .autoupdatingCurrent,
        locale: Locale = Locale(identifier: "ru_RU")
    ) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = Weekday.monday.rawValue
        calendar.minimumDaysInFirstWeek = 4
        calendar.timeZone = timeZone
        calendar.locale = locale
        return calendar
    }

    func dayKey(for date: Date) -> DayKey {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return DayKey(
            year: components.year ?? 1970,
            month: components.month ?? 1,
            day: components.day ?? 1
        )
    }

    func noonDate(for dayKey: DayKey) -> Date {
        let components = DateComponents(
            calendar: calendar,
            timeZone: calendar.timeZone,
            year: dayKey.year,
            month: dayKey.month,
            day: dayKey.day,
            hour: 12,
            minute: 0,
            second: 0
        )
        return calendar.date(from: components) ?? Date()
    }

    private var usesGregorianCalendar: Bool {
        calendar.identifier == .gregorian
    }

    func weekday(for dayKey: DayKey) -> Weekday {
        if usesGregorianCalendar {
            let mondayBasedIndex = ((dayKey.epochDays + 3) % 7 + 7) % 7
            let rawWeekday = ((mondayBasedIndex + 1) % 7) + 1
            return Weekday(rawValue: rawWeekday) ?? .monday
        }
        let raw = calendar.component(.weekday, from: noonDate(for: dayKey))
        return Weekday(rawValue: raw) ?? .monday
    }

    func addingDays(_ offset: Int, to dayKey: DayKey) -> DayKey {
        if usesGregorianCalendar {
            return DayKey.from(epochDays: dayKey.epochDays + offset)
        }
        let base = noonDate(for: dayKey)
        let target = calendar.date(byAdding: .day, value: offset, to: base) ?? base
        return self.dayKey(for: target)
    }

    func daysInMonth(year: Int, month: Int) -> Int {
        if usesGregorianCalendar {
            return DayKey.daysInMonth(year: year, month: month)
        }
        let first = noonDate(for: DayKey(year: year, month: month, day: 1))
        return calendar.range(of: .day, in: .month, for: first)?.count ?? 30
    }

    func leadingEmptySlots(year: Int, month: Int) -> Int {
        let first = DayKey(year: year, month: month, day: 1)
        return weekday(for: first).mondayBasedIndex
    }

    func monthDays(year: Int, month: Int) -> [DayKey] {
        let total = daysInMonth(year: year, month: month)
        return (1...total).map { DayKey(year: year, month: month, day: $0) }
    }

    func trailingDays(endingAt endDay: DayKey, count: Int) -> [DayKey] {
        guard count > 0 else { return [] }
        if usesGregorianCalendar {
            let endEpoch = endDay.epochDays
            return ((endEpoch - count + 1)...endEpoch).map(DayKey.from(epochDays:))
        }
        return (0..<count).reversed().map { offset in
            addingDays(-offset, to: endDay)
        }
    }

    func startOfWeek(containing dayKey: DayKey) -> DayKey {
        if usesGregorianCalendar {
            let mondayIndex = ((dayKey.epochDays + 3) % 7 + 7) % 7
            return DayKey.from(epochDays: dayKey.epochDays - mondayIndex)
        }
        let offset = -weekday(for: dayKey).mondayBasedIndex
        return addingDays(offset, to: dayKey)
    }

    func shiftMonth(year: Int, month: Int, by delta: Int) -> (year: Int, month: Int) {
        if usesGregorianCalendar {
            let totalMonths = year * 12 + (month - 1) + delta
            let targetYear = totalMonths >= 0 ? totalMonths / 12 : (totalMonths - 11) / 12
            let targetMonth = ((totalMonths % 12) + 12) % 12 + 1
            return (targetYear, targetMonth)
        }
        let first = noonDate(for: DayKey(year: year, month: month, day: 1))
        let shifted = calendar.date(byAdding: .month, value: delta, to: first) ?? first
        let key = dayKey(for: shifted)
        return (key.year, key.month)
    }

    func monthTitle(year: Int, month: Int) -> String {
        let raw = DateFormatterCache.shared.string(
            from: noonDate(for: DayKey(year: year, month: month, day: 1)),
            calendar: calendar,
            dateFormat: "LLLL yyyy"
        )
        guard let firstChar = raw.first else { return raw }
        return firstChar.uppercased() + raw.dropFirst()
    }

    func dayMonthTitle(for dayKey: DayKey) -> String {
        DateFormatterCache.shared.string(
            from: noonDate(for: dayKey),
            calendar: calendar,
            dateFormat: "d MMMM"
        )
    }

    func isoDateString(for date: Date) -> String {
        dayKey(for: date).isoString
    }
}

/// Потокобезопасный кэш `DateFormatter`, устраняющий повторные аллокации при форматировании дат.
private final class DateFormatterCache: @unchecked Sendable {
    static let shared = DateFormatterCache()

    private struct CacheKey: Hashable {
        let localeIdentifier: String
        let timeZoneIdentifier: String
        let isAutoUpdating: Bool
        let dateFormat: String
    }

    private let lock = NSLock()
    private var formatters: [CacheKey: DateFormatter] = [:]

    private init() {}

    func string(from date: Date, calendar: Calendar, dateFormat: String) -> String {
        let locale = calendar.locale ?? Locale(identifier: "ru_RU")
        let timeZone = calendar.timeZone
        let key = CacheKey(
            localeIdentifier: locale.identifier,
            timeZoneIdentifier: timeZone.identifier,
            isAutoUpdating: timeZone == .autoupdatingCurrent,
            dateFormat: dateFormat
        )

        lock.lock()
        defer { lock.unlock() }

        let formatter: DateFormatter
        if let cached = formatters[key] {
            formatter = cached
        } else {
            let created = DateFormatter()
            created.calendar = calendar
            created.locale = locale
            created.timeZone = timeZone
            created.dateFormat = dateFormat
            formatters[key] = created
            formatter = created
        }

        return formatter.string(from: date)
    }
}
