package com.manugames.geneva

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.content.edit
import com.manugames.geneva.core.PlanReminderSchedule
import com.manugames.geneva.core.ReminderDay
import com.manugames.geneva.ui.PlanText
import com.manugames.geneva.ui.label
import com.manugames.geneva.ui.str
import java.time.ZoneId

/**
 * The optional daily reminder for a reading plan, the Android side of
 * Geneva/App/PlanReminders.swift (docs/READING_PLANS.md, "The optional daily reminder").
 *
 * Off unless the reader turns it on for a plan; the notification permission is asked for only
 * then (ReadingPlans' reminder page). A notification made on this phone from an alarm on this
 * phone: no server, no push, nothing leaves it. The time is kept in this app's own preferences,
 * not in plan-progress.json, as a reminder belongs to a device.
 *
 * One inexact alarm per plan, for the next reminder only. When it goes off the receiver looks at
 * the plan as it is then, shows the reminder unless the reader has already read in the plan that
 * day (or the plan is paused, finished or dropped), and sets the next. The alarms are set again
 * whenever the plans change, when the app starts, after a restart or an update of the app, and
 * when the clock or the time zone changes.
 */
object PlanReminders {
    const val EXTRA_PLAN = "com.manugames.geneva.extra.PLAN"
    private const val ACTION_REMIND = "com.manugames.geneva.action.PLAN_REMINDER"
    private const val PREFERENCES = "plan_reminders"
    private const val CHANNEL = "reading_plan"

    /** True while the reader is in the app: a reminder then would only interrupt. */
    @Volatile var appInFront = false

    private fun preferences(context: Context) = context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)

    /** Plan id -> minutes after midnight. */
    fun times(context: Context): Map<String, Int> =
        preferences(context).all.mapNotNull { (id, value) -> (value as? Int)?.let { id to it } }.toMap()

    fun minutes(context: Context, plan: String): Int? = times(context)[plan]

    /** Turns a plan's reminder on at `minutes`, or off with null, and sets the alarms again. */
    fun set(context: Context, plan: String, minutes: Int?) {
        preferences(context).edit { if (minutes == null) remove(plan) else putInt(plan, minutes) }
        reschedule(context)
    }

    /** Android 13 and later ask the reader before an app may post notifications. */
    fun needsPermission(context: Context): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED

    /** Whether a reminder could be seen: the permission is held and notifications are not turned off. */
    fun canNotify(context: Context): Boolean =
        !needsPermission(context) && NotificationManagerCompat.from(context).areNotificationsEnabled()

    /** Puts every plan's alarm where the plans now call for it, and drops reminders of plans no longer followed. */
    fun reschedule(context: Context) {
        val app = context.applicationContext as? GenevaApp ?: return
        val model = app.model ?: return
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        val zone = ZoneId.systemDefault()
        val now = model.currentTime()
        val times = times(context)
        for ((id, minutes) in times) {
            alarms.cancel(alarm(context, id))
            val plan = model.readingPlan(id)
            val status = plan?.let { model.planStatus(it) }
            if (plan == null || status == null) {
                // Stopped following: the reminder goes with the plan.
                preferences(context).edit { remove(id) }
                continue
            }
            if (!PlanReminderSchedule.wanted(status)) continue
            // Not on the days the study reminder covers: it names this reading then (ReminderDay).
            val at = ReminderDay.nextPlanReminder(now, minutes, PlanReminderSchedule.readOn(status, now, zone), StudyReminders.settings(context), zone) ?: continue
            // Inexact, so it needs no permission to set exact alarms: the system may hold it
            // back for a while (Android 17 on the emulator gives it a window of up to an hour).
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, alarm(context, id))
        }
    }

    /** The alarm went off: show the reminder if it is still wanted today, then set the next. */
    internal fun remind(context: Context, id: String) {
        val app = context.applicationContext as? GenevaApp ?: return
        val model = app.model ?: return
        val plan = model.readingPlan(id)
        val status = plan?.let { model.planStatus(it) }
        val now = model.currentTime()
        val zone = ZoneId.systemDefault()
        // Never twice in a day: on a day the study reminder covers, it is the only notice (ReminderDay).
        val today = java.time.Instant.ofEpochMilli(now).atZone(zone).toLocalDate()
        if (plan != null && status != null && id in times(context) && PlanReminderSchedule.wanted(status) &&
            !PlanReminderSchedule.readOn(status, now, zone) && !ReminderDay.covers(StudyReminders.settings(context), today) &&
            !appInFront && canNotify(context)
        ) {
            val day = status.currentDay ?: return
            val text = str(R.string.label_value, PlanText.dayTitle(model, plan, day), PlanText.readingsOfDay(model, plan, day))
            val open = PendingIntent.getActivity(
                context, id.hashCode(),
                Intent(context, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    .putExtra(EXTRA_PLAN, id),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            ensureChannel(context)
            val notification = NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_notification)
                .setContentTitle(plan.label)
                .setContentText(text)
                .setStyle(NotificationCompat.BigTextStyle().bigText(text))
                .setContentIntent(open)
                .setAutoCancel(true)
                .setCategory(NotificationCompat.CATEGORY_REMINDER)
                .build()
            try {
                NotificationManagerCompat.from(context).notify(id, NOTIFICATION_ID, notification)
            } catch (_: SecurityException) {
                // The permission was taken back between the check and the post.
            }
        }
        reschedule(context)
    }

    private fun ensureChannel(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.createNotificationChannel(NotificationChannel(CHANNEL, str(R.string.plan_reminder_channel), NotificationManager.IMPORTANCE_DEFAULT))
    }

    /** One alarm per plan: the plan's id is in the data, so each is its own PendingIntent. */
    private fun alarm(context: Context, id: String): PendingIntent = PendingIntent.getBroadcast(
        context, 0,
        Intent(context, PlanReminderReceiver::class.java).setAction(ACTION_REMIND).setData(Uri.fromParts("geneva-plan", id, null)),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    internal fun planOf(intent: Intent): String? =
        if (intent.action == ACTION_REMIND) intent.data?.schemeSpecificPart else null

    /** The system's broadcasts after which every alarm is set again. */
    internal val resetActions = setOf(
        Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED,
    )

    private const val NOTIFICATION_ID = 1
}

/** The reminders' alarms, and the moments every alarm must be set again: a restart, an update, a clock or time-zone change. */
class PlanReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val plan = PlanReminders.planOf(intent)
        when {
            plan != null -> PlanReminders.remind(context, plan)
            // The study reminder's alarm comes here too (StudyReminders.kt).
            intent.action == StudyReminders.ACTION_REMIND -> StudyReminders.remind(context)
            // Off the main thread: choosing and reading a verse may read a whole book.
            intent.action == ScriptureNotifications.ACTION -> {
                val pending = goAsync()
                ScriptureNotifications.worker.execute {
                    try { ScriptureNotifications.deliver(context) } finally { pending.finish() }
                }
            }
            intent.action in PlanReminders.resetActions -> Reminders.rescheduleAll(context)
        }
    }
}
