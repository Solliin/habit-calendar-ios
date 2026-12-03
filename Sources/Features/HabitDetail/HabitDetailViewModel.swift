import Foundation
import Observation
import SwiftUI

/// Направление переключения месяца в календаре детального экрана.
enum MonthNavigationDirection: Equatable, Sendable {
    case backward
    case forward
}

/// ViewModel детального экрана привычки: месячный календарь, статистика серий и отметка выполнения.
@Observable
@MainActor
final class HabitDetailViewModel {
    private static let maxCounterValue = 9999
    private static let monthSwipeThreshold: CGFloat = 48
    private static let streakMilestones: Set<Int> = [7, 14, 21, 30, 50, 100, 365]

    let habitID: UUID
    let container: AppContainer

    private(set) var habit: Habit?
    private(set) var displayedYear: Int
    private(set) var displayedMonth: Int
    private(set) var lastMonthDirection: MonthNavigationDirection = .forward
    private(set) var monthSummary: HabitMonthSummary?
    private(set) var streakSummary: HabitStreakSummary?
    private(set) var todayValue: Int = 0
    private(set) var selectedDayValue: Int = 0
    private(set) var circle: HabitCircle?
    private(set) var hasLoaded: Bool = false

    var selectedDayForCounter: DayKey?
    var errorMessage: String?

    private var lastLoadedRevision: Int = -1
    private var lastLoadedDay: DayKey?
    private var cachedEntriesByDay: [DayKey: Int] = [:]

    init(habitID: UUID, container: AppContainer) {
        self.habitID = habitID
        self.container = container
        let today = container.todayDayKey
        self.displayedYear = today.year
        self.displayedMonth = today.month
        self.selectedDayForCounter = today
    }

    var monthTitle: String {
        container.calendarEngine.monthTitle(year: displayedYear, month: displayedMonth)
    }

    var palette: HabitPalette {
        palette(for: .light)
    }

    func palette(for colorScheme: ColorScheme) -> HabitPalette {
        HabitPalette.resolve(habit?.theme ?? .amber, colorScheme: colorScheme)
    }

    var canGoNextMonth: Bool {
        let today = container.todayDayKey
        return monthSerial(year: displayedYear, month: displayedMonth) < monthSerial(year: today.year, month: today.month)
    }

    var activeSelectedDay: DayKey {
        min(selectedDayForCounter ?? container.todayDayKey, container.todayDayKey)
    }

    var selectedDayHeaderText: String {
        HabitFormatting.dayHeaderLabel(
            for: activeSelectedDay,
            today: container.todayDayKey,
            calendarEngine: container.calendarEngine
        )
    }

    var selectedDayCounterText: String? {
        guard let habit else { return nil }
        return HabitFormatting.counterProgressText(value: selectedDayValue, goalType: habit.goalType)
    }

    var isSelectedDayToday: Bool {
        activeSelectedDay == container.todayDayKey
    }

    var isSelectedDayCompleted: Bool {
        habit?.goalType.isCompleted(value: selectedDayValue) ?? false
    }

    var quickCounterIncrements: [Int] {
        guard case .counter(let target, _) = habit?.goalType else { return [1] }
        if target >= 20 {
            return [1, 5, 10]
        } else if target >= 6 {
            return [1, 5]
        } else {
            return [1]
        }
    }

    var todayCounterText: String? {
        guard let habit else { return nil }
        return HabitFormatting.counterProgressText(value: todayValue, goalType: habit.goalType)
    }

    var bestStreakText: String? {
        guard let streakSummary, streakSummary.best > 0 else { return nil }
        switch streakSummary.unit {
        case .days:
            return "Рекорд: \(streakSummary.best) \(HabitFormatting.pluralDays(streakSummary.best))"
        case .weeks:
            return "Рекорд: \(streakSummary.best) \(HabitFormatting.pluralWeeks(streakSummary.best))"
        }
    }

    /// Повторно загружает данные только при изменении ревизии хранилища или наступлении нового календарного дня.
    func syncIfNeeded() {
        guard container.dataRevision != lastLoadedRevision || container.todayDayKey != lastLoadedDay else {
            return
        }
        load()
    }

    /// Загружает привычку и пересчитывает статистику за отображаемый месяц и серии.
    func load() {
        do {
            errorMessage = nil
            let today = container.todayDayKey
            guard let loadedHabit = try container.repository.fetchHabit(id: habitID) else {
                habit = nil
                monthSummary = nil
                streakSummary = nil
                todayValue = 0
                selectedDayValue = 0
                circle = nil
                cachedEntriesByDay = [:]
                lastLoadedRevision = container.dataRevision
                lastLoadedDay = today
                hasLoaded = true
                return
            }

            let entriesByDay = try fetchEntriesByDay()
            cachedEntriesByDay = entriesByDay

            if let previousDay = lastLoadedDay, previousDay != today {
                if displayedYear == previousDay.year && displayedMonth == previousDay.month {
                    displayedYear = today.year
                    displayedMonth = today.month
                }
                if selectedDayForCounter == previousDay {
                    selectedDayForCounter = today
                }
            }
            if let selected = selectedDayForCounter, selected > today {
                selectedDayForCounter = today
            } else if selectedDayForCounter == nil {
                selectedDayForCounter = today
            }

            habit = loadedHabit
            todayValue = entriesByDay[today] ?? 0
            selectedDayValue = entriesByDay[activeSelectedDay] ?? 0
            monthSummary = container.progressCalculator.monthSummary(
                habit: loadedHabit,
                year: displayedYear,
                month: displayedMonth,
                entriesByDay: entriesByDay,
                referenceDay: today
            )
            streakSummary = container.streakCalculator.calculate(
                habit: loadedHabit,
                entriesByDay: entriesByDay,
                referenceDay: today
            )
            circle = try? container.socialRepository.circle(for: habitID)
            lastLoadedRevision = container.dataRevision
            lastLoadedDay = today
            hasLoaded = true
        } catch {
            errorMessage = error.localizedDescription
            hasLoaded = true
        }
    }

    /// Переключает календарь на предыдущий месяц и обновляет сводку.
    func previousMonth() {
        let shifted = container.calendarEngine.shiftMonth(
            year: displayedYear,
            month: displayedMonth,
            by: -1
        )
        guard shifted.year >= 1900 else { return }
        lastMonthDirection = .backward
        displayedYear = shifted.year
        displayedMonth = shifted.month
        container.haptics.selectionChanged()
        refreshMonthSummaryFromCacheOrReload()
    }

    /// Переключает календарь на следующий месяц в пределах текущего месяца.
    func nextMonth() {
        guard canGoNextMonth else { return }
        let shifted = container.calendarEngine.shiftMonth(
            year: displayedYear,
            month: displayedMonth,
            by: 1
        )
        lastMonthDirection = .forward
        displayedYear = shifted.year
        displayedMonth = shifted.month
        container.haptics.selectionChanged()
        refreshMonthSummaryFromCacheOrReload()
    }

    /// Обрабатывает горизонтальный свайп по календарю для переключения месяцев.
    @discardableResult
    func handleMonthSwipe(translationWidth: CGFloat) -> Bool {
        if translationWidth <= -Self.monthSwipeThreshold {
            guard canGoNextMonth else { return false }
            nextMonth()
            return true
        }
        if translationWidth >= Self.monthSwipeThreshold {
            let previousYear = displayedYear
            let previousMonthValue = displayedMonth
            previousMonth()
            return displayedYear != previousYear || displayedMonth != previousMonthValue
        }
        return false
    }

    /// Выбирает прошедший или сегодняшний день для редактирования счётчика.
    func selectDay(_ dayKey: DayKey) {
        let today = container.todayDayKey
        guard dayKey <= today else { return }

        selectedDayForCounter = dayKey
        if hasLoaded && lastLoadedRevision == container.dataRevision {
            selectedDayValue = cachedEntriesByDay[dayKey] ?? 0
        } else if let entriesByDay = try? fetchEntriesByDay() {
            cachedEntriesByDay = entriesByDay
            selectedDayValue = entriesByDay[dayKey] ?? 0
        } else {
            selectedDayValue = 0
        }
        container.haptics.selectionChanged()
    }

    /// Возвращает выбор редактируемого дня на сегодня.
    func selectToday() {
        let today = container.todayDayKey
        selectDay(today)
        if displayedYear != today.year || displayedMonth != today.month {
            lastMonthDirection = .forward
            displayedYear = today.year
            displayedMonth = today.month
            load()
        }
    }

    /// Обрабатывает нажатие по дню в месячной сетке календаря.
    func handleDayTap(_ dayKey: DayKey) {
        let today = container.todayDayKey
        guard dayKey <= today else { return }

        do {
            errorMessage = nil
            guard let currentHabit = try resolveCurrentHabit() else { return }
            switch currentHabit.goalType {
            case .binary:
                toggleOrIncrement(dayKey: dayKey)
            case .counter:
                if selectedDayForCounter != dayKey {
                    selectDay(dayKey)
                } else {
                    adjustSelectedDay(delta: 1)
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Переключает отметку дня (для бинарной цели) или увеличивает счётчик на 1 без сброса в 0.
    func toggleOrIncrement(dayKey: DayKey) {
        let today = container.todayDayKey
        guard dayKey <= today else { return }

        do {
            errorMessage = nil
            guard let currentHabit = try resolveCurrentHabit() else { return }
            let entriesByDay = try fetchEntriesByDay()
            let currentValue = entriesByDay[dayKey] ?? 0

            let newValue: Int
            switch currentHabit.goalType {
            case .binary:
                newValue = currentHabit.goalType.isCompleted(value: currentValue) ? 0 : 1
            case .counter:
                selectedDayForCounter = dayKey
                newValue = min(Self.maxCounterValue, currentValue + 1)
            }

            guard newValue != currentValue else {
                selectedDayValue = currentValue
                if habit == nil || monthSummary == nil {
                    load()
                }
                return
            }

            try persistEntryUpdate(
                habit: currentHabit,
                dayKey: dayKey,
                previousValue: currentValue,
                newValue: newValue
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Устанавливает точное значение за выбранный день в пределах 0...9999.
    func setSelectedDayValue(_ value: Int) {
        let targetDay = activeSelectedDay
        let clamped = min(Self.maxCounterValue, max(0, value))
        updateEntry(for: targetDay) { currentHabit, _ in
            switch currentHabit.goalType {
            case .binary:
                return clamped > 0 ? 1 : 0
            case .counter:
                return clamped
            }
        }
    }

    /// Изменяет значение за выбранный день на заданную дельту с ограничением в пределах 0...9999.
    func adjustSelectedDay(delta: Int) {
        guard delta != 0 else { return }
        let targetDay = activeSelectedDay
        updateEntry(for: targetDay) { currentHabit, currentValue in
            switch currentHabit.goalType {
            case .binary:
                return delta > 0 ? 1 : 0
            case .counter:
                return min(Self.maxCounterValue, max(0, currentValue + delta))
            }
        }
    }

    /// Отмечает выбранный день как выполненный (доводит счётчик до цели или ставит 1 для бинарной цели).
    func completeSelectedDay() {
        let targetDay = activeSelectedDay
        updateEntry(for: targetDay) { currentHabit, currentValue in
            switch currentHabit.goalType {
            case .binary:
                return 1
            case .counter(let target, _):
                return min(Self.maxCounterValue, max(currentValue, max(1, target)))
            }
        }
    }

    /// Сбрасывает значение выбранного дня в 0.
    func resetSelectedDay() {
        let targetDay = activeSelectedDay
        updateEntry(for: targetDay) { _, _ in 0 }
    }

    /// Изменяет значение за сегодняшний день на заданную дельту с учётом типа цели и границ 0...9999.
    func adjustToday(delta: Int) {
        guard delta != 0 else { return }
        let today = container.todayDayKey
        updateEntry(for: today) { currentHabit, currentValue in
            switch currentHabit.goalType {
            case .binary:
                return delta > 0 ? 1 : 0
            case .counter:
                return min(Self.maxCounterValue, max(0, currentValue + delta))
            }
        }
    }

    /// Создаёт общий круг друзей для текущей привычки и синхронизирует сегодняшний статус.
    @discardableResult
    func createSharingCircle() -> HabitCircle? {
        errorMessage = nil
        do {
            guard let currentHabit = try resolveCurrentHabit() else { return nil }
            let created = try container.socialRepository.createCircle(for: currentHabit)

            if hasLoaded {
                let completedToday = currentHabit.goalType.isCompleted(value: todayValue)
                let streakDays = streakSummary?.comparableDays ?? 0
                try? container.socialRepository.syncLocalCheckIn(
                    habitID: habitID,
                    completedToday: completedToday,
                    streakDays: streakDays
                )
                circle = (try? container.socialRepository.circle(for: habitID)) ?? created
            } else {
                circle = created
            }

            container.haptics.notifySuccess()
            container.notifyDataChanged()
            return circle
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    /// Отправляет реакцию поддержки участнику общего круга привычки.
    func cheerMember(_ memberID: UUID) {
        guard let currentCircle = circle,
              let updated = try? container.socialRepository.sendCheer(
                  circleID: currentCircle.id,
                  memberID: memberID
              ) else {
            return
        }
        circle = updated
        container.haptics.notifySuccess()
        container.notifyDataChanged()
    }

    // MARK: - Private Helpers

    private func refreshMonthSummaryFromCacheOrReload() {
        let today = container.todayDayKey
        if hasLoaded,
           lastLoadedRevision == container.dataRevision,
           lastLoadedDay == today,
           let loadedHabit = habit {
            monthSummary = container.progressCalculator.monthSummary(
                habit: loadedHabit,
                year: displayedYear,
                month: displayedMonth,
                entriesByDay: cachedEntriesByDay,
                referenceDay: today
            )
        } else {
            load()
        }
    }

    private func monthSerial(year: Int, month: Int) -> Int {
        year * 12 + month
    }

    private func resolveCurrentHabit() throws -> Habit? {
        if let habit {
            return habit
        }
        return try container.repository.fetchHabit(id: habitID)
    }

    private func fetchEntriesByDay() throws -> [DayKey: Int] {
        let entries = try container.repository.fetchEntries(for: habitID)
        var map: [DayKey: Int] = [:]
        map.reserveCapacity(entries.count)
        for entry in entries {
            map[entry.dayKey] = max(0, entry.value)
        }
        return map
    }

    private func updateEntry(
        for dayKey: DayKey,
        computeNewValue: (Habit, Int) -> Int
    ) {
        let today = container.todayDayKey
        guard dayKey <= today else { return }

        do {
            errorMessage = nil
            guard let currentHabit = try resolveCurrentHabit() else { return }
            let entriesByDay = try fetchEntriesByDay()
            let currentValue = entriesByDay[dayKey] ?? 0
            let newValue = computeNewValue(currentHabit, currentValue)

            guard newValue != currentValue else {
                if habit == nil || monthSummary == nil {
                    load()
                }
                return
            }

            try persistEntryUpdate(
                habit: currentHabit,
                dayKey: dayKey,
                previousValue: currentValue,
                newValue: newValue
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func persistEntryUpdate(
        habit currentHabit: Habit,
        dayKey: DayKey,
        previousValue: Int,
        newValue: Int
    ) throws {
        try container.repository.upsertEntry(habitID: habitID, dayKey: dayKey, value: newValue)

        let wasCompleted = currentHabit.goalType.isCompleted(value: previousValue)
        let isNowCompleted = currentHabit.goalType.isCompleted(value: newValue)

        container.notifyDataChanged()
        load()

        if isNowCompleted && !wasCompleted {
            let streakDays = streakSummary?.comparableDays ?? 0
            if Self.streakMilestones.contains(streakDays) {
                container.haptics.notifyMilestone()
            } else {
                container.haptics.notifySuccess()
            }
        } else if newValue < previousValue {
            container.haptics.impactSoft(intensity: 0.55)
        } else if case .counter(let target, _) = currentHabit.goalType {
            let safeTarget = max(1, target)
            container.haptics.impactCounterStep(progress: Double(newValue) / Double(safeTarget))
        } else {
            container.haptics.impactLight()
        }

        if dayKey == container.todayDayKey {
            try? container.socialRepository.syncLocalCheckIn(
                habitID: habitID,
                completedToday: isNowCompleted,
                streakDays: streakSummary?.comparableDays ?? 0
            )
            circle = try? container.socialRepository.circle(for: habitID)
        }
    }
}
