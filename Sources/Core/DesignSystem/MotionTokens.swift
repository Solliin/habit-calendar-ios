import Foundation
import SwiftUI

/// Централизованные токены анимаций с учётом Reduce Motion и режима энергосбережения (Low Power Mode).
enum AppMotion {
    static var isLowPowerMode: Bool {
        ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    static func shouldAnimate(reduceMotion: Bool) -> Bool {
        !reduceMotion && !isLowPowerMode
    }

    static func snappy(reduceMotion: Bool, duration: Double = 0.22) -> Animation? {
        guard shouldAnimate(reduceMotion: reduceMotion) else { return nil }
        return .snappy(duration: duration, extraBounce: 0)
    }

    static func spring(
        reduceMotion: Bool,
        response: Double = 0.30,
        dampingFraction: Double = 0.86
    ) -> Animation? {
        guard shouldAnimate(reduceMotion: reduceMotion) else { return nil }
        return .spring(response: response, dampingFraction: dampingFraction)
    }

    static func fastFade(reduceMotion: Bool) -> Animation? {
        guard !reduceMotion else { return nil }
        return .easeOut(duration: 0.16)
    }
}

private struct ConditionalNumericTransitionModifier: ViewModifier {
    let reduceMotion: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if AppMotion.shouldAnimate(reduceMotion: reduceMotion) {
            content.contentTransition(.numericText())
        } else {
            content
        }
    }
}

extension View {
    /// Включает плавный морфинг цифр только когда отключены Reduce Motion и Low Power Mode.
    func conditionalNumericTransition(reduceMotion: Bool) -> some View {
        modifier(ConditionalNumericTransitionModifier(reduceMotion: reduceMotion))
    }
}
