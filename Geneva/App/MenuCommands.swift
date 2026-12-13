import GenevaCore
import Observation
import SwiftUI
import UIKit

/// The menu bar on a Mac (Mac Catalyst) and the keyboard shortcuts on an iPad with a keyboard
/// (hold ⌘ to see them): listening and going about the Bible without touching the page.
///
/// Plain keys (Space, ⌥ and an arrow) give way to text editing, so typing a space in Search or a
/// note never plays or pauses (UIKit's `wantsPriorityOverSystemBehavior` is false for them).
struct GenevaCommands: Commands {
    let model: AppModel?

    var body: some Commands {
        CommandMenu("Listen") {
            if let model {
                let listening = model.listening
                Button(listening.isPlaying ? "Pause" : "Play") { MenuRequests.shared.playOrPause() }
                    .keyboardShortcut(.space, modifiers: [])
                    .disabled(!listening.isAvailable)
                Divider()
                Button("Previous Verse") { listening.skipVerse(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.option])
                    .disabled(!listening.isActive)
                Button("Next Verse") { listening.skipVerse(1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.option])
                    .disabled(!listening.isActive)
                Button("Previous Chapter") { listening.previousChapter() }
                    .keyboardShortcut(.leftArrow, modifiers: [.option, .command])
                    .disabled(!listening.isActive)
                Button("Next Chapter") { listening.nextChapter() }
                    .keyboardShortcut(.rightArrow, modifiers: [.option, .command])
                    .disabled(!listening.isActive || !listening.canGoToNext)
                Divider()
                Button("Faster") { step(listening, by: 1) }
                    .keyboardShortcut(.upArrow, modifiers: [.option, .command])
                    .disabled(listening.rate >= ListeningModel.rates.last!)
                Button("Slower") { step(listening, by: -1) }
                    .keyboardShortcut(.downArrow, modifiers: [.option, .command])
                    .disabled(listening.rate <= ListeningModel.rates.first!)
                Button("Normal Speed") { listening.setRate(1) }
                    .keyboardShortcut("0", modifiers: [.option, .command])
                    .disabled(listening.rate == 1)
                Divider()
                Button("Back to the Reading") { listening.returnToReading() }
                    .keyboardShortcut("r", modifiers: [.option, .command])
                    .disabled(!listening.isActive || listening.following)
                Button("Stop Listening") { listening.stop() }
                    .keyboardShortcut(".", modifiers: [.command])
                    .disabled(!listening.isActive)
            }
        }
        CommandMenu("Go") {
            if let model {
                Button("Books…") { MenuRequests.shared.open(.library) }
                    .keyboardShortcut("l", modifiers: [.command])
                Button("Search…") { MenuRequests.shared.open(.search) }
                    .keyboardShortcut("f", modifiers: [.command])
                Button("Saved…") { MenuRequests.shared.open(.saved) }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
                if !model.readingPlans.isEmpty {
                    Button("Reading Plans…") { MenuRequests.shared.open(.plans) }
                        .keyboardShortcut("p", modifiers: [.command, .shift])
                }
                Divider()
                Button("Previous Chapter") {
                    if let previous = model.store.previousChapter(before: model.position.chapterRef) { model.go(to: previous) }
                }
                .keyboardShortcut("[", modifiers: [.command])
                .disabled(model.store.previousChapter(before: model.position.chapterRef) == nil)
                Button("Next Chapter") {
                    if let next = model.store.nextChapter(after: model.position.chapterRef) { model.go(to: next) }
                }
                .keyboardShortcut("]", modifiers: [.command])
                .disabled(model.store.nextChapter(after: model.position.chapterRef) == nil)
                Button("Back") { model.goBack() }
                    .keyboardShortcut("[", modifiers: [.command, .shift])
                    .disabled(!model.canGoBack)
            }
        }
        CommandGroup(replacing: .appSettings) {
            Button("Reading Settings…") { MenuRequests.shared.open(.settings) }
                .keyboardShortcut(",", modifiers: [.command])
                .disabled(model == nil)
        }
    }

    private func step(_ listening: ListeningModel, by delta: Int) {
        let rates = ListeningModel.rates
        let at = rates.firstIndex(of: listening.rate) ?? rates.firstIndex(of: 1)!
        listening.setRate(rates[min(max(at + delta, 0), rates.count - 1)])
    }
}

/// What a menu asks the reader's screen to do: open one of the control sheets, or play and
/// pause as the Listen button does (from the first word on the page). `RootView` acts on it.
@MainActor @Observable
final class MenuRequests {
    static let shared = MenuRequests()

    private(set) var route: ChromeRoute?
    /// Bumped for every request, so asking twice for the same sheet still opens it.
    private(set) var routeToken = 0
    private(set) var playToken = 0

    func open(_ route: ChromeRoute) {
        self.route = route
        routeToken += 1
    }

    func playOrPause() {
        playToken += 1
    }
}

#if targetEnvironment(macCatalyst)
/// The Mac window: a size the two-page spread fits in, and no smaller than a page can be read at.
enum MacWindow {
    static func configure() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.sizeRestrictions?.minimumSize = CGSize(width: 640, height: 560)
            scene.titlebar?.toolbarStyle = .unified
        }
    }
}
#endif
