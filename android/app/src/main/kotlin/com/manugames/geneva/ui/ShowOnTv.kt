package com.manugames.geneva.ui

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.manugames.geneva.CastSupport
import com.manugames.geneva.R
import com.manugames.geneva.SecondScreen
import com.manugames.geneva.audio.OutputSwitcher
import com.manugames.geneva.core.AppModel

/** Reading settings > Show on a TV: the name of the screen the read-along is on, else nothing. */
@Composable
fun ShowOnTvRow(onClick: () -> Unit) {
    SettingRow(Icons.Tv, str(R.string.show_on_tv), SecondScreen.connected?.let { str(R.string.showing_on, it) }, onClick)
}

/**
 * How to put the Bible on a TV without the TV app (docs/CASTING.md): a cable shows the read-along
 * there on its own (SecondScreen.kt); otherwise the system's screen cast mirrors the phone, and
 * the system's output switcher sends the sound alone to a speaker or headphones. The build with
 * Google Cast (`-Pgeneva.cast=true`, off) adds its cast button here.
 */
@Composable
fun ShowOnTvPage(model: AppModel) {
    val context = LocalContext.current
    val palette = LocalPalette.current
    val castSettings = remember { castSettingsIntent(context) }
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        SecondScreen.connected?.let { Text(str(R.string.showing_on, it), color = palette.accent) }
        Text(str(R.string.show_on_tv_help))
        if (castSettings != null) PlanButton(str(R.string.cast_screen)) { runCatching { context.startActivity(castSettings) } }
        PlanButton(str(R.string.play_on_device)) { OutputSwitcher.show(context) }
        if (CastSupport.available) CastSupport.Button(model)
        Text(str(R.string.show_on_tv_app), color = palette.secondary, style = MaterialTheme.typography.bodySmall)
    }
}

/** The system's Cast screen (Settings > Connected devices > Cast), where the phone offers one. */
private fun castSettingsIntent(context: Context): Intent? {
    val intent = Intent("android.settings.CAST_SETTINGS").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    val system = ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP
    return intent.takeIf { context.packageManager.queryIntentActivities(it, 0).any { r -> r.activityInfo.applicationInfo.flags and system != 0 } }
}
