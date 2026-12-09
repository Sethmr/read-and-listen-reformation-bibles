package com.manugames.geneva.ui.reader

import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.ParagraphStyle
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.style.BaselineShift
import androidx.compose.ui.text.style.Hyphens
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.manugames.geneva.R
import com.manugames.geneva.core.BookInfo
import com.manugames.geneva.core.Chapter
import com.manugames.geneva.core.ChapterRef
import com.manugames.geneva.core.GlossaryEntry
import com.manugames.geneva.core.VerseRef
import com.manugames.geneva.core.HighlightColor
import com.manugames.geneva.core.ReaderSettings
import com.manugames.geneva.core.VerseLayout
import com.manugames.geneva.ui.Palette
import com.manugames.geneva.ui.family
import com.manugames.geneva.ui.sizeFactor
import com.manugames.geneva.ui.str
import kotlin.math.roundToInt

/** Fonts, colours and metrics for one typesetting pass. */
class ReaderStyle(val settings: ReaderSettings, val palette: Palette, val density: Density) {
    /** The body size in scaled points, evened out between faces. */
    val bodySp: Float = settings.fontSize * settings.font.sizeFactor

    /** The body size in pixels after the system font scale: the unit for margins and measure. */
    val em: Float = with(density) { bodySp.sp.toPx() }

    /** Body line height: the leading setting times the font size. */
    val lineHeightSp: Float = (bodySp * settings.leading.multiple).roundToInt().toFloat()
    val lineHeight: Float = with(density) { lineHeightSp.sp.toPx() }

    val base = TextStyle(
        color = palette.text, fontSize = bodySp.sp, fontFamily = settings.font.family,
        platformStyle = PlatformTextStyle(includeFontPadding = false),
    )
    val footer = TextStyle(
        color = palette.secondary, fontSize = 13.sp, fontFamily = settings.font.family,
        platformStyle = PlatformTextStyle(includeFontPadding = false),
    )

    /** Changes exactly when typeset text must be rebuilt. */
    val key: String = listOf(settings.layoutKey, settings.theme, density.density, density.fontScale).joinToString("|")
}

/** Where one verse sits in a typeset chapter. Offsets are into the chapter's text. */
class VerseSpan(
    val number: Int,
    /** The whole verse: number and text. */
    val start: Int,
    val end: Int,
    /** The verse without its number: what a highlight, the listening tint and a selection cover. */
    val textStart: Int,
    /** Each word, split on single spaces as the voice timings are: start and end (exclusive) in pairs. */
    val words: IntArray,
) {
    val wordCount: Int get() = words.size / 2
    fun wordStart(word: Int): Int = words[2 * word]
    fun wordEnd(word: Int): Int = words[2 * word + 1]
}

/** An old word the glossary explains: its letters (no punctuation) in the chapter's text. */
class OldWordSpan(val verse: Int, val printed: String, val start: Int, val end: Int, val entry: GlossaryEntry)

/** A chapter as one styled text plus the tables needed for hit testing and marking. */
class TypesetChapter(
    val ref: ChapterRef,
    /** "Genesis 1", "Psalm 23": footers. */
    val title: String,
    val text: AnnotatedString,
    /** Where the opening (long name, heading) ends and the verses begin. */
    val headingEnd: Int,
    val verses: List<VerseSpan>,
    val highlights: Map<Int, HighlightColor>,
    /** Verses carrying a personal note (a mark beside their first line). */
    val personalNotes: Set<Int>,
    /** Old words marked with a dotted line, in text order; empty when the marks are off. */
    val oldWords: List<OldWordSpan> = emptyList(),
) {
    /** The old word whose letters hold a character. */
    fun oldWordAt(index: Int): OldWordSpan? {
        var low = 0
        var high = oldWords.size - 1
        while (low <= high) {
            val mid = (low + high) / 2
            val w = oldWords[mid]
            when {
                index < w.start -> high = mid - 1
                index >= w.end -> low = mid + 1
                else -> return w
            }
        }
        return null
    }

    private val byNumber: Map<Int, VerseSpan> = verses.associateBy { it.number }

    fun verse(number: Int): VerseSpan? = byNumber[number]

    /** The verse holding a character; the heading belongs to the first verse. */
    fun verseAt(index: Int): VerseSpan? {
        if (verses.isEmpty()) return null
        var low = 0
        var high = verses.size - 1
        while (low < high) {
            val mid = (low + high + 1) / 2
            if (verses[mid].start <= index) low = mid else high = mid - 1
        }
        val span = verses[low]
        return if (index >= span.end && low + 1 < verses.size) verses[low + 1] else span
    }
}

/** Builds a `TypesetChapter` from plain data. A port of Geneva/Reader/ChapterTypesetter.swift. */
object ChapterTypesetter {
    private val fixedLine = LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.None)

    fun typeset(
        ref: ChapterRef, book: BookInfo, chapter: Chapter?, title: String,
        highlights: Map<Int, HighlightColor>, personalNotes: Set<Int>, style: ReaderStyle,
        oldWord: ((String, VerseRef) -> GlossaryEntry?)? = null,
    ): TypesetChapter {
        val settings = style.settings
        val size = style.bodySp
        val b = AnnotatedString.Builder()

        // A paragraph of a fixed small height: space above and below the opening, and the
        // breath between verse paragraphs.
        fun spacer(em: Float) {
            b.withStyle(ParagraphStyle(lineHeight = (size * em).sp, lineHeightStyle = fixedLine)) {
                withStyle(SpanStyle(fontSize = 1.sp)) { append(" ") }
            }
        }

        // Leading is a multiple of the font size (not of the face's own line height, which
        // differs by face), fixed so raised verse numbers never open a line wider.
        val body = ParagraphStyle(
            lineHeight = style.lineHeightSp.sp,
            lineHeightStyle = fixedLine,
            textAlign = if (settings.justified) TextAlign.Justify else TextAlign.Start,
            hyphens = if (settings.justified) Hyphens.Auto else Hyphens.None,
            lineBreak = if (settings.justified) LineBreak.Paragraph else LineBreak.Simple,
        )
        val number = SpanStyle(fontSize = (size * 0.62f).sp, color = style.palette.secondary, baselineShift = BaselineShift(0.55f))

        // Opening: the book's long name in small capitals above chapter 1, then a restrained heading.
        spacer(1.1f)
        if (ref.chapter == 1) {
            b.withStyle(ParagraphStyle(textAlign = TextAlign.Center, lineHeight = (size * 1.15f).sp, lineHeightStyle = fixedLine)) {
                withStyle(SpanStyle(fontSize = (size * 0.72f).sp, letterSpacing = 0.09.em)) { append(book.longName.uppercase()) }
            }
            spacer(0.45f)
        }
        val headingText = if (book.hasChapterName) "${book.chapterTitleName} ${ref.chapter}" else str(R.string.chapter_heading, ref.chapter)
        b.withStyle(ParagraphStyle(textAlign = TextAlign.Center, lineHeight = (size * 1.44f).sp, lineHeightStyle = fixedLine)) {
            withStyle(SpanStyle(fontSize = (size * 1.2f).sp, letterSpacing = 0.02.em)) { append(headingText) }
        }
        // A title the text itself gives the chapter (a psalm's superscription), where the edition's data has one.
        chapter?.title?.let { chapterTitle ->
            spacer(0.5f)
            b.withStyle(ParagraphStyle(textAlign = TextAlign.Center, lineHeight = style.lineHeightSp.sp, lineHeightStyle = fixedLine)) {
                withStyle(SpanStyle(fontStyle = FontStyle.Italic, color = style.palette.secondary)) { append(chapterTitle) }
            }
        }
        spacer(1.1f)
        val headingEnd = b.length

        val verses = ArrayList<VerseSpan>()
        if (chapter == null) {
            // The index lists this chapter but its book file could not be read.
            b.withStyle(body) {
                withStyle(SpanStyle(color = style.palette.secondary)) {
                    append(str(R.string.chapter_unreadable))
                }
            }
        }
        val perLine = settings.verseLayout == VerseLayout.versePerLine
        val list = chapter?.verses ?: emptyList()
        if (!perLine && list.isNotEmpty()) b.pushStyle(body)
        list.forEachIndexed { i, verse ->
            if (i > 0) {
                if (perLine) spacer(0.2f) else b.append(" ")
            }
            if (perLine) b.pushStyle(body)
            val start = b.length
            if (settings.showVerseNumbers) {
                b.withStyle(number) { append(verse.n.toString()) }
                // Narrow no-break space: the number never ends a line apart from its verse.
                b.append(" ")
            }
            val textStart = b.length
            val text = verse.text(settings.modernLetters)
            b.append(text)
            verses += VerseSpan(verse.n, start, b.length, textStart, wordRanges(text, textStart))
            if (perLine) b.pop()
        }
        if (!perLine && list.isNotEmpty()) b.pop()
        val text = b.toAnnotatedString()
        val oldWords = ArrayList<OldWordSpan>()
        if (oldWord != null) {
            val string = text.text
            for (span in verses) {
                val verseRef = VerseRef(ref.book, ref.chapter, span.number)
                for (w in 0 until span.wordCount) {
                    var s = span.wordStart(w)
                    var e = span.wordEnd(w)
                    while (s < e && !string[s].isLetter()) s++
                    while (e > s && !string[e - 1].isLetter()) e--
                    if (e - s < 2) continue
                    val printed = string.substring(s, e)
                    val entry = oldWord(printed, verseRef) ?: continue
                    oldWords += OldWordSpan(span.number, printed, s, e, entry)
                }
            }
        }
        return TypesetChapter(ref, title, text, headingEnd, verses, highlights, personalNotes, oldWords)
    }

    /** Start and end (exclusive) of each word of `text` split on single spaces, offset by `location`. */
    fun wordRanges(text: String, location: Int): IntArray {
        val out = ArrayList<Int>()
        var start = 0
        for (i in text.indices) {
            if (text[i] == ' ') {
                out += location + start
                out += location + i
                start = i + 1
            }
        }
        out += location + start
        out += location + text.length
        return out.toIntArray()
    }
}
