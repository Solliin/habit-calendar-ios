import Foundation

/// Шаблон быстрой настройки популярной привычки.
struct StarterTemplate: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let emoji: String
    let theme: HabitThemeToken
    let goalType: HabitGoalType
    let schedule: HabitSchedule
    let subtitle: String

    func makeHabit(createdAt: DayKey, sortOrder: Int = 0) -> Habit {
        Habit(
            title: title,
            emoji: emoji,
            theme: theme,
            goalType: goalType,
            schedule: schedule,
            reminder: nil,
            createdAt: createdAt,
            isArchived: false,
            sortOrder: sortOrder
        )
    }
}

/// Подборка шаблонов и стартового набора привычек для первого запуска.
enum StarterTemplates {
    static let quickTemplates: [StarterTemplate] = [
        StarterTemplate(
            id: "workout",
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            subtitle: "Утренняя разминка каждый день"
        ),
        StarterTemplate(
            id: "reading",
            title: "Читать 20 страниц",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            schedule: .daily,
            subtitle: "Ежедневное чтение по счётчику"
        ),
        StarterTemplate(
            id: "no-sugar",
            title: "Без сладкого",
            emoji: "🍩",
            theme: .violet,
            goalType: .binary,
            schedule: .daily,
            subtitle: "День без сахара и десертов"
        ),
        StarterTemplate(
            id: "water",
            title: "Пить воду",
            emoji: "💧",
            theme: .mint,
            goalType: .counter(target: 8, unit: "стак"),
            schedule: .daily,
            subtitle: "8 стаканов чистой воды в день"
        ),
        StarterTemplate(
            id: "gym",
            title: "Тренировка",
            emoji: "🏋️",
            theme: .coral,
            goalType: .binary,
            schedule: .weeklyTarget(daysPerWeek: 3),
            subtitle: "3 раза в неделю в удобные дни"
        ),
        StarterTemplate(
            id: "focus",
            title: "Утро без соцсетей",
            emoji: "🧘",
            theme: .indigo,
            goalType: .binary,
            schedule: .weekdays([.monday, .tuesday, .wednesday, .thursday, .friday]),
            subtitle: "Спокойный старт по будням"
        )
    ]

    static func starterSeed(
        referenceDay: DayKey,
        calendarEngine: CalendarEngine = CalendarEngine()
    ) -> (habits: [Habit], entries: [HabitEntry]) {
        let createdAt = calendarEngine.addingDays(-14, to: referenceDay)

        let workout = Habit(
            title: "Зарядка",
            emoji: "💪",
            theme: .amber,
            goalType: .binary,
            schedule: .daily,
            createdAt: createdAt,
            sortOrder: 0
        )

        let reading = Habit(
            title: "Читать 20 страниц",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            schedule: .daily,
            createdAt: createdAt,
            sortOrder: 1
        )

        let noSugar = Habit(
            title: "Без сладкого",
            emoji: "🍩",
            theme: .violet,
            goalType: .binary,
            schedule: .daily,
            createdAt: createdAt,
            sortOrder: 2
        )

        var entries: [HabitEntry] = []

        // Зарядка: 13 дней подряд до вчерашнего дня, чтобы сегодня можно было отметить 14-й день.
        for offset in (-13)...(-1) {
            entries.append(
                HabitEntry(
                    habitID: workout.id,
                    dayKey: calendarEngine.addingDays(offset, to: referenceDay),
                    value: 1
                )
            )
        }

        // Чтение: выполненные дни по 20 стр и частичный прогресс (12/20) на сегодня.
        for offset in [-14, -12, -11, -9, -7, -5, -4, -3, -2, -1] {
            entries.append(
                HabitEntry(
                    habitID: reading.id,
                    dayKey: calendarEngine.addingDays(offset, to: referenceDay),
                    value: 20
                )
            )
        }
        entries.append(
            HabitEntry(
                habitID: reading.id,
                dayKey: referenceDay,
                value: 12
            )
        )

        // Без сладкого: тёплая история за последние 2 недели и активная серия из 3 дней.
        for offset in [-14, -13, -10, -8, -5, -3, -2, -1] {
            entries.append(
                HabitEntry(
                    habitID: noSugar.id,
                    dayKey: calendarEngine.addingDays(offset, to: referenceDay),
                    value: 1
                )
            )
        }

        return (habits: [workout, reading, noSugar], entries: entries)
    }
}

/// Сервис однократного наполнения хранилища стартовыми привычками.
final class SeedDataService: @unchecked Sendable {
    static let defaultSeededKey = "habit_calendar.did_seed_starter_data"

    private let userDefaults: UserDefaults
    private let seededKey: String

    init(
        userDefaults: UserDefaults = .standard,
        seededKey: String = SeedDataService.defaultSeededKey
    ) {
        self.userDefaults = userDefaults
        self.seededKey = seededKey
    }

    func seedIfNeeded(
        into repository: HabitRepositoryProtocol,
        referenceDay: DayKey,
        calendarEngine: CalendarEngine = CalendarEngine()
    ) throws {
        guard !userDefaults.bool(forKey: seededKey) else {
            return
        }

        let existingHabits = try repository.fetchHabits(includeArchived: true)
        guard existingHabits.isEmpty else {
            userDefaults.set(true, forKey: seededKey)
            return
        }

        let seed = StarterTemplates.starterSeed(
            referenceDay: referenceDay,
            calendarEngine: calendarEngine
        )

        if let backupRepo = repository as? HabitBackupManaging {
            try backupRepo.replaceAll(habits: seed.habits, entries: seed.entries)
        } else {
            try repository.saveHabits(seed.habits)
            for entry in seed.entries {
                try repository.upsertEntry(
                    habitID: entry.habitID,
                    dayKey: entry.dayKey,
                    value: entry.value
                )
            }
        }

        userDefaults.set(true, forKey: seededKey)
    }
}
