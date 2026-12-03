import SwiftUI

/// Деликатное тонкое анимированное кольцо прогресса в стиле Warm Soft Minimalism.
struct ProgressRingView: View, Equatable {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let progress: Double
    let lineWidth: CGFloat
    let accentColor: Color
    let size: CGFloat
    private let customTrackColor: Color?

    static func == (lhs: ProgressRingView, rhs: ProgressRingView) -> Bool {
        lhs.progress == rhs.progress
            && lhs.lineWidth == rhs.lineWidth
            && lhs.accentColor == rhs.accentColor
            && lhs.size == rhs.size
            && lhs.customTrackColor == rhs.customTrackColor
    }

    init(
        progress: Double,
        lineWidth: CGFloat = 6.5,
        accentColor: Color,
        trackColor: Color? = nil,
        size: CGFloat = 118
    ) {
        self.progress = progress
        self.lineWidth = lineWidth
        self.accentColor = accentColor
        self.customTrackColor = trackColor
        self.size = size
    }

    var trackColor: Color {
        customTrackColor ?? accentColor.opacity(colorScheme == .dark ? 0.20 : 0.15)
    }

    private var clampedProgress: Double {
        guard progress.isFinite else { return 0 }
        return min(1.0, max(0.0, progress))
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(trackColor, lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: clampedProgress)
                .stroke(
                    accentColor,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .opacity(clampedProgress > 0 ? 1 : 0)
        }
        .frame(width: size, height: size)
        .animation(
            AppMotion.spring(reduceMotion: reduceMotion, response: 0.40, dampingFraction: 0.86),
            value: clampedProgress
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Прогресс")
        .accessibilityValue("\(Int((clampedProgress * 100).rounded()))%")
    }
}

private struct ProgressRingPreviewGallery: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let amberPalette = HabitPalette.resolve(.amber, colorScheme: colorScheme)
        let bluePalette = HabitPalette.resolve(.blue, colorScheme: colorScheme)

        HStack(spacing: 24) {
            ZStack {
                ProgressRingView(
                    progress: 0.88,
                    accentColor: amberPalette.accent,
                    size: 108
                )
                Text("88%")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(surface.primaryText)
            }

            ProgressRingView(
                progress: 0.35,
                lineWidth: 6,
                accentColor: bluePalette.accent,
                size: 76
            )
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(surface.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(surface.divider, lineWidth: 1)
                )
        )
        .padding()
        .background(surface.canvas)
    }
}

#Preview("Светлая тема") {
    ProgressRingPreviewGallery()
        .preferredColorScheme(.light)
}

#Preview("Тёмная тема") {
    ProgressRingPreviewGallery()
        .preferredColorScheme(.dark)
}
