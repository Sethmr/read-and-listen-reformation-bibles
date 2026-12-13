import Testing
@testable import GenevaCore

/// WCAG 2 contrast of what the reader lays over its text (docs/ACCESSIBILITY.md, "Contrast"):
/// text under each accent mark, on the page and over every highlight, at 4.5:1 (AA); the bar
/// that marks a highlight without colour at 3:1. `ContrastTests` (StateTests.swift) holds the
/// page, the secondary colour, the accent and text on each highlight.
@Suite struct MarkContrastTests {
    static let aa = 4.5
    static let graphic = 3.0

    /// Text under each accent mark (the verse and word being read, the verse menu's verse, the
    /// verse a jump landed on), on the plain page and over every highlight.
    @Test(arguments: Theme.allCases)
    func textUnderTheMarks(_ theme: Theme) {
        let p = theme.palette
        let grounds = [("page", p.background)] + HighlightColor.allCases.map { ($0.rawValue, p.highlight($0)) }
        for (name, ground) in grounds {
            let verse = p.accent.over(ground, alpha: AccentTint.verse)
            let marks = [
                ("verse being read", verse),
                ("word being read", p.accent.over(verse, alpha: AccentTint.word(isDark: theme.isDark))),
                ("selected verse", p.accent.over(ground, alpha: AccentTint.selection)),
                ("jump", p.accent.over(ground, alpha: AccentTint.jump(isDark: theme.isDark))),
            ]
            for (mark, colour) in marks {
                let ratio = RGBColor.contrast(p.text, colour)
                #expect(ratio >= Self.aa, "\(theme), \(mark) on \(name): \(ratio)")
            }
        }
    }

    /// With Differentiate Without Colour or Increase Contrast a highlight carries a bar in its
    /// colour at full strength: a graphic that carries meaning, so 3:1 against the page.
    @Test(arguments: Theme.allCases, HighlightColor.allCases)
    func highlightBar(_ theme: Theme, _ colour: HighlightColor) {
        let p = theme.palette
        let bar = colour.mark(isDark: theme.isDark)
        #expect(RGBColor.contrast(bar, p.background) >= Self.graphic, "\(theme) \(colour)")
    }

    /// A tint laid over a colour.
    @Test func blending() {
        let black = RGBColor(hex: 0x000000), white = RGBColor(hex: 0xFFFFFF)
        let half = white.over(black, alpha: 0.5)
        #expect(abs(half.red - 0.5) < 0.0001 && abs(half.blue - 0.5) < 0.0001)
        #expect(white.over(black, alpha: 1) == white)
        #expect(white.over(black, alpha: 0) == black)
    }
}
