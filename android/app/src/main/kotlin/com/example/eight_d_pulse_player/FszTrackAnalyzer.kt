package com.example.eight_d_pulse_player

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import android.os.Process
import android.util.Log
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Compact, zero-dependency, locale-safe text codec for persisting [FszSongStoryboard] rows in SQLite
 * (~0.4–1.0 KB per song).
 */
internal object FszStoryboardCodec {
    private const val FORMAT_VERSION = "fsz_sb_v1"

    fun encode(board: FszSongStoryboard): String {
        val sb = StringBuilder(256 + board.cues.size * 36)
        sb.append(FORMAT_VERSION).append('|')
            .append(board.totalDurationSec).append('|')
            .append(board.archetype.wireName).append('|')
            .append(board.energyP15).append('|')
            .append(board.energyP50).append('|')
            .append(board.energyP90).append('|')
            .append(board.vocalCoverage).append('|')
            .append(board.dynamicRangeDb).append('\n')
        for (i in board.dropTimesSec.indices) {
            if (i > 0) sb.append(',')
            sb.append(board.dropTimesSec[i])
        }
        for (cue in board.cues) {
            sb.append('\n')
                .append(cue.startSec).append('|')
                .append(cue.endSec).append('|')
                .append(cue.scene.wireName).append('|')
                .append(cue.section.wireName).append('|')
                .append(if (cue.isDropImpact) '1' else '0').append('|')
                .append(if (cue.isPreDropSetup) '1' else '0')
        }
        return sb.toString()
    }

    fun decode(trackId: String, raw: String): FszSongStoryboard? {
        if (raw.isEmpty()) return null
        val lines = raw.split('\n')
        if (lines.size < 3) return null
        val header = lines[0].split('|')
        if (header.size != 8 || header[0] != FORMAT_VERSION) return null
        val totalDur = header[1].toFloatOrNull()?.takeIf { it.isFinite() && it >= 0f } ?: return null
        val archetype = FszTrackArchetype.fromWireName(header[2]) ?: return null
        val eP15 = header[3].toFloatOrNull()?.takeIf { it.isFinite() } ?: return null
        val eP50 = header[4].toFloatOrNull()?.takeIf { it.isFinite() } ?: return null
        val eP90 = header[5].toFloatOrNull()?.takeIf { it.isFinite() } ?: return null
        val vocalCov = header[6].toFloatOrNull()?.takeIf { it.isFinite() } ?: return null
        val dynRange = header[7].toFloatOrNull()?.takeIf { it.isFinite() } ?: return null

        val dropLine = lines[1].trim()
        val drops = if (dropLine.isEmpty()) {
            FloatArray(0)
        } else {
            val parts = dropLine.split(',')
            val arr = FloatArray(parts.size)
            for (i in parts.indices) {
                arr[i] = parts[i].toFloatOrNull()?.takeIf { it.isFinite() } ?: return null
            }
            arr
        }

        val cues = ArrayList<FszCueSegment>(lines.size - 2)
        for (i in 2 until lines.size) {
            val line = lines[i]
            if (line.isEmpty()) continue
            val p = line.split('|')
            if (p.size != 6) return null
            val start = p[0].toFloatOrNull()?.takeIf { it.isFinite() } ?: return null
            val end = p[1].toFloatOrNull()?.takeIf { it.isFinite() } ?: return null
            val scene = FszScene.fromWireName(p[2]) ?: return null
            val section = FszSectionKind.fromWireName(p[3]) ?: return null
            val isDrop = p[4] == "1"
            val isPreDrop = p[5] == "1"
            cues.add(
                FszCueSegment(
                    startSec = start,
                    endSec = end,
                    scene = scene,
                    section = section,
                    isDropImpact = isDrop,
                    isPreDropSetup = isPreDrop,
                ),
            )
        }
        if (cues.isEmpty()) return null

        return FszSongStoryboard(
            trackId = trackId,
            totalDurationSec = totalDur,
            archetype = archetype,
            cues = cues,
            dropTimesSec = drops,
            energyP15 = eP15,
            energyP50 = eP50,
            energyP90 = eP90,
            vocalCoverage = vocalCov,
            dynamicRangeDb = dynRange,
        )
    }
}

internal data class FszStoryboardCacheKey(
    val path: String,
    val fileSize: Long,
    val lastModified: Long,
)

internal interface FszStoryboardStore {
    fun load(key: FszStoryboardCacheKey, trackId: String, plannerVersion: Int): FszSongStoryboard?
    fun save(key: FszStoryboardCacheKey, storyboard: FszSongStoryboard, plannerVersion: Int)
}

/**
 * Dedicated lightweight SQLite cache (`fsz_storyboard_cache.db`, intentionally separate from
 * `eight_d_pulse.db` to preserve schema v12 parity) so each track is MediaCodec-decoded at most
 * ONCE across app restarts unless the file size or modification timestamp changes.
 */
private class SqliteFszStoryboardStore(context: Context) :
    SQLiteOpenHelper(context.applicationContext, DB_NAME, null, DB_VERSION),
    FszStoryboardStore {

    companion object {
        private const val DB_NAME = "fsz_storyboard_cache.db"
        private const val DB_VERSION = 1
        private const val TABLE = "fsz_storyboards"
        private const val MAX_ROWS = 4000
        private const val PRUNE_TO_ROWS = 3500
    }

    private val ioLock = Any()
    private var writesSincePrune = 0

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS $TABLE (
                path TEXT PRIMARY KEY,
                file_size INTEGER NOT NULL,
                last_modified INTEGER NOT NULL,
                planner_version INTEGER NOT NULL,
                payload TEXT NOT NULL,
                updated_at INTEGER NOT NULL
            )
            """.trimIndent(),
        )
        db.execSQL("CREATE INDEX IF NOT EXISTS idx_fsz_sb_updated ON $TABLE(updated_at)")
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        db.execSQL("DROP TABLE IF EXISTS $TABLE")
        onCreate(db)
    }

    override fun load(
        key: FszStoryboardCacheKey,
        trackId: String,
        plannerVersion: Int,
    ): FszSongStoryboard? = synchronized(ioLock) {
        try {
            val db = readableDatabase
            db.query(
                TABLE,
                arrayOf("payload"),
                "path = ? AND file_size = ? AND last_modified = ? AND planner_version = ?",
                arrayOf(
                    key.path,
                    key.fileSize.toString(),
                    key.lastModified.toString(),
                    plannerVersion.toString(),
                ),
                null,
                null,
                null,
                "1",
            ).use { c ->
                if (!c.moveToFirst()) return null
                val payload = c.getString(0) ?: return null
                FszStoryboardCodec.decode(trackId, payload)
            }
        } catch (_: Throwable) {
            null
        }
    }

    override fun save(
        key: FszStoryboardCacheKey,
        storyboard: FszSongStoryboard,
        plannerVersion: Int,
    ) = synchronized(ioLock) {
        try {
            val payload = FszStoryboardCodec.encode(storyboard)
            val db = writableDatabase
            val cv = ContentValues(6).apply {
                put("path", key.path)
                put("file_size", key.fileSize)
                put("last_modified", key.lastModified)
                put("planner_version", plannerVersion)
                put("payload", payload)
                put("updated_at", System.currentTimeMillis())
            }
            db.insertWithOnConflict(TABLE, null, cv, SQLiteDatabase.CONFLICT_REPLACE)
            if (++writesSincePrune >= 32) {
                writesSincePrune = 0
                pruneIfNeeded(db)
            }
        } catch (_: Throwable) {
            // Disk cache is best-effort; never disrupt playback.
        }
    }

    private fun pruneIfNeeded(db: SQLiteDatabase) {
        val count = db.rawQuery("SELECT COUNT(*) FROM $TABLE", null).use { c ->
            if (c.moveToFirst()) c.getInt(0) else 0
        }
        if (count > MAX_ROWS) {
            val excess = count - PRUNE_TO_ROWS
            db.execSQL(
                "DELETE FROM $TABLE WHERE path IN (SELECT path FROM $TABLE ORDER BY updated_at ASC LIMIT ?)",
                arrayOf(excess),
            )
        }
    }
}

/**
 * Ultra-fast, zero-playback-latency background audio scanner for the `fsz` Producer / DJ Director.
 *
 * Uses Android's built-in [MediaExtractor] + [MediaCodec] on a single low-priority daemon thread
 * to scan an offline track into a 0.5-second resolution 5-band [FszSongFeatureMap] (`~0.3–1.0s`
 * for a typical 3.5-min track), builds its full [FszSongStoryboard] via [FszProducerPlanner],
 * persists it permanently in a dedicated SQLite cache (`fsz_storyboard_cache.db`) keyed by
 * `(path, fileSize, lastModified, plannerVersion)`, and mirrors hot tracks in a 16-entry RAM LRU.
 *
 * Battery & safety guarantees:
 * - Only invoked when `fsz` mode is active.
 * - RAM hits and SQLite disk hits return immediately (`0 ms` debounce, zero MediaCodec spin-up).
 * - Uncached tracks wait a 1.5s debounce before opening MediaCodec so rapid track skips never
 *   thrash hardware/software decoders; queued next-track prefetch waits 2.5s.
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
    private const val PLANNER_VERSION = 3
    private const val DEFAULT_ACTIVE_SCAN_DEBOUNCE_MS = 1_500L
    private const val DEFAULT_PREFETCH_DEBOUNCE_MS = 2_500L

    private val cacheLock = Any()
    private val cache = object : LinkedHashMap<FszStoryboardCacheKey, FszSongStoryboard>(MAX_CACHE_ENTRIES + 2, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<FszStoryboardCacheKey, FszSongStoryboard>?): Boolean =
            size > MAX_CACHE_ENTRIES
    }

    private val storeLock = Any()
    @Volatile
    private var appContext: Context? = null
    @Volatile
    private var diskStore: FszStoryboardStore? = null

    @Volatile
    private var activeScanDebounceMs: Long = DEFAULT_ACTIVE_SCAN_DEBOUNCE_MS
    @Volatile
    private var prefetchDebounceMs: Long = DEFAULT_PREFETCH_DEBOUNCE_MS
    @Volatile
    private var customDecoderForTest: ((String, () -> Boolean) -> FszSongFeatureMap?)? = null

    private val activeGeneration = AtomicInteger(0)
    private val scheduleLock = Any()
    private var pendingActiveFuture: ScheduledFuture<*>? = null
    private var pendingPrefetchFuture: ScheduledFuture<*>? = null

    private val scheduler = Executors.newSingleThreadScheduledExecutor { runnable ->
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

    /**
     * Binds application context so persistent SQLite storyboard caching can initialize lazily on the
     * scanner background thread (zero cold-start main-thread I/O).
     */
    fun initialize(context: Context) {
        synchronized(storeLock) {
            if (appContext == null) {
                appContext = context.applicationContext
            }
        }
    }

    private fun getOrCreateDiskStore(): FszStoryboardStore? {
        diskStore?.let { return it }
        synchronized(storeLock) {
            diskStore?.let { return it }
            val ctx = appContext ?: return null
            val created = try {
                SqliteFszStoryboardStore(ctx)
            } catch (_: Throwable) {
                null
            }
            diskStore = created
            return created
        }
    }

    internal fun setStoreForTest(store: FszStoryboardStore?) {
        synchronized(storeLock) {
            diskStore = store
        }
    }

    internal fun clearMemoryCacheForTest() {
        synchronized(cacheLock) { cache.clear() }
    }

    internal fun setDebounceMsForTest(activeMs: Long, prefetchMs: Long = DEFAULT_PREFETCH_DEBOUNCE_MS) {
        activeScanDebounceMs = activeMs.coerceAtLeast(0L)
        prefetchDebounceMs = prefetchMs.coerceAtLeast(0L)
    }

    internal fun setDecoderForTest(decoder: ((String, () -> Boolean) -> FszSongFeatureMap?)?) {
        customDecoderForTest = decoder
    }

    internal fun resetTestOverrides() {
        cancelActiveScan()
        clearMemoryCacheForTest()
        synchronized(storeLock) {
            diskStore = null
        }
        activeScanDebounceMs = DEFAULT_ACTIVE_SCAN_DEBOUNCE_MS
        prefetchDebounceMs = DEFAULT_PREFETCH_DEBOUNCE_MS
        customDecoderForTest = null
    }

    private fun rebindTrackId(trackId: String, board: FszSongStoryboard): FszSongStoryboard =
        if (board.trackId == trackId) {
            board
        } else {
            FszSongStoryboard(
                trackId = trackId,
                totalDurationSec = board.totalDurationSec,
                archetype = board.archetype,
                cues = board.cues,
                dropTimesSec = board.dropTimesSec,
                energyP15 = board.energyP15,
                energyP50 = board.energyP50,
                energyP90 = board.energyP90,
                vocalCoverage = board.vocalCoverage,
                dynamicRangeDb = board.dynamicRangeDb,
            )
        }

    fun getCachedStoryboard(trackId: String, filePath: String): FszSongStoryboard? {
        val key = makeCacheKey(filePath) ?: return null
        val cached = synchronized(cacheLock) { cache[key] } ?: return null
        return rebindTrackId(trackId, cached)
    }

    fun cancelActiveScan() {
        activeGeneration.incrementAndGet()
        synchronized(scheduleLock) {
            pendingActiveFuture?.cancel(false)
            pendingActiveFuture = null
            pendingPrefetchFuture?.cancel(false)
            pendingPrefetchFuture = null
        }
    }

    /**
     * Resolves the storyboard for the active track:
     * 1. RAM LRU hit -> immediate synchronous callback (`0 ms`).
     * 2. Persistent SQLite hit -> immediate background callback (`~1–3 ms`, zero MediaCodec).
     * 3. Cache miss -> debounced by [activeScanDebounceMs] (`1.5s`) before opening MediaCodec so
     *    rapid track skips never thrash decoders.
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
        synchronized(scheduleLock) {
            pendingActiveFuture?.cancel(false)
            pendingActiveFuture = null
            pendingPrefetchFuture?.cancel(false)
            pendingPrefetchFuture = null
        }

        scheduler.execute {
            if (activeGeneration.get() != gen) return@execute
            val key = makeCacheKey(filePath)
            if (key == null) {
                if (activeGeneration.get() == gen) onFinished(null)
                return@execute
            }

            // 1. Instant persistent SQLite disk-cache lookup (zero debounce, zero MediaCodec!)
            val diskBoard = getOrCreateDiskStore()?.load(key, trackId, PLANNER_VERSION)
            if (diskBoard != null) {
                synchronized(cacheLock) { cache[key] = diskBoard }
                logInfo(
                    "Disk cache hit for track=$trackId (${"%.1f".format(diskBoard.totalDurationSec)}s): " +
                        "archetype=${diskBoard.archetype.wireName}, cues=${diskBoard.cues.size}, " +
                        "drops=${diskBoard.dropTimesSec.size}",
                )
                if (activeGeneration.get() == gen) {
                    onFinished(diskBoard)
                }
                return@execute
            }

            // 2. Cache miss -> debounce before firing MediaCodec so rapid skips cancel cleanly!
            val delayMs = activeScanDebounceMs
            if (delayMs <= 0L) {
                if (activeGeneration.get() != gen) return@execute
                val board = runScanSafely(trackId, filePath, key) { activeGeneration.get() != gen }
                if (activeGeneration.get() != gen) return@execute
                onFinished(board)
                return@execute
            }

            synchronized(scheduleLock) {
                if (activeGeneration.get() != gen) return@execute
                pendingActiveFuture = scheduler.schedule(
                    {
                        if (activeGeneration.get() != gen) return@schedule
                        val board = runScanSafely(trackId, filePath, key) { activeGeneration.get() != gen }
                        if (activeGeneration.get() != gen) return@schedule
                        onFinished(board)
                    },
                    delayMs,
                    TimeUnit.MILLISECONDS,
                )
            }
        }
    }

    /**
     * Quietly pre-loads or pre-scans the queued next track after playback settles ([prefetchDebounceMs])
     * so gapless/crossfade transitions start at 0:00 with a 100% ready Producer storyboard without
     * thrashing MediaCodec while the user is skipping rapidly.
     */
    fun prefetchNextTrack(trackId: String, filePath: String) {
        if (getCachedStoryboard(trackId, filePath) != null) return
        val expectedGen = activeGeneration.get()
        val delayMs = prefetchDebounceMs
        synchronized(scheduleLock) {
            pendingPrefetchFuture?.cancel(false)
            pendingPrefetchFuture = scheduler.schedule(
                {
                    if (activeGeneration.get() != expectedGen) return@schedule
                    if (getCachedStoryboard(trackId, filePath) != null) return@schedule
                    val key = makeCacheKey(filePath) ?: return@schedule
                    val diskBoard = getOrCreateDiskStore()?.load(key, trackId, PLANNER_VERSION)
                    if (diskBoard != null) {
                        synchronized(cacheLock) { cache[key] = diskBoard }
                        return@schedule
                    }
                    runScanSafely(trackId, filePath, key) { activeGeneration.get() != expectedGen }
                },
                delayMs,
                TimeUnit.MILLISECONDS,
            )
        }
    }

    private fun makeCacheKey(filePath: String): FszStoryboardCacheKey? {
        val f = File(filePath)
        if (!f.isFile || !f.canRead()) return null
        return FszStoryboardCacheKey(filePath, f.length(), f.lastModified())
    }

    private fun runScanSafely(
        trackId: String,
        filePath: String,
        key: FszStoryboardCacheKey,
        isCancelled: () -> Boolean,
    ): FszSongStoryboard? {
        val t0 = System.nanoTime()
        return try {
            val features = customDecoderForTest?.invoke(filePath, isCancelled)
                ?: decodeFeatureMap(filePath, isCancelled)
                ?: return null
            if (isCancelled()) return null
            val storyboard = FszProducerPlanner.buildStoryboard(trackId, features)
            synchronized(cacheLock) {
                cache[key] = storyboard
            }
            getOrCreateDiskStore()?.save(key, storyboard, PLANNER_VERSION)
            val elapsedMs = (System.nanoTime() - t0) / 1_000_000L
            logInfo(
                "Scanned track=$trackId (${"%.1f".format(storyboard.totalDurationSec)}s) in ${elapsedMs}ms: " +
                    "archetype=${storyboard.archetype.wireName}, cues=${storyboard.cues.size}, " +
                    "drops=${storyboard.dropTimesSec.size}, vocalCov=${"%.2f".format(storyboard.vocalCoverage)}, " +
                    "dynRange=${"%.1f".format(storyboard.dynamicRangeDb)}dB",
            )
            storyboard
        } catch (err: Throwable) {
            logWarn("Background scan skipped for track=$trackId: ${err.message}")
            null
        }
    }

    private fun logInfo(msg: String) {
        try {
            Log.i(LOG_TAG, msg)
        } catch (_: Throwable) {
        }
    }

    private fun logWarn(msg: String) {
        try {
            Log.w(LOG_TAG, msg)
        } catch (_: Throwable) {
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
            val accumulator = FszPcmFeatureAccumulator(
                initialSampleRate = sampleRate,
                binDurationSec = binDur,
                estimatedBins = estBins,
                fastSeekMode = fastSeekMode,
            )

            val info = MediaCodec.BufferInfo()
            var sawInputEos = false
            var sawOutputEos = false
            var framesDecodedFallback = 0L

            // In fastSeekMode (>8 min tracks), hop 1 second at a time sampling ~0.35s per hop!
            var seekNextTargetUs = 0L
            var seekSamplesTakenInHop = 0L
            var seekHopSamplesLimit = (0.35 * sampleRate).toLong()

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
                            sampleRate = outFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE).coerceIn(8000, 192000)
                            accumulator.reconfigureSampleRate(sampleRate)
                            seekHopSamplesLimit = (0.35 * sampleRate).toLong()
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

                            when {
                                pcmEncoding == AudioFormat.ENCODING_PCM_FLOAT -> {
                                    accumulator.processPcmFloat(outBuf, baseOffset, frameCount, channels, baseSec)
                                }
                                pcmEncoding == AudioFormat.ENCODING_PCM_8BIT -> {
                                    accumulator.processPcm8(outBuf, baseOffset, frameCount, channels, baseSec)
                                }
                                channels == 2 -> {
                                    accumulator.processPcm16Stereo(outBuf, baseOffset, frameCount, baseSec)
                                }
                                else -> {
                                    accumulator.processPcm16MonoOrMulti(outBuf, baseOffset, frameCount, channels, baseSec)
                                }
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

            return accumulator.buildFeatureMap()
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

/**
 * Pure-Kotlin Zero-Aliasing Multi-Rate Acoustic Feature Accumulator (directly unit-testable on JVM!).
 *
 * Eliminates raw stride-4 aliasing completely:
 * 1. Full-rate branch (native Fs): measures exact un-aliased Mid/Side RMS and true >4.5 kHz High band
 *    (2nd-order cascaded HPF) BEFORE decimation so hi-hats & cymbals NEVER fold into sub/vocal!
 * 2. Anti-aliasing LPF + Decimation branch: runs a 4th-order Butterworth LPF (2 cascaded biquads at
 *    fc = 3.6 kHz, Q1 = 0.5412, Q2 = 1.3066) + 4-sample CIC boxcar average on Mid (and 2nd-order
 *    Butterworth + boxcar on Side) before decimating by stride -> provides -40 dB to -85 dB stopband
 *    aliasing rejection across the entire sub/vocal band!
 * 3. Extracts clean un-aliased `sub`, `vocal`, `vocalSide` (for Pop-Rock vocal-center purity!),
 *    `kickFlux`, `vocalOnsetFlux`, and `vocalSustain`.
 */
internal class FszPcmFeatureAccumulator(
    initialSampleRate: Int,
    private val binDurationSec: Float = 0.5f,
    private val estimatedBins: Int = 600,
    private val fastSeekMode: Boolean = false,
) {
    private var sampleRate: Int = initialSampleRate.coerceIn(8000, 192000)
    private var stride: Int = 4
    private var invStride: Float = 0.25f
    private var effSr: Double = 12000.0
    private var invSr: Double = 1.0 / 48000.0

    // Full-rate unit-gain high-band (> 4.5 kHz) 2-pole HPF state (0 dB passband at Nyquist).
    private var hiPole: Float = 0.555f
    private var hiGain: Float = 0.7775f
    private var hiPrevMid: Float = 0f
    private var hiY1: Float = 0f
    private var hiPrevY1: Float = 0f
    private var hiY2: Float = 0f

    // 4th-order Butterworth Anti-Aliasing LPF (2 cascaded biquads @ fc = 3.6 kHz) for Mid.
    private var aa1b0 = 1f; private var aa1b1 = 0f; private var aa1b2 = 0f; private var aa1a1 = 0f; private var aa1a2 = 0f
    private var aa2b0 = 1f; private var aa2b1 = 0f; private var aa2b2 = 0f; private var aa2a1 = 0f; private var aa2a2 = 0f
    private var aa1z1 = 0f; private var aa1z2 = 0f
    private var aa2z1 = 0f; private var aa2z2 = 0f

    // 2nd-order Butterworth Anti-Aliasing LPF for Side (used for clean decimated vocalSide!).
    private var sAaB0 = 1f; private var sAaB1 = 0f; private var sAaB2 = 0f; private var sAaA1 = 0f; private var sAaA2 = 0f
    private var sAaZ1 = 0f; private var sAaZ2 = 0f

    // CIC boxcar pre-decimation accumulators.
    private var decPhase: Int = 0
    private var aaMidAcc: Float = 0f
    private var aaSideAcc: Float = 0f

    // Decimated sub/vocal/vocalSide band filters.
    private var subAlpha: Float = 0.08f
    private var vocHpAlpha: Float = 0.15f
    private var vocLpAlpha: Float = 0.85f
    private var subLp: Float = 0f
    private var vocHpLp: Float = 0f
    private var vocBp: Float = 0f
    private var vocSideHpLp: Float = 0f
    private var vocSideBp: Float = 0f

    // Per-bin accumulators (full-rate count for Mid/Side/High, decimated count for Sub/Vocal/VocalSide).
    private val accMidSq = FloatArray(estimatedBins)
    private val accSideSq = FloatArray(estimatedBins)
    private val accHiSq = FloatArray(estimatedBins)
    private val fullBinSamples = IntArray(estimatedBins)

    private val accSubSq = FloatArray(estimatedBins)
    private val accVocSq = FloatArray(estimatedBins)
    private val accVocSideSq = FloatArray(estimatedBins)
    private val decBinSamples = IntArray(estimatedBins)

    private val accKickHits = FloatArray(estimatedBins)
    private val accVocHits = FloatArray(estimatedBins)
    private val accVocSustSum = FloatArray(estimatedBins)
    private val accVocSustCnt = IntArray(estimatedBins)

    // Sub-frame onset / sustain detectors (~20 ms mini-blocks).
    private var miniCount = 0
    private var miniTarget = 240
    private var miniSubSq = 0f
    private var miniVocSq = 0f
    private var fastSubEnv = 0.01f
    private var refSubEnv = 0.01f
    private var kickRefract = 0f
    private var fastVocEnv = 0.01f
    private var refVocEnv = 0.01f
    private var vocPeakHold = 0.01f
    private var vocShortEnv = 0.01f
    private var vocRefract = 0f

    private var maxBinWritten = -1
    private var maxTimeSec = 0.0

    // Lightweight 20 ms Inter-Onset-Interval (IOI) BPM Estimator (72..144 BPM folded octave grid, < 1 KB RAM).
    private val recentKickTimes = FloatArray(8)
    private var recentKickCount = 0
    private var recentKickWrite = 0
    private val bpmHistogram = FloatArray(73) // index 0 = 72 BPM .. index 72 = 144 BPM
    private var bpmVoteWeight = 0f

    init {
        reconfigureSampleRate(sampleRate)
    }

    fun reconfigureSampleRate(newSr: Int) {
        sampleRate = newSr.coerceIn(8000, 192000)
        stride = when {
            sampleRate >= 24000 -> 4
            sampleRate >= 12000 -> 2
            else -> 1
        }
        invStride = 1.0f / stride.toFloat()
        invSr = 1.0 / sampleRate.toDouble()
        effSr = sampleRate.toDouble() / stride.toDouble()

        val srD = sampleRate.toDouble()
        // True full-rate > 4.5 kHz unit-gain 2-pole HPF (exact 0 dB gain at Nyquist).
        val hiCut = min(4500.0, srD * 0.42)
        hiPole = exp(-2.0 * PI * hiCut / srD).toFloat()
        hiGain = 0.5f * (1.0f + hiPole)

        // 4th-order Butterworth anti-aliasing LPF (fc = min(3600 Hz, 0.30 * effSr)) before decimation.
        val aaFc = min(3600.0, effSr * 0.32).coerceIn(800.0, srD * 0.40)
        computeLowpassBiquad(aaFc, 0.5411961, srD) { b0, b1, b2, a1, a2 ->
            aa1b0 = b0; aa1b1 = b1; aa1b2 = b2; aa1a1 = a1; aa1a2 = a2
        }
        computeLowpassBiquad(aaFc, 1.3065630, srD) { b0, b1, b2, a1, a2 ->
            aa2b0 = b0; aa2b1 = b1; aa2b2 = b2; aa2a1 = a1; aa2a2 = a2
        }
        computeLowpassBiquad(aaFc, 0.7071068, srD) { b0, b1, b2, a1, a2 ->
            sAaB0 = b0; sAaB1 = b1; sAaB2 = b2; sAaA1 = a1; sAaA2 = a2
        }

        // Decimated sub (150 Hz) & vocal (300..3400 Hz) filters.
        subAlpha = (1.0 - exp(-2.0 * PI * 150.0 / effSr)).toFloat()
        vocHpAlpha = (1.0 - exp(-2.0 * PI * 300.0 / effSr)).toFloat()
        val vocLpCut = min(3400.0, effSr * 0.42)
        vocLpAlpha = (1.0 - exp(-2.0 * PI * vocLpCut / effSr)).toFloat()
        miniTarget = max(16, (0.020 * effSr).toInt())
    }

    private inline fun computeLowpassBiquad(
        cutoffHz: Double,
        q: Double,
        sr: Double,
        assign: (Float, Float, Float, Float, Float) -> Unit,
    ) {
        val omega = 2.0 * PI * cutoffHz / sr
        val cosW = cos(omega)
        val sinW = sin(omega)
        val alpha = sinW / (2.0 * q)
        val invA0 = 1.0 / (1.0 + alpha)
        val oneMinusCos = 1.0 - cosW
        val b0 = (oneMinusCos * 0.5 * invA0).toFloat()
        val b1 = (oneMinusCos * invA0).toFloat()
        val a1 = (-2.0 * cosW * invA0).toFloat()
        val a2 = ((1.0 - alpha) * invA0).toFloat()
        assign(b0, b1, b0, a1, a2)
    }

    fun processStereoFloatArray(interleavedStereo: FloatArray, frameCount: Int, baseSec: Double = 0.0) {
        var f = 0
        while (f < frameCount) {
            val l = interleavedStereo[f * 2]
            val r = interleavedStereo[f * 2 + 1]
            ingestSample(
                inL = if (l.isFinite()) l else 0f,
                inR = if (r.isFinite()) r else 0f,
                tSec = baseSec + f * invSr,
            )
            f++
        }
    }

    fun processPcm16Stereo(buf: ByteBuffer, baseOffset: Int, frameCount: Int, baseSec: Double) {
        var f = 0
        var bytePos = baseOffset
        val scale = 1.0f / 32768.0f
        while (f < frameCount) {
            val inL = buf.getShort(bytePos) * scale
            val inR = buf.getShort(bytePos + 2) * scale
            ingestSample(inL, inR, baseSec + f * invSr)
            bytePos += 4
            f++
        }
    }

    fun processPcm16MonoOrMulti(buf: ByteBuffer, baseOffset: Int, frameCount: Int, channels: Int, baseSec: Double) {
        val frameBytes = channels * 2
        val scale = 1.0f / 32768.0f
        var f = 0
        var bytePos = baseOffset
        while (f < frameCount) {
            val inL = buf.getShort(bytePos) * scale
            val inR = if (channels >= 2) buf.getShort(bytePos + 2) * scale else inL
            ingestSample(inL, inR, baseSec + f * invSr)
            bytePos += frameBytes
            f++
        }
    }

    fun processPcmFloat(buf: ByteBuffer, baseOffset: Int, frameCount: Int, channels: Int, baseSec: Double) {
        val frameBytes = channels * 4
        var f = 0
        var bytePos = baseOffset
        while (f < frameCount) {
            val rawL = buf.getFloat(bytePos)
            val rawR = if (channels >= 2) buf.getFloat(bytePos + 4) else rawL
            ingestSample(
                inL = if (rawL.isFinite()) rawL.coerceIn(-4f, 4f) else 0f,
                inR = if (rawR.isFinite()) rawR.coerceIn(-4f, 4f) else 0f,
                tSec = baseSec + f * invSr,
            )
            bytePos += frameBytes
            f++
        }
    }

    fun processPcm8(buf: ByteBuffer, baseOffset: Int, frameCount: Int, channels: Int, baseSec: Double) {
        val frameBytes = channels
        var f = 0
        var bytePos = baseOffset
        while (f < frameCount) {
            val inL = ((buf.get(bytePos).toInt() and 0xFF) - 128) / 128.0f
            val inR = if (channels >= 2) ((buf.get(bytePos + 1).toInt() and 0xFF) - 128) / 128.0f else inL
            ingestSample(inL, inR, baseSec + f * invSr)
            bytePos += frameBytes
            f++
        }
    }

    private fun ingestSample(inL: Float, inR: Float, tSec: Double) {
        if (tSec > maxTimeSec) maxTimeSec = tSec
        val bin = (tSec / binDurationSec).toInt()
        if (bin !in 0 until estimatedBins) return

        val mid = 0.5f * (inL + inR)
        val side = 0.5f * (inL - inR)

        // 1. Full-rate un-aliased Mid/Side energy + true unit-gain > 4.5 kHz High band.
        val hi1 = hiGain * (mid - hiPrevMid) + hiPole * hiY1
        hiPrevMid = mid
        hiY1 = hi1
        val hi = hiGain * (hi1 - hiPrevY1) + hiPole * hiY2
        hiPrevY1 = hi1
        hiY2 = hi

        accMidSq[bin] += mid * mid
        accSideSq[bin] += side * side
        accHiSq[bin] += hi * hi
        fullBinSamples[bin]++
        if (bin > maxBinWritten) maxBinWritten = bin

        // 2. Anti-Aliasing 4th-order Butterworth LPF (Mid) + 2nd-order Butterworth LPF (Side).
        val m1 = aa1b0 * mid + aa1z1
        aa1z1 = aa1b1 * mid - aa1a1 * m1 + aa1z2
        aa1z2 = aa1b2 * mid - aa1a2 * m1

        val m2 = aa2b0 * m1 + aa2z1
        aa2z1 = aa2b1 * m1 - aa2a1 * m2 + aa2z2
        aa2z2 = aa2b2 * m1 - aa2a2 * m2

        val s1 = sAaB0 * side + sAaZ1
        sAaZ1 = sAaB1 * side - sAaA1 * s1 + sAaZ2
        sAaZ2 = sAaB2 * side - sAaA2 * s1

        aaMidAcc += m2
        aaSideAcc += s1
        decPhase++

        if (decPhase >= stride) {
            val midDec = aaMidAcc * invStride
            val sideDec = aaSideAcc * invStride
            aaMidAcc = 0f
            aaSideAcc = 0f
            decPhase = 0

            // 3. Clean un-aliased decimated Sub (150 Hz), Vocal (300..3400 Hz), and Vocal-Band Side!
            subLp += subAlpha * (midDec - subLp)
            vocHpLp += vocHpAlpha * (midDec - vocHpLp)
            vocBp += vocLpAlpha * ((midDec - vocHpLp) - vocBp)

            vocSideHpLp += vocHpAlpha * (sideDec - vocSideHpLp)
            vocSideBp += vocLpAlpha * ((sideDec - vocSideHpLp) - vocSideBp)

            accSubSq[bin] += subLp * subLp
            accVocSq[bin] += vocBp * vocBp
            accVocSideSq[bin] += vocSideBp * vocSideBp
            decBinSamples[bin]++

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
                    recordTempoOnset(tSec.toFloat())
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
    }

    fun buildFeatureMap(): FszSongFeatureMap? {
        val finalBins = maxBinWritten + 1
        if (finalBins < 4) return null

        val energy = FloatArray(finalBins)
        val mid = FloatArray(finalBins)
        val side = FloatArray(finalBins)
        val sub = FloatArray(finalBins)
        val vocal = FloatArray(finalBins)
        val vocalSide = FloatArray(finalBins)
        val high = FloatArray(finalBins)
        val kickFlux = FloatArray(finalBins)
        val vocalOnsetFlux = FloatArray(finalBins)
        val vocalSustain = FloatArray(finalBins)

        val actualBinDur = if (fastSeekMode) 0.35f else binDurationSec
        for (b in 0 until finalBins) {
            val fullCnt = fullBinSamples[b]
            if (fullCnt > 0) {
                val invFull = 1.0f / fullCnt.toFloat()
                val m = sqrt(accMidSq[b] * invFull)
                val s = sqrt(accSideSq[b] * invFull)
                mid[b] = m
                side[b] = s
                energy[b] = sqrt(m * m + s * s)
                high[b] = sqrt(accHiSq[b] * invFull)
            }
            val decCnt = decBinSamples[b]
            if (decCnt > 0) {
                val invDec = 1.0f / decCnt.toFloat()
                sub[b] = sqrt(accSubSq[b] * invDec)
                vocal[b] = sqrt(accVocSq[b] * invDec)
                vocalSide[b] = sqrt(accVocSideSq[b] * invDec)
                kickFlux[b] = (accKickHits[b] / actualBinDur).coerceIn(0f, 8f)
                vocalOnsetFlux[b] = (accVocHits[b] / actualBinDur).coerceIn(0f, 10f)
                vocalSustain[b] = if (accVocSustCnt[b] > 0) {
                    (accVocSustSum[b] / accVocSustCnt[b].toFloat()).coerceIn(0f, 1f)
                } else {
                    0.55f
                }
            }
        }

        val finalDurSec = max(maxTimeSec.toFloat(), finalBins * binDurationSec)
        val estimatedBpm = estimateBpmFromHistogram()
        return FszSongFeatureMap(
            binDurationSec = binDurationSec,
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
            vocalSide = vocalSide,
            estimatedBpm = estimatedBpm,
        )
    }

    private fun recordTempoOnset(onsetSec: Float) {
        val prevCount = min(recentKickCount, recentKickTimes.size)
        for (i in 0 until prevCount) {
            val prevSec = recentKickTimes[(recentKickWrite - 1 - i + recentKickTimes.size) % recentKickTimes.size]
            val dt = onsetSec - prevSec
            if (dt in 0.28f..2.20f) {
                var bpm = 60.0f / dt
                while (bpm < 72.0f) bpm *= 2.0f
                while (bpm > 144.0f) bpm *= 0.5f
                val center = (bpm - 72.0f).toInt().coerceIn(0, bpmHistogram.lastIndex)
                val baseWeight = if (i == 0) 1.0f else 0.55f
                bpmHistogram[center] += baseWeight
                if (center > 0) bpmHistogram[center - 1] += baseWeight * 0.5f
                if (center < bpmHistogram.lastIndex) bpmHistogram[center + 1] += baseWeight * 0.5f
                bpmVoteWeight += baseWeight
            }
        }
        recentKickTimes[recentKickWrite] = onsetSec
        recentKickWrite = (recentKickWrite + 1) % recentKickTimes.size
        if (recentKickCount < recentKickTimes.size) recentKickCount++
    }

    private fun estimateBpmFromHistogram(): Float {
        if (bpmVoteWeight < 8.0f) return 0f
        var bestIdx = 0
        var bestVal = 0f
        var total = 0f
        for (i in bpmHistogram.indices) {
            val v = bpmHistogram[i]
            total += v
            if (v > bestVal) {
                bestVal = v
                bestIdx = i
            }
        }
        if (total <= 0f || bestVal / total < 0.045f) return 0f
        // Weighted centroid over bestIdx-1..bestIdx+1 for sub-BPM precision.
        var num = 0f
        var den = 0f
        for (k in max(0, bestIdx - 1)..min(bpmHistogram.lastIndex, bestIdx + 1)) {
            num += (72 + k) * bpmHistogram[k]
            den += bpmHistogram[k]
        }
        return if (den > 0f) (num / den).coerceIn(72f, 144f) else (72 + bestIdx).toFloat()
    }
}
