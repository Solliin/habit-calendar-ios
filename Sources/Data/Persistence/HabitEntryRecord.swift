import Foundation
import SwiftData

/// Модель SwiftData для хранения отметки выполнения привычки за конкретный день.
@Model
final class HabitEntryRecord {
    var id: UUID
    var dayInt: Int
    var value: Int
    var habit: HabitRecord?

    init(
        id: UUID = UUID(),
        dayInt: Int,
        value: Int,
        habit: HabitRecord? = nil
    ) {
        self.id = id
        self.dayInt = dayInt
        self.value = value
        self.habit = habit
    }
}
