import Foundation

/// Снимок данных приложения для экспорта и восстановления в формате JSON.
struct HabitBackupSnapshot: Codable, Sendable, Equatable {
    static let currentVersion = 1

    let version: Int
    let exportedAt: Date
    let habits: [Habit]
    let entries: [HabitEntry]

    init(
        version: Int = HabitBackupSnapshot.currentVersion,
        exportedAt: Date,
        habits: [Habit],
        entries: [HabitEntry]
    ) {
        self.version = version
        self.exportedAt = exportedAt
        self.habits = habits
        self.entries = entries
    }
}

/// Ошибки экспорта и импорта JSON-резервной копии.
enum JSONBackupError: LocalizedError, Equatable, Sendable {
    case invalidJSON
    case unsupportedVersion(Int)

    var errorDescription: String? {
        switch self {
        case .invalidJSON:
            return "Не удалось прочитать резервную копию: некорректный формат JSON."
        case .unsupportedVersion(let version):
            return "Неподдерживаемая версия резервной копии: \(version)."
        }
    }
}

/// Сервис экспорта и импорта данных привычек в JSON.
struct JSONBackupService: Sendable {
    private struct SnapshotVersionHeader: Decodable {
        let version: Int
    }

    private struct EntryDeduplicationKey: Hashable {
        let habitID: UUID
        let dayInt: Int
    }

    init() {}

    func exportData(from repository: HabitBackupManaging, now: Date = Date()) throws -> Data {
        let habits = try repository.fetchHabits(includeArchived: true)
        let entries = try repository.fetchAllEntries()
        let snapshot = HabitBackupSnapshot(
            version: HabitBackupSnapshot.currentVersion,
            exportedAt: now,
            habits: habits,
            entries: entries
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(snapshot)
    }

    /// Разбирает, валидирует и дедуплицирует JSON-снимок без изменения хранилища.
    func parseAndValidate(_ data: Data) throws -> (habits: [Habit], entries: [HabitEntry]) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let header: SnapshotVersionHeader
        do {
            header = try decoder.decode(SnapshotVersionHeader.self, from: data)
        } catch {
            throw JSONBackupError.invalidJSON
        }

        guard header.version == HabitBackupSnapshot.currentVersion else {
            throw JSONBackupError.unsupportedVersion(header.version)
        }

        let snapshot: HabitBackupSnapshot
        do {
            snapshot = try decoder.decode(HabitBackupSnapshot.self, from: data)
        } catch {
            throw JSONBackupError.invalidJSON
        }

        var uniqueHabits: [Habit] = []
        var habitIndexByID: [UUID: Int] = [:]
        for habit in snapshot.habits {
            if let existingIndex = habitIndexByID[habit.id] {
                uniqueHabits[existingIndex] = habit
            } else {
                habitIndexByID[habit.id] = uniqueHabits.count
                uniqueHabits.append(habit)
            }
        }

        var deduplicatedEntries: [HabitEntry] = []
        var entryIndexByKey: [EntryDeduplicationKey: Int] = [:]
        for entry in snapshot.entries where entry.value > 0 && habitIndexByID[entry.habitID] != nil {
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

        return (habits: uniqueHabits, entries: deduplicatedEntries)
    }

    /// Проверяет файл резервной копии и возвращает количество привычек и отметок до импорта.
    func previewImport(_ data: Data) throws -> (habitsCount: Int, entriesCount: Int) {
        let sanitized = try parseAndValidate(data)
        return (habitsCount: sanitized.habits.count, entriesCount: sanitized.entries.count)
    }

    func importData(
        _ data: Data,
        into repository: HabitBackupManaging
    ) throws -> (habitsCount: Int, entriesCount: Int) {
        let sanitized = try parseAndValidate(data)
        try repository.replaceAll(habits: sanitized.habits, entries: sanitized.entries)
        return (habitsCount: sanitized.habits.count, entriesCount: sanitized.entries.count)
    }
}
