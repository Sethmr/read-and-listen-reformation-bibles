package com.manugames.geneva

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.edit
import com.manugames.geneva.core.AppLink
import com.manugames.geneva.core.ScriptureList
import com.manugames.geneva.core.ScriptureOrder
import com.manugames.geneva.core.ScriptureRandom
import com.manugames.geneva.core.ScriptureSchedule
import com.manugames.geneva.core.ScriptureSettings
import com.manugames.geneva.core.ScriptureSource
import com.manugames.geneva.core.ScriptureCadence
import com.manugames.geneva.core.StudyReminderSettings
import com.manugames.geneva.core.VerseRef
import com.manugames.geneva.core.VerseSpan
import com.manugames.geneva.ui.str
import java.io.IOException
import java.time.ZoneId
import kotlin.random.Random

/**
 * Scripture notifications (docs/SCRIPTURE_NOTIFICATIONS.md): a verse on this device, from the
 * curated list (`scripture-verses.json`, each verse once before any comes again) or any verse that
 * reads on its own, at a time on chosen days or every few hours inside a waking window. Off by
 * default; turned on in Reading settings, which asks for permission to notify then and only then.
 *
 * Local only: the settings and the place in the shuffled list are in this app's preferences
 * (`scripture`), never in a backup-synced or cloud file of ours beyond the device's own backup; no
 * server, no push. One inexact alarm for the next verse (no exact-alarm permission); set again at
 * launch, after a restart or update, and on a clock or time-zone change (PlanReminderReceiver).
 * Each verse replaces the one before, so they never pile up. A phone that shows its notifications
 * on a Wear OS watch shows this one there through the system; BigTextStyle carries the whole verse.
 *
 * It is not a reminder to read, so the study reminder's one-a-day rule does not count it.
 */
object ScriptureNotifications {
    internal const val ACTION = "com.manugames.geneva.action.SCRIPTURE"
    private const val PREFERENCES = "scripture"
    private const val CHANNEL = "scripture"
    private const val NOTIFICATION_ID = 3
    private const val REQUEST = 7_303
    private const val RECENT_LIMIT = 200

    /** One thread for choosing and posting verses, away from the main thread. */
    internal val worker: java.util.concurrent.ExecutorService = java.util.concurrent.Executors.newSingleThreadExecutor()

    private fun preferences(context: Context) = context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)

    /** The settings, or null while it is off. */
    fun settings(context: Context): ScriptureSettings? {
        val p = preferences(context)
        if (!p.getBoolean("on", false)) return null
        val days = StudyReminderSettings.daysOf(p.getInt("days", 0b1111111)).ifEmpty { StudyReminderSettings().days }
        val defaults = ScriptureSettings()
        return ScriptureSettings(
            source = ScriptureSource.entries.firstOrNull { it.name == p.getString("source", null) } ?: defaults.source,
            cadence = ScriptureCadence.entries.firstOrNull { it.name == p.getString("cadence", null) } ?: defaults.cadence,
            minutes = p.getInt("minutes", defaults.minutes),
            days = days,
            interval = p.getInt("interval", defaults.interval).takeIf { it in ScriptureSettings.INTERVALS } ?: defaults.interval,
            from = p.getInt("from", defaults.from),
            until = p.getInt("until", defaults.until),
        )
    }

    fun set(context: Context, settings: ScriptureSettings?) {
        preferences(context).edit {
            putBoolean("on", settings != null)
            if (settings != null) {
                putString("source", settings.source.name)
                putString("cadence", settings.cadence.name)
                putInt("minutes", settings.minutes)
                putInt("days", StudyReminderSettings(days = settings.days).dayBits)
                putInt("interval", settings.interval)
                putInt("from", settings.from)
                putInt("until", settings.until)
            }
        }
        reschedule(context)
    }

    fun reschedule(context: Context) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        alarms.cancel(alarm(context))
        val settings = settings(context) ?: return
        val at = ScriptureSchedule.next(System.currentTimeMillis(), settings, ZoneId.systemDefault()) ?: return
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, alarm(context))
    }

    /** The alarm went off (or a debug launch with `force`): show the next verse if it is its time, then set the next. */
    internal fun deliver(context: Context, force: Boolean = false) {
        val settings = settings(context)
        val model = (context.applicationContext as? GenevaApp)?.model
        val now = System.currentTimeMillis()
        if (settings != null && model != null && (force || ScriptureSchedule.due(now, settings, ZoneId.systemDefault())) &&
            (force || !PlanReminders.appInFront) && PlanReminders.canNotify(context)
        ) {
            val span = nextVerse(context, settings.source, model)
            if (span != null) {
                val text = span.verses.mapNotNull { model.store.verse(VerseRef(span.book, span.chapter, it))?.let(model::text) }.joinToString(" ")
                val reference = if (span.last == span.first) model.format(span.start)
                    else model.format(span.start) + "–" + span.last
                show(context, reference, text, AppLink.Read(span.start).url(context.packageName))
            }
        }
        reschedule(context)
    }

    /** The next verse: the list in its shuffled order, or any verse that stands alone and was not shown lately. */
    private fun nextVerse(context: Context, source: ScriptureSource, model: com.manugames.geneva.core.AppModel): VerseSpan? {
        val p = preferences(context)
        if (source == ScriptureSource.curated) {
            val list = try {
                context.assets.open("data/${ScriptureList.FILE_NAME}").bufferedReader().use { ScriptureList.decode(it.readText()) }
            } catch (_: IOException) {
                emptyList()
            }.filter { model.store.verse(it.start) != null }
            if (list.isNotEmpty()) {
                val order = ScriptureOrder(p.getLong("seed", Random.nextLong()), p.getInt("position", 0))
                val (index, next) = order.take(list.size)
                p.edit { putLong("seed", next.seed); putInt("position", next.position) }
                return list[index]
            }
        }
        val recent = p.getString("recent", "")!!.split(' ').filter { it.isNotEmpty() }
        val span = ScriptureRandom.pick(
            model.store.books, { model.store.verse(it)?.original }, model.store.language ?: "en", recent.toSet(), Random.Default,
        ) ?: return null
        p.edit { putString("recent", (recent + span.id).takeLast(RECENT_LIMIT).joinToString(" ")) }
        return span
    }

    private fun show(context: Context, reference: String, text: String, link: String) {
        val open = PendingIntent.getActivity(
            context, REQUEST,
            Intent(Intent.ACTION_VIEW, Uri.parse(link)).setClass(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val manager = context.getSystemService(NotificationManager::class.java)
        manager?.createNotificationChannel(NotificationChannel(CHANNEL, str(R.string.scripture), NotificationManager.IMPORTANCE_DEFAULT))
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(reference)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text).setBigContentTitle(reference))
            .setContentIntent(open)
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_RECOMMENDATION)
            .build()
        try {
            NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, notification)
        } catch (_: SecurityException) {
            // The permission was taken back between the check and the post.
        }
    }

    private fun alarm(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context, REQUEST,
        Intent(context, PlanReminderReceiver::class.java).setAction(ACTION),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )
}
