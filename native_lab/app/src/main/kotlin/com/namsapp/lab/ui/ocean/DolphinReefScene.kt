package com.namsapp.lab.ui.ocean

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas as AndroidCanvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.view.Choreographer
import android.view.HapticFeedbackConstants
import android.view.View
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.lang.ref.SoftReference
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.random.Random

private val ReefDepthColors = listOf(
    Color(0xFF0A3960),
    Color(0xFF062544),
    Color(0xFF04172E),
    Color(0xFF020C1A),
)

enum class ReefFishSpecies {
    CLOWNFISH,
    BLUE_TANG,
    BUTTERFLYFISH,
    CORAL_ANTHIAS,
    AQUA_CHROMIS,
}

data class ReefFish(
    val species: ReefFishSpecies,
    var x: Double,
    var y: Double,
    val depth: Double,
    val baseSpeed: Double,
    var dir: Int,
    var phase: Double,
    val sizeScale: Double,
    val bobAmp: Double,
    val bobFreq: Double,
    var vxBoost: Double = 0.0,
    var vyBoost: Double = 0.0,
)

data class ReefBubble(
    var x: Double,
    var y: Double,
    var radius: Double,
    var speed: Double,
    var wobblePhase: Double,
    var alpha: Double,
)

data class WaterRipple(
    val x: Double,
    val y: Double,
    val strong: Boolean,
    var age: Double = 0.0,
)

/**
 * Pure Kotlin 1:1 port of `_ReefSimulation` from `lib/presentation/widgets/dolphin_reef_scene.dart`.
 * Zero Android UI dependencies — JVM unit-testable.
 */
class DolphinReefSimulation {
    val fishes = ArrayList<ReefFish>(18)
    val bubbles = ArrayList<ReefBubble>(20)
    val wakeBubbles = ArrayList<ReefBubble>(26)
    val ripples = ArrayList<WaterRipple>(6)
    private val rng = Random(77)

    var time: Double = 0.0
    var reveal: Double = 0.0
    var dolphinT: Double = 0.25
    var dolphinTailPhase: Double = 0.0
    var dolphinSurge: Double = 0.0
    private var wakeTimer: Double = 0.0

    var dolphinNormX: Double = 0.50
    var dolphinNormY: Double = 0.44
    var dolphinHeadingX: Double = 1.0
    var dolphinPitchRad: Double = 0.0
    var dolphinFlipSign: Double = 1.0
    var crestNormX: Double = 0.50
    var crestNormY: Double = 0.27

    init {
        val initRng = Random(2026)
        val speciesOrder = ReefFishSpecies.entries
        for (i in 0 until 18) {
            val depth = 0.38 + (i / 17.0) * 0.62
            val species = speciesOrder[i % speciesOrder.size]
            val goingRight = i % 2 == 0
            val yBand = when {
                i < 6 -> 0.16 + initRng.nextDouble() * 0.20
                i < 12 -> 0.54 + initRng.nextDouble() * 0.22
                else -> 0.64 + initRng.nextDouble() * 0.20
            }
            fishes.add(
                ReefFish(
                    species = species,
                    x = initRng.nextDouble(),
                    y = yBand,
                    depth = depth,
                    baseSpeed = (0.022 + initRng.nextDouble() * 0.028) * (0.65 + depth * 0.55),
                    dir = if (goingRight) 1 else -1,
                    phase = initRng.nextDouble() * PI * 2.0,
                    sizeScale = (0.62 + depth * 0.58) * (0.85 + initRng.nextDouble() * 0.32),
                    bobAmp = 0.006 + initRng.nextDouble() * 0.011,
                    bobFreq = 0.9 + initRng.nextDouble() * 0.9,
                ),
            )
        }
        fishes.sortBy { it.depth }

        for (i in 0 until 20) {
            bubbles.add(
                ReefBubble(
                    x = initRng.nextDouble(),
                    y = initRng.nextDouble(),
                    radius = 1.5 + initRng.nextDouble() * 3.8,
                    speed = 0.035 + initRng.nextDouble() * 0.055,
                    wobblePhase = initRng.nextDouble() * PI * 2.0,
                    alpha = 0.20 + initRng.nextDouble() * 0.35,
                ),
            )
        }
    }

    fun resetReveal() {
        reveal = 0.0
    }

    fun addRipple(nx: Double, ny: Double, strong: Boolean = false) {
        ripples.add(WaterRipple(nx, ny, strong))
        if (ripples.size > 6) ripples.removeAt(0)
    }

    fun scatterFishAround(nx: Double, ny: Double) {
        for (fish in fishes) {
            val dx = fish.x - nx
            val dy = fish.y - ny
            val dist = sqrt(dx * dx + dy * dy)
            if (dist < 0.28 && dist > 0.001) {
                val strength = (1.0 - dist / 0.28) * 0.24
                fish.vxBoost += (dx / dist) * strength
                fish.vyBoost += (dy / dist) * strength * 0.65
                if (abs(fish.vxBoost) > 0.04) {
                    fish.dir = if (fish.vxBoost >= 0.0) 1 else -1
                }
            }
        }
    }

    fun triggerDolphinSurge(gentle: Boolean) {
        dolphinSurge = max(dolphinSurge, if (gentle) 0.55 else 1.0)
        val burstCount = if (gentle) 6 else 12
        for (i in 0 until burstCount) {
            wakeBubbles.add(
                ReefBubble(
                    x = dolphinNormX - dolphinHeadingX * 0.07 + (rng.nextDouble() - 0.5) * 0.05,
                    y = dolphinNormY + (rng.nextDouble() - 0.5) * 0.035,
                    radius = 1.8 + rng.nextDouble() * 3.4,
                    speed = 0.06 + rng.nextDouble() * 0.07,
                    wobblePhase = rng.nextDouble() * PI * 2.0,
                    alpha = 0.45 + rng.nextDouble() * 0.35,
                ),
            )
        }
    }

    fun step(dt: Double, hasDolphin: Boolean) {
        time += dt
        if (reveal < 1.0) {
            reveal = (reveal + dt / 0.68).coerceIn(0.0, 1.0)
        }
        if (dolphinSurge > 0.0) {
            dolphinSurge = max(0.0, dolphinSurge - dt * 1.15)
        }

        if (hasDolphin) {
            val speedMul = 1.0 + dolphinSurge * 1.35
            dolphinT += dt * 0.29 * speedMul
            dolphinTailPhase += dt * (4.3 + dolphinSurge * 5.0)

            val nextX = 0.50 + sin(dolphinT) * 0.25
            val nextY = 0.44 + sin(dolphinT * 2.0) * 0.052
            val vx = cos(dolphinT) * 0.25
            val vy = cos(dolphinT * 2.0) * 0.104

            dolphinNormX = nextX
            dolphinNormY = nextY
            dolphinHeadingX = if (vx >= 0.0) 1.0 else -1.0
            val targetFlip = if (vx >= 0.0) 1.0 else -1.0
            dolphinFlipSign += (targetFlip - dolphinFlipSign) * min(1.0, dt * 6.5)
            val absVx = max(0.06, abs(vx))
            val rawPitch = atan2(vy, absVx * 1.65).coerceIn(-0.26, 0.26)
            dolphinPitchRad += (rawPitch - dolphinPitchRad) * min(1.0, dt * 5.5)

            val targetCrestX = 0.50 + (nextX - 0.50) * 0.34
            val targetCrestY = (nextY - 0.175).coerceIn(0.18, 0.34)
            val follow = min(1.0, dt * 3.8)
            crestNormX += (targetCrestX - crestNormX) * follow
            crestNormY += (targetCrestY - crestNormY) * follow

            wakeTimer += dt * speedMul
            if (wakeTimer >= 0.22) {
                wakeTimer = 0.0
                if (wakeBubbles.size < 26) {
                    wakeBubbles.add(
                        ReefBubble(
                            x = nextX - dolphinFlipSign * 0.13 + (rng.nextDouble() - 0.5) * 0.02,
                            y = nextY + 0.01 + (rng.nextDouble() - 0.5) * 0.015,
                            radius = 1.4 + rng.nextDouble() * 2.2,
                            speed = 0.055 + rng.nextDouble() * 0.045,
                            wobblePhase = rng.nextDouble() * PI * 2.0,
                            alpha = 0.42,
                        ),
                    )
                }
            }
        }

        for (fish in fishes) {
            fish.phase += dt * (5.2 + fish.baseSpeed * 42.0 + abs(fish.vxBoost) * 24.0)
            fish.x += (fish.dir * fish.baseSpeed + fish.vxBoost) * dt
            fish.y += fish.vyBoost * dt
            fish.vxBoost *= exp(-dt * 2.6)
            fish.vyBoost *= exp(-dt * 3.0)
            if (fish.x > 1.14) {
                fish.x = -0.14
            } else if (fish.x < -0.14) {
                fish.x = 1.14
            }
            fish.y = fish.y.coerceIn(0.13, 0.87)
        }

        for (b in bubbles) {
            b.y -= b.speed * dt
            b.x += sin(time * 1.4 + b.wobblePhase) * 0.008 * dt
            if (b.y < -0.04) {
                b.y = 1.04
                b.x = rng.nextDouble()
            }
        }

        for (i in wakeBubbles.lastIndex downTo 0) {
            val b = wakeBubbles[i]
            b.y -= b.speed * dt
            b.x += sin(time * 2.6 + b.wobblePhase) * 0.014 * dt
            b.alpha -= dt * 0.20
            if (b.alpha <= 0.02 || b.y < 0.02) {
                wakeBubbles.removeAt(i)
            }
        }

        for (i in ripples.lastIndex downTo 0) {
            ripples[i].age += dt
            if (ripples[i].age >= 1.15) {
                ripples.removeAt(i)
            }
        }
    }
}

private object DolphinReefBackdropCache {
    @Volatile
    private var cached: SoftReference<Bitmap>? = null

    suspend fun load(context: Context): Bitmap? {
        cached?.get()?.takeIf { !it.isRecycled }?.let { return it }
        return withContext(Dispatchers.Default) {
            cached?.get()?.takeIf { !it.isRecycled }?.let { return@withContext it }
            try {
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                context.assets.open("images/ocean_eye_demo.png").use { BitmapFactory.decodeStream(it, null, bounds) }
                var sample = 1
                while (bounds.outWidth / (sample * 2) >= 720) sample *= 2
                val opts = BitmapFactory.Options().apply {
                    inSampleSize = sample
                    inPreferredConfig = Bitmap.Config.ARGB_8888
                }
                val bmp = context.assets.open("images/ocean_eye_demo.png").use { BitmapFactory.decodeStream(it, null, opts) }
                if (bmp != null) {
                    cached = SoftReference(bmp)
                }
                bmp
            } catch (_: Exception) {
                null
            }
        }
    }
}

private fun easeOutCubic(t: Double): Double {
    val u = 1.0 - t.coerceIn(0.0, 1.0)
    return 1.0 - u * u * u
}

private fun argb(rgb: Int, alpha: Double): Int {
    val a = (alpha.coerceIn(0.0, 1.0) * 255.0).roundToInt().coerceIn(0, 255)
    return (a shl 24) or (rgb and 0x00FFFFFF)
}

/**
 * Pre-bakes the colorful anime coral reef garden once into a 2x-supersampled offscreen Bitmap
 * using Flutter's EXACT logical-dp coordinate space (`wDp`, `hDp`) so coral clusters are never
 * vertically squashed and look razor-sharp on high-DPI OLED displays.
 */
private fun bakeStaticCoralReefFloorDp(widthDp: Int, heightDp: Int): Bitmap {
    val scaleFactor = 2f
    val w = widthDp.toFloat()
    val h = heightDp.toFloat()
    val bmp = Bitmap.createBitmap(
        (widthDp * scaleFactor).roundToInt().coerceAtLeast(1),
        (heightDp * scaleFactor).roundToInt().coerceAtLeast(1),
        Bitmap.Config.ARGB_8888,
    )
    val canvas = AndroidCanvas(bmp)
    canvas.scale(scaleFactor, scaleFactor)

    val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    val path = Path()

    // Back sandy-indigo reef ridge.
    path.reset()
    path.moveTo(0f, h)
    path.lineTo(0f, h * 0.56f)
    path.quadTo(w * 0.22f, h * 0.36f, w * 0.48f, h * 0.58f)
    path.quadTo(w * 0.76f, h * 0.34f, w, h * 0.50f)
    path.lineTo(w, h)
    path.close()
    paint.style = Paint.Style.FILL
    paint.shader = LinearGradient(0f, h * 0.32f, 0f, h, 0xFF0A2A4A.toInt(), 0xFF030F1F.toInt(), Shader.TileMode.CLAMP)
    canvas.drawPath(path, paint)
    paint.shader = null

    fun drawCoralCluster(cx: Float, cy: Float, scale: Float, baseColor: Int, tipColor: Int, branches: Int) {
        val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
        }
        val forkPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            color = argb(tipColor, 0.92)
        }
        for (i in 0 until branches) {
            val frac = if (branches == 1) 0.0 else (i.toDouble() / (branches - 1)) * 2.0 - 1.0
            val angle = -PI * 0.5 + frac * 0.72
            val len = (36.0 + (i % 2) * 14.0) * scale
            val tipX = (cx + cos(angle) * len).toFloat()
            val tipY = (cy + sin(angle) * len).toFloat()
            val ctrlX = (cx + cos(angle - frac * 0.25) * len * 0.55).toFloat()
            val ctrlY = (cy + sin(angle - frac * 0.25) * len * 0.55).toFloat()

            path.reset()
            path.moveTo(cx, cy)
            path.quadTo(ctrlX, ctrlY, tipX, tipY)
            strokePaint.strokeWidth = ((9.5 - (i % 2) * 2.0) * scale).toFloat()
            strokePaint.shader = LinearGradient(cx, cy, tipX, tipY, baseColor, tipColor, Shader.TileMode.CLAMP)
            canvas.drawPath(path, strokePaint)

            val forkAngle = angle + if (i % 2 == 0) 0.5 else -0.5
            val forkTipX = (ctrlX + cos(forkAngle) * len * 0.44).toFloat()
            val forkTipY = (ctrlY + sin(forkAngle) * len * 0.44).toFloat()
            forkPaint.strokeWidth = 5.5f * scale
            canvas.drawLine(ctrlX, ctrlY, forkTipX, forkTipY, forkPaint)
        }
    }

    // Left vibrant coral garden (coral pink, warm amber, lavender).
    drawCoralCluster(w * 0.11f, h * 0.70f, 1.15f, 0xFF9C295B.toInt(), 0xFFFF7AA4.toInt(), 6)
    drawCoralCluster(w * 0.24f, h * 0.77f, 0.92f, 0xFFB3541E.toInt(), 0xFFFFB85C.toInt(), 5)
    drawCoralCluster(w * 0.04f, h * 0.82f, 0.85f, 0xFF56329B.toInt(), 0xFFB888FF.toInt(), 5)

    // Right vibrant coral garden (turquoise sea fan, coral magenta, golden coral).
    drawCoralCluster(w * 0.88f, h * 0.68f, 1.20f, 0xFF0E767E.toInt(), 0xFF47F0E2.toInt(), 6)
    drawCoralCluster(w * 0.74f, h * 0.78f, 0.90f, 0xFFA62865.toInt(), 0xFFFF6D9E.toInt(), 5)
    drawCoralCluster(w * 0.96f, h * 0.82f, 0.88f, 0xFFA86214.toInt(), 0xFFFFD166.toInt(), 5)

    // Foreground dark reef rocks grounding the bottom UI cleanly.
    path.reset()
    path.moveTo(0f, h)
    path.lineTo(0f, h * 0.76f)
    path.quadTo(w * 0.18f, h * 0.68f, w * 0.38f, h * 0.82f)
    path.quadTo(w * 0.56f, h * 0.92f, w * 0.72f, h * 0.80f)
    path.quadTo(w * 0.88f, h * 0.68f, w, h * 0.75f)
    path.lineTo(w, h)
    path.close()
    paint.style = Paint.Style.FILL
    paint.shader = LinearGradient(0f, h * 0.68f, 0f, h, 0xFF071E38.toInt(), 0xFF020B17.toInt(), Shader.TileMode.CLAMP)
    canvas.drawPath(path, paint)
    paint.shader = null

    // 24 luminous reef dust specks.
    val rng = Random(101)
    for (i in 0 until 24) {
        val dx = (rng.nextDouble() * w).toFloat()
        val dy = (h * (0.45 + rng.nextDouble() * 0.45)).toFloat()
        val baseRgb = if (i % 2 == 0) 0x7AF6FF else 0xFFA8C8
        paint.color = argb(baseRgb, 0.25 + rng.nextDouble() * 0.30)
        canvas.drawCircle(dx, dy, (1.4 + rng.nextDouble() * 2.0).toFloat(), paint)
    }
    return bmp
}

private class DolphinReefDrawScratch {
    val bmpPaint = Paint(Paint.FILTER_BITMAP_FLAG)
    val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    val path = Path()
    val bodyPath = Path()
    val subPath = Path()
    val srcRect = Rect()
    val dstRect = RectF()
    val ovalRect = RectF()
    val spineX = FloatArray(10)
    val spineY = FloatArray(10)
    val upperX = FloatArray(10)
    val upperY = FloatArray(10)
    val lowerX = FloatArray(10)
    val lowerY = FloatArray(10)
}

/**
 * Native 24fps Choreographer-driven `View` rendering the entire underwater coral reef sanctuary
 * and articulated swimming Bottlenose Dolphin in **logical dp** (matching `dolphin_reef_scene.dart`
 * 1:1, 0 Compose recompositions/sec, 100% immune to R8 dead-read elimination!).
 */
private class DolphinReefCanvasView(
    context: Context,
    private val sim: DolphinReefSimulation,
    private val scratch: DolphinReefDrawScratch,
) : View(context), Choreographer.FrameCallback {

    private var backdropBitmap: Bitmap? = null
    private var reefFloorBitmap: Bitmap? = null
    private var showDolphin: Boolean = false
    private var animateEnabled: Boolean = false
    private var densityScale: Float = resources.displayMetrics.density.coerceAtLeast(1f)
    private var onCrestAnchor: ((Float, Float) -> Unit)? = null

    private var choreographerPosted: Boolean = false
    private val pacer = FramePaceScheduler(targetFps = 24)
    private var lastReportedCrestX: Float = 0.50f
    private var lastReportedCrestY: Float = 0.27f

    fun updateState(
        animate: Boolean,
        hasDolphin: Boolean,
        density: Float,
        backdrop: Bitmap?,
        reefFloor: Bitmap?,
        crestCallback: (Float, Float) -> Unit,
    ) {
        val visualChanged = backdropBitmap !== backdrop ||
            reefFloorBitmap !== reefFloor ||
            showDolphin != hasDolphin ||
            abs(densityScale - density) > 0.001f

        backdropBitmap = backdrop
        reefFloorBitmap = reefFloor
        showDolphin = hasDolphin
        densityScale = density.coerceAtLeast(1f)
        onCrestAnchor = crestCallback

        val animateChanged = animateEnabled != animate
        animateEnabled = animate
        if (!animateEnabled) {
            stopChoreographer()
            var needsRedraw = false
            if (sim.reveal < 1.0) {
                sim.reveal = 1.0
                needsRedraw = true
            }
            if (sim.ripples.isNotEmpty()) {
                sim.ripples.clear()
                needsRedraw = true
            }
            if (needsRedraw) invalidate()
        } else if (animateChanged) {
            pacer.reset()
            syncChoreographer()
        } else {
            syncChoreographer()
        }

        if (visualChanged) {
            invalidate()
        }
    }

    fun requestRedraw() {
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
        pacer.reset()
    }

    override fun doFrame(frameTimeNanos: Long) {
        choreographerPosted = false
        if (!isAttachedToWindow || !animateEnabled) {
            pacer.reset()
            return
        }
        val decision = pacer.onFrame(
            frameTimeNanos = frameTimeNanos,
            nowNanos = System.nanoTime(),
            maxDtSec = 0.065f,
        )
        if (decision.shouldStep) {
            sim.step(decision.stepDtSec.toDouble().coerceIn(0.008, 0.065), hasDolphin = showDolphin)
            val nextX = sim.crestNormX.toFloat()
            val nextY = sim.crestNormY.toFloat()
            val dx = nextX - lastReportedCrestX
            val dy = nextY - lastReportedCrestY
            if (dx * dx + dy * dy > 1e-6f) {
                lastReportedCrestX = nextX
                lastReportedCrestY = nextY
                onCrestAnchor?.invoke(nextX, nextY)
            }
            invalidate()
        }
        if (isAttachedToWindow && animateEnabled) {
            choreographerPosted = true
            Choreographer.getInstance().postFrameCallbackDelayed(this, decision.nextDelayMs)
        }
    }

    override fun onDraw(canvas: AndroidCanvas) {
        if (animateEnabled && !choreographerPosted && isAttachedToWindow) {
            syncChoreographer()
        }
        val wPx = width
        val hPx = height
        if (wPx <= 0 || hPx <= 0) return
        val wDp = wPx / densityScale
        val hDp = hPx / densityScale
        val save = canvas.save()
        canvas.scale(densityScale, densityScale)
        paintDolphinReefDp(
            canvas = canvas,
            width = wDp,
            height = hDp,
            sim = sim,
            scratch = scratch,
            backdrop = backdropBitmap?.takeIf { !it.isRecycled },
            reefFloor = reefFloorBitmap?.takeIf { !it.isRecycled },
            showDolphin = showDolphin,
            animate = animateEnabled,
        )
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
 * 1:1 Android Native port of `DolphinReefScene` from `lib/presentation/widgets/dolphin_reef_scene.dart`.
 * Capped at 24 fps via native `Choreographer` and strictly hibernates (0 fps) when `animate == false`.
 */
@Composable
fun DolphinReefScene(
    animate: Boolean,
    hasDolphinSong: Boolean,
    badgeLabel: String,
    songTitle: String,
    songSubtitle: String,
    tapHint: String,
    isLoopingCurrent: Boolean,
    onDolphinTap: (() -> Unit)?,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val view = LocalView.current
    val density = LocalDensity.current

    val sim = remember { DolphinReefSimulation() }
    val scratch = remember { DolphinReefDrawScratch() }

    var backdropBitmap by remember { mutableStateOf<Bitmap?>(null) }
    var reefFloorBitmap by remember { mutableStateOf<Bitmap?>(null) }
    var bakedFloorW by remember { mutableIntStateOf(0) }
    var bakedFloorH by remember { mutableIntStateOf(0) }
    var crestAnchor by remember { mutableStateOf(Offset(0.50f, 0.27f)) }
    var lastSongTitle by remember { mutableStateOf(songTitle) }
    var reefViewRef by remember { mutableStateOf<DolphinReefCanvasView?>(null) }

    LaunchedEffect(Unit) {
        backdropBitmap = DolphinReefBackdropCache.load(context)
        reefViewRef?.requestRedraw()
    }

    LaunchedEffect(songTitle, hasDolphinSong) {
        if (lastSongTitle != songTitle && hasDolphinSong) {
            sim.triggerDolphinSurge(gentle = true)
            reefViewRef?.requestRedraw()
        }
        lastSongTitle = songTitle
    }

    DisposableEffect(Unit) {
        onDispose {
            reefFloorBitmap?.recycle()
            reefFloorBitmap = null
        }
    }

    val currentAnimate by rememberUpdatedState(animate)
    val currentHasDolphin by rememberUpdatedState(hasDolphinSong)
    val currentOnDolphinTap by rememberUpdatedState(onDolphinTap)

    fun triggerDolphinPlay() {
        val tapCallback = currentOnDolphinTap
        if (!currentHasDolphin || tapCallback == null) return
        if (currentAnimate) {
            sim.addRipple(sim.dolphinNormX, sim.dolphinNormY, strong = true)
            sim.triggerDolphinSurge(gentle = false)
            reefViewRef?.requestRedraw()
        }
        view.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
        tapCallback.invoke()
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .background(Brush.verticalGradient(ReefDepthColors)),
    ) {
        val densityVal = density.density.coerceAtLeast(1f)
        val widthPx = with(density) { maxWidth.toPx() }.coerceAtLeast(1f)
        val heightPx = with(density) { maxHeight.toPx() }.coerceAtLeast(1f)
        val widthDpInt = (widthPx / densityVal).roundToInt().coerceIn(240, 900)
        val heightFloorDpInt = ((heightPx / densityVal) * 0.36f).roundToInt().coerceIn(160, 460)

        LaunchedEffect(widthDpInt, heightFloorDpInt) {
            if (abs(bakedFloorW - widthDpInt) >= 4 || abs(bakedFloorH - heightFloorDpInt) >= 4 || reefFloorBitmap == null) {
                val baked = withContext(Dispatchers.Default) {
                    bakeStaticCoralReefFloorDp(widthDpInt, heightFloorDpInt)
                }
                val old = reefFloorBitmap
                reefFloorBitmap = baked
                bakedFloorW = widthDpInt
                bakedFloorH = heightFloorDpInt
                old?.recycle()
                reefViewRef?.requestRedraw()
            }
        }

        val hitRadiusPx = with(density) { 110.dp.toPx() }

        Box(
            modifier = Modifier
                .fillMaxSize()
                .pointerInput(widthPx, heightPx) {
                    detectTapGestures { offset ->
                        val nx = (offset.x / widthPx).toDouble().coerceIn(0.0, 1.0)
                        val ny = (offset.y / heightPx).toDouble().coerceIn(0.0, 1.0)
                        if (currentHasDolphin && currentOnDolphinTap != null) {
                            val dx = ((nx - sim.dolphinNormX) * widthPx).toFloat()
                            val dy = ((ny - sim.dolphinNormY) * heightPx).toFloat()
                            if (dx * dx + dy * dy <= hitRadiusPx * hitRadiusPx) {
                                triggerDolphinPlay()
                                return@detectTapGestures
                            }
                        }
                        if (currentAnimate) {
                            sim.addRipple(nx, ny, strong = false)
                            sim.scatterFishAround(nx, ny)
                            view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                            reefViewRef?.requestRedraw()
                        }
                    }
                },
        ) {
            AndroidView(
                modifier = Modifier.fillMaxSize(),
                factory = { ctx ->
                    DolphinReefCanvasView(ctx, sim, scratch).also { v ->
                        reefViewRef = v
                    }
                },
                update = { v ->
                    reefViewRef = v
                    v.updateState(
                        animate = animate,
                        hasDolphin = hasDolphinSong,
                        density = densityVal,
                        backdrop = backdropBitmap,
                        reefFloor = reefFloorBitmap,
                        crestCallback = { nx, ny -> crestAnchor = Offset(nx, ny) },
                    )
                },
                onRelease = { v ->
                    if (reefViewRef === v) reefViewRef = null
                    v.updateState(false, hasDolphinSong, densityVal, null, null) { _, _ -> }
                },
            )

            if (hasDolphinSong) {
                val maxCardWidthDp = (this@BoxWithConstraints.maxWidth - 44.dp).coerceIn(210.dp, 320.dp)
                val maxCardWidthPx = with(density) { maxCardWidthDp.toPx() }
                val edgePadPx = with(density) { 18.dp.toPx() }
                val minCyPx = with(density) { 112.dp.toPx() }
                val maxCyPx = max(minCyPx, heightPx - with(density) { 220.dp.toPx() })
                val crestHalfH = with(density) { 58.dp.toPx() }

                // Read `crestAnchor` strictly inside `.offset { ... }` layout phase (0 recompositions/sec!)
                Box(
                    modifier = Modifier
                        .offset {
                            val anchor = crestAnchor
                            val cx = (anchor.x * widthPx).coerceIn(
                                maxCardWidthPx * 0.5f + edgePadPx,
                                max(maxCardWidthPx * 0.5f + edgePadPx, widthPx - maxCardWidthPx * 0.5f - edgePadPx),
                            )
                            val cy = (anchor.y * heightPx).coerceIn(minCyPx, maxCyPx)
                            IntOffset((cx - maxCardWidthPx * 0.5f).roundToInt(), (cy - crestHalfH).roundToInt())
                        }
                        .width(maxCardWidthDp),
                ) {
                    AnimatedContent(
                        targetState = "$songTitle|$badgeLabel|$songSubtitle",
                        transitionSpec = {
                            (fadeIn(tween(360)) + scaleIn(tween(360), initialScale = 0.94f)) togetherWith
                                fadeOut(tween(240))
                        },
                        label = "dolphinSongCrest",
                    ) {
                        val crestShape = RoundedCornerShape(22.dp)
                        Surface(
                            shape = crestShape,
                            color = Color.Transparent,
                            border = BorderStroke(1.1.dp, Color(0xFF66F0EA).copy(alpha = 0.45f)),
                            modifier = Modifier
                                .shadow(
                                    elevation = 14.dp,
                                    shape = crestShape,
                                    ambientColor = Color(0xFF39D7E8),
                                    spotColor = Color(0xFF39D7E8),
                                )
                                .clip(crestShape)
                                .background(
                                    Brush.linearGradient(
                                        listOf(
                                            Color(0xFF0A3254).copy(alpha = 0.66f),
                                            Color(0xFF051A30).copy(alpha = 0.78f),
                                        ),
                                    ),
                                )
                                .clickable { triggerDolphinPlay() },
                        ) {
                            Column(
                                horizontalAlignment = Alignment.CenterHorizontally,
                                modifier = Modifier.padding(start = 16.dp, top = 11.dp, end = 16.dp, bottom = 12.dp),
                            ) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    val dotColor = if (isLoopingCurrent) Color(0xFFFFD166) else Color(0xFF5CF5E8)
                                    Box(
                                        modifier = Modifier
                                            .size(7.dp)
                                            .shadow(6.dp, CircleShape, ambientColor = dotColor, spotColor = dotColor)
                                            .background(dotColor, CircleShape),
                                    )
                                    Spacer(Modifier.width(7.dp))
                                    Text(
                                        text = badgeLabel.uppercase(),
                                        style = MaterialTheme.typography.labelSmall.copy(
                                            color = Color(0xFF9DF7F2),
                                            letterSpacing = 1.8.sp,
                                            fontWeight = FontWeight.Bold,
                                            fontSize = 10.5.sp,
                                        ),
                                    )
                                }
                                Spacer(Modifier.height(6.dp))
                                Text(
                                    text = songTitle,
                                    textAlign = TextAlign.Center,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                    style = MaterialTheme.typography.titleMedium.copy(
                                        color = Color(0xFFF2FBFF),
                                        fontWeight = FontWeight.Bold,
                                        lineHeight = 20.sp,
                                        shadow = Shadow(color = Color(0x99021120), blurRadius = 8f),
                                    ),
                                )
                                Spacer(Modifier.height(4.dp))
                                Text(
                                    text = songSubtitle,
                                    textAlign = TextAlign.Center,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    style = MaterialTheme.typography.bodySmall.copy(
                                        color = Color(0xB8C5E8F8),
                                    ),
                                )
                                if (tapHint.isNotEmpty()) {
                                    Spacer(Modifier.height(5.dp))
                                    Text(
                                        text = tapHint,
                                        textAlign = TextAlign.Center,
                                        style = MaterialTheme.typography.labelSmall.copy(
                                            color = Color(0x907CE9EE),
                                            fontSize = 10.5.sp,
                                        ),
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/**
 * Renders the full Dolphin Reef scene strictly in **logical dp** (matching Flutter's `Size`),
 * wrapped in `canvas.scale(density, density)` by `DolphinReefCanvasView.onDraw`.
 */
private fun paintDolphinReefDp(
    canvas: AndroidCanvas,
    width: Float,
    height: Float,
    sim: DolphinReefSimulation,
    scratch: DolphinReefDrawScratch,
    backdrop: Bitmap?,
    reefFloor: Bitmap?,
    showDolphin: Boolean,
    animate: Boolean,
) {
    if (width <= 0f || height <= 0f) return
    val t = sim.time
    val reveal = if (animate) easeOutCubic(sim.reveal) else 1.0

    // 1. Seamless anime ocean backdrop + depth veil.
    if (backdrop != null) {
        val imgW = backdrop.width.toFloat()
        val imgH = backdrop.height.toFloat()
        val imgAspect = imgW / imgH
        val viewAspect = width / height
        if (imgAspect > viewAspect) {
            val cropW = imgH * viewAspect
            val drift = (sin(t * 0.16) * (imgW - cropW) * 0.08).toFloat()
            val left = ((imgW - cropW) * 0.5f + drift).coerceIn(0f, max(0f, imgW - cropW))
            scratch.srcRect.set(left.roundToInt(), 0, (left + cropW).roundToInt(), backdrop.height)
        } else {
            val cropH = imgW / viewAspect
            val top = ((imgH - cropH) * 0.22f).coerceIn(0f, max(0f, imgH - cropH))
            scratch.srcRect.set(0, top.roundToInt(), backdrop.width, (top + cropH).roundToInt())
        }
        scratch.dstRect.set(0f, 0f, width, height)
        scratch.bmpPaint.alpha = (0.76 * reveal * 255.0).roundToInt().coerceIn(0, 255)
        canvas.drawBitmap(backdrop, scratch.srcRect, scratch.dstRect, scratch.bmpPaint)
    }

    scratch.fillPaint.shader = LinearGradient(
        0f,
        0f,
        0f,
        height,
        intArrayOf(0x28062A4C, 0x40051F3B, 0x6E041428, 0xC2020B17.toInt()),
        floatArrayOf(0f, 0.35f, 0.72f, 1f),
        Shader.TileMode.CLAMP,
    )
    canvas.drawRect(0f, 0f, width, height, scratch.fillPaint)
    scratch.fillPaint.shader = null

    // 2. Drifting volumetric sunlight god-rays.
    val baseRayAlpha = 0.085 * reveal
    if (baseRayAlpha > 0.002) {
        val ox = width * 0.68f
        val oy = -height * 0.06f
        for (i in 0 until 5) {
            val sway = sin(t * (0.35 + i * 0.09) + i * 1.3) * 0.035
            val spreadLeft = -0.34 + i * 0.13 + sway
            val spreadRight = spreadLeft + 0.085 + (i % 2) * 0.03
            val pulse = 0.72 + 0.28 * sin(t * 0.6 + i * 1.9)
            scratch.path.reset()
            scratch.path.moveTo(ox, oy)
            scratch.path.lineTo((width * (0.5 + spreadLeft * 1.7)).toFloat(), height * 0.86f)
            scratch.path.lineTo((width * (0.5 + spreadRight * 1.7)).toFloat(), height * 0.86f)
            scratch.path.close()
            scratch.fillPaint.shader = LinearGradient(
                ox,
                oy,
                (width * (0.5 + spreadLeft)).toFloat(),
                height * 0.82f,
                intArrayOf(
                    argb(0x9DF8FF, baseRayAlpha * pulse),
                    argb(0x47DCEB, baseRayAlpha * 0.42 * pulse),
                    0x0047DCEB,
                ),
                floatArrayOf(0f, 0.45f, 1f),
                Shader.TileMode.CLAMP,
            )
            canvas.drawPath(scratch.path, scratch.fillPaint)
        }
        scratch.fillPaint.shader = null
    }

    // 3. Far-layer tropical fish (behind dolphin).
    val fishAlpha = ((reveal - 0.18) / 0.65).coerceIn(0.0, 1.0)
    if (fishAlpha > 0.01) {
        for (fish in sim.fishes) {
            if (fish.depth < 0.66) {
                paintTropicalFishDp(canvas, width, height, fish, t, fishAlpha, scratch)
            }
        }
    }

    // 4. Pre-baked coral reef garden + swaying kelp.
    val reefAlpha = ((reveal - 0.08) / 0.58).coerceIn(0.0, 1.0)
    if (reefAlpha > 0.01) {
        val floorTop = height * 0.64f
        if (reefFloor != null) {
            scratch.srcRect.set(0, 0, reefFloor.width, reefFloor.height)
            scratch.dstRect.set(0f, floorTop, width, height)
            scratch.bmpPaint.alpha = (reefAlpha * 255.0).roundToInt().coerceIn(0, 255)
            canvas.drawBitmap(reefFloor, scratch.srcRect, scratch.dstRect, scratch.bmpPaint)
        }
        val kelpColors = intArrayOf(0x1BB8A8, 0x2CD6C4, 0xFF7AA2, 0x46D9F2)
        for (i in 0 until 10) {
            val isLeft = i < 5
            val frac = if (isLeft) (0.02 + i * 0.042) else (0.78 + (i - 5) * 0.045)
            val baseX = (width * frac).toFloat()
            val baseY = height + 6f
            val bladeH = height * (0.12f + (i % 3) * 0.042f)
            val sway = (sin(t * (1.25 + (i % 3) * 0.25) + i * 0.9) * 14.0).toFloat()
            scratch.path.reset()
            scratch.path.moveTo(baseX - 4.5f, baseY)
            scratch.path.quadTo(baseX + sway * 0.55f - 3f, baseY - bladeH * 0.55f, baseX + sway, baseY - bladeH)
            scratch.path.quadTo(baseX + sway * 0.55f + 4f, baseY - bladeH * 0.52f, baseX + 4.5f, baseY)
            scratch.path.close()
            val col = kelpColors[i % kelpColors.size]
            scratch.fillPaint.shader = LinearGradient(
                baseX,
                baseY,
                baseX + sway,
                baseY - bladeH,
                argb(col, 0.22 * reefAlpha),
                argb(col, 0.62 * reefAlpha),
                Shader.TileMode.CLAMP,
            )
            canvas.drawPath(scratch.path, scratch.fillPaint)
        }
        scratch.fillPaint.shader = null
    }

    // 5. Ambient bubbles & dolphin wake bubbles.
    paintReefBubblesDp(canvas, width, height, sim.bubbles, reveal * 0.85, scratch)
    paintReefBubblesDp(canvas, width, height, sim.wakeBubbles, reveal, scratch)

    // 6. Hero Articulated Bottlenose Dolphin + luminous song tether!
    val dolphinAlpha = ((reveal - 0.25) / 0.65).coerceIn(0.0, 1.0)
    if (showDolphin && dolphinAlpha > 0.01) {
        val dx = (sim.dolphinNormX * width).toFloat()
        val dy = (sim.dolphinNormY * height).toFloat() - 20f
        val cx = (sim.crestNormX * width).toFloat()
        val cy = (sim.crestNormY * height).toFloat() + 46f
        val midX = (dx + cx) * 0.5f
        val midY = (dy + cy) * 0.5f + 8f
        scratch.path.reset()
        scratch.path.moveTo(dx, dy)
        scratch.path.quadTo(midX, midY, cx, cy)
        scratch.strokePaint.strokeWidth = 1.6f
        scratch.strokePaint.strokeCap = Paint.Cap.ROUND
        scratch.strokePaint.shader = LinearGradient(
            dx,
            dy,
            cx,
            cy,
            argb(0x7AF7FF, 0.42 * dolphinAlpha),
            argb(0x47DCEB, 0.18 * dolphinAlpha),
            Shader.TileMode.CLAMP,
        )
        canvas.drawPath(scratch.path, scratch.strokePaint)
        scratch.strokePaint.shader = null

        paintArticulatedDolphinDp(canvas, width, height, sim, t, dolphinAlpha, scratch)
    }

    // 7. Near-layer vibrant reef fish swimming across foreground.
    if (fishAlpha > 0.01) {
        for (fish in sim.fishes) {
            if (fish.depth >= 0.66) {
                paintTropicalFishDp(canvas, width, height, fish, t, fishAlpha, scratch)
            }
        }
    }

    // 8. Interactive water touch ripples.
    for (r in sim.ripples) {
        val p = (r.age / 1.15).coerceIn(0.0, 1.0)
        val ease = easeOutCubic(p)
        val maxR = if (r.strong) 125.0 else 82.0
        val radius = (12.0 + ease * maxR).toFloat()
        val a = (1.0 - p) * (if (r.strong) 0.55 else 0.36)
        scratch.strokePaint.strokeWidth = if (r.strong) 2.2f else 1.4f
        scratch.strokePaint.color = argb(0x8CF8FF, a)
        canvas.drawCircle((r.x * width).toFloat(), (r.y * height).toFloat(), radius, scratch.strokePaint)
    }
}

private val DOLPHIN_X_FRAC = floatArrayOf(0.52f, 0.42f, 0.31f, 0.18f, 0.04f, -0.10f, -0.24f, -0.36f, -0.45f, -0.52f)
private val DOLPHIN_DORSAL_HALF = floatArrayOf(0.012f, 0.036f, 0.095f, 0.122f, 0.126f, 0.108f, 0.076f, 0.045f, 0.024f, 0.013f)
private val DOLPHIN_VENTRAL_HALF = floatArrayOf(0.010f, 0.028f, 0.068f, 0.096f, 0.104f, 0.088f, 0.058f, 0.034f, 0.020f, 0.012f)

private fun paintArticulatedDolphinDp(
    canvas: AndroidCanvas,
    width: Float,
    height: Float,
    sim: DolphinReefSimulation,
    t: Double,
    alpha: Double,
    s: DolphinReefDrawScratch,
) {
    val cx = (sim.dolphinNormX * width).toFloat()
    val cy = (sim.dolphinNormY * height).toFloat()
    val bodyLen = (width * 0.44f).coerceIn(150f, 220f)
    val scaleX = if (abs(sim.dolphinFlipSign) < 0.14) {
        if (sim.dolphinFlipSign >= 0.0) 0.14f else -0.14f
    } else {
        sim.dolphinFlipSign.toFloat()
    }

    canvas.save()
    canvas.translate(cx, cy)
    canvas.scale(scaleX, 1f)
    canvas.rotate(Math.toDegrees(sim.dolphinPitchRad).toFloat())

    // Soft bioluminescent aura.
    s.ovalRect.set(
        -bodyLen * 0.04f - bodyLen * 0.59f,
        -bodyLen * 0.24f,
        -bodyLen * 0.04f + bodyLen * 0.59f,
        bodyLen * 0.24f,
    )
    s.fillPaint.shader = RadialGradient(
        -bodyLen * 0.02f,
        -4f,
        bodyLen * 0.58f,
        intArrayOf(
            argb(0x6EF5FF, (0.17 + sim.dolphinSurge * 0.12) * alpha),
            argb(0x28A4D6, 0.06 * alpha),
            0x0028A4D6,
        ),
        floatArrayOf(0f, 0.52f, 1f),
        Shader.TileMode.CLAMP,
    )
    canvas.drawOval(s.ovalRect, s.fillPaint)
    s.fillPaint.shader = null

    // 10-station articulated dolphin spine.
    for (i in 0 until 10) {
        val u = i / 9.0
        val flexAmp = bodyLen * 0.078 * u.pow(1.72)
        val dy = sin(sim.dolphinTailPhase - u * 3.15) * flexAmp
        s.spineX[i] = DOLPHIN_X_FRAC[i] * bodyLen
        s.spineY[i] = dy.toFloat()
        s.upperX[i] = s.spineX[i]
        s.upperY[i] = s.spineY[i] - DOLPHIN_DORSAL_HALF[i] * bodyLen
        s.lowerX[i] = s.spineX[i]
        s.lowerY[i] = s.spineY[i] + DOLPHIN_VENTRAL_HALF[i] * bodyLen
    }

    // Far pectoral flipper.
    val pBaseX = s.spineX[3]
    val pBaseY = s.spineY[3]
    s.path.reset()
    s.path.moveTo(pBaseX + bodyLen * 0.01f, pBaseY + bodyLen * 0.045f)
    s.path.quadTo(pBaseX - bodyLen * 0.05f, pBaseY + bodyLen * 0.145f, pBaseX - bodyLen * 0.125f, pBaseY + bodyLen * 0.155f)
    s.path.quadTo(pBaseX - bodyLen * 0.08f, pBaseY + bodyLen * 0.095f, pBaseX - bodyLen * 0.04f, pBaseY + bodyLen * 0.055f)
    s.path.close()
    s.fillPaint.color = argb(0x144A75, 0.90 * alpha)
    canvas.drawPath(s.path, s.fillPaint)

    // Sweeping horizontal cetacean tail flukes.
    val tailTipX = s.spineX[9]
    val tailTipY = s.spineY[9]
    val tailAngle = atan2((tailTipY - s.spineY[7]).toDouble(), (tailTipX - s.spineX[7]).toDouble())
    val flukeBeat = cos(sim.dolphinTailPhase - 3.15)
    canvas.save()
    canvas.translate(tailTipX, tailTipY)
    canvas.rotate(Math.toDegrees(tailAngle - PI).toFloat())
    val flukeSpan = (bodyLen * (0.145 + abs(flukeBeat) * 0.025)).toFloat()
    s.path.reset()
    s.path.moveTo(bodyLen * 0.015f, 0f)
    s.path.quadTo(-bodyLen * 0.045f, -flukeSpan * 0.58f, -bodyLen * 0.115f, -flukeSpan)
    s.path.quadTo(-bodyLen * 0.085f, -flukeSpan * 0.25f, -bodyLen * 0.055f, 0f)
    s.path.quadTo(-bodyLen * 0.085f, flukeSpan * 0.25f, -bodyLen * 0.115f, flukeSpan)
    s.path.quadTo(-bodyLen * 0.045f, flukeSpan * 0.58f, bodyLen * 0.015f, 0f)
    s.path.close()
    s.fillPaint.shader = LinearGradient(
        0f,
        -flukeSpan,
        -bodyLen * 0.10f,
        flukeSpan,
        intArrayOf(argb(0x47ACE2, 0.96 * alpha), argb(0x1D6294, 0.96 * alpha), argb(0x6CDCF7, 0.90 * alpha)),
        floatArrayOf(0f, 0.55f, 1f),
        Shader.TileMode.CLAMP,
    )
    canvas.drawPath(s.path, s.fillPaint)
    s.fillPaint.shader = null
    canvas.restore()

    // Curved dorsal fin on spine[4..5].
    val dFrontX = s.spineX[4]
    val dFrontY = s.spineY[4]
    val dBackX = s.spineX[5]
    val dBackY = s.spineY[5]
    s.path.reset()
    s.path.moveTo(dFrontX + bodyLen * 0.045f, dFrontY - bodyLen * 0.105f)
    s.path.cubicTo(
        dFrontX - bodyLen * 0.015f,
        dFrontY - bodyLen * 0.245f,
        dBackX - bodyLen * 0.075f,
        dBackY - bodyLen * 0.255f,
        dBackX - bodyLen * 0.095f,
        dBackY - bodyLen * 0.225f,
    )
    s.path.quadTo(
        dBackX - bodyLen * 0.035f,
        dBackY - bodyLen * 0.145f,
        dBackX - bodyLen * 0.03f,
        dBackY - bodyLen * 0.082f,
    )
    s.path.close()
    s.fillPaint.shader = LinearGradient(
        dFrontX,
        dFrontY - bodyLen * 0.25f,
        dBackX,
        dBackY - bodyLen * 0.06f,
        argb(0x67CEF7, 0.96 * alpha),
        argb(0x1C5F90, 0.96 * alpha),
        Shader.TileMode.CLAMP,
    )
    canvas.drawPath(s.path, s.fillPaint)
    s.fillPaint.shader = null

    // Body silhouette along upper/lower spline.
    s.bodyPath.reset()
    s.bodyPath.moveTo(s.spineX[0] + bodyLen * 0.035f, s.spineY[0] + 1f)
    for (i in 0 until 9) {
        val midX = (s.upperX[i] + s.upperX[i + 1]) * 0.5f
        val midY = (s.upperY[i] + s.upperY[i + 1]) * 0.5f
        s.bodyPath.quadTo(s.upperX[i], s.upperY[i], midX, midY)
    }
    s.bodyPath.lineTo(s.upperX[9], s.upperY[9])
    s.bodyPath.lineTo(s.lowerX[9], s.lowerY[9])
    for (i in 9 downTo 1) {
        val midX = (s.lowerX[i] + s.lowerX[i - 1]) * 0.5f
        val midY = (s.lowerY[i] + s.lowerY[i - 1]) * 0.5f
        s.bodyPath.quadTo(s.lowerX[i], s.lowerY[i], midX, midY)
    }
    s.bodyPath.quadTo(s.lowerX[0], s.lowerY[0], s.spineX[0] + bodyLen * 0.035f, s.spineY[0] + 1f)
    s.bodyPath.close()

    s.fillPaint.shader = LinearGradient(
        0f,
        -bodyLen * 0.16f,
        0f,
        bodyLen * 0.14f,
        intArrayOf(
            argb(0x7BE0FF, 0.98 * alpha),
            argb(0x399AD1, 0.98 * alpha),
            argb(0x1D6294, 0.98 * alpha),
            argb(0xC2F3FF, 0.96 * alpha),
        ),
        floatArrayOf(0f, 0.34f, 0.64f, 1f),
        Shader.TileMode.CLAMP,
    )
    canvas.drawPath(s.bodyPath, s.fillPaint)
    s.fillPaint.shader = null

    // Counter-shaded moonlight belly + living caustic dorsal shimmer (clipped to body).
    canvas.save()
    canvas.clipPath(s.bodyPath)
    s.subPath.reset()
    s.subPath.moveTo(s.spineX[0] + bodyLen * 0.04f, s.spineY[0] + 2f)
    for (i in 1 until 9) {
        val u = i / 9.0
        val seamY = s.spineY[i] + bodyLen * (0.015 + 0.018 * sin(u * PI)).toFloat()
        s.subPath.lineTo(s.spineX[i], seamY)
    }
    s.subPath.lineTo(s.lowerX[9], s.lowerY[9] + 6f)
    for (i in 9 downTo 0) {
        s.subPath.lineTo(s.lowerX[i], s.lowerY[i] + 4f)
    }
    s.subPath.close()
    s.fillPaint.shader = LinearGradient(
        0f,
        0f,
        0f,
        bodyLen * 0.12f,
        argb(0xC8F6FF, 0.88 * alpha),
        argb(0xF0FCFF, 0.96 * alpha),
        Shader.TileMode.CLAMP,
    )
    canvas.drawPath(s.subPath, s.fillPaint)
    s.fillPaint.shader = null

    val shimmerShift = (sin(t * 1.9) * bodyLen * 0.08).toFloat()
    s.subPath.reset()
    s.subPath.moveTo(s.upperX[2] + shimmerShift * 0.4f, s.upperY[2] + 3f)
    s.subPath.quadTo(
        s.upperX[4] + shimmerShift,
        s.upperY[4] + 6f,
        s.upperX[6] + shimmerShift * 0.5f,
        s.upperY[6] + 4f,
    )
    s.strokePaint.strokeWidth = 4.2f
    s.strokePaint.strokeCap = Paint.Cap.ROUND
    s.strokePaint.color = argb(0xD8FFFF, 0.48 * alpha)
    canvas.drawPath(s.subPath, s.strokePaint)
    canvas.restore()

    // Near pectoral flipper.
    s.path.reset()
    s.path.moveTo(pBaseX + bodyLen * 0.045f, pBaseY + bodyLen * 0.035f)
    s.path.cubicTo(
        pBaseX - bodyLen * 0.02f,
        pBaseY + bodyLen * 0.165f,
        pBaseX - bodyLen * 0.135f,
        pBaseY + bodyLen * 0.215f,
        pBaseX - bodyLen * 0.165f,
        pBaseY + bodyLen * 0.195f,
    )
    s.path.quadTo(
        pBaseX - bodyLen * 0.085f,
        pBaseY + bodyLen * 0.115f,
        pBaseX - bodyLen * 0.03f,
        pBaseY + bodyLen * 0.055f,
    )
    s.path.close()
    s.fillPaint.shader = LinearGradient(
        pBaseX,
        pBaseY + bodyLen * 0.04f,
        pBaseX - bodyLen * 0.15f,
        pBaseY + bodyLen * 0.20f,
        argb(0x4BB6E8, 0.96 * alpha),
        argb(0x1A5A89, 0.96 * alpha),
        Shader.TileMode.CLAMP,
    )
    canvas.drawPath(s.path, s.fillPaint)
    s.fillPaint.shader = null

    // Friendly bottlenose smile & eye.
    s.path.reset()
    s.path.moveTo(s.spineX[0] + bodyLen * 0.025f, s.spineY[0] + 2.5f)
    s.path.quadTo(
        s.spineX[1] + bodyLen * 0.01f,
        s.spineY[1] + bodyLen * 0.025f,
        s.spineX[2] + bodyLen * 0.02f,
        s.spineY[2] + bodyLen * 0.012f,
    )
    s.strokePaint.strokeWidth = 1.4f
    s.strokePaint.strokeCap = Paint.Cap.ROUND
    s.strokePaint.color = argb(0x0E3859, 0.72 * alpha)
    canvas.drawPath(s.path, s.strokePaint)

    val eyeX = s.spineX[2] + bodyLen * 0.015f
    val eyeY = s.spineY[2] - bodyLen * 0.012f
    s.fillPaint.color = argb(0x061B2E, 0.95 * alpha)
    canvas.drawCircle(eyeX, eyeY, bodyLen * 0.017f, s.fillPaint)
    s.fillPaint.color = argb(0xFFFFFF, 0.92 * alpha)
    canvas.drawCircle(eyeX + bodyLen * 0.005f, eyeY - bodyLen * 0.005f, bodyLen * 0.006f, s.fillPaint)

    canvas.restore()
}

private fun paintTropicalFishDp(
    canvas: AndroidCanvas,
    width: Float,
    height: Float,
    fish: ReefFish,
    t: Double,
    revealAlpha: Double,
    s: DolphinReefDrawScratch,
) {
    val bob = sin(t * fish.bobFreq + fish.phase * 0.2) * fish.bobAmp
    val px = (fish.x * width).toFloat()
    val py = ((fish.y + bob) * height).toFloat()
    val len = (24.0 * fish.sizeScale).toFloat()
    val h = len * 0.56f
    val tailWag = (sin(fish.phase) * len * 0.18).toFloat()
    val depthAlpha = (0.48 + fish.depth * 0.50) * revealAlpha

    canvas.save()
    canvas.translate(px, py)
    canvas.scale(fish.dir.toFloat(), 1f)
    val pitch = (fish.vyBoost * 1.4 + cos(t * fish.bobFreq + fish.phase * 0.2) * 0.09).coerceIn(-0.35, 0.35)
    canvas.rotate(Math.toDegrees(pitch).toFloat())

    val primaryRgb: Int
    val secondaryRgb: Int
    val stripeRgb: Int
    val tailRgb: Int
    when (fish.species) {
        ReefFishSpecies.CLOWNFISH -> {
            primaryRgb = 0xFF7235; secondaryRgb = 0xFF9E44; stripeRgb = 0xF6FBFF; tailRgb = 0xFF5E28
        }
        ReefFishSpecies.BLUE_TANG -> {
            primaryRgb = 0x2882FF; secondaryRgb = 0x144EC8; stripeRgb = 0x0A1D4D; tailRgb = 0xFFE14D
        }
        ReefFishSpecies.BUTTERFLYFISH -> {
            primaryRgb = 0xFFDF4A; secondaryRgb = 0xFFAF36; stripeRgb = 0x15294A; tailRgb = 0xFFF4A8
        }
        ReefFishSpecies.CORAL_ANTHIAS -> {
            primaryRgb = 0xFF5E9A; secondaryRgb = 0xFFB266; stripeRgb = 0xFFD8EC; tailRgb = 0xFF7AA8
        }
        ReefFishSpecies.AQUA_CHROMIS -> {
            primaryRgb = 0x3EF2E4; secondaryRgb = 0x1BA8D4; stripeRgb = 0xC8FFFF; tailRgb = 0x74FAFF
        }
    }

    // Caudal tail.
    s.path.reset()
    s.path.moveTo(-len * 0.36f, 0f)
    s.path.quadTo(-len * 0.62f, -h * 0.52f + tailWag * 0.6f, -len * 0.74f, -h * 0.62f + tailWag)
    s.path.quadTo(-len * 0.58f, tailWag * 0.4f, -len * 0.74f, h * 0.62f + tailWag)
    s.path.quadTo(-len * 0.62f, h * 0.52f + tailWag * 0.6f, -len * 0.36f, 0f)
    s.path.close()
    s.fillPaint.color = argb(tailRgb, 0.90 * depthAlpha)
    canvas.drawPath(s.path, s.fillPaint)

    // Dorsal fin.
    s.path.reset()
    s.path.moveTo(len * 0.14f, -h * 0.42f)
    s.path.quadTo(-len * 0.08f, -h * 0.92f, -len * 0.30f, -h * 0.30f)
    s.path.close()
    s.fillPaint.color = argb(secondaryRgb, 0.80 * depthAlpha)
    canvas.drawPath(s.path, s.fillPaint)

    // Teardrop body.
    s.bodyPath.reset()
    s.bodyPath.moveTo(len * 0.50f, 0f)
    s.bodyPath.quadTo(len * 0.16f, -h * 0.72f, -len * 0.42f, 0f)
    s.bodyPath.quadTo(len * 0.16f, h * 0.72f, len * 0.50f, 0f)
    s.bodyPath.close()
    s.fillPaint.shader = LinearGradient(
        len * 0.4f,
        -h * 0.5f,
        -len * 0.3f,
        h * 0.5f,
        argb(primaryRgb, depthAlpha),
        argb(secondaryRgb, depthAlpha),
        Shader.TileMode.CLAMP,
    )
    canvas.drawPath(s.bodyPath, s.fillPaint)
    s.fillPaint.shader = null

    // Signature markings clipped to body.
    canvas.save()
    canvas.clipPath(s.bodyPath)
    when (fish.species) {
        ReefFishSpecies.CLOWNFISH -> {
            s.fillPaint.color = argb(stripeRgb, 0.94 * depthAlpha)
            canvas.drawRect(len * 0.10f, -h, len * 0.23f, h, s.fillPaint)
            canvas.drawRect(-len * 0.16f, -h, -len * 0.04f, h, s.fillPaint)
        }
        ReefFishSpecies.BLUE_TANG, ReefFishSpecies.BUTTERFLYFISH -> {
            s.subPath.reset()
            s.subPath.moveTo(len * 0.25f, -h * 0.8f)
            s.subPath.quadTo(len * 0.05f, -h * 0.15f, -len * 0.24f, -h * 0.25f)
            s.subPath.lineTo(-len * 0.24f, -h * 0.8f)
            s.subPath.close()
            s.fillPaint.color = argb(stripeRgb, 0.78 * depthAlpha)
            canvas.drawPath(s.subPath, s.fillPaint)
        }
        else -> {
            s.ovalRect.set(
                len * 0.04f - len * 0.275f,
                -h * 0.22f - h * 0.13f,
                len * 0.04f + len * 0.275f,
                -h * 0.22f + h * 0.13f,
            )
            s.fillPaint.color = argb(stripeRgb, 0.42 * depthAlpha)
            canvas.drawOval(s.ovalRect, s.fillPaint)
        }
    }
    canvas.restore()

    // Eye & specular glint.
    val ex = len * 0.28f
    val ey = -h * 0.08f
    s.fillPaint.color = argb(0x041320, depthAlpha)
    canvas.drawCircle(ex, ey, len * 0.065f, s.fillPaint)
    s.fillPaint.color = argb(0xFFFFFF, 0.9 * depthAlpha)
    canvas.drawCircle(ex + len * 0.02f, ey - len * 0.02f, len * 0.024f, s.fillPaint)

    canvas.restore()
}

private fun paintReefBubblesDp(
    canvas: AndroidCanvas,
    width: Float,
    height: Float,
    list: List<ReefBubble>,
    alphaScale: Double,
    s: DolphinReefDrawScratch,
) {
    if (alphaScale <= 0.01) return
    s.strokePaint.strokeWidth = 0.9f
    for (b in list) {
        val a = (b.alpha * alphaScale).coerceIn(0.0, 1.0)
        if (a <= 0.01) continue
        val cx = (b.x * width).toFloat()
        val cy = (b.y * height).toFloat()
        val r = b.radius.toFloat()
        s.fillPaint.color = argb(0x9DF7FF, a * 0.22)
        canvas.drawCircle(cx, cy, r, s.fillPaint)
        s.strokePaint.color = argb(0xD6FFFF, a * 0.65)
        canvas.drawCircle(cx, cy, r, s.strokePaint)
        s.fillPaint.color = argb(0xFFFFFF, a * 0.75)
        canvas.drawCircle(cx - r * 0.3f, cy - r * 0.3f, r * 0.25f, s.fillPaint)
    }
}
