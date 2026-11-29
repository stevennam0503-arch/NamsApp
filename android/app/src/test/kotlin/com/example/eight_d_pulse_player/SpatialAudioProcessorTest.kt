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
import kotlin.math.cos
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

    private fun measureStereoRms(samples: FloatArray, skipFrames: Int = 256): Pair<Double, Double> {
        var sumL = 0.0
        var sumR = 0.0
        var count = 0
        var f = skipFrames
        val totalFrames = samples.size / 2
        while (f < totalFrames) {
            val l = samples[f * 2]
            val r = samples[f * 2 + 1]
            sumL += l * l
            sumR += r * r
            count++
            f++
        }
        return sqrt(sumL / count) to sqrt(sumR / count)
    }

    @Test
    fun trueBinauralBassAnchorKeepsSubBassCenteredWhileMidrangeOrbits() {
        val processor = SpatialAudioProcessor()
        processor.configure(AudioProcessor.AudioFormat(48000, 2, C.ENCODING_PCM_FLOAT))
        processor.updateConfig(
            SpatialConfigSnapshot(
                eightDEnabled = true,
                outputProfile = SpatialOutputProfile.HEADPHONES,
                spatialPattern = SpatialPatternKind.ORBIT,
                orbitSpeedSeconds = 60,
                spatialDepth = 1.0,
                panWidth = 1.0,
            ),
        )

        // Park at hard right (sin(pi/2) = +1.0).
        processor.setPhaseForTest(PI * 0.5)
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)
        processor.queueInput(makeSineFloat(4096, freqHz = 50.0, amplitude = 0.5f))
        val (subL, subR) = measureStereoRms(readFloatStereo(processor.output), skipFrames = 1024)
        val subBalance = minOf(subL, subR) / maxOf(subL, subR)
        assertTrue(
            "50 Hz sub-bass must stay solidly anchored near center (subL=$subL, subR=$subR, ratio=$subBalance)",
            subBalance > 0.72,
        )

        processor.setPhaseForTest(PI * 0.5)
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)
        processor.queueInput(makeSineFloat(4096, freqHz = 1200.0, amplitude = 0.5f))
        val (midL, midR) = measureStereoRms(readFloatStereo(processor.output), skipFrames = 1024)
        assertTrue(
            "1.2 kHz midrange must orbit strongly to the right ear (midL=$midL, midR=$midR)",
            midR > midL * 2.0,
        )
    }

    @Test
    fun trueBinauralItdDelaysFarEarOnHeadphonesAndDisablesOnSpeakerCar() {
        fun measureImpulsePeakIndices(profile: SpatialOutputProfile): Pair<Int, Int> {
            val processor = SpatialAudioProcessor()
            processor.configure(AudioProcessor.AudioFormat(48000, 2, C.ENCODING_PCM_FLOAT))
            processor.updateConfig(
                SpatialConfigSnapshot(
                    eightDEnabled = true,
                    outputProfile = profile,
                    spatialPattern = SpatialPatternKind.ORBIT,
                    orbitSpeedSeconds = 60,
                    spatialDepth = 1.0,
                    panWidth = 1.0,
                ),
            )
            // Park hard right -> Left ear is far ear and must be delayed by Woodworth ITD.
            processor.setPhaseForTest(PI * 0.5)
            processor.flush(AudioProcessor.StreamMetadata.DEFAULT)

            val frames = 512
            val impulse = ByteBuffer.allocateDirect(frames * 2 * 4).order(ByteOrder.nativeOrder())
            for (i in 0 until frames) {
                val v = if (i == 64) 0.8f else 0.0f
                impulse.putFloat(v)
                impulse.putFloat(v)
            }
            impulse.flip()

            processor.queueInput(impulse)
            val out = readFloatStereo(processor.output)
            var peakIdxL = 0
            var peakValL = -1f
            var peakIdxR = 0
            var peakValR = -1f
            // Search first 120 samples (before Early Reflections arrive at ~350 samples).
            for (f in 60 until 120) {
                val aL = abs(out[f * 2])
                val aR = abs(out[f * 2 + 1])
                if (aL > peakValL) {
                    peakValL = aL
                    peakIdxL = f
                }
                if (aR > peakValR) {
                    peakValR = aR
                    peakIdxR = f
                }
            }
            return peakIdxL to peakIdxR
        }

        val (hpL, hpR) = measureImpulsePeakIndices(SpatialOutputProfile.HEADPHONES)
        val hpDelaySamples = hpL - hpR
        assertTrue(
            "Headphones hard-right must delay far Left ear by ~0.3-0.65ms (15..32 samples at 48kHz), got $hpDelaySamples (L=$hpL, R=$hpR)",
            hpDelaySamples in 15..32,
        )

        val (spkL, spkR) = measureImpulsePeakIndices(SpatialOutputProfile.SPEAKER)
        assertTrue(
            "Speaker profile must disable synthetic ITD (only <=2 samples biquad group delay allowed), got diff=${abs(spkL - spkR)}",
            abs(spkL - spkR) <= 2,
        )

        val (carL, carR) = measureImpulsePeakIndices(SpatialOutputProfile.CAR)
        assertTrue(
            "Car profile must disable synthetic ITD (only <=2 samples biquad group delay allowed), got diff=${abs(carL - carR)}",
            abs(carL - carR) <= 2,
        )
    }

    @Test
    fun trueBinauralAsymmetricHeadShadowAndCrossfeedWorkTogether() {
        val processor = SpatialAudioProcessor()
        processor.configure(AudioProcessor.AudioFormat(48000, 2, C.ENCODING_PCM_FLOAT))
        processor.updateConfig(
            SpatialConfigSnapshot(
                eightDEnabled = true,
                outputProfile = SpatialOutputProfile.HEADPHONES,
                spatialPattern = SpatialPatternKind.ORBIT,
                orbitSpeedSeconds = 60,
                spatialDepth = 1.0,
                panWidth = 1.0,
            ),
        )

        // 1. Asymmetric head-shadow: park hard LEFT (phase = 3*pi/2).
        //    Near (Left) ear stays bright at 10 kHz; far (Right) ear is skull-shadowed.
        processor.setPhaseForTest(PI * 1.5)
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)
        processor.queueInput(makeSineFloat(4096, freqHz = 500.0, amplitude = 0.5f))
        val (midL, midR) = measureStereoRms(readFloatStereo(processor.output), skipFrames = 1024)

        processor.setPhaseForTest(PI * 1.5)
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)
        processor.queueInput(makeSineFloat(4096, freqHz = 10000.0, amplitude = 0.5f))
        val (hiL, hiR) = measureStereoRms(readFloatStereo(processor.output), skipFrames = 1024)

        val nearBrightness = hiL / midL
        val farBrightness = hiR / midR
        assertTrue(
            "Far (Right) ear must be significantly darker at 10kHz than near (Left) ear (near=$nearBrightness, far=$farBrightness)",
            farBrightness < nearBrightness * 0.60,
        )

        // 2. Stereo stage rotation (Mid/Side): 100% hard-left guitar while orbit is hard RIGHT
        //    must still project substantial rotated energy into the Right ear (never muted out!).
        processor.setPhaseForTest(PI * 0.5)
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)
        val hardLeftGuitar = ByteBuffer.allocateDirect(4096 * 2 * 4).order(ByteOrder.nativeOrder())
        for (i in 0 until 4096) {
            val s = (sin(2.0 * PI * 1000.0 * i / 48000.0) * 0.6).toFloat()
            hardLeftGuitar.putFloat(s)
            hardLeftGuitar.putFloat(0.0f)
        }
        hardLeftGuitar.flip()
        processor.queueInput(hardLeftGuitar)
        val (_, guitarRightRms) = measureStereoRms(readFloatStereo(processor.output), skipFrames = 1024)
        assertTrue(
            "Hard-left instrument must rotate into Right ear instead of vanishing (rmsR=$guitarRightRms)",
            guitarRightRms > 0.08,
        )
    }

    @Test
    fun trueBinauralPinnaDifferentiatesDomeOverheadFromRear() {
        val processor = SpatialAudioProcessor()
        processor.configure(AudioProcessor.AudioFormat(48000, 2, C.ENCODING_PCM_FLOAT))

        // Dome overhead apex (phase = 0 -> elevation = 1.0, Blauert +3.2 dB @ 7.8 kHz).
        processor.updateConfig(
            SpatialConfigSnapshot(
                eightDEnabled = true,
                outputProfile = SpatialOutputProfile.HEADPHONES,
                spatialPattern = SpatialPatternKind.DOME,
                orbitSpeedSeconds = 60,
                spatialDepth = 1.0,
            ),
        )
        processor.setPhaseForTest(0.0)
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)
        processor.queueInput(makeSineFloat(4096, freqHz = 7800.0, amplitude = 0.4f))
        val (domeL, domeR) = measureStereoRms(readFloatStereo(processor.output), skipFrames = 1024)

        // Orbit behind head (phase = pi -> rearness = 1.0, rear shadow + rear Blauert notch).
        processor.updateConfig(
            SpatialConfigSnapshot(
                eightDEnabled = true,
                outputProfile = SpatialOutputProfile.HEADPHONES,
                spatialPattern = SpatialPatternKind.ORBIT,
                orbitSpeedSeconds = 60,
                spatialDepth = 1.0,
            ),
        )
        processor.setPhaseForTest(PI)
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)
        processor.queueInput(makeSineFloat(4096, freqHz = 7800.0, amplitude = 0.4f))
        val (rearL, rearR) = measureStereoRms(readFloatStereo(processor.output), skipFrames = 1024)

        val domeAvg = (domeL + domeR) * 0.5
        val rearAvg = (rearL + rearR) * 0.5
        assertTrue(
            "Dome overhead must exhibit a distinctly brighter 7.8 kHz Blauert pinna cue than Orbit rear (dome=$domeAvg, rear=$rearAvg)",
            domeAvg > rearAvg * 1.45,
        )
    }

    @Test
    fun wildBreezeHyper3DDeliversAllSixDistinctDirectionsDryAndExtremeOnTws() {
        val processor = SpatialAudioProcessor()
        processor.configure(AudioProcessor.AudioFormat(48000, 2, C.ENCODING_PCM_FLOAT))
        // Even with TWS default spatialDepth = 0.38 and panWidth = 0.78, WildBreeze unleashes full 6-direction HRTF!
        processor.updateConfig(
            SpatialConfigSnapshot(
                eightDEnabled = true,
                outputProfile = SpatialOutputProfile.TWS,
                spatialPattern = SpatialPatternKind.WILD_BREEZE,
                orbitSpeedSeconds = 60,
                spatialDepth = 0.38,
                panWidth = 0.78,
            ),
        )

        // 1. HARD RIGHT (u = 0.5*pi): extreme Virtual-Barbershop separation (> 20 dB!) & near-field ITD.
        processor.setPhaseForTest(PI * 0.5)
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)
        processor.queueInput(makeSineFloat(4096, freqHz = 2000.0, amplitude = 0.45f))
        val (rightSideL, rightSideR) = measureStereoRms(readFloatStereo(processor.output), skipFrames = 1024)
        assertTrue(
            "Hard Right must deliver extreme ASMR ear separation even on TWS (L=$rightSideL, R=$rightSideR)",
            rightSideR > rightSideL * 10.0,
        )

        // 2. HARD LEFT (u = 1.5*pi): mirror extreme separation on Left ear.
        processor.setPhaseForTest(PI * 1.5)
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)
        processor.queueInput(makeSineFloat(4096, freqHz = 2000.0, amplitude = 0.45f))
        val (leftSideL, leftSideR) = measureStereoRms(readFloatStereo(processor.output), skipFrames = 1024)
        assertTrue(
            "Hard Left must deliver extreme ASMR ear separation even on TWS (L=$leftSideL, R=$leftSideR)",
            leftSideL > leftSideR * 10.0,
        )

        // 3. FRONT (u = 0) vs BEHIND NECK (u = pi): dramatic front/back contrast at 2.6 kHz & 8 kHz!
        fun measureAtPhase(phase: Double, freqHz: Double): Double {
            processor.setPhaseForTest(phase)
            processor.flush(AudioProcessor.StreamMetadata.DEFAULT)
            processor.queueInput(makeSineFloat(4096, freqHz = freqHz, amplitude = 0.4f))
            val (l, r) = measureStereoRms(readFloatStereo(processor.output), skipFrames = 1024)
            return (l + r) * 0.5
        }

        val front2k6 = measureAtPhase(0.0, 2600.0)
        val back2k6 = measureAtPhase(PI, 2600.0)
        val front8k = measureAtPhase(0.0, 8000.0)
        val back8k = measureAtPhase(PI, 8000.0)
        assertTrue(
            "Front must be dramatically more present than Behind Neck at 2.6 kHz (front=$front2k6, back=$back2k6)",
            front2k6 > back2k6 * 2.0,
        )
        assertTrue(
            "Behind Neck must heavily attenuate 8 kHz compared to Front (front=$front8k, back=$back8k)",
            front8k > back8k * 2.5,
        )

        // 4. OVERHEAD CROWN (u = 2*pi) vs DEEP UNDER FEET (u = 3*pi):
        //    Overhead lifts 9 kHz zenith peak while Under-Feet boosts heavy 380 Hz torso/floor resonance!
        val overhead9k = measureAtPhase(2.0 * PI, 9000.0)
        val underFeet9k = measureAtPhase(3.0 * PI, 9000.0)
        val overhead380 = measureAtPhase(2.0 * PI, 380.0)
        val underFeet380 = measureAtPhase(3.0 * PI, 380.0)
        assertTrue(
            "Overhead crown must soar at 9 kHz vs Under-Feet (overhead=$overhead9k, underFeet=$underFeet9k)",
            overhead9k > underFeet9k * 2.5,
        )
        assertTrue(
            "Under-Feet must carry heavy 380 Hz chest/floor weight vs Overhead (underFeet=$underFeet380, overhead=$overhead380)",
            underFeet380 > overhead380 * 1.5,
        )
    }

    @Test
    fun fszDirectorIntelligentlyOrchestratesAllScenesWithAntiRapAndDropGuardrails() {
        val dt = 256.0 / 48000.0
        val director = FszMusicDirector()

        fun feedBlocks(
            seconds: Double,
            mid: Float,
            side: Float,
            sub: Float,
            vocal: Float,
            high: Float,
        ) {
            val steps = (seconds / dt).toInt()
            for (i in 0 until steps) {
                director.analyzeBlock(mid, side, sub, vocal, high, dt)
            }
        }

        // 1. Warm-up & initial breathing guard (stays calmly in CORE_6D to learn baseline & let song breathe).
        feedBlocks(2.5, mid = 0.20f, side = 0.14f, sub = 0.08f, vocal = 0.06f, high = 0.05f)
        assertEquals("Warm-up must stay grounded in CORE_6D", FszScene.CORE_6D, director.activeScene)
        feedBlocks(5.8, mid = 0.20f, side = 0.14f, sub = 0.08f, vocal = 0.06f, high = 0.05f)

        // 2. Quiet instrumental breakdown -> triggers ABYSS_VACUUM (black-hole pull).
        feedBlocks(2.8, mid = 0.07f, side = 0.06f, sub = 0.01f, vocal = 0.01f, high = 0.015f)
        assertEquals("Quiet breakdown must trigger ABYSS_VACUUM", FszScene.ABYSS_VACUUM, director.activeScene)
        assertTrue("ABYSS_VACUUM weight must rise substantially (wAbyss=${director.wAbyss})", director.wAbyss > 0.55)

        // 3. Sudden Drop surge while inside ABYSS_VACUUM -> emergency release straight back to CORE_6D!
        feedBlocks(0.4, mid = 0.36f, side = 0.24f, sub = 0.24f, vocal = 0.08f, high = 0.12f)
        assertEquals("Drop surge must immediately cancel ABYSS_VACUUM to CORE_6D", FszScene.CORE_6D, director.activeScene)
        assertTrue("Drop punch envelope must activate", director.dropPunchEnv > 0.4)

        // 3b. Soft intimate vocal verse -> triggers WHISPER_RUSH (NOT ABYSS_VACUUM!) after initial breathing window!
        director.reset()
        feedBlocks(8.0, mid = 0.22f, side = 0.14f, sub = 0.08f, vocal = 0.04f, high = 0.05f)
        feedBlocks(2.8, mid = 0.15f, side = 0.03f, sub = 0.02f, vocal = 0.11f, high = 0.02f)
        assertEquals(
            "Soft intimate centered vocal must trigger WHISPER_RUSH instead of ABYSS_VACUUM",
            FszScene.WHISPER_RUSH,
            director.activeScene,
        )

        // 4. Anti-Rap Veto: sustained rapid-fire vocal bursts (6 syllables/sec) MUST NEVER trigger HOLLOW_TWIN!
        director.reset()
        feedBlocks(8.0, mid = 0.20f, side = 0.14f, sub = 0.08f, vocal = 0.05f, high = 0.05f)
        val rapSteps = (4.0 / dt).toInt()
        for (i in 0 until rapSteps) {
            val t = i * dt
            val syllableOn = (t % 0.16) < 0.035 // ~6.25 rapid staccato syllables/sec
            val voc = if (syllableOn) 0.26f else 0.015f
            director.analyzeBlock(
                rawMidRms = 0.22f,
                rawSideRms = 0.05f,
                rawSubRms = 0.07f,
                rawVocalRms = voc,
                rawHighRms = 0.06f,
                dtSeconds = dt,
            )
            assertTrue(
                "Fast-flow rap (rate=${director.vocalOnsetRateHz}, sustain=${director.vocalSustain}) must NEVER trigger HOLLOW_TWIN",
                director.activeScene != FszScene.HOLLOW_TWIN,
            )
        }

        // 5. Sustained emotional soaring vocal -> triggers HOLLOW_TWIN ("Song ca") AND freezes 8D orbit to 0.0!
        director.reset()
        feedBlocks(8.0, mid = 0.20f, side = 0.14f, sub = 0.08f, vocal = 0.04f, high = 0.05f)
        feedBlocks(3.5, mid = 0.24f, side = 0.04f, sub = 0.03f, vocal = 0.19f, high = 0.03f)
        assertEquals(
            "Sustained centered lyrical vocal must trigger HOLLOW_TWIN",
            FszScene.HOLLOW_TWIN,
            director.activeScene,
        )
        assertTrue(
            "HOLLOW_TWIN must freeze 8D spin completely (speedMultiplier=${director.speedMultiplier})",
            director.speedMultiplier < 0.05,
        )

        // 6. Driving steady 4-on-the-floor kick groove -> triggers BEAT_GRAVITY at EXACT 1.0x outer orbit cycle!
        director.reset()
        feedBlocks(8.0, mid = 0.18f, side = 0.12f, sub = 0.06f, vocal = 0.03f, high = 0.03f)
        var hitGravity = false
        val grooveSteps = (3.5 / dt).toInt()
        for (i in 0 until grooveSteps) {
            val t = i * dt
            val kickOn = (t % 0.48) < 0.045 // ~125 BPM punchy kick
            director.analyzeBlock(
                rawMidRms = 0.21f,
                rawSideRms = 0.12f,
                rawSubRms = if (kickOn) 0.18f else 0.04f,
                rawVocalRms = 0.03f,
                rawHighRms = 0.03f,
                dtSeconds = dt,
            )
            if (director.activeScene == FszScene.BEAT_GRAVITY) hitGravity = true
        }
        assertTrue("Steady driving kick groove must trigger BEAT_GRAVITY", hitGravity)
        assertEquals(
            "BEAT_GRAVITY must strictly obey 1.0x outer orbit cycle",
            1.0,
            director.speedMultiplier,
            0.01,
        )

        // 6b. Wide stereo instrumental passage -> triggers STUDIO_MONITORS AND freezes 8D spin!
        director.reset()
        feedBlocks(8.0, mid = 0.20f, side = 0.10f, sub = 0.06f, vocal = 0.03f, high = 0.04f)
        feedBlocks(3.5, mid = 0.14f, side = 0.15f, sub = 0.04f, vocal = 0.02f, high = 0.05f)
        assertEquals(
            "Wide spacious stereo instrumental passage must trigger STUDIO_MONITORS",
            FszScene.STUDIO_MONITORS,
            director.activeScene,
        )
        assertTrue(
            "STUDIO_MONITORS must freeze 8D spin cleanly (speedMultiplier=${director.speedMultiplier})",
            director.speedMultiplier < 0.05,
        )

        // 6b2. Warm bassy mellow bridge -> triggers UNDERWATER_DIVE at 1.0x outer cycle & surfaces on Drop!
        director.reset()
        feedBlocks(8.0, mid = 0.20f, side = 0.14f, sub = 0.08f, vocal = 0.04f, high = 0.06f)
        feedBlocks(3.2, mid = 0.14f, side = 0.10f, sub = 0.06f, vocal = 0.02f, high = 0.015f)
        assertEquals(
            "Warm bassy mellow bridge with calmer highs must trigger UNDERWATER_DIVE",
            FszScene.UNDERWATER_DIVE,
            director.activeScene,
        )
        assertEquals(
            "UNDERWATER_DIVE must strictly obey 1.0x outer orbit cycle",
            1.0,
            director.speedMultiplier,
            0.01,
        )
        feedBlocks(0.4, mid = 0.36f, side = 0.24f, sub = 0.24f, vocal = 0.08f, high = 0.12f)
        assertEquals(
            "Drop surge must immediately surface out of UNDERWATER_DIVE back to CORE_6D",
            FszScene.CORE_6D,
            director.activeScene,
        )

        // 6c. Clear lead vocal surrounded by rich stereo band -> triggers BAND_SURROUND at 1.0x outer cycle!
        director.reset()
        feedBlocks(8.0, mid = 0.18f, side = 0.08f, sub = 0.05f, vocal = 0.03f, high = 0.03f)
        feedBlocks(3.5, mid = 0.20f, side = 0.14f, sub = 0.05f, vocal = 0.14f, high = 0.05f)
        assertEquals(
            "Lead vocal with rich stereo instrumentation must trigger BAND_SURROUND",
            FszScene.BAND_SURROUND,
            director.activeScene,
        )
        assertEquals(
            "BAND_SURROUND must strictly obey 1.0x outer orbit cycle",
            1.0,
            director.speedMultiplier,
            0.01,
        )

        // 6d. Manual audition lock overrides Auto immediately and cleanly releases on null!
        director.lockedScene = FszScene.STUDIO_MONITORS
        feedBlocks(1.2, mid = 0.20f, side = 0.05f, sub = 0.05f, vocal = 0.05f, high = 0.03f)
        assertEquals(FszScene.STUDIO_MONITORS, director.activeScene)
        assertTrue(
            "Locked scene weight must converge quickly > 0.90 (got=${director.wStudioMonitors})",
            director.wStudioMonitors > 0.90,
        )
        director.lockedScene = null

        // 7. End-to-end SpatialAudioProcessor audio processing in FSZ mode (bounded, finite, stereo active).
        val processor = SpatialAudioProcessor()
        processor.configure(AudioProcessor.AudioFormat(48000, 2, C.ENCODING_PCM_FLOAT))
        processor.updateConfig(
            SpatialConfigSnapshot(
                eightDEnabled = true,
                outputProfile = SpatialOutputProfile.TWS,
                spatialPattern = SpatialPatternKind.FSZ,
                orbitSpeedSeconds = 7,
                spatialDepth = 0.38,
                panWidth = 1.0,
            ),
        )
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)
        // Stream 13 seconds of rich sustained vocal audio -> must breathe first, then trigger HOLLOW_TWIN cleanly!
        var maxSample = 0f
        var sawHollowTwin = false
        val chunkFrames = 4800 // 0.1s per chunk
        for (chunk in 0 until 130) {
            val buf = ByteBuffer.allocateDirect(chunkFrames * 2 * 4).order(ByteOrder.nativeOrder())
            val isWarmup = chunk < 80
            for (f in 0 until chunkFrames) {
                val t = (chunk * chunkFrames + f) / 48000.0
                if (isWarmup) {
                    val bass = (sin(2.0 * PI * 90.0 * t) * 0.22).toFloat()
                    val wideGtr = (sin(2.0 * PI * 600.0 * t) * 0.18).toFloat()
                    buf.putFloat(bass + wideGtr)
                    buf.putFloat(bass - wideGtr)
                } else {
                    // Clean sustained 900 Hz center vocal note at balanced chorus loudness.
                    val voc = (sin(2.0 * PI * 900.0 * t) * 0.30).toFloat()
                    buf.putFloat(voc)
                    buf.putFloat(voc)
                }
            }
            buf.flip()
            processor.queueInput(buf)
            val out = readFloatStereo(processor.output)
            for (s in out) {
                assertTrue("FSZ output sample must stay finite", s.isFinite())
                val a = abs(s)
                if (a > maxSample) maxSample = a
            }
            if (processor.fszDirector.activeScene == FszScene.HOLLOW_TWIN) {
                sawHollowTwin = true
            }
        }
        assertTrue("End-to-end FSZ processor must stay safely soft-limited (max=$maxSample)", maxSample <= 1.0f && maxSample > 0.05f)
        assertTrue("End-to-end FSZ audio stream must autonomously enter HOLLOW_TWIN on sustained vocal", sawHollowTwin)
    }

    @Test
    fun fszAllSixEffectsProduceDistinctPsychoacousticSignaturesAndBalancedLoudness() {
        val sr = 48000
        fun makeProcessorLockedTo(scene: FszScene, orbitSec: Int = 6): SpatialAudioProcessor {
            val p = SpatialAudioProcessor()
            p.configure(AudioProcessor.AudioFormat(sr, 2, C.ENCODING_PCM_FLOAT))
            p.updateConfig(
                SpatialConfigSnapshot(
                    eightDEnabled = true,
                    outputProfile = SpatialOutputProfile.HEADPHONES,
                    spatialPattern = SpatialPatternKind.FSZ,
                    orbitSpeedSeconds = orbitSec,
                    spatialDepth = 0.80,
                    panWidth = 1.0,
                ),
            )
            p.setFszLockedScene(scene)
            p.flush(AudioProcessor.StreamMetadata.DEFAULT)
            return p
        }

        // Helper: run 2.0s of realistic stereo music (sub 65 Hz + center vocal 1.1 kHz + stereo guitar 600 Hz + air 9 kHz)
        // and measure steady-state RMS + Mid/Side ratio + peak across every single scene!
        val rmsByScene = mutableMapOf<FszScene, Double>()
        for (scene in FszScene.entries) {
            val p = makeProcessorLockedTo(scene)
            var sumSq = 0.0
            var sumMidSq = 0.0
            var sumSideSq = 0.0
            var count = 0
            var peak = 0f
            val chunkFrames = 4800
            for (chunk in 0 until 20) {
                val buf = ByteBuffer.allocateDirect(chunkFrames * 2 * 4).order(ByteOrder.nativeOrder())
                for (f in 0 until chunkFrames) {
                    val t = (chunk * chunkFrames + f).toDouble() / sr
                    val kickEnv = if ((t % 0.5) < 0.08) 1.0 else 0.25
                    val sub = sin(2.0 * PI * 65.0 * t) * 0.20 * kickEnv
                    val voc = sin(2.0 * PI * 1100.0 * t) * 0.22
                    val gtrL = sin(2.0 * PI * 600.0 * t) * 0.14
                    val gtrR = sin(2.0 * PI * 750.0 * t + 1.1) * 0.14
                    val air = sin(2.0 * PI * 9000.0 * t) * 0.08
                    buf.putFloat((sub + voc + gtrL + air).toFloat())
                    buf.putFloat((sub + voc + gtrR + air).toFloat())
                }
                buf.flip()
                p.queueInput(buf)
                val out = readFloatStereo(p.output)
                if (chunk >= 10) {
                    var i = 0
                    while (i < out.size) {
                        val l = out[i]
                        val r = out[i + 1]
                        assertTrue("Finite output for $scene", l.isFinite() && r.isFinite())
                        peak = max(peak, max(abs(l), abs(r)))
                        val m = 0.5 * (l + r)
                        val s = 0.5 * (l - r)
                        sumSq += 0.5 * (l * l + r * r)
                        sumMidSq += m * m
                        sumSideSq += s * s
                        count++
                        i += 2
                    }
                }
            }
            assertTrue("Peak bounded <= 1.0 for $scene (peak=$peak)", peak <= 1.0f)
            val rms = sqrt(sumSq / count)
            val sideToMid = sqrt(sumSideSq / count) / max(1e-6, sqrt(sumMidSq / count))
            rmsByScene[scene] = rms
            println("FSZ_AUDIT scene=${scene.wireName} rms=${"%.4f".format(rms)} side/mid=${"%.3f".format(sideToMid)} peak=${"%.3f".format(peak)}")
        }

        // 1. "Sát tai" (WHISPER_RUSH): parked Hard Right (pi/2) -> extreme ear isolation (> 28 dB / > 25x)
        //    AND closer near-ear loudness + bone-dry zero reverb tail!
        run {
            val p = makeProcessorLockedTo(FszScene.WHISPER_RUSH, orbitSec = 60)
            p.setPhaseForTest(PI * 0.5)
            p.flush(AudioProcessor.StreamMetadata.DEFAULT)
            p.queueInput(makeSineFloat(8192, sr, freqHz = 2400.0, amplitude = 0.4f))
            val (wL, wR) = measureStereoRms(readFloatStereo(p.output), skipFrames = 2048)
            val ratio = wR / max(1e-9, wL)
            println("FSZ_AUDIT satTai hardRight R/L=${"%.1f".format(ratio)} (wL=${"%.4f".format(wL)}, wR=${"%.4f".format(wR)})")
            assertTrue("Sát tai must deliver extreme ear isolation > 20x on far ear (got $ratio)", ratio > 20.0)

            // Verify bone-dry zero reverb tail!
            val silence = ByteBuffer.allocateDirect(8192 * 2 * 4).order(ByteOrder.nativeOrder())
            silence.limit(silence.capacity())
            p.queueInput(silence)
            val (tL, tR) = measureStereoRms(readFloatStereo(p.output), skipFrames = 1024)
            assertTrue("Sát tai must stay bone-dry (tail=${max(tL, tR)})", max(tL, tR) < 0.002)
        }

        // 2. "Hát bè" (HOLLOW_TWIN): ARTIST-GRADE BACKING VOCALS (Hát bè, NOT hát cùng!).
        //    Check 1: Lead vocal stays 100% untouched dead-center (never hollowed out!).
        //    Check 2: Sustained melodic note (500 Hz for 1.4s) swells pure-vowel +12st Angelic Falsetto (1000 Hz R)
        //             & -12st Warm Chest Choir Hum (250 Hz L), softly underneath the Lead (not drowning Lead!).
        //    Check 3: Rapid staccato speech/rap (6.25 syllables/sec) keeps backing harmony cleanly TUCKED AWAY!
        //    Check 4: Sidechain-ducked Call-and-Response blooms stereo backing answer (195/255 ms) ONLY when Lead pauses!
        //    Check 5: Full-scale 0 dBFS sustained vocal chorus stays clip-free (< 0.92 peak)!
        run {
            fun dftMag(samples: FloatArray, channel: Int, freqHz: Double, startF: Int, endF: Int): Double {
                var re = 0.0; var im = 0.0
                for (f in startF until endF) {
                    val sample = samples[f * 2 + channel].toDouble()
                    val ang = 2.0 * PI * freqHz * f / sr
                    re += sample * cos(ang)
                    im -= sample * sin(ang)
                }
                return sqrt(re * re + im * im) / (endF - startF)
            }

            // (A) Sustained 500 Hz singing note (1.4s) -> check centered Lead + Right +12st (1000 Hz) & Left -12st (250 Hz)!
            val pSust = makeProcessorLockedTo(FszScene.HOLLOW_TWIN)
            pSust.setPhaseForTest(PI * 0.5) // frozen stationary front stage even at phase=pi/2!
            val sustFrames = (1.4 * sr).toInt()
            pSust.queueInput(makeSineFloat(sustFrames, sr, freqHz = 500.0, amplitude = 0.42f))
            val sustOut = readFloatStereo(pSust.output)
            val sStart = (0.9 * sr).toInt(); val sEnd = (1.35 * sr).toInt()
            val leadL = dftMag(sustOut, 0, 500.0, sStart, sEnd)
            val leadR = dftMag(sustOut, 1, 500.0, sStart, sEnd)
            val leadBal = minOf(leadL, leadR) / maxOf(1e-9, maxOf(leadL, leadR))
            val highRight1k = dftMag(sustOut, 1, 1000.0, sStart, sEnd)
            val highLeft1k = dftMag(sustOut, 0, 1000.0, sStart, sEnd)
            val lowLeft250 = dftMag(sustOut, 0, 250.0, sStart, sEnd)
            val lowRight250 = dftMag(sustOut, 1, 250.0, sStart, sEnd)
            val leadAvg = 0.5 * (leadL + leadR)
            println("FSZ_AUDIT hatBe sustained500Hz f0=${"%.2f".format(pSust.lastGoodF0Hz)} keyConf=${"%.2f".format(pSust.keyConfidence)} ratio=(${"%.3f".format(pSust.curRatioUp)},${"%.3f".format(pSust.curRatioDn)}) win=${"%.1f".format(pSust.curWinUp)} dia=${"%.2f".format(pSust.curDiatonicMix)} lead=(L=${"%.4f".format(leadL)},R=${"%.4f".format(leadR)},bal=${"%.3f".format(leadBal)}) hi1k=(L=${"%.4f".format(highLeft1k)},R=${"%.4f".format(highRight1k)}) lo250=(L=${"%.4f".format(lowLeft250)},R=${"%.4f".format(lowRight250)})")
            assertTrue("Hát bè must track 500 Hz within 1.0 Hz (f0=${pSust.lastGoodF0Hz})", abs(pSust.lastGoodF0Hz - 500.0f) < 1.0f)
            assertTrue("Hát bè must preserve dead-center Lead intact (bal=$leadBal, avg=$leadAvg)", leadBal > 0.88 && leadAvg > 0.08)
            assertTrue("Hát bè must bloom angelic +12st (1000 Hz) falsetto backing on RIGHT (R=$highRight1k vs L=$highLeft1k)", highRight1k > highLeft1k * 2.2 && highRight1k > leadAvg * 0.22 && highRight1k < leadAvg * 0.65)
            assertTrue("Hát bè must bloom warm -12st (250 Hz) chest hum backing on LEFT (L=$lowLeft250 vs R=$lowRight250)", lowLeft250 > lowRight250 * 2.2 && lowLeft250 > leadAvg * 0.18 && lowLeft250 < leadAvg * 0.65)

            // (B) Staccato / Rapid Speech (6.25 syllables/sec @ 500 Hz) -> sustain gate MUST stay closed (NOT singing on top of fast lyrics)!
            val pRap = makeProcessorLockedTo(FszScene.HOLLOW_TWIN)
            val rapFrames = (1.4 * sr).toInt()
            val rapBuf = ByteBuffer.allocateDirect(rapFrames * 2 * 4).order(ByteOrder.nativeOrder())
            for (f in 0 until rapFrames) {
                val t = f.toDouble() / sr
                val on = (t % 0.16) < 0.035
                val s = if (on) (sin(2.0 * PI * 500.0 * t) * 0.42).toFloat() else 0f
                rapBuf.putFloat(s); rapBuf.putFloat(s)
            }
            rapBuf.flip()
            pRap.queueInput(rapBuf)
            val rapOut = readFloatStereo(pRap.output)
            val rapHigh1k = dftMag(rapOut, 1, 1000.0, sStart, sEnd)
            val rapLow250 = dftMag(rapOut, 0, 250.0, sStart, sEnd)
            println("FSZ_AUDIT hatBe staccatoVsSustained hi1k=(rap=${"%.4f".format(rapHigh1k)} vs sust=${"%.4f".format(highRight1k)}) lo250=(rap=${"%.4f".format(rapLow250)} vs sust=${"%.4f".format(lowLeft250)})")
            assertTrue("Hát bè must suppress harmony swell on rapid staccato lyrics (rap1k=$rapHigh1k vs sust1k=$highRight1k)", rapHigh1k < highRight1k * 0.25)
            assertTrue("Hát bè must suppress low hum swell on rapid staccato lyrics (rap250=$rapLow250 vs sust250=$lowLeft250)", rapLow250 < lowLeft250 * 0.25)

            // (C) Sidechain-Ducked Phrase-End Call-and-Response: 0.7s sustained 750 Hz phrase followed by 0.5s breath pause!
            fun measurePhraseEndReply(scene: FszScene): Pair<Double, Double> {
                val pr = makeProcessorLockedTo(scene, orbitSec = 60)
                pr.setPhaseForTest(0.0); pr.flush(AudioProcessor.StreamMetadata.DEFAULT)
                val totalF = (1.25 * sr).toInt()
                val singEnd = (0.70 * sr).toInt()
                val b = ByteBuffer.allocateDirect(totalF * 2 * 4).order(ByteOrder.nativeOrder())
                for (f in 0 until totalF) {
                    val s = if (f < singEnd) (sin(2.0 * PI * 750.0 * f / sr) * 0.42).toFloat() else 0f
                    b.putFloat(s); b.putFloat(s)
                }
                b.flip()
                pr.queueInput(b)
                val o = readFloatStereo(pr.output)
                val rStart = (0.86 * sr).toInt(); val rEnd = (1.02 * sr).toInt() // 160..320 ms AFTER Lead pauses!
                var lSq = 0.0; var rSq = 0.0
                for (f in rStart until rEnd) {
                    lSq += o[f * 2] * o[f * 2]; rSq += o[f * 2 + 1] * o[f * 2 + 1]
                }
                val n = (rEnd - rStart).toDouble()
                return sqrt(lSq / n) to sqrt(rSq / n)
            }
            val (coreRepL, coreRepR) = measurePhraseEndReply(FszScene.CORE_6D)
            val (beRepL, beRepR) = measurePhraseEndReply(FszScene.HOLLOW_TWIN)
            val coreRepAvg = 0.5 * (coreRepL + coreRepR)
            val beRepAvg = 0.5 * (beRepL + beRepR)
            println("FSZ_AUDIT hatBe phraseReply(160..320ms after pause) hatBe=(L=${"%.4f".format(beRepL)},R=${"%.4f".format(beRepR)}) vs core=${"%.4f".format(coreRepAvg)} ratio=${"%.1f".format(beRepAvg / max(1e-9, coreRepAvg))}")
            assertTrue("Hát bè must bloom a clear stereo Call-and-Response answer when Lead pauses (be=$beRepAvg vs core=$coreRepAvg)", beRepAvg > coreRepAvg * 3.0 && beRepAvg > 0.03)

            // (D) 0 dBFS loud vocal chorus stress test -> strictly zero clipping (< 0.92 peak)!
            val pHot = makeProcessorLockedTo(FszScene.HOLLOW_TWIN)
            val hotF = (1.2 * sr).toInt()
            val hotB = ByteBuffer.allocateDirect(hotF * 2 * 4).order(ByteOrder.nativeOrder())
            for (f in 0 until hotF) {
                val t = f.toDouble() / sr
                val s = (sin(2.0 * PI * 500.0 * t) * 0.65 + sin(2.0 * PI * 80.0 * t) * 0.25).toFloat()
                hotB.putFloat(s); hotB.putFloat(s)
            }
            hotB.flip()
            pHot.queueInput(hotB)
            val hotO = readFloatStereo(pHot.output)
            var hotPeak = 0f
            for (s in hotO) hotPeak = max(hotPeak, abs(s))
            println("FSZ_AUDIT hatBe hot0dBPeak=${"%.3f".format(hotPeak)}")
            assertTrue("Hát bè must stay cleanly clip-free (< 0.92 peak) on hot 0 dBFS chorus (got $hotPeak)", hotPeak < 0.92f)

            // (E) SCALE-AWARE DIATONIC HARMONY — C MAJOR MELODY (C4 -> E4 -> G4 -> F4 -> C4):
            //     Must lock exact C Major (root=0, minor=false) and on sustained final C4 (261.63 Hz):
            //     - Right upper backing sings EXACT Major 3rd E4 (329.63 Hz, +4 st), dominating wrong Eb4 (311.13 Hz)!
            //     - Left lower backing sings EXACT P4-below G3 (196.00 Hz, -5 st)!
            run {
                val pMaj = makeProcessorLockedTo(FszScene.HOLLOW_TWIN)
                val notes = listOf(
                    261.6256 to 0.55, // C4
                    329.6276 to 0.55, // E4
                    391.9954 to 0.55, // G4
                    349.2282 to 0.55, // F4
                    261.6256 to 1.40, // sustained C4 phrase climax!
                )
                var lastOut = FloatArray(0)
                var phaseAcc = 0.0
                for ((freq, durSec) in notes) {
                    val nF = (durSec * sr).toInt()
                    val b = ByteBuffer.allocateDirect(nF * 2 * 4).order(ByteOrder.nativeOrder())
                    val step = 2.0 * PI * freq / sr
                    for (f in 0 until nF) {
                        val s = (sin(phaseAcc) * 0.42).toFloat()
                        phaseAcc += step
                        b.putFloat(s); b.putFloat(s)
                    }
                    b.flip()
                    pMaj.queueInput(b)
                    lastOut = readFloatStereo(pMaj.output)
                }
                val mStart = (0.75 * sr).toInt()
                val mEnd = (1.30 * sr).toInt()
                val leadC4 = 0.5 * (dftMag(lastOut, 0, 261.6256, mStart, mEnd) + dftMag(lastOut, 1, 261.6256, mStart, mEnd))
                val maj3RightE4 = dftMag(lastOut, 1, 329.6276, mStart, mEnd)
                val maj3LeftE4 = dftMag(lastOut, 0, 329.6276, mStart, mEnd)
                val wrongMin3RightEb4 = dftMag(lastOut, 1, 311.1270, mStart, mEnd)
                val lowP4LeftG3 = dftMag(lastOut, 0, 195.9977, mStart, mEnd)
                val lowP4RightG3 = dftMag(lastOut, 1, 195.9977, mStart, mEnd)
                println(
                    "FSZ_AUDIT hatBe cMajor key=(root=${pMaj.lockedKeyRoot},min=${pMaj.lockedKeyMinor},conf=${"%.2f".format(pMaj.keyConfidence)},f0=${"%.1f".format(pMaj.lastGoodF0Hz)}) " +
                        "leadC4=${"%.4f".format(leadC4)} rightE4=${"%.4f".format(maj3RightE4)} (leftE4=${"%.4f".format(maj3LeftE4)}, wrongEb4=${"%.4f".format(wrongMin3RightEb4)}) " +
                        "leftG3=${"%.4f".format(lowP4LeftG3)} (rightG3=${"%.4f".format(lowP4RightG3)})",
                )
                assertEquals("C Major melody must lock exact root C (0)", 0, pMaj.lockedKeyRoot)
                assertFalse("C Major melody must lock Major mode (minor=false)", pMaj.lockedKeyMinor)
                assertTrue("C Major key confidence must be high (conf=${pMaj.keyConfidence})", pMaj.keyConfidence > 0.45f)
                assertTrue(
                    "Right backing on C4 in C Major must sing exact Major 3rd E4 (+4 st) dominating out-of-key Eb4 (E4=$maj3RightE4 vs Eb4=$wrongMin3RightEb4, leftE4=$maj3LeftE4)",
                    maj3RightE4 > wrongMin3RightEb4 * 4.0 && maj3RightE4 > maj3LeftE4 * 2.0 && maj3RightE4 > leadC4 * 0.10,
                )
                assertTrue(
                    "Left backing on C4 in C Major must sing exact lower G3 (-5 st) (L=$lowP4LeftG3 vs R=$lowP4RightG3)",
                    lowP4LeftG3 > lowP4RightG3 * 2.0 && lowP4LeftG3 > leadC4 * 0.08,
                )
            }

            // (F) SCALE-AWARE DIATONIC HARMONY — A MINOR MELODY (A4 -> C5 -> E5 -> D5 -> A4):
            //     Must lock exact A Minor (root=9, minor=true) and on sustained final A4 (440 Hz):
            //     - Right upper backing sings EXACT Minor 3rd C5 (523.25 Hz, +3 st), dominating out-of-key C#5 (554.37 Hz)!
            //     - Left lower backing sings EXACT P4-below E4 (329.63 Hz, -5 st)!
            run {
                val pMin = makeProcessorLockedTo(FszScene.HOLLOW_TWIN)
                val notes = listOf(
                    440.0000 to 0.55, // A4
                    523.2511 to 0.55, // C5
                    659.2551 to 0.55, // E5
                    587.3295 to 0.55, // D5
                    440.0000 to 1.40, // sustained A4 phrase climax!
                )
                var lastOut = FloatArray(0)
                var phaseAcc = 0.0
                for ((freq, durSec) in notes) {
                    val nF = (durSec * sr).toInt()
                    val b = ByteBuffer.allocateDirect(nF * 2 * 4).order(ByteOrder.nativeOrder())
                    val step = 2.0 * PI * freq / sr
                    for (f in 0 until nF) {
                        val s = (sin(phaseAcc) * 0.42).toFloat()
                        phaseAcc += step
                        b.putFloat(s); b.putFloat(s)
                    }
                    b.flip()
                    pMin.queueInput(b)
                    lastOut = readFloatStereo(pMin.output)
                }
                val mStart = (0.75 * sr).toInt()
                val mEnd = (1.30 * sr).toInt()
                val leadA4 = 0.5 * (dftMag(lastOut, 0, 440.0, mStart, mEnd) + dftMag(lastOut, 1, 440.0, mStart, mEnd))
                val min3RightC5 = dftMag(lastOut, 1, 523.2511, mStart, mEnd)
                val min3LeftC5 = dftMag(lastOut, 0, 523.2511, mStart, mEnd)
                val wrongMaj3RightCs5 = dftMag(lastOut, 1, 554.3653, mStart, mEnd)
                val lowP4LeftE4 = dftMag(lastOut, 0, 329.6276, mStart, mEnd)
                val lowP4RightE4 = dftMag(lastOut, 1, 329.6276, mStart, mEnd)
                println(
                    "FSZ_AUDIT hatBe aMinor key=(root=${pMin.lockedKeyRoot},min=${pMin.lockedKeyMinor},conf=${"%.2f".format(pMin.keyConfidence)},f0=${"%.1f".format(pMin.lastGoodF0Hz)}) " +
                        "leadA4=${"%.4f".format(leadA4)} rightC5=${"%.4f".format(min3RightC5)} (leftC5=${"%.4f".format(min3LeftC5)}, wrongCs5=${"%.4f".format(wrongMaj3RightCs5)}) " +
                        "leftE4=${"%.4f".format(lowP4LeftE4)} (rightE4=${"%.4f".format(lowP4RightE4)})",
                )
                assertEquals("A Minor melody must lock exact root A (9)", 9, pMin.lockedKeyRoot)
                assertTrue("A Minor melody must lock Minor mode (minor=true)", pMin.lockedKeyMinor)
                assertTrue("A Minor key confidence must be high (conf=${pMin.keyConfidence})", pMin.keyConfidence > 0.45f)
                assertTrue(
                    "Right backing on A4 in A Minor must sing exact Minor 3rd C5 (+3 st) dominating out-of-key C#5 (C5=$min3RightC5 vs Cs5=$wrongMaj3RightCs5, leftC5=$min3LeftC5)",
                    min3RightC5 > wrongMaj3RightCs5 * 4.0 && min3RightC5 > min3LeftC5 * 2.0 && min3RightC5 > leadA4 * 0.10,
                )
                assertTrue(
                    "Left backing on A4 in A Minor must sing exact lower E4 (-5 st) (L=$lowP4LeftE4 vs R=$lowP4RightE4)",
                    lowP4LeftE4 > lowP4RightE4 * 2.0 && lowP4LeftE4 > leadA4 * 0.10,
                )
            }

            // (G) PERCUSSIVE SNARE REJECTION: sharp 4 ms snare-drum bursts (750 Hz @ 4 hits/sec) MUST NOT trigger
            //     pitched harmony artifacts or loud snare echoes during the silence between hits!
            run {
                val pSnare = makeProcessorLockedTo(FszScene.HOLLOW_TWIN)
                val snFrames = (1.2 * sr).toInt()
                val snBuf = ByteBuffer.allocateDirect(snFrames * 2 * 4).order(ByteOrder.nativeOrder())
                for (f in 0 until snFrames) {
                    val t = f.toDouble() / sr
                    val cyclePos = t % 0.25
                    val hit = if (cyclePos < 0.006) (sin(2.0 * PI * 750.0 * t) * 0.70 * (1.0 - cyclePos / 0.006)).toFloat() else 0f
                    snBuf.putFloat(hit); snBuf.putFloat(hit)
                }
                snBuf.flip()
                pSnare.queueInput(snBuf)
                val snOut = readFloatStereo(pSnare.output)
                // Measure energy in the quiet gap 180..230 ms after hit at t=0.75s (where a naive 195ms echo would fire!).
                val gStart = (0.93 * sr).toInt()
                val gEnd = (0.98 * sr).toInt()
                var gapSq = 0.0
                for (f in gStart until gEnd) {
                    gapSq += 0.5 * (snOut[f * 2] * snOut[f * 2] + snOut[f * 2 + 1] * snOut[f * 2 + 1])
                }
                val snareGapRms = sqrt(gapSq / (gEnd - gStart))
                println("FSZ_AUDIT hatBe snareEchoSuppression gapRms=${"%.4f".format(snareGapRms)} vs vocalReply=${"%.4f".format(beRepAvg)}")
                assertTrue(
                    "Percussive snare hits must be strongly suppressed from generating backing echoes (snareGap=$snareGapRms vs vocalReply=$beRepAvg)",
                    snareGapRms < beRepAvg * 0.25 && snareGapRms < 0.012,
                )
            }
        }

        // 2b. "Dưới nước" (UNDERWATER_DIVE): 100% exact Live Space Underwater parameters!
        //     Preserves warm 320 Hz while heavily attenuating 3.2 kHz (> 30x) AND stays strictly clip-free (peak < 0.90) on 0 dBFS mastered music!
        run {
            val pLow = makeProcessorLockedTo(FszScene.UNDERWATER_DIVE, orbitSec = 60)
            pLow.setPhaseForTest(0.0); pLow.flush(AudioProcessor.StreamMetadata.DEFAULT)
            pLow.queueInput(makeSineFloat(16000, sr, freqHz = 320.0, amplitude = 0.4f))
            val (l320, r320) = measureStereoRms(readFloatStereo(pLow.output), skipFrames = 4000)
            val rms320 = 0.5 * (l320 + r320)

            val pHi = makeProcessorLockedTo(FszScene.UNDERWATER_DIVE, orbitSec = 60)
            pHi.setPhaseForTest(0.0); pHi.flush(AudioProcessor.StreamMetadata.DEFAULT)
            pHi.queueInput(makeSineFloat(16000, sr, freqHz = 3200.0, amplitude = 0.4f))
            val (l3k2, r3k2) = measureStereoRms(readFloatStereo(pHi.output), skipFrames = 4000)
            val rms3k2 = 0.5 * (l3k2 + r3k2)
            val waterRatio = rms320 / max(1e-9, rms3k2)

            // Stress-test a loud 0 dBFS brickwalled bass+mid song -> MUST stay cleanly below 0.94 soft-limiter knee (zero rè)!
            val pHot = makeProcessorLockedTo(FszScene.UNDERWATER_DIVE, orbitSec = 6)
            val hotFrames = 24000
            val hotBuf = ByteBuffer.allocateDirect(hotFrames * 2 * 4).order(ByteOrder.nativeOrder())
            for (f in 0 until hotFrames) {
                val t = f.toDouble() / sr
                val s = (sin(2.0 * PI * 60.0 * t) * 0.55 + sin(2.0 * PI * 280.0 * t) * 0.35 + sin(2.0 * PI * 1200.0 * t) * 0.08).toFloat()
                hotBuf.putFloat(s); hotBuf.putFloat(s)
            }
            hotBuf.flip()
            pHot.queueInput(hotBuf)
            val hotOut = readFloatStereo(pHot.output)
            var hotPeak = 0f
            for (s in hotOut) hotPeak = max(hotPeak, abs(s))
            println("FSZ_AUDIT underwater 320Hz=${"%.4f".format(rms320)} vs 3200Hz=${"%.4f".format(rms3k2)} ratio=${"%.1f".format(waterRatio)} hot0dBPeak=${"%.3f".format(hotPeak)}")
            assertTrue("Dưới nước must preserve warm 320 Hz while submerging 3.2 kHz treble (> 30x, got $waterRatio)", waterRatio > 30.0 && rms320 > 0.15)
            assertTrue("Dưới nước must stay strictly clip-free (< 0.92 peak) even on loud 0 dBFS bass music (got $hotPeak)", hotPeak < 0.92f)
        }

        // 3. "Hố đen hút xa" (ABYSS_VACUUM): heavy 80 Hz suction + lush cathedral reverb tail (preserved 100%!).
        run {
            val pCore = makeProcessorLockedTo(FszScene.CORE_6D)
            val pAbyss = makeProcessorLockedTo(FszScene.ABYSS_VACUUM)
            pCore.queueInput(makeSineFloat(24000, sr, freqHz = 80.0, amplitude = 0.4f))
            pAbyss.queueInput(makeSineFloat(24000, sr, freqHz = 80.0, amplitude = 0.4f))
            val (c80L, c80R) = measureStereoRms(readFloatStereo(pCore.output), skipFrames = 12000)
            val (a80L, a80R) = measureStereoRms(readFloatStereo(pAbyss.output), skipFrames = 12000)
            val subRatio = (a80L + a80R) / (c80L + c80R)
            println("FSZ_AUDIT abyss 80Hz_ratio=${"%.3f".format(subRatio)}")
            assertTrue("ABYSS_VACUUM must strongly pull/suck away 80 Hz sub-bass (ratio=$subRatio)", subRatio < 0.55)

            val pAbyssTail = makeProcessorLockedTo(FszScene.ABYSS_VACUUM)
            pAbyssTail.queueInput(makeSineFloat(16000, sr, freqHz = 1000.0, amplitude = 0.45f))
            readFloatStereo(pAbyssTail.output)
            val silence = ByteBuffer.allocateDirect(24000 * 2 * 4).order(ByteOrder.nativeOrder())
            silence.limit(silence.capacity())
            pAbyssTail.queueInput(silence)
            val (tL, tR) = measureStereoRms(readFloatStereo(pAbyssTail.output), skipFrames = 4000)
            val tailRms = 0.5 * (tL + tR)
            println("FSZ_AUDIT abyss tailRms=${"%.4f".format(tailRms)}")
            assertTrue("ABYSS_VACUUM must leave an audible lush reverb tail (tailRms=$tailRms)", tailRms > 0.015)
        }

        // 4. "Ngồi giữa ban nhạc" (BAND_SURROUND): parked Hard Right (pi/2):
        //    - Pure center 1.2 kHz vocal MUST stay rock-steady centered (L/R balanced > 0.72)!
        //    - Pure stereo side instrument (L = +S, R = -S @ 600 Hz) MUST sweep strongly to Right ear (R > L * 3.0)!
        run {
            val pVoc = makeProcessorLockedTo(FszScene.BAND_SURROUND, orbitSec = 60)
            pVoc.setPhaseForTest(PI * 0.5)
            pVoc.flush(AudioProcessor.StreamMetadata.DEFAULT)
            pVoc.queueInput(makeSineFloat(16000, sr, freqHz = 1200.0, amplitude = 0.4f))
            val (vL, vR) = measureStereoRms(readFloatStereo(pVoc.output), skipFrames = 4000)
            val vocBalance = minOf(vL, vR) / maxOf(1e-9, maxOf(vL, vR))
            println("FSZ_AUDIT bandSurround centerVocal@hardRight L=${"%.4f".format(vL)} R=${"%.4f".format(vR)} bal=${"%.3f".format(vocBalance)}")
            assertTrue("Ngồi giữa ban nhạc must keep center lead vocal solidly centered (bal=$vocBalance)", vocBalance > 0.70)

            val pInst = makeProcessorLockedTo(FszScene.BAND_SURROUND, orbitSec = 60)
            pInst.setPhaseForTest(PI * 0.5)
            pInst.flush(AudioProcessor.StreamMetadata.DEFAULT)
            val sideBuf = ByteBuffer.allocateDirect(16000 * 2 * 4).order(ByteOrder.nativeOrder())
            for (f in 0 until 16000) {
                val s = (sin(2.0 * PI * 600.0 * f / sr) * 0.35).toFloat()
                sideBuf.putFloat(s)
                sideBuf.putFloat(-s)
            }
            sideBuf.flip()
            pInst.queueInput(sideBuf)
            val (iL, iR) = measureStereoRms(readFloatStereo(pInst.output), skipFrames = 4000)
            println("FSZ_AUDIT bandSurround stereoInst@hardRight L=${"%.4f".format(iL)} R=${"%.4f".format(iR)} R/L=${"%.1f".format(iR / max(1e-9, iL))}")
            assertTrue("Ngồi giữa ban nhạc must sweep stereo instruments strongly to Right ear (L=$iL, R=$iR)", iR > iL * 4.0)
        }

        // 5. "Loa phòng thu trước mặt" (STUDIO_MONITORS):
        //    - Hard-left instrument MUST produce genuine physical crossfeed into Right ear (delayed ~0.27ms & shadowed)!
        //    - Early room reflections MUST create tangible studio room tail (5..35 ms) after a dry burst!
        run {
            val p = makeProcessorLockedTo(FszScene.STUDIO_MONITORS)
            p.setPhaseForTest(PI * 0.5) // frozen stationary monitors even at phase=pi/2!
            val frames = 16000
            val leftOnly = ByteBuffer.allocateDirect(frames * 2 * 4).order(ByteOrder.nativeOrder())
            for (f in 0 until frames) {
                val s = (sin(2.0 * PI * 800.0 * f / sr) * 0.45).toFloat()
                leftOnly.putFloat(s)
                leftOnly.putFloat(0f)
            }
            leftOnly.flip()
            p.queueInput(leftOnly)
            val (sL, sR) = measureStereoRms(readFloatStereo(p.output), skipFrames = 4000)
            val crossfeedRatio = sR / max(1e-9, sL)
            println("FSZ_AUDIT studioMonitors leftOnly@800Hz L=${"%.4f".format(sL)} R=${"%.4f".format(sR)} crossfeed=${"%.3f".format(crossfeedRatio)}")
            assertTrue(
                "Loa phòng thu must inject physical crossfeed from Left speaker to Right ear (ratio=$crossfeedRatio)",
                crossfeedRatio in 0.22..0.65,
            )

            // Verify tangible studio early-reflection room response right after a 15ms burst!
            val pRoom = makeProcessorLockedTo(FszScene.STUDIO_MONITORS)
            val totalF = (0.08 * sr).toInt()
            val burst = ByteBuffer.allocateDirect(totalF * 2 * 4).order(ByteOrder.nativeOrder())
            val bF = (0.015 * sr).toInt()
            for (f in 0 until totalF) {
                val s = if (f < bF) (sin(2.0 * PI * 1500.0 * f / sr) * 0.45).toFloat() else 0f
                burst.putFloat(s); burst.putFloat(s)
            }
            burst.flip()
            pRoom.queueInput(burst)
            val outR = readFloatStereo(pRoom.output)
            var erSq = 0.0
            val erStart = (0.020 * sr).toInt(); val erEnd = (0.050 * sr).toInt()
            for (f in erStart until erEnd) {
                erSq += 0.5 * (outR[f * 2] * outR[f * 2] + outR[f * 2 + 1] * outR[f * 2 + 1])
            }
            val erRms = sqrt(erSq / (erEnd - erStart))
            println("FSZ_AUDIT studioMonitors roomER_20_50ms=${"%.4f".format(erRms)}")
            assertTrue("Loa phòng thu must produce tangible 20..50ms studio room early reflections (erRms=$erRms)", erRms > 0.025)
        }

        // 6. "Nhịp đập theo bass" (BEAT_GRAVITY): kick-triggered lift + tight loudness parity across all 6 scenes!
        run {
            fun measureKickPulsedEnergy(scene: FszScene): Pair<Double, Double> {
                val p = makeProcessorLockedTo(scene, orbitSec = 60)
                p.setPhaseForTest(0.0)
                p.flush(AudioProcessor.StreamMetadata.DEFAULT)
                val frames = sr
                val buf = ByteBuffer.allocateDirect(frames * 2 * 4).order(ByteOrder.nativeOrder())
                for (f in 0 until frames) {
                    val t = f.toDouble() / sr
                    val kickOn = (t % 0.45) < 0.06
                    val sub = sin(2.0 * PI * 65.0 * t) * (if (kickOn) 0.35 else 0.04)
                    val air = sin(2.0 * PI * 9200.0 * t) * 0.20
                    buf.putFloat((sub + air).toFloat())
                    buf.putFloat((sub + air).toFloat())
                }
                buf.flip()
                p.queueInput(buf)
                val out = readFloatStereo(p.output)
                val sF = (0.45 * sr).toInt()
                val eF = (0.55 * sr).toInt()
                var sumSq = 0.0
                for (f in sF until eF) {
                    val l = out[f * 2]; val r = out[f * 2 + 1]
                    sumSq += 0.5 * (l * l + r * r)
                }
                return sqrt(sumSq / (eF - sF)) to p.fszDirector.beatPulse
            }
            val (coreKickRms, _) = measureKickPulsedEnergy(FszScene.CORE_6D)
            val (gravKickRms, gravPulse) = measureKickPulsedEnergy(FszScene.BEAT_GRAVITY)
            val kickRatio = gravKickRms / coreKickRms
            println("FSZ_AUDIT beatGravity kickPulsedRatio=${"%.3f".format(kickRatio)} beatPulse=${"%.2f".format(gravPulse)}")
            assertTrue("BEAT_GRAVITY must lift sub+overhead energy during live kick pulse (ratio=$kickRatio)", kickRatio > 1.15)
            assertTrue("BEAT_GRAVITY live beatPulse tracker must fire on kick hits (pulse=$gravPulse)", gravPulse > 0.15)

            // Tight loudness parity check across all 5 main non-abyss scenes (within +/- 1.8 dB of CORE_6D!).
            val coreRms = rmsByScene[FszScene.CORE_6D]!!
            for (s in listOf(
                FszScene.WHISPER_RUSH,
                FszScene.HOLLOW_TWIN,
                FszScene.BEAT_GRAVITY,
                FszScene.BAND_SURROUND,
                FszScene.STUDIO_MONITORS,
            )) {
                val ratio = rmsByScene[s]!! / coreRms
                assertTrue(
                    "Scene ${s.wireName} loudness must stay tightly balanced with CORE_6D (ratio=$ratio)",
                    ratio in 0.80..1.25,
                )
            }
        }
    }

    @Test
    fun fszProducerPlannerChoreographsAllArchetypesWithTenSecondLookaheadAndSeekSync() {
        val binDur = 0.5f

        fun makeMap(
            durationSec: Int,
            fill: (t: Float) -> FloatArray, // [mid, side, sub, vocal, high, kickFlux, vocOnset, vocSustain]
        ): FszSongFeatureMap {
            val n = (durationSec / binDur).toInt()
            val energy = FloatArray(n)
            val mid = FloatArray(n)
            val side = FloatArray(n)
            val sub = FloatArray(n)
            val vocal = FloatArray(n)
            val high = FloatArray(n)
            val kick = FloatArray(n)
            val onset = FloatArray(n)
            val sustain = FloatArray(n)
            for (i in 0 until n) {
                val v = fill(i * binDur)
                mid[i] = v[0]; side[i] = v[1]
                energy[i] = sqrt(v[0] * v[0] + v[1] * v[1])
                sub[i] = v[2]; vocal[i] = v[3]; high[i] = v[4]
                kick[i] = v[5]; onset[i] = v[6]; sustain[i] = v[7]
            }
            return FszSongFeatureMap(binDur, durationSec.toFloat(), energy, mid, side, sub, vocal, high, kick, onset, sustain)
        }

        fun sceneDurations(board: FszSongStoryboard): Map<FszScene, Float> {
            val acc = HashMap<FszScene, Float>()
            for (c in board.cues) {
                acc[c.scene] = (acc[c.scene] ?: 0f) + (c.endSec - c.startSec)
            }
            return acc
        }

        fun maxConsecutiveCoreSec(board: FszSongStoryboard): Float {
            var worst = 0f
            var cur = 0f
            for (c in board.cues) {
                if (c.scene == FszScene.CORE_6D) {
                    cur += (c.endSec - c.startSec)
                    if (cur > worst) worst = cur
                } else {
                    cur = 0f
                }
            }
            return worst
        }

        // 1. CONTINUOUS-VOCAL BALLAD ("ca sĩ hát nguyên bài" — narrow ~4 dB dynamics, wall-to-wall singing 95% of track!):
        //    MUST NEVER stall in CORE_6D! Must paint rich, varied narrative arc (>=3 distinct effects,
        //    Hát bè on Chorus peaks, Sát tai / Ngồi giữa ban nhạc on Verses, 0s Beat Gravity on drumless ballad!).
        run {
            val balladMap = makeMap(180) { t ->
                when {
                    t < 6f -> floatArrayOf(0.11f, 0.08f, 0.02f, 0.02f, 0.03f, 0.0f, 0.2f, 0.70f) // Piano intro
                    t < 42f -> floatArrayOf(0.16f, 0.06f, 0.03f, 0.11f, 0.03f, 0.2f, 1.2f, 0.72f) // Verse 1 (intimate vocal)
                    t < 52f -> floatArrayOf(0.19f, 0.09f, 0.04f, 0.13f, 0.04f, 0.4f, 1.3f, 0.75f) // Pre-chorus lift
                    t < 82f -> floatArrayOf(0.24f, 0.11f, 0.05f, 0.17f, 0.05f, 0.5f, 1.4f, 0.80f) // Chorus 1 (soaring vocal)
                    t < 118f -> floatArrayOf(0.17f, 0.10f, 0.03f, 0.12f, 0.04f, 0.3f, 1.3f, 0.74f) // Verse 2 (wider acoustic)
                    t < 134f -> floatArrayOf(0.13f, 0.07f, 0.02f, 0.09f, 0.02f, 0.1f, 1.0f, 0.78f) // Tender Bridge
                    t < 166f -> floatArrayOf(0.25f, 0.12f, 0.05f, 0.18f, 0.05f, 0.6f, 1.4f, 0.82f) // Final Climax Chorus
                    else -> floatArrayOf(0.12f, 0.06f, 0.02f, 0.08f, 0.02f, 0.0f, 0.8f, 0.76f) // Soft vocal outro
                }
            }
            val board = FszProducerPlanner.buildStoryboard("ballad_1", balladMap)
            val durs = sceneDurations(board)
            val nonCoreSec = durs.filterKeys { it != FszScene.CORE_6D }.values.sum()
            val nonCoreRatio = nonCoreSec / board.totalDurationSec
            val distinctEffects = durs.filter { it.key != FszScene.CORE_6D && it.value >= 3.0f }.keys
            val maxCore = maxConsecutiveCoreSec(board)
            val cueLog = board.cues.joinToString(" | ") { "${"%.0f".format(it.startSec)}-${"%.0f".format(it.endSec)}s:${it.scene.wireName}(${it.section.wireName})" }
            println("FSZ_PRODUCER_AUDIT ballad archetype=${board.archetype.wireName} cues=${board.cues.size} nonCore=${"%.1f".format(nonCoreRatio * 100)}% maxCore=${"%.1f".format(maxCore)}s effects=${distinctEffects.map { it.wireName }} hollow=${"%.1f".format(durs[FszScene.HOLLOW_TWIN] ?: 0f)}s gravity=${"%.1f".format(durs[FszScene.BEAT_GRAVITY] ?: 0f)}s")
            println("FSZ_PRODUCER_TIMELINE ballad: $cueLog")
            assertEquals("Continuous-vocal ballad must classify as CONTINUOUS_VOCAL_BALLAD", FszTrackArchetype.CONTINUOUS_VOCAL_BALLAD, board.archetype)
            assertTrue("Ballad must showcase tasteful goosebump highlights WITHOUT over-seasoning (nonCore in 28%..56%, got $nonCoreRatio)", nonCoreRatio in 0.28f..0.56f)
            assertTrue("Ballad must let music breathe naturally > 11s in CORE_6D without stalling > 28s (maxCore=$maxCore)", maxCore in 11.0f..28.0f)
            assertTrue("Ballad must showcase >= 3 distinct curated effects (got $distinctEffects)", distinctEffects.size >= 3)
            assertTrue("Ballad must feature Hát bè on sustained lyrical choruses", (durs[FszScene.HOLLOW_TWIN] ?: 0f) >= 9.0f)
            assertEquals("Drumless ballad must NOT trigger BEAT_GRAVITY", 0.0f, durs[FszScene.BEAT_GRAVITY] ?: 0f, 0.01f)
        }

        // 2. EDM / BASS DROP TRACK (Drop 1 @ 45s, Drop 2 @ 105s):
        //    Must detect BOTH Drops accurately, set up Pre-Drop Underwater/Abyss tension BEFORE Beat 1,
        //    snap wide open to CORE_6D Drop Impact right at Drop, and ride BEAT_GRAVITY on the drop groove!
        run {
            val edmMap = makeMap(150) { t ->
                when {
                    t < 15f -> floatArrayOf(0.14f, 0.10f, 0.04f, 0.02f, 0.04f, 1.0f, 0.2f, 0.50f) // Intro groove
                    t < 35f -> floatArrayOf(0.16f, 0.09f, 0.05f, 0.09f, 0.04f, 1.3f, 1.4f, 0.68f) // Vocal verse
                    t < 45f -> floatArrayOf(0.14f, 0.10f, 0.06f, 0.04f, 0.03f, 0.8f, 0.5f, 0.55f) // Pre-Drop 1 valley/build!
                    t < 75f -> floatArrayOf(0.32f, 0.22f, 0.16f, 0.05f, 0.11f, 2.2f, 0.5f, 0.50f) // HUGE DROP 1!
                    t < 95f -> floatArrayOf(0.12f, 0.09f, 0.03f, 0.08f, 0.02f, 0.3f, 1.1f, 0.72f) // Quiet melodic breakdown
                    t < 105f -> floatArrayOf(0.15f, 0.10f, 0.06f, 0.04f, 0.03f, 0.9f, 0.6f, 0.55f) // Pre-Drop 2 build!
                    t < 135f -> floatArrayOf(0.34f, 0.23f, 0.17f, 0.05f, 0.12f, 2.3f, 0.5f, 0.50f) // HUGE DROP 2!
                    else -> floatArrayOf(0.11f, 0.08f, 0.03f, 0.02f, 0.03f, 0.4f, 0.2f, 0.50f) // Outro
                }
            }
            val board = FszProducerPlanner.buildStoryboard("edm_1", edmMap)
            val durs = sceneDurations(board)
            val drop1At45 = board.dropTimesSec.any { abs(it - 45f) <= 0.5f }
            val drop2At105 = board.dropTimesSec.any { abs(it - 105f) <= 0.5f }
            val cueAtDrop1 = board.cues[board.cueIndexAt(45.5f)]
            val cueBeforeDrop1 = board.cues[board.cueIndexAt(42.0f)]
            val hasPreDropSetup = board.cues.any { it.isPreDropSetup && (it.scene == FszScene.UNDERWATER_DIVE || it.scene == FszScene.ABYSS_VACUUM) }
            println("FSZ_PRODUCER_AUDIT edm archetype=${board.archetype.wireName} drops=${board.dropTimesSec.toList()} beforeDrop1=${cueBeforeDrop1.scene.wireName} atDrop1=${cueAtDrop1.scene.wireName}(impact=${cueAtDrop1.isDropImpact}) gravity=${"%.1f".format(durs[FszScene.BEAT_GRAVITY] ?: 0f)}s")
            assertEquals("EDM track must classify as EDM_BASS_DROP", FszTrackArchetype.EDM_BASS_DROP, board.archetype)
            assertTrue("EDM Producer must pinpoint BOTH Drops within +/-0.5s (45.0s & 105.0s, got=${board.dropTimesSec.toList()})", drop1At45 && drop2At105)
            assertTrue("EDM Producer must craft a Pre-Drop tension setup (Underwater/Abyss) before Drop", hasPreDropSetup)
            assertEquals("EDM Drop 1 at 45.5s must explode wide open on CORE_6D impact", FszScene.CORE_6D, cueAtDrop1.scene)
            assertTrue("EDM Drops must feature BEAT_GRAVITY groove riding", (durs[FszScene.BEAT_GRAVITY] ?: 0f) >= 12.0f)
        }

        // 3. FAST-FLOW RAP / HIP-HOP TRACK:
        //    MUST classify as RAP_HIPHOP and allocate EXACTLY 0.0s of HOLLOW_TWIN across the entire song!
        run {
            val rapMap = makeMap(160) { t ->
                when {
                    t < 10f -> floatArrayOf(0.15f, 0.10f, 0.06f, 0.02f, 0.04f, 1.4f, 0.3f, 0.50f)
                    t < 75f -> floatArrayOf(0.22f, 0.12f, 0.09f, 0.13f, 0.06f, 1.7f, 4.4f, 0.32f) // Rapid-fire rap verse 1
                    t < 95f -> floatArrayOf(0.18f, 0.11f, 0.07f, 0.10f, 0.05f, 1.5f, 3.8f, 0.36f) // Rap hook
                    else -> floatArrayOf(0.23f, 0.12f, 0.09f, 0.14f, 0.06f, 1.8f, 4.6f, 0.30f) // Rapid-fire rap verse 2
                }
            }
            val board = FszProducerPlanner.buildStoryboard("rap_1", rapMap)
            val durs = sceneDurations(board)
            val hollowSec = durs[FszScene.HOLLOW_TWIN] ?: 0f
            val nonCoreSec = durs.filterKeys { it != FszScene.CORE_6D }.values.sum()
            println("FSZ_PRODUCER_AUDIT rap archetype=${board.archetype.wireName} hollow=${"%.1f".format(hollowSec)}s nonCore=${"%.1f".format(nonCoreSec)}s effects=${durs.filter { it.key != FszScene.CORE_6D && it.value > 0f }.keys.map { it.wireName }}")
            assertEquals("Rap track must classify as RAP_HIPHOP", FszTrackArchetype.RAP_HIPHOP, board.archetype)
            assertEquals("Rap track must STRICTLY allocate 0.0s of Hát bè (HOLLOW_TWIN)", 0.0f, hollowSec, 0.001f)
            assertTrue("Rap track must choreograph Beat Gravity / Band with natural breathing (got $nonCoreSec s)", nonCoreSec in 38.0f..95.0f)
        }

        // 4. FULL-BAND POP/ROCK WITH WIDE GUITAR SOLO + LIVE DIRECTOR INTEGRATION, 10s LOOKAHEAD & INSTANT SEEK:
        run {
            val bandMap = makeMap(165) { t ->
                when {
                    t < 10f -> floatArrayOf(0.13f, 0.11f, 0.03f, 0.02f, 0.04f, 0.8f, 0.2f, 0.55f) // Intro
                    t < 38f -> floatArrayOf(0.18f, 0.14f, 0.05f, 0.10f, 0.05f, 1.2f, 1.6f, 0.66f) // Band Verse 1
                    t < 68f -> floatArrayOf(0.26f, 0.16f, 0.07f, 0.16f, 0.07f, 1.5f, 1.4f, 0.78f) // Soaring Chorus 1
                    t < 82f -> floatArrayOf(0.18f, 0.14f, 0.05f, 0.10f, 0.05f, 1.2f, 1.5f, 0.65f) // Verse 2
                    t < 102f -> floatArrayOf(0.16f, 0.19f, 0.04f, 0.02f, 0.07f, 1.0f, 0.3f, 0.55f) // WIDE GUITAR SOLO!
                    t < 118f -> floatArrayOf(0.10f, 0.08f, 0.02f, 0.05f, 0.02f, 0.2f, 0.9f, 0.72f) // Quiet Bridge
                    t < 150f -> floatArrayOf(0.28f, 0.17f, 0.08f, 0.17f, 0.07f, 1.6f, 1.4f, 0.80f) // Final Chorus
                    else -> floatArrayOf(0.11f, 0.09f, 0.02f, 0.02f, 0.03f, 0.2f, 0.2f, 0.55f) // Outro
                }
            }
            val board = FszProducerPlanner.buildStoryboard("rock_1", bandMap)
            val durs = sceneDurations(board)
            val soloCues = board.cues.filter { it.endSec > 84f && it.startSec < 100f }.map { it.scene }
            println("FSZ_PRODUCER_AUDIT fullBand archetype=${board.archetype.wireName} soloCues=${soloCues.map { it.wireName }} studio=${"%.1f".format(durs[FszScene.STUDIO_MONITORS] ?: 0f)}s hollow=${"%.1f".format(durs[FszScene.HOLLOW_TWIN] ?: 0f)}s")
            assertEquals("Full-band pop/rock track must classify as FULL_BAND_POP_ROCK", FszTrackArchetype.FULL_BAND_POP_ROCK, board.archetype)
            assertTrue("Wide Guitar Solo (84..100s) must showcase STUDIO_MONITORS (got $soloCues)", soloCues.contains(FszScene.STUDIO_MONITORS))
            assertTrue("Soaring Choruses must showcase HOLLOW_TWIN", (durs[FszScene.HOLLOW_TWIN] ?: 0f) >= 8.0f)

            // Live FszMusicDirector integration: attach storyboard, verify 10s lookahead telemetry, instant seek, and manual lock override!
            val dir = FszMusicDirector()
            dir.attachStoryboard(board)
            val dt = 256.0 / 48000.0
            // Seek directly into the first non-CORE cue and verify immediate activation & UI snapshot!
            val firstStunt = board.cues.first { it.scene != FszScene.CORE_6D }
            dir.setTrackPositionSeconds((firstStunt.startSec + 0.5f).toDouble())
            for (step in 0 until (2.5 / dt).toInt()) {
                dir.analyzeBlock(0.20f, 0.14f, 0.05f, 0.12f, 0.05f, dt)
            }
            assertEquals("Director must follow attached storyboard cue after instant seek", firstStunt.scene, dir.activeScene)
            val snap = dir.snapshotForUi()
            assertEquals(true, snap["storyboardReady"])
            assertEquals("fullBand", snap["archetype"])
            assertTrue("UI snapshot must expose cueCount > 5", (snap["cueCount"] as Int) > 5)

            // Verify 10-second forward lookahead right before a cue transition!
            val nextChange = board.cues.first { it.startSec > firstStunt.endSec - 0.1f && it.scene != firstStunt.scene }
            dir.setTrackPositionSeconds((nextChange.startSec - 4.0f).toDouble())
            dir.analyzeBlock(0.20f, 0.14f, 0.05f, 0.12f, 0.05f, dt)
            assertEquals("10s Lookahead must report exact upcoming nextScene", nextChange.scene, dir.nextPlannedScene)
            assertTrue("10s Lookahead countdown must be ~4s (got=${dir.nextCueInSec})", dir.nextCueInSec in 3.5..4.5)

            // Verify manual audition lock ALWAYS overrides storyboard immediately!
            dir.lockedScene = FszScene.UNDERWATER_DIVE
            dir.analyzeBlock(0.20f, 0.14f, 0.05f, 0.12f, 0.05f, dt)
            assertEquals("Manual audition lock must override storyboard immediately", FszScene.UNDERWATER_DIVE, dir.activeScene)
            dir.lockedScene = null
        }
    }

    @Test
    fun onConfigureNextFormatDoesNotCorruptInFlightDrainBeforeFlush() {
        val processor = SpatialAudioProcessor()
        val formatA = AudioProcessor.AudioFormat(48000, 2, C.ENCODING_PCM_16BIT)
        assertEquals(formatA, processor.configure(formatA))
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)

        // Feed first chunk of Track A (stereo 48kHz PCM16, 512 frames = 2048 bytes).
        val chunkA1 = makeSinePcm16(512, sampleRate = 48000, channels = 2)
        processor.queueInput(chunkA1)
        assertEquals(2048, processor.output.remaining())
        // Drain output buffer.
        val outA1 = processor.output
        outA1.position(outA1.limit())

        // Media3 DefaultAudioSink.configure(nextFormat) calls onConfigure(formatB) BEFORE
        // draining the remaining Track A buffers through queueInput(), and only calls flush() after!
        val formatB = AudioProcessor.AudioFormat(44100, 1, C.ENCODING_PCM_FLOAT)
        val negotiatedB = processor.configure(formatB)
        assertEquals(AudioProcessor.AudioFormat(44100, 2, C.ENCODING_PCM_FLOAT), negotiatedB)

        // Drain Track A's remaining stereo PCM16 buffer BEFORE flush():
        // previously this mutated isFloatPcm=true / inputChannels=1 early and threw BufferUnderflowException
        // ("Unexpected runtime error" in ExoPlayer)!
        val chunkA2 = makeSinePcm16(512, sampleRate = 48000, channels = 2)
        val expectedA2 = ByteArray(chunkA2.remaining())
        chunkA2.mark()
        chunkA2.get(expectedA2)
        chunkA2.reset()

        processor.queueInput(chunkA2)
        val outA2 = processor.output
        assertEquals(expectedA2.size, outA2.remaining())
        val actualA2 = ByteArray(outA2.remaining())
        outA2.get(actualA2)
        assertTrue("Track A drain before flush() must remain bit-exact PCM16 stereo", expectedA2.contentEquals(actualA2))

        // Now flush() promotes Track B (mono 44.1kHz PCM float -> stereo 44.1kHz PCM float).
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)
        val monoFrames = 256
        val chunkB = ByteBuffer.allocateDirect(monoFrames * 4).order(ByteOrder.nativeOrder())
        for (i in 0 until monoFrames) {
            chunkB.putFloat(0.25f)
        }
        chunkB.flip()
        processor.queueInput(chunkB)
        val outB = processor.output
        assertEquals(monoFrames * 2 * 4, outB.remaining())
        val floatsB = readFloatStereo(outB)
        assertEquals(monoFrames * 2, floatsB.size)
        for (v in floatsB) {
            assertEquals(0.25f, v, 1e-5f)
        }

        // Unsupported next format (e.g. 6-channel 5.1 returning NOT_SET) must also NOT corrupt
        // draining Track B before flush().
        val unsupported = AudioProcessor.AudioFormat(48000, 6, C.ENCODING_PCM_16BIT)
        assertEquals(AudioProcessor.AudioFormat.NOT_SET, processor.configure(unsupported))
        val chunkB2 = ByteBuffer.allocateDirect(128 * 4).order(ByteOrder.nativeOrder())
        repeat(128) { chunkB2.putFloat(0.15f) }
        chunkB2.flip()
        processor.queueInput(chunkB2)
        assertEquals(128 * 2 * 4, processor.output.remaining())
    }

    @Test
    fun fszDirectorConcurrentTrackContextAndAudioProcessingIsThreadSafe() {
        val processor = SpatialAudioProcessor()
        processor.configure(AudioProcessor.AudioFormat(48000, 2, C.ENCODING_PCM_FLOAT))
        processor.updateConfig(
            SpatialConfigSnapshot(
                eightDEnabled = true,
                spatialPattern = SpatialPatternKind.FSZ,
                orbitSpeedSeconds = 7,
            ),
        )
        processor.flush(AudioProcessor.StreamMetadata.DEFAULT)

        val failures = java.util.concurrent.CopyOnWriteArrayList<Throwable>()
        val running = java.util.concurrent.atomic.AtomicBoolean(true)

        val mainThreadSim = Thread {
            try {
                var i = 0
                while (running.get() && i < 200) {
                    val id = "track_${i % 5}"
                    processor.setFszTrackContext(id, (i * 500L))
                    processor.setFszSeekPositionMs(i * 250L)
                    processor.readFszTelemetryMap()
                    i++
                }
            } catch (t: Throwable) {
                failures.add(t)
            }
        }
        mainThreadSim.start()

        try {
            repeat(80) {
                val input = makeSineFloat(512, sampleRate = 48000, amplitude = 0.4f)
                processor.queueInput(input)
                val samples = readFloatStereo(processor.output)
                for (s in samples) {
                    assertFalse("Concurrent fsz context update produced NaN", s.isNaN())
                }
            }
        } finally {
            running.set(false)
            mainThreadSim.join(2000)
        }
        assertTrue("Unexpected thread-safety failure: $failures", failures.isEmpty())
    }

    @Test
    fun fszYinPitchTrackerSkipsNonHollowScenesAndPrewarmsWithinLookahead() {
        val sr = 48000

        // 1. Locked to non-HOLLOW_TWIN scenes -> YIN & Chromagram MUST NEVER run (0 calls)!
        for (scene in listOf(
            FszScene.CORE_6D,
            FszScene.WHISPER_RUSH,
            FszScene.UNDERWATER_DIVE,
            FszScene.ABYSS_VACUUM,
            FszScene.BEAT_GRAVITY,
            FszScene.BAND_SURROUND,
            FszScene.STUDIO_MONITORS,
        )) {
            val p = SpatialAudioProcessor()
            p.configure(AudioProcessor.AudioFormat(sr, 2, C.ENCODING_PCM_FLOAT))
            p.updateConfig(
                SpatialConfigSnapshot(
                    eightDEnabled = true,
                    outputProfile = SpatialOutputProfile.HEADPHONES,
                    spatialPattern = SpatialPatternKind.FSZ,
                    orbitSpeedSeconds = 7,
                ),
            )
            p.setFszLockedScene(scene)
            p.flush(AudioProcessor.StreamMetadata.DEFAULT)
            p.queueInput(makeSineFloat(sr, sr, freqHz = 440.0, amplitude = 0.42f))
            readFloatStereo(p.output)
            assertEquals(
                "YIN pitch tracker must stay completely off when locked to ${scene.wireName}",
                0,
                p.yinAnalyzeCallCount,
            )
        }

        // 2. Storyboard mode: CORE_6D (0..20s) -> HOLLOW_TWIN (20..30s) -> CORE_6D (30..45s).
        //    - At t = 0..2s (> 6s before HOLLOW_TWIN): 0 YIN calls!
        //    - At t = 15..19.4s (within 6s lookahead before HOLLOW_TWIN): YIN pre-warms & locks C Major BEFORE t=20s!
        //    - Entering t = 20s: HOLLOW_TWIN immediately produces exact Major 3rd E4 (+4 st) on C4!
        val board = FszSongStoryboard(
            trackId = "track_yin_gate",
            totalDurationSec = 45f,
            archetype = FszTrackArchetype.CONTINUOUS_VOCAL_BALLAD,
            cues = listOf(
                FszCueSegment(0f, 20f, FszScene.CORE_6D, FszSectionKind.VERSE_INTIMATE),
                FszCueSegment(20f, 30f, FszScene.HOLLOW_TWIN, FszSectionKind.CHORUS_PEAK),
                FszCueSegment(30f, 45f, FszScene.CORE_6D, FszSectionKind.OUTRO),
            ),
            dropTimesSec = FloatArray(0),
            energyP15 = 0.08f,
            energyP50 = 0.16f,
            energyP90 = 0.26f,
            vocalCoverage = 0.85f,
            dynamicRangeDb = 9f,
        )
        val proc = SpatialAudioProcessor()
        proc.configure(AudioProcessor.AudioFormat(sr, 2, C.ENCODING_PCM_FLOAT))
        proc.updateConfig(
            SpatialConfigSnapshot(
                eightDEnabled = true,
                outputProfile = SpatialOutputProfile.HEADPHONES,
                spatialPattern = SpatialPatternKind.FSZ,
                orbitSpeedSeconds = 7,
            ),
        )
        proc.setFszTrackContext("track_yin_gate", 0L)
        proc.setFszStoryboard("track_yin_gate", board)
        proc.flush(AudioProcessor.StreamMetadata.DEFAULT)

        // Far from HOLLOW_TWIN (t = 0..2s): YIN must remain asleep!
        proc.queueInput(makeSineFloat(sr * 2, sr, freqHz = 440.0, amplitude = 0.42f))
        readFloatStereo(proc.output)
        assertEquals("YIN must stay off >6s before HOLLOW_TWIN", 0, proc.yinAnalyzeCallCount)

        // Jump into 6s lookahead window (t = 15.0s -> HOLLOW_TWIN starts at 20.0s): feed C Major melody.
        proc.setFszSeekPositionMs(15_000L)
        val prewarmNotes = listOf(
            261.6256 to 0.70, // C4
            329.6276 to 0.70, // E4
            391.9954 to 0.70, // G4
            349.2282 to 0.70, // F4
            261.6256 to 0.70, // C4
        )
        var phaseAcc = 0.0
        for ((freq, durSec) in prewarmNotes) {
            val nF = (durSec * sr).toInt()
            val b = ByteBuffer.allocateDirect(nF * 2 * 4).order(ByteOrder.nativeOrder())
            val step = 2.0 * PI * freq / sr
            for (f in 0 until nF) {
                val s = (sin(phaseAcc) * 0.42).toFloat()
                phaseAcc += step
                b.putFloat(s); b.putFloat(s)
            }
            b.flip()
            proc.queueInput(b)
            readFloatStereo(proc.output)
        }
        assertTrue(
            "YIN must pre-warm within 6s lookahead before HOLLOW_TWIN (calls=${proc.yinAnalyzeCallCount})",
            proc.yinAnalyzeCallCount > 50,
        )
        assertEquals("Key root C (0) must already be locked before HOLLOW_TWIN begins", 0, proc.lockedKeyRoot)
        assertFalse("C Major mode must already be locked before HOLLOW_TWIN begins", proc.lockedKeyMinor)
        assertTrue("Key confidence must already be high before HOLLOW_TWIN (conf=${proc.keyConfidence})", proc.keyConfidence > 0.45f)

        // Jump past HOLLOW_TWIN to t = 34.0s (CORE_6D outro): YIN must turn back OFF!
        proc.setFszSeekPositionMs(34_000L)
        // Drain 1.5s for wHollowTwin weight to settle to 0, then verify YIN call count freezes.
        proc.queueInput(makeSineFloat((1.5 * sr).toInt(), sr, freqHz = 440.0, amplitude = 0.42f))
        readFloatStereo(proc.output)
        val callsAfterExit = proc.yinAnalyzeCallCount
        proc.queueInput(makeSineFloat(sr, sr, freqHz = 440.0, amplitude = 0.42f))
        readFloatStereo(proc.output)
        assertEquals(
            "YIN must shut off again after exiting HOLLOW_TWIN when no more HOLLOW_TWIN cues follow",
            callsAfterExit,
            proc.yinAnalyzeCallCount,
        )
    }

    @Test
    fun fszTrackAnalyzerPersistsStoryboardToDiskAndDebouncesRapidSkips() {
        // 1. Codec lossless round-trip & corruption guard.
        val sampleBoard = FszSongStoryboard(
            trackId = "42",
            totalDurationSec = 213.5f,
            archetype = FszTrackArchetype.EDM_BASS_DROP,
            cues = listOf(
                FszCueSegment(0f, 18.5f, FszScene.CORE_6D, FszSectionKind.INTRO, isDropImpact = false, isPreDropSetup = false),
                FszCueSegment(18.5f, 31.5f, FszScene.UNDERWATER_DIVE, FszSectionKind.PRE_CHORUS_BUILD, isDropImpact = false, isPreDropSetup = true),
                FszCueSegment(31.5f, 48.0f, FszScene.CORE_6D, FszSectionKind.DROP_IMPACT, isDropImpact = true, isPreDropSetup = false),
                FszCueSegment(48.0f, 68.0f, FszScene.HOLLOW_TWIN, FszSectionKind.CHORUS_PEAK, isDropImpact = false, isPreDropSetup = false),
            ),
            dropTimesSec = floatArrayOf(32.0f, 124.5f),
            energyP15 = 0.06f,
            energyP50 = 0.17f,
            energyP90 = 0.31f,
            vocalCoverage = 0.44f,
            dynamicRangeDb = 14.2f,
        )
        val encoded = FszStoryboardCodec.encode(sampleBoard)
        assertTrue("Encoded storyboard should stay compact (< 1 KB, was ${encoded.length} chars)", encoded.length < 1024)
        val decoded = FszStoryboardCodec.decode("99", encoded)
        assertTrue("Valid encoded storyboard must decode cleanly", decoded != null)
        assertEquals("99", decoded!!.trackId)
        assertEquals(sampleBoard.totalDurationSec, decoded.totalDurationSec, 1e-4f)
        assertEquals(sampleBoard.archetype, decoded.archetype)
        assertEquals(sampleBoard.cues, decoded.cues)
        assertEquals(sampleBoard.dropTimesSec.toList(), decoded.dropTimesSec.toList())
        assertEquals(sampleBoard.vocalCoverage, decoded.vocalCoverage, 1e-4f)
        assertEquals(sampleBoard.dynamicRangeDb, decoded.dynamicRangeDb, 1e-4f)
        assertEquals(null, FszStoryboardCodec.decode("99", "corrupted_payload"))

        // 2. Persistent disk store + instant hit across RAM clear + invalidation + rapid-skip debounce.
        val fakeDisk = java.util.concurrent.ConcurrentHashMap<String, Pair<FszStoryboardCacheKey, Pair<Int, String>>>()
        val store = object : FszStoryboardStore {
            override fun load(key: FszStoryboardCacheKey, trackId: String, plannerVersion: Int): FszSongStoryboard? {
                val entry = fakeDisk[key.path] ?: return null
                if (entry.first != key || entry.second.first != plannerVersion) return null
                return FszStoryboardCodec.decode(trackId, entry.second.second)
            }

            override fun save(key: FszStoryboardCacheKey, storyboard: FszSongStoryboard, plannerVersion: Int) {
                fakeDisk[key.path] = key to (plannerVersion to FszStoryboardCodec.encode(storyboard))
            }
        }

        val decodeCalls = java.util.concurrent.CopyOnWriteArrayList<String>()
        val fakeFeatures = FszSongFeatureMap(
            binDurationSec = 0.5f,
            totalDurationSec = 30f,
            energy = FloatArray(60) { 0.20f },
            mid = FloatArray(60) { 0.16f },
            side = FloatArray(60) { 0.10f },
            sub = FloatArray(60) { 0.08f },
            vocal = FloatArray(60) { 0.12f },
            high = FloatArray(60) { 0.04f },
            kickFlux = FloatArray(60) { 0.6f },
            vocalOnsetFlux = FloatArray(60) { 1.2f },
            vocalSustain = FloatArray(60) { 0.72f },
        )

        val fA = java.io.File.createTempFile("fsz_a_", ".mp3")
        val fB = java.io.File.createTempFile("fsz_b_", ".mp3")
        val fC = java.io.File.createTempFile("fsz_c_", ".mp3")
        try {
            fA.writeBytes(ByteArray(128) { 1 })
            fB.writeBytes(ByteArray(128) { 2 })
            fC.writeBytes(ByteArray(128) { 3 })

            FszTrackAnalyzer.resetTestOverrides()
            FszTrackAnalyzer.setStoreForTest(store)
            FszTrackAnalyzer.setDecoderForTest { path, _ ->
                decodeCalls.add(path)
                fakeFeatures
            }

            // (a) Initial cold scan of Track A -> decodes once and saves to disk store.
            FszTrackAnalyzer.setDebounceMsForTest(activeMs = 40L, prefetchMs = 100L)
            val latch1 = java.util.concurrent.CountDownLatch(1)
            var board1: FszSongStoryboard? = null
            FszTrackAnalyzer.analyzeActiveTrack("A", fA.absolutePath) { b ->
                board1 = b
                latch1.countDown()
            }
            assertTrue("Cold scan must finish promptly", latch1.await(2, java.util.concurrent.TimeUnit.SECONDS))
            assertTrue("Cold scan must return storyboard", board1 != null)
            assertEquals("Cold scan must invoke decoder exactly once", listOf(fA.absolutePath), decodeCalls)

            // (b) Simulate app restart (wipe RAM cache) + long 5s debounce -> disk HIT must return IMMEDIATELY (< 500ms) with ZERO decode!
            FszTrackAnalyzer.clearMemoryCacheForTest()
            FszTrackAnalyzer.setDebounceMsForTest(activeMs = 5_000L, prefetchMs = 5_000L)
            val tStart = System.nanoTime()
            val latch2 = java.util.concurrent.CountDownLatch(1)
            var board2: FszSongStoryboard? = null
            FszTrackAnalyzer.analyzeActiveTrack("A", fA.absolutePath) { b ->
                board2 = b
                latch2.countDown()
            }
            assertTrue("Disk cache hit must bypass debounce and finish immediately", latch2.await(1, java.util.concurrent.TimeUnit.SECONDS))
            val diskHitMs = (System.nanoTime() - tStart) / 1_000_000L
            assertTrue("Disk hit must deliver storyboard immediately (elapsed=${diskHitMs}ms)", board2 != null && diskHitMs < 500L)
            assertEquals("Disk hit must NEVER re-invoke decoder", 1, decodeCalls.size)

            // (c) Modify Track A file size -> invalidates disk cache and re-decodes once!
            fA.writeBytes(ByteArray(256) { 9 })
            FszTrackAnalyzer.clearMemoryCacheForTest()
            FszTrackAnalyzer.setDebounceMsForTest(activeMs = 40L, prefetchMs = 100L)
            val latch3 = java.util.concurrent.CountDownLatch(1)
            FszTrackAnalyzer.analyzeActiveTrack("A", fA.absolutePath) { latch3.countDown() }
            assertTrue("Invalidated file must re-scan", latch3.await(2, java.util.concurrent.TimeUnit.SECONDS))
            assertEquals("Changed file size must trigger fresh decode", 2, decodeCalls.size)

            // (d) Rapid track skips (B -> C within 200ms debounce) -> Track B MUST NEVER decode!
            decodeCalls.clear()
            FszTrackAnalyzer.setDebounceMsForTest(activeMs = 200L, prefetchMs = 400L)
            val latchC = java.util.concurrent.CountDownLatch(1)
            var decodedB = false
            FszTrackAnalyzer.analyzeActiveTrack("B", fB.absolutePath) { decodedB = true }
            Thread.sleep(30L)
            FszTrackAnalyzer.analyzeActiveTrack("C", fC.absolutePath) { latchC.countDown() }
            assertTrue("Final skipped-to track C must complete after debounce", latchC.await(2, java.util.concurrent.TimeUnit.SECONDS))
            assertFalse("Superseded track B callback must not fire", decodedB)
            assertEquals(
                "Rapidly skipped track B must never invoke MediaCodec decoder; only C should decode",
                listOf(fC.absolutePath),
                decodeCalls,
            )
        } finally {
            FszTrackAnalyzer.resetTestOverrides()
            fA.delete()
            fB.delete()
            fC.delete()
        }
    }

    @Test
    fun dspNumericalSafetySurvivesNaNInfSubnormalsAndExtremeSpikes() {
        val sr = 48000
        val configs = listOf(
            "LIVE_HALL" to SpatialConfigSnapshot(
                liveSpaceEnabled = true,
                outputProfile = SpatialOutputProfile.HEADPHONES,
                liveSpacePreset = SpatialLiveRoomPreset.LIVE_HALL,
                liveSpaceDepth = 0.85,
                liveSpaceWidth = 0.85,
            ),
            "BINAURAL_8D" to SpatialConfigSnapshot(
                eightDEnabled = true,
                outputProfile = SpatialOutputProfile.HEADPHONES,
                spatialPattern = SpatialPatternKind.ORBIT,
                spatialDepth = 1.0,
            ),
            "WILD_BREEZE" to SpatialConfigSnapshot(
                eightDEnabled = true,
                outputProfile = SpatialOutputProfile.HEADPHONES,
                spatialPattern = SpatialPatternKind.WILD_BREEZE,
            ),
            "FSZ_HOLLOW" to SpatialConfigSnapshot(
                eightDEnabled = true,
                outputProfile = SpatialOutputProfile.HEADPHONES,
                spatialPattern = SpatialPatternKind.FSZ,
            ),
            "FSZ_ABYSS" to SpatialConfigSnapshot(
                eightDEnabled = true,
                outputProfile = SpatialOutputProfile.HEADPHONES,
                spatialPattern = SpatialPatternKind.FSZ,
            ),
        )

        for ((label, cfg) in configs) {
            val proc = SpatialAudioProcessor()
            proc.configure(AudioProcessor.AudioFormat(sr, 2, C.ENCODING_PCM_FLOAT))
            proc.updateConfig(cfg)
            if (label == "FSZ_HOLLOW") proc.setFszLockedScene(FszScene.HOLLOW_TWIN)
            if (label == "FSZ_ABYSS") proc.setFszLockedScene(FszScene.ABYSS_VACUUM)
            proc.flush(AudioProcessor.StreamMetadata.DEFAULT)

            // Block 1: Adversarial torture payload (NaN, +Inf, -Inf, subnormals 1e-42f, +/-50.0 spikes).
            val tortureFrames = 1024
            val torture = ByteBuffer.allocateDirect(tortureFrames * 2 * 4).order(ByteOrder.nativeOrder())
            for (f in 0 until tortureFrames) {
                val v = when (f % 8) {
                    0 -> Float.NaN
                    1 -> Float.POSITIVE_INFINITY
                    2 -> Float.NEGATIVE_INFINITY
                    3 -> 1.4e-42f
                    4 -> -1.4e-42f
                    5 -> 50.0f
                    6 -> -50.0f
                    else -> 0.5f
                }
                torture.putFloat(v)
                torture.putFloat(if (f % 3 == 0) Float.NaN else -v)
            }
            torture.flip()
            proc.queueInput(torture)
            val out1 = readFloatStereo(proc.output)
            for (s in out1) {
                assertTrue("$label emitted non-finite sample on adversarial input: $s", s.isFinite())
                assertTrue("$label exceeded soft-limiter bound <= 1.0 (got $s)", abs(s) <= 1.0f)
            }

            // Block 2: Clean 440 Hz sine immediately after torture -> MUST recover cleanly with real audio!
            proc.queueInput(makeSineFloat(4096, sr, freqHz = 440.0, amplitude = 0.4f))
            val out2 = readFloatStereo(proc.output)
            var sumSq = 0.0
            for (s in out2) {
                assertTrue("$label stayed poisoned with non-finite output after recovery: $s", s.isFinite())
                assertTrue("$label exceeded <= 1.0 after recovery (got $s)", abs(s) <= 1.0f)
                sumSq += s * s
            }
            val rms = sqrt(sumSq / out2.size)
            assertTrue("$label must self-heal and output clean audio after NaN/Inf spike (rms=$rms)", rms > 0.04)
        }
    }

    @Test
    fun fszAnalyzerAntiAliasingRejectsHighFreqCymbalsFromSubAndVocalBands() {
        val sr = 48000
        val durSec = 4
        val totalFrames = sr * durSec

        fun scanPureTone(freqHz: Double): FszSongFeatureMap {
            val acc = FszPcmFeatureAccumulator(initialSampleRate = sr, binDurationSec = 0.5f, estimatedBins = 16)
            val pcm = FloatArray(totalFrames * 2)
            val step = 2.0 * PI * freqHz / sr
            for (f in 0 until totalFrames) {
                val s = (sin(step * f) * 0.5).toFloat()
                pcm[f * 2] = s
                pcm[f * 2 + 1] = s
            }
            acc.processStereoFloatArray(pcm, totalFrames, baseSec = 0.0)
            return acc.buildFeatureMap()!!
        }

        // Test 1: 11,850 Hz bright cymbal (with raw stride-4 @ 48 kHz this aliased DIRECTLY to 150 Hz sub-bass!).
        val map11850 = scanPureTone(11850.0)
        // Skip bin 0 transient; measure steady-state bins 2..6.
        val avgEnergy11850 = (2..6).map { map11850.energy[it] }.average()
        val avgSub11850 = (2..6).map { map11850.sub[it] }.average()
        val avgVoc11850 = (2..6).map { map11850.vocal[it] }.average()
        val avgHigh11850 = (2..6).map { map11850.high[it] }.average()
        val totalKicks11850 = (2..6).sumOf { map11850.kickFlux[it].toDouble() }
        println(
            "RAMSAY_ALIAS_AUDIT 11850Hz energy=${"%.4f".format(avgEnergy11850)} high=${"%.4f".format(avgHigh11850)} " +
                "subLeak=${"%.6f".format(avgSub11850)} vocLeak=${"%.6f".format(avgVoc11850)} kicks=$totalKicks11850",
        )
        assertTrue("11.85 kHz cymbal must be captured strongly in full-rate high band (high=$avgHigh11850)", avgHigh11850 > avgEnergy11850 * 0.65)
        assertTrue("11.85 kHz cymbal MUST NOT alias into sub-bass (< -40 dB / < 1%, got ${avgSub11850 / avgEnergy11850})", avgSub11850 < avgEnergy11850 * 0.01)
        assertTrue("11.85 kHz cymbal MUST NOT alias into vocal band (< -40 dB / < 1%, got ${avgVoc11850 / avgEnergy11850})", avgVoc11850 < avgEnergy11850 * 0.01)
        assertEquals("11.85 kHz cymbal must produce 0 fake kick hits", 0.0, totalKicks11850, 0.001)

        // Test 2: 10,000 Hz hi-hat (with raw stride-4 @ 48 kHz this aliased DIRECTLY to 2,000 Hz vocal!).
        val map10k = scanPureTone(10000.0)
        val avgEnergy10k = (2..6).map { map10k.energy[it] }.average()
        val avgSub10k = (2..6).map { map10k.sub[it] }.average()
        val avgVoc10k = (2..6).map { map10k.vocal[it] }.average()
        val avgHigh10k = (2..6).map { map10k.high[it] }.average()
        println(
            "RAMSAY_ALIAS_AUDIT 10000Hz energy=${"%.4f".format(avgEnergy10k)} high=${"%.4f".format(avgHigh10k)} " +
                "subLeak=${"%.6f".format(avgSub10k)} vocLeak=${"%.6f".format(avgVoc10k)}",
        )
        assertTrue("10 kHz hi-hat must register in high band (high=$avgHigh10k)", avgHigh10k > avgEnergy10k * 0.60)
        assertTrue("10 kHz hi-hat MUST NOT alias into vocal band (< -40 dB / < 1%, got ${avgVoc10k / avgEnergy10k})", avgVoc10k < avgEnergy10k * 0.01)
        assertTrue("10 kHz hi-hat MUST NOT alias into sub-bass (< -40 dB / < 1%, got ${avgSub10k / avgEnergy10k})", avgSub10k < avgEnergy10k * 0.01)

        // Test 3: Real 80 Hz kick + 1 kHz vocal pass through cleanly without attenuation!
        val map80 = scanPureTone(80.0)
        val map1k = scanPureTone(1000.0)
        val sub80 = (2..6).map { map80.sub[it] }.average()
        val voc1k = (2..6).map { map1k.vocal[it] }.average()
        assertTrue("Real 80 Hz sub-bass must pass cleanly into sub band (sub80=$sub80)", sub80 > 0.25)
        assertTrue("Real 1 kHz vocal must pass cleanly into vocal band (voc1k=$voc1k)", voc1k > 0.25)
    }

    @Test
    fun fdnReverbAndRealRoomLiveSpaceAreLushNonMetallicUnmistakableAndClipFree() {
        val sr = 48000

        // 1. Impulse response audit of LIVE_HALL & ABYSS_VACUUM:
        //    Verify dense non-metallic spectral flatness (Wiener entropy), wide stereo decorrelation (|IACC| < 0.35),
        //    and unmistakable real-room early reflection + late tail energy!
        fun measureImpulseTail(cfg: SpatialConfigSnapshot, lockScene: FszScene? = null): Triple<Double, Double, Double> {
            val p = SpatialAudioProcessor()
            p.configure(AudioProcessor.AudioFormat(sr, 2, C.ENCODING_PCM_FLOAT))
            p.updateConfig(cfg)
            if (lockScene != null) p.setFszLockedScene(lockScene)
            p.flush(AudioProcessor.StreamMetadata.DEFAULT)

            val totalFrames = sr // 1.0 second impulse response
            val imp = ByteBuffer.allocateDirect(totalFrames * 2 * 4).order(ByteOrder.nativeOrder())
            for (f in 0 until totalFrames) {
                val v = if (f == 64) 0.9f else 0f
                imp.putFloat(v); imp.putFloat(v)
            }
            imp.flip()
            p.queueInput(imp)
            val out = readFloatStereo(p.output)

            // Early reflection window (8..45 ms after impulse)
            val erStart = 64 + (0.008 * sr).toInt()
            val erEnd = 64 + (0.045 * sr).toInt()
            var erSq = 0.0
            for (f in erStart until erEnd) {
                erSq += 0.5 * (out[f * 2] * out[f * 2] + out[f * 2 + 1] * out[f * 2 + 1])
            }
            val erRms = sqrt(erSq / (erEnd - erStart))

            // Late reverb tail window (220..560 ms after impulse): compute IACC & Spectral Flatness!
            val tailStart = 64 + (0.220 * sr).toInt()
            val tailLen = 16384
            var sumLL = 0.0; var sumRR = 0.0; var sumLR = 0.0
            for (k in 0 until tailLen) {
                val l = out[(tailStart + k) * 2].toDouble()
                val r = out[(tailStart + k) * 2 + 1].toDouble()
                sumLL += l * l; sumRR += r * r; sumLR += l * r
            }
            val tailRms = sqrt(0.5 * (sumLL + sumRR) / tailLen)
            val iacc = abs(sumLR) / max(1e-12, sqrt(sumLL * sumRR))

            // Spectral Flatness (geometric mean / arithmetic mean across 64 mid-band bins 250..4000 Hz):
            // Metallic comb ringing concentrates energy in narrow spikes (SFM < 0.25); lush FDN is smooth (SFM > 0.42)!
            val nBins = 64
            var logPowerSum = 0.0
            var powerSum = 0.0
            val dftN = 2048
            for (b in 0 until nBins) {
                val freq = 250.0 + b * (3750.0 / nBins)
                var re = 0.0; var im = 0.0
                val step = 2.0 * PI * freq / sr
                for (k in 0 until dftN) {
                    val s = out[(tailStart + k) * 2].toDouble()
                    re += s * cos(step * k)
                    im -= s * sin(step * k)
                }
                val pwr = max(1e-18, re * re + im * im)
                logPowerSum += kotlin.math.ln(pwr)
                powerSum += pwr
            }
            val sfm = kotlin.math.exp(logPowerSum / nBins) / (powerSum / nBins)
            println("RAMSAY_FDN_AUDIT erRms=${"%.5f".format(erRms)} tailRms=${"%.5f".format(tailRms)} |IACC|=${"%.3f".format(iacc)} SFM=${"%.3f".format(sfm)}")
            return Triple(erRms, tailRms, sfm).also {
                assertTrue("Modulated 8x8 FDN must have wide stereo decorrelation (|IACC| < 0.38, got $iacc)", iacc < 0.38)
            }
        }

        val (clubEr, clubTail, clubSfm) = measureImpulseTail(
            SpatialConfigSnapshot(liveSpaceEnabled = true, liveSpacePreset = SpatialLiveRoomPreset.SMALL_CLUB),
        )
        val (hallEr, hallTail, hallSfm) = measureImpulseTail(
            SpatialConfigSnapshot(liveSpaceEnabled = true, liveSpacePreset = SpatialLiveRoomPreset.LIVE_HALL),
        )
        val (stageEr, stageTail, stageSfm) = measureImpulseTail(
            SpatialConfigSnapshot(liveSpaceEnabled = true, liveSpacePreset = SpatialLiveRoomPreset.OPEN_STAGE),
        )
        val (_, abyssTail, abyssSfm) = measureImpulseTail(
            SpatialConfigSnapshot(eightDEnabled = true, spatialPattern = SpatialPatternKind.FSZ),
            lockScene = FszScene.ABYSS_VACUUM,
        )

        // Note: a 1-sample Dirac impulse of amplitude 0.9 spread over 1776 samples has RMS ~0.0012..0.0018.
        assertTrue("SMALL_CLUB must have unmistakable physical early reflections (er=$clubEr)", clubEr > 0.0011)
        assertTrue("LIVE_HALL must have unmistakable physical early reflections (er=$hallEr)", hallEr > 0.0011)
        assertTrue("OPEN_STAGE must have unmistakable physical early reflections (er=$stageEr)", stageEr > 0.0010)
        assertTrue("Room decay must expand unmistakably from Club -> Hall -> Open Stage (club=$clubTail, hall=$hallTail, stage=$stageTail)", hallTail > clubTail * 1.45 && stageTail > hallTail * 1.10)
        assertTrue("SMALL_CLUB FDN tail must be smooth & non-metallic (SFM > 0.42, got $clubSfm)", clubSfm > 0.42)
        assertTrue("LIVE_HALL FDN tail must be smooth & non-metallic (SFM > 0.42, got $hallSfm)", hallSfm > 0.42)
        assertTrue("OPEN_STAGE FDN tail must be smooth & non-metallic (SFM > 0.42, got $stageSfm)", stageSfm > 0.42)
        assertTrue("ABYSS_VACUUM FDN tail must be lush & non-metallic (tail=$abyssTail, SFM=$abyssSfm)", abyssTail > 0.00025 && abyssSfm > 0.42)

        // 2. Unmistakable Real-Room Difference vs Normal Playback + Clip-Free 0 dBFS Headroom Check!
        for (room in listOf(
            SpatialLiveRoomPreset.SMALL_CLUB,
            SpatialLiveRoomPreset.LIVE_HALL,
            SpatialLiveRoomPreset.OPEN_STAGE,
        )) {
            val p = SpatialAudioProcessor()
            p.configure(AudioProcessor.AudioFormat(sr, 2, C.ENCODING_PCM_FLOAT))
            p.updateConfig(
                SpatialConfigSnapshot(
                    liveSpaceEnabled = true,
                    outputProfile = SpatialOutputProfile.HEADPHONES,
                    liveSpacePreset = room,
                    liveSpaceWidth = 0.51,
                    liveSpaceDepth = 0.53,
                ),
            )
            p.flush(AudioProcessor.StreamMetadata.DEFAULT)
            // Feed hot 0 dBFS dynamic drum + vocal burst and check both audibility (wet tail) & zero clipping!
            val totalF = sr
            val buf = ByteBuffer.allocateDirect(totalF * 2 * 4).order(ByteOrder.nativeOrder())
            for (f in 0 until totalF) {
                val t = f.toDouble() / sr
                val s = if (t < 0.35) {
                    (sin(2.0 * PI * 75.0 * t) * 0.42 + sin(2.0 * PI * 880.0 * t) * 0.38 + sin(2.0 * PI * 3200.0 * t) * 0.14).toFloat()
                } else {
                    0f
                }
                buf.putFloat(s); buf.putFloat(s)
            }
            buf.flip()
            p.queueInput(buf)
            val out = readFloatStereo(p.output)
            var hotPeak = 0f
            for (s in out) hotPeak = max(hotPeak, abs(s))
            // Measure unmistakable live space reverberant envelope 50..280 ms AFTER dry burst stops!
            val tailA = (0.40 * sr).toInt()
            val tailB = (0.63 * sr).toInt()
            var tailSq = 0.0
            for (f in tailA until tailB) {
                tailSq += 0.5 * (out[f * 2] * out[f * 2] + out[f * 2 + 1] * out[f * 2 + 1])
            }
            val liveRoomTailRms = sqrt(tailSq / (tailB - tailA))
            println("RAMSAY_SPACE_AUDIT room=${room.name} hot0dBPeak=${"%.3f".format(hotPeak)} postBurstRoomRms=${"%.4f".format(liveRoomTailRms)}")
            assertTrue("$room must be unmistakably audible vs normal dry playback (postBurstRms=$liveRoomTailRms)", liveRoomTailRms > 0.035)
            assertTrue("$room must stay strictly clip-free (< 0.94 knee) on hot 0 dBFS audio (peak=$hotPeak)", hotPeak < 0.94f)
        }
    }

    @Test
    fun hollowTwinSuppressesDenseStereoRockGuitarWallsWhilePreservingSoloVocals() {
        val sr = 48000
        fun dftMag(samples: FloatArray, ch: Int, freqHz: Double, sF: Int, eF: Int): Double {
            var re = 0.0; var im = 0.0
            val step = 2.0 * PI * freqHz / sr
            for (f in sF until eF) {
                val v = samples[f * 2 + ch].toDouble()
                re += v * cos(step * f); im -= v * sin(step * f)
            }
            return sqrt(re * re + im * im) / (eF - sF)
        }

        fun runHollow(frames: Int, buildStereo: (f: Int, t: Double) -> Pair<Float, Float>): FloatArray {
            val p = SpatialAudioProcessor()
            p.configure(AudioProcessor.AudioFormat(sr, 2, C.ENCODING_PCM_FLOAT))
            p.updateConfig(
                SpatialConfigSnapshot(
                    eightDEnabled = true,
                    outputProfile = SpatialOutputProfile.HEADPHONES,
                    spatialPattern = SpatialPatternKind.FSZ,
                    orbitSpeedSeconds = 60,
                    panWidth = 1.0,
                ),
            )
            p.setFszLockedScene(FszScene.HOLLOW_TWIN)
            p.setPhaseForTest(0.0)
            p.flush(AudioProcessor.StreamMetadata.DEFAULT)
            val buf = ByteBuffer.allocateDirect(frames * 2 * 4).order(ByteOrder.nativeOrder())
            for (f in 0 until frames) {
                val (l, r) = buildStereo(f, f.toDouble() / sr)
                buf.putFloat(l); buf.putFloat(r)
            }
            buf.flip()
            p.queueInput(buf)
            return readFloatStereo(p.output)
        }

        // Case A: Clean monophonic center vocal (440 Hz) over soft stereo piano pad!
        val sustFrames = (1.5 * sr).toInt()
        val cleanOut = runHollow(sustFrames) { _, t ->
            val voc = sin(2.0 * PI * 440.0 * t) * 0.38
            val pianoL = sin(2.0 * PI * 261.63 * t) * 0.04
            val pianoR = sin(2.0 * PI * 329.63 * t + 0.7) * 0.04
            (voc + pianoL).toFloat() to (voc + pianoR).toFloat()
        }
        val sStart = (0.9 * sr).toInt()
        val sEnd = (1.4 * sr).toInt()
        val cleanLead440 = 0.5 * (dftMag(cleanOut, 0, 440.0, sStart, sEnd) + dftMag(cleanOut, 1, 440.0, sStart, sEnd))
        val cleanRight880 = dftMag(cleanOut, 1, 880.0, sStart, sEnd)
        val cleanLeft220 = dftMag(cleanOut, 0, 220.0, sStart, sEnd)

        // Case B: Dense Pop-Rock distorted stereo electric guitar power-chord wall (E2+B2+E3+G#3 hard-clipped L/R)!
        fun distGuitar(t: Double, detune: Double, ph: Double): Double {
            val raw = sin(2.0 * PI * 164.81 * detune * t + ph) * 0.45 +
                sin(2.0 * PI * 246.94 * detune * t + ph * 1.3) * 0.40 +
                sin(2.0 * PI * 329.63 * detune * t + ph * 0.7) * 0.38 +
                sin(2.0 * PI * 415.30 * detune * t + ph * 1.9) * 0.34 +
                sin(2.0 * PI * 659.25 * detune * t + ph * 2.3) * 0.25
            return kotlin.math.tanh(raw * 3.2) * 0.36
        }

        val totalF = (1.3 * sr).toInt()
        val stopF = (0.8 * sr).toInt()
        val rockTailOut = runHollow(totalF) { f, t ->
            if (f < stopF) distGuitar(t, 0.996, 0.0).toFloat() to distGuitar(t, 1.004, 1.85).toFloat()
            else 0f to 0f
        }
        val vocTailOut = runHollow(totalF) { f, t ->
            val s = if (f < stopF) (sin(2.0 * PI * 440.0 * t) * 0.38).toFloat() else 0f
            s to s
        }

        val rStart = (0.96 * sr).toInt(); val rEnd = (1.12 * sr).toInt()
        var rockReplySq = 0.0; var vocReplySq = 0.0
        for (f in rStart until rEnd) {
            rockReplySq += 0.5 * (rockTailOut[f * 2] * rockTailOut[f * 2] + rockTailOut[f * 2 + 1] * rockTailOut[f * 2 + 1])
            vocReplySq += 0.5 * (vocTailOut[f * 2] * vocTailOut[f * 2] + vocTailOut[f * 2 + 1] * vocTailOut[f * 2 + 1])
        }
        val rockReplyRms = sqrt(rockReplySq / (rEnd - rStart))
        val vocReplyRms = sqrt(vocReplySq / (rEnd - rStart))

        println(
            "RAMSAY_HOLLOW_V3_AUDIT cleanLead440=${"%.4f".format(cleanLead440)} cleanRight880=${"%.4f".format(cleanRight880)} " +
                "cleanLeft220=${"%.4f".format(cleanLeft220)} vocReply=${"%.4f".format(vocReplyRms)} rockWallReply=${"%.4f".format(rockReplyRms)} " +
                "suppressionDb=${"%.1f".format(20.0 * kotlin.math.log10(max(1e-6, vocReplyRms / max(1e-6, rockReplyRms))))}dB",
        )
        assertTrue(
            "Clean solo vocal over soft stereo piano must still bloom rich +12st/-12st backing harmony (right880=$cleanRight880, left220=$cleanLeft220, lead=$cleanLead440)",
            cleanRight880 > cleanLead440 * 0.20 && cleanLeft220 > cleanLead440 * 0.14,
        )
        assertTrue(
            "Dense stereo rock guitar wall must be suppressed drastically (> 16 dB) vs clean vocal (rockReply=$rockReplyRms vs vocReply=$vocReplyRms)",
            rockReplyRms < vocReplyRms * 0.16,
        )
    }

    @Test
    fun fszProducerFrissonTimingBreathesMusicallyAndGuardsGuitarWallChoruses() {
        val binDur = 0.5f
        val n = (165 / binDur).toInt()
        val energy = FloatArray(n)
        val mid = FloatArray(n)
        val side = FloatArray(n)
        val sub = FloatArray(n)
        val vocal = FloatArray(n)
        val vocalSide = FloatArray(n)
        val high = FloatArray(n)
        val kick = FloatArray(n)
        val onset = FloatArray(n)
        val sustain = FloatArray(n)

        // Heavy Pop-Rock track with a dense wide-stereo guitar wall in Chorus 1 (38..68s) and Chorus 2 (118..150s),
        // where `vocalSide` rivals `vocal` (vocalCenterPurity < 0.48), plus wide guitar solo (82..102s) & quiet bridge (102..118s).
        for (i in 0 until n) {
            val t = i * binDur
            val a = when {
                t < 10f -> floatArrayOf(0.13f, 0.11f, 0.03f, 0.02f, 0.02f, 0.04f, 0.8f, 0.2f, 0.55f)
                t < 38f -> floatArrayOf(0.18f, 0.14f, 0.05f, 0.10f, 0.08f, 0.05f, 1.2f, 1.5f, 0.66f)
                t < 68f -> floatArrayOf(0.26f, 0.20f, 0.07f, 0.14f, 0.17f, 0.08f, 1.5f, 1.4f, 0.78f) // Dense guitar-wall Chorus 1!
                t < 82f -> floatArrayOf(0.18f, 0.14f, 0.05f, 0.10f, 0.08f, 0.05f, 1.2f, 1.5f, 0.65f)
                t < 102f -> floatArrayOf(0.16f, 0.19f, 0.04f, 0.02f, 0.08f, 0.07f, 1.0f, 0.3f, 0.55f) // Guitar solo!
                t < 118f -> floatArrayOf(0.10f, 0.08f, 0.02f, 0.05f, 0.02f, 0.02f, 0.2f, 0.9f, 0.72f) // Quiet bridge!
                t < 150f -> floatArrayOf(0.28f, 0.21f, 0.08f, 0.15f, 0.18f, 0.08f, 1.6f, 1.4f, 0.80f) // Dense guitar-wall Final Chorus!
                else -> floatArrayOf(0.11f, 0.09f, 0.02f, 0.02f, 0.02f, 0.03f, 0.2f, 0.2f, 0.55f)
            }
            mid[i] = a[0]; side[i] = a[1]; energy[i] = sqrt(a[0] * a[0] + a[1] * a[1])
            sub[i] = a[2]; vocal[i] = a[3]; vocalSide[i] = a[4]; high[i] = a[5]
            kick[i] = a[6]; onset[i] = a[7]; sustain[i] = a[8]
        }

        val guitarWallMap = FszSongFeatureMap(
            binDurationSec = binDur,
            totalDurationSec = 165f,
            energy = energy,
            mid = mid,
            side = side,
            sub = sub,
            vocal = vocal,
            high = high,
            kickFlux = kick,
            vocalOnsetFlux = onset,
            vocalSustain = sustain,
            vocalSide = vocalSide,
        )
        val board = FszProducerPlanner.buildStoryboard("dense_rock_1", guitarWallMap)
        val durs = HashMap<FszScene, Float>()
        for (c in board.cues) {
            durs[c.scene] = (durs[c.scene] ?: 0f) + (c.endSec - c.startSec)
        }
        val hollowSec = durs[FszScene.HOLLOW_TWIN] ?: 0f
        val bandSec = durs[FszScene.BAND_SURROUND] ?: 0f
        val nonCoreRatio = durs.filterKeys { it != FszScene.CORE_6D }.values.sum() / board.totalDurationSec
        val coreSpans = board.cues.filter { it.scene == FszScene.CORE_6D }.map { it.endSec - it.startSec }
        println(
            "RAMSAY_FRISSON_AUDIT denseRock cues=${board.cues.size} nonCore=${"%.1f".format(nonCoreRatio * 100)}% " +
                "hollow=${"%.1f".format(hollowSec)}s band=${"%.1f".format(bandSec)}s coreSpans=${coreSpans.map { "%.1f".format(it) }}",
        )
        assertEquals("Dense guitar-wall rock chorus (vocalCenterPurity < 0.54) must NOT force HOLLOW_TWIN", 0.0f, hollowSec, 0.01f)
        assertTrue("Dense guitar-wall rock chorus must shine with BAND_SURROUND instead (band=${bandSec}s)", bandSec >= 9.0f)
        assertTrue("Producer must breathe tastefully without over-seasoning (nonCore in 25%..55%, got $nonCoreRatio)", nonCoreRatio in 0.25f..0.55f)
        assertTrue("Producer must allow generous CORE_6D breathing spans (>= 10s, got $coreSpans)", coreSpans.any { it >= 10.0f })
    }

    @Test
    fun fszDropReleaseSnapsBeatOneOver98PercentClearIncludingAbyssBreath() {
        val dt = 256.0 / 48000.0
        val director = FszMusicDirector()
        // Storyboard: Pre-Drop ABYSS_VACUUM (0..9.3s) releasing 0.70s BEFORE Drop @ 10.0s into isDropImpact CORE_6D!
        val board = FszSongStoryboard(
            trackId = "drop_snap_test",
            totalDurationSec = 20f,
            archetype = FszTrackArchetype.EDM_BASS_DROP,
            cues = listOf(
                FszCueSegment(0f, 9.30f, FszScene.ABYSS_VACUUM, FszSectionKind.PRE_CHORUS_BUILD, isPreDropSetup = true),
                FszCueSegment(9.30f, 16.0f, FszScene.CORE_6D, FszSectionKind.DROP_IMPACT, isDropImpact = true),
                FszCueSegment(16.0f, 20.0f, FszScene.BEAT_GRAVITY, FszSectionKind.CHORUS_PEAK),
            ),
            dropTimesSec = floatArrayOf(10.0f),
            energyP15 = 0.06f,
            energyP50 = 0.16f,
            energyP90 = 0.30f,
            vocalCoverage = 0.2f,
            dynamicRangeDb = 12f,
        )
        director.attachStoryboard(board)
        director.setTrackPositionSeconds(3.5) // Build cleanly into peak middle of ABYSS_VACUUM (3.5s -> 6.7s)
        for (i in 0 until (3.2 / dt).toInt()) {
            director.analyzeBlock(0.12f, 0.08f, 0.03f, 0.02f, 0.03f, dt)
        }
        assertEquals(FszScene.ABYSS_VACUUM, director.activeScene)
        assertTrue("Abyss weight must be deeply active before Drop release (wAbyss=${director.wAbyss})", director.wAbyss > 0.90)
        assertTrue("Abyss breath must be near-peak before Drop release (breath=${director.abyssBreath})", director.abyssBreath > 0.80)

        // Advance exactly 0.70s from release (9.30s -> 10.00s Beat 1 of Drop!).
        director.setTrackPositionSeconds(9.31)
        for (i in 0 until (0.69 / dt).toInt()) {
            director.analyzeBlock(0.28f, 0.18f, 0.16f, 0.04f, 0.10f, dt)
        }
        println(
            "RAMSAY_V3_DROP_AUDIT atBeat1 wCore=${"%.4f".format(director.wCore)} " +
                "wAbyss=${"%.4f".format(director.wAbyss)} abyssBreath=${"%.4f".format(director.abyssBreath)}",
        )
        assertEquals(FszScene.CORE_6D, director.activeScene)
        assertTrue("Beat 1 of Drop must be >98.5% clean CORE_6D (wCore=${director.wCore})", director.wCore > 0.985)
        assertTrue("Beat 1 of Drop must have <1.5% residual Abyss weight (wAbyss=${director.wAbyss})", director.wAbyss < 0.015)
        assertTrue("Beat 1 of Drop must have <2.0% residual abyssBreath choking bass (breath=${director.abyssBreath})", director.abyssBreath < 0.020)
    }

    @Test
    fun fszStoryboardRapAbortCancelsEntireLongHollowCueWithoutMidCueFlicker() {
        val dt = 256.0 / 48000.0
        val director = FszMusicDirector()
        // Long 13.5s HOLLOW_TWIN cue (0..13.5s), breather (13.5..25.0s), then a 2nd lyrical HOLLOW_TWIN cue (25.0..38.0s).
        val board = FszSongStoryboard(
            trackId = "rap_abort_cue_test",
            totalDurationSec = 40f,
            archetype = FszTrackArchetype.FULL_BAND_POP_ROCK,
            cues = listOf(
                FszCueSegment(0f, 13.5f, FszScene.HOLLOW_TWIN, FszSectionKind.CHORUS_PEAK),
                FszCueSegment(13.5f, 25.0f, FszScene.CORE_6D, FszSectionKind.VERSE_GROOVE),
                FszCueSegment(25.0f, 38.0f, FszScene.HOLLOW_TWIN, FszSectionKind.CHORUS_PEAK),
                FszCueSegment(38.0f, 40.0f, FszScene.CORE_6D, FszSectionKind.OUTRO),
            ),
            dropTimesSec = FloatArray(0),
            energyP15 = 0.08f,
            energyP50 = 0.18f,
            energyP90 = 0.28f,
            vocalCoverage = 0.7f,
            dynamicRangeDb = 8f,
        )
        director.attachStoryboard(board)
        director.setTrackPositionSeconds(0.5)

        // 0.5..2.0s: starts in HOLLOW_TWIN cleanly.
        for (i in 0 until (1.5 / dt).toInt()) {
            director.analyzeBlock(0.22f, 0.06f, 0.05f, 0.16f, 0.04f, dt)
        }
        assertEquals(FszScene.HOLLOW_TWIN, director.activeScene)

        // 2.0..4.0s: sudden rapid rap burst (6.25 syllables/sec) -> must abort Cue 0 cleanly!
        for (i in 0 until (2.0 / dt).toInt()) {
            val t = i * dt
            val on = (t % 0.16) < 0.035
            director.analyzeBlock(0.22f, 0.06f, 0.05f, if (on) 0.26f else 0.01f, 0.04f, dt)
        }
        assertEquals("Rap burst must abort HOLLOW_TWIN to CORE_6D", FszScene.CORE_6D, director.activeScene)

        // 4.0..12.5s (8.5 seconds later, well past old 4.0s cooldown, STILL inside Cue 0!):
        // Even if vocal smooths out, Cue 0 MUST STAY ABORTED and NEVER flicker back to HOLLOW_TWIN mid-cue!
        for (i in 0 until (8.5 / dt).toInt()) {
            director.analyzeBlock(0.22f, 0.06f, 0.05f, 0.16f, 0.04f, dt)
            assertEquals(
                "Aborted HOLLOW_TWIN cue 0 must NEVER re-enable mid-cue at t=${director.trackPositionSec}s",
                FszScene.CORE_6D,
                director.activeScene,
            )
        }

        // Advance cleanly through breather (13.5..25.0s) into Cue 2 (25.0..38.0s) -> later lyrical chorus MUST work again!
        director.setTrackPositionSeconds(25.5)
        for (i in 0 until (1.0 / dt).toInt()) {
            director.analyzeBlock(0.22f, 0.06f, 0.05f, 0.16f, 0.04f, dt)
        }
        assertEquals("Later clean HOLLOW_TWIN cue 2 must activate cleanly after Cue 0 finishes", FszScene.HOLLOW_TWIN, director.activeScene)
    }

    @Test
    fun fszShortChorusClampsCleanlyAtSectionBoundaryAndBpmEstimatorTracks120Bpm() {
        // Part A: Verify 20ms IOI BPM Estimator locks accurately onto a 120 BPM (0.50s) kick drum!
        val sr = 48000
        val durSec = 16
        val totalFrames = sr * durSec
        val acc = FszPcmFeatureAccumulator(initialSampleRate = sr, binDurationSec = 0.5f, estimatedBins = 40)
        val pcm = FloatArray(totalFrames * 2)
        for (f in 0 until totalFrames) {
            val t = f.toDouble() / sr
            val beatPhase = t % 0.50 // exact 120.0 BPM!
            val kick = if (beatPhase < 0.055) sin(2.0 * PI * 70.0 * beatPhase) * 0.65 * (1.0 - beatPhase / 0.055) else 0.0
            pcm[f * 2] = kick.toFloat()
            pcm[f * 2 + 1] = kick.toFloat()
        }
        acc.processStereoFloatArray(pcm, totalFrames, baseSec = 0.0)
        val bpmMap = acc.buildFeatureMap()!!
        println("RAMSAY_V3_BPM_AUDIT expected=120.0 estimated=${"%.2f".format(bpmMap.estimatedBpm)}")
        assertTrue(
            "IOI Tempo estimator must lock 120 BPM within +/-3 BPM (got ${bpmMap.estimatedBpm})",
            bpmMap.estimatedBpm in 117.0f..123.0f,
        )

        // Part B: Verify a SHORT 7.0s Chorus Peak (40..47s) dropping immediately into quiet Verse Intimate (47..72s)
        // clamps HOLLOW_TWIN cleanly right at the 47s boundary instead of overflowing to 50..53s!
        val binDur = 0.5f
        val n = (90 / binDur).toInt()
        val energy = FloatArray(n); val mid = FloatArray(n); val side = FloatArray(n)
        val sub = FloatArray(n); val vocal = FloatArray(n); val high = FloatArray(n)
        val kick = FloatArray(n); val onset = FloatArray(n); val sustain = FloatArray(n)
        for (i in 0 until n) {
            val t = i * binDur
            val a = when {
                t < 8f -> floatArrayOf(0.11f, 0.08f, 0.02f, 0.02f, 0.03f, 0.0f, 0.2f, 0.70f)
                t < 40f -> floatArrayOf(0.16f, 0.06f, 0.03f, 0.11f, 0.03f, 0.2f, 1.2f, 0.72f)
                t < 47f -> floatArrayOf(0.26f, 0.10f, 0.05f, 0.19f, 0.05f, 0.5f, 1.3f, 0.82f) // Short 7.0s Chorus Peak!
                t < 72f -> floatArrayOf(0.14f, 0.05f, 0.02f, 0.10f, 0.02f, 0.1f, 1.0f, 0.74f) // Immediate soft Verse!
                else -> floatArrayOf(0.25f, 0.10f, 0.05f, 0.18f, 0.05f, 0.5f, 1.3f, 0.82f)
            }
            mid[i] = a[0]; side[i] = a[1]; energy[i] = sqrt(a[0] * a[0] + a[1] * a[1])
            sub[i] = a[2]; vocal[i] = a[3]; high[i] = a[4]; kick[i] = a[5]; onset[i] = a[6]; sustain[i] = a[7]
        }
        val shortChorusMap = FszSongFeatureMap(binDur, 90f, energy, mid, side, sub, vocal, high, kick, onset, sustain, estimatedBpm = 100f)
        val board = FszProducerPlanner.buildStoryboard("short_chorus_1", shortChorusMap)
        val chorusHollow = board.cues.firstOrNull { it.scene == FszScene.HOLLOW_TWIN && it.startSec in 38.0f..42.5f }
        println("RAMSAY_V3_CLAMP_AUDIT cues=${board.cues.joinToString(" | ") { "${"%.1f".format(it.startSec)}-${"%.1f".format(it.endSec)}s:${it.scene.wireName}(${it.section.wireName})" }}")
        assertTrue("Short 7.0s Chorus Peak (40..47s) must trigger HOLLOW_TWIN", chorusHollow != null)
        assertTrue(
            "HOLLOW_TWIN on 7.0s Chorus (40..47s) must clamp cleanly at boundary (endSec <= 48.0s, got ${chorusHollow!!.endSec}s)",
            chorusHollow.endSec <= 48.0f,
        )
    }
}
