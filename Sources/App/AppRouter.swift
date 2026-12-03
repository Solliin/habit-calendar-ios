import Foundation
import Observation

/// Режим открытия редактора привычки.
enum HabitEditorMode: Identifiable, Hashable {
    case create
    case edit(Habit)

    var id: String {
        switch self {
        case .create:
            return "create"
        case .edit(let habit):
            return "edit-\(habit.id.uuidString)"
        }
    }
}

/// Маршруты модальных экранов главного уровня.
enum AppSheetRoute: Identifiable, Hashable {
    case detail(UUID)
    case editor(HabitEditorMode)
    case settings
    case paywall(ProPaywallTrigger)
    case joinCircle

    var id: String {
        switch self {
        case .detail(let habitID):
            return "detail-\(habitID.uuidString)"
        case .editor(let mode):
            return "editor-\(mode.id)"
        case .settings:
            return "settings"
        case .paywall(let trigger):
            return "paywall-\(trigger.id)"
        case .joinCircle:
            return "join-circle"
        }
    }
}

/// Централизованный роутер модальных переходов.
@Observable
@MainActor
final class AppRouter {
    var activeSheet: AppSheetRoute?

    func openDetail(habitID: UUID) {
        activeSheet = .detail(habitID)
    }

    func openCreateHabit() {
        activeSheet = .editor(.create)
    }

    func openEditHabit(_ habit: Habit) {
        activeSheet = .editor(.edit(habit))
    }

    func openSettings() {
        activeSheet = .settings
    }

    func openPaywall(_ trigger: ProPaywallTrigger = .settingsBanner) {
        activeSheet = .paywall(trigger)
    }

    func openJoinCircle() {
        activeSheet = .joinCircle
    }

    func dismissSheet() {
        activeSheet = nil
    }
}
