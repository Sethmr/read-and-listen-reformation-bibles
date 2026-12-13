import GenevaCore
import SwiftUI
import UIKit

// `GenevaCore.` in full: on a Mac, ApplicationServices has an `RGBColor` of its own.
extension GenevaCore.RGBColor {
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
        mark(isDark: isDark).uiColor
    }
}
