package com.example.eight_d_pulse_player

import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Spatial choreography scenes orchestrated by the `fsz` Music-Reactive Director.
 */
enum class FszScene {
    /** Razor-sharp 6-direction holographic foundation & Drop impact punch (~55-60% dwell). */
    CORE_6D,

    /** Expansive far-horizon orbit on quiet Intros / Breakdowns / Bridges. */
    VOID_PULL,

    /** Bone-dry hyper-close ASMR ear-to-ear whisper sweep on intimate vocals. */
    WHISPER_RUSH,

    /** Decorrelated dual singers harmonizing behind left & right neck (sustained vocals only). */
    DUAL_REAR_GHOST,

    /** High-speed spin + 3 orbiting spatial afterimage echoes on build-ups / risers. */
    MIRAGE_SPIN,
}

/**
 * Zero-allocation, sample-rate-invariant real-time Music-Reactive Spatial Director for `fsz`.
 *
 * Philosophy ("Có gu / Tiết chế"):
 * - Spends ~55-60% of playback grounded in crisp 6-direction `CORE_6D` so every stunt hits
 *   with genuine goosebumps instead of listener fatigue.
 * - Uses adaptive track-relative baselines (works on both dynamic acoustic & brickwalled EDM).
 * - Enforces strict anti-vibe-killer guardrails:
 *   1. Song warm-up (3.0s) & silence gate (prevents cold-start glitches & fade-out misfires).
 *   2. Fast-Rap / Percussion syllable-rate veto (NEVER blurs rapid lyrics with vocal doubling).
 *   3. Drop-impact emergency release (immediately clears stunts in ~0.35s so drops slam clean).
 *   4. Heavy-sub veto (never thins out massive 808/bass-drop solos).
 *   5. Per-stunt cooldowns, mandatory `CORE_6D` breathers, and confirmation hysteresis.
 */
internal class FszMusicDirector {

    companion object {
        private const val WARMUP_SECONDS = 3.0
        private const val SILENCE_RMS_THRESHOLD = 0.0045
        private const val SILENCE_EXIT_SECONDS = 0.65

        private const val CORE_MIN_BREATHER_SEC = 5.0
        private const val CORE_EMERGENCY_VOID_SEC = 2.6

        private const val VOID_MIN_SEC = 4.0
        private const val VOID_MAX_SEC = 8.8
        private const val VOID_COOLDOWN_SEC = 16.0

        private const val WHISPER_MIN_SEC = 4.5
        private const val WHISPER_MAX_SEC = 8.2
        private const val WHISPER_COOLDOWN_SEC = 16.0

        private const val GHOST_MIN_SEC = 4.2
        private const val GHOST_MAX_SEC = 7.5
        private const val GHOST_COOLDOWN_SEC = 18.0

        private const val MIRAGE_MIN_SEC = 3.2
        private const val MIRAGE_MAX_SEC = 5.5
        private const val MIRAGE_COOLDOWN_SEC = 15.0
    }

    // Active scene & smooth normalized output weights (sum == 1.0).
    var activeScene: FszScene = FszScene.CORE_6D
        private set

    var wCore: Double = 1.0
        private set
    var wVoid: Double = 0.0
        private set
    var wWhisper: Double = 0.0
        private set
    var wGhost: Double = 0.0
        private set
    var wMirage: Double = 0.0
        private set

    var speedMultiplier: Double = 1.0
        private set
    var dropPunchEnv: Double = 0.0
        private set

    /** Smooth bell-shaped breathing arc (0..1) inside VOID_PULL so expansion feels graceful. */
    var voidBreath: Double = 0.0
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
    private var voidConfirmSec: Double = 0.0
    private var whisperConfirmSec: Double = 0.0
    private var ghostConfirmSec: Double = 0.0
    private var mirageConfirmSec: Double = 0.0
    private var rapAbortSec: Double = 0.0

    private var voidCooldown: Double = 0.0
    private var whisperCooldown: Double = 0.0
    private var ghostCooldown: Double = 0.0
    private var mirageCooldown: Double = 0.0

    fun reset() {
        activeScene = FszScene.CORE_6D
        wCore = 1.0
        wVoid = 0.0
        wWhisper = 0.0
        wGhost = 0.0
        wMirage = 0.0
        speedMultiplier = 1.0
        dropPunchEnv = 0.0
        voidBreath = 0.0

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

        voidConfirmSec = 0.0
        whisperConfirmSec = 0.0
        ghostConfirmSec = 0.0
        mirageConfirmSec = 0.0
        rapAbortSec = 0.0

        voidCooldown = 0.0
        whisperCooldown = 0.0
        ghostCooldown = 0.0
        mirageCooldown = 0.0
    }

    /**
     * Ingests a block's 5 acoustic RMS features and advances the choreography state machine.
     */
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

        // Advance timers & cooldowns.
        sceneElapsedSeconds += dt
        voidCooldown = max(0.0, voidCooldown - dt)
        whisperCooldown = max(0.0, whisperCooldown - dt)
        ghostCooldown = max(0.0, ghostCooldown - dt)
        mirageCooldown = max(0.0, mirageCooldown - dt)
        dropReleaseRemaining = max(0.0, dropReleaseRemaining - dt)
        dropRefractory = max(0.0, dropRefractory - dt)
        kickRefractory = max(0.0, kickRefractory - dt)
        vocRefractory = max(0.0, vocRefractory - dt)
        highRefractory = max(0.0, highRefractory - dt)
        dropPunchEnv *= exp(-dt / 1.6)

        // 1. Silence Gate: freeze adaptive baselines and relax gently to CORE_6D during silence.
        if (total < SILENCE_RMS_THRESHOLD) {
            silenceSeconds += dt
            kickRateHz *= exp(-dt / 1.2)
            vocalOnsetRateHz *= exp(-dt / 1.2)
            highOnsetRateHz *= exp(-dt / 1.2)
            decayConfirmations(dt)
            if (silenceSeconds >= SILENCE_EXIT_SECONDS && activeScene != FszScene.CORE_6D) {
                transitionTo(FszScene.CORE_6D, isDropRelease = false)
            }
            updateSmoothWeights(dt)
            return
        }
        silenceSeconds = 0.0

        // First audible sample seeds envelopes cleanly so startup doesn't look like a fake drop.
        if (activeAudioSeconds == 0.0) {
            fastRms = total
            medRms = total
            slowBaselineRms = max(total, 0.02)
            medMid = mid
            medSide = side
            fastSub = sub
            refSub = sub
            medSub = sub
            slowSub = max(sub, 0.008)
            fastVoc = voc
            refVoc = voc
            medVoc = voc
            vocPeakHold = max(voc, 0.01)
            vocSmoothShort = voc
            fastHigh = high
            refHigh = high
            medHigh = high
            slowHigh = max(high, 0.006)
        }
        activeAudioSeconds += dt

        // 2. Multi-timescale exponential smoothing (faster baseline lock during 3.0s warm-up).
        val inWarmup = activeAudioSeconds < WARMUP_SECONDS
        val aFast = alpha(dt, 0.09)
        val aMed = alpha(dt, 1.05)
        val aSlow = alpha(dt, if (inWarmup) 1.2 else 13.0)
        val aSubFast = alpha(dt, 0.035)
        val aSubRef = alpha(dt, 0.26)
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

        // Sub-bass onset detection using ripple-free 35ms vs 260ms envelopes
        // (ignores steady sustained bass notes, catches real kick drum transients even on mastered mixes!).
        fastSub += aSubFast * (sub - fastSub)
        refSub += aSubRef * (sub - refSub)
        val kickFired = kickRefractory <= 0.0 &&
            fastSub > refSub * 1.24 &&
            fastSub > max(slowSub * 0.60, 0.010)
        if (kickFired) {
            kickRefractory = 0.14
        }
        kickRateHz = kickRateHz * exp(-dt / 2.0) + (if (kickFired) 0.5 else 0.0)
        medSub += aMed * (sub - medSub)
        slowSub += aSubSlow * (sub - slowSub)

        // Vocal syllable onset & sustain tracker (ripple-free 20ms vs 160ms:
        // ignores steady baritone vocal pitch cycles, catches real rapid-fire rap syllables!).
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

        // High-frequency riser / hi-hat / snare onset tracker (ripple-free 30ms vs 220ms).
        fastHigh += aHighFast * (high - fastHigh)
        refHigh += aHighRef * (high - refHigh)
        val highFired = highRefractory <= 0.0 &&
            fastHigh > refHigh * 1.25 &&
            fastHigh > max(slowHigh * 0.62, 0.005)
        if (highFired) {
            highRefractory = 0.080
        }
        highOnsetRateHz = highOnsetRateHz * exp(-dt / 1.6) + (if (highFired) (1.0 / 1.6) else 0.0)
        medHigh += aMed * (high - medHigh)
        slowHigh += aHighSlow * (high - slowHigh)

        if (inWarmup) {
            decayConfirmations(dt)
            updateSmoothWeights(dt)
            return
        }

        // 3. Derived musical descriptors (track-relative so brickwalled mixes still read clearly!).
        val baseFloor = max(slowBaselineRms, 0.015)
        val medFloor = max(medRms, 0.015)
        val relEnergy = medRms / baseFloor
        val fastRelEnergy = fastRms / baseFloor
        val surgeRatio = fastRms / medFloor
        val energySlope = (fastRms - medRms) / baseFloor

        val midDominance = medMid / max(medMid + medSide, 0.012)
        val vocalRatio = medVoc / medFloor
        val vocalDominance = vocalRatio * midDominance
        val subRatio = medSub / medFloor
        val subSurge = fastSub / max(medSub, 0.008)
        val highRatio = fastHigh / max(fastRms, 0.015)
        val highRiseRatio = if (highRatio >= 0.10) fastHigh / max(slowHigh, 0.008) else 1.0
        val rhythmicMotion = kickRateHz + highOnsetRateHz

        // 4. Hard Anti-Vibe-Killer Vetoes.
        val isFastRapOrPercussive = (vocalOnsetRateHz > 3.5) || (vocalSustain < 0.40)
        val isHeavySubMoment = (subRatio > 0.56) && (fastRelEnergy > 0.90)
        val dropDetected = dropRefractory <= 0.0 &&
            surgeRatio > 1.40 &&
            medRms > 0.016 &&
            (subSurge > 1.48 || fastRelEnergy > 1.24)
        if (dropDetected) {
            dropRefractory = 3.2
            dropPunchEnv = 1.0
        }

        // 5. Evaluate active stunt exit rules first.
        if (activeScene != FszScene.CORE_6D) {
            if (dropDetected) {
                transitionTo(FszScene.CORE_6D, isDropRelease = true)
                decayConfirmations(dt)
                updateSmoothWeights(dt)
                return
            }

            when (activeScene) {
                FszScene.VOID_PULL -> {
                    val pastMin = sceneElapsedSeconds >= VOID_MIN_SEC
                    val musicReturned = fastRelEnergy > 0.92 || kickRateHz > 2.0 || isHeavySubMoment
                    if (sceneElapsedSeconds >= VOID_MAX_SEC || (pastMin && musicReturned)) {
                        transitionTo(FszScene.CORE_6D, isDropRelease = false)
                    }
                }
                FszScene.WHISPER_RUSH -> {
                    val pastMin = sceneElapsedSeconds >= WHISPER_MIN_SEC
                    val intensitySurged = fastRelEnergy > 1.18 || kickRateHz > 2.5 || vocalDominance < 0.14
                    if (sceneElapsedSeconds >= WHISPER_MAX_SEC || (pastMin && intensitySurged)) {
                        transitionTo(FszScene.CORE_6D, isDropRelease = false)
                    }
                }
                FszScene.DUAL_REAR_GHOST -> {
                    // Instant anti-rap safety duck if fast syllables break out mid-phrase!
                    if (vocalOnsetRateHz > 3.9 || vocalSustain < 0.34) {
                        rapAbortSec += dt
                    } else {
                        rapAbortSec = max(0.0, rapAbortSec - dt * 2.0)
                    }
                    val isRapAbort = rapAbortSec >= 0.35
                    val pastMin = sceneElapsedSeconds >= GHOST_MIN_SEC
                    val vocalFaded = vocalDominance < 0.16 || isHeavySubMoment
                    if (isRapAbort || sceneElapsedSeconds >= GHOST_MAX_SEC || (pastMin && vocalFaded)) {
                        rapAbortSec = 0.0
                        transitionTo(FszScene.CORE_6D, isDropRelease = isRapAbort)
                    }
                }
                FszScene.MIRAGE_SPIN -> {
                    val pastMin = sceneElapsedSeconds >= MIRAGE_MIN_SEC
                    val motionCollapsed = rhythmicMotion < 1.1 && energySlope < -0.04
                    if (sceneElapsedSeconds >= MIRAGE_MAX_SEC || (pastMin && motionCollapsed)) {
                        transitionTo(FszScene.CORE_6D, isDropRelease = false)
                    }
                }
                FszScene.CORE_6D -> Unit
            }

            decayConfirmations(dt)
            updateSmoothWeights(dt)
            return
        }

        // 6. Currently in CORE_6D: accumulate confirmation hysteresis for musically earned stunts.
        // Gentle threshold relaxation after 14s in CORE_6D keeps steady compressed tracks alive
        // while still strictly honoring Rap & Heavy-Sub vetoes!
        val steadyRelax = if (sceneElapsedSeconds > 14.0) 0.86 else 1.0

        val voidCond = !isHeavySubMoment &&
            kickRateHz < 1.35 &&
            total > 0.006 &&
            ((relEnergy < (0.72 / steadyRelax).coerceAtMost(0.80) && vocalDominance < 0.24) || relEnergy < 0.42)
        voidConfirmSec = if (voidCond && voidCooldown <= 0.0) {
            min(2.0, voidConfirmSec + dt)
        } else {
            max(0.0, voidConfirmSec - dt * 1.8)
        }

        // Trigger MIRAGE_SPIN on EITHER (a) rising build-up/riser OR (b) energetic rhythmic drive/hook
        // so listeners actually experience vivid high-speed afterimages on real mastered songs!
        val mirageBuildUp = fastRelEnergy >= 0.72 * steadyRelax &&
            ((energySlope > 0.035 * steadyRelax) || (highRiseRatio > 1.15 * steadyRelax)) &&
            (rhythmicMotion >= 1.30 * steadyRelax || highOnsetRateHz >= 1.15 * steadyRelax)
        val mirageEnergeticDrive = fastRelEnergy >= 1.04 * steadyRelax &&
            (rhythmicMotion >= 1.65 * steadyRelax || (highRatio >= 0.12 && highOnsetRateHz >= 1.35 * steadyRelax))
        val mirageCond = mirageBuildUp || mirageEnergeticDrive
        mirageConfirmSec = if (mirageCond && mirageCooldown <= 0.0) {
            min(2.0, mirageConfirmSec + dt)
        } else {
            max(0.0, mirageConfirmSec - dt * 1.8)
        }

        val ghostCond = !isFastRapOrPercussive &&
            !isHeavySubMoment &&
            vocalDominance >= 0.28 * steadyRelax &&
            vocalSustain >= 0.54 * steadyRelax &&
            relEnergy in (0.84 * steadyRelax)..2.20
        ghostConfirmSec = if (ghostCond && ghostCooldown <= 0.0) {
            min(2.0, ghostConfirmSec + dt)
        } else {
            max(0.0, ghostConfirmSec - dt * 1.8)
        }

        val whisperCond = !isHeavySubMoment &&
            vocalDominance >= 0.24 * steadyRelax &&
            vocalOnsetRateHz < 4.2 &&
            kickRateHz < 1.85 &&
            relEnergy in 0.42..(0.90 / steadyRelax).coerceAtMost(0.98)
        whisperConfirmSec = if (whisperCond && whisperCooldown <= 0.0) {
            min(2.0, whisperConfirmSec + dt)
        } else {
            max(0.0, whisperConfirmSec - dt * 1.8)
        }

        // Urgent quiet instrumental breakdown can enter VOID_PULL slightly earlier than normal breather.
        val urgentVoid = relEnergy < 0.54 &&
            vocalDominance < 0.24 &&
            voidConfirmSec >= 0.65 &&
            sceneElapsedSeconds >= CORE_EMERGENCY_VOID_SEC &&
            dropReleaseRemaining <= 0.0

        val breatherDone = sceneElapsedSeconds >= CORE_MIN_BREATHER_SEC && dropReleaseRemaining <= 0.0
        if (urgentVoid) {
            transitionTo(FszScene.VOID_PULL, isDropRelease = false)
        } else if (breatherDone) {
            when {
                mirageConfirmSec >= 0.50 -> transitionTo(FszScene.MIRAGE_SPIN, isDropRelease = false)
                voidConfirmSec >= 0.72 -> transitionTo(FszScene.VOID_PULL, isDropRelease = false)
                ghostConfirmSec >= 0.75 -> transitionTo(FszScene.DUAL_REAR_GHOST, isDropRelease = false)
                whisperConfirmSec >= 0.75 -> transitionTo(FszScene.WHISPER_RUSH, isDropRelease = false)
            }
        }

        updateSmoothWeights(dt)
    }

    private fun transitionTo(next: FszScene, isDropRelease: Boolean) {
        val prev = activeScene
        if (prev == next) return
        when (prev) {
            FszScene.VOID_PULL -> voidCooldown = VOID_COOLDOWN_SEC
            FszScene.WHISPER_RUSH -> whisperCooldown = WHISPER_COOLDOWN_SEC
            FszScene.DUAL_REAR_GHOST -> ghostCooldown = GHOST_COOLDOWN_SEC
            FszScene.MIRAGE_SPIN -> mirageCooldown = MIRAGE_COOLDOWN_SEC
            FszScene.CORE_6D -> Unit
        }
        activeScene = next
        sceneElapsedSeconds = 0.0
        rapAbortSec = 0.0
        if (isDropRelease) {
            dropReleaseRemaining = 0.90
        }
        if (next != FszScene.CORE_6D) {
            voidConfirmSec = 0.0
            whisperConfirmSec = 0.0
            ghostConfirmSec = 0.0
            mirageConfirmSec = 0.0
        }
    }

    private fun decayConfirmations(dt: Double) {
        val decay = dt * 2.0
        voidConfirmSec = max(0.0, voidConfirmSec - decay)
        whisperConfirmSec = max(0.0, whisperConfirmSec - decay)
        ghostConfirmSec = max(0.0, ghostConfirmSec - decay)
        mirageConfirmSec = max(0.0, mirageConfirmSec - decay)
        rapAbortSec = max(0.0, rapAbortSec - decay)
    }

    private fun updateSmoothWeights(dt: Double) {
        val tCore = if (activeScene == FszScene.CORE_6D) 1.0 else 0.0
        val tVoid = if (activeScene == FszScene.VOID_PULL) 1.0 else 0.0
        val tWhisper = if (activeScene == FszScene.WHISPER_RUSH) 1.0 else 0.0
        val tGhost = if (activeScene == FszScene.DUAL_REAR_GHOST) 1.0 else 0.0
        val tMirage = if (activeScene == FszScene.MIRAGE_SPIN) 1.0 else 0.0

        val tau = when {
            dropReleaseRemaining > 0.0 && activeScene == FszScene.CORE_6D -> 0.32
            activeScene == FszScene.CORE_6D -> 0.85
            activeScene == FszScene.MIRAGE_SPIN -> 0.80
            else -> 1.25
        }
        val a = alpha(dt, tau)
        wCore += a * (tCore - wCore)
        wVoid += a * (tVoid - wVoid)
        wWhisper += a * (tWhisper - wWhisper)
        wGhost += a * (tGhost - wGhost)
        wMirage += a * (tMirage - wMirage)

        val sum = wCore + wVoid + wWhisper + wGhost + wMirage
        if (sum > 1e-6) {
            val inv = 1.0 / sum
            wCore *= inv
            wVoid *= inv
            wWhisper *= inv
            wGhost *= inv
            wMirage *= inv
        } else {
            wCore = 1.0; wVoid = 0.0; wWhisper = 0.0; wGhost = 0.0; wMirage = 0.0
        }

        // Graceful breathing arc inside VOID_PULL (expands outward to apex, then floats smoothly back in).
        val targetVoidBreath = if (activeScene == FszScene.VOID_PULL) {
            val frac = (sceneElapsedSeconds / VOID_MAX_SEC).coerceIn(0.0, 1.0)
            kotlin.math.sin(kotlin.math.PI * frac).coerceIn(0.0, 1.0)
        } else {
            0.0
        }
        voidBreath += alpha(dt, 0.85) * (targetVoidBreath - voidBreath)

        // Elastic speed choreographer:
        // - DUAL_REAR_GHOST freezes 8D spin (0.06x) so the 2 rear singers shine on a rock-steady stage!
        // - MIRAGE_SPIN whips up smoothly from 2.2x -> 5.2x for unmistakable lightning afterimages!
        // - VOID_PULL glides serenely across the horizon (0.58x).
        val mirageRamp = if (activeScene == FszScene.MIRAGE_SPIN) {
            val progress = (sceneElapsedSeconds / 1.8).coerceIn(0.0, 1.0)
            2.2 + 3.0 * progress
        } else {
            1.0
        }
        val targetSpeed = when (activeScene) {
            FszScene.DUAL_REAR_GHOST -> 0.04
            FszScene.MIRAGE_SPIN -> mirageRamp
            else ->
                1.0 * wCore +
                    0.58 * wVoid +
                    0.72 * wWhisper +
                    0.04 * wGhost +
                    mirageRamp * wMirage
        }
        val speedTau = when {
            dropReleaseRemaining > 0.0 -> 0.25
            activeScene == FszScene.MIRAGE_SPIN -> 0.45
            activeScene == FszScene.DUAL_REAR_GHOST -> 0.45
            else -> 0.65
        }
        speedMultiplier += alpha(dt, speedTau) * (targetSpeed - speedMultiplier)
    }

    private fun alpha(dt: Double, tauSeconds: Double): Double =
        1.0 - exp(-dt / max(1e-4, tauSeconds))
}
