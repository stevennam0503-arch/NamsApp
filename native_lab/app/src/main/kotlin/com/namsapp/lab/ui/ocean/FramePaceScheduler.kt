package com.namsapp.lab.ui.ocean

/**
 * Drift-compensated low-FPS Choreographer pacer for 20fps / 24fps ocean backdrops.
 *
 * Instead of scheduling `Choreographer.postFrameCallback(this)` on every 60/120Hz VSync
 * (waking the UI thread 120 times/sec and pinning LTPO OLED panels to 120Hz), this scheduler
 * computes the exact `postFrameCallbackDelayed` sleep duration to wake only at the target
 * cadence while maintaining exact average FPS across 60Hz, 90Hz, and 120Hz displays.
 */
internal class FramePaceScheduler(
    targetFps: Int,
    private val vsyncLeadNanos: Long = DEFAULT_VSYNC_LEAD_NANOS,
) {
    val targetFps: Int = targetFps.coerceAtLeast(1)
    val frameIntervalNanos: Long = NANOS_PER_SECOND / this.targetFps
    val frameIntervalMs: Long = (frameIntervalNanos / NANOS_PER_MILLI).coerceAtLeast(1L)

    private var lastStepNanos: Long = 0L
    private var nextTargetNanos: Long = 0L

    data class FrameDecision(
        val shouldStep: Boolean,
        val stepDtSec: Float,
        val nextDelayMs: Long,
    )

    fun reset() {
        lastStepNanos = 0L
        nextTargetNanos = 0L
    }

    /**
     * Computes whether the current VSync callback should advance simulation & invalidate,
     * along with the exact `postFrameCallbackDelayed` delay for the next wakeup.
     */
    fun onFrame(
        frameTimeNanos: Long,
        nowNanos: Long = frameTimeNanos,
        maxDtSec: Float = 0.08f,
    ): FrameDecision {
        if (lastStepNanos == 0L) {
            lastStepNanos = frameTimeNanos
            nextTargetNanos = frameTimeNanos + frameIntervalNanos
            return FrameDecision(
                shouldStep = false,
                stepDtSec = 0f,
                nextDelayMs = computeDelayMs(nowNanos),
            )
        }

        // Guard against spurious early wakeups (e.g. touch boost firing VSync ahead of schedule)
        if (frameTimeNanos + vsyncLeadNanos < nextTargetNanos) {
            return FrameDecision(
                shouldStep = false,
                stepDtSec = 0f,
                nextDelayMs = computeDelayMs(nowNanos),
            )
        }

        val elapsedNanos = (frameTimeNanos - lastStepNanos).coerceAtLeast(1_000_000L)
        val stepDtSec = (elapsedNanos.toDouble() / NANOS_PER_SECOND.toDouble())
            .toFloat()
            .coerceIn(0.001f, maxDtSec)
        lastStepNanos = frameTimeNanos

        // Preserve phase lock across 60Hz (3:2 pulldown -> exact 24.0fps) and 120Hz (5 VSyncs),
        // snapping cleanly only if the thread stalled by more than a full frame interval.
        nextTargetNanos += frameIntervalNanos
        if (nextTargetNanos <= frameTimeNanos) {
            nextTargetNanos = frameTimeNanos + frameIntervalNanos
        }

        return FrameDecision(
            shouldStep = true,
            stepDtSec = stepDtSec,
            nextDelayMs = computeDelayMs(nowNanos),
        )
    }

    private fun computeDelayMs(nowNanos: Long): Long {
        val remainNanos = nextTargetNanos - nowNanos - vsyncLeadNanos
        return (remainNanos / NANOS_PER_MILLI).coerceIn(1L, frameIntervalMs)
    }

    companion object {
        private const val NANOS_PER_SECOND = 1_000_000_000L
        private const val NANOS_PER_MILLI = 1_000_000L
        private const val DEFAULT_VSYNC_LEAD_NANOS = 4_000_000L
    }
}
