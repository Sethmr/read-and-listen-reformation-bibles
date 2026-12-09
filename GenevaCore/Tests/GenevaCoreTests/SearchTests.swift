import Foundation
import Testing
@testable import GenevaCore

@Suite struct SearchTests {
    let search = BibleSearch(store: Fixture.store)

    @Test func modernSpellingFindsOldLetters() async throws {
        let results = try await search.search("love")
        #expect(results.hits.map(\.ref) == [ref("1CO", 13, 1), ref("1JN", 4, 8)])
        #expect(results.totalCount == 2)
        for hit in results.hits {
            #expect(hit.text[hit.range] == "love")
        }
    }

    @Test func oldSpellingFindsItself() async throws {
        let results = try await search.search("loue", modernLetters: false)
        #expect(results.hits.map(\.ref) == [ref("1CO", 13, 1), ref("1JN", 4, 8)])
        for hit in results.hits {
            #expect(hit.text[hit.range] == "loue")
        }
    }

    @Test func caseInsensitiveAndPhrase() async throws {
        let results = try await search.search("LORD  IESUS")
        #expect(results.hits.map(\.ref) == [ref("REV", 22, 20), ref("REV", 22, 21)])
        let hit = results.hits[0]
        #expect(hit.text[hit.range] == "Lord Jesus")
    }

    @Test func wholeWordsOnlyUnlessStarred() async throws {
        // "loued" (John 3:16) is not the word "love".
        #expect(try await search.search("love").hits.contains { $0.ref.book == "JHN" } == false)
        let starred = try await search.search("lov*")
        #expect(starred.hits.map(\.ref) == [ref("JHN", 3, 16), ref("1CO", 13, 1), ref("1JN", 4, 8)])
    }

    @Test func everyOccurrenceIsReturned() async throws {
        let results = try await search.search("worlde")
        let john = try #require(results.hits.first { $0.ref == ref("JHN", 3, 17) })
        #expect(john.ranges.count == 3)
    }

    @Test func limitKeepsTheTotal() async throws {
        let results = try await search.search("light", limit: 1)
        #expect(results.hits.count == 1)
        #expect(results.hits[0].ref == ref("GEN", 1, 3))
        #expect(results.totalCount == 4)  // Gen 1:3, 1:4, 1:5, Ps 119:105
        #expect(results.isTruncated)
    }

    @Test func emptyAndUnknownQueries() async throws {
        #expect(try await search.search("   ").totalCount == 0)
        #expect(try await search.search("zebra").totalCount == 0)
        #expect(try await search.search("...").totalCount == 0)
    }

    @Test func cancellationThrows() async throws {
        let fresh = BibleSearch(store: try BibleStore(directory: Fixture.directory))
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await fresh.search("love")
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        // The search still works afterwards.
        #expect(try await fresh.search("love").totalCount == 2)
    }

    @Test @MainActor func runsFromTheMainActorWithoutBlockingIt() async throws {
        // The search is an actor, so this await suspends the main actor rather than blocking it.
        let results = try await search.search("God")
        #expect(results.totalCount > 5)
        #expect(results.hits == results.hits.sorted { $0.ref < $1.ref })
    }
}
