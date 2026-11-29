package com.example.eight_d_pulse_player

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.log10
import kotlin.math.log2
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

enum class SpatialOutputProfile {
    AUTO,
    HEADPHONES,
    CAR,
    SPEAKER,
    TWS;

    companion object {
        fun fromWireName(raw: String?): SpatialOutputProfile = when (raw) {
            "headphones" -> HEADPHONES
            "car" -> CAR
            "speaker" -> SPEAKER
            "tws" -> TWS
            else -> AUTO
        }
    }
}

enum class SpatialPatternKind {
    ORBIT,
    DOME,
    FIGURE_EIGHT,
    SWAY,
    STUDIO_STAGE,
    WILD_BREEZE,
    FSZ;

    companion object {
        fun fromWireName(raw: String?): SpatialPatternKind = when (raw) {
            "dome" -> DOME
            "figureEight" -> FIGURE_EIGHT
            "sway" -> SWAY
            "studioStage" -> STUDIO_STAGE
            "wildBreeze" -> WILD_BREEZE
            "fsz" -> FSZ
            else -> ORBIT
        }
    }
}

enum class SpatialCarSeat {
    CENTER,
    DRIVER,
    PASSENGER;

    companion object {
        fun fromWireName(raw: String?): SpatialCarSeat = when (raw) {
            "driver" -> DRIVER
            "passenger" -> PASSENGER
            else -> CENTER
        }
    }
}

enum class SpatialLiveRoomPreset {
    SMALL_CLUB,
    LIVE_HALL,
    OPEN_STAGE,
    SLOWED_REVERB,
    NIGHTCORE,
    UNDERWATER;

    companion object {
        fun fromWireName(raw: String?): SpatialLiveRoomPreset = when (raw) {
            "smallClub" -> SMALL_CLUB
            "openStage" -> OPEN_STAGE
            "slowedReverb" -> SLOWED_REVERB
            "nightcore" -> NIGHTCORE
            "underwater" -> UNDERWATER
            else -> LIVE_HALL
        }
    }
}

enum class SpatialLiveTonePreset {
    BALANCED,
    ACOUSTIC,
    BASS_BOOST;

    companion object {
        fun fromWireName(raw: String?): SpatialLiveTonePreset = when (raw) {
            "acoustic" -> ACOUSTIC
            "bassBoost" -> BASS_BOOST
            else -> BALANCED
        }
    }
}

/**
 * Immutable snapshot passed lock-free (@Volatile) from the Android main thread
 * to the ExoPlayer audio rendering thread.
 */
data class SpatialConfigSnapshot(
    val eightDEnabled: Boolean = false,
    val liveSpaceEnabled: Boolean = false,
    val outputProfile: SpatialOutputProfile = SpatialOutputProfile.AUTO,
    val spatialPattern: SpatialPatternKind = SpatialPatternKind.ORBIT,
    val orbitSpeedSeconds: Int = 7,
    val orbitRadius: Double = 1.0,
    val spatialDepth: Double = 1.0,
    val panWidth: Double = 0.85,
    val warmthDb: Double = 0.0,
    val carSeatPosition: SpatialCarSeat = SpatialCarSeat.CENTER,
    val liveSpacePreset: SpatialLiveRoomPreset = SpatialLiveRoomPreset.LIVE_HALL,
    val liveSpaceTone: SpatialLiveTonePreset = SpatialLiveTonePreset.BALANCED,
    val liveSpaceWidth: Double = 0.51,
    val liveSpaceDepth: Double = 0.53,
    val playbackSpeed: Double = 1.0,
    val pitchSemitones: Double = 0.0,
    val preservePitch: Boolean = false,
    val smoothBiquadTransition: Boolean = false,
) {
    val isSpatialActive: Boolean
        get() = eightDEnabled || liveSpaceEnabled

    val isPlainPlayback: Boolean
        get() = !eightDEnabled &&
            !liveSpaceEnabled &&
            abs(playbackSpeed - 1.0) < 0.005 &&
            abs(pitchSemitones) < 0.01

    companion object {
        val OFF = SpatialConfigSnapshot()

        fun fromChannelMap(map: Map<*, *>?): SpatialConfigSnapshot {
            if (map == null) return OFF
            val eightD = map["eightDEnabled"] as? Boolean ?: false
            val liveSpace = (map["liveSpaceEnabled"] as? Boolean ?: false) && !eightD
            return SpatialConfigSnapshot(
                eightDEnabled = eightD,
                liveSpaceEnabled = liveSpace,
                outputProfile = SpatialOutputProfile.fromWireName(map["outputProfile"] as? String),
                spatialPattern = SpatialPatternKind.fromWireName(map["spatialPattern"] as? String),
                orbitSpeedSeconds = ((map["orbitSpeedSeconds"] as? Number)?.toInt() ?: 7).coerceIn(1, 60),
                orbitRadius = ((map["orbitRadius"] as? Number)?.toDouble() ?: 1.0).coerceIn(0.1, 3.0),
                spatialDepth = ((map["spatialDepth"] as? Number)?.toDouble() ?: 1.0).coerceIn(0.0, 1.0),
                panWidth = ((map["panWidth"] as? Number)?.toDouble() ?: 0.85).coerceIn(0.0, 1.0),
                warmthDb = ((map["warmthDb"] as? Number)?.toDouble() ?: 0.0).coerceIn(-3.0, 3.0),
                carSeatPosition = SpatialCarSeat.fromWireName(map["carSeatPosition"] as? String),
                liveSpacePreset = SpatialLiveRoomPreset.fromWireName(map["liveSpacePreset"] as? String),
                liveSpaceTone = SpatialLiveTonePreset.fromWireName(map["liveSpaceTone"] as? String),
                liveSpaceWidth = ((map["liveSpaceWidth"] as? Number)?.toDouble() ?: 0.51).coerceIn(0.0, 1.0),
                liveSpaceDepth = ((map["liveSpaceDepth"] as? Number)?.toDouble() ?: 0.53).coerceIn(0.0, 1.0),
                playbackSpeed = ((map["playbackSpeed"] as? Number)?.toDouble() ?: 1.0).coerceIn(0.5, 1.25),
                pitchSemitones = ((map["pitchSemitones"] as? Number)?.toDouble() ?: 0.0).coerceIn(-12.0, 12.0),
                preservePitch = map["liveSpacePreservePitch"] as? Boolean ?: false,
                smoothBiquadTransition = map["smoothBiquadTransition"] as? Boolean ?: false,
            )
        }
    }
}

/**
 * Zero-allocation Media3 [BaseAudioProcessor] implementing:
 * - Standard Studio True Binaural 8D (5 smooth patterns for long listening),
 * - "Đổi gió" (`WILD_BREEZE`) 6-Direction Full-Sphere Virtual-Barbershop HRTF
 *   (coherent >85 Hz point-source, -32 dB ASMR far-ear contrast, 0.82 ms Woodworth ITD,
 *   1050 Hz skull occlusion, dual-stage KEMAR Pinna HRTF across Front / Hard Right /
 *   Behind Neck / Hard Left / High Overhead / Deep Under-Feet, dry crisp clarity with
 *   source-panned subtle behind-head ambience),
 * - Live Space 6 acoustic rooms (Biquad low-pass + Jezar's Freeverb).
 */
@OptIn(UnstableApi::class)
class SpatialAudioProcessor : BaseAudioProcessor() {

    companion object {
        private const val CONTROL_BLOCK_FRAMES_KOTLIN = 64
        private const val CONTROL_BLOCK_FRAMES_CPP = 256
        private const val MASTER_RAMP_SECONDS = 0.020
        private const val UNDERWATER_RAMP_SECONDS = 0.300
        private const val TWO_PI = 2.0 * PI
        private const val HALF_PI = PI * 0.5
        private const val INV_SQRT2 = 0.70710678f
        private val ASIN_088 = asin(0.88)
        private val ASIN_096 = asin(0.96)
        private val ASIN_0985 = asin(0.985)

        // Studio-Grade Modulated 8x8 Fast Walsh-Hadamard FDN Reverb constants (1:1 mirror of spatial_dsp.cpp).
        private const val FDN_CHANNELS = 8
        private const val IN_DIFF_STAGES = 2
        private const val IN_DIFF_GAIN = 0.55f
        private const val INV_SQRT8 = 0.35355339f
        private val IN_DIFF_L_44K = intArrayOf(149, 311)
        private val IN_DIFF_R_44K = intArrayOf(191, 379)
        private val FDN_BASE_44K = intArrayOf(1103, 1277, 1481, 1721, 1997, 2311, 2677, 3089)
        private val FDN_LFO_HZ = floatArrayOf(0.37f, 0.49f, 0.61f, 0.73f)

        private const val ITD_BUF_SIZE = 128
        private const val ITD_MASK = ITD_BUF_SIZE - 1
        private const val ER_BUF_SIZE = 8192
        private const val ER_MASK = ER_BUF_SIZE - 1
        private const val GHOST_BUF_SIZE = 16384
        private const val GHOST_MASK = GHOST_BUF_SIZE - 1
        private const val XTC_BUF_SIZE = 128
        private const val XTC_MASK = XTC_BUF_SIZE - 1
        private const val PITCH_DECIM = 8
        private const val PITCH_BUF_SIZE = 256
        private const val PITCH_BUF_MASK = PITCH_BUF_SIZE - 1
        private const val PITCH_HOP = 128

        private val MAJ_PROFILE = floatArrayOf(
            0.720f, -0.453f, -0.097f, -0.425f, 0.159f, 0.077f,
            -0.371f, 0.390f, -0.408f, -0.046f, -0.436f, -0.268f,
        )
        private val MIN_PROFILE = floatArrayOf(
            0.722f, -0.354f, -0.107f, 0.442f, -0.378f, -0.104f,
            -0.395f, 0.256f, 0.029f, -0.351f, -0.160f, -0.210f,
        )
        private val MAJ_UP_ST = intArrayOf(4, 0, 3, 0, 3, 4, 0, 4, 0, 3, 0, 3)
        private val MAJ_DOWN_ST = intArrayOf(-5, 0, -5, 0, -4, -5, 0, -3, 0, -4, 0, -4)
        private val MIN_UP_ST = intArrayOf(3, 0, 3, 4, 0, 3, 0, 3, 4, 0, 4, 0)
        private val MIN_DOWN_ST = intArrayOf(-5, 0, -4, -3, 0, -5, 0, -4, -3, 0, -3, 0)
        private val ER_MS_L = doubleArrayOf(7.3, 13.7, 21.1, 29.3, 4.5, 8.2, 14.8, 22.2, 39.5, 51.2)
        private val ER_MS_R = doubleArrayOf(8.9, 15.1, 23.3, 31.7, 5.0, 8.8, 16.0, 24.0, 43.1, 55.8)
    }

    @Volatile
    private var pendingConfig: SpatialConfigSnapshot = SpatialConfigSnapshot.OFF

    @Volatile
    private var phaseResetRequested: Boolean = false

    private var sampleRate: Int = 48000
    private var inputChannels: Int = 2
    private var isFloatPcm: Boolean = false
    private var configuredSampleRate: Int = 0
    private var allocatedSampleRate: Int = 0
    private var nativeConfiguredSampleRate: Int = 0
    private var nativeHandle: Long = 0L

    // Preallocated Modulated 8x8 Hadamard FDN Reverb delay lines (Kotlin JVM test fallback, 1:1 mirror of C++).
    private var inDiffBufL: Array<FloatArray> = emptyArray()
    private var inDiffBufR: Array<FloatArray> = emptyArray()
    private val inDiffIdxL = IntArray(IN_DIFF_STAGES)
    private val inDiffIdxR = IntArray(IN_DIFF_STAGES)
    private var fdnBuf: Array<FloatArray> = emptyArray()
    private val fdnMask = IntArray(FDN_CHANNELS)
    private val fdnW = IntArray(FDN_CHANNELS)
    private val fdnBaseDelay = FloatArray(FDN_CHANNELS)
    private val fdnStore = FloatArray(FDN_CHANNELS)
    private val fdnDcLp = FloatArray(FDN_CHANNELS)
    private var fdnHpAlpha: Float = 0.0175f
    private var fdnModDepth: Float = 27f
    private val fdnLfoPhase = floatArrayOf(0f, 0.19f, 0.43f, 0.71f)
    private val fdnLfoInc = FloatArray(4)
    private val fdnFbGain = FloatArray(FDN_CHANNELS)
    private val fdnLfoScratch = FloatArray(FDN_CHANNELS)
    private val fdnDScratch = FloatArray(FDN_CHANNELS)
    private var fdnDampCoeff: Float = 0.25f
    private var fdnOneMinusDamp: Float = 0.75f
    private var fdnInScale: Float = 0.45f
    private var fdnWidth: Float = 1.0f
    private var fdnOutL: Float = 0f
    private var fdnOutR: Float = 0f

    // Binaural, Real-Room Live Space & 6-Direction Hyper-3D fallback state (Kotlin JVM tests).
    private var bassLpL: Float = 0f
    private var bassLpR: Float = 0f
    private var bassAlpha: Float = 0.01559f
    private var hyperBassAlpha: Float = 0.01106f
    private val itdBufL = FloatArray(ITD_BUF_SIZE)
    private val itdBufR = FloatArray(ITD_BUF_SIZE)
    private var itdWriteIdx: Int = 0
    private val erBufL = FloatArray(ER_BUF_SIZE)
    private val erBufR = FloatArray(ER_BUF_SIZE)
    private var erWriteIdx: Int = 0
    private var erLpL: Float = 0f
    private var erLpR: Float = 0f
    private var erAirAlpha: Float = 0.57f
    private val erTapL = intArrayOf(350, 658, 1013, 1406, 216, 394, 710, 1066, 1896, 2458)
    private val erTapR = intArrayOf(427, 725, 1118, 1522, 240, 422, 768, 1152, 2069, 2678)

    // `fsz` 7-Effect Music-Reactive Director + pure-Kotlin fallback DSP buffers (1:1 mirror of spatial_dsp.cpp).
    internal val fszDirector = FszMusicDirector()
    private val fszTelemetry = FloatArray(5)
    private val ghostBuf = FloatArray(GHOST_BUF_SIZE)
    private val xtcBufL = FloatArray(XTC_BUF_SIZE)
    private val xtcBufR = FloatArray(XTC_BUF_SIZE)
    private var ghostWriteIdx: Int = 0
    private var xtcWriteIdx: Int = 0
    private var gvHpLp: Float = 0f
    private var gvBpLp: Float = 0f
    private var gvHpAlpha: Float = 0.028f
    private var gvBpAlpha: Float = 0.52f
    private var gVowelHp2: Float = 0f
    private var gVowelHp2Alpha: Float = 0.031f
    private var gVowelLp1: Float = 0f
    private var gVowelLp2: Float = 0f
    private var gVowelAlpha: Float = 0.22f
    private var gSideHp1: Float = 0f
    private var gSideHp2: Float = 0f
    private var gSideLp1: Float = 0f
    private var gSideLp2: Float = 0f
    private var harmBaseUp: Float = 768f
    private var harmWinUp: Float = 1728f
    private var harmPhUp: Float = 0f
    private var harmBaseDn: Float = 960f
    private var harmWinDn: Float = 1920f
    private var harmPhDn: Float = 0f
    internal var curRatioUp: Float = 2.0f
        private set
    private var tgtRatioUp: Float = 2.0f
    internal var curRatioDn: Float = 0.5f
        private set
    private var tgtRatioDn: Float = 0.5f
    internal var curWinUp: Float = 2688f
        private set
    private var tgtWinUp: Float = 2688f
    internal var curWinDn: Float = 3072f
        private set
    private var tgtWinDn: Float = 3072f
    internal var curDiatonicMix: Float = 0f
        private set
    private var tgtDiatonicMix: Float = 0f
    private var ratioSmoothAlpha: Float = 0.0005f
    private var replyDelayL: Float = 9360f
    private var replyDelayR: Float = 12240f
    private var replyModDepth: Float = 96f
    private var replyLfoPhase: Float = 0f
    private var replyLfoInc: Float = 0.0000079f
    private var gHiHpLp: Float = 0f
    private var gHiHpAlpha: Float = 0.037f
    private var gHiLp: Float = 0f
    private var gHiLpAlpha: Float = 0.30f
    private var gLoHpLp: Float = 0f
    private var gLoHpAlpha: Float = 0.023f
    private var gLoLp: Float = 0f
    private var gLoLpAlpha: Float = 0.22f
    private var gApUp1: Float = 0f
    private var gApUp2: Float = 0f
    private var gApDn1: Float = 0f
    private var gApDn2: Float = 0f
    private var vocFastEnv: Float = 0f
    private var vocSlowEnv: Float = 0f
    private var pastVocEnv: Float = 0f
    private var percFastEnv: Float = 0f
    private var percSlowEnv: Float = 0f
    private var percGate: Float = 1.0f
    private var vocMidEnv: Float = 0f
    private var vocSideEnv: Float = 0f
    private var clarityGate: Float = 0f
    private var replyClarityHold: Float = 0f
    private var replyPurityHold: Float = 0f
    private var sustainGate: Float = 0f
    private var replyGate: Float = 0f
    private var vocFastAtkAlpha: Float = 0.0012f
    private var vocFastRelAlpha: Float = 0.00028f
    private var vocSlowAtkAlpha: Float = 0.00007f
    private var vocSlowRelAlpha: Float = 0.00005f
    private var percFastAtkAlpha: Float = 0.010f
    private var percFastRelAlpha: Float = 0.00083f
    private var percSlowAlpha: Float = 0.00046f
    private var percGateAtkAlpha: Float = 0.010f
    private var percGateRelAlpha: Float = 0.00046f
    private var domEnvAlpha: Float = 0.00035f
    private var clarityAtkAlpha: Float = 0.00035f
    private var clarityRelAlpha: Float = 0.00015f
    private var replyHoldAtkAlpha: Float = 0.00070f
    private var replyHoldRelAlpha: Float = 0.000062f
    private var pastEnvAlpha: Float = 0.00046f
    private var gateAtkAlpha: Float = 0.00009f
    private var gateRelAlpha: Float = 0.00013f
    private var replyAtkAlpha: Float = 0.00028f
    private var replyRelAlpha: Float = 0.00074f

    // 8x-decimated YIN Pitch + 12-bin Chromagram Key Tracker (Kotlin 1:1 mirror of spatial_dsp.cpp).
    private val pitchBuf = FloatArray(PITCH_BUF_SIZE)
    private val yinWin = FloatArray(228)
    private val yinDiff = FloatArray(100)
    private val yinCmnd = FloatArray(100)
    private var pitchWriteIdx: Int = 0
    private var pitchDecimCounter: Int = 0
    private var pitchHopCounter: Int = 0
    private var pitchDecimAcc: Float = 0f
    private val chromaHist = FloatArray(12)
    private var chromaTotal: Float = 0f
    internal var lockedKeyRoot: Int = 0
        private set
    internal var lockedKeyMinor: Boolean = false
        private set
    internal var keyConfidence: Float = 0f
        private set
    internal var lastGoodF0Hz: Float = 0f
        private set
    private var pitchClarity: Float = 0f
    private var pitchHoldHops: Int = 0
    private var hollowTrackerActive: Boolean = false
    internal var yinAnalyzeCallCount: Int = 0
        private set
    private var abyssHpLpL: Float = 0f
    private var abyssHpLpR: Float = 0f
    private var abyssHpAlpha: Float = 0.025f
    private var bandVocLp: Float = 0f
    private var bandVocShelfAlpha: Float = 0.30f
    private var xtcTap: Int = 13
    private var xtcLpL: Float = 0f
    private var xtcLpR: Float = 0f
    private var xtcLpAlpha: Float = 0.27f
    private var sensSubLp: Float = 0f
    private var sensVocHpLp: Float = 0f
    private var sensVocBp: Float = 0f
    private var sensHiLp: Float = 0f
    private var sensHiLp2: Float = 0f
    private var sensSubAlpha: Float = 0.019f
    private var sensVocHpAlpha: Float = 0.038f
    private var sensVocLpAlpha: Float = 0.36f
    private var sensHiAlpha: Float = 0.44f

    // Per-ear Biquad Direct Form II Transposed state.
    private var b0L: Float = 1f; private var b1L: Float = 0f; private var b2L: Float = 0f
    private var a1L: Float = 0f; private var a2L: Float = 0f
    private var b0R: Float = 1f; private var b1R: Float = 0f; private var b2R: Float = 0f
    private var a1R: Float = 0f; private var a2R: Float = 0f
    private var z1L: Float = 0f; private var z2L: Float = 0f
    private var z1R: Float = 0f; private var z2R: Float = 0f

    // Dual-Stage KEMAR Pinna Peaking/Notch Biquad state.
    private var p1b0: Float = 1f; private var p1b1: Float = 0f; private var p1b2: Float = 0f
    private var p1a1: Float = 0f; private var p1a2: Float = 0f
    private var p1z1L: Float = 0f; private var p1z2L: Float = 0f
    private var p1z1R: Float = 0f; private var p1z2R: Float = 0f

    private var p2b0: Float = 1f; private var p2b1: Float = 0f; private var p2b2: Float = 0f
    private var p2a1: Float = 0f; private var p2a2: Float = 0f
    private var p2z1L: Float = 0f; private var p2z2L: Float = 0f
    private var p2z1R: Float = 0f; private var p2z2R: Float = 0f

    // Continuous sample-domain 8D phase and smoothed runtime DSP state.
    private var phaseRad: Double = 0.0
    private var spatialBlend: Float = 0f
    private var curPanL: Float = 1f
    private var curPanR: Float = 1f
    private var curVoiceGain: Float = 1f
    private var curBassGain: Float = 1f
    private var curBiquadWetL: Float = 0f
    private var curBiquadWetR: Float = 0f
    private var curReverbWet: Float = 0f
    private var curCutoffLogHzL: Double = ln(16000.0)
    private var curCutoffLogHzR: Double = ln(16000.0)
    private var curResonance: Double = 0.707
    private var curRoomSize: Float = 0.5f
    private var curDamp: Float = 0.5f
    private var curWidth: Float = 1.0f

    // Smoothed Binaural & 6-Direction Hyper-3D runtime parameters.
    private var curSideScale: Float = 1.0f
    private var curItdL: Float = 0f
    private var curItdR: Float = 0f
    private var curErWet: Float = 0f
    private var curPinna1FreqLogHz: Double = ln(3200.0)
    private var curPinna1Q: Double = 1.2
    private var curPinna1GainDb: Double = 0.0
    private var curPinna2FreqLogHz: Double = ln(9000.0)
    private var curPinna2Q: Double = 1.5
    private var curPinna2GainDb: Double = 0.0
    private var curGhostMix: Float = 0f
    private var curAbyssMix: Float = 0f
    private var curBandMix: Float = 0f
    private var curWhisperMix: Float = 0f
    private var curStudioMix: Float = 0f
    private var lastDspMode: Int = NativeSpatialDsp.MODE_LIVE_SPACE

    private var prevActive: Boolean = false
    private var prevUnderwater: Boolean = false
    private var underwaterGlideRemainingFrames: Int = 0
    private var dspStateCleared: Boolean = true

    // Reusable scalar slots updated per control block (zero allocation!).
    private var tgtPanL: Float = 1f
    private var tgtPanR: Float = 1f
    private var tgtVoiceGain: Float = 1f
    private var tgtBassGain: Float = 1f
    private var tgtBiquadWetL: Float = 0f
    private var tgtBiquadWetR: Float = 0f
    private var tgtReverbWet: Float = 0f
    private var tgtCutoffHzL: Double = 16000.0
    private var tgtCutoffHzR: Double = 16000.0
    private var tgtResonance: Double = 0.707
    private var tgtRoomSize: Float = 0.5f
    private var tgtDamp: Float = 0.5f
    private var tgtWidth: Float = 1.0f
    private var tgtSideScale: Float = 1.0f
    private var tgtItdL: Float = 0f
    private var tgtItdR: Float = 0f
    private var tgtErWet: Float = 0f
    private var tgtPinna1FreqHz: Double = 3200.0
    private var tgtPinna1Q: Double = 1.2
    private var tgtPinna1GainDb: Double = 0.0
    private var tgtPinna2FreqHz: Double = 9000.0
    private var tgtPinna2Q: Double = 1.5
    private var tgtPinna2GainDb: Double = 0.0
    private var tgtGhostMix: Float = 0f
    private var tgtAbyssMix: Float = 0f
    private var tgtBandMix: Float = 0f
    private var tgtWhisperMix: Float = 0f
    private var tgtStudioMix: Float = 0f
    private var effRotationSeconds: Double = 7.0

    fun updateConfig(config: SpatialConfigSnapshot) {
        pendingConfig = config
    }

    fun currentConfig(): SpatialConfigSnapshot = pendingConfig

    private val fszContextLock = Any()

    @Volatile
    private var currentFszTrackId: String? = null

    fun setFszLockedScene(scene: FszScene?) {
        fszDirector.lockedScene = scene
    }

    fun setFszTrackContext(trackId: String?, initialPositionMs: Long) {
        synchronized(fszContextLock) {
            val changed = trackId != currentFszTrackId
            currentFszTrackId = trackId
            if (changed) {
                fszDirector.reset(clearLock = false, clearStoryboard = true)
            }
            fszDirector.setTrackPositionSeconds(initialPositionMs.coerceAtLeast(0L) / 1000.0)
        }
    }

    fun setFszSeekPositionMs(positionMs: Long) {
        fszDirector.setTrackPositionSeconds(positionMs.coerceAtLeast(0L) / 1000.0)
    }

    fun setFszScanning(trackId: String, scanning: Boolean) {
        synchronized(fszContextLock) {
            if (currentFszTrackId == trackId) {
                fszDirector.setScanningStoryboard(scanning)
            }
        }
    }

    internal fun setFszStoryboard(trackId: String, storyboard: FszSongStoryboard?) {
        synchronized(fszContextLock) {
            if (currentFszTrackId == trackId) {
                fszDirector.attachStoryboard(storyboard)
            }
        }
    }

    fun hasFszStoryboardFor(trackId: String): Boolean =
        currentFszTrackId == trackId && fszDirector.storyboard?.trackId == trackId

    fun readFszTelemetryMap(): Map<String, Any?> = fszDirector.snapshotForUi()

    fun resetPhase() {
        phaseResetRequested = true
    }

    internal fun setPhaseForTest(radians: Double) {
        phaseRad = radians
        phaseResetRequested = false
    }

    /**
     * Pure format negotiation per Media3 [BaseAudioProcessor] contract:
     * `DefaultAudioSink.configure()` calls `onConfigure(nextFormat)` BEFORE draining
     * the previous stream through `queueInput()`, and only promotes `pendingInputAudioFormat`
     * to `inputAudioFormat` inside `flush()` -> `onFlush()`.
     *
     * Therefore `onConfigure()` MUST NOT mutate live processing fields (`sampleRate`,
     * `inputChannels`, `isFloatPcm`) or JNI DSP buffers; all live format transitions
     * happen strictly inside [applyActiveInputFormat] called from [onFlush].
     */
    override fun onConfigure(
        inputAudioFormat: AudioProcessor.AudioFormat,
    ): AudioProcessor.AudioFormat {
        val encoding = inputAudioFormat.encoding
        if (encoding != C.ENCODING_PCM_16BIT && encoding != C.ENCODING_PCM_FLOAT) {
            return AudioProcessor.AudioFormat.NOT_SET
        }
        if (inputAudioFormat.channelCount !in 1..2 || inputAudioFormat.sampleRate <= 0) {
            return AudioProcessor.AudioFormat.NOT_SET
        }
        return AudioProcessor.AudioFormat(inputAudioFormat.sampleRate, 2, encoding)
    }

    private fun applyActiveInputFormat(activeFormat: AudioProcessor.AudioFormat) {
        val encoding = activeFormat.encoding
        if (activeFormat == AudioProcessor.AudioFormat.NOT_SET ||
            (encoding != C.ENCODING_PCM_16BIT && encoding != C.ENCODING_PCM_FLOAT) ||
            activeFormat.channelCount !in 1..2 ||
            activeFormat.sampleRate <= 0
        ) {
            return
        }

        val newRate = activeFormat.sampleRate
        inputChannels = activeFormat.channelCount
        isFloatPcm = encoding == C.ENCODING_PCM_FLOAT

        if (configuredSampleRate != newRate) {
            sampleRate = newRate
            configuredSampleRate = newRate
            val sr = newRate.toDouble()
            bassAlpha = (1.0 - exp(-TWO_PI * 120.0 / sr)).toFloat()
            hyperBassAlpha = (1.0 - exp(-TWO_PI * 85.0 / sr)).toFloat()
            erAirAlpha = (1.0 - exp(-TWO_PI * 6000.0 / sr)).toFloat()
            fdnHpAlpha = (1.0 - exp(-TWO_PI * 135.0 / sr)).toFloat()
            fdnModDepth = max(4.0f, (0.00058 * sr).toFloat())
            for (k in 0 until 4) {
                fdnLfoInc[k] = (FDN_LFO_HZ[k] / sr).toFloat()
            }
            for (i in 0 until 10) {
                erTapL[i] = (ER_MS_L[i] * 0.001 * sr).roundToInt().coerceIn(1, ER_BUF_SIZE - 2)
                erTapR[i] = (ER_MS_R[i] * 0.001 * sr).roundToInt().coerceIn(1, ER_BUF_SIZE - 2)
            }

            // `fsz` 7-effect + Hollow Twin v3 fallback coefficients matching spatial_dsp.cpp 1:1.
            gvHpAlpha = (1.0 - exp(-TWO_PI * 220.0 / sr)).toFloat()
            gvBpAlpha = (1.0 - exp(-TWO_PI * 5600.0 / sr)).toFloat()
            gVowelHp2Alpha = (1.0 - exp(-TWO_PI * 245.0 / sr)).toFloat()
            gVowelAlpha = (1.0 - exp(-TWO_PI * 2050.0 / sr)).toFloat()
            harmBaseUp = (0.016 * sr).toFloat()
            harmWinUp = max(256.0, 0.044 * sr).toFloat()
            harmBaseDn = (0.020 * sr).toFloat()
            harmWinDn = max(256.0, 0.048 * sr).toFloat()
            ratioSmoothAlpha = (1.0 - exp(-1.0 / (0.042 * sr))).toFloat()
            replyDelayL = min(0.195 * sr, (GHOST_BUF_SIZE - 256).toDouble()).toFloat()
            replyDelayR = min(0.255 * sr, (GHOST_BUF_SIZE - 256).toDouble()).toFloat()
            replyModDepth = (0.0020 * sr).toFloat()
            replyLfoInc = (0.38 / sr).toFloat()
            gHiHpAlpha = (1.0 - exp(-TWO_PI * 290.0 / sr)).toFloat()
            gHiLpAlpha = (1.0 - exp(-TWO_PI * 2700.0 / sr)).toFloat()
            gLoHpAlpha = (1.0 - exp(-TWO_PI * 175.0 / sr)).toFloat()
            gLoLpAlpha = (1.0 - exp(-TWO_PI * 1900.0 / sr)).toFloat()
            vocFastAtkAlpha = (1.0 - exp(-1.0 / (0.018 * sr))).toFloat()
            vocFastRelAlpha = (1.0 - exp(-1.0 / (0.075 * sr))).toFloat()
            vocSlowAtkAlpha = (1.0 - exp(-1.0 / (0.280 * sr))).toFloat()
            vocSlowRelAlpha = (1.0 - exp(-1.0 / (0.400 * sr))).toFloat()
            percFastAtkAlpha = (1.0 - exp(-1.0 / (0.002 * sr))).toFloat()
            percFastRelAlpha = (1.0 - exp(-1.0 / (0.024 * sr))).toFloat()
            percSlowAlpha = (1.0 - exp(-1.0 / (0.045 * sr))).toFloat()
            percGateAtkAlpha = (1.0 - exp(-1.0 / (0.0025 * sr))).toFloat()
            percGateRelAlpha = (1.0 - exp(-1.0 / (0.045 * sr))).toFloat()
            domEnvAlpha = (1.0 - exp(-1.0 / (0.055 * sr))).toFloat()
            clarityAtkAlpha = (1.0 - exp(-1.0 / (0.060 * sr))).toFloat()
            clarityRelAlpha = (1.0 - exp(-1.0 / (0.140 * sr))).toFloat()
            replyHoldAtkAlpha = (1.0 - exp(-1.0 / (0.030 * sr))).toFloat()
            replyHoldRelAlpha = (1.0 - exp(-1.0 / (0.340 * sr))).toFloat()
            pastEnvAlpha = (1.0 - exp(-1.0 / (0.045 * sr))).toFloat()
            gateAtkAlpha = (1.0 - exp(-1.0 / (0.240 * sr))).toFloat()
            gateRelAlpha = (1.0 - exp(-1.0 / (0.160 * sr))).toFloat()
            replyAtkAlpha = (1.0 - exp(-1.0 / (0.075 * sr))).toFloat()
            replyRelAlpha = (1.0 - exp(-1.0 / (0.028 * sr))).toFloat()
            abyssHpAlpha = (1.0 - exp(-TWO_PI * 195.0 / sr)).toFloat()
            bandVocShelfAlpha = (1.0 - exp(-TWO_PI * 2800.0 / sr)).toFloat()
            xtcTap = (0.00027 * sr).roundToInt().coerceIn(1, XTC_BUF_SIZE - 2)
            xtcLpAlpha = (1.0 - exp(-TWO_PI * 2400.0 / sr)).toFloat()
            sensSubAlpha = (1.0 - exp(-TWO_PI * 150.0 / sr)).toFloat()
            sensVocHpAlpha = (1.0 - exp(-TWO_PI * 300.0 / sr)).toFloat()
            sensVocLpAlpha = (1.0 - exp(-TWO_PI * 3400.0 / sr)).toFloat()
            sensHiAlpha = (1.0 - exp(-TWO_PI * 4500.0 / sr)).toFloat()
        }

        if (NativeSpatialDsp.isAvailable) {
            if (nativeHandle == 0L) {
                nativeHandle = NativeSpatialDsp.nativeCreate()
                nativeConfiguredSampleRate = 0
            }
            if (nativeHandle != 0L && nativeConfiguredSampleRate != newRate) {
                NativeSpatialDsp.nativeConfigure(nativeHandle, newRate)
                nativeConfiguredSampleRate = newRate
            }
        }
        if (nativeHandle == 0L) {
            allocateDelayLinesIfNeeded(newRate)
        }
    }

    override fun onFlush(streamMetadata: AudioProcessor.StreamMetadata) {
        applyActiveInputFormat(this.inputAudioFormat)
        clearDspDelayLines()
        // Keep the full-song Producer storyboard & trackPositionSec intact across seeks!
        fszDirector.reset(clearLock = false, clearStoryboard = false)
        dspStateCleared = true
        if (phaseResetRequested) {
            phaseRad = 0.0
            phaseResetRequested = false
        }
        snapStateToConfig(pendingConfig)
    }

    override fun onReset() {
        clearDspDelayLines()
        synchronized(fszContextLock) {
            currentFszTrackId = null
            fszDirector.reset(clearLock = false, clearStoryboard = true)
        }
        if (nativeHandle != 0L) {
            NativeSpatialDsp.nativeDestroy(nativeHandle)
            nativeHandle = 0L
        }
        configuredSampleRate = 0
        nativeConfiguredSampleRate = 0
        inputChannels = 2
        isFloatPcm = false
        dspStateCleared = true
        phaseRad = 0.0
        phaseResetRequested = false
        spatialBlend = 0f
        curGhostMix = 0f; curAbyssMix = 0f; curBandMix = 0f; curWhisperMix = 0f; curStudioMix = 0f
        prevActive = false
        prevUnderwater = false
        lastDspMode = NativeSpatialDsp.MODE_LIVE_SPACE
        underwaterGlideRemainingFrames = 0
    }

    private fun resolveDspMode(cfg: SpatialConfigSnapshot): Int = when {
        cfg.liveSpaceEnabled -> NativeSpatialDsp.MODE_LIVE_SPACE
        cfg.eightDEnabled && cfg.spatialPattern == SpatialPatternKind.FSZ ->
            NativeSpatialDsp.MODE_FSZ_DIRECTOR
        cfg.eightDEnabled && cfg.spatialPattern == SpatialPatternKind.WILD_BREEZE ->
            NativeSpatialDsp.MODE_HYPER_3D
        cfg.eightDEnabled -> NativeSpatialDsp.MODE_BINAURAL_8D
        else -> NativeSpatialDsp.MODE_LIVE_SPACE
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val remaining = inputBuffer.remaining()
        if (remaining <= 0) return

        val activeIn = this.inputAudioFormat
        if (activeIn == AudioProcessor.AudioFormat.NOT_SET ||
            activeIn.channelCount !in 1..2 ||
            activeIn.sampleRate <= 0
        ) {
            return
        }
        if (configuredSampleRate != activeIn.sampleRate ||
            inputChannels != activeIn.channelCount ||
            isFloatPcm != (activeIn.encoding == C.ENCODING_PCM_FLOAT)
        ) {
            applyActiveInputFormat(activeIn)
        }

        val bytesPerSample = if (isFloatPcm) 4 else 2
        val frameBytesIn = inputChannels * bytesPerSample
        val totalFrames = remaining / frameBytesIn
        if (totalFrames <= 0) return

        if (phaseResetRequested) {
            phaseRad = 0.0
            phaseResetRequested = false
        }

        val cfg = pendingConfig
        val targetActive = cfg.isSpatialActive

        // Fast pass-through path when OFF and 20ms ramp-down has completed.
        if (!targetActive && spatialBlend <= 0.0001f) {
            spatialBlend = 0f
            curGhostMix = 0f; curAbyssMix = 0f; curBandMix = 0f; curWhisperMix = 0f; curStudioMix = 0f
            prevActive = false
            prevUnderwater = false
            lastDspMode = NativeSpatialDsp.MODE_LIVE_SPACE
            underwaterGlideRemainingFrames = 0
            if (!dspStateCleared) {
                clearDspDelayLines()
                fszDirector.reset()
                dspStateCleared = true
            }
            if (inputChannels == 2) {
                val copyBytes = totalFrames * frameBytesIn
                val out = replaceOutputBuffer(copyBytes)
                val savedLimit = inputBuffer.limit()
                inputBuffer.limit(inputBuffer.position() + copyBytes)
                out.put(inputBuffer)
                inputBuffer.limit(savedLimit)
                out.flip()
                return
            }
            val out = replaceOutputBuffer(totalFrames * 2 * bytesPerSample)
            if (isFloatPcm) {
                var i = 0
                while (i < totalFrames) {
                    val s = inputBuffer.float
                    out.putFloat(s)
                    out.putFloat(s)
                    i++
                }
            } else {
                var i = 0
                while (i < totalFrames) {
                    val s = inputBuffer.short
                    out.putShort(s)
                    out.putShort(s)
                    i++
                }
            }
            out.flip()
            return
        }

        val out = replaceOutputBuffer(totalFrames * 2 * bytesPerSample)
        dspStateCleared = false

        val nowUnderwater = cfg.liveSpaceEnabled && cfg.liveSpacePreset == SpatialLiveRoomPreset.UNDERWATER
        val prevMode = lastDspMode
        val dspMode = if (targetActive) resolveDspMode(cfg) else lastDspMode
        if (targetActive) {
            if (dspMode != prevMode && (dspMode == NativeSpatialDsp.MODE_FSZ_DIRECTOR || prevMode == NativeSpatialDsp.MODE_FSZ_DIRECTOR)) {
                fszDirector.reset()
                curGhostMix = 0f; curAbyssMix = 0f; curBandMix = 0f; curWhisperMix = 0f; curStudioMix = 0f
            }
            lastDspMode = dspMode
        }

        if (targetActive && !prevActive) {
            evaluateTargets(cfg)
            curPanL = tgtPanL
            curPanR = tgtPanR
            curVoiceGain = tgtVoiceGain
            curBassGain = tgtBassGain
            curReverbWet = tgtReverbWet
            curRoomSize = tgtRoomSize
            curDamp = tgtDamp
            curWidth = tgtWidth
            curResonance = tgtResonance
            curSideScale = tgtSideScale
            curItdL = tgtItdL
            curItdR = tgtItdR
            curErWet = tgtErWet
            curGhostMix = tgtGhostMix
            curAbyssMix = tgtAbyssMix
            curBandMix = tgtBandMix
            curWhisperMix = tgtWhisperMix
            curStudioMix = tgtStudioMix
            curPinna1FreqLogHz = ln(clampCutoffHz(tgtPinna1FreqHz))
            curPinna1Q = tgtPinna1Q
            curPinna1GainDb = tgtPinna1GainDb
            curPinna2FreqLogHz = ln(clampCutoffHz(tgtPinna2FreqHz))
            curPinna2Q = tgtPinna2Q
            curPinna2GainDb = tgtPinna2GainDb
            if (nowUnderwater) {
                val ceilingLog = ln(min(16000.0, sampleRate * 0.45))
                curCutoffLogHzL = ceilingLog
                curCutoffLogHzR = ceilingLog
                curBiquadWetL = 0f
                curBiquadWetR = 0f
                underwaterGlideRemainingFrames = (sampleRate * UNDERWATER_RAMP_SECONDS).roundToInt()
            } else {
                curCutoffLogHzL = ln(clampCutoffHz(tgtCutoffHzL))
                curCutoffLogHzR = ln(clampCutoffHz(tgtCutoffHzR))
                curBiquadWetL = tgtBiquadWetL
                curBiquadWetR = tgtBiquadWetR
                underwaterGlideRemainingFrames = 0
            }
            updateBiquadCoefficientsL(exp(curCutoffLogHzL), curResonance)
            updateBiquadCoefficientsR(exp(curCutoffLogHzR), curResonance)
            updatePinna1Coefficients(exp(curPinna1FreqLogHz), curPinna1Q, curPinna1GainDb)
            updatePinna2Coefficients(exp(curPinna2FreqLogHz), curPinna2Q, curPinna2GainDb)
        } else if (targetActive && (nowUnderwater != prevUnderwater || cfg.smoothBiquadTransition)) {
            if (nowUnderwater != prevUnderwater) {
                underwaterGlideRemainingFrames = (sampleRate * UNDERWATER_RAMP_SECONDS).roundToInt()
            }
        }
        prevActive = targetActive
        prevUnderwater = nowUnderwater

        val blendRatePerFrame = (1.0 / max(1.0, sampleRate * MASTER_RAMP_SECONDS)).toFloat()
        val fastRampFrames = max(1.0, sampleRate * MASTER_RAMP_SECONDS)
        val slowRampFrames = max(1.0, sampleRate * UNDERWATER_RAMP_SECONDS)
        val useCpp = nativeHandle != 0L &&
            nativeConfiguredSampleRate == sampleRate &&
            inputBuffer.isDirect &&
            out.isDirect
        if (!useCpp && fdnBuf.isEmpty()) {
            allocateDelayLinesIfNeeded(sampleRate)
        }
        val controlBlockSize = if (useCpp) CONTROL_BLOCK_FRAMES_CPP else CONTROL_BLOCK_FRAMES_KOTLIN
        val frameBytesOut = 2 * bytesPerSample

        var framesProcessed = 0
        while (framesProcessed < totalFrames) {
            val blockFrames = min(controlBlockSize, totalFrames - framesProcessed)

            if (targetActive) {
                evaluateTargets(cfg)
            }

            val blockStartPhaseRad = phaseRad
            var blockPhaseStep = 0f
            if (cfg.eightDEnabled && !cfg.liveSpaceEnabled) {
                val safeSpeed = cfg.playbackSpeed.coerceIn(0.5, 1.25)
                val speedScale = if (dspMode == NativeSpatialDsp.MODE_FSZ_DIRECTOR) {
                    fszDirector.speedMultiplier.coerceIn(0.0, 1.0)
                } else {
                    1.0
                }
                val period = max(0.55, effRotationSeconds)
                val deltaPhase = (TWO_PI * blockFrames.toDouble() * speedScale) / (sampleRate.toDouble() * period * safeSpeed)
                blockPhaseStep = (deltaPhase / max(1, blockFrames).toDouble()).toFloat()
                // Full 4*pi cycle gives smooth 6-direction tour (Front->Right->Back->Left->Above->Right->Below->Left).
                val wrapPeriod = 4.0 * PI
                phaseRad = (phaseRad + deltaPhase) % wrapPeriod
                if (phaseRad < 0.0) phaseRad += wrapPeriod
            }

            val targetBlend = if (targetActive) 1f else 0f
            val startBlend = spatialBlend
            val endBlend = stepLinear(startBlend, targetBlend, blendRatePerFrame * blockFrames)
            val blendStep = (endBlend - startBlend) / blockFrames

            val fastAlpha = (1.0 - exp(-blockFrames / fastRampFrames)).toFloat()
            val useUnderwaterGlide = underwaterGlideRemainingFrames > 0
            if (useUnderwaterGlide) {
                underwaterGlideRemainingFrames = max(0, underwaterGlideRemainingFrames - blockFrames)
            }
            val biquadAlpha = if (useUnderwaterGlide) {
                1.0 - exp(-blockFrames / (slowRampFrames * 0.35))
            } else {
                fastAlpha.toDouble()
            }

            val startPanL = curPanL
            val startPanR = curPanR
            val startGain = curVoiceGain
            val startBassGain = curBassGain
            val startBqWetL = curBiquadWetL
            val startBqWetR = curBiquadWetR
            val startRvWet = curReverbWet
            val startSideScale = curSideScale
            val startItdL = curItdL
            val startItdR = curItdR
            val startErWet = curErWet
            val startGhostMix = curGhostMix
            val startAbyssMix = curAbyssMix
            val startBandMix = curBandMix
            val startWhisperMix = curWhisperMix
            val startStudioMix = curStudioMix

            val endPanL = if (targetActive) curPanL + (tgtPanL - curPanL) * fastAlpha else curPanL
            val endPanR = if (targetActive) curPanR + (tgtPanR - curPanR) * fastAlpha else curPanR
            val endGain = if (targetActive) curVoiceGain + (tgtVoiceGain - curVoiceGain) * fastAlpha else curVoiceGain
            val endBassGain = if (targetActive) curBassGain + (tgtBassGain - curBassGain) * fastAlpha else curBassGain
            val rawEndBqWetL = if (targetActive) curBiquadWetL + (tgtBiquadWetL - curBiquadWetL) * biquadAlpha.toFloat() else curBiquadWetL
            val rawEndBqWetR = if (targetActive) curBiquadWetR + (tgtBiquadWetR - curBiquadWetR) * biquadAlpha.toFloat() else curBiquadWetR
            val rawEndRvWet = if (targetActive) curReverbWet + (tgtReverbWet - curReverbWet) * fastAlpha else curReverbWet
            val endBqWetL = if (targetActive && tgtBiquadWetL == 0f && rawEndBqWetL < 1e-4f) 0f else rawEndBqWetL
            val endBqWetR = if (targetActive && tgtBiquadWetR == 0f && rawEndBqWetR < 1e-4f) 0f else rawEndBqWetR
            val endRvWet = if (targetActive && tgtReverbWet == 0f && rawEndRvWet < 1e-4f) 0f else rawEndRvWet
            val endSideScale = if (targetActive) curSideScale + (tgtSideScale - curSideScale) * fastAlpha else curSideScale
            val endItdL = if (targetActive) curItdL + (tgtItdL - curItdL) * fastAlpha else curItdL
            val endItdR = if (targetActive) curItdR + (tgtItdR - curItdR) * fastAlpha else curItdR
            val rawEndErWet = if (targetActive) curErWet + (tgtErWet - curErWet) * fastAlpha else curErWet
            val endErWet = if (targetActive && tgtErWet == 0f && rawEndErWet < 1e-4f) 0f else rawEndErWet
            val rawEndGhostMix = if (targetActive) curGhostMix + (tgtGhostMix - curGhostMix) * fastAlpha else curGhostMix
            val endGhostMix = if (targetActive && tgtGhostMix == 0f && rawEndGhostMix < 1e-4f) 0f else rawEndGhostMix
            val rawEndAbyssMix = if (targetActive) curAbyssMix + (tgtAbyssMix - curAbyssMix) * fastAlpha else curAbyssMix
            val endAbyssMix = if (targetActive && tgtAbyssMix == 0f && rawEndAbyssMix < 1e-4f) 0f else rawEndAbyssMix
            val rawEndBandMix = if (targetActive) curBandMix + (tgtBandMix - curBandMix) * fastAlpha else curBandMix
            val endBandMix = if (targetActive && tgtBandMix == 0f && rawEndBandMix < 1e-4f) 0f else rawEndBandMix
            val rawEndWhisperMix = if (targetActive) curWhisperMix + (tgtWhisperMix - curWhisperMix) * fastAlpha else curWhisperMix
            val endWhisperMix = if (targetActive && tgtWhisperMix == 0f && rawEndWhisperMix < 1e-4f) 0f else rawEndWhisperMix
            val rawEndStudioMix = if (targetActive) curStudioMix + (tgtStudioMix - curStudioMix) * fastAlpha else curStudioMix
            val endStudioMix = if (targetActive && tgtStudioMix == 0f && rawEndStudioMix < 1e-4f) 0f else rawEndStudioMix

            if (targetActive) {
                val targetLogHzL = ln(clampCutoffHz(tgtCutoffHzL))
                val targetLogHzR = ln(clampCutoffHz(tgtCutoffHzR))
                curCutoffLogHzL += (targetLogHzL - curCutoffLogHzL) * biquadAlpha
                curCutoffLogHzR += (targetLogHzR - curCutoffLogHzR) * biquadAlpha
                curResonance += (tgtResonance - curResonance) * fastAlpha
                curRoomSize += (tgtRoomSize - curRoomSize) * fastAlpha
                curDamp += (tgtDamp - curDamp) * fastAlpha
                curWidth += (tgtWidth - curWidth) * fastAlpha
                if (dspMode >= NativeSpatialDsp.MODE_BINAURAL_8D) {
                    curPinna1FreqLogHz += (ln(clampCutoffHz(tgtPinna1FreqHz)) - curPinna1FreqLogHz) * fastAlpha
                    curPinna1Q += (tgtPinna1Q - curPinna1Q) * fastAlpha
                    curPinna1GainDb += (tgtPinna1GainDb - curPinna1GainDb) * fastAlpha
                }
                if (dspMode >= NativeSpatialDsp.MODE_HYPER_3D) {
                    curPinna2FreqLogHz += (ln(clampCutoffHz(tgtPinna2FreqHz)) - curPinna2FreqLogHz) * fastAlpha
                    curPinna2Q += (tgtPinna2Q - curPinna2Q) * fastAlpha
                    curPinna2GainDb += (tgtPinna2GainDb - curPinna2GainDb) * fastAlpha
                }
            }

            updateBiquadCoefficientsL(exp(curCutoffLogHzL), curResonance)
            if (dspMode >= NativeSpatialDsp.MODE_BINAURAL_8D) {
                updateBiquadCoefficientsR(exp(curCutoffLogHzR), curResonance)
                updatePinna1Coefficients(exp(curPinna1FreqLogHz), curPinna1Q, curPinna1GainDb)
                if (dspMode >= NativeSpatialDsp.MODE_HYPER_3D) {
                    updatePinna2Coefficients(exp(curPinna2FreqLogHz), curPinna2Q, curPinna2GainDb)
                } else {
                    p2b0 = 1f; p2b1 = 0f; p2b2 = 0f; p2a1 = 0f; p2a2 = 0f
                }
            } else {
                b0R = b0L; b1R = b1L; b2R = b2L; a1R = a1L; a2R = a2L
                p1b0 = 1f; p1b1 = 0f; p1b2 = 0f; p1a1 = 0f; p1a2 = 0f
                p2b0 = 1f; p2b1 = 0f; p2b2 = 0f; p2a1 = 0f; p2a2 = 0f
            }

            val panLStep = (endPanL - startPanL) / blockFrames
            val panRStep = (endPanR - startPanR) / blockFrames
            val gainStep = (endGain - startGain) / blockFrames
            val bassGainStep = (endBassGain - startBassGain) / blockFrames
            val bqWetLStep = (endBqWetL - startBqWetL) / blockFrames
            val bqWetRStep = (endBqWetR - startBqWetR) / blockFrames
            val rvWetStep = (endRvWet - startRvWet) / blockFrames
            val sideScaleStep = (endSideScale - startSideScale) / blockFrames
            val itdLStep = (endItdL - startItdL) / blockFrames
            val itdRStep = (endItdR - startItdR) / blockFrames
            val erWetStep = (endErWet - startErWet) / blockFrames
            val ghostMixStep = (endGhostMix - startGhostMix) / blockFrames
            val abyssMixStep = (endAbyssMix - startAbyssMix) / blockFrames
            val bandMixStep = (endBandMix - startBandMix) / blockFrames
            val whisperMixStep = (endWhisperMix - startWhisperMix) / blockFrames
            val studioMixStep = (endStudioMix - startStudioMix) / blockFrames

            val runHollowTracker = if (dspMode == NativeSpatialDsp.MODE_FSZ_DIRECTOR) {
                fszDirector.shouldRunHollowPitchTracker() || startGhostMix > 1e-4f || endGhostMix > 1e-4f
            } else {
                false
            }
            val needVocalBand = if (dspMode == NativeSpatialDsp.MODE_FSZ_DIRECTOR) {
                runHollowTracker || startBandMix > 1e-4f || endBandMix > 1e-4f
            } else {
                false
            }

            if (useCpp) {
                val inPos = inputBuffer.position()
                val outPos = out.position()
                if (dspMode == NativeSpatialDsp.MODE_FSZ_DIRECTOR) {
                    NativeSpatialDsp.nativeProcessFszBlock(
                        handle = nativeHandle,
                        inputBuffer = inputBuffer,
                        inputOffsetBytes = inPos,
                        outputBuffer = out,
                        outputOffsetBytes = outPos,
                        frames = blockFrames,
                        isFloatPcm = isFloatPcm,
                        isMono = inputChannels == 1,
                        b0L = b0L, b1L = b1L, b2L = b2L, a1L = a1L, a2L = a2L,
                        b0R = b0R, b1R = b1R, b2R = b2R, a1R = a1R, a2R = a2R,
                        p1b0 = p1b0, p1b1 = p1b1, p1b2 = p1b2, p1a1 = p1a1, p1a2 = p1a2,
                        p2b0 = p2b0, p2b1 = p2b1, p2b2 = p2b2, p2a1 = p2a1, p2a2 = p2a2,
                        startBlend = startBlend, blendStep = blendStep,
                        startPanL = startPanL, panLStep = panLStep,
                        startPanR = startPanR, panRStep = panRStep,
                        startGain = startGain, gainStep = gainStep,
                        startBassGain = startBassGain, bassGainStep = bassGainStep,
                        startBqWetL = startBqWetL, bqWetLStep = bqWetLStep,
                        startBqWetR = startBqWetR, bqWetRStep = bqWetRStep,
                        startRvWet = startRvWet, rvWetStep = rvWetStep,
                        startSideScale = startSideScale, sideScaleStep = sideScaleStep,
                        startItdL = startItdL, itdLStep = itdLStep,
                        startItdR = startItdR, itdRStep = itdRStep,
                        startErWet = startErWet, erWetStep = erWetStep,
                        startGhostMix = startGhostMix, ghostMixStep = ghostMixStep,
                        startAbyssMix = startAbyssMix, abyssMixStep = abyssMixStep,
                        startDopplerMix = startBandMix, dopplerMixStep = bandMixStep,
                        startShardMix = startWhisperMix, shardMixStep = whisperMixStep,
                        startHaloMix = startStudioMix, haloMixStep = studioMixStep,
                        orbitPhaseRad = blockStartPhaseRad.toFloat(),
                        orbitPhaseStep = blockPhaseStep,
                        roomSize = curRoomSize, damp = curDamp, width = curWidth,
                        runHollowTracker = runHollowTracker,
                        telemetryOut = fszTelemetry,
                    )
                    fszDirector.analyzeBlock(
                        rawMidRms = fszTelemetry[0],
                        rawSideRms = fszTelemetry[1],
                        rawSubRms = fszTelemetry[2],
                        rawVocalRms = fszTelemetry[3],
                        rawHighRms = fszTelemetry[4],
                        dtSeconds = blockFrames.toDouble() / sampleRate.toDouble(),
                    )
                } else {
                    NativeSpatialDsp.nativeProcessBlock(
                        handle = nativeHandle,
                        inputBuffer = inputBuffer,
                        inputOffsetBytes = inPos,
                        outputBuffer = out,
                        outputOffsetBytes = outPos,
                        frames = blockFrames,
                        isFloatPcm = isFloatPcm,
                        isMono = inputChannels == 1,
                        dspMode = dspMode,
                        b0L = b0L, b1L = b1L, b2L = b2L, a1L = a1L, a2L = a2L,
                        b0R = b0R, b1R = b1R, b2R = b2R, a1R = a1R, a2R = a2R,
                        p1b0 = p1b0, p1b1 = p1b1, p1b2 = p1b2, p1a1 = p1a1, p1a2 = p1a2,
                        p2b0 = p2b0, p2b1 = p2b1, p2b2 = p2b2, p2a1 = p2a1, p2a2 = p2a2,
                        startBlend = startBlend, blendStep = blendStep,
                        startPanL = startPanL, panLStep = panLStep,
                        startPanR = startPanR, panRStep = panRStep,
                        startGain = startGain, gainStep = gainStep,
                        startBassGain = startBassGain, bassGainStep = bassGainStep,
                        startBqWetL = startBqWetL, bqWetLStep = bqWetLStep,
                        startBqWetR = startBqWetR, bqWetRStep = bqWetRStep,
                        startRvWet = startRvWet, rvWetStep = rvWetStep,
                        startSideScale = startSideScale, sideScaleStep = sideScaleStep,
                        startItdL = startItdL, itdLStep = itdLStep,
                        startItdR = startItdR, itdRStep = itdRStep,
                        startErWet = startErWet, erWetStep = erWetStep,
                        roomSize = curRoomSize, damp = curDamp, width = curWidth,
                    )
                }
                inputBuffer.position(inPos + blockFrames * frameBytesIn)
                out.position(outPos + blockFrames * frameBytesOut)

                spatialBlend = endBlend
                curPanL = endPanL
                curPanR = endPanR
                curVoiceGain = endGain
                curBassGain = endBassGain
                curBiquadWetL = endBqWetL
                curBiquadWetR = endBqWetR
                curReverbWet = endRvWet
                curSideScale = endSideScale
                curItdL = endItdL
                curItdR = endItdR
                curErWet = endErWet
                curGhostMix = endGhostMix
                curAbyssMix = endAbyssMix
                curBandMix = endBandMix
                curWhisperMix = endWhisperMix
                curStudioMix = endStudioMix
                framesProcessed += blockFrames
                continue
            }

            if (dspMode == NativeSpatialDsp.MODE_FSZ_DIRECTOR) {
                if (runHollowTracker && !hollowTrackerActive && startGhostMix <= 1e-4f) {
                    resetHollowTrackerTransientState()
                }
                hollowTrackerActive = runHollowTracker
            }

            // Pure-Kotlin fallback loop (1:1 mirror of spatial_dsp.cpp for Windows JVM tests).
            computeFdnBlockParams(curRoomSize, curDamp, curWidth)
            val lRoomSize = curRoomSize

            var blend = startBlend
            var pL = startPanL
            var pR = startPanR
            var gain = startGain
            var bassGain = startBassGain
            var bqWetL = startBqWetL
            var bqWetR = startBqWetR
            var rvWet = startRvWet
            var sideScale = startSideScale
            var itdL = startItdL
            var itdR = startItdR
            var erWet = startErWet
            var ghostMix = startGhostMix
            var abyssMix = startAbyssMix
            var bandMix = startBandMix
            var whisperMix = startWhisperMix
            var studioMix = startStudioMix

            val lb0L = b0L; val lb1L = b1L; val lb2L = b2L; val la1L = a1L; val la2L = a2L
            val lb0R = b0R; val lb1R = b1R; val lb2R = b2R; val la1R = a1R; val la2R = a2R
            val lp1b0 = p1b0; val lp1b1 = p1b1; val lp1b2 = p1b2; val lp1a1 = p1a1; val lp1a2 = p1a2
            val lp2b0 = p2b0; val lp2b1 = p2b1; val lp2b2 = p2b2; val lp2a1 = p2a1; val lp2a2 = p2a2
            var lz1L = z1L; var lz2L = z2L; var lz1R = z1R; var lz2R = z2R
            var lp1z1L = p1z1L; var lp1z2L = p1z2L; var lp1z1R = p1z1R; var lp1z2R = p1z2R
            var lp2z1L = p2z1L; var lp2z2L = p2z2L; var lp2z1R = p2z1R; var lp2z2R = p2z2R
            var lbassLpL = bassLpL; var lbassLpR = bassLpR
            val lbassAlpha = if (dspMode >= NativeSpatialDsp.MODE_HYPER_3D) hyperBassAlpha else bassAlpha
            var lerLpL = erLpL; var lerLpR = erLpR
            val lerAirAlpha = erAirAlpha
            var lItdW = itdWriteIdx
            var lErW = erWriteIdx
            var lGhostW = ghostWriteIdx
            var lXtcW = xtcWriteIdx
            var lgvHpLp = gvHpLp; var lgvBpLp = gvBpLp
            var lgVowelHp2 = gVowelHp2
            var lgVowelLp1 = gVowelLp1; var lgVowelLp2 = gVowelLp2
            var lgSideHp1 = gSideHp1; var lgSideHp2 = gSideHp2
            var lgSideLp1 = gSideLp1; var lgSideLp2 = gSideLp2
            var lHarmPhUp = harmPhUp; var lHarmPhDn = harmPhDn; var lReplyLfoPh = replyLfoPhase
            var lCurRatioUp = curRatioUp; var lCurRatioDn = curRatioDn
            var lCurWinUp = curWinUp; var lCurWinDn = curWinDn
            var lCurDiatonic = curDiatonicMix
            var lgHiHpLp = gHiHpLp; var lgHiLp = gHiLp; var lgLoHpLp = gLoHpLp; var lgLoLp = gLoLp
            var lgApUp1 = gApUp1; var lgApUp2 = gApUp2; var lgApDn1 = gApDn1; var lgApDn2 = gApDn2
            var lVocFastEnv = vocFastEnv; var lVocSlowEnv = vocSlowEnv; var lPastVocEnv = pastVocEnv
            var lPercFastEnv = percFastEnv; var lPercSlowEnv = percSlowEnv; var lPercGate = percGate
            var lVocMidEnv = vocMidEnv; var lVocSideEnv = vocSideEnv
            var lClarityGate = clarityGate
            var lReplyClarityHold = replyClarityHold
            var lReplyPurityHold = replyPurityHold
            var lSustainGate = sustainGate; var lReplyGate = replyGate
            var lAbyssHpLpL = abyssHpLpL; var lAbyssHpLpR = abyssHpLpR
            var lBandVocLp = bandVocLp
            var lXtcLpL = xtcLpL; var lXtcLpR = xtcLpR
            var lSensSubLp = sensSubLp; var lSensVocHpLp = sensVocHpLp
            var lSensVocBp = sensVocBp; var lSensHiLp = sensHiLp; var lSensHiLp2 = sensHiLp2
            var accMidSq = 0f; var accSideSq = 0f; var accSubSq = 0f; var accVocSq = 0f; var accHiSq = 0f
            val erL0 = erTapL[0]; val erL1 = erTapL[1]; val erL2 = erTapL[2]; val erL3 = erTapL[3]
            val erL4 = erTapL[4]; val erL5 = erTapL[5]; val erL6 = erTapL[6]; val erL7 = erTapL[7]
            val erL8 = erTapL[8]; val erL9 = erTapL[9]
            val erR0 = erTapR[0]; val erR1 = erTapR[1]; val erR2 = erTapR[2]; val erR3 = erTapR[3]
            val erR4 = erTapR[4]; val erR5 = erTapR[5]; val erR6 = erTapR[6]; val erR7 = erTapR[7]
            val erR8 = erTapR[8]; val erR9 = erTapR[9]

            val mono = inputChannels == 1
            val runReverb = startRvWet > 1e-4f || endRvWet > 1e-4f

            var f = 0
            while (f < blockFrames) {
                val inL: Float
                val inR: Float
                if (isFloatPcm) {
                    inL = sanitizeInput(inputBuffer.float)
                    inR = if (mono) inL else sanitizeInput(inputBuffer.float)
                } else {
                    inL = inputBuffer.short * (1.0f / 32768.0f)
                    inR = if (mono) inL else inputBuffer.short * (1.0f / 32768.0f)
                }

                val directL: Float
                val directR: Float
                val revFeedL: Float
                val revFeedR: Float

                if (dspMode == NativeSpatialDsp.MODE_FSZ_DIRECTOR) {
                    val midRaw = 0.5f * (inL + inR)
                    val sideRaw = 0.5f * (inL - inR)
                    lSensSubLp += sensSubAlpha * (midRaw - lSensSubLp)
                    lSensVocHpLp += sensVocHpAlpha * (midRaw - lSensVocHpLp)
                    lSensVocBp += sensVocLpAlpha * ((midRaw - lSensVocHpLp) - lSensVocBp)
                    lSensHiLp += sensHiAlpha * (midRaw - lSensHiLp)
                    val hiStage1 = midRaw - lSensHiLp
                    lSensHiLp2 += sensHiAlpha * (hiStage1 - lSensHiLp2)
                    val hiRaw = hiStage1 - lSensHiLp2
                    accMidSq += midRaw * midRaw
                    accSideSq += sideRaw * sideRaw
                    accSubSq += lSensSubLp * lSensSubLp
                    accVocSq += lSensVocBp * lSensVocBp
                    accHiSq += hiRaw * hiRaw

                    lbassLpL += lbassAlpha * (inL - lbassLpL)
                    lbassLpR += lbassAlpha * (inR - lbassLpR)
                    val dirInL = inL - lbassLpL
                    val dirInR = inR - lbassLpR

                    val bassMono = 0.5f * (lbassLpL + lbassLpR)
                    val anchSubL = bassMono * INV_SQRT2 * bassGain
                    val anchSubR = bassMono * INV_SQRT2 * bassGain
                    val sweepSubL = bassMono * pL * bassGain
                    val sweepSubR = bassMono * pR * bassGain
                    val subAnchorFrac = 0.38f - 0.20f * whisperMix
                    val subSweepFrac = 1.0f - subAnchorFrac
                    val finalSubL = anchSubL * subAnchorFrac + sweepSubL * subSweepFrac
                    val finalSubR = anchSubR * subAnchorFrac + sweepSubR * subSweepFrac

                    if (needVocalBand) {
                        lgvHpLp += gvHpAlpha * (midRaw - lgvHpLp)
                        lgvBpLp += gvBpAlpha * ((midRaw - lgvHpLp) - lgvBpLp)
                    }

                    var cleanVowel = 0f
                    var wienerGate = 0f
                    if (runHollowTracker) {
                        lgVowelHp2 += gVowelHp2Alpha * (lgvBpLp - lgVowelHp2)
                        val vocHp2 = lgvBpLp - lgVowelHp2
                        lgVowelLp1 += gVowelAlpha * (vocHp2 - lgVowelLp1)
                        lgVowelLp2 += gVowelAlpha * (lgVowelLp1 - lgVowelLp2)

                        lgSideHp1 += gvHpAlpha * (sideRaw - lgSideHp1)
                        val sideHp1 = sideRaw - lgSideHp1
                        lgSideHp2 += gVowelHp2Alpha * (sideHp1 - lgSideHp2)
                        val sideHp2 = sideHp1 - lgSideHp2
                        lgSideLp1 += gVowelAlpha * (sideHp2 - lgSideLp1)
                        lgSideLp2 += gVowelAlpha * (lgSideLp1 - lgSideLp2)

                        val rawVAbs = abs(lgVowelLp2)
                        lPercFastEnv += (if (rawVAbs > lPercFastEnv) percFastAtkAlpha else percFastRelAlpha) * (rawVAbs - lPercFastEnv)
                        lPercSlowEnv += percSlowAlpha * (rawVAbs - lPercSlowEnv)
                        val percCrest = lPercFastEnv / max(lPercSlowEnv, 0.006f)
                        val targetPercGate = if (percCrest > 1.85f) {
                            (1.0f - (percCrest - 1.85f) * 0.55f).coerceIn(0.08f, 1.0f)
                        } else {
                            1.0f
                        }
                        lPercGate += (if (targetPercGate < lPercGate) percGateAtkAlpha else percGateRelAlpha) * (targetPercGate - lPercGate)

                        lVocMidEnv += domEnvAlpha * (rawVAbs - lVocMidEnv)
                        lVocSideEnv += domEnvAlpha * (abs(lgSideLp2) - lVocSideEnv)
                        val vocBandSum = lVocMidEnv + lVocSideEnv
                        val vocPurity = if (vocBandSum > 0.003f) (lVocMidEnv / vocBandSum) else 0f
                        val rawWiener = ((vocPurity - 0.50f) / 0.28f).coerceIn(0f, 1f)
                        wienerGate = rawWiener * rawWiener

                        val loudStereoWall = lVocSideEnv > 0.015f && vocPurity < 0.54f
                        if (loudStereoWall) {
                            lReplyPurityHold += replyHoldAtkAlpha * (0f - lReplyPurityHold)
                        } else if (vocBandSum > 0.008f) {
                            lReplyPurityHold += (if (wienerGate > lReplyPurityHold) replyHoldAtkAlpha else replyHoldRelAlpha) *
                                (wienerGate - lReplyPurityHold)
                        } else {
                            lReplyPurityHold += replyHoldRelAlpha * (0f - lReplyPurityHold)
                        }

                        val targetClarity = ((pitchClarity - 0.26f) / 0.36f).coerceIn(0f, 1f)
                        lClarityGate += (if (targetClarity > lClarityGate) clarityAtkAlpha else clarityRelAlpha) *
                            (targetClarity - lClarityGate)
                        lReplyClarityHold += (if (targetClarity > lReplyClarityHold) replyHoldAtkAlpha else replyHoldRelAlpha) *
                            (targetClarity - lReplyClarityHold)

                        cleanVowel = lgVowelLp2 * lPercGate
                        ghostBuf[lGhostW] = cleanVowel

                        pitchDecimAcc += cleanVowel
                        pitchDecimCounter++
                        if (pitchDecimCounter >= PITCH_DECIM) {
                            pitchBuf[pitchWriteIdx] = pitchDecimAcc * (1.0f / PITCH_DECIM.toFloat())
                            pitchWriteIdx = (pitchWriteIdx + 1) and PITCH_BUF_MASK
                            pitchDecimAcc = 0f
                            pitchDecimCounter = 0
                            pitchHopCounter++
                            if (pitchHopCounter >= PITCH_HOP) {
                                pitchHopCounter = 0
                                analyzePitchAndHarmony()
                            }
                        }
                    }

                    var mainL = dirInL
                    var mainR = dirInR

                    // Hát bè v3 (HOLLOW_TWIN): Vocal-Purity-Gated Diatonic PSOLA Harmony + Call-Response!
                    var ghostOutL = 0f
                    var ghostOutR = 0f
                    if (ghostMix > 1e-4f) {
                        val curAbs = abs(cleanVowel)
                        lVocFastEnv += (if (curAbs > lVocFastEnv) vocFastAtkAlpha else vocFastRelAlpha) * (curAbs - lVocFastEnv)
                        lVocSlowEnv += (if (curAbs > lVocSlowEnv) vocSlowAtkAlpha else vocSlowRelAlpha) * (curAbs - lVocSlowEnv)

                        val sustainRatio = lVocSlowEnv / max(lVocFastEnv, 0.006f)
                        val vocalPurityMask = wienerGate * lClarityGate
                        val targetSwell = if (lVocSlowEnv > 0.014f && sustainRatio > 0.56f) {
                            ((sustainRatio - 0.56f) / 0.30f).coerceIn(0f, 1f) * vocalPurityMask
                        } else {
                            0f
                        }
                        lSustainGate += (if (targetSwell > lSustainGate) gateAtkAlpha else gateRelAlpha) * (targetSwell - lSustainGate)

                        if (abs(tgtRatioUp - lCurRatioUp) > 0.35f) {
                            lCurRatioUp = tgtRatioUp
                        } else {
                            lCurRatioUp += ratioSmoothAlpha * (tgtRatioUp - lCurRatioUp)
                        }
                        if (abs(tgtRatioDn - lCurRatioDn) > 0.18f) {
                            lCurRatioDn = tgtRatioDn
                        } else {
                            lCurRatioDn += ratioSmoothAlpha * (tgtRatioDn - lCurRatioDn)
                        }
                        lCurWinUp += ratioSmoothAlpha * (tgtWinUp - lCurWinUp)
                        lCurWinDn += ratioSmoothAlpha * (tgtWinDn - lCurWinDn)
                        lCurDiatonic += ratioSmoothAlpha * (tgtDiatonicMix - lCurDiatonic)

                        val safeWinUp = max(256.0f, lCurWinUp)
                        val incUp = max(0.01f, lCurRatioUp - 1.0f) / safeWinUp
                        lHarmPhUp += incUp
                        if (lHarmPhUp >= 1.0f) lHarmPhUp -= 1.0f
                        val phUpA = lHarmPhUp
                        var phUpB = phUpA + 0.5f
                        if (phUpB >= 1.0f) phUpB -= 1.0f
                        val wUpA = 0.5f * (1.0f - cos(TWO_PI * phUpA.toDouble()).toFloat())
                        val wUpB = 1.0f - wUpA
                        val rawUp =
                            wUpA * readGhostFractionalDelay(ghostBuf, lGhostW, harmBaseUp + (1.0f - phUpA) * safeWinUp) +
                                wUpB * readGhostFractionalDelay(ghostBuf, lGhostW, harmBaseUp + (1.0f - phUpB) * safeWinUp)
                        lgHiHpLp += gHiHpAlpha * (rawUp - lgHiHpLp)
                        val hiHp = rawUp - lgHiHpLp
                        lgHiLp += gHiLpAlpha * (hiHp - lgHiLp)
                        val apCoeffU1 = 0.58f - 0.16f * lCurDiatonic
                        val apCoeffU2 = 0.50f - 0.14f * lCurDiatonic
                        val apU1 = apCoeffU1 * lgHiLp + lgApUp1
                        lgApUp1 = lgHiLp - apCoeffU1 * apU1
                        val highChoir = -apCoeffU2 * apU1 + lgApUp2
                        lgApUp2 = apU1 + apCoeffU2 * highChoir

                        val safeWinDn = max(256.0f, lCurWinDn)
                        val incDn = max(0.01f, 1.0f - lCurRatioDn) / safeWinDn
                        lHarmPhDn += incDn
                        if (lHarmPhDn >= 1.0f) lHarmPhDn -= 1.0f
                        val phDnA = lHarmPhDn
                        var phDnB = phDnA + 0.5f
                        if (phDnB >= 1.0f) phDnB -= 1.0f
                        val wDnA = 0.5f * (1.0f - cos(TWO_PI * phDnA.toDouble()).toFloat())
                        val wDnB = 1.0f - wDnA
                        val rawDn =
                            wDnA * readGhostFractionalDelay(ghostBuf, lGhostW, harmBaseDn + phDnA * safeWinDn) +
                                wDnB * readGhostFractionalDelay(ghostBuf, lGhostW, harmBaseDn + phDnB * safeWinDn)
                        lgLoHpLp += gLoHpAlpha * (rawDn - lgLoHpLp)
                        val loHp = rawDn - lgLoHpLp
                        lgLoLp += gLoLpAlpha * (loHp - lgLoLp)
                        val apCoeffD1 = 0.58f - 0.16f * lCurDiatonic
                        val apCoeffD2 = 0.50f - 0.14f * lCurDiatonic
                        val apD1 = -apCoeffD1 * lgLoLp + lgApDn1
                        lgApDn1 = lgLoLp + apCoeffD1 * apD1
                        val lowChoir = apCoeffD2 * apD1 + lgApDn2
                        lgApDn2 = apD1 - apCoeffD2 * lowChoir

                        lReplyLfoPh += replyLfoInc
                        if (lReplyLfoPh >= 1.0f) lReplyLfoPh -= 1.0f
                        val rAng = TWO_PI * lReplyLfoPh.toDouble()
                        val replyRawL = readGhostFractionalDelay(ghostBuf, lGhostW, replyDelayL + replyModDepth * sin(rAng).toFloat())
                        val replyRawR = readGhostFractionalDelay(ghostBuf, lGhostW, replyDelayR + replyModDepth * cos(rAng).toFloat())
                        val pastAbs = 0.5f * (abs(replyRawL) + abs(replyRawR))
                        lPastVocEnv += pastEnvAlpha * (pastAbs - lPastVocEnv)
                        val duckRatio = lVocFastEnv / max(lPastVocEnv, 0.008f)
                        val replyGuard = lReplyPurityHold * lReplyClarityHold
                        val targetReply = if (lPastVocEnv > 0.011f && duckRatio < 0.72f) {
                            ((0.72f - duckRatio) / 0.42f).coerceIn(0f, 1f) * replyGuard
                        } else {
                            0f
                        }
                        lReplyGate += (if (targetReply > lReplyGate) replyAtkAlpha else replyRelAlpha) * (targetReply - lReplyGate)

                        val hiGain = 0.58f - 0.14f * lCurDiatonic
                        val loGain = 0.54f - 0.12f * lCurDiatonic
                        val swellL = (lowChoir * loGain + highChoir * 0.08f) * lSustainGate
                        val swellR = (highChoir * hiGain + lowChoir * 0.08f) * lSustainGate
                        val ansL = (replyRawL * 0.72f + lowChoir * 0.30f) * lReplyGate
                        val ansR = (replyRawR * 0.72f + highChoir * 0.30f) * lReplyGate

                        ghostOutL = (swellL + ansL * 0.76f) * ghostMix * gain
                        ghostOutR = (swellR + ansR * 0.76f) * ghostMix * gain
                    }
                    if (runHollowTracker) {
                        lGhostW = (lGhostW + 1) and GHOST_MASK
                    }

                    // Ngồi giữa ban nhạc (BAND_SURROUND): vocal anchored front-center while instruments orbit 360°!
                    var bandVocOut = 0f
                    if (bandMix > 1e-4f) {
                        val vHold = lgvBpLp * (0.90f * bandMix)
                        mainL -= vHold
                        mainR -= vHold
                        lBandVocLp += bandVocShelfAlpha * (lgvBpLp - lBandVocLp)
                        val crispVoc = lgvBpLp + (lgvBpLp - lBandVocLp) * 0.22f
                        bandVocOut = crispVoc * (0.92f * INV_SQRT2 * 1.08f) * bandMix * gain
                    }

                    // Primary 6-Direction Binaural Path.
                    val midD = 0.5f * (mainL + mainR)
                    val sideD = 0.5f * (mainL - mainR) * sideScale
                    val panLIn = (midD + sideD) * pL * gain
                    val panRIn = (midD - sideD) * pR * gain

                    itdBufL[lItdW] = panLIn
                    itdBufR[lItdW] = panRIn
                    val delL = readFractionalDelay(itdBufL, lItdW, itdL)
                    val delR = readFractionalDelay(itdBufR, lItdW, itdR)
                    lItdW = (lItdW + 1) and ITD_MASK

                    val yL = lb0L * delL + lz1L
                    lz1L = lb1L * delL - la1L * yL + lz2L
                    lz2L = lb2L * delL - la2L * yL

                    val yR = lb0R * delR + lz1R
                    lz1R = lb1R * delR - la1R * yR + lz2R
                    lz2R = lb2R * delR - la2R * yR

                    val shL = delL + (yL - delL) * bqWetL
                    val shR = delR + (yR - delR) * bqWetR

                    val p1L = lp1b0 * shL + lp1z1L
                    lp1z1L = lp1b1 * shL - lp1a1 * p1L + lp1z2L
                    lp1z2L = lp1b2 * shL - lp1a2 * p1L

                    val p1R = lp1b0 * shR + lp1z1R
                    lp1z1R = lp1b1 * shR - lp1a1 * p1R + lp1z2R
                    lp1z2R = lp1b2 * shR - lp1a2 * p1R

                    val pinL = lp2b0 * p1L + lp2z1L
                    lp2z1L = lp2b1 * p1L - lp2a1 * pinL + lp2z2L
                    lp2z2L = lp2b2 * p1L - lp2a2 * pinL

                    val pinR = lp2b0 * p1R + lp2z1R
                    lp2z1R = lp2b1 * p1R - lp2a1 * pinR + lp2z2R
                    lp2z2R = lp2b2 * p1R - lp2a2 * pinR

                    // Directional Early Reflections (rich 6-tap studio control room in STUDIO_MONITORS!).
                    erBufL[lErW] = pinL + bandVocOut * 0.25f
                    erBufR[lErW] = pinR + bandVocOut * 0.25f
                    var erOutL = 0f
                    var erOutR = 0f
                    if (erWet > 1e-4f) {
                        val rawErL = if (studioMix > 0.35f) {
                            erBufL[(lErW - erL4) and ER_MASK] * 0.42f +
                                erBufR[(lErW - erL0) and ER_MASK] * -0.36f +
                                erBufL[(lErW - erL1) and ER_MASK] * 0.32f +
                                erBufR[(lErW - erL2) and ER_MASK] * -0.26f +
                                erBufL[(lErW - erL3) and ER_MASK] * 0.22f +
                                erBufR[(lErW - erL7) and ER_MASK] * -0.18f
                        } else {
                            erBufL[(lErW - erL4) and ER_MASK] * 0.44f +
                                erBufL[(lErW - erL5) and ER_MASK] * -0.34f +
                                erBufL[(lErW - erL6) and ER_MASK] * 0.28f +
                                erBufR[(lErW - erL7) and ER_MASK] * -0.18f
                        }
                        val rawErR = if (studioMix > 0.35f) {
                            erBufR[(lErW - erR4) and ER_MASK] * 0.42f +
                                erBufL[(lErW - erR0) and ER_MASK] * -0.36f +
                                erBufR[(lErW - erR1) and ER_MASK] * 0.32f +
                                erBufL[(lErW - erR2) and ER_MASK] * -0.26f +
                                erBufR[(lErW - erR3) and ER_MASK] * 0.22f +
                                erBufL[(lErW - erR7) and ER_MASK] * -0.18f
                        } else {
                            erBufR[(lErW - erR4) and ER_MASK] * 0.44f +
                                erBufR[(lErW - erR5) and ER_MASK] * -0.34f +
                                erBufR[(lErW - erR6) and ER_MASK] * 0.28f +
                                erBufL[(lErW - erR7) and ER_MASK] * -0.18f
                        }
                        lerLpL += lerAirAlpha * (rawErL - lerLpL)
                        lerLpR += lerAirAlpha * (rawErR - lerLpR)
                        erOutL = lerLpL * erWet
                        erOutR = lerLpR * erWet
                    }
                    lErW = (lErW + 1) and ER_MASK

                    var sumL = pinL + finalSubL + erOutL + ghostOutL + bandVocOut
                    var sumR = pinR + finalSubR + erOutR + ghostOutR + bandVocOut

                    // Abyss Vacuum 195 Hz deep cavern suction HPF (100% preserved!).
                    lAbyssHpLpL += abyssHpAlpha * (sumL - lAbyssHpLpL)
                    lAbyssHpLpR += abyssHpAlpha * (sumR - lAbyssHpLpR)
                    if (abyssMix > 1e-4f) {
                        val vac = 0.84f * abyssMix
                        sumL -= lAbyssHpLpL * vac
                        sumR -= lAbyssHpLpR * vac
                    }

                    // Studio Monitors: true 0.27 ms head-shadowed Binaural Crossfeed on BOTH vocal & instruments!
                    xtcBufL[lXtcW] = sumL
                    xtcBufR[lXtcW] = sumR
                    if (studioMix > 1e-4f) {
                        val delR = xtcBufR[(lXtcW - xtcTap) and XTC_MASK]
                        val delL = xtcBufL[(lXtcW - xtcTap) and XTC_MASK]
                        lXtcLpR += xtcLpAlpha * (delR - lXtcLpR)
                        lXtcLpL += xtcLpAlpha * (delL - lXtcLpL)
                        val directScale = 1.0f - 0.14f * studioMix
                        val feedScale = 0.38f * studioMix
                        val norm = 1.0f - 0.08f * studioMix
                        sumL = (sumL * directScale + lXtcLpR * feedScale) * norm
                        sumR = (sumR * directScale + lXtcLpL * feedScale) * norm
                    }
                    lXtcW = (lXtcW + 1) and XTC_MASK

                    directL = sumL
                    directR = sumR
                    val leadRevKeep = 1.0f - 0.72f * ghostMix
                    revFeedL = pinL * leadRevKeep + ghostOutL * 0.95f + bandVocOut * 0.18f
                    revFeedR = pinR * leadRevKeep + ghostOutR * 0.95f + bandVocOut * 0.18f
                } else if (dspMode == NativeSpatialDsp.MODE_HYPER_3D) {
                    lbassLpL += lbassAlpha * (inL - lbassLpL)
                    lbassLpR += lbassAlpha * (inR - lbassLpR)
                    val dirInL = inL - lbassLpL
                    val dirInR = inR - lbassLpR

                    val bassMono = 0.5f * (lbassLpL + lbassLpR)
                    val anchSubL = bassMono * INV_SQRT2 * bassGain
                    val anchSubR = bassMono * INV_SQRT2 * bassGain
                    val sweepSubL = bassMono * pL * bassGain
                    val sweepSubR = bassMono * pR * bassGain
                    val finalSubL = anchSubL * 0.55f + sweepSubL * 0.45f
                    val finalSubR = anchSubR * 0.55f + sweepSubR * 0.45f

                    val midD = 0.5f * (dirInL + dirInR)
                    val sideD = 0.5f * (dirInL - dirInR) * sideScale
                    val panLIn = (midD + sideD) * pL * gain
                    val panRIn = (midD - sideD) * pR * gain

                    itdBufL[lItdW] = panLIn
                    itdBufR[lItdW] = panRIn
                    val delL = readFractionalDelay(itdBufL, lItdW, itdL)
                    val delR = readFractionalDelay(itdBufR, lItdW, itdR)
                    lItdW = (lItdW + 1) and ITD_MASK

                    val yL = lb0L * delL + lz1L
                    lz1L = lb1L * delL - la1L * yL + lz2L
                    lz2L = lb2L * delL - la2L * yL

                    val yR = lb0R * delR + lz1R
                    lz1R = lb1R * delR - la1R * yR + lz2R
                    lz2R = lb2R * delR - la2R * yR

                    val shL = delL + (yL - delL) * bqWetL
                    val shR = delR + (yR - delR) * bqWetR

                    val p1L = lp1b0 * shL + lp1z1L
                    lp1z1L = lp1b1 * shL - lp1a1 * p1L + lp1z2L
                    lp1z2L = lp1b2 * shL - lp1a2 * p1L

                    val p1R = lp1b0 * shR + lp1z1R
                    lp1z1R = lp1b1 * shR - lp1a1 * p1R + lp1z2R
                    lp1z2R = lp1b2 * shR - lp1a2 * p1R

                    val pinL = lp2b0 * p1L + lp2z1L
                    lp2z1L = lp2b1 * p1L - lp2a1 * pinL + lp2z2L
                    lp2z2L = lp2b2 * p1L - lp2a2 * pinL

                    val pinR = lp2b0 * p1R + lp2z1R
                    lp2z1R = lp2b1 * p1R - lp2a1 * pinR + lp2z2R
                    lp2z2R = lp2b2 * p1R - lp2a2 * pinR

                    erBufL[lErW] = pinL
                    erBufR[lErW] = pinR
                    var erOutL = 0f
                    var erOutR = 0f
                    if (erWet > 1e-4f) {
                        val rawErL =
                            erBufL[(lErW - erL4) and ER_MASK] * 0.44f +
                                erBufL[(lErW - erL5) and ER_MASK] * -0.34f +
                                erBufL[(lErW - erL6) and ER_MASK] * 0.28f +
                                erBufR[(lErW - erL7) and ER_MASK] * -0.18f
                        val rawErR =
                            erBufR[(lErW - erR4) and ER_MASK] * 0.44f +
                                erBufR[(lErW - erR5) and ER_MASK] * -0.34f +
                                erBufR[(lErW - erR6) and ER_MASK] * 0.28f +
                                erBufL[(lErW - erR7) and ER_MASK] * -0.18f
                        lerLpL += lerAirAlpha * (rawErL - lerLpL)
                        lerLpR += lerAirAlpha * (rawErR - lerLpR)
                        erOutL = lerLpL * erWet
                        erOutR = lerLpR * erWet
                    }
                    lErW = (lErW + 1) and ER_MASK

                    directL = pinL + finalSubL + erOutL
                    directR = pinR + finalSubR + erOutR
                    revFeedL = pinL
                    revFeedR = pinR
                } else if (dspMode == NativeSpatialDsp.MODE_BINAURAL_8D) {
                    lbassLpL += lbassAlpha * (inL - lbassLpL)
                    lbassLpR += lbassAlpha * (inR - lbassLpR)
                    val highL = inL - lbassLpL
                    val highR = inR - lbassLpR
                    val bassCenter = 0.5f * (lbassLpL + lbassLpR)
                    val anchBassL = (lbassLpL + (bassCenter - lbassLpL) * 0.80f) * INV_SQRT2 * gain
                    val anchBassR = (lbassLpR + (bassCenter - lbassLpR) * 0.80f) * INV_SQRT2 * gain

                    val midH = 0.5f * (highL + highR)
                    val sideH = 0.5f * (highL - highR) * sideScale
                    val panLIn = (midH + sideH) * pL * gain
                    val panRIn = (midH - sideH) * pR * gain

                    itdBufL[lItdW] = panLIn
                    itdBufR[lItdW] = panRIn
                    val delL = readFractionalDelay(itdBufL, lItdW, itdL)
                    val delR = readFractionalDelay(itdBufR, lItdW, itdR)
                    lItdW = (lItdW + 1) and ITD_MASK

                    val yL = lb0L * delL + lz1L
                    lz1L = lb1L * delL - la1L * yL + lz2L
                    lz2L = lb2L * delL - la2L * yL

                    val yR = lb0R * delR + lz1R
                    lz1R = lb1R * delR - la1R * yR + lz2R
                    lz2R = lb2R * delR - la2R * yR

                    val shL = delL + (yL - delL) * bqWetL
                    val shR = delR + (yR - delR) * bqWetR

                    val pinL = lp1b0 * shL + lp1z1L
                    lp1z1L = lp1b1 * shL - lp1a1 * pinL + lp1z2L
                    lp1z2L = lp1b2 * shL - lp1a2 * pinL

                    val pinR = lp1b0 * shR + lp1z1R
                    lp1z1R = lp1b1 * shR - lp1a1 * pinR + lp1z2R
                    lp1z2R = lp1b2 * shR - lp1a2 * pinR

                    erBufL[lErW] = pinL
                    erBufR[lErW] = pinR
                    var erOutL = 0f
                    var erOutR = 0f
                    if (erWet > 1e-4f) {
                        val rawErL =
                            erBufL[(lErW - erL0) and ER_MASK] * 0.46f +
                                erBufR[(lErW - erL1) and ER_MASK] * -0.34f +
                                erBufL[(lErW - erL2) and ER_MASK] * 0.26f +
                                erBufR[(lErW - erL3) and ER_MASK] * -0.20f
                        val rawErR =
                            erBufR[(lErW - erR0) and ER_MASK] * 0.46f +
                                erBufL[(lErW - erR1) and ER_MASK] * -0.34f +
                                erBufR[(lErW - erR2) and ER_MASK] * 0.26f +
                                erBufL[(lErW - erR3) and ER_MASK] * -0.20f
                        lerLpL += lerAirAlpha * (rawErL - lerLpL)
                        lerLpR += lerAirAlpha * (rawErR - lerLpR)
                        erOutL = lerLpL * erWet
                        erOutR = lerLpR * erWet
                    }
                    lErW = (lErW + 1) and ER_MASK

                    directL = pinL + anchBassL + erOutL
                    directR = pinR + anchBassR + erOutR
                    revFeedL = pinL
                    revFeedR = pinR
                } else {
                    // REAL PHYSICAL ACOUSTIC SPACE (Live Space v2 — 1:1 mirror of spatial_dsp.cpp):
                    val xL = inL * pL * gain
                    val xR = inR * pR * gain

                    val yL = lb0L * xL + lz1L
                    lz1L = lb1L * xL - la1L * yL + lz2L
                    lz2L = lb2L * xL - la2L * yL

                    val yR = lb0R * xR + lz1R
                    lz1R = lb1R * xR - la1R * yR + lz2R
                    lz2R = lb2R * xR - la2R * yR

                    val bqL = xL + (yL - xL) * bqWetL
                    val bqR = xR + (yR - xR) * bqWetR

                    xtcBufL[lXtcW] = bqL
                    xtcBufR[lXtcW] = bqR
                    if (erWet > 1e-4f) {
                        val delR = xtcBufR[(lXtcW - xtcTap) and XTC_MASK]
                        val delL = xtcBufL[(lXtcW - xtcTap) and XTC_MASK]
                        lXtcLpR += xtcLpAlpha * (delR - lXtcLpR)
                        lXtcLpL += xtcLpAlpha * (delL - lXtcLpL)
                        val xf = (erWet * 0.38f).coerceIn(0f, 0.15f)
                        val extL = bqL * (1.0f - 0.14f * xf) + lXtcLpR * xf
                        val extR = bqR * (1.0f - 0.14f * xf) + lXtcLpL * xf

                        erBufL[lErW] = extL
                        erBufR[lErW] = extR
                        val rawErL: Float
                        val rawErR: Float
                        if (lRoomSize < 0.72f) {
                            rawErL =
                                erBufL[(lErW - erL4) and ER_MASK] * 0.44f +
                                    erBufR[(lErW - erL5) and ER_MASK] * -0.36f +
                                    erBufL[(lErW - erL0) and ER_MASK] * 0.30f +
                                    erBufR[(lErW - erL6) and ER_MASK] * -0.26f +
                                    erBufL[(lErW - erL1) and ER_MASK] * 0.22f +
                                    erBufR[(lErW - erL7) and ER_MASK] * -0.18f
                            rawErR =
                                erBufR[(lErW - erR4) and ER_MASK] * 0.44f +
                                    erBufL[(lErW - erR5) and ER_MASK] * -0.36f +
                                    erBufR[(lErW - erR0) and ER_MASK] * 0.30f +
                                    erBufL[(lErW - erR6) and ER_MASK] * -0.26f +
                                    erBufR[(lErW - erR1) and ER_MASK] * 0.22f +
                                    erBufL[(lErW - erR7) and ER_MASK] * -0.18f
                        } else if (lRoomSize < 0.90f) {
                            rawErL =
                                erBufL[(lErW - erL0) and ER_MASK] * 0.42f +
                                    erBufR[(lErW - erL1) and ER_MASK] * -0.36f +
                                    erBufL[(lErW - erL6) and ER_MASK] * 0.32f +
                                    erBufR[(lErW - erL2) and ER_MASK] * -0.28f +
                                    erBufL[(lErW - erL7) and ER_MASK] * 0.22f +
                                    erBufR[(lErW - erL3) and ER_MASK] * -0.18f
                            rawErR =
                                erBufR[(lErW - erR0) and ER_MASK] * 0.42f +
                                    erBufL[(lErW - erR1) and ER_MASK] * -0.36f +
                                    erBufR[(lErW - erR6) and ER_MASK] * 0.32f +
                                    erBufL[(lErW - erR2) and ER_MASK] * -0.28f +
                                    erBufR[(lErW - erR7) and ER_MASK] * 0.22f +
                                    erBufL[(lErW - erR3) and ER_MASK] * -0.18f
                        } else {
                            rawErL =
                                erBufL[(lErW - erL1) and ER_MASK] * 0.40f +
                                    erBufR[(lErW - erL2) and ER_MASK] * -0.34f +
                                    erBufL[(lErW - erL3) and ER_MASK] * 0.30f +
                                    erBufR[(lErW - erL8) and ER_MASK] * -0.26f +
                                    erBufL[(lErW - erL9) and ER_MASK] * 0.22f +
                                    erBufR[(lErW - erL7) and ER_MASK] * -0.16f
                            rawErR =
                                erBufR[(lErW - erR1) and ER_MASK] * 0.40f +
                                    erBufL[(lErW - erR2) and ER_MASK] * -0.34f +
                                    erBufR[(lErW - erR3) and ER_MASK] * 0.30f +
                                    erBufL[(lErW - erR8) and ER_MASK] * -0.26f +
                                    erBufR[(lErW - erR9) and ER_MASK] * 0.22f +
                                    erBufL[(lErW - erR7) and ER_MASK] * -0.16f
                        }
                        lerLpL += lerAirAlpha * (rawErL - lerLpL)
                        lerLpR += lerAirAlpha * (rawErR - lerLpR)
                        val erOutL = lerLpL * erWet
                        val erOutR = lerLpR * erWet
                        directL = extL + erOutL
                        directR = extR + erOutR
                        revFeedL = extL + erOutL * 0.35f
                        revFeedR = extR + erOutR * 0.35f
                    } else {
                        erBufL[lErW] = bqL
                        erBufR[lErW] = bqR
                        directL = bqL
                        directR = bqR
                        revFeedL = bqL
                        revFeedR = bqR
                    }
                    lErW = (lErW + 1) and ER_MASK
                    lXtcW = (lXtcW + 1) and XTC_MASK
                }

                val procL: Float
                val procR: Float
                if (runReverb) {
                    processFdnSample(revFeedL, revFeedR)
                    var revOutL = fdnOutL
                    var revOutR = fdnOutR
                    if (dspMode == NativeSpatialDsp.MODE_FSZ_DIRECTOR) {
                        val voidOpen = max((rvWet - 0.16f) * 5.0f, studioMix).coerceIn(0f, 1f)
                        revOutL *= ((0.25f + 0.75f * pL) * (1.0f - voidOpen) + voidOpen)
                        revOutR *= ((0.25f + 0.75f * pR) * (1.0f - voidOpen) + voidOpen)
                    } else if (dspMode == NativeSpatialDsp.MODE_HYPER_3D) {
                        revOutL *= (0.25f + 0.75f * pL)
                        revOutR *= (0.25f + 0.75f * pR)
                    }
                    procL = directL + (revOutL - directL) * rvWet
                    procR = directR + (revOutR - directR) * rvWet
                } else {
                    procL = directL
                    procR = directR
                }

                val finalL = softLimit(inL + (procL - inL) * blend)
                val finalR = softLimit(inR + (procR - inR) * blend)

                if (isFloatPcm) {
                    out.putFloat(finalL)
                    out.putFloat(finalR)
                } else {
                    val sL = (finalL * 32767.0f).roundToInt().coerceIn(-32768, 32767).toShort()
                    val sR = (finalR * 32767.0f).roundToInt().coerceIn(-32768, 32767).toShort()
                    out.putShort(sL)
                    out.putShort(sR)
                }

                blend += blendStep
                pL += panLStep
                pR += panRStep
                gain += gainStep
                bqWetL += bqWetLStep
                bqWetR += bqWetRStep
                rvWet += rvWetStep
                erWet += erWetStep
                if (dspMode >= NativeSpatialDsp.MODE_BINAURAL_8D) {
                    sideScale += sideScaleStep
                    itdL += itdLStep
                    itdR += itdRStep
                }
                if (dspMode >= NativeSpatialDsp.MODE_HYPER_3D) {
                    bassGain += bassGainStep
                }
                if (dspMode == NativeSpatialDsp.MODE_FSZ_DIRECTOR) {
                    ghostMix += ghostMixStep
                    abyssMix += abyssMixStep
                    bandMix += bandMixStep
                    whisperMix += whisperMixStep
                    studioMix += studioMixStep
                }
                f++
            }

            z1L = sanitizeState(lz1L); z2L = sanitizeState(lz2L)
            z1R = sanitizeState(lz1R); z2R = sanitizeState(lz2R)
            erLpL = sanitizeState(lerLpL); erLpR = sanitizeState(lerLpR)
            erWriteIdx = lErW
            if (dspMode == NativeSpatialDsp.MODE_LIVE_SPACE) {
                xtcLpL = sanitizeState(lXtcLpL); xtcLpR = sanitizeState(lXtcLpR)
                xtcWriteIdx = lXtcW
            }
            if (dspMode >= NativeSpatialDsp.MODE_BINAURAL_8D) {
                bassLpL = sanitizeState(lbassLpL); bassLpR = sanitizeState(lbassLpR)
                p1z1L = sanitizeState(lp1z1L); p1z2L = sanitizeState(lp1z2L)
                p1z1R = sanitizeState(lp1z1R); p1z2R = sanitizeState(lp1z2R)
                itdWriteIdx = lItdW
            }
            if (dspMode >= NativeSpatialDsp.MODE_HYPER_3D) {
                p2z1L = sanitizeState(lp2z1L); p2z2L = sanitizeState(lp2z2L)
                p2z1R = sanitizeState(lp2z1R); p2z2R = sanitizeState(lp2z2R)
            }
            if (dspMode == NativeSpatialDsp.MODE_FSZ_DIRECTOR) {
                ghostWriteIdx = lGhostW
                xtcWriteIdx = lXtcW
                gvHpLp = sanitizeState(lgvHpLp); gvBpLp = sanitizeState(lgvBpLp)
                gVowelHp2 = sanitizeState(lgVowelHp2)
                gVowelLp1 = sanitizeState(lgVowelLp1); gVowelLp2 = sanitizeState(lgVowelLp2)
                gSideHp1 = sanitizeState(lgSideHp1); gSideHp2 = sanitizeState(lgSideHp2)
                gSideLp1 = sanitizeState(lgSideLp1); gSideLp2 = sanitizeState(lgSideLp2)
                harmPhUp = lHarmPhUp; harmPhDn = lHarmPhDn; replyLfoPhase = lReplyLfoPh
                curRatioUp = lCurRatioUp; curRatioDn = lCurRatioDn
                curWinUp = lCurWinUp; curWinDn = lCurWinDn
                curDiatonicMix = lCurDiatonic
                gHiHpLp = sanitizeState(lgHiHpLp); gHiLp = sanitizeState(lgHiLp)
                gLoHpLp = sanitizeState(lgLoHpLp); gLoLp = sanitizeState(lgLoLp)
                gApUp1 = sanitizeState(lgApUp1); gApUp2 = sanitizeState(lgApUp2)
                gApDn1 = sanitizeState(lgApDn1); gApDn2 = sanitizeState(lgApDn2)
                vocFastEnv = sanitizeState(lVocFastEnv); vocSlowEnv = sanitizeState(lVocSlowEnv)
                pastVocEnv = sanitizeState(lPastVocEnv)
                percFastEnv = sanitizeState(lPercFastEnv); percSlowEnv = sanitizeState(lPercSlowEnv)
                percGate = sanitizeState(lPercGate)
                vocMidEnv = sanitizeState(lVocMidEnv); vocSideEnv = sanitizeState(lVocSideEnv)
                clarityGate = sanitizeState(lClarityGate)
                replyClarityHold = sanitizeState(lReplyClarityHold)
                replyPurityHold = sanitizeState(lReplyPurityHold)
                sustainGate = sanitizeState(lSustainGate); replyGate = sanitizeState(lReplyGate)
                abyssHpLpL = sanitizeState(lAbyssHpLpL); abyssHpLpR = sanitizeState(lAbyssHpLpR)
                bandVocLp = sanitizeState(lBandVocLp)
                xtcLpL = sanitizeState(lXtcLpL); xtcLpR = sanitizeState(lXtcLpR)
                sensSubLp = sanitizeState(lSensSubLp); sensVocHpLp = sanitizeState(lSensVocHpLp)
                sensVocBp = sanitizeState(lSensVocBp); sensHiLp = sanitizeState(lSensHiLp); sensHiLp2 = sanitizeState(lSensHiLp2)
                val invN = 1.0f / max(1, blockFrames).toFloat()
                fszDirector.analyzeBlock(
                    rawMidRms = sqrt(max(0f, accMidSq) * invN),
                    rawSideRms = sqrt(max(0f, accSideSq) * invN),
                    rawSubRms = sqrt(max(0f, accSubSq) * invN),
                    rawVocalRms = sqrt(max(0f, accVocSq) * invN),
                    rawHighRms = sqrt(max(0f, accHiSq) * invN),
                    dtSeconds = blockFrames.toDouble() / sampleRate.toDouble(),
                )
            }
            if (runReverb) {
                var i = 0
                while (i < FDN_CHANNELS) {
                    fdnStore[i] = sanitizeState(fdnStore[i])
                    fdnDcLp[i] = sanitizeState(fdnDcLp[i])
                    i++
                }
            }

            spatialBlend = endBlend
            curPanL = endPanL
            curPanR = endPanR
            curVoiceGain = endGain
            curBassGain = endBassGain
            curBiquadWetL = endBqWetL
            curBiquadWetR = endBqWetR
            curReverbWet = endRvWet
            curSideScale = endSideScale
            curItdL = endItdL
            curItdR = endItdR
            curErWet = endErWet
            curGhostMix = endGhostMix
            curAbyssMix = endAbyssMix
            curBandMix = endBandMix
            curWhisperMix = endWhisperMix
            curStudioMix = endStudioMix

            framesProcessed += blockFrames
        }

        out.flip()
    }

    private fun readFractionalDelay(buf: FloatArray, writeIdx: Int, delaySamples: Float): Float {
        val d = delaySamples.coerceIn(0f, (ITD_BUF_SIZE - 3).toFloat())
        val intD = d.toInt()
        val frac = d - intD
        val idx0 = (writeIdx - intD) and ITD_MASK
        val idx1 = (writeIdx - intD - 1) and ITD_MASK
        return buf[idx0] + (buf[idx1] - buf[idx0]) * frac
    }

    private fun readGhostFractionalDelay(buf: FloatArray, writeIdx: Int, delaySamples: Float): Float {
        val d = delaySamples.coerceIn(1f, (GHOST_BUF_SIZE - 3).toFloat())
        val intD = d.toInt()
        val frac = d - intD
        val idx0 = (writeIdx - intD) and GHOST_MASK
        val idx1 = (writeIdx - intD - 1) and GHOST_MASK
        return buf[idx0] + (buf[idx1] - buf[idx0]) * frac
    }

    /**
     * 1:1 Kotlin mirror of `spatial_dsp.cpp::analyzePitchAndHarmony()`:
     * Runs once every 1024 audio frames (~21.3 ms @ 48 kHz) on the 8x-decimated pure vowel buffer:
     * 1. YIN CMNDF pitch detector (85 Hz..1000 Hz) with parabolic sub-cent interpolation;
     * 2. 12-bin Krumhansl-Kessler Chromagram Major/Minor Song Key lock (~6s sliding memory);
     * 3. Diatonic 3rd/4th harmony target ratios (+3/+4 st UP, -3/-4/-5 st DOWN) with fail-safe
     *    octave fallback (+12/-12 st) whenever key or pitch confidence is low or chromatic;
     * 4. Even-period Pitch-Synchronous Overlap-Add window length (win = 2 * k * T0) for zero
     *    crossfade phase cancellation.
     */
    private fun analyzePitchAndHarmony() {
        if (sampleRate <= 0) return
        yinAnalyzeCallCount++
        val decSr = sampleRate.toFloat() / PITCH_DECIM.toFloat()
        val minLag = max(4, floor(decSr / 1000.0f).toInt())
        val maxLag = min(96, ceil(decSr / 85.0f).toInt())
        val yinW = 128

        val totalNeed = yinW + maxLag + 2
        val startIdx = (pitchWriteIdx - totalNeed) and PITCH_BUF_MASK
        var energy = 0f
        var i = 0
        while (i < totalNeed) {
            val s = pitchBuf[(startIdx + i) and PITCH_BUF_MASK]
            yinWin[i] = s
            if (i < yinW) energy += s * s
            i++
        }
        val rms = sqrt(energy / yinW.toFloat())

        // Gently decay chroma memory (~6s time constant) so song key adapts smoothly on modulation.
        chromaTotal *= 0.9965f
        for (c in 0 until 12) {
            chromaHist[c] *= 0.9965f
        }

        if (rms < 0.012f) {
            pitchClarity *= 0.7f
            if (pitchHoldHops > 0) {
                pitchHoldHops--
            } else {
                tgtDiatonicMix = 0f
            }
            return
        }

        // 1. YIN Difference + CMNDF.
        yinDiff[0] = 0f
        yinCmnd[0] = 1.0f
        var runningSum = 0f
        var tau = 1
        while (tau <= maxLag + 1) {
            var diff = 0f
            var j = 0
            while (j < yinW) {
                val d = yinWin[j] - yinWin[j + tau]
                diff += d * d
                j++
            }
            yinDiff[tau] = diff
            runningSum += diff
            yinCmnd[tau] = if (runningSum > 1e-12f) (diff * tau.toFloat() / runningSum) else 1.0f
            tau++
        }

        // First local minimum below 0.24 threshold (avoids octave-doubling traps!).
        var bestTau = -1
        var bestVal = 1.0f
        tau = minLag
        while (tau <= maxLag) {
            if (yinCmnd[tau] < 0.24f) {
                while (tau + 1 <= maxLag && yinCmnd[tau + 1] < yinCmnd[tau]) {
                    tau++
                }
                bestTau = tau
                bestVal = yinCmnd[tau]
                break
            }
            tau++
        }
        if (bestTau < 0) {
            tau = minLag
            while (tau <= maxLag) {
                if (yinCmnd[tau] < bestVal) {
                    bestVal = yinCmnd[tau]
                    bestTau = tau
                }
                tau++
            }
        }

        val clarity = ((0.34f - bestVal) / 0.26f).coerceIn(0f, 1f)
        pitchClarity = pitchClarity * 0.45f + clarity * 0.55f

        if (bestTau < minLag || clarity < 0.35f) {
            if (pitchHoldHops > 0) {
                pitchHoldHops--
            } else if (pitchClarity < 0.20f) {
                tgtDiatonicMix = 0f
                tgtRatioUp = 2.0f
                tgtRatioDn = 0.5f
                tgtWinUp = harmWinUp
                tgtWinDn = harmWinDn
            }
            return
        }

        // Textbook YIN Step 5: unbiased parabolic interpolation on raw difference d(tau) (NOT skewed CMNDF!).
        var tauInterp = bestTau.toFloat()
        if (bestTau > minLag && bestTau < maxLag) {
            val s0 = yinDiff[bestTau - 1]
            val s1 = yinDiff[bestTau]
            val s2 = yinDiff[bestTau + 1]
            if (s1 <= s0 && s1 <= s2) {
                val denom = 2.0f * (s0 - 2.0f * s1 + s2)
                if (abs(denom) > 1e-9f) {
                    val delta = ((s0 - s2) / denom).coerceIn(-0.5f, 0.5f)
                    tauInterp += delta
                }
            }
        }

        val f0 = decSr / max(tauInterp, 1.0f)
        if (f0 < 85.0f || f0 > 1000.0f) return
        lastGoodF0Hz = f0
        pitchHoldHops = 14

        // 2. Pitch-Synchronous Overlap-Add window (exact EVEN multiple 2*k*T0 -> zero phase cancel!).
        val srF = sampleRate.toFloat()
        val periodSamples = srF / f0
        val halfCycles = (0.018f * srF / periodSamples).roundToInt().coerceIn(2, 12)
        val psolaWin = (2.0f * halfCycles.toFloat() * periodSamples).coerceIn(0.020f * srF, 0.056f * srF)
        tgtWinUp = psolaWin
        tgtWinDn = psolaWin

        // 3. 12-Bin Chromagram Accumulation + Krumhansl-Kessler Major/Minor Key Lock.
        val midi = 69.0f + 12.0f * log2(f0 / 440.0f)
        val pc = ((midi.roundToInt() % 12) + 12) % 12
        val weight = clarity * min(rms * 4.0f, 1.0f)
        chromaHist[pc] += weight
        chromaTotal += weight

        var maxBin = 0f
        var meanChroma = 0f
        for (c in 0 until 12) {
            if (chromaHist[c] > maxBin) maxBin = chromaHist[c]
            meanChroma += chromaHist[c]
        }
        meanChroma /= 12.0f
        var distinctPcs = 0
        var chromaVar = 0f
        for (c in 0 until 12) {
            if (maxBin > 1e-6f && chromaHist[c] >= maxBin * 0.14f) distinctPcs++
            val d = chromaHist[c] - meanChroma
            chromaVar += d * d
        }

        if (distinctPcs >= 2 && chromaTotal >= 1.4f && chromaVar > 1e-6f) {
            val invStd = 1.0f / sqrt(chromaVar)
            var bestCorr = -2.0f
            var secondCorr = -2.0f
            var bestRoot = lockedKeyRoot
            var bestMin = lockedKeyMinor

            for (r in 0 until 12) {
                var dotMaj = 0f
                var dotMin = 0f
                for (k in 0 until 12) {
                    val cVal = (chromaHist[(r + k) % 12] - meanChroma) * invStd
                    dotMaj += cVal * MAJ_PROFILE[k]
                    dotMin += cVal * MIN_PROFILE[k]
                }
                if (dotMaj > bestCorr) {
                    secondCorr = bestCorr
                    bestCorr = dotMaj
                    bestRoot = r
                    bestMin = false
                } else if (dotMaj > secondCorr) {
                    secondCorr = dotMaj
                }
                if (dotMin > bestCorr) {
                    secondCorr = bestCorr
                    bestCorr = dotMin
                    bestRoot = r
                    bestMin = true
                } else if (dotMin > secondCorr) {
                    secondCorr = dotMin
                }
            }

            val margin = bestCorr - secondCorr
            if (bestCorr > 0.42f && (margin > 0.04f || keyConfidence < 0.35f)) {
                lockedKeyRoot = bestRoot
                lockedKeyMinor = bestMin
            }
            val targetConf = ((bestCorr - 0.36f) / 0.32f).coerceIn(0f, 1f)
            keyConfidence = keyConfidence * 0.70f + targetConf * 0.30f
        } else {
            keyConfidence *= 0.92f
        }

        // 4. Compute Exact Diatonic Harmony Intervals (+3/+4 st UP, -3/-4/-5 st DOWN) with Fail-Safe Octave!
        if (keyConfidence >= 0.38f) {
            val deg = (pc - lockedKeyRoot + 12) % 12
            val upSt = if (lockedKeyMinor) MIN_UP_ST[deg] else MAJ_UP_ST[deg]
            val dnSt = if (lockedKeyMinor) MIN_DOWN_ST[deg] else MAJ_DOWN_ST[deg]
            if (upSt != 0 && dnSt != 0) {
                tgtRatioUp = 2.0f.pow(upSt.toFloat() / 12.0f)
                tgtRatioDn = 2.0f.pow(dnSt.toFloat() / 12.0f)
                tgtDiatonicMix = 1.0f
                return
            }
        }
        tgtRatioUp = 2.0f
        tgtRatioDn = 0.5f
        tgtDiatonicMix = 0.0f
    }

    private fun allocateDelayLinesIfNeeded(rate: Int) {
        if (allocatedSampleRate == rate && fdnBuf.size == FDN_CHANNELS && inDiffBufL.size == IN_DIFF_STAGES) {
            return
        }
        val scale = rate.toDouble() / 44100.0
        inDiffBufL = Array(IN_DIFF_STAGES) { s ->
            FloatArray(max(16, (IN_DIFF_L_44K[s] * scale).roundToInt() or 1))
        }
        inDiffBufR = Array(IN_DIFF_STAGES) { s ->
            FloatArray(max(16, (IN_DIFF_R_44K[s] * scale).roundToInt() or 1))
        }
        fdnModDepth = max(4.0f, (0.00058 * rate).toFloat())
        val modPad = ceil(fdnModDepth).toInt() + 8
        fdnBuf = Array(FDN_CHANNELS) { i ->
            val baseInt = max(64, (FDN_BASE_44K[i] * scale).roundToInt() or 1)
            val cap = nextPow2(baseInt + modPad)
            fdnMask[i] = cap - 1
            fdnBaseDelay[i] = baseInt.toFloat()
            FloatArray(cap)
        }
        allocatedSampleRate = rate
        clearDspDelayLines()
    }

    private fun clearDspDelayLines() {
        if (nativeHandle != 0L) {
            NativeSpatialDsp.nativeClear(nativeHandle)
        }
        z1L = 0f; z2L = 0f; z1R = 0f; z2R = 0f
        p1z1L = 0f; p1z2L = 0f; p1z1R = 0f; p1z2R = 0f
        p2z1L = 0f; p2z2L = 0f; p2z1R = 0f; p2z2R = 0f
        bassLpL = 0f; bassLpR = 0f
        erLpL = 0f; erLpR = 0f
        itdWriteIdx = 0
        erWriteIdx = 0
        ghostWriteIdx = 0
        xtcWriteIdx = 0
        gvHpLp = 0f; gvBpLp = 0f
        gVowelHp2 = 0f
        gVowelLp1 = 0f; gVowelLp2 = 0f
        gSideHp1 = 0f; gSideHp2 = 0f; gSideLp1 = 0f; gSideLp2 = 0f
        harmPhUp = 0f; harmPhDn = 0f; replyLfoPhase = 0f
        curRatioUp = 2.0f; tgtRatioUp = 2.0f
        curRatioDn = 0.5f; tgtRatioDn = 0.5f
        curWinUp = harmWinUp; tgtWinUp = harmWinUp
        curWinDn = harmWinDn; tgtWinDn = harmWinDn
        curDiatonicMix = 0f; tgtDiatonicMix = 0f
        gHiHpLp = 0f; gHiLp = 0f; gLoHpLp = 0f; gLoLp = 0f
        gApUp1 = 0f; gApUp2 = 0f; gApDn1 = 0f; gApDn2 = 0f
        vocFastEnv = 0f; vocSlowEnv = 0f; pastVocEnv = 0f
        percFastEnv = 0f; percSlowEnv = 0f; percGate = 1.0f
        vocMidEnv = 0f; vocSideEnv = 0f
        clarityGate = 0f; replyClarityHold = 0f; replyPurityHold = 0f
        sustainGate = 0f; replyGate = 0f
        pitchBuf.fill(0f)
        chromaHist.fill(0f)
        pitchWriteIdx = 0; pitchDecimCounter = 0; pitchHopCounter = 0; pitchDecimAcc = 0f
        chromaTotal = 0f; lockedKeyRoot = 0; lockedKeyMinor = false
        keyConfidence = 0f; lastGoodF0Hz = 0f; pitchClarity = 0f; pitchHoldHops = 0
        hollowTrackerActive = false
        yinAnalyzeCallCount = 0
        abyssHpLpL = 0f; abyssHpLpR = 0f
        bandVocLp = 0f
        xtcLpL = 0f; xtcLpR = 0f
        sensSubLp = 0f; sensVocHpLp = 0f; sensVocBp = 0f; sensHiLp = 0f; sensHiLp2 = 0f
        itdBufL.fill(0f)
        itdBufR.fill(0f)
        erBufL.fill(0f)
        erBufR.fill(0f)
        ghostBuf.fill(0f)
        xtcBufL.fill(0f)
        xtcBufR.fill(0f)
        for (s in inDiffBufL.indices) {
            inDiffBufL[s].fill(0f)
            inDiffBufR[s].fill(0f)
            inDiffIdxL[s] = 0
            inDiffIdxR[s] = 0
        }
        for (i in fdnBuf.indices) {
            fdnBuf[i].fill(0f)
            fdnW[i] = 0
            fdnStore[i] = 0f
            fdnDcLp[i] = 0f
        }
        fdnLfoPhase[0] = 0f; fdnLfoPhase[1] = 0.19f; fdnLfoPhase[2] = 0.43f; fdnLfoPhase[3] = 0.71f
    }

    private fun resetHollowTrackerTransientState() {
        gVowelHp2 = 0f
        gVowelLp1 = 0f; gVowelLp2 = 0f
        gSideHp1 = 0f; gSideHp2 = 0f; gSideLp1 = 0f; gSideLp2 = 0f
        vocFastEnv = 0f; vocSlowEnv = 0f; pastVocEnv = 0f
        percFastEnv = 0f; percSlowEnv = 0f; percGate = 1.0f
        vocMidEnv = 0f; vocSideEnv = 0f
        clarityGate = 0f; replyClarityHold = 0f; replyPurityHold = 0f
        sustainGate = 0f; replyGate = 0f
        pitchBuf.fill(0f)
        pitchWriteIdx = 0; pitchDecimCounter = 0; pitchHopCounter = 0; pitchDecimAcc = 0f
        pitchClarity = 0f; pitchHoldHops = 0
        ghostWriteIdx = 0
        ghostBuf.fill(0f)
    }

    private fun snapStateToConfig(cfg: SpatialConfigSnapshot) {
        val active = cfg.isSpatialActive
        prevActive = active
        prevUnderwater = cfg.liveSpaceEnabled && cfg.liveSpacePreset == SpatialLiveRoomPreset.UNDERWATER
        lastDspMode = if (active) resolveDspMode(cfg) else NativeSpatialDsp.MODE_LIVE_SPACE
        underwaterGlideRemainingFrames = 0
        if (!active) {
            spatialBlend = 0f
            curPanL = 1f; curPanR = 1f
            curVoiceGain = 1f; curBassGain = 1f
            curBiquadWetL = 0f; curBiquadWetR = 0f
            curReverbWet = 0f
            curSideScale = 1f
            curItdL = 0f; curItdR = 0f
            curErWet = 0f
            curGhostMix = 0f; curAbyssMix = 0f; curBandMix = 0f; curWhisperMix = 0f; curStudioMix = 0f
            curCutoffLogHzL = ln(clampCutoffHz(16000.0))
            curCutoffLogHzR = ln(clampCutoffHz(16000.0))
            curResonance = 0.707
            curPinna1FreqLogHz = ln(3200.0); curPinna1Q = 1.2; curPinna1GainDb = 0.0
            curPinna2FreqLogHz = ln(9000.0); curPinna2Q = 1.5; curPinna2GainDb = 0.0
            updateBiquadCoefficientsL(exp(curCutoffLogHzL), curResonance)
            updateBiquadCoefficientsR(exp(curCutoffLogHzR), curResonance)
            updatePinna1Coefficients(3200.0, 1.2, 0.0)
            updatePinna2Coefficients(9000.0, 1.5, 0.0)
            return
        }
        evaluateTargets(cfg)
        spatialBlend = 1f
        curPanL = tgtPanL; curPanR = tgtPanR
        curVoiceGain = tgtVoiceGain; curBassGain = tgtBassGain
        curBiquadWetL = tgtBiquadWetL; curBiquadWetR = tgtBiquadWetR
        curReverbWet = tgtReverbWet
        curCutoffLogHzL = ln(clampCutoffHz(tgtCutoffHzL))
        curCutoffLogHzR = ln(clampCutoffHz(tgtCutoffHzR))
        curResonance = tgtResonance
        curRoomSize = tgtRoomSize
        curDamp = tgtDamp
        curWidth = tgtWidth
        curSideScale = tgtSideScale
        curItdL = tgtItdL; curItdR = tgtItdR
        curErWet = tgtErWet
        curGhostMix = tgtGhostMix; curAbyssMix = tgtAbyssMix; curBandMix = tgtBandMix
        curWhisperMix = tgtWhisperMix; curStudioMix = tgtStudioMix
        curPinna1FreqLogHz = ln(clampCutoffHz(tgtPinna1FreqHz))
        curPinna1Q = tgtPinna1Q
        curPinna1GainDb = tgtPinna1GainDb
        curPinna2FreqLogHz = ln(clampCutoffHz(tgtPinna2FreqHz))
        curPinna2Q = tgtPinna2Q
        curPinna2GainDb = tgtPinna2GainDb
        updateBiquadCoefficientsL(exp(curCutoffLogHzL), curResonance)
        updateBiquadCoefficientsR(exp(curCutoffLogHzR), curResonance)
        updatePinna1Coefficients(exp(curPinna1FreqLogHz), curPinna1Q, curPinna1GainDb)
        updatePinna2Coefficients(exp(curPinna2FreqLogHz), curPinna2Q, curPinna2GainDb)
    }

    private fun evaluateTargets(cfg: SpatialConfigSnapshot) {
        if (cfg.liveSpaceEnabled) {
            tgtGhostMix = 0f; tgtAbyssMix = 0f; tgtBandMix = 0f; tgtWhisperMix = 0f; tgtStudioMix = 0f
            evaluateLiveSpaceTargets(cfg)
        } else if (cfg.eightDEnabled) {
            when (cfg.spatialPattern) {
                SpatialPatternKind.FSZ -> evaluateFszTargets(cfg)
                SpatialPatternKind.WILD_BREEZE -> {
                    tgtGhostMix = 0f; tgtAbyssMix = 0f; tgtBandMix = 0f; tgtWhisperMix = 0f; tgtStudioMix = 0f
                    evaluateWildBreezeTargets(cfg)
                }
                else -> {
                    tgtGhostMix = 0f; tgtAbyssMix = 0f; tgtBandMix = 0f; tgtWhisperMix = 0f; tgtStudioMix = 0f
                    evaluateEightDTargets(cfg)
                }
            }
        }
    }

    /**
     * `fsz` — 7-Effect Curated Music-Reactive Spatial Director + Manual Audition Deck.
     *
     * Every rotating scene strictly obeys 1.0x of the user's outer `orbitSpeedSeconds` slider!
     *   1. WHISPER_RUSH    ("Sát tai")                 : Hyper-close bone-dry ASMR ear-hugging sweep
     *   2. HOLLOW_TWIN     ("Song ca")                 : Frozen 8D + bright foreground Lead L vs softer -12st baritone Partner R
     *   3. ABYSS_VACUUM    ("Hố đen hút xa")           : 195 Hz suction + 2.1 kHz collapse into cathedral reverb
     *   4. UNDERWATER_DIVE ("Dưới nước")               : Live Space resonant 520 Hz (Q=1.12) liquid dive orbiting at 1.0x
     *   5. BEAT_GRAVITY    ("Nhịp đập theo bass")      : Overhead 9.2 kHz dome + chest sub pulsing on kicks
     *   6. BAND_SURROUND   ("Ngồi giữa ban nhạc")      : Stationary front-center vocal + 360° orbiting band
     *   7. STUDIO_MONITORS ("Loa phòng thu trước mặt") : Frozen 8D + 0.27 ms Binaural Crossfeed + 6-tap studio room
     */
    private fun evaluateFszTargets(cfg: SpatialConfigSnapshot) {
        val profile = cfg.outputProfile
        val isSpeakerOrCar = profile == SpatialOutputProfile.CAR || profile == SpatialOutputProfile.SPEAKER

        val wCore = fszDirector.wCore
        val wWhisper = fszDirector.wWhisper
        val wHollow = fszDirector.wHollowTwin
        val wAbyss = fszDirector.wAbyss
        val wUnderwater = fszDirector.wUnderwater
        val wGravity = fszDirector.wBeatGravity
        val wBand = fszDirector.wBandSurround
        val wStudio = fszDirector.wStudioMonitors

        val dropPunch = fszDirector.dropPunchEnv
        val abyssDepth = (wAbyss * (0.55 + 0.45 * fszDirector.abyssBreath)).coerceIn(0.0, 1.0)
        val pulse = max(fszDirector.beatPulse, 0.20 * wGravity).coerceIn(0.0, 1.0)

        val expressiveness = (0.55 + 0.45 * cfg.panWidth).coerceIn(0.55, 1.0)
        // Strictly match the user's outer `Chu kỳ xoay` slider 1:1 on all rotating scenes!
        effRotationSeconds = max(1.0, cfg.orbitSpeedSeconds.toDouble())

        val u = phaseRad
        val cosU = cos(u)
        val cosHalf = cos(u * 0.5)
        val sinHalf = sin(u * 0.5)

        // Base 4-quadrant spherical partition of unity (Front / Behind / Overhead / Under-Feet).
        var frontW = (0.25 * (1.0 + cosU) * (1.0 + cosHalf)).coerceIn(0.0, 1.0)
        var backW = (0.25 * (1.0 - cosU) * (1.0 + sinHalf)).coerceIn(0.0, 1.0)
        var upW = (0.25 * (1.0 + cosU) * (1.0 - cosHalf)).coerceIn(0.0, 1.0)
        var downW = (0.25 * (1.0 - cosU) * (1.0 - sinHalf)).coerceIn(0.0, 1.0)

        // "Sát tai": pull rear arc forward across temples/earlobes for bone-dry ASMR intimacy!
        if (wWhisper > 0.001) {
            val shift = backW * 0.85 * wWhisper
            backW -= shift; frontW += shift
        }
        // Stationary stages ("Song ca" & "Loa phòng thu trước mặt") lock cleanly to Front!
        val frontLock = (0.98 * wHollow + 0.98 * wStudio).coerceIn(0.0, 0.98)
        if (frontLock > 0.001) {
            val keep = 1.0 - frontLock
            frontW = frontW * keep + frontLock
            backW *= keep; upW *= keep; downW *= keep
        }
        // "Nhịp đập theo bass": float upper air onto the overhead dome!
        if (wGravity > 0.001) {
            val lift = 0.78 * wGravity
            val keep = 1.0 - lift
            upW = upW * keep + lift
            frontW *= keep; backW *= keep; downW *= keep
        }

        val xCore = (asin(0.96 * sin(u)) / ASIN_096).coerceIn(-1.0, 1.0)
        val xWhisper = (asin(0.985 * sin(u)) / ASIN_0985).coerceIn(-1.0, 1.0)
        val x = xCore * (1.0 - wWhisper) + xWhisper * wWhisper

        val bias = if (profile == SpatialOutputProfile.CAR) {
            when (cfg.carSeatPosition) {
                SpatialCarSeat.CENTER -> 0.0
                SpatialCarSeat.DRIVER -> -0.22
                SpatialCarSeat.PASSENGER -> 0.22
            }
        } else {
            0.0
        }
        // Scene pan width:
        // - Stationary stages ("Song ca" & "Loa phòng thu trước mặt") freeze pan at 0.0!
        // - Rotating scenes ("Nền", "Sát tai", "Hố đen", "Dưới nước", "Nhịp đập bass", "Ngồi giữa ban nhạc") obey outer cycle!
        val sceneWidthScale =
            1.0 * wCore +
                1.0 * wWhisper +
                0.0 * wHollow +
                (1.0 - 0.45 * abyssDepth) * wAbyss +
                0.80 * wUnderwater +
                (0.78 + 0.22 * pulse) * wGravity +
                1.0 * wBand +
                0.0 * wStudio
        val effPanWidth = ((0.75 + 0.25 * cfg.panWidth) * sceneWidthScale).coerceIn(0.0, 1.0)
        val normalizedPan = (bias + effPanWidth * x).coerceIn(-1.0, 1.0)
        val absAz = abs(normalizedPan)

        // 1. Ear-Comfort Isolation ("Sát tai" pushes to -34 dB; "Dưới nước" uses fluid 0.22 water conduction!).
        val baseOppFloor =
            0.048 * wCore +
                0.020 * wWhisper +
                0.50 * wHollow +
                0.26 * wAbyss +
                0.22 * wUnderwater +
                0.16 * wGravity +
                0.060 * wBand +
                0.50 * wStudio
        val oppositeFloor = when {
            profile == SpatialOutputProfile.CAR -> max(0.18, baseOppFloor)
            profile == SpatialOutputProfile.SPEAKER -> max(0.11, baseOppFloor)
            else -> baseOppFloor
        }
        val (panLeft, panRight) = constantPowerPair(normalizedPan, oppositeFloor)

        // 2. Stage Width (dramatically distinct per scene!).
        val coreSideScale = (0.22 + 1.03 * frontW + 0.65 * upW + 0.45 * backW + 0.40 * downW)
            .coerceIn(0.22, 1.25)
        val sideScale = (
            coreSideScale * wCore +
                (0.08 + 0.24 * frontW * (1.0 - absAz)) * wWhisper +
                1.18 * wHollow +
                (1.0 - 0.72 * abyssDepth) * wAbyss +
                0.90 * wUnderwater +
                (0.58 + 0.97 * pulse) * wGravity +
                1.48 * wBand +
                1.18 * wStudio
            ).coerceIn(0.08, 1.65)

        // 3. Adaptive Woodworth ITD (0.95 ms near-field for "Sát tai"; gentler 0.45 ms underwater).
        val maxItdSec = if (isSpeakerOrCar) {
            0.0
        } else {
            0.00080 * wCore +
                0.00095 * wWhisper +
                0.0 * wHollow +
                0.00035 * wAbyss +
                0.00045 * wUnderwater +
                0.00062 * wGravity +
                0.00078 * wBand +
                0.0 * wStudio
        }
        val azRad = absAz * HALF_PI
        val woodworthNorm = (azRad + sin(azRad)) / (HALF_PI + 1.0)
        val itdSamples = (woodworthNorm * maxItdSec * sampleRate.toDouble()).toFloat()
        val itdLeft = if (normalizedPan > 0.0) itdSamples else 0f
        val itdRight = if (normalizedPan < 0.0) itdSamples else 0f

        // 4. Skull Diffraction + Preserved ABYSS 2.1 kHz Collapse + EXACT Live Space UNDERWATER recipe!
        val uwDepth = cfg.liveSpaceDepth.coerceIn(0.0, 1.0)
        val uwWidthCfg = cfg.liveSpaceWidth.coerceIn(0.0, 1.0)
        val uwCut = (900.0 * (350.0 / 900.0).pow(uwDepth)).coerceIn(350.0, 900.0)
        val uwBqWet = (0.95 + uwDepth * 0.05).coerceIn(0.95, 1.0)
        val uwRevWet = (0.08 + uwDepth * 0.12).coerceIn(0.08, 0.20)
        val uwRoomSize = (0.42 + uwDepth * 0.15).coerceIn(0.42, 0.57)
        val uwDamp = (0.90 - uwDepth * 0.10).coerceIn(0.80, 0.90)
        val uwWidth = (0.55 + uwWidthCfg * 0.45).coerceIn(0.55, 1.0)
        val uwPeakGain = 1.15 + 0.75 * uwRevWet
        val uwLiveGainDb = -20.0 * log10(uwPeakGain)

        val leftShadow = normalizedPan.coerceIn(0.0, 1.0)
        val rightShadow = (-normalizedPan).coerceIn(0.0, 1.0)
        val farSkullHz = when {
            isSpeakerOrCar -> 5600.0
            else -> 1650.0 * (1.0 - wWhisper) + 950.0 * wWhisper
        }
        val baseCenterCut = (16000.0 * (frontW + upW) + 3800.0 * backW + 5400.0 * downW + 16000.0 * absAz) /
            (frontW + upW + backW + downW + absAz).coerceAtLeast(1e-6)
        val abyssCut = baseCenterCut * (1.0 - 0.88 * abyssDepth) + 2100.0 * (0.88 * abyssDepth)
        // Smooth log-frequency glide straight into exact Live Space Underwater cutoff!
        val centerCutoffHz = exp(ln(abyssCut.coerceAtLeast(350.0)) * (1.0 - wUnderwater) + ln(uwCut) * wUnderwater)
        val effFarSkullHz = exp(ln(farSkullHz.coerceAtLeast(350.0)) * (1.0 - wUnderwater) + ln(uwCut) * wUnderwater)
        val cutoffL = (centerCutoffHz * (1.0 - leftShadow) + effFarSkullHz * leftShadow)
            .coerceIn(350.0, 16000.0)
        val cutoffR = (centerCutoffHz * (1.0 - rightShadow) + effFarSkullHz * rightShadow)
            .coerceIn(350.0, 16000.0)

        val baseCenterBq = (0.85 * backW + 0.68 * downW).coerceIn(0.0, 0.88)
        val centerBqWet = max(max(baseCenterBq * (1.0 - abyssDepth), 0.88 * abyssDepth), uwBqWet * wUnderwater)
        val sideBqPeak = 0.86 * (1.0 - wWhisper) + 0.96 * wWhisper
        val bqWetL = max(centerBqWet, sideBqPeak * leftShadow).coerceIn(0.0, 1.0)
        val bqWetR = max(centerBqWet, sideBqPeak * rightShadow).coerceIn(0.0, 1.0)

        // 5. Dual-Stage KEMAR Pinna HRTF (Dưới nước stays 0.0 dB flat just like Live Space -> zero mud/clipping!).
        val centerPresence = (1.0 - 0.65 * absAz).coerceIn(0.25, 1.0)
        val corePinnaWeight = (wCore + wBand).coerceIn(0.0, 1.0)
        val pinnaScale = (if (isSpeakerOrCar) 0.55 else 1.0) * centerPresence

        val coreP1Log = ln(3200.0) * frontW + ln(2500.0) * backW + ln(5200.0) * upW + ln(380.0) * downW
        val coreP1Q = 1.1 * frontW + 1.15 * backW + 2.2 * upW + 1.1 * downW
        val coreP1Gain = (2.5 * frontW - 7.0 * backW - 7.5 * upW + 5.5 * downW) * pinnaScale

        val coreP2Log = ln(10000.0) * frontW + ln(7500.0) * backW + ln(9000.0) * upW + ln(7200.0) * downW
        val coreP2Q = 1.2 * frontW + 1.4 * backW + 1.6 * upW + 1.8 * downW
        val coreP2Gain = (1.5 * frontW - 4.5 * backW + 6.5 * upW - 7.5 * downW) * pinnaScale

        val pNorm = (corePinnaWeight + wWhisper + abyssDepth + wUnderwater + wGravity + wStudio + wHollow)
            .coerceAtLeast(1e-6)
        val p1LogFreq = (
            coreP1Log * corePinnaWeight +
                ln(185.0) * wWhisper +
                ln(1100.0) * abyssDepth +
                ln(3200.0) * wUnderwater +
                ln(5000.0) * wGravity +
                ln(3050.0) * wStudio +
                ln(3000.0) * wHollow
            ) / pNorm
        val p1Q = (
            coreP1Q * corePinnaWeight +
                0.85 * wWhisper +
                0.90 * abyssDepth +
                1.20 * wUnderwater +
                1.80 * wGravity +
                1.05 * wStudio +
                1.10 * wHollow
            ) / pNorm
        val p1GainDb = (
            coreP1Gain * corePinnaWeight +
                (3.8 * expressiveness) * wWhisper +
                (-3.0 * expressiveness) * abyssDepth +
                0.0 * wUnderwater +
                (-4.5 * expressiveness) * wGravity +
                (2.8 * expressiveness) * wStudio +
                0.0 * wHollow
            ).coerceIn(-8.5, 8.5)

        val p2LogFreq = (
            coreP2Log * corePinnaWeight +
                ln(5800.0) * wWhisper +
                ln(6500.0) * abyssDepth +
                ln(9000.0) * wUnderwater +
                ln(9200.0) * wGravity +
                ln(7800.0) * wStudio +
                ln(8500.0) * wHollow
            ) / pNorm
        val p2Q = (
            coreP2Q * corePinnaWeight +
                1.25 * wWhisper +
                1.20 * abyssDepth +
                1.50 * wUnderwater +
                1.50 * wGravity +
                1.45 * wStudio +
                1.30 * wHollow
            ) / pNorm
        val p2GainDb = (
            coreP2Gain * corePinnaWeight +
                (3.4 * expressiveness) * wWhisper +
                (-2.8 * expressiveness) * abyssDepth +
                0.0 * wUnderwater +
                ((4.2 + 2.0 * pulse) * expressiveness) * wGravity +
                (-4.2 * expressiveness) * wStudio +
                0.0 * wHollow
            ).coerceIn(-8.5, 8.5)

        // 6. Adaptive Space:
        //    - "Sát tai": 0.0 ER & 0.0 Reverb (100% bone-dry condenser mic right on your ear!)
        //    - "Song ca": lush warm studio vocal-booth reverb (reverbWet=0.13, roomSize=0.72, damp=0.45)
        //    - "Hố đen hút xa": 100% preserved velvety 0.95 cathedral cavern
        //    - "Dưới nước": 100% exact Live Space Underwater room (0.0 ER, uwRevWet, uwRoomSize, uwDamp, uwWidth)
        //    - "Loa phòng thu trước mặt": rich 0.46 6-tap studio room ER + crisp 0.11 room tail!
        val coreEr = (0.030 * frontW + 0.025 * absAz + 0.10 * backW + 0.09 * upW + 0.085 * downW).coerceIn(0.0, 0.12)
        val erWet = if (isSpeakerOrCar) {
            0.0
        } else {
            (
                coreEr * (wCore + 0.90 * wBand) +
                    0.0 * wWhisper +
                    0.05 * wHollow +
                    (0.05 + 0.12 * abyssDepth) * wAbyss +
                    0.0 * wUnderwater +
                    (0.04 + 0.17 * pulse) * wGravity +
                    0.46 * wStudio
                ).coerceIn(0.0, 0.48)
        }
        val coreRev = (0.018 * frontW + 0.016 * absAz + 0.13 * backW + 0.065 * upW + 0.045 * downW).coerceIn(0.0, 0.15)
        val reverbWet = (
            coreRev * (wCore + 0.85 * wBand) +
                0.0 * wWhisper +
                0.15 * wHollow +
                (0.20 + 0.28 * abyssDepth * expressiveness) * wAbyss +
                uwRevWet * wUnderwater +
                (0.03 + 0.11 * pulse) * wGravity +
                0.11 * wStudio
            ).coerceIn(0.0, 0.49)
        val roomSize = (
            (0.58 + 0.14 * backW + 0.08 * upW) * (wCore + wWhisper + wGravity + wBand) +
                0.78 * wHollow +
                0.95 * wAbyss +
                uwRoomSize * wUnderwater +
                0.50 * wStudio
            ).coerceIn(0.42, 0.96)
        val damp = (
            (0.55 + 0.18 * backW + 0.15 * downW) * (wCore + wWhisper + wGravity + wBand) +
                0.42 * wHollow +
                0.46 * wAbyss +
                uwDamp * wUnderwater +
                0.54 * wStudio
            ).coerceIn(0.20, 0.90)
        val width = (
            0.90 * (1.0 - wAbyss - wStudio - wUnderwater) +
                1.0 * (wAbyss + wStudio) +
                uwWidth * wUnderwater
            ).coerceIn(0.55, 1.0)

        // 7. Dynamics & Headroom Staging (exact Live Space Underwater gain -> ZERO clipping/rè on 0 dBFS songs!).
        val warmthGain = 10.0.pow(cfg.warmthDb / 20.0).coerceIn(0.7, 1.4)
        val headroomGain = 10.0.pow(-1.8 / 20.0)
        val coreProxDb = 2.2 * absAz + 1.1 * frontW - 3.4 * backW - 0.6 * upW - 0.4 * downW
        val dampCoreProx = (1.0 - 0.80 * abyssDepth) *
            (1.0 - 0.95 * wWhisper) *
            (1.0 - 0.95 * wHollow) *
            (1.0 - 0.95 * wUnderwater) *
            (1.0 - 0.95 * wStudio) *
            (1.0 - 0.85 * wGravity) *
            (1.0 - 0.35 * wBand)
        // Underwater uses exact Live Space compensation (~-2.0 dB) + subtle +1.4 dB pan offset => bodyGain ~0.95, bassGain ~0.80 (< 1.0!).
        val sceneBodyDb =
            coreProxDb * dampCoreProx +
                (-0.6 + 1.5 * absAz) * wWhisper * expressiveness +
                1.1 * wHollow -
                3.4 * abyssDepth +
                (uwLiveGainDb + 3.2) * wUnderwater +
                (-0.4 + 1.5 * pulse) * wGravity -
                0.6 * wBand +
                2.8 * wStudio
        val bodyVoiceGain = (warmthGain * headroomGain * 10.0.pow(sceneBodyDb / 20.0)).coerceIn(0.1, 1.16)

        val bassElevDb =
            (-3.0 * upW + 2.4 * downW - 1.0 * backW) * dampCoreProx +
                0.6 * wHollow -
                3.2 * abyssDepth +
                (uwLiveGainDb + 1.8) * wUnderwater +
                (2.2 + 1.8 * pulse) * wGravity +
                1.2 * dropPunch * wCore +
                2.0 * wStudio
        val bassVoiceGain = (warmthGain * headroomGain * 10.0.pow(bassElevDb / 20.0)).coerceIn(0.1, 1.24)

        // 8. Dedicated C++17 Stunt Engine Mixes.
        val carSafe = if (isSpeakerOrCar) 0.45 else 1.0
        tgtGhostMix = (wHollow * expressiveness * carSafe).coerceIn(0.0, 0.98).toFloat()
        tgtAbyssMix = (abyssDepth * expressiveness).coerceIn(0.0, 0.98).toFloat()
        tgtBandMix = (wBand * expressiveness).coerceIn(0.0, 0.98).toFloat()
        tgtWhisperMix = (wWhisper * expressiveness).coerceIn(0.0, 1.0).toFloat()
        tgtStudioMix = (wStudio * expressiveness * (if (isSpeakerOrCar) 0.35 else 1.0)).coerceIn(0.0, 0.98).toFloat()

        tgtPanL = panLeft.toFloat()
        tgtPanR = panRight.toFloat()
        tgtVoiceGain = bodyVoiceGain.toFloat()
        tgtBassGain = bassVoiceGain.toFloat()
        tgtCutoffHzL = cutoffL
        tgtCutoffHzR = cutoffR
        tgtResonance = 0.72 * (1.0 - wUnderwater) + 1.10 * wUnderwater
        tgtBiquadWetL = bqWetL.toFloat()
        tgtBiquadWetR = bqWetR.toFloat()
        tgtReverbWet = reverbWet.toFloat()
        tgtRoomSize = roomSize.toFloat()
        tgtDamp = damp.toFloat()
        tgtWidth = width.toFloat()
        tgtSideScale = sideScale.toFloat()
        tgtItdL = itdLeft
        tgtItdR = itdRight
        tgtErWet = erWet.toFloat()
        tgtPinna1FreqHz = exp(p1LogFreq)
        tgtPinna1Q = p1Q
        tgtPinna1GainDb = p1GainDb
        tgtPinna2FreqHz = exp(p2LogFreq)
        tgtPinna2Q = p2Q
        tgtPinna2GainDb = p2GainDb
    }

    /**
     * "Đổi gió" v2 (WILD_BREEZE) — 6-Direction Full-Sphere Virtual-Barbershop HRTF.
     *
     * Smooth C-infinity 4*pi spherical choreography hitting all 6 pure 3D directions:
     *   u = 0.0*pi : DIRECTLY IN FRONT (dry, crisp, wide)
     *   u = 0.5*pi : WHISPER-CLOSE HARD RIGHT (Left ear -32 dB, 0.82 ms ITD, 1050 Hz skull shadow)
     *   u = 1.0*pi : DEEP BEHIND NECK (-7 dB @ 2.5 kHz rear pinna shadow, distant pullback)
     *   u = 1.5*pi : WHISPER-CLOSE HARD LEFT (Right ear -32 dB, 0.82 ms ITD, 1050 Hz skull shadow)
     *   u = 2.0*pi : HIGH OVERHEAD CROWN (-7.5 dB @ 5.2 kHz + +6.5 dB @ 9 kHz KEMAR zenith, weightless)
     *   u = 2.5*pi : SWOOPING DOWN PAST RIGHT EAR
     *   u = 3.0*pi : DEEP UNDER CHIN / FEET (+5.5 dB @ 380 Hz torso bounce, -7.5 dB @ 7.2 kHz, heavy)
     *   u = 3.5*pi : RISING UP PAST LEFT EAR -> seamlessly back to FRONT!
     */
    private fun evaluateWildBreezeTargets(cfg: SpatialConfigSnapshot) {
        val profile = cfg.outputProfile
        val isSpeakerOrCar = profile == SpatialOutputProfile.CAR || profile == SpatialOutputProfile.SPEAKER

        // Full intensity ALWAYS unlocked on WildBreeze (ignores TWS low spatialDepth caps!).
        effRotationSeconds = max(1.0, cfg.orbitSpeedSeconds.toDouble() * 0.90)

        val u = phaseRad
        val cosU = cos(u)
        val cosHalf = cos(u * 0.5)
        val sinHalf = sin(u * 0.5)

        // Exact 4-quadrant partition of unity (frontW + backW + upW + downW == 1.0 everywhere):
        val frontW = (0.25 * (1.0 + cosU) * (1.0 + cosHalf)).coerceIn(0.0, 1.0)
        val backW = (0.25 * (1.0 - cosU) * (1.0 + sinHalf)).coerceIn(0.0, 1.0)
        val upW = (0.25 * (1.0 + cosU) * (1.0 - cosHalf)).coerceIn(0.0, 1.0)
        val downW = (0.25 * (1.0 - cosU) * (1.0 - sinHalf)).coerceIn(0.0, 1.0)

        // Steep side-dwell lateral sweep (-1 = Hard Left, +1 = Hard Right).
        val x = (asin(0.96 * sin(u)) / ASIN_096).coerceIn(-1.0, 1.0)

        // 1. Extreme Virtual-Barbershop ILD (-32 dB far ear on Headphones/Auto/TWS!).
        val bias = if (profile == SpatialOutputProfile.CAR) {
            when (cfg.carSeatPosition) {
                SpatialCarSeat.CENTER -> 0.0
                SpatialCarSeat.DRIVER -> -0.22
                SpatialCarSeat.PASSENGER -> 0.22
            }
        } else {
            0.0
        }
        // Keep razor-sharp sweep even if panWidth slider defaults to 0.78–0.88 on TWS.
        val effPanWidth = (0.75 + 0.25 * cfg.panWidth).coerceIn(0.75, 1.0)
        val normalizedPan = (bias + effPanWidth * x).coerceIn(-1.0, 1.0)
        val absAz = abs(normalizedPan)
        val oppositeFloor = when {
            profile == SpatialOutputProfile.CAR -> 0.16
            profile == SpatialOutputProfile.SPEAKER -> 0.10
            else -> 0.025 // -32 dB far ear for spine-tingling ASMR ear-whisper!
        }
        val (panLeft, panRight) = constantPowerPair(normalizedPan, oppositeFloor)

        // 2. Coherent Point-Source Convergence at Sides, Wide Bloom in Front:
        //    At hard side (absAz = 1), sideScale drops to 0.20 so hard-panned instruments
        //    physically relocate to the target earlobe instead of leaking into the silent ear!
        val sideScale = (0.20 + 1.05 * frontW + 0.65 * upW + 0.45 * backW + 0.40 * downW)
            .coerceIn(0.20, 1.25)

        // 3. Extreme Near-Field Woodworth ITD (0.82 ms on Headphones & TWS; 0 ms on Speaker/Car).
        val maxItdSec = if (isSpeakerOrCar) 0.0 else 0.00082
        val azRad = absAz * HALF_PI
        val woodworthNorm = (azRad + sin(azRad)) / (HALF_PI + 1.0)
        val itdSamples = (woodworthNorm * maxItdSec * sampleRate.toDouble()).toFloat()
        val itdLeft = if (normalizedPan > 0.0) itdSamples else 0f
        val itdRight = if (normalizedPan < 0.0) itdSamples else 0f

        // 4. Extreme Asymmetric Per-Ear Skull Shadow + Rear/Below Occlusion:
        //    - Near ear stays sparkling 16 kHz in front & side;
        //    - Far ear plunges to 1050 Hz skull shadow;
        //    - Behind neck darkens both ears to 3.6 kHz; Under feet darkens both ears to 5.2 kHz!
        val leftShadow = normalizedPan.coerceIn(0.0, 1.0)
        val rightShadow = (-normalizedPan).coerceIn(0.0, 1.0)
        val farSkullHz = if (isSpeakerOrCar) 5200.0 else 1050.0
        val centerCutoffHz = (16000.0 * (frontW + upW) + 3600.0 * backW + 5200.0 * downW + 16000.0 * absAz) /
            (frontW + upW + backW + downW + absAz).coerceAtLeast(1e-6)
        val cutoffL = (centerCutoffHz * (1.0 - leftShadow) + farSkullHz * leftShadow)
            .coerceIn(950.0, 16000.0)
        val cutoffR = (centerCutoffHz * (1.0 - rightShadow) + farSkullHz * rightShadow)
            .coerceIn(950.0, 16000.0)

        val centerBqWet = (0.0 * frontW + 0.0 * upW + 0.88 * backW + 0.72 * downW).coerceIn(0.0, 0.90)
        val bqWetL = max(centerBqWet, 0.96 * leftShadow).coerceIn(0.0, 0.96)
        val bqWetR = max(centerBqWet, 0.96 * rightShadow).coerceIn(0.0, 0.96)

        // 5. Dual-Stage KEMAR Pinna HRTF (smoothly weighted across Front / Back / Above / Below):
        //    Pinna1 targets the primary lower/mid spectral signature;
        //    Pinna2 targets the upper-treble pinna notch/zenith peak!
        //    Using log-frequency blending keeps filter glides 100% smooth & click-free.
        val centerPresence = (1.0 - 0.65 * absAz).coerceIn(0.25, 1.0)
        val pinnaScale = (if (isSpeakerOrCar) 0.55 else 1.0) * centerPresence

        val p1LogFreq =
            ln(3200.0) * frontW +
                ln(2500.0) * backW +
                ln(5200.0) * upW +
                ln(380.0) * downW
        val p1Q = 1.1 * frontW + 1.15 * backW + 2.2 * upW + 1.1 * downW
        val p1GainDb = (2.5 * frontW - 7.0 * backW - 7.5 * upW + 5.5 * downW) * pinnaScale

        val p2LogFreq =
            ln(10000.0) * frontW +
                ln(7500.0) * backW +
                ln(9000.0) * upW +
                ln(7200.0) * downW
        val p2Q = 1.2 * frontW + 1.4 * backW + 1.6 * upW + 1.8 * downW
        val p2GainDb = (1.5 * frontW - 4.5 * backW + 6.5 * upW - 7.5 * downW) * pinnaScale

        // 6. RAZOR-DRY DIRECT CLARITY + SUBTLE DIRECTIONAL SPACE ONLY WHERE IT HELPS!
        //    Near-zero reverb beside ears & front (0.015) so 8D hits with shocking sharpness;
        //    subtle tight hall behind head (0.13) and crisp ceiling/floor ER bounce (0.08–0.10)!
        val erWet = if (isSpeakerOrCar) {
            0.0
        } else {
            (0.025 * frontW + 0.02 * absAz + 0.10 * backW + 0.09 * upW + 0.085 * downW)
                .coerceIn(0.0, 0.12)
        }
        val reverbWet = (0.015 * frontW + 0.012 * absAz + 0.13 * backW + 0.065 * upW + 0.045 * downW)
            .coerceIn(0.0, 0.15)
        val roomSize = (0.58 + 0.14 * backW + 0.08 * upW).coerceIn(0.45, 0.78)
        val damp = (0.55 + 0.18 * backW + 0.15 * downW).coerceIn(0.35, 0.80)

        // 7. Dramatic Near-Ear Whisper Surge (+2.4 dB) vs. Behind-Neck Pullback (-3.6 dB)
        //    + Elevation Sub-Bass Weighting (weightless -3 dB overhead, heavy +2.5 dB under feet!).
        val warmthGain = 10.0.pow(cfg.warmthDb / 20.0).coerceIn(0.7, 1.4)
        val headroomGain = 10.0.pow(-1.8 / 20.0)
        val proximityDb = 2.4 * absAz + 1.2 * frontW - 3.6 * backW - 0.6 * upW - 0.4 * downW
        val bodyVoiceGain = (warmthGain * headroomGain * 10.0.pow(proximityDb / 20.0)).coerceIn(0.1, 1.05)

        val bassElevDb = -3.2 * upW + 2.6 * downW - 1.2 * backW
        val bassVoiceGain = (warmthGain * headroomGain * 10.0.pow(bassElevDb / 20.0)).coerceIn(0.1, 1.05)

        tgtPanL = panLeft.toFloat()
        tgtPanR = panRight.toFloat()
        tgtVoiceGain = bodyVoiceGain.toFloat()
        tgtBassGain = bassVoiceGain.toFloat()
        tgtCutoffHzL = cutoffL
        tgtCutoffHzR = cutoffR
        tgtResonance = 0.72
        tgtBiquadWetL = bqWetL.toFloat()
        tgtBiquadWetR = bqWetR.toFloat()
        tgtReverbWet = reverbWet.toFloat()
        tgtRoomSize = roomSize.toFloat()
        tgtDamp = damp.toFloat()
        tgtWidth = 0.90f
        tgtSideScale = sideScale.toFloat()
        tgtItdL = itdLeft
        tgtItdR = itdRight
        tgtErWet = erWet.toFloat()
        tgtPinna1FreqHz = exp(p1LogFreq)
        tgtPinna1Q = p1Q
        tgtPinna1GainDb = p1GainDb
        tgtPinna2FreqHz = exp(p2LogFreq)
        tgtPinna2Q = p2Q
        tgtPinna2GainDb = p2GainDb
    }

    private fun constantPowerPair(normalizedPan: Double, oppositeFloor: Double): Pair<Double, Double> {
        val theta = ((normalizedPan.coerceIn(-1.0, 1.0) + 1.0) * 0.5) * HALF_PI
        var panLeft = cos(theta)
        var panRight = sin(theta)
        val minFloor = oppositeFloor.coerceIn(0.0, 0.5)
        if (abs(panLeft) < minFloor) panLeft = if (panLeft >= 0.0) minFloor else -minFloor
        if (abs(panRight) < minFloor) panRight = if (panRight >= 0.0) minFloor else -minFloor
        val mag = sqrt(panLeft * panLeft + panRight * panRight)
        if (mag > 0.0) {
            panLeft /= mag
            panRight /= mag
        }
        return panLeft to panRight
    }

    private fun evaluateEightDTargets(cfg: SpatialConfigSnapshot) {
        val profile = cfg.outputProfile
        val pattern = cfg.spatialPattern
        val isTws = profile == SpatialOutputProfile.TWS
        val isSpeakerOrCar = profile == SpatialOutputProfile.CAR || profile == SpatialOutputProfile.SPEAKER

        val baseRot: Double
        val basePanWidth: Double
        val baseDepth: Double
        val baseWarmthDb: Double
        val baseReverbWet: Double
        val baseHeadroomDb: Double
        val oppositeFloor: Double
        when (profile) {
            SpatialOutputProfile.AUTO, SpatialOutputProfile.HEADPHONES -> {
                baseRot = 7.0; basePanWidth = 0.9; baseDepth = 0.74; baseWarmthDb = 0.0
                baseReverbWet = 0.14; baseHeadroomDb = 0.0; oppositeFloor = 0.25
            }
            SpatialOutputProfile.CAR -> {
                baseRot = 24.0; basePanWidth = 0.28; baseDepth = 0.38; baseWarmthDb = 1.2
                baseReverbWet = 0.03; baseHeadroomDb = -1.5; oppositeFloor = 0.45
            }
            SpatialOutputProfile.SPEAKER -> {
                baseRot = 16.0; basePanWidth = 0.6; baseDepth = 0.34; baseWarmthDb = 0.8
                baseReverbWet = 0.08; baseHeadroomDb = -0.5; oppositeFloor = 0.25
            }
            SpatialOutputProfile.TWS -> {
                baseRot = 7.0; basePanWidth = 0.78; baseDepth = 0.38; baseWarmthDb = 0.0
                baseReverbWet = 0.025; baseHeadroomDb = -1.5; oppositeFloor = 0.34
            }
        }

        val maxPatternReverb = if (isTws) 0.045 else 0.42
        val patRot: Double
        val patPanWidth: Double
        val patDepth: Double
        val patReverbWet: Double
        when (pattern) {
            SpatialPatternKind.ORBIT, SpatialPatternKind.WILD_BREEZE, SpatialPatternKind.FSZ -> {
                patRot = baseRot; patPanWidth = basePanWidth; patDepth = baseDepth; patReverbWet = baseReverbWet
            }
            SpatialPatternKind.DOME -> {
                patRot = baseRot
                patPanWidth = (basePanWidth * 0.72).coerceIn(0.0, 1.0)
                patDepth = (baseDepth + 0.2).coerceIn(0.0, 1.0)
                patReverbWet = (baseReverbWet + 0.035).coerceIn(0.0, maxPatternReverb)
            }
            SpatialPatternKind.FIGURE_EIGHT -> {
                patRot = baseRot * 0.85
                patPanWidth = (basePanWidth * 1.18).coerceIn(0.0, 1.0)
                patDepth = (baseDepth + 0.14).coerceIn(0.0, 1.0)
                patReverbWet = (baseReverbWet + 0.02).coerceIn(0.0, maxPatternReverb)
            }
            SpatialPatternKind.SWAY -> {
                patRot = baseRot
                patPanWidth = (basePanWidth * 0.68).coerceIn(0.0, 1.0)
                patDepth = (baseDepth + 0.12).coerceIn(0.0, 1.0)
                patReverbWet = (baseReverbWet + 0.05).coerceIn(0.0, maxPatternReverb)
            }
            SpatialPatternKind.STUDIO_STAGE -> {
                patRot = baseRot * 1.05
                patPanWidth = (basePanWidth * 0.85).coerceIn(0.0, 1.0)
                patDepth = (baseDepth * 0.75).coerceIn(0.0, 1.0)
                patReverbWet = (baseReverbWet * 0.8).coerceIn(0.0, maxPatternReverb)
            }
        }

        val rotScale = patRot / baseRot
        val widthScale = if (basePanWidth == 0.0) 1.0 else patPanWidth / basePanWidth
        effRotationSeconds = max(1.0, cfg.orbitSpeedSeconds.toDouble() * rotScale)
        val effPanWidth = if (isTws) {
            (cfg.panWidth * widthScale).coerceIn(0.15, 0.88)
        } else {
            (cfg.panWidth * widthScale).coerceIn(0.0, 1.0)
        }

        val p = phaseRad
        val lateral = asin(0.88 * sin(p)) / ASIN_088
        val frontBackRaw = when (pattern) {
            SpatialPatternKind.ORBIT, SpatialPatternKind.WILD_BREEZE, SpatialPatternKind.FSZ -> cos(p)
            SpatialPatternKind.DOME -> cos(p) * 0.9
            SpatialPatternKind.FIGURE_EIGHT -> sin(p * 2.0)
            SpatialPatternKind.SWAY -> 0.25 + 0.75 * cos(p)
            SpatialPatternKind.STUDIO_STAGE -> 0.45 + 0.55 * cos(p)
        }
        val centerArch = (1.0 - lateral * lateral).coerceIn(0.0, 1.0)
        val elevation = when (pattern) {
            SpatialPatternKind.DOME -> (0.25 + 0.75 * centerArch).coerceIn(0.0, 1.0)
            SpatialPatternKind.ORBIT, SpatialPatternKind.WILD_BREEZE, SpatialPatternKind.FSZ ->
                (0.15 + 0.55 * centerArch * (0.6 + 0.4 * frontBackRaw.coerceIn(0.0, 1.0))).coerceIn(0.0, 1.0)
            SpatialPatternKind.SWAY -> (0.2 + 0.65 * centerArch).coerceIn(0.0, 1.0)
            SpatialPatternKind.FIGURE_EIGHT -> (0.15 + 0.5 * centerArch).coerceIn(0.0, 1.0)
            SpatialPatternKind.STUDIO_STAGE -> (0.2 + 0.5 * centerArch).coerceIn(0.0, 1.0)
        }
        val x = when (pattern) {
            SpatialPatternKind.ORBIT, SpatialPatternKind.WILD_BREEZE, SpatialPatternKind.FSZ -> lateral
            SpatialPatternKind.DOME -> lateral * 0.92
            SpatialPatternKind.FIGURE_EIGHT -> lateral
            SpatialPatternKind.SWAY -> lateral * 0.85
            SpatialPatternKind.STUDIO_STAGE -> lateral * 0.78
        }.coerceIn(-1.0, 1.0)
        val frontBack = frontBackRaw.coerceIn(-1.0, 1.0)
        val rearness = ((1.0 - frontBackRaw) * 0.5).coerceIn(0.0, 1.0)
        val depth = cfg.spatialDepth.coerceIn(0.0, 1.0)
        val radiusFactor = cfg.orbitRadius.coerceIn(0.5, 2.0)

        val bias = if (profile == SpatialOutputProfile.CAR) {
            when (cfg.carSeatPosition) {
                SpatialCarSeat.CENTER -> 0.0
                SpatialCarSeat.DRIVER -> -0.25
                SpatialCarSeat.PASSENGER -> 0.25
            }
        } else {
            0.0
        }
        val normalizedPan = (bias + effPanWidth * x).coerceIn(-1.0, 1.0)
        val absAz = abs(normalizedPan)
        val (panLeft, panRight) = constantPowerPair(normalizedPan, oppositeFloor)

        val sideScale = (1.0 - 0.55 * absAz).coerceIn(0.45, 1.0)

        val maxItdSec = when {
            isSpeakerOrCar -> 0.0
            isTws -> 0.00048
            else -> 0.00058
        }
        val azRad = absAz * HALF_PI
        val woodworthNorm = (azRad + sin(azRad)) / (HALF_PI + 1.0)
        val depthItdScale = 0.55 + 0.45 * depth
        val itdSamples = (woodworthNorm * maxItdSec * depthItdScale * sampleRate.toDouble()).toFloat()
        val itdLeft = if (normalizedPan > 0.0) itdSamples else 0f
        val itdRight = if (normalizedPan < 0.0) itdSamples else 0f

        val leftShadow = normalizedPan.coerceIn(0.0, 1.0)
        val rightShadow = (-normalizedPan).coerceIn(0.0, 1.0)
        val highFreqCeiling = if (isSpeakerOrCar) 16500.0 else 16000.0
        val rearNearCutoff = when {
            profile == SpatialOutputProfile.CAR -> 13000.0 - depth * 1800.0
            isTws -> 11800.0 - depth * 2200.0
            else -> 10800.0 - depth * 2600.0
        }
        val farShadowCutoff = when {
            isSpeakerOrCar -> 9500.0 - depth * 2000.0
            isTws -> 6200.0 - depth * 1600.0
            else -> 4800.0 - depth * 1800.0
        }
        val rearBaseCutoff = highFreqCeiling - (highFreqCeiling - rearNearCutoff) * rearness
        val cutoffL = (rearBaseCutoff - (rearBaseCutoff - farShadowCutoff) * leftShadow)
            .coerceIn(2200.0, 16000.0)
        val cutoffR = (rearBaseCutoff - (rearBaseCutoff - farShadowCutoff) * rightShadow)
            .coerceIn(2200.0, 16000.0)

        val shadowStrength = 0.45 + 0.55 * depth
        val bqWetL = (0.76 * leftShadow * shadowStrength + 0.58 * rearness * shadowStrength)
            .coerceIn(0.0, 0.90)
        val bqWetR = (0.76 * rightShadow * shadowStrength + 0.58 * rearness * shadowStrength)
            .coerceIn(0.0, 0.90)

        val pinnaScale = if (isSpeakerOrCar) 0.35 else 1.0
        val domeOverheadWeight = if (pattern == SpatialPatternKind.DOME) {
            ((elevation - 0.25) / 0.75).coerceIn(0.0, 1.0)
        } else {
            ((elevation - 0.50) / 0.50).coerceIn(0.0, 1.0) * 0.65
        }
        val pinnaFreqHz: Double
        val pinnaQ: Double
        val pinnaGainDb: Double
        if (domeOverheadWeight >= rearness && domeOverheadWeight > 0.12) {
            pinnaFreqHz = 7800.0
            pinnaQ = 1.6
            pinnaGainDb = 3.2 * domeOverheadWeight * (0.45 + 0.55 * depth) * pinnaScale
        } else if (rearness > 0.35) {
            val rearAmt = ((rearness - 0.35) / 0.65).coerceIn(0.0, 1.0)
            pinnaFreqHz = 3000.0
            pinnaQ = 1.2
            pinnaGainDb = -3.0 * rearAmt * (0.45 + 0.55 * depth) * pinnaScale
        } else {
            val frontAmt = frontBack.coerceIn(0.0, 1.0)
            pinnaFreqHz = 3200.0
            pinnaQ = 1.1
            pinnaGainDb = 1.1 * frontAmt * (0.4 + 0.6 * depth) * pinnaScale
        }

        val erWet = when {
            isSpeakerOrCar -> 0.0
            isTws -> (0.04 + 0.06 * depth + 0.02 * rearness) * (0.8 + 0.2 * radiusFactor)
            else -> (0.07 + 0.12 * depth + 0.04 * rearness) * (0.8 + 0.2 * radiusFactor)
        }.coerceIn(0.0, 0.26)

        val archX = (1.0 - x * x).coerceIn(0.0, 1.0)
        val reverbWet = (
            (patReverbWet * (0.30 * (1.0 - rearness) + (0.85 + depth * 0.70) * rearness) +
                0.035 * elevation +
                0.04 * archX +
                0.06 * rearness) * (0.8 + 0.2 * radiusFactor)
            ).coerceIn(0.0, if (isTws) 0.12 else 0.36)

        val roomSize = (patDepth * 0.65 + 0.22 + 0.05 * elevation).coerceIn(0.0, 1.0)
        val damp = if (isTws) 0.75 else 0.52

        val warmthGain = 10.0.pow((cfg.warmthDb + baseWarmthDb) / 20.0).coerceIn(0.7, 1.4)
        val headroomGain = 10.0.pow(baseHeadroomDb / 20.0).coerceIn(0.1, 1.0)
        val distanceGain = 1.0 + (0.055 * frontBack * depth) - (0.035 * elevation)
        val roomComp = 1.0 / (1.0 + 0.22 * erWet + 0.30 * reverbWet)
        val voiceGain = (warmthGain * headroomGain * distanceGain * roomComp).coerceIn(0.0, 1.0)

        tgtPanL = panLeft.toFloat()
        tgtPanR = panRight.toFloat()
        tgtVoiceGain = voiceGain.toFloat()
        tgtBassGain = voiceGain.toFloat()
        tgtCutoffHzL = cutoffL
        tgtCutoffHzR = cutoffR
        tgtResonance = 0.65
        tgtBiquadWetL = bqWetL.toFloat()
        tgtBiquadWetR = bqWetR.toFloat()
        tgtReverbWet = reverbWet.toFloat()
        tgtRoomSize = roomSize.toFloat()
        tgtDamp = damp.toFloat()
        tgtWidth = 1.0f
        tgtSideScale = sideScale.toFloat()
        tgtItdL = itdLeft
        tgtItdR = itdRight
        tgtErWet = erWet.toFloat()
        tgtPinna1FreqHz = pinnaFreqHz
        tgtPinna1Q = pinnaQ
        tgtPinna1GainDb = pinnaGainDb
        tgtPinna2FreqHz = 9000.0
        tgtPinna2Q = 1.5
        tgtPinna2GainDb = 0.0
    }

    private fun evaluateLiveSpaceTargets(cfg: SpatialConfigSnapshot) {
        val width = cfg.liveSpaceWidth.coerceIn(0.0, 1.0)
        val depth = cfg.liveSpaceDepth.coerceIn(0.0, 1.0)
        val room = cfg.liveSpacePreset
        val tone = cfg.liveSpaceTone
        val isTws = cfg.outputProfile == SpatialOutputProfile.TWS
        val isCar = cfg.outputProfile == SpatialOutputProfile.CAR
        val isSpeakerOrCar = isCar || cfg.outputProfile == SpatialOutputProfile.SPEAKER

        tgtPanL = 1.0f
        tgtPanR = 1.0f
        tgtSideScale = 1.0f
        tgtItdL = 0f
        tgtItdR = 0f
        tgtPinna1FreqHz = 3200.0; tgtPinna1Q = 1.2; tgtPinna1GainDb = 0.0
        tgtPinna2FreqHz = 9000.0; tgtPinna2Q = 1.5; tgtPinna2GainDb = 0.0

        if (room == SpatialLiveRoomPreset.UNDERWATER) {
            val reverbWet = 0.10 + depth * 0.13
            val peakGain = 1.15 + 0.72 * reverbWet
            val gainDb = -20.0 * log10(peakGain)
            val vGain = 10.0.pow(gainDb / 20.0).coerceIn(0.1, 1.0).toFloat()
            tgtVoiceGain = vGain
            tgtBassGain = vGain
            tgtErWet = 0f
            tgtReverbWet = reverbWet.coerceIn(0.0, 1.0).toFloat()
            tgtRoomSize = (0.44 + depth * 0.14).coerceIn(0.0, 1.0).toFloat()
            tgtDamp = (0.90 - depth * 0.10).coerceIn(0.0, 1.0).toFloat()
            tgtWidth = (0.55 + width * 0.45).coerceIn(0.55, 1.0).toFloat()
            val cut = (900.0 * (350.0 / 900.0).pow(depth)).coerceIn(10.0, 16000.0)
            val bqW = (0.95 + depth * 0.05).coerceIn(0.0, 1.0).toFloat()
            tgtCutoffHzL = cut
            tgtCutoffHzR = cut
            tgtBiquadWetL = bqW
            tgtBiquadWetR = bqW
            tgtResonance = 1.1
            return
        }

        val isZeroFloorRoom = room == SpatialLiveRoomPreset.SLOWED_REVERB ||
            room == SpatialLiveRoomPreset.NIGHTCORE
        val erProfileScale = if (isSpeakerOrCar) 0.28 else if (isTws) 0.88 else 1.0

        // Unmistakable Real Physical Acoustic Room sizing:
        // SMALL_CLUB (~1.35s warm wood lounge), LIVE_HALL (~3.5s grand symphony hall), OPEN_STAGE (~4.8s arena sky).
        val roomSizeBase = when (room) {
            SpatialLiveRoomPreset.SMALL_CLUB -> 0.56
            SpatialLiveRoomPreset.LIVE_HALL -> 0.82
            SpatialLiveRoomPreset.OPEN_STAGE -> 0.93
            SpatialLiveRoomPreset.SLOWED_REVERB -> 0.62
            SpatialLiveRoomPreset.NIGHTCORE -> 0.34
            SpatialLiveRoomPreset.UNDERWATER -> 0.44
        }
        val roomWetScale = when (room) {
            SpatialLiveRoomPreset.SMALL_CLUB -> 0.86
            SpatialLiveRoomPreset.LIVE_HALL -> 1.12
            SpatialLiveRoomPreset.OPEN_STAGE -> 1.24
            SpatialLiveRoomPreset.SLOWED_REVERB -> 1.32
            SpatialLiveRoomPreset.NIGHTCORE -> 0.58
            SpatialLiveRoomPreset.UNDERWATER -> 1.0
        }
        val profileWet = when {
            isTws -> 0.40
            isCar -> 0.34
            else -> 0.47
        }
        val maxReverbWet = when {
            isTws -> 0.54
            isCar -> 0.46
            else -> 0.62
        }
        var reverbWet = when (room) {
            SpatialLiveRoomPreset.SLOWED_REVERB ->
                (maxReverbWet * (depth * (1.96 - 0.96 * depth))).coerceIn(0.0, maxReverbWet)
            SpatialLiveRoomPreset.NIGHTCORE ->
                (profileWet * roomWetScale * (depth * 1.25)).coerceIn(0.0, maxReverbWet)
            else ->
                (profileWet * roomWetScale * (0.80 + depth * 0.44)).coerceIn(0.0, maxReverbWet)
        }
        val erWet = when (room) {
            SpatialLiveRoomPreset.SMALL_CLUB -> (0.32 + depth * 0.14) * erProfileScale
            SpatialLiveRoomPreset.LIVE_HALL -> (0.34 + depth * 0.15) * erProfileScale
            SpatialLiveRoomPreset.OPEN_STAGE -> (0.28 + depth * 0.14) * erProfileScale
            SpatialLiveRoomPreset.SLOWED_REVERB -> (depth * 0.16) * erProfileScale
            SpatialLiveRoomPreset.NIGHTCORE -> (depth * 0.12) * erProfileScale
            SpatialLiveRoomPreset.UNDERWATER -> 0.0
        }.coerceIn(0.0, 0.48)

        val roomSize = when (room) {
            SpatialLiveRoomPreset.SLOWED_REVERB -> (roomSizeBase + depth * 0.38).coerceIn(0.0, 1.0)
            SpatialLiveRoomPreset.NIGHTCORE -> (roomSizeBase + depth * 0.36).coerceIn(0.0, 1.0)
            SpatialLiveRoomPreset.OPEN_STAGE -> (roomSizeBase + depth * 0.08).coerceIn(0.0, 1.0)
            else -> (roomSizeBase + depth * 0.12).coerceIn(0.0, 1.0)
        }
        val balancedDamp = when (room) {
            SpatialLiveRoomPreset.SMALL_CLUB -> if (isTws) 0.44 else 0.38
            SpatialLiveRoomPreset.LIVE_HALL -> if (isTws) 0.32 else 0.26
            SpatialLiveRoomPreset.OPEN_STAGE -> if (isTws) 0.22 else 0.18
            SpatialLiveRoomPreset.SLOWED_REVERB -> if (isTws) 0.48 else 0.42
            SpatialLiveRoomPreset.NIGHTCORE -> if (isTws) 0.16 else 0.12
            SpatialLiveRoomPreset.UNDERWATER -> 0.90
        }
        var damp = balancedDamp
        val stereoWidth = if (isZeroFloorRoom) {
            width
        } else {
            (0.62 + width * 0.38).coerceIn(0.62, 1.0)
        }
        var biquadFreqHz = when (room) {
            SpatialLiveRoomPreset.SMALL_CLUB -> 13500.0 - depth * 2200.0
            SpatialLiveRoomPreset.LIVE_HALL -> 12800.0 - depth * 2200.0
            SpatialLiveRoomPreset.OPEN_STAGE -> 14400.0 - depth * 1800.0
            SpatialLiveRoomPreset.SLOWED_REVERB -> (8500.0 - depth * 2500.0).coerceIn(6000.0, 8500.0)
            SpatialLiveRoomPreset.NIGHTCORE -> (16000.0 - depth * 1500.0).coerceIn(14500.0, 16000.0)
            SpatialLiveRoomPreset.UNDERWATER -> 11500.0 - depth * 2500.0
        }
        var biquadResonance = 0.707
        var biquadWet = when (room) {
            SpatialLiveRoomPreset.SLOWED_REVERB -> (depth * 0.58).coerceIn(0.0, 0.58)
            SpatialLiveRoomPreset.NIGHTCORE -> (depth * 0.18).coerceIn(0.0, 0.18)
            SpatialLiveRoomPreset.SMALL_CLUB,
            SpatialLiveRoomPreset.LIVE_HALL,
            SpatialLiveRoomPreset.OPEN_STAGE -> (0.18 + depth * 0.14).coerceIn(0.18, 0.32)
            SpatialLiveRoomPreset.UNDERWATER -> (0.22 + depth * 0.16).coerceIn(0.20, 0.40)
        }

        if (tone == SpatialLiveTonePreset.ACOUSTIC) {
            biquadFreqHz = 17500.0
            biquadResonance = 0.75
            biquadWet = 0.04
            reverbWet = (reverbWet * 1.06).coerceIn(0.0, maxReverbWet)
            damp = (balancedDamp * 0.45).coerceIn(0.05, 0.18)
        } else if (tone == SpatialLiveTonePreset.BASS_BOOST) {
            biquadFreqHz = (4800.0 - depth * 1200.0).coerceIn(3200.0, 4800.0)
            biquadResonance = 0.80
            biquadWet = (0.38 + depth * 0.14).coerceIn(0.35, 0.52)
            reverbWet = (reverbWet * 0.95).coerceIn(0.0, maxReverbWet)
            damp = (balancedDamp + 0.25).coerceIn(0.40, 0.72)
        }

        // Power-normalized Modulated 8x8 FDN has smooth Gaussian peaks (no comb-spike bloat like Freeverb!),
        // so Live Space matches dry perceived loudness closely (~-1.0..-1.6 dB) while staying clip-free (< 0.94)!
        val spacePeakGain = if (isZeroFloorRoom) {
            1.0 + 0.08 * depth + 0.16 * reverbWet + 0.14 * erWet
        } else {
            1.02 + 0.16 * reverbWet + 0.14 * erWet
        }
        val gainDb = -20.0 * log10(spacePeakGain)

        val cut = biquadFreqHz.coerceIn(10.0, 16000.0)
        val bqW = biquadWet.coerceIn(0.0, 1.0).toFloat()
        val vGain = 10.0.pow(gainDb / 20.0).coerceIn(0.1, 1.0).toFloat()
        tgtVoiceGain = vGain
        tgtBassGain = vGain
        tgtErWet = erWet.toFloat()
        tgtReverbWet = reverbWet.coerceIn(0.0, 1.0).toFloat()
        tgtRoomSize = roomSize.toFloat()
        tgtDamp = damp.toFloat()
        tgtWidth = stereoWidth.toFloat()
        tgtCutoffHzL = cut
        tgtCutoffHzR = cut
        tgtBiquadWetL = bqW
        tgtBiquadWetR = bqW
        tgtResonance = biquadResonance.coerceIn(0.1, 20.0)
    }

    private fun clampCutoffHz(freqHz: Double): Double {
        val nyquistGuard = max(200.0, sampleRate * 0.45)
        return freqHz.coerceIn(20.0, min(16000.0, nyquistGuard))
    }

    private fun updateBiquadCoefficientsL(cutoffHz: Double, resonance: Double) {
        val safeFreq = clampCutoffHz(cutoffHz)
        val safeQ = resonance.coerceIn(0.1, 20.0)
        val omega = TWO_PI * safeFreq / sampleRate.toDouble()
        val cosW = cos(omega)
        val sinW = sin(omega)
        val alpha = sinW / (2.0 * safeQ)
        val invA0 = 1.0 / (1.0 + alpha)
        val oneMinusCos = 1.0 - cosW
        b0L = (oneMinusCos * 0.5 * invA0).toFloat()
        b1L = (oneMinusCos * invA0).toFloat()
        b2L = b0L
        a1L = (-2.0 * cosW * invA0).toFloat()
        a2L = ((1.0 - alpha) * invA0).toFloat()
    }

    private fun updateBiquadCoefficientsR(cutoffHz: Double, resonance: Double) {
        val safeFreq = clampCutoffHz(cutoffHz)
        val safeQ = resonance.coerceIn(0.1, 20.0)
        val omega = TWO_PI * safeFreq / sampleRate.toDouble()
        val cosW = cos(omega)
        val sinW = sin(omega)
        val alpha = sinW / (2.0 * safeQ)
        val invA0 = 1.0 / (1.0 + alpha)
        val oneMinusCos = 1.0 - cosW
        b0R = (oneMinusCos * 0.5 * invA0).toFloat()
        b1R = (oneMinusCos * invA0).toFloat()
        b2R = b0R
        a1R = (-2.0 * cosW * invA0).toFloat()
        a2R = ((1.0 - alpha) * invA0).toFloat()
    }

    private fun updatePinna1Coefficients(freqHz: Double, q: Double, gainDb: Double) {
        if (abs(gainDb) < 0.05) {
            p1b0 = 1f; p1b1 = 0f; p1b2 = 0f; p1a1 = 0f; p1a2 = 0f
            return
        }
        val safeFreq = clampCutoffHz(freqHz)
        val safeQ = q.coerceIn(0.4, 8.0)
        val safeGain = gainDb.coerceIn(-9.0, 9.0)
        val amp = 10.0.pow(safeGain / 40.0)
        val omega = TWO_PI * safeFreq / sampleRate.toDouble()
        val cosW = cos(omega)
        val sinW = sin(omega)
        val alpha = sinW / (2.0 * safeQ)
        val invA0 = 1.0 / (1.0 + alpha / amp)
        p1b0 = ((1.0 + alpha * amp) * invA0).toFloat()
        p1b1 = ((-2.0 * cosW) * invA0).toFloat()
        p1b2 = ((1.0 - alpha * amp) * invA0).toFloat()
        p1a1 = ((-2.0 * cosW) * invA0).toFloat()
        p1a2 = ((1.0 - alpha / amp) * invA0).toFloat()
    }

    private fun updatePinna2Coefficients(freqHz: Double, q: Double, gainDb: Double) {
        if (abs(gainDb) < 0.05) {
            p2b0 = 1f; p2b1 = 0f; p2b2 = 0f; p2a1 = 0f; p2a2 = 0f
            return
        }
        val safeFreq = clampCutoffHz(freqHz)
        val safeQ = q.coerceIn(0.4, 8.0)
        val safeGain = gainDb.coerceIn(-9.0, 9.0)
        val amp = 10.0.pow(safeGain / 40.0)
        val omega = TWO_PI * safeFreq / sampleRate.toDouble()
        val cosW = cos(omega)
        val sinW = sin(omega)
        val alpha = sinW / (2.0 * safeQ)
        val invA0 = 1.0 / (1.0 + alpha / amp)
        p2b0 = ((1.0 + alpha * amp) * invA0).toFloat()
        p2b1 = ((-2.0 * cosW) * invA0).toFloat()
        p2b2 = ((1.0 - alpha * amp) * invA0).toFloat()
        p2a1 = ((-2.0 * cosW) * invA0).toFloat()
        p2a2 = ((1.0 - alpha / amp) * invA0).toFloat()
    }

    private fun stepLinear(current: Float, target: Float, maxDelta: Float): Float {
        val diff = target - current
        return when {
            diff > maxDelta -> current + maxDelta
            diff < -maxDelta -> current - maxDelta
            else -> target
        }
    }

    private fun computeFdnBlockParams(roomSize: Float, damp: Float, width: Float) {
        val r = if (roomSize.isFinite()) roomSize.coerceIn(0f, 1f) else 0.5f
        val d = if (damp.isFinite()) damp.coerceIn(0f, 1f) else 0.5f
        val w = if (width.isFinite()) width.coerceIn(0f, 1f) else 1.0f

        val rt60Sec = (0.28 + 4.90 * r.toDouble().pow(3.2)).toFloat()
        val sr = max(8000, sampleRate).toFloat()
        var gSum = 0f
        var i = 0
        while (i < FDN_CHANNELS) {
            val g = 10.0.pow((-3.0f * fdnBaseDelay[i] / (rt60Sec * sr)).toDouble()).toFloat().coerceIn(0.15f, 0.962f)
            fdnFbGain[i] = g * INV_SQRT8
            gSum += g
            i++
        }
        val gAvg = gSum * 0.125f
        val energyNorm = sqrt(max(0.06f, 1.0f - gAvg * gAvg))
        fdnInScale = energyNorm * (0.96f + 0.24f * r)
        fdnDampCoeff = (d * 0.62f).coerceIn(0.04f, 0.72f)
        fdnOneMinusDamp = 1.0f - fdnDampCoeff
        fdnWidth = w
    }

    private fun processFdnSample(inL: Float, inR: Float) {
        var diffL = inL
        var diffR = inR
        var s = 0
        while (s < IN_DIFF_STAGES) {
            val bL = inDiffBufL[s]
            var iL = inDiffIdxL[s]
            val zL = bL[iL]
            val vL = diffL + zL * IN_DIFF_GAIN
            bL[iL] = vL.coerceIn(-8.0f, 8.0f)
            diffL = zL - vL * IN_DIFF_GAIN
            iL++
            if (iL >= bL.size) iL = 0
            inDiffIdxL[s] = iL

            val bR = inDiffBufR[s]
            var iR = inDiffIdxR[s]
            val zR = bR[iR]
            val vR = diffR + zR * IN_DIFF_GAIN
            bR[iR] = vR.coerceIn(-8.0f, 8.0f)
            diffR = zR - vR * IN_DIFF_GAIN
            iR++
            if (iR >= bR.size) iR = 0
            inDiffIdxR[s] = iR
            s++
        }

        val lfo = fdnLfoScratch
        var k = 0
        while (k < 4) {
            var ph = fdnLfoPhase[k] + fdnLfoInc[k]
            if (ph >= 1.0f) ph -= 1.0f
            fdnLfoPhase[k] = ph
            lfo[k] = fastSinUnit(ph)
            var phQ = ph + 0.25f
            if (phQ >= 1.0f) phQ -= 1.0f
            lfo[k + 4] = fastSinUnit(phQ)
            k++
        }

        val d = fdnDScratch
        val dampC = fdnDampCoeff
        val oneMinusDamp = fdnOneMinusDamp
        val hpA = fdnHpAlpha
        val modD = fdnModDepth
        var i = 0
        while (i < FDN_CHANNELS) {
            val line = fdnBuf[i]
            val mask = fdnMask[i]
            val wIdx = fdnW[i]
            val delaySamp = fdnBaseDelay[i] + modD * lfo[i]
            val intD = delaySamp.toInt()
            val frac = delaySamp - intD
            val s0 = line[(wIdx - intD) and mask]
            val s1 = line[(wIdx - intD - 1) and mask]
            val raw = s0 + (s1 - s0) * frac

            val lp = raw * oneMinusDamp + fdnStore[i] * dampC
            fdnStore[i] = lp
            val dc = fdnDcLp[i] + hpA * (lp - fdnDcLp[i])
            fdnDcLp[i] = dc
            d[i] = lp - dc * 0.55f
            i++
        }

        val d0 = d[0]; val d1 = d[1]; val d2 = d[2]; val d3 = d[3]
        val d4 = d[4]; val d5 = d[5]; val d6 = d[6]; val d7 = d[7]
        val tapL = (d0 - d1 + d2 - d3 + d4 - d5 + d6 - d7) * INV_SQRT8
        val tapR = (d0 + d1 - d2 - d3 + d4 + d5 - d6 - d7) * INV_SQRT8
        val revMid = 0.5f * (tapL + tapR)
        val revSide = 0.5f * (tapL - tapR) * fdnWidth
        fdnOutL = revMid + revSide
        fdnOutR = revMid - revSide

        val a0 = d0 + d1; val a1 = d0 - d1
        val a2 = d2 + d3; val a3 = d2 - d3
        val a4 = d4 + d5; val a5 = d4 - d5
        val a6 = d6 + d7; val a7 = d6 - d7

        val b0 = a0 + a2; val b1 = a1 + a3; val b2 = a0 - a2; val b3 = a1 - a3
        val b4 = a4 + a6; val b5 = a5 + a7; val b6 = a4 - a6; val b7 = a5 - a7

        val injL = diffL * fdnInScale
        val injR = diffR * fdnInScale

        writeFdnLine(0, injL + (b0 + b4) * fdnFbGain[0])
        writeFdnLine(1, injR + (b1 + b5) * fdnFbGain[1])
        writeFdnLine(2, -injL + (b2 + b6) * fdnFbGain[2])
        writeFdnLine(3, -injR + (b3 + b7) * fdnFbGain[3])
        writeFdnLine(4, injL + (b0 - b4) * fdnFbGain[4])
        writeFdnLine(5, injR + (b1 - b5) * fdnFbGain[5])
        writeFdnLine(6, -injL + (b2 - b6) * fdnFbGain[6])
        writeFdnLine(7, -injR + (b3 - b7) * fdnFbGain[7])
    }

    private fun writeFdnLine(ch: Int, nextVal: Float) {
        val wIdx = fdnW[ch]
        fdnBuf[ch][wIdx] = if (nextVal.isFinite()) nextVal.coerceIn(-8.0f, 8.0f) else 0f
        fdnW[ch] = (wIdx + 1) and fdnMask[ch]
    }

    private fun fastSinUnit(ph: Float): Float {
        val x = ph * 2.0f - 1.0f
        val y = 4.0f * x * (1.0f - abs(x))
        return y * (0.775f + 0.225f * abs(y))
    }

    private fun nextPow2(v: Int): Int {
        var p = 64
        while (p < v && p < (1 shl 20)) p = p shl 1
        return p
    }

    private fun sanitizeInput(x: Float): Float =
        if (x.isFinite()) x.coerceIn(-4.0f, 4.0f) else 0f

    private fun sanitizeState(v: Float): Float =
        if (!v.isFinite() || abs(v) < 1e-20f) 0f else v.coerceIn(-16.0f, 16.0f)

    private fun softLimit(x: Float): Float {
        if (!x.isFinite()) return 0f
        val ax = abs(x)
        if (ax <= 0.94f) return x
        val excess = ax - 0.94f
        val limited = 0.94f + 0.06f * (excess / (0.06f + excess))
        return if (x >= 0f) limited else -limited
    }
}
