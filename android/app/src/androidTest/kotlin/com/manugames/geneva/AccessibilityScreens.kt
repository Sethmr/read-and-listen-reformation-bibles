package com.manugames.geneva

import android.content.Intent
import androidx.activity.ComponentActivity
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.AndroidComposeTestRule
import androidx.compose.ui.test.junit4.accessibility.enableAccessibilityChecks
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.tryPerformAccessibilityChecks
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.rules.ActivityScenarioRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/**
 * The app's screens as TalkBack and Google's Accessibility Test Framework see them
 * (docs/ACCESSIBILITY-ANDROID.md): each test opens one screen through the debug launch extras,
 * checks what matters on it for a screen reader, and runs ATF's checks (labels, touch targets
 * of 48 dp, contrast of what is drawn, duplicate names, traversal) on everything shown. Run on an
 * emulator: `./gradlew :app:connectedGenevaDebugAndroidTest`.
 */
private fun <A : ComponentActivity> rule(activity: Class<A>, vararg extras: Pair<String, Any>): AndroidComposeTestRule<ActivityScenarioRule<A>, A> {
    val intent = Intent(ApplicationProvider.getApplicationContext(), activity).putExtra("nofirstrun", true)
    for ((key, value) in extras) when (value) {
        is String -> intent.putExtra(key, value)
        is Boolean -> intent.putExtra(key, value)
    }
    val scenario = ActivityScenarioRule<A>(intent)
    return AndroidComposeTestRule(scenario) { r -> var found: A? = null; r.scenario.onActivity { found = it }; found!! }
}

private fun AndroidComposeTestRule<*, *>.checked() {
    enableAccessibilityChecks()
    waitForIdle()
    onRoot().tryPerformAccessibilityChecks()
}

private fun hasCustomAction(label: String) = SemanticsMatcher("has the action \"$label\"") { node ->
    node.config.getOrNull(SemanticsActions.CustomActions)?.any { it.label == label } == true
}

private fun string(id: Int, vararg args: Any): String = ApplicationProvider.getApplicationContext<android.content.Context>().getString(id, *args)

@RunWith(AndroidJUnit4::class)
class ReaderAccessibilityTest {
    @get:Rule val compose = rule(MainActivity::class.java, "go" to "John.3.16", "chrome" to true)

    @Test fun eachVerseIsANodeWithItsActions() {
        compose.waitForIdle()
        // A verse reads its number, then its text; it carries its actions.
        val verse = compose.onAllNodes(SemanticsMatcher("John 3:16") { node ->
            node.config.getOrNull(SemanticsProperties.ContentDescription)?.firstOrNull()?.startsWith("Verse 16. For God so loved") == true
        })
        verse.assertCountEquals(1)
        verse.onFirst().assert(hasCustomAction(string(R.string.listen_from_here)))
            .assert(hasCustomAction(string(R.string.add_bookmark)))
            .assert(hasCustomAction(string(R.string.copy)))
            .assert(hasCustomAction(string(R.string.share)))
        // The top bar names the chapter and offers Listen. (Without TalkBack the controls hide
        // once the page settles; with it they stay, so show them here.)
        // The player closed (another test may have left it open), so the top bar offers Listen.
        compose.activity.runOnUiThread {
            (compose.activity.application as GenevaApp).model?.let { it.listening.stop(); it.chromeVisible = true }
        }
        compose.waitForIdle()
        val labels = compose.onAllNodes(SemanticsMatcher("any") { true }).fetchSemanticsNodes()
            .mapNotNull { it.config.getOrNull(SemanticsProperties.ContentDescription)?.joinToString("|") }
        assertTrue("Listen not among: ${labels.filter { !it.startsWith("Verse") }}", labels.any { it.split("|").contains(string(R.string.listen)) })
        compose.checked()
    }

    @Test fun theChapterHeadingIsAHeading() {
        compose.activity.runOnUiThread { (compose.activity.application as GenevaApp).model?.go(com.manugames.geneva.core.VerseRef("JHN", 3, 1)) }
        compose.waitForIdle()
        assertTrue(compose.onAllNodes(isHeading()).fetchSemanticsNodes().isNotEmpty())
    }
}

@RunWith(AndroidJUnit4::class)
class PlayerAccessibilityTest {
    @get:Rule val compose = rule(MainActivity::class.java, "listen" to "John.3.1", "paused" to true)

    @Test fun thePlayerIsOneAdjustableControl() {
        compose.waitForIdle()
        val player = compose.onNode(hasContentDescription(string(R.string.player)))
        player.assert(SemanticsMatcher.keyIsDefined(SemanticsProperties.ProgressBarRangeInfo))
            .assert(SemanticsMatcher.keyIsDefined(SemanticsActions.SetProgress))
            .assert(hasCustomAction(string(R.string.next_chapter)))
            .assert(hasCustomAction(string(R.string.close_player)))
        compose.checked()
    }
}

@RunWith(AndroidJUnit4::class)
class VerseSheetAccessibilityTest {
    @get:Rule val compose = rule(MainActivity::class.java, "select" to "John.3.16")

    @Test fun theVerseSheetPassesTheChecks() = compose.checked()
}

@RunWith(AndroidJUnit4::class)
class BooksAccessibilityTest {
    @get:Rule val compose = rule(MainActivity::class.java, "sheet" to "library")

    @Test fun theBooksSheetPassesTheChecks() = compose.checked()
}

@RunWith(AndroidJUnit4::class)
class SearchAccessibilityTest {
    @get:Rule val compose = rule(MainActivity::class.java, "sheet" to "search")

    @Test fun theSearchSheetPassesTheChecks() = compose.checked()
}

@RunWith(AndroidJUnit4::class)
class SavedAccessibilityTest {
    @get:Rule val compose = rule(MainActivity::class.java, "sheet" to "saved", "bookmark" to "John.3.16", "highlight" to "yellow:Psalm 23:1")

    @Test fun theSavedSheetPassesTheChecks() = compose.checked()
}

@RunWith(AndroidJUnit4::class)
class PlansAccessibilityTest {
    @get:Rule val compose = rule(MainActivity::class.java, "sheet" to "plans")

    @Test fun thePlansSheetPassesTheChecks() = compose.checked()
}

@RunWith(AndroidJUnit4::class)
class SettingsAccessibilityTest {
    @get:Rule val compose = rule(MainActivity::class.java, "sheet" to "settings")

    @Before fun open() = compose.waitForIdle()

    @Test fun readingSettingsPassTheChecks() {
        assertTrue(compose.onAllNodes(hasText(string(R.string.announce_chapters))).fetchSemanticsNodes().isNotEmpty())
        compose.checked()
    }

    @Test fun theStudyReminderPagePassesTheChecks() {
        compose.onAllNodesWithText(string(R.string.study_reminder)).onFirst().performClick()
        compose.checked()
    }

    @Test fun theVerseNotificationsPagePassesTheChecks() {
        compose.onAllNodesWithText(string(R.string.scripture)).onFirst().performClick()
        compose.checked()
    }

    @Test fun theShowOnATvPagePassesTheChecks() {
        compose.onAllNodesWithText(string(R.string.show_on_tv)).onFirst().performClick()
        compose.checked()
    }
}

@RunWith(AndroidJUnit4::class)
class TvAccessibilityTest {
    @get:Rule val compose = rule(TvActivity::class.java, "go" to "Psalm.23")

    @Test fun theReadAlongPassesTheChecks() {
        assertTrue(compose.onAllNodes(isHeading()).fetchSemanticsNodes().isNotEmpty())
        compose.checked()
    }

    @Test fun theBookPickerPassesTheChecks() {
        compose.onAllNodesWithText(string(R.string.books)).onFirst().performClick()
        compose.checked()
    }
}
