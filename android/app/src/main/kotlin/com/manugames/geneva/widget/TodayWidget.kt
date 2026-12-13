package com.manugames.geneva.widget

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.action.Action
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxHeight
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontFamily
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextDecoration
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.manugames.geneva.GenevaApp
import com.manugames.geneva.MainActivity
import com.manugames.geneva.R
import com.manugames.geneva.WidgetBridge
import com.manugames.geneva.core.ThemePalette
import com.manugames.geneva.core.WidgetContent
import java.time.ZoneId
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * "Today's reading" on the Home Screen: the Android side of the iOS widget (GenevaWidgets on the
 * branch `widgets`), in its two Home Screen sizes. Small: the label, the next reading of the plan
 * being read (or the chapter being read) and a line under it; a tap opens the reader there.
 * Medium: the same, the day's readings with their ticks, and Listen (or Continue) and Open.
 * It wears the app's theme. It reads the app's model in the app's own process; nothing is sent.
 */
class TodayWidget : GlanceAppWidget() {
    // Exact, not two fixed sizes: whether both buttons fit depends on the real width (Body).
    override val sizeMode = SizeMode.Exact

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val app = context.applicationContext as GenevaApp
        val content = withContext(Dispatchers.Main) {
            val model = app.model ?: return@withContext null
            WidgetContent(
                WidgetBridge.snapshot(model), System.currentTimeMillis(), ZoneId.systemDefault(),
                WidgetContent.Words(
                    todaysReading = context.getString(R.string.widget_todays_reading),
                    readToday = context.getString(R.string.widget_read_today),
                    reading = context.getString(R.string.widget_reading),
                    listen = context.getString(R.string.listen),
                    carryOn = context.getString(R.string.widget_continue),
                ),
                scheme = context.packageName,
            )
        }
        provideContent { Body(content) }
    }

    companion object {
        val SMALL = DpSize(110.dp, 110.dp)
        val MEDIUM = DpSize(250.dp, 110.dp)
    }
}

class TodayWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = TodayWidget()
}

private class Colors(palette: ThemePalette) {
    val background = color(palette.background)
    val text = color(palette.text)
    val secondary = color(palette.secondary)
    val accent = color(palette.accent)
    val rule = color(palette.rule)

    private fun color(rgb: Int) = ColorProvider(Color(0xFF000000.toInt() or rgb))
}

@Composable
private fun Body(content: WidgetContent?) {
    val context = LocalContext.current
    if (content == null) {
        Box(GlanceModifier.fillMaxSize().background(Color(0xFF101012.toInt())).padding(16.dp)) {
            Text(context.getString(R.string.app_name), style = TextStyle(color = ColorProvider(Color(0xFFDAD5CA.toInt()))))
        }
        return
    }
    val colors = Colors(content.snapshot.theme.palette)
    val medium = LocalSize.current.width >= TodayWidget.MEDIUM.width
    Row(
        GlanceModifier.fillMaxSize().background(colors.background).cornerRadius(20.dp)
            .padding(16.dp).clickable(open(context, content.openLink)),
    ) {
        Column(GlanceModifier.defaultWeight().fillMaxHeight()) {
            Heading(content, colors, subtitleLines = if (medium) (if (content.readings.isEmpty()) 4 else 2) else 3)
            Spacer(GlanceModifier.defaultWeight())
            if (medium) {
                // The two buttons side by side, when they fit beside the readings ("Écouter" and
                // "Ouvrir" are wider than "Listen" and "Open"). Narrower, Open is left out: a tap
                // anywhere on the widget opens the same reading.
                val openLabel = context.getString(R.string.widget_open)
                val beside = LocalSize.current.width - 32.dp - (if (content.readings.isNotEmpty()) 142.dp else 0.dp)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Pill(content.listenLabel, R.drawable.widget_play, colors, filled = true, open(context, content.listenLink))
                    if (beside >= pillWidth(content.listenLabel) + 8.dp + pillWidth(openLabel)) {
                        Spacer(GlanceModifier.width(8.dp))
                        Pill(openLabel, R.drawable.widget_book, colors, filled = false, open(context, content.openLink))
                    }
                }
            } else {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Image(ImageProvider(R.drawable.widget_book), null, GlanceModifier.size(14.dp), colorFilter = ColorFilter.tint(colors.accent))
                    Spacer(GlanceModifier.width(4.dp))
                    Text(context.getString(R.string.widget_open), style = TextStyle(color = colors.accent, fontSize = 12.sp, fontWeight = FontWeight.Medium))
                }
            }
        }
        if (medium && content.readings.isNotEmpty()) {
            Spacer(GlanceModifier.width(14.dp))
            Readings(content, colors)
        }
    }
}

/** The label, title and subtitle, in the reader's serif and colours. */
@Composable
private fun Heading(content: WidgetContent, colors: Colors, subtitleLines: Int) {
    Column {
        Text(
            content.label.uppercase(),
            style = TextStyle(color = colors.accent, fontSize = 11.sp, fontWeight = FontWeight.Medium),
            maxLines = 1,
        )
        Spacer(GlanceModifier.height(4.dp))
        Text(
            content.title,
            style = TextStyle(color = colors.text, fontSize = 18.sp, fontWeight = FontWeight.Medium, fontFamily = FontFamily.Serif),
            maxLines = 2,
        )
        Spacer(GlanceModifier.height(4.dp))
        Text(content.subtitle, style = TextStyle(color = colors.secondary, fontSize = 13.sp, fontFamily = FontFamily.Serif), maxLines = subtitleLines)
    }
}

/** About how wide a button is: its padding and symbol, and about 6.5 dp a letter at 12 sp. */
private fun pillWidth(title: String) = (38 + 6.5 * title.length).dp

@Composable
private fun Pill(title: String, icon: Int, colors: Colors, filled: Boolean, action: Action) {
    val context = LocalContext.current
    Row(
        GlanceModifier.background(if (filled) colors.accent else colors.rule).cornerRadius(16.dp)
            .padding(horizontal = 10.dp, vertical = 6.dp).clickable(action),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val tint = if (filled) colors.background else colors.accent
        Image(ImageProvider(icon), null, GlanceModifier.size(14.dp), colorFilter = ColorFilter.tint(tint))
        Spacer(GlanceModifier.width(4.dp))
        Text(title, style = TextStyle(color = tint, fontSize = 12.sp, fontWeight = FontWeight.Medium), maxLines = 1)
    }
}

/** The day's readings, each with its tick. */
@Composable
private fun Readings(content: WidgetContent, colors: Colors) {
    val context = LocalContext.current
    Column(GlanceModifier.width(128.dp).padding(top = 2.dp)) {
        for (reading in content.readings.take(4)) {
            Row(
                GlanceModifier.padding(bottom = 5.dp).semantics {
                    contentDescription = if (reading.done) context.getString(R.string.widget_reading_read, reading.title) else reading.title
                },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Image(
                    ImageProvider(if (reading.done) R.drawable.widget_tick else R.drawable.widget_circle), null,
                    GlanceModifier.size(12.dp), colorFilter = ColorFilter.tint(if (reading.done) colors.accent else colors.secondary),
                )
                Spacer(GlanceModifier.width(6.dp))
                Text(
                    reading.title,
                    style = TextStyle(
                        color = if (reading.done) colors.secondary else colors.text, fontSize = 12.sp, fontFamily = FontFamily.Serif,
                        textDecoration = if (reading.done) TextDecoration.LineThrough else TextDecoration.None,
                    ),
                    maxLines = 1,
                )
            }
        }
    }
}

private fun open(context: Context, link: String): Action =
    // To the app's own window if it is open (onNewIntent), not a second copy of it.
    actionStartActivity(
        Intent(Intent.ACTION_VIEW, Uri.parse(link)).setClass(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
    )
