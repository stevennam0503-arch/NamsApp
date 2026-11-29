package com.example.eight_d_pulse_player

import java.nio.ByteBuffer

/**
 * JNI bridge to the IEEE-safe -O3 C++17 DSP kernel (libnams_spatial_dsp.so) featuring
 * hardware ARM64/ARMv7 Flush-To-Zero, Modulated 8x8 Hadamard FDN Reverb, Real-Room
 * Early Reflections, and Hollow Twin v3 Vocal-Purity Harmonizer.
 *
 * Gracefully reports [isAvailable] = false on desktop JVM unit tests so
 * [SpatialAudioProcessor] falls back to its equivalent 1:1 pure-Kotlin loop.
 */
object NativeSpatialDsp {
    const val MODE_LIVE_SPACE = 0
    const val MODE_BINAURAL_8D = 1
    const val MODE_HYPER_3D = 2
    const val MODE_FSZ_DIRECTOR = 3

    val isAvailable: Boolean = try {
        System.loadLibrary("nams_spatial_dsp")
        true
    } catch (_: Throwable) {
        false
    }

    external fun nativeCreate(): Long
    external fun nativeConfigure(handle: Long, sampleRate: Int)
    external fun nativeClear(handle: Long)
    external fun nativeDestroy(handle: Long)
    external fun nativeProcessBlock(
        handle: Long,
        inputBuffer: ByteBuffer,
        inputOffsetBytes: Int,
        outputBuffer: ByteBuffer,
        outputOffsetBytes: Int,
        frames: Int,
        isFloatPcm: Boolean,
        isMono: Boolean,
        dspMode: Int,
        b0L: Float,
        b1L: Float,
        b2L: Float,
        a1L: Float,
        a2L: Float,
        b0R: Float,
        b1R: Float,
        b2R: Float,
        a1R: Float,
        a2R: Float,
        p1b0: Float,
        p1b1: Float,
        p1b2: Float,
        p1a1: Float,
        p1a2: Float,
        p2b0: Float,
        p2b1: Float,
        p2b2: Float,
        p2a1: Float,
        p2a2: Float,
        startBlend: Float,
        blendStep: Float,
        startPanL: Float,
        panLStep: Float,
        startPanR: Float,
        panRStep: Float,
        startGain: Float,
        gainStep: Float,
        startBassGain: Float,
        bassGainStep: Float,
        startBqWetL: Float,
        bqWetLStep: Float,
        startBqWetR: Float,
        bqWetRStep: Float,
        startRvWet: Float,
        rvWetStep: Float,
        startSideScale: Float,
        sideScaleStep: Float,
        startItdL: Float,
        itdLStep: Float,
        startItdR: Float,
        itdRStep: Float,
        startErWet: Float,
        erWetStep: Float,
        roomSize: Float,
        damp: Float,
        width: Float,
    )

    external fun nativeProcessFszBlock(
        handle: Long,
        inputBuffer: ByteBuffer,
        inputOffsetBytes: Int,
        outputBuffer: ByteBuffer,
        outputOffsetBytes: Int,
        frames: Int,
        isFloatPcm: Boolean,
        isMono: Boolean,
        b0L: Float,
        b1L: Float,
        b2L: Float,
        a1L: Float,
        a2L: Float,
        b0R: Float,
        b1R: Float,
        b2R: Float,
        a1R: Float,
        a2R: Float,
        p1b0: Float,
        p1b1: Float,
        p1b2: Float,
        p1a1: Float,
        p1a2: Float,
        p2b0: Float,
        p2b1: Float,
        p2b2: Float,
        p2a1: Float,
        p2a2: Float,
        startBlend: Float,
        blendStep: Float,
        startPanL: Float,
        panLStep: Float,
        startPanR: Float,
        panRStep: Float,
        startGain: Float,
        gainStep: Float,
        startBassGain: Float,
        bassGainStep: Float,
        startBqWetL: Float,
        bqWetLStep: Float,
        startBqWetR: Float,
        bqWetRStep: Float,
        startRvWet: Float,
        rvWetStep: Float,
        startSideScale: Float,
        sideScaleStep: Float,
        startItdL: Float,
        itdLStep: Float,
        startItdR: Float,
        itdRStep: Float,
        startErWet: Float,
        erWetStep: Float,
        startGhostMix: Float,
        ghostMixStep: Float,
        startAbyssMix: Float,
        abyssMixStep: Float,
        startDopplerMix: Float,
        dopplerMixStep: Float,
        startShardMix: Float,
        shardMixStep: Float,
        startHaloMix: Float,
        haloMixStep: Float,
        orbitPhaseRad: Float,
        orbitPhaseStep: Float,
        roomSize: Float,
        damp: Float,
        width: Float,
        runHollowTracker: Boolean,
        telemetryOut: FloatArray,
    )
}
