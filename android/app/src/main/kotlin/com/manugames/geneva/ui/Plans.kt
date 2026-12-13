package com.manugames.geneva.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import android.Manifest
import android.app.TimePickerDialog
import android.content.Intent
import android.provider.Settings
import android.text.format.DateFormat
import com.manugames.geneva.PlanReminders
import com.manugames.geneva.core.PlanReminderSchedule
import java.time.LocalTime
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.manugames.geneva.R
import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.PlanStatus
import com.manugames.geneva.core.ReadingPlan
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale

// Reading plans (docs/READING_PLANS.md, "Screens"), the Android side of
// Geneva/Chrome/ReadingPlansView.swift. Progress counts readings finished, never the calendar:
// nothing here counts days missed, and the calendar is mentioned only when the reader is ahead.

private sealed interface PlanPage {
    data object List : PlanPage
    data class Plan(val id: String) : PlanPage
    data class AllDays(val id: String) : PlanPage
    data class Reminder(val id: String) : PlanPage
}

/** The plans, then a plan, then every day of it; Back walks back up. */
@Composable
fun PlansSheet(model: AppModel, dismiss: () -> Unit, initialPlan: String? = null, backToBooks: (() -> Unit)? = null) {
    var stack by remember { mutableStateOf(listOfNotNull<PlanPage>(PlanPage.List, initialPlan?.let { PlanPage.Plan(it) })) }
    val page = stack.last()
    val back: (() -> Unit)? = if (stack.size > 1) ({ stack = stack.dropLast(1) }) else backToBooks
    fun open(next: PlanPage) { stack = stack + next }
    fun openReading(reading: com.manugames.geneva.core.PlanReading) {
        model.go(reading.start)
        dismiss()
    }
    when (page) {
        PlanPage.List -> Panel(str(R.string.reading_plans), dismiss, tall = true, onBack = back) {
            PlanList(model) { open(PlanPage.Plan(it)) }
        }
        is PlanPage.Plan -> {
            val plan = model.readingPlan(page.id)
            var menu by remember { mutableStateOf(false) }
            var confirm by rememberSaveable { mutableStateOf<String?>(null) }
            val status = plan?.let { model.planStatus(it) }
            Panel(
                plan?.label ?: page.id, dismiss, tall = true, onBack = back,
                actions = {
                    if (plan != null && status != null) {
                        Box {
                            IconControl(Icons.More, str(R.string.plan_options)) { menu = true }
                            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }, containerColor = LocalPalette.current.surface) {
                                if (status.enrollment.pausedAt != null) {
                                    DropdownMenuItem(text = { Text(str(R.string.plan_resume)) }, onClick = { menu = false; model.resumePlan(plan) })
                                } else if (!status.isFinished) {
                                    DropdownMenuItem(text = { Text(str(R.string.pause)) }, onClick = { menu = false; model.pausePlan(plan) })
                                }
                                if (!status.isFinished) {
                                    DropdownMenuItem(text = { Text(str(R.string.plan_reminder)) }, onClick = { menu = false; open(PlanPage.Reminder(plan.id)) })
                                }
                                DropdownMenuItem(text = { Text(str(R.string.plan_restart)) }, onClick = { menu = false; confirm = "restart" })
                                DropdownMenuItem(text = { Text(str(R.string.plan_stop)) }, onClick = { menu = false; confirm = "stop" })
                            }
                        }
                    }
                },
            ) {
                when {
                    plan == null -> Text(page.id, Modifier.padding(20.dp))
                    status == null -> PlanStart(model, plan)
                    else -> PlanFollowed(model, status, ::openReading, close = dismiss) { open(PlanPage.AllDays(plan.id)) }
                }
            }
            if (plan != null && confirm != null) {
                val restart = confirm == "restart"
                AlertDialog(
                    onDismissRequest = { confirm = null },
                    confirmButton = {
                        TextButton(onClick = {
                            confirm = null
                            if (restart) model.restartPlan(plan) else model.dropPlan(plan)
                        }) { Text(str(if (restart) R.string.plan_restart else R.string.plan_stop)) }
                    },
                    dismissButton = { TextButton(onClick = { confirm = null }) { Text(str(R.string.cancel)) } },
                    title = { Text(str(if (restart) R.string.plan_restart_question else R.string.plan_stop_question)) },
                    text = { Text(str(if (restart) R.string.plan_restart_message else R.string.plan_stop_message)) },
                    containerColor = LocalPalette.current.surface,
                )
            }
        }
        is PlanPage.Reminder -> Panel(str(R.string.plan_reminder), dismiss, tall = true, onBack = back) {
            PlanReminderPage(page.id)
        }
        is PlanPage.AllDays -> Panel(str(R.string.plan_every_day), dismiss, tall = true, onBack = back) {
            val status = model.readingPlan(page.id)?.let { model.planStatus(it) }
            if (status != null) {
                LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp)) {
                    items(status.runOrder) { day -> DayBlock(model, status, day, ::openReading) }
                }
            }
        }
    }
}

/**
 * "Daily reminder" for one plan: a switch and a time (PlanReminders.kt). Turning it on is the one
 * moment the app asks for permission to post notifications; refused, the switch goes back off
 * with a way to the app's notification settings.
 */
@Composable
private fun PlanReminderPage(id: String) {
    val context = LocalContext.current
    val palette = LocalPalette.current
    var minutes by remember { mutableStateOf(PlanReminders.minutes(context, id)) }
    var refused by rememberSaveable { mutableStateOf(false) }
    var chosen by remember { mutableIntStateOf(minutes ?: PlanReminderSchedule.DEFAULT_MINUTES) }
    fun turnOn() {
        if (PlanReminders.canNotify(context)) {
            refused = false
            minutes = chosen
            PlanReminders.set(context, id, chosen)
        } else {
            refused = true
            minutes = null
            PlanReminders.set(context, id, null)
        }
    }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { turnOn() }
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        SwitchRow(str(R.string.plan_reminder), minutes != null) { on ->
            if (!on) {
                minutes = null
                PlanReminders.set(context, id, null)
            } else if (PlanReminders.needsPermission(context)) {
                ask.launch(Manifest.permission.POST_NOTIFICATIONS)
            } else {
                turnOn()
            }
        }
        if (minutes != null) {
            val time = LocalTime.of(chosen / 60, chosen % 60)
            val shown = time.format(DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT).withLocale(LocalConfiguration.current.locales[0]))
            Row(
                Modifier.fillMaxWidth().defaultMinSize(minHeight = HitSize).clip(RoundedCornerShape(12.dp)).background(palette.control)
                    .clickable(role = Role.Button) {
                        TimePickerDialog(context, { _, hour, minute ->
                            chosen = hour * 60 + minute
                            minutes = chosen
                            PlanReminders.set(context, id, chosen)
                        }, time.hour, time.minute, DateFormat.is24HourFormat(context)).show()
                    }
                    .padding(horizontal = 14.dp)
                    .semantics(mergeDescendants = true) {},
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(str(R.string.plan_reminder_time), Modifier.weight(1f))
                Text(shown, color = palette.accent)
            }
        }
        Text(str(R.string.plan_reminder_help), color = palette.secondary, style = MaterialTheme.typography.bodySmall)
        if (refused) {
            Text(str(R.string.plan_reminder_refused))
            PlanButton(str(R.string.open_settings)) {
                context.startActivity(
                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
            }
        }
    }
}

@Composable
private fun PlanList(model: AppModel, open: (String) -> Unit) {
    val palette = LocalPalette.current
    val followed = model.followedPlans
    val others = model.readingPlans.filter { model.planStatus(it) == null }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (followed.isNotEmpty()) {
            item { PlanHeading(str(R.string.plans_following)) }
            items(followed, key = { "f-" + it.plan.id }) { status ->
                PlanCard({ open(status.plan.id) }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(status.plan.label, Modifier.weight(1f))
                        Text(PlanText.place(model, status), color = palette.secondary, style = MaterialTheme.typography.bodySmall)
                    }
                    LinearProgressIndicator(
                        progress = { status.fraction.toFloat() }, color = palette.accent, trackColor = palette.control,
                        modifier = Modifier.fillMaxWidth().padding(vertical = 6.dp).clearAndSetSemantics {},
                    )
                    Text(PlanText.readings(status), color = palette.secondary, style = MaterialTheme.typography.bodySmall)
                }
            }
        }
        if (others.isNotEmpty()) {
            if (followed.isNotEmpty()) item { PlanHeading(str(R.string.plans_more), Modifier.padding(top = 12.dp)) }
            items(others, key = { "o-" + it.id }) { plan ->
                PlanCard({ open(plan.id) }) {
                    Text(plan.label)
                    Text(plan.summaryLabel, color = palette.secondary, style = MaterialTheme.typography.bodySmall)
                }
            }
        }
    }
}

@Composable
private fun PlanStart(model: AppModel, plan: ReadingPlan) {
    val palette = LocalPalette.current
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item { Text(plan.summaryLabel) }
        item { Text(str(R.string.plan_days, plan.dayCount), color = palette.secondary) }
        item { PlanHeading(str(R.string.plan_first_days), Modifier.padding(top = 8.dp)) }
        items((1..minOf(3, plan.dayCount)).toList()) { day ->
            Column(Modifier.semantics(mergeDescendants = true) {}) {
                Text(PlanText.dayTitle(model, plan, day), color = palette.secondary, style = MaterialTheme.typography.bodySmall)
                Text(PlanText.readingsOfDay(model, plan, day))
            }
        }
        item {
            val today = plan.calendarDay(LocalDate.now())
            Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (today != null && today != 1) {
                    PlanButton(str(R.string.plan_start_today, PlanText.calendarDate(model, today))) { model.startPlan(plan, today) }
                    PlanButton(str(R.string.plan_start_january)) { model.startPlan(plan) }
                } else {
                    PlanButton(str(R.string.plan_start)) { model.startPlan(plan) }
                }
                Text(str(R.string.plan_no_schedule), color = palette.secondary, style = MaterialTheme.typography.bodySmall)
            }
        }
    }
}

@Composable
private fun PlanFollowed(
    model: AppModel, status: PlanStatus, openReading: (com.manugames.geneva.core.PlanReading) -> Unit,
    close: () -> Unit = {}, everyDay: () -> Unit,
) {
    val palette = LocalPalette.current
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        val current = status.currentDay
        if (status.isFinished) {
            item {
                Column(Modifier.padding(4.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(str(R.string.plan_finished_title), style = MaterialTheme.typography.titleMedium)
                    status.finishedOn?.let { Text(str(R.string.plan_finished_on, PlanText.date(model, it)), color = palette.secondary) }
                    PlanButton(str(R.string.plan_restart)) { model.restartPlan(status.plan) }
                }
            }
        } else if (current != null) {
            item { PlanHeading(PlanText.dayTitle(model, status.plan, current)) }
            readingRows(model, status, current, openReading)
            if (model.canListen(status.plan, current)) item(key = "listen$current") { PlanListenRow(model, status.plan, current, close) }
            val ahead = status.daysAhead(model.currentTime(), ZoneId.systemDefault())
            val note = when {
                status.enrollment.pausedAt != null -> str(R.string.plan_paused_note)
                ahead == 1 -> str(R.string.plan_ahead_one)
                ahead > 1 -> str(R.string.plan_ahead, ahead)
                else -> null
            }
            if (note != null) item { Text(note, color = palette.secondary, style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(4.dp)) }
        }
        val behind = status.openDaysBehind
        if (behind.isNotEmpty()) {
            item { PlanHeading(str(R.string.plan_open_readings), Modifier.padding(top = 12.dp)) }
            items(behind, key = { "b$it" }) { day -> DayBlock(model, status, day, openReading) }
        }
        if (current != null) {
            val next = status.runOrder.drop(status.position(current)).take(7)
            if (next.isNotEmpty()) {
                item { PlanHeading(str(R.string.plan_coming_up), Modifier.padding(top = 12.dp)) }
                items(next, key = { "n$it" }) { day -> DayBlock(model, status, day, openReading) }
            }
        }
        item {
            PlanCard(everyDay, Modifier.padding(top = 12.dp)) {
                Text(str(R.string.plan_every_day))
                Text(PlanText.readings(status), color = palette.secondary, style = MaterialTheme.typography.bodySmall)
            }
        }
    }
}

/**
 * "Listen to these readings": the narration plays the day's readings one after another, ticking
 * each as it is heard to its end (`AppModel.listen`). While that day is playing the row pauses
 * and resumes it. The Android side of `PlanListenRow` in ReadingPlansView.swift (branch plans-12).
 */
@Composable
private fun PlanListenRow(model: AppModel, plan: ReadingPlan, day: Int, close: () -> Unit) {
    val palette = LocalPalette.current
    val listening = model.listening
    var problem by remember(plan.id, day) { mutableStateOf<String?>(null) }
    val queue = listening.queue
    val thisDay = listening.isActive && queue?.plan == plan.id && queue.day == day
    val title = when {
        !thisDay -> str(R.string.plan_listen_day)
        listening.isPlaying -> str(R.string.pause)
        else -> str(R.string.listen_resume)
    }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(
            Modifier.fillMaxWidth().defaultMinSize(minHeight = HitSize).clip(RoundedCornerShape(12.dp)).background(palette.control)
                .clickable(role = Role.Button) {
                    if (thisDay) {
                        listening.togglePlay()
                    } else if (model.listen(plan, day, PlanText.listeningTitle(model, plan, day))) {
                        problem = null
                        close()
                    } else {
                        problem = listening.problem?.label
                    }
                }
                .padding(horizontal = 14.dp)
                .semantics(mergeDescendants = true) {},
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(if (thisDay && listening.isPlaying) Icons.Pause else Icons.Play, null, tint = palette.accent, modifier = Modifier.size(22.dp))
            Text(title, color = palette.accent, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 12.dp))
        }
        problem?.let { Text(it, color = palette.secondary, style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(horizontal = 4.dp)) }
    }
}

/** A day folded to one line ("Day 43 · Genesis 4, 5"), opening to its readings. */
@Composable
private fun DayBlock(model: AppModel, status: PlanStatus, day: Int, openReading: (com.manugames.geneva.core.PlanReading) -> Unit) {
    val palette = LocalPalette.current
    var open by rememberSaveable(status.plan.id, day) { mutableStateOf(false) }
    val done = status.isDone(day)
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))) {
        Row(
            Modifier.fillMaxWidth().defaultMinSize(minHeight = HitSize).clickable(role = Role.Button) { open = !open }
                .padding(horizontal = 12.dp, vertical = 8.dp)
                .semantics(mergeDescendants = true) { if (done) stateDescription = str(R.string.done) },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(if (done) Icons.CheckCircle else Icons.Circle, null, tint = if (done) palette.accent else palette.secondary, modifier = Modifier.size(20.dp))
            Column(Modifier.weight(1f).padding(start = 12.dp)) {
                Text(PlanText.dayTitle(model, status.plan, day), color = palette.secondary, style = MaterialTheme.typography.bodySmall)
                Text(PlanText.readingsOfDay(model, status.plan, day), maxLines = 2)
            }
            Icon(Icons.ExpandMore, null, tint = palette.secondary)
        }
        if (open) {
            Column(Modifier.padding(start = 20.dp, bottom = 6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                status.plan.day(day)?.readings?.forEachIndexed { i, reading -> ReadingRow(model, status, day, i, reading, openReading) }
            }
        }
    }
}

private fun LazyListScope.readingRows(
    model: AppModel, status: PlanStatus, day: Int, openReading: (com.manugames.geneva.core.PlanReading) -> Unit,
) {
    val readings = status.plan.day(day)?.readings ?: return
    items(readings.size, key = { "r$day-$it" }) { i -> ReadingRow(model, status, day, i, readings[i], openReading) }
}

/** "Exodus 11:1–12:21" with a tick circle: the text opens the reader, the circle ticks by hand. */
@Composable
private fun ReadingRow(
    model: AppModel, status: PlanStatus, day: Int, index: Int, reading: com.manugames.geneva.core.PlanReading,
    openReading: (com.manugames.geneva.core.PlanReading) -> Unit,
) {
    val palette = LocalPalette.current
    val done = status.isDone(day, index)
    val partsDone = reading.parts.indices.count { status.isDone(day, index, it) }
    val text = reading.format(model.store::book)
    val toggle = { model.setPlanReading(!done, status.plan, day, index) }
    Row(
        Modifier.fillMaxWidth().defaultMinSize(minHeight = HitSize).clip(RoundedCornerShape(12.dp)).background(palette.control)
            .clearAndSetSemantics {
                contentDescription = text
                stateDescription = when {
                    done -> str(R.string.done)
                    partsDone > 0 -> str(R.string.plan_partly_done)
                    else -> ""
                }
                role = Role.Button
                onClick(label = str(R.string.plan_opens_reading)) { openReading(reading); true }
                customActions = listOf(CustomAccessibilityAction(str(if (done) R.string.plan_mark_not_done else R.string.plan_mark_done)) { toggle(); true })
            },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(HitSize).clickable(role = Role.Checkbox, onClick = toggle), contentAlignment = Alignment.Center) {
            Icon(
                when { done -> Icons.CheckCircle; partsDone > 0 -> Icons.HalfCircle; else -> Icons.Circle },
                null, tint = if (done) palette.accent else palette.secondary, modifier = Modifier.size(24.dp),
            )
        }
        Text(text, Modifier.weight(1f).defaultMinSize(minHeight = HitSize).clickable { openReading(reading) }.padding(vertical = 12.dp))
    }
}

@Composable
private fun PlanHeading(text: String, modifier: Modifier = Modifier) {
    Text(text, style = MaterialTheme.typography.labelLarge, color = LocalPalette.current.secondary, modifier = modifier.padding(horizontal = 4.dp, vertical = 4.dp).semantics { heading() })
}

@Composable
private fun PlanCard(onClick: () -> Unit, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Column(
        modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(LocalPalette.current.control)
            .clickable(role = Role.Button, onClick = onClick).padding(horizontal = 14.dp, vertical = 12.dp)
            .semantics(mergeDescendants = true) {},
    ) { content() }
}

@Composable
internal fun PlanButton(title: String, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Box(
        Modifier.fillMaxWidth().defaultMinSize(minHeight = HitSize).clip(RoundedCornerShape(12.dp)).background(palette.control)
            .clickable(role = Role.Button, onClick = onClick).padding(horizontal = 14.dp),
        contentAlignment = Alignment.CenterStart,
    ) { Text(title, color = palette.accent, fontWeight = FontWeight.SemiBold) }
}

/** The way into the plans, above the books in Books; while a plan is followed it says where the reader is. */
@Composable
fun PlansEntry(model: AppModel, onClick: () -> Unit) {
    val palette = LocalPalette.current
    val followed = model.followedPlans
    Row(
        Modifier.fillMaxWidth().defaultMinSize(minHeight = HitSize).clip(RoundedCornerShape(10.dp)).background(palette.control)
            .clickable(role = Role.Button, onClick = onClick).padding(horizontal = 14.dp, vertical = 10.dp)
            .semantics(mergeDescendants = true) {},
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Calendar, null, tint = palette.accent, modifier = Modifier.size(22.dp))
        Column(Modifier.weight(1f).padding(start = 12.dp)) {
            Text(str(R.string.reading_plans))
            followed.firstOrNull()?.let { first ->
                Text(
                    if (followed.size == 1) str(R.string.label_value, first.plan.label, PlanText.place(model, first))
                    else str(R.string.plans_following_count, followed.size),
                    color = palette.secondary, style = MaterialTheme.typography.bodySmall, maxLines = 2,
                )
            }
        }
        Icon(Icons.ChevronRight, null, tint = palette.secondary)
    }
}

val ReadingPlan.label: String
    get() = when (id) {
        "year" -> str(R.string.plan_name_year)
        "nt90" -> str(R.string.plan_name_nt90)
        "psalms-proverbs" -> str(R.string.plan_name_psalms_proverbs)
        "gospels30" -> str(R.string.plan_name_gospels30)
        "mcheyne" -> str(R.string.plan_name_mcheyne)
        else -> id
    }

val ReadingPlan.summaryLabel: String
    get() = when (id) {
        "year" -> str(R.string.plan_summary_year)
        "nt90" -> str(R.string.plan_summary_nt90)
        "psalms-proverbs" -> str(R.string.plan_summary_psalms_proverbs)
        "gospels30" -> str(R.string.plan_summary_gospels30)
        "mcheyne" -> str(R.string.plan_summary_mcheyne)
        else -> ""
    }

/** The words the plan screens use. Dates are in the edition's own language. */
object PlanText {
    private fun locale(model: AppModel): Locale = Locale.forLanguageTag(model.store.language ?: "en")

    /** "Day 42", or for M'Cheyne's calendar the date it belongs to. */
    fun dayTitle(model: AppModel, plan: ReadingPlan, day: Int): String =
        if (plan.calendarDay(LocalDate.now()) != null) calendarDate(model, day) else str(R.string.plan_day, day)

    /** The date of a day of M'Cheyne's calendar (day 1 is January 1, in a year without February 29). */
    fun calendarDate(model: AppModel, day: Int): String {
        val locale = locale(model)
        val pattern = android.text.format.DateFormat.getBestDateTimePattern(locale, "MMMMd")
        return LocalDate.of(2027, 1, 1).plusDays((day - 1).toLong()).format(DateTimeFormatter.ofPattern(pattern, locale))
    }

    fun date(model: AppModel, millis: Long): String =
        Instant.ofEpochMilli(millis).atZone(ZoneId.systemDefault()).toLocalDate()
            .format(DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG).withLocale(locale(model)))

    fun place(model: AppModel, status: PlanStatus): String = when {
        status.isFinished -> str(R.string.plan_finished)
        status.enrollment.pausedAt != null -> str(R.string.paused)
        else -> status.currentDay?.let { dayTitle(model, status.plan, it) } ?: ""
    }

    /** What the lock screen names while a day is heard: "M'Cheyne's calendar, December 9". */
    fun listeningTitle(model: AppModel, plan: ReadingPlan, day: Int): String = "${plan.label}, ${dayTitle(model, plan, day)}"

    fun readings(status: PlanStatus): String = str(R.string.plan_readings, status.finishedReadings, status.totalReadings)

    fun readingsOfDay(model: AppModel, plan: ReadingPlan, day: Int): String =
        plan.day(day)?.readings?.joinToString("; ") { it.format(model.store::book) } ?: ""
}
