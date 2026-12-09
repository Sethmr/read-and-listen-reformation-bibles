package com.manugames.geneva

import android.content.Context
import android.content.Intent
import android.graphics.drawable.ColorDrawable
import android.os.Bundle
import android.view.accessibility.AccessibilityManager
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.key
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.FontChoice
import com.manugames.geneva.core.HighlightColor
import com.manugames.geneva.core.Theme
import com.manugames.geneva.core.VerseLayout
import com.manugames.geneva.core.VerseRef
import com.manugames.geneva.ui.ChromeOverlay
import com.manugames.geneva.ui.LibrarySheet
import com.manugames.geneva.ui.LocalPalette
import com.manugames.geneva.ui.MissingDataScreen
import com.manugames.geneva.ui.NoteEditorSheet
import com.manugames.geneva.ui.Palette
import com.manugames.geneva.ui.PlayerBar
import com.manugames.geneva.ui.PlansSheet
import com.manugames.geneva.ui.Route
import com.manugames.geneva.ui.SavedSheet
import com.manugames.geneva.ui.SearchSheet
import com.manugames.geneva.ui.SettingsSheet
import com.manugames.geneva.ui.VerseSheet
import com.manugames.geneva.ui.reader.ReaderHandle
import com.manugames.geneva.ui.str
import com.manugames.geneva.ui.reader.ReaderScreen

class MainActivity : ComponentActivity() {
    private val app: GenevaApp get() = application as GenevaApp

    /** A plan to show, from a tapped reminder; Root opens it and clears it. */
    private val openPlan = mutableStateOf<String?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        val clear = android.graphics.Color.TRANSPARENT
        enableEdgeToEdge(SystemBarStyle.dark(clear), SystemBarStyle.dark(clear))
        super.onCreate(savedInstanceState)
        val model = app.model
        val preferences = getSharedPreferences("geneva", Context.MODE_PRIVATE)
        // The first launch opens with the controls showing and a line that says how to hide them.
        if (savedInstanceState == null && model != null && !preferences.getBoolean(FIRST_RUN_DONE, false)) model.chromeVisible = true
        val debugRoute = if (BuildConfig.DEBUG && savedInstanceState == null && model != null) debugLaunch(model, preferences) else null
        val debugPlan = if (BuildConfig.DEBUG) intent?.extras?.getString("openplan") else null
        // A tapped reading-plan reminder opens its plan (PlanReminders.kt).
        if (savedInstanceState == null) openPlan.value = intent?.getStringExtra(PlanReminders.EXTRA_PLAN) ?: debugPlan
        setContent {
            if (model == null) {
                MissingDataScreen()
            } else {
                Root(
                    model, debugRoute, openPlan = openPlan,
                    firstRunPending = { !preferences.getBoolean(FIRST_RUN_DONE, false) },
                    finishFirstRun = { preferences.edit().putBoolean(FIRST_RUN_DONE, true).apply() },
                )
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra(PlanReminders.EXTRA_PLAN)?.let { openPlan.value = it }
    }

    override fun onStart() {
        super.onStart()
        app.engine?.setOnScreen(true)
        PlanReminders.appInFront = true
    }

    override fun onStop() {
        super.onStop()
        PlanReminders.appInFront = false
        app.engine?.setOnScreen(false)
        app.model?.saveNow()
    }

    /**
     * Debug builds only: puts the app in a known state from launch extras, for tests and
     * screenshots. `adb shell am start -n com.manugames.geneva/.MainActivity --es go "John 3:16"`.
     */
    private fun debugLaunch(model: AppModel, preferences: android.content.SharedPreferences): Route? {
        val extras = intent?.extras ?: return null
        if (extras.getBoolean("nofirstrun")) {
            preferences.edit().putBoolean(FIRST_RUN_DONE, true).apply()
            model.chromeVisible = false
        }
        extras.getString("theme")?.let { name -> Theme.entries.firstOrNull { it.name == name }?.let { v -> model.updateSettings { it.copy(theme = v) } } }
        extras.getString("font")?.let { name -> FontChoice.entries.firstOrNull { it.name == name }?.let { v -> model.updateSettings { it.copy(font = v) } } }
        extras.getString("layout")?.let { name -> VerseLayout.entries.firstOrNull { it.name == name }?.let { v -> model.updateSettings { it.copy(verseLayout = v) } } }
        if (extras.containsKey("size")) model.updateSettings { it.withFontSize(extras.getInt("size").toFloat()) }
        if (extras.containsKey("justified")) model.updateSettings { it.copy(justified = extras.getBoolean("justified")) }
        extras.getString("go")?.let { text -> model.parser.parse(text)?.let { model.go(it) } }
        // "yellow:John 3:16;green:John 3:17"
        extras.getString("highlight")?.split(';')?.forEach { entry ->
            val color = HighlightColor.entries.firstOrNull { it.name == entry.substringBefore(':') } ?: return@forEach
            model.parser.parse(entry.substringAfter(':'))?.let { model.highlight(it.target, color) }
        }
        extras.getString("bookmark")?.split(';')?.forEach { entry ->
            model.parser.parse(entry)?.let { if (!model.isBookmarked(it.target)) model.toggleBookmark(it.target) }
        }
        // "John 3:16=A note"
        extras.getString("note")?.let { entry ->
            model.parser.parse(entry.substringBefore('='))?.let { model.setNote(entry.substringAfter('='), it.target) }
        }
        extras.getString("listen")?.let { text -> model.parser.parse(text)?.let { model.listening.start(it.target) } }
        if (extras.getBoolean("paused")) model.listening.pause()
        extras.getString("select")?.let { text -> model.parser.parse(text)?.let { model.selection = it.target } }
        if (extras.containsKey("chrome")) model.chromeVisible = extras.getBoolean("chrome")
        // "mcheyne|343": follow a plan from that day; "tickdays" ticks its first days by hand.
        extras.getString("startplan")?.let { raw ->
            val plan = model.readingPlan(raw.substringBefore('|')) ?: return@let
            model.startPlan(plan, raw.substringAfter('|', "1").toIntOrNull() ?: 1)
            val status = model.planStatus(plan) ?: return@let
            status.runOrder.take(extras.getInt("tickdays", 0)).forEach { model.setPlanDay(true, plan, it) }
        }
        // "mcheyne|07:30": that plan's daily reminder at that time, without the permission
        // question (grant it first: adb shell pm grant <package> android.permission.POST_NOTIFICATIONS).
        extras.getString("reminder")?.let { raw ->
            val (id, time) = raw.split('|').takeIf { it.size == 2 } ?: return@let
            val (hour, minute) = time.split(':').mapNotNull { it.toIntOrNull() }.takeIf { it.size == 2 } ?: return@let
            PlanReminders.set(this, id, hour * 60 + minute)
        }
        return extras.getString("sheet")?.let { name -> Route.entries.firstOrNull { it.name.equals(name, ignoreCase = true) } }
    }

    private companion object {
        const val FIRST_RUN_DONE = "firstRunDone"
    }
}

/** True while a screen reader that explores by touch (TalkBack) is on. */
@Composable
private fun rememberTouchExploration(): Boolean {
    val context = LocalContext.current
    val manager = remember { context.getSystemService(Context.ACCESSIBILITY_SERVICE) as? AccessibilityManager }
    var on by remember { mutableStateOf(manager?.isTouchExplorationEnabled == true) }
    DisposableEffect(manager) {
        val listener = AccessibilityManager.TouchExplorationStateChangeListener { on = it }
        manager?.addTouchExplorationStateChangeListener(listener)
        onDispose { manager?.removeTouchExplorationStateChangeListener(listener) }
    }
    return on
}

@Composable
private fun Root(
    model: AppModel, initialRoute: Route?, firstRunPending: () -> Boolean, finishFirstRun: () -> Unit,
    openPlan: MutableState<String?> = mutableStateOf(null),
) {
    val palette = remember(model.settings.theme) { Palette(model.settings.theme) }
    val handle = remember { ReaderHandle() }
    var route by rememberSaveable { mutableStateOf(initialRoute) }
    var noteEditing by remember { mutableStateOf<VerseRef?>(null) }
    var planToOpen by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(openPlan.value) {
        val id = openPlan.value ?: return@LaunchedEffect
        planToOpen = id
        route = Route.Plans
        openPlan.value = null
    }
    var firstRun by remember { mutableStateOf(firstRunPending()) }
    val assistive = rememberTouchExploration()
    val selection = model.selection
    val sheetOpen = route != null || noteEditing != null || selection != null

    // With a screen reader on, the controls stay: there is no "tap the middle of the page".
    LaunchedEffect(assistive, model.chromeVisible) {
        if (assistive && !model.chromeVisible) model.chromeVisible = true
    }
    LaunchedEffect(model.chromeVisible) {
        if (!model.chromeVisible && firstRun) {
            firstRun = false
            finishFirstRun()
        }
    }

    // The status bar shows with the controls and hides with them; its icons follow the theme.
    val view = LocalView.current
    val activity = LocalContext.current as? ComponentActivity
    val showBars = model.chromeVisible || sheetOpen
    LaunchedEffect(showBars, palette, activity) {
        val window = activity?.window ?: return@LaunchedEffect
        window.setBackgroundDrawable(ColorDrawable(palette.background.toArgb()))
        val controller = WindowCompat.getInsetsController(window, view)
        controller.isAppearanceLightStatusBars = !palette.isDark
        controller.isAppearanceLightNavigationBars = !palette.isDark
        controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        if (showBars) controller.show(WindowInsetsCompat.Type.statusBars()) else controller.hide(WindowInsetsCompat.Type.statusBars())
    }
    DisposableEffect(model.settings.keepScreenOn) {
        view.keepScreenOn = model.settings.keepScreenOn
        onDispose { view.keepScreenOn = false }
    }

    fun openMyNote(ref: VerseRef) {
        model.selection = null
        noteEditing = ref
    }

    MaterialTheme(colorScheme = palette.colorScheme()) {
        CompositionLocalProvider(LocalPalette provides palette, LocalContentColor provides palette.text) {
            Box(Modifier.fillMaxSize()) {
                ReaderScreen(
                    model, handle,
                    chromeTop = if (assistive) 64.dp else 0.dp, chromeBottom = if (assistive) 64.dp else 0.dp,
                )
                AnimatedVisibility(
                    visible = model.listening.isActive, modifier = Modifier.align(Alignment.BottomCenter),
                    enter = slideInVertically { it } + fadeIn(), exit = slideOutVertically { it } + fadeOut(),
                ) {
                    PlayerBar(model, ::openMyNote)
                }
                AnimatedVisibility(visible = model.chromeVisible, enter = fadeIn(), exit = fadeOut()) {
                    ChromeOverlay(model, handle, hint = if (firstRun && !assistive) str(R.string.first_run_hint) else null) { route = it }
                }
                val editing = noteEditing
                when {
                    editing != null -> NoteEditorSheet(model, editing) { noteEditing = null }
                    selection != null -> VerseSheet(model, selection, { model.selection = null }, ::openMyNote)
                    route == Route.Library -> LibrarySheet(model) { route = null }
                    route == Route.Search -> SearchSheet(model) { route = null }
                    route == Route.Saved -> SavedSheet(model, { route = null }, ::openMyNote)
                    route == Route.Settings -> SettingsSheet(model) { route = null }
                    route == Route.Plans -> key(planToOpen) { PlansSheet(model, { route = null }, initialPlan = planToOpen) }
                }
            }
        }
    }
}
