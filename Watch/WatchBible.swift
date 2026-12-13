import Foundation
import GenevaCore
import Observation
import WidgetKit

/// The edition's Bible text, carried in the watch app (about 8 MB, a book loaded when it is first
/// opened) so a verse, today's reading or the place can be read on the wrist without the phone.
/// No study notes and no narration. It also keeps the watch-face widgets' feed: the verses of
/// the coming days and the phone's last summary, in the App Group (`WatchFeed`).
@MainActor @Observable
final class WatchBible {
    let store: BibleStore?
    /// The iPhone's default spelling; the watch has no settings of its own.
    let modernLetters = ReaderSettings().modernLetters
    /// The verse of the day, with its words.
    private(set) var today: WatchFeed.Day?

    static let shared = WatchBible()

    private init() {
        store = Bundle.main.resourceURL.flatMap { try? BibleStore(directory: $0) }
        today = store.flatMap { WatchFeed.make(snapshot: nil, received: nil, from: .now, count: 1, store: $0,
                                               modernLetters: modernLetters).days.first }
    }

    func text(_ verse: Verse) -> String { verse.text(modernLetters: modernLetters) }

    func title(_ chapter: ChapterRef) -> String { store?.format(chapter) ?? "" }

    func title(_ ref: VerseRef) -> String { store?.format(ref) ?? "" }

    /// Writes the widgets' feed from today and asks them to redraw. Called when the app comes to
    /// the front and when a new summary arrives from the phone.
    func publish(snapshot: WidgetSnapshot?, received: Date?) {
        guard let store else { return }
        let feed = WatchFeed.make(snapshot: snapshot, received: received, from: .now, store: store,
                                  modernLetters: modernLetters)
        today = feed.day(for: .now)
        guard let id = Bundle.main.bundleIdentifier,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WatchFeed.appGroup(forBundleID: id)),
              WatchFeed.load(from: container) != feed else { return }
        try? feed.save(to: container)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// Where the watch app is: its home list, or reading a chapter.
enum WatchRoute: Hashable {
    case reader(VerseRef)
    case nowPlaying
}

/// The navigation path, shared so a tapped notification or watch-face widget can open a verse.
@MainActor @Observable
final class WatchRoutes {
    static let shared = WatchRoutes()
    var path: [WatchRoute] = []

    func open(_ ref: VerseRef) { path = [.reader(ref)] }

    /// A widget's link (`AppLink`, the iPhone app's own scheme): reading opens on the wrist.
    func open(_ url: URL, scheme: String) {
        switch AppLink(url: url, scheme: scheme) {
        case .read(let ref)?, .listen(let ref?)?: open(ref)
        default: path = []
        }
    }
}
