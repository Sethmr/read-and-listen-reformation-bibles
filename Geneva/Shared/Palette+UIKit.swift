import GenevaCore
import SwiftUI
import UIKit

extension RGBColor {
    nonisolated var uiColor: UIColor { UIColor(red: red, green: green, blue: blue, alpha: 1) }
    nonisolated var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: 1) }
}

extension Theme {
    /// The app sets its own colour scheme from the theme, never from the system setting.
    nonisolated var colorScheme: ColorScheme { isDark ? .dark : .light }
}

extension HighlightColor {
    /// The highlight's own colour at full strength, for the underline bar that marks a
    /// highlight when colour alone must not carry the meaning. The fills in `ThemePalette` are
    /// muted so text stays readable on them; these are at least 4:1 against the page of their
    /// theme (WCAG asks 3:1 of a graphic).
    nonisolated func markColor(isDark: Bool) -> UIColor {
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
        return RGBColor(hex: hex).uiColor
    }
}
