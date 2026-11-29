package com.namsapp.lab

import com.namsapp.lab.ui.ocean.FramePaceScheduler
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.ceil

class FramePaceSchedulerTest {

    private fun simulateDisplay(displayHz: Int, targetFps: Int, durationSec: Double): Pair<Int, Int> {
        val pacer = FramePaceScheduler(targetFps = targetFps)
        val vsyncNanos = 1_000_000_000L / displayHz
        val endNanos = (durationSec * 1_000_000_000.0).toLong()

        var wakeups = 0
        var steps = 0
        var t = 0L
        while (t < endNanos) {
            wakeups++
            val decision = pacer.onFrame(frameTimeNanos = t, nowNanos = t)
            if (decision.shouldStep) {
                steps++
                assertTrue("stepDtSec must stay positive & bounded", decision.stepDtSec in 0.001f..0.08f)
            }
            // Simulate Android Choreographer.postFrameCallbackDelayed snapping to next VSync >= t + delayMs
            val earliestNext = t + decision.nextDelayMs * 1_000_000L
            val nextVsyncIdx = ceil(earliestNext.toDouble() / vsyncNanos.toDouble()).toLong()
            t = nextVsyncIdx * vsyncNanos
        }
        return wakeups to steps
    }

    @Test
    fun paces24fpsOn120HzWithout120HzWakeups() {
        val (wakeups, steps) = simulateDisplay(displayHz = 120, targetFps = 24, durationSec = 5.0)
        // 5 seconds @ 24fps = 120 steps; wakeups should be ~121 (NOT 600!)
        assertTrue("Expected ~120 steps in 5s at 24fps, got $steps", steps in 118..122)
        assertTrue("Wakeups ($wakeups) must drop ~80% vs 600 VSyncs on 120Hz", wakeups <= 130)
    }

    @Test
    fun paces24fpsOn60HzWithPhaseLockedPulldown() {
        val (wakeups, steps) = simulateDisplay(displayHz = 60, targetFps = 24, durationSec = 5.0)
        // 60Hz uses alternating 50ms / 33.3ms (3:2 pulldown) -> exact 24.0fps average!
        assertTrue("Expected exact ~120 steps in 5s on 60Hz, got $steps", steps in 118..122)
        assertTrue("Wakeups ($wakeups) must stay near step count on 60Hz", wakeups <= 130)
    }

    @Test
    fun paces20fpsOn120Hz() {
        val (wakeups, steps) = simulateDisplay(displayHz = 120, targetFps = 20, durationSec = 5.0)
        assertTrue("Expected ~100 steps in 5s at 20fps, got $steps", steps in 98..102)
        assertTrue("Wakeups ($wakeups) must drop ~83% vs 600 VSyncs", wakeups <= 110)
    }

    @Test
    fun handlesStallWithoutSpiralOfDeathAndResetCleanly() {
        val pacer = FramePaceScheduler(targetFps = 24)
        val first = pacer.onFrame(frameTimeNanos = 1_000_000_000L)
        assertFalse(first.shouldStep)

        // Simulate a 500ms stall (e.g. debugger/GC pause)
        val afterStall = pacer.onFrame(frameTimeNanos = 1_500_000_000L)
        assertTrue(afterStall.shouldStep)
        assertEquals(0.08f, afterStall.stepDtSec, 1e-5f)
        // Next delay must be a normal ~37ms sleep, NOT 1ms catch-up burst
        assertTrue("Expected normal cadence delay after stall, got ${afterStall.nextDelayMs}ms", afterStall.nextDelayMs >= 30L)

        // Reset should cleanly suppress immediate step on resume
        pacer.reset()
        val resumed = pacer.onFrame(frameTimeNanos = 2_000_000_000L)
        assertFalse(resumed.shouldStep)
    }
}
