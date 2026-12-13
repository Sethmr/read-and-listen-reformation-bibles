import SwiftUI

extension View {
    /// The sheets that open at half height and can be pulled up to full height.
    func halfSheetDetents() -> some View {
        presentationDetents(Self.halfSheetSizes)
    }

    static var halfSheetSizes: Set<PresentationDetent> {
        #if DEBUG
        if DebugLaunch.tallSheets { return [.large] }
        #endif
        return [.medium, .large]
    }
}
