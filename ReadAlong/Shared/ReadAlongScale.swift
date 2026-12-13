import GenevaCore
import SwiftUI
import UIKit

// Larger Text on Apple TV (Seth, 2026-12-10: "make it work"). tvOS has no system text size, so
// the read-along's own Text size (Home, or the reader's bar) is the setting: it sizes the reading
// text (48 to 96 points) and, from Larger up, every other screen's text with it: Home, the book
// and chapter pickers, the reader's bar and status, the download card. At Medium and Large (the
// default) nothing outside the reader changes. Apple Vision Pro keeps a scale of 1: there the
// reading text follows the system's text size instead (`DynamicTypeSize.readAlongScale`).

extension ReadAlongTextSize {
    /// How much every screen's text grows on Apple TV: 1 at Medium and Large, 1.5 at Larger, 2
    /// at Largest (twice the default, Apple's Larger Text criterion). 1 on other devices.
    var interfaceScale: CGFloat {
        #if os(tvOS)
        switch self {
        case .medium, .large: 1
        case .larger: 1.5
        case .largest: 2
        }
        #else
        1
        #endif
    }
}

extension Font {
    /// A system text style at the read-along's scale: the style itself at 1, so the default
    /// look is the system's; above 1, the style's size on this device times the scale, in the
    /// style's usual weight unless another is given.
    static func readAlong(_ style: Font.TextStyle, scale: CGFloat, weight: Font.Weight? = nil) -> Font {
        guard scale != 1 else {
            let font = Font.system(style)
            return weight.map { font.weight($0) } ?? font
        }
        let points = UIFont.preferredFont(forTextStyle: style.uiKit).pointSize * scale
        return .system(size: points, weight: weight ?? (style == .headline ? .semibold : .regular))
    }
}

private extension Font.TextStyle {
    var uiKit: UIFont.TextStyle {
        switch self {
        case .largeTitle:
            #if os(tvOS)
            .title1
            #else
            .largeTitle
            #endif
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}

extension View {
    /// The scaled text style above 1; nothing at 1, so a control keeps the system's own font.
    @ViewBuilder
    func readAlongFont(_ style: Font.TextStyle, scale: CGFloat, weight: Font.Weight? = nil) -> some View {
        if scale == 1 {
            self
        } else {
            font(.readAlong(style, scale: scale, weight: weight))
        }
    }
}
