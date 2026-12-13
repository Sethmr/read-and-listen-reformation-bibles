package com.manugames.geneva

import android.content.Intent
import android.graphics.drawable.ColorDrawable
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalView
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.manugames.geneva.core.VerseRef
import com.manugames.geneva.ui.LocalPalette
import com.manugames.geneva.ui.MissingDataScreen
import com.manugames.geneva.ui.NarrationSheet
import com.manugames.geneva.ui.Palette
import com.manugames.geneva.ui.tv.ReadAlongScreen

/**
 * The app on Android TV and Google TV (docs/ANDROID_TV.md): the read-along, the twin of the Apple
 * TV app. The same package as the phone app; this activity is the one the TV's launcher lists
 * (LEANBACK_LAUNCHER), with the edition's banner. It shares the one model, place, narration and
 * playback service with the phone screens. The narration download card is the phone's, which
 * the D-pad can use.
 */
class TvActivity : ComponentActivity() {
    private val app: GenevaApp get() = application as GenevaApp

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // A TV has no status or navigation bar; where a tablet stands in for one, hide them.
        WindowCompat.setDecorFitsSystemWindows(window, false)
        WindowCompat.getInsetsController(window, window.decorView).apply {
            hide(WindowInsetsCompat.Type.systemBars())
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        }
        val model = app.model
        if (BuildConfig.DEBUG && savedInstanceState == null && model != null) {
            // Debug: `--es go Psalm.23` opens there (no space: the device shell splits on it); `--ez play true` starts reading aloud.
            intent?.extras?.getString("go")?.let { text -> model.parser.parse(text)?.let { model.go(it) } }
            if (intent?.extras?.getBoolean("play") == true) {
                val at = model.position
                model.listening.start(VerseRef(at.book, at.chapter, 1))
            }
        }
        setContent {
            if (model == null) {
                MissingDataScreen()
                return@setContent
            }
            val highContrast = com.manugames.geneva.ui.rememberHighContrast()
            val colourCorrection = com.manugames.geneva.ui.rememberColourCorrection()
            val palette = remember(model.settings.theme, highContrast, colourCorrection) {
                Palette(model.settings.theme, highContrast, markHighlights = highContrast || colourCorrection)
            }
            window.setBackgroundDrawable(ColorDrawable(palette.background.toArgb()))
            // A room watching: the screen stays on while the chapter is read aloud.
            val view = LocalView.current
            DisposableEffect(model.listening.isPlaying) {
                view.keepScreenOn = model.listening.isPlaying
                onDispose { view.keepScreenOn = false }
            }
            // With TalkBack on, the one announcement while the voice reads: a new chapter (as on the phone).
            val heard = model.listening.currentVerse?.chapterRef
            val lastHeard = remember { arrayOfNulls<com.manugames.geneva.core.ChapterRef>(1) }
            LaunchedEffect(heard) {
                val before = lastHeard[0]
                lastHeard[0] = heard
                val reader = (getSystemService(ACCESSIBILITY_SERVICE) as? android.view.accessibility.AccessibilityManager)?.isEnabled == true
                if (reader && heard != null && before != null && heard != before && model.listening.isActive && model.settings.announceChapters) {
                    com.manugames.geneva.ui.announce(view, model.format(heard))
                }
            }
            MaterialTheme(colorScheme = palette.colorScheme()) {
                CompositionLocalProvider(LocalPalette provides palette, LocalContentColor provides palette.text) {
                    Box(Modifier.fillMaxSize()) {
                        ReadAlongScreen(model)
                        if (model.narration.offerShown) NarrationSheet(model) { model.narration.offerShown = false }
                    }
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    override fun onStart() {
        super.onStart()
        app.engine?.setOnScreen(true)
        PlanReminders.appInFront = true
        app.model?.narration?.refresh(askIfUndecided = true)
    }

    override fun onStop() {
        super.onStop()
        PlanReminders.appInFront = false
        app.engine?.setOnScreen(false)
        app.model?.saveNow()
    }
}
