#if os(visionOS)
import GenevaCore
import SwiftUI

/// The read-along's controls on Apple Vision Pro: a glass ornament below the window, looked at
/// and tapped, with the place read aloud named above the buttons.
struct VisionReadAlongControls: View {
    let chapter: ChapterRef
    let startVerse: VerseRef
    let move: (ChapterRef) -> Void

    @Environment(AppModel.self) private var model
    @Environment(ReadAlongRuntime.self) private var runtime
    @Environment(ReadAlongNavigation.self) private var navigation
    @AppStorage(ReadAlongPreferences.textSizeKey) private var textSize: ReadAlongTextSize = .large

    private var listening: ListeningModel { model.listening }
    private var pace: ReadAlongPace { ReadAlongPace(rate: listening.rate) }

    var body: some View {
        HStack(spacing: 14) {
            Button {
                navigation.path = []
            } label: {
                Label("Home", systemImage: "house")
            }
            Button {
                navigation.path = [.books, .chapters(chapter.book)]
            } label: {
                Label("Chapters", systemImage: "list.number")
            }
            Divider().frame(height: 36)
            Button {
                if let previous = model.store.previousChapter(before: chapter) { move(previous) }
            } label: {
                Label("Previous chapter", systemImage: "backward.end.fill")
            }
            Button { listening.skipVerse(-1) } label: {
                Label("Previous verse", systemImage: "backward.fill")
            }
            .disabled(!listening.isActive)
            Button {
                runtime.togglePlay(from: startVerse)
            } label: {
                Label(listening.isPlaying ? "Pause" : "Play", systemImage: listening.isPlaying ? "pause.fill" : "play.fill")
            }
            .controlSize(.extraLarge)
            Button { listening.skipVerse(1) } label: {
                Label("Next verse", systemImage: "forward.fill")
            }
            .disabled(!listening.isActive)
            Button {
                if let next = model.store.nextChapter(after: chapter) { move(next) }
            } label: {
                Label("Next chapter", systemImage: "forward.end.fill")
            }
            Divider().frame(height: 36)
            Menu {
                Picker(selection: $textSize) {
                    ForEach(ReadAlongTextSize.allCases) { Text($0.displayName).tag($0) }
                } label: {
                    Text("Text size")
                }
            } label: {
                Label("Text size", systemImage: "textformat.size")
            }
            Menu {
                Picker(selection: Binding(get: { pace }, set: { listening.setRate($0.rawValue) })) {
                    ForEach(ReadAlongPace.allCases) { Text($0.displayName).tag($0) }
                } label: {
                    Text("Pace")
                }
            } label: {
                Label("Pace", systemImage: "speedometer")
            }
        }
        .labelStyle(.iconOnly)
        .buttonBorderShape(.circle)
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .glassBackgroundEffect()
    }
}
#endif
