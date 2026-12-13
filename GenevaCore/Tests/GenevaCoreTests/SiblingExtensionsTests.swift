import Foundation
import Testing
@testable import GenevaCore

/// What the three sibling editions carry since 1.2 besides their text (docs/SIBLINGS.md): the
/// narration size file the download card reads, the widget's own first-launch and gallery
/// snapshots, and Siri's phrases. Each is read from Editions/<id> in the checkout, as the
/// edition suites read the text; an edition not built is skipped.
@Suite struct SiblingExtensionsTests {
    static let editions = ["martin", "reinavalera", "diodati"]
    static let root: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    static func folder(_ edition: String) -> URL { root.appendingPathComponent("Editions/\(edition)", isDirectory: true) }
    static func built(_ edition: String) -> Bool {
        FileManager.default.fileExists(atPath: folder(edition).appendingPathComponent("Bundle/bible-index.json").path)
    }

    struct Samples: Decodable {
        let firstLaunch: WidgetSnapshot
        let sample: WidgetSnapshot
    }

    @Test(arguments: editions) func theNarrationSizesCoverEveryBook(_ edition: String) throws {
        guard Self.built(edition) else { return }
        let bundle = Self.folder(edition).appendingPathComponent("Bundle")
        let store = try BibleStore(directory: bundle)
        let data = try Data(contentsOf: bundle.appendingPathComponent(NarrationSizes.fileName))
        let sizes = try JSONDecoder().decode(NarrationSizes.self, from: data)
        #expect(Set(sizes.books.keys) == Set(store.books.map(\.id)))
        #expect(sizes.books.values.allSatisfy { $0 > 0 })
        // Between half a gigabyte and two: the card states a size a reader can believe.
        let total = sizes.books.values.reduce(0, +)
        #expect(total > 500_000_000 && total < 2_000_000_000)
        #expect((sizes.seconds ?? 0) > 60 * 3600)
        #expect(!sizes.voice.isEmpty)
    }

    @Test(arguments: editions) func theWidgetSamplesAreTheEditionsOwn(_ edition: String) throws {
        guard Self.built(edition) else { return }
        let store = try BibleStore(directory: Self.folder(edition).appendingPathComponent("Bundle"))
        let data = try Data(contentsOf: Self.folder(edition).appendingPathComponent("Widgets/widget-samples.json"))
        let samples = try JSONDecoder().decode(Samples.self, from: data)
        for snapshot in [samples.firstLaunch, samples.sample] {
            #expect(snapshot.edition == store.edition)
            #expect(snapshot.schemaVersion == WidgetSnapshot.currentSchemaVersion)
        }
        #expect(samples.firstLaunch.place.ref == ref("GEN", 1, 1))
        #expect(samples.firstLaunch.place.title == store.format(ref("GEN", 1, 1)))
        #expect(samples.firstLaunch.place.excerpt == WidgetSnapshot.excerpt(store.verse(ref("GEN", 1, 1))?.original ?? "-"))
        #expect(samples.sample.place.title == store.format(ref("PSA", 23, 1)))
        #expect(samples.sample.place.chapterTitle == store.format(ch("PSA", 23)))
        let plan = try #require(samples.sample.plan)
        #expect(plan.dayTitle.isEmpty)   // named by the widget in the edition's language
        #expect(plan.readings.map(\.title) == ["1CH", "REV", "HAG", "JHN"].enumerated().map { i, book in
            store.format(ch(book, [4, 9, 1, 19][i]))
        })
        #expect(plan.next?.start == ref("REV", 9, 1))
        // In the edition's language, not the English name of the plan.
        #expect(plan.name != "M'Cheyne's calendar" && !plan.name.isEmpty)
    }

    @Test(arguments: editions) func siriHasAPhraseForEachActionInTheLanguage(_ edition: String) throws {
        guard Self.built(edition) else { return }
        let url = Self.folder(edition).appendingPathComponent("Bundle/AppShortcuts.xcstrings")
        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let strings = try #require(catalog?["strings"] as? [String: [String: Any]])
        #expect(strings.count == 10)
        let language = try #require(store(edition).language)
        for (key, entry) in strings {
            let unit = ((entry["localizations"] as? [String: Any])?[language] as? [String: Any])?["stringUnit"] as? [String: Any]
            let value = try #require(unit?["value"] as? String, "\(key) has no \(language) phrase")
            #expect(value.contains("${applicationName}"), "\(key) -> \(value)")
            #expect(key.contains("${book}") == value.contains("${book}"), "\(key) -> \(value)")
            #expect(value != key)
        }
    }

    private func store(_ edition: String) throws -> BibleStore {
        try BibleStore(directory: Self.folder(edition).appendingPathComponent("Bundle"))
    }
}
