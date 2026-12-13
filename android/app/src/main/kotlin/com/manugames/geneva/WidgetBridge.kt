package com.manugames.geneva

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import androidx.compose.runtime.snapshotFlow
import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.WidgetSnapshot
import com.manugames.geneva.ui.PlanText
import com.manugames.geneva.ui.label
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch

/**
 * Keeps the "Today's reading" widget in step with the app (the Android side of iOS's
 * WidgetBridge.swift). Every edition has the widget (widget/TodayWidget.kt); an app built
 * without its receiver would find none here and do nothing.
 *
 * The widget draws from the model in this process (`WidgetSnapshot.of`), so nothing is written for
 * it. This asks it to redraw 1.5 seconds after the last change to what it shows, and once just
 * after midnight, when "Read today" ends. Nothing is sent anywhere.
 */
object WidgetBridge {
    const val RECEIVER = "com.manugames.geneva.widget.TodayWidgetReceiver"

    /** The snapshot the widget draws, made the way the widget makes it. */
    fun snapshot(model: AppModel): WidgetSnapshot =
        WidgetSnapshot.of(model, { it.label }, { plan, day -> PlanText.dayTitle(model, plan, day) })

    fun hasWidget(context: Context): Boolean = try {
        context.packageManager.getReceiverInfo(ComponentName(context, RECEIVER), 0)
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    @OptIn(FlowPreview::class)
    fun start(context: Context, model: AppModel, scope: CoroutineScope) {
        if (!hasWidget(context)) return
        scope.launch {
            snapshotFlow { snapshot(model) }
                .distinctUntilChanged()
                .debounce(1_500)
                .collect { redraw(context) }
        }
        redraw(context)
    }

    /** Asks every placed widget to draw again, and sets the next midnight's redraw. */
    fun redraw(context: Context) {
        val component = ComponentName(context, RECEIVER)
        val ids = AppWidgetManager.getInstance(context).getAppWidgetIds(component)
        if (ids.isNotEmpty()) context.sendBroadcast(updateIntent(context, ids))
        scheduleMidnight(context)
    }

    private fun updateIntent(context: Context, ids: IntArray? = null): Intent =
        Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE).setComponent(ComponentName(context, RECEIVER))
            .apply { if (ids != null) putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids) }

    /** An inexact alarm that does not wake the phone: the widget is redrawn when it next wakes after midnight. */
    private fun scheduleMidnight(context: Context) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        val ids = AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, RECEIVER))
        val pending = PendingIntent.getBroadcast(
            context, MIDNIGHT_REQUEST, updateIntent(context, ids),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        if (ids.isEmpty()) {
            alarms.cancel(pending)
            return
        }
        val zone = ZoneId.systemDefault()
        val midnight = LocalDate.now(zone).plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli() + 60_000
        alarms.set(AlarmManager.RTC, midnight, pending)
    }

    private const val MIDNIGHT_REQUEST = 7_301
}
