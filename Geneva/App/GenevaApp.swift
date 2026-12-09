import GenevaCore
import os
import SwiftUI

private let appLog = Logger(subsystem: "com.manugames.geneva", category: "app")

@main
struct GenevaApp: App {
    @State private var model: AppModel?
    /// Audio output, remote commands and the tick; one for the life of the app.
    @State private var listeningRuntime: ListeningRuntime?
    /// Bookmarks, highlights and notes kept in the reader's own iCloud.
    @State private var cloud: ICloudLibrary?
    @Environment(\.scenePhase) private var scenePhase

    init() {
        do {
            guard let resources = Bundle.main.resourceURL else {
                throw BibleStoreError.missingIndex(Bundle.main.bundleURL)
            }
            let model = try AppModel(dataDirectory: resources, saveDirectory: URL.applicationSupportDirectory,
                                     appVersion: RatingPrompt.appVersion)
            let runtime = ListeningRuntime(model: model)
            // The CarPlay scene is not SwiftUI's and cannot read this App's state.
            CarPlayHost.model = model
            // Before the first frame: the controls show on the first launch (with a hint, see
            // RootView), and always while VoiceOver or Switch Control runs.
            if FirstRun.isPending { model.chromeVisible = true }
            model.keepsChromeVisible = AssistiveChrome.isNeeded
            #if DEBUG
            DebugLaunch.apply(to: model)
            DebugLaunch.startListening(model: model)
            Task { CarPlayDebugCheck.run(model: model) }
            #endif
            // Plan reminders: scheduled again whenever the plans change.
            PlanReminders.shared.attach(model)
            model.onPlansChange = { Task { await PlanReminders.shared.reschedule() } }
            // The first visit begins here; later ones when the scene becomes active again.
            if RatingPrompt.countsVisits { model.appCameToFront() }
            // A scripted debug launch seeds highlights for screenshots, so it stays out of iCloud.
            #if DEBUG
            let cloud = DebugLaunch.isScripted ? nil : ICloudLibrary(model: model)
            #else
            let cloud: ICloudLibrary? = ICloudLibrary(model: model)
            #endif
            _model = State(initialValue: model)
            _listeningRuntime = State(initialValue: runtime)
            _cloud = State(initialValue: cloud)
        } catch {
            // The reader is told what to do; the cause goes to the log.
            appLog.fault("The bundled Bible data could not be opened: \(String(describing: error), privacy: .public)")
        }
    }

    var body: some Scene {
        WindowGroup {
            if let model {
                RootView()
                    .environment(model)
                    .preferredColorScheme(model.settings.theme.colorScheme)
                    .tint(model.settings.theme.palette.accent.color)
            } else {
                LoadErrorView()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                cloud?.pull()
                Task { await PlanReminders.shared.reschedule() }
                if RatingPrompt.countsVisits { model?.appCameToFront() }
            } else {
                if phase == .background { model?.appWentAway() }
                model?.saveNow()
                cloud?.flush()
            }
        }
    }
}

/// Shown when the bundled text cannot be opened, instead of crashing.
private struct LoadErrorView: View {
    private let palette = ThemePalette.night

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "book.closed")
                .font(.largeTitle)
                .foregroundStyle(palette.accent.color)
                .accessibilityHidden(true)
            Text("The Bible text could not be opened.")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text("Close the app and open it again. If this keeps happening, delete the app and install it again.")
                .multilineTextAlignment(.center)
            Text("If you use iCloud, your bookmarks, highlights and notes are kept there and come back when the app is installed again.")
                .font(.footnote)
                .foregroundStyle(palette.secondary.color)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(palette.text.color)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.background.color)
        .preferredColorScheme(.dark)
    }
}
