package com.example.eight_d_pulse_player

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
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
import kotlin.math.abs
import kotlin.math.pow

/**
 * Application-scoped singleton owning the Media3 ExoPlayer + [SpatialAudioProcessor]
 * pipeline and Smart Offload controller for NamsApp Lab.
 *
 * Intentionally decoupled from MainActivity.onDestroy() because AudioServiceActivity
 * keeps the shared FlutterEngine alive in the background and may re-attach activities.
 */
@OptIn(UnstableApi::class)
object NativeAudioEngine : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private const val METHOD_CHANNEL_NAME = "com.example.eight_d_pulse_player/media3_audio"
    private const val EVENT_CHANNEL_NAME = "com.example.eight_d_pulse_player/media3_audio_events"
    private const val OFFLOAD_LOG_TAG = "NamsApp.Offload"
    private const val MAX_TRACK_CONFIGS = 12
    private const val OFFLOAD_STABILITY_DELAY_MS = 5_000L
    private const val OFFLOAD_EXIT_FADE_STEPS = 5
    private const val OFFLOAD_EXIT_FADE_STEP_MS = 20L

    private val mainHandler = Handler(Looper.getMainLooper())
    private var appContext: Context? = null
    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null
    private var player: ExoPlayer? = null
    private var spatialProcessor: SpatialAudioProcessor? = null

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

    private val pendingOffloadRunnable = Runnable {
        val p = player ?: return@Runnable
        val activeConfig = activeMediaId?.let { trackConfigs[it] } ?: SpatialConfigSnapshot.OFF
        val hasSegs = activeMediaId?.let { trackHasSegments[it] } ?: false
        if (offloadPolicyAllowed && !uiActive && activeConfig.isPlainPlayback && !hasSegs && !offloadPrefEnabled) {
            Log.i(OFFLOAD_LOG_TAG, "Activating Hardware Offload after stability delay")
            applyOffloadPreference(p, enable = true, smoothFade = p.isPlaying)
        }
    }

    fun attach(context: Context, messenger: BinaryMessenger) {
        appContext = context.applicationContext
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
        val p = player
        if (p != null && p.mediaItemCount > 0) {
            emitPositionSync(p)
        }
        emitOffloadState(force = true)
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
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
                    ensurePlayer()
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
                "startCrossfade" -> result.error(
                    "not_implemented",
                    "Native crossfade is implemented in Stage 4.",
                    null,
                )
                "cancelCrossfade" -> result.success(null)
                "setUiActive" -> handleSetUiActive(call, result)
                "setOffloadPolicy" -> handleSetOffloadPolicy(call, result)
                "releaseResources", "dispose" -> {
                    releasePlayer()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error(
                "media3_error",
                error.message ?: error.javaClass.simpleName,
                null,
            )
        }
    }

    private fun ensurePlayer(): ExoPlayer {
        player?.let { return it }
        val ctx = appContext
            ?: throw IllegalStateException("NativeAudioEngine is not attached to an Android Context.")
        val processor = SpatialAudioProcessor()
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
            // WAKE_MODE_LOCAL automatically releases the WakeLock when sleepingForOffload == true.
            .setWakeMode(C.WAKE_MODE_LOCAL)
            .build()
        built.addListener(playerListener)
        built.addAudioOffloadListener(audioOffloadListener)
        spatialProcessor = processor
        player = built
        offloadPrefEnabled = false
        hardwareOffloadActive = false
        sleepingForOffload = false
        return built
    }

    private fun releasePlayer() {
        cancelPendingOffload()
        cancelVolumeFade()
        val current = player
        player = null
        spatialProcessor = null
        activeMediaId = null
        activeTrackPath = null
        trackConfigs.clear()
        trackHasSegments.clear()
        offloadPrefEnabled = false
        hardwareOffloadActive = false
        sleepingForOffload = false
        if (current != null) {
            current.removeListener(playerListener)
            current.removeAudioOffloadListener(audioOffloadListener)
            current.playWhenReady = false
            current.stop()
            current.release()
        }
        emitOffloadState()
    }

    private fun handleSetUiActive(call: MethodCall, result: MethodChannel.Result) {
        val active = call.argument<Boolean>("active") ?: true
        uiActive = active
        if (active) {
            cancelPendingOffload()
            val p = player
            if (p != null && p.mediaItemCount > 0) {
                emitPositionSync(p)
            }
        }
        result.success(null)
    }

    private fun handleSetOffloadPolicy(call: MethodCall, result: MethodChannel.Result) {
        val activeUi = call.argument<Boolean>("uiActive") ?: uiActive
        val allowOffload = call.argument<Boolean>("allowOffload") ?: false
        val reason = call.argument<String>("reason") ?: if (allowOffload) "eligible" else "disabled"

        uiActive = activeUi
        offloadPolicyAllowed = allowOffload
        offloadPolicyReason = reason
        cancelPendingOffload()

        val p = player
        if (allowOffload) {
            if (!offloadPrefEnabled && p != null) {
                if (!p.isPlaying) {
                    // Safe to enable immediately while paused/idle with 0ms glitch.
                    applyOffloadPreference(p, enable = true, smoothFade = false)
                } else {
                    // Wait for next track boundary (0ms glitch) or 12s steady pocket playback.
                    mainHandler.postDelayed(pendingOffloadRunnable, OFFLOAD_STABILITY_DELAY_MS)
                }
            }
        } else {
            // Lazy exit on screen wake (reason == "uiActive"): stay in Hardware Offload
            // while user merely checks the song title or skips plain tracks.
            // Exit immediately with a smooth ~100ms fade when DSP/speed/pitch/crossfade/segments activate.
            val requiresImmediatePcm = reason != "uiActive"
            if (requiresImmediatePcm && offloadPrefEnabled && p != null) {
                Log.i(OFFLOAD_LOG_TAG, "Exiting Hardware Offload immediately (reason=$reason)")
                applyOffloadPreference(p, enable = false, smoothFade = p.isPlaying)
            }
        }

        emitOffloadState()
        result.success(null)
    }

    private fun applyOffloadPreference(
        p: ExoPlayer,
        enable: Boolean,
        smoothFade: Boolean,
    ) {
        if (offloadPrefEnabled == enable) {
            emitOffloadState()
            return
        }
        offloadPrefEnabled = enable
        if (!enable) {
            hardwareOffloadActive = false
            sleepingForOffload = false
        }

        val mode = if (enable) {
            TrackSelectionParameters.AudioOffloadPreferences.AUDIO_OFFLOAD_MODE_ENABLED
        } else {
            TrackSelectionParameters.AudioOffloadPreferences.AUDIO_OFFLOAD_MODE_DISABLED
        }
        val prefs = TrackSelectionParameters.AudioOffloadPreferences.Builder()
            .setAudioOffloadMode(mode)
            .setIsGaplessSupportRequired(false)
            .setIsSpeedChangeSupportRequired(false)
            .build()

        Log.i(
            OFFLOAD_LOG_TAG,
            "setAudioOffloadMode(enable=$enable, smoothFade=$smoothFade, reason=$offloadPolicyReason)",
        )

        if (smoothFade && p.isPlaying) {
            cancelVolumeFade()
            p.volume = (userVolume * 0.15f).coerceIn(0f, 1f)
        }

        p.trackSelectionParameters = p.trackSelectionParameters
            .buildUpon()
            .setAudioOffloadPreferences(prefs)
            .build()

        if (smoothFade && p.isPlaying) {
            startVolumeFadeIn(p, startFraction = 0.15f)
        }
        emitOffloadState()
    }

    private fun startVolumeFadeIn(p: ExoPlayer, startFraction: Float) {
        cancelVolumeFade()
        var step = 0
        val task = object : Runnable {
            override fun run() {
                if (player !== p) return
                step++
                val frac = startFraction + (1f - startFraction) * (step.toFloat() / OFFLOAD_EXIT_FADE_STEPS)
                p.volume = (userVolume * frac.coerceIn(0f, 1f)).coerceIn(0f, 1f)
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

    private fun cancelPendingOffload() {
        mainHandler.removeCallbacks(pendingOffloadRunnable)
    }

    private fun currentOffloadReason(): String {
        val base = when {
            hardwareOffloadActive && sleepingForOffload -> "offload_sleeping"
            hardwareOffloadActive -> "offload_active"
            offloadPrefEnabled -> "offload_pcm_fallback"
            offloadPolicyAllowed -> "offload_pending"
            else -> offloadPolicyReason
        }
        val dspTag = if (NativeSpatialDsp.isAvailable) "C++ DSP" else "KT DSP"
        return "$base · $dspTag"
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

        val p = ensurePlayer()
        cancelPendingOffload()
        cancelVolumeFade()
        userVolume = volume

        // Align offload mode cleanly BEFORE starting the track (0ms mid-song glitch).
        if (!config.isPlainPlayback || hasSegments) {
            if (offloadPrefEnabled) {
                applyOffloadPreference(p, enable = false, smoothFade = false)
            }
        } else if (offloadPolicyAllowed && !offloadPrefEnabled) {
            applyOffloadPreference(p, enable = true, smoothFade = false)
        }

        val currentIdx = p.currentMediaItemIndex
        val nextIdx = currentIdx + 1
        val canJumpToPreloadedNext = initialPositionMs == 0L &&
            p.playbackState != Player.STATE_IDLE &&
            p.playerError == null &&
            currentIdx >= 0 &&
            nextIdx < p.mediaItemCount &&
            p.getMediaItemAt(nextIdx).mediaId == mediaId &&
            p.getMediaItemAt(nextIdx).localConfiguration?.uri == uri

        spatialProcessor?.resetPhase()
        applySpatialAndSpeedFor(p, config)
        p.repeatMode = if (looping) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
        p.volume = volume

        if (canJumpToPreloadedNext) {
            p.seekTo(nextIdx, 0L)
            p.playWhenReady = !paused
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
            p.playWhenReady = !paused
        }

        activeMediaId = mediaId
        activeTrackPath = path

        result.success(
            mapOf(
                "positionMs" to initialPositionMs,
                "durationMs" to safeDurationMs(p),
                "isPlaying" to p.isPlaying,
                "playbackSpeed" to p.playbackParameters.speed.toDouble(),
            ),
        )
    }

    private fun handlePause(result: MethodChannel.Result) {
        cancelPendingOffload()
        val p = player
        if (p != null) {
            p.playWhenReady = false
            p.pause()
        }
        result.success(playbackSnapshot(p, forceNotPlaying = true))
    }

    private fun handleResume(call: MethodCall, result: MethodChannel.Result) {
        val p = player
        if (p != null) {
            val looping = call.argument<Boolean>("looping") ?: false
            p.repeatMode = if (looping) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
            val activeConfig = activeMediaId?.let { trackConfigs[it] } ?: SpatialConfigSnapshot.OFF
            val hasSegs = activeMediaId?.let { trackHasSegments[it] } ?: false
            if (offloadPolicyAllowed && !uiActive && activeConfig.isPlainPlayback && !hasSegs && !offloadPrefEnabled) {
                applyOffloadPreference(p, enable = true, smoothFade = false)
            }
            if (p.playbackState == Player.STATE_ENDED) {
                p.seekTo(0L)
            } else if (p.playbackState == Player.STATE_IDLE && p.mediaItemCount > 0) {
                p.prepare()
            }
            p.playWhenReady = true
            p.play()
        }
        result.success(playbackSnapshot(p))
    }

    private fun handleStop(result: MethodChannel.Result) {
        cancelPendingOffload()
        cancelVolumeFade()
        val p = player
        if (p != null) {
            p.playWhenReady = false
            p.stop()
            p.clearMediaItems()
        }
        spatialProcessor?.updateConfig(SpatialConfigSnapshot.OFF)
        activeMediaId = null
        activeTrackPath = null
        trackConfigs.clear()
        trackHasSegments.clear()
        result.success(null)
    }

    private fun handleSeek(call: MethodCall, result: MethodChannel.Result) {
        val positionMs =
            (call.argument<Number>("positionMs")?.toLong() ?: 0L).coerceAtLeast(0L)
        val p = player
        if (p != null && p.mediaItemCount > 0) {
            p.seekTo(positionMs)
        }
        result.success(
            mapOf(
                "positionMs" to positionMs,
                "durationMs" to safeDurationMs(p),
                "isPlaying" to (p?.isPlaying ?: false),
                "playbackSpeed" to (p?.playbackParameters?.speed?.toDouble() ?: 1.0),
            ),
        )
    }

    private fun handleSetVolume(call: MethodCall, result: MethodChannel.Result) {
        val volume = (call.argument<Number>("volume")?.toFloat() ?: 1f).coerceIn(0f, 1f)
        userVolume = volume
        cancelVolumeFade()
        player?.volume = volume
        result.success(null)
    }

    private fun handleSetLooping(call: MethodCall, result: MethodChannel.Result) {
        val looping = call.argument<Boolean>("looping") ?: false
        player?.repeatMode = if (looping) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
        result.success(null)
    }

    private fun handleGetPosition(result: MethodChannel.Result) {
        result.success(playbackSnapshot(player))
    }

    private fun handleApplySpatialConfig(call: MethodCall, result: MethodChannel.Result) {
        val configMap = call.argument<Map<*, *>>("config")
        val config = SpatialConfigSnapshot.fromChannelMap(configMap)
        activeMediaId?.let {
            val prevSegs = trackHasSegments[it] ?: false
            rememberTrackConfig(it, config, prevSegs)
        }
        val p = player
        if (p != null) {
            // If user turns on 8D, Live Space, Speed, or Pitch while currently in Offload,
            // exit Offload immediately with a gentle ~100ms fade so DSP runs on PCM!
            if (!config.isPlainPlayback) {
                cancelPendingOffload()
                if (offloadPrefEnabled) {
                    Log.i(OFFLOAD_LOG_TAG, "Exiting Hardware Offload for live DSP/Sonic toggle")
                    applyOffloadPreference(p, enable = false, smoothFade = p.isPlaying)
                }
            }
            applySpatialAndSpeedFor(p, config)
        } else {
            spatialProcessor?.updateConfig(config)
        }
        result.success(playbackSnapshot(p))
    }

    private fun handleSetNextTrack(call: MethodCall, result: MethodChannel.Result) {
        val p = player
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

    private fun applySpatialAndSpeedFor(p: ExoPlayer, config: SpatialConfigSnapshot) {
        spatialProcessor?.updateConfig(config)
        val target = computePlaybackParameters(config)
        val current = p.playbackParameters
        if (abs(current.speed - target.speed) > 0.0005f ||
            abs(current.pitch - target.pitch) > 0.0005f
        ) {
            p.playbackParameters = target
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
        "positionMs" to (p?.currentPosition?.coerceAtLeast(0L) ?: 0L),
        "durationMs" to safeDurationMs(p),
        "isPlaying" to if (forceNotPlaying) false else (p?.isPlaying ?: false),
        "playbackSpeed" to (p?.playbackParameters?.speed?.toDouble() ?: 1.0),
    )

    private fun emitPositionSync(p: ExoPlayer) {
        val songId = p.currentMediaItem?.mediaId?.toLongOrNull() ?: activeMediaId?.toLongOrNull()
        emitEvent(
            mapOf(
                "type" to "positionSync",
                "songId" to songId,
                "positionMs" to p.currentPosition.coerceAtLeast(0L),
                "durationMs" to safeDurationMs(p),
                "isPlaying" to p.isPlaying,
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

    private val audioOffloadListener = object : ExoPlayer.AudioOffloadListener {
        override fun onOffloadedPlayback(isOffloadedPlayback: Boolean) {
            hardwareOffloadActive = isOffloadedPlayback
            if (!isOffloadedPlayback) {
                sleepingForOffload = false
            }
            Log.i(
                OFFLOAD_LOG_TAG,
                "onOffloadedPlayback=$isOffloadedPlayback prefEnabled=$offloadPrefEnabled reason=$offloadPolicyReason",
            )
            emitOffloadState()
        }

        override fun onSleepingForOffloadChanged(isSleepingForOffload: Boolean) {
            sleepingForOffload = isSleepingForOffload
            Log.i(OFFLOAD_LOG_TAG, "onSleepingForOffloadChanged=$isSleepingForOffload")
            emitOffloadState()
            if (!isSleepingForOffload) {
                player?.let { if (it.mediaItemCount > 0) emitPositionSync(it) }
            }
        }
    }

    private val playerListener = object : Player.Listener {
        override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
            val p = player ?: return
            val mediaId = mediaItem?.mediaId ?: return
            val songId = mediaId.toLongOrNull()

            when (reason) {
                Player.MEDIA_ITEM_TRANSITION_REASON_AUTO -> {
                    val config = trackConfigs[mediaId] ?: SpatialConfigSnapshot.OFF
                    val hasSegments = trackHasSegments[mediaId] ?: false
                    cancelPendingOffload()

                    // Seamless track-boundary Smart Offload transition (0ms mid-song glitch).
                    if (!config.isPlainPlayback || hasSegments) {
                        if (offloadPrefEnabled) {
                            applyOffloadPreference(p, enable = false, smoothFade = false)
                        }
                    } else if (offloadPolicyAllowed && !uiActive && !offloadPrefEnabled) {
                        applyOffloadPreference(p, enable = true, smoothFade = false)
                    }

                    // Apply preloaded song's 8D/LiveSpace DSP and Sonic speed/pitch synchronously (0ms).
                    spatialProcessor?.resetPhase()
                    applySpatialAndSpeedFor(p, config)
                    activeMediaId = mediaId
                    activeTrackPath = mediaItem.localConfiguration?.uri?.path

                    val currentIdx = p.currentMediaItemIndex
                    if (currentIdx > 0) {
                        p.removeMediaItems(0, currentIdx)
                    }
                    if (songId != null) {
                        emitEvent(
                            mapOf(
                                "type" to "gaplessTransition",
                                "songId" to songId,
                                "positionMs" to p.currentPosition.coerceAtLeast(0L),
                                "durationMs" to safeDurationMs(p),
                                "isPlaying" to p.isPlaying,
                                "playbackSpeed" to p.playbackParameters.speed.toDouble(),
                            ),
                        )
                    }
                }
                Player.MEDIA_ITEM_TRANSITION_REASON_REPEAT -> {
                    emitEvent(
                        mapOf(
                            "type" to "trackLooped",
                            "songId" to songId,
                            "positionMs" to p.currentPosition.coerceAtLeast(0L),
                            "isPlaying" to p.isPlaying,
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
            val p = player ?: return
            when (playbackState) {
                Player.STATE_ENDED -> {
                    val songId = p.currentMediaItem?.mediaId?.toLongOrNull()
                        ?: activeMediaId?.toLongOrNull()
                    emitEvent(
                        mapOf(
                            "type" to "trackEnded",
                            "songId" to songId,
                        ),
                    )
                }
                Player.STATE_READY -> emitPositionSync(p)
                else -> Unit
            }
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            val p = player ?: return
            emitPositionSync(p)
        }

        override fun onPositionDiscontinuity(
            oldPosition: Player.PositionInfo,
            newPosition: Player.PositionInfo,
            reason: Int,
        ) {
            val p = player ?: return
            if (reason == Player.DISCONTINUITY_REASON_SEEK) {
                emitPositionSync(p)
            }
        }

        override fun onPlayerError(error: PlaybackException) {
            val p = player
            val songId = p?.currentMediaItem?.mediaId?.toLongOrNull()
                ?: activeMediaId?.toLongOrNull()
            val pathMissing = activeTrackPath?.let { !File(it).isFile } ?: false
            val fileMissing =
                error.errorCode == PlaybackException.ERROR_CODE_IO_FILE_NOT_FOUND || pathMissing
            emitEvent(
                mapOf(
                    "type" to "playbackError",
                    "songId" to songId,
                    "code" to error.errorCodeName,
                    "message" to (error.message ?: error.errorCodeName),
                    "fileMissing" to fileMissing,
                ),
            )
        }
    }
}
