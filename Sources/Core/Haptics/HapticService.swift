import CoreHaptics
import UIKit

/// Контракт генерации тактильного отклика для пользовательских действий.
protocol HapticsProviding: Sendable {
    @MainActor var isEnabled: Bool { get }
    @MainActor func setEnabled(_ enabled: Bool)

    @MainActor func impactLight()
    @MainActor func impactSoft(intensity: CGFloat)
    @MainActor func impactRigid(intensity: CGFloat)
    @MainActor func impactCounterStep(progress: Double)
    @MainActor func notifySuccess()
    @MainActor func notifyMilestone()
    @MainActor func notifyBoundary()
    @MainActor func selectionChanged()
}

extension HapticsProviding {
    @MainActor var isEnabled: Bool { true }
    @MainActor func setEnabled(_ enabled: Bool) {}

    @MainActor func impactSoft(intensity: CGFloat) {
        impactLight()
    }

    @MainActor func impactRigid(intensity: CGFloat) {
        impactLight()
    }

    @MainActor func impactCounterStep(progress: Double) {
        impactLight()
    }

    @MainActor func notifyMilestone() {
        notifySuccess()
    }

    @MainActor func notifyBoundary() {}
}

/// Реализация тактильного отклика на базе переиспользуемых генераторов UIKit и CoreHaptics.
@MainActor
final class UIKitHapticService: HapticsProviding {
    static let enabledStorageKey = "habit_calendar.haptics_enabled"

    private(set) var isEnabled: Bool

    private lazy var lightImpactGenerator = UIImpactFeedbackGenerator(style: .light)
    private lazy var softImpactGenerator = UIImpactFeedbackGenerator(style: .soft)
    private lazy var mediumImpactGenerator = UIImpactFeedbackGenerator(style: .medium)
    private lazy var rigidImpactGenerator = UIImpactFeedbackGenerator(style: .rigid)
    private lazy var notificationGenerator = UINotificationFeedbackGenerator()
    private lazy var selectionGenerator = UISelectionFeedbackGenerator()
    private var hapticEngine: CHHapticEngine?

    nonisolated init(isEnabled: Bool = true) {
        self.isEnabled = isEnabled
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if !enabled {
            hapticEngine?.stop(completionHandler: nil)
            hapticEngine = nil
        }
    }

    func impactLight() {
        guard isEnabled else { return }
        lightImpactGenerator.impactOccurred()
    }

    func impactSoft(intensity: CGFloat) {
        guard isEnabled else { return }
        softImpactGenerator.impactOccurred(intensity: clampedIntensity(intensity))
    }

    func impactRigid(intensity: CGFloat) {
        guard isEnabled else { return }
        rigidImpactGenerator.impactOccurred(intensity: clampedIntensity(intensity))
    }

    func impactCounterStep(progress: Double) {
        guard isEnabled else { return }
        let normalized = progress.isFinite ? min(1.0, max(0.0, progress)) : 0.0
        let intensity = CGFloat(0.42 + 0.53 * normalized)
        mediumImpactGenerator.impactOccurred(intensity: intensity)
    }

    func notifySuccess() {
        guard isEnabled else { return }
        notificationGenerator.notificationOccurred(.success)
    }

    func notifyMilestone() {
        guard isEnabled else { return }
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            notificationGenerator.notificationOccurred(.success)
            return
        }

        do {
            let engine = try ensureHapticEngine()
            try engine.start()

            let events: [CHHapticEvent] = [
                CHHapticEvent(
                    eventType: .hapticTransient,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.55),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.45)
                    ],
                    relativeTime: 0.0
                ),
                CHHapticEvent(
                    eventType: .hapticTransient,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.78),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.62)
                    ],
                    relativeTime: 0.075
                ),
                CHHapticEvent(
                    eventType: .hapticTransient,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.85)
                    ],
                    relativeTime: 0.16
                )
            ]

            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            notificationGenerator.notificationOccurred(.success)
        }
    }

    func notifyBoundary() {
        guard isEnabled else { return }
        softImpactGenerator.impactOccurred(intensity: 0.35)
    }

    func selectionChanged() {
        guard isEnabled else { return }
        selectionGenerator.selectionChanged()
    }

    private func clampedIntensity(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return 0.6 }
        return min(1.0, max(0.2, value))
    }

    private func ensureHapticEngine() throws -> CHHapticEngine {
        if let existing = hapticEngine {
            return existing
        }
        let engine = try CHHapticEngine()
        engine.isAutoShutdownEnabled = true
        engine.resetHandler = { [weak self] in
            Task { @MainActor in
                self?.hapticEngine = nil
            }
        }
        engine.stoppedHandler = { [weak self] _ in
            Task { @MainActor in
                self?.hapticEngine = nil
            }
        }
        hapticEngine = engine
        return engine
    }
}

/// Заглушка тактильного отклика для тестов и SwiftUI-превью.
struct NoOpHapticService: HapticsProviding {
    init() {}

    @MainActor func impactLight() {}

    @MainActor func notifySuccess() {}

    @MainActor func selectionChanged() {}
}
