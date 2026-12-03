import Foundation

/// Контракт репозитория привычек и отметок выполнения.
protocol HabitRepositoryProtocol: Sendable {
    func fetchHabits(includeArchived: Bool) throws -> [Habit]
    func fetchHabit(id: UUID) throws -> Habit?
    func fetchEntries(for habitID: UUID) throws -> [HabitEntry]
    func fetchEntries(from startDay: DayKey, to endDay: DayKey) throws -> [HabitEntry]
    func saveHabit(_ habit: Habit) throws
    func saveHabits(_ habits: [Habit]) throws
    func deleteHabit(id: UUID) throws
    func upsertEntry(habitID: UUID, dayKey: DayKey, value: Int) throws
}

extension HabitRepositoryProtocol {
    func fetchHabit(id: UUID) throws -> Habit? {
        try fetchHabits(includeArchived: true).first(where: { $0.id == id })
    }

    func saveHabits(_ habits: [Habit]) throws {
        for habit in habits {
            try saveHabit(habit)
        }
    }
}

/// Контракт резервного копирования, восстановления и полной очистки данных привычек.
protocol HabitBackupManaging: Sendable {
    func fetchHabits(includeArchived: Bool) throws -> [Habit]
    func fetchAllEntries() throws -> [HabitEntry]
    func replaceAll(habits: [Habit], entries: [HabitEntry]) throws
    func clearAll() throws
}
