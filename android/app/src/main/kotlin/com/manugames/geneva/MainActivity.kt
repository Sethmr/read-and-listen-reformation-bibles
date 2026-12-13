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
import androidx.compose.runtime.MutableIntState
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.key
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import com.manugames.geneva.core.ChapterRef
import com.manugames.geneva.ui.announce
import androidx.compose.ui.semantics.traversalIndex
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.isTraversalGroup
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.manugames.geneva.core.AppLink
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
import com.manugames.geneva.ui.NarrationSheet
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
    /** The read-along on a TV or monitor joined to the phone (SecondScreen.kt). */
    private val secondScreen by lazy { SecondScreen(this) { app.model } }

    /** A plan to show, from a tapped reminder; Root opens it and clears it. */
    private val openPlan = mutableStateOf<String?>(null)

    /** Bumped when a link moved the reader or started listening: Root closes whatever covers the page. */
    private val revealToken = mutableIntStateOf(0)

    /** Bumped when a link asked for the list of plans with none named. */
    private val plansToken = mutableIntStateOf(0)

    /** A debug launch set up by extras (tests, screenshots) is not a reader's visit: it counts
     *  nothing towards the rating prompt and never asks on its own (as iOS's `-geneva…` launches). */
    private var scripted = false

    override fun onCreate(savedInstanceState: Bundle?) {
        val clear = android.graphics.Color.TRANSPARENT
        enableEdgeToEdge(SystemBarStyle.dark(clear), SystemBarStyle.dark(clear))
        super.onCreate(savedInstanceState)
        val model = app.model
        val preferences = getSharedPreferences("geneva", Context.MODE_PRIVATE)
        // The first launch opens with the controls showing and a line that says how to hide them.
        if (savedInstanceState == null && model != null && !preferences.getBoolean(FIRST_RUN_DONE, false)) model.chromeVisible = true
        scripted = BuildConfig.DEBUG && intent?.action != Intent.ACTION_VIEW && intent?.extras?.isEmpty == false
        val debugRoute = if (BuildConfig.DEBUG && savedInstanceState == null && model != null) debugLaunch(model, preferences) else null
        val debugPlan = if (BuildConfig.DEBUG) intent?.extras?.getString("openplan") else null
        // A tapped reading-plan reminder opens its plan (PlanReminders.kt).
        if (savedInstanceState == null) openPlan.value = intent?.getStringExtra(PlanReminders.EXTRA_PLAN) ?: debugPlan
        // A widget, an app shortcut or another app opened a link (`AppLink`).
        if (savedInstanceState == null && model != null) handleLink(intent, model)
        // A tapped study reminder opens the reader at today's plan reading or at its place.
        if (savedInstanceState == null && model != null) handleStudy(intent, model)
        setContent {
            if (model == null) {
                MissingDataScreen()
            } else {
                Root(
                    model, debugRoute, openPlan = openPlan, revealToken = revealToken, plansToken = plansToken,
                    firstRunPending = { !preferences.getBoolean(FIRST_RUN_DONE, false) },
                    asksForRating = !scripted,
                    finishFirstRun = { preferences.edit().putBoolean(FIRST_RUN_DONE, true).apply() },
                )
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra(PlanReminders.EXTRA_PLAN)?.let { openPlan.value = it }
        app.model?.let {
            handleLink(intent, it)
            handleStudy(intent, it)
        }
    }

    /** The study reminder's notice (StudyReminders.kt): the reading it named, or the page being read. */
    private fun handleStudy(intent: Intent?, model: AppModel) {
        if (intent?.getBooleanExtra(StudyReminders.EXTRA_STUDY, false) != true) return
        model.todaysReading?.let { model.go(it.second) }
        revealToken.intValue++
    }

    /**
     * Carries out a link (`AppLink`; the scheme is the application id). Listening that cannot
     * start opens the reader at the verse instead; the player bar says why once a session is open.
     */
    private fun handleLink(intent: Intent?, model: AppModel) {
        if (intent?.action != Intent.ACTION_VIEW) return
        val link = intent.dataString?.let { AppLink.parse(it, packageName) } ?: return
        when (link) {
            is AppLink.Read -> {
                model.go(link.ref)
                revealToken.intValue++
            }
            is AppLink.Listen -> {
                if (!model.listenFromLink(link.ref)) link.ref?.let { model.go(it) }
                revealToken.intValue++
            }
            is AppLink.Plan -> openPlan.value = link.id
            AppLink.Today -> {
                val today = model.todaysReading
                if (today != null) {
                    model.go(today.second)
                    revealToken.intValue++
                } else {
                    plansToken.intValue++
                }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        app.engine?.setOnScreen(true)
        PlanReminders.appInFront = true
        if (!scripted) app.model?.appCameToFront()
        // Play may have finished a pack while the app was away.
        app.model?.narration?.refresh(askIfUndecided = false)
        secondScreen.start()
    }

    override fun onStop() {
        super.onStop()
        secondScreen.stop()
        PlanReminders.appInFront = false
        app.engine?.setOnScreen(false)
        if (!scripted) app.model?.appWentAway()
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
            model.narration.offerShown = false
        }
        // "download": the narration card's Download, from the page being read; "decline": Not now.
        when (extras.getString("narration")) {
            "download" -> { model.narration.download(model.position.book); model.narration.offerShown = false }
            "decline" -> { model.narration.decline(); model.narration.offerShown = false }
            "offer" -> model.narration.offer()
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
        // "20:30|1234567": the study reminder at that time on those days (1 = Monday), without the
        // permission question (grant it first, as above). "firereminder" shows it now, by its rules.
        extras.getString("studyreminder")?.let { raw ->
            val (time, days) = raw.split('|').takeIf { it.size == 2 } ?: return@let
            val (hour, minute) = time.split(':').mapNotNull { it.toIntOrNull() }.takeIf { it.size == 2 } ?: return@let
            val chosen = days.mapNotNull { it.digitToIntOrNull()?.takeIf { d -> d in 1..7 }?.let { d -> java.time.DayOfWeek.of(d) } }.toSet()
            StudyReminders.set(this, com.manugames.geneva.core.StudyReminderSettings(hour * 60 + minute, chosen))
        }
        // "curated|daily|08:30", "curated|weekdays|08:30|135" or "anywhere|interval|180|08:00|21:00":
        // scripture notifications on, without the permission question; "firescripture" shows one now.
        extras.getString("scripture")?.split('|')?.let { p ->
            fun minutes(t: String) = t.split(':').let { it[0].toInt() * 60 + it[1].toInt() }
            val base = com.manugames.geneva.core.ScriptureSettings(
                source = com.manugames.geneva.core.ScriptureSource.valueOf(p[0]),
                cadence = com.manugames.geneva.core.ScriptureCadence.valueOf(p[1]),
            )
            ScriptureNotifications.set(this, if (base.cadence == com.manugames.geneva.core.ScriptureCadence.interval) {
                base.copy(interval = p[2].toInt(), from = minutes(p[3]), until = minutes(p[4]))
            } else {
                base.copy(minutes = minutes(p[2]), days = p.getOrNull(3)?.mapNotNull { it.digitToIntOrNull()?.takeIf { d -> d in 1..7 }?.let { d -> java.time.DayOfWeek.of(d) } }?.toSet()?.ifEmpty { null } ?: base.days)
            })
        }
        if (extras.getBoolean("firescripture")) {
            val context = applicationContext
            ScriptureNotifications.worker.execute { ScriptureNotifications.deliver(context, force = true) }
        }
        when (extras.getString("firereminder")) {
            "study" -> StudyReminders.remind(this, force = true)
            else -> extras.getString("firereminder")?.let { PlanReminders.remind(this, it) }
        }
        // Android Auto's lists, browsed and played through a real MediaBrowser (audio/AutoCheck.kt).
        if (extras.getBoolean("autocheck")) com.manugames.geneva.audio.AutoCheck.run(this, extras.getString("autoplay") ?: "chapter/PSA/23")
        return extras.getString("sheet")?.let { name -> Route.entries.firstOrNull { it.name.equals(name, ignoreCase = true) } }
    }

    private companion object {
        const val FIRST_RUN_DONE = "firstRunDone"
    }
}

/** From the calm moment to the store's card, so the turned page is at rest and read first. */
private const val RATING_SETTLE_MS = 1_200L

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
    revealToken: MutableIntState = mutableIntStateOf(0),
    plansToken: MutableIntState = mutableIntStateOf(0),
    asksForRating: Boolean = false,
) {
    val highContrast = com.manugames.geneva.ui.rememberHighContrast()
    val colourCorrection = com.manugames.geneva.ui.rememberColourCorrection()
    val palette = remember(model.settings.theme, highContrast, colourCorrection) {
        Palette(model.settings.theme, highContrast, markHighlights = highContrast || colourCorrection)
    }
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
    // A link moved the reader or started listening: the page is what the reader sees.
    LaunchedEffect(revealToken.intValue) {
        if (revealToken.intValue == 0) return@LaunchedEffect
        route = null
        noteEditing = null
        model.selection = null
    }
    LaunchedEffect(plansToken.intValue) {
        if (plansToken.intValue == 0) return@LaunchedEffect
        noteEditing = null
        model.selection = null
        planToOpen = null
        route = Route.Plans
    }
    var firstRun by remember { mutableStateOf(firstRunPending()) }
    val assistive = rememberTouchExploration()
    val selection = model.selection
    val sheetOpen = route != null || noteEditing != null || selection != null || model.narration.offerShown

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

    // Asking for a rating (docs/SPEC.md, "Asking for a rating"): at the model's calm moments,
    // 1.2 seconds later, only if nothing has come over the page meanwhile and the app is in front.
    val host = LocalContext.current as? ComponentActivity
    val calm = !sheetOpen && !firstRun
    // A moment is used once: if the screen is not calm, or something comes over the page while
    // waiting, the app does nothing and tries at the next moment.
    var handledMoment by remember { mutableIntStateOf(model.ratingMoment) }
    LaunchedEffect(model.ratingMoment, calm) {
        val moment = model.ratingMoment
        if (moment == handledMoment) return@LaunchedEffect
        if (!asksForRating || !StoreReview.available || !calm) {
            handledMoment = moment
            return@LaunchedEffect
        }
        kotlinx.coroutines.delay(RATING_SETTLE_MS)
        handledMoment = moment
        val activity = host ?: return@LaunchedEffect
        if (!activity.lifecycle.currentState.isAtLeast(androidx.lifecycle.Lifecycle.State.RESUMED) || !model.canAskForRatingNow) return@LaunchedEffect
        StoreReview.ask(activity) {}
        model.ratingWasAsked()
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

    // TalkBack never talks over the voice: nothing for a word, a verse or a page the voice turns.
    // The one announcement is a new chapter the voice reaches, after what TalkBack is saying.
    val heard = model.listening.currentVerse?.chapterRef
    val lastHeard = remember { arrayOfNulls<ChapterRef>(1) }
    LaunchedEffect(heard) {
        val before = lastHeard[0]
        lastHeard[0] = heard
        if (assistive && heard != null && before != null && heard != before && model.listening.isActive && model.settings.announceChapters) {
            announce(view, model.format(heard))
        }
    }

    MaterialTheme(colorScheme = palette.colorScheme()) {
        CompositionLocalProvider(LocalPalette provides palette, LocalContentColor provides palette.text) {
            // TalkBack's order: the top bar first (Back, the chapter, then Listen: two swipes and a
            // double tap from launch), then the page's verses, then the player. While a sheet is
            // open, all of it is hidden from TalkBack, Switch Access and Voice Access, so they stay
            // on the sheet (docs/ACCESSIBILITY-ANDROID.md).
            Box(Modifier.fillMaxSize().semantics { isTraversalGroup = true }) {
                Box(Modifier.fillMaxSize().semantics { isTraversalGroup = true; if (sheetOpen) hideFromAccessibility() }) {
                    ReaderScreen(
                        model, handle,
                        chromeTop = if (assistive) 64.dp else 0.dp, chromeBottom = if (assistive) 64.dp else 0.dp,
                        openMyNote = ::openMyNote,
                        announcePages = assistive,
                    )
                    AnimatedVisibility(
                        visible = model.listening.isActive,
                        modifier = Modifier.align(Alignment.BottomCenter).semantics { traversalIndex = 1f },
                        enter = slideInVertically { it } + fadeIn(), exit = slideOutVertically { it } + fadeOut(),
                    ) {
                        PlayerBar(model, ::openMyNote)
                    }
                    AnimatedVisibility(
                        visible = model.chromeVisible, enter = fadeIn(), exit = fadeOut(),
                        modifier = Modifier.semantics { traversalIndex = -1f },
                    ) {
                        ChromeOverlay(model, handle, hint = if (firstRun && !assistive) str(R.string.first_run_hint) else null) { route = it }
                    }
                }
                val editing = noteEditing
                when {
                    editing != null -> NoteEditorSheet(model, editing) { noteEditing = null }
                    model.narration.offerShown -> NarrationSheet(model) { model.narration.offerShown = false }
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
