import Observation
import SwiftUI

extension PeachRGB {
    var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue)
    }
}

extension PeachAccentPalette {
    var color: Color { rgb.swiftUIColor }
    var softColor: Color { softRGB.swiftUIColor }
    var deepColor: Color { deepRGB.swiftUIColor }
    var onAccent: Color { usesDarkForeground ? Color(red: 0.08, green: 0.045, blue: 0.04) : .white }
}

/// Shared observable store so any view reading `PeachTheme.coral` updates immediately
/// when the user picks a new accent color in Account settings.
@MainActor
@Observable
final class PeachThemeStore {
    static let shared = PeachThemeStore()
    var palette: PeachAccentPalette = .default
}

@MainActor
enum PeachTheme {
    static let background = Color(red: 0.055, green: 0.052, blue: 0.05)
    static let surface = Color(red: 0.095, green: 0.09, blue: 0.085)
    static let field = Color(red: 0.12, green: 0.115, blue: 0.11)
    static var palette: PeachAccentPalette { PeachThemeStore.shared.palette }
    static var coral: Color { PeachThemeStore.shared.palette.color }
    static var coralSoft: Color { PeachThemeStore.shared.palette.softColor }
    static var coralDeep: Color { PeachThemeStore.shared.palette.deepColor }
    static var onCoral: Color { PeachThemeStore.shared.palette.onAccent }
    static let amber = Color(red: 0.98, green: 0.72, blue: 0.42)
    static let line = Color.white.opacity(0.08)
}
