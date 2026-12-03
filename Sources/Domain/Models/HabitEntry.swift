import Foundation

/// Запись о выполнении привычки за конкретный календарный день.
struct HabitEntry: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let habitID: UUID
    let dayKey: DayKey
    var value: Int

    init(
        id: UUID = UUID(),
        habitID: UUID,
        dayKey: DayKey,
        value: Int
    ) {
        self.id = id
        self.habitID = habitID
        self.dayKey = dayKey
        self.value = max(0, value)
    }
}
