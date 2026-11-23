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

        // 1. Warm-up guard (first 3.0s stays calmly in CORE_6D to learn baseline).
        feedBlocks(2.5, mid = 0.20f, side = 0.14f, sub = 0.08f, vocal = 0.06f, high = 0.05f)
        assertEquals("Warm-up must stay grounded in CORE_6D", FszScene.CORE_6D, director.activeScene)
        feedBlocks(3.5, mid = 0.20f, side = 0.14f, sub = 0.08f, vocal = 0.06f, high = 0.05f)

        // 2. Quiet instrumental breakdown -> triggers VOID_PULL (far-horizon orbit).
        feedBlocks(2.8, mid = 0.07f, side = 0.06f, sub = 0.01f, vocal = 0.01f, high = 0.015f)
        assertEquals("Quiet breakdown must trigger VOID_PULL", FszScene.VOID_PULL, director.activeScene)
        assertTrue("VOID_PULL weight must rise substantially (wVoid=${director.wVoid})", director.wVoid > 0.55)

        // 3. Sudden Drop surge while inside VOID_PULL -> emergency release straight back to CORE_6D!
        feedBlocks(0.4, mid = 0.36f, side = 0.24f, sub = 0.24f, vocal = 0.08f, high = 0.12f)
        assertEquals("Drop surge must immediately cancel VOID_PULL to CORE_6D", FszScene.CORE_6D, director.activeScene)
        assertTrue("Drop punch envelope must activate", director.dropPunchEnv > 0.4)

        // 3b. Soft intimate vocal verse -> triggers WHISPER_RUSH (NOT VOID_PULL!).
        director.reset()
        feedBlocks(5.5, mid = 0.22f, side = 0.14f, sub = 0.08f, vocal = 0.04f, high = 0.05f)
        feedBlocks(2.8, mid = 0.15f, side = 0.03f, sub = 0.02f, vocal = 0.11f, high = 0.02f)
        assertEquals(
            "Soft intimate centered vocal must trigger WHISPER_RUSH instead of VOID_PULL",
            FszScene.WHISPER_RUSH,
            director.activeScene,
        )

        // 4. Anti-Rap Veto: sustained rapid-fire vocal bursts (6 syllables/sec) MUST NEVER trigger DUAL_REAR_GHOST!
        director.reset()
        feedBlocks(5.5, mid = 0.20f, side = 0.14f, sub = 0.08f, vocal = 0.05f, high = 0.05f)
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
                "Fast-flow rap (rate=${director.vocalOnsetRateHz}, sustain=${director.vocalSustain}) must NEVER trigger DUAL_REAR_GHOST",
                director.activeScene != FszScene.DUAL_REAR_GHOST,
            )
        }

        // 5. Sustained emotional soaring vocal -> triggers DUAL_REAR_GHOST AND freezes 8D orbit!
        director.reset()
        feedBlocks(5.5, mid = 0.20f, side = 0.14f, sub = 0.08f, vocal = 0.04f, high = 0.05f)
        feedBlocks(3.5, mid = 0.24f, side = 0.04f, sub = 0.03f, vocal = 0.19f, high = 0.03f)
        assertEquals(
            "Sustained centered lyrical vocal must trigger DUAL_REAR_GHOST",
            FszScene.DUAL_REAR_GHOST,
            director.activeScene,
        )
        assertTrue(
            "DUAL_REAR_GHOST must brake/freeze 8D spin (speedMultiplier=${director.speedMultiplier})",
            director.speedMultiplier < 0.30,
        )

        // 6. Rising rhythmic Build-up -> triggers MIRAGE_SPIN with lightning whip-speed multiplier (> 2.2x)!
        director.reset()
        feedBlocks(5.5, mid = 0.16f, side = 0.12f, sub = 0.04f, vocal = 0.03f, high = 0.02f)
        val buildSteps = (3.5 / dt).toInt()
        var hitMirage = false
        for (i in 0 until buildSteps) {
            val t = i * dt
            val prog = (t / 3.5).toFloat()
            val snareOn = (t % 0.20) < 0.03 // 5 Hz driving snare/hi-hat build-up
            val hi = (0.04f + 0.12f * prog) * (if (snareOn) 2.2f else 0.55f)
            val sub = if ((t % 0.40) < 0.04) 0.14f else 0.03f
            val mid = 0.17f + 0.12f * prog
            director.analyzeBlock(
                rawMidRms = mid,
                rawSideRms = 0.13f,
                rawSubRms = sub,
                rawVocalRms = 0.03f,
                rawHighRms = hi,
                dtSeconds = dt,
            )
            if (director.activeScene == FszScene.MIRAGE_SPIN) {
                hitMirage = true
            }
        }
        assertTrue("Rising rhythmic build-up must trigger MIRAGE_SPIN", hitMirage)
        assertTrue(
            "MIRAGE_SPIN must accelerate to vivid whip speed > 2.2x (got=${director.speedMultiplier})",
            director.speedMultiplier > 2.2,
        )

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
        // Stream 10 seconds of rich sustained vocal audio -> must trigger DUAL_REAR_GHOST and produce clean bounded output!
        var maxSample = 0f
        var sawDualGhost = false
        val chunkFrames = 4800 // 0.1s per chunk
        for (chunk in 0 until 100) {
            val buf = ByteBuffer.allocateDirect(chunkFrames * 2 * 4).order(ByteOrder.nativeOrder())
            val isWarmup = chunk < 45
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
            if (processor.fszDirector.activeScene == FszScene.DUAL_REAR_GHOST) {
                sawDualGhost = true
            }
        }
        assertTrue("End-to-end FSZ processor must stay safely soft-limited (max=$maxSample)", maxSample <= 1.0f && maxSample > 0.05f)
        assertTrue("End-to-end FSZ audio stream must autonomously enter DUAL_REAR_GHOST on sustained vocal", sawDualGhost)
    }
}
