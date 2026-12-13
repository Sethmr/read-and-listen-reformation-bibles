package com.manugames.geneva.ui

import androidx.compose.material3.ColorScheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.getValue
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import com.manugames.geneva.R
import com.manugames.geneva.core.FontChoice
import com.manugames.geneva.core.HighlightColor
import com.manugames.geneva.core.Theme
import com.manugames.geneva.core.ThemePalette

fun Int.toColor(): Color = Color(0xFF000000 or toLong())

/** The colours of the theme in use, as Compose colours. */
class Palette(
    val theme: Theme,
    /**
     * The system's contrast is raised (Android 14 and later, Settings > Accessibility > Colour and
     * motion > Colour contrast): verse numbers, footers and other secondary text take the text's
     * own colour, and a highlight gets a solid bar along its lower edge, so it shows by more than
     * its tint (docs/ACCESSIBILITY-ANDROID.md).
     */
    val highContrast: Boolean = false,
    /**
     * A highlight shows by more than its tint: a solid bar along its lower edge. On with raised
     * contrast and with Colour correction (Settings > Accessibility), Android's nearest signal
     * to iOS's Differentiate Without Colour.
     */
    val markHighlights: Boolean = highContrast,
) {
    private val raw: ThemePalette = theme.palette
    val background = raw.background.toColor()
    val text = raw.text.toColor()
    /** With raised contrast, iOS's stronger secondary (at least 7:1). */
    val secondary = if (highContrast) {
        Color(when (theme) { Theme.night -> 0xFFB2AEA5; Theme.black -> 0xFFA4A097; Theme.paper -> 0xFF403D37 })
    } else raw.secondary.toColor()
    val accent = raw.accent.toColor()
    val rule = raw.rule.toColor()
    val surface = raw.surface.toColor()
    val isDark: Boolean get() = theme.isDark

    /** A raised control on a sheet. */
    val control: Color get() = if (isDark) Color.White.copy(alpha = 0.09f) else Color.Black.copy(alpha = 0.06f)

    fun highlight(color: HighlightColor): Color = raw.highlight(color).toColor()

    /**
     * A highlight's colour at full strength: the bar under it when contrast is raised, at least
     * 3:1 against the page (ContrastTests). The same colours as iOS's `HighlightColor.mark`.
     */
    fun mark(color: HighlightColor): Color = Color(
        when (color) {
            HighlightColor.yellow -> if (isDark) 0xFFE3C04A else 0xFF8A6A00
            HighlightColor.green -> if (isDark) 0xFF5FBF7A else 0xFF2E7D46
            HighlightColor.blue -> if (isDark) 0xFF6BA6F0 else 0xFF2F6DB5
            HighlightColor.rose -> if (isDark) 0xFFE77A9B else 0xFFB5446A
        },
    )

    /** How strongly the accent is laid over the text for the word being read, and for the selected verse (iOS's AccentTint). */
    val wordTint: Float get() = if (isDark) 0.25f else 0.32f
    val selectionTint: Float get() = 0.18f

    /** The swatch for a highlight colour: its fill is too dark to tell apart on a dark sheet. */
    fun swatch(color: HighlightColor): Color = when (color) {
        HighlightColor.yellow -> Color(0xFFD9B84A)
        HighlightColor.green -> Color(0xFF5FA872)
        HighlightColor.blue -> Color(0xFF5B8FD6)
        HighlightColor.rose -> Color(0xFFD0688A)
    }

    fun colorScheme(): ColorScheme {
        val onAccent = if (isDark) Color(0xFF17130A) else Color.White
        return if (isDark) {
            darkColorScheme(
                primary = accent, onPrimary = onAccent, secondary = accent, onSecondary = onAccent,
                background = background, onBackground = text, surface = surface, onSurface = text,
                surfaceVariant = surface, onSurfaceVariant = secondary, outline = rule, outlineVariant = rule,
                surfaceContainer = surface, surfaceContainerHigh = surface, surfaceContainerHighest = surface,
                surfaceContainerLow = surface, surfaceContainerLowest = surface, error = Color(0xFFE5766B),
            )
        } else {
            lightColorScheme(
                primary = accent, onPrimary = onAccent, secondary = accent, onSecondary = onAccent,
                background = background, onBackground = text, surface = surface, onSurface = text,
                surfaceVariant = surface, onSurfaceVariant = secondary, outline = rule, outlineVariant = rule,
                surfaceContainer = surface, surfaceContainerHigh = surface, surfaceContainerHighest = surface,
                surfaceContainerLow = surface, surfaceContainerLowest = surface, error = Color(0xFFA5362B),
            )
        }
    }
}

val LocalPalette = staticCompositionLocalOf { Palette(Theme.night) }

private val garamond = FontFamily(Font(R.font.eb_garamond_regular))
private val crimson = FontFamily(Font(R.font.crimson_pro_regular))
private val lora = FontFamily(Font(R.font.lora_regular))
private val baskerville = FontFamily(Font(R.font.libre_baskerville_regular))

val FontChoice.family: FontFamily
    get() = when (this) {
        FontChoice.serif -> FontFamily.Serif
        FontChoice.garamond -> garamond
        FontChoice.crimson -> crimson
        FontChoice.lora -> lora
        FontChoice.baskerville -> baskerville
        FontChoice.sans -> FontFamily.SansSerif
    }

/** The faces are drawn at different sizes on the body; this evens them out at the same setting. */
val FontChoice.sizeFactor: Float
    get() = when (this) {
        FontChoice.garamond -> 1.12f
        FontChoice.crimson -> 1.1f
        FontChoice.baskerville -> 0.94f
        else -> 1f
    }

/** The control symbols, from Material Symbols path data (Google, Apache License 2.0). */
object Icons {
    private fun icon(name: String, path: String): ImageVector =
        ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f).addPath(addPathNodes(path), fill = SolidColor(Color.Black)).build()

    val Play = icon("Play", "M8 5v14l11-7z")
    val Pause = icon("Pause", "M6 19h4V5H6v14zm8-14v14h4V5h-4z")
    val Next = icon("Next", "M6 18l8.5-6L6 6v12zM16 6v12h2V6h-2z")
    val Previous = icon("Previous", "M6 6h2v12H6zm3.5 6l8.5 6V6z")
    val Close = icon("Close", "M19 6.41L17.59 5 12 10.59 6.41 5 5 6.41 10.59 12 5 17.59 6.41 19 12 13.41 17.59 19 19 17.59 13.41 12z")
    val Search = icon("Search", "M15.5 14h-.79l-.28-.27C15.41 12.59 16 11.11 16 9.5 16 5.91 13.09 3 9.5 3S3 5.91 3 9.5 5.91 16 9.5 16c1.61 0 3.09-.59 4.23-1.57l.27.28v.79l5 4.99L20.49 19l-4.99-5zm-6 0C7.01 14 5 11.99 5 9.5S7.01 5 9.5 5 14 7.01 14 9.5 11.99 14 9.5 14z")
    val Bookmark = icon("Bookmark", "M17 3H7c-1.1 0-1.99.9-1.99 2L5 21l7-3 7 3V5c0-1.1-.9-2-2-2zm0 15l-5-2.18L7 18V5h10v13z")
    val BookmarkFilled = icon("BookmarkFilled", "M17 3H7c-1.1 0-1.99.9-1.99 2L5 21l7-3 7 3V5c0-1.1-.9-2-2-2z")
    val Back = icon("Back", "M20 11H7.83l5.59-5.59L12 4l-8 8 8 8 1.41-1.41L7.83 13H20v-2z")
    val More = icon("More", "M6 10c-1.1 0-2 .9-2 2s.9 2 2 2 2-.9 2-2-.9-2-2-2zm12 0c-1.1 0-2 .9-2 2s.9 2 2 2 2-.9 2-2-.9-2-2-2zm-6 0c-1.1 0-2 .9-2 2s.9 2 2 2 2-.9 2-2-.9-2-2-2z")
    val Edit = icon("Edit", "M3 17.25V21h3.75L17.81 9.94l-3.75-3.75L3 17.25zM20.71 7.04c.39-.39.39-1.02 0-1.41l-2.34-2.34c-.39-.39-1.02-.39-1.41 0l-1.83 1.83 3.75 3.75 1.83-1.83z")
    val Copy = icon("Copy", "M16 1H4c-1.1 0-2 .9-2 2v14h2V3h12V1zm3 4H8c-1.1 0-2 .9-2 2v14c0 1.1.9 2 2 2h11c1.1 0 2-.9 2-2V7c0-1.1-.9-2-2-2zm0 16H8V7h11v14z")
    val Share = icon("Share", "M18 16.08c-.76 0-1.44.3-1.96.77L8.91 12.7c.05-.23.09-.46.09-.7s-.04-.47-.09-.7l7.05-4.11c.54.5 1.25.81 2.04.81 1.66 0 3-1.34 3-3s-1.34-3-3-3-3 1.34-3 3c0 .24.04.47.09.7L8.04 9.81C7.5 9.31 6.79 9 6 9c-1.66 0-3 1.34-3 3s1.34 3 3 3c.79 0 1.5-.31 2.04-.81l7.12 4.16c-.05.21-.08.43-.08.65 0 1.61 1.31 2.92 2.92 2.92 1.61 0 2.92-1.31 2.92-2.92s-1.31-2.92-2.92-2.92z")
    val Delete = icon("Delete", "M6 19c0 1.1.9 2 2 2h8c1.1 0 2-.9 2-2V7H6v12zM19 4h-3.5l-1-1h-5l-1 1H5v2h14V4z")
    val Check = icon("Check", "M9 16.17L4.83 12l-1.42 1.41L9 19 21 7l-1.41-1.41z")
    val ExpandMore = icon("ExpandMore", "M16.59 8.59L12 13.17 7.41 8.59 6 10l6 6 6-6z")
    val ChevronLeft = icon("ChevronLeft", "M15.41 7.41L14 6l-6 6 6 6 1.41-1.41L10.83 12z")
    val ChevronRight = icon("ChevronRight", "M10 6L8.59 7.41 13.17 12l-4.58 4.59L10 18l6-6z")
    val TextSize = icon("TextSize", "M9 4v3h5v12h3V7h5V4H9zm-6 8h3v7h3v-7h3V9H3v3z")
    val Info = icon("Info", "M11 7h2v2h-2zm0 4h2v6h-2zm1-9C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm0 18c-4.41 0-8-3.59-8-8s3.59-8 8-8 8 3.59 8 8-3.59 8-8 8z")
    val Moon = icon("Moon", "M12.34 2.02C6.59 1.82 2 6.42 2 12c0 5.52 4.48 10 10 10 3.71 0 6.93-2.02 8.66-5.02-7.51-.25-12.09-8.43-8.32-14.96z")
    val Return = icon("Return", "M12.5 8c-2.65 0-5.05.99-6.9 2.6L2 7v9h9l-3.62-3.62c1.39-1.16 3.16-1.88 5.12-1.88 3.54 0 6.55 2.31 7.6 5.5l2.37-.78C21.08 11.03 17.15 8 12.5 8z")
    val Cancel = icon("Cancel", "M12 2C6.47 2 2 6.47 2 12s4.47 10 10 10 10-4.47 10-10S17.53 2 12 2zm5 13.59L15.59 17 12 13.41 8.41 17 7 15.59 10.59 12 7 8.41 8.41 7 12 10.59 15.59 7 17 8.41 13.41 12 17 15.59z")
    val Remove = icon("Remove", "M19 13H5v-2h14v2z")
    val Calendar = icon("Calendar", "M19 4h-1V2h-2v2H8V2H6v2H5c-1.11 0-1.99.9-1.99 2L3 20c0 1.1.89 2 2 2h14c1.1 0 2-.9 2-2V6c0-1.1-.9-2-2-2zm0 16H5V10h14v10zM9 14H7v-2h2v2zm4 0h-2v-2h2v2zm4 0h-2v-2h2v2zm-8 4H7v-2h2v2zm4 0h-2v-2h2v2zm4 0h-2v-2h2v2z")
    val Circle = icon("Circle", "M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm0 18c-4.42 0-8-3.58-8-8s3.58-8 8-8 8 3.58 8 8-3.58 8-8 8z")
    val CheckCircle = icon("CheckCircle", "M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm-2 15l-5-5 1.41-1.41L10 14.17l7.59-7.59L19 8l-9 9z")
    val HalfCircle = icon("HalfCircle", "M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm0 18V4c4.41 0 8 3.59 8 8s-3.59 8-8 8z")
    val Headphones = icon("Headphones", "M12 1c-4.97 0-9 4.03-9 9v7c0 1.66 1.34 3 3 3h3v-8H5v-2c0-3.87 3.13-7 7-7s7 3.13 7 7v2h-4v8h3c1.66 0 3-1.34 3-3v-7c0-4.97-4.03-9-9-9z")
    val Add = icon("Add", "M19 13h-6v6h-2v-6H5v-2h6V5h2v6h6v2z")
    val Book = icon("Book", "M18 2H6c-1.1 0-2 .9-2 2v16c0 1.1.9 2 2 2h12c1.1 0 2-.9 2-2V4c0-1.1-.9-2-2-2zM6 4h5v8l-2.5-1.5L6 12V4z")
    val Bell = icon("Bell", "M12 22c1.1 0 2-.9 2-2h-4c0 1.1.9 2 2 2zm6-6v-5c0-3.07-1.64-5.64-4.5-6.32V4c0-.83-.67-1.5-1.5-1.5s-1.5.67-1.5 1.5v.68C7.63 5.36 6 7.92 6 11v5l-2 2v1h16v-1l-2-2zm-2 1H8v-6c0-2.48 1.51-4.5 4-4.5s4 2.02 4 4.5v6z")
    /** Play on another device (the system's output switcher). */
    val Speaker = icon("Speaker", "M3 9v6h4l5 5V4L7 9H3zm13.5 3c0-1.77-1.02-3.29-2.5-4.03v8.05c1.48-.73 2.5-2.25 2.5-4.02zM14 3.23v2.06c2.89.86 5 3.54 5 6.71s-2.11 5.85-5 6.71v2.06c4.01-.91 7-4.49 7-8.77s-2.99-7.86-7-8.77z")
    /** Show on a TV. */
    val Tv = icon("Tv", "M21 3H3c-1.1 0-2 .9-2 2v12c0 1.1.9 2 2 2h5v2h8v-2h5c1.1 0 1.99-.9 1.99-2L23 5c0-1.1-.9-2-2-2zm0 14H3V5h18v12z")
    val Speed = icon("Speed", "M20.38 8.57l-1.23 1.85a8 8 0 0 1-.22 7.58H5.07A8 8 0 0 1 15.58 6.85l1.85-1.23A10 10 0 0 0 3.35 19a2 2 0 0 0 1.72 1h13.85a2 2 0 0 0 1.74-1 10 10 0 0 0-.27-10.44zm-9.79 6.84a2 2 0 0 0 2.83 0l5.66-8.49-8.49 5.66a2 2 0 0 0 0 2.83z")
}

/** True while the system's contrast is raised (Android 14 and later); see `Palette.highContrast`. */
@Composable
fun rememberHighContrast(): Boolean {
    if (android.os.Build.VERSION.SDK_INT < 34) return false
    val context = androidx.compose.ui.platform.LocalContext.current
    val ui = androidx.compose.runtime.remember { context.getSystemService(android.app.UiModeManager::class.java) }
    var level by androidx.compose.runtime.remember { androidx.compose.runtime.mutableFloatStateOf(ui?.contrast ?: 0f) }
    androidx.compose.runtime.DisposableEffect(ui) {
        val listener = android.app.UiModeManager.ContrastChangeListener { level = it }
        ui?.addContrastChangeListener(context.mainExecutor, listener)
        onDispose { ui?.removeContrastChangeListener(listener) }
    }
    return level > 0f
}

/** True while Colour correction is on (Settings > Accessibility > Colour and motion); see `Palette.markHighlights`. */
@Composable
fun rememberColourCorrection(): Boolean {
    val context = androidx.compose.ui.platform.LocalContext.current
    val key = "accessibility_display_daltonizer_enabled"
    fun read() = android.provider.Settings.Secure.getInt(context.contentResolver, key, 0) == 1
    var on by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(read()) }
    androidx.compose.runtime.DisposableEffect(Unit) {
        val observer = object : android.database.ContentObserver(android.os.Handler(android.os.Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean) { on = read() }
        }
        context.contentResolver.registerContentObserver(android.provider.Settings.Secure.getUriFor(key), false, observer)
        onDispose { context.contentResolver.unregisterContentObserver(observer) }
    }
    return on
}
