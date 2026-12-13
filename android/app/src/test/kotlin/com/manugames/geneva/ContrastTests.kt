package com.manugames.geneva

import com.manugames.geneva.core.HighlightColor
import com.manugames.geneva.core.Theme
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt

/**
 * WCAG 2 contrast of every colour pair the app draws, in each theme (docs/ACCESSIBILITY-ANDROID.md):
 * text at least 4.5:1 (AA) wherever it sits, the page's body text at least 7:1 (AAA), and the
 * high-contrast highlight bar at least 3:1 against the page (a graphic, 1.4.11). The marks laid
 * over the text (a highlight, the verse and word being read, the selected verse) are blended the
 * way the reader draws them.
 */
class ContrastTests {
    private fun channel(c: Int): Double = (c / 255.0).let { if (it <= 0.03928) it / 12.92 else ((it + 0.055) / 1.055).pow(2.4) }
    private fun luminance(rgb: Int): Double =
        0.2126 * channel(rgb shr 16 and 0xFF) + 0.7152 * channel(rgb shr 8 and 0xFF) + 0.0722 * channel(rgb and 0xFF)
    private fun ratio(a: Int, b: Int): Double {
        val (x, y) = luminance(a) to luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
    /** `top` at `alpha` over `under`, as the canvas blends a translucent fill. */
    private fun over(top: Int, alpha: Float, under: Int): Int {
        fun mix(shift: Int) = ((top shr shift and 0xFF) * alpha + (under shr shift and 0xFF) * (1 - alpha)).roundToInt()
        return (mix(16) shl 16) or (mix(8) shl 8) or mix(0)
    }
    private val failures = ArrayList<String>()
    private fun need(what: String, fg: Int, bg: Int, least: Double) {
        val r = ratio(fg, bg)
        if (r < least) failures += "%s: %.2f:1 (needs %.1f)".format(what, r, least)
    }

    @Test fun everyPairMeetsWcagInEveryTheme() {
        for (theme in Theme.entries) {
            val p = theme.palette
            val dark = theme.isDark
            val white = 0xFFFFFF
            val control = over(if (dark) white else 0x000000, if (dark) 0.09f else 0.06f, p.surface)
            need("$theme body text on the page", p.text, p.background, 7.0)
            need("$theme verse numbers and footers", p.secondary, p.background, 4.5)
            need("$theme accent on the page", p.accent, p.background, 4.5)
            need("$theme text on a sheet", p.text, p.surface, 4.5)
            need("$theme secondary text on a sheet", p.secondary, p.surface, 4.5)
            need("$theme a row's value (accent) on a control", p.accent, control, 4.5)
            need("$theme text on a control", p.text, control, 4.5)
            // The TV's focused button: dark text on the accent in the dark themes, white in Paper.
            need("$theme text on a focused TV button", if (dark) 0x17130A else white, p.accent, 4.5)
            val word = if (dark) 0.25f else 0.32f // Palette.wordTint; the selected verse is 0.18 (Palette.selectionTint)
            val verseTint = over(p.text, if (dark) 0.07f else 0.06f, p.background)
            for (color in HighlightColor.entries) {
                val fill = p.highlight(color)
                need("$theme text on a $color highlight", p.text, fill, 7.0)
                need("$theme text on the word being read over a $color highlight", p.text, over(p.accent, word, fill), 4.5)
                need("$theme text on the selected verse over a $color highlight", p.text, over(p.accent, 0.18f, fill), 4.5)
            }
            need("$theme text on the verse being read", p.text, verseTint, 4.5)
            need("$theme text on the word being read", p.text, over(p.accent, word, verseTint), 4.5)
            need("$theme text on the selected verse", p.text, over(p.accent, 0.18f, p.background), 4.5)
            need("$theme TV word mark", if (dark) white else 0x000000, over(p.accent, 0.38f, p.background), 4.5)
        }
        // Raised contrast: the bar under a highlight (Palette.mark) at least 3:1 on the page, and
        // the stronger secondary at least 7:1.
        val marks = mapOf(
            true to mapOf(HighlightColor.yellow to 0xE3C04A, HighlightColor.green to 0x5FBF7A, HighlightColor.blue to 0x6BA6F0, HighlightColor.rose to 0xE77A9B),
            false to mapOf(HighlightColor.yellow to 0x8A6A00, HighlightColor.green to 0x2E7D46, HighlightColor.blue to 0x2F6DB5, HighlightColor.rose to 0xB5446A),
        )
        val strongSecondary = mapOf(Theme.night to 0xB2AEA5, Theme.black to 0xA4A097, Theme.paper to 0x403D37)
        for (theme in Theme.entries) {
            for ((color, mark) in marks.getValue(theme.isDark)) {
                need("$theme high-contrast bar of a $color highlight", mark, theme.palette.background, 3.0)
                need("$theme high-contrast bar of a $color highlight against its fill", mark, theme.palette.highlight(color), 3.0)
            }
            need("$theme high-contrast secondary", strongSecondary.getValue(theme), theme.palette.background, 7.0)
            need("$theme high-contrast secondary on a sheet", strongSecondary.getValue(theme), theme.palette.surface, 7.0)
        }
        assertTrue(failures.joinToString("\n"), failures.isEmpty())
    }
}
