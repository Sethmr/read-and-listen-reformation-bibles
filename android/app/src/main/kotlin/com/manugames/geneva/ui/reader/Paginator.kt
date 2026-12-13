package com.manugames.geneva.ui.reader

import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.unit.Constraints
import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.ChapterRef
import com.manugames.geneva.core.VerseRef
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** One page of a chapter: a run of whole lines of the chapter's layout. */
class PageSlice(
    val firstLine: Int,
    val lastLine: Int,
    /** Top of the first line and bottom of the last, in the chapter layout's coordinates. */
    val top: Float,
    val bottom: Float,
    val startChar: Int,
    val endChar: Int,
)

/** A chapter typeset at one column width and cut into pages. A page never cuts a line in half. */
class PaginatedChapter(val typeset: TypesetChapter, val layout: TextLayoutResult, val pages: List<PageSlice>) {
    fun pageOf(char: Int): Int = pages.indexOfLast { it.startChar <= char }.coerceAtLeast(0)

    fun pageOfVerse(verse: Int): Int = typeset.verse(verse)?.let { pageOf(it.textStart) } ?: 0

    /** The verse the page begins in (the opening belongs to the first verse). */
    fun firstVerse(page: Int): VerseSpan? {
        val slice = pages.getOrNull(page) ?: return null
        return typeset.verseAt(max(slice.startChar, typeset.headingEnd))
    }

    /** The first word that begins on the page, when the page starts part-way through a verse. */
    fun firstWord(page: Int): Int? {
        val slice = pages.getOrNull(page) ?: return null
        val span = firstVerse(page) ?: return null
        if (span.textStart >= slice.startChar) return null
        return (0 until span.wordCount).firstOrNull { span.wordStart(it) >= slice.startChar }
    }

    /**
     * The bands a run of characters fills on a page: one per line, from the first to the last
     * letter, about as tall as the letters rather than the whole line, so bands on neighbouring
     * lines never touch. In the page's own coordinates (the page's top is 0).
     */
    fun bands(start: Int, end: Int, page: PageSlice, em: Float): List<Rect> {
        if (end <= page.startChar || start >= page.endChar) return emptyList()
        val out = ArrayList<Rect>()
        val pad = max(1f, em * 0.06f)
        for (line in page.firstLine..page.lastLine) {
            val lineStart = layout.getLineStart(line)
            val lineEnd = layout.getLineEnd(line, visibleEnd = true)
            val s = max(start, lineStart)
            val e = min(end, lineEnd)
            if (s >= e) continue
            val left = layout.getHorizontalPosition(s, usePrimaryDirection = true)
            val right = if (e >= lineEnd) layout.getLineRight(line) else layout.getHorizontalPosition(e, usePrimaryDirection = true)
            val top = layout.getLineTop(line)
            val height = layout.getLineBottom(line) - top
            val band = min(em * 1.2f + 2 * pad, height - max(2f, em * 0.1f))
            val y = top + (height - band) / 2 - page.top
            out += Rect(min(left, right) - pad, y, max(left, right) + pad, y + band)
        }
        return out
    }
}

/** A page in the stream of pages that runs from Genesis 1 to Revelation 22. */
data class PageAddress(val chapter: ChapterRef, val page: Int)

/**
 * Typesets and paginates chapters on demand for one style and one page size, and walks the
 * stream of pages across chapter and book boundaries.
 */
class Paginator(
    private val model: AppModel,
    private val measurer: TextMeasurer,
    val style: ReaderStyle,
    val columnWidth: Int,
    val pageHeight: Int,
) {
    private val cache = object : LinkedHashMap<ChapterRef, PaginatedChapter>(8, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<ChapterRef, PaginatedChapter>?): Boolean = size > 10
    }
    private val counts = HashMap<ChapterRef, Int>()

    fun chapter(ref: ChapterRef): PaginatedChapter = cache.getOrPut(ref) {
        val book = model.store.book(ref.book) ?: model.store.books.first()
        val typeset = ChapterTypesetter.typeset(
            ref, book, model.chapter(ref), model.format(ref), model.highlights(ref), model.notedVerses(ref), style,
            oldWord = if (style.settings.markOldWords && model.glossary != null) { word, verse -> model.oldWord(word, verse) } else null,
        )
        val layout = measurer.measure(
            text = typeset.text, style = style.base, constraints = Constraints(maxWidth = columnWidth.coerceAtLeast(1)),
            density = style.density,
        )
        PaginatedChapter(typeset, layout, paginate(layout)).also { counts[ref] = it.pages.size }
    }

    private fun paginate(layout: TextLayoutResult): List<PageSlice> {
        val pages = ArrayList<PageSlice>()
        val count = layout.lineCount
        var line = 0
        while (line < count) {
            // A page never opens on the thin space between two verses.
            if (pages.isNotEmpty() && layout.getLineBottom(line) - layout.getLineTop(line) < style.lineHeight * 0.5f) {
                line += 1
                continue
            }
            val top = layout.getLineTop(line)
            var last = line
            while (last + 1 < count && layout.getLineBottom(last + 1) - top <= pageHeight) last += 1
            pages += PageSlice(line, last, top, layout.getLineBottom(last), layout.getLineStart(line), layout.getLineEnd(last))
            line = last + 1
        }
        if (pages.isEmpty()) pages += PageSlice(0, 0, 0f, 0f, 0, 0)
        return pages
    }

    fun pageCount(ref: ChapterRef): Int = counts[ref] ?: chapter(ref).pages.size

    fun addressOf(verse: VerseRef): PageAddress = PageAddress(verse.chapterRef, chapter(verse.chapterRef).pageOfVerse(verse.verse))

    fun addressOf(chapter: ChapterRef, char: Int): PageAddress = PageAddress(chapter, this.chapter(chapter).pageOf(char))

    /** The page `by` pages along the stream, or null past Genesis 1 or Revelation 22. */
    fun offset(from: PageAddress, by: Int): PageAddress? {
        var chapter = from.chapter
        var page = from.page + by
        while (page < 0) {
            chapter = model.store.previousChapter(chapter) ?: return null
            page += pageCount(chapter)
        }
        while (true) {
            val n = pageCount(chapter)
            if (page < n) break
            page -= n
            chapter = model.store.nextChapter(chapter) ?: return null
        }
        return PageAddress(chapter, page)
    }

    fun slice(address: PageAddress): PageSlice? = chapter(address.chapter).pages.getOrNull(address.page)
}

/**
 * Where the text and footers go, from the window's own size and insets and nothing else. All
 * in pixels. A port of Geneva/Reader/ReaderGeometry.swift.
 */
data class ReaderGeometry(
    val isSpread: Boolean,
    /** One frame (narrow) or two (spread, left then right), all the same size. */
    val textFrames: List<Rect>,
    val footerFrames: List<Rect>,
    /** The strip between the two pages of a spread: on the window's centre line, or round the hinge. */
    val gutter: Rect?,
) {
    val columnWidth: Int get() = textFrames.first().width.roundToInt()
    val pageHeight: Int get() = textFrames.first().height.roundToInt()

    companion object {
        /** Upper limit of a text column: about 66 characters. */
        const val MEASURE_EM = 31f
        const val COMFORTABLE_MEASURE_EM = 30f
        const val MINIMUM_SPREAD_WIDTH_DP = 600f
        const val MINIMUM_SPREAD_COLUMN_EM = 21f

        fun make(
            width: Float, height: Float, left: Float, top: Float, right: Float, bottom: Float,
            em: Float, footerHeight: Float, dp: Float,
            /** A fold that splits the window into a left and a right side (Jetpack WindowManager's
             *  separating `FoldingFeature`, as an x range in this view): the spread's gutter is the
             *  hinge itself, so no line crosses it. null on a phone, a tablet or a fold lying flat. */
            hinge: ClosedFloatingPointRange<Float>? = null,
        ): ReaderGeometry {
            val available = max(0f, width - left - right)
            val measure = floor(MEASURE_EM * em)
            // A narrow phone gives the text all the width it can; wider windows get wider margins.
            val margin = (if (available < 440 * dp) 16f else if (available < 480 * dp) 24f else 28f) * dp
            val textTop = (top + max(16 * dp, em * 0.8f)).roundToInt().toFloat()
            val footerY = floor(height - max(bottom, 10 * dp) - footerHeight - 6 * dp)
            val textBottom = footerY - max(10 * dp, em * 0.6f)
            val textHeight = max(1f, floor(textBottom - textTop))
            // Spread: the gutter sits on the window's centre line (the fold), and the two equal
            // columns hug it; any extra width goes to the outer margins.
            // With a hinge across the window, the gutter is the hinge and a margin on each side.
            val fold = hinge?.takeIf { it.start > left && it.endInclusive < width - right }
            val gutterWidth = if (fold != null) (fold.endInclusive - fold.start) + 2 * margin else 2 * margin
            val centre = fold?.let { ((it.start + it.endInclusive) / 2).roundToInt().toFloat() } ?: (width / 2).roundToInt().toFloat()
            val spreadColumn = floor(
                min(min(centre - gutterWidth / 2 - left - margin, width - centre - gutterWidth / 2 - right - margin), measure),
            )
            // A separating fold makes a spread whenever each side holds a page: a single page
            // would run across the hinge.
            val wide = spreadColumn >= MINIMUM_SPREAD_COLUMN_EM * em && (
                fold != null || (available >= MINIMUM_SPREAD_WIDTH_DP * dp && available - 2 * margin > COMFORTABLE_MEASURE_EM * em)
            )
            if (wide) {
                val l = Rect(centre - gutterWidth / 2 - spreadColumn, textTop, centre - gutterWidth / 2, textTop + textHeight)
                val r = Rect(centre + gutterWidth / 2, textTop, centre + gutterWidth / 2 + spreadColumn, textTop + textHeight)
                return ReaderGeometry(
                    true, listOf(l, r),
                    listOf(l, r).map { Rect(it.left, footerY, it.right, footerY + footerHeight) },
                    Rect(centre - gutterWidth / 2, textTop, centre + gutterWidth / 2, textTop + textHeight),
                )
            }
            val column = max(1f, floor(min(available - 2 * margin, measure)))
            val x = (left + (available - column) / 2).roundToInt().toFloat()
            val frame = Rect(x, textTop, x + column, textTop + textHeight)
            return ReaderGeometry(false, listOf(frame), listOf(Rect(x, footerY, x + column, footerY + footerHeight)), null)
        }
    }
}
