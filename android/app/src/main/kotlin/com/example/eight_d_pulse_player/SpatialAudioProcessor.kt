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
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.log10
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
    WILD_BREEZE;

    companion object {
        fun fromWireName(raw: String?): SpatialPatternKind = when (raw) {
            "dome" -> DOME
            "figureEight" -> FIGURE_EIGHT
            "sway" -> SWAY
            "studioStage" -> STUDIO_STAGE
            "wildBreeze" -> WILD_BREEZE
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
 * - "Đổi gió" (`WILD_BREEZE`) Full-Topping 3-Band Hyper-Binaural 3D (chest-anchored
 *   sub-bass, living 3D helix vocal/body with whisper-close ILD/ITD/skull-shadow &
 *   proximity surge, independent counter-orbiting >4.2 kHz Air halo, 8-tap cinema ER,
 *   and dynamic hall-swell velvet Freeverb),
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
        private val ASIN_095 = asin(0.95)

        // Jezar's Freeverb constants (calibrated at 44100 Hz, matching SoLoud FreeverbFilter).
        private const val NUM_COMBS = 8
        private const val NUM_ALLPASS = 4
        private const val FIXED_GAIN = 0.015f
        private const val SCALE_WET = 3.0f
        private const val SCALE_DAMP = 0.4f
        private const val SCALE_ROOM = 0.28f
        private const val OFFSET_ROOM = 0.7f
        private const val ALLPASS_FEEDBACK = 0.5f
        private const val STEREO_SPREAD_44K = 23

        private val COMB_TUNINGS_44K = intArrayOf(1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617)
        private val ALLPASS_TUNINGS_44K = intArrayOf(556, 441, 341, 225)

        private const val ITD_BUF_SIZE = 128
        private const val ITD_MASK = ITD_BUF_SIZE - 1
        private const val ER_BUF_SIZE = 4096
        private const val ER_MASK = ER_BUF_SIZE - 1
        private val ER_MS_L = doubleArrayOf(7.3, 13.7, 21.1, 29.3, 6.1, 11.3, 33.7, 43.9)
        private val ER_MS_R = doubleArrayOf(8.9, 15.1, 23.3, 31.7, 7.1, 12.7, 35.3, 46.1)
    }

    @Volatile
    private var pendingConfig: SpatialConfigSnapshot = SpatialConfigSnapshot.OFF

    @Volatile
    private var phaseResetRequested: Boolean = false

    private var sampleRate: Int = 48000
    private var inputChannels: Int = 2
    private var isFloatPcm: Boolean = false
    private var allocatedSampleRate: Int = 0
    private var nativeHandle: Long = 0L

    // Preallocated Jezar's Freeverb delay lines (Kotlin JVM test fallback).
    private var combBufL: Array<FloatArray> = emptyArray()
    private var combBufR: Array<FloatArray> = emptyArray()
    private val combIdxL = IntArray(NUM_COMBS)
    private val combIdxR = IntArray(NUM_COMBS)
    private val combStoreL = FloatArray(NUM_COMBS)
    private val combStoreR = FloatArray(NUM_COMBS)

    private var apBufL: Array<FloatArray> = emptyArray()
    private var apBufR: Array<FloatArray> = emptyArray()
    private val apIdxL = IntArray(NUM_ALLPASS)
    private val apIdxR = IntArray(NUM_ALLPASS)

    // Binaural & Hyper-3D fallback state (Kotlin JVM tests).
    private var bassLpL: Float = 0f
    private var bassLpR: Float = 0f
    private var bassAlpha: Float = 0.01559f
    private var hyperBassAlpha: Float = 0.01430f
    private var airLpL: Float = 0f
    private var airLpR: Float = 0f
    private var airAlpha: Float = 0.4229f
    private val itdBufL = FloatArray(ITD_BUF_SIZE)
    private val itdBufR = FloatArray(ITD_BUF_SIZE)
    private var itdWriteIdx: Int = 0
    private val airItdBufL = FloatArray(ITD_BUF_SIZE)
    private val airItdBufR = FloatArray(ITD_BUF_SIZE)
    private var airItdWriteIdx: Int = 0
    private val erBufL = FloatArray(ER_BUF_SIZE)
    private val erBufR = FloatArray(ER_BUF_SIZE)
    private var erWriteIdx: Int = 0
    private var erLpL: Float = 0f
    private var erLpR: Float = 0f
    private var erAirAlpha: Float = 0.57f
    private val erTapL = intArrayOf(350, 658, 1013, 1406, 293, 542, 1618, 2107)
    private val erTapR = intArrayOf(427, 725, 1118, 1522, 341, 610, 1694, 2213)

    // Per-ear Biquad Direct Form II Transposed state.
    private var b0L: Float = 1f; private var b1L: Float = 0f; private var b2L: Float = 0f
    private var a1L: Float = 0f; private var a2L: Float = 0f
    private var b0R: Float = 1f; private var b1R: Float = 0f; private var b2R: Float = 0f
    private var a1R: Float = 0f; private var a2R: Float = 0f
    private var z1L: Float = 0f; private var z2L: Float = 0f
    private var z1R: Float = 0f; private var z2R: Float = 0f

    // Blauert Pinna Peaking EQ Biquad state.
    private var pb0: Float = 1f; private var pb1: Float = 0f; private var pb2: Float = 0f
    private var pa1: Float = 0f; private var pa2: Float = 0f
    private var pz1L: Float = 0f; private var pz2L: Float = 0f
    private var pz1R: Float = 0f; private var pz2R: Float = 0f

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

    // Smoothed Binaural & Hyper-3D runtime parameters.
    private var curSideScale: Float = 1.0f
    private var curItdL: Float = 0f
    private var curItdR: Float = 0f
    private var curErWet: Float = 0f
    private var curAirPanL: Float = INV_SQRT2
    private var curAirPanR: Float = INV_SQRT2
    private var curAirItdL: Float = 0f
    private var curAirItdR: Float = 0f
    private var curPinnaFreqLogHz: Double = ln(3200.0)
    private var curPinnaQ: Double = 1.2
    private var curPinnaGainDb: Double = 0.0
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
    private var tgtAirPanL: Float = INV_SQRT2
    private var tgtAirPanR: Float = INV_SQRT2
    private var tgtAirItdL: Float = 0f
    private var tgtAirItdR: Float = 0f
    private var tgtPinnaFreqHz: Double = 3200.0
    private var tgtPinnaQ: Double = 1.2
    private var tgtPinnaGainDb: Double = 0.0
    private var effRotationSeconds: Double = 7.0

    fun updateConfig(config: SpatialConfigSnapshot) {
        pendingConfig = config
    }

    fun currentConfig(): SpatialConfigSnapshot = pendingConfig

    fun resetPhase() {
        phaseResetRequested = true
    }

    internal fun setPhaseForTest(radians: Double) {
        phaseRad = radians
        phaseResetRequested = false
    }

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

        sampleRate = inputAudioFormat.sampleRate
        inputChannels = inputAudioFormat.channelCount
        isFloatPcm = encoding == C.ENCODING_PCM_FLOAT

        bassAlpha = (1.0 - exp(-TWO_PI * 120.0 / sampleRate.toDouble())).toFloat()
        hyperBassAlpha = (1.0 - exp(-TWO_PI * 110.0 / sampleRate.toDouble())).toFloat()
        airAlpha = (1.0 - exp(-TWO_PI * 4200.0 / sampleRate.toDouble())).toFloat()
        erAirAlpha = (1.0 - exp(-TWO_PI * 6500.0 / sampleRate.toDouble())).toFloat()
        for (i in 0 until 8) {
            erTapL[i] = (ER_MS_L[i] * 0.001 * sampleRate).roundToInt().coerceIn(1, ER_BUF_SIZE - 2)
            erTapR[i] = (ER_MS_R[i] * 0.001 * sampleRate).roundToInt().coerceIn(1, ER_BUF_SIZE - 2)
        }

        if (NativeSpatialDsp.isAvailable) {
            if (nativeHandle == 0L) {
                nativeHandle = NativeSpatialDsp.nativeCreate()
            }
            if (nativeHandle != 0L) {
                NativeSpatialDsp.nativeConfigure(nativeHandle, sampleRate)
            }
        }
        if (nativeHandle == 0L) {
            allocateDelayLinesIfNeeded(sampleRate)
        }
        return AudioProcessor.AudioFormat(sampleRate, 2, encoding)
    }

    override fun onFlush(streamMetadata: AudioProcessor.StreamMetadata) {
        clearDspDelayLines()
        dspStateCleared = true
        if (phaseResetRequested) {
            phaseRad = 0.0
            phaseResetRequested = false
        }
        snapStateToConfig(pendingConfig)
    }

    override fun onReset() {
        clearDspDelayLines()
        if (nativeHandle != 0L) {
            NativeSpatialDsp.nativeDestroy(nativeHandle)
            nativeHandle = 0L
        }
        dspStateCleared = true
        phaseRad = 0.0
        phaseResetRequested = false
        spatialBlend = 0f
        prevActive = false
        prevUnderwater = false
        lastDspMode = NativeSpatialDsp.MODE_LIVE_SPACE
        underwaterGlideRemainingFrames = 0
    }

    private fun resolveDspMode(cfg: SpatialConfigSnapshot): Int = when {
        cfg.liveSpaceEnabled -> NativeSpatialDsp.MODE_LIVE_SPACE
        cfg.eightDEnabled && cfg.spatialPattern == SpatialPatternKind.WILD_BREEZE ->
            NativeSpatialDsp.MODE_HYPER_3D
        cfg.eightDEnabled -> NativeSpatialDsp.MODE_BINAURAL_8D
        else -> NativeSpatialDsp.MODE_LIVE_SPACE
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val remaining = inputBuffer.remaining()
        if (remaining <= 0) return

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
            prevActive = false
            prevUnderwater = false
            lastDspMode = NativeSpatialDsp.MODE_LIVE_SPACE
            underwaterGlideRemainingFrames = 0
            if (!dspStateCleared) {
                clearDspDelayLines()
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
        val dspMode = if (targetActive) resolveDspMode(cfg) else lastDspMode
        if (targetActive) {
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
            curAirPanL = tgtAirPanL
            curAirPanR = tgtAirPanR
            curAirItdL = tgtAirItdL
            curAirItdR = tgtAirItdR
            curPinnaFreqLogHz = ln(clampCutoffHz(tgtPinnaFreqHz))
            curPinnaQ = tgtPinnaQ
            curPinnaGainDb = tgtPinnaGainDb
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
            updatePinnaCoefficients(exp(curPinnaFreqLogHz), curPinnaQ, curPinnaGainDb)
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
        val useCpp = nativeHandle != 0L && inputBuffer.isDirect && out.isDirect
        if (!useCpp && combBufL.isEmpty()) {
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

            if (cfg.eightDEnabled && !cfg.liveSpaceEnabled) {
                val safeSpeed = cfg.playbackSpeed.coerceIn(0.5, 1.25)
                val period = max(1.0, effRotationSeconds)
                val deltaPhase = (TWO_PI * blockFrames.toDouble()) / (sampleRate.toDouble() * period * safeSpeed)
                // Keep 4*pi cycle so half-speed breathing (sin(p * 0.5)) & 1.5x air helix are 100% seamless!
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
            val startAirPanL = curAirPanL
            val startAirPanR = curAirPanR
            val startAirItdL = curAirItdL
            val startAirItdR = curAirItdR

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
            val endAirPanL = if (targetActive) curAirPanL + (tgtAirPanL - curAirPanL) * fastAlpha else curAirPanL
            val endAirPanR = if (targetActive) curAirPanR + (tgtAirPanR - curAirPanR) * fastAlpha else curAirPanR
            val endAirItdL = if (targetActive) curAirItdL + (tgtAirItdL - curAirItdL) * fastAlpha else curAirItdL
            val endAirItdR = if (targetActive) curAirItdR + (tgtAirItdR - curAirItdR) * fastAlpha else curAirItdR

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
                    curPinnaFreqLogHz += (ln(clampCutoffHz(tgtPinnaFreqHz)) - curPinnaFreqLogHz) * fastAlpha
                    curPinnaQ += (tgtPinnaQ - curPinnaQ) * fastAlpha
                    curPinnaGainDb += (tgtPinnaGainDb - curPinnaGainDb) * fastAlpha
                }
            }

            updateBiquadCoefficientsL(exp(curCutoffLogHzL), curResonance)
            if (dspMode >= NativeSpatialDsp.MODE_BINAURAL_8D) {
                updateBiquadCoefficientsR(exp(curCutoffLogHzR), curResonance)
                updatePinnaCoefficients(exp(curPinnaFreqLogHz), curPinnaQ, curPinnaGainDb)
            } else {
                b0R = b0L; b1R = b1L; b2R = b2L; a1R = a1L; a2R = a2L
                pb0 = 1f; pb1 = 0f; pb2 = 0f; pa1 = 0f; pa2 = 0f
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
            val airPanLStep = (endAirPanL - startAirPanL) / blockFrames
            val airPanRStep = (endAirPanR - startAirPanR) / blockFrames
            val airItdLStep = (endAirItdL - startAirItdL) / blockFrames
            val airItdRStep = (endAirItdR - startAirItdR) / blockFrames

            if (useCpp) {
                val inPos = inputBuffer.position()
                val outPos = out.position()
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
                    pb0 = pb0, pb1 = pb1, pb2 = pb2, pa1 = pa1, pa2 = pa2,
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
                    startAirPanL = startAirPanL, airPanLStep = airPanLStep,
                    startAirPanR = startAirPanR, airPanRStep = airPanRStep,
                    startAirItdL = startAirItdL, airItdLStep = airItdLStep,
                    startAirItdR = startAirItdR, airItdRStep = airItdRStep,
                    roomSize = curRoomSize, damp = curDamp, width = curWidth,
                )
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
                curAirPanL = endAirPanL
                curAirPanR = endAirPanR
                curAirItdL = endAirItdL
                curAirItdR = endAirItdR
                framesProcessed += blockFrames
                continue
            }

            // Pure-Kotlin fallback loop (1:1 mirror of spatial_dsp.cpp for Windows JVM tests).
            val feedback = (curRoomSize * SCALE_ROOM + OFFSET_ROOM).coerceIn(0.0f, 0.985f)
            val damp1 = (curDamp * SCALE_DAMP).coerceIn(0.0f, 0.95f)
            val damp2 = 1.0f - damp1
            val wet1 = SCALE_WET * (curWidth * 0.5f + 0.5f)
            val wet2 = SCALE_WET * ((1.0f - curWidth) * 0.5f)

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
            var airPL = startAirPanL
            var airPR = startAirPanR
            var airItdL = startAirItdL
            var airItdR = startAirItdR

            val lb0L = b0L; val lb1L = b1L; val lb2L = b2L; val la1L = a1L; val la2L = a2L
            val lb0R = b0R; val lb1R = b1R; val lb2R = b2R; val la1R = a1R; val la2R = a2R
            val lpb0 = pb0; val lpb1 = pb1; val lpb2 = pb2; val lpa1 = pa1; val lpa2 = pa2
            var lz1L = z1L; var lz2L = z2L; var lz1R = z1R; var lz2R = z2R
            var lpz1L = pz1L; var lpz2L = pz2L; var lpz1R = pz1R; var lpz2R = pz2R
            var lbassLpL = bassLpL; var lbassLpR = bassLpR
            val lbassAlpha = if (dspMode == NativeSpatialDsp.MODE_HYPER_3D) hyperBassAlpha else bassAlpha
            var lairLpL = airLpL; var lairLpR = airLpR
            val lairAlpha = airAlpha
            var lerLpL = erLpL; var lerLpR = erLpR
            val lerAirAlpha = erAirAlpha
            var lItdW = itdWriteIdx
            var lAirItdW = airItdWriteIdx
            var lErW = erWriteIdx
            val erL0 = erTapL[0]; val erL1 = erTapL[1]; val erL2 = erTapL[2]; val erL3 = erTapL[3]
            val erL4 = erTapL[4]; val erL5 = erTapL[5]; val erL6 = erTapL[6]; val erL7 = erTapL[7]
            val erR0 = erTapR[0]; val erR1 = erTapR[1]; val erR2 = erTapR[2]; val erR3 = erTapR[3]
            val erR4 = erTapR[4]; val erR5 = erTapR[5]; val erR6 = erTapR[6]; val erR7 = erTapR[7]

            val cBufL = combBufL; val cBufR = combBufR
            val cIdxL = combIdxL; val cIdxR = combIdxR
            val cStoreL = combStoreL; val cStoreR = combStoreR
            val aBufL = apBufL; val aBufR = apBufR
            val aIdxL = apIdxL; val aIdxR = apIdxR
            val mono = inputChannels == 1
            val runFreeverb = startRvWet > 1e-4f || endRvWet > 1e-4f

            var f = 0
            while (f < blockFrames) {
                val inL: Float
                val inR: Float
                if (isFloatPcm) {
                    inL = inputBuffer.float
                    inR = if (mono) inL else inputBuffer.float
                } else {
                    inL = inputBuffer.short * (1.0f / 32768.0f)
                    inR = if (mono) inL else inputBuffer.short * (1.0f / 32768.0f)
                }

                val directL: Float
                val directR: Float
                val revFeedL: Float
                val revFeedR: Float

                if (dspMode == NativeSpatialDsp.MODE_HYPER_3D) {
                    lbassLpL += lbassAlpha * (inL - lbassLpL)
                    lbassLpR += lbassAlpha * (inR - lbassLpR)
                    val aboveBassL = inL - lbassLpL
                    val aboveBassR = inR - lbassLpR

                    lairLpL += lairAlpha * (aboveBassL - lairLpL)
                    lairLpR += lairAlpha * (aboveBassR - lairLpR)
                    val bodyL = lairLpL
                    val bodyR = lairLpR
                    val airL = aboveBassL - lairLpL
                    val airR = aboveBassR - lairLpR

                    val bassCenter = 0.5f * (lbassLpL + lbassLpR)
                    val anchBassL = (lbassLpL + (bassCenter - lbassLpL) * 0.88f) * INV_SQRT2 * bassGain * 1.15f
                    val anchBassR = (lbassLpR + (bassCenter - lbassLpR) * 0.88f) * INV_SQRT2 * bassGain * 1.15f

                    val midB = 0.5f * (bodyL + bodyR)
                    val sideB = 0.5f * (bodyL - bodyR) * sideScale
                    val panBodyL = (midB + sideB) * pL * gain
                    val panBodyR = (midB - sideB) * pR * gain

                    itdBufL[lItdW] = panBodyL
                    itdBufR[lItdW] = panBodyR
                    val delBodyL = readFractionalDelay(itdBufL, lItdW, itdL)
                    val delBodyR = readFractionalDelay(itdBufR, lItdW, itdR)
                    lItdW = (lItdW + 1) and ITD_MASK

                    val yL = lb0L * delBodyL + lz1L
                    lz1L = lb1L * delBodyL - la1L * yL + lz2L
                    lz2L = lb2L * delBodyL - la2L * yL

                    val yR = lb0R * delBodyR + lz1R
                    lz1R = lb1R * delBodyR - la1R * yR + lz2R
                    lz2R = lb2R * delBodyR - la2R * yR

                    val shBodyL = delBodyL + (yL - delBodyL) * bqWetL
                    val shBodyR = delBodyR + (yR - delBodyR) * bqWetR

                    val midA = 0.5f * (airL + airR)
                    val sideA = 0.5f * (airL - airR) * 1.25f
                    val panAirL = (midA + sideA) * airPL * bassGain * 1.20f
                    val panAirR = (midA - sideA) * airPR * bassGain * 1.20f

                    airItdBufL[lAirItdW] = panAirL
                    airItdBufR[lAirItdW] = panAirR
                    val delAirL = readFractionalDelay(airItdBufL, lAirItdW, airItdL)
                    val delAirR = readFractionalDelay(airItdBufR, lAirItdW, airItdR)
                    lAirItdW = (lAirItdW + 1) and ITD_MASK

                    val upperL = shBodyL + delAirL
                    val upperR = shBodyR + delAirR

                    val pinL = lpb0 * upperL + lpz1L
                    lpz1L = lpb1 * upperL - lpa1 * pinL + lpz2L
                    lpz2L = lpb2 * upperL - lpa2 * pinL

                    val pinR = lpb0 * upperR + lpz1R
                    lpz1R = lpb1 * upperR - lpa1 * pinR + lpz2R
                    lpz2R = lpb2 * upperR - lpa2 * pinR

                    erBufL[lErW] = pinL
                    erBufR[lErW] = pinR
                    var erOutL = 0f
                    var erOutR = 0f
                    if (erWet > 1e-4f) {
                        val rawErL =
                            erBufL[(lErW - erL4) and ER_MASK] * 0.34f +
                                erBufL[(lErW - erL0) and ER_MASK] * -0.30f +
                                erBufR[(lErW - erL5) and ER_MASK] * 0.27f +
                                erBufR[(lErW - erL1) and ER_MASK] * -0.24f +
                                erBufL[(lErW - erL2) and ER_MASK] * 0.21f +
                                erBufR[(lErW - erL3) and ER_MASK] * -0.18f +
                                erBufL[(lErW - erL6) and ER_MASK] * 0.15f +
                                erBufR[(lErW - erL7) and ER_MASK] * -0.12f
                        val rawErR =
                            erBufR[(lErW - erR4) and ER_MASK] * 0.34f +
                                erBufR[(lErW - erR0) and ER_MASK] * -0.30f +
                                erBufL[(lErW - erR5) and ER_MASK] * 0.27f +
                                erBufL[(lErW - erR1) and ER_MASK] * -0.24f +
                                erBufR[(lErW - erR2) and ER_MASK] * 0.21f +
                                erBufL[(lErW - erR3) and ER_MASK] * -0.18f +
                                erBufR[(lErW - erR6) and ER_MASK] * 0.15f +
                                erBufL[(lErW - erR7) and ER_MASK] * -0.12f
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

                    val pinL = lpb0 * shL + lpz1L
                    lpz1L = lpb1 * shL - lpa1 * pinL + lpz2L
                    lpz2L = lpb2 * shL - lpa2 * pinL

                    val pinR = lpb0 * shR + lpz1R
                    lpz1R = lpb1 * shR - lpa1 * pinR + lpz2R
                    lpz2R = lpb2 * shR - lpa2 * pinR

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
                    val xL = inL * pL * gain
                    val xR = inR * pR * gain

                    val yL = lb0L * xL + lz1L
                    lz1L = lb1L * xL - la1L * yL + lz2L
                    lz2L = lb2L * xL - la2L * yL

                    val yR = lb0R * xR + lz1R
                    lz1R = lb1R * xR - la1R * yR + lz2R
                    lz2R = lb2R * xR - la2R * yR

                    directL = xL + (yL - xL) * bqWetL
                    directR = xR + (yR - xR) * bqWetR
                    revFeedL = directL
                    revFeedR = directR
                }

                val procL: Float
                val procR: Float
                if (runFreeverb) {
                    val revIn = (revFeedL + revFeedR) * FIXED_GAIN
                    var accL = 0f
                    var accR = 0f
                    var c = 0
                    while (c < NUM_COMBS) {
                        val bufL = cBufL[c]
                        var idxL = cIdxL[c]
                        val outCombL = bufL[idxL]
                        val storeL = outCombL * damp2 + cStoreL[c] * damp1
                        cStoreL[c] = storeL
                        bufL[idxL] = revIn + storeL * feedback
                        idxL++
                        if (idxL >= bufL.size) idxL = 0
                        cIdxL[c] = idxL
                        accL += outCombL

                        val bufR = cBufR[c]
                        var idxR = cIdxR[c]
                        val outCombR = bufR[idxR]
                        val storeR = outCombR * damp2 + cStoreR[c] * damp1
                        cStoreR[c] = storeR
                        bufR[idxR] = revIn + storeR * feedback
                        idxR++
                        if (idxR >= bufR.size) idxR = 0
                        cIdxR[c] = idxR
                        accR += outCombR
                        c++
                    }

                    var apL = accL
                    var apR = accR
                    var a = 0
                    while (a < NUM_ALLPASS) {
                        val bufL = aBufL[a]
                        var idxL = aIdxL[a]
                        val bufOutL = bufL[idxL]
                        bufL[idxL] = apL + bufOutL * ALLPASS_FEEDBACK
                        apL = bufOutL - apL
                        idxL++
                        if (idxL >= bufL.size) idxL = 0
                        aIdxL[a] = idxL

                        val bufR = aBufR[a]
                        var idxR = aIdxR[a]
                        val bufOutR = bufR[idxR]
                        bufR[idxR] = apR + bufOutR * ALLPASS_FEEDBACK
                        apR = bufOutR - apR
                        idxR++
                        if (idxR >= bufR.size) idxR = 0
                        aIdxR[a] = idxR
                        a++
                    }

                    val revOutL = apL * wet1 + apR * wet2
                    val revOutR = apR * wet1 + apL * wet2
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
                if (dspMode >= NativeSpatialDsp.MODE_BINAURAL_8D) {
                    sideScale += sideScaleStep
                    itdL += itdLStep
                    itdR += itdRStep
                    erWet += erWetStep
                }
                if (dspMode == NativeSpatialDsp.MODE_HYPER_3D) {
                    bassGain += bassGainStep
                    airPL += airPanLStep
                    airPR += airPanRStep
                    airItdL += airItdLStep
                    airItdR += airItdRStep
                }
                f++
            }

            z1L = flushDenormal(lz1L)
            z2L = flushDenormal(lz2L)
            z1R = flushDenormal(lz1R)
            z2R = flushDenormal(lz2R)
            if (dspMode >= NativeSpatialDsp.MODE_BINAURAL_8D) {
                bassLpL = flushDenormal(lbassLpL)
                bassLpR = flushDenormal(lbassLpR)
                pz1L = flushDenormal(lpz1L)
                pz2L = flushDenormal(lpz2L)
                pz1R = flushDenormal(lpz1R)
                pz2R = flushDenormal(lpz2R)
                erLpL = flushDenormal(lerLpL)
                erLpR = flushDenormal(lerLpR)
                itdWriteIdx = lItdW
                erWriteIdx = lErW
            }
            if (dspMode == NativeSpatialDsp.MODE_HYPER_3D) {
                airLpL = flushDenormal(lairLpL)
                airLpR = flushDenormal(lairLpR)
                airItdWriteIdx = lAirItdW
            }
            if (runFreeverb) {
                var c = 0
                while (c < NUM_COMBS) {
                    cStoreL[c] = flushDenormal(cStoreL[c])
                    cStoreR[c] = flushDenormal(cStoreR[c])
                    c++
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
            curAirPanL = endAirPanL
            curAirPanR = endAirPanR
            curAirItdL = endAirItdL
            curAirItdR = endAirItdR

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

    private fun allocateDelayLinesIfNeeded(rate: Int) {
        if (allocatedSampleRate == rate && combBufL.size == NUM_COMBS && apBufL.size == NUM_ALLPASS) {
            return
        }
        val scale = rate.toDouble() / 44100.0
        val spread = max(1, (STEREO_SPREAD_44K * scale).roundToInt())

        combBufL = Array(NUM_COMBS) { i ->
            FloatArray(max(16, (COMB_TUNINGS_44K[i] * scale).roundToInt()))
        }
        combBufR = Array(NUM_COMBS) { i ->
            FloatArray(max(16, (COMB_TUNINGS_44K[i] * scale).roundToInt() + spread))
        }
        apBufL = Array(NUM_ALLPASS) { i ->
            FloatArray(max(16, (ALLPASS_TUNINGS_44K[i] * scale).roundToInt()))
        }
        apBufR = Array(NUM_ALLPASS) { i ->
            FloatArray(max(16, (ALLPASS_TUNINGS_44K[i] * scale).roundToInt() + spread))
        }
        allocatedSampleRate = rate
        clearDspDelayLines()
    }

    private fun clearDspDelayLines() {
        if (nativeHandle != 0L) {
            NativeSpatialDsp.nativeClear(nativeHandle)
        }
        z1L = 0f; z2L = 0f; z1R = 0f; z2R = 0f
        pz1L = 0f; pz2L = 0f; pz1R = 0f; pz2R = 0f
        bassLpL = 0f; bassLpR = 0f
        airLpL = 0f; airLpR = 0f
        erLpL = 0f; erLpR = 0f
        itdWriteIdx = 0
        airItdWriteIdx = 0
        erWriteIdx = 0
        itdBufL.fill(0f)
        itdBufR.fill(0f)
        airItdBufL.fill(0f)
        airItdBufR.fill(0f)
        erBufL.fill(0f)
        erBufR.fill(0f)
        for (i in combBufL.indices) {
            combBufL[i].fill(0f)
            combBufR[i].fill(0f)
            combIdxL[i] = 0
            combIdxR[i] = 0
            combStoreL[i] = 0f
            combStoreR[i] = 0f
        }
        for (i in apBufL.indices) {
            apBufL[i].fill(0f)
            apBufR[i].fill(0f)
            apIdxL[i] = 0
            apIdxR[i] = 0
        }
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
            curAirPanL = INV_SQRT2; curAirPanR = INV_SQRT2
            curAirItdL = 0f; curAirItdR = 0f
            curCutoffLogHzL = ln(clampCutoffHz(16000.0))
            curCutoffLogHzR = ln(clampCutoffHz(16000.0))
            curResonance = 0.707
            curPinnaFreqLogHz = ln(3200.0)
            curPinnaQ = 1.2
            curPinnaGainDb = 0.0
            updateBiquadCoefficientsL(exp(curCutoffLogHzL), curResonance)
            updateBiquadCoefficientsR(exp(curCutoffLogHzR), curResonance)
            updatePinnaCoefficients(3200.0, 1.2, 0.0)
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
        curAirPanL = tgtAirPanL; curAirPanR = tgtAirPanR
        curAirItdL = tgtAirItdL; curAirItdR = tgtAirItdR
        curPinnaFreqLogHz = ln(clampCutoffHz(tgtPinnaFreqHz))
        curPinnaQ = tgtPinnaQ
        curPinnaGainDb = tgtPinnaGainDb
        updateBiquadCoefficientsL(exp(curCutoffLogHzL), curResonance)
        updateBiquadCoefficientsR(exp(curCutoffLogHzR), curResonance)
        updatePinnaCoefficients(exp(curPinnaFreqLogHz), curPinnaQ, curPinnaGainDb)
    }

    private fun evaluateTargets(cfg: SpatialConfigSnapshot) {
        if (cfg.liveSpaceEnabled) {
            evaluateLiveSpaceTargets(cfg)
        } else if (cfg.eightDEnabled) {
            if (cfg.spatialPattern == SpatialPatternKind.WILD_BREEZE) {
                evaluateWildBreezeTargets(cfg)
            } else {
                evaluateEightDTargets(cfg)
            }
        }
    }

    /**
     * "Đổi gió" (WILD_BREEZE) — Full-Topping 3-Band Hyper-Binaural 3D Engine.
     * Unleashes whisper-close ILD/ITD, 3-band counter-orbiting Air Halo, extreme
     * skull occlusion, Blauert dual-range pinna cues, proximity breathing, 8-tap
     * cinema Early Reflections, and dynamic hall-swell velvet Freeverb (unlocked on TWS).
     */
    private fun evaluateWildBreezeTargets(cfg: SpatialConfigSnapshot) {
        val profile = cfg.outputProfile
        val isTws = profile == SpatialOutputProfile.TWS
        val isSpeakerOrCar = profile == SpatialOutputProfile.CAR || profile == SpatialOutputProfile.SPEAKER
        val depth = cfg.spatialDepth.coerceIn(0.0, 1.0)
        val radiusFactor = cfg.orbitRadius.coerceIn(0.5, 2.0)

        // Slightly brisker, living helical period.
        effRotationSeconds = max(1.0, cfg.orbitSpeedSeconds.toDouble() * 0.92)

        val p = phaseRad
        // Deep side-dwell helix: lingers dramatically right beside each earlobe!
        val xBody = (asin(0.95 * sin(p)) / ASIN_095).coerceIn(-1.0, 1.0)
        val frontBackRaw = cos(p) * (0.85 + 0.15 * sin(p * 0.5))
        val frontBack = frontBackRaw.coerceIn(-1.0, 1.0)
        val rearness = ((1.0 - frontBackRaw) * 0.5).coerceIn(0.0, 1.0)
        val centerArch = (1.0 - xBody * xBody).coerceIn(0.0, 1.0)
        // Spirals overhead into a towering dome crest on alternating passes.
        val elevation = (0.20 + 0.80 * (0.5 + 0.5 * sin(p * 1.5)) * (0.4 + 0.6 * centerArch))
            .coerceIn(0.0, 1.0)

        // 1. Extreme Whisper-Close Constant-Power ILD (unleashed even on TWS!).
        val bias = if (profile == SpatialOutputProfile.CAR) {
            when (cfg.carSeatPosition) {
                SpatialCarSeat.CENTER -> 0.0
                SpatialCarSeat.DRIVER -> -0.22
                SpatialCarSeat.PASSENGER -> 0.22
            }
        } else {
            0.0
        }
        val effPanWidth = (0.35 + 0.65 * cfg.panWidth).coerceIn(0.35, 1.0)
        val normalizedPan = (bias + effPanWidth * xBody).coerceIn(-1.0, 1.0)
        val absAz = abs(normalizedPan)
        val oppositeFloor = when {
            profile == SpatialOutputProfile.CAR -> 0.20
            profile == SpatialOutputProfile.SPEAKER -> 0.14
            isTws -> 0.08
            else -> 0.055
        }
        val (panLeft, panRight) = constantPowerPair(normalizedPan, oppositeFloor)

        // 2. Wide M/S Stage Bloom in Front/Overhead (1.42x wider than shoulders) ->
        //    Smooth angular rotation at Hard Side (0.50x so guitars rotate, never vanish!).
        val frontBloom = (1.0 - absAz) * (1.0 - 0.5 * rearness)
        val sideScale = (0.50 + 0.92 * frontBloom * (0.5 + 0.5 * depth)).coerceIn(0.48, 1.44)

        // 3. Near-Field Extreme Woodworth ITD (0.82ms Headphones / 0.72ms TWS; 0ms Speaker/Car).
        val maxItdSec = when {
            isSpeakerOrCar -> 0.0
            isTws -> 0.00072
            else -> 0.00082
        }
        val azRad = absAz * HALF_PI
        val woodworthNorm = (azRad + sin(azRad)) / (HALF_PI + 1.0)
        val itdSamples = (woodworthNorm * maxItdSec * (0.65 + 0.35 * depth) * sampleRate.toDouble()).toFloat()
        val itdLeft = if (normalizedPan > 0.0) itdSamples else 0f
        val itdRight = if (normalizedPan < 0.0) itdSamples else 0f

        // 4. Independent Counter-Orbiting Overhead Air Halo (> 4.2 kHz):
        //    Orbits opposite to the vocal/body at 1.5x harmonic counter-phase!
        val phaseAir = -1.5 * p + HALF_PI
        val xAir = (asin(0.90 * sin(phaseAir)) / ASIN_088).coerceIn(-1.0, 1.0)
        val airNormPan = (xAir * effPanWidth).coerceIn(-1.0, 1.0)
        val (airPanL, airPanR) = constantPowerPair(airNormPan, if (isSpeakerOrCar) 0.28 else 0.14)
        val airMaxItdSec = if (isSpeakerOrCar) 0.0 else 0.00046
        val airAzRad = abs(airNormPan) * HALF_PI
        val airWoodworth = (airAzRad + sin(airAzRad)) / (HALF_PI + 1.0)
        val airItdSamples = (airWoodworth * airMaxItdSec * sampleRate.toDouble()).toFloat()
        val airItdL = if (airNormPan > 0.0) airItdSamples else 0f
        val airItdR = if (airNormPan < 0.0) airItdSamples else 0f

        // 5. Extreme Per-Ear Contralateral Skull Occlusion:
        //    Near ear stays razor-bright (16 kHz); far ear plunges down to ~1.7–2.2 kHz!
        val leftShadow = normalizedPan.coerceIn(0.0, 1.0)
        val rightShadow = (-normalizedPan).coerceIn(0.0, 1.0)
        val rearNearCutoff = if (isSpeakerOrCar) 11500.0 else (9200.0 - depth * 2800.0)
        val farShadowCutoff = when {
            isSpeakerOrCar -> 6500.0 - depth * 1800.0
            isTws -> 2600.0 - depth * 700.0
            else -> 2300.0 - depth * 650.0
        }
        val rearBaseCutoff = 16000.0 - (16000.0 - rearNearCutoff) * rearness
        val cutoffL = (rearBaseCutoff - (rearBaseCutoff - farShadowCutoff) * leftShadow)
            .coerceIn(1450.0, 16000.0)
        val cutoffR = (rearBaseCutoff - (rearBaseCutoff - farShadowCutoff) * rightShadow)
            .coerceIn(1450.0, 16000.0)

        val shadowPower = 0.55 + 0.45 * depth
        val bqWetL = (0.94 * leftShadow * shadowPower + 0.72 * rearness * shadowPower).coerceIn(0.0, 0.96)
        val bqWetR = (0.94 * rightShadow * shadowPower + 0.72 * rearness * shadowPower).coerceIn(0.0, 0.96)

        // 6. Dual-Range Extreme Blauert Pinna HRTF Cue:
        //    High overhead crest (+4.5 dB @ 8.2 kHz), deep rear notch (-5.0 dB @ 2.8 kHz),
        //    intimate forward whisper presence (+1.8 dB @ 3.3 kHz).
        val pinnaScale = if (isSpeakerOrCar) 0.40 else 1.0
        val overheadWeight = ((elevation - 0.35) / 0.65).coerceIn(0.0, 1.0)
        val pinnaFreqHz: Double
        val pinnaQ: Double
        val pinnaGainDb: Double
        if (rearness > 0.48 && rearness >= overheadWeight) {
            val amt = ((rearness - 0.48) / 0.52).coerceIn(0.0, 1.0)
            pinnaFreqHz = 2800.0
            pinnaQ = 1.25
            pinnaGainDb = -5.0 * amt * (0.55 + 0.45 * depth) * pinnaScale
        } else if (overheadWeight > 0.15) {
            pinnaFreqHz = 8200.0
            pinnaQ = 1.5
            pinnaGainDb = 4.5 * overheadWeight * (0.55 + 0.45 * depth) * pinnaScale
        } else {
            val frontAmt = frontBack.coerceIn(0.0, 1.0)
            pinnaFreqHz = 3300.0
            pinnaQ = 1.1
            pinnaGainDb = 1.8 * frontAmt * (0.5 + 0.5 * depth) * pinnaScale
        }

        // 7. Dynamic Close-Ear Whisper ↔ IMAX Cathedral Hall Swell!
        //    When sweeping close beside either ear (earProximity -> 1), space tightens & voice surges +1.8 dB;
        //    when arcing behind/above, space swells dramatically into an 8-tap cinema hall!
        val earProximity = (absAz * (1.0 - 0.65 * rearness)).coerceIn(0.0, 1.0)
        val spaceSwell = (0.40 + 0.60 * max(rearness, elevation * 0.85)).coerceIn(0.35, 1.0)

        val erWet = when {
            isSpeakerOrCar -> 0.04 * spaceSwell
            isTws -> (0.12 + 0.14 * depth) * spaceSwell * (0.85 + 0.15 * radiusFactor)
            else -> (0.14 + 0.17 * depth) * spaceSwell * (0.85 + 0.15 * radiusFactor)
        }.coerceIn(0.0, 0.34)

        val reverbWet = when {
            profile == SpatialOutputProfile.CAR -> 0.08 + 0.08 * spaceSwell
            isTws -> (0.12 + 0.22 * depth * spaceSwell) * (0.85 + 0.15 * radiusFactor)
            else -> (0.14 + 0.26 * depth * spaceSwell) * (0.85 + 0.15 * radiusFactor)
        }.coerceIn(0.0, 0.42)

        val roomSize = (0.76 + 0.16 * depth + 0.05 * elevation).coerceIn(0.0, 0.96)
        val damp = if (isTws) 0.36 else 0.28

        // Steady base gain (anchors Chest Sub-Bass + Air Halo) vs. Dynamic Proximity Body Gain (+1.8 dB ear / -2.2 dB rear).
        val warmthGain = 10.0.pow(cfg.warmthDb / 20.0).coerceIn(0.7, 1.4)
        val headroomGain = 10.0.pow(-1.6 / 20.0)
        val roomComp = 1.0 / (1.0 + 0.24 * erWet + 0.32 * reverbWet)
        val steadyBaseGain = (warmthGain * headroomGain * roomComp).coerceIn(0.1, 0.95)
        val proximityDb = (1.8 * earProximity - 2.2 * rearness) * (0.5 + 0.5 * depth)
        val proximityGain = 10.0.pow(proximityDb / 20.0)
        val bodyVoiceGain = (steadyBaseGain * proximityGain).coerceIn(0.1, 1.05)

        tgtPanL = panLeft.toFloat()
        tgtPanR = panRight.toFloat()
        tgtVoiceGain = bodyVoiceGain.toFloat()
        tgtBassGain = steadyBaseGain.toFloat()
        tgtCutoffHzL = cutoffL
        tgtCutoffHzR = cutoffR
        tgtResonance = 0.68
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
        tgtAirPanL = airPanL.toFloat()
        tgtAirPanR = airPanR.toFloat()
        tgtAirItdL = airItdL
        tgtAirItdR = airItdR
        tgtPinnaFreqHz = pinnaFreqHz
        tgtPinnaQ = pinnaQ
        tgtPinnaGainDb = pinnaGainDb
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
            SpatialPatternKind.ORBIT, SpatialPatternKind.WILD_BREEZE -> {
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
            SpatialPatternKind.ORBIT, SpatialPatternKind.WILD_BREEZE -> cos(p)
            SpatialPatternKind.DOME -> cos(p) * 0.9
            SpatialPatternKind.FIGURE_EIGHT -> sin(p * 2.0)
            SpatialPatternKind.SWAY -> 0.25 + 0.75 * cos(p)
            SpatialPatternKind.STUDIO_STAGE -> 0.45 + 0.55 * cos(p)
        }
        val centerArch = (1.0 - lateral * lateral).coerceIn(0.0, 1.0)
        val elevation = when (pattern) {
            SpatialPatternKind.DOME -> (0.25 + 0.75 * centerArch).coerceIn(0.0, 1.0)
            SpatialPatternKind.ORBIT, SpatialPatternKind.WILD_BREEZE ->
                (0.15 + 0.55 * centerArch * (0.6 + 0.4 * frontBackRaw.coerceIn(0.0, 1.0))).coerceIn(0.0, 1.0)
            SpatialPatternKind.SWAY -> (0.2 + 0.65 * centerArch).coerceIn(0.0, 1.0)
            SpatialPatternKind.FIGURE_EIGHT -> (0.15 + 0.5 * centerArch).coerceIn(0.0, 1.0)
            SpatialPatternKind.STUDIO_STAGE -> (0.2 + 0.5 * centerArch).coerceIn(0.0, 1.0)
        }
        val x = when (pattern) {
            SpatialPatternKind.ORBIT, SpatialPatternKind.WILD_BREEZE -> lateral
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
        tgtAirPanL = INV_SQRT2
        tgtAirPanR = INV_SQRT2
        tgtAirItdL = 0f
        tgtAirItdR = 0f
        tgtPinnaFreqHz = pinnaFreqHz
        tgtPinnaQ = pinnaQ
        tgtPinnaGainDb = pinnaGainDb
    }

    private fun evaluateLiveSpaceTargets(cfg: SpatialConfigSnapshot) {
        val width = cfg.liveSpaceWidth.coerceIn(0.0, 1.0)
        val depth = cfg.liveSpaceDepth.coerceIn(0.0, 1.0)
        val room = cfg.liveSpacePreset
        val tone = cfg.liveSpaceTone
        val isTws = cfg.outputProfile == SpatialOutputProfile.TWS
        val isCar = cfg.outputProfile == SpatialOutputProfile.CAR

        tgtPanL = 1.0f
        tgtPanR = 1.0f
        tgtSideScale = 1.0f
        tgtItdL = 0f
        tgtItdR = 0f
        tgtErWet = 0f
        tgtAirPanL = INV_SQRT2
        tgtAirPanR = INV_SQRT2
        tgtAirItdL = 0f
        tgtAirItdR = 0f
        tgtPinnaFreqHz = 3200.0
        tgtPinnaQ = 1.2
        tgtPinnaGainDb = 0.0

        if (room == SpatialLiveRoomPreset.UNDERWATER) {
            val reverbWet = 0.08 + depth * 0.12
            val freeverbPeakGain = 1.15 + 0.75 * reverbWet
            val gainDb = -20.0 * log10(freeverbPeakGain)
            val vGain = 10.0.pow(gainDb / 20.0).coerceIn(0.1, 1.0).toFloat()
            tgtVoiceGain = vGain
            tgtBassGain = vGain
            tgtReverbWet = reverbWet.coerceIn(0.0, 1.0).toFloat()
            tgtRoomSize = (0.42 + depth * 0.15).coerceIn(0.0, 1.0).toFloat()
            tgtDamp = (0.9 - depth * 0.1).coerceIn(0.0, 1.0).toFloat()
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
        val roomSizeBase = when (room) {
            SpatialLiveRoomPreset.SMALL_CLUB -> 0.65
            SpatialLiveRoomPreset.LIVE_HALL -> 0.84
            SpatialLiveRoomPreset.OPEN_STAGE -> 0.94
            SpatialLiveRoomPreset.SLOWED_REVERB -> 0.60
            SpatialLiveRoomPreset.NIGHTCORE -> 0.30
            SpatialLiveRoomPreset.UNDERWATER -> 0.42
        }
        val roomWetScale = when (room) {
            SpatialLiveRoomPreset.SMALL_CLUB -> 0.85
            SpatialLiveRoomPreset.LIVE_HALL -> 1.0
            SpatialLiveRoomPreset.OPEN_STAGE -> 1.12
            SpatialLiveRoomPreset.SLOWED_REVERB -> 1.30
            SpatialLiveRoomPreset.NIGHTCORE -> 0.55
            SpatialLiveRoomPreset.UNDERWATER -> 1.0
        }
        val profileWet = when {
            isTws -> 0.35
            isCar -> 0.30
            else -> 0.42
        }
        val maxReverbWet = when {
            isTws -> 0.48
            isCar -> 0.42
            else -> 0.55
        }
        var reverbWet = when (room) {
            SpatialLiveRoomPreset.SLOWED_REVERB ->
                (maxReverbWet * (depth * (1.96 - 0.96 * depth))).coerceIn(0.0, maxReverbWet)
            SpatialLiveRoomPreset.NIGHTCORE ->
                (profileWet * roomWetScale * (depth * 1.25)).coerceIn(0.0, maxReverbWet)
            else ->
                (profileWet * roomWetScale * (0.78 + depth * 0.45)).coerceIn(0.0, maxReverbWet)
        }
        val roomSize = when (room) {
            SpatialLiveRoomPreset.SLOWED_REVERB -> (roomSizeBase + depth * 0.75).coerceIn(0.0, 1.0)
            SpatialLiveRoomPreset.NIGHTCORE -> (roomSizeBase + depth * 0.38).coerceIn(0.0, 1.0)
            else -> (roomSizeBase + depth * 0.12).coerceIn(0.0, 1.0)
        }
        val balancedDamp = when (room) {
            SpatialLiveRoomPreset.SMALL_CLUB -> if (isTws) 0.38 else 0.32
            SpatialLiveRoomPreset.LIVE_HALL -> if (isTws) 0.28 else 0.22
            SpatialLiveRoomPreset.OPEN_STAGE -> if (isTws) 0.20 else 0.16
            SpatialLiveRoomPreset.SLOWED_REVERB -> if (isTws) 0.46 else 0.40
            SpatialLiveRoomPreset.NIGHTCORE -> if (isTws) 0.14 else 0.10
            SpatialLiveRoomPreset.UNDERWATER -> 0.9
        }
        var damp = balancedDamp
        val stereoWidth = if (isZeroFloorRoom) {
            width
        } else {
            (0.55 + width * 0.45).coerceIn(0.55, 1.0)
        }
        var biquadFreqHz = when (room) {
            SpatialLiveRoomPreset.SMALL_CLUB -> 13500.0 - depth * 2500.0
            SpatialLiveRoomPreset.LIVE_HALL -> 12500.0 - depth * 2500.0
            SpatialLiveRoomPreset.OPEN_STAGE -> 14000.0 - depth * 2000.0
            SpatialLiveRoomPreset.SLOWED_REVERB -> (8500.0 - depth * 2500.0).coerceIn(6000.0, 8500.0)
            SpatialLiveRoomPreset.NIGHTCORE -> (16000.0 - depth * 1500.0).coerceIn(14500.0, 16000.0)
            SpatialLiveRoomPreset.UNDERWATER -> 11500.0 - depth * 2500.0
        }
        var biquadResonance = 0.707
        var biquadWet = when (room) {
            SpatialLiveRoomPreset.SLOWED_REVERB -> (depth * 0.60).coerceIn(0.0, 0.60)
            SpatialLiveRoomPreset.NIGHTCORE -> (depth * 0.18).coerceIn(0.0, 0.18)
            SpatialLiveRoomPreset.SMALL_CLUB,
            SpatialLiveRoomPreset.LIVE_HALL,
            SpatialLiveRoomPreset.OPEN_STAGE -> (0.20 + depth * 0.15).coerceIn(0.20, 0.35)
            SpatialLiveRoomPreset.UNDERWATER -> (0.22 + depth * 0.16).coerceIn(0.20, 0.40)
        }

        if (tone == SpatialLiveTonePreset.ACOUSTIC) {
            biquadFreqHz = 17500.0
            biquadResonance = 0.75
            biquadWet = 0.04
            reverbWet = (reverbWet * 1.08).coerceIn(0.0, maxReverbWet)
            damp = (balancedDamp * 0.45).coerceIn(0.05, 0.18)
        } else if (tone == SpatialLiveTonePreset.BASS_BOOST) {
            biquadFreqHz = (4800.0 - depth * 1200.0).coerceIn(3200.0, 4800.0)
            biquadResonance = 0.80
            biquadWet = (0.38 + depth * 0.14).coerceIn(0.35, 0.52)
            reverbWet = (reverbWet * 0.95).coerceIn(0.0, maxReverbWet)
            damp = (balancedDamp + 0.25).coerceIn(0.40, 0.72)
        }

        val freeverbPeakGain = if (isZeroFloorRoom) {
            1.0 + 0.15 * depth + 0.75 * reverbWet
        } else {
            1.15 + 0.75 * reverbWet
        }
        val gainDb = -20.0 * log10(freeverbPeakGain)

        val cut = biquadFreqHz.coerceIn(10.0, 16000.0)
        val bqW = biquadWet.coerceIn(0.0, 1.0).toFloat()
        val vGain = 10.0.pow(gainDb / 20.0).coerceIn(0.1, 1.0).toFloat()
        tgtVoiceGain = vGain
        tgtBassGain = vGain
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

    private fun updatePinnaCoefficients(freqHz: Double, q: Double, gainDb: Double) {
        if (abs(gainDb) < 0.05) {
            pb0 = 1f; pb1 = 0f; pb2 = 0f; pa1 = 0f; pa2 = 0f
            return
        }
        val safeFreq = clampCutoffHz(freqHz)
        val safeQ = q.coerceIn(0.4, 8.0)
        val safeGain = gainDb.coerceIn(-6.5, 6.5)
        val amp = 10.0.pow(safeGain / 40.0)
        val omega = TWO_PI * safeFreq / sampleRate.toDouble()
        val cosW = cos(omega)
        val sinW = sin(omega)
        val alpha = sinW / (2.0 * safeQ)
        val invA0 = 1.0 / (1.0 + alpha / amp)
        pb0 = ((1.0 + alpha * amp) * invA0).toFloat()
        pb1 = ((-2.0 * cosW) * invA0).toFloat()
        pb2 = ((1.0 - alpha * amp) * invA0).toFloat()
        pa1 = ((-2.0 * cosW) * invA0).toFloat()
        pa2 = ((1.0 - alpha / amp) * invA0).toFloat()
    }

    private fun stepLinear(current: Float, target: Float, maxDelta: Float): Float {
        val diff = target - current
        return when {
            diff > maxDelta -> current + maxDelta
            diff < -maxDelta -> current - maxDelta
            else -> target
        }
    }

    private fun softLimit(x: Float): Float {
        if (!x.isFinite()) return 0f
        val ax = abs(x)
        if (ax <= 0.94f) return x
        val excess = ax - 0.94f
        val limited = 0.94f + 0.06f * (excess / (0.06f + excess))
        return if (x >= 0f) limited else -limited
    }

    private fun flushDenormal(v: Float): Float =
        if (!v.isFinite() || abs(v) < 1e-20f) 0f else v
}
