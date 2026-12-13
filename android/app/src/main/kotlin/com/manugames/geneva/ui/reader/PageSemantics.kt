package com.manugames.geneva.ui.reader

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.isTraversalGroup
import androidx.compose.ui.semantics.traversalIndex
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.IntOffset
import com.manugames.geneva.R
import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.HighlightColor
import com.manugames.geneva.core.VerseRef
import com.manugames.geneva.ui.announce
import com.manugames.geneva.ui.label
import com.manugames.geneva.ui.str
import kotlin.math.max
import kotlin.math.min

/**
 * What TalkBack, Switch Access, Voice Access and a braille display find on a page
 * (docs/ACCESSIBILITY-ANDROID.md). The page is drawn as one picture, so each verse gets a node of
 * its own laid over its lines, with nothing to touch: taps still go to the page beneath.
 *
 * - The chapter's heading is a heading ("John 3").
 * - Each verse reads its number, then its text on this page: "Verse 3. In the beginning …", or
 *   "Verse 3, continued. …" where it began on the page before. Its state is what is saved on it:
 *   "Bookmarked, highlighted yellow, has my note".
 * - Double tap opens the verse's options (the same sheet as a long press). Its actions: Listen from
 *   here, Add or Remove bookmark, Highlight in the colour last used or Remove highlight, Add my
 *   note or My note, Copy, Share; each says what it did.
 * - The footer reads "John 3, page 2 of 9" last.
 */
@Composable
internal fun PageSemantics(
    model: AppModel, paginator: Paginator, shown: List<PageAddress>, geometry: ReaderGeometry, em: Float,
    openMyNote: (VerseRef) -> Unit,
) {
    val density = LocalDensity.current
    val context = LocalContext.current
    val view = LocalView.current
    fun place(rect: Rect): Modifier = with(density) {
        Modifier.offset { IntOffset(rect.left.toInt(), rect.top.toInt()) }.size(rect.width.toDp(), rect.height.toDp())
    }
    shown.forEachIndexed { i, address ->
        val chapter = paginator.chapter(address.chapter)
        val slice = chapter.pages.getOrNull(address.page) ?: return@forEachIndexed
        val frame = geometry.textFrames.getOrNull(i) ?: return@forEachIndexed
        val typeset = chapter.typeset
        // Each page of a spread is read whole before the next: its own group, its nodes in reading order.
        Box(Modifier.fillMaxSize().semantics { isTraversalGroup = true; traversalIndex = i.toFloat() }) {
        var order = 0f
        fun box(start: Int, end: Int): Rect? = chapter.bands(start, end, slice, em)
            .reduceOrNull { a, b -> Rect(min(a.left, b.left), min(a.top, b.top), max(a.right, b.right), max(a.bottom, b.bottom)) }
            ?.translate(frame.left, frame.top)

        // The chapter's heading, where this page opens the chapter.
        if (slice.startChar < typeset.headingEnd) {
            val heading = typeset.text.text.substring(slice.startChar, min(typeset.headingEnd, slice.endChar)).trim()
            box(slice.startChar, typeset.headingEnd)?.let { rect ->
                val index = order++
                Box(place(rect).semantics { this.heading(); contentDescription = heading.ifEmpty { typeset.title }; traversalIndex = index })
            }
        }
        for (span in typeset.verses) {
            if (span.end <= slice.startChar || span.start >= slice.endChar) continue
            val ref = VerseRef(typeset.ref.book, typeset.ref.chapter, span.number)
            val rect = box(span.start, span.end) ?: continue
            val from = max(span.textStart, slice.startChar)
            val to = min(span.end, slice.endChar)
            val text = if (to > from) typeset.text.text.substring(from, to).trim() else ""
            val continued = span.start < slice.startChar
            val label = if (continued) str(R.string.verse_label_continued, span.number, text) else str(R.string.verse_label, span.number, text)
            val bookmarked = model.isBookmarked(ref)
            val color = model.highlightColor(ref)
            val note = model.note(ref)
            val state = listOfNotNull(
                str(R.string.bookmarked).takeIf { bookmarked },
                color?.let { str(R.string.highlighted_color, it.label.lowercase()) },
                str(R.string.has_my_note).takeIf { note != null },
            ).joinToString(", ")
            val lastColor = model.library.highlights.maxByOrNull { it.created }?.color ?: HighlightColor.yellow
            val actions = buildList {
                if (model.listening.canListen(ref)) {
                    add(CustomAccessibilityAction(str(R.string.listen_from_here)) { model.listening.start(ref) })
                }
                add(CustomAccessibilityAction(str(if (bookmarked) R.string.remove_bookmark else R.string.add_bookmark)) {
                    model.toggleBookmark(ref)
                    announce(view, str(if (bookmarked) R.string.bookmark_removed else R.string.bookmarked))
                    true
                })
                if (color != null) {
                    add(CustomAccessibilityAction(str(R.string.remove_highlight)) {
                        model.removeHighlight(ref)
                        announce(view, str(R.string.highlight_removed))
                        true
                    })
                } else {
                    add(CustomAccessibilityAction(str(R.string.highlight_color, lastColor.label.lowercase())) {
                        model.highlight(ref, lastColor)
                        announce(view, str(R.string.highlighted_color, lastColor.label.lowercase()))
                        true
                    })
                }
                add(CustomAccessibilityAction(str(if (note != null) R.string.my_note else R.string.add_my_note)) { openMyNote(ref); true })
                add(CustomAccessibilityAction(str(R.string.copy)) {
                    copyVerse(context, model.citation(ref))
                    announce(view, str(R.string.copied))
                    true
                })
                add(CustomAccessibilityAction(str(R.string.share)) { shareVerse(context, model.citation(ref)); true })
            }
            val index = order++
            Box(
                place(rect).semantics {
                    traversalIndex = index
                    contentDescription = label
                    if (state.isNotEmpty()) stateDescription = state
                    onClick(label = str(R.string.verse_options)) { model.selection = ref; true }
                    customActions = actions
                },
            )
        }
        // The footer, last on the page.
        val footer = geometry.footerFrames.getOrNull(i)
        if (footer != null) {
            val index = order++
            Box(place(footer).semantics {
                traversalIndex = index
                contentDescription = str(R.string.page_description, typeset.title, address.page + 1, chapter.pages.size)
            })
        }
        }
    }
}

internal fun copyVerse(context: Context, text: String) {
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
    clipboard.setPrimaryClip(ClipData.newPlainText(str(R.string.verse_clip_label), text))
}

internal fun shareVerse(context: Context, text: String) {
    val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
    context.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}
