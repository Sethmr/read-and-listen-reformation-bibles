package com.manugames.geneva.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsIgnoringVisibility
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.manugames.geneva.R
import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.ListeningModel
import com.manugames.geneva.core.SleepTimer
import com.manugames.geneva.core.VerseRef
import com.manugames.geneva.ui.reader.PlayerBarHeight
import com.manugames.geneva.ui.reader.ReaderHandle
import kotlin.math.ceil
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

/** The screens the top bar opens. */
enum class Route { Library, Search, Saved, Settings, Plans }

/** The smallest size of anything that can be tapped. */
val HitSize: Dp = 48.dp


@Composable
private fun Pill(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val palette = LocalPalette.current
    Surface(
        modifier = modifier, shape = CircleShape, color = palette.surface, contentColor = palette.text,
        border = BorderStroke(1.dp, palette.rule), shadowElevation = 4.dp, content = content,
    )
}

/** A round control: an icon with a spoken name, at least `HitSize` across. */
@Composable
fun IconControl(
    icon: ImageVector, label: String, modifier: Modifier = Modifier, enabled: Boolean = true,
    tint: Color = LocalPalette.current.text, state: String? = null, onClick: () -> Unit,
) {
    Box(
        modifier
            .defaultMinSize(HitSize, HitSize)
            .clip(CircleShape)
            .clickable(enabled = enabled, role = Role.Button, onClickLabel = null, onClick = onClick)
            .alpha(if (enabled) 1f else 0.35f)
            .semantics {
                contentDescription = label
                if (state != null) stateDescription = state
            },
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(24.dp))
    }
}

/** The controls over the page: the bar at the top, the chapter stepper at the bottom. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ChromeOverlay(model: AppModel, handle: ReaderHandle, hint: String?, open: (Route) -> Unit) {
    Column(
        Modifier
            .fillMaxSize()
            .windowInsetsPadding(WindowInsets.systemBarsIgnoringVisibility.union(WindowInsets.displayCutout))
            .padding(horizontal = 12.dp, vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        TopBar(model, handle, open)
        Spacer(Modifier.weight(1f))
        if (hint != null) {
            val palette = LocalPalette.current
            Surface(
                shape = RoundedCornerShape(18.dp), color = palette.surface, contentColor = palette.text,
                border = BorderStroke(1.dp, palette.rule), shadowElevation = 4.dp,
                modifier = Modifier.widthIn(max = 420.dp).padding(bottom = 8.dp),
            ) {
                Text(
                    hint, style = MaterialTheme.typography.bodyMedium, textAlign = TextAlign.Center,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp),
                )
            }
        }
        BottomBar(model, Modifier.padding(bottom = if (model.listening.isActive) PlayerBarHeight else 0.dp))
    }
}

@Composable
private fun TopBar(model: AppModel, handle: ReaderHandle, open: (Route) -> Unit) {
    val palette = LocalPalette.current
    val listening = model.listening
    val title = model.format(model.position.chapterRef)
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        // Fold the right-hand buttons into a menu when the window is too narrow for all of them.
        val fixed = (if (model.canGoBack) 56.dp else 0.dp) + 8.dp + 132.dp + 8.dp + (if (listening.isAvailable) HitSize else 0.dp)
        val folded = when {
            maxWidth >= fixed + HitSize * 3 -> 0
            maxWidth >= fixed + HitSize * 2 -> 2
            else -> 3
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (model.canGoBack) {
                Pill { IconControl(Icons.Back, str(R.string.back)) { model.goBack() } }
            }
            // The title takes what is left of the row and no more than it needs; the buttons sit at the end.
            Box(Modifier.weight(1f)) {
            Pill {
                Row(
                    Modifier
                        .clip(CircleShape)
                        .clickable(role = Role.Button, onClickLabel = str(R.string.open_books_action)) { open(Route.Library) }
                        .defaultMinSize(minHeight = HitSize)
                        .padding(horizontal = 16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(title, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false))
                    Icon(Icons.ExpandMore, contentDescription = null, tint = palette.secondary, modifier = Modifier.padding(start = 4.dp).size(20.dp))
                }
            }
            }
            Pill {
                Row(Modifier.padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (listening.isAvailable) ListenButton(model, handle)
                    val routes = listOf(
                        Triple(Route.Search, Icons.Search, str(R.string.search)),
                        Triple(Route.Saved, Icons.Bookmark, str(R.string.saved)),
                        Triple(Route.Settings, Icons.TextSize, str(R.string.reading_settings)),
                    )
                    for ((route, icon, label) in routes.dropLast(folded)) {
                        IconControl(icon, label) { open(route) }
                    }
                    val inMenu = routes.takeLast(folded)
                    if (inMenu.isNotEmpty()) {
                        var shown by remember { mutableStateOf(false) }
                        Box {
                            IconControl(Icons.More, str(R.string.more)) { shown = true }
                            DropdownMenu(expanded = shown, onDismissRequest = { shown = false }, containerColor = palette.surface) {
                                for ((route, icon, label) in inMenu) {
                                    DropdownMenuItem(
                                        text = { Text(label) },
                                        leadingIcon = { Icon(icon, contentDescription = null) },
                                        onClick = { shown = false; open(route) },
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/** Starts listening at the first word on the page, or picks up where listening left off in this chapter. */
fun startListening(model: AppModel, handle: ReaderHandle): Boolean {
    val listening = model.listening
    if (listening.resumePoint?.verse?.chapterRef == model.position.chapterRef && listening.resume()) return true
    val (verse, word) = handle.firstVerseOnPage()
    return listening.start(verse, word)
}

@Composable
private fun ListenButton(model: AppModel, handle: ReaderHandle) {
    val listening = model.listening
    var problem by remember { mutableStateOf<String?>(null) }
    val playing = listening.isActive && listening.isPlaying
    val canUse = listening.isActive || listening.canListen(model.position)
    IconControl(
        if (playing) Icons.Pause else Icons.Play,
        if (listening.isActive) (if (playing) str(R.string.pause) else str(R.string.play)) else str(R.string.listen),
        enabled = canUse, state = if (canUse) null else str(R.string.no_recording_for_chapter),
    ) {
        if (listening.isActive) {
            listening.togglePlay()
        } else if (!startListening(model, handle)) {
            problem = listening.problem?.label ?: str(R.string.listening_could_not_start)
        }
    }
    problem?.let { CannotListenDialog(it) { problem = null } }
}

@Composable
fun CannotListenDialog(message: String, dismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = dismiss,
        confirmButton = { TextButton(onClick = dismiss) { Text(str(R.string.ok)) } },
        title = { Text(str(R.string.cannot_listen)) },
        text = { Text(message) },
        containerColor = LocalPalette.current.surface,
    )
}

@Composable
private fun BottomBar(model: AppModel, modifier: Modifier = Modifier) {
    val palette = LocalPalette.current
    val ref = model.position
    val chapter = ref.chapterRef
    val previous = model.store.previousChapter(chapter)
    val next = model.store.nextChapter(chapter)
    val book = model.store.book(ref.book)
    val count = (book?.chapterCount ?: 1).coerceAtLeast(1)
    val verses = (book?.verseCounts?.getOrNull(ref.chapter - 1) ?: 1).coerceAtLeast(1)
    val within = (ref.verse - 1).coerceAtLeast(0).toFloat() / verses
    val fraction = ((ref.chapter - 1 + within) / count).coerceIn(0f, 1f)
    Row(modifier, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Pill { IconControl(Icons.ChevronLeft, str(R.string.previous_chapter), enabled = previous != null) { previous?.let { model.go(it) } } }
        Pill(Modifier.weight(1f, fill = false).widthIn(max = 420.dp)) {
            Column(
                Modifier
                    .defaultMinSize(minHeight = HitSize)
                    .padding(horizontal = 18.dp)
                    .clearAndSetSemantics {
                        contentDescription = str(R.string.chapter_of_in_book, ref.chapter, count, book?.name ?: ref.book)
                        stateDescription = str(R.string.percent_through_book, (fraction * 100).roundToInt())
                    },
                verticalArrangement = Arrangement.Center, horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(str(R.string.chapter_of, ref.chapter, count), style = MaterialTheme.typography.bodyMedium, maxLines = 1)
                Box(
                    Modifier.padding(top = 5.dp).fillMaxWidth().height(3.dp).clip(CircleShape)
                        .background(palette.text.copy(alpha = 0.18f)),
                ) {
                    Box(Modifier.fillMaxWidth(fraction.coerceAtLeast(0.02f)).height(3.dp).clip(CircleShape).background(palette.secondary))
                }
            }
        }
        Pill { IconControl(Icons.ChevronRight, str(R.string.next_chapter), enabled = next != null) { next?.let { model.go(it) } } }
    }
}

// The player bar

private fun sleepText(listening: ListeningModel, nowMs: Long): String = when (val timer = listening.sleepTimer) {
    SleepTimer.Off -> str(R.string.off)
    SleepTimer.EndOfChapter -> str(R.string.end_of_chapter)
    is SleepTimer.Until -> {
        val minutes = ceil((timer.deadlineMs - nowMs).coerceAtLeast(0L) / 60_000.0).toInt()
        if (minutes == 1) str(R.string.one_minute_left) else str(R.string.minutes_left, minutes)
    }
}

/** The bar at the bottom of the page while a listening session is open. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun PlayerBar(model: AppModel, openMyNote: (VerseRef) -> Unit, modifier: Modifier = Modifier) {
    val palette = LocalPalette.current
    val listening = model.listening
    // The minutes left on a timed sleep timer, kept fresh while the bar shows.
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(listening.sleepTimer) {
        while (listening.sleepTimer is SleepTimer.Until) {
            now = System.currentTimeMillis()
            delay(15_000)
        }
    }
    BoxWithConstraints(
        modifier
            .fillMaxWidth()
            .windowInsetsPadding(
                WindowInsets.systemBarsIgnoringVisibility.union(WindowInsets.displayCutout)
                    .only(WindowInsetsSides.Bottom + WindowInsetsSides.Horizontal),
            )
            .padding(horizontal = 12.dp)
            .height(PlayerBarHeight),
        contentAlignment = Alignment.Center,
    ) {
        val full = maxWidth >= HitSize * 7 + 110.dp
        val narrow = maxWidth < HitSize * 6 + 76.dp
        val verse = listening.currentVerse
        val armed = listening.sleepTimer != SleepTimer.Off
        Pill(Modifier.widthIn(max = 640.dp)) {
            Row(Modifier.padding(horizontal = 6.dp).height(52.dp), verticalAlignment = Alignment.CenterVertically) {
                IconControl(Icons.Close, str(R.string.close_player)) { listening.stop() }
                IconControl(Icons.Previous, str(R.string.back_one_verse)) { listening.skipVerse(-1) }
                IconControl(
                    if (listening.isPlaying) Icons.Pause else Icons.Play, if (listening.isPlaying) str(R.string.pause) else str(R.string.play),
                    state = if (listening.isPlaying) str(R.string.playing) else listening.problem?.label ?: str(R.string.paused),
                ) { listening.togglePlay() }
                IconControl(Icons.Next, str(R.string.forward_one_verse)) { listening.skipVerse(1) }
                Box(Modifier.weight(1f).padding(horizontal = 4.dp), contentAlignment = Alignment.Center) {
                    val problem = listening.problem
                    when {
                        listening.isActive && !listening.following -> Row(
                            Modifier
                                .clip(CircleShape)
                                .clickable(role = Role.Button) { listening.returnToReading() }
                                .defaultMinSize(minHeight = HitSize)
                                .padding(horizontal = 8.dp)
                                .semantics(mergeDescendants = true) {
                                    verse?.let { stateDescription = model.format(it) }
                                },
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Icon(Icons.Return, contentDescription = null, tint = palette.accent, modifier = Modifier.size(18.dp))
                            Text(
                                str(R.string.back_to_reading), color = palette.accent, style = MaterialTheme.typography.labelLarge,
                                maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(start = 4.dp),
                            )
                        }
                        problem != null -> Text(
                            problem.label, color = palette.secondary, style = MaterialTheme.typography.bodySmall,
                            maxLines = 2, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center,
                        )
                        else -> Text(
                            verse?.let { model.format(it, short = !full) } ?: "",
                            color = palette.secondary, style = MaterialTheme.typography.bodyMedium, maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.semantics { verse?.let { contentDescription = str(R.string.reading_ref, model.format(it)) } },
                        )
                    }
                }
                if (full) {
                    MenuButton(label = str(R.string.speed), state = ListeningModel.rateText(listening.rate), face = {
                        Text(ListeningModel.rateText(listening.rate), style = MaterialTheme.typography.labelLarge, maxLines = 1)
                    }) { close -> SpeedChoices(listening, close) }
                    MenuButton(label = str(R.string.sleep_timer), state = sleepText(listening, now), face = {
                        Icon(Icons.Moon, contentDescription = null, tint = if (armed) palette.accent else palette.text, modifier = Modifier.size(24.dp))
                    }) { close -> SleepChoices(listening, now, close) }
                }
                if (!narrow) NoteButton(model, verse, openMyNote)
                if (!full) {
                    MenuButton(
                        label = str(R.string.more),
                        state = str(R.string.speed_and_sleep_state, ListeningModel.rateText(listening.rate), sleepText(listening, now)),
                        face = {
                            Icon(if (armed) Icons.Moon else Icons.More, contentDescription = null,
                                tint = if (armed) palette.accent else palette.text, modifier = Modifier.size(24.dp))
                        },
                    ) { close ->
                        if (verse != null && narrow) {
                            DropdownMenuItem(
                                text = { Text(str(R.string.my_note)) }, leadingIcon = { Icon(Icons.Edit, contentDescription = null) },
                                onClick = { close(); openMyNote(verse) },
                            )
                            HorizontalDivider(color = palette.rule)
                        }
                        MenuHeading(str(R.string.speed))
                        SpeedChoices(listening, close)
                        HorizontalDivider(color = palette.rule)
                        MenuHeading(str(R.string.sleep_timer))
                        SleepChoices(listening, now, close)
                    }
                }
            }
        }
    }
}

@Composable
private fun NoteButton(model: AppModel, verse: VerseRef?, openMyNote: (VerseRef) -> Unit) {
    val hasNote = verse?.let { model.note(it) } != null
    IconControl(
        Icons.Edit, str(R.string.my_note), enabled = verse != null,
        tint = if (hasNote) LocalPalette.current.accent else LocalPalette.current.text,
        state = verse?.let { model.format(it) },
    ) { verse?.let(openMyNote) }
}

@Composable
private fun MenuButton(
    label: String, state: String, face: @Composable () -> Unit,
    items: @Composable (close: () -> Unit) -> Unit,
) {
    var shown by remember { mutableStateOf(false) }
    Box {
        Box(
            Modifier
                .defaultMinSize(HitSize, HitSize)
                .clip(CircleShape)
                .clickable(role = Role.Button) { shown = true }
                .padding(horizontal = 6.dp)
                .semantics {
                    contentDescription = label
                    stateDescription = state
                },
            contentAlignment = Alignment.Center,
        ) { face() }
        DropdownMenu(expanded = shown, onDismissRequest = { shown = false }, containerColor = LocalPalette.current.surface) {
            items { shown = false }
        }
    }
}

@Composable
private fun MenuHeading(text: String) {
    Text(
        text, style = MaterialTheme.typography.labelMedium, color = LocalPalette.current.secondary,
        modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
    )
}

@Composable
private fun CheckedItem(title: String, checked: Boolean, onClick: () -> Unit) {
    DropdownMenuItem(
        text = { Text(title, fontWeight = if (checked) FontWeight.SemiBold else FontWeight.Normal) },
        leadingIcon = {
            if (checked) Icon(Icons.Check, contentDescription = null, tint = LocalPalette.current.accent) else Spacer(Modifier.width(24.dp))
        },
        onClick = onClick,
        modifier = Modifier.semantics { if (checked) stateDescription = str(R.string.selected) },
    )
}

@Composable
private fun SpeedChoices(listening: ListeningModel, close: () -> Unit) {
    for (rate in ListeningModel.rates) {
        CheckedItem(ListeningModel.rateText(rate), checked = listening.rate == rate) {
            listening.chooseRate(rate)
            close()
        }
    }
}

@Composable
private fun SleepChoices(listening: ListeningModel, now: Long, close: () -> Unit) {
    val timer = listening.sleepTimer
    if (timer is SleepTimer.Until) MenuHeading(sleepText(listening, now))
    CheckedItem(str(R.string.off), checked = timer == SleepTimer.Off) { listening.chooseSleepTimer(SleepTimer.Off); close() }
    CheckedItem(str(R.string.end_of_chapter), checked = timer == SleepTimer.EndOfChapter) { listening.chooseSleepTimer(SleepTimer.EndOfChapter); close() }
    val active = listening.activeSleepMinutes
    for (minutes in ListeningModel.sleepTimerMinutes) {
        CheckedItem(str(R.string.minutes, minutes), checked = active == minutes) { listening.chooseSleepTimer(minutes); close() }
    }
}
