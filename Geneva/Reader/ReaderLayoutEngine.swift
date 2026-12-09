import GenevaCore
import OSLog
import UIKit

/// One page in the stream of pages that runs from Genesis 1 to Revelation 22.
struct PageAddress: Hashable, CustomStringConvertible {
    let book: String
    let chapter: Int
    let pageIndex: Int

    init(book: String, chapter: Int, pageIndex: Int) {
        self.book = book
        self.chapter = chapter
        self.pageIndex = pageIndex
    }

    init(_ chapter: ChapterRef, pageIndex: Int) {
        self.init(book: chapter.book, chapter: chapter.chapter, pageIndex: pageIndex)
    }

    var chapterRef: ChapterRef { ChapterRef(book: book, chapter: chapter) }
    var description: String { "\(book) \(chapter) p\(pageIndex)" }
}

/// Typesets and paginates chapters on demand for one style and page size, keeps a few, and
/// walks the page stream across chapter and book boundaries.
final class ReaderLayoutEngine {
    private let model: AppModel
    private(set) var style: ReaderStyle?
    private(set) var pageSize: CGSize = .zero
    private var revision = Int.min
    private var cache: [ChapterRef: PaginatedChapter] = [:]
    private var recent: [ChapterRef] = []
    /// A spread and its two neighbours touch at most four chapters; keep a little more.
    private static let cacheLimit = 6
    private static let log = Logger(subsystem: "com.manugames.geneva", category: "reader")

    init(model: AppModel) {
        self.model = model
    }

    /// Clears the cache when anything that changes the pages changes.
    func configure(style: ReaderStyle, pageSize: CGSize, revision: Int) {
        if style.key != self.style?.key || pageSize != self.pageSize || revision != self.revision {
            cache.removeAll()
            recent.removeAll()
        }
        self.style = style
        self.pageSize = pageSize
        self.revision = revision
    }

    func paginated(_ ref: ChapterRef) -> PaginatedChapter? {
        if let hit = cache[ref] {
            recent.removeAll { $0 == ref }
            recent.append(ref)
            return hit
        }
        guard let style, pageSize.width > 0, pageSize.height > 0,
              let book = model.store.book(ref.book), model.store.contains(ref) else { return nil }
        let start = ContinuousClock.now
        let typeset = ChapterTypesetter.typeset(
            ref: ref, book: book, chapter: model.chapter(ref), title: model.format(ref),
            notes: style.settings.showNoteMarkers ? model.notes(for: ref) : [:],
            highlights: model.highlights(in: ref), personalNotes: model.notedVerses(in: ref),
            oldWord: style.settings.markOldWords && model.glossary != nil
                ? { [model] word, verse in model.oldWord(word, in: verse) } : nil,
            style: style)
        let typesetTime = ContinuousClock.now - start
        let chapter = PaginatedChapter(typeset: typeset, pageSize: pageSize)
        let total = ContinuousClock.now - start
        Self.log.debug("""
            paginated \(ref.description, privacy: .public): \(chapter.pageCount) pages, \
            typeset \(typesetTime.milliseconds, format: .fixed(precision: 1)) ms, \
            total \(total.milliseconds, format: .fixed(precision: 1)) ms
            """)
        cache[ref] = chapter
        recent.append(ref)
        while recent.count > Self.cacheLimit { cache[recent.removeFirst()] = nil }
        return chapter
    }

    // MARK: The stream

    func next(_ address: PageAddress) -> PageAddress? {
        guard let chapter = paginated(address.chapterRef) else { return nil }
        if address.pageIndex + 1 < chapter.pageCount {
            return PageAddress(address.chapterRef, pageIndex: address.pageIndex + 1)
        }
        guard let following = model.store.nextChapter(after: address.chapterRef) else { return nil }
        return PageAddress(following, pageIndex: 0)
    }

    func previous(_ address: PageAddress) -> PageAddress? {
        if address.pageIndex > 0 { return PageAddress(address.chapterRef, pageIndex: address.pageIndex - 1) }
        guard let preceding = model.store.previousChapter(before: address.chapterRef),
              let chapter = paginated(preceding) else { return nil }
        return PageAddress(preceding, pageIndex: chapter.pageCount - 1)
    }

    /// Exactly `steps` pages on, or nil: a spread turns only when it has a whole new left page.
    func forward(from address: PageAddress, steps: Int) -> PageAddress? {
        var current = address
        for _ in 0..<steps {
            guard let following = next(current) else { return nil }
            current = following
        }
        return current
    }

    /// Up to `steps` pages back, stopping at Genesis 1; nil when already on the first page.
    func back(from address: PageAddress, steps: Int) -> PageAddress? {
        var current = address
        for _ in 0..<steps {
            guard let preceding = previous(current) else { break }
            current = preceding
        }
        return current == address ? nil : current
    }

    /// The page holding a verse, `fraction` of the way into it.
    func address(for verse: VerseRef, fraction: Double) -> PageAddress? {
        let ref = model.store.contains(verse.chapterRef) ? verse.chapterRef : model.store.firstChapter
        guard let ref, let chapter = paginated(ref) else { return nil }
        let page = ref == verse.chapterRef ? chapter.pageIndex(forVerse: verse.verse, fraction: fraction) : 0
        return PageAddress(ref, pageIndex: page)
    }

    /// The address with its page index clamped to the chapter as now paginated.
    func valid(_ address: PageAddress) -> PageAddress? {
        guard let chapter = paginated(address.chapterRef) else { return nil }
        return PageAddress(address.chapterRef, pageIndex: chapter.clampedPage(address.pageIndex))
    }
}

private extension Duration {
    var milliseconds: Double {
        let (seconds, attoseconds) = components
        return Double(seconds) * 1000 + Double(attoseconds) / 1e15
    }
}
