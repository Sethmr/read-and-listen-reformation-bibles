import Foundation

/// An sRGB colour with components 0...1.
public struct RGBColor: Sendable, Hashable, Codable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// From 0xRRGGBB.
    public init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    /// WCAG 2 relative luminance.
    public var relativeLuminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// This colour laid over `background` at `alpha` (0...1), as a translucent tint is drawn.
    public func over(_ background: RGBColor, alpha: Double) -> RGBColor {
        RGBColor(red: red * alpha + background.red * (1 - alpha),
                 green: green * alpha + background.green * (1 - alpha),
                 blue: blue * alpha + background.blue * (1 - alpha))
    }

    /// WCAG 2 contrast ratio between two colours, 1...21.
    public static func contrast(_ a: RGBColor, _ b: RGBColor) -> Double {
        let la = a.relativeLuminance, lb = b.relativeLuminance
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}

public enum HighlightColor: String, Codable, Sendable, CaseIterable, Identifiable {
    case yellow, green, blue, rose
    public var id: String { rawValue }
    public var displayName: String { phrase(rawValue.capitalized) }

    /// The colour at full strength, for the bar under a highlight when colour alone must not
    /// carry the meaning (Differentiate Without Colour, Increase Contrast) and the rim of its
    /// swatch. At least 3:1 against the page of every theme of its kind (dark or light), as WCAG
    /// asks of a graphic (MarkContrastTests).
    public func mark(isDark: Bool) -> RGBColor {
        let hex: UInt32 = switch (self, isDark) {
        case (.yellow, true): 0xE3C04A
        case (.green, true): 0x5FBF7A
        case (.blue, true): 0x6BA6F0
        case (.rose, true): 0xE77A9B
        case (.yellow, false): 0x8A6A00
        case (.green, false): 0x2E7D46
        case (.blue, false): 0x2F6DB5
        case (.rose, false): 0xB5446A
        }
        return RGBColor(hex: hex)
    }
}

/// How strongly the accent is laid over the page (or a highlight) for each mark the reader
/// draws behind text. Shared by the reader and `MarkContrastTests`, which hold every one of them
/// to 4.5:1 for the text on top, in every theme, over every highlight.
public enum AccentTint {
    /// The verse being read aloud.
    public static let verse = 0.08
    /// The word being read aloud, over the verse tint.
    public static func word(isDark: Bool) -> Double { isDark ? 0.25 : 0.32 }
    /// The verse whose menu is open.
    public static let selection = 0.18
    /// The verse a jump landed on, for a moment. Lighter in the dark themes, where 0.32 over a
    /// yellow highlight took the Black theme's text just under 4.5:1.
    public static func jump(isDark: Bool) -> Double { isDark ? 0.26 : 0.32 }
}

/// The colours of one theme. Highlights are background fills behind verse text.
public struct ThemePalette: Sendable, Hashable {
    public let background: RGBColor
    public let text: RGBColor
    /// Verse numbers, footers: about 55-65 percent of the text colour, at least 4.5:1.
    public let secondary: RGBColor
    /// Secondary for Increase Contrast, at least 7:1.
    public let secondaryHighContrast: RGBColor
    /// Note markers, the current selection, the active control. At least 4.5:1 on the
    /// background and on every highlight fill, since markers sit inside highlighted verses.
    public let accent: RGBColor
    /// The gutter between pages and hairline rules.
    public let rule: RGBColor
    public let highlights: [HighlightColor: RGBColor]

    public func highlight(_ color: HighlightColor) -> RGBColor { highlights[color]! }

    public func secondary(increasedContrast: Bool) -> RGBColor {
        increasedContrast ? secondaryHighContrast : secondary
    }

    public static func palette(for theme: Theme) -> ThemePalette {
        switch theme {
        case .night: night
        case .black: black
        case .paper: paper
        }
    }

    public static let night = ThemePalette(
        background: RGBColor(hex: 0x101012),
        text: RGBColor(hex: 0xDAD5CA),
        secondary: RGBColor(hex: 0x85827D),
        secondaryHighContrast: RGBColor(hex: 0xB2AEA5),
        accent: RGBColor(hex: 0xC9A45C),
        rule: RGBColor(hex: 0x2A2A2E),
        highlights: [.yellow: RGBColor(hex: 0x3B3420), .green: RGBColor(hex: 0x22352A),
                     .blue: RGBColor(hex: 0x1F2C40), .rose: RGBColor(hex: 0x3D2430)])

    public static let black = ThemePalette(
        background: RGBColor(hex: 0x000000),
        text: RGBColor(hex: 0xC8C3B8),
        secondary: RGBColor(hex: 0x7C7972),
        secondaryHighContrast: RGBColor(hex: 0xA4A097),
        accent: RGBColor(hex: 0xC9A45C),
        rule: RGBColor(hex: 0x242424),
        highlights: [.yellow: RGBColor(hex: 0x2E2814), .green: RGBColor(hex: 0x16291D),
                     .blue: RGBColor(hex: 0x132036), .rose: RGBColor(hex: 0x311826)])

    public static let paper = ThemePalette(
        background: RGBColor(hex: 0xF4EFE4),
        text: RGBColor(hex: 0x1E1B16),
        secondary: RGBColor(hex: 0x69655E),
        secondaryHighContrast: RGBColor(hex: 0x403D37),
        accent: RGBColor(hex: 0x6E4F12),
        rule: RGBColor(hex: 0xDCD3C0),
        highlights: [.yellow: RGBColor(hex: 0xEFD77A), .green: RGBColor(hex: 0xC2DFB4),
                     .blue: RGBColor(hex: 0xBDD3EE), .rose: RGBColor(hex: 0xEDC3CB)])
}
