import Foundation
import Testing
@testable import GenevaCore

/// A stand-in for the system's asset packs: books on the device, books that fail, free space.
private actor FakePacks: NarrationFetching {
    var here: Set<String>
    var failing: [String: NarrationFetchError] = [:]
    /// Books whose fetch waits until `release` is called (to look at the state mid-download).
    var held: Set<String> = []
    private var waiting: [String: CheckedContinuation<Void, Never>] = [:]
    private(set) var fetched: [String] = []
    private(set) var removed: [String] = []
    nonisolated let capacity: Int64?

    init(here: Set<String> = [], capacity: Int64? = 10_000_000_000) {
        self.here = here
        self.capacity = capacity
    }

    func fail(_ book: String, with error: NarrationFetchError?) { failing[book] = error }
    func hold(_ book: String) { held.insert(book) }
    func release(_ book: String) {
        held.remove(book)
        waiting.removeValue(forKey: book)?.resume()
    }
    func isWaiting(_ book: String) -> Bool { waiting[book] != nil }

    func isOnDevice(book: String) async -> Bool { here.contains(book) }

    func fetch(book: String, progress: @escaping @Sendable (Double) -> Void) async throws {
        fetched.append(book)
        if here.contains(book) { return }
        progress(0.5)
        if held.contains(book) {
            await withCheckedContinuation { waiting[book] = $0 }
        }
        if let error = failing[book] { throw error }
        here.insert(book)
        progress(1)
    }

    func remove(book: String) async throws {
        removed.append(book)
        here.remove(book)
    }

    nonisolated func availableCapacity() -> Int64? { capacity }
}

private let books = ["GEN", "EXO", "LEV", "NUM", "DEU"]
private let sizes = NarrationSizes(voice: "test", books: ["GEN": 100, "EXO": 200, "LEV": 300, "NUM": 400, "DEU": 500],
                                   seconds: 290_000)

/// Yields until `condition` holds; false only if it never does within 20 seconds (a bound for a
/// broken build to fail rather than hang, not a timing the test relies on).
private func eventually(_ condition: @Sendable () async -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(20)
    while ContinuousClock.now < deadline {
        if await condition() { return true }
        await Task.yield()
    }
    return false
}

private func tempDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("narration-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@MainActor
@Suite struct NarrationTests {
    @Test func orderStartsAtTheReadersBookAndWrapsRound() {
        let missing: Set = ["GEN", "LEV", "NUM", "DEU"]
        #expect(Narration.order(books: books, missing: missing, first: "NUM") == ["NUM", "DEU", "GEN", "LEV"])
        #expect(Narration.order(books: books, missing: missing, first: nil) == ["GEN", "LEV", "NUM", "DEU"])
        // A first book already on the device: plain order.
        #expect(Narration.order(books: books, missing: missing, first: "EXO") == ["GEN", "LEV", "NUM", "DEU"])
    }

    @Test func sizesGiveTheTotalAndRoundedHours() {
        #expect(sizes.total == 1500)
        #expect(sizes.roundedHours == 80)
        #expect(NarrationSizes(voice: "", books: [:], seconds: 30_000).roundedHours == nil)
    }

    @Test func aBuildWithTheAudioInsideNeverAsks() async {
        let narration = Narration(books: books, sizes: sizes, saveDirectory: nil)
        await narration.configure(source: .inApp)
        #expect(!narration.shouldAskAtLaunch)
        #expect(!narration.offerShown)
        #expect(narration.isOnDevice("DEU"))
        #expect(narration.phase == .complete)
        narration.offer()
        #expect(!narration.offerShown)
    }

    @Test func aFreshInstallAsksOnceAndStatesTheSize() async {
        let dir = tempDirectory()
        let narration = Narration(books: books, sizes: sizes, saveDirectory: dir)
        await narration.configure(source: .download, fetcher: FakePacks())
        #expect(narration.shouldAskAtLaunch)
        #expect(narration.offerShown)
        #expect(!narration.hadNarrationInApp)
        #expect(narration.remainingBytes == 1500)
        #expect(!narration.isOnDevice("GEN"))

        narration.decline()
        #expect(narration.choice == .declined)
        // Declining is remembered: the next launch does not ask again.
        let next = Narration(books: books, sizes: sizes, saveDirectory: dir)
        await next.configure(source: .download, fetcher: FakePacks())
        #expect(!next.shouldAskAtLaunch)
        #expect(!next.offerShown)
        // A listen button still offers it.
        next.offer()
        #expect(next.offerShown)
    }

    @Test func anUpdateFromTheBundledNarrationSaysSo() async {
        let narration = Narration(books: books, sizes: sizes, saveDirectory: tempDirectory(), foundOlderState: true)
        await narration.configure(source: .download, fetcher: FakePacks())
        #expect(narration.hadNarrationInApp)
        narration.download()
        #expect(!narration.hadNarrationInApp)
    }

    @Test func aScriptedLaunchDoesNotShowTheCard() async {
        let narration = Narration(books: books, sizes: sizes, saveDirectory: nil)
        await narration.configure(source: .download, fetcher: FakePacks(), askIfUndecided: false)
        #expect(narration.shouldAskAtLaunch)
        #expect(!narration.offerShown)
    }

    /// Every book is held at the fake store and let go one at a time, so the order is the code's
    /// and not the scheduler's. Two run at once: LEV and NUM first (the two start together, so
    /// either may reach the store first), then each freed slot takes the next book in order,
    /// wrapping round to the books before the reader's place: DEU, GEN, EXO.
    @Test func yesDownloadsEveryBookFromTheReadersPlace() async throws {
        let packs = FakePacks()
        for book in books { await packs.hold(book) }
        let narration = Narration(books: books, sizes: sizes, saveDirectory: tempDirectory())
        await narration.configure(source: .download, fetcher: packs)
        narration.download(startingWith: "LEV")
        #expect(narration.phase == .downloading)

        let bothStarted = await eventually {
            let lev = await packs.isWaiting("LEV")
            let num = await packs.isWaiting("NUM")
            return lev && num
        }
        try #require(bothStarted)
        #expect(Set(await packs.fetched) == ["LEV", "NUM"])
        #expect(await packs.fetched.count == 2)

        // Each book let go frees one slot, and the next book in order takes it.
        for (done, next) in [("LEV", "DEU"), ("NUM", "GEN"), ("DEU", "EXO")] {
            await packs.release(done)
            let started = await eventually { await packs.isWaiting(next) }
            try #require(started, "\(next) did not start after \(done)")
            #expect(await packs.fetched.last == next)
        }
        #expect(await packs.fetched.count == books.count)
        for book in ["GEN", "EXO"] { await packs.release(book) }

        await narration.waitForDownload()
        #expect(narration.phase == .complete)
        #expect(narration.isComplete)
        #expect(narration.fraction == 1)
        #expect(narration.bytesDone == 1500)
        let fetched = await packs.fetched
        #expect(Set(fetched) == Set(books))
        #expect(fetched.count == books.count)
    }

    @Test func aBookCanBePlayedAsSoonAsItArrives() async {
        let packs = FakePacks()
        await packs.hold("EXO")
        let narration = Narration(books: books, sizes: sizes, saveDirectory: nil)
        await narration.configure(source: .download, fetcher: packs)
        narration.download(startingWith: "GEN")
        while !(await packs.isWaiting("EXO")) { await Task.yield() }
        // GEN and the books after EXO came down while EXO is still on its way.
        while narration.booksOnDevice < 4 { await Task.yield() }
        #expect(narration.isOnDevice("GEN"))
        #expect(!narration.isOnDevice("EXO"))
        #expect(narration.phase == .downloading)
        #expect(narration.bytesDone >= 1300)
        await packs.release("EXO")
        await narration.waitForDownload()
        #expect(narration.phase == .complete)
    }

    @Test func aRelaunchCarriesOnAWantedDownload() async {
        let dir = tempDirectory()
        // First launch: yes, then the app is killed after two books.
        let packs = FakePacks(here: ["GEN", "EXO"])
        let first = Narration(books: books, sizes: sizes, saveDirectory: dir)
        await first.configure(source: .download, fetcher: FakePacks(here: ["GEN", "EXO"]))
        first.download()
        // (The first run is not awaited: a kill leaves the choice saved and the packs half there.)

        let second = Narration(books: books, sizes: sizes, saveDirectory: dir)
        #expect(second.choice == .wanted)
        await second.configure(source: .download, fetcher: packs)
        #expect(!second.offerShown)
        #expect(second.phase == .downloading)
        await second.waitForDownload()
        #expect(second.phase == .complete)
        let fetched = await packs.fetched
        // Only what was missing is asked for.
        #expect(Set(fetched) == ["LEV", "NUM", "DEU"])
        await first.waitForDownload()
    }

    @Test func everythingAlreadyHereIsComplete() async {
        let narration = Narration(books: books, sizes: sizes, saveDirectory: nil)
        await narration.configure(source: .download, fetcher: FakePacks(here: Set(books)))
        #expect(narration.phase == .complete)
        #expect(!narration.offerShown)
        #expect(narration.isOnDevice("DEU"))
    }

    @Test func tooLittleSpaceStopsBeforeStartingAndSaysHowMuch() async {
        let packs = FakePacks(capacity: 1000)
        let narration = Narration(books: books, sizes: sizes, saveDirectory: nil)
        await narration.configure(source: .download, fetcher: packs)
        narration.download()
        #expect(narration.phase == .needsSpace(needed: 1500 + Narration.spaceMargin - 1000))
        #expect(await packs.fetched.isEmpty)
        #expect(narration.choice == .wanted)
    }

    @Test func spaceRunningOutMidwayStopsWithWhatArrived() async {
        let packs = FakePacks()
        await packs.fail("NUM", with: .notEnoughSpace)
        let narration = Narration(books: books, sizes: sizes, saveDirectory: nil)
        await narration.configure(source: .download, fetcher: packs)
        narration.download()
        await narration.waitForDownload()
        guard case .needsSpace = narration.phase else {
            Issue.record("expected needsSpace, got \(narration.phase)")
            return
        }
        #expect(narration.isOnDevice("GEN"))
        #expect(!narration.isOnDevice("NUM"))
        // Try again once space is freed.
        await packs.fail("NUM", with: nil)
        narration.resume()
        await narration.waitForDownload()
        #expect(narration.phase == .complete)
    }

    @Test func goingOfflineSaysSoAndTryAgainCarriesOn() async {
        let packs = FakePacks()
        await packs.fail("GEN", with: .offline)
        let narration = Narration(books: books, sizes: sizes, saveDirectory: nil)
        await narration.configure(source: .download, fetcher: packs)
        narration.download(startingWith: "GEN")
        await narration.waitForDownload()
        guard case .failed(let message) = narration.phase else {
            Issue.record("expected failed, got \(narration.phase)")
            return
        }
        #expect(message.contains("internet"))
        #expect(narration.choice == .wanted)
        await packs.fail("GEN", with: nil)
        narration.download()
        await narration.waitForDownload()
        #expect(narration.phase == .complete)
    }

    @Test func notNowStopsTheDownloadAndKeepsWhatArrived() async {
        let packs = FakePacks()
        await packs.hold("EXO")
        let narration = Narration(books: books, sizes: sizes, saveDirectory: nil)
        await narration.configure(source: .download, fetcher: packs)
        narration.download(startingWith: "GEN")
        while !(await packs.isWaiting("EXO")) { await Task.yield() }
        narration.decline()
        #expect(narration.phase == .idle)
        #expect(narration.choice == .declined)
        await packs.release("EXO")
        await Task.yield()
        // The cancelled run does not bring the phase back.
        #expect(narration.phase == .idle)
    }

    @Test func removeAllGivesTheSpaceBack() async {
        let packs = FakePacks(here: Set(books))
        let narration = Narration(books: books, sizes: sizes, saveDirectory: nil)
        await narration.configure(source: .download, fetcher: packs)
        await narration.removeAll()
        #expect(narration.booksOnDevice == 0)
        #expect(narration.bytesDone == 0)
        #expect(narration.choice == .declined)
        #expect(narration.phase == .idle)
        #expect(Set(await packs.removed) == Set(books))
    }

    @Test func planOffersMissingNarrationAndPlaysAfterDownload() async throws {
        let fixture = ListeningQueueTests()
        let model = fixture.makeModel(nil)
        let plan = try fixture.plan(model, "year") // Day 1 is Exodus 1 alone.
        model.startPlan(plan)
        await model.narration.configure(source: .download, fetcher: FakePacks(), askIfUndecided: false)
        let before = model.planProgress
        #expect(!model.narration.offerShown)
        #expect(model.canListen(to: plan, day: 1))
        #expect(!model.listen(to: plan, day: 1, title: "Day 1"))
        #expect(model.listening.problem == .notDownloaded(book: "EXO"))
        #expect(model.narration.offerShown)
        #expect(!model.listening.isActive)
        #expect(model.planProgress == before)

        model.narration.download(startingWith: "EXO")
        try #require(await eventually { await model.narration.isComplete })
        #expect(model.listen(to: plan, day: 1, title: "Day 1"))
        #expect(model.listening.isPlaying)
        #expect(model.listening.problem == nil)
    }

    @Test func planPlaysAvailablePartWithoutOfferingDownload() async throws {
        let fixture = ListeningQueueTests()
        let model = fixture.makeModel(nil)
        let plan = try fixture.plan(model) // Genesis 1, Exodus 1, Genesis 2.
        model.startPlan(plan)
        await model.narration.configure(source: .download, fetcher: FakePacks(here: ["EXO"]), askIfUndecided: false)
        #expect(model.listen(to: plan, day: 1, title: "Day 1"))
        #expect(model.listening.currentVerse?.book == "EXO")
        #expect(!model.narration.offerShown)
    }

    @Test func listeningRefusesABookNotDownloadedAndOffersIt() async throws {
        let model = AppModel(store: .sample, saveDirectory: nil, timing: TimingStore(bookIDs: ["GEN"], timings: [
            BookTiming(id: "GEN", voice: "test", tracks: [
                TrackTiming(file: "GEN-001", ms: 4000, verses: [VerseTiming(chapter: 1, verse: 1, startMs: 0, wordTimes: [0, 500])])
            ])
        ]))
        model.listening.attach(FakePlayer())
        await model.narration.configure(source: .download, fetcher: FakePacks(), askIfUndecided: false)
        let verse = VerseRef(book: "GEN", chapter: 1, verse: 1)
        #expect(model.needsNarrationDownload(at: verse))
        #expect(!model.listening.canListen(at: verse))
        #expect(!model.listening.start(at: verse))
        #expect(model.listening.problem == .notDownloaded(book: "GEN"))
        #expect(model.narration.offerShown)
    }
}

@MainActor
@Suite struct NarrationRecordTests {
    @Test func theBooksOnTheDeviceAreKnownAtOnceAfterARelaunch() async {
        let dir = tempDirectory()
        let first = Narration(books: books, sizes: sizes, saveDirectory: dir)
        await first.configure(source: .download, fetcher: FakePacks(here: ["GEN", "EXO"]))
        // Before the next launch has asked the system anything, a play at launch (lock screen,
        // CarPlay) already finds Genesis.
        let next = Narration(books: books, sizes: sizes, saveDirectory: dir)
        #expect(next.onDevice == ["GEN", "EXO"])
        // The system is still the judge once asked.
        await next.configure(source: .download, fetcher: FakePacks(here: ["GEN"]))
        #expect(next.onDevice == ["GEN"])
    }

    @Test func aFreshInstallRelaunchedBeforeAnsweringIsNotAnUpdate() async {
        let dir = tempDirectory()
        // First launch of a new install: no reading state yet.
        let first = Narration(books: books, sizes: sizes, saveDirectory: dir, foundOlderState: false)
        await first.configure(source: .download, fetcher: FakePacks(), askIfUndecided: false)
        #expect(!first.hadNarrationInApp)
        // The second launch finds the reading state the first one saved.
        let second = Narration(books: books, sizes: sizes, saveDirectory: dir, foundOlderState: true)
        await second.configure(source: .download, fetcher: FakePacks(), askIfUndecided: false)
        #expect(!second.hadNarrationInApp)
    }

    @Test func anUpdateIsStillAnUpdateOnItsSecondLaunch() async {
        let dir = tempDirectory()
        let first = Narration(books: books, sizes: sizes, saveDirectory: dir, foundOlderState: true)
        await first.configure(source: .download, fetcher: FakePacks(), askIfUndecided: false)
        #expect(first.hadNarrationInApp)
        let second = Narration(books: books, sizes: sizes, saveDirectory: dir, foundOlderState: true)
        await second.configure(source: .download, fetcher: FakePacks(), askIfUndecided: false)
        #expect(second.hadNarrationInApp)
    }
}
