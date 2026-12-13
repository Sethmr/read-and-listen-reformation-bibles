package com.manugames.geneva.ui

import android.content.res.Resources
import androidx.annotation.StringRes
import com.manugames.geneva.R
import com.manugames.geneva.core.HighlightColor
import com.manugames.geneva.core.Leading
import com.manugames.geneva.core.ListeningProblem
import com.manugames.geneva.core.NoteOrder
import com.manugames.geneva.core.Theme
import com.manugames.geneva.core.VerseLayout

/**
 * The app's phrases. Every phrase a person can see or hear is in res/values/strings.xml and is
 * read through `str`. An app carries one language (docs/SIBLINGS.md): a sibling edition's flavor
 * replaces the whole table, so a phrase never changes while the app runs and it is safe to read
 * one outside a composable (in a semantics block, a click handler, the typesetter).
 */
object Strings {
    lateinit var resources: Resources
}

fun str(@StringRes id: Int): String = Strings.resources.getString(id)

fun str(@StringRes id: Int, vararg args: Any): String = Strings.resources.getString(id, *args)

// The names of the choices the core holds as plain values.

val Theme.label: String
    get() = str(when (this) {
        Theme.night -> R.string.theme_night
        Theme.black -> R.string.theme_black
        Theme.paper -> R.string.theme_paper
    })

val Leading.label: String
    get() = str(when (this) {
        Leading.compact -> R.string.leading_compact
        Leading.normal -> R.string.leading_normal
        Leading.relaxed -> R.string.leading_relaxed
    })

val VerseLayout.label: String
    get() = str(if (this == VerseLayout.versePerLine) R.string.layout_verse_per_line else R.string.layout_flowing)

val NoteOrder.label: String
    get() = str(if (this == NoteOrder.newestFirst) R.string.order_newest_first else R.string.order_bible_order)

val HighlightColor.label: String
    get() = str(when (this) {
        HighlightColor.yellow -> R.string.color_yellow
        HighlightColor.green -> R.string.color_green
        HighlightColor.blue -> R.string.color_blue
        HighlightColor.rose -> R.string.color_rose
    })

val ListeningProblem.label: String
    get() = str(when (this) {
        ListeningProblem.Unavailable -> R.string.problem_unavailable
        ListeningProblem.NoVoice -> R.string.problem_no_voice
        ListeningProblem.MissingAudio -> R.string.problem_missing_audio
        ListeningProblem.NotDownloaded -> R.string.problem_not_downloaded
        ListeningProblem.CouldNotPlay -> R.string.problem_could_not_play
    })
