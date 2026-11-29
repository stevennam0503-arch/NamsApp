package com.namsapp.lab.ui.ocean

import android.content.Context
import android.graphics.Matrix
import android.graphics.Outline
import android.graphics.Rect
import android.graphics.SurfaceTexture
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.TextureView
import android.view.View
import android.view.ViewOutlineProvider
import android.widget.FrameLayout
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * Lightweight live status snapshot for the two looping ocean MP4 surfaces
 * (`ocean_wave.mp4` and `ocean_eye_demo.mp4`), displayed in Settings / Offload Diagnostics.
 */
object OceanVideoDiagnostics {
    @Volatile
    var waveStatus: String = "idle"
        private set

    @Volatile
    var eyeStatus: String = "idle"
        private set

    internal fun update(key: String, status: String) {
        when (key) {
            "wave" -> waveStatus = status
            "eye" -> eyeStatus = status
        }
    }
}

/**
 * Dual-mode native Android looping muted ocean MP4 host (`ocean_eye_demo.mp4` & `ocean_wave.mp4`):
 *
 * - **HWC `SurfaceView` path (`[HWC]`)**: Used for rectangular Ocean Eye on Android 8–17 and for
 *   rounded Hero Wave on Android 13+ (API 33+, where SurfaceFlinger clips `clipToOutline = true`).
 *   Hardware MediaCodec outputs YUV straight into the Display Controller HWC overlay plane (0 GPU
 *   YUV->RGB blit) and hints `Surface.setFrameRate(24f, ONLY_IF_SEAMLESS)` so LTPO OLED screens
 *   can drop from 120Hz down to 24/48/60Hz.
 * - **Compat `TextureView` path (`[TEX]`)**: Automatic fallback only on Android 8–12 (API 26–32)
 *   when `cornerRadiusDp > 0f`, preserving crisp `23dp` rounded corners where pre-API-33
 *   `SurfaceView` ignores `clipToOutline`.
 *
 * Samsung OneUI & Compose Transition Guardrails:
 * 1. When `!shouldRetain` (route leaving or backgrounded), the child `SurfaceView` immediately
 *    switches to `View.GONE` and detaches from ExoPlayer so no HWC transparent hole ever flashes
 *    during Compose `AnimatedContent` slide/fade transitions.
 * 2. `ExoPlayer` is configured with `TRACK_TYPE_AUDIO` disabled (never touches AudioFocus/Offload)
 *    and `VIDEO_CHANGE_FRAME_RATE_STRATEGY_ONLY_IF_SEAMLESS` (never triggers black display modesets).
 * 3. Center-crop on `SurfaceView` is performed deterministically via child layout bounds +
 *    `clipBounds`/`ViewOutlineProvider` (same strategy as Media3 `RESIZE_MODE_ZOOM`), avoiding
 *    OEM first-loop scaling bugs with `VIDEO_SCALING_MODE_SCALE_TO_FIT_WITH_CROPPING`.
 */
@OptIn(UnstableApi::class)
internal class OceanLoopingVideoView(
    context: Context,
    private val assetUri: String,
    private val diagKey: String,
    private val pausedSeekMs: Long = 0L,
    private val deferInitMs: Long = 0L,
    private val cornerRadiusDp: Float = 0f,
    preferSurfaceView: Boolean = true,
    private val targetFrameRate: Float = 24f,
    private val onFirstFrameChanged: (Boolean) -> Unit = {},
) : FrameLayout(context) {

    private val useSurfaceView: Boolean =
        preferSurfaceView && (cornerRadiusDp <= 0f || Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
    private val modeTag: String = if (useSurfaceView) "HWC" else "TEX"
    private val cornerRadiusPx: Float = cornerRadiusDp * resources.displayMetrics.density

    private val mainHandler = Handler(Looper.getMainLooper())
    private val transformMatrix = Matrix()

    private var surfaceChild: SurfaceView? = null
    private var textureChild: TextureView? = null
    private val surfaceClipRect = Rect()

    private var player: ExoPlayer? = null
    private var surfaceAttachedToPlayer: Boolean = false
    private var surfaceReady: Boolean = false
    private var videoWidth: Int = 0
    private var videoHeight: Int = 0
    private var firstFrameShown: Boolean = false
    private var pausedSeekApplied: Boolean = false
    private var initFailed: Boolean = false

    private var shouldRetain: Boolean = false
    private var shouldPlay: Boolean = false
    private var deferredInitScheduled: Boolean = false
    private var deferredInitCompleted: Boolean = deferInitMs <= 0L

    private val deferredInitRunnable = Runnable {
        deferredInitScheduled = false
        deferredInitCompleted = true
        if (isAttachedToWindow && shouldRetain && !initFailed) {
            ensurePlayerAndSync()
        }
    }

    private val pausedFrameRevealRunnable = Runnable {
        if (!firstFrameShown && shouldRetain && player != null) {
            markFirstFrameReady()
        }
    }

    private val surfaceHolderCallback = object : SurfaceHolder.Callback {
        override fun surfaceCreated(holder: SurfaceHolder) {
            surfaceReady = true
            applySurfaceFrameRateHint(holder.surface)
            layoutSurfaceChild()
            if (shouldRetain && deferredInitCompleted && !initFailed) {
                ensurePlayerAndSync()
            }
        }

        override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
            applySurfaceFrameRateHint(holder.surface)
        }

        override fun surfaceDestroyed(holder: SurfaceHolder) {
            surfaceReady = false
            val exo = player
            val sv = surfaceChild
            if (exo != null && sv != null && surfaceAttachedToPlayer) {
                try {
                    exo.clearVideoSurfaceView(sv)
                } catch (_: Throwable) {
                }
                surfaceAttachedToPlayer = false
            }
        }
    }

    private val surfaceTextureListener = object : TextureView.SurfaceTextureListener {
        override fun onSurfaceTextureAvailable(surface: SurfaceTexture, width: Int, height: Int) {
            surfaceReady = true
            applyTextureCenterCrop()
            if (shouldRetain && deferredInitCompleted && !initFailed) {
                ensurePlayerAndSync()
            }
        }

        override fun onSurfaceTextureSizeChanged(surface: SurfaceTexture, width: Int, height: Int) {
            applyTextureCenterCrop()
        }

        override fun onSurfaceTextureDestroyed(surface: SurfaceTexture): Boolean {
            surfaceReady = false
            val exo = player
            val tv = textureChild
            if (exo != null && tv != null && surfaceAttachedToPlayer) {
                try {
                    exo.clearVideoTextureView(tv)
                } catch (_: Throwable) {
                }
                surfaceAttachedToPlayer = false
            }
            return true
        }

        override fun onSurfaceTextureUpdated(surface: SurfaceTexture) {
            if (!firstFrameShown && player != null && shouldRetain) {
                markFirstFrameReady()
            }
        }
    }

    init {
        clipChildren = true
        clipToPadding = true
        alpha = 1f
        if (cornerRadiusPx > 0f) {
            outlineProvider = object : ViewOutlineProvider() {
                override fun getOutline(view: View, outline: Outline) {
                    outline.setRoundRect(0, 0, view.width, view.height, cornerRadiusPx)
                }
            }
            clipToOutline = true
        }

        if (useSurfaceView) {
            val sv = SurfaceView(context).apply {
                setZOrderOnTop(false)
                setZOrderMediaOverlay(false)
                // Start GONE until route transition settles & retain==true so no HWC hole punches early.
                visibility = View.GONE
                holder.addCallback(surfaceHolderCallback)
                if (cornerRadiusPx > 0f) {
                    outlineProvider = object : ViewOutlineProvider() {
                        override fun getOutline(view: View, outline: Outline) {
                            val r = surfaceClipRect
                            if (!r.isEmpty) {
                                outline.setRoundRect(r.left, r.top, r.right, r.bottom, cornerRadiusPx)
                            } else {
                                outline.setRoundRect(0, 0, view.width, view.height, cornerRadiusPx)
                            }
                        }
                    }
                    clipToOutline = true
                }
            }
            surfaceChild = sv
            addView(sv, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))
        } else {
            val tv = TextureView(context).apply {
                isOpaque = false
                // CRITICAL AOSP invariant: keep TextureView at alpha = 1f so SurfaceTexture always allocates.
                alpha = 1f
                surfaceTextureListener = this@OceanLoopingVideoView.surfaceTextureListener
                if (cornerRadiusPx > 0f) {
                    outlineProvider = object : ViewOutlineProvider() {
                        override fun getOutline(view: View, outline: Outline) {
                            outline.setRoundRect(0, 0, view.width, view.height, cornerRadiusPx)
                        }
                    }
                    clipToOutline = true
                }
            }
            textureChild = tv
            addView(tv, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))
        }
    }

    private fun updateDiag(state: String) {
        OceanVideoDiagnostics.update(diagKey, "$state [$modeTag]")
    }

    private fun applySurfaceFrameRateHint(surface: Surface?) {
        if (surface == null || !surface.isValid || targetFrameRate <= 0f) return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                surface.setFrameRate(
                    targetFrameRate,
                    Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE,
                    Surface.CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS,
                )
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                surface.setFrameRate(
                    targetFrameRate,
                    Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE,
                )
            }
        } catch (_: Throwable) {
        }
    }

    fun setPlaybackState(retain: Boolean, play: Boolean) {
        if (shouldRetain == retain && shouldPlay == play) {
            if (retain && isAttachedToWindow && deferredInitCompleted && !initFailed && player == null) {
                ensurePlayerAndSync()
            }
            return
        }
        val retainChanged = shouldRetain != retain
        shouldRetain = retain
        shouldPlay = play

        if (!retain) {
            cancelDeferredInit()
            deferredInitCompleted = deferInitMs <= 0L
            releasePlayerInternal()
            // Close the HWC SurfaceView hole immediately before Compose exit transitions run!
            surfaceChild?.let { sv ->
                if (sv.visibility != View.GONE) {
                    sv.visibility = View.GONE
                }
            }
            updateDiag("released")
            return
        }

        if (retainChanged) {
            initFailed = false
        }

        surfaceChild?.let { sv ->
            if (sv.visibility != View.VISIBLE) {
                sv.visibility = View.VISIBLE
            }
        }

        if (!isAttachedToWindow) {
            updateDiag("waiting-attach")
            return
        }

        if (!deferredInitCompleted) {
            if (!deferredInitScheduled) {
                deferredInitScheduled = true
                updateDiag("deferred")
                mainHandler.postDelayed(deferredInitRunnable, deferInitMs)
            }
            return
        }

        ensurePlayerAndSync()
    }

    fun releaseNow() {
        shouldRetain = false
        shouldPlay = false
        cancelDeferredInit()
        releasePlayerInternal()
        surfaceChild?.visibility = View.GONE
        updateDiag("released")
    }

    private fun cancelDeferredInit() {
        if (deferredInitScheduled) {
            mainHandler.removeCallbacks(deferredInitRunnable)
            deferredInitScheduled = false
        }
    }

    private fun isSurfaceLive(): Boolean = if (useSurfaceView) {
        val sv = surfaceChild
        val valid = sv != null && sv.visibility == View.VISIBLE && sv.holder.surface?.isValid == true
        if (valid) surfaceReady = true
        surfaceReady && valid
    } else {
        val tv = textureChild
        if (tv != null && tv.isAvailable) surfaceReady = true
        surfaceReady && tv?.isAvailable == true
    }

    private fun ensurePlayerAndSync() {
        if (!isAttachedToWindow || !shouldRetain || initFailed) return

        if (!isSurfaceLive()) {
            updateDiag("waiting-surface")
            invalidate()
            return
        }

        val existing = player
        if (existing == null) {
            createAndPreparePlayer()
            return
        }

        if (!surfaceAttachedToPlayer) {
            attachVideoSurface(existing)
        }

        if (shouldPlay) {
            if (!existing.playWhenReady) existing.playWhenReady = true
            if (existing.playbackState == Player.STATE_READY && !existing.isPlaying) {
                existing.play()
            }
            updateDiag(if (firstFrameShown) "playing" else "starting")
        } else {
            if (existing.playWhenReady || existing.isPlaying) {
                existing.playWhenReady = false
                existing.pause()
            }
            updateDiag(if (firstFrameShown) "paused-frame" else "seeking")
        }
    }

    private fun attachVideoSurface(exo: ExoPlayer) {
        if (useSurfaceView) {
            val sv = surfaceChild ?: return
            applySurfaceFrameRateHint(sv.holder.surface)
            exo.setVideoSurfaceView(sv)
            surfaceAttachedToPlayer = true
        } else {
            val tv = textureChild ?: return
            exo.setVideoTextureView(tv)
            surfaceAttachedToPlayer = true
        }
    }

    private fun clearVideoSurface(exo: ExoPlayer) {
        if (!surfaceAttachedToPlayer) return
        try {
            if (useSurfaceView) {
                surfaceChild?.let { exo.clearVideoSurfaceView(it) }
            } else {
                textureChild?.let { exo.clearVideoTextureView(it) }
            }
        } catch (_: Throwable) {
        }
        surfaceAttachedToPlayer = false
    }

    private fun createAndPreparePlayer() {
        updateDiag("preparing")
        val exo = try {
            ExoPlayer.Builder(context.applicationContext)
                .setHandleAudioBecomingNoisy(false)
                .setVideoChangeFrameRateStrategy(C.VIDEO_CHANGE_FRAME_RATE_STRATEGY_ONLY_IF_SEAMLESS)
                .build()
        } catch (t: Throwable) {
            Log.w(TAG, "Failed to build ExoPlayer for $assetUri", t)
            initFailed = true
            updateDiag("err:build")
            return
        }

        firstFrameShown = false
        pausedSeekApplied = false
        videoWidth = 0
        videoHeight = 0

        exo.apply {
            volume = 0f
            repeatMode = Player.REPEAT_MODE_ONE
            trackSelectionParameters = trackSelectionParameters
                .buildUpon()
                .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true)
                .build()
            addListener(object : Player.Listener {
                override fun onVideoSizeChanged(videoSize: VideoSize) {
                    if (player !== exo) return
                    if (videoSize.width > 0 && videoSize.height > 0) {
                        videoWidth = videoSize.width
                        videoHeight = videoSize.height
                        applyCenterCrop()
                    }
                }

                override fun onRenderedFirstFrame() {
                    if (player !== exo) return
                    markFirstFrameReady()
                }

                override fun onPlaybackStateChanged(playbackState: Int) {
                    if (player !== exo) return
                    if (playbackState == Player.STATE_READY) {
                        if (!shouldPlay && pausedSeekMs > 0L && !pausedSeekApplied) {
                            pausedSeekApplied = true
                            exo.seekTo(pausedSeekMs)
                            exo.pause()
                        } else if (shouldPlay && !exo.isPlaying) {
                            exo.play()
                        }
                        if (!firstFrameShown) {
                            mainHandler.removeCallbacks(pausedFrameRevealRunnable)
                            mainHandler.postDelayed(pausedFrameRevealRunnable, 350L)
                        }
                    }
                }

                override fun onPlayerError(error: PlaybackException) {
                    if (player !== exo) return
                    Log.w(TAG, "Ocean video error ($assetUri): ${error.errorCodeName}", error)
                    initFailed = true
                    updateDiag("err:${error.errorCodeName}")
                    releasePlayerInternal()
                }
            })

            attachVideoSurface(this)

            setMediaItem(MediaItem.fromUri(Uri.parse(assetUri)))
            if (shouldPlay) {
                playWhenReady = true
            } else {
                playWhenReady = false
                if (pausedSeekMs > 0L) {
                    pausedSeekApplied = true
                    seekTo(pausedSeekMs)
                }
            }
            prepare()
        }

        player = exo
        applyCenterCrop()
    }

    private fun markFirstFrameReady() {
        if (firstFrameShown || !shouldRetain || player == null) return
        mainHandler.removeCallbacks(pausedFrameRevealRunnable)
        firstFrameShown = true
        applyCenterCrop()
        updateDiag(if (shouldPlay) "playing" else "paused-frame")
        onFirstFrameChanged(true)
    }

    private fun releasePlayerInternal() {
        mainHandler.removeCallbacks(pausedFrameRevealRunnable)
        val wasShown = firstFrameShown
        firstFrameShown = false
        pausedSeekApplied = false
        val exo = player
        player = null
        if (exo != null) {
            clearVideoSurface(exo)
            try {
                exo.release()
            } catch (_: Throwable) {
            }
        } else {
            surfaceAttachedToPlayer = false
        }
        if (wasShown) {
            onFirstFrameChanged(false)
        }
    }

    private fun applyCenterCrop() {
        if (useSurfaceView) {
            layoutSurfaceChild()
        } else {
            applyTextureCenterCrop()
        }
    }

    private fun layoutSurfaceChild() {
        val sv = surfaceChild ?: return
        val vw = width
        val vh = height
        if (vw <= 0 || vh <= 0) return

        val childW: Int
        val childH: Int
        if (videoWidth <= 0 || videoHeight <= 0) {
            childW = vw
            childH = vh
        } else {
            val viewAspect = vw.toFloat() / vh.toFloat()
            val videoAspect = videoWidth.toFloat() / videoHeight.toFloat()
            if (abs(videoAspect - viewAspect) < 0.015f) {
                childW = vw
                childH = vh
            } else if (videoAspect > viewAspect) {
                childH = vh
                childW = (vh * videoAspect).roundToInt().coerceAtLeast(vw)
            } else {
                childW = vw
                childH = (vw / videoAspect).roundToInt().coerceAtLeast(vh)
            }
        }

        val dx = (vw - childW) / 2
        val dy = (vh - childH) / 2
        val lp = sv.layoutParams as? LayoutParams
        if (lp == null || lp.width != childW || lp.height != childH || lp.leftMargin != dx || lp.topMargin != dy) {
            sv.layoutParams = LayoutParams(childW, childH, android.view.Gravity.TOP or android.view.Gravity.START).apply {
                leftMargin = dx
                topMargin = dy
            }
        }
        if (childW > vw || childH > vh || cornerRadiusPx > 0f) {
            surfaceClipRect.set(-dx, -dy, -dx + vw, -dy + vh)
            sv.clipBounds = surfaceClipRect
            if (cornerRadiusPx > 0f) {
                sv.invalidateOutline()
            }
        } else {
            surfaceClipRect.setEmpty()
            sv.clipBounds = null
        }
    }

    private fun applyTextureCenterCrop() {
        val tv = textureChild ?: return
        val vw = width
        val vh = height
        if (vw <= 0 || vh <= 0 || videoWidth <= 0 || videoHeight <= 0) return
        val viewAspect = vw.toFloat() / vh.toFloat()
        val videoAspect = videoWidth.toFloat() / videoHeight.toFloat()
        val scaleX: Float
        val scaleY: Float
        if (videoAspect > viewAspect) {
            scaleX = videoAspect / viewAspect
            scaleY = 1f
        } else {
            scaleX = 1f
            scaleY = viewAspect / videoAspect
        }
        transformMatrix.reset()
        transformMatrix.setScale(scaleX, scaleY, vw * 0.5f, vh * 0.5f)
        tv.setTransform(transformMatrix)
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        if (shouldRetain) {
            surfaceChild?.visibility = View.VISIBLE
            if (!deferredInitCompleted) {
                if (!deferredInitScheduled) {
                    deferredInitScheduled = true
                    mainHandler.postDelayed(deferredInitRunnable, deferInitMs)
                }
            } else {
                ensurePlayerAndSync()
            }
        }
    }

    override fun onDetachedFromWindow() {
        cancelDeferredInit()
        releasePlayerInternal()
        super.onDetachedFromWindow()
    }

    override fun onWindowVisibilityChanged(visibility: Int) {
        super.onWindowVisibilityChanged(visibility)
        if (visibility == View.VISIBLE && shouldRetain && deferredInitCompleted && !initFailed) {
            ensurePlayerAndSync()
        }
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        applyCenterCrop()
        if (w > 0 && h > 0 && shouldRetain && deferredInitCompleted && !initFailed && player == null) {
            ensurePlayerAndSync()
        }
    }

    companion object {
        private const val TAG = "OceanLoopingVideoView"
    }
}
