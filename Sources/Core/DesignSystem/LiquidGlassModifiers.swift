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

    var body: some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let topRimOpacity = isLifted
            ? (colorScheme == .dark ? 0.46 : 0.96)
            : (colorScheme == .dark ? 0.28 : 0.90)
        let bottomRimOpacity = isLifted
            ? (colorScheme == .dark ? 0.20 : 0.45)
            : (colorScheme == .dark ? 0.10 : 0.24)
        let baseFill: Color = colorScheme == .dark
            ? Color.white.opacity(isLifted ? 0.16 : 0.11)
            : Color.white.opacity(isLifted ? 0.86 : 0.72)

        let specularRim = LinearGradient(
            colors: [
                Color.white.opacity(topRimOpacity),
                surface.glassBorder,
                Color.white.opacity(bottomRimOpacity)
            ],
            startPoint: .top,
            endPoint: .bottom
        )

        Capsule()
            .fill(baseFill)
            .overlay {
                if let tint {
                    Capsule()
                        .fill(tint.opacity(colorScheme == .dark ? (isLifted ? 0.24 : 0.18) : (isLifted ? 0.18 : 0.13)))
                }
            }
            .overlay(
                Capsule()
                    .strokeBorder(specularRim, lineWidth: isLifted ? 1.25 : 1.0)
            )
            .shadow(
                color: Color.black.opacity(
                    colorScheme == .dark
                        ? (isLifted ? 0.42 : 0.26)
                        : (isLifted ? 0.14 : 0.08)
                ),
                radius: isLifted ? 12 : 7,
                x: 0,
                y: isLifted ? 5 : 2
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

/// Плавный сегментированный переключатель со скользящей стеклянной линзой.
@MainActor
struct LiquidGlassSegmentedControl<Option: Identifiable & Hashable>: View {
    let options: [Option]
    let selected: Option
    let titleForOption: KeyPath<Option, String>
    let colorScheme: ColorScheme
    let accessibilityLabelText: String?
    let onSelect: (Option) -> Void

    @Namespace private var selectionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        options: [Option],
        selected: Option,
        titleForOption: KeyPath<Option, String>,
        colorScheme: ColorScheme,
        accessibilityLabelText: String? = nil,
        onSelect: @escaping (Option) -> Void
    ) {
        self.options = options
        self.selected = selected
        self.titleForOption = titleForOption
        self.colorScheme = colorScheme
        self.accessibilityLabelText = accessibilityLabelText
        self.onSelect = onSelect
    }

    var body: some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)

        let control = HStack(spacing: 4) {
            ForEach(options) { option in
                let isSelected = selected == option

                Button {
                    guard selected != option else { return }
                    withAnimation(AppMotion.spring(reduceMotion: reduceMotion, response: 0.32, dampingFraction: 0.80)) {
                        onSelect(option)
                    }
                } label: {
                    Text(option[keyPath: titleForOption])
                        .font(.system(.caption, design: .rounded, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? surface.warmAccent : surface.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background {
                            if isSelected {
                                LiquidGlassSelectionLens(
                                    colorScheme: colorScheme,
                                    tint: surface.warmAccent
                                )
                                .matchedGeometryEffect(id: "selection", in: selectionNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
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
