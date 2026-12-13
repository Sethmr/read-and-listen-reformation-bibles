package com.manugames.geneva.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsIgnoringVisibility
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.manugames.geneva.BuildConfig
import com.manugames.geneva.R
import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.BookInfo
import com.manugames.geneva.core.ChapterRef
import com.manugames.geneva.core.FontChoice
import com.manugames.geneva.core.HighlightColor
import com.manugames.geneva.core.Leading
import com.manugames.geneva.core.NoteOrder
import com.manugames.geneva.core.ReaderSettings
import com.manugames.geneva.core.SearchResults
import com.manugames.geneva.core.Theme
import com.manugames.geneva.core.VerseLayout
import com.manugames.geneva.core.VerseRef
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.delay

// Shared pieces

/**
 * A sheet over the page: from the bottom edge in a narrow window, a centred card in a wide
 * one. `tall` sheets take the height they are given; the rest are as tall as their content.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun Panel(
    title: String, onDismiss: () -> Unit, tall: Boolean, dim: Boolean = true, onBack: (() -> Unit)? = null,
    actions: @Composable RowScope.() -> Unit = {}, content: @Composable ColumnScope.() -> Unit,
) {
    val palette = LocalPalette.current
    BackHandler(onBack = onBack ?: onDismiss)
    Box(Modifier.fillMaxSize()) {
        Box(
            Modifier.fillMaxSize()
                .background(if (dim) Color.Black.copy(alpha = if (palette.isDark) 0.55f else 0.35f) else Color.Transparent)
                // A tap outside closes the sheet; screen readers and Switch Access use Done or Back,
                // so this area is not offered to them (it would be a control with no name).
                .clearAndSetSemantics {}
                .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null, onClick = onDismiss),
        )
        val system = WindowInsets.systemBarsIgnoringVisibility.union(WindowInsets.displayCutout)
        BoxWithConstraints(
            Modifier.fillMaxSize()
                .windowInsetsPadding(system.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal))
                .padding(top = 8.dp),
        ) {
            val wide = maxWidth >= 700.dp && maxHeight >= 520.dp
            val shape = if (wide) RoundedCornerShape(24.dp) else RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp)
            val bottom = system.union(WindowInsets.ime).only(WindowInsetsSides.Bottom)
            Surface(
                modifier = Modifier
                    .align(if (wide) Alignment.Center else Alignment.BottomCenter)
                    .then(if (wide) Modifier.windowInsetsPadding(bottom).padding(vertical = 16.dp).width(560.dp) else Modifier.fillMaxWidth())
                    .then(
                        when {
                            tall && wide -> Modifier.fillMaxHeight(0.9f)
                            tall -> Modifier.fillMaxHeight()
                            else -> Modifier.heightIn(max = maxHeight * (if (dim) 0.92f else 0.56f))
                        },
                    )
                    .semantics { paneTitle = title },
                shape = shape, color = palette.surface, contentColor = palette.text,
                border = BorderStroke(1.dp, palette.rule), shadowElevation = 12.dp,
            ) {
                Column(if (wide) Modifier else Modifier.windowInsetsPadding(bottom)) {
                    Row(
                        Modifier.fillMaxWidth().padding(start = if (onBack != null) 4.dp else 20.dp, end = 8.dp).heightIn(min = 56.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        if (onBack != null) IconControl(Icons.Back, str(R.string.back), onClick = onBack)
                        Text(
                            // Two lines before an ellipsis: "Reading settings" at the largest text size.
                            title, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f).padding(vertical = 6.dp).semantics { heading() },
                        )
                        actions()
                        TextButton(onClick = onDismiss, modifier = Modifier.defaultMinSize(minHeight = HitSize)) {
                            Text(str(R.string.done), fontWeight = FontWeight.SemiBold)
                        }
                    }
                    HorizontalDivider(color = palette.rule)
                    content()
                }
            }
        }
    }
}

@Composable
internal fun SectionTitle(text: String, modifier: Modifier = Modifier) {
    Text(
        text, style = MaterialTheme.typography.labelLarge, color = LocalPalette.current.secondary,
        modifier = modifier.semantics { heading() },
    )
}

/**
 * How many of `labels` fit side by side in `width`, at the current text size, with no word
 * broken (each slot loses `inset` to padding and shares `gap`): `count` when they all do, fewer
 * as the text grows, down to one a row (docs/ACCESSIBILITY-ANDROID.md).
 */
@Composable
internal fun columnsThatFit(labels: List<String>, style: TextStyle, width: Dp, count: Int, inset: Dp, gap: Dp = 0.dp): Int {
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    val widest = remember(labels, style, density) {
        labels.flatMap { it.split(' ') }.maxOfOrNull { word -> measurer.measure(word, style, maxLines = 1).size.width } ?: 0
    }
    for (n in count downTo 2) {
        val slot = with(density) { ((width - gap * (n - 1)) / n - inset).toPx() }
        if (widest <= slot) return n
    }
    return 1
}

/** One choice out of a few, side by side; stacked one above another when large text would break a word. */
@Composable
internal fun <T> Segmented(options: List<T>, selected: T, name: (T) -> String, label: String, onSelect: (T) -> Unit) {
    val palette = LocalPalette.current
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold)
        val sideBySide = columnsThatFit(options.map(name), style, maxWidth - 6.dp, options.size, inset = 8.dp) == options.size
        val outer = Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(palette.control).padding(3.dp)
            .semantics { contentDescription = label }
        @Composable
        fun Option(option: T, modifier: Modifier) {
            val on = option == selected
            Box(
                modifier.defaultMinSize(minHeight = HitSize).clip(RoundedCornerShape(9.dp))
                    .background(if (on) palette.accent.copy(alpha = if (palette.isDark) 0.28f else 0.20f) else Color.Transparent)
                    .selectable(selected = on, role = Role.RadioButton) { onSelect(option) }
                    .padding(horizontal = if (sideBySide) 4.dp else 12.dp),
                contentAlignment = if (sideBySide) Alignment.Center else Alignment.CenterStart,
            ) {
                Text(
                    name(option), style = MaterialTheme.typography.bodyMedium, textAlign = if (sideBySide) TextAlign.Center else TextAlign.Start,
                    fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal,
                )
            }
        }
        if (sideBySide) Row(outer) { for (option in options) Option(option, Modifier.weight(1f)) }
        else Column(outer) { for (option in options) Option(option, Modifier.fillMaxWidth()) }
    }
}

@Composable
private fun ActionRow(title: String, icon: ImageVector, enabled: Boolean = true, state: String? = null, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().defaultMinSize(minHeight = HitSize).clip(RoundedCornerShape(12.dp)).background(palette.control)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick).alpha(if (enabled) 1f else 0.35f)
            .semantics(mergeDescendants = true) { if (state != null) stateDescription = state }
            .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, contentDescription = null, tint = palette.secondary, modifier = Modifier.size(22.dp))
        Text(title, modifier = Modifier.padding(start = 12.dp))
    }
}

@Composable
private fun EmptyState(icon: ImageVector, title: String, message: String) {
    val palette = LocalPalette.current
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 32.dp, vertical = 48.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Icon(icon, contentDescription = null, tint = palette.secondary, modifier = Modifier.size(40.dp))
        Text(title, style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center)
        Text(message, color = palette.secondary, style = MaterialTheme.typography.bodyMedium, textAlign = TextAlign.Center)
    }
}

@Composable
private fun ConfirmDeleteNote(model: AppModel, ref: VerseRef, cancel: () -> Unit, delete: () -> Unit) {
    AlertDialog(
        onDismissRequest = cancel,
        confirmButton = { TextButton(onClick = delete) { Text(str(R.string.delete), color = MaterialTheme.colorScheme.error) } },
        dismissButton = { TextButton(onClick = cancel) { Text(str(R.string.cancel)) } },
        title = { Text(str(R.string.delete_note_question)) },
        text = { Text(str(R.string.note_will_be_removed, model.format(ref))) },
        containerColor = LocalPalette.current.surface,
    )
}

private fun share(context: Context, text: String) {
    val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
    context.startActivity(Intent.createChooser(send, null))
}

private fun copy(context: Context, text: String) {
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
    clipboard.setPrimaryClip(ClipData.newPlainText(str(R.string.verse_clip_label), text))
}

// Books

@Composable
fun LibrarySheet(model: AppModel, dismiss: () -> Unit) {
    var picked by remember { mutableStateOf<BookInfo?>(null) }
    var plans by remember { mutableStateOf(false) }
    val book = picked
    if (plans) {
        PlansSheet(model, dismiss, backToBooks = { plans = false })
    } else if (book == null) {
        Panel(str(R.string.books), dismiss, tall = true) {
            val old = model.store.oldTestament
            val new = model.store.newTestament
            // Open with the book being read in view.
            val current = (old + new).indexOfFirst { it.id == model.position.book }
            val start = if (current < 0) 0 else (current + (if (current >= old.size) 2 else 1) - 6).coerceAtLeast(0)
            LazyVerticalGrid(
                // Wider cells as the text grows, so a name is never broken ("Zechariah" at 200%).
                columns = GridCells.Adaptive(132.dp * LocalDensity.current.fontScale.coerceAtLeast(1f)),
                state = rememberLazyGridState(initialFirstVisibleItemIndex = start),
                contentPadding = PaddingValues(16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxSize(),
            ) {
                if (model.readingPlans.isNotEmpty()) {
                    item(span = { GridItemSpan(maxLineSpan) }) { PlansEntry(model) { plans = true } }
                }
                item(span = { GridItemSpan(maxLineSpan) }) { SectionTitle(str(R.string.old_testament)) }
                items(old, key = { it.id }) { GridCell(it.name, it.id == model.position.book, it.name) { picked = it } }
                item(span = { GridItemSpan(maxLineSpan) }) { SectionTitle(str(R.string.new_testament), Modifier.padding(top = 16.dp)) }
                items(new, key = { it.id }) { GridCell(it.name, it.id == model.position.book, it.name) { picked = it } }
            }
        }
    } else {
        Panel(book.name, dismiss, tall = true, onBack = { picked = null }) {
            val here = if (book.id == model.position.book) model.position.chapter else 0
            LazyVerticalGrid(
                columns = GridCells.Adaptive(56.dp * LocalDensity.current.fontScale.coerceAtLeast(1f)),
                state = rememberLazyGridState(initialFirstVisibleItemIndex = (here - 20).coerceAtLeast(0)),
                contentPadding = PaddingValues(16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxSize(),
            ) {
                items((1..book.chapterCount.coerceAtLeast(1)).toList(), key = { it }) { n ->
                    GridCell(n.toString(), n == here, "${book.chapterTitleName} $n") {
                        model.go(ChapterRef(book.id, n))
                        dismiss()
                    }
                }
            }
        }
    }
}

@Composable
private fun GridCell(text: String, isCurrent: Boolean, label: String, onClick: () -> Unit) {
    val palette = LocalPalette.current
    val shape = RoundedCornerShape(10.dp)
    Box(
        Modifier.fillMaxWidth().defaultMinSize(minHeight = HitSize).clip(shape)
            .background(if (isCurrent) palette.accent.copy(alpha = 0.22f) else palette.control)
            .then(if (isCurrent) Modifier.border(1.5.dp, palette.accent, shape) else Modifier)
            .selectable(selected = isCurrent, role = Role.Button, onClick = onClick)
            .padding(horizontal = 6.dp, vertical = 4.dp)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) {
        Text(text, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyLarge)
    }
}

// Search

private sealed interface SearchPhase {
    data object Idle : SearchPhase
    data object Searching : SearchPhase
    data class Done(val results: SearchResults) : SearchPhase
    data object Failed : SearchPhase
}

@Composable
fun SearchSheet(model: AppModel, dismiss: () -> Unit) {
    val palette = LocalPalette.current
    var query by rememberSaveable { mutableStateOf("") }
    var phase by remember { mutableStateOf<SearchPhase>(SearchPhase.Idle) }
    val trimmed = query.trim()
    val parsed = if (trimmed.isEmpty()) null else model.parser.parse(trimmed)
    val focus = remember { FocusRequester() }
    fun jump(ref: VerseRef) {
        model.go(ref)
        dismiss()
    }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    LaunchedEffect(trimmed, model.settings.modernLetters) {
        if (trimmed.length < 2) {
            phase = SearchPhase.Idle
            return@LaunchedEffect
        }
        phase = SearchPhase.Searching
        delay(250)
        phase = try {
            SearchPhase.Done(model.search.search(trimmed, model.settings.modernLetters))
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            SearchPhase.Failed
        }
    }
    Panel(str(R.string.search), dismiss, tall = true) {
        OutlinedTextField(
            value = query, onValueChange = { query = it }, singleLine = true,
            placeholder = { Text(str(R.string.search_placeholder)) },
            leadingIcon = { Icon(Icons.Search, contentDescription = null) },
            trailingIcon = { if (query.isNotEmpty()) IconControl(Icons.Cancel, str(R.string.clear_search), tint = palette.secondary) { query = "" } },
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false, imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = { parsed?.let { jump(it.target) } }),
            shape = RoundedCornerShape(14.dp),
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp).focusRequester(focus),
        )
        val current = phase
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp)) {
            if (parsed != null) {
                item(key = "go") {
                    val title = if (parsed.verse == null) model.format(parsed.chapter) else model.format(parsed.target)
                    Row(
                        Modifier.fillMaxWidth().defaultMinSize(minHeight = HitSize).clip(RoundedCornerShape(12.dp))
                            .background(palette.accent.copy(alpha = 0.18f))
                            .clickable(role = Role.Button) { jump(parsed.target) }.padding(horizontal = 14.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(Icons.ChevronRight, contentDescription = null, tint = palette.accent)
                        Text(str(R.string.go_to, title), fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 8.dp))
                    }
                }
            }
            when {
                current is SearchPhase.Done && current.results.hits.isNotEmpty() -> {
                    val results = current.results
                    item(key = "count") {
                        SectionTitle(
                            when {
                                results.isTruncated -> str(R.string.verse_count_truncated, results.totalCount, results.hits.size)
                                results.totalCount == 1 -> str(R.string.verse_count_one, results.totalCount)
                                else -> str(R.string.verse_count_many, results.totalCount)
                            },
                            Modifier.padding(top = 14.dp, bottom = 4.dp),
                        )
                    }
                    items(results.hits, key = { "${it.ref.book}-${it.ref.chapter}-${it.ref.verse}" }) { hit ->
                        Column(
                            Modifier.fillMaxWidth().clickable(role = Role.Button, onClickLabel = str(R.string.go_to_the_verse)) { jump(hit.ref) }
                                .defaultMinSize(minHeight = HitSize).padding(vertical = 10.dp),
                        ) {
                            Text(model.format(hit.ref), style = MaterialTheme.typography.labelLarge, color = palette.secondary)
                            Text(
                                buildAnnotatedString {
                                    append(hit.text)
                                    for (range in hit.ranges) {
                                        val end = (range.last + 1).coerceAtMost(hit.text.length)
                                        if (range.first < end) addStyle(SpanStyle(fontWeight = FontWeight.Bold, color = palette.accent), range.first, end)
                                    }
                                },
                                maxLines = 4, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 2.dp),
                            )
                        }
                        HorizontalDivider(color = palette.rule)
                    }
                }
                parsed != null -> {}
                trimmed.length < 2 -> item(key = "empty") {
                    EmptyState(
                        Icons.Search, str(R.string.search_the_bible),
                        str(R.string.search_help),
                    )
                }
                current is SearchPhase.Searching -> item(key = "busy") {
                    Box(Modifier.fillMaxWidth().padding(32.dp), contentAlignment = Alignment.Center) {
                        CircularProgressIndicator(color = palette.accent, modifier = Modifier.semantics { contentDescription = str(R.string.searching) })
                    }
                }
                current is SearchPhase.Done -> item(key = "none") {
                    EmptyState(Icons.Search, str(R.string.no_results_for, trimmed), str(R.string.check_spelling))
                }
                current is SearchPhase.Failed -> item(key = "failed") {
                    EmptyState(
                        Icons.Info, str(R.string.search_not_working),
                        str(R.string.search_not_working_help),
                    )
                }
            }
        }
    }
}

// Saved

private enum class SavedKind(val title: Int) { Bookmarks(R.string.bookmarks), Highlights(R.string.highlights), Notes(R.string.my_notes) }

@Composable
fun SavedSheet(model: AppModel, dismiss: () -> Unit, openMyNote: (VerseRef) -> Unit) {
    val palette = LocalPalette.current
    val context = LocalContext.current
    var kind by rememberSaveable { mutableStateOf(SavedKind.Bookmarks) }
    var order by rememberSaveable { mutableStateOf(NoteOrder.newestFirst) }
    var noteQuery by rememberSaveable { mutableStateOf("") }
    var pendingDelete by remember { mutableStateOf<VerseRef?>(null) }
    val library = model.library
    fun jump(ref: VerseRef) {
        model.go(ref)
        dismiss()
    }
    Panel(str(R.string.saved), dismiss, tall = true, actions = {
        if (kind == SavedKind.Notes && library.notes.isNotEmpty()) {
            IconControl(Icons.Share, str(R.string.share_all_notes)) { share(context, model.myNotesExport(order, str(R.string.my_notes_export, model.store.edition))) }
        }
    }) {
        Column(Modifier.padding(horizontal = 16.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Segmented(SavedKind.entries, kind, { str(it.title) }, str(R.string.show)) { kind = it }
            if (kind == SavedKind.Notes && library.notes.isNotEmpty()) {
                Segmented(NoteOrder.entries, order, { it.label }, str(R.string.order)) { order = it }
                OutlinedTextField(
                    value = noteQuery, onValueChange = { noteQuery = it }, singleLine = true,
                    placeholder = { Text(str(R.string.search_my_notes)) }, leadingIcon = { Icon(Icons.Search, contentDescription = null) },
                    trailingIcon = { if (noteQuery.isNotEmpty()) IconControl(Icons.Cancel, str(R.string.clear_search), tint = palette.secondary) { noteQuery = "" } },
                    shape = RoundedCornerShape(14.dp), modifier = Modifier.fillMaxWidth(),
                )
            }
        }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(start = 16.dp, end = 8.dp, bottom = 24.dp)) {
            when (kind) {
                SavedKind.Bookmarks -> if (library.bookmarks.isEmpty()) {
                    item { EmptyState(Icons.Bookmark, str(R.string.no_bookmarks), str(R.string.no_bookmarks_help)) }
                } else {
                    items(library.bookmarks, key = { "b${it.ref}" }) { mark ->
                        SavedRow(model, mark.ref, null, null, { jump(mark.ref) }) { model.removeBookmark(mark.ref) }
                    }
                }
                SavedKind.Highlights -> if (library.highlights.isEmpty()) {
                    item { EmptyState(Icons.Edit, str(R.string.no_highlights), str(R.string.no_highlights_help)) }
                } else {
                    items(library.highlights, key = { "h${it.ref}" }) { mark ->
                        SavedRow(model, mark.ref, mark.color, null, { jump(mark.ref) }) { model.removeHighlight(mark.ref) }
                    }
                }
                SavedKind.Notes -> {
                    val notes = library.searchNotes(noteQuery, order)
                    when {
                        library.notes.isEmpty() -> item { EmptyState(Icons.Edit, str(R.string.no_notes), str(R.string.no_notes_help)) }
                        notes.isEmpty() -> item { EmptyState(Icons.Search, str(R.string.no_results_for, noteQuery.trim()), str(R.string.check_spelling)) }
                        else -> items(notes, key = { "n${it.ref}" }) { note ->
                            SavedRow(model, note.ref, null, note.text, { openMyNote(note.ref) }) { pendingDelete = note.ref }
                        }
                    }
                }
            }
        }
    }
    pendingDelete?.let { ref ->
        ConfirmDeleteNote(model, ref, cancel = { pendingDelete = null }) {
            model.deleteNote(ref)
            pendingDelete = null
        }
    }
}

@Composable
private fun SavedRow(model: AppModel, ref: VerseRef, color: HighlightColor?, note: String?, open: () -> Unit, delete: () -> Unit) {
    val palette = LocalPalette.current
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(
            Modifier.weight(1f)
                .clickable(role = Role.Button, onClickLabel = if (note != null) str(R.string.edit_your_note) else str(R.string.go_to_the_verse), onClick = open)
                .defaultMinSize(minHeight = HitSize).padding(vertical = 10.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (color != null) {
                    Box(
                        Modifier.padding(end = 8.dp).size(14.dp).clip(CircleShape).background(palette.swatch(color))
                            .semantics { contentDescription = str(R.string.color_highlight, color.label) },
                    )
                }
                Text(model.format(ref), style = MaterialTheme.typography.labelLarge, color = palette.secondary)
            }
            val verse = model.store.verse(ref)?.let { model.text(it) } ?: ""
            if (note != null) {
                Text(note, maxLines = 4, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 2.dp))
                Text(verse, maxLines = 1, overflow = TextOverflow.Ellipsis, color = palette.secondary,
                    style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(top = 2.dp))
            } else {
                Text(verse, maxLines = 3, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 2.dp))
            }
        }
        IconControl(Icons.Delete, str(R.string.delete), tint = palette.secondary, state = model.format(ref), onClick = delete)
    }
    HorizontalDivider(color = palette.rule)
}

// Reading settings and About

@Composable
fun SettingsSheet(model: AppModel, dismiss: () -> Unit) {
    var about by rememberSaveable { mutableStateOf(false) }
    var licences by rememberSaveable { mutableStateOf(false) }
    var oldWords by rememberSaveable { mutableStateOf(false) }
    var studyReminder by rememberSaveable { mutableStateOf(false) }
    var scripture by rememberSaveable { mutableStateOf(false) }
    var showOnTv by rememberSaveable { mutableStateOf(false) }
    if (showOnTv) {
        Panel(str(R.string.show_on_tv), dismiss, tall = true, onBack = { showOnTv = false }) { ShowOnTvPage(model) }
        return
    }
    if (scripture) {
        Panel(str(R.string.scripture), dismiss, tall = true, onBack = { scripture = false }) { ScripturePage() }
        return
    }
    if (studyReminder) {
        Panel(str(R.string.study_reminder), dismiss, tall = true, onBack = { studyReminder = false }) { StudyReminderPage() }
        return
    }
    if (oldWords) {
        Panel(str(R.string.old_words), dismiss, tall = true, onBack = { oldWords = false }) { OldWordsContent(model) }
        return
    }
    if (licences) {
        Panel(str(R.string.licences), dismiss, tall = true, onBack = { licences = false }) { LicencesContent(model) }
        return
    }
    if (about) {
        Panel(str(R.string.about), dismiss, tall = true, onBack = { about = false }) { AboutContent(model) { licences = true } }
        return
    }
    val palette = LocalPalette.current
    val settings = model.settings
    // Not dimmed and no taller than a little over half the window: the page behind shows each change.
    Panel(str(R.string.reading_settings), dismiss, tall = false, dim = false) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
                for (option in Theme.entries) ThemeSwatch(option, option == settings.theme) { model.updateSettings { it.copy(theme = option) } }
            }
            SectionTitle(str(R.string.section_type), Modifier.padding(top = 6.dp))
            // Three a row; fewer when large text would break a name ("Crimson Pro").
            BoxWithConstraints(Modifier.fillMaxWidth()) {
                val perRow = columnsThatFit(
                    FontChoice.entries.map { it.displayName }, MaterialTheme.typography.bodyLarge.copy(fontSize = 16.sp), maxWidth, 3, inset = 12.dp, gap = 8.dp,
                )
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    for (row in FontChoice.entries.chunked(perRow)) {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            for (choice in row) {
                                val on = choice == settings.font
                                val shape = RoundedCornerShape(10.dp)
                                Box(
                                    Modifier.weight(1f).defaultMinSize(minHeight = HitSize).clip(shape)
                                        .background(if (on) palette.accent.copy(alpha = 0.22f) else palette.control)
                                        .then(if (on) Modifier.border(1.5.dp, palette.accent, shape) else Modifier)
                                        .selectable(selected = on, role = Role.RadioButton) { model.updateSettings { it.copy(font = choice) } }
                                        .padding(horizontal = 6.dp, vertical = 4.dp)
                                        .semantics { contentDescription = str(R.string.typeface_name, choice.displayName) },
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        choice.displayName, fontFamily = choice.family, fontSize = (15 * choice.sizeFactor).sp,
                                        textAlign = TextAlign.Center, maxLines = 2,
                                    )
                                }
                            }
                        }
                    }
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(str(R.string.size_n, settings.fontSize.toInt()), modifier = Modifier.weight(1f))
                Row(Modifier.clip(RoundedCornerShape(12.dp)).background(palette.control), verticalAlignment = Alignment.CenterVertically) {
                    IconControl(Icons.Remove, str(R.string.smaller_text), enabled = settings.fontSize > ReaderSettings.MIN_FONT_SIZE) {
                        model.updateSettings { it.withFontSize(it.fontSize - 1) }
                    }
                    Box(Modifier.width(1.dp).height(24.dp).background(palette.rule))
                    IconControl(Icons.Add, str(R.string.larger_text), enabled = settings.fontSize < ReaderSettings.MAX_FONT_SIZE) {
                        model.updateSettings { it.withFontSize(it.fontSize + 1) }
                    }
                }
            }
            val sampleSize = settings.fontSize * settings.font.sizeFactor
            Text(
                str(R.string.sample_text),
                style = TextStyle(
                    color = palette.text, fontFamily = settings.font.family, fontSize = sampleSize.sp,
                    lineHeight = (sampleSize * settings.leading.multiple).sp,
                ),
                modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(palette.background)
                    .border(1.dp, palette.rule, RoundedCornerShape(10.dp)).padding(14.dp),
            )
            Segmented(Leading.entries, settings.leading, { it.label }, str(R.string.line_spacing)) { choice -> model.updateSettings { it.copy(leading = choice) } }
            SectionTitle(str(R.string.section_layout), Modifier.padding(top = 6.dp))
            Segmented(VerseLayout.entries, settings.verseLayout, { it.label }, str(R.string.verses)) { choice -> model.updateSettings { it.copy(verseLayout = choice) } }
            SwitchRow(str(R.string.verse_numbers), settings.showVerseNumbers) { on -> model.updateSettings { it.copy(showVerseNumbers = on) } }
            SwitchRow(str(R.string.justified), settings.justified) { on -> model.updateSettings { it.copy(justified = on) } }
            // Only an edition with an old spelling to modernise has this switch (the 1599 English).
            if (model.store.hasModernLetters) SwitchRow(str(R.string.modern_letters), settings.modernLetters) { on -> model.updateSettings { it.copy(modernLetters = on) } }
            if (model.store.hasModernLetters) Text(
                str(R.string.modern_letters_help),
                style = MaterialTheme.typography.bodySmall, color = palette.secondary,
            )
            // Only an edition with a glossary of its old words has these (the 1599 English).
            if (model.glossary != null) {
                SwitchRow(str(R.string.mark_old_words), settings.markOldWords) { on -> model.updateSettings { it.copy(markOldWords = on) } }
                ActionRow(str(R.string.old_words), Icons.Search) { oldWords = true }
                Text(str(R.string.old_words_help), style = MaterialTheme.typography.bodySmall, color = palette.secondary)
            }
            // Only when the narration is a download (docs/NARRATION_DOWNLOAD.md).
            NarrationSettings(model)
            // Off by default (StudyReminders.kt).
            StudyReminderRow { studyReminder = true }
            // Off by default (ScriptureNotifications.kt).
            ScriptureRow { scripture = true }
            // A cable to a TV, the system's screen cast, or the sound alone (docs/CASTING.md).
            ShowOnTvRow { showOnTv = true }
            SwitchRow(str(R.string.keep_screen_on), settings.keepScreenOn) { on -> model.updateSettings { it.copy(keepScreenOn = on) } }
            // TalkBack never talks over the voice; a new chapter's name is its one announcement (docs/ACCESSIBILITY-ANDROID.md).
            SectionTitle(str(R.string.listening_with_talkback), Modifier.padding(top = 4.dp))
            SwitchRow(str(R.string.announce_chapters), settings.announceChapters) { on -> model.updateSettings { it.copy(announceChapters = on) } }
            Text(str(R.string.announce_chapters_help), color = LocalPalette.current.secondary, style = MaterialTheme.typography.bodySmall)
            ActionRow(str(R.string.about), Icons.Info) { about = true }
        }
    }
}

@Composable
internal fun SwitchRow(title: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        Modifier.fillMaxWidth().defaultMinSize(minHeight = HitSize).toggleable(value = checked, role = Role.Switch, onValueChange = onChange),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(title, modifier = Modifier.weight(1f))
        Switch(checked = checked, onCheckedChange = null)
    }
}

@Composable
private fun ThemeSwatch(option: Theme, selected: Boolean, onClick: () -> Unit) {
    val palette = LocalPalette.current
    val swatch = Palette(option)
    Column(
        Modifier.clip(RoundedCornerShape(12.dp)).selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .defaultMinSize(minWidth = 72.dp, minHeight = HitSize).padding(vertical = 4.dp)
            .semantics { contentDescription = str(R.string.theme_name, option.label) },
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Box(
            Modifier.size(52.dp)
                .then(if (selected) Modifier.border(2.5.dp, palette.accent, CircleShape) else Modifier)
                .padding(4.dp).clip(CircleShape).background(swatch.background).border(1.dp, swatch.secondary, CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            Text("Aa", color = swatch.text, fontFamily = FontChoice.serif.family)
        }
        Text(
            option.label, style = MaterialTheme.typography.bodySmall,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            color = if (selected) palette.accent else palette.text,
        )
    }
}

@Composable
private fun LicencesContent(model: AppModel) {
    val palette = LocalPalette.current
    val paragraphs = remember { (model.store.licenses() ?: "").split(Regex("\\n\\s*\\n")).map { it.trim('\n') }.filter { it.isNotBlank() } }
    SelectionContainer {
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (paragraphs.isEmpty()) item { Text(str(R.string.licences_missing), color = palette.secondary) }
            items(paragraphs) { Text(it, style = MaterialTheme.typography.bodySmall) }
        }
    }
}

@Composable
private fun AboutContent(model: AppModel, openLicences: () -> Unit) {
    val palette = LocalPalette.current
    val sections = remember { model.store.attribution()?.let { Credits.parse(it, model.store.edition) } ?: emptyList() }
    SelectionContainer {
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 20.dp),
            verticalArrangement = Arrangement.spacedBy(24.dp),
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(str(R.string.app_name), style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.SemiBold, modifier = Modifier.semantics { heading() })
                Text(model.store.edition, style = MaterialTheme.typography.titleMedium)
                Text(str(R.string.version_line, BuildConfig.VERSION_NAME, BuildConfig.VERSION_CODE.toString()), color = palette.secondary)
                if (model.listening.timing.isAvailable) {
                    Text(str(R.string.synthetic_voice), modifier = Modifier.padding(top = 6.dp))
                }
                Text(str(R.string.deleting_removes), color = palette.secondary)
            }
            if (sections.isEmpty()) Text(str(R.string.credits_missing), color = palette.secondary)
            for (section in sections) {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    section.heading?.let { title ->
                        Text(
                            title, style = MaterialTheme.typography.labelLarge, color = palette.secondary,
                            modifier = Modifier.semantics {
                                heading()
                                contentDescription = title.lowercase().replaceFirstChar { it.uppercase() }
                            },
                        )
                    }
                    for (paragraph in section.paragraphs) Text(Credits.styled(paragraph), lineHeight = 22.sp)
                }
            }
            ActionRow(str(R.string.licences), Icons.Info, onClick = openLicences)
        }
    }
}

/** The glossary from A to Z, with a field to find a word or a meaning. */
@Composable
private fun OldWordsContent(model: AppModel) {
    val palette = LocalPalette.current
    var query by rememberSaveable { mutableStateOf("") }
    val all = remember { (model.glossary?.entries ?: emptyList()).sortedWith(compareBy({ it.word.lowercase() }, { if (it.verses == null) 0 else 1 })) }
    val typed = query.trim()
    val shown = if (typed.isEmpty()) all else all.filter { e ->
        e.word.contains(typed, ignoreCase = true) || e.meaning.contains(typed, ignoreCase = true) || e.forms.any { it.contains(typed, ignoreCase = true) }
    }
    Column {
        OutlinedTextField(
            value = query, onValueChange = { query = it }, singleLine = true,
            placeholder = { Text(str(R.string.old_words)) },
            leadingIcon = { Icon(Icons.Search, contentDescription = null) },
            trailingIcon = { if (query.isNotEmpty()) IconControl(Icons.Cancel, str(R.string.clear_search), tint = palette.secondary) { query = "" } },
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false),
            shape = RoundedCornerShape(14.dp),
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
        )
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 20.dp, vertical = 8.dp)) {
            items(shown, key = { it.word + "|" + it.meaning }) { entry ->
                Column(Modifier.fillMaxWidth().padding(vertical = 8.dp).semantics(mergeDescendants = true) {}) {
                    Text(entry.word, fontStyle = FontStyle.Italic)
                    Text(entry.meaning, color = palette.secondary)
                    entry.verses?.takeIf { it.isNotEmpty() }?.let { verses ->
                        val places = verses.sortedWith(compareBy({ model.store.book(it.book)?.ordinal ?: 0 }, { it.chapter }, { it.verse }))
                            .joinToString(", ") { model.format(it) }
                        Text(str(R.string.old_word_in, places), color = palette.secondary, style = MaterialTheme.typography.bodySmall)
                    }
                }
                HorizontalDivider(color = palette.rule)
            }
        }
    }
}

/** Turns the plain-text credits file into headed sections. A port of the iOS `Credits`. */
object Credits {
    class Section(val heading: String?, val paragraphs: List<String>)

    fun parse(text: String, omittingTitle: String? = null): List<Section> {
        val sections = ArrayList<Section>()
        var heading: String? = null
        var paragraphs = ArrayList<String>()
        var current = ArrayList<String>()
        fun endParagraph() {
            if (current.isNotEmpty()) paragraphs += current.joinToString(" ")
            current = ArrayList()
        }
        fun endSection() {
            endParagraph()
            if (heading == null && omittingTitle != null) paragraphs.removeAll { it.equals(omittingTitle, ignoreCase = true) }
            if (heading != null || paragraphs.isNotEmpty()) sections += Section(heading, paragraphs)
            paragraphs = ArrayList()
        }
        for (raw in text.lines()) {
            val line = raw.trim()
            when {
                line.isEmpty() -> endParagraph()
                isHeading(line) -> {
                    endSection()
                    heading = line
                }
                else -> {
                    val last = current.lastOrNull()
                    if (last != null && (endsSentence(last) || label(line) != null)) endParagraph()
                    current += line
                }
            }
        }
        endSection()
        return sections
    }

    /** "Source:", "Licence:" and the like in bold. */
    fun styled(paragraph: String): AnnotatedString = buildAnnotatedString {
        val label = label(paragraph)
        if (label != null && paragraph.startsWith(label)) {
            withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) { append(label) }
            append(paragraph.substring(label.length))
        } else {
            append(paragraph)
        }
    }

    private fun isHeading(line: String): Boolean = line == line.uppercase() && line.any { it.isLetter() }

    private fun endsSentence(line: String): Boolean {
        val end = line.trimEnd('"', '\'', ')', ']', '”', '’')
        return end.endsWith('.') || end.endsWith('!') || end.endsWith('?')
    }

    private fun label(line: String): String? {
        val colon = line.indexOf(": ")
        if (colon <= 0) return null
        val name = line.substring(0, colon)
        if (!name.first().isUpperCase() || name.length > 30 || !name.all { it.isLetter() || it == ' ' || it == '-' }) return null
        return "$name:"
    }
}

// The verse sheet

@Composable
fun VerseSheet(model: AppModel, ref: VerseRef, dismiss: () -> Unit, openMyNote: (VerseRef) -> Unit) {
    val palette = LocalPalette.current
    val context = LocalContext.current
    var listenProblem by remember { mutableStateOf<String?>(null) }
    val verseText = model.store.verse(ref)?.let { model.text(it) } ?: ""
    val current = model.highlightColor(ref)
    val bookmarked = model.isBookmarked(ref)
    val myNote = model.note(ref)
    Panel(model.format(ref), dismiss, tall = false) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            // Three tiles side by side; with large text, one full-width row each, so no word is broken.
            val offersDownload = model.needsNarrationDownload(ref)
            val canListen = offersDownload || model.listening.canListen(ref)
            val listen = {
                // The card replaces this sheet (the app shows one sheet at a time).
                if (offersDownload) { model.selection = null; model.narration.offer() }
                else if (model.listening.start(ref)) dismiss()
                else listenProblem = model.listening.problem?.label ?: str(R.string.listening_could_not_start)
            }
            val bookmarkTitle = if (bookmarked) str(R.string.remove_bookmark) else str(R.string.add_bookmark)
            val bookmarkIcon = if (bookmarked) Icons.BookmarkFilled else Icons.Bookmark
            val bookmarkState = if (bookmarked) str(R.string.bookmarked) else str(R.string.not_bookmarked)
            BoxWithConstraints(Modifier.fillMaxWidth()) {
                val titles = listOfNotNull(if (canListen) str(R.string.listen_from_here) else null, str(R.string.my_note), bookmarkTitle)
                val tiles = columnsThatFit(titles, MaterialTheme.typography.bodySmall, maxWidth, titles.size, inset = 12.dp, gap = 8.dp) == titles.size
                if (tiles) {
                    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        if (canListen) ActionTile(str(R.string.listen_from_here), Icons.Play, onClick = listen)
                        ActionTile(str(R.string.my_note), Icons.Edit) { openMyNote(ref) }
                        ActionTile(bookmarkTitle, bookmarkIcon, state = bookmarkState) { model.toggleBookmark(ref) }
                    }
                } else {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        if (canListen) ActionRow(str(R.string.listen_from_here), Icons.Play, onClick = listen)
                        ActionRow(str(R.string.my_note), Icons.Edit) { openMyNote(ref) }
                        ActionRow(bookmarkTitle, bookmarkIcon, state = bookmarkState) { model.toggleBookmark(ref) }
                    }
                }
            }
            // The four colours and Remove side by side; with large text, one row each (a swatch, then its name).
            BoxWithConstraints(Modifier.fillMaxWidth()) {
                val names = HighlightColor.entries.map { it.label } + str(R.string.remove)
                val side = columnsThatFit(names, MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold), maxWidth, names.size, inset = 4.dp) == names.size
                @Composable
                fun Choice(name: String, description: String, enabled: Boolean, selected: Boolean?, modifier: Modifier, onClick: () -> Unit, mark: @Composable () -> Unit) {
                    val base = modifier.clip(RoundedCornerShape(12.dp))
                        .then(
                            if (selected != null) Modifier.selectable(selected = selected, role = Role.Button, onClick = onClick)
                            else Modifier.clickable(enabled = enabled, role = Role.Button, onClick = onClick),
                        )
                        .alpha(if (enabled) 1f else 0.35f)
                        .defaultMinSize(minHeight = HitSize).padding(vertical = 4.dp)
                        .semantics { contentDescription = description }
                    val weight = if (selected == true) FontWeight.SemiBold else FontWeight.Normal
                    if (side) {
                        Column(base, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            mark()
                            Text(name, style = MaterialTheme.typography.bodySmall, maxLines = 1, fontWeight = weight)
                        }
                    } else {
                        Row(base.padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            mark()
                            Text(name, style = MaterialTheme.typography.bodyLarge, fontWeight = weight)
                        }
                    }
                }
                val content: @Composable (Modifier) -> Unit = { each ->
                    for (color in HighlightColor.entries) {
                        val selected = current == color
                        Choice(color.label, str(R.string.color_highlight, color.label), true, selected, each, onClick = {
                            model.highlight(ref, color)
                            dismiss()
                        }) {
                            Box(
                                Modifier.size(40.dp)
                                    .then(if (selected) Modifier.border(2.dp, palette.text, CircleShape) else Modifier)
                                    .padding(4.dp).clip(CircleShape).background(palette.highlight(color))
                                    .border(2.dp, palette.swatch(color), CircleShape),
                                contentAlignment = Alignment.Center,
                            ) {
                                if (selected) Icon(Icons.Check, contentDescription = null, tint = palette.text, modifier = Modifier.size(18.dp))
                            }
                        }
                    }
                    Choice(str(R.string.remove), str(R.string.remove_highlight), current != null, null, each, onClick = {
                        model.removeHighlight(ref)
                        dismiss()
                    }) {
                        Box(Modifier.size(40.dp), contentAlignment = Alignment.Center) {
                            Icon(Icons.Cancel, contentDescription = null, tint = palette.secondary, modifier = Modifier.size(28.dp))
                        }
                    }
                }
                if (side) Row(Modifier.fillMaxWidth()) { content(Modifier.weight(1f)) }
                else Column(Modifier.fillMaxWidth()) { content(Modifier.fillMaxWidth()) }
            }
            if (myNote != null) {
                Column(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(palette.control)
                        .clickable(role = Role.Button, onClickLabel = str(R.string.edit_your_note)) { openMyNote(ref) }.padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(str(R.string.my_note), style = MaterialTheme.typography.labelLarge, color = palette.secondary)
                    Text(myNote.text, maxLines = 4, overflow = TextOverflow.Ellipsis)
                }
            }
            SelectionContainer {
                Text(verseText, style = TextStyle(color = palette.text, fontFamily = model.settings.font.family, fontSize = 18.sp, lineHeight = 26.sp))
            }
            // The verse's old words, so one near the page's edge (where a tap turns the page) is a press away.
            val oldWords = remember(ref, model.settings) { model.oldWords(ref) }
            if (oldWords.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    SectionTitle(str(R.string.old_words))
                    for ((word, entry) in oldWords) {
                        Row(
                            Modifier.semantics(mergeDescendants = true) { contentDescription = str(R.string.old_word_spoken, word, entry.meaning) },
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Text(word, fontStyle = FontStyle.Italic)
                            Text(entry.meaning, color = palette.secondary)
                        }
                    }
                }
            }
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                ActionRow(str(R.string.copy), Icons.Copy) {
                    copy(context, model.citation(ref))
                    dismiss()
                }
                ActionRow(str(R.string.share), Icons.Share) { share(context, model.citation(ref)) }
            }
        }
    }
    listenProblem?.let { CannotListenDialog(it) { listenProblem = null } }
}

@Composable
private fun RowScope.ActionTile(title: String, icon: ImageVector, state: String? = null, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Column(
        Modifier.weight(1f).fillMaxHeight().defaultMinSize(minHeight = 64.dp).clip(RoundedCornerShape(12.dp)).background(palette.control)
            .clickable(role = Role.Button, onClick = onClick).padding(horizontal = 6.dp, vertical = 10.dp)
            .semantics(mergeDescendants = true) { if (state != null) stateDescription = state },
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterVertically),
    ) {
        Icon(icon, contentDescription = null, tint = palette.text, modifier = Modifier.size(24.dp))
        Text(title, style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center, maxLines = 2)
    }
}

// My note

/** Writes or edits the reader's own note on a verse. The note is saved as it is typed. */
@Composable
fun NoteEditorSheet(model: AppModel, ref: VerseRef, dismiss: () -> Unit) {
    val palette = LocalPalette.current
    var text by rememberSaveable(ref) { mutableStateOf(model.note(ref)?.text ?: "") }
    var confirming by remember { mutableStateOf(false) }
    var deleted by remember { mutableStateOf(false) }
    val latest = rememberUpdatedState(text)
    val focus = remember { FocusRequester() }
    LaunchedEffect(text) {
        delay(600)
        if (!deleted) model.setNote(text, ref)
    }
    DisposableEffect(ref) { onDispose { if (!deleted) model.setNote(latest.value, ref) } }
    LaunchedEffect(Unit) { if (text.isEmpty()) runCatching { focus.requestFocus() } }
    Panel(str(R.string.my_note), dismiss, tall = true, actions = {
        if (model.note(ref) != null || text.isNotBlank()) IconControl(Icons.Delete, str(R.string.delete_note), tint = palette.secondary) { confirming = true }
    }) {
        Column(Modifier.fillMaxSize().padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(model.format(ref), style = MaterialTheme.typography.labelLarge, color = palette.secondary)
            Text(
                model.store.verse(ref)?.let { model.text(it) } ?: "", maxLines = 3, overflow = TextOverflow.Ellipsis,
                color = palette.secondary, style = MaterialTheme.typography.bodyMedium,
            )
            OutlinedTextField(
                value = text, onValueChange = { text = it },
                placeholder = { Text(str(R.string.write_a_note)) },
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                shape = RoundedCornerShape(14.dp),
                modifier = Modifier.fillMaxWidth().weight(1f).focusRequester(focus)
                    .semantics { contentDescription = str(R.string.my_note_on, model.format(ref)) },
            )
        }
    }
    if (confirming) {
        ConfirmDeleteNote(model, ref, cancel = { confirming = false }) {
            deleted = true
            model.deleteNote(ref)
            confirming = false
            dismiss()
        }
    }
}

/** Kept so a missing-data build still says something useful. */
@Composable
fun MissingDataScreen() {
    Box(Modifier.fillMaxSize().background(Color(0xFF101012)).padding(32.dp), contentAlignment = Alignment.Center) {
        Text(str(R.string.bible_text_not_opened), color = Color(0xFFDAD5CA), textAlign = TextAlign.Center)
    }
}
