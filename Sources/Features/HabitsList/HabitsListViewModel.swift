import Foundation
import Observation
import SwiftUI

/// Варианты сортировки списка привычек на главном экране.
enum HabitSortOrder: String, CaseIterable, Identifiable, Sendable {
    case manual = "По порядку"
    case streakDescending = "По серии"
    case completionDescending = "По % за месяц"
    case incompleteTodayFirst = "Сначала невыполненные"

    var id: String { rawValue }
    var title: String { rawValue }
}

/// Фильтры списка привычек на главном экране.
enum HabitFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "Все"
    case dueToday = "На сегодня"
    case incompleteToday = "Осталось сегодня"

    var id: String { rawValue }
    var title: String { rawValue }
}

/// Действие отмены для последних быстрых изменений в списке привычек.
struct HabitUndoAction: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case entryValue(habitID: UUID, dayKey: DayKey, previousValue: Int)
        case archive(habitID: UUID)
    }

    let id: UUID
    let message: String
    let kind: Kind

    init(id: UUID = UUID(), message: String, kind: Kind) {
        self.id = id
        self.message = message
        self.kind = kind
    }
}

/// Модель представления карточки привычки для экрана списка.
struct HabitCardPresentation: Identifiable, Hashable, Sendable {
    let habit: Habit
    let weekDays: [HabitWeekDayState]
    let streakSummary: HabitStreakSummary
    let monthSummary: HabitMonthSummary
    let todayValue: Int
    let isScheduledToday: Bool
    let streakText: String
    let summaryText: String
    let counterProgressText: String?
    let sharedMembersCount: Int

    init(
        habit: Habit,
        weekDays: [HabitWeekDayState],
        streakSummary: HabitStreakSummary,
        monthSummary: HabitMonthSummary,
        todayValue: Int,
        isScheduledToday: Bool,
        streakText: String,
        summaryText: String,
        counterProgressText: String?,
        sharedMembersCount: Int = 0
    ) {
        self.habit = habit
        self.weekDays = weekDays
        self.streakSummary = streakSummary
        self.monthSummary = monthSummary
        self.todayValue = todayValue
        self.isScheduledToday = isScheduledToday
        self.streakText = streakText
        self.summaryText = summaryText
        self.counterProgressText = counterProgressText
        self.sharedMembersCount = sharedMembersCount
    }

    var id: UUID { habit.id }

    var theme: HabitThemeToken {
        habit.theme
    }

    var isCompletedToday: Bool {
        habit.goalType.isCompleted(value: todayValue)
    }

    var palette: HabitPalette {
        HabitPalette.resolve(habit.theme)
    }

    func palette(for colorScheme: ColorScheme) -> HabitPalette {
        HabitPalette.resolve(habit.theme, colorScheme: colorScheme)
    }
}

/// ViewModel главного экрана со списком привычек, фильтрацией, сортировкой и быстрыми отметками.
@Observable
@MainActor
final class HabitsListViewModel {
    private static let maxCounterValue = 9999
    private static let streakMilestones: Set<Int> = [7, 14, 21, 30, 50, 100, 365]

    let container: AppContainer

    private(set) var cards: [HabitCardPresentation] = []
    private(set) var friendStories: [CircleFriendStory] = []
    private(set) var undoAction: HabitUndoAction?
    var searchText: String = ""
    var sortOrder: HabitSortOrder = .manual
    var filter: HabitFilter = .all
    var isSearchVisible: Bool = false
    var errorMessage: String?

    private var lastLoadedRevision: Int = -1
    private var lastLoadedDay: DayKey?
    private var hasPendingOrderSave = false

    init(container: AppContainer) {
        self.container = container
    }

    /// Доступно ли создание новой активной привычки с учётом лимита бесплатной версии.
    var canCreateNewHabit: Bool {
        ProAccessPolicy.canCreateHabit(
            activeCount: cards.count,
            isPro: container.subscriptionManager.isPro
        )
    }

    /// Количество привычек, запланированных на сегодня.
    var todayScheduledCount: Int {
        cards.filter(\.isScheduledToday).count
    }

    /// Количество запланированных на сегодня привычек, которые уже выполнены.
    var todayCompletedCount: Int {
        cards.filter { $0.isScheduledToday && $0.isCompletedToday }.count
    }

    /// Короткий подзаголовок шапки с прогрессом на сегодня.
    var todayHeaderSubtitle: String {
        if todayScheduledCount == 0 {
            return "Сегодня · \(cards.filter(\.isCompletedToday).count) выполнено"
        }
        return "Сегодня · \(todayCompletedCount) из \(todayScheduledCount)"
    }

    /// Доступна ли ручная перестановка карточек перетаскиванием.
    var canReorderManually: Bool {
        sortOrder == .manual &&
        filter == .all &&
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        cards.count > 1
    }

    /// Отфильтрованные и отсортированные карточки для отображения в списке.
    var filteredCards: [HabitCardPresentation] {
        var result = cards

        switch filter {
        case .all:
            break
        case .dueToday:
            result = result.filter(\.isScheduledToday)
        case .incompleteToday:
            result = result.filter { $0.isScheduledToday && !$0.isCompletedToday }
        }

        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            result = result.filter { card in
                card.habit.title.localizedCaseInsensitiveContains(trimmedQuery) ||
                card.habit.emoji.localizedCaseInsensitiveContains(trimmedQuery) ||
                card.habit.displayTitle.localizedCaseInsensitiveContains(trimmedQuery)
            }
        }

        return sortCards(result)
    }

    /// Перезагружает данные только при изменении ревизии контейнера или смене календарного дня.
    func syncIfNeeded() {
        if container.dataRevision != lastLoadedRevision || container.todayDayKey != lastLoadedDay {
            load()
        }
    }

    /// Загружает активные привычки и пересчитывает презентационные данные карточек.
    func load() {
        errorMessage = nil
        do {
            let today = container.todayDayKey
            let habits = try container.repository.fetchHabits(includeArchived: false)
            let circles = (try? container.socialRepository.fetchCircles()) ?? []
            friendStories = (try? container.socialRepository.friendStoriesToday()) ?? []

            guard !habits.isEmpty else {
                cards = []
                lastLoadedRevision = container.dataRevision
                lastLoadedDay = today
                hasPendingOrderSave = false
                return
            }

            var sharedMembersByHabit: [UUID: Int] = [:]
            sharedMembersByHabit.reserveCapacity(circles.count)
            for circle in circles {
                let membersCount = circle.members.count
                if membersCount > 0 {
                    sharedMembersByHabit[circle.habitID] = max(
                        sharedMembersByHabit[circle.habitID] ?? 0,
                        membersCount
                    )
                }
            }

            let activeHabitIDs = Set(habits.map(\.id))
            let entries = try container.repository.fetchEntries(
                from: DayKey(year: 1970, month: 1, day: 1),
                to: today
            )
            var entriesByHabit: [UUID: [DayKey: Int]] = [:]
            entriesByHabit.reserveCapacity(activeHabitIDs.count)
            for entry in entries where activeHabitIDs.contains(entry.habitID) {
                var habitMap = entriesByHabit[entry.habitID, default: [:]]
                habitMap[entry.dayKey] = max(habitMap[entry.dayKey] ?? 0, entry.value)
                entriesByHabit[entry.habitID] = habitMap
            }

            cards = habits.map { habit in
                makePresentation(
                    habit: habit,
                    entriesByDay: entriesByHabit[habit.id] ?? [:],
                    today: today,
                    sharedMembersCount: sharedMembersByHabit[habit.id] ?? 0
                )
            }
            lastLoadedRevision = container.dataRevision
            lastLoadedDay = today
            hasPendingOrderSave = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Обрабатывает нажатие на кружок дня в 7-дневной ленте карточки.
    func tapDay(habitID: UUID, dayKey: DayKey) {
        let today = container.todayDayKey
        guard dayKey <= today,
              let card = cards.first(where: { $0.habit.id == habitID }) else {
            return
        }

        errorMessage = nil
        do {
            let wasPerfectDay = isPerfectDayNow
            let currentValue = try entryValue(
                habitID: habitID,
                dayKey: dayKey,
                card: card,
                today: today
            )
            let nextValue: Int

            switch card.habit.goalType {
            case .binary:
                nextValue = currentValue > 0 ? 0 : 1
                try container.repository.upsertEntry(habitID: habitID, dayKey: dayKey, value: nextValue)
                if nextValue > 0 {
                    undoAction = nil
                } else {
                    undoAction = HabitUndoAction(
                        message: "Отметка снята",
                        kind: .entryValue(habitID: habitID, dayKey: dayKey, previousValue: currentValue)
                    )
                }

            case .counter:
                nextValue = min(Self.maxCounterValue, currentValue + 1)
                guard nextValue != currentValue else { return }

                try container.repository.upsertEntry(habitID: habitID, dayKey: dayKey, value: nextValue)
                undoAction = nil
            }

            container.notifyDataChanged()
            reloadSingleHabit(habitID: habitID)

            switch card.habit.goalType {
            case .binary:
                if nextValue > 0 {
                    triggerCompletionHaptic(habitID: habitID, wasPerfectDay: wasPerfectDay)
                } else {
                    container.haptics.impactSoft(intensity: 0.55)
                }
            case .counter(let target, _):
                let safeTarget = max(1, target)
                if currentValue < safeTarget && nextValue >= safeTarget {
                    triggerCompletionHaptic(habitID: habitID, wasPerfectDay: wasPerfectDay)
                } else {
                    container.haptics.impactCounterStep(progress: Double(nextValue) / Double(safeTarget))
                }
            }

            syncSocialCheckInIfToday(habitID: habitID, dayKey: dayKey)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Изменяет значение счётчика на сегодняшний день на заданное смещение.
    func adjustTodayCounter(habitID: UUID, delta: Int) {
        guard delta != 0,
              let card = cards.first(where: { $0.habit.id == habitID }) else {
            return
        }

        let today = container.todayDayKey
        errorMessage = nil
        do {
            let wasPerfectDay = isPerfectDayNow
            let currentValue = try entryValue(
                habitID: habitID,
                dayKey: today,
                card: card,
                today: today
            )
            let nextValue = min(Self.maxCounterValue, max(0, currentValue + delta))
            guard nextValue != currentValue else { return }

            try container.repository.upsertEntry(
                habitID: habitID,
                dayKey: today,
                value: nextValue
            )

            container.notifyDataChanged()
            reloadSingleHabit(habitID: habitID)

            let wasCompleted = card.habit.goalType.isCompleted(value: currentValue)
            let isNowCompleted = card.habit.goalType.isCompleted(value: nextValue)
            if !wasCompleted && isNowCompleted {
                triggerCompletionHaptic(habitID: habitID, wasPerfectDay: wasPerfectDay)
            } else if delta < 0 {
                container.haptics.impactSoft(intensity: 0.50)
            } else {
                let target = max(1, card.habit.goalType.targetValue)
                container.haptics.impactCounterStep(progress: Double(nextValue) / Double(target))
            }

            syncSocialCheckInIfToday(habitID: habitID, dayKey: today)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Устанавливает точное значение счётчика за выбранный день (в диапазоне 0...9999).
    func setCounterValue(habitID: UUID, dayKey: DayKey, value: Int) {
        let today = container.todayDayKey
        guard dayKey <= today,
              let card = cards.first(where: { $0.habit.id == habitID }) else {
            return
        }

        let clampedValue = min(Self.maxCounterValue, max(0, value))
        errorMessage = nil
        do {
            let wasPerfectDay = isPerfectDayNow
            let currentValue = try entryValue(
                habitID: habitID,
                dayKey: dayKey,
                card: card,
                today: today
            )
            guard clampedValue != currentValue else { return }

            try container.repository.upsertEntry(
                habitID: habitID,
                dayKey: dayKey,
                value: clampedValue
            )

            if clampedValue == 0 && currentValue > 0 {
                undoAction = HabitUndoAction(
                    message: "Отметка сброшена",
                    kind: .entryValue(habitID: habitID, dayKey: dayKey, previousValue: currentValue)
                )
            } else {
                undoAction = nil
            }

            container.notifyDataChanged()
            reloadSingleHabit(habitID: habitID)

            let wasCompleted = card.habit.goalType.isCompleted(value: currentValue)
            let isNowCompleted = card.habit.goalType.isCompleted(value: clampedValue)
            if !wasCompleted && isNowCompleted {
                triggerCompletionHaptic(habitID: habitID, wasPerfectDay: wasPerfectDay)
            } else if clampedValue < currentValue {
                container.haptics.impactSoft(intensity: 0.50)
            } else {
                let target = max(1, card.habit.goalType.targetValue)
                container.haptics.impactCounterStep(progress: Double(clampedValue) / Double(target))
            }

            syncSocialCheckInIfToday(habitID: habitID, dayKey: dayKey)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Отмечает привычку выполненной на сегодня (для счётчика устанавливает не ниже цели).
    func completeToday(habitID: UUID) {
        guard let card = cards.first(where: { $0.habit.id == habitID }) else { return }

        let today = container.todayDayKey
        errorMessage = nil
        do {
            let wasPerfectDay = isPerfectDayNow
            let currentValue = try entryValue(
                habitID: habitID,
                dayKey: today,
                card: card,
                today: today
            )
            let targetValue: Int
            switch card.habit.goalType {
            case .binary:
                targetValue = 1
            case .counter(let target, _):
                targetValue = max(currentValue, max(1, target))
            }

            guard targetValue != currentValue else { return }

            try container.repository.upsertEntry(
                habitID: habitID,
                dayKey: today,
                value: targetValue
            )
            undoAction = nil
            container.notifyDataChanged()
            reloadSingleHabit(habitID: habitID)
            triggerCompletionHaptic(habitID: habitID, wasPerfectDay: wasPerfectDay)
            syncSocialCheckInIfToday(habitID: habitID, dayKey: today)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Сбрасывает отметку за сегодняшний день в 0 и сохраняет возможность отмены.
    func resetToday(habitID: UUID) {
        guard let card = cards.first(where: { $0.habit.id == habitID }) else { return }

        let today = container.todayDayKey
        errorMessage = nil
        do {
            let currentValue = try entryValue(
                habitID: habitID,
                dayKey: today,
                card: card,
                today: today
            )
            guard currentValue > 0 else { return }

            try container.repository.upsertEntry(
                habitID: habitID,
                dayKey: today,
                value: 0
            )
            undoAction = HabitUndoAction(
                message: "Отметка за сегодня сброшена",
                kind: .entryValue(habitID: habitID, dayKey: today, previousValue: currentValue)
            )
            container.haptics.impactSoft(intensity: 0.55)
            container.notifyDataChanged()
            reloadSingleHabit(habitID: habitID)
            syncSocialCheckInIfToday(habitID: habitID, dayKey: today)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Перемещает привычку в архив, снимает напоминания и позволяет отменить действие.
    func archiveHabit(habitID: UUID) async {
        guard let card = cards.first(where: { $0.habit.id == habitID }) else { return }

        var archivedHabit = card.habit
        archivedHabit.isArchived = true

        errorMessage = nil
        do {
            try container.repository.saveHabit(archivedHabit)
            await container.notifications.removeReminder(for: habitID)
            undoAction = HabitUndoAction(
                message: "Привычка «\(card.habit.title)» в архиве",
                kind: .archive(habitID: habitID)
            )
            container.haptics.impactLight()
            container.notifyDataChanged()
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Отменяет последнее поддерживаемое действие (снятие отметки, сброс или архивацию).
    func performUndo() {
        guard let action = undoAction else { return }

        errorMessage = nil
        do {
            switch action.kind {
            case .entryValue(let habitID, let dayKey, let previousValue):
                try container.repository.upsertEntry(
                    habitID: habitID,
                    dayKey: dayKey,
                    value: previousValue
                )
                undoAction = nil
                container.haptics.impactLight()
                container.notifyDataChanged()
                reloadSingleHabit(habitID: habitID)
                syncSocialCheckInIfToday(habitID: habitID, dayKey: dayKey)

            case .archive(let habitID):
                guard var habit = try container.repository.fetchHabit(id: habitID) else {
                    undoAction = nil
                    return
                }
                habit.isArchived = false
                try container.repository.saveHabit(habit)
                let restoredHabit = habit
                let notifications = container.notifications
                Task {
                    await notifications.syncReminder(for: restoredHabit)
                }
                undoAction = nil
                container.haptics.notifySuccess()
                container.notifyDataChanged()
                load()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Скрывает текущее предложение отмены.
    func dismissUndo() {
        undoAction = nil
    }

    /// Переставляет привычки вручную и атомарно сохраняет новый порядок.
    func moveHabits(from source: IndexSet, to destination: Int) {
        guard canReorderManually else { return }

        var reordered = filteredCards
        reordered.move(fromOffsets: source, toOffset: destination)

        var updatedHabits: [Habit] = []
        updatedHabits.reserveCapacity(reordered.count)
        var updatedCards: [HabitCardPresentation] = []
        updatedCards.reserveCapacity(reordered.count)

        for (index, card) in reordered.enumerated() {
            var updatedHabit = card.habit
            updatedHabit.sortOrder = index
            updatedHabits.append(updatedHabit)
            updatedCards.append(
                HabitCardPresentation(
                    habit: updatedHabit,
                    weekDays: card.weekDays,
                    streakSummary: card.streakSummary,
                    monthSummary: card.monthSummary,
                    todayValue: card.todayValue,
                    isScheduledToday: card.isScheduledToday,
                    streakText: card.streakText,
                    summaryText: card.summaryText,
                    counterProgressText: card.counterProgressText,
                    sharedMembersCount: card.sharedMembersCount
                )
            )
        }

        errorMessage = nil
        do {
            try container.repository.saveHabits(updatedHabits)
            cards = updatedCards
            hasPendingOrderSave = false
            container.notifyDataChanged()
            lastLoadedRevision = container.dataRevision
            container.haptics.selectionChanged()
        } catch {
            errorMessage = error.localizedDescription
            load()
        }
    }

    /// Перемещает карточку в памяти во время живого drag & drop перетаскивания.
    @discardableResult
    func reorderInMemory(sourceID: UUID, destinationID: UUID) -> Bool {
        guard canReorderManually, sourceID != destinationID else { return false }

        var reordered = filteredCards
        guard let sourceIndex = reordered.firstIndex(where: { $0.id == sourceID }),
              let destinationIndex = reordered.firstIndex(where: { $0.id == destinationID }),
              sourceIndex != destinationIndex else {
            return false
        }

        reordered.move(
            fromOffsets: IndexSet(integer: sourceIndex),
            toOffset: destinationIndex > sourceIndex ? destinationIndex + 1 : destinationIndex
        )

        var updatedCards: [HabitCardPresentation] = []
        updatedCards.reserveCapacity(reordered.count)
        for (index, card) in reordered.enumerated() {
            var updatedHabit = card.habit
            updatedHabit.sortOrder = index
            updatedCards.append(
                HabitCardPresentation(
                    habit: updatedHabit,
                    weekDays: card.weekDays,
                    streakSummary: card.streakSummary,
                    monthSummary: card.monthSummary,
                    todayValue: card.todayValue,
                    isScheduledToday: card.isScheduledToday,
                    streakText: card.streakText,
                    summaryText: card.summaryText,
                    counterProgressText: card.counterProgressText,
                    sharedMembersCount: card.sharedMembersCount
                )
            )
        }

        cards = updatedCards
        hasPendingOrderSave = true
        container.haptics.selectionChanged()
        return true
    }

    /// Сохраняет накопленный после перетаскивания ручной порядок привычек в репозиторий.
    func persistManualOrder() {
        guard hasPendingOrderSave else { return }
        hasPendingOrderSave = false

        let updatedHabits = cards.map(\.habit)
        guard !updatedHabits.isEmpty else { return }

        errorMessage = nil
        do {
            try container.repository.saveHabits(updatedHabits)
            container.notifyDataChanged()
            lastLoadedRevision = container.dataRevision
            container.haptics.impactRigid(intensity: 0.70)
        } catch {
            errorMessage = error.localizedDescription
            load()
        }
    }

    /// Сдвигает привычку вверх или вниз на заданное смещение в ручном режиме сортировки.
    func moveHabit(id: UUID, offset: Int) {
        guard canReorderManually, offset != 0 else { return }
        let ordered = filteredCards
        guard let index = ordered.firstIndex(where: { $0.id == id }) else { return }
        let targetIndex = index + offset
        guard ordered.indices.contains(targetIndex) else { return }
        moveHabits(
            from: IndexSet(integer: index),
            to: offset > 0 ? targetIndex + 1 : targetIndex
        )
    }

    /// Проверяет лимит и при наличии доступа создаёт новую привычку из стартового шаблона.
    @discardableResult
    func attemptCreateFromTemplate(_ template: StarterTemplate) -> Bool {
        guard canCreateNewHabit else {
            return false
        }
        createFromTemplate(template)
        return true
    }

    /// Создаёт новую привычку из стартового шаблона и добавляет её в конец списка.
    func createFromTemplate(_ template: StarterTemplate) {
        errorMessage = nil
        do {
            let existingHabits = try container.repository.fetchHabits(includeArchived: true)
            let nextSortOrder = (existingHabits.map(\.sortOrder).max() ?? -1) + 1
            let newHabit = template.makeHabit(
                createdAt: container.todayDayKey,
                sortOrder: nextSortOrder
            )
            try container.repository.saveHabit(newHabit)
            container.haptics.notifySuccess()
            container.notifyDataChanged()
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Отправляет реакцию поддержки другу в круге привычки и обновляет ленту друзей.
    func sendCheer(to story: CircleFriendStory) {
        guard (try? container.socialRepository.sendCheer(
            circleID: story.circleID,
            memberID: story.memberID
        )) != nil else {
            return
        }
        container.haptics.notifySuccess()
        friendStories = (try? container.socialRepository.friendStoriesToday()) ?? friendStories
    }

    /// Переключает видимость строки поиска, очищая запрос при сворачивании.
    func toggleSearch() {
        isSearchVisible.toggle()
        if !isSearchVisible {
            searchText = ""
        }
    }

    // MARK: - Helpers

    private var isPerfectDayNow: Bool {
        todayScheduledCount > 0 && todayCompletedCount == todayScheduledCount
    }

    private func triggerCompletionHaptic(habitID: UUID, wasPerfectDay: Bool) {
        let achievedPerfectDay = !wasPerfectDay && isPerfectDayNow
        let updatedStreak = cards.first(where: { $0.id == habitID })?.streakSummary.comparableDays ?? 0
        if achievedPerfectDay || Self.streakMilestones.contains(updatedStreak) {
            container.haptics.notifyMilestone()
        } else {
            container.haptics.notifySuccess()
        }
    }

    private func reloadSingleHabit(habitID: UUID) {
        let today = container.todayDayKey
        guard lastLoadedRevision + 1 == container.dataRevision,
              lastLoadedDay == today,
              let index = cards.firstIndex(where: { $0.id == habitID }) else {
            load()
            return
        }

        do {
            errorMessage = nil
            let entries = try container.repository.fetchEntries(for: habitID)
            var entriesByDay: [DayKey: Int] = [:]
            entriesByDay.reserveCapacity(entries.count)
            for entry in entries where entry.dayKey <= today {
                entriesByDay[entry.dayKey] = max(entriesByDay[entry.dayKey] ?? 0, entry.value)
            }

            let existingCard = cards[index]
            cards[index] = makePresentation(
                habit: existingCard.habit,
                entriesByDay: entriesByDay,
                today: today,
                sharedMembersCount: existingCard.sharedMembersCount
            )
            lastLoadedRevision = container.dataRevision
            lastLoadedDay = today
        } catch {
            errorMessage = error.localizedDescription
            load()
        }
    }

    private func syncSocialCheckInIfToday(habitID: UUID, dayKey: DayKey) {
        guard dayKey == container.todayDayKey,
              let updatedCard = cards.first(where: { $0.id == habitID }) else {
            return
        }
        try? container.socialRepository.syncLocalCheckIn(
            habitID: habitID,
            completedToday: updatedCard.isCompletedToday,
            streakDays: updatedCard.streakSummary.comparableDays
        )
    }

    private func makePresentation(
        habit: Habit,
        entriesByDay: [DayKey: Int],
        today: DayKey,
        sharedMembersCount: Int
    ) -> HabitCardPresentation {
        let weekDays = container.progressCalculator.weekStrip(
            habit: habit,
            entriesByDay: entriesByDay,
            referenceDay: today,
            length: 7
        )
        let streakSummary = container.streakCalculator.calculate(
            habit: habit,
            entriesByDay: entriesByDay,
            referenceDay: today
        )
        let monthSummary = container.progressCalculator.monthSummary(
            habit: habit,
            year: today.year,
            month: today.month,
            entriesByDay: entriesByDay,
            referenceDay: today
        )
        let todayValue = max(0, entriesByDay[today] ?? 0)
        let todayWeekday = container.calendarEngine.weekday(for: today)
        let isScheduledToday = habit.schedule.isScheduled(on: todayWeekday)

        return HabitCardPresentation(
            habit: habit,
            weekDays: weekDays,
            streakSummary: streakSummary,
            monthSummary: monthSummary,
            todayValue: todayValue,
            isScheduledToday: isScheduledToday,
            streakText: HabitFormatting.streakText(for: streakSummary),
            summaryText: HabitFormatting.monthSummarySentence(for: monthSummary),
            counterProgressText: HabitFormatting.counterProgressText(
                value: todayValue,
                goalType: habit.goalType
            ),
            sharedMembersCount: sharedMembersCount
        )
    }

    private func entryValue(
        habitID: UUID,
        dayKey: DayKey,
        card: HabitCardPresentation,
        today: DayKey
    ) throws -> Int {
        if lastLoadedDay == today,
           let weekDay = card.weekDays.first(where: { $0.dayKey == dayKey }) {
            return weekDay.value
        }
        let entries = try container.repository.fetchEntries(from: dayKey, to: dayKey)
        return max(0, entries.first(where: { $0.habitID == habitID })?.value ?? 0)
    }

    private func sortCards(_ items: [HabitCardPresentation]) -> [HabitCardPresentation] {
        switch sortOrder {
        case .manual:
            return items.sorted(by: compareManual)

        case .streakDescending:
            return items.sorted { lhs, rhs in
                if lhs.streakSummary.comparableDays != rhs.streakSummary.comparableDays {
                    return lhs.streakSummary.comparableDays > rhs.streakSummary.comparableDays
                }
                return compareManual(lhs, rhs)
            }

        case .completionDescending:
            return items.sorted { lhs, rhs in
                if lhs.monthSummary.completionPercent != rhs.monthSummary.completionPercent {
                    return lhs.monthSummary.completionPercent > rhs.monthSummary.completionPercent
                }
                if lhs.monthSummary.completedCount != rhs.monthSummary.completedCount {
                    return lhs.monthSummary.completedCount > rhs.monthSummary.completedCount
                }
                return compareManual(lhs, rhs)
            }

        case .incompleteTodayFirst:
            return items.sorted { lhs, rhs in
                let lhsRank = incompleteSortRank(for: lhs)
                let rhsRank = incompleteSortRank(for: rhs)
                if lhsRank != rhsRank {
                    return lhsRank < rhsRank
                }
                return compareManual(lhs, rhs)
            }
        }
    }

    private func incompleteSortRank(for card: HabitCardPresentation) -> Int {
        if card.isScheduledToday && !card.isCompletedToday {
            return 0
        }
        if !card.isScheduledToday && !card.isCompletedToday {
            return 1
        }
        return 2
    }

    private func compareManual(_ lhs: HabitCardPresentation, _ rhs: HabitCardPresentation) -> Bool {
        if lhs.habit.sortOrder != rhs.habit.sortOrder {
            return lhs.habit.sortOrder < rhs.habit.sortOrder
        }
        if lhs.habit.createdAt != rhs.habit.createdAt {
            return lhs.habit.createdAt < rhs.habit.createdAt
        }
        return lhs.habit.id.uuidString < rhs.habit.id.uuidString
    }
}
