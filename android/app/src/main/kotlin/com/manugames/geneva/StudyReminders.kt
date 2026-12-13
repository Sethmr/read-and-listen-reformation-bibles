package com.manugames.geneva

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.edit
import com.manugames.geneva.core.ReminderDay
import com.manugames.geneva.core.StudyReminderSchedule
import com.manugames.geneva.core.StudyReminderSettings
import com.manugames.geneva.ui.PlanText
import com.manugames.geneva.ui.label
import com.manugames.geneva.ui.str
import java.time.ZoneId

/**
 * The study reminder (docs/STUDY_REMINDER.md): an optional notice to read, at a time of day the
 * reader chose, every day or on chosen weekdays. Off by default; turned on in Reading settings,
 * which is the only moment the app asks for permission to post notifications. The same design and
 * wording as iOS (docs/REMINDERS.md on the iOS lane).
 *
 * A notification made on this phone from an alarm on this phone: no server, no push, nothing
 * leaves it. One inexact alarm (`setAndAllowWhileIdle`), so the app needs no permission to set
 * exact alarms (Android 14 and later deny that by default, and a reminder to read can come a few
 * minutes late). When it goes off the receiver shows the notice unless a plan reading was finished
 * today, the app is in front, or the alarm is hours from its time; then it sets the next. On the
 * days it covers, the plans' own reminders do not come (`ReminderDay`). The alarm is set again when
 * the app starts, when the plans change, after a restart or an update, and when the clock or the
 * time zone changes (PlanReminderReceiver).
 *
 * The notice is "Time to read" over today's reading of the first plan being read ("M'Cheyne's
 * calendar, December 10: Genesis 11; ..."), or over "Carry on from John 3:16."; a tap opens there.
 */
object StudyReminders {
    const val EXTRA_STUDY = "com.manugames.geneva.extra.STUDY"
    internal const val ACTION_REMIND = "com.manugames.geneva.action.STUDY_REMINDER"
    private const val PREFERENCES = "study_reminder"
    private const val MINUTES = "minutes"
    private const val DAYS = "days"
    private const val CHANNEL = "study_reminder"
    private const val NOTIFICATION_ID = 2
    private const val REQUEST = 7_302

    private fun preferences(context: Context) = context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)

    /** The reminder as set, or null while it is off. */
    fun settings(context: Context): StudyReminderSettings? {
        val prefs = preferences(context)
        if (!prefs.contains(MINUTES)) return null
        val days = StudyReminderSettings.daysOf(prefs.getInt(DAYS, 0b1111111))
        return StudyReminderSettings(prefs.getInt(MINUTES, StudyReminderSchedule.DEFAULT_MINUTES), days.ifEmpty { StudyReminderSettings().days })
    }

    /** Turns the reminder on with these settings, or off with null, and sets the alarm again. */
    fun set(context: Context, settings: StudyReminderSettings?) {
        preferences(context).edit {
            if (settings == null) {
                remove(MINUTES)
                remove(DAYS)
            } else {
                putInt(MINUTES, settings.minutes)
                putInt(DAYS, settings.dayBits)
            }
        }
        // The plans' reminders move too: they do not come on the days this one covers.
        Reminders.rescheduleAll(context)
    }

    fun reschedule(context: Context) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        alarms.cancel(alarm(context))
        val settings = settings(context) ?: return
        val now = System.currentTimeMillis()
        val zone = ZoneId.systemDefault()
        val at = StudyReminderSchedule.next(now, settings, Reminders.planReadToday(context, now, zone), zone) ?: return
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, alarm(context))
    }

    /**
     * The alarm went off (or, from a debug launch, `force`): show the notice if it is still wanted
     * now, then set the next.
     */
    internal fun remind(context: Context, force: Boolean = false) {
        val settings = settings(context)
        val app = context.applicationContext as? GenevaApp
        val model = app?.model
        val now = System.currentTimeMillis()
        val zone = ZoneId.systemDefault()
        if (settings != null && model != null && (force || StudyReminderSchedule.due(now, settings, zone)) &&
            !Reminders.planReadToday(context, now, zone) && !PlanReminders.appInFront && PlanReminders.canNotify(context)
        ) {
            val title = str(R.string.study_reminder_title)
            val plan = model.todaysReading?.first
            val day = plan?.let { model.planStatus(it)?.currentDay }
            val text = if (plan != null && day != null) {
                str(R.string.label_value, "${plan.label}, ${PlanText.dayTitle(model, plan, day)}", PlanText.readingsOfDay(model, plan, day))
            } else {
                str(R.string.study_reminder_place, model.format(model.position))
            }
            val open = PendingIntent.getActivity(
                context, REQUEST,
                Intent(context, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    .putExtra(EXTRA_STUDY, true),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            ensureChannel(context)
            val notification = NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_notification)
                .setContentTitle(title)
                .setContentText(text)
                .setStyle(NotificationCompat.BigTextStyle().bigText(text))
                .setContentIntent(open)
                .setAutoCancel(true)
                .setCategory(NotificationCompat.CATEGORY_REMINDER)
                .build()
            try {
                NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, notification)
            } catch (_: SecurityException) {
                // The permission was taken back between the check and the post.
            }
        }
        reschedule(context)
    }

    private fun ensureChannel(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.createNotificationChannel(NotificationChannel(CHANNEL, str(R.string.study_reminder), NotificationManager.IMPORTANCE_DEFAULT))
    }

    private fun alarm(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context, REQUEST,
        Intent(context, PlanReminderReceiver::class.java).setAction(ACTION_REMIND),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )
}

/** What the reminders share: the rule for a day (`ReminderDay`) and setting every alarm again. */
object Reminders {
    /** Whether a reading of any followed plan was finished today. */
    fun planReadToday(context: Context, now: Long, zone: ZoneId): Boolean {
        val model = (context.applicationContext as? GenevaApp)?.model ?: return false
        return ReminderDay.planReadOn(now, model.followedPlans, zone)
    }

    /** Every reminder's alarm, set again: at launch, when the plans change, after a restart or update, on a clock or time-zone change. */
    fun rescheduleAll(context: Context) {
        PlanReminders.reschedule(context)
        StudyReminders.reschedule(context)
        ScriptureNotifications.reschedule(context)
    }
}
