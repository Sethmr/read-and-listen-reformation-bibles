import CoreText
import GenevaCore
import UIKit

/// The band a highlight, a tint or the read-along mark fills behind one line of text: about
/// the body face's ascender to its descender with a little even padding, rather than the whole
/// line height, so bands on neighbouring lines never touch.
struct TextBand: Equatable {
    /// From the band's top edge down to the text baseline.
    let aboveBaseline: CGFloat
    /// The same on every line, so the bands of one verse never differ in height.
    let height: CGFloat
    /// How far a band reaches past the first and last letter of its line.
    let sidePadding: CGFloat
    let cornerRadius: CGFloat
    /// The underline bar along the bottom of a highlight band, shown when colour alone must
    /// not carry the meaning (Differentiate Without Colour, Increase Contrast).
    let barHeight: CGFloat

    init(font: UIFont, em: CGFloat, lineHeight: CGFloat) {
        let padding = max(1, (em * 0.06).rounded())
        // Clear page left between the bands of two lines, whatever the face and the leading.
        let clearance = max(2, (em * 0.1).rounded())
        let natural = font.ascender - font.descender
        let height = max(1, min(natural + 2 * padding, lineHeight - clearance).rounded())
        self.height = height
        // Centred on the middle of ascender to descender, so the padding (or, in a tall face
        // set tight, the trim) is the same above and below.
        aboveBaseline = (font.ascender + font.descender) / 2 + height / 2
        // The verse number sits one narrow space before the text; the band stops short of it.
        let narrowSpace = ("\u{202F}" as NSString).size(withAttributes: [.font: font]).width
        sidePadding = min(2, max(1, narrowSpace - 1))
        cornerRadius = 3
        barHeight = max(1, min(max(2, (em * 0.11).rounded()), (height / 4).rounded(.down)))
    }
}

/// Fonts, colours and metrics for one typesetting pass, from the settings and the traits.
struct ReaderStyle {
    let settings: ReaderSettings
    let palette: ThemePalette
    let increasedContrast: Bool
    let traits: UITraitCollection
    let bodyFont: UIFont
    let footerFont: UIFont
    /// Where highlights, tints and the read-along mark sit behind a line of body text.
    let band: TextBand
    /// Changes exactly when typeset text must be rebuilt: the settings' layout key plus what the
    /// environment adds (Dynamic Type, Bold Text) and the colours baked into the text.
    let key: String

    init(settings: ReaderSettings, traits: UITraitCollection) {
        self.settings = settings
        self.traits = traits
        palette = settings.theme.palette
        increasedContrast = traits.accessibilityContrast == .high
        bodyFont = settings.font.uiFont(size: CGFloat(settings.fontSize), traitCollection: traits)
        footerFont = UIFontMetrics(forTextStyle: .footnote).scaledFont(
            for: settings.font.unscaledFont(size: 13), maximumPointSize: 22, compatibleWith: traits)
        key = [settings.layoutKey, traits.preferredContentSizeCategory.rawValue,
               String(traits.legibilityWeight.rawValue), settings.theme.rawValue, String(increasedContrast)]
            .joined(separator: "|")
        band = TextBand(font: bodyFont, em: bodyFont.pointSize,
                        lineHeight: (bodyFont.pointSize * CGFloat(settings.leading.multiple)).rounded())
    }

    /// The body size in points after Dynamic Type: the unit for margins and measure.
    var em: CGFloat { bodyFont.pointSize }
    /// Body line height: the leading setting times the font size (standard 3).
    var lineHeight: CGFloat { (em * CGFloat(settings.leading.multiple)).rounded() }

    var background: UIColor { palette.background.uiColor }
    var text: UIColor { palette.text.uiColor }
    var secondary: UIColor { palette.secondary(increasedContrast: increasedContrast).uiColor }
    var accent: UIColor { palette.accent.uiColor }
    var rule: UIColor { palette.rule.uiColor }
    var isDark: Bool { settings.theme.isDark }

    /// The reading face at `scale` times the body size, through the same Dynamic Type path.
    func font(scale: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        settings.font.uiFont(size: CGFloat(settings.fontSize) * scale, weight: weight, traitCollection: traits)
    }

    func italic(_ font: UIFont) -> UIFont {
        let traits = font.fontDescriptor.symbolicTraits.union(.traitItalic)
        guard let descriptor = font.fontDescriptor.withSymbolicTraits(traits) else { return font }
        return UIFont(descriptor: descriptor, size: font.pointSize)
    }

    /// All small caps (both cases), so a long name reads the same whatever case the data uses.
    func smallCaps(_ font: UIFont) -> UIFont {
        let features: [[UIFontDescriptor.FeatureKey: Int]] = [
            [.type: kLowerCaseType, .selector: kLowerCaseSmallCapsSelector],
            [.type: kUpperCaseType, .selector: kUpperCaseSmallCapsSelector],
        ]
        let descriptor = font.fontDescriptor.addingAttributes([.featureSettings: features])
        return UIFont(descriptor: descriptor, size: font.pointSize)
    }
}
