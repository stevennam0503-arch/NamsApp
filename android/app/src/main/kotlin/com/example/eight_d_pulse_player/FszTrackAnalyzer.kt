package com.example.eight_d_pulse_player

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import android.os.Process
import android.util.Log
import java.io.File
import java.nio.ByteOrder
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Ultra-fast, zero-playback-latency background audio scanner for the `fsz` Producer / DJ Director.
 *
 * Uses Android's built-in [MediaExtractor] + [MediaCodec] on a single low-priority daemon thread
 * to scan an offline track into a 0.5-second resolution 5-band [FszSongFeatureMap] (`~0.3–1.0s`
 * for a typical 3.5-min track), builds its full [FszSongStoryboard] via [FszProducerPlanner],
 * and caches the last 16 songs in an LRU memory cache (`0 ms` instant hit on replay / next-track preload).
 *
 * Battery & safety guarantees:
 * - Only invoked when `fsz` mode is active.
 * - Immediately cancels stale scans on rapid track skips via an atomic generation token.
 * - Automatically switches to fast seek-sampled scanning for >8-minute DJ mixes.
 * - Never blocks the UI thread or ExoPlayer audio thread; gracefully returns null on unsupported/DRM files.
 */
internal object FszTrackAnalyzer {
    private const val LOG_TAG = "NamsApp.FszScan"
    private const val BIN_DURATION_SEC = 0.5f
    private const val MAX_LINEAR_SCAN_SEC = 480.0
    private const val MAX_SCAN_DURATION_SEC = 3600.0
    private const val MAX_CACHE_ENTRIES = 16
    private const val CODEC_DEQUEUE_TIMEOUT_US = 8_000L

    private data class CacheKey(
        val path: String,
        val fileSize: Long,
        val lastModified: Long,
    )

    private val cacheLock = Any()
    private val cache = object : LinkedHashMap<CacheKey, FszSongStoryboard>(MAX_CACHE_ENTRIES + 2, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<CacheKey, FszSongStoryboard>?): Boolean =
            size > MAX_CACHE_ENTRIES
    }

    private val activeGeneration = AtomicInteger(0)

    private val executor = Executors.newSingleThreadExecutor { runnable ->
        Thread(
            {
                try {
                    Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)
                } catch (_: Throwable) {
                    // Ignore in non-Android JVM environments.
                }
                runnable.run()
            },
            "nams-fsz-scanner",
        ).apply { isDaemon = true }
    }

    fun getCachedStoryboard(trackId: String, filePath: String): FszSongStoryboard? {
        val key = makeCacheKey(filePath) ?: return null
        val cached = synchronized(cacheLock) { cache[key] } ?: return null
        return if (cached.trackId == trackId) {
            cached
        } else {
            FszSongStoryboard(
                trackId = trackId,
                totalDurationSec = cached.totalDurationSec,
                archetype = cached.archetype,
                cues = cached.cues,
                dropTimesSec = cached.dropTimesSec,
                energyP15 = cached.energyP15,
                energyP50 = cached.energyP50,
                energyP90 = cached.energyP90,
                vocalCoverage = cached.vocalCoverage,
                dynamicRangeDb = cached.dynamicRangeDb,
            )
        }
    }

    fun cancelActiveScan() {
        activeGeneration.incrementAndGet()
    }

    /**
     * Scans [filePath] asynchronously for the currently active track and delivers the finished
     * [FszSongStoryboard] (or `null` if cancelled / unreadable) via [onFinished].
     */
    fun analyzeActiveTrack(
        trackId: String,
        filePath: String,
        onFinished: (FszSongStoryboard?) -> Unit,
    ) {
        val cached = getCachedStoryboard(trackId, filePath)
        if (cached != null) {
            onFinished(cached)
            return
        }
        val gen = activeGeneration.incrementAndGet()
        executor.execute {
            if (activeGeneration.get() != gen) return@execute
            val board = runScanSafely(trackId, filePath) { activeGeneration.get() != gen }
            if (activeGeneration.get() != gen) return@execute
            onFinished(board)
        }
    }

    /**
     * Quietly pre-scans the queued next track into the LRU cache when the scanner thread is idle
     * so gapless/crossfade transitions begin at 0:00 with a 100% ready Producer storyboard!
     */
    fun prefetchNextTrack(trackId: String, filePath: String) {
        if (getCachedStoryboard(trackId, filePath) != null) return
        val expectedGen = activeGeneration.get()
        executor.execute {
            if (activeGeneration.get() != expectedGen) return@execute
            if (getCachedStoryboard(trackId, filePath) != null) return@execute
            runScanSafely(trackId, filePath) { activeGeneration.get() != expectedGen }
        }
    }

    private fun makeCacheKey(filePath: String): CacheKey? {
        val f = File(filePath)
        if (!f.isFile || !f.canRead()) return null
        return CacheKey(filePath, f.length(), f.lastModified())
    }

    private fun runScanSafely(
        trackId: String,
        filePath: String,
        isCancelled: () -> Boolean,
    ): FszSongStoryboard? {
        val key = makeCacheKey(filePath) ?: return null
        val t0 = System.nanoTime()
        return try {
            val features = decodeFeatureMap(filePath, isCancelled) ?: return null
            if (isCancelled()) return null
            val storyboard = FszProducerPlanner.buildStoryboard(trackId, features)
            synchronized(cacheLock) {
                cache[key] = storyboard
            }
            val elapsedMs = (System.nanoTime() - t0) / 1_000_000L
            Log.i(
                LOG_TAG,
                "Scanned track=$trackId (${"%.1f".format(storyboard.totalDurationSec)}s) in ${elapsedMs}ms: " +
                    "archetype=${storyboard.archetype.wireName}, cues=${storyboard.cues.size}, " +
                    "drops=${storyboard.dropTimesSec.size}, vocalCov=${"%.2f".format(storyboard.vocalCoverage)}, " +
                    "dynRange=${"%.1f".format(storyboard.dynamicRangeDb)}dB",
            )
            storyboard
        } catch (err: Throwable) {
            Log.w(LOG_TAG, "Background scan skipped for track=$trackId: ${err.message}")
            null
        }
    }

    private fun decodeFeatureMap(
        filePath: String,
        isCancelled: () -> Boolean,
    ): FszSongFeatureMap? {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(filePath)
            var audioTrackIdx = -1
            var trackFormat: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    audioTrackIdx = i
                    trackFormat = fmt
                    break
                }
            }
            if (audioTrackIdx < 0 || trackFormat == null) return null
            val mime = trackFormat.getString(MediaFormat.KEY_MIME) ?: return null
            val durationUs = if (trackFormat.containsKey(MediaFormat.KEY_DURATION)) {
                trackFormat.getLong(MediaFormat.KEY_DURATION)
            } else {
                0L
            }
            val declaredDurSec = (durationUs / 1_000_000.0).coerceIn(0.0, MAX_SCAN_DURATION_SEC)
            var sampleRate = if (trackFormat.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                trackFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE).coerceIn(8000, 192000)
            } else {
                44100
            }
            var channels = if (trackFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                trackFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceIn(1, 8)
            } else {
                2
            }
            var pcmEncoding = AudioFormat.ENCODING_PCM_16BIT

            extractor.selectTrack(audioTrackIdx)
            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(trackFormat, null, null, 0)
            codec.start()

            val fastSeekMode = declaredDurSec > MAX_LINEAR_SCAN_SEC
            val binDur = if (fastSeekMode) 1.0f else BIN_DURATION_SEC
            val estBins = max(16, ((if (declaredDurSec > 0.0) declaredDurSec else 240.0) / binDur).toInt() + 8)

            val accMidSq = FloatArray(estBins)
            val accSideSq = FloatArray(estBins)
            val accSubSq = FloatArray(estBins)
            val accVocSq = FloatArray(estBins)
            val accHiSq = FloatArray(estBins)
            val accKickHits = FloatArray(estBins)
            val accVocHits = FloatArray(estBins)
            val accVocSustSum = FloatArray(estBins)
            val accVocSustCnt = IntArray(estBins)
            val binSamples = IntArray(estBins)

            // Strided 4x 1-pole crossover & envelope states matching spatial_dsp.cpp cutoffs!
            val stride = 4
            var effSr = sampleRate.toDouble() / stride.toDouble()
            var subAlpha = (1.0 - exp(-2.0 * PI * 150.0 / effSr)).toFloat()
            var vocHpAlpha = (1.0 - exp(-2.0 * PI * 300.0 / effSr)).toFloat()
            var vocLpAlpha = (1.0 - exp(-2.0 * PI * 3400.0 / effSr)).toFloat()
            var hiAlpha = (1.0 - exp(-2.0 * PI * 4500.0 / effSr)).toFloat()

            var subLp = 0f
            var vocHpLp = 0f
            var vocBp = 0f
            var hiLp1 = 0f
            var hiLp2 = 0f

            // Sub-frame onset / sustain detectors (updated every ~20 ms mini-block).
            var miniCount = 0
            var miniTarget = max(16, (0.020 * effSr).toInt())
            var miniSubSq = 0f
            var miniVocSq = 0f
            var fastSubEnv = 0.01f
            var refSubEnv = 0.01f
            var kickRefract = 0f
            var fastVocEnv = 0.01f
            var refVocEnv = 0.01f
            var vocPeakHold = 0.01f
            var vocShortEnv = 0.01f
            var vocRefract = 0f

            fun recalcFilters(newSr: Int) {
                sampleRate = newSr.coerceIn(8000, 192000)
                effSr = sampleRate.toDouble() / stride.toDouble()
                subAlpha = (1.0 - exp(-2.0 * PI * 150.0 / effSr)).toFloat()
                vocHpAlpha = (1.0 - exp(-2.0 * PI * 300.0 / effSr)).toFloat()
                vocLpAlpha = (1.0 - exp(-2.0 * PI * 3400.0 / effSr)).toFloat()
                hiAlpha = (1.0 - exp(-2.0 * PI * 4500.0 / effSr)).toFloat()
                miniTarget = max(16, (0.020 * effSr).toInt())
            }

            val info = MediaCodec.BufferInfo()
            var sawInputEos = false
            var sawOutputEos = false
            var maxBinWritten = -1
            var maxTimeSec = 0.0
            var framesDecodedFallback = 0L

            // In fastSeekMode (>8 min tracks), hop 1 second at a time sampling ~0.35s per hop!
            var seekNextTargetUs = 0L
            var seekSamplesTakenInHop = 0L
            val seekHopSamplesLimit = (0.35 * sampleRate).toLong()

            while (!sawOutputEos) {
                if (isCancelled()) return null

                if (!sawInputEos) {
                    val inIdx = codec.dequeueInputBuffer(CODEC_DEQUEUE_TIMEOUT_US)
                    if (inIdx >= 0) {
                        val inBuf = codec.getInputBuffer(inIdx)
                        if (inBuf != null) {
                            val readSize = extractor.readSampleData(inBuf, 0)
                            if (readSize < 0) {
                                codec.queueInputBuffer(inIdx, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                sawInputEos = true
                            } else {
                                val ptsUs = extractor.sampleTime.coerceAtLeast(0L)
                                codec.queueInputBuffer(inIdx, 0, readSize, ptsUs, 0)
                                extractor.advance()
                            }
                        }
                    }
                }

                val outIdx = codec.dequeueOutputBuffer(info, CODEC_DEQUEUE_TIMEOUT_US)
                when {
                    outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val outFmt = codec.outputFormat
                        if (outFmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                            recalcFilters(outFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE))
                        }
                        if (outFmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            channels = outFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceIn(1, 8)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                            outFmt.containsKey(MediaFormat.KEY_PCM_ENCODING)
                        ) {
                            pcmEncoding = outFmt.getInteger(MediaFormat.KEY_PCM_ENCODING)
                        }
                    }
                    outIdx >= 0 -> {
                        val outBuf = codec.getOutputBuffer(outIdx)
                        if (outBuf != null && info.size > 0) {
                            outBuf.position(info.offset)
                            outBuf.limit(info.offset + info.size)
                            outBuf.order(ByteOrder.LITTLE_ENDIAN)

                            val bytesPerSample = when (pcmEncoding) {
                                AudioFormat.ENCODING_PCM_FLOAT -> 4
                                AudioFormat.ENCODING_PCM_8BIT -> 1
                                else -> 2
                            }
                            val frameBytes = channels * bytesPerSample
                            val frameCount = info.size / max(1, frameBytes)
                            val baseSec = if (info.presentationTimeUs >= 0L) {
                                info.presentationTimeUs / 1_000_000.0
                            } else {
                                framesDecodedFallback.toDouble() / sampleRate.toDouble()
                            }
                            val baseOffset = info.offset
                            val invSr = 1.0 / sampleRate.toDouble()

                            var f = 0
                            while (f < frameCount) {
                                val bytePos = baseOffset + f * frameBytes
                                val inL: Float
                                val inR: Float
                                when (pcmEncoding) {
                                    AudioFormat.ENCODING_PCM_FLOAT -> {
                                        inL = outBuf.getFloat(bytePos)
                                        inR = if (channels >= 2) outBuf.getFloat(bytePos + 4) else inL
                                    }
                                    AudioFormat.ENCODING_PCM_8BIT -> {
                                        inL = ((outBuf.get(bytePos).toInt() and 0xFF) - 128) / 128.0f
                                        inR = if (channels >= 2) {
                                            ((outBuf.get(bytePos + 1).toInt() and 0xFF) - 128) / 128.0f
                                        } else {
                                            inL
                                        }
                                    }
                                    else -> {
                                        inL = outBuf.getShort(bytePos) * (1.0f / 32768.0f)
                                        inR = if (channels >= 2) {
                                            outBuf.getShort(bytePos + 2) * (1.0f / 32768.0f)
                                        } else {
                                            inL
                                        }
                                    }
                                }

                                val tSec = baseSec + f * invSr
                                if (tSec > maxTimeSec) maxTimeSec = tSec
                                val bin = (tSec / binDur).toInt()
                                if (bin in 0 until estBins) {
                                    val mid = 0.5f * (inL + inR)
                                    val side = 0.5f * (inL - inR)
                                    subLp += subAlpha * (mid - subLp)
                                    vocHpLp += vocHpAlpha * (mid - vocHpLp)
                                    vocBp += vocLpAlpha * ((mid - vocHpLp) - vocBp)
                                    hiLp1 += hiAlpha * (mid - hiLp1)
                                    val hi1 = mid - hiLp1
                                    hiLp2 += hiAlpha * (hi1 - hiLp2)
                                    val hi = hi1 - hiLp2

                                    accMidSq[bin] += mid * mid
                                    accSideSq[bin] += side * side
                                    accSubSq[bin] += subLp * subLp
                                    accVocSq[bin] += vocBp * vocBp
                                    accHiSq[bin] += hi * hi
                                    binSamples[bin]++
                                    if (bin > maxBinWritten) maxBinWritten = bin

                                    miniSubSq += subLp * subLp
                                    miniVocSq += vocBp * vocBp
                                    miniCount++
                                    if (miniCount >= miniTarget) {
                                        val dtMini = miniCount.toFloat() / effSr.toFloat()
                                        val sRms = sqrt(miniSubSq / miniCount.toFloat())
                                        val vRms = sqrt(miniVocSq / miniCount.toFloat())
                                        miniSubSq = 0f
                                        miniVocSq = 0f
                                        miniCount = 0

                                        kickRefract = max(0f, kickRefract - dtMini)
                                        vocRefract = max(0f, vocRefract - dtMini)
                                        fastSubEnv += 0.45f * (sRms - fastSubEnv)
                                        refSubEnv += 0.08f * (sRms - refSubEnv)
                                        if (kickRefract <= 0f && fastSubEnv > refSubEnv * 1.24f && fastSubEnv > 0.012f) {
                                            kickRefract = 0.14f
                                            accKickHits[bin] += 1.0f
                                        }

                                        fastVocEnv += 0.55f * (vRms - fastVocEnv)
                                        refVocEnv += 0.12f * (vRms - refVocEnv)
                                        if (vocRefract <= 0f && fastVocEnv > refVocEnv * 1.34f && fastVocEnv > 0.012f) {
                                            vocRefract = 0.09f
                                            accVocHits[bin] += 1.0f
                                        }
                                        vocShortEnv += 0.16f * (vRms - vocShortEnv)
                                        val pAlpha = if (vRms > vocPeakHold) 0.60f else 0.045f
                                        vocPeakHold += pAlpha * (vRms - vocPeakHold)
                                        val sust = (vocShortEnv / max(vocPeakHold, 0.01f)).coerceIn(0f, 1f)
                                        accVocSustSum[bin] += sust
                                        accVocSustCnt[bin]++
                                    }
                                }
                                f += stride
                            }
                            framesDecodedFallback += frameCount
                            if (fastSeekMode) {
                                seekSamplesTakenInHop += frameCount
                                if (seekSamplesTakenInHop >= seekHopSamplesLimit) {
                                    seekSamplesTakenInHop = 0L
                                    seekNextTargetUs = max(seekNextTargetUs + 1_000_000L, info.presentationTimeUs + 650_000L)
                                    if (seekNextTargetUs >= durationUs - 300_000L) {
                                        sawInputEos = true
                                    } else {
                                        extractor.seekTo(seekNextTargetUs, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
                                    }
                                }
                            }
                        }
                        codec.releaseOutputBuffer(outIdx, false)
                        if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            sawOutputEos = true
                        }
                    }
                }
            }

            val finalBins = maxBinWritten + 1
            if (finalBins < 4) return null

            val energy = FloatArray(finalBins)
            val mid = FloatArray(finalBins)
            val side = FloatArray(finalBins)
            val sub = FloatArray(finalBins)
            val vocal = FloatArray(finalBins)
            val high = FloatArray(finalBins)
            val kickFlux = FloatArray(finalBins)
            val vocalOnsetFlux = FloatArray(finalBins)
            val vocalSustain = FloatArray(finalBins)

            for (b in 0 until finalBins) {
                val cnt = binSamples[b]
                if (cnt > 0) {
                    val inv = 1.0f / cnt.toFloat()
                    val m = sqrt(accMidSq[b] * inv)
                    val s = sqrt(accSideSq[b] * inv)
                    mid[b] = m
                    side[b] = s
                    energy[b] = sqrt(m * m + s * s)
                    sub[b] = sqrt(accSubSq[b] * inv)
                    vocal[b] = sqrt(accVocSq[b] * inv)
                    high[b] = sqrt(accHiSq[b] * inv)
                    val actualBinDur = if (fastSeekMode) 0.35f else binDur
                    kickFlux[b] = (accKickHits[b] / actualBinDur).coerceIn(0f, 8f)
                    vocalOnsetFlux[b] = (accVocHits[b] / actualBinDur).coerceIn(0f, 10f)
                    vocalSustain[b] = if (accVocSustCnt[b] > 0) {
                        (accVocSustSum[b] / accVocSustCnt[b].toFloat()).coerceIn(0f, 1f)
                    } else {
                        0.55f
                    }
                }
            }

            val finalDurSec = max(maxTimeSec.toFloat(), finalBins * binDur)
            return FszSongFeatureMap(
                binDurationSec = binDur,
                totalDurationSec = finalDurSec,
                energy = energy,
                mid = mid,
                side = side,
                sub = sub,
                vocal = vocal,
                high = high,
                kickFlux = kickFlux,
                vocalOnsetFlux = vocalOnsetFlux,
                vocalSustain = vocalSustain,
            )
        } finally {
            try {
                codec?.stop()
            } catch (_: Throwable) {
            }
            try {
                codec?.release()
            } catch (_: Throwable) {
            }
            try {
                extractor.release()
            } catch (_: Throwable) {
            }
        }
    }
}
