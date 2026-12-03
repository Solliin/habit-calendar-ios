import Combine
import SwiftUI
import UIKit

@main
@MainActor
struct HabitCalendarApp: App {
    @State private var container = AppContainer.makeLive()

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
                    container.notifyDataChanged()
                }
                .onReceive(
                    NotificationCenter.default
                        .publisher(for: UIApplication.significantTimeChangeNotification)
                        .receive(on: RunLoop.main)
                ) { _ in
                    container.notifyDataChanged()
                }
        }
    }
}
