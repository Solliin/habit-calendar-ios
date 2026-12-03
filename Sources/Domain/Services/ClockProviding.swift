import Foundation

/// Абстракция текущего времени для детерминированных юнит-тестов.
protocol ClockProviding: Sendable {
    var now: Date { get }
}

struct SystemClock: ClockProviding {
    init() {}

    var now: Date {
        Date()
    }
}
