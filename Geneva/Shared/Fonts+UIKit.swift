import GenevaCore
import SwiftUI
import UIKit

extension FontChoice {
    /// Largest point size Dynamic Type may scale the reading text to.
    nonisolated static let maximumPointSize: CGFloat = 72

    /// The reading font at `size` points (the setting), scaled by Dynamic Type for the given
    /// traits, and one weight heavier when Bold Text is on.
    nonisolated func uiFont(size: CGFloat, weight: UIFont.Weight = .regular,
                            traitCollection: UITraitCollection? = nil) -> UIFont {
        var weight = weight
        if traitCollection?.legibilityWeight == .bold, weight.rawValue < UIFont.Weight.semibold.rawValue {
            weight = .semibold
        }
        return UIFontMetrics(forTextStyle: .body).scaledFont(
            for: unscaledFont(size: size, weight: weight),
            maximumPointSize: Self.maximumPointSize,
            compatibleWith: traitCollection)
    }

    /// The face at exactly `size` points, before Dynamic Type.
    nonisolated func unscaledFont(size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        let system = UIFont.systemFont(ofSize: size, weight: weight)
        let newYork = system.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? system
        switch self {
        case .sanFrancisco:
            return system
        case .newYork:
            return newYork
        case .iowan, .charter, .palatino, .georgia:
            guard let family = familyName, !UIFont.fontNames(forFamilyName: family).isEmpty else { return newYork }
            let descriptor = UIFontDescriptor(fontAttributes: [.family: family])
                .addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: weight]])
            return UIFont(descriptor: descriptor, size: size)
        }
    }

    /// SwiftUI font for the same face. Pass `@Environment(\.dynamicTypeSize)` so it scales.
    nonisolated func font(size: CGFloat, weight: UIFont.Weight = .regular, dynamicTypeSize: DynamicTypeSize) -> Font {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        return Font(uiFont(size: size, weight: weight, traitCollection: traits) as CTFont)
    }
}
