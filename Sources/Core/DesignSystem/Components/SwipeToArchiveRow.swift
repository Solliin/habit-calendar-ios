import SwiftUI

/// Обёртка карточки с плавным горизонтальным свайпом «В архив» и тактильным порогом полного свайпа.
@MainActor
struct SwipeToArchiveRow<Content: View>: View {
    private enum AxisLock {
        case none
        case horizontal
        case vertical
    }

    let isEnabled: Bool
    @Binding var isOpen: Bool
    let cornerRadius: CGFloat
    let accentColor: Color
    let onFullSwipeThresholdCrossed: (Bool) -> Void
    let onArchive: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var offsetX: CGFloat = 0
    @State private var axisLock: AxisLock = .none
    @State private var didArmFullSwipe = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let revealWidth: CGFloat = 94
    private let fullSwipeThreshold: CGFloat = 158

    var body: some View {
        let shouldAnimate = AppMotion.shouldAnimate(reduceMotion: reduceMotion)
        let activeOffset = isEnabled ? offsetX : 0
        let revealDistance = max(0, -activeOffset)
        let revealProgress = min(1.0, max(0.0, (revealDistance - 10) / 56))
        let isFullArmed = revealDistance >= fullSwipeThreshold

        ZStack(alignment: .trailing) {
            if isEnabled && revealDistance > 2 {
                archiveActionPill(
                    revealDistance: revealDistance,
                    revealProgress: revealProgress,
                    isFullArmed: isFullArmed,
                    shouldAnimate: shouldAnimate
                )
            }

            content()
                .offset(x: activeOffset)
                .simultaneousGesture(
                    horizontalArchiveGesture,
                    including: isEnabled ? .all : .none
                )
        }
        .onChange(of: isOpen) { _, newValue in
            guard axisLock != .horizontal else { return }
            let target: CGFloat = (newValue && isEnabled) ? -revealWidth : 0
            if offsetX != target {
                withAnimation(AppMotion.spring(reduceMotion: reduceMotion, response: 0.30, dampingFraction: 0.84)) {
                    offsetX = target
                }
            }
        }
        .onChange(of: isEnabled) { _, enabled in
            if !enabled && (offsetX != 0 || isOpen) {
                axisLock = .none
                didArmFullSwipe = false
                withAnimation(AppMotion.fastFade(reduceMotion: reduceMotion)) {
                    offsetX = 0
                    isOpen = false
                }
            }
        }
    }

    private func archiveActionPill(
        revealDistance: CGFloat,
        revealProgress: Double,
        isFullArmed: Bool,
        shouldAnimate: Bool
    ) -> some View {
        let buttonWidth = max(64, min(revealDistance - 8, isFullArmed ? revealDistance - 12 : revealWidth - 6))
        let actionTint = isFullArmed ? Color.orange : accentColor

        return Button {
            triggerArchive()
        } label: {
            VStack(spacing: 5) {
                Image(systemName: isFullArmed ? "archivebox.fill" : "archivebox")
                    .font(.system(size: 18, weight: .semibold))
                    .scaleEffect(shouldAnimate && isFullArmed ? 1.14 : 1.0)

                Text("В архив")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .lineLimit(1)
            }
            .foregroundStyle(isFullArmed ? Color.white : actionTint)
            .frame(width: buttonWidth)
            .frame(maxHeight: .infinity)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(
                                isFullArmed
                                    ? actionTint.opacity(colorScheme == .dark ? 0.86 : 0.90)
                                    : actionTint.opacity(colorScheme == .dark ? 0.22 : 0.14)
                            )
                    )
            }
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isFullArmed
                            ? Color.white.opacity(0.45)
                            : actionTint.opacity(colorScheme == .dark ? 0.42 : 0.28),
                        lineWidth: 1
                    )
            )
            .opacity(revealProgress)
            .scaleEffect(shouldAnimate ? (0.86 + 0.14 * revealProgress) : 1.0)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Отправить привычку в архив")
        .animation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.16), value: isFullArmed)
    }

    private var horizontalArchiveGesture: some Gesture {
        DragGesture(minimumDistance: 16, coordinateSpace: .local)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height

                if axisLock == .none {
                    if abs(dy) > abs(dx) || (dx > 0 && !isOpen) {
                        axisLock = .vertical
                        return
                    }
                    if abs(dx) > abs(dy) * 1.45 && (dx < 0 || isOpen) {
                        axisLock = .horizontal
                    } else {
                        return
                    }
                }

                guard axisLock == .horizontal else { return }

                let baseOffset: CGFloat = isOpen ? -revealWidth : 0
                let rawOffset = min(0, baseOffset + dx)
                let dampedOffset: CGFloat
                if rawOffset < -fullSwipeThreshold {
                    dampedOffset = -fullSwipeThreshold + (rawOffset + fullSwipeThreshold) * 0.38
                } else {
                    dampedOffset = rawOffset
                }

                offsetX = dampedOffset

                let isArmedNow = -dampedOffset >= fullSwipeThreshold
                if isArmedNow != didArmFullSwipe {
                    didArmFullSwipe = isArmedNow
                    onFullSwipeThresholdCrossed(isArmedNow)
                }
            }
            .onEnded { value in
                guard axisLock == .horizontal else {
                    axisLock = .none
                    didArmFullSwipe = false
                    return
                }

                axisLock = .none
                didArmFullSwipe = false

                let baseOffset: CGFloat = isOpen ? -revealWidth : 0
                let predictedOffset = min(0, baseOffset + value.predictedEndTranslation.width * 0.5)

                if -offsetX >= fullSwipeThreshold {
                    triggerArchive()
                } else if -offsetX >= revealWidth * 0.52 || (value.translation.width < -28 && -predictedOffset >= revealWidth * 0.72) {
                    withAnimation(AppMotion.spring(reduceMotion: reduceMotion, response: 0.30, dampingFraction: 0.82)) {
                        offsetX = -revealWidth
                        isOpen = true
                    }
                } else {
                    withAnimation(AppMotion.spring(reduceMotion: reduceMotion, response: 0.30, dampingFraction: 0.84)) {
                        offsetX = 0
                        isOpen = false
                    }
                }
            }
    }

    private func triggerArchive() {
        withAnimation(AppMotion.fastFade(reduceMotion: reduceMotion)) {
            isOpen = false
            offsetX = 0
        }
        onArchive()
    }
}
