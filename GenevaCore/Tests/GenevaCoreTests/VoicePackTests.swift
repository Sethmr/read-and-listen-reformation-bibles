import Foundation
import Testing
@testable import GenevaCore

// Fixture timing (Fixture/timing-*.json, written by a script from the fixture text): every track
// starts its first verse at 1000 ms; word i of a verse starting at S runs S+200+400i to
// S+500+400i; the next verse starts 500 ms after the last word ends.
// GEN-001: 1:1-5 (1:3 starts 15400, 11 words); GEN-002: 2:1, 2:2, 2:4; GEN-050: 50:26;
// EXO-001: 1:1-2; REV-022: 22:20-21. No other book has a voice.

@Suite struct TimingStoreTests {
    let timing = TimingStore(store: Fixture.store)

    @Test func availabilityAndMissingBooks() {
        #expect(timing.isAvailable)
        #expect(timing.booksWithTiming == ["GEN", "EXO", "REV"])
        #expect(timing.hasTiming("GEN") && !timing.hasTiming("PSA"))
        #expect(timing.locate(ref("PSA", 23, 1)) == nil)
        #expect(throws: TimingStoreError.noTiming(book: "PSA")) { try timing.timing(of: "PSA") }
        #expect(TimingStore(store: .sample).isAvailable == false)
        #expect(TimingStore.empty.firstTrack == nil)
    }

    @Test func locatesAVerse() throws {
        let loc = try #require(timing.locate(ref("GEN", 1, 3)))
        #expect(loc.file == "GEN-001")
        #expect(loc.track == TrackID(book: "GEN", index: 0))
        #expect(loc.trackMs == 37700)
        #expect(loc.startMs == 15400)
        #expect(loc.verseIndex == 2)
        #expect(timing.locate(ref("GEN", 2, 3)) == nil) // the source skips 2:3
        #expect(timing.wordStartMs(ref("GEN", 1, 1), word: 3) == 2400)
        #expect(timing.wordStartMs(ref("GEN", 1, 1), word: 10) == nil)
        #expect(try timing.timing(of: "GEN").voice == "fixture")
    }

    @Test func spokenPositionByTime() throws {
        let t = TrackID(book: "GEN", index: 0)
        func at(_ ms: Int) -> (VerseRef, Int?) {
            let p = timing.position(in: t, atMs: ms)!
            return (p.verse, p.word)
        }
        #expect(at(0) == (ref("GEN", 1, 1), nil))        // before the first verse
        #expect(at(1199) == (ref("GEN", 1, 1), nil))     // verse started, first word not yet
        #expect(at(1200) == (ref("GEN", 1, 1), 0))
        #expect(at(1550) == (ref("GEN", 1, 1), 0))       // between words: the last spoken stays
        #expect(at(1600) == (ref("GEN", 1, 1), 1))
        #expect(at(5300) == (ref("GEN", 1, 1), 9))       // after the verse's last word
        #expect(at(5600) == (ref("GEN", 1, 1), 9))       // 1:2 started, its first word not yet: no blink
        #expect(at(5799) == (ref("GEN", 1, 1), 9))
        #expect(at(5800) == (ref("GEN", 1, 2), 0))
        #expect(at(15400) == (ref("GEN", 1, 2), 22))
        #expect(at(15600) == (ref("GEN", 1, 3), 0))
        #expect(at(999_999) == (ref("GEN", 1, 5), 21))
        #expect(timing.position(in: TrackID(book: "GEN", index: 9), atMs: 0) == nil)
        #expect(timing.position(in: TrackID(book: "PSA", index: 0), atMs: 0) == nil)
    }

    @Test func theMarkStaysOnTheLastWordUntilTheNextVerseSpeaks() throws {
        let track = TrackID(book: "RUT", index: 0)
        let t = TimingStore(bookIDs: ["RUT"], timings: [
            BookTiming(id: "RUT", voice: "v", tracks: [TrackTiming(file: "ruth", ms: 9000, verses: [
                VerseTiming(chapter: 1, verse: 1, startMs: 2000, wordTimes: [2350, 2500, 2600, 2900]),
                VerseTiming(chapter: 1, verse: 2, startMs: 3200, wordTimes: [3550, 3700]),
                VerseTiming(chapter: 1, verse: 3, startMs: 4000, wordTimes: []), // no words to stay on
                VerseTiming(chapter: 1, verse: 4, startMs: 5000, wordTimes: [5350, 5500]),
            ])]),
        ])
        func at(_ ms: Int) throws -> SpokenPosition { try #require(t.position(in: track, atMs: ms)) }
        // The heading before the first verse, and the first verse's own lead-in: no word yet.
        #expect(try at(0) == SpokenPosition(verse: ref("RUT", 1, 1), verseIndex: 0, word: nil))
        #expect(try at(2000) == SpokenPosition(verse: ref("RUT", 1, 1), verseIndex: 0, word: nil))
        #expect(try at(2350) == SpokenPosition(verse: ref("RUT", 1, 1), verseIndex: 0, word: 0))
        // From 1:2's start until its first word, still 1:1 on its last word.
        #expect(try at(3199) == SpokenPosition(verse: ref("RUT", 1, 1), verseIndex: 0, word: 1))
        #expect(try at(3200) == SpokenPosition(verse: ref("RUT", 1, 1), verseIndex: 0, word: 1))
        #expect(try at(3549) == SpokenPosition(verse: ref("RUT", 1, 1), verseIndex: 0, word: 1))
        #expect(try at(3550) == SpokenPosition(verse: ref("RUT", 1, 2), verseIndex: 1, word: 0))
        // A verse with no words takes the place at its start, as before.
        #expect(try at(4000) == SpokenPosition(verse: ref("RUT", 1, 3), verseIndex: 2, word: nil))
        // After it there is no last word to stay on: the next verse, no word, as before.
        #expect(try at(5000) == SpokenPosition(verse: ref("RUT", 1, 4), verseIndex: 3, word: nil))
        #expect(try at(5350) == SpokenPosition(verse: ref("RUT", 1, 4), verseIndex: 3, word: 0))
    }

    @Test func onlyTheBooksUsedLastStayInMemory() throws {
        let ids = ["GEN", "EXO", "LEV", "NUM", "DEU"]
        let books = ids.map { id in
            BookTiming(id: id, voice: "v", tracks: [TrackTiming(file: "\(id)-001", ms: 1000, verses: [
                VerseTiming(chapter: 1, verse: 1, startMs: 0, wordTimes: [100, 200]),
            ])])
        }
        let dir = Fixture.tempDirectory()
        for book in books {
            try JSONEncoder().encode(book).write(to: dir.appendingPathComponent("timing-\(book.id).json"))
        }
        let t = TimingStore(directory: dir, bookIDs: ids)
        #expect(t.booksWithTiming == Set(ids) && t.loadedBookIDs.isEmpty)
        #expect(TimingStore.cachedBookLimit == 3)
        for id in ids { #expect(t.locate(ref(id, 1, 1))?.file == "\(id)-001") }
        #expect(t.loadedBookIDs == ["LEV", "NUM", "DEU"])
        // A book in use is kept: LEV is used again, so reading GEN drops NUM.
        #expect(t.locate(ref("LEV", 1, 1)) != nil)
        #expect(t.locate(ref("GEN", 1, 1)) != nil)
        #expect(t.loadedBookIDs == ["DEU", "LEV", "GEN"])
        // A dropped book is read again when it is asked for.
        #expect(t.locate(ref("NUM", 1, 1))?.file == "NUM-001")
        #expect(t.loadedBookIDs == ["LEV", "GEN", "NUM"])
        #expect(t.verse(after: ref("GEN", 1, 1)) == ref("EXO", 1, 1))
        #expect(t.loadedBookIDs.count == 3)

        // Timings handed over in memory have no file to come back from and are never dropped.
        let memory = TimingStore(bookIDs: ids, timings: books)
        for id in ids { #expect(memory.locate(ref(id, 1, 1)) != nil) }
        #expect(memory.loadedBookIDs == Set(ids))
    }

    @Test func trackOrderAcrossBooks() {
        let gen0 = TrackID(book: "GEN", index: 0)
        #expect(timing.firstTrack == gen0)
        #expect(timing.lastTrack == TrackID(book: "REV", index: 0))
        #expect(timing.track(before: gen0) == nil)
        #expect(timing.track(after: gen0) == TrackID(book: "GEN", index: 1))
        #expect(timing.track(after: TrackID(book: "GEN", index: 2)) == TrackID(book: "EXO", index: 0))
        // Books with no voice are passed over.
        #expect(timing.track(after: TrackID(book: "EXO", index: 0)) == TrackID(book: "REV", index: 0))
        #expect(timing.track(before: TrackID(book: "REV", index: 0)) == TrackID(book: "EXO", index: 0))
        #expect(timing.track(before: TrackID(book: "EXO", index: 0)) == TrackID(book: "GEN", index: 2))
        #expect(timing.track(after: TrackID(book: "REV", index: 0)) == nil)
        #expect(timing.track(TrackID(book: "GEN", index: 1))?.file == "GEN-002")
        #expect(timing.nextBookWithTiming(after: "GEN") == "EXO")
        #expect(timing.nextBookWithTiming(after: "REV") == nil)
        #expect(timing.isLastTrackOfBook(TrackID(book: "GEN", index: 2)))
        #expect(!timing.isLastTrackOfBook(gen0))
    }

    @Test func versesInListeningOrder() {
        #expect(timing.verse(after: ref("GEN", 1, 3)) == ref("GEN", 1, 4))
        #expect(timing.verse(after: ref("GEN", 1, 5)) == ref("GEN", 2, 1))
        #expect(timing.verse(after: ref("GEN", 2, 2)) == ref("GEN", 2, 4))
        #expect(timing.verse(after: ref("GEN", 50, 26)) == ref("EXO", 1, 1))
        #expect(timing.verse(before: ref("EXO", 1, 1)) == ref("GEN", 50, 26))
        #expect(timing.verse(before: ref("GEN", 2, 1)) == ref("GEN", 1, 5))
        #expect(timing.verse(before: ref("GEN", 1, 1)) == nil)
        #expect(timing.verse(after: ref("REV", 22, 21)) == nil)
        #expect(timing.verse(after: ref("PSA", 23, 1)) == nil)

        #expect(timing.chapterStart(containing: ref("GEN", 2, 4)) == ref("GEN", 2, 1))
        #expect(timing.nextChapterStart(after: ref("GEN", 1, 3)) == ref("GEN", 2, 1))
        #expect(timing.nextChapterStart(after: ref("GEN", 50, 26)) == ref("EXO", 1, 1))
        #expect(timing.nextChapterStart(after: ref("REV", 22, 20)) == nil)
        #expect(timing.previousChapterStart(before: ref("GEN", 2, 2)) == ref("GEN", 1, 1))
        #expect(timing.previousChapterStart(before: ref("EXO", 1, 2)) == ref("GEN", 50, 26))
        #expect(timing.previousChapterStart(before: ref("GEN", 1, 4)) == nil)
    }

    @Test func aTrackMayHoldMoreThanOneChapter() throws {
        let t = TimingStore(bookIDs: ["RUT", "JON"], timings: [
            BookTiming(id: "RUT", voice: "v", tracks: [TrackTiming(file: "ruth", ms: 9000, verses: [
                VerseTiming(chapter: 1, verse: 1, startMs: 0, wordTimes: [100, 200, 300, 400]),
                VerseTiming(chapter: 2, verse: 1, startMs: 1000, wordTimes: [1100, 1200]),
            ])]),
        ])
        #expect(t.hasTiming("RUT") && !t.hasTiming("JON"))
        #expect(t.position(in: TrackID(book: "RUT", index: 0), atMs: 350)?.word == 1)
        #expect(t.position(in: TrackID(book: "RUT", index: 0), atMs: 1150)?.verse == ref("RUT", 2, 1))
        #expect(t.nextChapterStart(after: ref("RUT", 1, 1)) == ref("RUT", 2, 1))
        #expect(t.verse(after: ref("RUT", 2, 1)) == nil)
        #expect(t.locate(ref("RUT", 2, 1))?.file == "ruth")
    }

    @Test func verseTimingCodingAndSearch() throws {
        let json = #"[3,16,500,[600,700,700,900,950,990,1]]"#
        let v = try JSONDecoder().decode(VerseTiming.self, from: Data(json.utf8))
        #expect(v.chapter == 3 && v.verse == 16 && v.startMs == 500)
        #expect(v.wordCount == 3) // the stray odd value is dropped
        #expect(v.word(atMs: 599) == nil)
        #expect(v.word(atMs: 699) == 0)
        #expect(v.word(atMs: 700) == 1)
        #expect(v.word(atMs: 940) == 1)
        #expect(v.word(atMs: 5000) == 2)
        #expect(v.wordEndMs(1) == 900)
        let again = try JSONDecoder().decode(VerseTiming.self, from: JSONEncoder().encode(v))
        #expect(again == v)
    }

    @Test func anUnreadableTimingFileMeansNoVoiceForThatBook() throws {
        let dir = Fixture.tempDirectory()
        try Data("{\"id\":\"GEN\",\"tra".utf8).write(to: dir.appendingPathComponent("timing-GEN.json"))
        let t = TimingStore(directory: dir, bookIDs: ["GEN", "EXO"])
        #expect(t.hasTiming("GEN"))
        #expect(t.locate(ref("GEN", 1, 1)) == nil)
        #expect(t.firstTrack == nil)
        #expect(throws: TimingStoreError.self) { try t.timing(of: "GEN") }
    }
}

@Suite struct RealTimingTests {
    static let directory = RealDataTests.directory
    static let present = FileManager.default.fileExists(
        atPath: directory.appendingPathComponent("timing-GEN.json").path)

    @Test(.enabled(if: present, "Geneva/Resources/timing-GEN.json not built yet"))
    func everyVerseAndWordOfTheBible() throws {
        let store = try BibleStore(directory: Self.directory)
        let timing = TimingStore(store: store)
        #expect(timing.booksWithTiming.count == 66)
        let clock = ContinuousClock()
        let started = clock.now
        _ = timing.locate(ref("PSA", 119, 1))
        print("Psalms timing load: \(clock.now - started)")

        // Every verse of the text has a place, and one timing pair per word.
        var located = 0, wordMismatches = 0
        for book in store.books {
            for chapter in try store.text(of: book.id).chapters {
                for verse in chapter.verses {
                    let r = VerseRef(book: book.id, chapter: chapter.n, verse: verse.n)
                    guard let t = timing.timing(of: r), timing.locate(r) != nil else {
                        Issue.record("no timing for \(r)")
                        continue
                    }
                    located += 1
                    let words = verse.original.split(separator: " ", omittingEmptySubsequences: false).count
                    if t.wordCount != words { wordMismatches += 1 }
                }
            }
        }
        #expect(located == 31090)
        #expect(wordMismatches == 0)

        // Walk every track in order: the cursor at each word start finds that word (or the
        // last of several words that start at the same moment).
        var track = timing.firstTrack
        var tracks = 0, words = 0, previous: TrackID?
        var walkedVerses = 0
        while let id = track {
            let t = try #require(timing.track(id))
            if let previous { #expect(previous < id) }
            for (vi, v) in t.verses.enumerated() {
                walkedVerses += 1
                for w in 0..<v.wordCount {
                    let p = try #require(timing.position(in: id, atMs: v.wordStartMs(w)))
                    var expected = w
                    while expected + 1 < v.wordCount, v.wordStartMs(expected + 1) == v.wordStartMs(w) { expected += 1 }
                    if p.verse != t.ref(at: vi) || p.word != expected {
                        Issue.record("\(t.file) \(t.ref(at: vi)) word \(w): got \(p.verse) \(String(describing: p.word))")
                    }
                    words += 1
                }
            }
            tracks += 1
            previous = id
            track = timing.track(after: id)
        }
        #expect(tracks == 1189)
        #expect(walkedVerses == 31090)
        print("Walked \(tracks) tracks, \(words) words")

        #expect(timing.firstTrack == TrackID(book: "GEN", index: 0))
        #expect(timing.track(timing.firstTrack!)?.file == "GEN-001")
        #expect(timing.lastTrack.flatMap { timing.track($0) }?.file == "REV-022")
        #expect(timing.track(before: timing.firstTrack!) == nil)
        #expect(timing.track(after: timing.lastTrack!) == nil)
        #expect(timing.verse(after: ref("MAL", 4, 6)) == ref("MAT", 1, 1))
        #expect(timing.verse(before: ref("MAT", 1, 1)) == ref("MAL", 4, 6))
        #expect(timing.verse(before: ref("GEN", 1, 1)) == nil)
        #expect(timing.verse(after: ref("REV", 22, 21)) == nil)
        #expect(timing.locate(ref("PSA", 23, 1))?.file == "PSA-023")
    }
}
