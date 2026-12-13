import GenevaCore
import Foundation

/// Debug builds only: open a given state without a remote, for screenshots and checks.
///
/// | Argument | Does |
/// |---|---|
/// | `-readAlongOpen "ps 23"` | Opens that chapter read aloud |
/// | `-readAlongScreen books\|chapters\|home` | Opens that screen (`chapters` uses the place's book) |
/// | `-readAlongTextSize medium\|large\|larger\|largest` | Sets the text size |
/// | `-readAlongTheme night\|black\|paper` | Sets the theme |
/// | `-readAlongPace 0.75` | Sets the pace |
/// | `-readAlongAllow 1` | Answers yes to downloads as needed |
/// | `-readAlongSeedPlan "mcheyne\|343"` | Follows a plan from that day |
/// | `-readAlongAsDownload 1` | Treats the narration as a download, as a store build does |
/// | `-readAlongPlace "gen 1"` | Sets the place (Continue) without opening it |
enum ReadAlongDebugLaunch {
    /// A launch with any of these is scripted: iCloud is left alone.
    static var isScripted: Bool {
        #if DEBUG
        let keys = ["readAlongOpen", "readAlongScreen", "readAlongTextSize", "readAlongTheme", "readAlongPace",
                    "readAlongAllow", "readAlongSeedPlan", "readAlongAsDownload", "readAlongPlace"]
        return keys.contains { UserDefaults.standard.object(forKey: $0) != nil }
        #else
        return false
        #endif
    }

    /// The screens to open at launch.
    @MainActor
    static var initialPath: [ReadAlongRoute] { path }

    @MainActor private static var path: [ReadAlongRoute] = []

    @MainActor
    static func apply(to model: AppModel, runtime: ReadAlongRuntime) {
        #if DEBUG
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: "readAlongTextSize"), let size = ReadAlongTextSize(rawValue: raw) {
            defaults.set(size.rawValue, forKey: ReadAlongPreferences.textSizeKey)
        }
        if let raw = defaults.string(forKey: "readAlongTheme"), let theme = Theme(rawValue: raw) {
            model.settings.theme = theme
        }
        if defaults.object(forKey: "readAlongPace") != nil {
            model.listening.setRate(defaults.double(forKey: "readAlongPace"))
        }
        if defaults.bool(forKey: "readAlongAllow") { runtime.books.allow() }
        if let raw = defaults.string(forKey: "readAlongSeedPlan") {
            let pieces = raw.split(separator: "|")
            if let id = pieces.first, let plan = model.readingPlan(String(id)) {
                let day = pieces.count > 1 ? Int(pieces[1]) ?? 1 : 1
                model.startPlan(plan, firstDay: day)
            }
        }
        if let raw = defaults.string(forKey: "readAlongPlace"), let parsed = model.parseReference(raw) {
            model.go(to: parsed)
        }
        if let raw = defaults.string(forKey: "readAlongOpen"), let parsed = model.parseReference(raw) {
            model.go(to: parsed)
            path = [.reader(parsed.chapter)]
        } else if let screen = defaults.string(forKey: "readAlongScreen") {
            switch screen {
            case "books": path = [.books]
            case "chapters": path = [.books, .chapters(model.position.book)]
            default: path = []
            }
        }
        #endif
    }
}
