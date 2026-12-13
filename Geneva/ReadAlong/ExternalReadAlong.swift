#if os(iOS) && !targetEnvironment(macCatalyst)
import AVFoundation
import GenevaCore
import SwiftUI
import UIKit

/// The read-along on a TV the iPhone or iPad is showing its screen on (AirPlay screen mirroring,
/// or a cable): while the phone plays the narration, the TV shows the chapter in large type with
/// the spoken word marked, following the voice. The phone stays the remote, with its own reader
/// and player bar, and says where the words are showing (docs/APPLE_PLATFORMS.md, "AirPlay").
///
/// A scene of the role `UIWindowSceneSessionRoleExternalDisplayNonInteractive` (Config/Info.plist):
/// with it connected, the system stops mirroring the phone and shows this window instead.
@MainActor @Observable
final class ExternalDisplay {
    static let shared = ExternalDisplay()

    /// The phone's model, set at launch: the scene is not SwiftUI's and cannot read the App's state.
    var model: AppModel?
    /// The other screen's name while the read-along is on it.
    private(set) var showingOn: String?

    fileprivate func connected() { showingOn = Self.displayName() }

    #if DEBUG
    /// `-genevaExternalPreview phone` (DebugLaunch): the line as it reads with a TV named.
    func previewConnected() { showingOn = "Living Room" }
    #endif
    fileprivate func disconnected() { showingOn = nil }

    /// The AirPlay receiver's own name ("Living Room") where the system gives one.
    private static func displayName() -> String {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        if let named = outputs.first(where: { $0.portType == .airPlay || $0.portType == .HDMI }) {
            return named.portName
        }
        return String(localized: "the other screen")
    }
}

final class ExternalDisplaySceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene, let model = ExternalDisplay.shared.model else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: ExternalReadAlongView().environment(model))
        window.isHidden = false
        self.window = window
        ExternalDisplay.shared.connected()
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        window = nil
        ExternalDisplay.shared.disconnected()
    }
}

/// The TV's page: the chapter the voice is in (else the place's), sized to the screen.
struct ExternalReadAlongView: View {
    @Environment(AppModel.self) private var model
    @State private var verses: [ReadAlongVerse] = []

    private var listening: ListeningModel { model.listening }
    private var chapter: ChapterRef { listening.currentVerse?.chapterRef ?? model.position.chapterRef }

    private var spoken: VerseRef? {
        guard listening.isActive, let verse = listening.currentVerse, verse.chapterRef == chapter else { return nil }
        return verse
    }

    var body: some View {
        let palette = model.settings.theme.palette
        GeometryReader { geometry in
            // About 15 lines on the screen: large enough to follow from a sofa.
            let size = max(geometry.size.height / 15.5, 28)
            ReadAlongPassage(chapter: chapter, verses: verses, heading: model.format(chapter),
                             title: model.chapter(chapter)?.title,
                             look: ReadAlongLook(palette: palette, font: model.settings.font, size: size,
                                                 increasedContrast: false),
                             spoken: spoken, word: spoken == nil ? nil : listening.currentWord,
                             startVerse: model.position.chapterRef == chapter ? model.position : nil,
                             anchorY: 0.3, maxTextWidth: geometry.size.width * 0.84)
                .padding(.horizontal, geometry.size.width * 0.04)
        }
        .background(palette.background.color.ignoresSafeArea())
        .preferredColorScheme(model.settings.theme.colorScheme)
        .task(id: VersesKey(chapter: chapter, modernLetters: model.settings.modernLetters)) {
            verses = model.readAlongVerses(chapter)
        }
    }

    private struct VersesKey: Hashable {
        var chapter: ChapterRef
        var modernLetters: Bool
    }
}

/// On the phone, while the read-along is on the other screen: "Showing on Living Room".
struct ExternalDisplayBadge: View {
    private var display = ExternalDisplay.shared

    var body: some View {
        #if DEBUG
        if DebugLaunch.externalPreview == "tv", let model = display.model {
            // -genevaExternalPreview tv: the TV's page over the whole app (DebugLaunch).
            ExternalReadAlongView().environment(model).ignoresSafeArea()
        }
        #endif
        if let name = display.showingOn {
            Label(String(localized: "Showing on \(name)"), systemImage: "tv")
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.thinMaterial, in: Capsule())
                // Below the top controls while they show, so it covers none of them.
                .padding(.top, display.model?.chromeVisible == true ? 62 : 2)
                .animation(.default, value: display.model?.chromeVisible)
                .accessibilityAddTraits(.isStaticText)
                .transition(.opacity)
        }
    }
}
#endif
