package com.manugames.geneva

import android.app.Presentation
import android.graphics.drawable.ColorDrawable
import android.hardware.display.DisplayManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Display
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.LocalView
import androidx.lifecycle.setViewTreeLifecycleOwner
import androidx.lifecycle.setViewTreeViewModelStoreOwner
import androidx.savedstate.setViewTreeSavedStateRegistryOwner
import com.manugames.geneva.core.AppModel
import com.manugames.geneva.ui.LocalPalette
import com.manugames.geneva.ui.Palette
import com.manugames.geneva.ui.tv.SecondScreenReadAlong

/**
 * The read-along on a second screen (docs/CASTING.md). When the phone has a display the system
 * offers for presentations (a TV or monitor on a USB-C or HDMI cable, or a wireless display that
 * the system exposes as one), it shows the chapter there in large type with the spoken word
 * marked, following the narration, while the phone stays the remote: the reader page, the player
 * bar, the notification and a headset drive it. No Google SDK, no network: Android's own
 * `Presentation`. Shown while the app is in front on the phone (Android ties a presentation to
 * its activity); the reader's "Keep the screen on" keeps it there.
 */
class SecondScreen(private val activity: ComponentActivity, private val model: () -> AppModel?) : DisplayManager.DisplayListener {
    private val displays = activity.getSystemService(DisplayManager::class.java)
    private var shown: ReadAlongPresentation? = null

    fun start() {
        displays.registerDisplayListener(this, Handler(Looper.getMainLooper()))
        update()
    }

    fun stop() {
        displays.unregisterDisplayListener(this)
        dismiss()
        connected = null
    }

    private fun dismiss() {
        shown?.let { runCatching { it.dismiss() } }
        shown = null
    }

    private fun update() {
        // Never the display the app itself is on (a tablet or desktop can move the app to the second screen).
        val own = if (android.os.Build.VERSION.SDK_INT >= 30) activity.display.displayId
            else @Suppress("DEPRECATION") activity.windowManager.defaultDisplay.displayId
        val target = displays.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION).firstOrNull { it.isValid && it.displayId != own }
        connected = target?.name
        val current = shown
        if (current != null && current.isShowing && current.display.displayId == target?.displayId) return
        dismiss()
        val model = model() ?: return
        if (target == null) return
        val presentation = ReadAlongPresentation(activity, target, model)
        // The display can go between the question and the answer.
        shown = if (runCatching { presentation.show() }.isSuccess) presentation else null
    }

    override fun onDisplayAdded(displayId: Int) = update()
    override fun onDisplayRemoved(displayId: Int) = update()
    override fun onDisplayChanged(displayId: Int) = update()

    companion object {
        /** The second screen's name while the read-along shows on one, for the "Show on a TV" page; null when none. */
        var connected by mutableStateOf<String?>(null)
            private set
    }
}

/** The window on the second screen: Compose, with the phone activity's lifecycle. */
private class ReadAlongPresentation(
    private val activity: ComponentActivity, display: Display, private val model: AppModel,
) : Presentation(activity, display) {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val view = ComposeView(context).apply {
            setViewTreeLifecycleOwner(activity)
            setViewTreeSavedStateRegistryOwner(activity)
            setViewTreeViewModelStoreOwner(activity)
            setContent {
                val highContrast = com.manugames.geneva.ui.rememberHighContrast()
                val colourCorrection = com.manugames.geneva.ui.rememberColourCorrection()
                val palette = remember(model.settings.theme, highContrast, colourCorrection) {
                    Palette(model.settings.theme, highContrast, markHighlights = highContrast || colourCorrection)
                }
                window?.setBackgroundDrawable(ColorDrawable(palette.background.toArgb()))
                // A room watching: the screen stays on while the chapter is read aloud.
                val host = LocalView.current
                DisposableEffect(model.listening.isPlaying) {
                    host.keepScreenOn = model.listening.isPlaying
                    onDispose { host.keepScreenOn = false }
                }
                MaterialTheme(colorScheme = palette.colorScheme()) {
                    CompositionLocalProvider(LocalPalette provides palette, LocalContentColor provides palette.text) {
                        SecondScreenReadAlong(model)
                    }
                }
            }
        }
        setContentView(view)
        // Nothing to touch on the second screen: the phone is the remote.
        window?.addFlags(WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE)
    }
}
