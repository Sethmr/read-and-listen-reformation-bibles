import GenevaCore
import SwiftUI
import UIKit

/// The reading surface full-bleed, with the controls fading in over it.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var route: ChromeRoute?
    /// The verse whose own note is being edited.
    @State private var noteEditing: VerseRef?
    @State private var readerReport = ReaderReport()
    /// True from the first launch until the reader first hides the controls.
    @State private var firstRunPending = FirstRun.isPending
    /// The plan a tapped reminder asked for, shown when the plans sheet opens.
    @State private var planToOpen: String?

    var body: some View {
        ZStack {
            model.settings.theme.palette.background.color
                .ignoresSafeArea()
            ReaderView()
                .ignoresSafeArea()
            if model.listening.isActive {
                PlayerBarHost()
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
            if model.chromeVisible {
                ChromeOverlay(open: { route = $0 }, hint: firstRunHint)
                    .transition(.opacity)
            }
        }
        .environment(readerReport)
        // A keyboard in a sheet must never move the page or the bar.
        .ignoresSafeArea(.keyboard)
        .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.22), value: model.chromeVisible)
        .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.25), value: model.listening.isActive)
        .statusBarVisibility(visible: model.chromeVisible)
        // Magic Tap with VoiceOver's focus in the controls or the player bar; the reader
        // answers it for focus on the page.
        .accessibilityAction(.magicTap) { magicTap() }
        .persistentSystemOverlays(model.chromeVisible ? .automatic : .hidden)
        .sheet(item: sheetBinding) { sheet in
            Group {
                switch sheet {
                case .route(.library): LibraryView()
                case .route(.search): SearchView()
                case .route(.saved): SavedListView()
                case .route(.settings): ReadingSettingsView()
                case .route(.plans): PlansSheet(initialPlan: planToOpen)
                case .verse(let ref): VerseActionsView(ref: ref)
                case .notes(let ref): NotesView(ref: ref)
                case .myNote(let ref): MyNoteEditor(ref: ref)
                case .narration: NarrationOfferView()
                }
            }
            // Given to the sheet by hand, not left to be inherited. Running on a Mac (as an
            // iPad app), the sheet's content is first read before the presenter's environment
            // reaches it, and a view that asks for the model then stops the app: every sheet
            // crashed there on 2026-12-07.
            .environment(model)
            .environment(readerReport)
            .environment(\.openMyNote, OpenMyNoteAction { openMyNote($0) })
            // Opaque, not Liquid Glass: at half height a glass sheet lets the page's text show
            // through behind its own, and both are hard to read (the accessibility audit's
            // contrast check failed on every half-height sheet).
            .presentationBackground(.background)
            // Magic Tap plays and pauses from every sheet too: a sheet is a window of its own
            // to VoiceOver, so the action on the page underneath does not reach it.
            .accessibilityAction(.magicTap) { magicTap() }
        }
        // Outside the sheet so the sheets (verse menu) see it as well as the player bar.
        .environment(\.openMyNote, OpenMyNoteAction { openMyNote($0) })
        .onChange(of: model.settings.keepScreenOn, initial: true) { updateIdleTimer() }
        .onChange(of: scenePhase) { updateIdleTimer() }
        .onChange(of: model.chromeVisible) { _, visible in
            if !visible { finishFirstRun() }
        }
        // A tapped plan reminder opens that plan, over whatever else is showing.
        .onChange(of: PlanReminders.shared.planToOpen, initial: true) { _, id in
            guard let id else { return }
            PlanReminders.shared.planToOpen = nil
            noteEditing = nil
            model.notesRequest = nil
            model.selection = nil
            planToOpen = id
            route = .plans
        }
        // The menu bar on a Mac, or a keyboard shortcut on an iPad (MenuCommands.swift).
        .onChange(of: MenuRequests.shared.routeToken) {
            guard let requested = MenuRequests.shared.route else { return }
            closeSheets()
            planToOpen = nil
            route = requested
        }
        .onChange(of: MenuRequests.shared.playToken) { magicTap() }
        // A widget's link, or a Siri or Shortcuts action, moved the reader: show the page.
        .onOpenURL { AppLinks.shared.open($0) }
        .onChange(of: AppLinks.shared.revealToken) { closeSheets() }
        .onChange(of: AppLinks.shared.plansToken) {
            closeSheets()
            planToOpen = nil
            route = .plans
        }
        // The system's rating prompt, at the model's calm moments (RatingPrompt.swift).
        .asksForRating(isCalm: sheetBinding.wrappedValue == nil && !firstRunPending)
        // GenevaApp sets this before the first frame; these keep it right afterwards.
        .onAppear { updateAssistiveChrome() }
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.voiceOverStatusDidChangeNotification)) { _ in
            updateAssistiveChrome()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.switchControlStatusDidChangeNotification)) { _ in
            updateAssistiveChrome()
        }
        #if DEBUG
        .onAppear {
            if let sheet = DebugLaunch.sheet {
                planToOpen = DebugLaunch.openPlan
                route = sheet
            }
            if let ref = DebugLaunch.noteEdit(in: model) { openMyNote(ref) }
        }
        #endif
    }

    /// The first-run line in the controls. Not shown while the controls are held on screen for
    /// VoiceOver or Switch Control: there they do not hide, so the line would be untrue.
    private var firstRunHint: String? {
        firstRunPending && !model.keepsChromeVisible ? FirstRun.hint : nil
    }

    /// Play or pause, as the Listen button does: toggle an open session, else carry on where
    /// listening stopped if that is in this chapter, else start at the first word on the page.
    private func magicTap() {
        let listening = model.listening
        if listening.isActive {
            listening.togglePlay()
            return
        }
        guard listening.isAvailable else { return }
        if model.needsNarrationDownload(at: model.position) {
            model.narration.offer()
            return
        }
        guard listening.canListen(at: model.position) else {
            UIAccessibility.post(notification: .announcement, argument: String(localized: "There is no recording for this chapter."))
            return
        }
        if listening.resumePoint?.verse.chapterRef == model.position.chapterRef, listening.resume() { return }
        let started = readerReport.firstWordOnPage().map { listening.start(at: $0.verse, word: $0.word) }
            ?? listening.start(at: model.position)
        if !started {
            UIAccessibility.post(notification: .announcement,
                                 argument: listening.problem?.message ?? String(localized: "Listening could not start here."))
        }
    }

    /// The reader has hidden the controls once, so they know how; the hint is never shown again.
    private func finishFirstRun() {
        guard firstRunPending else { return }
        firstRunPending = false
        FirstRun.markDone()
    }

    /// With VoiceOver or Switch Control there is no tap on the middle of the page, so the
    /// controls stay up for as long as either runs.
    private func updateAssistiveChrome() {
        let needed = AssistiveChrome.isNeeded
        if model.keepsChromeVisible != needed { model.keepsChromeVisible = needed }
    }

    /// Swaps whatever verse sheet is showing (menu, Geneva notes) for the note editor. A
    /// control's sheet underneath stays and comes back when the editor closes.
    private func openMyNote(_ ref: VerseRef) {
        model.selection = nil
        model.notesRequest = nil
        noteEditing = ref
    }

    /// Closes every sheet, for a link that takes the reader to a page.
    private func closeSheets() {
        noteEditing = nil
        model.notesRequest = nil
        model.selection = nil
        route = nil
    }

    /// One sheet at a time: the note editor wins over Geneva notes, which win over the verse
    /// menu, which wins over a control's sheet.
    private var sheetBinding: Binding<ChromeSheet?> {
        Binding(
            get: {
                if let ref = noteEditing { return .myNote(ref) }
                if model.narration.offerShown { return .narration }
                if let ref = model.notesRequest { return .notes(ref) }
                if let ref = model.selection { return .verse(ref) }
                return route.map(ChromeSheet.route)
            },
            set: { newValue in
                switch newValue {
                case nil:
                    // Close only the sheet that was showing. Reading settings lets the page be
                    // used behind it, so a verse menu or notes opened from there return to it.
                    if noteEditing != nil {
                        noteEditing = nil
                    } else if model.narration.offerShown {
                        model.narration.offerShown = false
                    } else if model.notesRequest != nil || model.selection != nil {
                        model.notesRequest = nil
                        model.selection = nil
                    } else {
                        route = nil
                    }
                case .route(let r): route = r
                case .verse(let ref): model.selection = ref
                case .notes(let ref): model.notesRequest = ref
                case .myNote(let ref): noteEditing = ref
                case .narration: model.narration.offerShown = true
                }
            })
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = scenePhase == .active && model.settings.keepScreenOn
    }
}

/// The first launch shows the controls with a one-line hint, so nobody meets a bare page with
/// no sign that controls exist. It ends the first time the reader hides the controls.
enum FirstRun {
    /// Bool in UserDefaults. Read with `bool(forKey:)`, so the launch argument
    /// `-genevaFirstRunDone 1` (tools/screenshots/capture.sh) skips the first run.
    static let doneKey = "genevaFirstRunDone"
    static var hint: String { String(localized: "Tap the middle of the page to hide or show the controls.") }

    static var isPending: Bool {
        #if DEBUG
        if DebugLaunch.skipsFirstRun { return false }
        #endif
        return !UserDefaults.standard.bool(forKey: doneKey)
    }

    static func markDone() {
        UserDefaults.standard.set(true, forKey: doneKey)
    }
}

/// Whether an assistive mode that cannot tap the middle of the page is running.
@MainActor
enum AssistiveChrome {
    static var isNeeded: Bool {
        #if DEBUG
        if DebugLaunch.assistive { return true }
        #endif
        return UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
    }
}

enum ChromeRoute: String, Hashable {
    case library, search, saved, settings, plans
}

enum ChromeSheet: Identifiable, Hashable {
    case route(ChromeRoute)
    case verse(VerseRef)
    case notes(VerseRef)
    case myNote(VerseRef)
    /// The narration download card (NarrationViews.swift).
    case narration

    var id: String {
        switch self {
        case .route(let r): "route-\(r.rawValue)"
        case .verse(let ref): "verse-\(ref)"
        case .notes(let ref): "notes-\(ref)"
        case .myNote(let ref): "mynote-\(ref)"
        case .narration: "narration"
        }
    }
}

private extension View {
    /// The status bar shows with the controls. iOS 27 has a toolbar-visibility placement for
    /// it; iOS 26 uses the older modifier.
    ///
    /// Not on a Mac (as an iPad app or built for Mac Catalyst), where there is no status bar. There a sheet
    /// that grows to full height takes over the status bar from a page that hides it, UIKit
    /// reports a change of visibility in the middle of a layout pass, and AppKit stops the app
    /// ("more Layout Window passes than there are views"; seen 2026-12-07 on macOS 27.2 by
    /// scrolling the settings sheet up). With nothing hidden there is no change to report.
    @ViewBuilder
    func statusBarVisibility(visible: Bool) -> some View {
        if ProcessInfo.processInfo.isiOSAppOnMac || ProcessInfo.processInfo.isMacCatalystApp {
            self
        } else if #available(iOS 27.0, *) {
            toolbarVisibility(visible ? .automatic : .hidden, for: .statusBar)
        } else {
            statusBarHidden(!visible)
        }
    }
}
