package com.manugames.geneva.ui.reader

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.systemBarsIgnoringVisibility
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.focus.focusTarget
import com.manugames.geneva.ui.announce
import androidx.compose.ui.platform.LocalView
import androidx.compose.runtime.collectAsState
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.platform.LocalContext
import androidx.window.layout.FoldingFeature
import androidx.window.layout.WindowInfoTracker
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.manugames.geneva.R
import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.ChapterRef
import com.manugames.geneva.core.VerseRef
import com.manugames.geneva.ui.LocalPalette
import com.manugames.geneva.ui.Palette
import com.manugames.geneva.ui.str
import kotlinx.coroutines.launch
import kotlin.math.roundToInt
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties
import com.manugames.geneva.ui.family

/** The height the player bar takes at the bottom of the page area while a session is open. */
val PlayerBarHeight: Dp = 64.dp

private const val PAGE_COUNT = 400_000
private const val START_PAGE = 200_000

/** Where the reader is: the first verse on the page and, if the page begins inside it, the first word. */
private class Place(val verse: VerseRef, val word: Int?)

/** Ties one pager index to one page of the stream; every other index is counted from it. */
private class Anchor(val index: Int, val address: PageAddress)

/** What the reader can be asked to do from outside (the play button needs the page's first word). */
class ReaderHandle {
    internal var firstOnPage: () -> Pair<VerseRef, Int?> = { VerseRef("GEN", 1, 1) to null }

    /** The first verse on the page and, when the page begins part-way through it, the first word. */
    fun firstVerseOnPage(): Pair<VerseRef, Int?> = firstOnPage()
}

/**
 * The x range, in the window, of a fold that splits it into a left and a right side (Jetpack
 * WindowManager's `FoldingFeature` when `isSeparating` and vertical), or null. The reader fills
 * the window edge to edge, so the window's coordinates are the reader's.
 */
@Composable
private fun rememberVerticalHinge(): ClosedFloatingPointRange<Float>? {
    val activity = LocalContext.current as? android.app.Activity ?: return null
    val layouts = remember(activity) { WindowInfoTracker.getOrCreate(activity).windowLayoutInfo(activity) }
    val info by layouts.collectAsState(initial = null)
    val fold = info?.displayFeatures?.filterIsInstance<FoldingFeature>()?.firstOrNull {
        it.isSeparating && it.orientation == FoldingFeature.Orientation.VERTICAL
    } ?: return null
    return fold.bounds.left.toFloat()..fold.bounds.right.toFloat()
}

/**
 * The paginated reader: pages like a book, one page in a narrow window and a two-page spread
 * in a wide one, across chapters and books. A port of Geneva/Reader/ReaderHostController.swift.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ReaderScreen(
    model: AppModel, handle: ReaderHandle, modifier: Modifier = Modifier,
    /** Room kept clear at the top and bottom when the controls never hide (a screen reader is on). */
    chromeTop: Dp = 0.dp, chromeBottom: Dp = 0.dp,
    /** A verse's "Add my note" or "My note" action, from TalkBack. */
    openMyNote: (VerseRef) -> Unit = {},
    /** TalkBack is on: a page the reader turns says where it is ("John 3, page 2 of 9"); one the voice turns says nothing. */
    announcePages: Boolean = false,
) {
    val view = LocalView.current
    val palette = LocalPalette.current
    val density = LocalDensity.current
    val direction = LocalLayoutDirection.current
    val measurer = rememberTextMeasurer(cacheSize = 0)
    val scope = rememberCoroutineScope()
    val listening = model.listening
    val style = remember(model.settings, palette, density) { ReaderStyle(model.settings, palette, density) }
    // Insets that do not change when the status bar hides with the controls, so showing the
    // controls never re-flows the page.
    val insets = WindowInsets.systemBarsIgnoringVisibility.union(WindowInsets.displayCutout)
    // A book-style foldable half open, or a hinge that hides pixels: where the fold is.
    val hinge = rememberVerticalHinge()

    BoxWithConstraints(modifier.fillMaxSize().background(palette.background)) {
        val width = constraints.maxWidth.toFloat()
        val height = constraints.maxHeight.toFloat()
        val dp = density.density
        val bar = if (listening.isActive) with(density) { (PlayerBarHeight + 8.dp).toPx() } else 0f
        val footerHeight = with(density) { 18.dp.toPx() * density.fontScale }
        val extraTop = with(density) { chromeTop.toPx() }
        val extraBottom = with(density) { chromeBottom.toPx() }
        // Read here, not inside `remember`: the insets arrive after the first frame.
        val insetLeft = insets.getLeft(density, direction).toFloat()
        val insetTop = insets.getTop(density).toFloat()
        val insetRight = insets.getRight(density, direction).toFloat()
        val insetBottom = insets.getBottom(density).toFloat()
        val geometry = remember(
            width, height, insetLeft, insetTop, insetRight, insetBottom, style.em, bar, footerHeight, extraTop, extraBottom, hinge,
        ) {
            ReaderGeometry.make(
                width, height, insetLeft, insetTop + extraTop, insetRight, insetBottom + bar + extraBottom,
                style.em, footerHeight, dp, hinge,
            )
        }
        val paginator = remember(style.key, geometry.columnWidth, geometry.pageHeight, model.contentRevision) {
            Paginator(model, measurer, style, geometry.columnWidth, geometry.pageHeight)
        }
        val unit = if (geometry.isSpread) 2 else 1
        val pagerState = rememberPagerState(initialPage = START_PAGE) { PAGE_COUNT }
        // The old word whose meaning is showing, with where its letters sit on the screen.
        var oldWordShown by remember { mutableStateOf<OldWordHit?>(null) }
        LaunchedEffect(pagerState.currentPage, paginator) { oldWordShown = null }
        oldWordShown?.let { hit -> OldWordPopup(hit, style, palette) { oldWordShown = null } }

        // The place survives every re-layout (rotation, fold, font change): the anchor is
        // worked out again from it, in the same pass, so the page never flashes or jumps.
        val place = remember { arrayOf(Place(model.position, model.positionWord)) }
        val jumpSeen = remember { intArrayOf(model.jumpToken) }
        var relayout by remember { mutableIntStateOf(0) }
        val anchor = remember(paginator, unit, model.jumpToken, relayout) {
            Snapshot.withoutReadObservation {
                if (jumpSeen[0] != model.jumpToken) {
                    jumpSeen[0] = model.jumpToken
                    place[0] = Place(model.position, model.positionWord)
                }
                val p = place[0]
                val chapter = paginator.chapter(p.verse.chapterRef)
                val span = chapter.typeset.verse(p.verse.verse)
                val char = when {
                    span == null -> 0
                    p.word != null && p.word < span.wordCount -> span.wordStart(p.word)
                    else -> span.textStart
                }
                // The opening of a chapter belongs to its first verse.
                val page = if (span != null && span === chapter.typeset.verses.firstOrNull() && p.word == null) 0 else chapter.pageOf(char)
                Anchor(pagerState.currentPage, PageAddress(p.verse.chapterRef, page))
            }
        }
        fun resolve(index: Int): PageAddress? = paginator.offset(anchor.address, (index - anchor.index) * unit)
        fun addresses(index: Int): List<PageAddress> {
            val left = resolve(index) ?: return emptyList()
            return if (unit == 2) listOfNotNull(left, paginator.offset(left, 1)) else listOf(left)
        }

        handle.firstOnPage = {
            val left = resolve(pagerState.currentPage)
            val chapter = left?.let { paginator.chapter(it.chapter) }
            val span = left?.let { chapter?.firstVerse(it.page) }
            if (left == null || chapter == null || span == null) model.position to null
            else VerseRef(left.chapter.book, left.chapter.chapter, span.number) to chapter.firstWord(left.page)
        }

        // Turning pages by hand during a listening session stops the page following the voice.
        val turnedByHand = remember { booleanArrayOf(false) }
        // A turn the voice made, so the page that comes says nothing.
        val turnedByVoice = remember { booleanArrayOf(false) }
        LaunchedEffect(pagerState) {
            pagerState.interactionSource.interactions.collect { if (it is DragInteraction.Start) turnedByHand[0] = true }
        }

        // Report the place on every settle; step back from a blank page past either end.
        val lastReported = remember { intArrayOf(-1) }
        LaunchedEffect(pagerState, anchor) {
            snapshotFlow { pagerState.settledPage }.collect { index ->
                val left = resolve(index)
                if (left == null) {
                    pagerState.animateScrollToPage(if (index > anchor.index) index - 1 else index + 1)
                    return@collect
                }
                val chapter = paginator.chapter(left.chapter)
                val verse = VerseRef(left.chapter.book, left.chapter.chapter, chapter.firstVerse(left.page)?.number ?: 1)
                place[0] = Place(verse, chapter.firstWord(left.page))
                val turned = lastReported[0] != -1 && lastReported[0] != index
                lastReported[0] = index
                if (turnedByHand[0]) {
                    turnedByHand[0] = false
                    if (turned) listening.stopFollowing()
                }
                if (turned && announcePages && !turnedByVoice[0]) {
                    val pages = addresses(index).map { address ->
                        val c = paginator.chapter(address.chapter)
                        str(R.string.page_description, c.typeset.title, address.page + 1, c.pages.size)
                    }
                    announce(view, pages.joinToString(", "))
                }
                turnedByVoice[0] = false
                model.readerDidShow(verse, place[0].word, hideControls = turned)
            }
        }

        // Read-along: keep the spoken word on screen while the page follows the voice.
        fun spoken(): Triple<VerseRef, Int?, Int>? {
            val verse = listening.currentVerse ?: return null
            val span = paginator.chapter(verse.chapterRef).typeset.verse(verse.verse) ?: return null
            val word = listening.currentWord?.takeIf { it < span.wordCount }
            return Triple(verse, word, if (word != null) span.wordStart(word) else span.textStart)
        }
        fun isOnScreen(chapter: ChapterRef, char: Int, index: Int): Boolean = addresses(index).any { address ->
            address.chapter == chapter && paginator.slice(address)?.let { char >= it.startChar && char < it.endChar } == true
        }
        fun bringSpokenOnScreen(turnPage: Boolean) {
            if (!listening.isActive || !listening.following) return
            val (verse, word, char) = spoken() ?: return
            val index = pagerState.currentPage
            if (isOnScreen(verse.chapterRef, char, index)) return
            if (turnPage && isOnScreen(verse.chapterRef, char, index + 1)) {
                turnedByVoice[0] = true
                scope.launch { pagerState.animateScrollToPage(index + 1) }
            } else {
                place[0] = Place(verse, word)
                relayout++
            }
        }
        LaunchedEffect(listening.followToken) { bringSpokenOnScreen(turnPage = false) }
        LaunchedEffect(listening.currentVerse, listening.currentWord, paginator) {
            if (!pagerState.isScrollInProgress) bringSpokenOnScreen(turnPage = true)
        }

        fun turn(by: Int) {
            turnedByHand[0] = true
            scope.launch { pagerState.animateScrollToPage(pagerState.currentPage + by) }
        }

        HorizontalPager(
            state = pagerState,
            // A keyboard (a Chromebook, a tablet's keyboard, a D-pad): Tab reaches the page; the
            // arrows or Page Up and Page Down turn it, Space plays and pauses the voice.
            modifier = Modifier.fillMaxSize().onKeyEvent { event ->
                if (event.type != KeyEventType.KeyDown) return@onKeyEvent false
                when (event.key) {
                    Key.DirectionRight, Key.PageDown -> { turn(1); true }
                    Key.DirectionLeft, Key.PageUp -> { turn(-1); true }
                    Key.Spacebar -> if (listening.isActive) { listening.togglePlay(); true } else false
                    else -> false
                }
            }.focusTarget(),
            beyondViewportPageCount = 1,
            key = { it },
        ) { index ->
            val shown = remember(anchor, index) { addresses(index) }
            Box(Modifier.fillMaxSize()) {
            Canvas(
                Modifier.fillMaxSize()
                    .pointerInput(anchor, index, geometry) {
                        detectTapGestures(
                            onLongPress = { at -> hit(at, shown, geometry, paginator)?.let { model.selection = it } },
                            onTap = { at ->
                                when {
                                    model.chromeVisible -> model.chromeVisible = false
                                    at.x < size.width * 0.22f -> turn(-1)
                                    at.x > size.width * 0.78f -> turn(1)
                                    else -> {
                                        // A marked old word shows its meaning; not over the voice while it plays.
                                        val word = if (model.marksOldWords && !(listening.isActive && listening.isPlaying)) {
                                            oldWordHit(at, shown, geometry, paginator, style.lineHeight, 6 * dp)
                                        } else null
                                        if (word != null) oldWordShown = word else model.chromeVisible = true
                                    }
                                }
                            },
                        )
                    },
            ) {
                geometry.gutter?.let { gutter ->
                    val x = gutter.center.x
                    drawLine(palette.rule, Offset(x, gutter.top), Offset(x, gutter.bottom), strokeWidth = 1.dp.toPx())
                }
                shown.forEachIndexed { i, address ->
                    val chapter = paginator.chapter(address.chapter)
                    val slice = chapter.pages.getOrNull(address.page) ?: return@forEachIndexed
                    val frame = geometry.textFrames[i]
                    drawPage(chapter, slice, frame, style, palette, model)
                    val footer = geometry.footerFrames[i]
                    val title = measurer.measure(chapter.typeset.title, style.footer, density = density)
                    val count = measurer.measure(str(R.string.page_of, address.page + 1, chapter.pages.size), style.footer, density = density)
                    drawText(title, topLeft = Offset(footer.left, footer.top))
                    drawText(count, topLeft = Offset(footer.right - count.size.width, footer.top))
                }
            }
            // The page as TalkBack and the other services read it: a node per verse (PageSemantics.kt).
            PageSemantics(model, paginator, shown, geometry, style.em, openMyNote)
            }
        }
    }
}

/** A tapped old word, and the box of its letters on the screen (its first line's, if broken). */
class OldWordHit(val word: OldWordSpan, val box: Rect)

/** The marked old word under a tap: the word's own box, grown to its line and `slack` either side. */
private fun oldWordHit(
    at: Offset, shown: List<PageAddress>, geometry: ReaderGeometry, paginator: Paginator, lineHeight: Float, slack: Float,
): OldWordHit? {
    shown.forEachIndexed { i, address ->
        val frame = geometry.textFrames[i]
        if (at.x < frame.left - slack || at.x > frame.right + slack || at.y < frame.top) return@forEachIndexed
        val chapter = paginator.chapter(address.chapter)
        if (chapter.typeset.oldWords.isEmpty()) return@forEachIndexed
        val slice = chapter.pages.getOrNull(address.page) ?: return@forEachIndexed
        val y = at.y - frame.top + slice.top
        if (y > slice.bottom) return@forEachIndexed
        val x = at.x - frame.left
        val layout = chapter.layout
        val char = layout.getOffsetForPosition(Offset(x.coerceIn(0f, frame.width), y))
        for (index in intArrayOf(char, char - 1, char + 1)) {
            val word = chapter.typeset.oldWordAt(index) ?: continue
            if (word.start < slice.startChar || word.start >= slice.endChar) continue
            val line = layout.getLineForOffset(word.start)
            val lineEnd = layout.getLineEnd(line, visibleEnd = true)
            val left = layout.getHorizontalPosition(word.start, usePrimaryDirection = true)
            val right = if (word.end > lineEnd) layout.getLineRight(line) else layout.getHorizontalPosition(word.end, usePrimaryDirection = true)
            val top = layout.getLineTop(line)
            val bottom = maxOf(layout.getLineBottom(line), top + lineHeight)
            if (x >= minOf(left, right) - slack && x <= maxOf(left, right) + slack && y >= top && y <= bottom) {
                return OldWordHit(word, Rect(frame.left + minOf(left, right), frame.top + top - slice.top, frame.left + maxOf(left, right), frame.top + bottom - slice.top))
            }
        }
    }
    return null
}

/** A fine dotted line under each old word on the page, in the secondary colour. */
private fun DrawScope.drawOldWordMarks(chapter: PaginatedChapter, slice: PageSlice, style: ReaderStyle, palette: Palette) {
    val words = chapter.typeset.oldWords
    if (words.isEmpty()) return
    val layout = chapter.layout
    val dot = 1.5.dp.toPx()
    val dash = PathEffect.dashPathEffect(floatArrayOf(dot, dot * 1.4f))
    val below = maxOf(2.dp.toPx(), style.em * 0.12f)
    for (w in words) {
        if (w.end <= slice.startChar || w.start >= slice.endChar) continue
        val first = layout.getLineForOffset(w.start)
        val last = layout.getLineForOffset(w.end - 1)
        for (line in first..last) {
            val s = if (line == first) w.start else layout.getLineStart(line)
            val x1 = layout.getHorizontalPosition(s, usePrimaryDirection = true)
            val x2 = if (line == last) layout.getHorizontalPosition(w.end, usePrimaryDirection = true) else layout.getLineRight(line)
            val y = layout.getLineBaseline(line) + below - slice.top
            drawLine(palette.secondary, Offset(minOf(x1, x2), y), Offset(maxOf(x1, x2), y), strokeWidth = 1.dp.toPx(), pathEffect = dash)
        }
    }
}

/** The word as printed and its meaning, anchored under (or over) the word; a tap outside closes it. */
@Composable
private fun OldWordPopup(hit: OldWordHit, style: ReaderStyle, palette: Palette, dismiss: () -> Unit) {
    val gap = with(LocalDensity.current) { 6.dp.roundToPx() }
    val margin = with(LocalDensity.current) { 12.dp.roundToPx() }
    val position = remember(hit) {
        object : PopupPositionProvider {
            override fun calculatePosition(anchorBounds: IntRect, windowSize: IntSize, layoutDirection: LayoutDirection, popupContentSize: IntSize): IntOffset {
                val centre = anchorBounds.left + hit.box.center.x.roundToInt()
                val x = (centre - popupContentSize.width / 2).coerceIn(margin, (windowSize.width - popupContentSize.width - margin).coerceAtLeast(margin))
                val under = anchorBounds.top + hit.box.bottom.roundToInt() + gap
                val over = anchorBounds.top + hit.box.top.roundToInt() - gap - popupContentSize.height
                val y = if (under + popupContentSize.height <= windowSize.height - margin) under else over.coerceAtLeast(margin)
                return IntOffset(x, y)
            }
        }
    }
    Popup(popupPositionProvider = position, onDismissRequest = dismiss, properties = PopupProperties(focusable = true)) {
        Surface(
            shape = RoundedCornerShape(14.dp), color = palette.surface, contentColor = palette.text,
            border = BorderStroke(1.dp, palette.rule), shadowElevation = 10.dp,
        ) {
            Column(
                Modifier.widthIn(max = 300.dp).padding(horizontal = 16.dp, vertical = 12.dp)
                    .semantics(mergeDescendants = true) { contentDescription = str(R.string.old_word_spoken, hit.word.printed, hit.word.entry.meaning) },
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text(hit.word.printed, fontFamily = style.settings.font.family, fontStyle = FontStyle.Italic, fontSize = style.bodySp.sp, color = palette.secondary)
                Text(hit.word.entry.meaning, fontFamily = style.settings.font.family, fontSize = style.bodySp.sp, color = palette.text)
            }
        }
    }
}

/** The verse under a long press, if the press is on a page's text. */
private fun hit(at: Offset, shown: List<PageAddress>, geometry: ReaderGeometry, paginator: Paginator): VerseRef? {
    shown.forEachIndexed { i, address ->
        val frame = geometry.textFrames[i]
        if (at.x < frame.left - 24 || at.x > frame.right + 24 || at.y < frame.top) return@forEachIndexed
        val chapter = paginator.chapter(address.chapter)
        val slice = chapter.pages.getOrNull(address.page) ?: return@forEachIndexed
        val y = at.y - frame.top + slice.top
        if (y > slice.bottom) return@forEachIndexed
        val x = (at.x - frame.left).coerceIn(0f, frame.width)
        val char = chapter.layout.getOffsetForPosition(Offset(x, y)).coerceIn(slice.startChar, (slice.endChar - 1).coerceAtLeast(slice.startChar))
        val span = chapter.typeset.verseAt(char) ?: return@forEachIndexed
        return VerseRef(address.chapter.book, address.chapter.chapter, span.number)
    }
    return null
}

/** One page: the bands behind the text (highlights, the read-along marks, the selection), then the text. */
private fun DrawScope.drawPage(
    chapter: PaginatedChapter, slice: PageSlice, frame: Rect, style: ReaderStyle, palette: Palette, model: AppModel,
) {
    val typeset = chapter.typeset
    val em = style.em
    val radius = CornerRadius(3.dp.toPx())
    fun fill(start: Int, end: Int, color: Color) {
        for (band in chapter.bands(start, end, slice, em)) {
            drawRoundRect(color, Offset(band.left, band.top), Size(band.width, band.height), radius)
        }
    }
    translate(frame.left, frame.top) {
        // Whole lines only: nothing of the line above or below this page shows.
        clipRect(left = -frame.left, top = 0f, right = size.width, bottom = slice.bottom - slice.top + 0.5f) {
            for ((number, color) in typeset.highlights) {
                val span = typeset.verse(number) ?: continue
                fill(span.textStart, span.end, palette.highlight(color))
                // Raised contrast or colour correction: a solid bar along each band's lower edge, so a highlight shows by more than its tint.
                if (palette.markHighlights) {
                    val bar = 2.dp.toPx()
                    for (band in chapter.bands(span.textStart, span.end, slice, em)) {
                        drawRect(palette.mark(color), Offset(band.left, band.bottom - bar), Size(band.width, bar))
                    }
                }
            }
            val listening = model.listening
            val spoken = listening.currentVerse?.takeIf { it.chapterRef == typeset.ref }?.let { typeset.verse(it.verse) }
            if (spoken != null) {
                // The verse being read carries a faint tint; the word being spoken is marked.
                fill(spoken.textStart, spoken.end, palette.text.copy(alpha = if (palette.isDark) 0.07f else 0.06f))
                listening.currentWord?.takeIf { it < spoken.wordCount }?.let { word ->
                    fill(spoken.wordStart(word), spoken.wordEnd(word), palette.accent.copy(alpha = palette.wordTint))
                }
            }
            model.selection?.takeIf { it.chapterRef == typeset.ref }?.let { typeset.verse(it.verse) }?.let { span ->
                fill(span.textStart, span.end, palette.accent.copy(alpha = palette.selectionTint))
            }
            // A personal note: a small mark in the margin beside the verse's first line.
            for (number in typeset.personalNotes) {
                val span = typeset.verse(number) ?: continue
                if (span.start < slice.startChar || span.start >= slice.endChar) continue
                val line = chapter.layout.getLineForOffset(span.start)
                val top = chapter.layout.getLineTop(line) - slice.top
                val lineHeight = chapter.layout.getLineBottom(line) - chapter.layout.getLineTop(line)
                val markHeight = em * 0.7f
                drawRoundRect(
                    palette.secondary, Offset(-9.dp.toPx(), top + (lineHeight - markHeight) / 2),
                    Size(3.dp.toPx(), markHeight), CornerRadius(1.5.dp.toPx()),
                )
            }
            translate(top = -slice.top) { drawLayout(chapter.layout) }
            drawOldWordMarks(chapter, slice, style, palette)
        }
    }
}

private fun DrawScope.drawLayout(layout: TextLayoutResult) = drawText(layout)
