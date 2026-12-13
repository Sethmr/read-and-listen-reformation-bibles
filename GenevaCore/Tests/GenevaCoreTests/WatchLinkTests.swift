import Foundation
import Testing
@testable import GenevaCore

@Suite struct WatchLinkTests {
    private let snapshot = WidgetSnapshot(
        edition: "Geneva Bible, 1599", theme: "night",
        place: WidgetPlace(ref: VerseRef(book: "PSA", chapter: 23, verse: 1), title: "Psalm 23:1",
                           chapterTitle: "Psalm 23", excerpt: "The Lord is my shepheard"),
        listening: nil,
        plan: WidgetPlan(id: "mcheyne", name: "M'Cheyne's calendar", dayTitle: "December 10",
                         readings: [WidgetReading(title: "Genesis 11", start: VerseRef(book: "GEN", chapter: 11, verse: 1), done: true),
                                    WidgetReading(title: "Matthew 10", start: VerseRef(book: "MAT", chapter: 10, verse: 1), done: false)],
                         finishedReadings: 1, totalReadings: 4))

    @Test func theWatchFindsItsIPhoneApp() {
        #expect(WatchLink.companionBundleID(of: "com.manugames.geneva.watchkitapp") == "com.manugames.geneva")
        #expect(WatchLink.companionBundleID(of: "com.manugames.martin.watchkitapp") == "com.manugames.martin")
        #expect(WatchLink.companionBundleID(of: "com.manugames.geneva") == "com.manugames.geneva")
    }

    @Test func theSnapshotCrossesIntact() {
        let context = WatchLink.context(for: snapshot)
        let back = WatchLink.snapshot(in: context)
        #expect(back == snapshot)
        #expect(back?.plan?.next?.title == "Matthew 10")
        #expect(WatchLink.snapshot(in: [:]) == nil)
        #expect(WatchLink.snapshot(in: ["snapshot": Data("{}".utf8)]) == nil)
    }

    @Test func aNewerSnapshotIsLeftAlone() throws {
        var newer = snapshot
        newer.schemaVersion = WidgetSnapshot.currentSchemaVersion + 1
        let data = try JSONEncoder().encode(newer)
        #expect(WatchLink.snapshot(in: ["snapshot": data]) == nil)
    }

    @Test func aListenRequestCrossesAsTheAppsOwnLink() {
        let scheme = "com.manugames.geneva"
        let ref = VerseRef(book: "MAT", chapter: 10, verse: 1)
        let message = WatchLink.message(for: .listen(ref), scheme: scheme)
        #expect(WatchLink.link(in: message, scheme: scheme) == .listen(ref))
        #expect(WatchLink.link(in: WatchLink.message(for: .listen(nil), scheme: scheme), scheme: scheme) == .listen(nil))
        // Another edition's app does not act on it.
        #expect(WatchLink.link(in: message, scheme: "com.manugames.martin") == nil)
        #expect(WatchLink.link(in: ["link": 3], scheme: scheme) == nil)
    }
}
