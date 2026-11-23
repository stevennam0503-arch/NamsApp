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
    STUDIO_STAGE;

    companion object {
        fun fromWireName(raw: String?): SpatialPatternKind = when (raw) {
            "dome" -> DOME
            "figureEight" -> FIGURE_EIGHT
            "sway" -> SWAY
            "studioStage" -> STUDIO_STAGE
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
 * Zero-allocation Media3 [BaseAudioProcessor] implementing NamsApp's 8D orbital
 * spatialization and Live Space acoustic rooms (Biquad low-pass + Jezar's Freeverb).
 *
 * Design guarantees:
 * - Zero heap allocations in [queueInput].
 * - Lock-free config updates via [@Volatile] [SpatialConfigSnapshot].
 * - Bit-exact bulk ByteBuffer pass-through when OFF (~0% DSP CPU) while keeping
 *   the AudioTrack open so OFF <-> 8D <-> SPACE toggles execute in 0ms with a
 *   click-free 20ms parameter crossfade (and 300ms sweep for Underwater).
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
        private val ASIN_088 = asin(0.88)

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

    // Preallocated Jezar's Freeverb delay lines (allocated only in onConfigure when using Kotlin fallback).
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

    // Biquad Direct Form II Transposed state (L & R).
    private var b0: Float = 1f
    private var b1: Float = 0f
    private var b2: Float = 0f
    private var a1: Float = 0f
    private var a2: Float = 0f
    private var z1L: Float = 0f
    private var z2L: Float = 0f
    private var z1R: Float = 0f
    private var z2R: Float = 0f

    // Continuous sample-domain 8D phase and smoothed runtime DSP state.
    private var phaseRad: Double = 0.0
    private var spatialBlend: Float = 0f
    private var curPanL: Float = 1f
    private var curPanR: Float = 1f
    private var curVoiceGain: Float = 1f
    private var curBiquadWet: Float = 0f
    private var curReverbWet: Float = 0f
    private var curCutoffLogHz: Double = ln(16000.0)
    private var curResonance: Double = 0.707
    private var curRoomSize: Float = 0.5f
    private var curDamp: Float = 0.5f
    private var curWidth: Float = 1.0f

    private var prevActive: Boolean = false
    private var prevUnderwater: Boolean = false
    private var underwaterGlideRemainingFrames: Int = 0
    private var dspStateCleared: Boolean = true

    // Reusable scalar slots updated per control block (zero allocation!).
    private var tgtPanL: Float = 1f
    private var tgtPanR: Float = 1f
    private var tgtVoiceGain: Float = 1f
    private var tgtBiquadWet: Float = 0f
    private var tgtReverbWet: Float = 0f
    private var tgtCutoffHz: Double = 16000.0
    private var tgtResonance: Double = 0.707
    private var tgtRoomSize: Float = 0.5f
    private var tgtDamp: Float = 0.5f
    private var tgtWidth: Float = 1.0f
    private var effRotationSeconds: Double = 7.0

    fun updateConfig(config: SpatialConfigSnapshot) {
        pendingConfig = config
    }

    fun currentConfig(): SpatialConfigSnapshot = pendingConfig

    fun resetPhase() {
        phaseResetRequested = true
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
        underwaterGlideRemainingFrames = 0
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
            // Mono input -> stereo pass-through copy.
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
        if (targetActive && !prevActive) {
            // Entering active DSP from OFF: snap internal filter/pan targets immediately
            // so the 20ms master blend fades directly into the target timbre (except
            // Underwater, which sweeps smoothly from 16 kHz down over 300ms).
            evaluateTargets(cfg)
            curPanL = tgtPanL
            curPanR = tgtPanR
            curVoiceGain = tgtVoiceGain
            curReverbWet = tgtReverbWet
            curRoomSize = tgtRoomSize
            curDamp = tgtDamp
            curWidth = tgtWidth
            curResonance = tgtResonance
            if (nowUnderwater) {
                curCutoffLogHz = ln(min(16000.0, sampleRate * 0.45))
                curBiquadWet = 0f
                underwaterGlideRemainingFrames = (sampleRate * UNDERWATER_RAMP_SECONDS).roundToInt()
            } else {
                curCutoffLogHz = ln(clampCutoffHz(tgtCutoffHz))
                curBiquadWet = tgtBiquadWet
                underwaterGlideRemainingFrames = 0
            }
            updateBiquadCoefficients(exp(curCutoffLogHz), curResonance)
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
        val controlBlockSize = if (useCpp) CONTROL_BLOCK_FRAMES_CPP else CONTROL_BLOCK_FRAMES_KOTLIN
        val frameBytesOut = 2 * bytesPerSample

        var framesProcessed = 0
        while (framesProcessed < totalFrames) {
            val blockFrames = min(controlBlockSize, totalFrames - framesProcessed)

            if (targetActive) {
                evaluateTargets(cfg)
            }

            // Advance 8D phase accurately by sample count (compensated for playbackSpeed so
            // wall-clock orbit period remains equal to orbitSpeedSeconds).
            if (cfg.eightDEnabled) {
                val safeSpeed = cfg.playbackSpeed.coerceIn(0.5, 1.25)
                val period = max(1.0, effRotationSeconds)
                val deltaPhase = (TWO_PI * blockFrames.toDouble()) / (sampleRate.toDouble() * period * safeSpeed)
                phaseRad = (phaseRad + deltaPhase) % TWO_PI
                if (phaseRad < 0.0) phaseRad += TWO_PI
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
            val startBqWet = curBiquadWet
            val startRvWet = curReverbWet

            val endPanL = if (targetActive) curPanL + (tgtPanL - curPanL) * fastAlpha else curPanL
            val endPanR = if (targetActive) curPanR + (tgtPanR - curPanR) * fastAlpha else curPanR
            val endGain = if (targetActive) curVoiceGain + (tgtVoiceGain - curVoiceGain) * fastAlpha else curVoiceGain
            val rawEndBqWet = if (targetActive) curBiquadWet + (tgtBiquadWet - curBiquadWet) * biquadAlpha.toFloat() else curBiquadWet
            val rawEndRvWet = if (targetActive) curReverbWet + (tgtReverbWet - curReverbWet) * fastAlpha else curReverbWet
            val endBqWet = if (targetActive && tgtBiquadWet == 0f && rawEndBqWet < 1e-4f) 0f else rawEndBqWet
            val endRvWet = if (targetActive && tgtReverbWet == 0f && rawEndRvWet < 1e-4f) 0f else rawEndRvWet

            if (targetActive) {
                val targetLogHz = ln(clampCutoffHz(tgtCutoffHz))
                curCutoffLogHz += (targetLogHz - curCutoffLogHz) * biquadAlpha
                curResonance += (tgtResonance - curResonance) * fastAlpha
                curRoomSize += (tgtRoomSize - curRoomSize) * fastAlpha
                curDamp += (tgtDamp - curDamp) * fastAlpha
                curWidth += (tgtWidth - curWidth) * fastAlpha
            }

            updateBiquadCoefficients(exp(curCutoffLogHz), curResonance)

            val panLStep = (endPanL - startPanL) / blockFrames
            val panRStep = (endPanR - startPanR) / blockFrames
            val gainStep = (endGain - startGain) / blockFrames
            val bqWetStep = (endBqWet - startBqWet) / blockFrames
            val rvWetStep = (endRvWet - startRvWet) / blockFrames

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
                    b0 = b0,
                    b1 = b1,
                    b2 = b2,
                    a1 = a1,
                    a2 = a2,
                    startBlend = startBlend,
                    blendStep = blendStep,
                    startPanL = startPanL,
                    panLStep = panLStep,
                    startPanR = startPanR,
                    panRStep = panRStep,
                    startGain = startGain,
                    gainStep = gainStep,
                    startBqWet = startBqWet,
                    bqWetStep = bqWetStep,
                    startRvWet = startRvWet,
                    rvWetStep = rvWetStep,
                    roomSize = curRoomSize,
                    damp = curDamp,
                    width = curWidth,
                )
                inputBuffer.position(inPos + blockFrames * frameBytesIn)
                out.position(outPos + blockFrames * frameBytesOut)

                spatialBlend = endBlend
                curPanL = endPanL
                curPanR = endPanR
                curVoiceGain = endGain
                curBiquadWet = endBqWet
                curReverbWet = endRvWet
                framesProcessed += blockFrames
                continue
            }

            // Pure-Kotlin fallback loop (used in Windows JVM unit tests).
            // Freeverb block coefficients (matching Jezar's / SoLoud FreeverbFilter).
            val feedback = (curRoomSize * SCALE_ROOM + OFFSET_ROOM).coerceIn(0.0f, 0.985f)
            val damp1 = (curDamp * SCALE_DAMP).coerceIn(0.0f, 0.95f)
            val damp2 = 1.0f - damp1
            val wet1 = SCALE_WET * (curWidth * 0.5f + 0.5f)
            val wet2 = SCALE_WET * ((1.0f - curWidth) * 0.5f)

            var blend = startBlend
            var pL = startPanL
            var pR = startPanR
            var gain = startGain
            var bqWet = startBqWet
            var rvWet = startRvWet

            // Local references avoid field dereference inside the inner sample loop.
            val lb0 = b0
            val lb1 = b1
            val lb2 = b2
            val la1 = a1
            val la2 = a2
            var lz1L = z1L
            var lz2L = z2L
            var lz1R = z1R
            var lz2R = z2R
            val cBufL = combBufL
            val cBufR = combBufR
            val cIdxL = combIdxL
            val cIdxR = combIdxR
            val cStoreL = combStoreL
            val cStoreR = combStoreR
            val aBufL = apBufL
            val aBufR = apBufR
            val aIdxL = apIdxL
            val aIdxR = apIdxR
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

                // 1. Pan + headroom / distance gain.
                val xL = inL * pL * gain
                val xR = inR * pR * gain

                // 2. Biquad Low-Pass (Direct Form II Transposed) + biquadWet mix.
                val yL = lb0 * xL + lz1L
                lz1L = lb1 * xL - la1 * yL + lz2L
                lz2L = lb2 * xL - la2 * yL

                val yR = lb0 * xR + lz1R
                lz1R = lb1 * xR - la1 * yR + lz2R
                lz2R = lb2 * xR - la2 * yR

                val afterBqL = xL + (yL - xL) * bqWet
                val afterBqR = xR + (yR - xR) * bqWet

                // 3. Jezar's Freeverb (8 parallel LP-comb + 4 series allpass per channel).
                val procL: Float
                val procR: Float
                if (runFreeverb) {
                    val revIn = (afterBqL + afterBqR) * FIXED_GAIN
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

                    procL = afterBqL + (revOutL - afterBqL) * rvWet
                    procR = afterBqR + (revOutR - afterBqR) * rvWet
                } else {
                    procL = afterBqL
                    procR = afterBqR
                }

                // 4. Master dry/wet blend + transparent soft limiter.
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
                bqWet += bqWetStep
                rvWet += rvWetStep
                f++
            }

            // Store updated states & flush subnormals at control-block boundary.
            z1L = flushDenormal(lz1L)
            z2L = flushDenormal(lz2L)
            z1R = flushDenormal(lz1R)
            z2R = flushDenormal(lz2R)
            var c = 0
            while (c < NUM_COMBS) {
                cStoreL[c] = flushDenormal(cStoreL[c])
                cStoreR[c] = flushDenormal(cStoreR[c])
                c++
            }

            spatialBlend = endBlend
            curPanL = endPanL
            curPanR = endPanR
            curVoiceGain = endGain
            curBiquadWet = endBqWet
            curReverbWet = endRvWet

            framesProcessed += blockFrames
        }

        out.flip()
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
        z1L = 0f
        z2L = 0f
        z1R = 0f
        z2R = 0f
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
        underwaterGlideRemainingFrames = 0
        if (!active) {
            spatialBlend = 0f
            curPanL = 1f
            curPanR = 1f
            curVoiceGain = 1f
            curBiquadWet = 0f
            curReverbWet = 0f
            curCutoffLogHz = ln(clampCutoffHz(16000.0))
            curResonance = 0.707
            updateBiquadCoefficients(exp(curCutoffLogHz), curResonance)
            return
        }
        evaluateTargets(cfg)
        spatialBlend = 1f
        curPanL = tgtPanL
        curPanR = tgtPanR
        curVoiceGain = tgtVoiceGain
        curBiquadWet = tgtBiquadWet
        curReverbWet = tgtReverbWet
        curCutoffLogHz = ln(clampCutoffHz(tgtCutoffHz))
        curResonance = tgtResonance
        curRoomSize = tgtRoomSize
        curDamp = tgtDamp
        curWidth = tgtWidth
        updateBiquadCoefficients(exp(curCutoffLogHz), curResonance)
    }

    private fun evaluateTargets(cfg: SpatialConfigSnapshot) {
        if (cfg.liveSpaceEnabled) {
            evaluateLiveSpaceTargets(cfg)
        } else if (cfg.eightDEnabled) {
            evaluateEightDTargets(cfg)
        }
    }

    private fun evaluateEightDTargets(cfg: SpatialConfigSnapshot) {
        val profile = cfg.outputProfile
        val pattern = cfg.spatialPattern
        val isTws = profile == SpatialOutputProfile.TWS

        // Base preset values matching SpatialPresetCatalog in lib/domain/spatial_audio.dart.
        val baseRot: Double
        val basePanWidth: Double
        val baseDepth: Double
        val baseWarmthDb: Double
        val baseReverbWet: Double
        val baseCutoffHz: Double
        val baseHeadroomDb: Double
        val oppositeFloor: Double
        when (profile) {
            SpatialOutputProfile.AUTO, SpatialOutputProfile.HEADPHONES -> {
                baseRot = 7.0; basePanWidth = 0.9; baseDepth = 0.74; baseWarmthDb = 0.0
                baseReverbWet = 0.15; baseCutoffHz = 9000.0; baseHeadroomDb = 0.0; oppositeFloor = 0.25
            }
            SpatialOutputProfile.CAR -> {
                baseRot = 24.0; basePanWidth = 0.28; baseDepth = 0.38; baseWarmthDb = 1.2
                baseReverbWet = 0.03; baseCutoffHz = 16500.0; baseHeadroomDb = -1.5; oppositeFloor = 0.45
            }
            SpatialOutputProfile.SPEAKER -> {
                baseRot = 16.0; basePanWidth = 0.6; baseDepth = 0.34; baseWarmthDb = 0.8
                baseReverbWet = 0.08; baseCutoffHz = 11800.0; baseHeadroomDb = -0.5; oppositeFloor = 0.25
            }
            SpatialOutputProfile.TWS -> {
                baseRot = 7.0; basePanWidth = 0.78; baseDepth = 0.38; baseWarmthDb = 0.0
                baseReverbWet = 0.025; baseCutoffHz = 18000.0; baseHeadroomDb = -1.5; oppositeFloor = 0.34
            }
        }

        // Pattern modifiers matching SpatialPresetCatalog.forProfile.
        val maxPatternReverb = if (isTws) 0.045 else 0.5
        val patRot: Double
        val patPanWidth: Double
        val patDepth: Double
        val patReverbWet: Double
        val patCutoffHz: Double
        when (pattern) {
            SpatialPatternKind.ORBIT -> {
                patRot = baseRot
                patPanWidth = basePanWidth
                patDepth = baseDepth
                patReverbWet = baseReverbWet
                patCutoffHz = baseCutoffHz
            }
            SpatialPatternKind.DOME -> {
                patRot = baseRot
                patPanWidth = (basePanWidth * 0.72).coerceIn(0.0, 1.0)
                patDepth = (baseDepth + 0.2).coerceIn(0.0, 1.0)
                patReverbWet = (baseReverbWet + 0.04).coerceIn(0.0, maxPatternReverb)
                patCutoffHz = (baseCutoffHz * 0.85).coerceIn(500.0, 18000.0)
            }
            SpatialPatternKind.FIGURE_EIGHT -> {
                patRot = baseRot * 0.85
                patPanWidth = (basePanWidth * 1.18).coerceIn(0.0, 1.0)
                patDepth = (baseDepth + 0.14).coerceIn(0.0, 1.0)
                patReverbWet = (baseReverbWet + 0.02).coerceIn(0.0, maxPatternReverb)
                patCutoffHz = (baseCutoffHz * 0.9).coerceIn(500.0, 18000.0)
            }
            SpatialPatternKind.SWAY -> {
                patRot = baseRot
                patPanWidth = (basePanWidth * 0.68).coerceIn(0.0, 1.0)
                patDepth = (baseDepth + 0.12).coerceIn(0.0, 1.0)
                patReverbWet = (baseReverbWet + 0.06).coerceIn(0.0, maxPatternReverb)
                patCutoffHz = (baseCutoffHz * 0.8).coerceIn(500.0, 18000.0)
            }
            SpatialPatternKind.STUDIO_STAGE -> {
                patRot = baseRot * 1.05
                patPanWidth = (basePanWidth * 0.85).coerceIn(0.0, 1.0)
                patDepth = (baseDepth * 0.75).coerceIn(0.0, 1.0)
                patReverbWet = (baseReverbWet * 0.8).coerceIn(0.0, maxPatternReverb)
                patCutoffHz = (baseCutoffHz * 0.98).coerceIn(500.0, 18000.0)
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

        // Spatial coordinates matching spatialCoordinatesFor(pattern, phase).
        val p = phaseRad
        val lateral = asin(0.88 * sin(p)) / ASIN_088
        val frontBackRaw = when (pattern) {
            SpatialPatternKind.ORBIT -> cos(p)
            SpatialPatternKind.DOME -> cos(p) * 0.9
            SpatialPatternKind.FIGURE_EIGHT -> sin(p * 2.0)
            SpatialPatternKind.SWAY -> 0.25 + 0.75 * cos(p)
            SpatialPatternKind.STUDIO_STAGE -> 0.45 + 0.55 * cos(p)
        }
        val centerArch = (1.0 - lateral * lateral).coerceIn(0.0, 1.0)
        val elevation = when (pattern) {
            SpatialPatternKind.DOME -> (0.25 + 0.75 * centerArch).coerceIn(0.0, 1.0)
            SpatialPatternKind.ORBIT ->
                (0.15 + 0.55 * centerArch * (0.6 + 0.4 * frontBackRaw.coerceIn(0.0, 1.0))).coerceIn(0.0, 1.0)
            SpatialPatternKind.SWAY -> (0.2 + 0.65 * centerArch).coerceIn(0.0, 1.0)
            SpatialPatternKind.FIGURE_EIGHT -> (0.15 + 0.5 * centerArch).coerceIn(0.0, 1.0)
            SpatialPatternKind.STUDIO_STAGE -> (0.2 + 0.5 * centerArch).coerceIn(0.0, 1.0)
        }
        val x = when (pattern) {
            SpatialPatternKind.ORBIT -> lateral
            SpatialPatternKind.DOME -> lateral * 0.92
            SpatialPatternKind.FIGURE_EIGHT -> lateral
            SpatialPatternKind.SWAY -> lateral * 0.85
            SpatialPatternKind.STUDIO_STAGE -> lateral * 0.78
        }.coerceIn(-1.0, 1.0)
        val frontBack = frontBackRaw.coerceIn(-1.0, 1.0)
        val rearness = ((1.0 - frontBackRaw) * 0.5).coerceIn(0.0, 1.0)

        // Constant-power pan matching constantPowerPan().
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
        val theta = ((normalizedPan + 1.0) * 0.5) * HALF_PI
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

        // Low-pass, biquadWet, reverbWet, roomSize, gain matching applyEightDVoice().
        val depth = cfg.spatialDepth.coerceIn(0.0, 1.0)
        val highFreqCeiling = if (isTws ||
            profile == SpatialOutputProfile.HEADPHONES ||
            profile == SpatialOutputProfile.AUTO
        ) 18000.0 else 16500.0
        val rearCutoff = when {
            isTws -> 7800.0 + depth * 1200.0
            profile == SpatialOutputProfile.CAR -> (patCutoffHz * (1.0 - depth * 0.25)).coerceIn(11500.0, 15500.0)
            profile == SpatialOutputProfile.HEADPHONES || profile == SpatialOutputProfile.AUTO ->
                (patCutoffHz * (1.0 - depth * 0.42)).coerceIn(5500.0, 7200.0)
            else -> (patCutoffHz * (1.0 - depth * 0.42)).coerceIn(7800.0, 10500.0)
        }
        val lowPass = (
            highFreqCeiling -
                (highFreqCeiling - rearCutoff) * rearness +
                1000.0 * elevation * (1.0 - rearness)
            ).coerceIn(500.0, highFreqCeiling).coerceIn(10.0, 16000.0)

        val archX = (1.0 - x * x).coerceIn(0.0, 1.0)
        val reverbWet = (
            patReverbWet * (0.35 * (1.0 - rearness) + (0.9 + depth * 0.8) * rearness) +
                0.05 * elevation +
                0.06 * archX +
                0.08 * rearness
            ).coerceIn(0.0, if (isTws) 0.14 else 0.45)

        val biquadWet = (0.2 + 0.75 * rearness + 0.05 * depth).coerceIn(0.15, 1.0)
        val roomSize = (patDepth * 0.7 + 0.2 + 0.05 * elevation).coerceIn(0.0, 1.0)
        val damp = if (isTws) 0.75 else 0.5

        val warmthGain = 10.0.pow((cfg.warmthDb + baseWarmthDb) / 20.0).coerceIn(0.7, 1.4)
        val headroomGain = 10.0.pow(baseHeadroomDb / 20.0).coerceIn(0.1, 1.0)
        val distanceGain = 1.0 + (0.06 * frontBack * depth) - (0.04 * elevation)
        val voiceGain = (warmthGain * headroomGain * distanceGain).coerceIn(0.0, 1.0)

        tgtPanL = panLeft.toFloat()
        tgtPanR = panRight.toFloat()
        tgtVoiceGain = voiceGain.toFloat()
        tgtCutoffHz = lowPass
        tgtResonance = 0.65
        tgtBiquadWet = biquadWet.toFloat()
        tgtReverbWet = reverbWet.toFloat()
        tgtRoomSize = roomSize.toFloat()
        tgtDamp = damp.toFloat()
        tgtWidth = 1.0f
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

        if (room == SpatialLiveRoomPreset.UNDERWATER) {
            val reverbWet = 0.08 + depth * 0.12
            val freeverbPeakGain = 1.15 + 0.75 * reverbWet
            val gainDb = -20.0 * log10(freeverbPeakGain)
            tgtVoiceGain = 10.0.pow(gainDb / 20.0).coerceIn(0.1, 1.0).toFloat()
            tgtReverbWet = reverbWet.coerceIn(0.0, 1.0).toFloat()
            tgtRoomSize = (0.42 + depth * 0.15).coerceIn(0.0, 1.0).toFloat()
            tgtDamp = (0.9 - depth * 0.1).coerceIn(0.0, 1.0).toFloat()
            tgtWidth = (0.55 + width * 0.45).coerceIn(0.55, 1.0).toFloat()
            tgtCutoffHz = (900.0 * (350.0 / 900.0).pow(depth)).coerceIn(10.0, 16000.0)
            tgtBiquadWet = (0.95 + depth * 0.05).coerceIn(0.0, 1.0).toFloat()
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

        tgtVoiceGain = 10.0.pow(gainDb / 20.0).coerceIn(0.1, 1.0).toFloat()
        tgtReverbWet = reverbWet.coerceIn(0.0, 1.0).toFloat()
        tgtRoomSize = roomSize.toFloat()
        tgtDamp = damp.toFloat()
        tgtWidth = stereoWidth.toFloat()
        tgtCutoffHz = biquadFreqHz.coerceIn(10.0, 16000.0)
        tgtBiquadWet = biquadWet.coerceIn(0.0, 1.0).toFloat()
        tgtResonance = biquadResonance.coerceIn(0.1, 20.0)
    }

    private fun clampCutoffHz(freqHz: Double): Double {
        val nyquistGuard = max(200.0, sampleRate * 0.45)
        return freqHz.coerceIn(20.0, min(16000.0, nyquistGuard))
    }

    private fun updateBiquadCoefficients(cutoffHz: Double, resonance: Double) {
        val safeFreq = clampCutoffHz(cutoffHz)
        val safeQ = resonance.coerceIn(0.1, 20.0)
        val omega = TWO_PI * safeFreq / sampleRate.toDouble()
        val cosW = cos(omega)
        val sinW = sin(omega)
        val alpha = sinW / (2.0 * safeQ)
        val a0 = 1.0 + alpha
        val invA0 = 1.0 / a0
        val oneMinusCos = 1.0 - cosW
        b0 = (oneMinusCos * 0.5 * invA0).toFloat()
        b1 = (oneMinusCos * invA0).toFloat()
        b2 = b0
        a1 = (-2.0 * cosW * invA0).toFloat()
        a2 = ((1.0 - alpha) * invA0).toFloat()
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
        if (ax <= 0.95f) return x
        val excess = ax - 0.95f
        val limited = 0.95f + 0.05f * (excess / (0.05f + excess))
        return if (x >= 0f) limited else -limited
    }

    private fun flushDenormal(v: Float): Float =
        if (!v.isFinite() || abs(v) < 1e-20f) 0f else v
}
