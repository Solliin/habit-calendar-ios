import Foundation
import SwiftData

/// Ошибки репозитория SwiftData при работе с привычками и отметками.
enum HabitRepositoryError: LocalizedError, Equatable, Sendable {
    case habitNotFound(UUID)

    var errorDescription: String? {
        switch self {
        case .habitNotFound(let id):
            return "Привычка с идентификатором \(id.uuidString) не найдена."
        }
    }
}

/// Реализация репозитория привычек поверх SwiftData.
final class SwiftDataHabitRepository: HabitRepositoryProtocol, HabitBackupManaging, @unchecked Sendable {
    private struct EntryDeduplicationKey: Hashable {
        let habitID: UUID
        let dayInt: Int
    }

    let container: ModelContainer
    private let context: ModelContext
    private let lock = NSRecursiveLock()

    init(container: ModelContainer) {
        self.container = container
        self.context = ModelContext(container)
        self.context.autosaveEnabled = false
    }

    func fetchHabits(includeArchived: Bool) throws -> [Habit] {
        try lock.withLock {
            let sortDescriptors = [
                SortDescriptor(\HabitRecord.sortOrder, order: .forward),
                SortDescriptor(\HabitRecord.createdAtInt, order: .forward)
            ]

            let descriptor: FetchDescriptor<HabitRecord>
            if includeArchived {
                descriptor = FetchDescriptor<HabitRecord>(sortBy: sortDescriptors)
            } else {
                descriptor = FetchDescriptor<HabitRecord>(
                    predicate: #Predicate<HabitRecord> { $0.isArchived == false },
                    sortBy: sortDescriptors
                )
            }

            return try context.fetch(descriptor).map(HabitMapper.toDomain)
        }
    }

    func fetchHabit(id: UUID) throws -> Habit? {
        try lock.withLock {
            guard let record = try fetchHabitRecord(id: id, in: context) else {
                return nil
            }
            return HabitMapper.toDomain(record)
        }
    }

    func fetchEntries(for habitID: UUID) throws -> [HabitEntry] {
        try lock.withLock {
            guard let habitRecord = try fetchHabitRecord(id: habitID, in: context) else {
                return []
            }

            return habitRecord.entries
                .compactMap(HabitMapper.toDomain)
                .sorted { $0.dayKey < $1.dayKey }
        }
    }

    func fetchEntries(from startDay: DayKey, to endDay: DayKey) throws -> [HabitEntry] {
        guard startDay <= endDay else { return [] }

        return try lock.withLock {
            let startInt = startDay.compactInt
            let endInt = endDay.compactInt

            let descriptor = FetchDescriptor<HabitEntryRecord>(
                predicate: #Predicate<HabitEntryRecord> {
                    $0.dayInt >= startInt && $0.dayInt <= endInt
                },
                sortBy: [SortDescriptor(\HabitEntryRecord.dayInt, order: .forward)]
            )

            return try context.fetch(descriptor).compactMap(HabitMapper.toDomain)
        }
    }

    func fetchAllEntries() throws -> [HabitEntry] {
        try lock.withLock {
            let descriptor = FetchDescriptor<HabitEntryRecord>(
                sortBy: [SortDescriptor(\HabitEntryRecord.dayInt, order: .forward)]
            )
            return try context.fetch(descriptor).compactMap(HabitMapper.toDomain)
        }
    }

    func saveHabit(_ habit: Habit) throws {
        try lock.withLock {
            if let existing = try fetchHabitRecord(id: habit.id, in: context) {
                HabitMapper.update(existing, from: habit)
            } else {
                let record = HabitMapper.makeRecord(from: habit)
                context.insert(record)
            }
            try context.save()
        }
    }

    func saveHabits(_ habits: [Habit]) throws {
        guard !habits.isEmpty else { return }

        try lock.withLock {
            let existingRecords = try context.fetch(FetchDescriptor<HabitRecord>())
            var recordsByID: [UUID: HabitRecord] = Dictionary(
                existingRecords.map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )

            for habit in habits {
                if let existing = recordsByID[habit.id] {
                    HabitMapper.update(existing, from: habit)
                } else {
                    let record = HabitMapper.makeRecord(from: habit)
                    context.insert(record)
                    recordsByID[habit.id] = record
                }
            }

            try context.save()
        }
    }

    func deleteHabit(id: UUID) throws {
        try lock.withLock {
            let targetID = id
            let descriptor = FetchDescriptor<HabitRecord>(
                predicate: #Predicate<HabitRecord> { $0.id == targetID }
            )
            let records = try context.fetch(descriptor)
            guard !records.isEmpty else { return }

            for record in records {
                // Материализуем связь до удаления, чтобы каскад корректно сработал и в in-memory хранилище.
                _ = record.entries.count
                context.delete(record)
            }
            try context.save()
        }
    }

    func upsertEntry(habitID: UUID, dayKey: DayKey, value: Int) throws {
        try lock.withLock {
            let targetDayInt = dayKey.compactInt

            guard let habitRecord = try fetchHabitRecord(id: habitID, in: context) else {
                if value <= 0 {
                    return
                }
                throw HabitRepositoryError.habitNotFound(habitID)
            }

            let descriptor = FetchDescriptor<HabitEntryRecord>(
                predicate: #Predicate<HabitEntryRecord> { $0.dayInt == targetDayInt }
            )
            let existingMatches = try context.fetch(descriptor).filter { $0.habit?.id == habitID }

            if value <= 0 {
                guard !existingMatches.isEmpty else { return }
                for entry in existingMatches {
                    context.delete(entry)
                }
                try context.save()
                return
            }

            if let existing = existingMatches.first {
                existing.value = value
                for duplicate in existingMatches.dropFirst() {
                    context.delete(duplicate)
                }
            } else {
                let entryRecord = HabitEntryRecord(
                    id: UUID(),
                    dayInt: targetDayInt,
                    value: value
                )
                context.insert(entryRecord)
                entryRecord.habit = habitRecord
            }

            try context.save()
        }
    }

    func replaceAll(habits: [Habit], entries: [HabitEntry]) throws {
        try lock.withLock {
            var uniqueHabits: [Habit] = []
            var habitIndexByID: [UUID: Int] = [:]
            for habit in habits {
                if let existingIndex = habitIndexByID[habit.id] {
                    uniqueHabits[existingIndex] = habit
                } else {
                    habitIndexByID[habit.id] = uniqueHabits.count
                    uniqueHabits.append(habit)
                }
            }

            var deduplicatedEntries: [HabitEntry] = []
            var entryIndexByKey: [EntryDeduplicationKey: Int] = [:]
            for entry in entries where entry.value > 0 && habitIndexByID[entry.habitID] != nil {
                let key = EntryDeduplicationKey(habitID: entry.habitID, dayInt: entry.dayKey.compactInt)
                if let existingIndex = entryIndexByKey[key] {
                    if entry.value >= deduplicatedEntries[existingIndex].value {
                        deduplicatedEntries[existingIndex] = entry
                    }
                } else {
                    entryIndexByKey[key] = deduplicatedEntries.count
                    deduplicatedEntries.append(entry)
                }
            }

            try deleteAllRecords(in: context)

            var recordsByID: [UUID: HabitRecord] = [:]
            recordsByID.reserveCapacity(uniqueHabits.count)
            for habit in uniqueHabits {
                let record = HabitMapper.makeRecord(from: habit)
                context.insert(record)
                recordsByID[habit.id] = record
            }

            for entry in deduplicatedEntries {
                guard let habitRecord = recordsByID[entry.habitID] else { continue }
                let entryRecord = HabitMapper.makeEntryRecord(from: entry)
                context.insert(entryRecord)
                entryRecord.habit = habitRecord
            }

            try context.save()
        }
    }

    func clearAll() throws {
        try lock.withLock {
            try deleteAllRecords(in: context)
            try context.save()
        }
    }

    private func fetchHabitRecord(id: UUID, in context: ModelContext) throws -> HabitRecord? {
        let targetID = id
        var descriptor = FetchDescriptor<HabitRecord>(
            predicate: #Predicate<HabitRecord> { $0.id == targetID }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func deleteAllRecords(in context: ModelContext) throws {
        let entryRecords = try context.fetch(FetchDescriptor<HabitEntryRecord>())
        for entry in entryRecords {
            context.delete(entry)
        }
        let habitRecords = try context.fetch(FetchDescriptor<HabitRecord>())
        for habit in habitRecords {
            context.delete(habit)
        }
    }
}
