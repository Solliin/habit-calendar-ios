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

private struct LiquidGlassCapsuleModifier: ViewModifier {
    let colorScheme: ColorScheme

    func body(content: Content) -> some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let specularGradient = LinearGradient(
            colors: [
                surface.glassTopSpecular,
                surface.glassBorder,
                surface.divider
            ],
            startPoint: .top,
            endPoint: .bottom
        )

        content
            .background {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(
                        Capsule()
                            .fill(surface.glassFill)
                    )
                    .shadow(
                        color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.08),
                        radius: 18,
                        x: 0,
                        y: 8
                    )
            }
            .overlay(
                Capsule()
                    .stroke(specularGradient, lineWidth: 1)
            )
    }
}

private struct LiquidGlassCircleModifier: ViewModifier {
    let colorScheme: ColorScheme
    let useMaterial: Bool

    func body(content: Content) -> some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let specularGradient = LinearGradient(
            colors: [
                surface.glassTopSpecular,
                surface.glassBorder,
                surface.divider
            ],
            startPoint: .top,
            endPoint: .bottom
        )

        content
            .background {
                if useMaterial {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(
                            Circle()
                                .fill(surface.glassFill)
                        )
                        .shadow(
                            color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.08),
                            radius: 14,
                            x: 0,
                            y: 6
                        )
                } else {
                    Circle()
                        .fill(surface.surface.opacity(colorScheme == .dark ? 0.90 : 0.94))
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
                    .stroke(specularGradient, lineWidth: 1)
            )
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
                surface.glassTopSpecular,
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
                    .stroke(specularGradient, lineWidth: 1)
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
                    .stroke(borderGradient, lineWidth: 1)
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
