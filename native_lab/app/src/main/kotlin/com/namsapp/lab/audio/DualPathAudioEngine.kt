package com.namsapp.lab.audio

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes as PlatformAudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionParameters
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import com.example.eight_d_pulse_player.FszScene
import com.example.eight_d_pulse_player.FszTrackAnalyzer
import com.example.eight_d_pulse_player.NativeSpatialDsp
import com.example.eight_d_pulse_player.SpatialAudioProcessor
import com.example.eight_d_pulse_player.SpatialConfigSnapshot
import com.example.eight_d_pulse_player.SpatialPatternKind
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.io.File
import kotlin.math.abs
import kotlin.math.min

data class EngineTrackSpec(
    val songId: Long,
    val title: String,
    val artist: String,
    val path: String,
    val durationMs: Long,
    val config: SpatialConfigSnapshot,
    val hasSegments: Boolean,
)

interface DualPathAudioListener {
    fun onPlaybackStateChanged(isPlaying: Boolean, positionMs: Long, durationMs: Long)
    fun onTrackAutoTransitioned(songId: Long, positionMs: Long, durationMs: Long)
    fun onTrackEnded(songId: Long?)
    fun onTrackLooped(songId: Long?)
    fun onCrossfadeCompleted(songId: Long, positionMs: Long, durationMs: Long)
    fun onCrossfadeIncomingError(songId: Long, message: String)
    fun onAudioError(songId: Long?, message: String)
    fun onAudioFocusPauseRequested()
    fun onAudioFocusResumeRequested()
}

/**
 * Samsung OneUI 9.0 / Android 17 optimized Dual-Pipeline Audio Engine:
 *
 * - **Path A (`offloadPureDeck`)**: Pure Media3 ExoPlayer with ZERO AudioProcessors,
 *   `AUDIO_OFFLOAD_MODE_ENABLED`, and `experimentalSetOffloadSchedulingEnabled(true)`.
 *   Allows Android/Samsung Audio HAL to sleep the Application Processor during screen-off
 *   plain playback (Musicolet-class battery & thermals).
 *
 * - **Path B (`pcmSpatialDeck` + lazy `crossfadeDeck`)**: Media3 ExoPlayer with
 *   [SpatialAudioProcessor] (`libnams_spatial_dsp.so` C++17), Sonic speed/pitch,
 *   `AUDIO_OFFLOAD_MODE_DISABLED`, and `WAKE_MODE_LOCAL`.
 *
 * - **Zero-Stutter Handoff (`50 ms` Equal-Power Micro-Crossfade)**:
 *   Never mutates `AudioOffloadPreferences` on a live player (eliminating Samsung HAL stalls).
 *   Instead spins up the target deck in parallel at `+120 ms` lead, aligns phase, and blends
 *   `cos(p*pi/2) / sin(p*pi/2)` across 50 ms before retiring the outgoing deck.
 */
@OptIn(UnstableApi::class)
class DualPathAudioEngine(
    private val appContext: Context,
    private val listener: DualPathAudioListener,
) {
    companion object {
        private const val TAG = "NamsNative.DualAudio"
        private const val START_STALL_WATCHDOG_MS = 1_800L
        private const val MAX_WATCHDOG_RETRIES = 1
        private const val MAX_PCM_ERROR_RETRIES = 1
        private const val FOCUS_RESUME_EXPIRY_MS = 300_000L
        private const val CROSSFADE_TICK_MS = 25L
        private const val CROSSFADE_READY_TIMEOUT_MS = 1_500L
        private const val CROSSFADE_ACTIVE_ENDED_CAP_MS = 600L
        const val ERROR_CODE_FILE_MISSING = "FILE_MISSING"
        const val ERROR_CODE_AUDIO_FOCUS_DENIED = "AUDIO_FOCUS_DENIED"
        const val ERROR_CODE_START_STALL = "START_STALL"

        internal fun needsSpatialReconciliation(
            activeIsOffload: Boolean,
            currentConfig: SpatialConfigSnapshot,
            processorConfig: SpatialConfigSnapshot?,
            targetConfig: SpatialConfigSnapshot,
        ): Boolean {
            val needsOffloadExit = activeIsOffload && !targetConfig.isPlainPlayback
            val processorMismatch = processorConfig != null && processorConfig != targetConfig
            return needsOffloadExit || processorMismatch || currentConfig != targetConfig
        }
    }

    private enum class DeckRole { OFFLOAD_PURE, PCM_SPATIAL, CROSSFADE_STANDBY }

    private class ManagedDeck(
        val role: DeckRole,
        val player: ExoPlayer,
        val processor: SpatialAudioProcessor?,
    ) {
        var playerListener: Player.Listener? = null
        var offloadListener: ExoPlayer.AudioOffloadListener? = null
        var hardwareOffloadActive: Boolean = false
        var sleepingForOffload: Boolean = false
    }

    private data class HandoffSession(
        val targetIsOffload: Boolean,
        val outgoing: ManagedDeck,
        val incoming: ManagedDeck,
        val targetConfig: SpatialConfigSnapshot,
        var leadPosMs: Long,
        val startedAtMs: Long,
        val reason: String,
        var incomingStarted: Boolean = false,
        var fadeStartMs: Long = -1L,
    )

    private data class TrackCrossfadeSession(
        var nextTrack: EngineTrackSpec,
        val outgoing: ManagedDeck,
        val incoming: ManagedDeck,
        val requestedDurationMs: Long,
        val createdAtMs: Long,
        var rampStartMs: Long = -1L,
        var effectiveDurationMs: Long = requestedDurationMs,
        var activeEndedEarly: Boolean = false,
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val audioManager = appContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val powerManager = appContext.getSystemService(Context.POWER_SERVICE) as PowerManager

    private var activeDeck: ManagedDeck? = null
    private var standbyDeck: ManagedDeck? = null
    private var handoffSession: HandoffSession? = null
    private var crossfadeSession: TrackCrossfadeSession? = null

    private var currentTrack: EngineTrackSpec? = null
    private var preloadedNextTrack: EngineTrackSpec? = null
    private var currentConfig: SpatialConfigSnapshot = SpatialConfigSnapshot.OFF
    private var userVolume: Float = 1.0f
    private var duckMultiplier: Float = 1.0f
    private var looping: Boolean = false
    private var crossfadeSeconds: Int = 0
    private var offloadSettingEnabled: Boolean = true
    private var sleepTimerActive: Boolean = false
    private var lockedFszScene: FszScene? = null

    private var screenOff: Boolean = !powerManager.isInteractive
    private var screenOffStable: Boolean = !powerManager.isInteractive
    private var audioFocusGranted: Boolean = false
    private var resumeOnFocusGain: Boolean = false
    private var focusLossTimeMs: Long = 0L
    private var audioFocusRequest: AudioFocusRequest? = null

    // Per-file paths blacklisted for offload after HAL rejection or stall in this session
    private val offloadBlacklistedKeys = HashSet<String>()
    private val halSupportCache = HashMap<String, Boolean?>()
    private var handoffCount: Int = 0
    private var offloadSleepCount: Int = 0
    private var lastHandoffLatencyMs: Long = 0L
    private var lastHandoffReason: String = "init"

    private var watchdogTrackId: Long? = null
    private var watchdogAnchorPosMs: Long = 0L
    private var startWatchdogRetries: Int = 0
    private var pcmErrorRecoveryRetries: Int = 0

    private val _telemetry = MutableStateFlow(
        AudioEngineTelemetry(
            dspTag = if (NativeSpatialDsp.isAvailable) "C++17 DSP" else "Kotlin DSP",
            screenOff = screenOff,
        ),
    )
    val telemetry: StateFlow<AudioEngineTelemetry> = _telemetry.asStateFlow()

    val isPlaying: Boolean
        get() = activeDeck?.player?.isPlaying == true

    val playWhenReady: Boolean
        get() = activeDeck?.player?.playWhenReady == true

    val currentPositionMs: Long
        get() = activeDeck?.player?.currentPosition?.coerceAtLeast(0L) ?: 0L

    val durationMs: Long
        get() {
            val d = activeDeck?.player?.duration ?: C.TIME_UNSET
            return if (d == C.TIME_UNSET || d < 0L) currentTrack?.durationMs ?: 0L else d
        }

    val playbackSpeed: Float
        get() = activeDeck?.player?.playbackParameters?.speed ?: 1f

    val isCrossfading: Boolean
        get() = crossfadeSession != null

    val crossfadeIncomingSongId: Long?
        get() = crossfadeSession?.nextTrack?.songId

    fun cancelCrossfade() {
        runOnMain {
            cancelTrackCrossfade(restoreActiveVolume = true)
        }
    }

    val isHardwareOffloadActive: Boolean
        get() = activeDeck?.role == DeckRole.OFFLOAD_PURE && activeDeck?.hardwareOffloadActive == true

    private val effectiveVolume: Float
        get() = (userVolume * duckMultiplier).coerceIn(0f, 1f)

    private val audioFocusListener = AudioManager.OnAudioFocusChangeListener { change ->
        mainHandler.post {
            when (change) {
                AudioManager.AUDIOFOCUS_LOSS -> {
                    audioFocusGranted = false
                    resumeOnFocusGain = false
                    focusLossTimeMs = 0L
                    duckMultiplier = 1f
                    abandonAudioFocus()
                    if (playWhenReady) listener.onAudioFocusPauseRequested()
                }
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                    audioFocusGranted = false
                    if (playWhenReady || resumeOnFocusGain) {
                        resumeOnFocusGain = true
                        if (focusLossTimeMs == 0L) focusLossTimeMs = SystemClock.elapsedRealtime()
                    }
                    if (playWhenReady) listener.onAudioFocusPauseRequested()
                }
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                    duckMultiplier = 0.28f
                    if (handoffSession == null && crossfadeSession == null) {
                        applyCurrentVolumeToActive()
                    }
                }
                AudioManager.AUDIOFOCUS_GAIN -> {
                    audioFocusGranted = true
                    duckMultiplier = 1f
                    if (handoffSession == null && crossfadeSession == null) {
                        applyCurrentVolumeToActive()
                    }
                    val shouldResume = resumeOnFocusGain &&
                        focusLossTimeMs > 0L &&
                        (SystemClock.elapsedRealtime() - focusLossTimeMs) <= FOCUS_RESUME_EXPIRY_MS
                    resumeOnFocusGain = false
                    focusLossTimeMs = 0L
                    if (shouldResume) {
                        listener.onAudioFocusResumeRequested()
                    }
                }
            }
        }
    }

    private val systemReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                Intent.ACTION_SCREEN_OFF -> {
                    screenOff = true
                    screenOffStable = false
                    mainHandler.removeCallbacks(screenOffStableRunnable)
                    mainHandler.postDelayed(screenOffStableRunnable, OffloadPolicy.SCREEN_OFF_DEBOUNCE_MS)
                    publishTelemetry()
                }
                Intent.ACTION_SCREEN_ON -> {
                    screenOff = false
                    screenOffStable = false
                    mainHandler.removeCallbacks(screenOffStableRunnable)
                    // Cancel only an in-flight PCM -> Offload handoff; if ALREADY in Offload, stay in Offload!
                    if (handoffSession?.targetIsOffload == true) {
                        cancelHandoff(restoreOutgoingVolume = true)
                    }
                    publishTelemetry()
                }
                AudioManager.ACTION_AUDIO_BECOMING_NOISY -> {
                    // Always clear pending auto-resume so unplugging headphones during a call never blasts speaker!
                    resumeOnFocusGain = false
                    focusLossTimeMs = 0L
                    if (playWhenReady) {
                        listener.onAudioFocusPauseRequested()
                    }
                }
            }
        }
    }

    private val screenOffStableRunnable = Runnable {
        if (!screenOff) return@Runnable
        screenOffStable = true
        evaluateMidTrackOffloadPromotion()
        publishTelemetry()
    }

    private val startWatchdogRunnable = Runnable {
        val deck = activeDeck ?: return@Runnable
        val track = currentTrack ?: return@Runnable
        if (track.songId != watchdogTrackId || handoffSession != null || crossfadeSession != null) return@Runnable
        if (!deck.player.playWhenReady) return@Runnable
        val dur = safeDurationMs(deck.player).takeIf { it > 0L } ?: track.durationMs
        if (dur in 1L..200L) {
            watchdogTrackId = null
            return@Runnable
        }
        val pos = deck.player.currentPosition.coerceAtLeast(0L)
        if (deck.player.isPlaying && pos > watchdogAnchorPosMs + 30L) {
            watchdogTrackId = null
            startWatchdogRetries = 0
            return@Runnable
        }
        if (startWatchdogRetries >= MAX_WATCHDOG_RETRIES) {
            Log.e(TAG, "Start-stall watchdog exhausted retries on ${deck.role} at ${pos}ms; halting cleanly")
            watchdogTrackId = null
            deck.player.playWhenReady = false
            deck.player.pause()
            listener.onAudioError(track.songId, ERROR_CODE_START_STALL)
            return@Runnable
        }
        startWatchdogRetries++
        Log.w(TAG, "Start-stall watchdog fired (#$startWatchdogRetries) on ${deck.role} at ${pos}ms; recovering in PCM")
        if (deck.role == DeckRole.OFFLOAD_PURE) {
            offloadBlacklistedKeys.add(trackOffloadKey(track.path))
        }
        watchdogTrackId = null
        playTrackInternal(
            track = track.copy(config = currentConfig),
            initialPositionMs = pos,
            startPaused = false,
            forcePcm = true,
            resetRetryCounters = false,
        )
    }

    private val handoffTickRunnable: Runnable = object : Runnable {
        override fun run() {
            val session = handoffSession ?: return
            val now = SystemClock.elapsedRealtime()
            val elapsedWait = now - session.startedAtMs

            if (session.fadeStartMs < 0L) {
                val incomingPlayer = session.incoming.player
                val outPos = session.outgoing.player.currentPosition.coerceAtLeast(0L)
                val preparedReady = incomingPlayer.playbackState == Player.STATE_READY

                if (!session.incomingStarted) {
                    if (preparedReady) {
                        if (outPos > session.leadPosMs + 35L) {
                            // Prepare took longer than lead window; catch up cleanly before unpausing.
                            val catchUp = outPos + 40L
                            session.leadPosMs = catchUp
                            incomingPlayer.seekTo(catchUp)
                            mainHandler.postDelayed(this, OffloadPolicy.MICRO_CROSSFADE_STEP_MS)
                            return
                        }
                        if (outPos >= session.leadPosMs - OffloadPolicy.HANDOFF_UNPAUSE_ADVANCE_MS) {
                            session.incomingStarted = true
                            incomingPlayer.playWhenReady = true
                            incomingPlayer.play()
                            if (!session.targetIsOffload) {
                                session.fadeStartMs = now
                            } else {
                                mainHandler.postDelayed(this, OffloadPolicy.MICRO_CROSSFADE_STEP_MS)
                                return
                            }
                        } else {
                            mainHandler.postDelayed(this, OffloadPolicy.MICRO_CROSSFADE_STEP_MS)
                            return
                        }
                    } else if (elapsedWait >= OffloadPolicy.HANDOFF_READY_TIMEOUT_MS) {
                        if (session.targetIsOffload) {
                            Log.i(TAG, "Offload deck prepare timed out; staying cleanly on PCM")
                            cancelHandoff(restoreOutgoingVolume = true)
                            publishTelemetry()
                            return
                        }
                        session.incomingStarted = true
                        incomingPlayer.playWhenReady = true
                        incomingPlayer.play()
                        session.fadeStartMs = now
                    } else {
                        mainHandler.postDelayed(this, OffloadPolicy.MICRO_CROSSFADE_STEP_MS)
                        return
                    }
                } else if (session.targetIsOffload) {
                    // PCM -> Offload (screen OFF): started phase-aligned muted; wait briefly for HAL offload confirmation.
                    val incomingReady = incomingPlayer.playbackState == Player.STATE_READY && incomingPlayer.isPlaying
                    if (incomingReady && session.incoming.hardwareOffloadActive) {
                        session.fadeStartMs = now
                    } else if (elapsedWait >= OffloadPolicy.OFFLOAD_CONFIRM_TIMEOUT_MS) {
                        Log.i(TAG, "Offload not confirmed within ${OffloadPolicy.OFFLOAD_CONFIRM_TIMEOUT_MS}ms; staying cleanly on PCM")
                        currentTrack?.let { offloadBlacklistedKeys.add(trackOffloadKey(it.path)) }
                        cancelHandoff(restoreOutgoingVolume = true)
                        publishTelemetry()
                        return
                    } else {
                        mainHandler.postDelayed(this, OffloadPolicy.MICRO_CROSSFADE_STEP_MS)
                        return
                    }
                }
            }

            val fadeElapsed = (now - session.fadeStartMs).coerceAtLeast(0L)
            val progress = (fadeElapsed.toDouble() / OffloadPolicy.MICRO_CROSSFADE_DURATION_MS.toDouble())
                .coerceIn(0.0, 1.0)
            val (outGain, inGain) = OffloadPolicy.equalPowerGains(progress)
            session.outgoing.player.volume = (effectiveVolume * outGain).coerceIn(0f, 1f)
            session.incoming.player.volume = (effectiveVolume * inGain).coerceIn(0f, 1f)

            if (progress >= 1.0) {
                completeHandoff(session)
            } else {
                mainHandler.postDelayed(this, OffloadPolicy.MICRO_CROSSFADE_STEP_MS)
            }
        }
    }

    private val crossfadeTickRunnable: Runnable = object : Runnable {
        override fun run() {
            val session = crossfadeSession ?: return
            val now = SystemClock.elapsedRealtime()
            if (session.rampStartMs < 0L) {
                val ready = session.incoming.player.playbackState == Player.STATE_READY ||
                    session.incoming.player.isPlaying
                if (ready || now - session.createdAtMs >= CROSSFADE_READY_TIMEOUT_MS) {
                    session.rampStartMs = now
                    val dur = safeDurationMs(session.outgoing.player)
                    val pos = session.outgoing.player.currentPosition.coerceAtLeast(0L)
                    val spd = session.outgoing.player.playbackParameters.speed.toDouble().coerceIn(0.5, 1.25)
                    if (dur > pos) {
                        val remWall = ((dur - pos) / spd).toLong()
                        if (remWall > 0L) {
                            session.effectiveDurationMs = min(session.requestedDurationMs, remWall).coerceAtLeast(250L)
                        }
                    }
                } else {
                    mainHandler.postDelayed(this, CROSSFADE_TICK_MS)
                    return
                }
            }

            val elapsed = (now - session.rampStartMs).coerceAtLeast(0L)
            val progress = (elapsed.toDouble() / session.effectiveDurationMs.toDouble()).coerceIn(0.0, 1.0)
            val (outGain, inGain) = OffloadPolicy.equalPowerGains(progress, session.activeEndedEarly)
            session.outgoing.player.volume = (effectiveVolume * outGain).coerceIn(0f, 1f)
            session.incoming.player.volume = (effectiveVolume * inGain).coerceIn(0f, 1f)

            if (progress >= 1.0) {
                completeTrackCrossfade(session)
            } else {
                mainHandler.postDelayed(this, CROSSFADE_TICK_MS)
            }
        }
    }

    init {
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            appContext.registerReceiver(systemReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            appContext.registerReceiver(systemReceiver, filter)
        }
    }

    fun playTrack(
        track: EngineTrackSpec,
        initialPositionMs: Long = 0L,
        startPaused: Boolean = false,
    ) {
        runOnMain {
            playTrackInternal(track, initialPositionMs, startPaused, forcePcm = false, resetRetryCounters = true)
        }
    }

    private fun playTrackInternal(
        track: EngineTrackSpec,
        initialPositionMs: Long,
        startPaused: Boolean,
        forcePcm: Boolean,
        resetRetryCounters: Boolean = true,
    ) {
        val file = File(track.path)
        if (!file.isFile) {
            listener.onAudioError(track.songId, ERROR_CODE_FILE_MISSING)
            return
        }

        if (resetRetryCounters) {
            startWatchdogRetries = 0
            pcmErrorRecoveryRetries = 0
        }
        resumeOnFocusGain = false
        focusLossTimeMs = 0L

        cancelHandoff(restoreOutgoingVolume = false)
        cancelTrackCrossfade(restoreActiveVolume = false)
        cancelWatchdog()

        currentTrack = track
        currentConfig = track.config
        preloadedNextTrack = null

        val useOffload = !forcePcm && OffloadPolicy.shouldStartTrackOnOffload(
            offloadSettingEnabled = offloadSettingEnabled,
            screenOffStable = screenOffStable,
            config = track.config,
            crossfadeSeconds = crossfadeSeconds,
            hasSegments = track.hasSegments,
            codecBlacklisted = trackOffloadKey(track.path) in offloadBlacklistedKeys,
            sleepTimerActive = sleepTimerActive,
        )

        val desiredRole = if (useOffload) DeckRole.OFFLOAD_PURE else DeckRole.PCM_SPATIAL
        val deck = ensureActiveDeckWithRole(desiredRole)
        val p = deck.player

        // Check gapless jump if already preloaded at next index on same deck!
        val currentIdx = p.currentMediaItemIndex
        val nextIdx = currentIdx + 1
        val uri = Uri.fromFile(file)
        val mediaId = track.songId.toString()
        val canJumpGapless = initialPositionMs == 0L &&
            (p.playbackState == Player.STATE_READY || p.playbackState == Player.STATE_BUFFERING) &&
            p.playerError == null &&
            currentIdx >= 0 &&
            nextIdx < p.mediaItemCount &&
            p.getMediaItemAt(nextIdx).mediaId == mediaId

        if (deck.processor != null) {
            deck.processor.resetPhase()
            syncFszProducer(deck, track, track.config, initialPositionMs)
            applySpatialAndSpeed(deck, track.config)
        }

        p.repeatMode = if (looping) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
        p.volume = effectiveVolume

        if (canJumpGapless) {
            p.seekTo(nextIdx, 0L)
            if (nextIdx > 0) p.removeMediaItems(0, nextIdx)
            if (p.mediaItemCount > 1) p.removeMediaItems(1, p.mediaItemCount)
        } else {
            p.setMediaItem(buildMediaItem(track, uri), initialPositionMs.coerceAtLeast(0L))
            p.prepare()
        }

        if (!startPaused) {
            if (!requestAudioFocus()) {
                p.playWhenReady = false
                p.pause()
                listener.onAudioError(track.songId, ERROR_CODE_AUDIO_FOCUS_DENIED)
                publishTelemetry()
                return
            }
            p.playWhenReady = true
            p.play()
            armWatchdog(track.songId, initialPositionMs)
        } else {
            p.playWhenReady = false
            p.pause()
        }
        publishTelemetry()
    }

    fun pause(fromFocusLoss: Boolean = false) {
        runOnMain {
            if (!fromFocusLoss) {
                resumeOnFocusGain = false
                focusLossTimeMs = 0L
            }
            cancelWatchdog()
            cancelHandoff(restoreOutgoingVolume = true)
            cancelTrackCrossfade(restoreActiveVolume = true)
            activeDeck?.player?.let {
                it.playWhenReady = false
                it.pause()
            }
            publishTelemetry()
        }
    }

    fun resume() {
        runOnMain {
            val deck = activeDeck ?: return@runOnMain
            val p = deck.player
            if (p.mediaItemCount == 0) return@runOnMain
            resumeOnFocusGain = false
            focusLossTimeMs = 0L
            val track = currentTrack
            // If settings changed while paused on OFFLOAD_PURE (e.g. crossfade enabled, sleep timer on, offload disabled),
            // cleanly restart on PCM_SPATIAL before resuming!
            if (deck.role == DeckRole.OFFLOAD_PURE && track != null) {
                val block = OffloadPolicy.offloadBlockReason(
                    offloadSettingEnabled = offloadSettingEnabled,
                    screenOffStable = true, // already on offload; only non-screen blocks force exit
                    config = currentConfig,
                    crossfadeSeconds = crossfadeSeconds,
                    hasSegments = track.hasSegments,
                    codecBlacklisted = trackOffloadKey(track.path) in offloadBlacklistedKeys,
                    sleepTimerActive = sleepTimerActive,
                )
                if (block != null) {
                    val pos = p.currentPosition.coerceAtLeast(0L)
                    playTrackInternal(track.copy(config = currentConfig), pos, startPaused = false, forcePcm = true)
                    return@runOnMain
                }
            }
            if (!requestAudioFocus()) {
                listener.onAudioError(track?.songId, ERROR_CODE_AUDIO_FOCUS_DENIED)
                return@runOnMain
            }
            if (p.playbackState == Player.STATE_ENDED) p.seekTo(0L)
            else if (p.playbackState == Player.STATE_IDLE) p.prepare()
            p.volume = effectiveVolume
            p.playWhenReady = true
            p.play()
            track?.let { armWatchdog(it.songId, p.currentPosition.coerceAtLeast(0L)) }
            publishTelemetry()
        }
    }

    fun stop() {
        runOnMain {
            cancelWatchdog()
            cancelHandoff(restoreOutgoingVolume = false)
            cancelTrackCrossfade(restoreActiveVolume = false)
            FszTrackAnalyzer.cancelActiveScan()
            abandonAudioFocus()
            activeDeck?.let { releaseDeck(it) }
            standbyDeck?.let { releaseDeck(it) }
            activeDeck = null
            standbyDeck = null
            currentTrack = null
            preloadedNextTrack = null
            publishTelemetry()
        }
    }

    fun seekTo(positionMs: Long) {
        runOnMain {
            cancelHandoff(restoreOutgoingVolume = true)
            cancelTrackCrossfade(restoreActiveVolume = true)
            val clamped = positionMs.coerceAtLeast(0L)
            val deck = activeDeck ?: return@runOnMain
            deck.processor?.setFszSeekPositionMs(clamped)
            deck.player.seekTo(clamped)
            if (deck.player.playWhenReady) {
                currentTrack?.let { armWatchdog(it.songId, clamped) }
            }
            listener.onPlaybackStateChanged(deck.player.isPlaying, clamped, durationMs)
        }
    }

    fun setSleepTimerActive(active: Boolean) {
        runOnMain {
            if (sleepTimerActive == active) return@runOnMain
            sleepTimerActive = active
            if (active && activeDeck?.role == DeckRole.OFFLOAD_PURE && playWhenReady) {
                startHandoff(targetIsOffload = false, targetConfig = currentConfig, reason = "sleepTimer")
            } else if (!active && screenOffStable) {
                evaluateMidTrackOffloadPromotion()
            }
            publishTelemetry()
        }
    }

    fun updateCurrentTrackHasSegments(songId: Long, hasSegments: Boolean) {
        runOnMain {
            val tr = currentTrack ?: return@runOnMain
            if (tr.songId != songId) return@runOnMain
            currentTrack = tr.copy(hasSegments = hasSegments)
            if (hasSegments && activeDeck?.role == DeckRole.OFFLOAD_PURE && playWhenReady) {
                startHandoff(targetIsOffload = false, targetConfig = currentConfig, reason = "segmentsAdded")
            }
            publishTelemetry()
        }
    }

    fun setVolume(volume: Float) {
        runOnMain {
            userVolume = volume.coerceIn(0f, 1f)
            if (handoffSession == null && crossfadeSession == null) {
                applyCurrentVolumeToActive()
            }
        }
    }

    fun setLooping(enabled: Boolean) {
        runOnMain {
            looping = enabled
            if (enabled) cancelTrackCrossfade(restoreActiveVolume = true)
            activeDeck?.player?.repeatMode = if (enabled) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
        }
    }

    fun setCrossfadeSeconds(seconds: Int) {
        runOnMain {
            crossfadeSeconds = seconds.coerceIn(0, 12)
            if (crossfadeSeconds == 0 && crossfadeSession == null) {
                standbyDeck?.let { releaseDeck(it) }
                standbyDeck = null
            }
            if (crossfadeSeconds > 0 && activeDeck?.role == DeckRole.OFFLOAD_PURE && playWhenReady) {
                startHandoff(targetIsOffload = false, targetConfig = currentConfig, reason = "crossfadeEnabled")
            }
            publishTelemetry()
        }
    }

    fun setOffloadSettingEnabled(enabled: Boolean) {
        runOnMain {
            if (offloadSettingEnabled == enabled) return@runOnMain
            offloadSettingEnabled = enabled
            if (!enabled && activeDeck?.role == DeckRole.OFFLOAD_PURE && playWhenReady) {
                startHandoff(targetIsOffload = false, targetConfig = currentConfig, reason = "settingDisabled")
            } else if (enabled && screenOffStable) {
                evaluateMidTrackOffloadPromotion()
            }
            publishTelemetry()
        }
    }

    fun applySpatialConfig(config: SpatialConfigSnapshot) {
        runOnMain {
            currentConfig = config
            currentTrack = currentTrack?.copy(config = config)
            val deck = activeDeck
            if (deck == null) {
                publishTelemetry()
                return@runOnMain
            }

            // CRITICAL: If currently on OffloadPureDeck and user activates 8D / Live Space / Speed / Pitch ->
            // Trigger 50ms Equal-Power Micro-Crossfade handoff to PcmSpatialDeck (ZERO stutter!)
            if (deck.role == DeckRole.OFFLOAD_PURE && !config.isPlainPlayback) {
                if (deck.player.isPlaying) {
                    startHandoff(
                        targetIsOffload = false,
                        targetConfig = config,
                        reason = when {
                            config.eightDEnabled -> "toggle8D"
                            config.liveSpaceEnabled -> "toggleLiveSpace"
                            else -> "speedPitch"
                        },
                    )
                } else {
                    // Paused on offload deck: cleanly swap to PCM deck at same position
                    val track = currentTrack ?: return@runOnMain
                    val pos = deck.player.currentPosition.coerceAtLeast(0L)
                    playTrackInternal(track.copy(config = config), pos, startPaused = true, forcePcm = true)
                }
                return@runOnMain
            }

            // Already on PcmSpatialDeck -> 0ms instant smooth 20ms ramp!
            if (deck.role == DeckRole.PCM_SPATIAL) {
                applySpatialAndSpeed(deck, config)
                currentTrack?.let { tr ->
                    if (isFszMode(config)) {
                        syncFszProducer(deck, tr, config, deck.player.currentPosition.coerceAtLeast(0L))
                    } else {
                        FszTrackAnalyzer.cancelActiveScan()
                    }
                }
                if (config.isPlainPlayback && screenOffStable) {
                    evaluateMidTrackOffloadPromotion()
                }
            }
            publishTelemetry()
        }
    }

    /**
     * Defense-in-depth reconciliation after auto-transition or crossfade completion:
     * guarantees the active deck's DSP/Offload state strictly matches [config] (what the UI displays).
     * Zero-cost no-op when already synced (preserving Hardware Offload deep sleep and avoiding
     * redundant DSP/FSZ resets).
     */
    fun reconcileAppliedSpatialConfig(config: SpatialConfigSnapshot) {
        runOnMain {
            val deck = activeDeck
            val shouldApply = needsSpatialReconciliation(
                activeIsOffload = deck?.role == DeckRole.OFFLOAD_PURE,
                currentConfig = currentConfig,
                processorConfig = deck?.processor?.currentConfig(),
                targetConfig = config,
            )
            if (!shouldApply) {
                return@runOnMain
            }
            applySpatialConfig(config)
        }
    }

    /**
     * Updates the fading-in crossfade deck if the user changes spatial effects or presets
     * mid-crossfade, so the incoming track never finishes with a stale Effect 1 snapshot.
     */
    fun updateCrossfadeIncomingConfig(songId: Long, config: SpatialConfigSnapshot) {
        runOnMain {
            val session = crossfadeSession ?: return@runOnMain
            if (session.nextTrack.songId != songId) return@runOnMain
            if (session.nextTrack.config == config) return@runOnMain
            session.nextTrack = session.nextTrack.copy(config = config)
            applySpatialAndSpeed(session.incoming, config)
            syncFszProducer(
                deck = session.incoming,
                track = session.nextTrack,
                config = config,
                positionMs = session.incoming.player.currentPosition.coerceAtLeast(0L),
            )
        }
    }

    fun setFszLockedScene(scene: FszScene?) {
        runOnMain {
            lockedFszScene = scene
            activeDeck?.processor?.setFszLockedScene(scene)
            standbyDeck?.processor?.setFszLockedScene(scene)
        }
    }

    fun setNextTrack(nextTrack: EngineTrackSpec?) {
        runOnMain {
            preloadedNextTrack = nextTrack
            syncPreloadedNextOnActiveDeck()
        }
    }

    fun startTrackCrossfade(nextTrack: EngineTrackSpec, durationMs: Long) {
        runOnMain {
            val active = activeDeck ?: return@runOnMain
            if (active.role != DeckRole.PCM_SPATIAL) {
                // Ensure we are on PCM for crossfade
                playTrackInternal(nextTrack, 0L, startPaused = false, forcePcm = true)
                return@runOnMain
            }
            val file = File(nextTrack.path)
            if (!file.isFile) {
                listener.onCrossfadeIncomingError(nextTrack.songId, ERROR_CODE_FILE_MISSING)
                return@runOnMain
            }
            cancelTrackCrossfade(restoreActiveVolume = true)
            cancelHandoff(restoreOutgoingVolume = true)

            // Trim any preloaded next item on active deck so it won't auto-advance underneath crossfade
            val curIdx = active.player.currentMediaItemIndex.coerceAtLeast(0)
            if (active.player.mediaItemCount > curIdx + 1) {
                active.player.removeMediaItems(curIdx + 1, active.player.mediaItemCount)
            }

            val incoming = standbyDeck ?: createPcmDeck(DeckRole.CROSSFADE_STANDBY).also { standbyDeck = it }
            incoming.processor?.resetPhase()
            syncFszProducer(incoming, nextTrack, nextTrack.config, 0L)
            applySpatialAndSpeed(incoming, nextTrack.config)
            incoming.player.repeatMode = Player.REPEAT_MODE_OFF
            incoming.player.volume = 0f
            incoming.player.setMediaItem(buildMediaItem(nextTrack, Uri.fromFile(file)), 0L)
            incoming.player.prepare()
            incoming.player.playWhenReady = true
            incoming.player.play()

            val clampedDuration = durationMs.coerceIn(250L, 12_000L)
            crossfadeSession = TrackCrossfadeSession(
                nextTrack = nextTrack,
                outgoing = active,
                incoming = incoming,
                requestedDurationMs = clampedDuration,
                createdAtMs = SystemClock.elapsedRealtime(),
                effectiveDurationMs = clampedDuration,
            )
            mainHandler.post(crossfadeTickRunnable)
        }
    }

    fun sampleTelemetryNow(includeHeavyProbes: Boolean = true) {
        runOnMain { publishTelemetry(includeHeavyProbes = includeHeavyProbes) }
    }

    fun release() {
        runOnMain {
            try {
                appContext.unregisterReceiver(systemReceiver)
            } catch (_: Exception) {
            }
            stop()
        }
    }

    private fun evaluateMidTrackOffloadPromotion() {
        val deck = activeDeck ?: return
        val track = currentTrack ?: return
        if (deck.role != DeckRole.PCM_SPATIAL) return
        if (!deck.player.isPlaying || handoffSession != null || crossfadeSession != null) return

        val dur = safeDurationMs(deck.player).takeIf { it > 0L } ?: track.durationMs
        val pos = deck.player.currentPosition.coerceAtLeast(0L)
        val remaining = (dur - pos).coerceAtLeast(0L)
        val eligible = OffloadPolicy.shouldEnterOffloadMidTrack(
            offloadSettingEnabled = offloadSettingEnabled,
            screenOffStable = screenOffStable,
            config = currentConfig,
            crossfadeSeconds = crossfadeSeconds,
            hasSegments = track.hasSegments,
            codecBlacklisted = trackOffloadKey(track.path) in offloadBlacklistedKeys,
            remainingMs = remaining,
            sleepTimerActive = sleepTimerActive,
        )
        if (eligible) {
            startHandoff(targetIsOffload = true, targetConfig = SpatialConfigSnapshot.OFF, reason = "screenOffPlain")
        }
    }

    private fun startHandoff(
        targetIsOffload: Boolean,
        targetConfig: SpatialConfigSnapshot,
        reason: String,
    ) {
        val outgoing = activeDeck ?: return
        val track = currentTrack ?: return
        if (handoffSession != null) {
            cancelHandoff(restoreOutgoingVolume = true)
        }
        val file = File(track.path)
        if (!file.isFile) return

        val outPos = outgoing.player.currentPosition.coerceAtLeast(0L)
        val dur = safeDurationMs(outgoing.player).takeIf { it > 0L } ?: track.durationMs
        val leadPos = if (dur > 400L) (outPos + OffloadPolicy.HANDOFF_LEAD_MS).coerceAtMost(dur - 200L) else outPos

        val incoming = if (targetIsOffload) {
            createOffloadPureDeck()
        } else {
            createPcmDeck(DeckRole.PCM_SPATIAL).also { d ->
                d.processor?.resetPhase()
                syncFszProducer(d, track, targetConfig, leadPos)
                applySpatialAndSpeed(d, targetConfig)
            }
        }
        incoming.player.repeatMode = if (looping) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
        incoming.player.volume = 0f
        incoming.player.setMediaItem(buildMediaItem(track, Uri.fromFile(file)), leadPos)
        incoming.player.prepare()
        // Prepare BOTH Offload->PCM and PCM->Offload PAUSED at `leadPos` so unpause happens phase-aligned!
        incoming.player.playWhenReady = false

        Log.i(TAG, "Starting 50ms micro-crossfade handoff (${outgoing.role} -> ${incoming.role}, reason=$reason, lead=${leadPos}ms)")
        handoffSession = HandoffSession(
            targetIsOffload = targetIsOffload,
            outgoing = outgoing,
            incoming = incoming,
            targetConfig = targetConfig,
            leadPosMs = leadPos,
            startedAtMs = SystemClock.elapsedRealtime(),
            reason = reason,
            incomingStarted = false,
        )
        publishTelemetry()
        mainHandler.post(handoffTickRunnable)
    }

    private fun completeHandoff(session: HandoffSession) {
        mainHandler.removeCallbacks(handoffTickRunnable)
        if (handoffSession !== session) return
        handoffSession = null

        val latency = (SystemClock.elapsedRealtime() - session.startedAtMs).coerceAtLeast(0L)
        handoffCount++
        lastHandoffLatencyMs = latency
        lastHandoffReason = session.reason

        session.incoming.player.volume = effectiveVolume
        activeDeck = session.incoming
        releaseDeck(session.outgoing)

        if (session.incoming.role == DeckRole.PCM_SPATIAL) {
            // Re-apply latest config in case user tweaked sliders or switched to FSZ during the 50ms fade!
            applySpatialAndSpeed(session.incoming, currentConfig)
            currentTrack?.let { tr ->
                if (isFszMode(currentConfig)) {
                    syncFszProducer(
                        session.incoming,
                        tr,
                        currentConfig,
                        session.incoming.player.currentPosition.coerceAtLeast(0L),
                    )
                }
            }
        }
        syncPreloadedNextOnActiveDeck()
        currentTrack?.let {
            if (session.incoming.player.playWhenReady) {
                armWatchdog(it.songId, session.incoming.player.currentPosition.coerceAtLeast(0L))
            }
        }

        Log.i(TAG, "Handoff completed -> ${session.incoming.role} in ${latency}ms (offloadActive=${session.incoming.hardwareOffloadActive})")
        listener.onPlaybackStateChanged(
            session.incoming.player.isPlaying,
            session.incoming.player.currentPosition.coerceAtLeast(0L),
            safeDurationMs(session.incoming.player),
        )
        publishTelemetry()
    }

    private fun cancelHandoff(restoreOutgoingVolume: Boolean) {
        mainHandler.removeCallbacks(handoffTickRunnable)
        val session = handoffSession ?: return
        handoffSession = null
        releaseDeck(session.incoming)
        if (restoreOutgoingVolume) {
            session.outgoing.player.volume = effectiveVolume
        }
    }

    private fun completeTrackCrossfade(session: TrackCrossfadeSession) {
        mainHandler.removeCallbacks(crossfadeTickRunnable)
        if (crossfadeSession !== session) return
        crossfadeSession = null

        session.incoming.player.volume = effectiveVolume
        activeDeck = session.incoming
        standbyDeck = session.outgoing
        currentTrack = session.nextTrack
        currentConfig = session.nextTrack.config
        preloadedNextTrack = null

        session.outgoing.player.volume = 0f
        session.outgoing.player.playWhenReady = false
        session.outgoing.player.stop()
        session.outgoing.player.clearMediaItems()
        session.outgoing.processor?.updateConfig(SpatialConfigSnapshot.OFF)

        if (crossfadeSeconds == 0) {
            releaseDeck(session.outgoing)
            standbyDeck = null
        }

        startWatchdogRetries = 0
        pcmErrorRecoveryRetries = 0
        armWatchdog(session.nextTrack.songId, session.incoming.player.currentPosition.coerceAtLeast(0L))

        listener.onCrossfadeCompleted(
            songId = session.nextTrack.songId,
            positionMs = session.incoming.player.currentPosition.coerceAtLeast(0L),
            durationMs = safeDurationMs(session.incoming.player).takeIf { it > 0L } ?: session.nextTrack.durationMs,
        )
        publishTelemetry()
    }

    private fun cancelTrackCrossfade(restoreActiveVolume: Boolean) {
        mainHandler.removeCallbacks(crossfadeTickRunnable)
        val session = crossfadeSession ?: return
        crossfadeSession = null
        session.incoming.player.volume = 0f
        session.incoming.player.playWhenReady = false
        session.incoming.player.stop()
        session.incoming.player.clearMediaItems()
        session.incoming.processor?.updateConfig(SpatialConfigSnapshot.OFF)
        if (restoreActiveVolume) {
            session.outgoing.player.volume = effectiveVolume
        }
    }

    private fun syncPreloadedNextOnActiveDeck() {
        val deck = activeDeck ?: return
        val p = deck.player
        if (p.mediaItemCount == 0 || handoffSession != null || crossfadeSession != null) return
        val curIdx = p.currentMediaItemIndex.coerceAtLeast(0)
        val nextIdx = curIdx + 1
        val next = preloadedNextTrack

        // Do not gapless-preload onto OffloadPureDeck if next track needs DSP or Segments!
        // And if screen is OFF on PCM_SPATIAL while next song is Offload-eligible, let onTrackEnded
        // start the next song directly on OffloadPureDeck at 0:00 with ZERO mid-track swap!
        val nextShouldSwitchToOffload = deck.role == DeckRole.PCM_SPATIAL &&
            next != null &&
            OffloadPolicy.shouldStartTrackOnOffload(
                offloadSettingEnabled = offloadSettingEnabled,
                screenOffStable = screenOffStable,
                config = next.config,
                crossfadeSeconds = crossfadeSeconds,
                hasSegments = next.hasSegments,
                codecBlacklisted = trackOffloadKey(next.path) in offloadBlacklistedKeys,
                sleepTimerActive = sleepTimerActive,
            )

        if (next == null ||
            looping ||
            crossfadeSeconds > 0 ||
            !File(next.path).isFile ||
            nextShouldSwitchToOffload ||
            (deck.role == DeckRole.OFFLOAD_PURE && (!next.config.isPlainPlayback || next.hasSegments))
        ) {
            if (p.mediaItemCount > nextIdx) p.removeMediaItems(nextIdx, p.mediaItemCount)
            return
        }

        if (isFszMode(next.config)) {
            FszTrackAnalyzer.initialize(appContext)
            FszTrackAnalyzer.prefetchNextTrack(next.songId.toString(), next.path)
        }

        val item = buildMediaItem(next, Uri.fromFile(File(next.path)))
        if (p.mediaItemCount > nextIdx + 1) p.removeMediaItems(nextIdx + 1, p.mediaItemCount)
        if (p.mediaItemCount > nextIdx) {
            if (p.getMediaItemAt(nextIdx).mediaId != item.mediaId) {
                p.replaceMediaItem(nextIdx, item)
            }
        } else {
            p.addMediaItem(item)
        }
    }

    private fun ensureActiveDeckWithRole(role: DeckRole): ManagedDeck {
        val existing = activeDeck
        if (existing != null && existing.role == role) return existing
        if (existing != null) releaseDeck(existing)
        val created = if (role == DeckRole.OFFLOAD_PURE) {
            createOffloadPureDeck()
        } else {
            createPcmDeck(DeckRole.PCM_SPATIAL)
        }
        activeDeck = created
        return created
    }

    private fun createOffloadPureDeck(): ManagedDeck {
        // Pure DefaultRenderersFactory with ZERO AudioProcessors so AudioTrack Hardware Offload works natively!
        val audioAttrs = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
            .build()
        val player = ExoPlayer.Builder(appContext)
            .setAudioAttributes(audioAttrs, /* handleAudioFocus= */ false)
            .setHandleAudioBecomingNoisy(false)
            // In Media3 1.9.2, offload scheduling is built-in when AUDIO_OFFLOAD_MODE_ENABLED:
            // WakeLockManager automatically releases the WakeLock whenever sleepingForOffload=true!
            .setWakeMode(C.WAKE_MODE_LOCAL)
            .build()
        player.trackSelectionParameters = player.trackSelectionParameters
            .buildUpon()
            .setAudioOffloadPreferences(
                TrackSelectionParameters.AudioOffloadPreferences.Builder()
                    .setAudioOffloadMode(TrackSelectionParameters.AudioOffloadPreferences.AUDIO_OFFLOAD_MODE_ENABLED)
                    .setIsGaplessSupportRequired(false)
                    .setIsSpeedChangeSupportRequired(false)
                    .build(),
            )
            .build()

        val deck = ManagedDeck(DeckRole.OFFLOAD_PURE, player, processor = null)
        attachDeckListeners(deck)
        return deck
    }

    private fun createPcmDeck(role: DeckRole): ManagedDeck {
        val processor = SpatialAudioProcessor().apply {
            setFszLockedScene(lockedFszScene)
        }
        val renderersFactory = object : DefaultRenderersFactory(appContext) {
            override fun buildAudioSink(
                context: Context,
                enableFloatOutput: Boolean,
                enableAudioTrackPlaybackParams: Boolean,
            ): AudioSink = DefaultAudioSink.Builder(context)
                .setAudioProcessors(arrayOf(processor))
                .setEnableFloatOutput(enableFloatOutput)
                .setEnableAudioTrackPlaybackParams(enableAudioTrackPlaybackParams)
                .build()
        }
        val audioAttrs = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
            .build()
        val player = ExoPlayer.Builder(appContext, renderersFactory)
            .setAudioAttributes(audioAttrs, /* handleAudioFocus= */ false)
            .setHandleAudioBecomingNoisy(false)
            .setWakeMode(C.WAKE_MODE_LOCAL)
            .build()
        player.trackSelectionParameters = player.trackSelectionParameters
            .buildUpon()
            .setAudioOffloadPreferences(
                TrackSelectionParameters.AudioOffloadPreferences.Builder()
                    .setAudioOffloadMode(TrackSelectionParameters.AudioOffloadPreferences.AUDIO_OFFLOAD_MODE_DISABLED)
                    .build(),
            )
            .build()

        val deck = ManagedDeck(role, player, processor = processor)
        attachDeckListeners(deck)
        return deck
    }

    private fun attachDeckListeners(deck: ManagedDeck) {
        val pListener = object : Player.Listener {
            override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                if (deck !== activeDeck || handoffSession != null || crossfadeSession != null) return
                val songId = mediaItem?.mediaId?.toLongOrNull() ?: return
                when (reason) {
                    Player.MEDIA_ITEM_TRANSITION_REASON_AUTO -> {
                        val next = preloadedNextTrack?.takeIf { it.songId == songId }
                        if (next != null) {
                            currentTrack = next
                            currentConfig = next.config
                            preloadedNextTrack = null
                            if (deck.processor != null) {
                                deck.processor.resetPhase()
                                syncFszProducer(deck, next, next.config, 0L)
                                applySpatialAndSpeed(deck, next.config)
                            }
                        }
                        val curIdx = deck.player.currentMediaItemIndex
                        if (curIdx > 0) deck.player.removeMediaItems(0, curIdx)
                        startWatchdogRetries = 0
                        pcmErrorRecoveryRetries = 0
                        if (deck.player.playWhenReady) {
                            armWatchdog(songId, deck.player.currentPosition.coerceAtLeast(0L))
                        }
                        listener.onTrackAutoTransitioned(
                            songId = songId,
                            positionMs = deck.player.currentPosition.coerceAtLeast(0L),
                            durationMs = safeDurationMs(deck.player).takeIf { it > 0L } ?: (currentTrack?.durationMs ?: 0L),
                        )
                        if (deck.role == DeckRole.PCM_SPATIAL && screenOffStable) {
                            mainHandler.post { evaluateMidTrackOffloadPromotion() }
                        }
                        publishTelemetry()
                    }
                    Player.MEDIA_ITEM_TRANSITION_REASON_REPEAT -> {
                        deck.processor?.setFszSeekPositionMs(0L)
                        listener.onTrackLooped(songId)
                    }
                }
            }

            override fun onPlaybackStateChanged(playbackState: Int) {
                val cf = crossfadeSession
                if (cf != null) {
                    if (deck === cf.incoming && playbackState == Player.STATE_ENDED) {
                        completeTrackCrossfade(cf)
                    } else if (deck === cf.outgoing && playbackState == Player.STATE_ENDED) {
                        cf.activeEndedEarly = true
                        deck.player.volume = 0f
                        val now = SystemClock.elapsedRealtime()
                        if (cf.rampStartMs >= 0L) {
                            val elapsed = (now - cf.rampStartMs).coerceAtLeast(0L)
                            val rem = cf.effectiveDurationMs - elapsed
                            if (rem > CROSSFADE_ACTIVE_ENDED_CAP_MS) {
                                cf.effectiveDurationMs = elapsed + CROSSFADE_ACTIVE_ENDED_CAP_MS
                            }
                        }
                    }
                    return
                }
                if (deck !== activeDeck || handoffSession != null) return
                when (playbackState) {
                    Player.STATE_ENDED -> {
                        cancelWatchdog()
                        listener.onTrackEnded(currentTrack?.songId)
                    }
                    Player.STATE_READY -> {
                        listener.onPlaybackStateChanged(
                            deck.player.isPlaying,
                            deck.player.currentPosition.coerceAtLeast(0L),
                            safeDurationMs(deck.player),
                        )
                    }
                }
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (deck !== activeDeck || handoffSession != null || crossfadeSession != null) return
                if (isPlaying && deck.player.currentPosition > watchdogAnchorPosMs + 30L) {
                    cancelWatchdog()
                }
                listener.onPlaybackStateChanged(
                    isPlaying,
                    deck.player.currentPosition.coerceAtLeast(0L),
                    safeDurationMs(deck.player),
                )
                publishTelemetry()
            }

            override fun onPlayerError(error: PlaybackException) {
                if (handoffSession?.incoming === deck) {
                    Log.w(TAG, "Incoming handoff deck error (${error.errorCodeName}); cancelling handoff cleanly")
                    if (deck.role == DeckRole.OFFLOAD_PURE) {
                        currentTrack?.let { offloadBlacklistedKeys.add(trackOffloadKey(it.path)) }
                    }
                    cancelHandoff(restoreOutgoingVolume = true)
                    publishTelemetry()
                    return
                }
                val cf = crossfadeSession
                if (cf != null) {
                    if (deck === cf.incoming) {
                        Log.w(TAG, "Incoming crossfade deck error (${error.errorCodeName}); restoring active track")
                        val failedId = cf.nextTrack.songId
                        cancelTrackCrossfade(restoreActiveVolume = true)
                        listener.onCrossfadeIncomingError(failedId, error.message ?: error.errorCodeName)
                        return
                    }
                    if (deck === cf.outgoing) {
                        val inReady = cf.incoming.player.playbackState == Player.STATE_READY || cf.incoming.player.isPlaying
                        if (inReady) {
                            completeTrackCrossfade(cf)
                        } else {
                            cancelTrackCrossfade(restoreActiveVolume = false)
                            listener.onAudioError(currentTrack?.songId, error.message ?: error.errorCodeName)
                        }
                        return
                    }
                }
                if (deck !== activeDeck) return
                cancelWatchdog()
                val track = currentTrack
                if (deck.role == DeckRole.OFFLOAD_PURE && track != null) {
                    Log.w(TAG, "Offload deck error (${error.errorCodeName}); seamless fallback to PCM")
                    offloadBlacklistedKeys.add(trackOffloadKey(track.path))
                    val resumePos = deck.player.currentPosition.coerceAtLeast(0L)
                    playTrackInternal(track.copy(config = currentConfig), resumePos, startPaused = false, forcePcm = true)
                    return
                }
                val isRecoverablePcmError = error.errorCode == PlaybackException.ERROR_CODE_AUDIO_TRACK_INIT_FAILED ||
                    error.errorCode == PlaybackException.ERROR_CODE_AUDIO_TRACK_WRITE_FAILED ||
                    error.errorCode == PlaybackException.ERROR_CODE_UNSPECIFIED ||
                    error.errorCode == PlaybackException.ERROR_CODE_FAILED_RUNTIME_CHECK
                if (deck.role == DeckRole.PCM_SPATIAL && track != null && isRecoverablePcmError && pcmErrorRecoveryRetries < MAX_PCM_ERROR_RETRIES) {
                    pcmErrorRecoveryRetries++
                    val resumePos = deck.player.currentPosition.coerceAtLeast(0L)
                    Log.w(TAG, "Recoverable PCM error (${error.errorCodeName}); rebuilding PCM deck at ${resumePos}ms")
                    releaseDeck(deck)
                    activeDeck = null
                    playTrackInternal(
                        track = track.copy(config = currentConfig),
                        initialPositionMs = resumePos,
                        startPaused = false,
                        forcePcm = true,
                        resetRetryCounters = false,
                    )
                    return
                }
                listener.onAudioError(track?.songId, error.message ?: error.errorCodeName)
            }
        }

        val offloadListener = object : ExoPlayer.AudioOffloadListener {
            override fun onOffloadedPlayback(isOffloadedPlayback: Boolean) {
                deck.hardwareOffloadActive = isOffloadedPlayback
                if (!isOffloadedPlayback) deck.sleepingForOffload = false
                Log.i(TAG, "[${deck.role}] onOffloadedPlayback=$isOffloadedPlayback")
                publishTelemetry()
            }

            override fun onSleepingForOffloadChanged(isSleepingForOffload: Boolean) {
                deck.sleepingForOffload = isSleepingForOffload
                if (isSleepingForOffload) offloadSleepCount++
                Log.i(TAG, "[${deck.role}] onSleepingForOffloadChanged=$isSleepingForOffload (totalSleeps=$offloadSleepCount)")
                publishTelemetry()
            }
        }

        deck.playerListener = pListener
        deck.offloadListener = offloadListener
        deck.player.addListener(pListener)
        deck.player.addAudioOffloadListener(offloadListener)
    }

    private fun releaseDeck(deck: ManagedDeck) {
        deck.playerListener?.let { deck.player.removeListener(it) }
        deck.offloadListener?.let { deck.player.removeAudioOffloadListener(it) }
        deck.playerListener = null
        deck.offloadListener = null
        deck.player.playWhenReady = false
        deck.player.stop()
        deck.player.clearMediaItems()
        deck.player.release()
        deck.processor?.updateConfig(SpatialConfigSnapshot.OFF)
    }

    private fun applySpatialAndSpeed(deck: ManagedDeck, config: SpatialConfigSnapshot) {
        deck.processor?.updateConfig(config)
        val (speed, pitch) = OffloadPolicy.computeSpeedAndPitch(config)
        val cur = deck.player.playbackParameters
        if (abs(cur.speed - speed) > 0.0005f || abs(cur.pitch - pitch) > 0.0005f) {
            deck.player.playbackParameters = if (speed == 1f && pitch == 1f) {
                PlaybackParameters.DEFAULT
            } else {
                PlaybackParameters(speed, pitch)
            }
        }
    }

    private fun isFszMode(config: SpatialConfigSnapshot): Boolean =
        config.eightDEnabled && !config.liveSpaceEnabled && config.spatialPattern == SpatialPatternKind.FSZ

    private fun syncFszProducer(
        deck: ManagedDeck,
        track: EngineTrackSpec,
        config: SpatialConfigSnapshot,
        positionMs: Long,
    ) {
        FszTrackAnalyzer.initialize(appContext)
        val proc = deck.processor ?: return
        val mediaId = track.songId.toString()
        proc.setFszTrackContext(mediaId, positionMs)
        if (!isFszMode(config)) {
            if (deck === activeDeck) FszTrackAnalyzer.cancelActiveScan()
            return
        }
        if (proc.hasFszStoryboardFor(mediaId)) return
        val cached = FszTrackAnalyzer.getCachedStoryboard(mediaId, track.path)
        if (cached != null) {
            proc.setFszStoryboard(mediaId, cached)
            return
        }
        proc.setFszScanning(mediaId, true)
        FszTrackAnalyzer.analyzeActiveTrack(mediaId, track.path) { board ->
            proc.setFszStoryboard(mediaId, board)
        }
    }

    private fun buildMediaItem(track: EngineTrackSpec, uri: Uri): MediaItem =
        MediaItem.Builder()
            .setMediaId(track.songId.toString())
            .setUri(uri)
            .setMediaMetadata(
                MediaMetadata.Builder()
                    .setTitle(track.title)
                    .setArtist(track.artist)
                    .build(),
            )
            .build()

    private fun applyCurrentVolumeToActive() {
        activeDeck?.player?.volume = effectiveVolume
    }

    private fun armWatchdog(songId: Long, anchorPosMs: Long) {
        mainHandler.removeCallbacks(startWatchdogRunnable)
        watchdogTrackId = songId
        watchdogAnchorPosMs = anchorPosMs.coerceAtLeast(0L)
        mainHandler.postDelayed(startWatchdogRunnable, START_STALL_WATCHDOG_MS)
    }

    private fun cancelWatchdog() {
        mainHandler.removeCallbacks(startWatchdogRunnable)
        watchdogTrackId = null
    }

    private fun requestAudioFocus(): Boolean {
        if (audioFocusGranted) return true
        val attrs = PlatformAudioAttributes.Builder()
            .setUsage(PlatformAudioAttributes.USAGE_MEDIA)
            .setContentType(PlatformAudioAttributes.CONTENT_TYPE_MUSIC)
            .build()
        val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(attrs)
            .setWillPauseWhenDucked(false)
            .setOnAudioFocusChangeListener(audioFocusListener, mainHandler)
            .build()
        audioFocusRequest = req
        audioFocusGranted = audioManager.requestAudioFocus(req) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        return audioFocusGranted
    }

    private fun abandonAudioFocus() {
        audioFocusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
        audioFocusRequest = null
        audioFocusGranted = false
        resumeOnFocusGain = false
        focusLossTimeMs = 0L
    }

    private fun queryHalOffloadSupport(path: String?): Boolean? {
        if (path.isNullOrBlank() || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val ext = File(path).extension.lowercase()
        if (ext in halSupportCache) return halSupportCache[ext]
        val encoding = when (ext) {
            "mp3" -> AudioFormat.ENCODING_MP3
            "aac", "m4a" -> AudioFormat.ENCODING_AAC_LC
            "opus" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) AudioFormat.ENCODING_OPUS else return null
            else -> return null
        }
        val supported = try {
            val format = AudioFormat.Builder()
                .setEncoding(encoding)
                .setSampleRate(44100)
                .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                .build()
            val attrs = PlatformAudioAttributes.Builder()
                .setUsage(PlatformAudioAttributes.USAGE_MEDIA)
                .setContentType(PlatformAudioAttributes.CONTENT_TYPE_MUSIC)
                .build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val support = AudioManager.getDirectPlaybackSupport(format, attrs)
                (support and (AudioManager.DIRECT_PLAYBACK_OFFLOAD_SUPPORTED or AudioManager.DIRECT_PLAYBACK_OFFLOAD_GAPLESS_SUPPORTED)) != 0
            } else {
                @Suppress("DEPRECATION")
                AudioManager.isOffloadedPlaybackSupported(format, attrs)
            }
        } catch (_: Exception) {
            null
        }
        halSupportCache[ext] = supported
        return supported
    }

    private fun readProcessRssMb(): Int = try {
        val parts = File("/proc/self/statm").readText().trim().split(' ')
        val rssPages = parts.getOrNull(1)?.toLongOrNull() ?: 0L
        ((rssPages * 4096L) / (1024L * 1024L)).toInt()
    } catch (_: Exception) {
        0
    }

    private fun publishTelemetry(includeHeavyProbes: Boolean = false) {
        val deck = activeDeck
        val track = currentTrack
        val mode = when {
            handoffSession?.targetIsOffload == true -> AudioPathMode.HANDOFF_TO_OFFLOAD
            handoffSession?.targetIsOffload == false -> AudioPathMode.HANDOFF_TO_PCM
            deck?.role == DeckRole.OFFLOAD_PURE -> AudioPathMode.OFFLOAD_PURE
            else -> AudioPathMode.PCM_SPATIAL
        }
        val blockReason = track?.let {
            OffloadPolicy.offloadBlockReason(
                offloadSettingEnabled = offloadSettingEnabled,
                screenOffStable = screenOffStable,
                config = currentConfig,
                crossfadeSeconds = crossfadeSeconds,
                hasSegments = it.hasSegments,
                codecBlacklisted = trackOffloadKey(it.path) in offloadBlacklistedKeys,
                sleepTimerActive = sleepTimerActive,
            )
        }
        val fszMap = if (isFszMode(currentConfig)) deck?.processor?.readFszTelemetryMap() else null
        val prev = _telemetry.value
        val rss = if (includeHeavyProbes && !screenOff) readProcessRssMb() else prev.processRssMb
        val halSupport = if (includeHeavyProbes) {
            queryHalOffloadSupport(track?.path)
        } else {
            val ext = track?.path?.let { File(it).extension.lowercase() }
            if (ext != null && ext in halSupportCache) halSupportCache[ext] else prev.halSupportsTrackOffload
        }
        _telemetry.value = AudioEngineTelemetry(
            pathMode = mode,
            hardwareOffloadActive = deck?.hardwareOffloadActive == true,
            sleepingForOffload = deck?.sleepingForOffload == true,
            offloadSleepCount = offloadSleepCount,
            halSupportsTrackOffload = halSupport,
            dspTag = if (NativeSpatialDsp.isAvailable) "C++17 DSP" else "Kotlin DSP",
            screenOff = screenOff,
            handoffCount = handoffCount,
            lastHandoffLatencyMs = lastHandoffLatencyMs,
            lastHandoffReason = lastHandoffReason,
            offloadBlockedReason = blockReason,
            fszActiveScene = (fszMap?.get("activeScene") as? String) ?: "studio",
            fszBeatPulse = ((fszMap?.get("beatPulse") as? Number)?.toFloat()) ?: 0f,
            processRssMb = rss,
        )
    }

    fun readFszDirectorTelemetry(): com.namsapp.lab.domain.FszDirectorTelemetry {
        val map = activeDeck?.processor?.readFszTelemetryMap() ?: return com.namsapp.lab.domain.FszDirectorTelemetry(
            lockedScene = lockedFszScene?.wireName,
        )
        @Suppress("UNCHECKED_CAST")
        val rawWeights = map["weights"] as? Map<String, Any?>
        val weights = buildMap<String, Double> {
            rawWeights?.forEach { (k, v) ->
                (v as? Number)?.let { put(k, it.toDouble()) }
            }
        }
        return com.namsapp.lab.domain.FszDirectorTelemetry(
            activeScene = (map["activeScene"] as? String) ?: "core",
            lockedScene = (map["lockedScene"] as? String) ?: lockedFszScene?.wireName,
            weights = weights,
            beatPulse = (map["beatPulse"] as? Number)?.toDouble() ?: 0.0,
            storyboardReady = (map["storyboardReady"] as? Boolean) ?: false,
            scanning = (map["scanning"] as? Boolean) ?: false,
            archetype = map["archetype"] as? String,
            section = map["section"] as? String,
            nextScene = map["nextScene"] as? String,
            nextCueInSec = (map["nextCueInSec"] as? Number)?.toDouble() ?: -1.0,
            nextDropInSec = (map["nextDropInSec"] as? Number)?.toDouble() ?: -1.0,
            cueCount = (map["cueCount"] as? Number)?.toInt() ?: 0,
        )
    }

    private fun trackOffloadKey(path: String): String = path.lowercase()

    private fun safeDurationMs(p: ExoPlayer?): Long {
        if (p == null) return 0L
        val d = p.duration
        return if (d == C.TIME_UNSET || d < 0L) 0L else d
    }

    private fun runOnMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) block() else mainHandler.post(block)
    }
}
