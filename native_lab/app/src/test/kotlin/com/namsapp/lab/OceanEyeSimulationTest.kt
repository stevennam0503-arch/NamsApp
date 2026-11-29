package com.namsapp.lab

import com.namsapp.lab.ui.ocean.DolphinReefSimulation
import com.namsapp.lab.ui.ocean.OceanEyePhase
import com.namsapp.lab.ui.ocean.OceanEyeSimulation
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class OceanEyeSimulationTest {

    @Test
    fun verletFishingLineStaysBelowBoatHullDuringIdleAndReelUp() {
        val sim = OceanEyeSimulation()
        val sceneW = 412f
        val sceneH = 231.75f
        val boxW = 412f
        val boxH = 915f
        sim.resetAll(sceneW, sceneH)

        // Trigger trash cycle immediately and simulate entire drift -> snag -> reel-up -> blink -> idle lifecycle
        assertTrue(sim.triggerTrashNow(nowMs = 0L, sceneW = sceneW, sceneH = sceneH))
        assertEquals(OceanEyePhase.TRASH_DRIFT_IN, sim.phase)

        var sawSnag = false
        var sawReelUp = false
        var sawBlink = false
        var peakBagAlpha = 0f
        var nowMs = 0L

        for (frame in 0 until 450) {
            nowMs += 42L
            sim.stepFrame(
                dtSec = 0.042f,
                nowMs = nowMs,
                sceneW = sceneW,
                sceneH = sceneH,
                boxW = boxW,
                boxH = boxH,
            )

            // Verify boat anchor & every Verlet line node is finite and strictly below hull line floor
            val anchorY = sim.boatLineAnchorY()
            assertTrue("Anchor Y must be finite", anchorY.isFinite())
            for (i in 0 until OceanEyeSimulation.LINE_NODE_COUNT) {
                val nx = sim.lineX[i]
                val ny = sim.lineY[i]
                assertTrue("Line node $i X must be finite", nx.isFinite())
                assertTrue("Line node $i Y must be finite", ny.isFinite())
                assertTrue(
                    "Line node $i Y ($ny) must never rise above boat anchor Y ($anchorY)",
                    ny >= anchorY - 0.005f,
                )
            }

            if (sim.phase == OceanEyePhase.TRASH_SNAG) sawSnag = true
            if (sim.phase == OceanEyePhase.TRASH_REEL_UP) sawReelUp = true
            if (sim.phase == OceanEyePhase.TRASH_BLINK) sawBlink = true
            if (sim.bagAlpha > peakBagAlpha) peakBagAlpha = sim.bagAlpha
            if (sawBlink && sim.phase == OceanEyePhase.IDLE) break
        }

        assertTrue("Expected TRASH_SNAG phase", sawSnag)
        assertTrue("Expected TRASH_REEL_UP phase", sawReelUp)
        assertTrue("Expected TRASH_BLINK phase", sawBlink)
        assertTrue("Expected plastic bag to become visible (peakBagAlpha=$peakBagAlpha)", peakBagAlpha > 0.7f)
        assertEquals("Should cleanly settle back to IDLE", OceanEyePhase.IDLE, sim.phase)
        assertFalse("trashActive should reset to false after cycle", sim.trashActive)
        assertEquals("Eyelid openness should recover to 1.0", 1.0f, sim.blinkOpenness, 0.02f)
    }

    @Test
    fun tapInsideIrisTriggersScatterAndBlinkRegroup() {
        val sim = OceanEyeSimulation()
        val sceneW = 412f
        val sceneH = 231.75f
        val boxW = 412f
        val boxH = 915f
        sim.resetAll(sceneW, sceneH)

        // Eye center in logical dp box coordinates
        val topDp = (boxH - sceneH) * (1f + OceanEyeSimulation.VERTICAL_ALIGN) * 0.5f
        val tapX = OceanEyeSimulation.EYE_CENTER_X * sceneW
        val tapY = topDp + OceanEyeSimulation.EYE_CENTER_Y * sceneH

        assertTrue(sim.triggerTapInBox(tapX, tapY, boxW, boxH, sceneW, sceneH, nowMs = 100L))
        assertEquals(OceanEyePhase.SCATTER_DELAY, sim.phase)
        assertTrue(sim.isScattering)

        var sawScatterBlink = false
        var nowMs = 100L
        for (frame in 0 until 200) {
            nowMs += 42L
            sim.stepFrame(0.042f, nowMs, sceneW, sceneH, boxW, boxH)
            if (sim.phase == OceanEyePhase.SCATTER_BLINK) sawScatterBlink = true
            if (sawScatterBlink && sim.phase == OceanEyePhase.IDLE) break
        }

        assertTrue("Expected SCATTER_BLINK after scatter delay", sawScatterBlink)
        assertEquals(OceanEyePhase.IDLE, sim.phase)
        assertFalse("Fish should regroup after blink", sim.isScattering)
        assertEquals(1.0f, sim.blinkOpenness, 0.02f)
    }

    @Test
    fun logicalDpCoordinatesMatchFlutterFishProportionsOnHighDpiScreens() {
        // 16:9 ocean_eye_demo.png on a 360dp-wide phone (e.g. 1080px @ 3x density):
        // width = 360dp, height = 202.5dp -> widthScale = 1.0, s = 1.002.
        // Rendered with canvas.scale(density, density), each near mackerel (256 * 0.145 = 37.1dp)
        // spans ~111 physical px at 3x density, matching Flutter 1:1!
        val sim = OceanEyeSimulation()
        val sceneWDp = 360f
        val sceneHDp = 202.5f
        val boxWDp = 360f
        val boxHDp = 800f
        sim.resetAll(sceneWDp, sceneHDp)

        val firstX0 = sim.fishPx[0]
        val firstY0 = sim.fishPy[0]
        var nowMs = 0L
        for (f in 0 until 24) {
            nowMs += 42L
            sim.stepFrame(0.042f, nowMs, sceneWDp, sceneHDp, boxWDp, boxHDp)
        }

        // Verify fish orbit smoothly clockwise around swirl center and match exact Flutter scale range
        val moved = abs(sim.fishPx[0] - firstX0) + abs(sim.fishPy[0] - firstY0)
        assertTrue("Swirling mackerel school must actively orbit during idle playback (moved=$moved)", moved > 1.5f)
        var maxNearScale = 0f
        var minScale = Float.MAX_VALUE
        for (i in 0 until sim.fishCount) {
            val sc = sim.fishScale[i]
            if (sc > maxNearScale) maxNearScale = sc
            if (sc < minScale) minScale = sc
        }
        assertTrue("Minimum fish scale should match Flutter [0.070..0.156] (got $minScale)", minScale in 0.068f..0.085f)
        assertTrue("Near fish scale should match Flutter [0.13..0.16] (got $maxNearScale)", maxNearScale in 0.130f..0.165f)
    }

    @Test
    fun dolphinReefSimulationAnimatesFishDolphinAndCrestCleanly() {
        val reef = DolphinReefSimulation()
        assertEquals(18, reef.fishes.size)
        assertEquals(20, reef.bubbles.size)

        val startX = reef.dolphinNormX
        val startCrestX = reef.crestNormX
        val startFish0X = reef.fishes[0].x
        reef.triggerDolphinSurge(gentle = false)
        assertTrue("Dolphin surge should produce wake bubbles", reef.wakeBubbles.isNotEmpty())

        reef.addRipple(0.5, 0.45, strong = true)
        reef.scatterFishAround(0.5, 0.45)

        for (i in 0 until 60) {
            reef.step(0.041, hasDolphin = true)
        }

        assertTrue(reef.dolphinNormX.isFinite() && reef.dolphinNormY.isFinite())
        assertTrue(reef.crestNormX.isFinite() && reef.crestNormY.isFinite())
        assertTrue("Dolphin should advance along infinity loop", abs(reef.dolphinNormX - startX) > 0.02)
        assertTrue("Song crest should smoothly glide with dolphin", abs(reef.crestNormX - startCrestX) > 0.005)
        assertTrue("Reef tropical fish should continuously swim", abs(reef.fishes[0].x - startFish0X) > 0.02)
        assertEquals(1.0, reef.reveal, 0.01)
        assertTrue("Water ripples must expire within 1.15s when stepping", reef.ripples.isEmpty())
    }

    @Test
    fun belowEyeBubblesRiseContinuouslyDuringPlayback() {
        val sim = OceanEyeSimulation()
        val sceneW = 412f
        val sceneH = 231.75f
        val boxW = 412f
        val boxH = 915f
        sim.resetAll(sceneW, sceneH)
        sim.ensureBubblesInitialized(boxW, boxH)

        var nowMs = 0L
        sim.stepFrame(0.042f, nowMs, sceneW, sceneH, boxW, boxH)
        val initialY = FloatArray(sim.bubbleCount) { sim.bubPy[it] }

        for (frame in 0 until 36) {
            nowMs += 42L
            sim.stepFrame(0.042f, nowMs, sceneW, sceneH, boxW, boxH)
        }

        var movedCount = 0
        for (i in 0 until sim.bubbleCount) {
            if (abs(sim.bubPy[i] - initialY[i]) > 2f) movedCount++
        }
        assertTrue("All below-eye bubbles must rise during idle animation (moved=$movedCount)", movedCount == sim.bubbleCount)
    }
}
