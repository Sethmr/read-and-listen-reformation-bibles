package com.manugames.geneva

import com.manugames.geneva.ui.reader.ReaderGeometry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The spread on a foldable: the gutter follows a separating hinge (Jetpack WindowManager). */
class FoldGeometryTests {
    private val dp = 2.625f
    private fun make(width: Float, hinge: ClosedFloatingPointRange<Float>? = null, em: Float = 14 * dp) =
        ReaderGeometry.make(width, 2200f, 0f, 0f, 0f, 0f, em, 18 * dp, dp, hinge)

    @Test fun withoutAHingeTheGutterIsOnTheCentreLine() {
        val g = make(2208f)
        assertTrue(g.isSpread)
        assertEquals(1104f, g.gutter!!.center.x, 0.5f)
    }

    @Test fun aSeparatingHingeCarriesTheGutterAndNoTextCrossesIt() {
        // A hinge a little right of the centre, 30 px wide (a fold half open, or one hiding pixels).
        val hinge = 1150f..1180f
        val g = make(2208f, hinge)
        assertTrue(g.isSpread)
        assertTrue(g.textFrames[0].right <= hinge.start)
        assertTrue(g.textFrames[1].left >= hinge.endInclusive)
        assertEquals(1165f, g.gutter!!.center.x, 0.5f)
        assertEquals(g.textFrames[0].width, g.textFrames[1].width, 0.5f)
    }

    @Test fun aHingeOnANarrowerWindowStillMakesTwoPagesWhenEachSideHoldsOne() {
        // Narrower than the 600 dp a spread needs on a flat screen, but each side holds a page.
        val width = 590 * dp
        assertFalse(make(width, em = 10 * dp).isSpread)
        assertTrue(make(width, (width / 2 - 2)..(width / 2 + 2), em = 10 * dp).isSpread)
    }

    @Test fun aHingeTooCloseToAnEdgeForTwoPagesLeavesOnePage() {
        assertFalse(make(1200f, 300f..310f).isSpread)
    }
}
