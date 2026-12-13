import Foundation

// MARK: - What the widgets show

/// What the Home Screen and Lock Screen widgets show, written by the app into its App Group
/// container and read by the widget extension (docs/WIDGETS.md). It holds only what a widget
/// draws: the reader's place, where listening stopped, and the next reading of the first plan
/// being followed. Nothing in it leaves the device; the file is replaced, never appended to.
///
/// Every string is made by the app, in the app's language, so the extension needs no copy of
/// the Bible or of the app's translations.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public static let fileName = "widget-snapshot.json"
    public static let currentSchemaVersion = 1

    public var schemaVersion = WidgetSnapshot.currentSchemaVersion
    /// "Geneva Bible, 1599".
    public var edition: String
    /// The reader's theme (`Theme.rawValue`), so a widget wears the app's colours.
    public var theme: String
    /// The verse at the top of the page being read.
    public var place: WidgetPlace
    /// Where listening stopped as last saved (on a pause, a stop, a chapter's end), when the reader
    /// has listened; nil before the first time. Not the live verse, so playing does not rewrite it.
    public var listening: WidgetPlace?
    /// The next reading of the first plan followed, paused or not; nil when no plan is followed.
    public var plan: WidgetPlan?

    public init(edition: String, theme: String, place: WidgetPlace, listening: WidgetPlace? = nil,
                plan: WidgetPlan? = nil) {
        self.edition = edition
        self.theme = theme
        self.place = place
        self.listening = listening
        self.plan = plan
    }

    /// What a widget opens or plays first: the plan's next reading when one is due, else the place.
    public var primaryTarget: VerseRef { plan?.next?.start ?? place.ref }

    // MARK: File

    /// The snapshot in `directory`, or nil when there is none or it cannot be read (an older
    /// or newer file that does not decode is treated as missing; the app writes a new one).
    public static func load(from directory: URL) -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(fileName)) else { return nil }
        return decode(data)
    }

    public static func decode(_ data: Data) -> WidgetSnapshot? {
        guard let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data),
              snapshot.schemaVersion <= currentSchemaVersion else { return nil }
        return snapshot
    }

    /// Writes atomically, so a widget never reads half a file.
    public func save(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(self).write(to: directory.appendingPathComponent(Self.fileName), options: .atomic)
    }
}

/// A verse with the words to show for it.
public struct WidgetPlace: Codable, Equatable, Sendable {
    public var ref: VerseRef
    /// "Psalm 23:1".
    public var title: String
    /// "Psalm 23".
    public var chapterTitle: String
    /// The verse's opening words in the reader's spelling, cut short; empty when it has no text.
    public var excerpt: String

    public init(ref: VerseRef, title: String, chapterTitle: String, excerpt: String) {
        self.ref = ref
        self.title = title
        self.chapterTitle = chapterTitle
        self.excerpt = excerpt
    }
}

/// The reader's day in one plan.
public struct WidgetPlan: Codable, Equatable, Sendable {
    public var id: String
    /// "M'Cheyne's calendar".
    public var name: String
    /// "Day 42", or for M'Cheyne's calendar the date of the day: "December 9".
    public var dayTitle: String
    public var readings: [WidgetReading]
    public var finishedReadings: Int
    public var totalReadings: Int
    public var isPaused: Bool
    public var isFinished: Bool
    /// When the reader last finished a reading of this plan; a widget says "Read today" on that day.
    public var lastRead: Date?

    public init(id: String, name: String, dayTitle: String, readings: [WidgetReading], finishedReadings: Int,
                totalReadings: Int, isPaused: Bool = false, isFinished: Bool = false, lastRead: Date? = nil) {
        self.id = id
        self.name = name
        self.dayTitle = dayTitle
        self.readings = readings
        self.finishedReadings = finishedReadings
        self.totalReadings = totalReadings
        self.isPaused = isPaused
        self.isFinished = isFinished
        self.lastRead = lastRead
    }

    /// The first reading of the day not yet done; nil when the day (or the plan) is done.
    public var next: WidgetReading? { readings.first { !$0.done } }

    /// Whether a reading of this plan was finished on the day of `date`.
    public func readOn(_ date: Date, calendar: Calendar) -> Bool {
        lastRead.map { calendar.isDate($0, inSameDayAs: date) } ?? false
    }
}

/// One reading of the day: "Genesis 1–2".
public struct WidgetReading: Codable, Equatable, Sendable {
    public var title: String
    public var start: VerseRef
    public var done: Bool

    public init(title: String, start: VerseRef, done: Bool) {
        self.title = title
        self.start = start
        self.done = done
    }
}

// MARK: - Made from the model

extension WidgetSnapshot {
    /// The longest excerpt kept, in characters; a widget shows less.
    public static let excerptLimit = 160

    /// The snapshot of `model` now. `dayTitle` names a plan day in the app's language ("Day 42");
    /// the app passes its own, so the words match the plans screen.
    @MainActor
    public init(model: AppModel, dayTitle: (ReadingPlan, Int) -> String) {
        let store = model.store
        func place(_ ref: VerseRef) -> WidgetPlace {
            let text = store.verse(ref).map(model.text(for:)) ?? ""
            return WidgetPlace(ref: ref, title: model.format(ref), chapterTitle: model.format(ref.chapterRef),
                               excerpt: Self.excerpt(text))
        }
        let followed = model.followedPlans
        // The plan a widget speaks of: the first one being read (not paused or finished), else the
        // first followed at all, so a paused plan still shows where it stands.
        let status = followed.first { !$0.enrollment.isPaused && !$0.isFinished } ?? followed.first
        let plan = status.map { status -> WidgetPlan in
            let day = status.currentDay
            let readings = day.map { day in
                (status.plan.day(day)?.readings ?? []).enumerated().map { index, reading in
                    WidgetReading(title: reading.format(books: store.book), start: reading.start,
                                  done: status.isDone(day: day, reading: index))
                }
            } ?? []
            return WidgetPlan(id: status.plan.id, name: status.plan.displayName,
                              dayTitle: day.map { dayTitle(status.plan, $0) } ?? "",
                              readings: readings, finishedReadings: status.finishedReadings,
                              totalReadings: status.totalReadings, isPaused: status.enrollment.isPaused,
                              isFinished: status.isFinished, lastRead: status.enrollment.marks.map(\.date).max())
        }
        self.init(edition: store.edition, theme: model.settings.theme.rawValue, place: place(model.position),
                  listening: model.listening.resumePoint.map { place($0.verse) }, plan: plan)
    }

    /// The opening words of a verse, cut at a word boundary with an ellipsis when long.
    public static func excerpt(_ text: String, limit: Int = excerptLimit) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > limit else { return text }
        let cut = text.prefix(limit)
        let words = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return words.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces)) + "\u{2026}"
    }
}

// MARK: - App Group

/// The App Group the app and its widget extension share. Each edition has its own: the app
/// `com.manugames.geneva` and its extension `com.manugames.geneva.widgets` both use
/// `group.com.manugames.geneva`, and each sibling the same with its own id (`com.manugames.martin`,
/// `….martin.widgets`, `….martin.NarrationDownloader`: `group.com.manugames.martin`). An app built
/// without the entitlement gets no container, and nothing is written.
public enum AppGroup {
    /// The bundle id suffix of the widget extension.
    public static let extensionSuffix = ".widgets"

    /// The containing app's bundle id, from the app's or the extension's own.
    public static func appBundleID(from bundleID: String) -> String {
        bundleID.hasSuffix(extensionSuffix) ? String(bundleID.dropLast(extensionSuffix.count)) : bundleID
    }

    /// "group.com.manugames.geneva", from the app's or the extension's bundle id.
    public static func identifier(forBundleID bundleID: String) -> String {
        "group." + appBundleID(from: bundleID)
    }

    /// The shared container of the running app or extension, or nil when it has no App Group.
    public static func containerURL(bundleID: String? = Bundle.main.bundleIdentifier) -> URL? {
        guard let bundleID else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier(forBundleID: bundleID))
    }
}

// MARK: - Links into the app

/// A link a widget (or anything else on the device) opens the app with. The URL scheme is the
/// app's bundle id, so each edition answers only its own links:
/// `com.manugames.geneva://read?ref=PSA.23.1`, `…://listen` (carry on where listening stopped),
/// `…://listen?ref=JHN.3.16`, `…://plan?id=mcheyne`. The URLs are a contract with widgets
/// already on a Home Screen: add to them, never rename.
public enum AppLink: Equatable, Sendable {
    /// Open the reader at a verse.
    case read(VerseRef)
    /// Start listening at a verse, or with nil carry on where listening stopped.
    case listen(VerseRef?)
    /// Open a reading plan's page.
    case plan(String)

    public func url(scheme: String) -> URL {
        var parts = URLComponents()
        parts.scheme = scheme
        switch self {
        case .read(let ref):
            parts.host = "read"
            parts.queryItems = [URLQueryItem(name: "ref", value: Self.encode(ref))]
        case .listen(let ref):
            parts.host = "listen"
            parts.queryItems = ref.map { [URLQueryItem(name: "ref", value: Self.encode($0))] }
        case .plan(let id):
            parts.host = "plan"
            parts.queryItems = [URLQueryItem(name: "id", value: id)]
        }
        return parts.url!
    }

    /// The link a URL names, or nil when it is not one of this app's (another scheme, an
    /// unknown action, a reference that cannot be read).
    public init?(url: URL, scheme: String) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == scheme.lowercased() else { return nil }
        let query = Dictionary((parts.queryItems ?? []).compactMap { item in item.value.map { (item.name, $0) } },
                               uniquingKeysWith: { first, _ in first })
        switch parts.host?.lowercased() {
        case "read":
            guard let ref = query["ref"].flatMap(Self.decode) else { return nil }
            self = .read(ref)
        case "listen":
            if let raw = query["ref"] {
                guard let ref = Self.decode(raw) else { return nil }
                self = .listen(ref)
            } else {
                self = .listen(nil)
            }
        case "plan":
            guard let id = query["id"], !id.isEmpty else { return nil }
            self = .plan(id)
        default:
            return nil
        }
    }

    /// "PSA.23.1".
    static func encode(_ ref: VerseRef) -> String { "\(ref.book).\(ref.chapter).\(ref.verse)" }

    static func decode(_ raw: String) -> VerseRef? {
        let pieces = raw.split(separator: ".")
        guard pieces.count == 3, let chapter = Int(pieces[1]), let verse = Int(pieces[2]),
              chapter > 0, verse > 0, pieces[0].count == 3 else { return nil }
        return VerseRef(book: String(pieces[0]).uppercased(), chapter: chapter, verse: verse)
    }
}
