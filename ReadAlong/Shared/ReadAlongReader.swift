import GenevaCore
import SwiftUI
import UIKit

/// The text sizes and pace a large screen keeps, on this device only.
enum ReadAlongPreferences {
    static let textSizeKey = "readAlong.textSize"
}

/// A chapter read aloud with each word marked as it is spoken. Opens playing; the page follows
/// the voice into the next chapter and the next book.
struct ReadAlongReader: View {
    let chapter: ChapterRef

    @Environment(AppModel.self) private var model
    @Environment(ReadAlongRuntime.self) private var runtime
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.legibilityWeight) private var legibility
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(ReadAlongPreferences.textSizeKey) private var textSize: ReadAlongTextSize = .large
    @State private var shown: ChapterRef?
    @State private var verses: [ReadAlongVerse] = []
    @State private var versesKey: VersesKey?

    private struct VersesKey: Equatable {
        var chapter: ChapterRef
        var modernLetters: Bool
    }

    private var listening: ListeningModel { model.listening }

    /// The chapter on screen: the one the voice is in while a session is open, else the one chosen.
    private var current: ChapterRef { shown ?? chapter }

    private var spokenHere: VerseRef? {
        guard let verse = listening.currentVerse, verse.chapterRef == current else { return nil }
        return verse
    }

    private var startVerse: VerseRef {
        model.position.chapterRef == chapter ? model.position : model.store.firstVerse(of: chapter)
    }

    private var look: ReadAlongLook {
        #if os(tvOS)
        let points = textSize.televisionPoints
        #else
        // On Apple Vision Pro the reader's chosen size also follows the system's text size
        // (Settings > Accessibility > Display & Text Size), as the iPhone's reading text does.
        let points = textSize.visionPoints * Double(dynamicTypeSize.readAlongScale)
        #endif
        return ReadAlongLook(palette: model.settings.theme.palette, font: model.settings.font,
                             size: CGFloat(points), increasedContrast: contrast == .increased,
                             bold: legibility == .bold)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            model.settings.theme.palette.background.color.ignoresSafeArea()
            ReadAlongPassage(chapter: current, verses: verses, heading: model.format(current),
                             title: model.chapter(current)?.title, look: look,
                             spoken: spokenHere, word: spokenHere == nil ? nil : listening.currentWord,
                             startVerse: model.position.chapterRef == current ? model.position : nil,
                             anchorY: Self.anchorY, maxTextWidth: Self.maxTextWidth)
                .padding(.horizontal, Self.sideMargin)
            ReadAlongStatus()
                .padding(.bottom, Self.statusInset)
            #if os(tvOS)
            TVReadAlongControls(chapter: current, startVerse: firstVerseToPlay, move: move(to:))
            #endif
        }
        #if os(visionOS)
        .ornament(attachmentAnchor: .scene(.bottom), contentAlignment: .top) {
            VisionReadAlongControls(chapter: current, startVerse: firstVerseToPlay, move: move(to:))
        }
        #endif
        .toolbar(.hidden, for: .navigationBar)
        // VoiceOver's Magic Tap (two-finger double tap) plays and pauses, as on the iPhone.
        .accessibilityAction(.magicTap) { runtime.togglePlay(from: firstVerseToPlay) }
        .onAppear {
            loadVerses()
            let here = listening.isActive && listening.currentVerse?.chapterRef == chapter
            if !here {
                Task { await runtime.listen(from: startVerse) }
            } else if !listening.isPlaying, !listening.resume() {
                // Back to the chapter of a paused session (Play on Home): carry on where it stopped.
                Task { await runtime.listen(from: startVerse) }
            }
        }
        .onDisappear {
            runtime.cancelPendingStart()
            if listening.isPlaying { listening.pause() }
        }
        .onChange(of: listening.currentVerse?.chapterRef) { _, voice in
            // The voice moved on to the next chapter: so does the page.
            if let voice, listening.isActive, voice != current {
                shown = voice
                announce(voice)
            }
            loadVerses()
        }
        .onChange(of: model.settings.modernLetters) { loadVerses() }
    }

    /// The first verse a play press starts from when nothing is playing: the place, if it is in
    /// the chapter on screen, else the chapter's first verse.
    private var firstVerseToPlay: VerseRef {
        model.position.chapterRef == current ? model.position : model.store.firstVerse(of: current)
    }

    /// Another chapter from the controls: shown at once, and the voice starts there.
    private func move(to chapter: ChapterRef) {
        shown = chapter
        loadVerses()
        Task { await runtime.listen(from: model.store.firstVerse(of: chapter)) }
    }

    /// With VoiceOver on, the new chapter's name is said once, after anything VoiceOver is
    /// already saying; nothing else is said over the voice (Reading settings on the iPhone can
    /// turn this off, and the setting comes here with the others).
    private func announce(_ chapter: ChapterRef) {
        guard UIAccessibility.isVoiceOverRunning, model.settings.announceChapters else { return }
        UIAccessibility.post(notification: .announcement,
                             argument: NSAttributedString(string: model.format(chapter),
                                                          attributes: [.accessibilitySpeechQueueAnnouncement: true]))
    }

    private func loadVerses() {
        let key = VersesKey(chapter: current, modernLetters: model.settings.modernLetters)
        guard key != versesKey else { return }
        versesKey = key
        verses = model.readAlongVerses(current)
    }

    #if os(tvOS)
    static let anchorY: CGFloat = 0.3
    static let maxTextWidth: CGFloat = 1560
    static let sideMargin: CGFloat = 40
    static let statusInset: CGFloat = 330
    #else
    static let anchorY: CGFloat = 0.32
    static let maxTextWidth: CGFloat = 980
    static let sideMargin: CGFloat = 56
    static let statusInset: CGFloat = 40
    #endif
}

/// What stands between the reader and the voice, if anything: a book downloading, a download
/// that failed, or a problem the player reported.
struct ReadAlongStatus: View {
    @Environment(AppModel.self) private var model
    @Environment(ReadAlongRuntime.self) private var runtime
    @AppStorage(ReadAlongPreferences.textSizeKey) private var textSize: ReadAlongTextSize = .large

    private var isEmpty: Bool {
        runtime.books.fetching == nil && runtime.books.failure == nil
            && (model.listening.problem.map(\.isDownloadRelated) ?? true)
    }

    var body: some View {
        let palette = model.settings.theme.palette
        if !isEmpty {
            Group {
                if let book = runtime.books.fetching {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Getting the narration of \(model.store.book(book)?.name ?? book)…")
                        ProgressView(value: runtime.books.fraction)
                            .tint(palette.accent.color)
                            .frame(width: 520)
                    }
                } else if let failure = runtime.books.failure, let ref = runtime.pendingStartOrPlace {
                    HStack(spacing: 28) {
                        Text(Self.message(for: failure))
                        Button("Try again") { Task { await runtime.listen(from: ref) } }
                    }
                } else if let problem = model.listening.problem {
                    Text(problem.message)
                }
            }
            .font(.readAlong(.callout, scale: textSize.interfaceScale))
            .foregroundStyle(palette.text.color)
            .padding(.horizontal, 36)
            .padding(.vertical, 24)
            .background(palette.rule.color.opacity(0.94), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    static func message(for failure: NarrationFetchError) -> String {
        switch failure {
        case .offline: String(localized: "The narration needs an internet connection to download.")
        case .notEnoughSpace: String(localized: "There is not enough space on this device for the narration of this book.")
        case .other: String(localized: "The narration could not be downloaded just now.")
        }
    }
}

extension ListeningProblem {
    /// Download problems are shown by the download status instead.
    var isDownloadRelated: Bool {
        if case .notDownloaded = self { return true }
        return false
    }
}

extension ReadAlongRuntime {
    /// Where "Try again" starts: the verse that was waiting, else the place.
    var pendingStartOrPlace: VerseRef? { pendingStart ?? model.position }
}

extension DynamicTypeSize {
    /// How much larger the system's text size is than the default, for text drawn at a size of
    /// its own: 1 at Large, about 1.4 at XXXL, capped at 2 for the accessibility sizes (a
    /// window's reading text is already large).
    var readAlongScale: CGFloat {
        let body = UIFontMetrics(forTextStyle: .body)
        let here = body.scaledValue(for: 100, compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(self)))
        let normal = body.scaledValue(for: 100, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
        return min(max(here / normal, 0.8), 2)
    }
}
