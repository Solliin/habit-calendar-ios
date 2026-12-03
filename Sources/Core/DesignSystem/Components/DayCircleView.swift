import SwiftUI

/// Индикатор календарного дня в стиле Warm Soft Minimalism:
/// заполненный акцентный круг с белой галочкой (или числом) для выполненных дней,
/// мягкое приглушённое кольцо для невыполненных дней и тонкая дуга для частичного прогресса.
struct DayCircleView: View, Equatable {
    private struct VisualAnimationState: Equatable {
        let progress: Double
        let isCompleted: Bool
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var textScaleBase: CGFloat = 10

    @State private var popScale: CGFloat = 1.0
    @State private var rippleTrigger = 0
    @State private var isShowingRipple = false
    @State private var rippleScale: CGFloat = 1.0
    @State private var rippleOpacity: Double = 0

    let label: String
    let progress: Double
    let isCompleted: Bool
    let isToday: Bool
    let isScheduled: Bool
    let isFuture: Bool
    let palette: HabitPalette
    let diameter: CGFloat
    let showsCheckmarkWhenCompleted: Bool
    private let customIncompleteTextColor: Color?

    static func == (lhs: DayCircleView, rhs: DayCircleView) -> Bool {
        lhs.label == rhs.label
            && lhs.progress == rhs.progress
            && lhs.isCompleted == rhs.isCompleted
            && lhs.isToday == rhs.isToday
            && lhs.isScheduled == rhs.isScheduled
            && lhs.isFuture == rhs.isFuture
            && lhs.palette == rhs.palette
            && lhs.diameter == rhs.diameter
            && lhs.showsCheckmarkWhenCompleted == rhs.showsCheckmarkWhenCompleted
            && lhs.customIncompleteTextColor == rhs.customIncompleteTextColor
    }

    init(
        label: String,
        progress: Double = 0,
        isCompleted: Bool = false,
        isToday: Bool = false,
        isScheduled: Bool = true,
        isFuture: Bool = false,
        palette: HabitPalette,
        diameter: CGFloat = 34,
        incompleteTextColor: Color? = nil,
        showsCheckmarkWhenCompleted: Bool = true
    ) {
        self.label = label
        self.progress = progress
        self.isCompleted = isCompleted
        self.isToday = isToday
        self.isScheduled = isScheduled
        self.isFuture = isFuture
        self.palette = palette
        self.diameter = diameter
        self.customIncompleteTextColor = incompleteTextColor
        self.showsCheckmarkWhenCompleted = showsCheckmarkWhenCompleted
    }

    private var surface: AppSurfacePalette {
        AppSurfacePalette.resolve(colorScheme: colorScheme)
    }

    var incompleteTextColor: Color {
        customIncompleteTextColor ?? surface.primaryText.opacity(colorScheme == .dark ? 0.84 : 0.74)
    }

    private var clampedProgress: Double {
        guard progress.isFinite else { return 0 }
        return min(1.0, max(0.0, progress))
    }

    private var hasPartialProgress: Bool {
        !isCompleted && clampedProgress > 0 && clampedProgress < 1
    }

    private var scaledFontSize: CGFloat {
        let baseSize = max(10, diameter * 0.36)
        let scale = min(1.18, max(0.9, textScaleBase / 10))
        return baseSize * scale
    }

    private var checkmarkSize: CGFloat {
        max(11, diameter * 0.40)
    }

    private var circleFillColor: Color {
        if isCompleted {
            return palette.accent
        }
        if isFuture {
            return palette.mutedCircle.opacity(colorScheme == .dark ? 0.32 : 0.28)
        }
        if !isScheduled {
            return palette.mutedCircle.opacity(colorScheme == .dark ? 0.46 : 0.40)
        }
        return palette.mutedCircle.opacity(colorScheme == .dark ? 0.78 : 0.72)
    }

    private var incompleteRingColor: Color {
        if isFuture {
            return palette.accent.opacity(colorScheme == .dark ? 0.10 : 0.08)
        }
        if !isScheduled {
            return palette.accent.opacity(colorScheme == .dark ? 0.14 : 0.11)
        }
        return palette.accent.opacity(colorScheme == .dark ? 0.24 : 0.18)
    }

    private var labelColor: Color {
        if isCompleted {
            return palette.accentContrastForeground
        }
        if isFuture {
            return surface.secondaryText.opacity(colorScheme == .dark ? 0.46 : 0.42)
        }
        if !isScheduled {
            return surface.secondaryText.opacity(colorScheme == .dark ? 0.68 : 0.62)
        }
        return incompleteTextColor
    }

    var body: some View {
        ZStack {
            if isShowingRipple {
                Circle()
                    .stroke(palette.accent, lineWidth: 2)
                    .frame(width: diameter, height: diameter)
                    .scaleEffect(rippleScale)
                    .opacity(rippleOpacity)
                    .allowsHitTesting(false)
            }

            Circle()
                .fill(circleFillColor)
                .frame(width: diameter, height: diameter)

            if !isCompleted && !hasPartialProgress {
                Circle()
                    .strokeBorder(incompleteRingColor, lineWidth: 1.2)
                    .frame(width: diameter, height: diameter)
            }

            if hasPartialProgress {
                let arcSize = diameter + 1.5
                Circle()
                    .stroke(
                        palette.accent.opacity(isFuture ? 0.12 : (colorScheme == .dark ? 0.22 : 0.16)),
                        lineWidth: 2.0
                    )
                    .frame(width: arcSize, height: arcSize)

                Circle()
                    .trim(from: 0, to: clampedProgress)
                    .stroke(
                        palette.accent.opacity(isFuture ? 0.48 : (colorScheme == .dark ? 0.94 : 0.88)),
                        style: StrokeStyle(lineWidth: 2.0, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: arcSize, height: arcSize)
            }

            if isToday {
                Circle()
                    .stroke(
                        palette.accent.opacity(
                            isCompleted
                                ? (colorScheme == .dark ? 0.62 : 0.48)
                                : (colorScheme == .dark ? 0.56 : 0.44)
                        ),
                        lineWidth: 1.6
                    )
                    .frame(width: diameter + 5.5, height: diameter + 5.5)
            }

            if isCompleted && showsCheckmarkWhenCompleted {
                Image(systemName: "checkmark")
                    .font(.system(size: checkmarkSize, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.accentContrastForeground)
                    .transition(
                        AppMotion.shouldAnimate(reduceMotion: reduceMotion)
                            ? .scale(scale: 0.7).combined(with: .opacity)
                            : .opacity
                    )
            } else {
                Text(label)
                    .font(.system(size: scaledFontSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(labelColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 2)
            }
        }
        .scaleEffect(popScale)
        .frame(width: diameter + 6, height: diameter + 6)
        .animation(
            AppMotion.spring(reduceMotion: reduceMotion, response: 0.28, dampingFraction: 0.84),
            value: VisualAnimationState(progress: clampedProgress, isCompleted: isCompleted)
        )
        .onChange(of: isCompleted) { wasCompleted, nowCompleted in
            guard !wasCompleted, nowCompleted, AppMotion.shouldAnimate(reduceMotion: reduceMotion) else {
                return
            }
            rippleScale = 1.0
            rippleOpacity = 0.55
            isShowingRipple = true
            withAnimation(.spring(response: 0.24, dampingFraction: 0.56)) {
                popScale = 1.13
            }
            rippleTrigger &+= 1
        }
        .task(id: rippleTrigger) {
            guard rippleTrigger > 0 else { return }
            await Task.yield()
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.34)) {
                rippleScale = 1.44
                rippleOpacity = 0.0
            }
            try? await Task.sleep(for: .milliseconds(115))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.26, dampingFraction: 0.72)) {
                popScale = 1.0
            }
            try? await Task.sleep(for: .milliseconds(240))
            guard !Task.isCancelled else { return }
            isShowingRipple = false
        }
    }
}

private struct DayCirclePreviewGallery: View {
    @Environment(\.colorScheme) private var colorScheme

    private var palette: HabitPalette {
        HabitPalette.resolve(.amber, colorScheme: colorScheme)
    }

    private var surface: AppSurfacePalette {
        AppSurfacePalette.resolve(colorScheme: colorScheme)
    }

    var body: some View {
        HStack(spacing: 12) {
            DayCircleView(
                label: "18",
                progress: 1,
                isCompleted: true,
                isToday: false,
                isScheduled: true,
                isFuture: false,
                palette: palette
            )
            DayCircleView(
                label: "19",
                progress: 0.55,
                isCompleted: false,
                isToday: true,
                isScheduled: true,
                isFuture: false,
                palette: palette
            )
            DayCircleView(
                label: "20",
                progress: 0,
                isCompleted: false,
                isToday: false,
                isScheduled: true,
                isFuture: false,
                palette: palette
            )
            DayCircleView(
                label: "21",
                progress: 0,
                isCompleted: false,
                isToday: false,
                isScheduled: false,
                isFuture: false,
                palette: palette
            )
            DayCircleView(
                label: "22",
                progress: 0,
                isCompleted: false,
                isToday: false,
                isScheduled: true,
                isFuture: true,
                palette: palette
            )
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(palette.cardBackground)
        )
        .padding()
        .background(surface.canvas)
    }
}

#Preview("Светлая тема") {
    DayCirclePreviewGallery()
        .preferredColorScheme(.light)
}

#Preview("Тёмная тема") {
    DayCirclePreviewGallery()
        .preferredColorScheme(.dark)
}
