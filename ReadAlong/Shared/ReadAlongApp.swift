import GenevaCore
import SwiftUI
import os

private let appLog = Logger(subsystem: "com.manugames.geneva", category: "app")

/// The read-along app for Apple TV and Apple Vision Pro: the Bible read aloud with the word
/// being spoken marked, large enough to follow from across a room. One codebase with the iPhone
/// app (`GenevaCore`, the player, the narration packs); its own screens.
@main
struct ReadAlongApp: App {
    @State private var model: AppModel?
    @State private var runtime: ReadAlongRuntime?
    /// Reading plans (and the library) kept in the reader's own iCloud, shared with their iPhone:
    /// the same app record, so the same key-value store.
    @State private var cloud: ICloudLibrary?
    @Environment(\.scenePhase) private var scenePhase

    /// Where the place, settings and the narration answer are kept. An Apple TV gives an app no
    /// lasting local storage beyond a small UserDefaults: other files must sit in Caches, which the
    /// system may clear when space runs low. The library and plans come back from iCloud then; the
    /// place and settings start over. Vision Pro keeps them in Application Support as an iPhone does.
    private static var saveDirectory: URL {
        #if os(tvOS)
        URL.cachesDirectory
        #else
        URL.applicationSupportDirectory
        #endif
    }

    init() {
        do {
            guard let resources = Bundle.main.resourceURL else {
                throw BibleStoreError.missingIndex(Bundle.main.bundleURL)
            }
            let model = try AppModel(dataDirectory: resources, saveDirectory: Self.saveDirectory)
            let runtime = ReadAlongRuntime(model: model)
            #if DEBUG
            ReadAlongDebugLaunch.apply(to: model, runtime: runtime)
            let cloud = ReadAlongDebugLaunch.isScripted ? nil : ICloudLibrary(model: model)
            #else
            let cloud: ICloudLibrary? = ICloudLibrary(model: model)
            #endif
            _model = State(initialValue: model)
            _runtime = State(initialValue: runtime)
            _cloud = State(initialValue: cloud)
        } catch {
            appLog.fault("The bundled Bible data could not be opened: \(String(describing: error), privacy: .public)")
        }
    }

    var body: some Scene {
        WindowGroup {
            if let model, let runtime {
                ReadAlongRoot()
                    .environment(model)
                    .environment(runtime)
                    .preferredColorScheme(model.settings.theme.colorScheme)
                    .tint(model.settings.theme.palette.accent.color)
            } else {
                Text("The Bible text could not be opened. Close the app and open it again.")
                    .padding(80)
            }
        }
        #if os(visionOS)
        .defaultSize(width: 1100, height: 900)
        #endif
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                cloud?.pull()
            } else {
                model?.saveNow()
                cloud?.flush()
                runtime?.didLeave()
            }
        }
    }
}

/// Where the app is: the home screen, or a passage being read along.
enum ReadAlongRoute: Hashable {
    case books
    case chapters(String)
    case reader(ChapterRef)
}

/// The screens open, shared by every screen that moves the reader on.
@MainActor @Observable
final class ReadAlongNavigation {
    var path: [ReadAlongRoute]
    init(path: [ReadAlongRoute] = []) { self.path = path }

    /// Opens a passage read aloud, from anywhere.
    func read(_ chapter: ChapterRef) { path = [.reader(chapter)] }

    /// Play/Pause away from the reader: carry on at the place. Before anything has been read,
    /// today's plan reading, if a plan is followed.
    func resume(_ model: AppModel) {
        let untouched = model.listening.resumePoint == nil
            && model.position == model.store.firstVerse(of: ChapterRef(book: model.store.books.first?.id ?? "GEN", chapter: 1))
        if untouched, let next = WidgetSnapshot(model: model, dayTitle: ReadAlongPlanText.dayTitle).plan?.next {
            model.go(to: next.start)
            read(next.start.chapterRef)
        } else {
            read(model.position.chapterRef)
        }
    }

    /// A link from the Top Shelf (the app's own scheme, `AppLink`): straight into the reader.
    func open(_ url: URL, model: AppModel) {
        let scheme = Bundle.main.bundleIdentifier ?? ""
        switch AppLink(url: url, scheme: scheme) {
        case .read(let ref)?, .listen(let ref?)?:
            model.go(to: ref)
            read(ref.chapterRef)
        case .listen(nil)?, .plan?:
            resume(model)
        case nil:
            break
        }
    }
}

struct ReadAlongRoot: View {
    @Environment(AppModel.self) private var model
    @Environment(ReadAlongRuntime.self) private var runtime
    @State private var navigation = ReadAlongNavigation(path: ReadAlongDebugLaunch.initialPath)

    var body: some View {
        @Bindable var runtime = runtime
        @Bindable var navigation = navigation
        NavigationStack(path: $navigation.path) {
            ReadAlongHome()
                .navigationDestination(for: ReadAlongRoute.self) { route in
                    switch route {
                    case .books: BookPicker()
                    case .chapters(let book): ChapterPicker(book: book)
                    case .reader(let chapter): ReadAlongReader(chapter: chapter).id(chapter)
                    }
                }
        }
        .environment(navigation)
        .onOpenURL { navigation.open($0, model: model) }
        .background(model.settings.theme.palette.background.color.ignoresSafeArea())
        .sheet(item: $runtime.consentRequest) { ref in
            NarrationConsentCard(book: ref.book)
        }
    }
}

extension VerseRef: @retroactive Identifiable {
    public var id: String { "\(book).\(chapter).\(verse)" }
}
