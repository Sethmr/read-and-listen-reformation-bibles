package com.manugames.geneva.ui

import android.Manifest
import android.app.TimePickerDialog
import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.text.format.DateFormat
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.manugames.geneva.PlanReminders
import com.manugames.geneva.R
import com.manugames.geneva.ScriptureNotifications
import com.manugames.geneva.StudyReminders
import com.manugames.geneva.core.ScriptureSettings
import com.manugames.geneva.core.ScriptureSource
import com.manugames.geneva.core.ScriptureCadence
import com.manugames.geneva.core.StudyReminderSettings
import java.time.DayOfWeek
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.format.TextStyle
import java.time.temporal.WeekFields
import java.util.Locale

/**
 * The locale for what the app formats itself (the weekdays): the edition's language, with the
 * phone's region so the week starts where the reader expects. An app carries one language
 * (docs/SIBLINGS.md), so the French app names the days in French on an English phone.
 */
fun editionLocale(phone: Locale): Locale =
    Locale.Builder().setLanguage(str(R.string.edition_language)).setRegion(phone.country.takeIf { it.length == 2 } ?: "").build()

private fun clock(minutes: Int, locale: Locale): String =
    LocalTime.of(minutes / 60 % 24, minutes % 60).format(DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT).withLocale(locale))

private fun weekOrder(locale: Locale): List<DayOfWeek> {
    val first = WeekFields.of(locale).firstDayOfWeek
    return (0L until 7L).map { first.plus(it) }
}

/** "Every day, 7:00" or "Mon, Wed, Fri, 7:00", as iOS writes the row. */
private fun daysAndTime(days: Set<DayOfWeek>, minutes: Int, timeLocale: Locale, dayLocale: Locale): String {
    val time = clock(minutes, timeLocale)
    return if (days.size == 7) str(R.string.study_reminder_every_day, time)
    else weekOrder(dayLocale).filter { it in days }.joinToString(", ") { it.getDisplayName(TextStyle.SHORT, dayLocale) } + ", " + time
}

fun studyReminderSummary(settings: StudyReminderSettings, timeLocale: Locale, dayLocale: Locale): String =
    daysAndTime(settings.days, settings.minutes, timeLocale, dayLocale)

/** "Every 30 minutes", "Every hour", "Every 3 hours" (iOS's `ScriptureNoticeView.interval`). */
private fun intervalLabel(minutes: Int): String = when {
    minutes < 60 -> str(R.string.scripture_every_minutes, minutes)
    minutes == 60 -> str(R.string.scripture_every_hour)
    else -> str(R.string.scripture_every_hours, minutes / 60)
}

/** The row's value, as on iOS: "Every day, 8:00", "Mon, Fri, 8:00" or "Every 3 hours". */
fun scriptureSummary(settings: ScriptureSettings, timeLocale: Locale, dayLocale: Locale): String = when (settings.cadence) {
    ScriptureCadence.daily, ScriptureCadence.weekdays -> daysAndTime(settings.activeDays, settings.minutes, timeLocale, dayLocale)
    ScriptureCadence.interval -> intervalLabel(settings.interval)
}

/** A row in Reading settings that opens a page: its name and, while on, when it comes (nothing while off, as on iOS). */
@Composable
internal fun SettingRow(icon: ImageVector, title: String, value: String?, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().defaultMinSize(minHeight = HitSize).clip(RoundedCornerShape(12.dp)).background(palette.control)
            .clickable(role = Role.Button, onClick = onClick).padding(horizontal = 14.dp, vertical = 8.dp)
            .semantics(mergeDescendants = true) {},
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, contentDescription = null, tint = palette.secondary, modifier = Modifier.padding(end = 12.dp))
        Text(title, Modifier.weight(1f))
        if (value != null) Text(value, Modifier.padding(start = 12.dp), color = palette.accent, style = MaterialTheme.typography.bodySmall)
    }
}

@Composable
fun StudyReminderRow(onClick: () -> Unit) {
    val context = LocalContext.current
    val phone = LocalConfiguration.current.locales[0]
    SettingRow(Icons.Bell, str(R.string.study_reminder), StudyReminders.settings(context)?.let { studyReminderSummary(it, phone, editionLocale(phone)) }, onClick)
}

@Composable
fun ScriptureRow(onClick: () -> Unit) {
    val context = LocalContext.current
    val phone = LocalConfiguration.current.locales[0]
    SettingRow(Icons.Book, str(R.string.scripture), ScriptureNotifications.settings(context)?.let { scriptureSummary(it, phone, editionLocale(phone)) }, onClick)
}

/**
 * The switch both pages open with. Turning it on is the one moment the app asks for permission to
 * post notifications; refused, it goes back off with a way to the app's notification settings.
 */
@Composable
private fun NotifyingPage(title: String, isOn: Boolean, setOn: (Boolean) -> Unit, help: String, content: @Composable ColumnScope.() -> Unit) {
    val context = LocalContext.current
    val palette = LocalPalette.current
    var refused by rememberSaveable { mutableStateOf(false) }
    fun turnOn() {
        refused = !PlanReminders.canNotify(context)
        setOn(!refused)
    }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { turnOn() }
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        SwitchRow(title, isOn) { on ->
            when {
                !on -> setOn(false)
                PlanReminders.needsPermission(context) -> ask.launch(Manifest.permission.POST_NOTIFICATIONS)
                else -> turnOn()
            }
        }
        if (isOn) content()
        Text(help, color = palette.secondary, style = MaterialTheme.typography.bodySmall)
        if (refused) {
            Text(str(R.string.plan_reminder_refused))
            PlanButton(str(R.string.open_settings)) { openNotificationSettings(context) }
        }
    }
}

@Composable
private fun TimeRow(label: String, minutes: Int, onChange: (Int) -> Unit) {
    val context = LocalContext.current
    val palette = LocalPalette.current
    val phone = LocalConfiguration.current.locales[0]
    Row(
        Modifier.fillMaxWidth().defaultMinSize(minHeight = HitSize).clip(RoundedCornerShape(12.dp)).background(palette.control)
            .clickable(role = Role.Button) {
                TimePickerDialog(context, { _, hour, minute -> onChange(hour * 60 + minute) },
                    minutes / 60, minutes % 60, DateFormat.is24HourFormat(context)).show()
            }
            .padding(horizontal = 14.dp)
            .semantics(mergeDescendants = true) {},
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, Modifier.weight(1f))
        Text(clock(minutes, phone), color = palette.accent)
    }
}

private enum class Repeat { everyDay, chosenDays }

/** Repeat: every day, or chosen days (starting from Monday to Friday) with a toggle for each weekday. */
@Composable
private fun DaysChoice(days: Set<DayOfWeek>, onChange: (Set<DayOfWeek>) -> Unit) {
    val repeat = if (days.size == 7) Repeat.everyDay else Repeat.chosenDays
    SectionTitle(str(R.string.study_reminder_repeat), Modifier.padding(top = 4.dp))
    Segmented(
        Repeat.entries, repeat,
        { if (it == Repeat.everyDay) str(R.string.plan_every_day) else str(R.string.study_reminder_chosen_days) },
        str(R.string.study_reminder_repeat),
    ) { choice ->
        onChange(if (choice == Repeat.everyDay) DayOfWeek.entries.toSet() else DayOfWeek.entries.toSet() - DayOfWeek.SATURDAY - DayOfWeek.SUNDAY)
    }
    if (repeat == Repeat.chosenDays) WeekdayToggles(days, onChange)
}

/** Days, and a toggle for each weekday in the edition's week order. The last chosen day cannot be turned off. */
@Composable
private fun WeekdayToggles(days: Set<DayOfWeek>, onChange: (Set<DayOfWeek>) -> Unit) {
    val palette = LocalPalette.current
    val phone = LocalConfiguration.current.locales[0]
    val dayLocale = remember(phone) { editionLocale(phone) }
    SectionTitle(str(R.string.study_reminder_days), Modifier.padding(top = 4.dp))
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for (day in weekOrder(dayLocale)) {
            val on = day in days
            // The last chosen day cannot be turned off: no days at all is the switch above.
            val canChange = !on || days.size > 1
            Box(
                Modifier.weight(1f).aspectRatio(1f).clip(CircleShape)
                    .background(if (on) palette.accent.copy(alpha = 0.22f) else palette.control)
                    .then(if (on) Modifier.border(1.5.dp, palette.accent, CircleShape) else Modifier)
                    .toggleable(value = on, enabled = canChange, role = Role.Checkbox) { now -> onChange(if (now) days + day else days - day) }
                    .semantics { contentDescription = day.getDisplayName(TextStyle.FULL, dayLocale) },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    day.getDisplayName(TextStyle.NARROW, dayLocale), color = if (on) palette.accent else palette.text,
                    fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal,
                )
            }
        }
    }
}

/** The study reminder's page (StudyReminders.kt), laid out as on iOS: Remind me to read, Time, Repeat, Days. */
@Composable
fun StudyReminderPage() {
    val context = LocalContext.current
    var settings by remember { mutableStateOf(StudyReminders.settings(context)) }
    var chosen by remember { mutableStateOf(settings ?: StudyReminderSettings()) }
    fun save(next: StudyReminderSettings?) {
        next?.let { chosen = it }
        settings = next
        StudyReminders.set(context, next)
    }
    NotifyingPage(str(R.string.study_reminder_switch), settings != null, { on -> save(if (on) chosen else null) }, str(R.string.study_reminder_help)) {
        TimeRow(str(R.string.plan_reminder_time), chosen.minutes) { save(chosen.copy(minutes = it)) }
        DaysChoice(chosen.days) { save(chosen.copy(days = it)) }
    }
}

/**
 * Verse notifications' page (ScriptureNotifications.kt), laid out as iOS's ScriptureNoticeView: Send me
 * a verse, Verses, How often (Every day / Chosen days / Through the day), then Time, or Interval, From
 * and Until, and Days for chosen days.
 */
@Composable
fun ScripturePage() {
    val context = LocalContext.current
    val palette = LocalPalette.current
    var settings by remember { mutableStateOf(ScriptureNotifications.settings(context)) }
    var chosen by remember { mutableStateOf(settings ?: ScriptureSettings()) }
    fun save(next: ScriptureSettings?) {
        next?.let { chosen = it }
        settings = next
        ScriptureNotifications.set(context, next)
    }
    NotifyingPage(str(R.string.scripture_switch), settings != null, { on -> save(if (on) chosen else null) }, str(R.string.scripture_help)) {
        SectionTitle(str(R.string.scripture_verses), Modifier.padding(top = 4.dp))
        Segmented(ScriptureSource.entries, chosen.source,
            { if (it == ScriptureSource.curated) str(R.string.scripture_curated) else str(R.string.scripture_anywhere) }, str(R.string.scripture_verses),
        ) { save(chosen.copy(source = it)) }
        SectionTitle(str(R.string.scripture_how_often), Modifier.padding(top = 4.dp))
        Segmented(ScriptureCadence.entries, chosen.cadence,
            {
                when (it) {
                    ScriptureCadence.daily -> str(R.string.plan_every_day)
                    ScriptureCadence.weekdays -> str(R.string.study_reminder_chosen_days)
                    ScriptureCadence.interval -> str(R.string.scripture_through_the_day)
                }
            },
            str(R.string.scripture_how_often),
        ) { save(chosen.copy(cadence = it)) }
        if (chosen.cadence == ScriptureCadence.interval) {
            var menu by remember { mutableStateOf(false) }
            Box {
                Row(
                    Modifier.fillMaxWidth().defaultMinSize(minHeight = HitSize).clip(RoundedCornerShape(12.dp)).background(palette.control)
                        .clickable(role = Role.DropdownList) { menu = true }.padding(horizontal = 14.dp)
                        .semantics(mergeDescendants = true) {},
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(str(R.string.scripture_interval), Modifier.weight(1f))
                    Text(intervalLabel(chosen.interval), color = palette.accent)
                }
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                    for (gap in ScriptureSettings.INTERVALS) {
                        DropdownMenuItem(text = { Text(intervalLabel(gap)) }, onClick = { menu = false; save(chosen.copy(interval = gap)) })
                    }
                }
            }
            TimeRow(str(R.string.scripture_from), chosen.from) { save(chosen.copy(from = it)) }
            TimeRow(str(R.string.scripture_until), chosen.until) { save(chosen.copy(until = it)) }
        } else {
            TimeRow(str(R.string.plan_reminder_time), chosen.minutes) { save(chosen.copy(minutes = it)) }
        }
        if (chosen.cadence == ScriptureCadence.weekdays) WeekdayToggles(chosen.days) { save(chosen.copy(days = it)) }
    }
}

internal fun openNotificationSettings(context: Context) {
    context.startActivity(
        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
    )
}
