import SwiftUI

/// Тёплый рассеянный фон в эстетике iOS 26/27 Liquid Glass × Warm Soft Minimalism.
@MainActor
struct WarmAmbientBackground: View {
    let colorScheme: ColorScheme
    let tint: Color?

    init(colorScheme: ColorScheme, tint: Color? = nil) {
        self.colorScheme = colorScheme
        self.tint = tint
    }

    var body: some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let glowColor = tint ?? surface.ambientGlow

        ZStack {
            surface.canvas

            RadialGradient(
                colors: [
                    glowColor.opacity(colorScheme == .dark ? 0.42 : 0.72),
                    surface.canvas.opacity(0.0)
                ],
                center: UnitPoint(x: 0.16, y: 0.08),
                startRadius: 10,
                endRadius: 420
            )
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

private enum LiquidGlassOptics {
    static func sheenGradient(colorScheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: colorScheme == .dark
                ? [
                    Color.white.opacity(0.16),
                    Color.white.opacity(0.02),
                    Color.white.opacity(0.08)
                ]
                : [
                    Color.white.opacity(0.46),
                    Color.white.opacity(0.06),
                    Color.white.opacity(0.20)
                ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func specularGradient(surface: AppSurfacePalette) -> LinearGradient {
        LinearGradient(
            colors: [
                surface.glassTopSpecular,
                surface.glassBorder,
                surface.divider
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func outerHairline(colorScheme: ColorScheme) -> Color {
        Color.black.opacity(colorScheme == .dark ? 0.30 : 0.06)
    }
}

private struct LiquidGlassCapsuleModifier: ViewModifier {
    let colorScheme: ColorScheme

    func body(content: Content) -> some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let sheen = LiquidGlassOptics.sheenGradient(colorScheme: colorScheme)
        let specular = LiquidGlassOptics.specularGradient(surface: surface)
        let hairline = LiquidGlassOptics.outerHairline(colorScheme: colorScheme)

        content
            .background {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(
                        Capsule()
                            .fill(surface.glassFill)
                    )
                    .overlay(
                        Capsule()
                            .fill(sheen)
                    )
                    .shadow(
                        color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.12),
                        radius: 20,
                        x: 0,
                        y: 10
                    )
            }
            .overlay(
                Capsule()
                    .strokeBorder(specular, lineWidth: 1.25)
            )
            .overlay(
                Capsule()
                    .stroke(hairline, lineWidth: 0.5)
            )
    }
}

private struct LiquidGlassCircleModifier: ViewModifier {
    let colorScheme: ColorScheme
    let useMaterial: Bool

    func body(content: Content) -> some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let sheen = LiquidGlassOptics.sheenGradient(colorScheme: colorScheme)
        let specular = LiquidGlassOptics.specularGradient(surface: surface)
        let hairline = LiquidGlassOptics.outerHairline(colorScheme: colorScheme)

        content
            .background {
                if useMaterial {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(
                            Circle()
                                .fill(surface.glassFill)
                        )
                        .overlay(
                            Circle()
                                .fill(sheen)
                        )
                        .shadow(
                            color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.11),
                            radius: 14,
                            x: 0,
                            y: 6
                        )
                } else {
                    Circle()
                        .fill(surface.surface.opacity(colorScheme == .dark ? 0.88 : 0.90))
                        .overlay(
                            Circle()
                                .fill(surface.glassFill)
                        )
                        .shadow(
                            color: Color.black.opacity(colorScheme == .dark ? 0.26 : 0.06),
                            radius: 10,
                            x: 0,
                            y: 4
                        )
                }
            }
            .overlay(
                Circle()
                    .strokeBorder(specular, lineWidth: useMaterial ? 1.25 : 1.0)
            )
            .overlay {
                if useMaterial {
                    Circle()
                        .stroke(hairline, lineWidth: 0.5)
                }
            }
    }
}

private struct LiquidGlassRoundedModifier: ViewModifier {
    let cornerRadius: CGFloat
    let colorScheme: ColorScheme

    func body(content: Content) -> some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let sheen = LiquidGlassOptics.sheenGradient(colorScheme: colorScheme)
        let specular = LiquidGlassOptics.specularGradient(surface: surface)
        let hairline = LiquidGlassOptics.outerHairline(colorScheme: colorScheme)

        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(surface.glassFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(sheen)
                    )
                    .shadow(
                        color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.09),
                        radius: 16,
                        x: 0,
                        y: 7
                    )
            }
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(specular, lineWidth: 1.25)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(hairline, lineWidth: 0.5)
            )
    }
}

/// Светящаяся стеклянная линза активного выбора (таб-бар, фильтры, сегментированный переключатель).
@MainActor
struct LiquidGlassSelectionLens: View {
    let colorScheme: ColorScheme
    var tint: Color? = nil
    var isLifted: Bool = false
    var specularShift: CGFloat = 0

    var body: some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let clampedShift = min(1.0, max(-1.0, specularShift))
        let topRimOpacity = isLifted
            ? (colorScheme == .dark ? 0.50 : 0.98)
            : (colorScheme == .dark ? 0.30 : 0.92)
        let bottomRimOpacity = isLifted
            ? (colorScheme == .dark ? 0.22 : 0.48)
            : (colorScheme == .dark ? 0.12 : 0.26)
        let baseFill: Color = colorScheme == .dark
            ? Color.white.opacity(isLifted ? 0.18 : 0.12)
            : Color.white.opacity(isLifted ? 0.88 : 0.74)

        let highlightGlint = RadialGradient(
            colors: [
                Color.white.opacity(colorScheme == .dark ? (isLifted ? 0.24 : 0.12) : (isLifted ? 0.65 : 0.42)),
                Color.clear
            ],
            center: UnitPoint(x: 0.5 + clampedShift * 0.28, y: 0.15),
            startRadius: 2,
            endRadius: 56
        )

        let specularRim = LinearGradient(
            colors: [
                Color.white.opacity(topRimOpacity),
                surface.glassBorder,
                Color.white.opacity(bottomRimOpacity)
            ],
            startPoint: UnitPoint(x: 0.5 + clampedShift * 0.22, y: 0.0),
            endPoint: UnitPoint(x: 0.5 - clampedShift * 0.14, y: 1.0)
        )

        Capsule()
            .fill(baseFill)
            .overlay {
                if let tint {
                    Capsule()
                        .fill(tint.opacity(colorScheme == .dark ? (isLifted ? 0.26 : 0.18) : (isLifted ? 0.20 : 0.13)))
                }
            }
            .overlay(
                Capsule()
                    .fill(highlightGlint)
            )
            .overlay(
                Capsule()
                    .strokeBorder(specularRim, lineWidth: isLifted ? 1.35 : 1.0)
            )
            .shadow(
                color: Color.black.opacity(
                    colorScheme == .dark
                        ? (isLifted ? 0.44 : 0.26)
                        : (isLifted ? 0.16 : 0.08)
                ),
                radius: isLifted ? 14 : 7,
                x: clampedShift * (isLifted ? -2.0 : 0.0),
                y: isLifted ? 6 : 2
            )
    }
}

/// Тактильный стиль нажатия для стеклянных кнопок в духе iOS 26.
struct LiquidGlassPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        LiquidGlassPressBody(configuration: configuration)
    }

    private struct LiquidGlassPressBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shouldScale = AppMotion.shouldAnimate(reduceMotion: reduceMotion)
            configuration.label
                .scaleEffect(shouldScale && configuration.isPressed ? 0.93 : 1.0)
                .brightness(configuration.isPressed ? 0.03 : 0.0)
                .animation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.16), value: configuration.isPressed)
        }
    }
}

/// Упругий отклик нажатия на кружки календарных дней.
struct DayCirclePressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        DayCirclePressBody(configuration: configuration)
    }

    private struct DayCirclePressBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shouldScale = AppMotion.shouldAnimate(reduceMotion: reduceMotion)
            configuration.label
                .scaleEffect(shouldScale && configuration.isPressed ? 0.88 : 1.0)
                .animation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.14), value: configuration.isPressed)
        }
    }
}

/// Мягкое проседание карточки привычки при нажатии на шапку или сводку.
struct SubtleCardPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SubtleCardPressBody(configuration: configuration)
    }

    private struct SubtleCardPressBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shouldScale = AppMotion.shouldAnimate(reduceMotion: reduceMotion)
            configuration.label
                .scaleEffect(shouldScale && configuration.isPressed ? 0.982 : 1.0)
                .opacity(configuration.isPressed ? 0.88 : 1.0)
                .animation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.14), value: configuration.isPressed)
        }
    }
}

/// Тактильное сжатие для компактных степперов счётчика (`−` / `+`).
struct CompactControlPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CompactControlPressBody(configuration: configuration)
    }

    private struct CompactControlPressBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shouldScale = AppMotion.shouldAnimate(reduceMotion: reduceMotion)
            configuration.label
                .scaleEffect(shouldScale && configuration.isPressed ? 0.88 : 1.0)
                .opacity(configuration.isPressed ? 0.72 : 1.0)
                .animation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.12), value: configuration.isPressed)
        }
    }
}

/// Плавный интерактивный сегментированный переключатель со скользящей стеклянной линзой (тап + перетаскивание).
@MainActor
struct LiquidGlassSegmentedControl<Option: Identifiable & Hashable>: View {
    private enum DragAxisLock {
        case none
        case horizontal
        case vertical
    }

    let options: [Option]
    let selected: Option
    let titleForOption: KeyPath<Option, String>
    let colorScheme: ColorScheme
    let accentTint: Color?
    let controlHeight: CGFloat
    let accessibilityLabelText: String?
    let onHapticTick: (() -> Void)?
    let onSelect: (Option) -> Void

    @State private var dragCenterX: CGFloat?
    @State private var dragAnchorX: CGFloat?
    @State private var scrubbingOption: Option?
    @State private var isScrubbing = false
    @State private var axisLock: DragAxisLock = .none
    @State private var lastDragX: CGFloat?
    @State private var lensSpeed: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        options: [Option],
        selected: Option,
        titleForOption: KeyPath<Option, String>,
        colorScheme: ColorScheme,
        accentTint: Color? = nil,
        controlHeight: CGFloat = 34,
        accessibilityLabelText: String? = nil,
        onHapticTick: (() -> Void)? = nil,
        onSelect: @escaping (Option) -> Void
    ) {
        self.options = options
        self.selected = selected
        self.titleForOption = titleForOption
        self.colorScheme = colorScheme
        self.accentTint = accentTint
        self.controlHeight = controlHeight
        self.accessibilityLabelText = accessibilityLabelText
        self.onHapticTick = onHapticTick
        self.onSelect = onSelect
    }

    var body: some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let resolvedTint = accentTint ?? surface.warmAccent
        let count = max(1, options.count)
        let selectedIndex = options.firstIndex(of: selected) ?? 0
        let displayedOption = scrubbingOption ?? selected
        let shouldAnimate = AppMotion.shouldAnimate(reduceMotion: reduceMotion)

        let control = GeometryReader { proxy in
            let slotWidth = max(1, proxy.size.width / CGFloat(count))
            let restingCenterX = (CGFloat(selectedIndex) + 0.5) * slotWidth
            let minCenterX = slotWidth * 0.5
            let maxCenterX = max(minCenterX, proxy.size.width - slotWidth * 0.5)
            let clampedCenterX = min(max(dragCenterX ?? restingCenterX, minCenterX), maxCenterX)
            let normalizedShift = (clampedCenterX / max(1, proxy.size.width)) * 2 - 1
            let scaleX: CGFloat = (shouldAnimate && isScrubbing) ? (1.03 + 0.05 * lensSpeed) : 1.0
            let scaleY: CGFloat = (shouldAnimate && isScrubbing) ? (1.04 - 0.03 * lensSpeed) : 1.0

            ZStack(alignment: .leading) {
                LiquidGlassSelectionLens(
                    colorScheme: colorScheme,
                    tint: resolvedTint,
                    isLifted: isScrubbing,
                    specularShift: normalizedShift
                )
                .frame(width: slotWidth, height: proxy.size.height)
                .scaleEffect(x: scaleX, y: scaleY)
                .position(x: clampedCenterX, y: proxy.size.height * 0.5)
                .animation(
                    AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.16),
                    value: isScrubbing
                )

                HStack(spacing: 0) {
                    ForEach(options) { option in
                        let isHighlighted = displayedOption == option
                        Button {
                            guard !isScrubbing, selected != option else { return }
                            onHapticTick?()
                            withAnimation(AppMotion.spring(reduceMotion: reduceMotion, response: 0.32, dampingFraction: 0.78)) {
                                onSelect(option)
                            }
                        } label: {
                            Text(option[keyPath: titleForOption])
                                .font(.system(.caption, design: .rounded, weight: isHighlighted ? .bold : .medium))
                                .foregroundStyle(isHighlighted ? resolvedTint : surface.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(.horizontal, 6)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .animation(AppMotion.fastFade(reduceMotion: reduceMotion), value: isHighlighted)
                        .accessibilityAddTraits(selected == option ? .isSelected : [])
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .contentShape(Capsule())
            .simultaneousGesture(
                DragGesture(minimumDistance: 10, coordinateSpace: .local)
                    .onChanged { value in
                        guard !options.isEmpty else { return }
                        let dx = value.translation.width
                        let dy = value.translation.height

                        if axisLock == .none {
                            if abs(dy) > abs(dx) * 1.15 {
                                axisLock = .vertical
                                return
                            }
                            if abs(dx) > abs(dy) * 1.25 {
                                axisLock = .horizontal
                            } else {
                                return
                            }
                        }

                        guard axisLock == .horizontal else { return }

                        let startIndex = min(count - 1, max(0, Int(value.startLocation.x / slotWidth)))
                        let startedOnSelected = startIndex == selectedIndex

                        if !isScrubbing {
                            isScrubbing = true
                            scrubbingOption = selected
                            let initialCenter = startedOnSelected ? restingCenterX : value.startLocation.x
                            dragAnchorX = initialCenter
                            lastDragX = initialCenter
                        }

                        let rawCenter: CGFloat = startedOnSelected
                            ? ((dragAnchorX ?? restingCenterX) + dx)
                            : value.location.x
                        let clampedCenter = min(max(rawCenter, minCenterX), maxCenterX)

                        let delta = abs(clampedCenter - (lastDragX ?? clampedCenter))
                        let instantSpeed = min(1.0, delta / 14.0)
                        lensSpeed = lensSpeed * 0.6 + instantSpeed * 0.4
                        lastDragX = clampedCenter

                        if startedOnSelected || dragCenterX != nil {
                            dragCenterX = clampedCenter
                        } else {
                            withAnimation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.12)) {
                                dragCenterX = clampedCenter
                            }
                        }

                        let currentDisplayed = scrubbingOption ?? selected
                        let currentIndex = options.firstIndex(of: currentDisplayed) ?? selectedIndex
                        let deadband = slotWidth * 0.10
                        var nextIndex = currentIndex

                        if clampedCenter > CGFloat(currentIndex + 1) * slotWidth + deadband {
                            nextIndex = min(count - 1, Int(clampedCenter / slotWidth))
                        } else if clampedCenter < CGFloat(currentIndex) * slotWidth - deadband {
                            nextIndex = max(0, min(count - 1, Int(clampedCenter / slotWidth)))
                        }

                        if nextIndex != currentIndex {
                            scrubbingOption = options[nextIndex]
                            onHapticTick?()
                        }
                    }
                    .onEnded { _ in
                        let wasHorizontal = axisLock == .horizontal
                        axisLock = .none
                        guard !options.isEmpty, wasHorizontal else {
                            isScrubbing = false
                            dragCenterX = nil
                            dragAnchorX = nil
                            scrubbingOption = nil
                            lastDragX = nil
                            lensSpeed = 0
                            return
                        }

                        let clampedCenter = min(max(dragCenterX ?? restingCenterX, minCenterX), maxCenterX)
                        let targetIndex = min(count - 1, max(0, Int(clampedCenter / slotWidth)))
                        let targetOption = options[targetIndex]
                        let currentDisplayed = scrubbingOption ?? selected
                        if targetOption != currentDisplayed {
                            onHapticTick?()
                        }

                        withAnimation(AppMotion.spring(reduceMotion: reduceMotion, response: 0.32, dampingFraction: 0.78)) {
                            if targetOption != selected {
                                onSelect(targetOption)
                            }
                            dragCenterX = nil
                            dragAnchorX = nil
                            scrubbingOption = nil
                            isScrubbing = false
                            lastDragX = nil
                            lensSpeed = 0
                        }
                    }
            )
        }
        .frame(height: controlHeight)
        .padding(4)
        .liquidGlassCapsule(colorScheme: colorScheme)

        if let accessibilityLabelText {
            control
                .accessibilityElement(children: .contain)
                .accessibilityLabel(accessibilityLabelText)
        } else {
            control
        }
    }
}

private struct LiquidGlassCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?
    let colorScheme: ColorScheme

    func body(content: Content) -> some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let baseFill = surface.surface.opacity(colorScheme == .dark ? 0.90 : 0.94)
        let specularGradient = LinearGradient(
            colors: [
                surface.glassTopSpecular.opacity(colorScheme == .dark ? 0.72 : 0.90),
                surface.glassBorder,
                surface.divider
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        content
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(baseFill)
                        .shadow(
                            color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.045),
                            radius: 14,
                            x: 0,
                            y: 6
                        )
                    if let tint {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(tint)
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(specularGradient, lineWidth: 1)
            )
    }
}

private struct AIIridescentGlassCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    let colorScheme: ColorScheme

    func body(content: Content) -> some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let gradient = LinearGradient(
            colors: colorScheme == .dark
                ? [
                    Color(red: 0.24, green: 0.18, blue: 0.10).opacity(0.84),
                    Color(red: 0.14, green: 0.12, blue: 0.10).opacity(0.82),
                    Color(red: 0.18, green: 0.13, blue: 0.23).opacity(0.78)
                ]
                : [
                    Color(red: 1.00, green: 0.95, blue: 0.83).opacity(0.90),
                    Color(red: 1.00, green: 0.97, blue: 0.93).opacity(0.84),
                    Color(red: 0.96, green: 0.92, blue: 1.00).opacity(0.80)
                ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        let borderGradient = LinearGradient(
            colors: colorScheme == .dark
                ? [
                    surface.warmAccent.opacity(0.36),
                    surface.glassTopSpecular,
                    surface.divider
                ]
                : [
                    surface.glassTopSpecular,
                    surface.warmAccent.opacity(0.28),
                    surface.glassBorder
                ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(gradient)
                    )
                    .shadow(
                        color: surface.warmAccent.opacity(colorScheme == .dark ? 0.12 : 0.14),
                        radius: 16,
                        x: 0,
                        y: 7
                    )
            }
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(borderGradient, lineWidth: 1)
            )
    }
}

extension View {
    func liquidGlassCapsule(colorScheme: ColorScheme) -> some View {
        modifier(LiquidGlassCapsuleModifier(colorScheme: colorScheme))
    }

    func liquidGlassCircle(colorScheme: ColorScheme, useMaterial: Bool = true) -> some View {
        modifier(LiquidGlassCircleModifier(colorScheme: colorScheme, useMaterial: useMaterial))
    }

    func liquidGlassChrome(cornerRadius: CGFloat = 18, colorScheme: ColorScheme) -> some View {
        modifier(LiquidGlassRoundedModifier(cornerRadius: cornerRadius, colorScheme: colorScheme))
    }

    func liquidGlassCard(
        cornerRadius: CGFloat = 26,
        tint: Color? = nil,
        colorScheme: ColorScheme
    ) -> some View {
        modifier(
            LiquidGlassCardModifier(
                cornerRadius: cornerRadius,
                tint: tint,
                colorScheme: colorScheme
            )
        )
    }

    func aiIridescentGlassCard(
        cornerRadius: CGFloat = 26,
        colorScheme: ColorScheme
    ) -> some View {
        modifier(
            AIIridescentGlassCardModifier(
                cornerRadius: cornerRadius,
                colorScheme: colorScheme
            )
        )
    }
}
