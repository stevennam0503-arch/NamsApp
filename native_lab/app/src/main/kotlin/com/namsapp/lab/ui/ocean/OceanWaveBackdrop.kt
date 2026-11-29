package com.namsapp.lab.ui.ocean

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color as AndroidColor
import android.graphics.LightingColorFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.view.Choreographer
import android.view.View
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.viewinterop.AndroidView
import java.lang.ref.SoftReference
import kotlin.math.PI
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.random.Random

/**
 * Shared 256x128 pre-baked bubble + sparkle sprite atlas matching
 * `_SwirlTextures._drawBubbleAndSparkleSprites` (`fish_swirl_background.dart:1015-1062`).
 * - Tile 0 (`0..128`): Crisp translucent glass water bubble with upper-left white specular highlight
 *   and subtle lower-right bounce glint.
 * - Tile 1 (`128..256`): Sparkling aqua water mote with soft radial halo.
 */
private object HomeOceanBubbleAtlas {
    @Volatile
    private var cached: SoftReference<Bitmap>? = null

    fun acquire(): Bitmap {
        cached?.get()?.takeIf { !it.isRecycled }?.let { return it }
        synchronized(this) {
            cached?.get()?.takeIf { !it.isRecycled }?.let { return it }
            val bmp = Bitmap.createBitmap(256, 128, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bmp)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)

            // Tile 0 (0..128, center 64, 64): crisp glass water bubble
            paint.shader = RadialGradient(
                64f,
                64f,
                40f,
                intArrayOf(0x10FFFFFF, 0x36C8F4FF, 0xB8FFFFFF.toInt()),
                floatArrayOf(0f, 0.74f, 1f),
                Shader.TileMode.CLAMP,
            )
            canvas.drawCircle(64f, 64f, 40f, paint)
            paint.shader = null
            paint.color = 0xF0FFFFFF.toInt()
            canvas.drawCircle(50f, 50f, 9.6f, paint)
            paint.color = 0x88E8FCFF.toInt()
            canvas.drawCircle(78f, 78f, 4.0f, paint)

            // Tile 1 (128..256, center 192, 64): sparkling water mote
            paint.shader = RadialGradient(
                192f,
                64f,
                36f,
                intArrayOf(0xFFFFFFFF.toInt(), 0xAA88F4FF.toInt(), 0x0043E0D3),
                floatArrayOf(0f, 0.35f, 1f),
                Shader.TileMode.CLAMP,
            )
            canvas.drawCircle(192f, 64f, 36f, paint)

            cached = SoftReference(bmp)
            return bmp
        }
    }
}

/**
 * Native 20fps Choreographer-driven `View` matching Flutter's
 * `FishSwirlBackground(showSwirl: false, bubbleCount: 8, framesPerSecond: 20)`:
 * - Vertical backdrop gradient `#061E36 -> #051529 -> #030C18`
 * - Lower ocean depth vignette (`stops [0.0, 0.48, 0.74, 1.0]`, `#00030B16 -> #88030B16 -> #CC030B16`)
 * - 8 alternating rimmed glass bubbles & twinkling aqua sparkles drawn in logical dp at 0 GC alloc/frame!
 * - Strictly 0 fps when paused, scrolling, covered, or detached.
 */
private class HomeOceanBackdropView(context: Context) : View(context), Choreographer.FrameCallback {
    private val bubbleCount = 8
    private val bx = FloatArray(bubbleCount)
    private val by = FloatArray(bubbleCount)
    private val bSpeed = FloatArray(bubbleCount)
    private val bScale = FloatArray(bubbleCount)
    private val bPhase = FloatArray(bubbleCount)

    private val bgPaint = Paint()
    private val vignettePaint = Paint()
    private val spritePaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val bubbleFilter = LightingColorFilter(0x00D8F7FF, 0)
    private val sparkleFilter = LightingColorFilter(0x008AF4FF, 0)
    private val srcBubble = Rect(0, 0, 128, 128)
    private val srcSparkle = Rect(128, 0, 256, 128)
    private val dstRect = RectF()

    private val densityScale: Float = resources.displayMetrics.density.coerceAtLeast(1f)
    private var cachedHeightPx: Int = -1
    private var timeSec: Float = 0f
    private var animating: Boolean = false
    private var choreographerPosted: Boolean = false
    private val pacer = FramePaceScheduler(targetFps = 20)

    init {
        val rnd = Random(613)
        for (i in 0 until bubbleCount) {
            bx[i] = rnd.nextFloat()
            by[i] = rnd.nextFloat()
            bSpeed[i] = 0.032f + rnd.nextFloat() * 0.055f
            val isSparkle = i % 2 == 1
            bScale[i] = if (isSparkle) {
                0.045f + rnd.nextFloat() * 0.070f
            } else {
                0.055f + rnd.nextFloat() * 0.090f
            }
            bPhase[i] = rnd.nextFloat() * (PI * 2.0).toFloat()
        }
    }

    fun setAnimating(active: Boolean) {
        if (animating == active) {
            syncChoreographer()
            return
        }
        animating = active
        if (!animating) {
            stopChoreographer()
        } else {
            pacer.reset()
            syncChoreographer()
        }
    }

    private fun syncChoreographer() {
        val shouldPost = isAttachedToWindow && animating
        if (shouldPost && !choreographerPosted) {
            choreographerPosted = true
            Choreographer.getInstance().postFrameCallback(this)
        } else if (!shouldPost && choreographerPosted) {
            stopChoreographer()
        }
    }

    private fun stopChoreographer() {
        if (choreographerPosted) {
            Choreographer.getInstance().removeFrameCallback(this)
            choreographerPosted = false
        }
        pacer.reset()
    }

    override fun doFrame(frameTimeNanos: Long) {
        choreographerPosted = false
        if (!isAttachedToWindow || !animating) {
            pacer.reset()
            return
        }
        val decision = pacer.onFrame(
            frameTimeNanos = frameTimeNanos,
            nowNanos = System.nanoTime(),
            maxDtSec = 0.08f,
        )
        if (decision.shouldStep) {
            val step = decision.stepDtSec
            timeSec += step
            for (i in 0 until bubbleCount) {
                var y = by[i] - bSpeed[i] * step
                if (y < -0.06f) y += 1.12f
                by[i] = y
            }
            invalidate()
        }
        if (isAttachedToWindow && animating) {
            choreographerPosted = true
            Choreographer.getInstance().postFrameCallbackDelayed(this, decision.nextDelayMs)
        }
    }

    private fun ensureShaders(hPx: Int) {
        if (cachedHeightPx == hPx || hPx <= 0) return
        cachedHeightPx = hPx
        val hf = hPx.toFloat()
        bgPaint.shader = LinearGradient(
            0f,
            0f,
            0f,
            hf,
            intArrayOf(0xFF061E36.toInt(), 0xFF051529.toInt(), 0xFF030C18.toInt()),
            floatArrayOf(0f, 0.5f, 1f),
            Shader.TileMode.CLAMP,
        )
        vignettePaint.shader = LinearGradient(
            0f,
            0f,
            0f,
            hf,
            intArrayOf(0x00030B16, 0x00030B16, 0x88030B16.toInt(), 0xCC030B16.toInt()),
            floatArrayOf(0f, 0.48f, 0.74f, 1f),
            Shader.TileMode.CLAMP,
        )
    }

    override fun onDraw(canvas: Canvas) {
        if (animating && !choreographerPosted && isAttachedToWindow) {
            syncChoreographer()
        }
        val wPx = width
        val hPx = height
        if (wPx <= 0 || hPx <= 0) return
        ensureShaders(hPx)

        // 1. Exact ocean depth gradient + lower vignette
        canvas.drawRect(0f, 0f, wPx.toFloat(), hPx.toFloat(), bgPaint)
        canvas.drawRect(0f, 0f, wPx.toFloat(), hPx.toFloat(), vignettePaint)

        // 2. Exact 8 alternating rimmed glass bubbles & twinkling aqua sparkles in logical dp
        val atlas = HomeOceanBubbleAtlas.acquire()
        val wDp = wPx / densityScale
        val hDp = hPx / densityScale
        val save = canvas.save()
        canvas.scale(densityScale, densityScale)
        for (i in 0 until bubbleCount) {
            val y = by[i]
            val fade = (min(y, 1f - y) * 5f).coerceIn(0f, 1f)
            if (fade <= 0.01f) continue
            val isSparkle = i % 2 == 1
            val twinkle = if (isSparkle) {
                0.55f + 0.45f * sin(timeSec * 2.2f + bPhase[i])
            } else {
                1f
            }
            val alpha = (fade * twinkle * 175f).roundToInt().coerceIn(0, 255)
            if (alpha <= 0) continue

            val px = bx[i] * wDp + sin(timeSec * 1.1f + bPhase[i]) * 9f
            val py = y * hDp
            val half = 64f * bScale[i]
            dstRect.set(px - half, py - half, px + half, py + half)
            spritePaint.colorFilter = if (isSparkle) sparkleFilter else bubbleFilter
            spritePaint.alpha = alpha
            canvas.drawBitmap(atlas, if (isSparkle) srcSparkle else srcBubble, dstRect, spritePaint)
        }
        spritePaint.colorFilter = null
        spritePaint.alpha = 255
        canvas.restoreToCount(save)
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        pacer.reset()
        syncChoreographer()
    }

    override fun onDetachedFromWindow() {
        stopChoreographer()
        super.onDetachedFromWindow()
    }

    override fun onWindowVisibilityChanged(visibility: Int) {
        super.onWindowVisibilityChanged(visibility)
        if (visibility == View.VISIBLE) {
            pacer.reset()
            syncChoreographer()
        } else {
            stopChoreographer()
        }
    }

    override fun onVisibilityChanged(changedView: View, visibility: Int) {
        super.onVisibilityChanged(changedView, visibility)
        if (visibility == View.VISIBLE) {
            syncChoreographer()
        } else {
            stopChoreographer()
        }
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        if (w > 0 && h > 0) syncChoreographer()
    }
}

/**
 * Exact 1:1 native Android port of `FishSwirlBackground(showSwirl: false, framesPerSecond: 20)`
 * used on `nam.apk`'s HomeScreen backdrop:
 * - Dark mode: `#061E36 -> #051529 -> #030C18` + lower depth vignette + 8 crisp rimmed bubbles &
 *   twinkling sparkles capped at 20 fps on a native Choreographer `View` (0 Compose recompositions!).
 * - Light mode: `#F4FBFC -> #E6F4F7 -> #D9EEF2`.
 * - Strictly hibernates at `0 fps` whenever paused, scrolling, covered, or off-screen.
 */
@Composable
fun HomeOceanBackdrop(
    isDark: Boolean,
    animate: Boolean,
    modifier: Modifier = Modifier,
) {
    if (!isDark) {
        Box(
            modifier = modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        listOf(Color(0xFFF4FBFC), Color(0xFFE6F4F7), Color(0xFFD9EEF2)),
                    ),
                ),
        )
        return
    }

    AndroidView(
        modifier = modifier.fillMaxSize(),
        factory = { ctx -> HomeOceanBackdropView(ctx) },
        update = { view -> view.setAnimating(animate) },
        onRelease = { view -> view.setAnimating(false) },
    )
}

/**
 * Exact 1:1 native Android port of `OceanWaveBackdrop` (`lib/presentation/ocean_waves.dart`)
 * used in `nam.apk`'s Home Hero Card (`assets/branding/ocean_wave.mp4`):
 * - Base gradient `#06162D -> #092746` with zero black flash.
 * - Single-attach `OceanLoopingVideoView` kept permanently at `alpha = 1f` (preventing AOSP
 *   `TextureView` surface-allocation deadlock) while an opaque Compose curtain ON TOP crossfades
 *   out smoothly over `300ms` once the first wave frame renders!
 * - Seeks to `500ms` when paused so a crisp sunlit wave crest shows even while music is paused.
 * - Exact `#3306162D` scrim (`ocean_waves.dart:256`) and immediate teardown when `retainVideo == false`.
 */
@Composable
fun OceanWaveHeroBackdrop(
    retainVideo: Boolean,
    playVideo: Boolean,
    routeSettled: Boolean = true,
    modifier: Modifier = Modifier,
    content: @Composable BoxScope.() -> Unit,
) {
    val activeRetain = retainVideo && routeSettled
    var videoReady by remember { mutableStateOf(false) }
    if (!activeRetain && videoReady) {
        videoReady = false
    }
    val showLiveVideo = activeRetain && videoReady
    val animatedCoverAlpha by animateFloatAsState(
        targetValue = if (showLiveVideo) 0f else 1f,
        animationSpec = tween(durationMillis = 300),
        label = "oceanWaveCover",
    )
    // Snap curtain immediately opaque whenever leaving route so SurfaceView never exposes a black hole
    val coverAlpha = if (!activeRetain) 1f else animatedCoverAlpha
    val baseGradient = remember {
        Brush.verticalGradient(listOf(Color(0xFF06162D), Color(0xFF092746)))
    }

    Box(modifier = modifier.background(baseGradient)) {
        AndroidView(
            modifier = Modifier.fillMaxSize(),
            factory = { ctx ->
                OceanLoopingVideoView(
                    context = ctx,
                    assetUri = "file:///android_asset/branding/ocean_wave.mp4",
                    diagKey = "wave",
                    pausedSeekMs = 500L,
                    deferInitMs = 150L,
                    cornerRadiusDp = 23f,
                    preferSurfaceView = true,
                    onFirstFrameChanged = { ready -> videoReady = ready },
                )
            },
            update = { view ->
                view.setPlaybackState(
                    retain = activeRetain,
                    play = activeRetain && playVideo,
                )
            },
            onRelease = { view -> view.releaseNow() },
        )

        // Opaque ocean gradient curtain ON TOP of TextureView so TextureView stays alpha=1f and
        // allocates SurfaceTexture on frame 1 while zero black frame is ever visible!
        if (coverAlpha > 0.001f) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .alpha(coverAlpha)
                    .background(baseGradient),
            )
        }

        // Exact `#3306162D` scrim from `ocean_waves.dart` line 256
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Color(0x3306162D)),
        )
        content()
    }
}
