package com.manugames.geneva.audio

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.media.MediaRouter2
import android.os.Build
import android.provider.Settings

/**
 * Opens Android's own output switcher for the narration (docs/CASTING.md): the panel that moves the
 * sound to the phone's speaker, wired headphones, a Bluetooth speaker or headset, or a hearing aid.
 * Cast speakers and TVs appear there only for apps built with Google's Cast SDK, which the default
 * build does not carry; for those, docs/CASTING.md.
 *
 * The same order as AndroidX's SystemOutputSwitcherDialogController (androidx.mediarouter), without
 * the library: Android 14 and later, MediaRouter2's own call; Android 12 and 13, System UI's
 * broadcast; Android 11, the Settings panel; anything else (Android 8 to 10, or a phone whose
 * system offers none of these), the Bluetooth settings.
 */
object OutputSwitcher {
    fun show(context: Context): Boolean =
        (Build.VERSION.SDK_INT >= 34 && runCatching { MediaRouter2.getInstance(context).showSystemOutputSwitcher() }.getOrDefault(false)) ||
            (Build.VERSION.SDK_INT in 31..33 && systemUi(context)) ||
            (Build.VERSION.SDK_INT >= 30 && settingsPanel(context)) ||
            bluetoothSettings(context)

    private fun ApplicationInfo.isSystem() = flags and (ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP) != 0

    private fun systemUi(context: Context): Boolean {
        val intent = Intent("com.android.systemui.action.LAUNCH_MEDIA_OUTPUT_DIALOG")
            .setPackage("com.android.systemui").putExtra("package_name", context.packageName)
        if (context.packageManager.queryBroadcastReceivers(intent, 0).none { it.activityInfo.applicationInfo.isSystem() }) return false
        return runCatching { context.sendBroadcast(intent) }.isSuccess
    }

    private fun settingsPanel(context: Context): Boolean = startSystemActivity(
        context,
        Intent("com.android.settings.panel.action.MEDIA_OUTPUT")
            .putExtra("com.android.settings.panel.extra.PACKAGE_NAME", context.packageName),
    )

    private fun bluetoothSettings(context: Context): Boolean = startSystemActivity(context, Intent(Settings.ACTION_BLUETOOTH_SETTINGS))

    private fun startSystemActivity(context: Context, intent: Intent): Boolean {
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val activity = context.packageManager.queryIntentActivities(intent, 0).firstOrNull { it.activityInfo.applicationInfo.isSystem() }
            ?: return false
        intent.setPackage(activity.activityInfo.packageName)
        return runCatching { context.startActivity(intent) }.isSuccess
    }
}
