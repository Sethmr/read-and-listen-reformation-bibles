import Foundation
import Testing
@testable import GenevaCore

@Suite struct LibraryMergeTests {
    let day = Date(timeIntervalSinceReferenceDate: 86_400)
    let john = ref("JHN", 3, 16)
    let gen = ref("GEN", 1, 1)

    @Test func nothingEitherSideHoldsIsLost() {
        var phone = SavedLibrary()
        phone.setNote("From the phone", for: john, date: day)
        phone.addBookmark(gen, date: day)
        var tablet = SavedLibrary()
        tablet.setNote("From the tablet", for: gen, date: day + 5)
        tablet.setHighlight(.green, for: john, date: day + 6)

        var a = phone, b = tablet
        let changedA = a.merge(tablet.synced), changedB = b.merge(phone.synced)
        #expect(changedA && changedB)
        #expect(a.synced == b.synced)
        #expect(a.notes.map(\.text) == ["From the tablet", "From the phone"])
        #expect(a.isBookmarked(gen) && a.highlightColor(for: john) == .green)
        let again = a.merge(b.synced)
        #expect(!again) // merging again changes nothing
    }

    @Test func theNewerEditWinsOnBothSides() {
        var phone = SavedLibrary()
        phone.setNote("first", for: john, date: day)
        var tablet = phone
        phone.setNote("edited on the phone", for: john, date: day + 10)
        tablet.setNote("edited later on the tablet", for: john, date: day + 20)
        tablet.setHighlight(.blue, for: john, date: day + 1)
        phone.setHighlight(.rose, for: john, date: day + 2)

        var a = phone, b = tablet
        a.merge(tablet.synced)
        b.merge(phone.synced)
        #expect(a.synced == b.synced)
        #expect(a.note(for: john)?.text == "edited later on the tablet")
        #expect(a.note(for: john)?.created == day)
        #expect(a.highlightColor(for: john) == .rose)
    }

    @Test func sameMomentEditsStillConverge() {
        var phone = SavedLibrary(), tablet = SavedLibrary()
        phone.setNote("apple", for: john, date: day)
        tablet.setNote("pear", for: john, date: day)
        var a = phone, b = tablet
        a.merge(tablet.synced)
        b.merge(phone.synced)
        #expect(a.synced == b.synced)
        #expect(a.notes.count == 1)
    }

    @Test func aRemovalIsNotUndoneByTheOtherCopy() {
        var phone = SavedLibrary()
        phone.setNote("to be deleted", for: john, date: day)
        phone.addBookmark(gen, date: day)
        phone.setHighlight(.yellow, for: gen, date: day)
        var tablet = phone
        phone.removeNote(john, date: day + 10)
        phone.removeBookmark(gen, date: day + 10)
        phone.removeHighlight(gen, date: day + 10)

        tablet.merge(phone.synced)
        #expect(tablet.notes.isEmpty && tablet.bookmarks.isEmpty && tablet.highlights.isEmpty)
        var back = phone
        let changedBack = back.merge(tablet.synced)
        #expect(!changedBack)
        #expect(back.notes.isEmpty)
    }

    @Test func writingAgainAfterARemovalWins() {
        var phone = SavedLibrary()
        phone.setNote("old", for: john, date: day)
        var tablet = phone
        phone.removeNote(john, date: day + 10)
        tablet.setNote("written again later", for: john, date: day + 20)
        var a = phone, b = tablet
        a.merge(tablet.synced)
        b.merge(phone.synced)
        #expect(a.synced == b.synced)
        #expect(a.note(for: john)?.text == "written again later")
        #expect(a.removals.isEmpty)
    }

    @Test func historyStaysOnTheDevice() {
        var phone = SavedLibrary()
        phone.recordVisit(john, date: day)
        var tablet = SavedLibrary()
        tablet.addBookmark(gen, date: day)
        phone.merge(tablet.synced)
        #expect(phone.history.count == 1)
        tablet.merge(phone.synced)
        #expect(tablet.history.isEmpty)
    }

    @Test func aSchemaTwoFileLoadsWithNoRemovals() throws {
        let old = #"{"schemaVersion":2,"bookmarks":[],"highlights":[],"history":[],"notes":[{"ref":{"book":"JHN","chapter":3,"verse":16},"text":"kept","created":0,"modified":0}]}"#
        let lib = try JSONDecoder().decode(SavedLibrary.self, from: Data(old.utf8))
        #expect(lib.notes.count == 1 && lib.removals.isEmpty)
        #expect(lib.schemaVersion == SavedLibrary.currentSchemaVersion)
    }
}

final class FakeCloud: CloudKeyValueStore {
    var values: [String: Data] = [:]
    var writes = 0
    func data(forKey key: String) -> Data? { values[key] }
    func set(_ data: Data?, forKey key: String) {
        values[key] = data
        writes += 1
    }
    func synchronize() -> Bool { true }
}

@MainActor @Suite struct LibraryCloudSyncTests {
    let john = ref("JHN", 3, 16)
    let gen = ref("GEN", 1, 1)

    func device() throws -> (AppModel, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return (try AppModel(dataDirectory: Fixture.directory, saveDirectory: dir), dir)
    }

    @Test func aNewDeviceGetsEverythingBack() throws {
        let cloud = FakeCloud()
        let (phone, _) = try device()
        let phoneSync = LibraryCloudSync(model: phone, store: cloud)
        phoneSync.pull()
        phone.setNote("Keep this", for: john)
        phone.highlight(gen, color: .green)
        phone.addBookmark(gen)
        phoneSync.push()

        // The phone is lost. A new one installs the app with an empty library.
        let (newPhone, dir) = try device()
        let newSync = LibraryCloudSync(model: newPhone, store: cloud)
        let before = cloud.writes
        newSync.pull()
        #expect(newPhone.note(for: john)?.text == "Keep this")
        #expect(newPhone.highlightColor(for: gen) == .green && newPhone.isBookmarked(gen))
        #expect(cloud.writes == before) // nothing new to write back
        // And it is saved on the new device, not only held in memory.
        #expect(SavedLibrary.load(from: dir).note(for: john)?.text == "Keep this")
    }

    @Test func aFreshInstallNeverWritesAnEmptyLibraryOverTheCloudCopy() throws {
        let cloud = FakeCloud()
        let (fresh, _) = try device()
        let sync = LibraryCloudSync(model: fresh, store: cloud)
        sync.push()
        sync.pull()
        #expect(cloud.writes == 0 && cloud.values.isEmpty)
    }

    @Test func twoDevicesEndUpAlike() throws {
        let cloud = FakeCloud()
        let (phone, _) = try device()
        let (tablet, _) = try device()
        let phoneSync = LibraryCloudSync(model: phone, store: cloud)
        let tabletSync = LibraryCloudSync(model: tablet, store: cloud)
        phone.setNote("From the phone", for: john)
        phoneSync.push()
        tablet.setNote("From the tablet", for: gen)
        tabletSync.pull() // takes the phone's note and writes both back
        phoneSync.pull()
        #expect(phone.library.synced == tablet.library.synced)
        #expect(phone.myNotes().count == 2)

        phone.deleteNote(john)
        phoneSync.push()
        tabletSync.pull()
        #expect(tablet.note(for: john) == nil && tablet.note(for: gen) != nil)
    }

    @Test func aCopyThatCannotBeReadIsLeftAlone() throws {
        let cloud = FakeCloud()
        cloud.values[LibraryCloudSync.key] = Data("not a library".utf8)
        let (phone, _) = try device()
        let sync = LibraryCloudSync(model: phone, store: cloud)
        sync.pull()
        #expect(cloud.writes == 0) // an empty device does not replace it
        #expect(phone.myNotes().isEmpty)
    }

    @Test func aLibraryTooLargeForICloudStaysOnTheDevice() throws {
        let cloud = FakeCloud()
        let (phone, dir) = try device()
        let sync = LibraryCloudSync(model: phone, store: cloud)
        // Random text does not compress, so this is well past the limit.
        var generator = SystemRandomNumberGenerator()
        let big = String((0..<1_400_000).map { _ in Character(UnicodeScalar(UInt8.random(in: 33...126, using: &generator))) })
        phone.setNote(big, for: john)
        sync.push()
        #expect(sync.status == .tooLarge && cloud.values.isEmpty)
        #expect(SavedLibrary.load(from: dir).note(for: john)?.text.count == big.count)
        phone.setNote("small again", for: john)
        sync.push()
        #expect(sync.status == .upToDate && cloud.values[LibraryCloudSync.key] != nil)
    }
}
