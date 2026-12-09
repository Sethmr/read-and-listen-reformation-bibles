import SwiftUI

// The surface of the controls laid over the page (the top and bottom bars, the first-run hint
// and the player bar). On iOS 26 and later it is Liquid Glass, exactly as before this file
// existed. iOS 17 and 18 have no glass; there the same shapes are filled with the system's
// material and given a hairline edge and a soft shadow, so the bars read as floating over a
// dark page or a paper one alike.

extension View {
    /// Liquid Glass in `shape` (iOS 26 and later), or the material surface before it.
    /// `interactive` asks for the glass that answers a touch; the older surface has no such
    /// state, and the buttons on it dim while pressed as plain buttons do.
    @ViewBuilder
    func chromeGlass(in shape: some Shape, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *), !ChromeGlass.showsOlderSurface {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            modifier(OlderChromeSurface(shape: shape))
        }
    }
}

/// Groups glass surfaces so they are drawn together (iOS 26 and later). Before iOS 26 there is
/// nothing to group, and the content is shown as it is.
struct ChromeGlassContainer<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26.0, *), !ChromeGlass.showsOlderSurface {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

enum ChromeGlass {
    /// Always false in a store build. A debug build launched with `-genevaOlderChrome 1`
    /// shows the iOS 17 and 18 surface on any system, so it can be checked without an old
    /// simulator.
    static var showsOlderSurface: Bool {
        #if DEBUG
        DebugLaunch.olderChrome
        #else
        false
        #endif
    }
}

/// The controls' surface on iOS 17 and 18.
private struct OlderChromeSurface<S: Shape>: ViewModifier {
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    let shape: S

    func body(content: Content) -> some View {
        content
            .background {
                shape
                    .fill(.regularMaterial)
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.12), radius: 8, y: 2)
            }
            .overlay {
                shape
                    .stroke(.primary.opacity(colorScheme == .dark ? 0.14 : 0.08), lineWidth: 1 / max(displayScale, 1))
                    .allowsHitTesting(false)
            }
    }
}
