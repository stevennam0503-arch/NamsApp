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

        // 2. Quiet instrumental breakdown -> triggers ABYSS_VACUUM (black-hole pull).
        feedBlocks(2.8, mid = 0.07f, side = 0.06f, sub = 0.01f, vocal = 0.01f, high = 0.015f)
        assertEquals("Quiet breakdown must trigger ABYSS_VACUUM", FszScene.ABYSS_VACUUM, director.activeScene)
        assertTrue("ABYSS_VACUUM weight must rise substantially (wAbyss=${director.wAbyss})", director.wAbyss > 0.55)

        // 3. Sudden Drop surge while inside ABYSS_VACUUM -> emergency release straight back to CORE_6D!
        feedBlocks(0.4, mid = 0.36f, side = 0.24f, sub = 0.24f, vocal = 0.08f, high = 0.12f)
        assertEquals("Drop surge must immediately cancel ABYSS_VACUUM to CORE_6D", FszScene.CORE_6D, director.activeScene)
        assertTrue("Drop punch envelope must activate", director.dropPunchEnv > 0.4)

        // 3b. Soft intimate vocal verse -> triggers WHISPER_RUSH (NOT ABYSS_VACUUM!).
        director.reset()
        feedBlocks(5.5, mid = 0.22f, side = 0.14f, sub = 0.08f, vocal = 0.04f, high = 0.05f)
        feedBlocks(2.8, mid = 0.15f, side = 0.03f, sub = 0.02f, vocal = 0.11f, high = 0.02f)
        assertEquals(
            "Soft intimate centered vocal must trigger WHISPER_RUSH instead of ABYSS_VACUUM",
            FszScene.WHISPER_RUSH,
            director.activeScene,
        )

        // 4. Anti-Rap Veto: sustained rapid-fire vocal bursts (6 syllables/sec) MUST NEVER trigger HOLLOW_TWIN!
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
                "Fast-flow rap (rate=${director.vocalOnsetRateHz}, sustain=${director.vocalSustain}) must NEVER trigger HOLLOW_TWIN",
                director.activeScene != FszScene.HOLLOW_TWIN,
            )
        }

        // 5. Sustained emotional soaring vocal -> triggers HOLLOW_TWIN AND freezes 8D orbit!
        director.reset()
        feedBlocks(5.5, mid = 0.20f, side = 0.14f, sub = 0.08f, vocal = 0.04f, high = 0.05f)
        feedBlocks(3.5, mid = 0.24f, side = 0.04f, sub = 0.03f, vocal = 0.19f, high = 0.03f)
        assertEquals(
            "Sustained centered lyrical vocal must trigger HOLLOW_TWIN",
            FszScene.HOLLOW_TWIN,
            director.activeScene,
        )
        assertTrue(
            "HOLLOW_TWIN must brake/freeze 8D spin (speedMultiplier=${director.speedMultiplier})",
            director.speedMultiplier < 0.30,
        )

        // 6. Rising rhythmic Build-up -> triggers DOPPLER_VORTEX with lightning whip-speed multiplier (> 2.2x)!
        director.reset()
        feedBlocks(5.5, mid = 0.16f, side = 0.12f, sub = 0.04f, vocal = 0.03f, high = 0.02f)
        val buildSteps = (3.5 / dt).toInt()
        var hitDoppler = false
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
            if (director.activeScene == FszScene.DOPPLER_VORTEX) {
                hitDoppler = true
            }
        }
        assertTrue("Rising rhythmic build-up must trigger DOPPLER_VORTEX", hitDoppler)
        assertTrue(
            "DOPPLER_VORTEX must accelerate to vivid whip speed > 2.2x (got=${director.speedMultiplier})",
            director.speedMultiplier > 2.2,
        )

        // 6b. Driving steady 4-on-the-floor kick groove -> triggers BEAT_GRAVITY!
        director.reset()
        feedBlocks(5.5, mid = 0.18f, side = 0.12f, sub = 0.06f, vocal = 0.03f, high = 0.03f)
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

        // 6c. Wide stereo lush instrumental chorus -> triggers OUT_OF_HEAD_HALO!
        director.reset()
        feedBlocks(5.5, mid = 0.20f, side = 0.10f, sub = 0.06f, vocal = 0.03f, high = 0.04f)
        feedBlocks(3.5, mid = 0.14f, side = 0.15f, sub = 0.05f, vocal = 0.02f, high = 0.04f)
        assertEquals(
            "Wide lush stereo instrumental passage must trigger OUT_OF_HEAD_HALO",
            FszScene.OUT_OF_HEAD_HALO,
            director.activeScene,
        )

        // 6d. Expressive phrased vocal (2 Hz syllables with gaps) -> triggers ORBIT_SHARDS!
        director.reset()
        feedBlocks(5.5, mid = 0.20f, side = 0.14f, sub = 0.07f, vocal = 0.03f, high = 0.04f)
        var hitShards = false
        val shardSteps = (4.0 / dt).toInt()
        for (i in 0 until shardSteps) {
            val t = i * dt
            val phraseOn = (t % 0.55) < 0.24 // ~1.8 Hz expressive vocal phrases with natural air gaps
            director.analyzeBlock(
                rawMidRms = 0.20f,
                rawSideRms = 0.06f,
                rawSubRms = 0.04f,
                rawVocalRms = if (phraseOn) 0.18f else 0.02f,
                rawHighRms = 0.03f,
                dtSeconds = dt,
            )
            if (director.activeScene == FszScene.ORBIT_SHARDS) hitShards = true
        }
        assertTrue("Expressive phrased vocals with gaps must trigger ORBIT_SHARDS", hitShards)

        // 6e. Manual audition lock overrides Auto immediately and cleanly releases on null!
        director.lockedScene = FszScene.OUT_OF_HEAD_HALO
        feedBlocks(1.2, mid = 0.20f, side = 0.05f, sub = 0.05f, vocal = 0.05f, high = 0.03f)
        assertEquals(FszScene.OUT_OF_HEAD_HALO, director.activeScene)
        assertTrue("Locked scene weight must converge quickly > 0.90 (got=${director.wHalo})", director.wHalo > 0.90)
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
        // Stream 10 seconds of rich sustained vocal audio -> must trigger HOLLOW_TWIN and produce clean bounded output!
        var maxSample = 0f
        var sawHollowTwin = false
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
            if (processor.fszDirector.activeScene == FszScene.HOLLOW_TWIN) {
                sawHollowTwin = true
            }
        }
        assertTrue("End-to-end FSZ processor must stay safely soft-limited (max=$maxSample)", maxSample <= 1.0f && maxSample > 0.05f)
        assertTrue("End-to-end FSZ audio stream must autonomously enter HOLLOW_TWIN on sustained vocal", sawHollowTwin)
    }

    @Test
    fun fszAllSevenEffectsProduceDistinctPsychoacousticSignaturesAndBalancedLoudness() {
        val sr = 48000
        fun makeProcessorLockedTo(scene: FszScene): SpatialAudioProcessor {
            val p = SpatialAudioProcessor()
            p.configure(AudioProcessor.AudioFormat(sr, 2, C.ENCODING_PCM_FLOAT))
            p.updateConfig(
                SpatialConfigSnapshot(
                    eightDEnabled = true,
                    outputProfile = SpatialOutputProfile.HEADPHONES,
                    spatialPattern = SpatialPatternKind.FSZ,
                    orbitSpeedSeconds = 6,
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
        val sideMidByScene = mutableMapOf<FszScene, Double>()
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
                if (chunk >= 10) { // second half = settled steady state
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
            sideMidByScene[scene] = sideToMid
            println("FSZ_AUDIT scene=${scene.wireName} rms=${"%.4f".format(rms)} side/mid=${"%.3f".format(sideToMid)} peak=${"%.3f".format(peak)}")
        }

        // 1. HOLLOW_TWIN: feeding pure 100% MONO 1 kHz vocal MUST produce massive L-R decorrelation
        //    (2 distinct rear voices) instead of collapsing to mono center!
        run {
            val p = makeProcessorLockedTo(FszScene.HOLLOW_TWIN)
            p.setPhaseForTest(PI * 0.5) // even at phase=pi/2, HOLLOW_TWIN locks center & splits vocal!
            p.queueInput(makeSineFloat(24000, sr, freqHz = 1000.0, amplitude = 0.4f))
            val out = readFloatStereo(p.output)
            var diffSq = 0.0
            var totSq = 0.0
            var lSq = 0.0
            var rSq = 0.0
            for (f in 12000 until 24000) {
                val l = out[f * 2].toDouble()
                val r = out[f * 2 + 1].toDouble()
                diffSq += (l - r) * (l - r)
                totSq += l * l + r * r
                lSq += l * l
                rSq += r * r
            }
            val decorrRatio = sqrt(diffSq / max(1e-9, totSq))
            val lrBalance = minOf(sqrt(lSq), sqrt(rSq)) / maxOf(1e-9, maxOf(sqrt(lSq), sqrt(rSq)))
            println("FSZ_AUDIT hollowTwin monoVocal decorrRatio=${"%.3f".format(decorrRatio)} lrBalance=${"%.3f".format(lrBalance)}")
            assertTrue("HOLLOW_TWIN must split mono vocal into strongly decorrelated L/R rear twins (decorr=$decorrRatio)", decorrRatio > 0.60)
            assertTrue("HOLLOW_TWIN left/right twins must stay evenly balanced (lrBalance=$lrBalance)", lrBalance > 0.65)
        }

        // 2. ABYSS_VACUUM: heavy 80 Hz suction + 6 kHz dark roll-off + lush reverb tail after silence!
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

            // Check cathedral reverb tail when silence follows a 1 kHz burst!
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

        // 3. ORBIT_SHARDS: a sharp 120 ms vocal burst followed by silence must emit discrete ping-pong shards:
        //    Shard 1 (~185 ms) Left-heavy, Shard 2 (~370 ms) Center/Rear, Shard 3 (~555 ms) Right-heavy!
        run {
            val p = makeProcessorLockedTo(FszScene.ORBIT_SHARDS)
            // 0.8s total: 0..120ms burst of 1.2 kHz vocal, then 680ms silence
            val totalFrames = (0.80 * sr).toInt()
            val buf = ByteBuffer.allocateDirect(totalFrames * 2 * 4).order(ByteOrder.nativeOrder())
            for (f in 0 until totalFrames) {
                val s = if (f < (0.12 * sr).toInt()) (sin(2.0 * PI * 1200.0 * f / sr) * 0.45).toFloat() else 0f
                buf.putFloat(s)
                buf.putFloat(s)
            }
            buf.flip()
            p.queueInput(buf)
            val out = readFloatStereo(p.output)
            fun windowRms(startMs: Int, endMs: Int): Pair<Double, Double> {
                val sF = (startMs * sr) / 1000
                val eF = (endMs * sr) / 1000
                var lSq = 0.0; var rSq = 0.0
                for (f in sF until eF) {
                    lSq += out[f * 2] * out[f * 2]
                    rSq += out[f * 2 + 1] * out[f * 2 + 1]
                }
                val n = (eF - sF).toDouble()
                return sqrt(lSq / n) to sqrt(rSq / n)
            }
            val (s1L, s1R) = windowRms(200, 290)
            val (s3L, s3R) = windowRms(570, 660)
            println("FSZ_AUDIT shards tap1=(L=${"%.4f".format(s1L)},R=${"%.4f".format(s1R)}) tap3=(L=${"%.4f".format(s3L)},R=${"%.4f".format(s3R)})")
            assertTrue("Shard 1 (~185ms) must ping strongly LEFT (L=$s1L, R=$s1R)", s1L > s1R * 1.8 && s1L > 0.02)
            assertTrue("Shard 3 (~555ms) must pong strongly RIGHT (L=$s3L, R=$s3R)", s3R > s3L * 1.8 && s3R > 0.015)
        }

        // 4. OUT_OF_HEAD_HALO: centered stereo Side/Mid ratio must dramatically widen vs centered CORE_6D,
        //    AND a 2.2 kHz center mono vocal must stay 100% comb-free (no mid hollowing)!
        run {
            fun measureCenteredStereoWidth(scene: FszScene): Double {
                val p = SpatialAudioProcessor()
                p.configure(AudioProcessor.AudioFormat(sr, 2, C.ENCODING_PCM_FLOAT))
                p.updateConfig(
                    SpatialConfigSnapshot(
                        eightDEnabled = true,
                        outputProfile = SpatialOutputProfile.HEADPHONES,
                        spatialPattern = SpatialPatternKind.FSZ,
                        orbitSpeedSeconds = 60, // parked straight front so CORE & HALO compare apples-to-apples!
                        spatialDepth = 0.80,
                        panWidth = 1.0,
                    ),
                )
                p.setFszLockedScene(scene)
                p.setPhaseForTest(0.0)
                p.flush(AudioProcessor.StreamMetadata.DEFAULT)
                val frames = 16000
                val buf = ByteBuffer.allocateDirect(frames * 2 * 4).order(ByteOrder.nativeOrder())
                for (f in 0 until frames) {
                    val t = f.toDouble() / sr
                    val voc = sin(2.0 * PI * 1000.0 * t) * 0.25
                    val gtrL = sin(2.0 * PI * 600.0 * t) * 0.16
                    val gtrR = sin(2.0 * PI * 750.0 * t + 1.1) * 0.16
                    buf.putFloat((voc + gtrL).toFloat())
                    buf.putFloat((voc + gtrR).toFloat())
                }
                buf.flip()
                p.queueInput(buf)
                val out = readFloatStereo(p.output)
                var mSq = 0.0; var sSq = 0.0
                for (f in 6000 until frames) {
                    val l = out[f * 2].toDouble()
                    val r = out[f * 2 + 1].toDouble()
                    val m = 0.5 * (l + r)
                    val s = 0.5 * (l - r)
                    mSq += m * m; sSq += s * s
                }
                return sqrt(sSq / max(1e-9, mSq))
            }
            val coreCenteredWidth = measureCenteredStereoWidth(FszScene.CORE_6D)
            val haloCenteredWidth = measureCenteredStereoWidth(FszScene.OUT_OF_HEAD_HALO)
            println("FSZ_AUDIT halo centeredWidth=${"%.3f".format(haloCenteredWidth)} vs coreCentered=${"%.3f".format(coreCenteredWidth)}")
            assertTrue(
                "OUT_OF_HEAD_HALO must widen stereo image substantially vs centered CORE_6D (halo=$haloCenteredWidth, core=$coreCenteredWidth)",
                haloCenteredWidth > coreCenteredWidth * 1.45,
            )

            // Verify mono vocal at 2.2 kHz stays rich & comb-free against dry input (Mid-Protected RACE)!
            val pHalo = makeProcessorLockedTo(FszScene.OUT_OF_HEAD_HALO)
            pHalo.setPhaseForTest(0.0)
            pHalo.queueInput(makeSineFloat(24000, sr, freqHz = 2200.0, amplitude = 0.35f))
            val out2k2 = readFloatStereo(pHalo.output)
            var midSq2k2 = 0.0
            for (f in 12000 until 24000) {
                val m = 0.5 * (out2k2[f * 2] + out2k2[f * 2 + 1])
                midSq2k2 += m * m
            }
            val halo2k2MidRms = sqrt(midSq2k2 / 12000.0)
            val dryRms = 0.35 / sqrt(2.0) // 0.2475
            val halo2k2VsDry = halo2k2MidRms / dryRms
            println("FSZ_AUDIT halo 2.2kHz_mid_vs_dry=${"%.3f".format(halo2k2VsDry)}")
            assertTrue(
                "OUT_OF_HEAD_HALO must preserve 2.2 kHz mono vocal Mid without comb-filter hollowing (vsDry=$halo2k2VsDry)",
                halo2k2VsDry in 0.45..1.10,
            )
        }

        // 5. DOPPLER_VORTEX: verify genuine real-time Doppler frequency shift (> +/-35 cents!) on a 1 kHz pure tone!
        run {
            val p = makeProcessorLockedTo(FszScene.DOPPLER_VORTEX)
            val frames = sr * 2 // 2 full seconds (~1.8 revolutions at 4.4x whip speed!)
            p.queueInput(makeSineFloat(frames, sr, freqHz = 1000.0, amplitude = 0.35f))
            val out = readFloatStereo(p.output)
            // Measure instantaneous zero-crossing frequency in 50ms windows during second half (settled Doppler)!
            var minHz = 99999.0
            var maxHz = 0.0
            val winFrames = sr / 20 // 50ms
            var startF = sr
            while (startF + winFrames < frames) {
                var crossings = 0
                for (f in startF until startF + winFrames - 1) {
                    val s0 = out[f * 2] + out[f * 2 + 1]
                    val s1 = out[(f + 1) * 2] + out[(f + 1) * 2 + 1]
                    if ((s0 <= 0f && s1 > 0f) || (s0 >= 0f && s1 < 0f)) crossings++
                }
                val estHz = crossings * 0.5 / 0.050
                if (estHz > 500.0 && estHz < 1600.0) {
                    minHz = minOf(minHz, estHz)
                    maxHz = maxOf(maxHz, estHz)
                }
                startF += winFrames
            }
            val spreadPercent = (maxHz - minHz) / 1000.0 * 100.0
            println("FSZ_AUDIT doppler 1kHz_sweep minHz=${"%.1f".format(minHz)} maxHz=${"%.1f".format(maxHz)} spread=${"%.2f".format(spreadPercent)}%")
            assertTrue(
                "DOPPLER_VORTEX must produce real audible pitch-shift sweep > 3.5% total spread (got ${"%.2f".format(spreadPercent)}%)",
                spreadPercent > 3.5,
            )
        }

        // 6. BEAT_GRAVITY: kick-triggered 65 Hz sub-bass gravity + 9.2 kHz overhead air dome lift + tight loudness parity!
        run {
            fun measureKickPulsedEnergy(scene: FszScene): Pair<Double, Double> {
                val p = SpatialAudioProcessor()
                p.configure(AudioProcessor.AudioFormat(sr, 2, C.ENCODING_PCM_FLOAT))
                p.updateConfig(
                    SpatialConfigSnapshot(
                        eightDEnabled = true,
                        outputProfile = SpatialOutputProfile.HEADPHONES,
                        spatialPattern = SpatialPatternKind.FSZ,
                        orbitSpeedSeconds = 60,
                        spatialDepth = 0.80,
                        panWidth = 1.0,
                    ),
                )
                p.setFszLockedScene(scene)
                p.setPhaseForTest(0.0)
                p.flush(AudioProcessor.StreamMetadata.DEFAULT)
                val frames = sr // 1.0s with 2 punchy 65 Hz kicks + steady 9.2 kHz air shimmer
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
                // Measure total RMS during active second kick window (0.45s..0.55s)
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

            // Tight loudness parity check across all 6 main scenes (within +/- 1.8 dB of CORE_6D!).
            val coreRms = rmsByScene[FszScene.CORE_6D]!!
            for (s in listOf(
                FszScene.WHISPER_RUSH,
                FszScene.HOLLOW_TWIN,
                FszScene.DOPPLER_VORTEX,
                FszScene.BEAT_GRAVITY,
                FszScene.ORBIT_SHARDS,
                FszScene.OUT_OF_HEAD_HALO,
            )) {
                val ratio = rmsByScene[s]!! / coreRms
                assertTrue(
                    "Scene ${s.wireName} loudness must stay tightly balanced with CORE_6D (ratio=$ratio)",
                    ratio in 0.80..1.25,
                )
            }
        }
    }
}
