package com.manugames.geneva.core

import kotlinx.serialization.Serializable

// A port of GenevaCore's ReaderSettings.swift and ThemePalette.swift. The colours are the same
// values as the iOS app; the typefaces differ because Apple's faces cannot ship on Android.

enum class HighlightColor(val displayName: String) {
    yellow("Yellow"), green("Green"), blue("Blue"), rose("Rose")
}

/** The colours of one theme, as 0xRRGGBB. Highlights are fills behind verse text. */
class ThemePalette(
    val background: Int,
    val text: Int,
    /** Verse numbers, footers, sheet headings: at least 4.5:1 on the background and on `surface` (ContrastTests). */
    val secondary: Int,
    /** Note marks, the current selection, the active control. */
    val accent: Int,
    /** The gutter between pages and hairline rules. */
    val rule: Int,
    /** Sheets and the bars over the page. */
    val surface: Int,
    private val highlights: Map<HighlightColor, Int>,
) {
    fun highlight(color: HighlightColor): Int = highlights.getValue(color)

    companion object {
        val night = ThemePalette(
            background = 0x101012, text = 0xDAD5CA, secondary = 0x87847F, accent = 0xC9A45C, rule = 0x2A2A2E,
            surface = 0x1C1C1F,
            highlights = mapOf(
                HighlightColor.yellow to 0x3B3420, HighlightColor.green to 0x22352A,
                HighlightColor.blue to 0x1F2C40, HighlightColor.rose to 0x3D2430,
            ),
        )
        val black = ThemePalette(
            background = 0x000000, text = 0xC8C3B8, secondary = 0x827F78, accent = 0xC9A45C, rule = 0x242424,
            surface = 0x141414,
            highlights = mapOf(
                HighlightColor.yellow to 0x2E2814, HighlightColor.green to 0x16291D,
                HighlightColor.blue to 0x132036, HighlightColor.rose to 0x311826,
            ),
        )
        val paper = ThemePalette(
            background = 0xF4EFE4, text = 0x1E1B16, secondary = 0x69655E, accent = 0x6E4F12, rule = 0xDCD3C0,
            surface = 0xFBF8F1,
            highlights = mapOf(
                HighlightColor.yellow to 0xEFD77A, HighlightColor.green to 0xC2DFB4,
                HighlightColor.blue to 0xBDD3EE, HighlightColor.rose to 0xEDC3CB,
            ),
        )
    }
}

enum class Theme(val displayName: String) {
    night("Night"), black("Black"), paper("Paper");

    /** True for the dark themes; the app sets its own colour scheme from this. */
    val isDark: Boolean get() = this != paper
    val palette: ThemePalette
        get() = when (this) {
            night -> ThemePalette.night
            black -> ThemePalette.black
            paper -> ThemePalette.paper
        }
}

enum class FontChoice(val displayName: String) {
    /** The system serif (Noto Serif on most phones). */
    serif("Noto Serif"),

    /** Bundled, SIL Open Font License: a revival of the sixteenth-century Garamond types. */
    garamond("EB Garamond"),

    /** Bundled, SIL Open Font License. */
    crimson("Crimson Pro"),
    lora("Lora"),
    baskerville("Libre Baskerville"),

    /** The system sans serif. */
    sans("Roboto"),
}

enum class Leading(val displayName: String, val multiple: Float) {
    compact("Compact", 1.3f), normal("Normal", 1.45f), relaxed("Relaxed", 1.6f)
}

enum class VerseLayout(val displayName: String) {
    /** Each verse starts its own line (the Geneva way). */
    versePerLine("Verse per line"),

    /** Verses run together as prose. */
    flowing("Flowing text"),
}

@Serializable
data class ReaderSettings(
    val theme: Theme = Theme.night,
    val font: FontChoice = FontChoice.serif,
    /** Scaled points before the system font scale. Kept inside `fontSizeRange`. */
    val fontSize: Float = DEFAULT_FONT_SIZE,
    val leading: Leading = Leading.normal,
    val verseLayout: VerseLayout = VerseLayout.versePerLine,
    val showVerseNumbers: Boolean = true,
    /** Justified text, with hyphenation on. Off: ragged right. */
    val justified: Boolean = false,
    val modernLetters: Boolean = true,
    val keepScreenOn: Boolean = false,
    /** A dotted line under the old words the glossary explains (only an edition with a glossary offers it). */
    val markOldWords: Boolean = true,
    /** With TalkBack on: say each new chapter's name as the voice reaches it (docs/ACCESSIBILITY-ANDROID.md). */
    val announceChapters: Boolean = true,
) {
    /** Changes exactly when the text must be typeset and paginated again. */
    val layoutKey: String
        get() = listOf(font, fontSize, leading, verseLayout, showVerseNumbers, justified, modernLetters, markOldWords).joinToString("|")

    fun withFontSize(size: Float): ReaderSettings = copy(fontSize = size.coerceIn(MIN_FONT_SIZE, MAX_FONT_SIZE))

    companion object {
        const val MIN_FONT_SIZE = 14f
        const val MAX_FONT_SIZE = 34f
        const val DEFAULT_FONT_SIZE = 19f
    }
}
