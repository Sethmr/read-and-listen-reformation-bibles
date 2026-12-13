import Foundation
import Testing
@testable import GenevaCore

/// Asset packs on a small device: what is here, what was fetched and removed, and failures.
private actor ShelfPacks: NarrationFetching {
    var here: Set<String>
    var failing: [String: NarrationFetchError] = [:]
    private(set) var fetched: [String] = []
    private(set) var removed: [String] = []

    init(here: Set<String> = []) { self.here = here }

    func fail(_ book: String, with error: NarrationFetchError?) { failing[book] = error }
    func isOnDevice(book: String) async -> Bool { here.contains(book) }

    func fetch(book: String, progress: @escaping @Sendable (Double) -> Void) async throws {
        fetched.append(book)
        if here.contains(book) { return }
        progress(0.5)
        if let error = failing[book] { throw error }
        here.insert(book)
        progress(1)
    }

    func remove(book: String) async throws {
        removed.append(book)
        here.remove(book)
    }

    nonisolated func availableCapacity() -> Int64? { 10_000_000_000 }
}

private let books = ["GEN", "EXO", "LEV", "NUM", "DEU"]
private let sizes = NarrationSizes(voice: "test", books: ["GEN": 100, "EXO": 200, "LEV": 300, "NUM": 400, "DEU": 500])

private func tempDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("on-demand-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@MainActor
private func makeShelf(here: Set<String> = [], budget: Int64 = 600, dir: URL? = tempDirectory())
    async -> (NarrationOnDemand, ShelfPacks, Narration) {
    let packs = ShelfPacks(here: here)
    let narration = Narration(books: books, sizes: sizes, saveDirectory: dir)
    await narration.configure(source: .download, fetcher: packs, askIfUndecided: false)
    let shelf = NarrationOnDemand(narration: narration, fetcher: packs, saveDirectory: dir, budget: budget)
    return (shelf, packs, narration)
}

@MainActor
@Suite struct NarrationOnDemandTests {
    @Test func evictionsKeepTheMostRecentWithinTheBudget() {
        let out = NarrationOnDemand.evictions(recent: ["LEV", "GEN", "NUM"], onDevice: ["GEN", "LEV", "NUM", "DEU"],
                                              keep: ["EXO"], sizes: sizes.books, budget: 500)
        // LEV (300) and GEN (100) fit in 500; NUM (400) and DEU (not in recent: least recent) go.
        #expect(out == ["NUM", "DEU"])
    }

    @Test func evictionsNeverRemoveWhatIsKeptEvenOverBudget() {
        let out = NarrationOnDemand.evictions(recent: ["GEN"], onDevice: ["GEN", "DEU"], keep: ["DEU"],
                                              sizes: sizes.books, budget: 100)
        // DEU alone is over budget and stays; GEN no longer fits.
        #expect(out == ["GEN"])
    }

    @Test func booksMissingFromTheRecentListGoFirstFromTheEnd() {
        let out = NarrationOnDemand.evictions(recent: [], onDevice: ["GEN", "EXO", "LEV"], keep: [],
                                              sizes: sizes.books, budget: 300)
        // Ranked LEV, EXO, GEN (Bible order from the end): LEV fills the 300; the others go.
        #expect(out == ["EXO", "GEN"])
    }

    @Test func nothingIsDownloadedBeforeTheReaderAllowsIt() async {
        let (shelf, packs, _) = await makeShelf()
        #expect(shelf.needsConsent)
        #expect(await shelf.ensure("GEN") == false)
        #expect(await packs.fetched.isEmpty)
    }

    @Test func aChosenBookIsFetchedAndThenPlayable() async {
        let (shelf, packs, narration) = await makeShelf()
        shelf.allow()
        #expect(!shelf.needsConsent)
        #expect(await shelf.ensure("EXO"))
        #expect(narration.isOnDevice("EXO"))
        #expect(shelf.recent == ["EXO"])
        #expect(shelf.fetching == nil)
        #expect(await packs.fetched == ["EXO"])
        // Asking again needs no download.
        #expect(await shelf.ensure("EXO"))
        #expect(await packs.fetched == ["EXO"])
    }

    @Test func goingOverTheBudgetRemovesTheBooksNotUsedLately() async {
        let (shelf, packs, narration) = await makeShelf(budget: 600)
        shelf.allow()
        #expect(await shelf.ensure("GEN"))   // 100
        #expect(await shelf.ensure("EXO"))   // 300 in all
        #expect(await shelf.ensure("LEV"))   // 600 in all: fits exactly
        #expect(await packs.removed.isEmpty)
        // 400 more leaves 200: from the most recent down, LEV (300) does not fit, EXO (200) does,
        // and then GEN does not.
        #expect(await shelf.ensure("NUM"))
        #expect(Set(await packs.removed) == ["LEV", "GEN"])
        #expect(narration.isOnDevice("NUM"))
        #expect(narration.isOnDevice("EXO"))
        #expect(!narration.isOnDevice("LEV"))
        #expect(shelf.recent == ["NUM", "EXO"])
    }

    @Test func usingABookAgainKeepsItLonger() async {
        let (shelf, packs, _) = await makeShelf(budget: 600)
        shelf.allow()
        await shelf.ensure("GEN")
        await shelf.ensure("EXO")
        await shelf.ensure("GEN")            // GEN is the most recent again
        await shelf.ensure("NUM")            // 400: GEN (100) still fits, EXO (200) does not
        #expect(await packs.removed == ["EXO"])
        #expect(shelf.recent == ["NUM", "GEN"])
    }

    @Test func aFailedDownloadSaysWhyAndTheNextTryClearsIt() async {
        let (shelf, packs, narration) = await makeShelf()
        shelf.allow()
        await packs.fail("DEU", with: .offline)
        #expect(await shelf.ensure("DEU") == false)
        #expect(shelf.failure == .offline)
        #expect(!narration.isOnDevice("DEU"))
        await packs.fail("DEU", with: nil)
        #expect(await shelf.ensure("DEU"))
        #expect(shelf.failure == nil)
    }

    @Test func theAnswerAndTheRecentBooksAreKeptOverARelaunch() async {
        let dir = tempDirectory()
        let (shelf, packs, _) = await makeShelf(dir: dir)
        shelf.allow()
        await shelf.ensure("LEV")
        let narration = Narration(books: books, sizes: sizes, saveDirectory: dir)
        await narration.configure(source: .download, fetcher: packs, askIfUndecided: false)
        let again = NarrationOnDemand(narration: narration, fetcher: packs, saveDirectory: dir)
        #expect(again.allowed)
        #expect(again.recent == ["LEV"])
        #expect(again.isReady("LEV"))
    }

    @Test func withdrawingRemovesEveryBook() async {
        let (shelf, packs, narration) = await makeShelf()
        shelf.allow()
        await shelf.ensure("GEN")
        await shelf.ensure("EXO")
        await shelf.withdraw()
        #expect(!shelf.allowed)
        #expect(narration.booksOnDevice == 0)
        #expect(Set(await packs.removed) == ["GEN", "EXO"])
        #expect(await shelf.ensure("GEN") == false)
    }

    @Test func narrationInsideTheAppIsAlwaysReady() async {
        let narration = Narration(books: books, sizes: sizes, saveDirectory: nil)
        await narration.configure(source: .inApp)
        let shelf = NarrationOnDemand(narration: narration, fetcher: nil, saveDirectory: nil)
        #expect(!shelf.needsConsent)
        #expect(await shelf.ensure("DEU"))
    }

    @Test func theOnDemandCardIsNeverTheWholeDownload() async {
        // A wanted whole download is the iPhone's; on demand the choice stays as it was, so a
        // relaunch never starts downloading all 66 books.
        let (shelf, packs, narration) = await makeShelf()
        shelf.allow()
        await shelf.ensure("GEN")
        #expect(narration.choice == .undecided)
        await narration.refresh(askIfUndecided: false)
        #expect(narration.phase != .downloading)
        #expect(await packs.fetched == ["GEN"])
    }
}

@Suite struct ReadAlongTextTests {
    @Test func wordsAreSplitAsTheVoiceCountsThem() {
        #expect(ReadAlongVerse.words(of: "In the beginning God") == ["In", "the", "beginning", "God"])
        // A double space keeps an empty word, as the timing file does.
        #expect(ReadAlongVerse.words(of: "a  b").count == 3)
    }

    @MainActor @Test func paceSnapsToTheNearest() {
        #expect(ReadAlongPace(rate: 2) == .faster)
        #expect(ReadAlongPace(rate: 0.75) == .slower)
        #expect(ReadAlongPace(rate: 1.1) == .normal)
        for pace in ReadAlongPace.allCases { #expect(ListeningModel.rates.contains(pace.rawValue)) }
    }

    @Test func textSizesStepWithinTheirEnds() {
        #expect(ReadAlongTextSize.largest.larger() == .largest)
        #expect(ReadAlongTextSize.medium.smaller() == .medium)
        #expect(ReadAlongTextSize.large.larger() == .larger)
        let points = ReadAlongTextSize.allCases.map(\.televisionPoints)
        #expect(points == points.sorted())
        #expect(points.first! > 29)
    }

    @MainActor
    @Test func aChapterBecomesVersesOfWordsInTheReadersSpelling() {
        let model = AppModel.preview()
        let verses = model.readAlongVerses(ChapterRef(book: "GEN", chapter: 1))
        #expect(!verses.isEmpty)
        #expect(verses[0].ref == VerseRef(book: "GEN", chapter: 1, verse: 1))
        #expect(verses[0].words.first == "In")
        #expect(model.readAlongVerses(ChapterRef(book: "GEN", chapter: 999)).isEmpty)
    }

    /// The read-along draws the spoken word in the page colour on a solid accent pill, for a
    /// child following from across the room: it must read at least as well as body text does.
    @Test(arguments: Theme.allCases)
    func spokenWordContrast(_ theme: Theme) {
        let p = theme.palette
        #expect(RGBColor.contrast(p.background, p.accent) >= 6.5, "\(theme)")
    }
}
