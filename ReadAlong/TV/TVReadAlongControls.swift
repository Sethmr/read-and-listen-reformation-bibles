import GenevaCore
import SwiftUI

#if os(tvOS)

/// The Siri Remote's controls over the read-along. A row of large buttons at the bottom that
/// steps aside while the voice reads (as a film's controls do), so the words have the screen:
/// a click brings it back. With it hidden, left or right goes back or on a verse, held a chapter
/// (`TVRemoteCatcher`). Back hides the bar first, then leaves the reader. Play/Pause works at any
/// time. The remote map is in docs/APPLE_PLATFORMS.md.
struct TVReadAlongControls: View {
    let chapter: ChapterRef
    let startVerse: VerseRef
    /// Shows another chapter (and starts the voice there).
    let move: (ChapterRef) -> Void

    @Environment(AppModel.self) private var model
    @Environment(ReadAlongRuntime.self) private var runtime
    @Environment(ReadAlongNavigation.self) private var navigation
    @AppStorage(ReadAlongPreferences.textSizeKey) private var textSize: ReadAlongTextSize = .large
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @State private var shown = true
    @State private var activity = 0
    @State private var choosingChapter = false
    @FocusState private var focus: Control?

    enum Control: Hashable {
        case previousChapter, previousVerse, play, nextVerse, nextChapter, textSize, pace, sleep, chapters
    }

    private var listening: ListeningModel { model.listening }
    private var palette: ThemePalette { model.settings.theme.palette }
    private static let hideAfter: Duration = .seconds(6)

    var body: some View {
        ZStack(alignment: .bottom) {
            if shown {
                bar
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            } else {
                // Holds the focus while the bar is away (TVRemoteCatcher).
                TVRemoteCatcher(actions: remoteActions, label: String(localized: "Show the controls"),
                                value: listening.currentVerse.map { model.format($0) } ?? model.format(chapter))
                    .ignoresSafeArea()
            }
        }
        .onPlayPauseCommand { runtime.togglePlay(from: startVerse) }
        // Back with the bar up puts it away; with it away, Back leaves the reader (the system's).
        .onExitCommand(perform: shown ? { hide() } : nil)
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .easeInOut(duration: 0.35), value: shown)
        .fullScreenCover(isPresented: $choosingChapter) {
            // Over the reader, so Back comes back to it and choosing a chapter reads it here.
            ChapterPicker(book: chapter.book, current: chapter.chapter) { chosen in
                choosingChapter = false
                move(chosen)
            }
            .environment(model)
            .environment(navigation)
        }
        .task(id: HideKey(activity: activity, playing: listening.isPlaying, shown: shown, assisted: voiceOver || switchControl)) {
            // With VoiceOver or Switch Control the bar stays: the controls are where the focus is.
            guard shown, listening.isPlaying, !voiceOver, !switchControl else { return }
            try? await Task.sleep(for: Self.hideAfter)
            guard !Task.isCancelled, listening.isPlaying else { return }
            shown = false
        }
        .onChange(of: focus) { activity += 1 }
        .defaultFocus($focus, .play)
    }

    private struct HideKey: Hashable {
        var activity: Int
        var playing: Bool
        var shown: Bool
        var assisted: Bool
    }

    private func show() {
        shown = true
        activity += 1
        focus = .play
    }

    private func hide() {
        shown = false
    }

    private var remoteActions: TVRemoteActions {
        TVRemoteActions(
            show: { show() },
            verse: { listening.skipVerse($0) },
            chapter: { step in
                let other = step < 0 ? model.store.previousChapter(before: chapter) : model.store.nextChapter(after: chapter)
                if let other { move(other) }
            },
            playPause: { runtime.togglePlay(from: startVerse) })
    }

    // MARK: The bar

    private var bar: some View {
        VStack(spacing: 22) {
            Text(caption)
                .font(.readAlong(.callout, scale: textSize.interfaceScale, weight: .medium))
                .foregroundStyle(palette.text.color)
                .contentTransition(.opacity)
                .accessibilityHidden(true)
            HStack(spacing: 34) {
                control(.previousChapter, "backward.end.fill", "Previous chapter") {
                    if let previous = model.store.previousChapter(before: chapter) { move(previous) }
                }
                control(.previousVerse, "backward.fill", "Previous verse") { listening.skipVerse(-1) }
                    .disabled(!listening.isActive)
                control(.play, listening.isPlaying ? "pause.fill" : "play.fill",
                        listening.isPlaying ? "Pause" : "Play", prominent: true) {
                    runtime.togglePlay(from: startVerse)
                }
                control(.nextVerse, "forward.fill", "Next verse") { listening.skipVerse(1) }
                    .disabled(!listening.isActive)
                control(.nextChapter, "forward.end.fill", "Next chapter") {
                    if let next = model.store.nextChapter(after: chapter) { move(next) }
                }
                Divider().frame(height: 64).overlay(palette.rule.color)
                control(.textSize, "textformat.size", "Text size") { textSize = textSize.cycled() }
                control(.pace, pace == .slower ? "tortoise.fill" : pace == .faster ? "hare.fill" : "figure.walk",
                        "Pace") { listening.setRate(pace.cycled().rawValue) }
                control(.sleep, runtime.sleepChoice == .off ? "moon.zzz" : "moon.zzz.fill", "Sleep timer") {
                    runtime.cycleSleepTimer()
                }
                control(.chapters, "list.number", "Chapters") { choosingChapter = true }
            }
        }
        .padding(.top, 110)
        .padding(.bottom, 50)
        .frame(maxWidth: .infinity)
        .background(alignment: .bottom) {
            // The text fades out above the bar and is gone behind it, the caption included (at
            // 0.45 the verse below showed through the caption's line).
            LinearGradient(stops: [.init(color: palette.background.color.opacity(0), location: 0),
                                   .init(color: palette.background.color.opacity(0.98), location: 0.22),
                                   .init(color: palette.background.color, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
    }

    private var pace: ReadAlongPace { ReadAlongPace(rate: listening.rate) }

    private var iconScale: CGFloat { min(textSize.interfaceScale, 1.3) }

    /// What VoiceOver says after a control's name: its setting, where it has one.
    private func value(of control: Control) -> String {
        switch control {
        case .textSize: textSize.displayName
        case .pace: pace.displayName
        case .sleep: runtime.sleepChoice.displayName
        default: ""
        }
    }

    /// The focused control's name, with its value where it has one.
    private var caption: String {
        switch focus {
        case .previousChapter: String(localized: "Previous chapter")
        case .previousVerse: String(localized: "Previous verse")
        case .nextVerse: String(localized: "Next verse")
        case .nextChapter: String(localized: "Next chapter")
        case .textSize: String(localized: "Text size: \(textSize.displayName)")
        case .pace: String(localized: "Pace: \(pace.displayName)")
        case .sleep: String(localized: "Sleep timer: \(runtime.sleepChoice.displayName)")
        case .chapters: String(localized: "Chapters of \(model.store.book(chapter.book)?.name ?? "")")
        case .play, nil:
            listening.currentVerse.map { model.format($0) } ?? model.format(chapter)
        }
    }

    private func control(_ id: Control, _ symbol: String, _ name: LocalizedStringKey, prominent: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button {
            activity += 1
            action()
        } label: {
            // The symbols grow a little with the Text size (to 1.3 times), so nine still fit
            // across the screen; the caption above says the focused one's name at full size.
            Image(systemName: symbol)
                .font(.system(size: (prominent ? 44 : 34) * iconScale, weight: .semibold))
                .frame(width: (prominent ? 118 : 92) * iconScale, height: (prominent ? 118 : 92) * iconScale)
        }
        .buttonStyle(TVControlStyle(palette: palette, prominent: prominent))
        .focused($focus, equals: id)
        .accessibilityLabel(Text(name))
        .accessibilityValue(Text(value(of: id)))
        .accessibilityIdentifier("bar.\(id)")
    }
}

/// A round control: quiet until focused, then lifted and filled with the accent.
private struct TVControlStyle: ButtonStyle {
    let palette: ThemePalette
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        TVControlLook(configuration: configuration, palette: palette, prominent: prominent)
    }
}

private struct TVControlLook: View {
        let configuration: ButtonStyleConfiguration
        let palette: ThemePalette
        let prominent: Bool
        @Environment(\.isFocused) private var focused
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .foregroundStyle(focused ? palette.background.color : palette.text.color)
                .background(Circle().fill(focused ? palette.accent.color : palette.rule.color.opacity(prominent ? 1 : 0.7)))
                .scaleEffect(configuration.isPressed ? 0.94 : focused ? 1.12 : 1)
                .opacity(enabled ? 1 : 0.35)
                .shadow(color: .black.opacity(focused ? 0.4 : 0), radius: 18, y: 10)
                .animation(.easeOut(duration: 0.18), value: focused)
        }
}

#endif

extension ReadAlongTextSize {
    /// The next size, back to the smallest after the largest (one button on a remote).
    func cycled() -> ReadAlongTextSize {
        self == .largest ? .medium : larger()
    }
}

extension ReadAlongPace {
    func cycled() -> ReadAlongPace {
        switch self {
        case .slower: .normal
        case .normal: .faster
        case .faster: .slower
        }
    }
}
