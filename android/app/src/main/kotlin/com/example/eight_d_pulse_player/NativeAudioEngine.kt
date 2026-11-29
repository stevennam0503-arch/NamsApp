package com.example.eight_d_pulse_player

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionParameters
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin

internal fun equalPowerCrossfadeGains(
    progress: Double,
    outgoingEndedEarly: Boolean = false,
): Pair<Float, Float> {
    val clamped = progress.coerceIn(0.0, 1.0)
    val angle = clamped * (PI * 0.5)
    val outGain = if (outgoingEndedEarly) 0f else cos(angle).toFloat().coerceIn(0f, 1f)
    val inGain = sin(angle).toFloat().coerceIn(0f, 1f)
    return outGain to inGain
}

/**
 * Application-scoped singleton owning the dual-deck Media3 ExoPlayer +
 * [SpatialAudioProcessor] pipeline, Smart Offload controller, and native
 * equal-power Dual-Deck Crossfade engine for NamsApp Lab.
 *
 * Deck B is allocated lazily on the first crossfade and automatically released
 * whenever crossfade is disabled (0s), so plain playback carries zero extra
 * memory overhead and keeps Smart Offload fully eligible.
 *
 * Intentionally decoupled from MainActivity.onDestroy() because AudioServiceActivity
 * keeps the shared FlutterEngine alive in the background and may re-attach activities.
 */
@OptIn(UnstableApi::class)
object NativeAudioEngine : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private const val METHOD_CHANNEL_NAME = "com.example.eight_d_pulse_player/media3_audio"
    private const val EVENT_CHANNEL_NAME = "com.example.eight_d_pulse_player/media3_audio_events"
    private const val MEDIA3_LOG_TAG = "NamsApp.Media3"
    private const val OFFLOAD_LOG_TAG = "NamsApp.Offload"
    private const val DECK_LOG_TAG = "NamsApp.Deck"
    private const val MAX_TRACK_CONFIGS = 12
    private const val OFFLOAD_EXIT_FADE_STEPS = 5
    private const val OFFLOAD_EXIT_FADE_STEP_MS = 20L
    private const val CROSSFADE_TICK_MS = 25L
    private const val CROSSFADE_MIN_DURATION_MS = 250L
    private const val CROSSFADE_MAX_DURATION_MS = 12_000L
    private const val CROSSFADE_READY_TIMEOUT_MS = 1_500L
    private const val CROSSFADE_ACTIVE_ENDED_CAP_MS = 600L
    private const val START_STALL_WATCHDOG_MS = 1_800L
    private const val START_STALL_RETRY_MS = 2_000L

    private class AudioDeck(
        val id: String,
        val player: ExoPlayer,
        val processor: SpatialAudioProcessor,
    ) {
        var listener: Player.Listener? = null
        var offloadListener: ExoPlayer.AudioOffloadListener? = null
    }

    private data class CrossfadeSession(
        val nextSongId: Long,
        val nextMediaId: String,
        val nextPath: String,
        val nextConfig: SpatialConfigSnapshot,
        val nextHasSegments: Boolean,
        val requestedDurationMs: Long,
        val createdAtMs: Long,
        var rampStartMs: Long = -1L,
        var effectiveDurationMs: Long = requestedDurationMs,
        var activeEndedEarly: Boolean = false,
        var incomingReady: Boolean = false,
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private var appContext: Context? = null
    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null

    private var activeDeck: AudioDeck? = null
    private var incomingDeck: AudioDeck? = null
    private var crossfadeSession: CrossfadeSession? = null
    private var crossfadeEnabledByPolicy: Boolean = false

    private val trackConfigs = LinkedHashMap<String, SpatialConfigSnapshot>()
    private val trackHasSegments = LinkedHashMap<String, Boolean>()
    private var activeMediaId: String? = null
    private var activeTrackPath: String? = null
    private var userVolume: Float = 1f

    // Smart Offload state machine (Stage 3).
    private var uiActive: Boolean = true
    private var offloadPolicyAllowed: Boolean = false
    private var offloadPolicyReason: String = "uiActive"
    private var offloadPrefEnabled: Boolean = false
    private var hardwareOffloadActive: Boolean = false
    private var sleepingForOffload: Boolean = false
    private var lastReportedOffloadActive: Boolean? = null
    private var lastReportedOffloadReason: String? = null
    private var fadeRunnable: Runnable? = null
    private var currentFszLockedScene: FszScene? = null
    private var fszTelemetryEnabled: Boolean = false
    private var stateVersion: Long = 0L
    private var pcmRecoveryAttemptedForMediaId: String? = null
    private var startWatchdogMediaId: String? = null
    private var startWatchdogAnchorPosMs: Long = 0L
    private var startWatchdogRetries: Int = 0

    private fun nextStateVersion(): Long {
        stateVersion += 1L
        return stateVersion
    }

    private val fszTelemetryRunnable = object : Runnable {
        override fun run() {
            if (!fszTelemetryEnabled) return
            val snap = activeDeck?.processor?.readFszTelemetryMap()
            if (snap != null) {
                emitEvent(
                    mapOf(
                        "type" to "fszTelemetry",
                        "activeScene" to snap["activeScene"],
                        "lockedScene" to snap["lockedScene"],
                        "weights" to snap["weights"],
                        "beatPulse" to snap["beatPulse"],
                        "storyboardReady" to snap["storyboardReady"],
                        "scanning" to snap["scanning"],
                        "archetype" to snap["archetype"],
                        "section" to snap["section"],
                        "nextScene" to snap["nextScene"],
                        "nextCueInSec" to snap["nextCueInSec"],
                        "nextDropInSec" to snap["nextDropInSec"],
                        "cueCount" to snap["cueCount"],
                    ),
                )
            }
            mainHandler.postDelayed(this, 250L)
        }
    }

    private fun isFszMode(config: SpatialConfigSnapshot): Boolean =
        config.eightDEnabled && !config.liveSpaceEnabled && config.spatialPattern == SpatialPatternKind.FSZ

    private fun syncFszProducerForDeck(
        deck: AudioDeck,
        mediaId: String?,
        path: String?,
        positionMs: Long,
        config: SpatialConfigSnapshot,
    ) {
        deck.processor.setFszTrackContext(mediaId, positionMs)
        if (mediaId == null || path.isNullOrBlank() || !isFszMode(config)) {
            if (deck === activeDeck) {
                FszTrackAnalyzer.cancelActiveScan()
            }
            return
        }
        if (deck.processor.hasFszStoryboardFor(mediaId)) return

        val cached = FszTrackAnalyzer.getCachedStoryboard(mediaId, path)
        if (cached != null) {
            deck.processor.setFszStoryboard(mediaId, cached)
            return
        }
        deck.processor.setFszScanning(mediaId, true)
        FszTrackAnalyzer.analyzeActiveTrack(mediaId, path) { board ->
            deck.processor.setFszStoryboard(mediaId, board)
        }
    }

    private val startWatchdogRunnable: Runnable = object : Runnable {
        override fun run() {
            val deck = activeDeck ?: return
            if (crossfadeSession != null) return
            val p = deck.player
            val currentId = p.currentMediaItem?.mediaId ?: activeMediaId
            if (currentId == null || currentId != startWatchdogMediaId) return
            if (!p.playWhenReady || p.mediaItemCount == 0) {
                cancelStartWatchdog()
                return
            }
            val dur = safeDurationMs(p)
            if (dur in 1..200) {
                cancelStartWatchdog()
                return
            }
            val pos = p.currentPosition.coerceAtLeast(0L)
            if (p.isPlaying && pos > startWatchdogAnchorPosMs + 30L) {
                // Playback is healthy and advancing normally.
                cancelStartWatchdog()
                return
            }
            if (startWatchdogRetries == 0) {
                startWatchdogRetries = 1
                Log.w(
                    MEDIA3_LOG_TAG,
                    "Start-stall watchdog triggered for mediaId=$currentId " +
                        "(state=${p.playbackState}, isPlaying=${p.isPlaying}, pos=${pos}ms); " +
                        "rebuilding cleanly in PCM",
                )
                if (offloadPrefEnabled) {
                    applyOffloadPreference(deck, enable = false, smoothFade = false)
                }
                val path = activeTrackPath
                if (!path.isNullOrBlank() && File(path).isFile) {
                    val mediaItem = MediaItem.Builder()
                        .setMediaId(currentId)
                        .setUri(Uri.fromFile(File(path)))
                        .build()
                    deck.processor.resetPhase()
                    p.stop()
                    p.setMediaItem(mediaItem, startWatchdogAnchorPosMs)
                    p.prepare()
                    p.volume = userVolume
                    p.playWhenReady = true
                    p.play()
                    emitPositionSync(p)
                    mainHandler.postDelayed(this, START_STALL_RETRY_MS)
                    return
                }
            }
            Log.e(
                MEDIA3_LOG_TAG,
                "Playback remained stalled at ${pos}ms for mediaId=$currentId after recovery; pausing cleanly",
            )
            p.playWhenReady = false
            p.pause()
            cancelStartWatchdog()
            emitPositionSync(p)
            emitEvent(
                mapOf(
                    "type" to "playbackError",
                    "songId" to currentId.toLongOrNull(),
                    "code" to "start_stall",
                    "message" to "Audio playback stalled at 0:00",
                    "fileMissing" to false,
                ),
            )
        }
    }

    private fun armStartWatchdog(
        deck: AudioDeck,
        mediaId: String?,
        initialPosMs: Long,
    ) {
        mainHandler.removeCallbacks(startWatchdogRunnable)
        if (mediaId == null || deck !== activeDeck) {
            startWatchdogMediaId = null
            startWatchdogRetries = 0
            return
        }
        startWatchdogMediaId = mediaId
        startWatchdogAnchorPosMs = initialPosMs.coerceAtLeast(0L)
        startWatchdogRetries = 0
        mainHandler.postDelayed(startWatchdogRunnable, START_STALL_WATCHDOG_MS)
    }

    private fun cancelStartWatchdog() {
        mainHandler.removeCallbacks(startWatchdogRunnable)
        startWatchdogMediaId = null
        startWatchdogRetries = 0
    }

    private val crossfadeTickRunnable = object : Runnable {
        override fun run() {
            val session = crossfadeSession ?: return
            val active = activeDeck
            val incoming = incomingDeck
            if (active == null || incoming == null) {
                cancelCrossfadeInternal(restoreActiveVolume = true)
                return
            }

            val now = SystemClock.elapsedRealtime()
            if (session.rampStartMs < 0L) {
                val ready = incoming.player.playbackState == Player.STATE_READY ||
                    incoming.player.isPlaying
                if (ready || now - session.createdAtMs >= CROSSFADE_READY_TIMEOUT_MS) {
                    session.incomingReady = ready
                    session.rampStartMs = now
                    val dur = safeDurationMs(active.player)
                    val pos = active.player.currentPosition.coerceAtLeast(0L)
                    val spd = active.player.playbackParameters.speed.toDouble().coerceIn(0.5, 1.25)
                    if (dur > pos) {
                        val remWall = ((dur - pos) / spd).toLong()
                        if (remWall > 0L) {
                            session.effectiveDurationMs =
                                min(session.requestedDurationMs, remWall)
                                    .coerceAtLeast(CROSSFADE_MIN_DURATION_MS)
                        }
                    }
                } else {
                    mainHandler.postDelayed(this, CROSSFADE_TICK_MS)
                    return
                }
            }

            val elapsed = (now - session.rampStartMs).coerceAtLeast(0L)
            val progress = (elapsed.toDouble() / session.effectiveDurationMs.toDouble())
                .coerceIn(0.0, 1.0)
            val (outGain, inGain) = equalPowerCrossfadeGains(progress, session.activeEndedEarly)

            active.player.volume = (userVolume * outGain).coerceIn(0f, 1f)
            incoming.player.volume = (userVolume * inGain).coerceIn(0f, 1f)

            if (progress >= 1.0) {
                completeCrossfade(session)
            } else {
                mainHandler.postDelayed(this, CROSSFADE_TICK_MS)
            }
        }
    }

    fun attach(context: Context, messenger: BinaryMessenger) {
        appContext = context.applicationContext
        FszTrackAnalyzer.initialize(context.applicationContext)
        methodChannel?.setMethodCallHandler(null)
        eventChannel?.setStreamHandler(null)

        methodChannel = MethodChannel(messenger, METHOD_CHANNEL_NAME).also {
            it.setMethodCallHandler(this)
        }
        eventChannel = EventChannel(messenger, EVENT_CHANNEL_NAME).also {
            it.setStreamHandler(this)
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        val p = activeDeck?.player
        if (p != null && p.mediaItemCount > 0) {
            emitPositionSync(p)
        }
        emitOffloadState(force = true)
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        fszTelemetryEnabled = false
        mainHandler.removeCallbacks(fszTelemetryRunnable)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            mainHandler.post { handleMethodCallOnMain(call, result) }
        } else {
            handleMethodCallOnMain(call, result)
        }
    }

    private fun handleMethodCallOnMain(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "initialize" -> {
                    ensureActiveDeck()
                    emitOffloadState(force = true)
                    result.success(null)
                }
                "playTrack" -> handlePlayTrack(call, result)
                "pause" -> handlePause(result)
                "resume" -> handleResume(call, result)
                "stop" -> handleStop(result)
                "seek" -> handleSeek(call, result)
                "setVolume" -> handleSetVolume(call, result)
                "setLooping" -> handleSetLooping(call, result)
                "getPosition" -> handleGetPosition(result)
                "applySpatialConfig" -> handleApplySpatialConfig(call, result)
                "setNextTrack" -> handleSetNextTrack(call, result)
                "startCrossfade" -> handleStartCrossfade(call, result)
                "cancelCrossfade" -> handleCancelCrossfade(result)
                "setUiActive" -> handleSetUiActive(call, result)
                "setOffloadPolicy" -> handleSetOffloadPolicy(call, result)
                "setFszLockedScene" -> {
                    val raw = call.argument<String>("scene")
                    val scene = FszScene.fromWireName(raw)
                    currentFszLockedScene = scene
                    activeDeck?.processor?.setFszLockedScene(scene)
                    incomingDeck?.processor?.setFszLockedScene(scene)
                    if (fszTelemetryEnabled) {
                        mainHandler.removeCallbacks(fszTelemetryRunnable)
                        mainHandler.post(fszTelemetryRunnable)
                    }
                    result.success(null)
                }
                "setFszTelemetryEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    fszTelemetryEnabled = enabled
                    mainHandler.removeCallbacks(fszTelemetryRunnable)
                    if (enabled) {
                        mainHandler.post(fszTelemetryRunnable)
                    }
                    result.success(null)
                }
                "releaseResources", "dispose" -> {
                    fszTelemetryEnabled = false
                    mainHandler.removeCallbacks(fszTelemetryRunnable)
                    releaseAllDecks()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            Log.e(MEDIA3_LOG_TAG, "Method ${call.method} failed", error)
            result.error(
                "media3_error",
                error.message ?: error.javaClass.simpleName,
                null,
            )
        }
    }

    private fun buildDeck(id: String): AudioDeck {
        val ctx = appContext
            ?: throw IllegalStateException("NativeAudioEngine is not attached to an Android Context.")
        val processor = SpatialAudioProcessor().apply {
            setFszLockedScene(currentFszLockedScene)
        }
        val renderersFactory = object : DefaultRenderersFactory(ctx) {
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
        val audioAttributes = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
            .build()
        val built = ExoPlayer.Builder(ctx, renderersFactory)
            // AudioFocusCoordinator in Dart (audio_session) owns AudioFocus & becoming-noisy.
            .setAudioAttributes(audioAttributes, /* handleAudioFocus= */ false)
            .setHandleAudioBecomingNoisy(false)
            // With Hardware Audio Offload disabled, WAKE_MODE_LOCAL holds a continuous
            // partial WakeLock while playing so OEM deep-sleep cannot stall audio.
            .setWakeMode(C.WAKE_MODE_LOCAL)
            .build()
        built.trackSelectionParameters = built.trackSelectionParameters
            .buildUpon()
            .setAudioOffloadPreferences(
                TrackSelectionParameters.AudioOffloadPreferences.Builder()
                    .setAudioOffloadMode(
                        TrackSelectionParameters.AudioOffloadPreferences.AUDIO_OFFLOAD_MODE_DISABLED,
                    )
                    .build(),
            )
            .build()

        val deck = AudioDeck(id = id, player = built, processor = processor)
        val listener = createPlayerListener(deck)
        val offloadListener = createOffloadListener(deck)
        deck.listener = listener
        deck.offloadListener = offloadListener
        built.addListener(listener)
        built.addAudioOffloadListener(offloadListener)
        return deck
    }

    private fun ensureActiveDeck(): AudioDeck {
        activeDeck?.let { return it }
        val created = buildDeck("A")
        activeDeck = created
        offloadPrefEnabled = false
        hardwareOffloadActive = false
        sleepingForOffload = false
        Log.i(DECK_LOG_TAG, "Initialized primary Deck A")
        return created
    }

    private fun ensureIncomingDeck(): AudioDeck {
        incomingDeck?.let { return it }
        val nextId = if (activeDeck?.id == "A") "B" else "A"
        val created = buildDeck(nextId)
        incomingDeck = created
        Log.i(DECK_LOG_TAG, "Lazily created standby Deck $nextId for crossfade")
        emitOffloadState()
        return created
    }

    private fun releaseDeck(deck: AudioDeck) {
        deck.listener?.let { deck.player.removeListener(it) }
        deck.offloadListener?.let { deck.player.removeAudioOffloadListener(it) }
        deck.listener = null
        deck.offloadListener = null
        deck.player.playWhenReady = false
        deck.player.stop()
        deck.player.clearMediaItems()
        deck.player.release()
        deck.processor.updateConfig(SpatialConfigSnapshot.OFF)
    }

    private fun releaseIncomingDeckIfUnused(reason: String) {
        if (crossfadeSession != null) return
        val standby = incomingDeck ?: return
        incomingDeck = null
        releaseDeck(standby)
        Log.i(DECK_LOG_TAG, "Released standby Deck ${standby.id} ($reason)")
        emitOffloadState()
    }

    private fun releaseAllDecks() {
        FszTrackAnalyzer.cancelActiveScan()
        cancelStartWatchdog()
        cancelVolumeFade()
        mainHandler.removeCallbacks(crossfadeTickRunnable)
        crossfadeSession = null
        pcmRecoveryAttemptedForMediaId = null
        nextStateVersion()

        val primary = activeDeck
        val standby = incomingDeck
        activeDeck = null
        incomingDeck = null
        activeMediaId = null
        activeTrackPath = null
        trackConfigs.clear()
        trackHasSegments.clear()
        offloadPrefEnabled = false
        hardwareOffloadActive = false
        sleepingForOffload = false

        if (primary != null) releaseDeck(primary)
        if (standby != null) releaseDeck(standby)
        emitOffloadState()
    }

    private fun handleSetUiActive(call: MethodCall, result: MethodChannel.Result) {
        val active = call.argument<Boolean>("active") ?: true
        uiActive = active
        if (active) {
            val p = activeDeck?.player
            if (p != null && p.mediaItemCount > 0 && crossfadeSession == null) {
                emitPositionSync(p)
            }
        }
        result.success(null)
    }

    private fun handleSetOffloadPolicy(call: MethodCall, result: MethodChannel.Result) {
        val activeUi = call.argument<Boolean>("uiActive") ?: uiActive
        val reason = call.argument<String>("reason") ?: "pcm_locked"
        val crossfadeEnabled =
            call.argument<Boolean>("crossfadeEnabled") ?: (reason == "crossfadeEnabled")

        uiActive = activeUi
        // Hardware Audio Offload is permanently disabled for rock-solid PCM stability
        // (avoids OEM AudioTrack DSP stalls, sleepingForOffload WakeLock release, and clock jumps).
        offloadPolicyAllowed = false
        offloadPolicyReason = reason
        crossfadeEnabledByPolicy = crossfadeEnabled

        if (!crossfadeEnabled && crossfadeSession == null) {
            releaseIncomingDeckIfUnused("crossfadeDisabled")
        }

        val deck = activeDeck
        if (offloadPrefEnabled && deck != null) {
            applyOffloadPreference(deck, enable = false, smoothFade = false)
        }

        emitOffloadState()
        result.success(null)
    }

    private fun applyOffloadPreference(
        deck: AudioDeck,
        enable: Boolean,
        smoothFade: Boolean,
    ) {
        // Never allow Hardware Audio Offload to activate on any deck.
        val effectiveEnable = false
        if (deck === activeDeck && offloadPrefEnabled == effectiveEnable && !hardwareOffloadActive && !sleepingForOffload) {
            emitOffloadState()
            return
        }
        if (deck === activeDeck) {
            offloadPrefEnabled = false
            hardwareOffloadActive = false
            sleepingForOffload = false
        }

        val prefs = TrackSelectionParameters.AudioOffloadPreferences.Builder()
            .setAudioOffloadMode(TrackSelectionParameters.AudioOffloadPreferences.AUDIO_OFFLOAD_MODE_DISABLED)
            .setIsGaplessSupportRequired(false)
            .setIsSpeedChangeSupportRequired(false)
            .build()

        Log.i(
            OFFLOAD_LOG_TAG,
            "setAudioOffloadMode(deck=${deck.id}, enable=false, reason=$offloadPolicyReason)",
        )

        val p = deck.player
        if (smoothFade && p.isPlaying && crossfadeSession == null) {
            cancelVolumeFade()
            p.volume = (userVolume * 0.15f).coerceIn(0f, 1f)
        }

        p.trackSelectionParameters = p.trackSelectionParameters
            .buildUpon()
            .setAudioOffloadPreferences(prefs)
            .build()

        if (smoothFade && p.isPlaying && crossfadeSession == null) {
            startVolumeFadeIn(deck, startFraction = 0.15f)
        }
        emitOffloadState()
    }

    private fun startVolumeFadeIn(deck: AudioDeck, startFraction: Float) {
        cancelVolumeFade()
        var step = 0
        val task = object : Runnable {
            override fun run() {
                if (activeDeck !== deck || crossfadeSession != null) return
                step++
                val frac = startFraction + (1f - startFraction) * (step.toFloat() / OFFLOAD_EXIT_FADE_STEPS)
                deck.player.volume = (userVolume * frac.coerceIn(0f, 1f)).coerceIn(0f, 1f)
                if (step < OFFLOAD_EXIT_FADE_STEPS) {
                    mainHandler.postDelayed(this, OFFLOAD_EXIT_FADE_STEP_MS)
                } else {
                    fadeRunnable = null
                }
            }
        }
        fadeRunnable = task
        mainHandler.postDelayed(task, OFFLOAD_EXIT_FADE_STEP_MS)
    }

    private fun cancelVolumeFade() {
        fadeRunnable?.let { mainHandler.removeCallbacks(it) }
        fadeRunnable = null
    }

    private fun currentOffloadReason(): String {
        val base = when {
            hardwareOffloadActive && sleepingForOffload -> "offload_sleeping"
            hardwareOffloadActive -> "offload_active"
            offloadPrefEnabled -> "offload_pcm_fallback"
            offloadPolicyAllowed -> "offload_pending"
            else -> offloadPolicyReason
        }
        val deckTag = if (incomingDeck != null) " · 2-Deck" else ""
        val dspTag = if (NativeSpatialDsp.isAvailable) "C++ DSP" else "KT DSP"
        return "$base$deckTag · $dspTag"
    }

    private fun emitOffloadState(force: Boolean = false) {
        val active = hardwareOffloadActive
        val reason = currentOffloadReason()
        if (!force &&
            lastReportedOffloadActive == active &&
            lastReportedOffloadReason == reason
        ) {
            return
        }
        lastReportedOffloadActive = active
        lastReportedOffloadReason = reason
        emitEvent(
            mapOf(
                "type" to "offloadStateChanged",
                "offloadActive" to active,
                "reason" to reason,
            ),
        )
    }

    private fun handlePlayTrack(call: MethodCall, result: MethodChannel.Result) {
        val trackMap = call.argument<Map<*, *>>("track")
        if (trackMap == null) {
            result.error("invalid_args", "Missing track payload.", null)
            return
        }
        val songId = (trackMap["songId"] as? Number)?.toLong()
        val path = trackMap["path"] as? String
        if (songId == null || path.isNullOrBlank()) {
            result.error("invalid_args", "Track songId and path are required.", null)
            return
        }
        val file = File(path)
        if (!file.isFile) {
            result.error("file_not_found", "Audio file not found: $path", null)
            return
        }

        val initialPositionMs =
            (call.argument<Number>("initialPositionMs")?.toLong() ?: 0L).coerceAtLeast(0L)
        val paused = call.argument<Boolean>("paused") ?: false
        val looping = call.argument<Boolean>("looping") ?: false
        val volume = (call.argument<Number>("volume")?.toFloat() ?: 1f).coerceIn(0f, 1f)
        val config = SpatialConfigSnapshot.fromChannelMap(trackMap["spatialConfig"] as? Map<*, *>)
        val hasSegments = trackMap["hasSegments"] as? Boolean ?: false

        val mediaId = songId.toString()
        val uri = Uri.fromFile(file)
        rememberTrackConfig(mediaId, config, hasSegments)

        cancelCrossfadeInternal(restoreActiveVolume = false)
        val deck = ensureActiveDeck()
        val p = deck.player
        cancelStartWatchdog()
        cancelVolumeFade()
        pcmRecoveryAttemptedForMediaId = null
        userVolume = volume

        // Keep Hardware Offload disabled for stable PCM playback.
        if (offloadPrefEnabled) {
            applyOffloadPreference(deck, enable = false, smoothFade = false)
        }

        val currentIdx = p.currentMediaItemIndex
        val nextIdx = currentIdx + 1
        val canJumpToPreloadedNext = initialPositionMs == 0L &&
            (p.playbackState == Player.STATE_READY || p.playbackState == Player.STATE_BUFFERING) &&
            p.playerError == null &&
            currentIdx >= 0 &&
            nextIdx < p.mediaItemCount &&
            p.getMediaItemAt(nextIdx).mediaId == mediaId &&
            p.getMediaItemAt(nextIdx).localConfiguration?.uri == uri

        deck.processor.resetPhase()
        syncFszProducerForDeck(deck, mediaId, path, initialPositionMs, config)
        applySpatialAndSpeedFor(deck, config)
        p.repeatMode = if (looping) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
        p.volume = volume

        if (canJumpToPreloadedNext) {
            p.seekTo(nextIdx, 0L)
            if (nextIdx > 0) {
                p.removeMediaItems(0, nextIdx)
            }
            if (p.mediaItemCount > 1) {
                p.removeMediaItems(1, p.mediaItemCount)
            }
        } else {
            val mediaItem = MediaItem.Builder()
                .setMediaId(mediaId)
                .setUri(uri)
                .build()
            p.setMediaItem(mediaItem, initialPositionMs)
            p.prepare()
        }

        activeMediaId = mediaId
        activeTrackPath = path

        if (!paused) {
            p.playWhenReady = true
            p.play()
            armStartWatchdog(deck, mediaId, initialPositionMs)
        } else {
            p.playWhenReady = false
            p.pause()
        }

        result.success(
            mapOf(
                "stateVersion" to nextStateVersion(),
                "positionMs" to initialPositionMs,
                "durationMs" to safeDurationMs(p),
                "isPlaying" to p.isPlaying,
                "playWhenReady" to p.playWhenReady,
                "playbackState" to p.playbackState,
                "hasMediaItem" to (p.mediaItemCount > 0),
                "playbackSpeed" to p.playbackParameters.speed.toDouble(),
            ),
        )
    }

    private fun handlePause(result: MethodChannel.Result) {
        cancelStartWatchdog()
        cancelCrossfadeInternal(restoreActiveVolume = true)
        val p = activeDeck?.player
        if (p != null) {
            p.playWhenReady = false
            p.pause()
        }
        result.success(playbackSnapshot(p, forceNotPlaying = true))
    }

    private fun handleResume(call: MethodCall, result: MethodChannel.Result) {
        val deck = activeDeck
        val p = deck?.player
        if (deck != null && p != null && p.mediaItemCount > 0) {
            val looping = call.argument<Boolean>("looping") ?: false
            p.repeatMode = if (looping) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
            if (offloadPrefEnabled) {
                applyOffloadPreference(deck, enable = false, smoothFade = false)
            }
            if (p.playbackState == Player.STATE_ENDED) {
                p.seekTo(0L)
            } else if (p.playbackState == Player.STATE_IDLE) {
                p.prepare()
            }
            p.volume = userVolume
            p.playWhenReady = true
            p.play()
            armStartWatchdog(deck, activeMediaId, p.currentPosition.coerceAtLeast(0L))
            result.success(playbackSnapshot(p))
            return
        }
        cancelStartWatchdog()
        result.success(playbackSnapshot(p, forceNotPlaying = true))
    }

    private fun handleStop(result: MethodChannel.Result) {
        FszTrackAnalyzer.cancelActiveScan()
        cancelStartWatchdog()
        cancelVolumeFade()
        cancelCrossfadeInternal(restoreActiveVolume = false)
        pcmRecoveryAttemptedForMediaId = null
        nextStateVersion()
        activeDeck?.let { deck ->
            deck.player.playWhenReady = false
            deck.player.stop()
            deck.player.clearMediaItems()
            deck.processor.updateConfig(SpatialConfigSnapshot.OFF)
        }
        incomingDeck?.let { standby ->
            standby.player.playWhenReady = false
            standby.player.stop()
            standby.player.clearMediaItems()
            standby.processor.updateConfig(SpatialConfigSnapshot.OFF)
        }
        activeMediaId = null
        activeTrackPath = null
        trackConfigs.clear()
        trackHasSegments.clear()
        result.success(null)
    }

    private fun handleSeek(call: MethodCall, result: MethodChannel.Result) {
        val positionMs =
            (call.argument<Number>("positionMs")?.toLong() ?: 0L).coerceAtLeast(0L)
        cancelCrossfadeInternal(restoreActiveVolume = true)
        val deck = activeDeck
        val p = deck?.player
        if (deck != null && p != null && p.mediaItemCount > 0) {
            deck.processor.setFszSeekPositionMs(positionMs)
            p.seekTo(positionMs)
            if (p.playWhenReady && !p.isPlaying) {
                armStartWatchdog(deck, activeMediaId, positionMs)
            }
        }
        result.success(
            mapOf(
                "stateVersion" to nextStateVersion(),
                "positionMs" to positionMs,
                "durationMs" to safeDurationMs(p),
                "isPlaying" to (p?.isPlaying ?: false),
                "playWhenReady" to (p?.playWhenReady ?: false),
                "playbackState" to (p?.playbackState ?: Player.STATE_IDLE),
                "hasMediaItem" to ((p?.mediaItemCount ?: 0) > 0),
                "playbackSpeed" to (p?.playbackParameters?.speed?.toDouble() ?: 1.0),
            ),
        )
    }

    private fun handleSetVolume(call: MethodCall, result: MethodChannel.Result) {
        val volume = (call.argument<Number>("volume")?.toFloat() ?: 1f).coerceIn(0f, 1f)
        userVolume = volume
        if (crossfadeSession == null) {
            cancelVolumeFade()
            activeDeck?.player?.volume = volume
        }
        result.success(null)
    }

    private fun handleSetLooping(call: MethodCall, result: MethodChannel.Result) {
        val looping = call.argument<Boolean>("looping") ?: false
        if (looping && crossfadeSession != null) {
            cancelCrossfadeInternal(restoreActiveVolume = true)
        }
        activeDeck?.player?.repeatMode = if (looping) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
        result.success(null)
    }

    private fun handleGetPosition(result: MethodChannel.Result) {
        result.success(playbackSnapshot(activeDeck?.player))
    }

    private fun handleApplySpatialConfig(call: MethodCall, result: MethodChannel.Result) {
        val configMap = call.argument<Map<*, *>>("config")
        val config = SpatialConfigSnapshot.fromChannelMap(configMap)
        activeMediaId?.let {
            val prevSegs = trackHasSegments[it] ?: false
            rememberTrackConfig(it, config, prevSegs)
        }
        val deck = activeDeck
        if (deck != null) {
            // If user turns on 8D, Live Space, Speed, or Pitch while currently in Offload,
            // exit Offload immediately with a gentle ~100ms fade so DSP runs on PCM!
            if (!config.isPlainPlayback && offloadPrefEnabled) {
                Log.i(OFFLOAD_LOG_TAG, "Exiting Hardware Offload for live DSP/Sonic toggle")
                applyOffloadPreference(deck, enable = false, smoothFade = deck.player.isPlaying)
            }
            applySpatialAndSpeedFor(deck, config)
            val curId = activeMediaId
            val curPath = activeTrackPath
            if (curId != null && !curPath.isNullOrBlank() && isFszMode(config)) {
                val curPosMs = deck.player.currentPosition.coerceAtLeast(0L)
                if (!deck.processor.hasFszStoryboardFor(curId)) {
                    syncFszProducerForDeck(deck, curId, curPath, curPosMs, config)
                } else {
                    deck.processor.setFszSeekPositionMs(curPosMs)
                }
            }
        }
        result.success(playbackSnapshot(deck?.player))
    }

    private fun handleSetNextTrack(call: MethodCall, result: MethodChannel.Result) {
        val p = activeDeck?.player
        if (p == null || p.mediaItemCount == 0) {
            result.success(null)
            return
        }
        val currentIdx = p.currentMediaItemIndex.coerceAtLeast(0)
        val nextIdx = currentIdx + 1
        val trackMap = call.argument<Map<*, *>>("track")
        if (trackMap == null) {
            if (p.mediaItemCount > nextIdx) {
                p.removeMediaItems(nextIdx, p.mediaItemCount)
            }
            result.success(null)
            return
        }

        val songId = (trackMap["songId"] as? Number)?.toLong()
        val path = trackMap["path"] as? String
        if (songId == null || path.isNullOrBlank()) {
            if (p.mediaItemCount > nextIdx) {
                p.removeMediaItems(nextIdx, p.mediaItemCount)
            }
            result.success(null)
            return
        }

        val file = File(path)
        if (!file.isFile) {
            // Do not queue a missing file into ExoPlayer; let track end naturally so
            // PlayerManager runs its unavailable-file fallback cleanly.
            if (p.mediaItemCount > nextIdx) {
                p.removeMediaItems(nextIdx, p.mediaItemCount)
            }
            result.success(null)
            return
        }

        val nextMediaId = songId.toString()
        val nextUri = Uri.fromFile(file)
        val nextConfig = SpatialConfigSnapshot.fromChannelMap(trackMap["spatialConfig"] as? Map<*, *>)
        val nextHasSegments = trackMap["hasSegments"] as? Boolean ?: false
        rememberTrackConfig(nextMediaId, nextConfig, nextHasSegments)
        if (isFszMode(nextConfig)) {
            FszTrackAnalyzer.prefetchNextTrack(nextMediaId, path)
        }

        if (p.mediaItemCount > nextIdx + 1) {
            p.removeMediaItems(nextIdx + 1, p.mediaItemCount)
        }

        if (p.mediaItemCount > nextIdx) {
            val existing = p.getMediaItemAt(nextIdx)
            if (existing.mediaId == nextMediaId && existing.localConfiguration?.uri == nextUri) {
                result.success(null)
                return
            }
            val replacement = MediaItem.Builder()
                .setMediaId(nextMediaId)
                .setUri(nextUri)
                .build()
            p.replaceMediaItem(nextIdx, replacement)
        } else {
            val nextItem = MediaItem.Builder()
                .setMediaId(nextMediaId)
                .setUri(nextUri)
                .build()
            p.addMediaItem(nextItem)
        }
        result.success(null)
    }

    private fun handleStartCrossfade(call: MethodCall, result: MethodChannel.Result) {
        val trackMap = call.argument<Map<*, *>>("track")
        if (trackMap == null) {
            result.error("invalid_args", "Missing crossfade track payload.", null)
            return
        }
        val songId = (trackMap["songId"] as? Number)?.toLong()
        val path = trackMap["path"] as? String
        if (songId == null || path.isNullOrBlank()) {
            result.error("invalid_args", "Crossfade track songId and path are required.", null)
            return
        }
        val file = File(path)
        if (!file.isFile) {
            result.error("file_not_found", "Audio file not found: $path", null)
            return
        }
        val active = activeDeck
        if (active == null || active.player.mediaItemCount == 0) {
            result.error("no_active_track", "Cannot crossfade without an active track.", null)
            return
        }

        val requestedDurationMs = (call.argument<Number>("durationMs")?.toLong() ?: 5_000L)
            .coerceIn(CROSSFADE_MIN_DURATION_MS, CROSSFADE_MAX_DURATION_MS)
        val nextConfig = SpatialConfigSnapshot.fromChannelMap(trackMap["spatialConfig"] as? Map<*, *>)
        val nextHasSegments = trackMap["hasSegments"] as? Boolean ?: false
        val nextMediaId = songId.toString()

        cancelCrossfadeInternal(restoreActiveVolume = true)
        cancelStartWatchdog()
        cancelVolumeFade()

        if (offloadPrefEnabled) {
            applyOffloadPreference(active, enable = false, smoothFade = false)
        }

        // Trim any preloaded next item on activeDeck so it cannot gapless-transition
        // into the same track while incomingDeck is fading it in.
        val activeIdx = active.player.currentMediaItemIndex.coerceAtLeast(0)
        if (active.player.mediaItemCount > activeIdx + 1) {
            active.player.removeMediaItems(activeIdx + 1, active.player.mediaItemCount)
        }

        val incoming = ensureIncomingDeck()
        rememberTrackConfig(nextMediaId, nextConfig, nextHasSegments)

        // Incoming deck always runs on PCM so its independent DSP/Sonic + volume ramp
        // never contends with Hardware Offload.
        applyOffloadPreference(incoming, enable = false, smoothFade = false)
        incoming.processor.resetPhase()
        syncFszProducerForDeck(incoming, nextMediaId, path, 0L, nextConfig)
        applySpatialAndSpeedFor(incoming, nextConfig)
        incoming.player.repeatMode = Player.REPEAT_MODE_OFF
        incoming.player.volume = 0f

        val nextItem = MediaItem.Builder()
            .setMediaId(nextMediaId)
            .setUri(Uri.fromFile(file))
            .build()
        incoming.player.setMediaItem(nextItem, 0L)
        incoming.player.prepare()
        incoming.player.playWhenReady = true

        val now = SystemClock.elapsedRealtime()
        var effectiveDurationMs = requestedDurationMs
        val activeDuration = safeDurationMs(active.player)
        val activePos = active.player.currentPosition.coerceAtLeast(0L)
        val activeSpeed = active.player.playbackParameters.speed.toDouble().coerceIn(0.5, 1.25)
        if (activeDuration > activePos) {
            val remainingWallMs = ((activeDuration - activePos) / activeSpeed).toLong()
            if (remainingWallMs > 0L) {
                effectiveDurationMs =
                    min(requestedDurationMs, remainingWallMs).coerceAtLeast(CROSSFADE_MIN_DURATION_MS)
            }
        }

        val session = CrossfadeSession(
            nextSongId = songId,
            nextMediaId = nextMediaId,
            nextPath = path,
            nextConfig = nextConfig,
            nextHasSegments = nextHasSegments,
            requestedDurationMs = requestedDurationMs,
            createdAtMs = now,
            effectiveDurationMs = effectiveDurationMs,
        )
        crossfadeSession = session

        Log.i(
            DECK_LOG_TAG,
            "Starting crossfade: active=${active.id} ($activeMediaId) -> incoming=${incoming.id} ($nextMediaId), duration=${effectiveDurationMs}ms",
        )
        mainHandler.post(crossfadeTickRunnable)
        result.success(null)
    }

    private fun handleCancelCrossfade(result: MethodChannel.Result) {
        cancelCrossfadeInternal(restoreActiveVolume = true)
        if (!crossfadeEnabledByPolicy) {
            releaseIncomingDeckIfUnused("crossfadeDisabled")
        }
        result.success(null)
    }

    private fun cancelCrossfadeInternal(restoreActiveVolume: Boolean) {
        mainHandler.removeCallbacks(crossfadeTickRunnable)
        val session = crossfadeSession ?: return
        crossfadeSession = null

        incomingDeck?.let { standby ->
            standby.player.volume = 0f
            standby.player.playWhenReady = false
            standby.player.stop()
            standby.player.clearMediaItems()
            standby.processor.updateConfig(SpatialConfigSnapshot.OFF)
        }
        if (restoreActiveVolume) {
            activeDeck?.player?.volume = userVolume
        }
        Log.i(
            DECK_LOG_TAG,
            "Crossfade cancelled (nextSongId=${session.nextSongId}, restoreActiveVolume=$restoreActiveVolume)",
        )
    }

    private fun completeCrossfade(session: CrossfadeSession) {
        mainHandler.removeCallbacks(crossfadeTickRunnable)
        if (crossfadeSession !== session) return
        crossfadeSession = null

        val outgoing = activeDeck
        val incoming = incomingDeck
        if (incoming == null) {
            outgoing?.player?.volume = userVolume
            return
        }

        incoming.player.volume = userVolume
        if (!incoming.player.isPlaying) {
            if (incoming.player.playbackState == Player.STATE_IDLE && incoming.player.mediaItemCount > 0) {
                incoming.player.prepare()
            }
            incoming.player.playWhenReady = true
            incoming.player.play()
        }
        activeDeck = incoming
        incomingDeck = outgoing
        activeMediaId = session.nextMediaId
        activeTrackPath = session.nextPath
        pcmRecoveryAttemptedForMediaId = null
        offloadPrefEnabled = false
        hardwareOffloadActive = false
        sleepingForOffload = false
        armStartWatchdog(incoming, session.nextMediaId, incoming.player.currentPosition.coerceAtLeast(0L))

        if (outgoing != null) {
            outgoing.player.volume = 0f
            outgoing.player.playWhenReady = false
            outgoing.player.stop()
            outgoing.player.clearMediaItems()
            outgoing.processor.updateConfig(SpatialConfigSnapshot.OFF)
        }

        Log.i(
            DECK_LOG_TAG,
            "Crossfade completed: swapped active=${incoming.id} (songId=${session.nextSongId}), standby=${outgoing?.id}",
        )

        emitEvent(
            mapOf(
                "type" to "crossfadeCompleted",
                "stateVersion" to nextStateVersion(),
                "songId" to session.nextSongId,
                "positionMs" to incoming.player.currentPosition.coerceAtLeast(0L),
                "durationMs" to safeDurationMs(incoming.player),
                "isPlaying" to incoming.player.isPlaying,
                "playWhenReady" to incoming.player.playWhenReady,
                "playbackState" to incoming.player.playbackState,
                "hasMediaItem" to (incoming.player.mediaItemCount > 0),
                "playbackSpeed" to incoming.player.playbackParameters.speed.toDouble(),
            ),
        )

        if (!crossfadeEnabledByPolicy) {
            releaseIncomingDeckIfUnused("crossfadeDisabled")
        } else {
            emitOffloadState()
        }
    }

    private fun handleIncomingCrossfadeError(
        session: CrossfadeSession,
        error: PlaybackException,
    ) {
        val pathMissing = !File(session.nextPath).isFile
        val fileMissing =
            error.errorCode == PlaybackException.ERROR_CODE_IO_FILE_NOT_FOUND || pathMissing
        Log.w(
            DECK_LOG_TAG,
            "Incoming deck error during crossfade (songId=${session.nextSongId}, code=${error.errorCodeName})",
            error,
        )
        cancelCrossfadeInternal(restoreActiveVolume = true)
        emitEvent(
            mapOf(
                "type" to "playbackError",
                "songId" to session.nextSongId,
                "code" to error.errorCodeName,
                "message" to formatPlaybackErrorMessage(error),
                "fileMissing" to fileMissing,
            ),
        )
    }

    private fun rememberTrackConfig(
        mediaId: String,
        config: SpatialConfigSnapshot,
        hasSegments: Boolean,
    ) {
        trackConfigs.remove(mediaId)
        trackConfigs[mediaId] = config
        trackHasSegments.remove(mediaId)
        trackHasSegments[mediaId] = hasSegments
        while (trackConfigs.size > MAX_TRACK_CONFIGS) {
            val oldest = trackConfigs.entries.firstOrNull { it.key != activeMediaId } ?: break
            trackConfigs.remove(oldest.key)
            trackHasSegments.remove(oldest.key)
        }
    }

    private fun computePlaybackParameters(config: SpatialConfigSnapshot): PlaybackParameters {
        val clampedSpeed = config.playbackSpeed.coerceIn(0.5, 1.25)
        val speed = if (abs(clampedSpeed - 1.0) < 0.005) 1.0 else clampedSpeed
        val semitoneFactor = 2.0.pow(config.pitchSemitones / 12.0)
        val rawPitch = if (config.preservePitch) {
            semitoneFactor
        } else {
            speed * semitoneFactor
        }.coerceIn(0.25, 4.0)
        val pitch = if (abs(rawPitch - 1.0) < 0.005) 1.0 else rawPitch
        return if (speed == 1.0 && pitch == 1.0) {
            PlaybackParameters.DEFAULT
        } else {
            PlaybackParameters(speed.toFloat(), pitch.toFloat())
        }
    }

    private fun applySpatialAndSpeedFor(deck: AudioDeck, config: SpatialConfigSnapshot) {
        deck.processor.updateConfig(config)
        val target = computePlaybackParameters(config)
        val current = deck.player.playbackParameters
        if (abs(current.speed - target.speed) > 0.0005f ||
            abs(current.pitch - target.pitch) > 0.0005f
        ) {
            deck.player.playbackParameters = target
        }
    }

    private fun safeDurationMs(p: ExoPlayer?): Long {
        if (p == null) return 0L
        val raw = p.duration
        return if (raw == C.TIME_UNSET || raw < 0L) 0L else raw
    }

    private fun playbackSnapshot(
        p: ExoPlayer?,
        forceNotPlaying: Boolean = false,
    ): Map<String, Any> = mapOf(
        "stateVersion" to nextStateVersion(),
        "positionMs" to (p?.currentPosition?.coerceAtLeast(0L) ?: 0L),
        "durationMs" to safeDurationMs(p),
        "isPlaying" to if (forceNotPlaying) false else (p?.isPlaying ?: false),
        "playWhenReady" to if (forceNotPlaying) false else (p?.playWhenReady ?: false),
        "playbackState" to (p?.playbackState ?: Player.STATE_IDLE),
        "hasMediaItem" to ((p?.mediaItemCount ?: 0) > 0),
        "playbackSpeed" to (p?.playbackParameters?.speed?.toDouble() ?: 1.0),
    )

    private fun emitPositionSync(p: ExoPlayer) {
        val songId = p.currentMediaItem?.mediaId?.toLongOrNull() ?: activeMediaId?.toLongOrNull()
        emitEvent(
            mapOf(
                "type" to "positionSync",
                "stateVersion" to nextStateVersion(),
                "songId" to songId,
                "positionMs" to p.currentPosition.coerceAtLeast(0L),
                "durationMs" to safeDurationMs(p),
                "isPlaying" to p.isPlaying,
                "playWhenReady" to p.playWhenReady,
                "playbackState" to p.playbackState,
                "hasMediaItem" to (p.mediaItemCount > 0),
                "playbackSpeed" to p.playbackParameters.speed.toDouble(),
            ),
        )
    }

    private fun emitEvent(payload: Map<String, Any?>) {
        val sink = eventSink ?: return
        if (Looper.myLooper() == Looper.getMainLooper()) {
            sink.success(payload)
        } else {
            mainHandler.post { eventSink?.success(payload) }
        }
    }

    private fun createOffloadListener(deck: AudioDeck): ExoPlayer.AudioOffloadListener =
        object : ExoPlayer.AudioOffloadListener {
            override fun onOffloadedPlayback(isOffloadedPlayback: Boolean) {
                if (deck !== activeDeck) return
                hardwareOffloadActive = isOffloadedPlayback
                if (!isOffloadedPlayback) {
                    sleepingForOffload = false
                }
                Log.i(
                    OFFLOAD_LOG_TAG,
                    "onOffloadedPlayback=$isOffloadedPlayback deck=${deck.id} prefEnabled=$offloadPrefEnabled reason=$offloadPolicyReason",
                )
                emitOffloadState()
            }

            override fun onSleepingForOffloadChanged(isSleepingForOffload: Boolean) {
                if (deck !== activeDeck) return
                sleepingForOffload = isSleepingForOffload
                Log.i(OFFLOAD_LOG_TAG, "onSleepingForOffloadChanged=$isSleepingForOffload deck=${deck.id}")
                emitOffloadState()
                if (!isSleepingForOffload && crossfadeSession == null) {
                    if (deck.player.mediaItemCount > 0) emitPositionSync(deck.player)
                }
            }
        }

    private fun createPlayerListener(deck: AudioDeck): Player.Listener = object : Player.Listener {
        override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
            if (deck !== activeDeck) return
            if (crossfadeSession != null) return
            val p = deck.player
            val mediaId = mediaItem?.mediaId ?: return
            val songId = mediaId.toLongOrNull()

            when (reason) {
                Player.MEDIA_ITEM_TRANSITION_REASON_AUTO -> {
                    val config = trackConfigs[mediaId] ?: SpatialConfigSnapshot.OFF
                    pcmRecoveryAttemptedForMediaId = null

                    if (offloadPrefEnabled) {
                        applyOffloadPreference(deck, enable = false, smoothFade = false)
                    }

                    // Apply preloaded song's 8D/LiveSpace DSP and Sonic speed/pitch synchronously (0ms).
                    deck.processor.resetPhase()
                    val nextTrackPath = mediaItem.localConfiguration?.uri?.path
                    syncFszProducerForDeck(deck, mediaId, nextTrackPath, 0L, config)
                    applySpatialAndSpeedFor(deck, config)
                    activeMediaId = mediaId
                    activeTrackPath = nextTrackPath

                    val currentIdx = p.currentMediaItemIndex
                    if (currentIdx > 0) {
                        p.removeMediaItems(0, currentIdx)
                    }
                    if (p.playWhenReady) {
                        armStartWatchdog(deck, mediaId, p.currentPosition.coerceAtLeast(0L))
                    }
                    if (songId != null) {
                        emitEvent(
                            mapOf(
                                "type" to "gaplessTransition",
                                "stateVersion" to nextStateVersion(),
                                "songId" to songId,
                                "positionMs" to p.currentPosition.coerceAtLeast(0L),
                                "durationMs" to safeDurationMs(p),
                                "isPlaying" to p.isPlaying,
                                "playWhenReady" to p.playWhenReady,
                                "playbackState" to p.playbackState,
                                "hasMediaItem" to (p.mediaItemCount > 0),
                                "playbackSpeed" to p.playbackParameters.speed.toDouble(),
                            ),
                        )
                    }
                }
                Player.MEDIA_ITEM_TRANSITION_REASON_REPEAT -> {
                    deck.processor.setFszSeekPositionMs(0L)
                    emitEvent(
                        mapOf(
                            "type" to "trackLooped",
                            "stateVersion" to nextStateVersion(),
                            "songId" to songId,
                            "positionMs" to p.currentPosition.coerceAtLeast(0L),
                            "isPlaying" to p.isPlaying,
                            "playWhenReady" to p.playWhenReady,
                            "playbackState" to p.playbackState,
                            "hasMediaItem" to (p.mediaItemCount > 0),
                            "playbackSpeed" to p.playbackParameters.speed.toDouble(),
                        ),
                    )
                }
                else -> {
                    // Explicit seek / setMediaItem from Dart; no auto-transition event needed.
                }
            }
        }

        override fun onPlaybackStateChanged(playbackState: Int) {
            val session = crossfadeSession
            if (deck === incomingDeck) {
                if (session == null) return
                when (playbackState) {
                    Player.STATE_READY -> {
                        if (session.rampStartMs < 0L) {
                            mainHandler.removeCallbacks(crossfadeTickRunnable)
                            mainHandler.post(crossfadeTickRunnable)
                        }
                    }
                    Player.STATE_ENDED -> {
                        // Incoming track was shorter than the crossfade window: promote cleanly.
                        completeCrossfade(session)
                    }
                    else -> Unit
                }
                return
            }

            if (deck !== activeDeck) return
            val p = deck.player
            if (session != null) {
                if (playbackState == Player.STATE_ENDED) {
                    session.activeEndedEarly = true
                    p.volume = 0f
                    val now = SystemClock.elapsedRealtime()
                    if (session.rampStartMs >= 0L) {
                        val elapsed = (now - session.rampStartMs).coerceAtLeast(0L)
                        val remaining = session.effectiveDurationMs - elapsed
                        if (remaining > CROSSFADE_ACTIVE_ENDED_CAP_MS) {
                            session.effectiveDurationMs = elapsed + CROSSFADE_ACTIVE_ENDED_CAP_MS
                        }
                    }
                }
                return
            }

            when (playbackState) {
                Player.STATE_ENDED -> {
                    cancelStartWatchdog()
                    val songId = p.currentMediaItem?.mediaId?.toLongOrNull()
                        ?: activeMediaId?.toLongOrNull()
                    emitEvent(
                        mapOf(
                            "type" to "trackEnded",
                            "songId" to songId,
                        ),
                    )
                }
                Player.STATE_BUFFERING -> emitPositionSync(p)
                Player.STATE_READY -> emitPositionSync(p)
                Player.STATE_IDLE -> {
                    if (p.mediaItemCount == 0 || !p.playWhenReady) {
                        cancelStartWatchdog()
                        emitPositionSync(p)
                    }
                }
                else -> Unit
            }
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            if (deck === incomingDeck) {
                val session = crossfadeSession
                if (session != null && isPlaying && session.rampStartMs < 0L) {
                    mainHandler.removeCallbacks(crossfadeTickRunnable)
                    mainHandler.post(crossfadeTickRunnable)
                }
                return
            }
            if (deck !== activeDeck || crossfadeSession != null) return
            if (isPlaying && deck.player.currentPosition > startWatchdogAnchorPosMs + 30L) {
                cancelStartWatchdog()
            }
            emitPositionSync(deck.player)
        }

        override fun onPositionDiscontinuity(
            oldPosition: Player.PositionInfo,
            newPosition: Player.PositionInfo,
            reason: Int,
        ) {
            if (deck !== activeDeck || crossfadeSession != null) return
            when (reason) {
                Player.DISCONTINUITY_REASON_SEEK,
                Player.DISCONTINUITY_REASON_SEEK_ADJUSTMENT,
                Player.DISCONTINUITY_REASON_INTERNAL,
                Player.DISCONTINUITY_REASON_SKIP,
                -> emitPositionSync(deck.player)
                else -> Unit
            }
        }

        override fun onPlayerError(error: PlaybackException) {
            val session = crossfadeSession
            if (deck === incomingDeck) {
                if (session != null) {
                    handleIncomingCrossfadeError(session, error)
                }
                return
            }
            if (deck !== activeDeck) return
            cancelStartWatchdog()

            if (session != null) {
                val incoming = incomingDeck
                if (incoming != null &&
                    (incoming.player.playbackState == Player.STATE_READY || incoming.player.isPlaying)
                ) {
                    Log.w(
                        DECK_LOG_TAG,
                        "Active deck error mid-crossfade (${error.errorCodeName}); promoting ready incoming deck",
                        error,
                    )
                    completeCrossfade(session)
                    return
                }
                cancelCrossfadeInternal(restoreActiveVolume = false)
            }

            val p = deck.player
            val songId = p.currentMediaItem?.mediaId?.toLongOrNull()
                ?: activeMediaId?.toLongOrNull()
            val path = activeTrackPath
            val pathMissing = path?.let { !File(it).isFile } ?: false
            val fileMissing =
                error.errorCode == PlaybackException.ERROR_CODE_IO_FILE_NOT_FOUND || pathMissing

            val detailedMessage = formatPlaybackErrorMessage(error)
            Log.e(
                MEDIA3_LOG_TAG,
                "Player error for mediaId=$activeMediaId: $detailedMessage",
                error,
            )

            // Automatic one-shot clean PCM rebuild if AudioTrack or unexpected runtime state fails mid-playback.
            val isRecoverableError =
                error.errorCode == PlaybackException.ERROR_CODE_AUDIO_TRACK_INIT_FAILED ||
                    error.errorCode == PlaybackException.ERROR_CODE_AUDIO_TRACK_WRITE_FAILED ||
                    error.errorCode == PlaybackException.ERROR_CODE_AUDIO_TRACK_OFFLOAD_WRITE_FAILED ||
                    error.errorCode == PlaybackException.ERROR_CODE_AUDIO_TRACK_OFFLOAD_INIT_FAILED ||
                    error.errorCode == PlaybackException.ERROR_CODE_UNSPECIFIED ||
                    error.errorCode == PlaybackException.ERROR_CODE_FAILED_RUNTIME_CHECK
            val mediaId = activeMediaId
            if ((offloadPrefEnabled || isRecoverableError) &&
                !fileMissing &&
                mediaId != null &&
                !path.isNullOrBlank() &&
                File(path).isFile &&
                pcmRecoveryAttemptedForMediaId != mediaId
            ) {
                pcmRecoveryAttemptedForMediaId = mediaId
                val resumePos = p.currentPosition.coerceAtLeast(0L)
                val shouldPlay = p.playWhenReady
                Log.w(
                    MEDIA3_LOG_TAG,
                    "Recovering from $detailedMessage via clean PCM rebuild at ${resumePos}ms (mediaId=$mediaId)",
                )
                if (offloadPrefEnabled) {
                    applyOffloadPreference(deck, enable = false, smoothFade = false)
                }
                val rebuildItem = MediaItem.Builder()
                    .setMediaId(mediaId)
                    .setUri(Uri.fromFile(File(path)))
                    .build()
                deck.processor.resetPhase()
                p.stop()
                p.setMediaItem(rebuildItem, resumePos)
                p.prepare()
                if (shouldPlay) {
                    p.volume = userVolume
                    p.playWhenReady = true
                    p.play()
                    armStartWatchdog(deck, mediaId, resumePos)
                }
                emitPositionSync(p)
                return
            }

            emitPositionSync(p)
            emitEvent(
                mapOf(
                    "type" to "playbackError",
                    "songId" to songId,
                    "code" to error.errorCodeName,
                    "message" to detailedMessage,
                    "fileMissing" to fileMissing,
                ),
            )
        }
    }

    private fun formatPlaybackErrorMessage(error: PlaybackException): String {
        val base = error.message?.takeIf { it.isNotBlank() } ?: error.errorCodeName
        val root = generateSequence(error.cause) { it.cause }.lastOrNull()
        if (root == null) return "$base [${error.errorCodeName}]"
        val rootName = root.javaClass.simpleName.ifBlank { root.javaClass.name }
        val rootMsg = root.message?.takeIf { it.isNotBlank() }
        val detail = if (rootMsg != null) "$rootName: $rootMsg" else rootName
        return "$base ($detail) [${error.errorCodeName}]"
    }
}
