#if DEBUG
import CarPlay
import GenevaCore

/// `-genevaCarPlayCheck "ps 23"`: builds the car screen's lists with no car connected and prints
/// them, opens the book of that chapter as tapping it would, then starts the chapter as tapping
/// its row would and prints what listening does. The simulator only connects a car from Device
/// Hub's menu, so this is how the lists and their actions are checked from a script:
///
///     xcrun simctl launch --console-pty <udid> com.manugames.geneva -genevaCarPlayCheck "ps 23"
///
/// `-genevaCarPlayRowLimit 40` acts as a car that lists 40 rows. Lines start with "CARPLAY". Nothing is saved that a reader's own listening would not save.
enum CarPlayDebugCheck {
    private static var library: CarPlayLibrary?

    static func run(model: AppModel) {
        guard let text = UserDefaults.standard.string(forKey: "genevaCarPlayCheck"),
              let target = model.parser.parse(text)?.target else { return }
        let library = CarPlayLibrary(model: model, interface: nil)
        self.library = library
        say("max items \(CPListTemplate.maximumItemCount), max sections \(CPListTemplate.maximumSectionCount), row limit used \(CarPlayLibrary.rowLimit)")
        say("root title \"\(library.root.title ?? "")\"")
        printSections(library.rootSections())

        guard let book = model.store.book(target.book) else { return say("no book \(target.book)") }
        var lastPushed: CPListTemplate?
        library.debugPushed = { template in
            guard let list = template as? CPListTemplate else { return say("pushed \(type(of: template))") }
            lastPushed = list
            say("pushed list \"\(list.title ?? "")\"")
            printSections(list.sections)
        }
        library.openBook(book) {
            say("book opened")
            // A book that came as runs of chapters: tap the first run, as a driver would.
            if let run = lastPushed?.sections.first?.items.first as? CPListItem, run.text?.contains("–") == true {
                say("tapping run \"\(run.text ?? "")\"")
                run.handler?(run) {}
            }
            let chapter = target.chapterRef
            library.listen(to: chapter)
            Task {
                try? await Task.sleep(for: .seconds(3))
                let l = model.listening
                say("after tap: active \(l.isActive) playing \(l.isPlaying) verse \(l.currentVerse.map { "\($0)" } ?? "-") problem \(l.problem.map { $0.message } ?? "-")")
                say("root after tap:")
                printSections(library.rootSections())
                l.pause()
                try? await Task.sleep(for: .seconds(1))
                say("after pause: playing \(l.isPlaying)")
                printSections(library.rootSections())
            }
        }
    }

    private static func printSections(_ sections: [CPListSection]) {
        for section in sections {
            let rows = section.items.compactMap { $0 as? CPListItem }
            let shown = rows.count <= 6 ? rows.map(describe) : rows.prefix(4).map(describe) + ["…"] + rows.suffix(2).map(describe)
            say("  [\(section.header ?? "-")] \(rows.count) rows: \(shown.joined(separator: " | "))")
            for row in rows where row.isPlaying { say("    playing mark on \"\(row.text ?? "")\"") }
            for row in rows where !row.isEnabled { say("    disabled \"\(row.text ?? "")\"") }
        }
    }

    private static func describe(_ item: CPListItem) -> String {
        [item.text, item.detailText].compactMap { $0 }.joined(separator: " / ")
    }

    private static func say(_ line: String) { print("CARPLAY \(line)") }
}
#endif
