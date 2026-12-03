import UIKit

/// Контракт генерации тактильного отклика для пользовательских действий.
protocol HapticsProviding: Sendable {
    @MainActor func impactLight()
    @MainActor func notifySuccess()
    @MainActor func selectionChanged()
}

/// Реализация тактильного отклика на базе переиспользуемых генераторов UIKit.
@MainActor
final class UIKitHapticService: HapticsProviding {
    private lazy var lightImpactGenerator = UIImpactFeedbackGenerator(style: .light)
    private lazy var notificationGenerator = UINotificationFeedbackGenerator()
    private lazy var selectionGenerator = UISelectionFeedbackGenerator()

    nonisolated init() {}

    func impactLight() {
        lightImpactGenerator.impactOccurred()
    }

    func notifySuccess() {
        notificationGenerator.notificationOccurred(.success)
    }

    func selectionChanged() {
        selectionGenerator.selectionChanged()
    }
}

/// Заглушка тактильного отклика для тестов и SwiftUI-превью.
struct NoOpHapticService: HapticsProviding {
    init() {}

    @MainActor func impactLight() {}

    @MainActor func notifySuccess() {}

    @MainActor func selectionChanged() {}
}
