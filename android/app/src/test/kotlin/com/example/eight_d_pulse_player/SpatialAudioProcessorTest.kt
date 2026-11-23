package com.example.eight_d_pulse_player

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

class SpatialAudioProcessorTest {

    private fun makeSinePcm16(
        frames: Int,
        sampleRate: Int = 48000,
        freqHz: Double = 440.0,
        amplitude: Double = 0.5,
        channels: Int = 2,
    ): ByteBuffer {
        val buf = ByteBuffer.allocateDirect(frames * channels * 2).order(ByteOrder.nativeOrder())
        for (i in 0 until frames) {
            val s = (sin(2.0 * PI * freqHz * i / sampleRate) * amplitude * 32767.0)
                .roundToInt()
                .coerceIn(-32768, 32767)
                .toShort()
            buf.putShort(s)
            if (channels == 2) buf.putShort(s)
        }
        buf.flip()
        return buf
    }

    private fun makeSineFloat(
        frames: Int,
        sampleRate: Int = 48000,
        freqHz: Double = 440.0,
        amplitude: Float = 0.5f,
    ): ByteBuffer {
        val buf = ByteBuffer.allocateDirect(frames * 2 * 4).order(ByteOrder.nativeOrder())
        for (i in 0 until frames) {
            val s = (sin(2.0 * PI * freqHz * i / sampleRate) * amplitude).toFloat()
            buf.putFloat(s)
            buf.putFloat(s)
        }
        buf.flip()
        return buf
    }

    private fun readPcm16ToFloatStereo(buf: ByteBuffer): FloatArray {
        val count = buf.remaining() / 2
        val out = FloatArray(count)
        for (i in 0 until count) {
            out[i] = buf.short / 32768.0f
        }
        return out
    }

    private fun readFloatStereo(buf: ByteBuffer): FloatArray {
        val count = buf.remaining() / 4
        val out = FloatArray(count)
        for (i in 0 until count) {
            out[i] = buf.float
        }
        return out
    }

    @Test
    fun offModeIsBitExactPassThrough() {
        val processor = SpatialAudioProcessor()
        val format = AudioProcessor.AudioFormat(48000, 2, C.ENCODING_PCM_16BIT)
        val outFormat = processor.configure(format)
        assertEquals(format, outFormat)
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)

        val input = makeSinePcm16(2048)
        val expectedBytes = ByteArray(input.remaining())
        input.mark()
        input.get(expectedBytes)
        input.reset()

        processor.queueInput(input)
        val output = processor.output
        assertEquals(expectedBytes.size, output.remaining())
        val actualBytes = ByteArray(output.remaining())
        output.get(actualBytes)

        assertTrue(
            "OFF pass-through must be bit-exact with input PCM",
            expectedBytes.contentEquals(actualBytes),
        )
    }

    @Test
    fun eightDAllPatternsAndProfilesProduceBoundedPannedStereoWithoutNaN() {
        val processor = SpatialAudioProcessor()
        processor.configure(AudioProcessor.AudioFormat(48000, 2, C.ENCODING_PCM_16BIT))

        for (profile in SpatialOutputProfile.entries) {
            for (pattern in SpatialPatternKind.entries) {
                processor.updateConfig(
                    SpatialConfigSnapshot(
                        eightDEnabled = true,
                        outputProfile = profile,
                        spatialPattern = pattern,
                        orbitSpeedSeconds = 4,
                        spatialDepth = 0.8,
                        panWidth = 0.85,
                    ),
                )
                processor.flush(AudioProcessor.StreamMetadata.DEFAULT)

                // Process 1.5 seconds of 440 Hz tone in realistic 1024-frame chunks
                // so the orbit sweeps across left and right ears.
                var maxAbs = 0f
                var maxPanDiff = 0f
                var chunkIndex = 0
                while (chunkIndex < 70) {
                    val input = makeSinePcm16(1024, freqHz = 440.0, amplitude = 0.65)
                    processor.queueInput(input)
                    val samples = readPcm16ToFloatStereo(processor.output)
                    assertEquals(2048, samples.size)
                    var energyL = 0.0
                    var energyR = 0.0
                    var i = 0
                    while (i < samples.size) {
                        val l = samples[i]
                        val r = samples[i + 1]
                        assertFalse("NaN detected for $profile/$pattern", l.isNaN() || r.isNaN())
                        assertFalse("Inf detected for $profile/$pattern", l.isInfinite() || r.isInfinite())
                        maxAbs = max(maxAbs, max(abs(l), abs(r)))
                        energyL += l * l
                        energyR += r * r
                        i += 2
                    }
                    val rmsL = sqrt(energyL / 1024.0).toFloat()
                    val rmsR = sqrt(energyR / 1024.0).toFloat()
                    maxPanDiff = max(maxPanDiff, abs(rmsL - rmsR))
                    chunkIndex++
                }
                assertTrue("Peak must stay <= 1.0 for $profile/$pattern (was $maxAbs)", maxAbs <= 1.0f)
                assertTrue("8D must create measurable L/R stereo orbit for $profile/$pattern (diff=$maxPanDiff)", maxPanDiff > 0.03f)
            }
        }
    }

    @Test
    fun liveSpaceAllRoomsAndTonesStayBoundedAndUnderwaterAttenuatesHighs() {
        val processor = SpatialAudioProcessor()
        processor.configure(AudioProcessor.AudioFormat(48000, 2, C.ENCODING_PCM_FLOAT))

        for (room in SpatialLiveRoomPreset.entries) {
            for (tone in SpatialLiveTonePreset.entries) {
                processor.updateConfig(
                    SpatialConfigSnapshot(
                        liveSpaceEnabled = true,
                        outputProfile = SpatialOutputProfile.HEADPHONES,
                        liveSpacePreset = room,
                        liveSpaceTone = tone,
                        liveSpaceWidth = 0.51,
                        liveSpaceDepth = 0.53,
                    ),
                )
                processor.flush(AudioProcessor.StreamMetadata.DEFAULT)

                val input = makeSineFloat(4096, freqHz = 800.0, amplitude = 0.8f)
                processor.queueInput(input)
                val samples = readFloatStereo(processor.output)
                assertEquals(8192, samples.size)
                var maxAbs = 0f
                for (s in samples) {
                    assertFalse("NaN in $room/$tone", s.isNaN())
                    assertFalse("Inf in $room/$tone", s.isInfinite())
                    maxAbs = max(maxAbs, abs(s))
                }
                assertTrue("Soft limiter must cap $room/$tone <= 1.0 (was $maxAbs)", maxAbs <= 1.0f)
            }
        }

        // Verify Underwater significantly attenuates 6 kHz high-frequency energy vs Live Hall.
        fun measureHighFreqRms(room: SpatialLiveRoomPreset): Double {
            processor.updateConfig(
                SpatialConfigSnapshot(
                    liveSpaceEnabled = true,
                    liveSpacePreset = room,
                    liveSpaceDepth = 0.8,
                ),
            )
            processor.flush(AudioProcessor.StreamMetadata.DEFAULT)
            processor.queueInput(makeSineFloat(4096, freqHz = 6000.0, amplitude = 0.6f))
            val samples = readFloatStereo(processor.output)
            var sumSq = 0.0
            for (s in samples) sumSq += s * s
            return sqrt(sumSq / samples.size)
        }

        val hallRms = measureHighFreqRms(SpatialLiveRoomPreset.LIVE_HALL)
        val underwaterRms = measureHighFreqRms(SpatialLiveRoomPreset.UNDERWATER)
        assertTrue(
            "Underwater must heavily attenuate 6kHz vs LiveHall (underwater=$underwaterRms, hall=$hallRms)",
            underwaterRms < hallRms * 0.25,
        )
    }

    @Test
    fun liveModeTransitionsBetweenOffEightDAndSpaceHaveNoClickOrSpike() {
        val processor = SpatialAudioProcessor()
        processor.configure(AudioProcessor.AudioFormat(48000, 2, C.ENCODING_PCM_FLOAT))
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)

        val configs = listOf(
            SpatialConfigSnapshot.OFF,
            SpatialConfigSnapshot(eightDEnabled = true, spatialDepth = 1.0),
            SpatialConfigSnapshot(liveSpaceEnabled = true, liveSpacePreset = SpatialLiveRoomPreset.LIVE_HALL),
            SpatialConfigSnapshot(
                liveSpaceEnabled = true,
                liveSpacePreset = SpatialLiveRoomPreset.UNDERWATER,
                smoothBiquadTransition = true,
            ),
            SpatialConfigSnapshot.OFF,
        )

        var sampleCursor = 0
        var prevL = 0f
        var prevR = 0f
        var maxDelta = 0f
        val freq = 300.0
        val amp = 0.4f

        for (cfg in configs) {
            processor.updateConfig(cfg)
            // Run 50ms of continuous phase-locked 300 Hz sine across each transition.
            val chunk = ByteBuffer.allocateDirect(2400 * 2 * 4).order(ByteOrder.nativeOrder())
            for (i in 0 until 2400) {
                val s = (sin(2.0 * PI * freq * (sampleCursor + i) / 48000.0) * amp).toFloat()
                chunk.putFloat(s)
                chunk.putFloat(s)
            }
            chunk.flip()
            sampleCursor += 2400

            processor.queueInput(chunk)
            val samples = readFloatStereo(processor.output)
            var i = 0
            while (i < samples.size) {
                val l = samples[i]
                val r = samples[i + 1]
                if (sampleCursor > 2400 || i > 0) {
                    maxDelta = max(maxDelta, max(abs(l - prevL), abs(r - prevR)))
                }
                prevL = l
                prevR = r
                i += 2
            }
        }

        // For a 300 Hz wave at 48 kHz (amp 0.4), natural sample-to-sample delta is ~0.016;
        // a hard click/pop on mode switch would produce delta > 0.25.
        assertTrue(
            "Live OFF <-> 8D <-> SPACE transitions must remain click-free (maxDelta=$maxDelta)",
            maxDelta < 0.12f,
        )
    }

    @Test
    fun monoInputUpmixesToStereoCleanly() {
        val processor = SpatialAudioProcessor()
        val outFormat = processor.configure(AudioProcessor.AudioFormat(44100, 1, C.ENCODING_PCM_16BIT))
        assertEquals(2, outFormat.channelCount)
        processor.updateConfig(SpatialConfigSnapshot(eightDEnabled = true))
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)

        val mono = makeSinePcm16(1024, sampleRate = 44100, channels = 1)
        processor.queueInput(mono)
        val stereo = readPcm16ToFloatStereo(processor.output)
        assertEquals(2048, stereo.size)
        for (s in stereo) {
            assertFalse(s.isNaN() || s.isInfinite())
            assertTrue(abs(s) <= 1.0f)
        }
    }

    @Test
    fun slowedReverbAndNightcoreAtZeroDepthWidthAreTransparentDry() {
        val processor = SpatialAudioProcessor()
        processor.configure(AudioProcessor.AudioFormat(48000, 2, C.ENCODING_PCM_FLOAT))

        for (room in listOf(SpatialLiveRoomPreset.SLOWED_REVERB, SpatialLiveRoomPreset.NIGHTCORE)) {
            processor.updateConfig(
                SpatialConfigSnapshot(
                    liveSpaceEnabled = true,
                    outputProfile = SpatialOutputProfile.HEADPHONES,
                    liveSpacePreset = room,
                    liveSpaceTone = SpatialLiveTonePreset.BALANCED,
                    liveSpaceWidth = 0.0,
                    liveSpaceDepth = 0.0,
                ),
            )
            processor.flush(AudioProcessor.StreamMetadata.DEFAULT)

            val input = makeSineFloat(2048, freqHz = 4000.0, amplitude = 0.5f)
            val expected = FloatArray(4096)
            input.mark()
            for (i in expected.indices) expected[i] = input.float
            input.reset()

            processor.queueInput(input)
            val actual = readFloatStereo(processor.output)
            assertEquals(expected.size, actual.size)

            var maxDiff = 0f
            for (i in expected.indices) {
                maxDiff = max(maxDiff, abs(expected[i] - actual[i]))
            }
            assertTrue(
                "$room at depth=0,width=0 must pass dry audio transparently (maxDiff=$maxDiff)",
                maxDiff < 1e-5f,
            )

            // Verify zero reverb tail when feeding silence right after the burst.
            val silence = ByteBuffer.allocateDirect(2048 * 2 * 4).order(ByteOrder.nativeOrder())
            silence.limit(silence.capacity())
            processor.queueInput(silence)
            val tail = readFloatStereo(processor.output)
            var maxTail = 0f
            for (s in tail) maxTail = max(maxTail, abs(s))
            assertTrue(
                "$room at depth=0,width=0 must have zero reverb tail (maxTail=$maxTail)",
                maxTail < 1e-6f,
            )
        }
    }

    @Test
    fun equalPowerCrossfadeCurvePreservesConstantPowerAndDualProcessorsStayIsolated() {
        val (out0, in0) = equalPowerCrossfadeGains(0.0)
        assertEquals(1.0f, out0, 1e-5f)
        assertEquals(0.0f, in0, 1e-5f)

        for (step in 0..10) {
            val t = step / 10.0
            val (outG, inG) = equalPowerCrossfadeGains(t)
            val powerSum = outG * outG + inG * inG
            assertEquals("Equal-power sum must equal 1.0 at t=$t", 1.0f, powerSum, 1e-4f)
        }

        val (outEarly, inEarly) = equalPowerCrossfadeGains(0.5, outgoingEndedEarly = true)
        assertEquals(0.0f, outEarly, 1e-6f)
        assertTrue("Incoming gain must continue ramping when outgoing ends early", inEarly > 0.7f)

        // Two independent processors (simulating Deck A = OFF and Deck B = Underwater)
        // must process concurrently without contaminating each other's state.
        val deckA = SpatialAudioProcessor()
        val deckB = SpatialAudioProcessor()
        val fmt = AudioProcessor.AudioFormat(48000, 2, C.ENCODING_PCM_FLOAT)
        deckA.configure(fmt)
        deckB.configure(fmt)
        deckA.updateConfig(SpatialConfigSnapshot.OFF)
        deckB.updateConfig(
            SpatialConfigSnapshot(
                liveSpaceEnabled = true,
                liveSpacePreset = SpatialLiveRoomPreset.UNDERWATER,
                liveSpaceDepth = 0.85,
            ),
        )
        deckA.flush(AudioProcessor.StreamMetadata.DEFAULT)
        deckB.flush(AudioProcessor.StreamMetadata.DEFAULT)

        val inA = makeSineFloat(2048, freqHz = 6000.0, amplitude = 0.5f)
        val inB = makeSineFloat(2048, freqHz = 6000.0, amplitude = 0.5f)
        deckA.queueInput(inA)
        deckB.queueInput(inB)
        val outA = readFloatStereo(deckA.output)
        val outB = readFloatStereo(deckB.output)

        var sumSqA = 0.0
        var sumSqB = 0.0
        for (s in outA) sumSqA += s * s
        for (s in outB) sumSqB += s * s
        val rmsA = sqrt(sumSqA / outA.size)
        val rmsB = sqrt(sumSqB / outB.size)

        assertTrue("Deck A (OFF) must remain bright at 6kHz (rmsA=$rmsA)", rmsA > 0.30)
        assertTrue("Deck B (Underwater) must attenuate 6kHz independently (rmsB=$rmsB)", rmsB < rmsA * 0.25)
    }
}
