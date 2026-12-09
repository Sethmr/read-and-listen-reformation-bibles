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
