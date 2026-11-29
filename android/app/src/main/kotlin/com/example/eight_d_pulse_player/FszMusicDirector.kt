package com.example.eight_d_pulse_player

import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Spatial choreography scenes orchestrated by the `fsz` Music-Reactive Director.
 * Contains 1 home base (`CORE_6D`) + 7 curated, unmistakable psychoacoustic effects.
 *
 * Orbit speed rule:
 * - Every rotating scene (`CORE_6D`, `WHISPER_RUSH`, `ABYSS_VACUUM`, `UNDERWATER_DIVE`,
 *   `BEAT_GRAVITY`, `BAND_SURROUND`) strictly obeys 1.0x of the user's outer `orbitSpeedSeconds` slider!
 * - Stationary stage scenes (`HOLLOW_TWIN`, `STUDIO_MONITORS`) freeze 8D rotation (`0.0x`).
 */
enum class FszScene(val wireName: String) {
    /** Razor-sharp 6-direction holographic foundation & Drop impact punch (1.0x outer cycle). */
    CORE_6D("core"),

    /** "Sát tai": Hyper-close bone-dry ASMR micro-on-ear sweep (1.0x outer cycle). */
    WHISPER_RUSH("whisper"),

    /** "Hát bè": Frozen 8D + untouched center Lead + sustain-swelled +12st/-12st choir harmony & phrase-end reply. */
    HOLLOW_TWIN("hollowTwin"),

    /** "Hố đen hút xa": Black-hole 195 Hz suction into infinite dark reverb (1.0x outer cycle). */
    ABYSS_VACUUM("abyss"),

    /** "Dưới nước": Live Space resonant 520 Hz underwater dive orbiting gently at 1.0x, surfacing on Drop! */
    UNDERWATER_DIVE("underwater"),

    /** "Nhịp đập theo bass": Overhead air dome + chest sub-bass pulsing on kicks (1.0x outer cycle). */
    BEAT_GRAVITY("beatGravity"),

    /** "Ngồi giữa ban nhạc": Lead vocal anchored front-center while instruments orbit 360° (1.0x outer cycle). */
    BAND_SURROUND("bandSurround"),

    /** "Loa phòng thu trước mặt": Frozen 8D + physical 0.27 ms Binaural Crossfeed + 6-tap studio room. */
    STUDIO_MONITORS("studioMonitors");

    companion object {
        fun fromWireName(raw: String?): FszScene? = when (raw) {
            "core" -> CORE_6D
            "whisper" -> WHISPER_RUSH
            "hollowTwin" -> HOLLOW_TWIN
            "abyss" -> ABYSS_VACUUM
            "underwater" -> UNDERWATER_DIVE
            "beatGravity" -> BEAT_GRAVITY
            "bandSurround" -> BAND_SURROUND
            "studioMonitors" -> STUDIO_MONITORS
            else -> null
        }
    }
}

/**
 * Zero-allocation, sample-rate-invariant real-time Music-Reactive Spatial Director for `fsz`.
 *
 * Orchestrates 6 distinct spatial effects around a crisp 6-direction `CORE_6D` anchor with:
 * - Warm-up (3.0s) & silence gate,
 * - Track-relative adaptive baselines (works on both dynamic acoustic & brickwalled mixes),
 * - Fast-rap syllable-rate veto (`HOLLOW_TWIN` strictly blocked on rapid rap),
 * - Drop emergency release (`0.30s` snap back to `CORE_6D` punch),
 * - Heavy-sub veto & per-stunt cooldowns for tasteful rotation,
 * - Exact 1.0x adherence to the user's outer `orbitSpeedSeconds` slider on all rotating scenes,
 * - Instant manual audition lock (`lockedScene`) for A/B comparison in the Long-Press `fsz` Deck.
 */
internal class FszMusicDirector {

    companion object {
        private const val WARMUP_SECONDS = 3.0
        private const val SILENCE_RMS_THRESHOLD = 0.0045
        private const val SILENCE_EXIT_SECONDS = 0.65

        // Biological Frisson Refractory: let goosebumps bloom smoothly (6..12s) and subside cleanly (11s+ CORE_6D)!
        private const val CORE_INITIAL_BREATHER_SEC = 7.5
        private const val CORE_MIN_BREATHER_SEC = 11.0
        private const val CORE_EMERGENCY_ABYSS_SEC = 4.5

        private const val WHISPER_MIN_SEC = 6.0
        private const val WHISPER_MAX_SEC = 11.0
        private const val HOLLOW_MIN_SEC = 6.5
        private const val HOLLOW_MAX_SEC = 12.0
        private const val ABYSS_MIN_SEC = 5.0
        private const val ABYSS_MAX_SEC = 10.0
        private const val UNDERWATER_MIN_SEC = 5.0
        private const val UNDERWATER_MAX_SEC = 9.5
        private const val GRAVITY_MIN_SEC = 6.5
        private const val GRAVITY_MAX_SEC = 12.0
        private const val BAND_MIN_SEC = 6.5
        private const val BAND_MAX_SEC = 11.5
        private const val STUDIO_MIN_SEC = 6.5
        private const val STUDIO_MAX_SEC = 11.5

        private const val STUNT_COOLDOWN_SEC = 32.0
    }

    /** Optional user audition lock from Long-Press `fsz` Deck (`null` = Auto Director). */
    @Volatile
    var lockedScene: FszScene? = null

    /** Full-song Producer / DJ storyboard populated asynchronously by [FszTrackAnalyzer] (zero audio delay). */
    @Volatile
    var storyboard: FszSongStoryboard? = null
        private set

    @Volatile
    var scanningStoryboard: Boolean = false
        private set

    @Volatile
    var activeScene: FszScene = FszScene.CORE_6D
        private set

    // Live Producer HUD telemetry (lock-free volatile read by 120ms UI monitor ONLY when deck is open).
    @Volatile var currentSection: FszSectionKind? = null; private set
    @Volatile var nextPlannedScene: FszScene? = null; private set
    @Volatile var nextCueInSec: Double = -1.0; private set
    @Volatile var upcomingDropInSec: Double = -1.0; private set

    // Sample-accurate media-timeline position clock (synced on play/seek/gapless/crossfade).
    @Volatile
    var trackPositionSec: Double = 0.0
        private set

    // Normalized scene weights (sum == 1.0), volatile-readable by telemetry snapshot.
    @Volatile var wCore: Double = 1.0; private set
    @Volatile var wWhisper: Double = 0.0; private set
    @Volatile var wHollowTwin: Double = 0.0; private set
    @Volatile var wAbyss: Double = 0.0; private set
    @Volatile var wUnderwater: Double = 0.0; private set
    @Volatile var wBeatGravity: Double = 0.0; private set
    @Volatile var wBandSurround: Double = 0.0; private set
    @Volatile var wStudioMonitors: Double = 0.0; private set

    /**
     * Exact rotation gate in [0.0, 1.0]:
     * - 1.0 on every rotating scene (obeys 100% of the outer `orbitSpeedSeconds` slider),
     * - 0.0 on stationary stage scenes (`HOLLOW_TWIN` & `STUDIO_MONITORS`).
     */
    var speedMultiplier: Double = 1.0
        private set
    var dropPunchEnv: Double = 0.0
        private set
    var abyssBreath: Double = 0.0
        private set
    @Volatile
    var beatPulse: Double = 0.0
        private set

    // Adaptive acoustic trackers (zero allocation).
    private var activeAudioSeconds: Double = 0.0
    private var silenceSeconds: Double = 0.0
    private var sceneElapsedSeconds: Double = 0.0
    private var dropReleaseRemaining: Double = 0.0
    private var dropRefractory: Double = 0.0

    private var fastRms: Double = 0.04
    private var medRms: Double = 0.04
    private var slowBaselineRms: Double = 0.04

    private var medMid: Double = 0.03
    private var medSide: Double = 0.015

    private var fastSub: Double = 0.015
    private var refSub: Double = 0.015
    private var medSub: Double = 0.015
    private var slowSub: Double = 0.015
    private var kickRefractory: Double = 0.0
    private var kickRateHz: Double = 0.0

    private var fastVoc: Double = 0.015
    private var refVoc: Double = 0.015
    private var medVoc: Double = 0.015
    private var vocPeakHold: Double = 0.015
    private var vocSmoothShort: Double = 0.015
    private var vocRefractory: Double = 0.0
    var vocalOnsetRateHz: Double = 0.0
        private set
    var vocalSustain: Double = 0.5
        private set

    private var fastHigh: Double = 0.01
    private var refHigh: Double = 0.01
    private var medHigh: Double = 0.01
    private var slowHigh: Double = 0.01
    private var highRefractory: Double = 0.0
    private var highOnsetRateHz: Double = 0.0

    // Confirmation hysteresis accumulators & per-stunt cooldowns.
    private var confirmWhisper: Double = 0.0
    private var confirmHollow: Double = 0.0
    private var confirmAbyss: Double = 0.0
    private var confirmUnderwater: Double = 0.0
    private var confirmGravity: Double = 0.0
    private var confirmBand: Double = 0.0
    private var confirmStudio: Double = 0.0
    private var rapAbortSec: Double = 0.0

    private var cdWhisper: Double = 0.0
    private var cdHollow: Double = 0.0
    private var cdAbyss: Double = 0.0
    private var cdUnderwater: Double = 0.0
    private var cdGravity: Double = 0.0
    private var cdBand: Double = 0.0
    private var cdStudio: Double = 0.0
    private var lastAutoFallbackIdx: Int = 0
    private var abortedHollowCueIdx: Int = -1
    private var hasTriggeredAnyStunt: Boolean = false

    @Synchronized
    fun attachStoryboard(board: FszSongStoryboard?) {
        storyboard = board
        scanningStoryboard = false
        abortedHollowCueIdx = -1
        if (board != null) {
            refreshLookaheadTelemetry(board, trackPositionSec.toFloat())
        } else {
            currentSection = null
            nextPlannedScene = null
            nextCueInSec = -1.0
            upcomingDropInSec = -1.0
        }
    }

    @Synchronized
    fun setScanningStoryboard(scanning: Boolean) {
        scanningStoryboard = scanning
    }

    @Synchronized
    fun setTrackPositionSeconds(posSec: Double) {
        val nextPos = posSec.coerceAtLeast(0.0)
        if (kotlin.math.abs(nextPos - trackPositionSec) > 0.75) {
            abortedHollowCueIdx = -1
        }
        trackPositionSec = nextPos
        val board = storyboard
        if (board != null) {
            refreshLookaheadTelemetry(board, trackPositionSec.toFloat())
        }
    }

    private fun refreshLookaheadTelemetry(board: FszSongStoryboard, posF: Float) {
        val idx = board.cueIndexAt(posF)
        currentSection = if (idx >= 0) board.cues[idx].section else null
        val upcoming = board.nextCueChangeWithin(posF, horizonSec = 10.0f)
        nextPlannedScene = upcoming?.scene
        nextCueInSec = if (upcoming != null) max(0.0, (upcoming.startSec - posF).toDouble()) else -1.0
        val dropDt = board.secondsToNextDrop(posF, horizonSec = 10.0f)
        upcomingDropInSec = if (dropDt >= 0f) dropDt.toDouble() else -1.0
    }

    /**
     * Returns whether the DSP should run the 8x-decimated YIN pitch tracker, 12-bin Chromagram,
     * and pure-vowel buffer on the current audio block:
     * - Active or blending `HOLLOW_TWIN` (`Hát bè`),
     * - Manually locked to `HOLLOW_TWIN` (returns `false` when locked to any other scene!),
     * - Storyboard reports `HOLLOW_TWIN` starting within [lookaheadSec] (default 6.0s so song key
     *   & `ghostBuf` are 100% locked before the first harmony note enters),
     * - No storyboard yet (`storyboard == null`) in Auto mode so live reactive triggers stay key-locked.
     */
    fun shouldRunHollowPitchTracker(lookaheadSec: Float = 6.0f): Boolean {
        if (activeScene == FszScene.HOLLOW_TWIN || wHollowTwin > 1e-4) return true
        val lock = lockedScene
        if (lock != null) return lock == FszScene.HOLLOW_TWIN
        val board = storyboard ?: return true
        return board.hasSceneWithin(trackPositionSec.toFloat(), FszScene.HOLLOW_TWIN, lookaheadSec)
    }

    @Synchronized
    fun reset(clearLock: Boolean = false, clearStoryboard: Boolean = false) {
        if (clearLock) {
            lockedScene = null
        }
        if (clearStoryboard) {
            storyboard = null
            scanningStoryboard = false
            trackPositionSec = 0.0
            currentSection = null
            nextPlannedScene = null
            nextCueInSec = -1.0
            upcomingDropInSec = -1.0
        }
        val initial = lockedScene ?: FszScene.CORE_6D
        activeScene = initial
        wCore = if (initial == FszScene.CORE_6D) 1.0 else 0.0
        wWhisper = if (initial == FszScene.WHISPER_RUSH) 1.0 else 0.0
        wHollowTwin = if (initial == FszScene.HOLLOW_TWIN) 1.0 else 0.0
        wAbyss = if (initial == FszScene.ABYSS_VACUUM) 1.0 else 0.0
        wUnderwater = if (initial == FszScene.UNDERWATER_DIVE) 1.0 else 0.0
        wBeatGravity = if (initial == FszScene.BEAT_GRAVITY) 1.0 else 0.0
        wBandSurround = if (initial == FszScene.BAND_SURROUND) 1.0 else 0.0
        wStudioMonitors = if (initial == FszScene.STUDIO_MONITORS) 1.0 else 0.0

        speedMultiplier = if (initial == FszScene.HOLLOW_TWIN || initial == FszScene.STUDIO_MONITORS) 0.0 else 1.0
        dropPunchEnv = 0.0
        abyssBreath = 0.0
        beatPulse = 0.0

        activeAudioSeconds = 0.0
        silenceSeconds = 0.0
        sceneElapsedSeconds = 0.0
        dropReleaseRemaining = 0.0
        dropRefractory = 0.0

        fastRms = 0.04
        medRms = 0.04
        slowBaselineRms = 0.04
        medMid = 0.03
        medSide = 0.015

        fastSub = 0.015
        refSub = 0.015
        medSub = 0.015
        slowSub = 0.015
        kickRefractory = 0.0
        kickRateHz = 0.0

        fastVoc = 0.015
        refVoc = 0.015
        medVoc = 0.015
        vocPeakHold = 0.015
        vocSmoothShort = 0.015
        vocRefractory = 0.0
        vocalOnsetRateHz = 0.0
        vocalSustain = 0.5

        fastHigh = 0.01
        refHigh = 0.01
        medHigh = 0.01
        slowHigh = 0.01
        highRefractory = 0.0
        highOnsetRateHz = 0.0

        confirmWhisper = 0.0
        confirmHollow = 0.0
        confirmAbyss = 0.0
        confirmUnderwater = 0.0
        confirmGravity = 0.0
        confirmBand = 0.0
        confirmStudio = 0.0
        rapAbortSec = 0.0
        abortedHollowCueIdx = -1
        hasTriggeredAnyStunt = false

        cdWhisper = 0.0
        cdHollow = 0.0
        cdAbyss = 0.0
        cdUnderwater = 0.0
        cdGravity = 0.0
        cdBand = 0.0
        cdStudio = 0.0
    }

    /**
     * Snapshot read on the main thread ONLY while the Long-Press `fsz` Deck UI is open.
     */
    fun snapshotForUi(): Map<String, Any?> {
        val board = storyboard
        return mapOf(
            "activeScene" to activeScene.wireName,
            "lockedScene" to lockedScene?.wireName,
            "weights" to mapOf(
                FszScene.CORE_6D.wireName to wCore,
                FszScene.WHISPER_RUSH.wireName to wWhisper,
                FszScene.HOLLOW_TWIN.wireName to wHollowTwin,
                FszScene.ABYSS_VACUUM.wireName to wAbyss,
                FszScene.UNDERWATER_DIVE.wireName to wUnderwater,
                FszScene.BEAT_GRAVITY.wireName to wBeatGravity,
                FszScene.BAND_SURROUND.wireName to wBandSurround,
                FszScene.STUDIO_MONITORS.wireName to wStudioMonitors,
            ),
            "beatPulse" to beatPulse,
            "storyboardReady" to (board != null),
            "scanning" to scanningStoryboard,
            "archetype" to board?.archetype?.wireName,
            "section" to currentSection?.wireName,
            "nextScene" to nextPlannedScene?.wireName,
            "nextCueInSec" to nextCueInSec,
            "nextDropInSec" to upcomingDropInSec,
            "cueCount" to (board?.cues?.size ?: 0),
        )
    }

    /**
     * Ingests a block's 5 raw acoustic RMS features and advances the choreography state machine.
     */
    @Synchronized
    fun analyzeBlock(
        rawMidRms: Float,
        rawSideRms: Float,
        rawSubRms: Float,
        rawVocalRms: Float,
        rawHighRms: Float,
        dtSeconds: Double,
    ) {
        val dt = dtSeconds.coerceIn(0.0005, 0.1)
        val mid = if (rawMidRms.isFinite() && rawMidRms > 0f) rawMidRms.toDouble() else 0.0
        val side = if (rawSideRms.isFinite() && rawSideRms > 0f) rawSideRms.toDouble() else 0.0
        val sub = if (rawSubRms.isFinite() && rawSubRms > 0f) rawSubRms.toDouble() else 0.0
        val voc = if (rawVocalRms.isFinite() && rawVocalRms > 0f) rawVocalRms.toDouble() else 0.0
        val high = if (rawHighRms.isFinite() && rawHighRms > 0f) rawHighRms.toDouble() else 0.0
        val total = sqrt(mid * mid + side * side)

        // Advance media timeline, timers, cooldowns, and envelopes.
        trackPositionSec += dt
        sceneElapsedSeconds += dt
        cdWhisper = max(0.0, cdWhisper - dt)
        cdHollow = max(0.0, cdHollow - dt)
        cdAbyss = max(0.0, cdAbyss - dt)
        cdUnderwater = max(0.0, cdUnderwater - dt)
        cdGravity = max(0.0, cdGravity - dt)
        cdBand = max(0.0, cdBand - dt)
        cdStudio = max(0.0, cdStudio - dt)
        dropReleaseRemaining = max(0.0, dropReleaseRemaining - dt)
        dropRefractory = max(0.0, dropRefractory - dt)
        kickRefractory = max(0.0, kickRefractory - dt)
        vocRefractory = max(0.0, vocRefractory - dt)
        highRefractory = max(0.0, highRefractory - dt)
        dropPunchEnv *= exp(-dt / 1.5)
        beatPulse *= exp(-dt / 0.21)

        val activeBoard = storyboard
        if (activeBoard != null) {
            refreshLookaheadTelemetry(activeBoard, trackPositionSec.toFloat())
        }

        val manualLock = lockedScene

        // 1. Silence Gate: freeze adaptive baselines during silence (still honors manual lock!).
        if (total < SILENCE_RMS_THRESHOLD) {
            silenceSeconds += dt
            kickRateHz *= exp(-dt / 1.2)
            vocalOnsetRateHz *= exp(-dt / 1.2)
            highOnsetRateHz *= exp(-dt / 1.2)
            decayConfirmations(dt)
            if (manualLock != null) {
                if (activeScene != manualLock) {
                    activeScene = manualLock
                    sceneElapsedSeconds = 0.0
                }
            } else if (silenceSeconds >= SILENCE_EXIT_SECONDS && activeScene != FszScene.CORE_6D) {
                transitionTo(FszScene.CORE_6D, isDropRelease = false)
            }
            updateSmoothWeights(dt, isManualLock = manualLock != null)
            return
        }
        silenceSeconds = 0.0

        // Seed envelopes cleanly on first audible frame.
        if (activeAudioSeconds == 0.0) {
            fastRms = total; medRms = total; slowBaselineRms = max(total, 0.02)
            medMid = mid; medSide = side
            fastSub = sub; refSub = sub; medSub = sub; slowSub = max(sub, 0.008)
            fastVoc = voc; refVoc = voc; medVoc = voc; vocPeakHold = max(voc, 0.01); vocSmoothShort = voc
            fastHigh = high; refHigh = high; medHigh = high; slowHigh = max(high, 0.006)
        }
        activeAudioSeconds += dt

        // 2. Multi-timescale exponential feature tracking.
        val inWarmup = activeAudioSeconds < WARMUP_SECONDS
        val aFast = alpha(dt, 0.09)
        val aMed = alpha(dt, 1.05)
        val aSlow = alpha(dt, if (inWarmup) 1.2 else 13.0)
        val aSubFast = alpha(dt, 0.032)
        val aSubRef = alpha(dt, 0.24)
        val aSubSlow = alpha(dt, if (inWarmup) 1.2 else 10.0)
        val aVocFast = alpha(dt, 0.020)
        val aVocRef = alpha(dt, 0.16)
        val aVocShort = alpha(dt, 0.12)
        val aHighFast = alpha(dt, 0.030)
        val aHighRef = alpha(dt, 0.22)
        val aHighSlow = alpha(dt, if (inWarmup) 1.2 else 10.0)

        fastRms += aFast * (total - fastRms)
        medRms += aMed * (total - medRms)
        slowBaselineRms += aSlow * (total - slowBaselineRms)
        medMid += aMed * (mid - medMid)
        medSide += aMed * (side - medSide)

        // Sub-bass kick transient detector.
        fastSub += aSubFast * (sub - fastSub)
        refSub += aSubRef * (sub - refSub)
        val kickFired = kickRefractory <= 0.0 &&
            fastSub > refSub * 1.22 &&
            fastSub > max(slowSub * 0.58, 0.009)
        val pulseHit = kickRefractory <= 0.0 &&
            fastSub > refSub * 1.15 &&
            fastSub > max(slowSub * 0.48, 0.007)
        if (kickFired || pulseHit) {
            kickRefractory = 0.14
            val impactStrength = ((fastSub / max(refSub, 0.01) - 1.10) * 2.5).coerceIn(0.60, 1.0)
            beatPulse = max(beatPulse, impactStrength)
        }
        kickRateHz = kickRateHz * exp(-dt / 2.0) + (if (kickFired) 0.5 else 0.0)
        medSub += aMed * (sub - medSub)
        slowSub += aSubSlow * (sub - slowSub)

        // Vocal syllable onset & sustain tracker (Rap vs. Lyrical Singing discriminator).
        fastVoc += aVocFast * (voc - fastVoc)
        refVoc += aVocRef * (voc - refVoc)
        val vocFired = vocRefractory <= 0.0 &&
            fastVoc > refVoc * 1.34 &&
            fastVoc > max(medVoc * 0.72, 0.010)
        if (vocFired) {
            vocRefractory = 0.088
        }
        vocalOnsetRateHz = vocalOnsetRateHz * exp(-dt / 1.8) + (if (vocFired) (1.0 / 1.8) else 0.0)
        medVoc += aMed * (voc - medVoc)
        vocSmoothShort += aVocShort * (voc - vocSmoothShort)
        val peakAlpha = if (voc > vocPeakHold) alpha(dt, 0.02) else alpha(dt, 0.45)
        vocPeakHold += peakAlpha * (voc - vocPeakHold)
        vocalSustain = (vocSmoothShort / max(vocPeakHold, 0.01)).coerceIn(0.0, 1.0)

        // High-frequency hi-hat / snare / shimmer tracker.
        fastHigh += aHighFast * (high - fastHigh)
        refHigh += aHighRef * (high - refHigh)
        val highFired = highRefractory <= 0.0 &&
            fastHigh > refHigh * 1.24 &&
            fastHigh > max(slowHigh * 0.60, 0.005)
        if (highFired) {
            highRefractory = 0.080
        }
        highOnsetRateHz = highOnsetRateHz * exp(-dt / 1.6) + (if (highFired) (1.0 / 1.6) else 0.0)
        medHigh += aMed * (high - medHigh)
        slowHigh += aHighSlow * (high - slowHigh)

        // Manual audition lock bypasses auto transitions while keeping live beatPulse & sensors active!
        if (manualLock != null) {
            if (activeScene != manualLock) {
                activeScene = manualLock
                sceneElapsedSeconds = 0.0
            }
            decayConfirmations(dt)
            updateSmoothWeights(dt, isManualLock = true)
            return
        }

        // =========================================================================
        // PRODUCER / DJ STORYBOARD EXECUTION (Full-Song Map + 10s Forward Lookahead)
        // =========================================================================
        if (activeBoard != null) {
            val posF = trackPositionSec.toFloat()
            val cueIdx = activeBoard.cueIndexAt(posF)
            if (cueIdx >= 0) {
                val cue = activeBoard.cues[cueIdx]
                var plannedScene = cue.scene
                var fastDropSnap = cue.isDropImpact

                // Live real-time safety guardrails STILL protect the listener even on pre-planned cues:
                // 1) Per-Cue Live Rap Veto: once rapid rap cancels a HOLLOW_TWIN cue, abort THAT ENTIRE CUE
                //    (abortedHollowCueIdx) cleanly until playback advances to the next cue — ZERO mid-cue flicker!
                if (cueIdx != abortedHollowCueIdx) {
                    abortedHollowCueIdx = -1
                }
                if (plannedScene == FszScene.HOLLOW_TWIN) {
                    if (cueIdx == abortedHollowCueIdx) {
                        plannedScene = FszScene.CORE_6D
                        fastDropSnap = true
                    } else {
                        if (vocalOnsetRateHz > 3.9 || vocalSustain < 0.34) {
                            rapAbortSec += dt
                        } else {
                            rapAbortSec = max(0.0, rapAbortSec - dt * 2.0)
                        }
                        if (rapAbortSec >= 0.35) {
                            abortedHollowCueIdx = cueIdx
                            rapAbortSec = 0.0
                            plannedScene = FszScene.CORE_6D
                            fastDropSnap = true
                        }
                    }
                } else {
                    rapAbortSec = max(0.0, rapAbortSec - dt * 2.0)
                }

                // 2) Live unexpected massive Drop snap: release non-BEAT_GRAVITY stunts cleanly!
                val baseFloorLive = max(slowBaselineRms, 0.015)
                val medFloorLive = max(medRms, 0.015)
                val liveDrop = dropRefractory <= 0.0 &&
                    (fastRms / medFloorLive) > 1.48 &&
                    medRms > 0.016 &&
                    ((fastSub / max(medSub, 0.008)) > 1.52 || (fastRms / baseFloorLive) > 1.32)
                if (liveDrop || (cue.isDropImpact && activeScene != FszScene.CORE_6D)) {
                    dropRefractory = 3.0
                    dropPunchEnv = 1.0
                    if (liveDrop && plannedScene != FszScene.BEAT_GRAVITY) {
                        fastDropSnap = true
                    }
                }

                if (plannedScene != activeScene) {
                    transitionTo(plannedScene, isDropRelease = fastDropSnap)
                }
                decayConfirmations(dt)
                val plannedCueDur = max(1.0, (cue.endSec - cue.startSec).toDouble())
                val plannedCueProgress = ((posF - cue.startSec) / max(0.5f, cue.endSec - cue.startSec)).toDouble().coerceIn(0.0, 1.0)
                updateSmoothWeights(
                    dt = dt,
                    isManualLock = false,
                    plannedAbyssFrac = if (plannedScene == FszScene.ABYSS_VACUUM && plannedCueDur >= 2.0) plannedCueProgress else -1.0,
                )
                return
            }
        }

        if (inWarmup) {
            decayConfirmations(dt)
            updateSmoothWeights(dt, isManualLock = false)
            return
        }

        // 3. Derived musical descriptors (track-relative).
        val baseFloor = max(slowBaselineRms, 0.015)
        val medFloor = max(medRms, 0.015)
        val relEnergy = medRms / baseFloor
        val fastRelEnergy = fastRms / baseFloor
        val surgeRatio = fastRms / medFloor

        val midDominance = medMid / max(medMid + medSide, 0.012)
        val vocalRatio = medVoc / medFloor
        val vocalDominance = vocalRatio * midDominance
        val subRatio = medSub / medFloor
        val subSurge = fastSub / max(medSub, 0.008)
        val rhythmicMotion = kickRateHz + highOnsetRateHz

        // 4. Anti-Vibe-Killer Vetoes.
        val isFastRapOrPercussive = (vocalOnsetRateHz > 3.5) || (vocalSustain < 0.40)
        val isHeavySubMoment = (subRatio > 0.56) && (fastRelEnergy > 0.90)
        val dropDetected = dropRefractory <= 0.0 &&
            surgeRatio > 1.42 &&
            medRms > 0.016 &&
            (subSurge > 1.48 || fastRelEnergy > 1.26)
        if (dropDetected) {
            dropRefractory = 3.2
            dropPunchEnv = 1.0
        }

        // 5. Active stunt exit evaluation.
        if (activeScene != FszScene.CORE_6D) {
            // BEAT_GRAVITY welcomes drops; other stunts cleanly snap back to CORE_6D on big drops.
            if (dropDetected && activeScene != FszScene.BEAT_GRAVITY) {
                transitionTo(FszScene.CORE_6D, isDropRelease = true)
                decayConfirmations(dt)
                updateSmoothWeights(dt, isManualLock = false)
                return
            }

            when (activeScene) {
                FszScene.ABYSS_VACUUM -> {
                    val pastMin = sceneElapsedSeconds >= ABYSS_MIN_SEC
                    val musicReturned = fastRelEnergy > 0.90 || kickRateHz > 1.9 || isHeavySubMoment
                    if (sceneElapsedSeconds >= ABYSS_MAX_SEC || (pastMin && musicReturned)) {
                        transitionTo(FszScene.CORE_6D, isDropRelease = musicReturned)
                    }
                }
                FszScene.UNDERWATER_DIVE -> {
                    val pastMin = sceneElapsedSeconds >= UNDERWATER_MIN_SEC
                    val surfaced = fastRelEnergy > 1.12 || kickRateHz > 2.2
                    if (sceneElapsedSeconds >= UNDERWATER_MAX_SEC || (pastMin && surfaced)) {
                        transitionTo(FszScene.CORE_6D, isDropRelease = surfaced)
                    }
                }
                FszScene.WHISPER_RUSH -> {
                    val pastMin = sceneElapsedSeconds >= WHISPER_MIN_SEC
                    val surged = fastRelEnergy > 1.18 || kickRateHz > 2.4 || vocalDominance < 0.14
                    if (sceneElapsedSeconds >= WHISPER_MAX_SEC || (pastMin && surged)) {
                        transitionTo(FszScene.CORE_6D, isDropRelease = false)
                    }
                }
                FszScene.HOLLOW_TWIN -> {
                    if (vocalOnsetRateHz > 3.9 || vocalSustain < 0.34) {
                        rapAbortSec += dt
                    } else {
                        rapAbortSec = max(0.0, rapAbortSec - dt * 2.0)
                    }
                    val isRapAbort = rapAbortSec >= 0.35
                    val pastMin = sceneElapsedSeconds >= HOLLOW_MIN_SEC
                    val vocalFaded = vocalDominance < 0.16 || isHeavySubMoment
                    if (isRapAbort || sceneElapsedSeconds >= HOLLOW_MAX_SEC || (pastMin && vocalFaded)) {
                        rapAbortSec = 0.0
                        transitionTo(FszScene.CORE_6D, isDropRelease = isRapAbort)
                    }
                }
                FszScene.BEAT_GRAVITY -> {
                    val pastMin = sceneElapsedSeconds >= GRAVITY_MIN_SEC
                    val beatStopped = kickRateHz < 0.7 && fastRelEnergy < 0.75
                    if (sceneElapsedSeconds >= GRAVITY_MAX_SEC || (pastMin && beatStopped)) {
                        transitionTo(FszScene.CORE_6D, isDropRelease = false)
                    }
                }
                FszScene.BAND_SURROUND -> {
                    val pastMin = sceneElapsedSeconds >= BAND_MIN_SEC
                    val bandDropped = vocalDominance < 0.14 || fastRelEnergy < 0.55
                    if (sceneElapsedSeconds >= BAND_MAX_SEC || (pastMin && bandDropped)) {
                        transitionTo(FszScene.CORE_6D, isDropRelease = false)
                    }
                }
                FszScene.STUDIO_MONITORS -> {
                    val pastMin = sceneElapsedSeconds >= STUDIO_MIN_SEC
                    val tooIntense = fastRelEnergy > 1.30 && kickRateHz > 2.6
                    if (sceneElapsedSeconds >= STUDIO_MAX_SEC || (pastMin && tooIntense)) {
                        transitionTo(FszScene.CORE_6D, isDropRelease = false)
                    }
                }
                FszScene.CORE_6D -> Unit
            }

            decayConfirmations(dt)
            updateSmoothWeights(dt, isManualLock = false)
            return
        }

        // 6. Currently in CORE_6D: accumulate confirmation hysteresis across all 7 signature scenes.
        //    Only gently relax thresholds after 22s of completely steady music (no 9-10s over-seasoning!).
        val steadyRelax = if (sceneElapsedSeconds > 22.0) 0.88 else 1.0
        val highRatio = medHigh / medFloor

        val abyssCond = !isHeavySubMoment &&
            kickRateHz < 1.30 &&
            total > 0.006 &&
            ((relEnergy < (0.70 / steadyRelax).coerceAtMost(0.78) && vocalDominance < 0.24 && subRatio < 0.26) || relEnergy < 0.42)
        confirmAbyss = updateConfirm(confirmAbyss, abyssCond && cdAbyss <= 0.0, dt)

        // UNDERWATER_DIVE ("Dưới nước"): dreamy warm bassy bridge / pre-drop with calmer highs,
        // surfacing dramatically on Drop!
        val underwaterCond = !isHeavySubMoment &&
            total > 0.012 &&
            subRatio >= 0.24 * steadyRelax &&
            highRatio < (0.18 / steadyRelax).coerceAtMost(0.22) &&
            vocalDominance < 0.28 &&
            kickRateHz < 1.85 &&
            relEnergy in 0.50..(0.96 / steadyRelax).coerceAtMost(1.02)
        confirmUnderwater = updateConfirm(confirmUnderwater, underwaterCond && cdUnderwater <= 0.0, dt)

        val gravityCond = fastRelEnergy >= 0.96 * steadyRelax &&
            (kickRateHz >= 1.45 * steadyRelax || (subRatio >= 0.28 && rhythmicMotion >= 1.35 * steadyRelax))
        confirmGravity = updateConfirm(confirmGravity, gravityCond && cdGravity <= 0.0, dt)

        // HOLLOW_TWIN ("Hát bè"): emotional sustained vocal chorus / bridge (strictly vetoed on rap/fast speech!).
        val hollowCond = !isFastRapOrPercussive &&
            !isHeavySubMoment &&
            midDominance >= 0.66 * steadyRelax &&
            vocalDominance >= 0.25 * steadyRelax &&
            vocalSustain >= 0.56 * steadyRelax &&
            vocalOnsetRateHz < 2.1 &&
            relEnergy in (0.82 * steadyRelax)..2.20
        confirmHollow = updateConfirm(confirmHollow, hollowCond && cdHollow <= 0.0, dt)

        // BAND_SURROUND ("Ngồi giữa ban nhạc"): clear lead vocal surrounded by genuinely wide stereo instruments!
        // Requires >= 35% stereo side energy (midDominance <= 0.65) so centered sustained vocals go to Hát bè.
        val bandCond = !isHeavySubMoment &&
            vocalDominance >= 0.20 * steadyRelax &&
            midDominance in 0.44..0.65 &&
            relEnergy in (0.75 * steadyRelax)..1.75
        confirmBand = updateConfirm(confirmBand, bandCond && cdBand <= 0.0, dt)

        // WHISPER_RUSH ("Sát tai"): soft intimate vocal passage.
        val whisperCond = !isHeavySubMoment &&
            vocalDominance >= 0.24 * steadyRelax &&
            vocalOnsetRateHz < 3.6 &&
            kickRateHz < 1.85 &&
            relEnergy in 0.38..(0.82 / steadyRelax).coerceAtMost(0.86)
        confirmWhisper = updateConfirm(confirmWhisper, whisperCond && cdWhisper <= 0.0, dt)

        // STUDIO_MONITORS ("Loa phòng thu trước mặt"): genuinely wide spacious instrumental / acoustic passage
        // (midDominance < 0.54 and subRatio < 0.26 so quiet breakdowns go to ABYSS and warm bass bridges go to UNDERWATER).
        val studioCond = !isHeavySubMoment &&
            midDominance < (0.54 / steadyRelax).coerceAtMost(0.57) &&
            vocalDominance < 0.24 &&
            subRatio < 0.26 &&
            kickRateHz < 2.0 &&
            relEnergy in 0.68..1.22
        confirmStudio = updateConfirm(confirmStudio, studioCond && cdStudio <= 0.0, dt)

        val urgentAbyss = relEnergy < 0.52 &&
            vocalDominance < 0.24 &&
            confirmAbyss >= 0.62 &&
            sceneElapsedSeconds >= CORE_EMERGENCY_ABYSS_SEC &&
            dropReleaseRemaining <= 0.0

        val reqBreatherSec = if (hasTriggeredAnyStunt) CORE_MIN_BREATHER_SEC else CORE_INITIAL_BREATHER_SEC
        val breatherDone = sceneElapsedSeconds >= reqBreatherSec && dropReleaseRemaining <= 0.0
        if (urgentAbyss) {
            transitionTo(FszScene.ABYSS_VACUUM, isDropRelease = false)
        } else if (breatherDone) {
            val triggered = when {
                confirmAbyss >= 0.75 -> { transitionTo(FszScene.ABYSS_VACUUM, isDropRelease = false); true }
                confirmUnderwater >= 0.78 -> { transitionTo(FszScene.UNDERWATER_DIVE, isDropRelease = false); true }
                confirmHollow >= 0.74 -> { transitionTo(FszScene.HOLLOW_TWIN, isDropRelease = false); true }
                confirmWhisper >= 0.78 -> { transitionTo(FszScene.WHISPER_RUSH, isDropRelease = false); true }
                confirmBand >= 0.85 -> { transitionTo(FszScene.BAND_SURROUND, isDropRelease = false); true }
                confirmGravity >= 0.70 -> { transitionTo(FszScene.BEAT_GRAVITY, isDropRelease = false); true }
                confirmStudio >= 0.80 -> { transitionTo(FszScene.STUDIO_MONITORS, isDropRelease = false); true }
                else -> false
            }

            // Gentle long-plateau guard (ONLY after 24s of completely flat audio when no storyboard exists):
            if (!triggered && sceneElapsedSeconds >= 24.0 && !isHeavySubMoment && total > 0.015) {
                val safePalette = ArrayList<FszScene>(4)
                if (!isFastRapOrPercussive && vocalDominance >= 0.24 && midDominance >= 0.60 && vocalSustain >= 0.54 && cdHollow <= 0.0) {
                    safePalette.add(FszScene.HOLLOW_TWIN)
                }
                if (vocalDominance >= 0.20 && cdBand <= 0.0) {
                    safePalette.add(FszScene.BAND_SURROUND)
                }
                if (vocalDominance >= 0.22 && kickRateHz < 1.75 && relEnergy <= 0.96 && cdWhisper <= 0.0) {
                    safePalette.add(FszScene.WHISPER_RUSH)
                }
                if (midDominance < 0.62 && kickRateHz < 1.9 && cdStudio <= 0.0) {
                    safePalette.add(FszScene.STUDIO_MONITORS)
                }
                if (kickRateHz >= 1.35 && cdGravity <= 0.0) {
                    safePalette.add(FszScene.BEAT_GRAVITY)
                }
                if (safePalette.isNotEmpty()) {
                    val pick = safePalette[lastAutoFallbackIdx % safePalette.size]
                    lastAutoFallbackIdx++
                    transitionTo(pick, isDropRelease = false)
                }
            }
        }

        updateSmoothWeights(dt, isManualLock = false)
    }

    private fun updateConfirm(current: Double, cond: Boolean, dt: Double): Double =
        if (cond) min(2.0, current + dt) else max(0.0, current - dt * 1.8)

    private fun transitionTo(next: FszScene, isDropRelease: Boolean) {
        val prev = activeScene
        if (prev == next) return
        when (prev) {
            FszScene.WHISPER_RUSH -> cdWhisper = STUNT_COOLDOWN_SEC
            FszScene.HOLLOW_TWIN -> cdHollow = STUNT_COOLDOWN_SEC
            FszScene.ABYSS_VACUUM -> cdAbyss = STUNT_COOLDOWN_SEC
            FszScene.UNDERWATER_DIVE -> cdUnderwater = STUNT_COOLDOWN_SEC
            FszScene.BEAT_GRAVITY -> cdGravity = STUNT_COOLDOWN_SEC
            FszScene.BAND_SURROUND -> cdBand = STUNT_COOLDOWN_SEC
            FszScene.STUDIO_MONITORS -> cdStudio = STUNT_COOLDOWN_SEC
            FszScene.CORE_6D -> Unit
        }
        activeScene = next
        sceneElapsedSeconds = 0.0
        rapAbortSec = 0.0
        if (isDropRelease) {
            dropReleaseRemaining = 0.85
        }
        if (next != FszScene.CORE_6D) {
            hasTriggeredAnyStunt = true
            confirmWhisper = 0.0; confirmHollow = 0.0; confirmAbyss = 0.0
            confirmUnderwater = 0.0; confirmGravity = 0.0; confirmBand = 0.0; confirmStudio = 0.0
        }
    }

    private fun decayConfirmations(dt: Double) {
        val decay = dt * 2.0
        confirmWhisper = max(0.0, confirmWhisper - decay)
        confirmHollow = max(0.0, confirmHollow - decay)
        confirmAbyss = max(0.0, confirmAbyss - decay)
        confirmUnderwater = max(0.0, confirmUnderwater - decay)
        confirmGravity = max(0.0, confirmGravity - decay)
        confirmBand = max(0.0, confirmBand - decay)
        confirmStudio = max(0.0, confirmStudio - decay)
    }

    private fun updateSmoothWeights(
        dt: Double,
        isManualLock: Boolean,
        plannedAbyssFrac: Double = -1.0,
    ) {
        val tCore = if (activeScene == FszScene.CORE_6D) 1.0 else 0.0
        val tWhisper = if (activeScene == FszScene.WHISPER_RUSH) 1.0 else 0.0
        val tHollow = if (activeScene == FszScene.HOLLOW_TWIN) 1.0 else 0.0
        val tAbyss = if (activeScene == FszScene.ABYSS_VACUUM) 1.0 else 0.0
        val tUnderwater = if (activeScene == FszScene.UNDERWATER_DIVE) 1.0 else 0.0
        val tGravity = if (activeScene == FszScene.BEAT_GRAVITY) 1.0 else 0.0
        val tBand = if (activeScene == FszScene.BAND_SURROUND) 1.0 else 0.0
        val tStudio = if (activeScene == FszScene.STUDIO_MONITORS) 1.0 else 0.0

        // Scene-tailored transition choreography:
        // - Drop release snaps clean in 0.13s (>99% clear by Beat 1 after 0.70s pre-drop lead!)
        // - Studio Solo & Beat Gravity lock in decisively (0.48s)
        // - Underwater plunges smoothly (0.65s); Whisper/Band embrace gently (0.85s)
        // - Hollow Twin choir swells organically (0.98s); Abyss pulls slowly into the void (1.30s)
        val tau = when {
            isManualLock -> 0.42
            dropReleaseRemaining > 0.0 && activeScene == FszScene.CORE_6D -> 0.13
            activeScene == FszScene.CORE_6D -> 0.88
            activeScene == FszScene.STUDIO_MONITORS -> 0.48
            activeScene == FszScene.BEAT_GRAVITY -> 0.48
            activeScene == FszScene.UNDERWATER_DIVE -> 0.65
            activeScene == FszScene.BAND_SURROUND -> 0.85
            activeScene == FszScene.WHISPER_RUSH -> 0.85
            activeScene == FszScene.HOLLOW_TWIN -> 0.98
            activeScene == FszScene.ABYSS_VACUUM -> 1.30
            else -> 0.95
        }
        val a = alpha(dt, tau)
        var c = wCore + a * (tCore - wCore)
        var wh = wWhisper + a * (tWhisper - wWhisper)
        var ho = wHollowTwin + a * (tHollow - wHollowTwin)
        var ab = wAbyss + a * (tAbyss - wAbyss)
        var uw = wUnderwater + a * (tUnderwater - wUnderwater)
        var gr = wBeatGravity + a * (tGravity - wBeatGravity)
        var ba = wBandSurround + a * (tBand - wBandSurround)
        var st = wStudioMonitors + a * (tStudio - wStudioMonitors)

        val sum = c + wh + ho + ab + uw + gr + ba + st
        if (sum > 1e-6) {
            val inv = 1.0 / sum
            c *= inv; wh *= inv; ho *= inv; ab *= inv; uw *= inv
            gr *= inv; ba *= inv; st *= inv
        } else {
            c = 1.0; wh = 0.0; ho = 0.0; ab = 0.0; uw = 0.0; gr = 0.0; ba = 0.0; st = 0.0
        }
        wCore = c; wWhisper = wh; wHollowTwin = ho; wAbyss = ab; wUnderwater = uw
        wBeatGravity = gr; wBandSurround = ba; wStudioMonitors = st

        // Inside ABYSS_VACUUM: stays deeply pulled-in during manual audition, breathes gracefully in Auto!
        // On Drop release, snaps abyssBreath back to 0.0 with tau=0.13s so Beat 1 sub-bass is 99%+ unobstructed!
        val targetAbyssBreath = if (activeScene == FszScene.ABYSS_VACUUM) {
            if (isManualLock) {
                1.0
            } else {
                val frac = if (plannedAbyssFrac >= 0.0) {
                    plannedAbyssFrac.coerceIn(0.0, 1.0)
                } else {
                    (sceneElapsedSeconds / ABYSS_MAX_SEC).coerceIn(0.0, 1.0)
                }
                min(1.0, sin(PI * frac) * 1.35).coerceIn(0.0, 1.0)
            }
        } else {
            0.0
        }
        val abyssBreathTau = if (dropReleaseRemaining > 0.0 && targetAbyssBreath == 0.0) 0.13 else 0.55
        abyssBreath += alpha(dt, abyssBreathTau) * (targetAbyssBreath - abyssBreath)

        // Exact 1.0x outer orbit cycle for every rotating scene; 0.0x freeze for stationary stages!
        val targetSpeed = when (activeScene) {
            FszScene.HOLLOW_TWIN, FszScene.STUDIO_MONITORS -> 0.0
            else -> (1.0 - (wHollowTwin + wStudioMonitors)).coerceIn(0.0, 1.0)
        }
        val speedTau = when {
            dropReleaseRemaining > 0.0 -> 0.14
            isManualLock -> 0.30
            else -> 0.45
        }
        speedMultiplier += alpha(dt, speedTau) * (targetSpeed - speedMultiplier)
        if (targetSpeed == 0.0 && speedMultiplier < 0.002) {
            speedMultiplier = 0.0
        }
    }

    private fun alpha(dt: Double, tauSeconds: Double): Double =
        1.0 - exp(-dt / max(1e-4, tauSeconds))
}
