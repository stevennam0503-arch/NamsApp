package com.example.eight_d_pulse_player

import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Spatial choreography scenes orchestrated by the `fsz` Music-Reactive Director.
 * Contains 1 home base (`CORE_6D`) + 7 distinct psychoacoustic signature effects.
 */
enum class FszScene(val wireName: String) {
    /** Razor-sharp 6-direction holographic foundation & Drop impact punch. */
    CORE_6D("core"),

    /** Bone-dry hyper-close ASMR ear-to-ear whisper sweep on intimate vocals. */
    WHISPER_RUSH("whisper"),

    /** Frozen 8D + 94% hollowed center vocal split into 2 distinct rear-neck singers. */
    HOLLOW_TWIN("hollowTwin"),

    /** Black-hole suction collapse into infinite distant reverb, snapping wide open on return. */
    ABYSS_VACUUM("abyss"),

    /** Real velocity-driven Doppler pitch-glide + counter-orbiting phantom collisions. */
    DOPPLER_VORTEX("doppler"),

    /** Overhead air dome + chest sub-bass gravity pulsing explosively on every kick hit. */
    BEAT_GRAVITY("beatGravity"),

    /** Phrase-gap capture bouncing crystalline vocal/snare shards Left -> Rear -> Right. */
    ORBIT_SHARDS("shards"),

    /** RACE crosstalk cancellation + hyper-wide room reflections pushing sound outside headphones. */
    OUT_OF_HEAD_HALO("halo");

    companion object {
        fun fromWireName(raw: String?): FszScene? = when (raw) {
            "core" -> CORE_6D
            "whisper" -> WHISPER_RUSH
            "hollowTwin" -> HOLLOW_TWIN
            "abyss" -> ABYSS_VACUUM
            "doppler" -> DOPPLER_VORTEX
            "beatGravity" -> BEAT_GRAVITY
            "shards" -> ORBIT_SHARDS
            "halo" -> OUT_OF_HEAD_HALO
            else -> null
        }
    }
}

/**
 * Zero-allocation, sample-rate-invariant real-time Music-Reactive Spatial Director for `fsz`.
 *
 * Orchestrates 7 distinct spatial effects around a crisp 6-direction `CORE_6D` anchor with:
 * - Warm-up (3.0s) & silence gate,
 * - Track-relative adaptive baselines (works on both dynamic acoustic & brickwalled mixes),
 * - Fast-rap syllable-rate veto (`HOLLOW_TWIN` strictly blocked on rapid rap),
 * - Drop emergency release (`0.32s` snap back to `CORE_6D` punch),
 * - Heavy-sub veto & per-stunt cooldowns for tasteful rotation,
 * - Instant manual audition lock (`lockedScene`) for A/B comparison in the Long-Press `fsz` Deck!
 */
internal class FszMusicDirector {

    companion object {
        private const val WARMUP_SECONDS = 3.0
        private const val SILENCE_RMS_THRESHOLD = 0.0045
        private const val SILENCE_EXIT_SECONDS = 0.65

        private const val CORE_MIN_BREATHER_SEC = 4.6
        private const val CORE_EMERGENCY_ABYSS_SEC = 2.6

        private const val WHISPER_MIN_SEC = 4.5
        private const val WHISPER_MAX_SEC = 8.2
        private const val HOLLOW_MIN_SEC = 4.2
        private const val HOLLOW_MAX_SEC = 7.6
        private const val ABYSS_MIN_SEC = 3.8
        private const val ABYSS_MAX_SEC = 7.8
        private const val DOPPLER_MIN_SEC = 3.2
        private const val DOPPLER_MAX_SEC = 5.4
        private const val GRAVITY_MIN_SEC = 4.5
        private const val GRAVITY_MAX_SEC = 8.0
        private const val SHARDS_MIN_SEC = 4.5
        private const val SHARDS_MAX_SEC = 8.2
        private const val HALO_MIN_SEC = 4.8
        private const val HALO_MAX_SEC = 8.5

        private const val STUNT_COOLDOWN_SEC = 18.0
    }

    /** Optional user audition lock from Long-Press `fsz` Deck (`null` = Auto Director). */
    @Volatile
    var lockedScene: FszScene? = null

    @Volatile
    var activeScene: FszScene = FszScene.CORE_6D
        private set

    // Normalized scene weights (sum == 1.0), volatile-readable by telemetry snapshot.
    @Volatile var wCore: Double = 1.0; private set
    @Volatile var wWhisper: Double = 0.0; private set
    @Volatile var wHollowTwin: Double = 0.0; private set
    @Volatile var wAbyss: Double = 0.0; private set
    @Volatile var wDoppler: Double = 0.0; private set
    @Volatile var wBeatGravity: Double = 0.0; private set
    @Volatile var wOrbitShards: Double = 0.0; private set
    @Volatile var wHalo: Double = 0.0; private set

    var speedMultiplier: Double = 1.0
        private set
    var dropPunchEnv: Double = 0.0
        private set
    var abyssBreath: Double = 0.0
        private set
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
    private var confirmDoppler: Double = 0.0
    private var confirmGravity: Double = 0.0
    private var confirmShards: Double = 0.0
    private var confirmHalo: Double = 0.0
    private var rapAbortSec: Double = 0.0

    private var cdWhisper: Double = 0.0
    private var cdHollow: Double = 0.0
    private var cdAbyss: Double = 0.0
    private var cdDoppler: Double = 0.0
    private var cdGravity: Double = 0.0
    private var cdShards: Double = 0.0
    private var cdHalo: Double = 0.0

    fun reset(clearLock: Boolean = false) {
        if (clearLock) {
            lockedScene = null
        }
        val initial = lockedScene ?: FszScene.CORE_6D
        activeScene = initial
        wCore = if (initial == FszScene.CORE_6D) 1.0 else 0.0
        wWhisper = if (initial == FszScene.WHISPER_RUSH) 1.0 else 0.0
        wHollowTwin = if (initial == FszScene.HOLLOW_TWIN) 1.0 else 0.0
        wAbyss = if (initial == FszScene.ABYSS_VACUUM) 1.0 else 0.0
        wDoppler = if (initial == FszScene.DOPPLER_VORTEX) 1.0 else 0.0
        wBeatGravity = if (initial == FszScene.BEAT_GRAVITY) 1.0 else 0.0
        wOrbitShards = if (initial == FszScene.ORBIT_SHARDS) 1.0 else 0.0
        wHalo = if (initial == FszScene.OUT_OF_HEAD_HALO) 1.0 else 0.0

        speedMultiplier = 1.0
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
        confirmDoppler = 0.0
        confirmGravity = 0.0
        confirmShards = 0.0
        confirmHalo = 0.0
        rapAbortSec = 0.0

        cdWhisper = 0.0
        cdHollow = 0.0
        cdAbyss = 0.0
        cdDoppler = 0.0
        cdGravity = 0.0
        cdShards = 0.0
        cdHalo = 0.0
    }

    /**
     * Snapshot read on the main thread ONLY while the Long-Press `fsz` Deck UI is open.
     */
    fun snapshotForUi(): Map<String, Any?> = mapOf(
        "activeScene" to activeScene.wireName,
        "lockedScene" to lockedScene?.wireName,
        "weights" to mapOf(
            FszScene.CORE_6D.wireName to wCore,
            FszScene.WHISPER_RUSH.wireName to wWhisper,
            FszScene.HOLLOW_TWIN.wireName to wHollowTwin,
            FszScene.ABYSS_VACUUM.wireName to wAbyss,
            FszScene.DOPPLER_VORTEX.wireName to wDoppler,
            FszScene.BEAT_GRAVITY.wireName to wBeatGravity,
            FszScene.ORBIT_SHARDS.wireName to wOrbitShards,
            FszScene.OUT_OF_HEAD_HALO.wireName to wHalo,
        ),
        "beatPulse" to beatPulse,
    )

    /**
     * Ingests a block's 5 raw acoustic RMS features and advances the choreography state machine.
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

        // Advance timers, cooldowns, and envelopes.
        sceneElapsedSeconds += dt
        cdWhisper = max(0.0, cdWhisper - dt)
        cdHollow = max(0.0, cdHollow - dt)
        cdAbyss = max(0.0, cdAbyss - dt)
        cdDoppler = max(0.0, cdDoppler - dt)
        cdGravity = max(0.0, cdGravity - dt)
        cdShards = max(0.0, cdShards - dt)
        cdHalo = max(0.0, cdHalo - dt)
        dropReleaseRemaining = max(0.0, dropReleaseRemaining - dt)
        dropRefractory = max(0.0, dropRefractory - dt)
        kickRefractory = max(0.0, kickRefractory - dt)
        vocRefractory = max(0.0, vocRefractory - dt)
        highRefractory = max(0.0, highRefractory - dt)
        dropPunchEnv *= exp(-dt / 1.5)
        beatPulse *= exp(-dt / 0.21)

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

        // Sub-bass kick transient detector (strict counter for Auto Director + sensitive pulse for BEAT_GRAVITY).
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

        // High-frequency riser / hi-hat / snare onset tracker.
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
        val energySlope = (fastRms - medRms) / baseFloor

        val midDominance = medMid / max(medMid + medSide, 0.012)
        val vocalRatio = medVoc / medFloor
        val vocalDominance = vocalRatio * midDominance
        val subRatio = medSub / medFloor
        val subSurge = fastSub / max(medSub, 0.008)
        val highRatio = fastHigh / max(fastRms, 0.015)
        val highRiseRatio = if (highRatio >= 0.09) fastHigh / max(slowHigh, 0.008) else 1.0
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
            // Note: BEAT_GRAVITY welcomes drops; all other stunts cleanly release to CORE_6D on big drops!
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
                FszScene.DOPPLER_VORTEX -> {
                    val pastMin = sceneElapsedSeconds >= DOPPLER_MIN_SEC
                    val calmed = rhythmicMotion < 1.0 && energySlope < -0.04
                    if (sceneElapsedSeconds >= DOPPLER_MAX_SEC || (pastMin && calmed)) {
                        transitionTo(FszScene.CORE_6D, isDropRelease = false)
                    }
                }
                FszScene.BEAT_GRAVITY -> {
                    val pastMin = sceneElapsedSeconds >= GRAVITY_MIN_SEC
                    val beatStopped = kickRateHz < 0.7 && fastRelEnergy < 0.75
                    if (sceneElapsedSeconds >= GRAVITY_MAX_SEC || (pastMin && beatStopped)) {
                        transitionTo(FszScene.CORE_6D, isDropRelease = false)
                    }
                }
                FszScene.ORBIT_SHARDS -> {
                    val pastMin = sceneElapsedSeconds >= SHARDS_MIN_SEC
                    val tooBusy = vocalOnsetRateHz > 4.4 || vocalDominance < 0.12
                    if (sceneElapsedSeconds >= SHARDS_MAX_SEC || (pastMin && tooBusy)) {
                        transitionTo(FszScene.CORE_6D, isDropRelease = false)
                    }
                }
                FszScene.OUT_OF_HEAD_HALO -> {
                    val pastMin = sceneElapsedSeconds >= HALO_MIN_SEC
                    val tooIntense = fastRelEnergy > 1.30 && kickRateHz > 2.6
                    if (sceneElapsedSeconds >= HALO_MAX_SEC || (pastMin && tooIntense)) {
                        transitionTo(FszScene.CORE_6D, isDropRelease = false)
                    }
                }
                FszScene.CORE_6D -> Unit
            }

            decayConfirmations(dt)
            updateSmoothWeights(dt, isManualLock = false)
            return
        }

        // 6. Currently in CORE_6D: accumulate confirmation hysteresis across all 7 stunts.
        val steadyRelax = if (sceneElapsedSeconds > 12.0) 0.85 else 1.0

        val abyssCond = !isHeavySubMoment &&
            kickRateHz < 1.30 &&
            total > 0.006 &&
            ((relEnergy < (0.70 / steadyRelax).coerceAtMost(0.78) && vocalDominance < 0.24) || relEnergy < 0.42)
        confirmAbyss = updateConfirm(confirmAbyss, abyssCond && cdAbyss <= 0.0, dt)

        val dopplerBuild = fastRelEnergy >= 0.72 * steadyRelax &&
            ((energySlope > 0.035 * steadyRelax) || (highRiseRatio > 1.15 * steadyRelax)) &&
            (rhythmicMotion >= 1.30 * steadyRelax || highOnsetRateHz >= 1.15 * steadyRelax)
        confirmDoppler = updateConfirm(confirmDoppler, dopplerBuild && cdDoppler <= 0.0, dt)

        val gravityCond = fastRelEnergy >= 0.96 * steadyRelax &&
            (kickRateHz >= 1.45 * steadyRelax || (subRatio >= 0.28 && rhythmicMotion >= 1.35 * steadyRelax))
        confirmGravity = updateConfirm(confirmGravity, gravityCond && cdGravity <= 0.0, dt)

        val hollowCond = !isFastRapOrPercussive &&
            !isHeavySubMoment &&
            vocalDominance >= 0.28 * steadyRelax &&
            vocalSustain >= 0.60 * steadyRelax &&
            vocalOnsetRateHz < 2.2 &&
            relEnergy in (0.85 * steadyRelax)..2.20
        confirmHollow = updateConfirm(confirmHollow, hollowCond && cdHollow <= 0.0, dt)

        val whisperCond = !isHeavySubMoment &&
            vocalDominance >= 0.24 * steadyRelax &&
            vocalOnsetRateHz < 3.6 &&
            kickRateHz < 1.85 &&
            relEnergy in 0.38..(0.80 / steadyRelax).coerceAtMost(0.86)
        confirmWhisper = updateConfirm(confirmWhisper, whisperCond && cdWhisper <= 0.0, dt)

        val shardsCond = !isHeavySubMoment &&
            vocalDominance >= 0.20 * steadyRelax &&
            vocalOnsetRateHz in 1.0..3.8 &&
            vocalSustain in 0.30..0.72 &&
            relEnergy in 0.72..1.40
        confirmShards = updateConfirm(confirmShards, shardsCond && cdShards <= 0.0, dt)

        // OUT_OF_HEAD_HALO triggers strictly on genuinely wide stereo lush passages (never steals ABYSS or normal pop!).
        val haloCond = !isHeavySubMoment &&
            midDominance < (0.55 / steadyRelax).coerceAtMost(0.58) &&
            vocalDominance < 0.24 &&
            kickRateHz < 2.0 &&
            relEnergy in 0.68..1.20
        confirmHalo = updateConfirm(confirmHalo, haloCond && cdHalo <= 0.0, dt)

        val urgentAbyss = relEnergy < 0.52 &&
            vocalDominance < 0.24 &&
            confirmAbyss >= 0.62 &&
            sceneElapsedSeconds >= CORE_EMERGENCY_ABYSS_SEC &&
            dropReleaseRemaining <= 0.0

        val breatherDone = sceneElapsedSeconds >= CORE_MIN_BREATHER_SEC && dropReleaseRemaining <= 0.0
        if (urgentAbyss) {
            transitionTo(FszScene.ABYSS_VACUUM, isDropRelease = false)
        } else if (breatherDone) {
            when {
                confirmDoppler >= 0.50 -> transitionTo(FszScene.DOPPLER_VORTEX, isDropRelease = false)
                confirmAbyss >= 0.70 -> transitionTo(FszScene.ABYSS_VACUUM, isDropRelease = false)
                confirmHollow >= 0.72 -> transitionTo(FszScene.HOLLOW_TWIN, isDropRelease = false)
                confirmWhisper >= 0.72 -> transitionTo(FszScene.WHISPER_RUSH, isDropRelease = false)
                confirmGravity >= 0.65 -> transitionTo(FszScene.BEAT_GRAVITY, isDropRelease = false)
                confirmShards >= 0.70 -> transitionTo(FszScene.ORBIT_SHARDS, isDropRelease = false)
                confirmHalo >= 0.75 -> transitionTo(FszScene.OUT_OF_HEAD_HALO, isDropRelease = false)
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
            FszScene.DOPPLER_VORTEX -> cdDoppler = STUNT_COOLDOWN_SEC
            FszScene.BEAT_GRAVITY -> cdGravity = STUNT_COOLDOWN_SEC
            FszScene.ORBIT_SHARDS -> cdShards = STUNT_COOLDOWN_SEC
            FszScene.OUT_OF_HEAD_HALO -> cdHalo = STUNT_COOLDOWN_SEC
            FszScene.CORE_6D -> Unit
        }
        activeScene = next
        sceneElapsedSeconds = 0.0
        rapAbortSec = 0.0
        if (isDropRelease) {
            dropReleaseRemaining = 0.85
        }
        if (next != FszScene.CORE_6D) {
            confirmWhisper = 0.0; confirmHollow = 0.0; confirmAbyss = 0.0
            confirmDoppler = 0.0; confirmGravity = 0.0; confirmShards = 0.0; confirmHalo = 0.0
        }
    }

    private fun decayConfirmations(dt: Double) {
        val decay = dt * 2.0
        confirmWhisper = max(0.0, confirmWhisper - decay)
        confirmHollow = max(0.0, confirmHollow - decay)
        confirmAbyss = max(0.0, confirmAbyss - decay)
        confirmDoppler = max(0.0, confirmDoppler - decay)
        confirmGravity = max(0.0, confirmGravity - decay)
        confirmShards = max(0.0, confirmShards - decay)
        confirmHalo = max(0.0, confirmHalo - decay)
        rapAbortSec = max(0.0, rapAbortSec - decay)
    }

    private fun updateSmoothWeights(dt: Double, isManualLock: Boolean) {
        val tCore = if (activeScene == FszScene.CORE_6D) 1.0 else 0.0
        val tWhisper = if (activeScene == FszScene.WHISPER_RUSH) 1.0 else 0.0
        val tHollow = if (activeScene == FszScene.HOLLOW_TWIN) 1.0 else 0.0
        val tAbyss = if (activeScene == FszScene.ABYSS_VACUUM) 1.0 else 0.0
        val tDoppler = if (activeScene == FszScene.DOPPLER_VORTEX) 1.0 else 0.0
        val tGravity = if (activeScene == FszScene.BEAT_GRAVITY) 1.0 else 0.0
        val tShards = if (activeScene == FszScene.ORBIT_SHARDS) 1.0 else 0.0
        val tHalo = if (activeScene == FszScene.OUT_OF_HEAD_HALO) 1.0 else 0.0

        val tau = when {
            isManualLock -> 0.42 // Snappy audition switching when comparing tiles manually!
            dropReleaseRemaining > 0.0 && activeScene == FszScene.CORE_6D -> 0.30
            activeScene == FszScene.CORE_6D -> 0.78
            activeScene == FszScene.DOPPLER_VORTEX -> 0.70
            activeScene == FszScene.ABYSS_VACUUM -> 1.10
            else -> 1.05
        }
        val a = alpha(dt, tau)
        var c = wCore + a * (tCore - wCore)
        var wh = wWhisper + a * (tWhisper - wWhisper)
        var ho = wHollowTwin + a * (tHollow - wHollowTwin)
        var ab = wAbyss + a * (tAbyss - wAbyss)
        var dp = wDoppler + a * (tDoppler - wDoppler)
        var gr = wBeatGravity + a * (tGravity - wBeatGravity)
        var sh = wOrbitShards + a * (tShards - wOrbitShards)
        var ha = wHalo + a * (tHalo - wHalo)

        val sum = c + wh + ho + ab + dp + gr + sh + ha
        if (sum > 1e-6) {
            val inv = 1.0 / sum
            c *= inv; wh *= inv; ho *= inv; ab *= inv
            dp *= inv; gr *= inv; sh *= inv; ha *= inv
        } else {
            c = 1.0; wh = 0.0; ho = 0.0; ab = 0.0; dp = 0.0; gr = 0.0; sh = 0.0; ha = 0.0
        }
        wCore = c; wWhisper = wh; wHollowTwin = ho; wAbyss = ab
        wDoppler = dp; wBeatGravity = gr; wOrbitShards = sh; wHalo = ha

        // Inside ABYSS_VACUUM: stays deeply pulled-in during manual audition, breathes gracefully in Auto!
        val targetAbyssBreath = if (activeScene == FszScene.ABYSS_VACUUM) {
            if (isManualLock) {
                1.0
            } else {
                val frac = (sceneElapsedSeconds / ABYSS_MAX_SEC).coerceIn(0.0, 1.0)
                // Quick dramatic suction pull in first 1.2s, holds deep, then releases cleanly!
                min(1.0, sin(PI * frac) * 1.35).coerceIn(0.0, 1.0)
            }
        } else {
            0.0
        }
        abyssBreath += alpha(dt, 0.55) * (targetAbyssBreath - abyssBreath)

        // Scene-tailored orbit velocity:
        // - HOLLOW_TWIN freezes 8D completely (0.02x) so 2 rear singers shine on a rock-steady stage!
        // - DOPPLER_VORTEX whips up to 5.0x for real physical Doppler pitch shift!
        // - ORBIT_SHARDS & OUT_OF_HEAD_HALO keep gentle serene motion (0.45x / 0.35x).
        val dopplerRamp = if (activeScene == FszScene.DOPPLER_VORTEX) {
            if (isManualLock) 4.4 else (2.4 + 2.6 * (sceneElapsedSeconds / 1.8).coerceIn(0.0, 1.0))
        } else {
            1.0
        }
        val targetSpeed = when (activeScene) {
            FszScene.HOLLOW_TWIN -> 0.02
            FszScene.DOPPLER_VORTEX -> dopplerRamp
            FszScene.BEAT_GRAVITY -> 0.55
            FszScene.ORBIT_SHARDS -> 0.42
            FszScene.OUT_OF_HEAD_HALO -> 0.32
            else ->
                1.0 * wCore +
                    0.72 * wWhisper +
                    0.50 * wAbyss +
                    0.02 * wHollowTwin +
                    dopplerRamp * wDoppler +
                    0.55 * wBeatGravity +
                    0.42 * wOrbitShards +
                    0.32 * wHalo
        }
        val speedTau = when {
            dropReleaseRemaining > 0.0 -> 0.24
            isManualLock -> 0.32
            activeScene == FszScene.HOLLOW_TWIN || activeScene == FszScene.DOPPLER_VORTEX -> 0.40
            else -> 0.62
        }
        speedMultiplier += alpha(dt, speedTau) * (targetSpeed - speedMultiplier)
    }

    private fun alpha(dt: Double, tauSeconds: Double): Double =
        1.0 - exp(-dt / max(1e-4, tauSeconds))
}
