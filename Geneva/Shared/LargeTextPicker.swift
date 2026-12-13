import SwiftUI

extension View {
    /// A picker in a form: a menu, or a row that opens its choices at the accessibility text sizes, where
    /// a menu's value was cut short ("Chos…days" at AX5).
    func largeTextPickerStyle() -> some View {
        modifier(LargeTextPickerStyle())
    }
}

private struct LargeTextPickerStyle: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            // The tests know this row by its identifier (docs/ACCESSIBILITY.md).
            content.pickerStyle(.navigationLink).accessibilityIdentifier("system-picker")
        } else {
            content.pickerStyle(.menu)
        }
    }
}
