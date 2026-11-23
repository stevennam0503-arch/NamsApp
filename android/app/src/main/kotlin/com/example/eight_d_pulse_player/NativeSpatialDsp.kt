package com.example.eight_d_pulse_player

import java.nio.ByteBuffer

/**
 * JNI bridge to the -O3 -ffast-math C++17 DSP kernel (libnams_spatial_dsp.so).
 *
 * Gracefully reports [isAvailable] = false on desktop JVM unit tests so
 * [SpatialAudioProcessor] falls back to its equivalent pure-Kotlin loop.
 */
object NativeSpatialDsp {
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
        b0: Float,
        b1: Float,
        b2: Float,
        a1: Float,
        a2: Float,
        startBlend: Float,
        blendStep: Float,
        startPanL: Float,
        panLStep: Float,
        startPanR: Float,
        panRStep: Float,
        startGain: Float,
        gainStep: Float,
        startBqWet: Float,
        bqWetStep: Float,
        startRvWet: Float,
        rvWetStep: Float,
        roomSize: Float,
        damp: Float,
        width: Float,
    )
}
