package com.namsapp.lab.audio

import com.example.eight_d_pulse_player.SpatialConfigSnapshot
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin

enum class AudioPathMode(val label: String) {
    OFFLOAD_PURE("Hardware Offload"),
    PCM_SPATIAL("PCM + C++ DSP"),
    HANDOFF_TO_PCM("Handoff → PCM"),
    HANDOFF_TO_OFFLOAD("Handoff → Offload"),
}

data class AudioEngineTelemetry(
    val pathMode: AudioPathMode = AudioPathMode.PCM_SPATIAL,
    val hardwareOffloadActive: Boolean = false,
    val sleepingForOffload: Boolean = false,
    val offloadSleepCount: Int = 0,
    val halSupportsTrackOffload: Boolean? = null,
    val dspTag: String = "C++17 DSP",
    val screenOff: Boolean = false,
    val handoffCount: Int = 0,
    val lastHandoffLatencyMs: Long = 0L,
    val lastHandoffReason: String = "init",
    val offloadBlockedReason: String? = null,
    val fszActiveScene: String = "studio",
    val fszBeatPulse: Float = 0f,
    val processRssMb: Int = 0,
) {
    val badgeText: String
        get() = when {
            pathMode == AudioPathMode.HANDOFF_TO_PCM -> "FADE 50ms → DSP"
            pathMode == AudioPathMode.HANDOFF_TO_OFFLOAD -> "FADE 50ms → OFFLOAD"
            hardwareOffloadActive && sleepingForOffload -> "OFFLOAD SLEEP"
            hardwareOffloadActive -> "OFFLOAD ACTIVE"
            pathMode == AudioPathMode.OFFLOAD_PURE -> "OFFLOAD INIT"
            else -> "PCM · $dspTag"
        }
}

object OffloadPolicy {
    const val MIN_REMAINING_FOR_MIDTRACK_OFFLOAD_MS = 12_000L
    const val SCREEN_OFF_DEBOUNCE_MS = 2_000L
    const val MICRO_CROSSFADE_DURATION_MS = 50L
    const val MICRO_CROSSFADE_STEP_MS = 5L
    const val HANDOFF_LEAD_MS = 160L
    const val HANDOFF_UNPAUSE_ADVANCE_MS = 15L
    const val HANDOFF_READY_TIMEOUT_MS = 450L
    const val OFFLOAD_CONFIRM_TIMEOUT_MS = 750L

    fun equalPowerGains(progress: Double, outgoingEndedEarly: Boolean = false): Pair<Float, Float> {
        val p = progress.coerceIn(0.0, 1.0)
        val angle = p * (PI * 0.5)
        val outGain = if (outgoingEndedEarly) 0f else cos(angle).toFloat().coerceIn(0f, 1f)
        val inGain = sin(angle).toFloat().coerceIn(0f, 1f)
        return outGain to inGain
    }

    fun offloadBlockReason(
        offloadSettingEnabled: Boolean,
        screenOffStable: Boolean,
        config: SpatialConfigSnapshot,
        crossfadeSeconds: Int,
        hasSegments: Boolean,
        codecBlacklisted: Boolean,
        remainingMs: Long? = null,
        sleepTimerActive: Boolean = false,
    ): String? = when {
        !offloadSettingEnabled -> "settingDisabled"
        !screenOffStable -> "screenOn"
        sleepTimerActive -> "sleepTimerActive"
        config.eightDEnabled || config.liveSpaceEnabled -> "dspActive"
        !config.isPlainPlayback -> "speedOrPitch"
        crossfadeSeconds > 0 -> "crossfadeEnabled"
        hasSegments -> "hasSegments"
        codecBlacklisted -> "codecUnsupported"
        remainingMs != null && remainingMs < MIN_REMAINING_FOR_MIDTRACK_OFFLOAD_MS -> "nearTrackEnd"
        else -> null
    }

    fun shouldEnterOffloadMidTrack(
        offloadSettingEnabled: Boolean,
        screenOffStable: Boolean,
        config: SpatialConfigSnapshot,
        crossfadeSeconds: Int,
        hasSegments: Boolean,
        codecBlacklisted: Boolean,
        remainingMs: Long,
        sleepTimerActive: Boolean = false,
    ): Boolean = offloadBlockReason(
        offloadSettingEnabled = offloadSettingEnabled,
        screenOffStable = screenOffStable,
        config = config,
        crossfadeSeconds = crossfadeSeconds,
        hasSegments = hasSegments,
        codecBlacklisted = codecBlacklisted,
        remainingMs = remainingMs,
        sleepTimerActive = sleepTimerActive,
    ) == null

    fun shouldStartTrackOnOffload(
        offloadSettingEnabled: Boolean,
        screenOffStable: Boolean,
        config: SpatialConfigSnapshot,
        crossfadeSeconds: Int,
        hasSegments: Boolean,
        codecBlacklisted: Boolean,
        sleepTimerActive: Boolean = false,
    ): Boolean = offloadBlockReason(
        offloadSettingEnabled = offloadSettingEnabled,
        screenOffStable = screenOffStable,
        config = config,
        crossfadeSeconds = crossfadeSeconds,
        hasSegments = hasSegments,
        codecBlacklisted = codecBlacklisted,
        remainingMs = null,
        sleepTimerActive = sleepTimerActive,
    ) == null

    fun computeSpeedAndPitch(config: SpatialConfigSnapshot): Pair<Float, Float> {
        val clampedSpeed = config.playbackSpeed.coerceIn(0.5, 1.25)
        val speed = if (abs(clampedSpeed - 1.0) < 0.005) 1.0 else clampedSpeed
        val semitoneFactor = 2.0.pow(config.pitchSemitones / 12.0)
        val rawPitch = if (config.preservePitch) {
            semitoneFactor
        } else {
            speed * semitoneFactor
        }.coerceIn(0.25, 4.0)
        val pitch = if (abs(rawPitch - 1.0) < 0.005) 1.0 else rawPitch
        return speed.toFloat() to pitch.toFloat()
    }
}
