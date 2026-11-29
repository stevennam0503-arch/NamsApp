package com.namsapp.lab.audio

import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import com.namsapp.lab.ui.theme.NamsStrings
import com.example.eight_d_pulse_player.FszScene
import com.example.eight_d_pulse_player.SpatialCarSeat
import com.example.eight_d_pulse_player.SpatialConfigSnapshot
import com.example.eight_d_pulse_player.SpatialLiveRoomPreset
import com.example.eight_d_pulse_player.SpatialLiveTonePreset
import com.example.eight_d_pulse_player.SpatialOutputProfile
import com.example.eight_d_pulse_player.SpatialPatternKind
import com.namsapp.lab.data.LyricsRepository
import com.namsapp.lab.data.MediaStoreScanner
import com.namsapp.lab.data.NamsSqliteDatabase
import com.namsapp.lab.domain.AppSettings
import com.namsapp.lab.domain.LeastPlayedImbalanceEvent
import com.namsapp.lab.domain.LeastPlayedRules
import com.namsapp.lab.domain.ListenStats
import com.namsapp.lab.domain.LyricLine
import com.namsapp.lab.domain.MAX_LEAST_PLAYED_HISTORY
import com.namsapp.lab.domain.PLAY_COUNT_THRESHOLD_MS
import com.namsapp.lab.domain.PlayerState
import com.namsapp.lab.domain.RepeatMode
import com.namsapp.lab.domain.SLEEP_FADE_DURATION_SECONDS
import com.namsapp.lab.domain.ShuffleMode
import com.namsapp.lab.domain.Song
import com.namsapp.lab.domain.SongSpatialPreset
import com.namsapp.lab.domain.SongSpatialSegment
import com.namsapp.lab.domain.TagItem
import com.namsapp.lab.domain.UserPlaylist
import com.namsapp.lab.domain.buildSpatialConfigSnapshot
import com.namsapp.lab.domain.fisherYatesShuffle
import com.namsapp.lab.domain.isValidAutoLeastPlayedCandidate
import com.namsapp.lab.domain.normalizeAppSettings
import com.namsapp.lab.domain.pickLeastPlayedCandidateExcluding
import com.namsapp.lab.domain.reconcileLeastPlayedNextCandidate
import com.namsapp.lab.domain.reconcileMoodQueue
import com.namsapp.lab.domain.recoverUnavailableSongInLeastPlayed
import com.namsapp.lab.domain.replaceFailedCrossfadeCandidateInQueue
import com.namsapp.lab.domain.resolveQueueIndex
import com.namsapp.lab.domain.restoreQueueWithInvariants
import com.namsapp.lab.domain.shuffleAvoidingFirst
import com.namsapp.lab.domain.songsForMoodShuffle
import com.namsapp.lab.domain.weightedLeastPlayedChoice
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.util.WeakHashMap
import kotlin.math.min

data class SessionSnapshot(
    val song: Song?,
    val previousSong: Song?,
    val nextSong: Song?,
    val hasPrevious: Boolean,
    val hasNext: Boolean,
    val isPlaying: Boolean,
    val speed: Float,
)

data class MusicUiState(
    val loading: Boolean = true,
    val scanning: Boolean = false,
    val songs: List<Song> = emptyList(),
    val tags: List<TagItem> = emptyList(),
    val playlists: List<UserPlaylist> = emptyList(),
    val settings: AppSettings = AppSettings(),
    val effectiveConfig: SpatialConfigSnapshot = SpatialConfigSnapshot.OFF,
    val currentSong: Song? = null,
    val queue: List<Song> = emptyList(),
    val queueIndex: Int = -1,
    val isPlaying: Boolean = false,
    val durationMs: Long = 0L,
    val shuffleMode: ShuffleMode = ShuffleMode.OFF,
    val selectedMoods: Set<String> = emptySet(),
    val pitchSemitones: Double = 0.0,
    val lyrics: List<LyricLine> = emptyList(),
    val lyricsLoading: Boolean = false,
    val stats: ListenStats = ListenStats(),
    val imbalanceEvent: LeastPlayedImbalanceEvent? = null,
    val sleepRemainingSeconds: Int? = null,
    val sleepAtTrackEnd: Boolean = false,
    val appForeground: Boolean = true,
    val errorMessage: String? = null,
    val noticeMessage: String? = null,
)

/**
 * Pure Android Native MusicController combining library DB, Least-Played rules,
 * fixed 3-second real-time view-count tracking, NamsIdea segment automation,
 * Sleep Timer, and Dual-Pipeline Offload/PCM playback.
 */
class MusicController(
    private val appContext: Context,
) : DualPathAudioListener {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val db = NamsSqliteDatabase(appContext)
    private val scanner = MediaStoreScanner(appContext)
    private val lyricsRepository = LyricsRepository()
    private val audioEngine = DualPathAudioEngine(appContext, this)

    private var sessionBridge: NamsSessionBridgePlayer? = null
    private var mediaControllerFuture: ListenableFuture<MediaController>? = null
    private var mediaControllerFutureStarted = false
    private var initialized = false
    private var pendingAutoScanPermission = false

    private fun strings(): NamsStrings = NamsStrings.forCode(globalSettings.languageCode)

    fun refreshAudioTelemetry() {
        audioEngine.sampleTelemetryNow(includeHeavyProbes = true)
    }

    fun flushListenTimeNow() {
        if (audioEngine.isPlaying) {
            stopPlayCountAndListenClocks()
            startPlayCountAndListenClocks()
        }
        flushListenTimeAsync()
    }

    private val _uiState = MutableStateFlow(MusicUiState())
    val uiState: StateFlow<MusicUiState> = _uiState.asStateFlow()
    private val _positionMs = MutableStateFlow(0L)
    val positionMs: StateFlow<Long> = _positionMs.asStateFlow()
    val audioTelemetry: StateFlow<AudioEngineTelemetry> = audioEngine.telemetry

    private var globalSettings: AppSettings = AppSettings()
    private var settings: AppSettings = AppSettings()
    private var effectiveConfig: SpatialConfigSnapshot = SpatialConfigSnapshot.OFF
    private var catalog: List<Song> = emptyList()
    private var songsById: Map<Long, Song> = emptyMap()
    private var queue: MutableList<Song> = mutableListOf()
    private var queueIndex: Int = -1
    private var cycleSongIds: MutableList<Long> = mutableListOf()
    private var shuffleMode: ShuffleMode = ShuffleMode.OFF
    private var selectedMoods: Set<String> = emptySet()
    private var pitchSemitones: Double = 0.0
    private var playbackSpeedOverride: Double? = null
    private var repeatOnceReplayPending: Boolean = false
    private var previousTrackId: Long? = null
    private var leastPlayedCandidateIndex: Int? = null
    private var leastPlayedNextCandidateId: Long? = null
    private val tagOffsetUndo = WeakHashMap<Map<Long, Int>, Map<Long, Map<String, Int>>>()

    private fun leastPlayedMoods(): Set<String> =
        if (shuffleMode == ShuffleMode.LEAST_PLAYED_MOOD) selectedMoods else emptySet()

    private fun tagOffsetFor(song: Song, tagName: String): Int =
        song.tagOffsets.entries.firstOrNull { it.key.equals(tagName, ignoreCase = true) }?.value ?: 0

    private val shouldLoopCurrentVoice: Boolean
        get() = globalSettings.repeatMode == RepeatMode.FOREVER ||
            (globalSettings.repeatMode == RepeatMode.ONCE && !repeatOnceReplayPending)

    // Fixed 3-second real-time view-count tracking (wall-clock, speed-independent, Deep-Sleep-safe!)
    private var playSessionId: Long = 0L
    private var activeSessionSong: Song? = null
    private var playCountEligible: Boolean = false
    private var playCountCounted: Boolean = false
    private var playCountAccumulatedMs: Long = 0L
    private var playCountClockStartMs: Long = -1L

    // Real-time listen time accumulator
    private var pendingListenMs: Long = 0L
    private var listenClockStartMs: Long = -1L

    // Sleep timer state
    private var sleepEndRealtimeMs: Long = -1L
    private var sleepAtTrackEnd: Boolean = false
    private var sleepFading: Boolean = false

    // Crossfade trigger guard per song
    private var crossfadeTriggeredSongId: Long? = null
    private var activeSegmentIndex: Int? = null
    private var segmentAutomationPaused: Boolean = false
    private var uiForeground: Boolean = true

    private val backgroundOneShotRunnable = Runnable {
        onBackgroundWakeupTick()
    }

    private val uiPositionTickerRunnable = object : Runnable {
        override fun run() {
            if (!uiForeground || !audioEngine.isPlaying) return
            val pos = audioEngine.currentPositionMs
            val dur = audioEngine.durationMs
            checkPlayCountThreshold()
            checkSegmentBoundary(pos)
            checkCrossfadeTrigger(pos, dur)
            checkSleepTimer()
            _positionMs.value = pos
            if (dur > 0L && dur != _uiState.value.durationMs) {
                _uiState.update { it.copy(durationMs = dur) }
            }
            mainHandler.postDelayed(this, 250L)
        }
    }

    fun attachSessionBridge(bridge: NamsSessionBridgePlayer) {
        sessionBridge = bridge
        bridge.notifyStateUpdated()
    }

    fun detachSessionBridge(bridge: NamsSessionBridgePlayer?) {
        if (sessionBridge === bridge) {
            sessionBridge = null
            mediaControllerFuture?.let { MediaController.releaseFuture(it) }
            mediaControllerFuture = null
            mediaControllerFutureStarted = false
        }
    }

    fun sessionSnapshot(): SessionSnapshot {
        val cur = currentSong()
        val prev = queue.getOrNull(queueIndex - 1)
        val next = queue.getOrNull(queueIndex + 1)
        val canWrapCycle = (shuffleMode == ShuffleMode.UNIFORM || shuffleMode == ShuffleMode.MOOD) && catalog.size > 1
        return SessionSnapshot(
            song = cur,
            previousSong = prev,
            nextSong = next,
            hasPrevious = cur != null,
            hasNext = cur != null && (next != null || shuffleMode.isLeastPlayed || canWrapCycle),
            isPlaying = audioEngine.playWhenReady,
            speed = audioEngine.playbackSpeed,
        )
    }

    fun onPermissionsReady(hasAudioPermission: Boolean) {
        if (!hasAudioPermission) return
        if (initialized) {
            if (catalog.isEmpty()) scanLibrary()
        } else {
            pendingAutoScanPermission = true
        }
    }

    fun isPlayingNow(): Boolean = audioEngine.playWhenReady

    fun currentPositionMs(): Long = audioEngine.currentPositionMs

    fun setUiForeground(foreground: Boolean) {
        uiForeground = foreground
        _uiState.update { it.copy(appForeground = foreground) }
        if (foreground) {
            if (audioEngine.isPlaying) {
                mainHandler.removeCallbacks(uiPositionTickerRunnable)
                mainHandler.post(uiPositionTickerRunnable)
            }
        } else {
            mainHandler.removeCallbacks(uiPositionTickerRunnable)
            scheduleNextBackgroundWakeup()
            persistPlayerStateAsync()
        }
    }

    fun initialize() {
        scope.launch {
            val loaded = withContext(Dispatchers.IO) {
                val s = db.getSettings()
                val songs = db.getSongs()
                val tags = db.getTags()
                val playlists = db.getPlaylists()
                val ps = db.getPlayerState()
                val stats = db.getListenStats(songs)
                Triple(Triple(s, songs, tags), Triple(playlists, ps, stats), Unit)
            }
            globalSettings = normalizeAppSettings(loaded.first.first)
            settings = globalSettings
            catalog = loaded.first.second
            songsById = catalog.associateBy { it.id }
            val tags = loaded.first.third
            val playlists = loaded.second.first
            val ps = loaded.second.second
            val stats = loaded.second.third

            audioEngine.setLooping(shouldLoopCurrentVoice)
            audioEngine.setCrossfadeSeconds(globalSettings.crossfadeSeconds)
            audioEngine.setOffloadSettingEnabled(globalSettings.hardwareOffloadEnabled)

            if (ps != null) {
                shuffleMode = ps.shuffleMode
                selectedMoods = ps.selectedMoods
                cycleSongIds = ps.cycleSongIds.toMutableList()
                val restoredQueue = ps.queueSongIds.mapNotNull { songsById[it] }.toMutableList()
                val currentFromDb = ps.currentSongId?.let { songsById[it] }
                if (currentFromDb != null && restoredQueue.none { it.id == currentFromDb.id }) {
                    restoredQueue.add(0, currentFromDb)
                }
                if (restoredQueue.isNotEmpty()) {
                    val outcome = restoreQueueWithInvariants(
                        restoredQueue = restoredQueue,
                        currentSongId = ps.currentSongId,
                        savedQueueIndex = ps.queueIndex,
                        shuffleMode = shuffleMode,
                    )
                    queue = outcome.queue.toMutableList()
                    queueIndex = outcome.queueIndex
                    leastPlayedCandidateIndex = outcome.candidateIndex
                    leastPlayedNextCandidateId = outcome.candidateId
                    val targetSong = queue.getOrNull(queueIndex)
                    playCountCounted = ps.playCountCounted
                    playCountAccumulatedMs = ps.playCountAccumulatedMs
                    pendingListenMs = ps.pendingListenMs
                    if (targetSong != null) {
                        prepareRestoredSong(targetSong, ps.positionMs)
                    }
                }
            }

            initialized = true
            _uiState.update {
                it.copy(
                    loading = false,
                    songs = catalog,
                    tags = tags,
                    playlists = playlists,
                    settings = settings,
                    effectiveConfig = effectiveConfig,
                    currentSong = currentSong(),
                    queue = queue.toList(),
                    queueIndex = queueIndex,
                    shuffleMode = shuffleMode,
                    selectedMoods = selectedMoods,
                    stats = stats,
                )
            }
            sessionBridge?.notifyStateUpdated()
            if (pendingAutoScanPermission && catalog.isEmpty()) {
                pendingAutoScanPermission = false
                scanLibrary()
            }
        }
    }

    fun scanLibrary(removeMissing: Boolean = true) {
        if (_uiState.value.scanning) return
        _uiState.update { it.copy(scanning = true, errorMessage = null) }
        scope.launch {
            try {
                val (added, updatedSongs, tags, playlists, stats) = withContext(Dispatchers.IO) {
                    val scanned = scanner.scanDeviceAudio(
                        minDurationMs = globalSettings.minimumDurationSeconds * 1000L,
                        includeDirs = globalSettings.scanDirectories,
                        excludeDirs = globalSettings.excludedDirectories,
                    )
                    val existing = db.getSongs()
                    val initialViews = LeastPlayedRules(existing, maxGap = globalSettings.leastPlayedMaxGap)
                        .initialViewsForNewSong()
                    val addedCount = db.syncScannedTracks(scanned, initialViews, removeMissing = removeMissing)
                    val refreshed = db.getSongs()
                    listOf(addedCount, refreshed, db.getTags(), db.getPlaylists(), db.getListenStats(refreshed))
                }
                @Suppress("UNCHECKED_CAST")
                catalog = updatedSongs as List<Song>
                songsById = catalog.associateBy { it.id }
                queue = queue.mapNotNull { songsById[it.id] }.toMutableList()
                if (queueIndex >= queue.size) queueIndex = queue.lastIndex

                @Suppress("UNCHECKED_CAST")
                _uiState.update {
                    it.copy(
                        scanning = false,
                        songs = catalog,
                        tags = tags as List<TagItem>,
                        playlists = playlists as List<UserPlaylist>,
                        queue = queue.toList(),
                        queueIndex = queueIndex,
                        currentSong = currentSong(),
                        stats = stats as ListenStats,
                        noticeMessage = strings().scannedSongsNotice(catalog.size, added as Int),
                    )
                }
                refreshLeastPlayedNextAndPreload()
                if (shuffleMode == ShuffleMode.MOOD) {
                    reconcileMoodQueueAfterUpdate(catalog)
                }
            } catch (e: SecurityException) {
                _uiState.update {
                    it.copy(scanning = false, errorMessage = strings().noAudioPermissionError)
                }
            } catch (e: Exception) {
                _uiState.update {
                    it.copy(scanning = false, errorMessage = strings().scanErrorNotice(e.message))
                }
            }
        }
    }

    fun playFromList(songs: List<Song>, startIndex: Int) {
        if (songs.isEmpty() || startIndex !in songs.indices) return
        val chosen = songs[startIndex]
        if (chosen.id != currentSong()?.id) cancelOnceRepeat()
        cycleSongIds = songs.map { it.id }.toMutableList()
        queue = when (shuffleMode) {
            ShuffleMode.OFF -> songs.toMutableList()
            ShuffleMode.UNIFORM -> {
                val rest = songs.filter { it.id != chosen.id }
                (listOf(chosen) + fisherYatesShuffle(rest)).toMutableList()
            }
            ShuffleMode.MOOD -> songsForMoodShuffle(catalog, selectedMoods, currentSong = chosen).toMutableList()
            ShuffleMode.LEAST_PLAYED, ShuffleMode.LEAST_PLAYED_MOOD -> mutableListOf(chosen)
        }
        queueIndex = if (shuffleMode == ShuffleMode.OFF) startIndex else 0
        leastPlayedCandidateIndex = null
        leastPlayedNextCandidateId = null
        startSongAtQueueIndex(queueIndex, initialPositionMs = 0L, startPaused = false)
    }

    fun playQueueIndex(index: Int) {
        if (index !in queue.indices) return
        audioEngine.cancelCrossfade()
        if (queue[index].id != currentSong()?.id) cancelOnceRepeat()
        queueIndex = index
        if (leastPlayedCandidateIndex != null && queueIndex >= leastPlayedCandidateIndex!!) {
            leastPlayedCandidateIndex = null
            leastPlayedNextCandidateId = null
        }
        trimLeastPlayedHistory()
        startSongAtQueueIndex(queueIndex, initialPositionMs = 0L, startPaused = false)
    }

    fun play() {
        val cur = currentSong()
        if (cur == null) {
            if (catalog.isNotEmpty()) playFromList(catalog, 0)
            return
        }
        ensureServiceStarted()
        audioEngine.resume()
    }

    fun pause() {
        stopPlayCountAndListenClocks()
        checkPlayCountThreshold()
        flushListenTimeAsync()
        audioEngine.pause()
        persistPlayerStateAsync()
    }

    fun togglePlayPause() {
        if (audioEngine.playWhenReady) pause() else play()
    }

    fun stop() {
        stopPlayCountAndListenClocks()
        checkPlayCountThreshold()
        flushListenTimeAsync()
        cancelSleepTimer()
        audioEngine.stop()
        _positionMs.value = 0L
        _uiState.update { it.copy(isPlaying = false) }
        sessionBridge?.notifyStateUpdated()
        persistPlayerStateAsync()
    }

    fun seekTo(positionMs: Long) {
        audioEngine.seekTo(positionMs)
        _positionMs.value = positionMs
        checkSegmentBoundary(positionMs, force = true)
        scheduleNextBackgroundWakeup()
        sessionBridge?.notifyStateUpdated()
    }

    fun next() {
        cancelOnceRepeat()
        advanceToNextTrack(allowPauseAtEnd = false)
    }

    private fun advanceToNextTrack(allowPauseAtEnd: Boolean) {
        audioEngine.cancelCrossfade()
        if (queue.isEmpty()) return
        val outgoingId = currentSong()?.id
        if (shuffleMode.isLeastPlayed) {
            refreshLeastPlayedNextAndPreload()
            val moods = leastPlayedMoods()
            val rules = LeastPlayedRules(catalog, moods = moods, maxGap = globalSettings.leastPlayedMaxGap)
            val preloaded = queue.getOrNull(queueIndex + 1)?.let { songsById[it.id] ?: it }
            val chosen = if (preloaded != null &&
                isValidAutoLeastPlayedCandidate(
                    candidate = preloaded,
                    catalogIds = songsById.keys,
                    rules = rules,
                    precedingId = outgoingId,
                )
            ) {
                preloaded
            } else {
                weightedLeastPlayedChoice(
                    songs = catalog,
                    excludingId = outgoingId,
                    moods = moods,
                    maxGap = globalSettings.leastPlayedMaxGap,
                    precomputedRules = rules,
                )
            }
            if (chosen == null) {
                handleNoLeastPlayedCandidate()
                return
            }
            if (queueIndex + 1 < queue.size) {
                queue[queueIndex + 1] = chosen
            } else {
                queue.add(chosen)
            }
            previousTrackId = outgoingId
            queueIndex++
            if (leastPlayedCandidateIndex != null && queueIndex >= leastPlayedCandidateIndex!!) {
                leastPlayedCandidateIndex = null
                leastPlayedNextCandidateId = null
            }
            trimLeastPlayedHistory()
            startSongAtQueueIndex(queueIndex, 0L, startPaused = false)
            return
        }

        if (queueIndex + 1 < queue.size) {
            previousTrackId = outgoingId
            queueIndex++
            startSongAtQueueIndex(queueIndex, 0L, startPaused = false)
            return
        }

        when (shuffleMode) {
            ShuffleMode.OFF -> {
                if (allowPauseAtEnd) pause()
            }
            ShuffleMode.UNIFORM -> startNextUniformShuffleCycle()
            ShuffleMode.MOOD -> startNextMoodShuffleCycle()
            ShuffleMode.LEAST_PLAYED, ShuffleMode.LEAST_PLAYED_MOOD -> Unit
        }
    }

    private fun startNextUniformShuffleCycle() {
        val current = currentSong()
        val source = if (cycleSongIds.isNotEmpty()) {
            cycleSongIds.mapNotNull { songsById[it] }.ifEmpty { catalog }
        } else {
            catalog
        }
        val remaining = source.filter { it.id != current?.id }
        val nextCycle = shuffleAvoidingFirst(
            songs = remaining,
            avoidFirstIds = setOfNotNull(previousTrackId),
        ).toMutableList()
        if (current != null) nextCycle.add(current)
        if (nextCycle.isEmpty()) {
            pause()
            return
        }
        previousTrackId = current?.id
        queue = nextCycle
        queueIndex = 0
        startSongAtQueueIndex(0, 0L, startPaused = false)
    }

    private fun startNextMoodShuffleCycle() {
        val current = currentSong()
        val lowerMoods = selectedMoods.map { it.lowercase() }.toSet()
        val moodSongs = catalog.filter { s -> s.moodTags.any { it.lowercase() in lowerMoods } }
        val remaining = moodSongs.filter { it.id != current?.id }
        val shuffled = shuffleAvoidingFirst(
            songs = remaining,
            avoidFirstIds = setOfNotNull(previousTrackId),
        ).toMutableList()
        if (current != null && current.moodTags.any { it.lowercase() in lowerMoods }) {
            shuffled.add(current)
        }
        if (shuffled.isEmpty()) {
            pause()
            return
        }
        previousTrackId = current?.id
        queue = shuffled
        queueIndex = 0
        startSongAtQueueIndex(0, 0L, startPaused = false)
    }

    private fun trimLeastPlayedHistory() {
        if (!shuffleMode.isLeastPlayed || queueIndex <= MAX_LEAST_PLAYED_HISTORY) return
        val excess = queueIndex - MAX_LEAST_PLAYED_HISTORY
        repeat(excess) { queue.removeAt(0) }
        queueIndex -= excess
        val cIdx = leastPlayedCandidateIndex
        if (cIdx != null) {
            val shifted = cIdx - excess
            if (shifted > queueIndex) {
                leastPlayedCandidateIndex = shifted
            } else {
                leastPlayedCandidateIndex = null
                leastPlayedNextCandidateId = null
            }
        }
    }

    fun previous() {
        cancelOnceRepeat()
        audioEngine.cancelCrossfade()
        if (audioEngine.currentPositionMs > 3_000L) {
            seekTo(0L)
            return
        }
        if (queueIndex > 0) {
            previousTrackId = currentSong()?.id
            queueIndex--
            startSongAtQueueIndex(queueIndex, 0L, startPaused = false)
        } else {
            seekTo(0L)
        }
    }

    fun moveQueueItem(from: Int, to: Int) {
        if (from !in queue.indices || to !in queue.indices || from == to) return
        audioEngine.cancelCrossfade()
        val moved = queue.removeAt(from)
        queue.add(to, moved)
        queueIndex = when {
            queueIndex == from -> to
            from < queueIndex && to >= queueIndex -> queueIndex - 1
            from > queueIndex && to <= queueIndex -> queueIndex + 1
            else -> queueIndex
        }
        var cIdx = leastPlayedCandidateIndex
        if (cIdx != null) {
            cIdx = when {
                cIdx == from -> to
                from < cIdx && to >= cIdx -> cIdx - 1
                from > cIdx && to <= cIdx -> cIdx + 1
                else -> cIdx
            }
            if (cIdx <= queueIndex) {
                leastPlayedCandidateIndex = null
                leastPlayedNextCandidateId = null
            } else {
                leastPlayedCandidateIndex = cIdx
            }
        }
        _uiState.update { it.copy(queue = queue.toList(), queueIndex = queueIndex) }
        syncNextTrackPreload()
        sessionBridge?.notifyStateUpdated()
        persistPlayerStateAsync()
    }

    fun removeQueueItem(index: Int) {
        if (index !in queue.indices || index == queueIndex) return
        audioEngine.cancelCrossfade()
        val removed = queue[index]
        val isAutoCandidate = shuffleMode.isLeastPlayed &&
            leastPlayedCandidateIndex != null &&
            index == leastPlayedCandidateIndex &&
            removed.id == leastPlayedNextCandidateId
        if (isAutoCandidate || (shuffleMode.isLeastPlayed && index == queueIndex + 1)) {
            // Keep full-catalog `rules` so blocked songs are NEVER selected!
            val oldNextId = removed.id
            val moods = leastPlayedMoods()
            val rules = LeastPlayedRules(catalog, moods = moods, maxGap = globalSettings.leastPlayedMaxGap)
            val candidate = pickLeastPlayedCandidateExcluding(
                rules = rules,
                excludedIds = setOfNotNull(currentSong()?.id, oldNextId),
            ) ?: weightedLeastPlayedChoice(
                songs = catalog,
                excludingId = currentSong()?.id,
                moods = moods,
                maxGap = globalSettings.leastPlayedMaxGap,
                precomputedRules = rules,
            )
            if (candidate != null) {
                queue[index] = candidate
                leastPlayedCandidateIndex = index
                leastPlayedNextCandidateId = candidate.id
            } else {
                queue.removeAt(index)
                leastPlayedCandidateIndex = null
                leastPlayedNextCandidateId = null
            }
            _uiState.update { it.copy(queue = queue.toList(), queueIndex = queueIndex) }
            syncNextTrackPreload()
            sessionBridge?.notifyStateUpdated()
            persistPlayerStateAsync()
            return
        }
        queue.removeAt(index)
        if (index < queueIndex) queueIndex--
        val cIdx = leastPlayedCandidateIndex
        if (cIdx != null && index < cIdx) {
            leastPlayedCandidateIndex = cIdx - 1
        }
        _uiState.update { it.copy(queue = queue.toList(), queueIndex = queueIndex) }
        syncNextTrackPreload()
        sessionBridge?.notifyStateUpdated()
        persistPlayerStateAsync()
    }

    fun addToQueueNext(song: Song) {
        audioEngine.cancelCrossfade()
        if (queue.isEmpty() || queueIndex < 0) {
            playFromList(listOf(song), 0)
            return
        }
        // Mirror `player_manager.dart` `_playNext`: remove any duplicate future occurrences before inserting!
        for (i in queue.lastIndex downTo (queueIndex + 1)) {
            if (queue[i].id == song.id) {
                val cIdx = leastPlayedCandidateIndex
                val wasAuto = shuffleMode.isLeastPlayed &&
                    cIdx != null &&
                    i == cIdx &&
                    queue[i].id == leastPlayedNextCandidateId
                queue.removeAt(i)
                if (wasAuto) {
                    leastPlayedCandidateIndex = null
                    leastPlayedNextCandidateId = null
                } else if (cIdx != null && i < cIdx) {
                    leastPlayedCandidateIndex = cIdx - 1
                }
            }
        }
        val insertAt = (queueIndex + 1).coerceIn(0, queue.size)
        queue.add(insertAt, song)
        if (leastPlayedCandidateIndex != null && leastPlayedCandidateIndex!! >= insertAt) {
            leastPlayedCandidateIndex = leastPlayedCandidateIndex!! + 1
        }
        _uiState.update {
            it.copy(
                queue = queue.toList(),
                noticeMessage = strings().queuedPlayNextNotice(song.title),
            )
        }
        syncNextTrackPreload()
        sessionBridge?.notifyStateUpdated()
        persistPlayerStateAsync()
    }

    fun setShuffleMode(mode: ShuffleMode, moods: Set<String> = selectedMoods) {
        // L2: Cancel active crossfade immediately before switching shuffle mode / mood!
        audioEngine.cancelCrossfade()
        crossfadeTriggeredSongId = null
        leastPlayedCandidateIndex = null
        leastPlayedNextCandidateId = null

        val effectiveMoods = if (mode.requiresMoods) moods else emptySet()
        if (mode.requiresMoods && effectiveMoods.isEmpty()) {
            shuffleMode = ShuffleMode.OFF
            selectedMoods = emptySet()
        } else {
            shuffleMode = mode
            selectedMoods = effectiveMoods
        }
        val cur = currentSong()
        if (cur != null) {
            val activeSource = if (cycleSongIds.isNotEmpty()) {
                cycleSongIds.mapNotNull { songsById[it] }.ifEmpty { catalog }
            } else {
                catalog
            }
            when (shuffleMode) {
                ShuffleMode.OFF -> {
                    val regular = activeSource.toMutableList()
                    if (regular.none { it.id == cur.id }) regular.add(0, cur)
                    queue = regular
                    queueIndex = queue.indexOfFirst { it.id == cur.id }.coerceAtLeast(0)
                }
                ShuffleMode.UNIFORM -> {
                    val rest = activeSource.filter { it.id != cur.id }
                    queue = (listOf(cur) + fisherYatesShuffle(rest)).toMutableList()
                    queueIndex = 0
                }
                ShuffleMode.MOOD -> {
                    queue = songsForMoodShuffle(catalog, selectedMoods, currentSong = cur).toMutableList()
                    queueIndex = 0
                }
                ShuffleMode.LEAST_PLAYED, ShuffleMode.LEAST_PLAYED_MOOD -> {
                    val rawHistory = if (queueIndex > 0) queue.take(queueIndex) else emptyList()
                    val history = if (rawHistory.size > MAX_LEAST_PLAYED_HISTORY) {
                        rawHistory.takeLast(MAX_LEAST_PLAYED_HISTORY)
                    } else {
                        rawHistory
                    }
                    queue = (history + cur).toMutableList()
                    queueIndex = history.size
                }
            }
        }
        _uiState.update {
            it.copy(
                shuffleMode = shuffleMode,
                selectedMoods = selectedMoods,
                queue = queue.toList(),
                queueIndex = queueIndex,
            )
        }
        refreshLeastPlayedNextAndPreload()
        scheduleNextBackgroundWakeup()
        sessionBridge?.notifyStateUpdated()
        persistPlayerStateAsync()
    }

    private fun cancelOnceRepeat() {
        if (globalSettings.repeatMode != RepeatMode.ONCE) return
        repeatOnceReplayPending = false
        globalSettings = globalSettings.copy(repeatMode = RepeatMode.OFF)
        settings = settings.copy(repeatMode = RepeatMode.OFF)
        audioEngine.setLooping(shouldLoopCurrentVoice)
        _uiState.update { it.copy(settings = settings) }
        syncNextTrackPreload()
        scope.launch(Dispatchers.IO) { db.saveSettings(globalSettings) }
    }

    fun cycleRepeatMode(): RepeatMode {
        val nextMode = when (globalSettings.repeatMode) {
            RepeatMode.OFF -> RepeatMode.ONCE
            RepeatMode.ONCE -> RepeatMode.FOREVER
            RepeatMode.FOREVER -> RepeatMode.OFF
        }
        repeatOnceReplayPending = false
        updateSettings(settings.copy(repeatMode = nextMode))
        return nextMode
    }

    fun readFszDirectorTelemetry(): com.namsapp.lab.domain.FszDirectorTelemetry =
        audioEngine.readFszDirectorTelemetry()

    fun previewSpatialSettings(preview: AppSettings) {
        val norm = normalizeAppSettings(preview)
        val cfg = buildSpatialConfigSnapshot(
            settings = norm,
            song = currentSong(),
            useLiveSettingsDirectly = true,
            pitchSemitonesOverride = pitchSemitones,
            playbackSpeedOverride = playbackSpeedOverride,
        )
        effectiveConfig = cfg
        pitchSemitones = cfg.pitchSemitones
        audioEngine.applySpatialConfig(cfg)
        _uiState.update { it.copy(effectiveConfig = cfg, pitchSemitones = cfg.pitchSemitones) }
        sessionBridge?.notifyStateUpdated()
    }

    fun endSpatialSettingsPreview() {
        pushCurrentSpatialConfigToEngine()
    }

    fun currentSongSpatialPresetMatchesSettings(): Boolean {
        val preset = currentSong()?.spatialPreset ?: return false
        return preset.matches(
            settings = settings,
            eightDEnabled = effectiveConfig.eightDEnabled,
            liveSpaceEnabled = effectiveConfig.liveSpaceEnabled,
            pitchSemitones = effectiveConfig.pitchSemitones,
            playbackSpeed = effectiveConfig.playbackSpeed,
        )
    }

    fun toggleEightD() {
        val next = !settings.eightDEnabled
        updateSettings(
            settings.copy(
                eightDEnabled = next,
                liveSpaceEnabled = if (next) false else settings.liveSpaceEnabled,
            ),
        )
    }

    fun toggleLiveSpace() {
        val next = !settings.liveSpaceEnabled
        updateSettings(
            settings.copy(
                liveSpaceEnabled = next,
                eightDEnabled = if (next) false else settings.eightDEnabled,
            ),
        )
    }

    fun setSpatialPattern(pattern: SpatialPatternKind) {
        updateSettings(settings.copy(spatialPattern = pattern, eightDEnabled = true, liveSpaceEnabled = false))
    }

    fun setLiveSpaceRoom(room: SpatialLiveRoomPreset) {
        updateSettings(settings.withLiveSpacePreset(room).copy(liveSpaceEnabled = true, eightDEnabled = false))
    }

    fun setLiveSpaceTone(tone: SpatialLiveTonePreset) {
        updateSettings(settings.copy(liveSpaceTone = tone))
    }

    fun setOutputProfile(profile: SpatialOutputProfile) {
        updateSettings(settings.copy(outputProfile = profile))
    }

    fun setCarSeat(seat: SpatialCarSeat) {
        updateSettings(settings.copy(carSeatPosition = seat))
    }

    fun setFszLockedScene(scene: FszScene?) {
        audioEngine.setFszLockedScene(scene)
    }

    fun setPitchSemitones(semitones: Double) {
        pitchSemitones = semitones.coerceIn(-12.0, 12.0)
        _uiState.update { it.copy(pitchSemitones = pitchSemitones) }
        pushCurrentSpatialConfigToEngine()
    }

    fun updateSettings(updated: AppSettings) {
        val normalized = normalizeAppSettings(updated)
        val hasSongPreset = currentSong()?.spatialPreset != null
        val prevGlobal = globalSettings
        val nextGlobal = if (hasSongPreset) {
            // Exact parity with `music_controller.dart`: preserve global spatial preferences
            // when toggling 8D/SPACE/sliders on a track that owns a custom NamsIdea preset!
            globalSettings.copy(
                minimumDurationSeconds = normalized.minimumDurationSeconds,
                leastPlayedMaxGap = normalized.leastPlayedMaxGap,
                scanDirectories = normalized.scanDirectories,
                excludedDirectories = normalized.excludedDirectories,
                languageCode = normalized.languageCode,
                themePreference = normalized.themePreference,
                crossfadeSeconds = normalized.crossfadeSeconds,
                repeatMode = normalized.repeatMode,
                animatedBackgroundEnabled = normalized.animatedBackgroundEnabled,
                autoSuggestProfile = normalized.autoSuggestProfile,
                hardwareOffloadEnabled = normalized.hardwareOffloadEnabled,
            )
        } else {
            normalized
        }

        val repeatChanged = nextGlobal.repeatMode != prevGlobal.repeatMode
        val crossfadeChanged = nextGlobal.crossfadeSeconds != prevGlobal.crossfadeSeconds
        val offloadChanged = nextGlobal.hardwareOffloadEnabled != prevGlobal.hardwareOffloadEnabled
        val maxGapChanged = nextGlobal.leastPlayedMaxGap != prevGlobal.leastPlayedMaxGap
        val globalChanged = nextGlobal != prevGlobal
        if (repeatChanged) repeatOnceReplayPending = false

        globalSettings = nextGlobal
        settings = normalized

        if (repeatChanged) audioEngine.setLooping(shouldLoopCurrentVoice)
        if (crossfadeChanged) audioEngine.setCrossfadeSeconds(globalSettings.crossfadeSeconds)
        if (offloadChanged) audioEngine.setOffloadSettingEnabled(globalSettings.hardwareOffloadEnabled)

        pushCurrentSpatialConfigToEngine()
        _uiState.update { it.copy(settings = settings) }
        sessionBridge?.notifyStateUpdated()

        if (maxGapChanged || repeatChanged || crossfadeChanged) {
            refreshLeastPlayedNextAndPreload()
        } else if (globalChanged) {
            // Keep gapless-preloaded next track's SpatialConfigSnapshot synced with new global effect
            // so auto-transition NEVER reverts to the earlier effect from when this song started!
            syncNextTrackPreload()
        }
        if (globalChanged) {
            syncCrossfadeIncomingConfigIfActive()
        }
        scope.launch(Dispatchers.IO) { db.saveSettings(globalSettings) }
    }

    // ---- Least-Played Rescue / Release / Exception (CE-I7 & CE-I10d) ----

    fun rescueImbalanceSong(
        event: LeastPlayedImbalanceEvent,
        onPreviousCounts: (Map<Long, Int>) -> Unit = {},
    ) {
        rescueLowestSongs(
            songIds = setOf(event.song.id),
            moods = event.moods,
            onPreviousCounts = { previous ->
                _uiState.update {
                    it.copy(
                        imbalanceEvent = null,
                        noticeMessage = if (previous.isNotEmpty() && onPreviousCounts === {}) {
                            strings().rescuedSongNotice(event.song.title)
                        } else {
                            it.noticeMessage
                        },
                    )
                }
                onPreviousCounts(previous)
                if (event.autoAdvanceOnRescue && previous.isNotEmpty()) next()
            },
        )
    }

    fun releaseBlockedSongs(
        songIds: Set<Long>,
        moods: Set<String> = emptySet(),
        onPreviousCounts: (Map<Long, Int>) -> Unit = {},
    ) {
        val rules = LeastPlayedRules(catalog, moods = moods, maxGap = globalSettings.leastPlayedMaxGap)
        val previous = LinkedHashMap<Long, Int>()
        val globalTargets = LinkedHashMap<Long, Int>()
        val oldOffsetsBySong = LinkedHashMap<Long, Map<String, Int>>()
        val newOffsetsBySong = LinkedHashMap<Long, Map<String, Int>>()
        val selectedLower = moods.map { it.lowercase() }.toSet()

        for (songId in songIds) {
            val song = songsById[songId] ?: continue
            if (moods.isEmpty()) {
                val target = rules.releasePlayCounts(setOf(songId))[songId] ?: continue
                previous[songId] = song.playCount
                globalTargets[songId] = target
                continue
            }
            val scopedTags = song.moodTags.filter { it.lowercase() in selectedLower }.toSet()
            if (scopedTags.isEmpty()) {
                val target = rules.releasePlayCounts(setOf(songId))[songId] ?: continue
                previous[songId] = song.playCount
                globalTargets[songId] = target
                continue
            }
            val updatedOffsets = rules.scopedReleaseTagOffsets(song, scopedTags)
            if (updatedOffsets.isEmpty()) continue
            previous[songId] = song.playCount
            oldOffsetsBySong[songId] = updatedOffsets.keys.associateWith { tag -> tagOffsetFor(song, tag) }
            newOffsetsBySong[songId] = updatedOffsets
        }
        if (previous.isEmpty()) {
            onPreviousCounts(emptyMap())
            return
        }
        if (oldOffsetsBySong.isNotEmpty()) {
            tagOffsetUndo[previous] = oldOffsetsBySong
        }
        scope.launch {
            withContext(Dispatchers.IO) {
                if (newOffsetsBySong.isNotEmpty()) db.setSongTagOffsets(newOffsetsBySong)
                if (globalTargets.isNotEmpty()) db.applyPlayCountAdjustments(globalTargets, emptySet())
            }
            reloadCatalogFromDb()
            refreshLeastPlayedNextAndPreload()
            onPreviousCounts(previous)
        }
    }

    fun rescueLowestSongs(
        songIds: Set<Long>,
        moods: Set<String> = emptySet(),
        onPreviousCounts: (Map<Long, Int>) -> Unit = {},
    ) {
        val validIds = songIds.filter { it in songsById }.toSet()
        if (validIds.isEmpty()) {
            onPreviousCounts(emptyMap())
            return
        }
        val rules = LeastPlayedRules(catalog, moods = moods, maxGap = globalSettings.leastPlayedMaxGap)
        val rescued = rules.rescuePlayCounts(validIds)
        if (rescued.isEmpty()) {
            onPreviousCounts(emptyMap())
            return
        }
        val previous = LinkedHashMap<Long, Int>()
        val globalTargets = LinkedHashMap<Long, Int>()
        val oldOffsetsBySong = LinkedHashMap<Long, Map<String, Int>>()
        val newOffsetsBySong = LinkedHashMap<Long, Map<String, Int>>()
        val selectedLower = moods.map { it.lowercase() }.toSet()

        for ((songId, target) in rescued) {
            val song = songsById[songId] ?: continue
            val scopedTags = if (moods.isEmpty()) {
                emptySet()
            } else {
                song.moodTags.filter { it.lowercase() in selectedLower }.toSet()
            }
            if (scopedTags.isEmpty()) {
                previous[songId] = song.playCount
                globalTargets[songId] = target
                continue
            }
            val updatedOffsets = rules.scopedRescueTagOffsets(song, scopedTags, batchSongIds = validIds)
            if (updatedOffsets.isEmpty()) continue
            previous[songId] = song.playCount
            oldOffsetsBySong[songId] = updatedOffsets.keys.associateWith { tag -> tagOffsetFor(song, tag) }
            newOffsetsBySong[songId] = updatedOffsets
        }
        if (previous.isEmpty()) {
            onPreviousCounts(emptyMap())
            return
        }
        if (oldOffsetsBySong.isNotEmpty()) {
            tagOffsetUndo[previous] = oldOffsetsBySong
        }
        scope.launch {
            withContext(Dispatchers.IO) {
                if (newOffsetsBySong.isNotEmpty()) db.setSongTagOffsets(newOffsetsBySong)
                if (globalTargets.isNotEmpty()) db.applyPlayCountAdjustments(globalTargets, emptySet())
            }
            reloadCatalogFromDb()
            refreshLeastPlayedNextAndPreload()
            onPreviousCounts(previous)
        }
    }

    fun restorePlayCounts(previousCounts: Map<Long, Int>, moods: Set<String> = emptySet()) {
        if (previousCounts.isEmpty()) return
        val oldTagOffsets = tagOffsetUndo.remove(previousCounts).orEmpty()
        val globalRestore = previousCounts.filterKeys { it !in oldTagOffsets }
        scope.launch {
            withContext(Dispatchers.IO) {
                if (oldTagOffsets.isNotEmpty()) {
                    db.setSongTagOffsets(oldTagOffsets)
                }
                if (globalRestore.isNotEmpty()) {
                    db.applyPlayCountAdjustments(
                        globalRestore,
                        if (oldTagOffsets.isNotEmpty()) emptySet() else moods,
                    )
                }
            }
            reloadCatalogFromDb()
            refreshLeastPlayedNextAndPreload()
        }
    }

    fun disableLeastPlayedExceptions(
        songIds: Set<Long>,
        onDisabled: (Map<Long, com.namsapp.lab.domain.LeastPlayedExceptionTier>) -> Unit = {},
    ) {
        val previousTiers = LinkedHashMap<Long, com.namsapp.lab.domain.LeastPlayedExceptionTier>()
        for (id in songIds) {
            val tier = songsById[id]?.leastPlayedExceptionTier ?: continue
            if (tier.isActive) previousTiers[id] = tier
        }
        if (previousTiers.isEmpty()) {
            onDisabled(emptyMap())
            return
        }
        scope.launch {
            withContext(Dispatchers.IO) {
                db.setLeastPlayedExceptionTiers(
                    previousTiers.keys.associateWith { com.namsapp.lab.domain.LeastPlayedExceptionTier.NONE },
                )
            }
            reloadCatalogFromDb()
            refreshLeastPlayedNextAndPreload()
            onDisabled(previousTiers)
        }
    }

    fun restoreLeastPlayedExceptionTiers(tiersBySongId: Map<Long, com.namsapp.lab.domain.LeastPlayedExceptionTier>) {
        if (tiersBySongId.isEmpty()) return
        scope.launch {
            withContext(Dispatchers.IO) { db.setLeastPlayedExceptionTiers(tiersBySongId) }
            reloadCatalogFromDb()
            refreshLeastPlayedNextAndPreload()
        }
    }

    fun setLeastPlayedExceptionTier(song: Song, tier: com.namsapp.lab.domain.LeastPlayedExceptionTier) {
        if (song.leastPlayedExceptionTier == tier) return
        scope.launch {
            withContext(Dispatchers.IO) {
                db.setLeastPlayedExceptionTier(song.id, tier)
            }
            reloadCatalogFromDb()
            refreshLeastPlayedNextAndPreload()
        }
    }

    fun toggleLeastPlayedException(song: Song) {
        val next = if (song.isLeastPlayedException) {
            com.namsapp.lab.domain.LeastPlayedExceptionTier.NONE
        } else {
            com.namsapp.lab.domain.LeastPlayedExceptionTier.MIN_PLUS_ONE
        }
        setLeastPlayedExceptionTier(song, next)
    }

    fun dismissImbalancePrompt() {
        _uiState.update { it.copy(imbalanceEvent = null) }
    }

    // ---- Tags, Playlists, Presets, DB Export/Import ----

    fun createTag(name: String) {
        val clean = name.trim().replace(Regex("\\s+"), " ").take(24)
        if (clean.isEmpty()) return
        scope.launch {
            val inserted = withContext(Dispatchers.IO) { db.createTag(clean) }
            val tags = withContext(Dispatchers.IO) { db.getTags() }
            _uiState.update {
                it.copy(
                    tags = tags,
                    errorMessage = if (inserted == null) strings().duplicateTagError else it.errorMessage,
                )
            }
        }
    }

    fun renameTag(tagId: Long, newName: String) {
        val oldName = _uiState.value.tags.firstOrNull { it.id == tagId }?.name
        val clean = newName.trim().replace(Regex("\\s+"), " ").take(24)
        if (clean.isEmpty()) return
        scope.launch {
            val ok = withContext(Dispatchers.IO) { db.renameTag(tagId, clean) }
            if (!ok) {
                _uiState.update { it.copy(errorMessage = strings().duplicateTagError) }
                return@launch
            }
            if (oldName != null && selectedMoods.any { it.equals(oldName, ignoreCase = true) }) {
                selectedMoods = selectedMoods.map { if (it.equals(oldName, ignoreCase = true)) clean else it }.toSet()
                _uiState.update { it.copy(selectedMoods = selectedMoods) }
            }
            reloadCatalogFromDb()
            reconcileAfterTagChange(updatedSongIds = null)
        }
    }

    fun deleteTag(tagId: Long) {
        val oldName = _uiState.value.tags.firstOrNull { it.id == tagId }?.name
        scope.launch {
            withContext(Dispatchers.IO) { db.deleteTag(tagId) }
            if (oldName != null && selectedMoods.any { it.equals(oldName, ignoreCase = true) }) {
                selectedMoods = selectedMoods.filterNot { it.equals(oldName, ignoreCase = true) }.toSet()
                if (shuffleMode.requiresMoods && selectedMoods.isEmpty()) {
                    audioEngine.cancelCrossfade()
                    shuffleMode = ShuffleMode.OFF
                    leastPlayedCandidateIndex = null
                    leastPlayedNextCandidateId = null
                    _uiState.update {
                        it.copy(
                            shuffleMode = ShuffleMode.OFF,
                            selectedMoods = emptySet(),
                            noticeMessage = strings().moodDisabledAfterTagDelete,
                        )
                    }
                } else {
                    _uiState.update { it.copy(selectedMoods = selectedMoods) }
                }
            }
            reloadCatalogFromDb()
            reconcileAfterTagChange(updatedSongIds = null)
        }
    }

    fun setSongTags(songId: Long, tagNames: Set<String>) {
        scope.launch {
            withContext(Dispatchers.IO) { db.setSongTags(songId, tagNames) }
            reloadCatalogFromDb()
            reconcileAfterTagChange(updatedSongIds = setOf(songId))
        }
    }

    fun bulkAddTag(songIds: Set<Long>, tagName: String) {
        scope.launch {
            withContext(Dispatchers.IO) { db.bulkAddTagToSongs(songIds, tagName) }
            reloadCatalogFromDb()
            reconcileAfterTagChange(updatedSongIds = songIds)
            _uiState.update { it.copy(noticeMessage = strings().bulkTaggedNotice(tagName, songIds.size)) }
        }
    }

    fun bulkRemoveTag(songIds: Set<Long>, tagName: String) {
        scope.launch {
            withContext(Dispatchers.IO) { db.bulkRemoveTagFromSongs(songIds, tagName) }
            reloadCatalogFromDb()
            reconcileAfterTagChange(updatedSongIds = songIds)
            _uiState.update { it.copy(noticeMessage = strings().bulkUntaggedNotice(tagName, songIds.size)) }
        }
    }

    fun bulkUpdateTags(songIds: Set<Long>, addTags: Set<String>, removeTags: Set<String>) {
        if (songIds.isEmpty() || (addTags.isEmpty() && removeTags.isEmpty())) return
        scope.launch {
            withContext(Dispatchers.IO) {
                addTags.forEach { db.bulkAddTagToSongs(songIds, it) }
                removeTags.forEach { db.bulkRemoveTagFromSongs(songIds, it) }
            }
            reloadCatalogFromDb()
            reconcileAfterTagChange(updatedSongIds = songIds)
            _uiState.update { it.copy(noticeMessage = strings().bulkUpdatedTagsNotice(songIds.size)) }
        }
    }

    private fun reconcileAfterTagChange(updatedSongIds: Set<Long>?) {
        if (shuffleMode == ShuffleMode.MOOD) {
            val updatedSongs = updatedSongIds?.mapNotNull { songsById[it] } ?: emptyList()
            reconcileMoodQueueAfterUpdate(updatedSongs)
        } else {
            refreshLeastPlayedNextAndPreload()
        }
    }

    private fun reconcileMoodQueueAfterUpdate(updatedSongs: Collection<Song> = emptyList()) {
        if (shuffleMode != ShuffleMode.MOOD) return
        val incomingSong = audioEngine.crossfadeIncomingSongId?.let { songsById[it] }
        val outcome = reconcileMoodQueue(
            queue = queue,
            queueIndex = queueIndex,
            catalog = catalog,
            selectedMoods = selectedMoods,
            updatedSongs = updatedSongs,
            isCrossfading = audioEngine.isCrossfading,
            crossfadeIncomingSong = incomingSong,
        )
        if (outcome.shouldCancelCrossfade) {
            audioEngine.cancelCrossfade()
            crossfadeTriggeredSongId = null
        }
        if (outcome.changed) {
            queue = outcome.queue.toMutableList()
            _uiState.update { it.copy(queue = queue.toList(), queueIndex = queueIndex) }
            syncNextTrackPreload()
            sessionBridge?.notifyStateUpdated()
            persistPlayerStateAsync()
        } else if (outcome.shouldCancelCrossfade) {
            syncNextTrackPreload()
        }
    }

    fun toggleSongSingleTag(song: Song, tagName: String) {
        val current = song.moodTags.toMutableSet()
        val existing = current.firstOrNull { it.equals(tagName, ignoreCase = true) }
        if (existing != null) current.remove(existing) else current.add(tagName)
        setSongTags(song.id, current)
    }

    fun createPlaylist(name: String) {
        scope.launch {
            withContext(Dispatchers.IO) { db.createPlaylist(name) }
            val lists = withContext(Dispatchers.IO) { db.getPlaylists() }
            _uiState.update { it.copy(playlists = lists) }
        }
    }

    fun renamePlaylist(playlistId: Long, newName: String) {
        scope.launch {
            withContext(Dispatchers.IO) { db.renamePlaylist(playlistId, newName) }
            val lists = withContext(Dispatchers.IO) { db.getPlaylists() }
            _uiState.update { it.copy(playlists = lists) }
        }
    }

    fun previewSegmentSettings(segment: SongSpatialSegment) {
        segmentAutomationPaused = true
        val cfg = SpatialConfigSnapshot(
            eightDEnabled = segment.eightDEnabled,
            liveSpaceEnabled = segment.effectiveLiveSpace,
            outputProfile = segment.outputProfile,
            spatialPattern = segment.spatialPattern,
            orbitSpeedSeconds = segment.orbitSpeedSeconds.coerceIn(1, 60),
            orbitRadius = segment.orbitRadius.coerceIn(0.1, 3.0),
            spatialDepth = segment.spatialDepth.coerceIn(0.0, 1.0),
            panWidth = segment.panWidth.coerceIn(0.0, 1.0),
            warmthDb = segment.warmth.coerceIn(-3.0, 3.0),
            carSeatPosition = segment.carSeatPosition,
            liveSpacePreset = segment.liveSpacePreset,
            liveSpaceTone = segment.liveSpaceTone,
            liveSpaceWidth = segment.liveSpaceWidth.coerceIn(0.0, 1.0),
            liveSpaceDepth = segment.liveSpaceDepth.coerceIn(0.0, 1.0),
            playbackSpeed = segment.playbackSpeed.coerceIn(0.5, 1.25),
            pitchSemitones = segment.pitchSemitones.coerceIn(-12.0, 12.0),
            preservePitch = segment.liveSpacePreservePitch,
            smoothBiquadTransition = true,
        )
        effectiveConfig = cfg
        audioEngine.applySpatialConfig(cfg)
        _uiState.update { it.copy(effectiveConfig = cfg, pitchSemitones = segment.pitchSemitones) }
    }

    fun endSegmentPreview() {
        segmentAutomationPaused = false
        applyPresetForCurrentSong()
    }

    fun deletePlaylist(playlistId: Long) {
        scope.launch {
            withContext(Dispatchers.IO) { db.deletePlaylist(playlistId) }
            val lists = withContext(Dispatchers.IO) { db.getPlaylists() }
            _uiState.update { it.copy(playlists = lists) }
        }
    }

    fun addSongsToPlaylist(playlistId: Long, songIds: List<Long>) {
        scope.launch {
            withContext(Dispatchers.IO) { db.addSongsToPlaylist(playlistId, songIds) }
            val lists = withContext(Dispatchers.IO) { db.getPlaylists() }
            _uiState.update { it.copy(playlists = lists, noticeMessage = strings().addedToPlaylist) }
        }
    }

    suspend fun getPlaylistSongs(playlistId: Long): List<Song> {
        val ids = withContext(Dispatchers.IO) { db.getPlaylistSongIds(playlistId) }
        return ids.mapNotNull { songsById[it] }
    }

    fun removeSongFromPlaylist(playlistId: Long, songId: Long) {
        scope.launch {
            withContext(Dispatchers.IO) { db.removeSongFromPlaylist(playlistId, songId) }
            val lists = withContext(Dispatchers.IO) { db.getPlaylists() }
            _uiState.update { it.copy(playlists = lists) }
        }
    }

    fun replacePlaylistSongs(playlistId: Long, songIds: List<Long>) {
        scope.launch {
            withContext(Dispatchers.IO) { db.replacePlaylistSongs(playlistId, songIds) }
            val lists = withContext(Dispatchers.IO) { db.getPlaylists() }
            _uiState.update { it.copy(playlists = lists) }
        }
    }

    fun removeSongsFromPlaylist(playlistId: Long, songIds: Set<Long>) {
        scope.launch {
            withContext(Dispatchers.IO) { db.removeSongsFromPlaylist(playlistId, songIds) }
            val lists = withContext(Dispatchers.IO) { db.getPlaylists() }
            _uiState.update { it.copy(playlists = lists) }
        }
    }

    fun createPlaylistAndAddSong(name: String, song: Song) {
        scope.launch {
            withContext(Dispatchers.IO) {
                val id = db.createPlaylist(name)
                if (id != null) db.addSongsToPlaylist(id, listOf(song.id))
            }
            val lists = withContext(Dispatchers.IO) { db.getPlaylists() }
            _uiState.update { it.copy(playlists = lists, noticeMessage = strings().addedToNamedPlaylist(name)) }
        }
    }

    fun saveSongSpatialPreset(songId: Long, preset: SongSpatialPreset?) {
        // CRITICAL: Always resume segment automation after Save / Clear so NamsIdea multi-segment tracks work!
        segmentAutomationPaused = false
        scope.launch {
            withContext(Dispatchers.IO) { db.setSongSpatialPreset(songId, preset) }
            reloadCatalogFromDb()
            if (currentSong()?.id == songId) {
                audioEngine.updateCurrentTrackHasSegments(songId, preset?.segments?.isNotEmpty() == true)
                applyPresetForCurrentSong()
            }
            syncNextTrackPreload()
            syncCrossfadeIncomingConfigIfActive()
            _uiState.update {
                it.copy(noticeMessage = if (preset == null) strings().presetRemoved else strings().presetSaved)
            }
        }
    }

    fun exportDatabase(output: OutputStream, onDone: (Boolean) -> Unit) {
        scope.launch {
            val ok = withContext(Dispatchers.IO) { db.exportDatabase(output) }
            onDone(ok)
            _uiState.update {
                it.copy(noticeMessage = if (ok) strings().dbExportOk else strings().dbExportFail)
            }
        }
    }

    fun importDatabase(input: InputStream, onDone: (Boolean) -> Unit) {
        scope.launch {
            // Stop active playback & timers cleanly before swapping the SQLite file on disk!
            stopPlayCountAndListenClocks()
            mainHandler.removeCallbacks(uiPositionTickerRunnable)
            mainHandler.removeCallbacks(backgroundOneShotRunnable)
            cancelSleepTimer()
            audioEngine.stop()
            queue.clear()
            queueIndex = -1
            cycleSongIds.clear()
            val ok = withContext(Dispatchers.IO) { db.importDatabase(input) }
            onDone(ok)
            if (ok) {
                reloadFromDatabaseAfterImport()
                _uiState.update { it.copy(noticeMessage = strings().dbImportOk) }
            } else {
                _uiState.update { it.copy(errorMessage = strings().dbImportFail) }
            }
        }
    }

    private suspend fun reloadFromDatabaseAfterImport() {
        val loaded = withContext(Dispatchers.IO) {
            val s = db.getSettings()
            val songs = db.getSongs()
            val tags = db.getTags()
            val playlists = db.getPlaylists()
            val ps = db.getPlayerState()
            val stats = db.getListenStats(songs)
            Triple(Triple(s, songs, tags), Triple(playlists, ps, stats), Unit)
        }
        globalSettings = normalizeAppSettings(loaded.first.first)
        settings = globalSettings
        catalog = loaded.first.second
        songsById = catalog.associateBy { it.id }
        val tags = loaded.first.third
        val playlists = loaded.second.first
        val ps = loaded.second.second
        val stats = loaded.second.third

        audioEngine.setLooping(shouldLoopCurrentVoice)
        audioEngine.setCrossfadeSeconds(globalSettings.crossfadeSeconds)
        audioEngine.setOffloadSettingEnabled(globalSettings.hardwareOffloadEnabled)

        if (ps != null) {
            shuffleMode = ps.shuffleMode
            selectedMoods = ps.selectedMoods
            cycleSongIds = ps.cycleSongIds.toMutableList()
            val restoredQueue = ps.queueSongIds.mapNotNull { songsById[it] }.toMutableList()
            val currentFromDb = ps.currentSongId?.let { songsById[it] }
            if (currentFromDb != null && restoredQueue.none { it.id == currentFromDb.id }) {
                restoredQueue.add(0, currentFromDb)
            }
            if (restoredQueue.isNotEmpty()) {
                val outcome = restoreQueueWithInvariants(
                    restoredQueue = restoredQueue,
                    currentSongId = ps.currentSongId,
                    savedQueueIndex = ps.queueIndex,
                    shuffleMode = shuffleMode,
                )
                queue = outcome.queue.toMutableList()
                queueIndex = outcome.queueIndex
                leastPlayedCandidateIndex = outcome.candidateIndex
                leastPlayedNextCandidateId = outcome.candidateId
                val targetSong = queue.getOrNull(queueIndex)
                playCountCounted = ps.playCountCounted
                playCountAccumulatedMs = ps.playCountAccumulatedMs
                pendingListenMs = ps.pendingListenMs
                if (targetSong != null) {
                    prepareRestoredSong(targetSong, ps.positionMs)
                }
            }
        }

        _uiState.update {
            it.copy(
                loading = false,
                songs = catalog,
                tags = tags,
                playlists = playlists,
                settings = settings,
                effectiveConfig = effectiveConfig,
                currentSong = currentSong(),
                queue = queue.toList(),
                queueIndex = queueIndex,
                isPlaying = false,
                shuffleMode = shuffleMode,
                selectedMoods = selectedMoods,
                stats = stats,
            )
        }
        sessionBridge?.notifyStateUpdated()
    }

    fun setSleepTimerMinutes(minutes: Int) {
        sleepAtTrackEnd = false
        sleepFading = false
        audioEngine.setVolume(1f)
        sleepEndRealtimeMs = SystemClock.elapsedRealtime() + minutes * 60_000L
        audioEngine.setSleepTimerActive(true)
        _uiState.update { it.copy(sleepRemainingSeconds = minutes * 60, sleepAtTrackEnd = false) }
        scheduleNextBackgroundWakeup()
    }

    fun setSleepAtTrackEnd(enabled: Boolean) {
        sleepEndRealtimeMs = -1L
        sleepFading = false
        sleepAtTrackEnd = enabled
        audioEngine.setVolume(1f)
        audioEngine.setSleepTimerActive(enabled)
        _uiState.update { it.copy(sleepRemainingSeconds = null, sleepAtTrackEnd = enabled) }
        syncNextTrackPreload()
        scheduleNextBackgroundWakeup()
    }

    fun cancelSleepTimer() {
        sleepEndRealtimeMs = -1L
        sleepFading = false
        sleepAtTrackEnd = false
        audioEngine.setVolume(1f)
        audioEngine.setSleepTimerActive(false)
        _uiState.update { it.copy(sleepRemainingSeconds = null, sleepAtTrackEnd = false) }
    }

    fun clearBannerMessages() {
        _uiState.update { it.copy(errorMessage = null, noticeMessage = null) }
    }

    fun flushStateBeforeStop() {
        stopPlayCountAndListenClocks()
        checkPlayCountThreshold()
        flushListenTimeAsync()
        persistPlayerStateAsync()
    }

    // ---- DualPathAudioListener callbacks ----

    override fun onPlaybackStateChanged(isPlaying: Boolean, positionMs: Long, durationMs: Long) {
        if (isPlaying) {
            startPlayCountAndListenClocks()
            if (uiForeground) {
                mainHandler.removeCallbacks(uiPositionTickerRunnable)
                mainHandler.post(uiPositionTickerRunnable)
            } else {
                scheduleNextBackgroundWakeup()
            }
        } else {
            stopPlayCountAndListenClocks()
            checkPlayCountThreshold()
            flushListenTimeAsync()
            mainHandler.removeCallbacks(uiPositionTickerRunnable)
            mainHandler.removeCallbacks(backgroundOneShotRunnable)
        }
        _positionMs.value = positionMs
        _uiState.update {
            it.copy(
                isPlaying = isPlaying,
                durationMs = if (durationMs > 0L) durationMs else it.durationMs,
            )
        }
        sessionBridge?.notifyStateUpdated()
    }

    override fun onTrackAutoTransitioned(songId: Long, positionMs: Long, durationMs: Long) {
        // CRITICAL for Offload Deep Sleep: finalize outgoing song's 3s play-count BEFORE switching!
        stopPlayCountAndListenClocks()
        checkPlayCountThreshold()
        flushListenTimeAsync()

        val previousId = currentSong()?.id
        val idx = resolveQueueIndex(queue, songId, expectedIndex = queueIndex + 1)
        if (idx >= 0) {
            previousTrackId = previousId
            queueIndex = idx
        }
        if (leastPlayedCandidateIndex != null && queueIndex >= leastPlayedCandidateIndex!!) {
            leastPlayedCandidateIndex = null
            leastPlayedNextCandidateId = null
        }
        trimLeastPlayedHistory()
        val nextSong = currentSong()
        resetPlayCountSessionForNewTrack(nextSong)
        crossfadeTriggeredSongId = null
        activeSegmentIndex = null
        if (globalSettings.repeatMode == RepeatMode.ONCE && repeatOnceReplayPending) {
            repeatOnceReplayPending = false
            globalSettings = globalSettings.copy(repeatMode = RepeatMode.OFF)
            scope.launch(Dispatchers.IO) { db.saveSettings(globalSettings) }
        }
        nextSong?.let { song ->
            applyPresetStateMetadataOnly(song)
            effectiveConfig = buildSpatialConfigSnapshot(globalSettings, song, positionMs, useLiveSettingsDirectly = false)
            audioEngine.reconcileAppliedSpatialConfig(effectiveConfig)
            loadLyricsFor(song)
        }
        audioEngine.setLooping(shouldLoopCurrentVoice)
        startPlayCountAndListenClocks()
        _positionMs.value = positionMs
        _uiState.update {
            it.copy(
                settings = settings,
                currentSong = nextSong,
                effectiveConfig = effectiveConfig,
                queue = queue.toList(),
                queueIndex = queueIndex,
                durationMs = durationMs,
                pitchSemitones = pitchSemitones,
            )
        }
        refreshLeastPlayedNextAndPreload()
        scheduleNextBackgroundWakeup()
        sessionBridge?.notifyStateUpdated()
        persistPlayerStateAsync()
    }

    override fun onTrackEnded(songId: Long?) {
        stopPlayCountAndListenClocks()
        checkPlayCountThreshold()
        recordShortTrackPlayCountIfNeeded()
        flushListenTimeAsync()
        if (sleepAtTrackEnd) {
            cancelOnceRepeat()
            cancelSleepTimer()
            pause()
            return
        }
        when (globalSettings.repeatMode) {
            RepeatMode.ONCE -> {
                if (!repeatOnceReplayPending) {
                    repeatOnceReplayPending = true
                    audioEngine.setLooping(false)
                    resetPlayCountSessionForNewTrack(currentSong())
                    syncNextTrackPreload()
                    seekTo(0L)
                    play()
                } else {
                    cancelOnceRepeat()
                    advanceToNextTrack(allowPauseAtEnd = true)
                }
            }
            RepeatMode.FOREVER -> {
                resetPlayCountSessionForNewTrack(currentSong())
                seekTo(0L)
                play()
            }
            RepeatMode.OFF -> advanceToNextTrack(allowPauseAtEnd = true)
        }
    }

    override fun onTrackLooped(songId: Long?) {
        stopPlayCountAndListenClocks()
        checkPlayCountThreshold()
        recordShortTrackPlayCountIfNeeded()
        flushListenTimeAsync()
        if (sleepAtTrackEnd) {
            cancelOnceRepeat()
            cancelSleepTimer()
            audioEngine.setLooping(false)
            pause()
            return
        }
        if (globalSettings.repeatMode == RepeatMode.ONCE && !repeatOnceReplayPending) {
            repeatOnceReplayPending = true
            audioEngine.setLooping(false)
            syncNextTrackPreload()
        }
        resetPlayCountSessionForNewTrack(currentSong())
        startPlayCountAndListenClocks()
        scheduleNextBackgroundWakeup()
        sessionBridge?.notifyStateUpdated()
    }

    override fun onCrossfadeCompleted(songId: Long, positionMs: Long, durationMs: Long) {
        onTrackAutoTransitioned(songId, positionMs, durationMs)
    }

    override fun onCrossfadeIncomingError(songId: Long, message: String) {
        // L7: Incoming crossfade track failed — keep active song playing and replace/remove broken queue[queueIndex + 1]!
        val failedTitle = songsById[songId]?.title ?: ""
        val outcome = replaceFailedCrossfadeCandidateInQueue(
            queue = queue,
            queueIndex = queueIndex,
            candidateIndex = leastPlayedCandidateIndex,
            candidateId = leastPlayedNextCandidateId,
            failedSongId = songId,
            shuffleMode = shuffleMode,
            catalog = catalog,
            moods = leastPlayedMoods(),
            maxGap = globalSettings.leastPlayedMaxGap,
        )
        if (outcome.changed) {
            queue = outcome.queue.toMutableList()
            leastPlayedCandidateIndex = outcome.candidateIndex
            leastPlayedNextCandidateId = outcome.candidateId
            _uiState.update {
                it.copy(
                    queue = queue.toList(),
                    queueIndex = queueIndex,
                    noticeMessage = if (message == DualPathAudioEngine.ERROR_CODE_FILE_MISSING) {
                        strings().missingFileSkipped(failedTitle)
                    } else {
                        it.noticeMessage
                    },
                )
            }
            if (shuffleMode.isLeastPlayed) {
                refreshLeastPlayedNextAndPreload()
            } else {
                syncNextTrackPreload()
            }
            sessionBridge?.notifyStateUpdated()
            persistPlayerStateAsync()
        } else {
            syncNextTrackPreload()
        }
    }

    override fun onAudioError(songId: Long?, message: String) {
        val localized = when (message) {
            DualPathAudioEngine.ERROR_CODE_FILE_MISSING -> {
                val song = songId?.let { songsById[it] } ?: currentSong()
                val title = song?.title ?: ""
                if (song != null && !File(song.path).exists()) {
                    handleUnavailableSong(song, title)
                    return
                }
                strings().missingFileSkipped(title)
            }
            DualPathAudioEngine.ERROR_CODE_AUDIO_FOCUS_DENIED -> strings().audioFocusDeniedError
            DualPathAudioEngine.ERROR_CODE_START_STALL -> strings().startStallError
            else -> message
        }
        _uiState.update { it.copy(errorMessage = localized, isPlaying = false) }
        sessionBridge?.notifyStateUpdated()
    }

    private fun handleUnavailableSong(song: Song, title: String) {
        // L1 & L6: File is genuinely missing on disk -> remove from DB/catalog and pick lawful replacement.
        scope.launch(Dispatchers.IO) { db.deleteSongById(song.id) }
        catalog = catalog.filterNot { it.id == song.id }
        songsById = catalog.associateBy { it.id }
        cycleSongIds.removeAll { it == song.id }
        leastPlayedCandidateIndex = null
        leastPlayedNextCandidateId = null

        if (shuffleMode.isLeastPlayed) {
            val outcome = recoverUnavailableSongInLeastPlayed(
                queue = queue,
                queueIndex = queueIndex,
                failedSongId = song.id,
                previousTrackId = previousTrackId,
                catalogWithoutFailed = catalog,
                moods = leastPlayedMoods(),
                maxGap = globalSettings.leastPlayedMaxGap,
            )
            queue = outcome.queue.toMutableList()
            queueIndex = outcome.queueIndex
            _uiState.update {
                it.copy(
                    songs = catalog,
                    queue = queue.toList(),
                    queueIndex = queueIndex,
                    currentSong = currentSong(),
                    noticeMessage = strings().missingFileSkipped(title),
                )
            }
            if (outcome.noCandidate || outcome.nextSongToPlay == null) {
                syncNextTrackPreload()
                handleNoLeastPlayedCandidate()
                sessionBridge?.notifyStateUpdated()
                persistPlayerStateAsync()
                return
            }
            startSongAtQueueIndex(queueIndex, initialPositionMs = 0L, startPaused = false)
            return
        }

        val failedIndex = resolveQueueIndex(queue, song.id, expectedIndex = queueIndex)
        val retainedBefore = if (failedIndex < 0) 0 else queue.take(failedIndex).count { it.id != song.id }
        queue.removeAll { it.id == song.id }
        if (queue.isEmpty()) {
            val fallback = when (shuffleMode) {
                ShuffleMode.OFF -> catalog.toList()
                ShuffleMode.UNIFORM -> {
                    val src = cycleSongIds.mapNotNull { songsById[it] }.ifEmpty { catalog }
                    fisherYatesShuffle(src)
                }
                ShuffleMode.MOOD -> songsForMoodShuffle(catalog, selectedMoods, currentSong = null)
                ShuffleMode.LEAST_PLAYED, ShuffleMode.LEAST_PLAYED_MOOD -> emptyList()
            }
            if (fallback.isEmpty()) {
                queueIndex = -1
                _uiState.update {
                    it.copy(
                        songs = catalog,
                        queue = emptyList(),
                        queueIndex = -1,
                        currentSong = null,
                        isPlaying = false,
                        errorMessage = strings().missingFileSkipped(title),
                    )
                }
                syncNextTrackPreload()
                sessionBridge?.notifyStateUpdated()
                persistPlayerStateAsync()
                return
            }
            queue = fallback.toMutableList()
            queueIndex = 0
        } else {
            queueIndex = retainedBefore.coerceIn(0, queue.lastIndex)
        }
        _uiState.update { it.copy(songs = catalog, noticeMessage = strings().missingFileSkipped(title)) }
        startSongAtQueueIndex(queueIndex, initialPositionMs = 0L, startPaused = false)
    }

    override fun onAudioFocusPauseRequested() {
        stopPlayCountAndListenClocks()
        checkPlayCountThreshold()
        flushListenTimeAsync()
        audioEngine.pause(fromFocusLoss = true)
        persistPlayerStateAsync()
    }

    override fun onAudioFocusResumeRequested() {
        play()
    }

    // ---- Internal Helpers ----

    private fun currentSong(): Song? = queue.getOrNull(queueIndex)

    private fun ensureServiceStarted() {
        if (mediaControllerFutureStarted && sessionBridge != null) return
        if (mediaControllerFutureStarted && mediaControllerFuture != null) return
        mediaControllerFutureStarted = true
        try {
            val token = SessionToken(appContext, ComponentName(appContext, NamsPlaybackService::class.java))
            mediaControllerFuture = MediaController.Builder(appContext, token).buildAsync()
        } catch (_: Exception) {
            mediaControllerFuture = null
            mediaControllerFutureStarted = false
        }
    }

    private fun prepareRestoredSong(song: Song, positionMs: Long) {
        playSessionId++
        activeSessionSong = song
        playCountEligible = !playCountCounted
        applyPresetStateMetadataOnly(song)
        val spec = buildTrackSpec(song, positionMs = positionMs, useLiveSettings = false)
        effectiveConfig = spec.config
        audioEngine.playTrack(spec, initialPositionMs = positionMs, startPaused = true)
        _positionMs.value = positionMs
        loadLyricsFor(song)
        refreshLeastPlayedNextAndPreload()
    }

    private fun startSongAtQueueIndex(index: Int, initialPositionMs: Long, startPaused: Boolean) {
        val song = queue.getOrNull(index) ?: return
        stopPlayCountAndListenClocks()
        checkPlayCountThreshold()
        flushListenTimeAsync()
        resetPlayCountSessionForNewTrack(song)
        crossfadeTriggeredSongId = null
        activeSegmentIndex = null

        applyPresetStateMetadataOnly(song)
        val spec = buildTrackSpec(song, positionMs = initialPositionMs, useLiveSettings = false)
        effectiveConfig = spec.config
        audioEngine.setLooping(shouldLoopCurrentVoice)
        audioEngine.playTrack(spec, initialPositionMs = initialPositionMs, startPaused = startPaused)
        if (!startPaused) ensureServiceStarted()
        loadLyricsFor(song)

        _positionMs.value = initialPositionMs
        _uiState.update {
            it.copy(
                settings = settings,
                currentSong = song,
                effectiveConfig = effectiveConfig,
                queue = queue.toList(),
                queueIndex = queueIndex,
                durationMs = song.durationMs,
                pitchSemitones = pitchSemitones,
                errorMessage = null,
            )
        }
        refreshLeastPlayedNextAndPreload()
        sessionBridge?.notifyStateUpdated()
        persistPlayerStateAsync()
    }

    private fun applyPresetStateMetadataOnly(song: Song) {
        val preset = song.spatialPreset
        settings = preset?.applyTo(globalSettings) ?: globalSettings
        playbackSpeedOverride = preset?.playbackSpeed
        pitchSemitones = preset?.pitchSemitones ?: 0.0
    }

    private fun applyPresetForCurrentSong() {
        val song = currentSong() ?: return
        applyPresetStateMetadataOnly(song)
        val pos = audioEngine.currentPositionMs
        val cfg = buildSpatialConfigSnapshot(
            settings = globalSettings,
            song = song,
            positionMs = pos,
            useLiveSettingsDirectly = false,
        )
        effectiveConfig = cfg
        audioEngine.applySpatialConfig(cfg)
        _uiState.update { it.copy(settings = settings, pitchSemitones = pitchSemitones, effectiveConfig = cfg) }
        sessionBridge?.notifyStateUpdated()
    }

    private fun pushCurrentSpatialConfigToEngine() {
        val cfg = buildSpatialConfigSnapshot(
            settings = settings,
            song = currentSong(),
            useLiveSettingsDirectly = true,
            pitchSemitonesOverride = pitchSemitones,
            playbackSpeedOverride = playbackSpeedOverride,
        )
        effectiveConfig = cfg
        audioEngine.applySpatialConfig(cfg)
        _uiState.update { it.copy(effectiveConfig = cfg) }
        sessionBridge?.notifyStateUpdated()
    }

    private fun buildTrackSpec(song: Song, positionMs: Long, useLiveSettings: Boolean): EngineTrackSpec {
        val cfg = buildSpatialConfigSnapshot(
            settings = if (useLiveSettings) settings else globalSettings,
            song = song,
            positionMs = positionMs,
            useLiveSettingsDirectly = useLiveSettings,
            pitchSemitonesOverride = pitchSemitones,
            playbackSpeedOverride = playbackSpeedOverride,
        )
        return EngineTrackSpec(
            songId = song.id,
            title = song.title,
            artist = song.artist,
            path = song.path,
            durationMs = song.durationMs,
            config = cfg,
            hasSegments = song.spatialPreset?.segments?.isNotEmpty() == true,
        )
    }

    private fun resetPlayCountSessionForNewTrack(song: Song?) {
        playSessionId++
        activeSessionSong = song
        playCountEligible = song != null
        playCountCounted = false
        playCountAccumulatedMs = 0L
        playCountClockStartMs = -1L
    }

    private fun startPlayCountAndListenClocks() {
        val now = SystemClock.elapsedRealtime()
        if (playCountClockStartMs < 0L) playCountClockStartMs = now
        if (listenClockStartMs < 0L) listenClockStartMs = now
    }

    private fun stopPlayCountAndListenClocks() {
        val now = SystemClock.elapsedRealtime()
        if (playCountClockStartMs >= 0L) {
            playCountAccumulatedMs += (now - playCountClockStartMs).coerceAtLeast(0L)
            playCountClockStartMs = -1L
        }
        if (listenClockStartMs >= 0L) {
            pendingListenMs += (now - listenClockStartMs).coerceAtLeast(0L)
            listenClockStartMs = -1L
        }
    }

    private fun currentPlayCountElapsedMs(): Long {
        val live = if (playCountClockStartMs >= 0L) {
            (SystemClock.elapsedRealtime() - playCountClockStartMs).coerceAtLeast(0L)
        } else {
            0L
        }
        return playCountAccumulatedMs + live
    }

    private fun checkPlayCountThreshold() {
        if (!playCountEligible || playCountCounted) return
        val song = activeSessionSong ?: currentSong() ?: return
        if (currentPlayCountElapsedMs() < PLAY_COUNT_THRESHOLD_MS) return
        recordPlayCountForSession(song, playSessionId)
    }

    private fun recordShortTrackPlayCountIfNeeded() {
        if (!playCountEligible || playCountCounted) return
        val song = activeSessionSong ?: currentSong() ?: return
        val dur = audioEngine.durationMs.takeIf { it > 0L } ?: song.durationMs
        if (dur <= 0L || dur >= PLAY_COUNT_THRESHOLD_MS) return
        if (currentPlayCountElapsedMs() <= 0L) return
        recordPlayCountForSession(song, playSessionId)
    }

    private fun recordPlayCountForSession(song: Song, sessionAtTrigger: Long) {
        playCountCounted = true
        scope.launch {
            val persisted = withContext(Dispatchers.IO) { db.incrementPlayCount(song.id) }
            if (persisted != null) {
                val updated = (songsById[song.id] ?: song).copy(playCount = persisted)
                replaceSongInMemory(updated)
                if (playSessionId == sessionAtTrigger) {
                    refreshLeastPlayedNextAndPreload()
                    persistPlayerStateAsync()
                }
            }
        }
    }

    private fun flushListenTimeAsync() {
        val song = activeSessionSong ?: currentSong() ?: return
        val secs = pendingListenMs / 1000L
        if (secs <= 0L) return
        pendingListenMs %= 1000L
        scope.launch(Dispatchers.IO) {
            db.recordListen(song.id, secs)
            val stats = db.getListenStats(catalog)
            _uiState.update { it.copy(stats = stats) }
        }
    }

    private fun checkSegmentBoundary(positionMs: Long, force: Boolean = false) {
        if (segmentAutomationPaused) return
        val segs = currentSong()?.spatialPreset?.segments ?: return
        if (segs.isEmpty()) return
        val matchedIdx = segs.indexOfLast { positionMs >= it.startMs && (it.endMs == null || positionMs < it.endMs) }
            .takeIf { it >= 0 }
        if (!force && matchedIdx == activeSegmentIndex) return
        activeSegmentIndex = matchedIdx
        val cfg = buildSpatialConfigSnapshot(
            settings = globalSettings,
            song = currentSong(),
            positionMs = positionMs,
            useLiveSettingsDirectly = false,
            smoothBiquadTransition = true,
        )
        effectiveConfig = cfg
        pitchSemitones = cfg.pitchSemitones
        audioEngine.applySpatialConfig(cfg)
        _uiState.update { it.copy(effectiveConfig = cfg, pitchSemitones = cfg.pitchSemitones) }
        sessionBridge?.notifyStateUpdated()
    }

    private fun checkCrossfadeTrigger(positionMs: Long, durationMs: Long) {
        val cfSec = globalSettings.crossfadeSeconds
        if (cfSec <= 0 || globalSettings.repeatMode != RepeatMode.OFF || sleepAtTrackEnd || audioEngine.isCrossfading) return
        val cur = currentSong() ?: return
        if (crossfadeTriggeredSongId == cur.id || durationMs <= 0L) return
        val nextSong = queue.getOrNull(queueIndex + 1) ?: return
        val triggerMs = durationMs - (cfSec * 1000L * audioEngine.playbackSpeed).toLong()
        if (positionMs >= triggerMs) {
            crossfadeTriggeredSongId = cur.id
            audioEngine.startTrackCrossfade(buildTrackSpec(nextSong, 0L, useLiveSettings = false), cfSec * 1000L)
        }
    }

    private fun checkSleepTimer() {
        if (sleepEndRealtimeMs > 0L) {
            val remMs = sleepEndRealtimeMs - SystemClock.elapsedRealtime()
            if (remMs <= 0L) {
                cancelSleepTimer()
                pause()
                return
            }
            val fadeMs = SLEEP_FADE_DURATION_SECONDS * 1000L
            if (remMs <= fadeMs) {
                sleepFading = true
                audioEngine.setVolume((remMs.toFloat() / fadeMs.toFloat()).coerceIn(0.05f, 1f))
            }
            _uiState.update { it.copy(sleepRemainingSeconds = (remMs / 1000L).toInt()) }
        } else if (sleepAtTrackEnd) {
            val dur = audioEngine.durationMs
            val pos = audioEngine.currentPositionMs
            val remMs = dur - pos
            val fadeMs = SLEEP_FADE_DURATION_SECONDS * 1000L
            if (dur > fadeMs && remMs in 1L..fadeMs) {
                sleepFading = true
                audioEngine.setVolume((remMs.toFloat() / fadeMs.toFloat()).coerceIn(0.05f, 1f))
            }
        }
    }

    /**
     * Event-Driven Background Wakeup (ZERO periodic polling while screen is OFF!):
     * Schedules exactly ONE Handler wakeup for the nearest event (3s play count,
     * next NamsIdea segment, crossfade trigger, or sleep timer fade). After play count
     * fires at 3s in plain mode, CPU wakes ZERO times until track completion!
     */
    private fun scheduleNextBackgroundWakeup() {
        mainHandler.removeCallbacks(backgroundOneShotRunnable)
        if (uiForeground || !audioEngine.isPlaying) return

        var nearestMs: Long? = null
        fun consider(ms: Long) {
            val clamped = ms.coerceAtLeast(50L)
            if (nearestMs == null || clamped < nearestMs!!) nearestMs = clamped
        }

        // 1. Fixed 3-second play count threshold
        if (playCountEligible && !playCountCounted) {
            val rem = PLAY_COUNT_THRESHOLD_MS - currentPlayCountElapsedMs()
            consider(rem + 30L)
        }

        val pos = audioEngine.currentPositionMs
        val dur = audioEngine.durationMs
        val spd = audioEngine.playbackSpeed.toDouble().coerceIn(0.5, 1.25)

        // 2. Next NamsIdea segment boundary
        currentSong()?.spatialPreset?.segments?.forEach { seg ->
            if (seg.startMs > pos) consider(((seg.startMs - pos) / spd).toLong() + 25L)
            if (seg.endMs != null && seg.endMs > pos) consider(((seg.endMs - pos) / spd).toLong() + 25L)
        }

        // 3. Crossfade trigger
        if (globalSettings.crossfadeSeconds > 0 && globalSettings.repeatMode == RepeatMode.OFF && !sleepAtTrackEnd && dur > 0L) {
            if (queueIndex + 1 < queue.size && crossfadeTriggeredSongId != currentSong()?.id) {
                val triggerMs = dur - (globalSettings.crossfadeSeconds * 1000L * spd).toLong()
                consider(if (triggerMs <= pos) 80L else ((triggerMs - pos) / spd).toLong() + 25L)
            }
        }

        // 4. Sleep timer
        if (sleepEndRealtimeMs > 0L) {
            val rem = sleepEndRealtimeMs - SystemClock.elapsedRealtime()
            val fadeMs = SLEEP_FADE_DURATION_SECONDS * 1000L
            consider(if (rem <= fadeMs) 250L else rem - fadeMs)
        } else if (sleepAtTrackEnd && dur > 0L) {
            val rem = dur - pos
            val fadeMs = SLEEP_FADE_DURATION_SECONDS * 1000L
            consider(if (rem <= fadeMs) 250L else ((rem - fadeMs) / spd).toLong())
        }

        nearestMs?.let { mainHandler.postDelayed(backgroundOneShotRunnable, it) }
    }

    private fun onBackgroundWakeupTick() {
        if (!audioEngine.isPlaying) return
        val pos = audioEngine.currentPositionMs
        val dur = audioEngine.durationMs
        checkPlayCountThreshold()
        checkSegmentBoundary(pos)
        checkCrossfadeTrigger(pos, dur)
        checkSleepTimer()
        scheduleNextBackgroundWakeup()
    }

    private fun handleNoLeastPlayedCandidate() {
        pause()
        val moods = if (shuffleMode == ShuffleMode.LEAST_PLAYED_MOOD) selectedMoods else emptySet()
        val rules = LeastPlayedRules(catalog, moods = moods, maxGap = globalSettings.leastPlayedMaxGap)
        val sole = rules.soleImbalanceSong()
        if (sole != null) {
            _uiState.update {
                it.copy(
                    imbalanceEvent = LeastPlayedImbalanceEvent(
                        song = sole,
                        moods = moods,
                        blockedCount = rules.blockedSongs.size,
                        threshold = rules.threshold,
                        autoAdvanceOnRescue = true,
                    ),
                )
            }
        } else {
            _uiState.update { it.copy(noticeMessage = strings().noLeastPlayedCandidate) }
        }
    }

    private fun refreshLeastPlayedNextAndPreload() {
        if (shuffleMode.isLeastPlayed) {
            val moods = leastPlayedMoods()
            val rules = LeastPlayedRules(catalog, moods = moods, maxGap = globalSettings.leastPlayedMaxGap)
            val sole = rules.soleImbalanceSong()
            _uiState.update {
                it.copy(
                    imbalanceEvent = sole?.let { s ->
                        LeastPlayedImbalanceEvent(
                            song = s,
                            moods = moods,
                            blockedCount = rules.blockedSongs.size,
                            threshold = rules.threshold,
                            autoAdvanceOnRescue = false,
                        )
                    },
                )
            }
            if (queueIndex in queue.indices) {
                val incomingSong = audioEngine.crossfadeIncomingSongId?.let { songsById[it] }
                val outcome = reconcileLeastPlayedNextCandidate(
                    queue = queue,
                    queueIndex = queueIndex,
                    candidateIndex = leastPlayedCandidateIndex,
                    candidateId = leastPlayedNextCandidateId,
                    catalog = catalog,
                    rules = rules,
                    moods = moods,
                    maxGap = globalSettings.leastPlayedMaxGap,
                    isCrossfading = audioEngine.isCrossfading,
                    crossfadeIncomingSong = incomingSong,
                )
                if (outcome.shouldCancelCrossfade) {
                    audioEngine.cancelCrossfade()
                    crossfadeTriggeredSongId = null
                    // Re-run once crossfade is cleared so queue[queueIndex + 1] gets a lawful candidate.
                    val postCancel = reconcileLeastPlayedNextCandidate(
                        queue = queue,
                        queueIndex = queueIndex,
                        candidateIndex = leastPlayedCandidateIndex,
                        candidateId = leastPlayedNextCandidateId,
                        catalog = catalog,
                        rules = rules,
                        moods = moods,
                        maxGap = globalSettings.leastPlayedMaxGap,
                        isCrossfading = false,
                        crossfadeIncomingSong = null,
                    )
                    queue = postCancel.queue.toMutableList()
                    queueIndex = postCancel.queueIndex
                    leastPlayedCandidateIndex = postCancel.candidateIndex
                    leastPlayedNextCandidateId = postCancel.candidateId
                    _uiState.update { it.copy(queue = queue.toList(), queueIndex = queueIndex) }
                } else {
                    queue = outcome.queue.toMutableList()
                    queueIndex = outcome.queueIndex
                    leastPlayedCandidateIndex = outcome.candidateIndex
                    leastPlayedNextCandidateId = outcome.candidateId
                    if (outcome.changed) {
                        _uiState.update { it.copy(queue = queue.toList(), queueIndex = queueIndex) }
                    }
                }
            }
        } else {
            _uiState.update { it.copy(imbalanceEvent = null) }
        }
        syncNextTrackPreload()
    }

    private fun syncNextTrackPreload() {
        if (shouldLoopCurrentVoice || globalSettings.crossfadeSeconds > 0 || sleepAtTrackEnd) {
            audioEngine.setNextTrack(null)
            return
        }
        val nextSong = queue.getOrNull(queueIndex + 1)
        audioEngine.setNextTrack(nextSong?.let { buildTrackSpec(it, 0L, useLiveSettings = false) })
    }

    private fun syncCrossfadeIncomingConfigIfActive() {
        val incomingId = audioEngine.crossfadeIncomingSongId ?: return
        val incomingSong = songsById[incomingId]
            ?: queue.firstOrNull { it.id == incomingId }
            ?: return
        val incomingSpec = buildTrackSpec(incomingSong, 0L, useLiveSettings = false)
        audioEngine.updateCrossfadeIncomingConfig(incomingId, incomingSpec.config)
    }

    private fun loadLyricsFor(song: Song) {
        _uiState.update { it.copy(lyrics = emptyList(), lyricsLoading = true) }
        scope.launch {
            val lines = lyricsRepository.load(song)
            if (currentSong()?.id == song.id) {
                _uiState.update { it.copy(lyrics = lines, lyricsLoading = false) }
            }
        }
    }

    private fun replaceSongInMemory(updated: Song) {
        catalog = catalog.map { if (it.id == updated.id) updated else it }
        songsById = catalog.associateBy { it.id }
        for (i in queue.indices) {
            if (queue[i].id == updated.id) queue[i] = updated
        }
        _uiState.update {
            it.copy(
                songs = catalog,
                queue = queue.toList(),
                currentSong = currentSong(),
            )
        }
    }

    private suspend fun reloadCatalogFromDb() {
        val (songs, tags, playlists, stats) = withContext(Dispatchers.IO) {
            val s = db.getSongs()
            listOf(s, db.getTags(), db.getPlaylists(), db.getListenStats(s))
        }
        @Suppress("UNCHECKED_CAST")
        catalog = songs as List<Song>
        songsById = catalog.associateBy { it.id }
        queue = queue.mapNotNull { songsById[it.id] }.toMutableList()
        if (queueIndex >= queue.size) queueIndex = queue.lastIndex
        @Suppress("UNCHECKED_CAST")
        _uiState.update {
            it.copy(
                songs = catalog,
                tags = tags as List<TagItem>,
                playlists = playlists as List<UserPlaylist>,
                queue = queue.toList(),
                queueIndex = queueIndex,
                currentSong = currentSong(),
                stats = stats as ListenStats,
            )
        }
    }

    private fun persistPlayerStateAsync() {
        val snap = PlayerState(
            currentSongId = currentSong()?.id,
            positionMs = audioEngine.currentPositionMs,
            queueSongIds = queue.map { it.id },
            shuffleMode = shuffleMode,
            selectedMoods = selectedMoods,
            isEightDEnabled = settings.eightDEnabled,
            isLiveSpaceEnabled = settings.liveSpaceEnabled,
            playCountCounted = playCountCounted,
            playCountAccumulatedMs = currentPlayCountElapsedMs(),
            pendingListenMs = pendingListenMs,
            queueIndex = queueIndex,
            cycleSongIds = cycleSongIds.toList(),
        )
        scope.launch(Dispatchers.IO) { db.savePlayerState(snap) }
    }
}
