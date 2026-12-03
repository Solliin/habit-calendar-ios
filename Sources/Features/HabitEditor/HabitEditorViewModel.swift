import Foundation
import Observation

/// Тип цели привычки в форме редактирования.
enum EditorGoalKind: String, CaseIterable, Identifiable, Sendable {
    case binary
    case counter

    var id: String { rawValue }

    var title: String {
        switch self {
        case .binary:
            return "Да / Нет"
        case .counter:
            return "Счётчик"
        }
    }
}

/// Тип расписания привычки в форме редактирования.
enum EditorScheduleKind: String, CaseIterable, Identifiable, Sendable {
    case daily
    case weekdays
    case weeklyTarget

    var id: String { rawValue }

    var title: String {
        switch self {
        case .daily:
            return "Каждый день"
        case .weekdays:
            return "Дни недели"
        case .weeklyTarget:
            return "N раз в неделю"
        }
    }
}

/// Модель представления экрана создания и редактирования привычки.
@Observable
@MainActor
final class HabitEditorViewModel {
    static let curatedEmojis: [String] = [
        "💪", "📖", "💧", "🏃", "🧘", "🥗", "🍩",
        "😴", "✍️", "🎸", "🧠", "🧹", "🇬🇧", "🚶"
    ]

    private static let defaultWeekdays: Set<Weekday> = [
        .monday, .tuesday, .wednesday, .thursday, .friday
    ]
    private static let defaultReminderHour = 9
    private static let defaultReminderMinute = 0

    let mode: HabitEditorMode
    let container: AppContainer

    var title: String
    var emoji: String
    var theme: HabitThemeToken
    var goalKind: EditorGoalKind
    var counterTarget: Int
    var counterUnit: String
    var scheduleKind: EditorScheduleKind
    var selectedWeekdays: Set<Weekday>
    var weeklyTarget: Int
    var reminderEnabled: Bool
    var reminderTime: Date
    var isArchived: Bool
    var notificationAuthStatus: NotificationAuthStatus = .notDetermined
    var validationError: String?
    var showNotificationDeniedAlert: Bool = false
    var isSaving: Bool = false

    init(mode: HabitEditorMode, container: AppContainer) {
        self.mode = mode
        self.container = container

        let calendar = container.calendarEngine.calendar
        let referenceDate = container.clock.now

        switch mode {
        case .create:
            self.title = ""
            self.emoji = Self.curatedEmojis.first ?? "💪"
            self.theme = .amber
            self.goalKind = .binary
            self.counterTarget = 8
            self.counterUnit = "раз"
            self.scheduleKind = .daily
            self.selectedWeekdays = Self.defaultWeekdays
            self.weeklyTarget = 3
            self.reminderEnabled = false
            self.reminderTime = Self.makeReminderDate(
                hour: Self.defaultReminderHour,
                minute: Self.defaultReminderMinute,
                calendar: calendar,
                referenceDate: referenceDate
            )
            self.isArchived = false

        case .edit(let habit):
            self.title = habit.title
            self.emoji = habit.emoji
            self.theme = habit.theme
            self.goalKind = .binary
            self.counterTarget = 8
            self.counterUnit = "раз"
            self.scheduleKind = .daily
            self.selectedWeekdays = Self.defaultWeekdays
            self.weeklyTarget = 3

            if let reminder = habit.reminder {
                self.reminderEnabled = reminder.isEnabled
                self.reminderTime = Self.makeReminderDate(
                    hour: reminder.hour,
                    minute: reminder.minute,
                    calendar: calendar,
                    referenceDate: referenceDate
                )
            } else {
                self.reminderEnabled = false
                self.reminderTime = Self.makeReminderDate(
                    hour: Self.defaultReminderHour,
                    minute: Self.defaultReminderMinute,
                    calendar: calendar,
                    referenceDate: referenceDate
                )
            }

            self.isArchived = habit.isArchived
            applyGoalType(habit.goalType)
            applySchedule(habit.schedule)
        }
    }

    var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    var navigationTitle: String {
        isEditing ? "Изменить привычку" : "Новая привычка"
    }

    var canSave: Bool {
        let hasTitle = !trimmedTitle.isEmpty
        let hasValidSchedule = scheduleKind != .weekdays || !selectedWeekdays.isEmpty
        return hasTitle && hasValidSchedule
    }

    var reminderToggleTitle: String {
        switch scheduleKind {
        case .weekdays:
            return "Напоминание по выбранным дням"
        case .daily, .weeklyTarget:
            return "Ежедневное напоминание"
        }
    }

    /// Предзаполняет поля формы из быстрого шаблона при создании привычки.
    func applyTemplate(_ template: StarterTemplate) {
        guard !isEditing else { return }

        title = template.title
        emoji = template.emoji
        theme = template.theme
        applyGoalType(template.goalType)
        applySchedule(template.schedule)
        validationError = nil
        container.haptics.selectionChanged()
    }

    /// Переключает напоминание с предварительной проверкой системного разрешения.
    func toggleReminder(_ enabled: Bool) async {
        guard enabled else {
            reminderEnabled = false
            return
        }

        let status = await container.notifications.authorizationStatus()
        notificationAuthStatus = status
        switch status {
        case .authorized:
            reminderEnabled = true

        case .notDetermined:
            let granted = await container.notifications.requestAuthorization()
            notificationAuthStatus = granted ? .authorized : .denied
            if granted {
                reminderEnabled = true
            } else {
                reminderEnabled = false
                showNotificationDeniedAlert = true
            }

        case .denied:
            reminderEnabled = false
            showNotificationDeniedAlert = true
        }
    }

    /// Актуализирует системный статус уведомлений (например, при возврате из настроек iOS).
    func refreshNotificationStatus() async {
        let status = await container.notifications.authorizationStatus()
        notificationAuthStatus = status
        if status == .authorized {
            showNotificationDeniedAlert = false
        }
    }

    /// Оставляет только последний введённый эмодзи, отклоняя обычные буквы и цифры.
    nonisolated static func sanitizeEmojiInput(_ input: String, fallback: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        if let emoji = lastValidEmoji(in: trimmed) {
            return emoji
        }
        return lastValidEmoji(in: fallback) ?? ""
    }

    private nonisolated static func lastValidEmoji(in text: String) -> String? {
        let emojis = text.filter { character in
            let hasEmojiPresentation = character.unicodeScalars.contains { $0.properties.isEmojiPresentation }
            let hasHighEmojiScalar = character.unicodeScalars.contains { $0.properties.isEmoji && $0.value > 0x238C }
            let hasEmojiVariantOrKeycap = character.unicodeScalars.contains { $0.properties.isEmoji }
                && character.unicodeScalars.contains { $0.value == 0xFE0F || $0.value == 0x20E3 }
            return hasEmojiPresentation || hasHighEmojiScalar || hasEmojiVariantOrKeycap
        }
        return emojis.last.map(String.init)
    }

    /// Валидирует поля, сохраняет привычку и синхронизирует локальное напоминание.
    func save() async -> Bool {
        guard !isSaving else { return false }
        validationError = nil

        let cleanedTitle = trimmedTitle
        guard !cleanedTitle.isEmpty else {
            validationError = "Введите название привычки"
            return false
        }

        if scheduleKind == .weekdays && selectedWeekdays.isEmpty {
            validationError = "Выберите хотя бы один день недели"
            return false
        }

        isSaving = true
        defer { isSaving = false }

        do {
            let habitID: UUID
            let createdAt: DayKey
            let sortOrder: Int

            switch mode {
            case .create:
                habitID = UUID()
                createdAt = container.todayDayKey
                sortOrder = try nextSortOrder()

            case .edit(let existing):
                habitID = existing.id
                createdAt = existing.createdAt
                sortOrder = existing.sortOrder
            }

            let habit = Habit(
                id: habitID,
                title: cleanedTitle,
                emoji: emoji.trimmingCharacters(in: .whitespacesAndNewlines),
                theme: theme,
                goalType: buildGoalType(),
                schedule: buildSchedule(),
                reminder: buildReminder(),
                createdAt: createdAt,
                isArchived: isArchived,
                sortOrder: sortOrder
            )

            try container.repository.saveHabit(habit)
            if isEditing {
                try? container.socialRepository.updateHabitMetadata(
                    habitID: habit.id,
                    title: habit.title,
                    emoji: habit.emoji
                )
            }
            await container.notifications.syncReminder(for: habit)
            container.haptics.notifySuccess()
            container.notifyDataChanged()
            return true
        } catch {
            validationError = "Не удалось сохранить привычку"
            return false
        }
    }

    /// Переключает статус архивации привычки с сохранением текущих правок формы и обновляет её напоминания.
    func toggleArchive() async -> Bool {
        guard case .edit(let existing) = mode, !isSaving else { return false }

        isSaving = true
        defer { isSaving = false }
        validationError = nil

        let nextArchived = !isArchived
        let resolvedTitle = trimmedTitle.isEmpty ? existing.title : trimmedTitle
        let resolvedSchedule: HabitSchedule =
            (scheduleKind == .weekdays && selectedWeekdays.isEmpty)
            ? existing.schedule
            : buildSchedule()

        let updatedHabit = Habit(
            id: existing.id,
            title: resolvedTitle,
            emoji: emoji.trimmingCharacters(in: .whitespacesAndNewlines),
            theme: theme,
            goalType: buildGoalType(),
            schedule: resolvedSchedule,
            reminder: buildReminder(),
            createdAt: existing.createdAt,
            isArchived: nextArchived,
            sortOrder: existing.sortOrder
        )

        do {
            try container.repository.saveHabit(updatedHabit)
            isArchived = nextArchived

            if nextArchived {
                await container.notifications.removeReminder(for: updatedHabit.id)
            } else {
                await container.notifications.syncReminder(for: updatedHabit)
            }

            container.haptics.notifySuccess()
            container.notifyDataChanged()
            return true
        } catch {
            validationError = "Не удалось изменить статус архивации"
            return false
        }
    }

    /// Удаляет привычку и отменяет все связанные локальные уведомления.
    func deleteHabit() async -> Bool {
        guard case .edit(let existing) = mode, !isSaving else { return false }

        isSaving = true
        defer { isSaving = false }
        validationError = nil

        do {
            try container.repository.deleteHabit(id: existing.id)
            try? container.socialRepository.removeCircle(for: existing.id)
            await container.notifications.removeReminder(for: existing.id)
            container.haptics.notifySuccess()
            container.notifyDataChanged()
            return true
        } catch {
            validationError = "Не удалось удалить привычку"
            return false
        }
    }

    // MARK: - Helpers

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func applyGoalType(_ goalType: HabitGoalType) {
        switch goalType {
        case .binary:
            goalKind = .binary
        case .counter(let target, let unit):
            goalKind = .counter
            counterTarget = min(999, max(1, target))
            counterUnit = unit
        }
    }

    private func applySchedule(_ schedule: HabitSchedule) {
        switch schedule {
        case .daily:
            scheduleKind = .daily
        case .weekdays(let days):
            scheduleKind = .weekdays
            selectedWeekdays = days
        case .weeklyTarget(let daysPerWeek):
            scheduleKind = .weeklyTarget
            weeklyTarget = min(7, max(1, daysPerWeek))
        }
    }

    private func buildGoalType() -> HabitGoalType {
        switch goalKind {
        case .binary:
            return .binary
        case .counter:
            let safeTarget = min(999, max(1, counterTarget))
            let cleanedUnit = counterUnit.trimmingCharacters(in: .whitespacesAndNewlines)
            return .counter(target: safeTarget, unit: cleanedUnit)
        }
    }

    private func buildSchedule() -> HabitSchedule {
        switch scheduleKind {
        case .daily:
            return .daily
        case .weekdays:
            return .weekdays(selectedWeekdays)
        case .weeklyTarget:
            return .weeklyTarget(daysPerWeek: min(7, max(1, weeklyTarget)))
        }
    }

    private func buildReminder() -> HabitReminder? {
        guard reminderEnabled else { return nil }
        let components = container.calendarEngine.calendar.dateComponents([.hour, .minute], from: reminderTime)
        return HabitReminder(
            isEnabled: true,
            hour: components.hour ?? Self.defaultReminderHour,
            minute: components.minute ?? Self.defaultReminderMinute
        )
    }

    private func nextSortOrder() throws -> Int {
        let existingHabits = try container.repository.fetchHabits(includeArchived: true)
        return (existingHabits.map(\.sortOrder).max() ?? -1) + 1
    }

    private static func makeReminderDate(
        hour: Int,
        minute: Int,
        calendar: Calendar,
        referenceDate: Date
    ) -> Date {
        let safeHour = min(23, max(0, hour))
        let safeMinute = min(59, max(0, minute))
        if let date = calendar.date(
            bySettingHour: safeHour,
            minute: safeMinute,
            second: 0,
            of: referenceDate
        ) {
            return date
        }
        var components = calendar.dateComponents([.year, .month, .day], from: referenceDate)
        components.hour = safeHour
        components.minute = safeMinute
        components.second = 0
        return calendar.date(from: components) ?? referenceDate
    }
}
