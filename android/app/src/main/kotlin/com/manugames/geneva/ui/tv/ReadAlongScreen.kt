package com.manugames.geneva.ui.tv

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.manugames.geneva.R
import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.BookInfo
import com.manugames.geneva.core.ChapterRef
import com.manugames.geneva.core.ReadAlong
import com.manugames.geneva.core.VerseRef
import com.manugames.geneva.ui.Icons
import com.manugames.geneva.ui.LocalPalette
import com.manugames.geneva.ui.family
import com.manugames.geneva.ui.label
import com.manugames.geneva.ui.str
import kotlinx.coroutines.launch

/** Inside the TV's overscan: Google's 5 % of the width and of the height. */
private val SafeH = 48.dp
private val SafeV = 27.dp

/**
 * The Android TV read-along (docs/ANDROID_TV.md): the chapter in large type for a room, the
 * narration playing and the word being spoken marked, the page moving with the voice. A row of
 * large buttons under it, moved between with the D-pad: Books, previous chapter, play or pause,
 * next chapter. Up and down move the text by hand. The remote's play, pause, next and previous
 * keys work too. The same model, place and narration as the phone app.
 */
@Composable
fun ReadAlongScreen(model: AppModel) {
    val palette = LocalPalette.current
    val listening = model.listening
    var picking by rememberSaveable { mutableStateOf(false) }
    val shown = ReadAlong.shownChapter(listening.currentVerse, model.position)
    val scroll = rememberScrollState()
    val scope = rememberCoroutineScope()
    val playFocus = remember { FocusRequester() }

    // While the voice carries on into the next chapter, the place goes with it, so the phone
    // opens where the TV left off. A jump to the verse being heard leaves following on.
    LaunchedEffect(listening.currentVerse?.chapterRef) {
        val verse = listening.currentVerse ?: return@LaunchedEffect
        if (verse.chapterRef != model.position.chapterRef) model.go(verse)
    }

    fun play() {
        when (val action = ReadAlong.playAction(listening.isActive, listening.resumePoint?.verse, shown)) {
            ReadAlong.PlayAction.Toggle -> listening.togglePlay()
            ReadAlong.PlayAction.Resume -> if (!listening.resume()) listening.start(VerseRef(shown.book, shown.chapter, 1))
            is ReadAlong.PlayAction.Start -> listening.start(action.ref)
        }
    }
    fun step(forward: Boolean) {
        val target = (if (forward) model.store.nextChapter(shown) else model.store.previousChapter(shown))
            ?.let { VerseRef(it.book, it.chapter, 1) }
        if (listening.isActive) {
            val before = listening.currentVerse
            if (forward) listening.nextChapter() else listening.previousChapter()
            // The voice could not go on (no recording there, or not downloaded): the chapter is
            // shown all the same, to be read, and the line under the text says why it is silent.
            if (listening.problem != null && listening.currentVerse == before && target != null) {
                listening.stop()
                model.go(target)
            }
        } else {
            target?.let { model.go(it) }
        }
    }
    fun choose(chapter: ChapterRef) {
        picking = false
        val ref = VerseRef(chapter.book, chapter.chapter, 1)
        model.go(ref)
        // Chosen to be read aloud: it starts at once. If it cannot, the chapter is shown to be
        // read, with the reason under it, rather than the one heard before.
        if (!listening.start(ref)) listening.stop()
    }

    if (picking) {
        BackHandler { picking = false }
        BookPicker(model, shown, ::choose)
        return
    }

    var controlsFocused by remember { mutableStateOf(false) }
    Box(
        Modifier.fillMaxSize().background(palette.background).onPreviewKeyEvent { event ->
            if (event.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
            // The first press of the remote lands on Play, whatever had the focus before (a
            // touch screen, or nothing).
            if (!controlsFocused && event.key in setOf(Key.DirectionLeft, Key.DirectionRight, Key.DirectionCenter, Key.Enter)) {
                runCatching { playFocus.requestFocus() }
                return@onPreviewKeyEvent true
            }
            when (event.key) {
                Key.MediaPlayPause, Key.MediaPlay, Key.MediaPause -> {
                    if (event.key == Key.MediaPlayPause || (event.key == Key.MediaPlay) != listening.isPlaying) play()
                    true
                }
                Key.MediaNext, Key.MediaFastForward -> { step(true); true }
                Key.MediaPrevious, Key.MediaRewind -> { step(false); true }
                // Up and down read on by hand; the buttons are a single row, moved along with left and right.
                Key.DirectionDown -> { scope.launch { scroll.animateScrollTo(scroll.value + 260) }; true }
                Key.DirectionUp -> { scope.launch { scroll.animateScrollTo(scroll.value - 260) }; true }
                else -> false
            }
        },
    ) {
        Column(Modifier.fillMaxSize().padding(horizontal = SafeH, vertical = SafeV)) {
            // The chapter's name stays at the top while the text moves under it.
            Text(
                model.format(shown), color = palette.accent, fontFamily = model.settings.font.family, fontSize = 28.sp,
                modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp).semantics { heading() }, textAlign = TextAlign.Center,
            )
            ChapterText(model, shown, scroll, Modifier.weight(1f).fillMaxWidth())
            listening.problem?.let {
                Text(it.label, color = palette.secondary, fontSize = 18.sp, modifier = Modifier.padding(top = 8.dp))
            }
            Row(
                Modifier.fillMaxWidth().padding(top = 14.dp).onFocusChanged { controlsFocused = it.hasFocus },
                horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                TvButton(Icons.Search, str(R.string.books)) { picking = true }
                TvButton(Icons.Previous, str(R.string.previous_chapter), enabled = model.store.previousChapter(shown) != null) { step(false) }
                TvButton(
                    if (listening.isPlaying) Icons.Pause else Icons.Play,
                    str(if (listening.isPlaying) R.string.pause else R.string.play),
                    large = true, modifier = Modifier.focusRequester(playFocus),
                ) { play() }
                TvButton(Icons.Next, str(R.string.next_chapter), enabled = model.store.nextChapter(shown) != null) { step(true) }
            }
        }
    }
    LaunchedEffect(Unit) { runCatching { playFocus.requestFocus() } }
}

/**
 * The read-along on a second screen (SecondScreen.kt, docs/CASTING.md): a TV or monitor joined by
 * cable, or a wireless display the system offers as one, while the phone stays the remote. The
 * chapter being read aloud (else the reader's place) in large type, its name at the top, the
 * spoken word marked and the text scrolling with the voice. No buttons: the phone, its
 * notification and a headset drive it.
 */
@Composable
fun SecondScreenReadAlong(model: AppModel) {
    val palette = LocalPalette.current
    val shown = ReadAlong.shownChapter(model.listening.currentVerse, model.position)
    val scroll = rememberScrollState()
    Column(Modifier.fillMaxSize().background(palette.background).padding(horizontal = SafeH, vertical = SafeV)) {
        Text(
            model.format(shown), color = palette.accent, fontFamily = model.settings.font.family, fontSize = 28.sp,
            modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp).semantics { heading() }, textAlign = TextAlign.Center,
        )
        ChapterText(model, shown, scroll, Modifier.weight(1f).fillMaxWidth())
    }
}

/** The chapter: its name, a psalm's title, and the verses, with the word being spoken marked. */
@Composable
private fun ChapterText(model: AppModel, shown: ChapterRef, scroll: androidx.compose.foundation.ScrollState, modifier: Modifier) {
    val palette = LocalPalette.current
    val listening = model.listening
    val chapter = model.chapter(shown)
    val face = model.settings.font.family
    // Where each verse sits in the scrolled column, and how its lines fell, to follow the voice.
    val tops = remember(shown) { mutableStateMapOf<Int, Int>() }
    val layouts = remember(shown) { mutableStateMapOf<Int, TextLayoutResult>() }
    var viewport by remember { mutableIntStateOf(0) }
    val spoken = listening.currentVerse?.takeIf { it.chapterRef == shown }
    val word = listening.currentWord

    LaunchedEffect(shown) { scroll.scrollTo(0) }
    // Keep the spoken line a third of the way down. Moves only when the line changes.
    val line = spoken?.let { v ->
        val layout = layouts[v.verse] ?: return@let null
        val text = layout.layoutInput.text.text
        val prefix = text.indexOf(' ') + 1
        val range = word?.let { verseText(model, v)?.let { t -> ReadAlong.wordRange(t, it) } }
        layout.getLineForOffset(prefix + (range?.first ?: 0)).let { (tops[v.verse] ?: 0) + layout.getLineTop(it).toInt() }
    }
    LaunchedEffect(line, viewport) {
        val top = line ?: return@LaunchedEffect
        if (!listening.following) return@LaunchedEffect
        scroll.animateScrollTo(ReadAlong.scrollTarget(top, viewport, scroll.maxValue), tween(450))
    }

    Column(modifier.onSizeChanged { viewport = it.height }.verticalScroll(scroll)) {
        chapter?.title?.let {
            Text(it, color = palette.secondary, fontFamily = face, fontSize = 24.sp, modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp), textAlign = TextAlign.Center)
        }
        for (verse in chapter?.verses ?: emptyList()) {
            val text = model.text(verse)
            val mark = if (spoken?.verse == verse.n) word?.let { ReadAlong.wordRange(text, it) } else null
            val annotated = buildAnnotatedString {
                withStyle(SpanStyle(color = palette.secondary, fontSize = 20.sp)) { append(verse.n.toString()) }
                append(" ")
                val start = length
                append(text)
                if (mark != null) {
                    addStyle(
                        SpanStyle(background = palette.accent.copy(alpha = 0.38f), color = if (palette.isDark) Color.White else Color.Black),
                        start + mark.first, start + mark.last + 1,
                    )
                }
            }
            Text(
                annotated, fontFamily = face, fontSize = 36.sp, lineHeight = 54.sp,
                color = if (spoken != null && spoken.verse != verse.n) palette.text.copy(alpha = 0.72f) else palette.text,
                onTextLayout = { layouts[verse.n] = it },
                modifier = Modifier.fillMaxWidth().padding(bottom = 14.dp).onGloballyPositioned { tops[verse.n] = it.positionInParent().y.toInt() },
            )
        }
        Spacer(Modifier.height(200.dp))
    }
}

private fun verseText(model: AppModel, ref: VerseRef): String? = model.store.verse(ref)?.let { model.text(it) }

/** A large button for the remote: a ring and a little growth show which one the D-pad is on. */
@Composable
private fun TvButton(
    icon: ImageVector, label: String, modifier: Modifier = Modifier, enabled: Boolean = true, large: Boolean = false, onClick: () -> Unit,
) {
    val palette = LocalPalette.current
    var focused by remember { mutableStateOf(false) }
    val shape = RoundedCornerShape(50)
    Row(
        modifier.onFocusChanged { focused = it.isFocused }.scale(if (focused) 1.08f else 1f).clip(shape)
            .background(if (focused) palette.accent else palette.surface)
            .border(2.dp, if (focused) palette.accent else palette.rule, shape)
            .clickable(enabled = enabled, onClick = onClick)
            .defaultMinSize(minHeight = if (large) 64.dp else 56.dp)
            .padding(horizontal = if (large) 24.dp else 16.dp)
            .semantics(mergeDescendants = true) { contentDescription = label },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val tint = when {
            !enabled -> palette.secondary.copy(alpha = 0.4f)
            focused -> if (palette.isDark) Color(0xFF17130A) else Color.White
            else -> palette.text
        }
        Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(if (large) 36.dp else 28.dp))
        // One line always: a long label ("Capitolo successivo") is made a little smaller to fit, never wrapped.
        val size = if (large) 22.sp else 19.sp
        BasicText(
            label, maxLines = 1, softWrap = false, modifier = Modifier.padding(start = 8.dp),
            autoSize = TextAutoSize.StepBased(minFontSize = 14.sp, maxFontSize = size, stepSize = 0.5.sp),
            style = TextStyle(color = tint, fontSize = size),
        )
    }
}

/**
 * Books, then a book's chapters, as grids of large tiles for the D-pad. Opens on the chapter on
 * the screen. Back goes from the chapters to the books, and from the books to the reading.
 */
@Composable
private fun BookPicker(model: AppModel, current: ChapterRef, choose: (ChapterRef) -> Unit) {
    val palette = LocalPalette.current
    var book by rememberSaveable { mutableStateOf<String?>(null) }
    val open = book?.let { model.store.book(it) }
    if (open != null) {
        BackHandler { book = null }
        val focus = remember { FocusRequester() }
        val state = rememberLazyGridState()
        val initial = if (open.id == current.book) current.chapter else 1
        LaunchedEffect(open.id) {
            state.scrollToItem(initial) // after the heading
            runCatching { focus.requestFocus() }
        }
        PickerGrid(open.name, state, columns = 10) {
            items((1..open.chapterCount).toList(), key = { it }) { n ->
                Tile(n.toString(), Modifier.then(if (n == initial) Modifier.focusRequester(focus) else Modifier), wide = false,
                    dimmed = !model.listening.canListen(VerseRef(open.id, n, 1)), spoken = model.format(ChapterRef(open.id, n))) {
                    choose(ChapterRef(open.id, n))
                }
            }
        }
        return
    }
    val (old, new) = ReadAlong.booksByTestament(model.store.books)
    val focus = remember { FocusRequester() }
    val state = rememberLazyGridState()
    val index = (old + new).indexOfFirst { it.id == current.book }.coerceAtLeast(0)
    LaunchedEffect(Unit) {
        // Headings take a row each: the Old Testament's before its books, the New's before its.
        state.scrollToItem(index + 1 + if (index >= old.size) 1 else 0)
        runCatching { focus.requestFocus() }
    }
    PickerGrid(str(R.string.books), state, columns = 5) {
        for ((heading, books) in listOf(str(R.string.old_testament) to old, str(R.string.new_testament) to new)) {
            item(span = { GridItemSpan(maxLineSpan) }, key = heading) {
                Text(heading, color = palette.secondary, fontSize = 20.sp, modifier = Modifier.padding(top = 12.dp, bottom = 4.dp).semantics { heading() })
            }
            items(books, key = { it.id }) { info: BookInfo ->
                Tile(info.name, if (info.id == current.book) Modifier.focusRequester(focus) else Modifier, wide = true,
                    dimmed = !model.listening.timing.hasTiming(info.id)) { book = info.id }
            }
        }
    }
}

@Composable
private fun PickerGrid(
    title: String, state: androidx.compose.foundation.lazy.grid.LazyGridState, columns: Int,
    content: androidx.compose.foundation.lazy.grid.LazyGridScope.() -> Unit,
) {
    val palette = LocalPalette.current
    Column(Modifier.fillMaxSize().background(palette.background).padding(horizontal = SafeH, vertical = SafeV)) {
        Text(title, color = palette.accent, fontSize = 30.sp, modifier = Modifier.padding(bottom = 12.dp).semantics { heading() })
        // `columns` on a television; fewer where a column would be narrower than a tile can be
        // read and pressed (a small window, large text).
        val least = (if (columns > 5) 56.dp else 120.dp) * androidx.compose.ui.platform.LocalDensity.current.fontScale.coerceAtLeast(1f)
        androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxSize()) {
            val fit = ((maxWidth - 12.dp) / (least + 12.dp)).toInt().coerceIn(1, columns)
            LazyVerticalGrid(
                GridCells.Fixed(fit), state = state, modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(6.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(12.dp),
                content = content,
            )
        }
    }
}

@Composable
private fun Tile(label: String, modifier: Modifier, wide: Boolean, dimmed: Boolean, spoken: String = label, onClick: () -> Unit) {
    val palette = LocalPalette.current
    var focused by remember { mutableStateOf(false) }
    val shape = RoundedCornerShape(14.dp)
    Box(
        modifier.onFocusChanged { focused = it.isFocused }.scale(if (focused) 1.06f else 1f).clip(shape)
            .background(if (focused) palette.accent else palette.surface)
            .border(2.dp, if (focused) palette.accent else palette.rule, shape)
            .clickable(onClick = onClick)
            .defaultMinSize(minHeight = if (wide) 64.dp else 56.dp)
            .padding(horizontal = 10.dp, vertical = 8.dp)
            // TalkBack: a chapter tile is "John 3", not "3".
            .clearAndSetSemantics { contentDescription = spoken; role = Role.Button },
        contentAlignment = Alignment.Center,
    ) {
        // A long name ("1 Thessaloniciens") is made smaller to fit, never cut.
        BasicText(
            label, maxLines = 2,
            autoSize = TextAutoSize.StepBased(minFontSize = 12.sp, maxFontSize = if (wide) 20.sp else 22.sp),
            style = TextStyle(
                textAlign = TextAlign.Center,
                fontWeight = if (focused) FontWeight.SemiBold else FontWeight.Normal,
                color = when {
                    focused -> if (palette.isDark) Color(0xFF17130A) else Color.White
                    dimmed -> palette.secondary
                    else -> palette.text
                },
            ),
        )
    }
}
