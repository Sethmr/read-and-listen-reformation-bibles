import Foundation

// What the iPhone app and its Apple Watch app say to each other over WatchConnectivity, between
// the reader's own two devices (no server). The phone sends the same summary its widgets show
// (`WidgetSnapshot`: the place, where listening stopped, today's plan reading); the watch sends
// back an `AppLink` to carry out, such as "listen from here". Both sides read and write only
// what is here, so the dictionary's keys live in one place.

public enum WatchLink {
    /// The bundle id suffix of a watch app: `com.manugames.geneva.watchkitapp`.
    public static let watchSuffix = ".watchkitapp"

    static let snapshotKey = "snapshot"
    static let linkKey = "link"

    /// The iPhone app's bundle id from the watch app's own, or the id itself when it has no suffix.
    public static func companionBundleID(of watchBundleID: String) -> String {
        watchBundleID.hasSuffix(watchSuffix) ? String(watchBundleID.dropLast(watchSuffix.count)) : watchBundleID
    }

    // MARK: Phone to watch

    /// The application context the phone sends: the snapshot as JSON.
    public static func context(for snapshot: WidgetSnapshot) -> [String: Any] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return [:] }
        return [snapshotKey: data]
    }

    /// The snapshot in a received context, or nil (none sent yet, or one this version cannot read).
    public static func snapshot(in context: [String: Any]) -> WidgetSnapshot? {
        (context[snapshotKey] as? Data).flatMap(WidgetSnapshot.decode)
    }

    // MARK: Watch to phone

    /// The message the watch sends to have the phone carry out a link.
    public static func message(for link: AppLink, scheme: String) -> [String: Any] {
        [linkKey: link.url(scheme: scheme).absoluteString]
    }

    /// The link a received message asks for, when it is one of this app's.
    public static func link(in message: [String: Any], scheme: String) -> AppLink? {
        guard let raw = message[linkKey] as? String, let url = URL(string: raw) else { return nil }
        return AppLink(url: url, scheme: scheme)
    }

    // MARK: Verse notifications

    /// The category of the iPhone's verse notifications, which the watch draws with its own long
    /// look (the verse in large type) when the phone passes one on.
    public static let verseCategory = "geneva.verse"

    /// The verse a notification is about: the phone writes `"verse": [book, chapter, verse]`.
    public static func verse(inNotification userInfo: [AnyHashable: Any]) -> VerseRef? {
        guard let parts = userInfo["verse"] as? [String], parts.count == 3,
              let chapter = Int(parts[1]), let verse = Int(parts[2]) else { return nil }
        return VerseRef(book: parts[0], chapter: chapter, verse: verse)
    }

    /// What the phone writes for a verse notification.
    public static func notificationInfo(for ref: VerseRef) -> [String: Any] {
        ["verse": [ref.book, String(ref.chapter), String(ref.verse)]]
    }
}
