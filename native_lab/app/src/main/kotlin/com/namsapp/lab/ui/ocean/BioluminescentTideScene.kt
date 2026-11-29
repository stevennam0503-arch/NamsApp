package com.namsapp.lab.ui.ocean

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.os.Build
import android.os.SystemClock
import android.view.Choreographer
import android.view.View
import androidx.annotation.RequiresApi
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.lang.ref.SoftReference
import kotlin.math.PI
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.random.Random

/**
 * Interactive touch/drag controller for the *Sea of Stars* Bioluminescent Tide backdrop
 * (`demoUI`'s `BioluminescentTideScene` ported 1:1 to native Android).
 */
class BioluminescentTideController {
    internal var onIgnite: ((Float, Float) -> Unit)? = null
    internal var onDrag: ((Float, Float) -> Unit)? = null
    internal var onRelease: (() -> Unit)? = null

    fun ignitePlankton(xPx: Float, yPx: Float) {
        onIgnite?.invoke(xPx, yPx)
    }

    fun dragPlankton(xPx: Float, yPx: Float) {
        onDrag?.invoke(xPx, yPx)
    }

    fun releasePlankton() {
        onRelease?.invoke()
    }
}

private object BioluminescentShoreAssetCache {
    private val mutex = Mutex()
    @Volatile
    private var cached: SoftReference<Bitmap>? = null

    fun peek(): Bitmap? = cached?.get()?.takeIf { !it.isRecycled }

    suspend fun acquire(context: Context): Bitmap? {
        peek()?.let { return it }
        return mutex.withLock {
            peek()?.let { return it }
            val bmp = withContext(Dispatchers.Default) {
                try {
                    context.applicationContext.assets.open("ocean/bioluminescent_shore.webp").use { stream ->
                        BitmapFactory.decodeStream(stream)
                    }
                } catch (_: Throwable) {
                    null
                }
            }
            if (bmp != null) {
                cached = SoftReference(bmp)
            }
            bmp
        }
    }
}

private class PlanktonBloomSlot {
    var x: Float = 0.5f
    var y: Float = 0.5f
    var age: Float = 1.2f
    var power: Float = 0f

    val isActive: Boolean get() = age < 1.0f && power > 0.005f
}

/**
 * Native 1:1 Android port of `BioluminescentTideScene` + `shaders/bioluminescent_tide.frag` from `demoUI`:
 * - **API 33+ (Android 13–17)**: Runs the exact AGSL `RuntimeShader` port of `bioluminescent_tide.frag`
 *   sampling `assets/ocean/bioluminescent_shore.webp` with gentle shoreline wave warp, 3-layer twinkling
 *   Pandora plankton stars, electric-cobalt & aquamarine shore glow, and 6-slot smooth finger bloom trail!
 * - **API 26–32 (Android 8–12) fallback**: Smooth zero-alloc Canvas rendering over `bioluminescent_shore.webp`
 *   with pulsing electric-cobalt swash band, twinkling aquamarine sparkles, and 6-slot radial finger blooms.
 * - **Thermal discipline**: Paced via `FramePaceScheduler` (22 fps ambient, 30 fps 2.6s touch boost,
 *   strictly `0 fps` when scrolling, covered, paused, or off-screen).
 */
private class BioluminescentTideView(
    context: Context,
) : View(context), Choreographer.FrameCallback {

    private val blooms = Array(MAX_BLOOMS) { PlanktonBloomSlot() }
    private var nextSlot: Int = 0
    private var lastDragX: Float = Float.NaN
    private var lastDragY: Float = Float.NaN
    private val dragStepPx: Float = 28f * resources.displayMetrics.density.coerceAtLeast(1f)

    private var shoreBitmap: Bitmap? = null
    private var animateEnabled: Boolean = true
    private var choreographerPosted: Boolean = false
    private val ambientPacer = FramePaceScheduler(targetFps = 22)
    private val boostPacer = FramePaceScheduler(targetFps = 30)
    private var boostUntilWallMs: Long = 0L

    private var elapsedSec: Float = 0f
    private var revealProgress: Float = 0f

    // API 33+ AGSL RuntimeShader state (0 allocations per frame)
    private var runtimeShaderObj: Any? = null
    private var runtimeShaderFailed: Boolean = false
    private var runtimeBoundBitmap: Bitmap? = null
    private val runtimePaint = Paint(Paint.FILTER_BITMAP_FLAG)

    // API 26-32 fallback Canvas state (0 allocations per frame)
    private val bgPaint = Paint().apply { color = 0xFF020710.toInt() }
    private val bmpPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val coverSrcRect = Rect()
    private val coverDstRect = RectF()
    private val bloomPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val bloomMatrix = Matrix()
    private val bloomUnitShader = RadialGradient(
        0f,
        0f,
        1f,
        intArrayOf(0xAA47A4FF.toInt(), 0x580D70F2, 0x00020710),
        floatArrayOf(0f, 0.45f, 1f),
        Shader.TileMode.CLAMP,
    )
    private val starPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val starX = FloatArray(FALLBACK_STAR_COUNT)
    private val starY = FloatArray(FALLBACK_STAR_COUNT)
    private val starPhase = FloatArray(FALLBACK_STAR_COUNT)
    private val starSpeed = FloatArray(FALLBACK_STAR_COUNT)
    private val starRadiusDp = FloatArray(FALLBACK_STAR_COUNT)

    init {
        val rnd = Random(31415)
        for (i in 0 until FALLBACK_STAR_COUNT) {
            val nx = rnd.nextFloat()
            val shoreY = (0.715f * (1f - nx) + 0.305f * nx) +
                sin(nx * 5.8f + 0.5f) * 0.016f -
                sin(nx * 12.0f - 0.8f) * 0.010f
            // Cluster bioluminescent stars right along the glowing volcanic shoreline band
            val bandJitter = (rnd.nextFloat() - 0.5f) * 0.16f + (rnd.nextFloat() - 0.5f) * 0.10f
            starX[i] = nx
            starY[i] = (shoreY + bandJitter).coerceIn(0.08f, 0.94f)
            starPhase[i] = rnd.nextFloat() * (PI * 2.0).toFloat()
            starSpeed[i] = 2.0f + rnd.nextFloat() * 3.0f
            starRadiusDp[i] = 0.85f + rnd.nextFloat() * 1.35f
        }
        bloomPaint.shader = bloomUnitShader
    }

    fun updateState(bitmap: Bitmap?, animate: Boolean) {
        val bmpChanged = shoreBitmap !== bitmap
        shoreBitmap = bitmap
        if (bmpChanged) {
            runtimeBoundBitmap = null
            invalidate()
        }
        val animChanged = animateEnabled != animate
        animateEnabled = animate
        if (!animateEnabled) {
            stopChoreographer()
            if (revealProgress < 1f) {
                revealProgress = 1f
                invalidate()
            }
        } else if (animChanged) {
            ambientPacer.reset()
            boostPacer.reset()
            syncChoreographer()
        } else {
            syncChoreographer()
        }
    }

    fun ignitePlankton(xPx: Float, yPx: Float) {
        lastDragX = xPx
        lastDragY = yPx
        spawnBloom(xPx, yPx, power = 1.0f)
    }

    fun dragPlankton(xPx: Float, yPx: Float) {
        if (!lastDragX.isNaN() && hypot((xPx - lastDragX).toDouble(), (yPx - lastDragY).toDouble()) < dragStepPx) {
            return
        }
        lastDragX = xPx
        lastDragY = yPx
        spawnBloom(xPx, yPx, power = 0.78f)
    }

    fun releasePlankton() {
        lastDragX = Float.NaN
        lastDragY = Float.NaN
    }

    private fun spawnBloom(xPx: Float, yPx: Float, power: Float) {
        val vw = width.toFloat()
        val vh = height.toFloat()
        if (vw <= 0f || vh <= 0f) return
        var slotIdx = -1
        for (i in blooms.indices) {
            if (!blooms[i].isActive) {
                slotIdx = i
                break
            }
        }
        if (slotIdx < 0) {
            slotIdx = nextSlot
        }
        nextSlot = (slotIdx + 1) % MAX_BLOOMS
        blooms[slotIdx].apply {
            x = (xPx / vw).coerceIn(0.02f, 0.98f)
            y = (yPx / vh).coerceIn(0.02f, 0.98f)
            age = 0.001f
            this.power = power
        }
        boostUntilWallMs = SystemClock.elapsedRealtime() + 2600L
        if (animateEnabled) {
            syncChoreographer()
        }
        invalidate()
    }

    private fun syncChoreographer() {
        val shouldPost = isAttachedToWindow && animateEnabled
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
        ambientPacer.reset()
        boostPacer.reset()
    }

    override fun doFrame(frameTimeNanos: Long) {
        choreographerPosted = false
        if (!isAttachedToWindow || !animateEnabled) {
            ambientPacer.reset()
            boostPacer.reset()
            return
        }

        val boosting = SystemClock.elapsedRealtime() < boostUntilWallMs
        val activePacer = if (boosting) boostPacer else ambientPacer
        val decision = activePacer.onFrame(
            frameTimeNanos = frameTimeNanos,
            nowNanos = System.nanoTime(),
            maxDtSec = 0.08f,
        )
        if (decision.shouldStep) {
            val dt = decision.stepDtSec
            elapsedSec += dt
            if (revealProgress < 1f) {
                revealProgress = (revealProgress + dt / 4.5f).coerceAtMost(1f)
            }
            for (b in blooms) {
                if (b.age < 1f) {
                    b.age = (b.age + dt * 0.42f).coerceIn(0f, 1.05f)
                    b.power = (1f - b.age).coerceIn(0f, 1f)
                } else {
                    b.power = 0f
                }
            }
            invalidate()
        }

        if (isAttachedToWindow && animateEnabled) {
            choreographerPosted = true
            Choreographer.getInstance().postFrameCallbackDelayed(this, decision.nextDelayMs)
        }
    }

    override fun onDraw(canvas: Canvas) {
        if (animateEnabled && !choreographerPosted && isAttachedToWindow) {
            syncChoreographer()
        }
        val w = width.toFloat()
        val h = height.toFloat()
        if (w <= 0f || h <= 0f) return

        val bmp = shoreBitmap?.takeIf { !it.isRecycled }
        if (bmp == null) {
            canvas.drawRect(0f, 0f, w, h, bgPaint)
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !runtimeShaderFailed) {
            if (drawWithAgslShader(canvas, w, h, bmp)) {
                return
            }
        }
        drawFallbackCanvas(canvas, w, h, bmp)
    }

    @RequiresApi(Build.VERSION_CODES.TIRAMISU)
    private fun drawWithAgslShader(canvas: Canvas, w: Float, h: Float, bmp: Bitmap): Boolean {
        val shader = (runtimeShaderObj as? RuntimeShader) ?: try {
            RuntimeShader(BIOLUMINESCENT_TIDE_AGSL).also { runtimeShaderObj = it }
        } catch (_: Throwable) {
            runtimeShaderFailed = true
            return false
        }

        if (runtimeBoundBitmap !== bmp) {
            runtimeBoundBitmap = bmp
            shader.setInputShader(
                "uShoreTex",
                BitmapShader(bmp, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP),
            )
            runtimePaint.shader = shader
        }

        val vAspect = w / max(h, 1f)
        val iAspect = bmp.width.toFloat() / max(bmp.height.toFloat(), 1f)
        val ox: Float
        val oy: Float
        val sx: Float
        val sy: Float
        if (vAspect > iAspect) {
            sy = (iAspect / vAspect).coerceIn(0.05f, 1f)
            oy = (1f - sy) * 0.5f
            ox = 0f
            sx = 1f
        } else {
            sx = (vAspect / iAspect).coerceIn(0.05f, 1f)
            ox = (1f - sx) * 0.5f
            oy = 0f
            sy = 1f
        }

        shader.setFloatUniform("uSize", w, h)
        shader.setFloatUniform("uTexSize", bmp.width.toFloat(), bmp.height.toFloat())
        shader.setFloatUniform("uUvRect", ox, oy, sx, sy)
        shader.setFloatUniform("uTime", elapsedSec)
        shader.setFloatUniform("uReveal", if (animateEnabled) revealProgress.coerceIn(0.18f, 1f) else 1f)
        for (i in 0 until MAX_BLOOMS) {
            val b = blooms[i]
            shader.setFloatUniform(BLOOM_UNIFORM_NAMES[i], b.x, b.y, b.age, b.power)
        }
        canvas.drawRect(0f, 0f, w, h, runtimePaint)
        return true
    }

    private fun drawFallbackCanvas(canvas: Canvas, w: Float, h: Float, bmp: Bitmap) {
        canvas.drawRect(0f, 0f, w, h, bgPaint)

        // BoxFit.cover crop of bioluminescent_shore.webp
        val vAspect = w / max(h, 1f)
        val iAspect = bmp.width.toFloat() / max(bmp.height.toFloat(), 1f)
        if (vAspect > iAspect) {
            val cropH = (bmp.width / vAspect).roundToInt().coerceIn(1, bmp.height)
            val top = (bmp.height - cropH) / 2
            coverSrcRect.set(0, top, bmp.width, top + cropH)
        } else {
            val cropW = (bmp.height * vAspect).roundToInt().coerceIn(1, bmp.width)
            val left = (bmp.width - cropW) / 2
            coverSrcRect.set(left, 0, left + cropW, bmp.height)
        }
        coverDstRect.set(0f, 0f, w, h)
        bmpPaint.alpha = (180 + 75 * revealProgress).roundToInt().coerceIn(0, 255)
        canvas.drawBitmap(bmp, coverSrcRect, coverDstRect, bmpPaint)

        val density = resources.displayMetrics.density.coerceAtLeast(1f)
        // Twinkling aquamarine Pandora plankton stars along shoreline
        for (i in 0 until FALLBACK_STAR_COUNT) {
            val tw = 0.25f + 0.75f * sin(elapsedSec * starSpeed[i] + starPhase[i])
            if (tw <= 0.1f) continue
            val a = (tw * 165f * revealProgress).roundToInt().coerceIn(0, 255)
            starPaint.color = Color.argb(a, 128, 224, 250)
            canvas.drawCircle(starX[i] * w, starY[i] * h, starRadiusDp[i] * density, starPaint)
        }

        // 6 simultaneous smooth decaying finger-stirred bioluminescent blooms
        val baseRadius = min(w, h) * 0.24f
        for (b in blooms) {
            if (!b.isActive) continue
            val fadeIn = (b.age / 0.08f).coerceIn(0f, 1f)
            val fadeOut = (1f - b.age) * (1f - b.age * 0.35f)
            val strength = (fadeIn * fadeOut * b.power).coerceIn(0f, 1f)
            if (strength <= 0.01f) continue
            val r = baseRadius * (0.68f + b.age * 0.62f)
            val cx = b.x * w
            val cy = b.y * h
            bloomMatrix.reset()
            bloomMatrix.setScale(r, r)
            bloomMatrix.postTranslate(cx, cy)
            bloomUnitShader.setLocalMatrix(bloomMatrix)
            bloomPaint.alpha = (strength * 235f).roundToInt().coerceIn(0, 255)
            canvas.drawCircle(cx, cy, r, bloomPaint)
        }
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        ambientPacer.reset()
        boostPacer.reset()
        syncChoreographer()
    }

    override fun onDetachedFromWindow() {
        stopChoreographer()
        super.onDetachedFromWindow()
    }

    override fun onWindowVisibilityChanged(visibility: Int) {
        super.onWindowVisibilityChanged(visibility)
        if (visibility == View.VISIBLE) {
            ambientPacer.reset()
            boostPacer.reset()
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

    companion object {
        private const val MAX_BLOOMS = 6
        private const val FALLBACK_STAR_COUNT = 52
        private val BLOOM_UNIFORM_NAMES = arrayOf("uP0", "uP1", "uP2", "uP3", "uP4", "uP5")

        /** Exact 1:1 AGSL port of `shaders/bioluminescent_tide.frag` from `demoUI`. */
        private const val BIOLUMINESCENT_TIDE_AGSL = """
uniform float2 uSize;
uniform float2 uTexSize;
uniform float4 uUvRect;
uniform float uTime;
uniform float uReveal;
uniform float4 uP0;
uniform float4 uP1;
uniform float4 uP2;
uniform float4 uP3;
uniform float4 uP4;
uniform float4 uP5;
uniform shader uShoreTex;

float hash21(float2 p) {
  p = fract(p * float2(234.34, 435.345));
  p += dot(p, p + 34.23);
  return fract(p.x * p.y);
}

float noise(float2 p) {
  float2 i = floor(p);
  float2 f = fract(p);
  float2 u = f * f * (3.0 - 2.0 * f);
  return mix(
    mix(hash21(i), hash21(i + float2(1.0, 0.0)), u.x),
    mix(hash21(i + float2(0.0, 1.0)), hash21(i + float2(1.0, 1.0)), u.x),
    u.y
  );
}

float planktonSparkles(float2 p, float scale, float t, float seed) {
  float2 g = p * scale;
  float2 cell = floor(g);
  float2 f = fract(g);
  float h1 = hash21(cell + seed);
  float h2 = hash21(cell * 1.37 + seed + 17.3);
  float h3 = hash21(cell * 0.73 + seed + 53.1);
  float2 center = float2(0.15 + 0.70 * h1, 0.15 + 0.70 * h2);
  float d = length(f - center);
  float twinkle = 0.30 + 0.70 * sin(t * (2.2 + h3 * 3.2) + h1 * 18.0);
  float dotSize = 0.060 + 0.085 * h2;
  float star = smoothstep(dotSize, 0.015, d) * step(0.48, h3);
  return star * max(0.0, twinkle);
}

float evalBloom(float2 uv, float aspect, float4 b, float foamNoise) {
  float age = b.z;
  float power = b.w;
  if (power <= 0.005 || age >= 1.0) return 0.0;
  float2 d = float2((uv.x - b.x) * aspect, uv.y - b.y);
  float dist = length(d);
  float spread = 42.0 - age * 18.0;
  float fadeIn = smoothstep(0.0, 0.08, age);
  float fadeOut = (1.0 - age) * (1.0 - age * 0.35);
  return exp(-dist * dist * spread) * fadeIn * fadeOut * power * (0.62 + 0.55 * foamNoise);
}

half4 main(float2 fragCoord) {
  float2 uv = fragCoord / max(uSize, float2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  float sAtmo = smoothstep(0.0, 0.34, uReveal);
  float sShore = smoothstep(0.16, 0.66, uReveal);
  float sGlow = smoothstep(0.40, 1.00, uReveal);

  float baseShore = mix(0.715, 0.305, uv.x) +
      sin(uv.x * 5.8 + 0.5) * 0.016 -
      sin(uv.x * 12.0 - 0.8) * 0.010;

  float wavePhase = uTime * 0.48 + uv.x * 1.25;
  float swashOffset = sin(wavePhase) * 0.028 + sin(uTime * 0.26 - uv.x * 2.2) * 0.012;
  float liveShore = baseShore + swashOffset;

  float waterSide = 1.0 - smoothstep(liveShore - 0.02, liveShore + 0.03, uv.y);
  float2 waterWarp = float2(
    sin(uv.y * 24.0 - uTime * 0.78 + uv.x * 5.0) * 0.0019,
    cos(uv.x * 18.0 + uTime * 0.56) * 0.0015
  ) * waterSide * sShore;

  float2 sampleUv = uUvRect.xy + (uv + waterWarp) * uUvRect.zw;
  float3 photo = float3(uShoreTex.eval(clamp(sampleUv, 0.001, 0.999) * uTexSize).rgb);

  float photoBioMask = clamp((photo.b * 0.78 + photo.g * 0.52 - photo.r * 0.35), 0.0, 1.0);
  float realFoamLace = smoothstep(0.18, 0.66, photoBioMask);

  float3 midnightSapphire = float3(0.004, 0.011, 0.024);
  float3 col = mix(midnightSapphire, photo, mix(sAtmo * 0.55, 1.0, sShore));

  float foamNoise = noise(float2(uv.x * aspect * 18.0, uv.y * 18.0 - uTime * 0.32));
  float breathWave = 0.58 + 0.42 * sin(wavePhase + foamNoise * 2.2);

  float distToLive = uv.y - liveShore;
  float swashArg = distToLive * 36.0;
  float swashBand = exp(-(swashArg * swashArg)) * (0.32 + 0.68 * foamNoise) * 0.28;

  float touchBlooms = clamp(
    evalBloom(uv, aspect, uP0, foamNoise) +
    evalBloom(uv, aspect, uP1, foamNoise) +
    evalBloom(uv, aspect, uP2, foamNoise) +
    evalBloom(uv, aspect, uP3, foamNoise) +
    evalBloom(uv, aspect, uP4, foamNoise) +
    evalBloom(uv, aspect, uP5, foamNoise),
    0.0,
    1.15
  );

  float agitation = clamp(
    (realFoamLace * breathWave * 0.85 + swashBand) * sGlow + touchBlooms * 1.15,
    0.0,
    1.35
  );

  float2 starCoord = float2(uv.x * aspect, uv.y);
  float stars = 0.0;
  if (agitation > 0.03) {
    float st1 = planktonSparkles(starCoord + float2(0.0, -uTime * 0.007), 40.0, uTime, 3.1);
    float st2 = planktonSparkles(starCoord + float2(uTime * 0.005, 0.0), 72.0, uTime * 1.12, 19.7);
    float st3 = planktonSparkles(starCoord, 114.0, uTime * 0.85, 47.3);
    stars = st1 * 0.48 + st2 * 0.62 + st3 * 0.78;
  }

  float3 bioCobalt = float3(0.05, 0.44, 0.95);
  float3 bioAquaStar = float3(0.50, 0.88, 0.98);

  col += bioCobalt * (realFoamLace * (breathWave - 0.5) * 0.20 + swashBand * 0.26 + touchBlooms * 0.42) * sGlow;
  col += bioCobalt * (touchBlooms * 0.22);
  col += bioAquaStar * stars * agitation * 0.54;

  return half4(half3(clamp(col, 0.0, 1.0)), 1.0);
}
"""
    }
}

/**
 * Composable host for the 1:1 native Android port of `demoUI`'s *Sea of Stars*
 * (Bãi Biển Tảo Phát Quang) interactive backdrop.
 */
@Composable
fun BioluminescentTideBackground(
    animate: Boolean,
    controller: BioluminescentTideController? = null,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    var shoreBmp by remember { mutableStateOf(BioluminescentShoreAssetCache.peek()) }
    LaunchedEffect(Unit) {
        if (shoreBmp == null) {
            shoreBmp = BioluminescentShoreAssetCache.acquire(context)
        }
    }

    var viewRef by remember { mutableStateOf<BioluminescentTideView?>(null) }

    DisposableEffect(controller, viewRef) {
        val ignite: (Float, Float) -> Unit = { x, y -> viewRef?.ignitePlankton(x, y) }
        val drag: (Float, Float) -> Unit = { x, y -> viewRef?.dragPlankton(x, y) }
        val release: () -> Unit = { viewRef?.releasePlankton() }
        controller?.onIgnite = ignite
        controller?.onDrag = drag
        controller?.onRelease = release
        onDispose {
            if (controller?.onIgnite === ignite) controller.onIgnite = null
            if (controller?.onDrag === drag) controller.onDrag = null
            if (controller?.onRelease === release) controller.onRelease = null
        }
    }

    AndroidView(
        modifier = modifier.fillMaxSize(),
        factory = { ctx ->
            BioluminescentTideView(ctx).also { viewRef = it }
        },
        update = { view ->
            viewRef = view
            view.updateState(bitmap = shoreBmp, animate = animate)
        },
        onRelease = { view ->
            if (viewRef === view) viewRef = null
            view.updateState(bitmap = null, animate = false)
        },
    )
}
