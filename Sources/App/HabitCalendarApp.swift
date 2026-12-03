import Combine
import SwiftUI
import UIKit

@main
@MainActor
struct HabitCalendarApp: App {
    @State private var container: AppContainer
    @State private var lastObservedDay: DayKey

    init() {
        let liveContainer = AppContainer.makeLive()
        _container = State(initialValue: liveContainer)
        _lastObservedDay = State(initialValue: liveContainer.todayDayKey)
    }

    var body: some Scene {
        WindowGroup {
            MainTabView(container: container)
                .preferredColorScheme(container.appearanceMode.colorScheme)
                .task {
                    await container.syncAllReminders()
                }
                .onOpenURL { url in
                    if let code = HabitCircleInviteParser.extractInviteCode(from: url.absoluteString) {
                        container.pendingInviteCode = code
                    }
                }
                .onReceive(
                    NotificationCenter.default
                        .publisher(for: .NSCalendarDayChanged)
                        .receive(on: RunLoop.main)
                ) { _ in
                    handleCalendarDayOrTimeChange()
                }
                .onReceive(
                    NotificationCenter.default
                        .publisher(for: UIApplication.significantTimeChangeNotification)
                        .receive(on: RunLoop.main)
                ) { _ in
                    handleCalendarDayOrTimeChange()
                }
        }
    }

    private func handleCalendarDayOrTimeChange() {
        let currentDay = container.todayDayKey
        guard currentDay != lastObservedDay else { return }
        lastObservedDay = currentDay
        container.notifyDataChanged()
    }
}
