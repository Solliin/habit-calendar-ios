import Foundation

/// Повод для показа экрана подписки Pro.
enum ProPaywallTrigger: String, Identifiable, Hashable, Sendable {
    case habitLimit
    case sharedCircles
    case aiInsights
    case advancedStats
    case settingsBanner

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .habitLimit:
            return "В бесплатной версии доступно до 4 активных привычек"
        case .sharedCircles:
            return "Приглашайте друзей и идите в одном ритме"
        case .aiInsights:
            return "Персональный ИИ-разбор связей и рисков срыва"
        case .advancedStats:
            return "12-недельный Heatmap и полная аналитика"
        case .settingsBanner:
            return "Спокойный ритм с друзьями и ИИ"
        }
    }
}

/// Тарифный план подписки HabitCalendar Pro.
enum SubscriptionPlanKind: String, CaseIterable, Identifiable, Sendable {
    case yearly
    case monthly

    var id: String { rawValue }

    var productID: String {
        switch self {
        case .yearly:
            return "com.test.habitcalendar.pro.yearly"
        case .monthly:
            return "com.test.habitcalendar.pro.monthly"
        }
    }

    var title: String {
        switch self {
        case .yearly:
            return "Год"
        case .monthly:
            return "Месяц"
        }
    }

    var fallbackPrice: String {
        switch self {
        case .yearly:
            return "1 990 ₽"
        case .monthly:
            return "299 ₽"
        }
    }

    var subtitle: String {
        switch self {
        case .yearly:
            return "7 дней бесплатно"
        case .monthly:
            return "Отмена в любой день"
        }
    }

    var badge: String? {
        switch self {
        case .yearly:
            return "-40%"
        case .monthly:
            return nil
        }
    }
}

/// Лимиты бесплатной версии приложения.
enum FreeTierLimits {
    static let maxActiveHabits = 4
    static let maxJoinedCircles = 1
}

/// Политика доступа к функциям Pro и бесплатного тарифа.
enum ProAccessPolicy {
    static func canCreateHabit(activeCount: Int, isPro: Bool) -> Bool {
        isPro || activeCount < FreeTierLimits.maxActiveHabits
    }

    static func canCreateCircle(isPro: Bool) -> Bool {
        isPro
    }

    static func canJoinCircle(joinedCirclesCount: Int, isPro: Bool) -> Bool {
        isPro || joinedCirclesCount < FreeTierLimits.maxJoinedCircles
    }

    static func canAccessFullAIReport(isPro: Bool) -> Bool {
        isPro
    }

    static func canAccessHeatmap(isPro: Bool) -> Bool {
        isPro
    }
}
