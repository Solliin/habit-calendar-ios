import Foundation

/// Обнаруженная связка между привычкой-триггером и целевой привычкой.
struct HabitCorrelation: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let triggerTitle: String
    let triggerEmoji: String
    let targetTitle: String
    let targetEmoji: String
    let multiplier: Double
    let withTriggerPercent: Int
    let withoutTriggerPercent: Int

    init(
        id: UUID = UUID(),
        triggerTitle: String,
        triggerEmoji: String,
        targetTitle: String,
        targetEmoji: String,
        multiplier: Double,
        withTriggerPercent: Int,
        withoutTriggerPercent: Int
    ) {
        self.id = id
        self.triggerTitle = triggerTitle
        self.triggerEmoji = triggerEmoji
        self.targetTitle = targetTitle
        self.targetEmoji = targetEmoji
        self.multiplier = multiplier
        self.withTriggerPercent = withTriggerPercent
        self.withoutTriggerPercent = withoutTriggerPercent
    }
}

/// Предупреждение о дне недели с наибольшим риском пропуска.
struct SlipRiskAlert: Equatable, Hashable, Codable, Sendable {
    let weekday: Weekday
    let completionPercent: Int
    let badgeText: String
    let explanation: String
}

/// Итоговый еженедельный ИИ-отчёт по ритму привычек.
struct AIWeeklyReport: Equatable, Codable, Sendable {
    let generatedAt: Date
    let rhythmScore: Int
    let headline: String
    let summaryText: String
    let correlations: [HabitCorrelation]
    let slipRisk: SlipRiskAlert?
    let actionTip: String
    let isCloudGenerated: Bool
}

/// Снимок показателей отдельной привычки для ИИ-аналитики.
struct AIAnalyticsHabitSnapshot: Equatable, Hashable, Codable, Sendable {
    let title: String
    let emoji: String
    let last30DaysPercent: Int
    let last7DaysPercent: Int
    let currentStreakDays: Int
}

/// Снимок выполнения привычек по дню недели.
struct AIAnalyticsWeekdaySnapshot: Equatable, Hashable, Codable, Sendable {
    let weekday: Weekday
    let scheduledCount: Int
    let completedCount: Int
    let completionPercent: Int
}

/// Структурированный срез данных для локального и облачного ИИ-анализа.
struct AIAnalyticsPayload: Equatable, Codable, Sendable {
    let referenceDay: DayKey
    let activeHabitsCount: Int
    let overall30DaysPercent: Int
    let overall7DaysPercent: Int
    let rhythmScore: Int
    let habitSnapshots: [AIAnalyticsHabitSnapshot]
    let weekdaySnapshots: [AIAnalyticsWeekdaySnapshot]
    let correlations: [HabitCorrelation]
    let slipRisk: SlipRiskAlert?
}
