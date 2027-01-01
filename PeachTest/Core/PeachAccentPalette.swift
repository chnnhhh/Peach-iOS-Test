import Foundation

struct PeachRGB: Hashable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    /// Relative luminance (sRGB approximation) used for foreground contrast.
    var luminance: Double {
        0.2126 * red + 0.7152 * green + 0.0722 * blue
    }

    func mixed(toward target: PeachRGB, amount: Double) -> PeachRGB {
        let t = min(max(amount, 0), 1)
        return PeachRGB(
            red: red + (target.red - red) * t,
            green: green + (target.green - green) * t,
            blue: blue + (target.blue - blue) * t
        )
    }

    func scaled(by factor: Double) -> PeachRGB {
        PeachRGB(
            red: min(max(red * factor, 0), 1),
            green: min(max(green * factor, 0), 1),
            blue: min(max(blue * factor, 0), 1)
        )
    }

    static let white = PeachRGB(red: 1, green: 1, blue: 1)
}

/// Curated dark-mode accent palettes selectable in Account settings.
struct PeachAccentPalette: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let rgb: PeachRGB
    /// Optional explicit deep tone for progress fill (e.g. monochrome pearl).
    let customDeepRGB: PeachRGB?

    init(id: String, name: String, hex: UInt32, customDeepHex: UInt32? = nil) {
        self.id = id
        self.name = name
        self.rgb = Self.rgbFromHex(hex)
        self.customDeepRGB = customDeepHex.map(Self.rgbFromHex)
    }

    init(id: String, name: String, red: Double, green: Double, blue: Double) {
        self.id = id
        self.name = name
        self.rgb = PeachRGB(red: red, green: green, blue: blue)
        self.customDeepRGB = nil
    }

    /// Lighter frosted tone used as the unfilled portion of the play progress capsule.
    var softRGB: PeachRGB {
        rgb.mixed(toward: .white, amount: 0.44)
    }

    /// Richer tone used as the filled progress bar inside the play capsule.
    var deepRGB: PeachRGB {
        customDeepRGB ?? rgb.scaled(by: 0.9)
    }

    /// All 20 dark-mode presets are calibrated for crisp dark text on filled controls.
    var usesDarkForeground: Bool {
        rgb.luminance >= 0.18
    }

    static let defaultID = "coral"

    static let `default` = presets[0]

    static let presets: [PeachAccentPalette] = [
        PeachAccentPalette(id: "coral", name: "蜜桃珊瑚", red: 0.965, green: 0.478, blue: 0.420),
        PeachAccentPalette(id: "tangerine", name: "落日橘", hex: 0xF9844A),
        PeachAccentPalette(id: "amber", name: "琥珀暖金", hex: 0xF7B249),
        PeachAccentPalette(id: "champagne", name: "香槟金", hex: 0xE6C98F),
        PeachAccentPalette(id: "lemon", name: "柠檬黄", hex: 0xF2D45C),
        PeachAccentPalette(id: "lime", name: "青柠绿", hex: 0xA3E635),
        PeachAccentPalette(id: "emerald", name: "翡翠绿", hex: 0x34D399),
        PeachAccentPalette(id: "mint", name: "薄荷青", hex: 0x5EEAD4),
        PeachAccentPalette(id: "teal", name: "松石青", hex: 0x2DD4BF),
        PeachAccentPalette(id: "cyan", name: "冰川蓝", hex: 0x38BDF8),
        PeachAccentPalette(id: "azure", name: "晴空蓝", hex: 0x60A5FA),
        PeachAccentPalette(id: "cobalt", name: "钴蓝", hex: 0x6B8CFF),
        PeachAccentPalette(id: "indigo", name: "星夜靛", hex: 0x818CF8),
        PeachAccentPalette(id: "violet", name: "电光紫", hex: 0xA78BFA),
        PeachAccentPalette(id: "orchid", name: "兰花紫", hex: 0xC084FC),
        PeachAccentPalette(id: "magenta", name: "霓虹洋红", hex: 0xE879F9),
        PeachAccentPalette(id: "rose", name: "樱花粉", hex: 0xFB7185),
        PeachAccentPalette(id: "crimson", name: "绯红", hex: 0xF45B69),
        PeachAccentPalette(id: "terracotta", name: "赤陶红", hex: 0xE07A5F),
        PeachAccentPalette(id: "pearl", name: "月光银", hex: 0xE5E7EB, customDeepHex: 0xB6BCC8)
    ]

    static func resolve(_ id: String?) -> PeachAccentPalette {
        guard let id else { return .default }
        return presets.first(where: { $0.id == id }) ?? .default
    }

    private static func rgbFromHex(_ hex: UInt32) -> PeachRGB {
        PeachRGB(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0
        )
    }
}
