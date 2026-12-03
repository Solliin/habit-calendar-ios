import SwiftUI

/// Режим оформления интерфейса приложения.
enum AppAppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    static let storageKey = "habit_calendar.appearance_mode"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system:
            return "Системная"
        case .light:
            return "Светлая"
        case .dark:
            return "Тёмная"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system:
            return nil
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }
}

/// Плотность отображения списка привычек.
enum HabitListDensity: String, CaseIterable, Identifiable, Sendable {
    case cards
    case compact

    static let storageKey = "habit_calendar.list_density"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cards:
            return "Карточки"
        case .compact:
            return "Компактный"
        }
    }
}

/// Базовые поверхности и текстовые токены приложения (Warm Cream / Warm Graphite).
struct AppSurfacePalette: Equatable, Sendable {
    let canvas: Color
    let surface: Color
    let secondarySurface: Color
    let primaryText: Color
    let secondaryText: Color
    let divider: Color
    let warmAccent: Color

    let ambientGlow: Color
    let glassFill: Color
    let glassTopSpecular: Color
    let glassBorder: Color

    static func resolve(colorScheme: ColorScheme) -> AppSurfacePalette {
        switch colorScheme {
        case .dark:
            return AppSurfacePalette(
                canvas: warmHexColor(0x141210),
                surface: warmHexColor(0x1E1B18),
                secondarySurface: warmHexColor(0x282420),
                primaryText: warmHexColor(0xF5F2EC),
                secondaryText: warmHexColor(0xA8A29E),
                divider: warmHexColor(0xF5F2EC, opacity: 0.08),
                warmAccent: warmHexColor(0xE8A849),
                ambientGlow: warmHexColor(0x2B2115),
                glassFill: Color(red: 0.13, green: 0.12, blue: 0.10).opacity(0.66),
                glassTopSpecular: Color(red: 1.0, green: 0.97, blue: 0.93).opacity(0.22),
                glassBorder: Color(red: 1.0, green: 0.97, blue: 0.93).opacity(0.13)
            )
        default:
            return AppSurfacePalette(
                canvas: warmHexColor(0xFBF9F5),
                surface: warmHexColor(0xFFFFFF),
                secondarySurface: warmHexColor(0xF3EFE8),
                primaryText: warmHexColor(0x1C1917),
                secondaryText: warmHexColor(0x78716C),
                divider: warmHexColor(0x1C1917, opacity: 0.06),
                warmAccent: warmHexColor(0xDF9424),
                ambientGlow: warmHexColor(0xFFF2D6),
                glassFill: Color.white.opacity(0.66),
                glassTopSpecular: Color.white.opacity(0.90),
                glassBorder: Color.white.opacity(0.78)
            )
        }
    }
}

/// Визуальная палитра карточки и детального экрана, привязанная к HabitThemeToken.
struct HabitPalette: Equatable, Sendable {
    let cardBackground: Color
    let detailBackground: Color
    let subCardBackground: Color
    let accent: Color
    let mutedCircle: Color

    /// Контрастный цвет текста и иконок поверх заполненного акцентного фона.
    var accentContrastForeground: Color { .white }

    static func resolve(
        _ token: HabitThemeToken,
        colorScheme: ColorScheme = .light
    ) -> HabitPalette {
        switch colorScheme {
        case .dark:
            return darkPalette(for: token)
        default:
            return lightPalette(for: token)
        }
    }

    private static func lightPalette(for token: HabitThemeToken) -> HabitPalette {
        switch token {
        case .amber:
            return HabitPalette(
                cardBackground: warmHexColor(0xFDF3DC),
                detailBackground: warmHexColor(0xFCF6E8),
                subCardBackground: warmHexColor(0xF7E6C1),
                accent: warmHexColor(0xDF9424),
                mutedCircle: warmHexColor(0xF3DFB4)
            )
        case .blue:
            return HabitPalette(
                cardBackground: warmHexColor(0xEAF3FF),
                detailBackground: warmHexColor(0xF2F7FF),
                subCardBackground: warmHexColor(0xD9E9FF),
                accent: warmHexColor(0x3D7EE6),
                mutedCircle: warmHexColor(0xD4E5FC)
            )
        case .violet:
            return HabitPalette(
                cardBackground: warmHexColor(0xF3ECFF),
                detailBackground: warmHexColor(0xF7F3FF),
                subCardBackground: warmHexColor(0xE6DAFC),
                accent: warmHexColor(0x7D56DB),
                mutedCircle: warmHexColor(0xE2D4FA)
            )
        case .mint:
            return HabitPalette(
                cardBackground: warmHexColor(0xE8F6EE),
                detailBackground: warmHexColor(0xF0FAF4),
                subCardBackground: warmHexColor(0xD3ECDD),
                accent: warmHexColor(0x2E9669),
                mutedCircle: warmHexColor(0xCDE8D8)
            )
        case .coral:
            return HabitPalette(
                cardBackground: warmHexColor(0xFFEEEB),
                detailBackground: warmHexColor(0xFFF4F2),
                subCardBackground: warmHexColor(0xFCDAD4),
                accent: warmHexColor(0xD95C52),
                mutedCircle: warmHexColor(0xFAD4CD)
            )
        case .indigo:
            return HabitPalette(
                cardBackground: warmHexColor(0xECEFFE),
                detailBackground: warmHexColor(0xF3F5FF),
                subCardBackground: warmHexColor(0xDBE1FC),
                accent: warmHexColor(0x5562D6),
                mutedCircle: warmHexColor(0xD6DCFA)
            )
        }
    }

    private static func darkPalette(for token: HabitThemeToken) -> HabitPalette {
        switch token {
        case .amber:
            return HabitPalette(
                cardBackground: warmHexColor(0x262017),
                detailBackground: warmHexColor(0x1A1610),
                subCardBackground: warmHexColor(0x32291D),
                accent: warmHexColor(0xE8A849),
                mutedCircle: warmHexColor(0x3A3022)
            )
        case .blue:
            return HabitPalette(
                cardBackground: warmHexColor(0x171F2A),
                detailBackground: warmHexColor(0x11161E),
                subCardBackground: warmHexColor(0x202B3A),
                accent: warmHexColor(0x5C9AE8),
                mutedCircle: warmHexColor(0x273446)
            )
        case .violet:
            return HabitPalette(
                cardBackground: warmHexColor(0x211A2B),
                detailBackground: warmHexColor(0x17121E),
                subCardBackground: warmHexColor(0x2C233A),
                accent: warmHexColor(0x9B7CE8),
                mutedCircle: warmHexColor(0x352A45)
            )
        case .mint:
            return HabitPalette(
                cardBackground: warmHexColor(0x16241E),
                detailBackground: warmHexColor(0x101A16),
                subCardBackground: warmHexColor(0x1E3229),
                accent: warmHexColor(0x43AD7F),
                mutedCircle: warmHexColor(0x263D33)
            )
        case .coral:
            return HabitPalette(
                cardBackground: warmHexColor(0x291B19),
                detailBackground: warmHexColor(0x1C1312),
                subCardBackground: warmHexColor(0x372421),
                accent: warmHexColor(0xE0746A),
                mutedCircle: warmHexColor(0x422B28)
            )
        case .indigo:
            return HabitPalette(
                cardBackground: warmHexColor(0x1A1D2C),
                detailBackground: warmHexColor(0x12141F),
                subCardBackground: warmHexColor(0x24283D),
                accent: warmHexColor(0x7883E6),
                mutedCircle: warmHexColor(0x2D324A)
            )
        }
    }
}

private func warmHexColor(_ hex: UInt32, opacity: Double = 1.0) -> Color {
    let red = Double((hex >> 16) & 0xFF) / 255.0
    let green = Double((hex >> 8) & 0xFF) / 255.0
    let blue = Double(hex & 0xFF) / 255.0
    return Color(red: red, green: green, blue: blue).opacity(opacity)
}
