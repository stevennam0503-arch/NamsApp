package com.namsapp.lab.ui.ocean

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LightingColorFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.os.Build
import android.os.SystemClock
import android.view.Choreographer
import android.view.View
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color as ComposeColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.viewinterop.AndroidView
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Interactive controller mirroring `OceanEyeDemoController` in `nam.apk`.
 */
class OceanEyeNativeController {
    internal var onTap: ((Offset) -> Boolean)? = null
    internal var onTriggerTrash: (() -> Boolean)? = null

    fun triggerTap(localPosition: Offset): Boolean = onTap?.invoke(localPosition) == true

    fun triggerTrashNow(): Boolean = onTriggerTrash?.invoke() == true
}

/**
 * Pre-allocated native `android.graphics.Canvas` renderer for Ocean Eye — 0 GC allocations per frame!
 * Mirrors `_OceanSurfaceAndBoatPainter`, `_DemoSchoolAtlasPainter`, `_HookAndTrashPainter`,
 * `_DemoBlinkPainter`, and `_DemoBubbleAtlasPainter` 1:1 from `ocean_eye_demo_painters.dart`.
 *
 * CRITICAL DPI PARITY CONTRACT:
 * All coordinates (`w`, `h`, `top`, `boxW`, `boxH`) are strictly in **logical dp** (matching
 * Flutter's `Size`), and every native `View.onDraw(canvas)` wraps drawing in
 * `canvas.scale(density, density)` so fish size, mackerel stripes, fins, boat hull height,
 * Verlet line, steel hook, translucent plastic bag, eyelids, and below-eye bubbles match
 * `nam.apk` 1:1 at 3x–4x OLED densities!
 */
private class OceanEyeCanvasRenderer {
    // Shared reusable Paint / Path / Rect objects
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val linePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
    }
    private val ripplePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
    }
    private val atlasPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)

    private val srcRect = Rect()
    private val dstRect = RectF()

    private val bladePath = Path()
    private val oarPath = Path()
    private val boatPath = Path()
    private val shimmerPath = Path()
    private val linePath = Path()
    private val bagPath = Path()
    private val boatPts = FloatArray(24)

    // Eyelid paths
    private val upperPath = Path()
    private val lowerPath = Path()
    private val lensPath = Path()
    private val coverPath = Path().apply { fillType = Path.FillType.EVEN_ODD }

    // Static fishing hook paths (in logical dp)
    private val hookPath = Path().apply {
        moveTo(0f, 0f)
        lineTo(0f, 6.4f)
        cubicTo(0f, 10.6f, 5.6f, 10.6f, 5.6f, 6.2f)
        lineTo(5.6f, 3.8f)
        lineTo(4.1f, 5.3f)
    }
    private val hookGlintPath = Path().apply {
        moveTo(0.25f, 0.8f)
        lineTo(0.25f, 5.8f)
    }
    private val leadOval = RectF(-1.0f, -2.5f, 1.0f, -0.9f)

    // API 28+ HWUI batched `Canvas.drawVertices` buffers (3 draw calls total, 0 GC alloc/frame!).
    // `colors` arrays are allocated at 2x logical vertex count so even strict OEM `checkRange` ROMs
    // never throw on `drawVertices(vertexCount = quads * 8)`.
    private val useBatchedVertices = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
    private val quadIndices = OceanEyeSpriteBatcher.buildQuadIndices(OceanEyeSpriteBatcher.MAX_FISH_QUADS)
    private val atmoVerts = FloatArray(OceanEyeSpriteBatcher.MAX_ATMO_QUADS * 8)
    private val atmoTexs = FloatArray(OceanEyeSpriteBatcher.MAX_ATMO_QUADS * 8)
    private val atmoColors = IntArray(OceanEyeSpriteBatcher.MAX_ATMO_QUADS * 8)
    private val fishVerts = FloatArray(OceanEyeSpriteBatcher.MAX_FISH_QUADS * 8)
    private val fishTexs = FloatArray(OceanEyeSpriteBatcher.MAX_FISH_QUADS * 8)
    private val fishColors = IntArray(OceanEyeSpriteBatcher.MAX_FISH_QUADS * 8)
    private val bubVerts = FloatArray(OceanEyeSpriteBatcher.MAX_BUBBLE_QUADS * 8)
    private val bubTexs = FloatArray(OceanEyeSpriteBatcher.MAX_BUBBLE_QUADS * 8)
    private val bubColors = IntArray(OceanEyeSpriteBatcher.MAX_BUBBLE_QUADS * 8)
    private val fishBatchPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val moteBatchPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private var cachedFishShaderBitmap: Bitmap? = null
    private var cachedMoteShaderBitmap: Bitmap? = null

    private fun ensureFishBatchPaint(atlas: Bitmap): Paint {
        if (cachedFishShaderBitmap !== atlas) {
            cachedFishShaderBitmap = atlas
            fishBatchPaint.shader = BitmapShader(atlas, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
        }
        return fishBatchPaint
    }

    private fun ensureMoteBatchPaint(moteBmp: Bitmap): Paint {
        if (cachedMoteShaderBitmap !== moteBmp) {
            cachedMoteShaderBitmap = moteBmp
            moteBatchPaint.shader = BitmapShader(moteBmp, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
        }
        return moteBatchPaint
    }

    // Legacy API 26-27 fallback LightingColorFilters (derived 1:1 from OceanEyeSpriteBatcher RGB tables)
    private val nearFishFilters = Array(32) { idx ->
        LightingColorFilter(OceanEyeSpriteBatcher.NEAR_FISH_RGB[idx], 0)
    }
    private val deepFishFilters = Array(32) { idx ->
        LightingColorFilter(OceanEyeSpriteBatcher.DEEP_FISH_RGB[idx], 0)
    }
    private val bgFishFilters = Array(16) { idx ->
        LightingColorFilter(OceanEyeSpriteBatcher.BG_FISH_RGB[idx], 0)
    }
    private val atmoFilters = Array(OceanEyeSpriteBatcher.ATMO_RGB.size) { idx ->
        LightingColorFilter(OceanEyeSpriteBatcher.ATMO_RGB[idx], 0)
    }

    // 8 static local shaders for the translucent fluid plastic bag (exact RGBO match from nam.apk)
    private val bagHandleLeftShader = LinearGradient(
        2f, -7f, -9f, 0f,
        intArrayOf(argbF(0.22f, 196, 240, 252), argbF(0.08f, 94, 174, 208)),
        null, Shader.TileMode.CLAMP,
    )
    private val bagHandleRightShader = LinearGradient(
        6f, -7f, 0f, -2f,
        intArrayOf(argbF(0.28f, 224, 248, 255), argbF(0.10f, 110, 188, 220)),
        null, Shader.TileMode.CLAMP,
    )
    private val bagOuterShader = LinearGradient(
        8.5f, -5f, -9.5f, 12.5f,
        intArrayOf(
            argbF(0.38f, 226, 250, 255),
            argbF(0.14f, 136, 214, 240),
            argbF(0.16f, 82, 166, 206),
            argbF(0.24f, 28, 94, 138),
        ),
        floatArrayOf(0f, 0.38f, 0.72f, 1f),
        Shader.TileMode.CLAMP,
    )
    private val bagInnerLeftShader = LinearGradient(
        4.5f, -3f, -5.5f, 10.5f,
        intArrayOf(
            argbF(0.26f, 236, 252, 255),
            argbF(0.08f, 114, 198, 230),
            argbF(0.18f, 20, 74, 114),
        ),
        floatArrayOf(0f, 0.52f, 1f),
        Shader.TileMode.CLAMP,
    )
    private val bagInnerRightShader = LinearGradient(
        7.5f, -2.5f, 1f, 9.5f,
        intArrayOf(argbF(0.32f, 240, 253, 255), argbF(0.05f, 140, 218, 244)),
        null, Shader.TileMode.CLAMP,
    )
    private val bagFresnelTopShader = LinearGradient(
        0.5f, -4f, 8.4f, 4.2f,
        intArrayOf(
            argbF(0f, 216, 248, 255),
            argbF(0.62f, 244, 254, 255),
            argbF(0.32f, 202, 244, 255),
            argbF(0f, 196, 242, 255),
        ),
        floatArrayOf(0f, 0.38f, 0.78f, 1f),
        Shader.TileMode.CLAMP,
    )
    private val bagFresnelMidShader = LinearGradient(
        2.4f, -1.6f, 2.8f, 7.8f,
        intArrayOf(
            argbF(0f, 232, 252, 255),
            argbF(0.48f, 244, 254, 255),
            argbF(0f, 176, 232, 250),
        ),
        floatArrayOf(0f, 0.45f, 1f),
        Shader.TileMode.CLAMP,
    )
    private val bagFresnelBottomShader = LinearGradient(
        1.2f, 11.4f, 7.6f, 8.2f,
        intArrayOf(
            argbF(0f, 186, 236, 252),
            argbF(0.24f, 214, 246, 255),
            argbF(0f, 214, 246, 255),
        ),
        floatArrayOf(0f, 0.55f, 1f),
        Shader.TileMode.CLAMP,
    )

    // Size-cached boat shaders
    private var cachedBoatW = -1f
    private var cachedBoatH = -1f
    private var outerMistShader: Shader? = null
    private var midRefractionShader: Shader? = null
    private var coreHullShader: Shader? = null
    private var innerKeelShader: Shader? = null
    private var sunRimTopShader: Shader? = null
    private var waterShimmerShader: Shader? = null

    // Size-cached eyelid paints & paths
    private var cachedBlinkW = -1f
    private var cachedBlinkH = -1f
    private var cachedBlinkTop = -1f
    private var cachedBlinkBoxH = -1f
    private val lidPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val wideShadowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; color = 0x18030C18 }
    private val narrowShadowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; color = 0x38030C18 }
    private val creasePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND }
    private val upperLinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND }
    private val lowerLinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND }
    private val glintPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND }
    private val lowerGlowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND }
    private val corneaArcPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND }
    private val corneaGlintRPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND }
    private val upperCastShadowPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val vignettePaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val corneaArcPath = Path()
    private val corneaGlintRPath = Path()
    private val upperCastRect = RectF()
    private val fullEyeRect = RectF()

    private fun ensureBoatShaders(w: Float, h: Float, halfW: Float, boatH: Float, s: Float) {
        if (cachedBoatW == w && cachedBoatH == h && outerMistShader != null) return
        cachedBoatW = w
        cachedBoatH = h
        outerMistShader = RadialGradient(
            -halfW * 0.10f, 1.2f * s, max(halfW * 1.25f, 1f),
            intArrayOf(0x30031426, 0x1605213A, 0x0005213A),
            floatArrayOf(0f, 0.58f, 1f),
            Shader.TileMode.CLAMP,
        )
        midRefractionShader = LinearGradient(
            -halfW, boatH * 0.6f, halfW, -boatH * 0.5f,
            intArrayOf(0x4E031424, 0x4007253F, 0x260E4266),
            floatArrayOf(0f, 0.55f, 1f),
            Shader.TileMode.CLAMP,
        )
        coreHullShader = LinearGradient(
            -halfW, boatH * 0.55f, halfW, -boatH * 0.45f,
            intArrayOf(0xC8031222.toInt(), 0xB807243D.toInt(), 0x940F4062.toInt()),
            floatArrayOf(0f, 0.56f, 1f),
            Shader.TileMode.CLAMP,
        )
        innerKeelShader = LinearGradient(
            -halfW * 0.7f, 0f, halfW * 0.7f, 0f,
            intArrayOf(0x54010A14, 0x4202101E, 0x20051E34),
            floatArrayOf(0f, 0.55f, 1f),
            Shader.TileMode.CLAMP,
        )
        sunRimTopShader = LinearGradient(
            -halfW * 0.15f, -boatH * 0.48f, halfW * 0.88f, -boatH * 0.24f,
            intArrayOf(0x00A4F0FF, 0x76C8F8FF, 0x9CE8FEFF.toInt(), 0x00E8FEFF),
            floatArrayOf(0f, 0.35f, 0.78f, 1f),
            Shader.TileMode.CLAMP,
        )
        waterShimmerShader = LinearGradient(
            -halfW * 0.6f, boatH * 0.68f, halfW * 0.75f, boatH * 0.48f,
            intArrayOf(0x008EE6F8, 0x46B8F4FF, 0x66DCF9FF, 0x00DCF9FF),
            floatArrayOf(0f, 0.35f, 0.75f, 1f),
            Shader.TileMode.CLAMP,
        )
    }

    private fun ensureBlinkResources(w: Float, h: Float, top: Float, boxH: Float) {
        if (cachedBlinkW == w && cachedBlinkH == h && cachedBlinkTop == top && cachedBlinkBoxH == boxH) return
        cachedBlinkW = w
        cachedBlinkH = h
        cachedBlinkTop = top
        cachedBlinkBoxH = boxH

        val cx = OceanEyeSimulation.EYE_CENTER_X * w
        val cy = OceanEyeSimulation.EYE_CENTER_Y * h
        val b = OceanEyeSimulation.EYE_RADIUS_Y * h
        val hw = w * OceanEyeSimulation.BLINK_HALF_WIDTH_FACTOR
        val leftX = cx - hw
        val rightX = cx + hw

        lidPaint.shader = LinearGradient(
            0f, -top, 0f, boxH - top,
            intArrayOf(0xFF061E36.toInt(), 0xFF051529.toInt(), 0xFF030C18.toInt()),
            floatArrayOf(0f, 0.5f, 1f),
            Shader.TileMode.CLAMP,
        )
        wideShadowPaint.strokeWidth = w * 0.018f
        narrowShadowPaint.strokeWidth = w * 0.009f
        creasePaint.apply {
            strokeWidth = w * 0.006f
            shader = taperShader(leftX, rightX, 0x010610, 0.30f)
        }
        upperLinePaint.apply {
            strokeWidth = w * 0.011f
            shader = taperShader(leftX, rightX, 0x010610, 0.62f)
        }
        lowerLinePaint.apply {
            strokeWidth = w * 0.006f
            shader = taperShader(leftX, rightX, 0x010610, 0.38f)
        }
        glintPaint.apply {
            strokeWidth = w * 0.004f
            shader = LinearGradient(
                leftX, 0f, rightX, 0f,
                intArrayOf(
                    0x008BE4F4,
                    argbF(0.26f * 0.65f, 139, 228, 244),
                    argbF(0.26f * 1.15f, 216, 252, 255),
                    0x008BE4F4,
                ),
                floatArrayOf(0f, 0.34f, 0.68f, 1f),
                Shader.TileMode.CLAMP,
            )
        }
        lowerGlowPaint.apply {
            strokeWidth = w * 0.022f
            shader = taperShader(leftX, rightX, 0x42C8E8, 0.15f)
        }
        corneaArcPaint.apply {
            strokeWidth = w * 0.011f
            shader = LinearGradient(
                cx - hw * 0.52f, b * 0.52f, cx + hw * 0.18f, b * 0.12f,
                intArrayOf(0x00E4FDFF, argbF(0.16f, 228, 253, 255), argbF(0.09f, 236, 254, 255), 0x00E4FDFF),
                floatArrayOf(0f, 0.34f, 0.72f, 1f),
                Shader.TileMode.CLAMP,
            )
        }
        corneaGlintRPaint.apply {
            strokeWidth = w * 0.0065f
            shader = LinearGradient(
                cx + hw * 0.34f, b * 0.24f, cx + hw * 0.55f, b * 0.50f,
                intArrayOf(0x00E8FEFF, argbF(0.18f, 232, 254, 255), 0x00E8FEFF),
                floatArrayOf(0f, 0.48f, 1f),
                Shader.TileMode.CLAMP,
            )
        }
        upperCastShadowPaint.shader = LinearGradient(
            cx, 0f, cx, b * 0.36f,
            intArrayOf(argbF(0.42f, 2, 10, 22), argbF(0.14f, 3, 14, 28), 0x00030E1C),
            floatArrayOf(0f, 0.45f, 1f),
            Shader.TileMode.CLAMP,
        )
        vignettePaint.shader = OceanEyeTextures.createEllipseShader(
            cx = cx,
            cy = cy + b * 0.04f,
            rx = max(w * 0.56f, 1f),
            ry = max(b * 1.48f, 1f),
            colors = intArrayOf(0x00020B18, 0x00020B18, argbF(0.44f, 2, 11, 24)),
            stops = floatArrayOf(0f, 0.64f, 1f),
        )
        corneaArcPath.apply {
            reset()
            moveTo(cx - hw * 0.52f, b * 0.52f)
            cubicTo(cx - hw * 0.30f, b * 0.14f, cx - hw * 0.02f, b * 0.10f, cx + hw * 0.16f, b * 0.14f)
        }
        corneaGlintRPath.apply {
            reset()
            moveTo(cx + hw * 0.34f, b * 0.24f)
            quadTo(cx + hw * 0.47f, b * 0.34f, cx + hw * 0.55f, b * 0.50f)
        }
        upperCastRect.set(0f, 0f, w, b * 0.38f)
        fullEyeRect.set(0f, 0f, w, h)
    }

    fun drawSceneContents(
        canvas: Canvas,
        w: Float,
        h: Float,
        sim: OceanEyeSimulation,
        textures: OceanEyeTextures,
    ) {
        if (w <= 0f || h <= 0f) return
        sim.ensurePhysicsInitialized(w, h)
        sim.ensureFishInitialized(w, h)
        val s = (h / 202f).coerceIn(0.65f, 1.6f)
        val t = sim.time

        // 1. Seabed seaweed + 116 atmosphere sprites (32 motes + 14 reef bio + 28 reactive Pandora plankton)
        drawSeabedAndAtmosphere(canvas, w, h, s, t, sim, textures)

        // 2. Backlit wave-refracted wooden boat silhouette + left oar
        drawFloatingBoat(canvas, w, h, s, t, sim)

        // 3. Tap water ripple + 14 distant bgFish + 180 swirling anime mackerel fish
        drawSchoolLayer(canvas, sim, textures)

        // 4. Snag ripple + 10-node Verlet fishing line + steel hook + 4 reel bubbles + translucent plastic bag
        drawHookAndTrashLayer(canvas, w, h, s, sim)
    }

    private fun drawSeabedAndAtmosphere(
        canvas: Canvas,
        w: Float,
        h: Float,
        s: Float,
        t: Float,
        sim: OceanEyeSimulation,
        textures: OceanEyeTextures,
    ) {
        bladePath.reset()
        for (i in BLADE_POSITIONS.indices) {
            val bx = w * BLADE_POSITIONS[i]
            val by = h * (0.96f - (i % 3) * 0.03f)
            val bladeH = (16f + (i % 2) * 7f) * s
            val sway = sin(t * 0.95f + i * 1.4f) * 5f * s
            bladePath.moveTo(bx, by)
            bladePath.quadTo(bx + sway * 0.45f, by - bladeH * 0.55f, bx + sway, by - bladeH)
        }
        strokePaint.shader = null
        strokePaint.strokeWidth = 1.5f * s
        strokePaint.color = 0x52083A52
        canvas.drawPath(bladePath, strokePaint)

        val moteBmp = textures.moteAtlas
        if (moteBmp.isRecycled) return
        if (useBatchedVertices) {
            val inset = OceanEyeSpriteBatcher.UV_INSET
            val maxQuads = OceanEyeSpriteBatcher.MAX_ATMO_QUADS
            var quadCount = 0
            for (slot in 0 until OceanEyeSimulation.ATMO_SPRITE_COUNT) {
                if (quadCount >= maxQuads) break
                val a = sim.atmoAlpha[slot]
                if (a <= 0) continue
                val sc = sim.atmoScale[slot]
                if (sc <= 0.0001f) continue
                val u0 = if (sim.atmoIsCore[slot]) 128f + inset else inset
                val u1 = if (sim.atmoIsCore[slot]) 256f - inset else 128f - inset
                val argb = OceanEyeSpriteBatcher.argbWithRgb24(a, OceanEyeSpriteBatcher.ATMO_RGB[sim.atmoColorIdx[slot]])
                quadCount = OceanEyeSpriteBatcher.appendAxisAlignedQuad(
                    verts = atmoVerts,
                    texs = atmoTexs,
                    colors = atmoColors,
                    quadIndex = quadCount,
                    cx = sim.atmoCx[slot],
                    cy = sim.atmoCy[slot],
                    halfSize = 64f * sc,
                    u0 = u0,
                    v0 = inset,
                    u1 = u1,
                    v1 = 128f - inset,
                    argb = argb,
                )
            }
            if (quadCount > 0) {
                canvas.drawVertices(
                    Canvas.VertexMode.TRIANGLES,
                    quadCount * 8,
                    atmoVerts,
                    0,
                    atmoTexs,
                    0,
                    atmoColors,
                    0,
                    quadIndices,
                    0,
                    quadCount * 6,
                    ensureMoteBatchPaint(moteBmp),
                )
            }
            return
        }
        for (slot in 0 until OceanEyeSimulation.ATMO_SPRITE_COUNT) {
            val a = sim.atmoAlpha[slot]
            if (a <= 0) continue
            val sc = sim.atmoScale[slot]
            if (sc <= 0.0001f) continue
            val half = 64f * sc
            val cx = sim.atmoCx[slot]
            val cy = sim.atmoCy[slot]
            if (sim.atmoIsCore[slot]) {
                srcRect.set(128, 0, 256, 128)
            } else {
                srcRect.set(0, 0, 128, 128)
            }
            dstRect.set(cx - half, cy - half, cx + half, cy + half)
            atlasPaint.colorFilter = atmoFilters[sim.atmoColorIdx[slot]]
            atlasPaint.alpha = a
            canvas.drawBitmap(moteBmp, srcRect, dstRect, atlasPaint)
        }
        atlasPaint.colorFilter = null
        atlasPaint.alpha = 255
    }

    private fun fillRefractedBoatPath(
        halfW: Float,
        boatH: Float,
        s: Float,
        t: Float,
        scaleX: Float = 1f,
        scaleY: Float = 1f,
        shiftX: Float = 0f,
        shiftY: Float = 0f,
        phaseShift: Float = 0f,
        wobbleAmp: Float = 1f,
    ): Path {
        val sxW = halfW * scaleX
        val syH = boatH * scaleY
        for (i in 0 until 12) {
            val bx = BOAT_BASE_X[i]
            val by = BOAT_BASE_Y[i]
            val w1 = sin(t * 2.15f + bx * 4.4f + by * 3.0f + phaseShift)
            val w2 = cos(t * 3.35f - bx * 6.8f + phaseShift * 1.4f) * 0.45f
            val dx = (w1 * 0.85f + w2 * 0.55f) * s * wobbleAmp
            val dy = (w1 * 0.58f - w2 * 0.38f) * s * wobbleAmp
            boatPts[i * 2] = bx * sxW + shiftX + dx
            boatPts[i * 2 + 1] = by * syH + shiftY + dy
        }
        boatPath.reset()
        val startMidX = (boatPts[22] + boatPts[0]) * 0.5f
        val startMidY = (boatPts[23] + boatPts[1]) * 0.5f
        boatPath.moveTo(startMidX, startMidY)
        for (i in 0 until 12) {
            val px = boatPts[i * 2]
            val py = boatPts[i * 2 + 1]
            val next = (i + 1) % 12
            val nx = boatPts[next * 2]
            val ny = boatPts[next * 2 + 1]
            boatPath.quadTo(px, py, (px + nx) * 0.5f, (py + ny) * 0.5f)
        }
        boatPath.close()
        return boatPath
    }

    private fun drawFloatingBoat(
        canvas: Canvas,
        w: Float,
        h: Float,
        s: Float,
        t: Float,
        sim: OceanEyeSimulation,
    ) {
        val boatW = w * 0.20f
        val halfW = boatW * 0.5f
        val boatH = 11.2f * s
        ensureBoatShaders(w, h, halfW, boatH, s)

        canvas.save()
        canvas.translate(sim.boatX, sim.boatY)
        canvas.rotate((sim.boatAngle * 180.0 / PI).toFloat())

        // 1. Wave-sheared wooden oar resting over left gunwale
        val waveShearA = sin(t * 2.3f + 0.5f) * 1.1f * s
        val waveShearB = cos(t * 3.1f - 0.8f) * 0.9f * s
        fillPaint.shader = null
        oarPath.apply {
            reset()
            moveTo(-halfW * 0.14f, -boatH * 0.30f)
            quadTo(-halfW * 0.30f + waveShearA * 0.6f, -boatH * 0.62f, -halfW * 0.52f + waveShearB, -boatH * 0.90f)
            quadTo(-halfW * 0.60f + waveShearB, -boatH * 0.98f, -halfW * 0.50f + waveShearB, -boatH * 1.02f)
            quadTo(-halfW * 0.36f + waveShearA * 0.4f, -boatH * 0.84f, -halfW * 0.06f, -boatH * 0.34f)
            close()
        }
        fillPaint.color = 0x2E041A2E
        canvas.drawPath(oarPath, fillPaint)
        canvas.save()
        canvas.translate(0.5f * s, 0.4f * s)
        fillPaint.color = 0x46031424
        canvas.drawPath(oarPath, fillPaint)
        canvas.restore()

        // 2..4. Multi-layer refracted hull shadows
        fillPaint.color = Color.WHITE
        fillPaint.shader = outerMistShader
        canvas.drawPath(
            fillRefractedBoatPath(halfW, boatH, s, t, 1.16f, 1.38f, -2.0f * s, 1.6f * s, 0.7f, 1.30f),
            fillPaint,
        )
        fillPaint.shader = midRefractionShader
        canvas.drawPath(
            fillRefractedBoatPath(halfW, boatH, s, t, 1.07f, 1.16f, -0.9f * s, 0.8f * s, 1.6f, 1.05f),
            fillPaint,
        )
        fillPaint.shader = coreHullShader
        canvas.drawPath(
            fillRefractedBoatPath(halfW, boatH, s, t, 1.0f, 1.0f, 0f, 0f, 0f, 0.85f),
            fillPaint,
        )
        fillPaint.shader = innerKeelShader
        canvas.drawPath(
            fillRefractedBoatPath(halfW, boatH, s, t, 0.72f, 0.42f, -0.7f * s, 0.35f * s, 2.3f, 0.60f),
            fillPaint,
        )
        fillPaint.shader = null

        // 5. Backlit refracted water shimmer rims along sunward edges
        val wShift = sin(t * 2.2f) * 2.0f * s
        val wWave = cos(t * 2.8f) * 0.75f * s
        shimmerPath.apply {
            reset()
            moveTo(-halfW * 0.15f + wShift * 0.4f, -boatH * 0.42f + wWave)
            quadTo(halfW * 0.42f + wShift * 0.3f, -boatH * 0.48f - wWave * 0.8f, halfW * 0.86f, -boatH * 0.28f + wWave * 0.5f)
        }
        strokePaint.color = Color.WHITE
        strokePaint.strokeWidth = 1.35f * s
        strokePaint.shader = sunRimTopShader
        canvas.drawPath(shimmerPath, strokePaint)

        shimmerPath.apply {
            reset()
            moveTo(-halfW * 0.62f - wShift * 0.3f, boatH * 0.58f - wWave)
            quadTo(halfW * 0.08f + wShift * 0.4f, boatH * 0.76f + wWave, halfW * 0.74f + wShift * 0.2f, boatH * 0.48f - wWave * 0.5f)
        }
        strokePaint.strokeWidth = 1.0f * s
        strokePaint.shader = waterShimmerShader
        canvas.drawPath(shimmerPath, strokePaint)
        strokePaint.shader = null

        canvas.restore()
    }

    private fun drawSchoolLayer(
        canvas: Canvas,
        sim: OceanEyeSimulation,
        textures: OceanEyeTextures,
    ) {
        if (sim.isScattering) {
            val elapsed = sim.scatterElapsed
            if (elapsed >= 0f && elapsed < 0.35f) {
                val p = (elapsed / 0.35f).coerceIn(0f, 1f)
                val a = ((1f - p) * 0.26f).coerceIn(0f, 1f)
                ripplePaint.strokeWidth = 1.6f
                ripplePaint.color = argbF(a, 138, 239, 255)
                canvas.drawCircle(sim.tapX, sim.tapY, 8f + p * 90f, ripplePaint)
            }
        }

        val atlas = textures.fishAtlas
        if (atlas.isRecycled) return
        if (useBatchedVertices) {
            val inset = OceanEyeSpriteBatcher.UV_INSET
            val maxQuads = OceanEyeSpriteBatcher.MAX_FISH_QUADS
            var quadCount = 0

            // 14 distant background fish (row 1)
            for (i in 0 until OceanEyeSimulation.BG_FISH_COUNT) {
                if (quadCount >= maxQuads) break
                val a = sim.bgAlpha[i]
                if (a <= 0) continue
                val uLeft = sim.bgFrame[i] * 256f
                val argb = OceanEyeSpriteBatcher.argbWithRgb24(a, OceanEyeSpriteBatcher.BG_FISH_RGB[sim.bgSunBucket[i]])
                quadCount = OceanEyeSpriteBatcher.appendRotatedFishQuad(
                    verts = fishVerts,
                    texs = fishTexs,
                    colors = fishColors,
                    quadIndex = quadCount,
                    px = sim.bgPx[i],
                    py = sim.bgPy[i],
                    headingRad = sim.bgHeading[i],
                    scale = sim.bgScale[i],
                    anchorX = OceanEyeSimulation.ANCHOR_X,
                    anchorY = OceanEyeSimulation.ANCHOR_Y,
                    tileW = 256f,
                    tileH = 128f,
                    u0 = uLeft + inset,
                    v0 = 128f + inset,
                    u1 = uLeft + 256f - inset,
                    v1 = 256f - inset,
                    argb = argb,
                )
            }

            // 180 swirling mackerel fish (row 0 near / row 1 deep)
            for (i in 0 until sim.fishCount) {
                if (quadCount >= maxQuads) break
                val a = sim.fishAlpha[i]
                if (a <= 0) continue
                val uLeft = sim.fishFrame[i] * 256f
                val deep = sim.fishDeep[i]
                val vTop = if (deep) 128f else 0f
                val rgb = if (deep) {
                    OceanEyeSpriteBatcher.DEEP_FISH_RGB[sim.fishLightBucket[i]]
                } else {
                    OceanEyeSpriteBatcher.NEAR_FISH_RGB[sim.fishLightBucket[i]]
                }
                quadCount = OceanEyeSpriteBatcher.appendRotatedFishQuad(
                    verts = fishVerts,
                    texs = fishTexs,
                    colors = fishColors,
                    quadIndex = quadCount,
                    px = sim.fishPx[i],
                    py = sim.fishPy[i],
                    headingRad = sim.fishHeading[i],
                    scale = sim.fishScale[i],
                    anchorX = OceanEyeSimulation.ANCHOR_X,
                    anchorY = OceanEyeSimulation.ANCHOR_Y,
                    tileW = 256f,
                    tileH = 128f,
                    u0 = uLeft + inset,
                    v0 = vTop + inset,
                    u1 = uLeft + 256f - inset,
                    v1 = vTop + 128f - inset,
                    argb = OceanEyeSpriteBatcher.argbWithRgb24(a, rgb),
                )
            }

            if (quadCount > 0) {
                canvas.drawVertices(
                    Canvas.VertexMode.TRIANGLES,
                    quadCount * 8,
                    fishVerts,
                    0,
                    fishTexs,
                    0,
                    fishColors,
                    0,
                    quadIndices,
                    0,
                    quadCount * 6,
                    ensureFishBatchPaint(atlas),
                )
            }
            return
        }

        dstRect.set(
            -OceanEyeSimulation.ANCHOR_X,
            -OceanEyeSimulation.ANCHOR_Y,
            256f - OceanEyeSimulation.ANCHOR_X,
            128f - OceanEyeSimulation.ANCHOR_Y,
        )

        // 14 distant background fish (row 1)
        for (i in 0 until OceanEyeSimulation.BG_FISH_COUNT) {
            val a = sim.bgAlpha[i]
            if (a <= 0) continue
            val frame = sim.bgFrame[i]
            val sc = sim.bgScale[i]
            val deg = (sim.bgHeading[i] * 180.0 / PI).toFloat()
            srcRect.set(frame * 256, 128, (frame + 1) * 256, 256)
            atlasPaint.colorFilter = bgFishFilters[sim.bgSunBucket[i]]
            atlasPaint.alpha = a
            canvas.save()
            canvas.translate(sim.bgPx[i], sim.bgPy[i])
            canvas.rotate(deg)
            canvas.scale(sc, sc)
            canvas.drawBitmap(atlas, srcRect, dstRect, atlasPaint)
            canvas.restore()
        }

        // 180 swirling mackerel fish
        for (i in 0 until sim.fishCount) {
            val a = sim.fishAlpha[i]
            if (a <= 0) continue
            val frame = sim.fishFrame[i]
            val sc = sim.fishScale[i]
            val deg = (sim.fishHeading[i] * 180.0 / PI).toFloat()
            val rowTop = if (sim.fishDeep[i]) 128 else 0
            srcRect.set(frame * 256, rowTop, (frame + 1) * 256, rowTop + 128)
            atlasPaint.colorFilter = if (sim.fishDeep[i]) deepFishFilters[sim.fishLightBucket[i]] else nearFishFilters[sim.fishLightBucket[i]]
            atlasPaint.alpha = a
            canvas.save()
            canvas.translate(sim.fishPx[i], sim.fishPy[i])
            canvas.rotate(deg)
            canvas.scale(sc, sc)
            canvas.drawBitmap(atlas, srcRect, dstRect, atlasPaint)
            canvas.restore()
        }
        atlasPaint.colorFilter = null
        atlasPaint.alpha = 255
    }

    private fun drawHookAndTrashLayer(
        canvas: Canvas,
        w: Float,
        h: Float,
        s: Float,
        sim: OceanEyeSimulation,
    ) {
        val tipX = sim.lineX[OceanEyeSimulation.LINE_NODE_COUNT - 1]
        val tipY = sim.lineY[OceanEyeSimulation.LINE_NODE_COUNT - 1]

        // 1. Snag shock ripple
        if (sim.snagRipple in 0f..1f) {
            val sr = sim.snagRipple
            ripplePaint.strokeWidth = 1.15f * s
            ripplePaint.color = argbF((1f - sr) * 0.42f, 155, 244, 255)
            canvas.drawCircle(tipX + 2.5f * s, tipY + 5.5f * s, (4f + sr * 26f) * s, ripplePaint)
        }

        // 2. 10-node Verlet fishing line + steel hook
        if (sim.hookAlpha > 0.01f) {
            drawVerletLineAndHook(canvas, tipX, tipY, sim.hookAngle, s, sim.hookAlpha, sim)
        }

        // 3. 4 rising micro-bubbles trailing under the reeling plastic bag
        if (sim.trashActive && sim.trashPhase == OceanEyePhase.TRASH_REEL_UP && sim.bagAlpha > 0.05f) {
            val p = sim.trashProgress.coerceIn(0f, 1f)
            val fade = (if (p > 0.56f) 1f - (p - 0.56f) / 0.30f else 1f).coerceIn(0f, 1f)
            fillPaint.shader = null
            fillPaint.color = argbF(0.24f * fade, 196, 242, 255)
            for (b in 0 until 4) {
                val bx = sim.bagX + sin(sim.time * 4.5f + b * 1.8f) * 3.8f * s
                val by = sim.bagY + (b + 1) * 4.8f * s
                canvas.drawCircle(bx, by, (0.75f + b * 0.18f) * s, fillPaint)
            }
        }

        // 4. Translucent fluid plastic bag
        if (sim.trashActive && sim.bagAlpha > 0.01f) {
            drawTranslucentFluidBag(canvas, w, h, s, sim)
        }
    }

    private fun drawVerletLineAndHook(
        canvas: Canvas,
        tipX: Float,
        tipY: Float,
        hookTilt: Float,
        scale: Float,
        alpha: Float,
        sim: OceanEyeSimulation,
    ) {
        val lx = sim.lineX
        val ly = sim.lineY
        linePath.reset()
        linePath.moveTo(lx[0], ly[0])
        for (i in 1 until OceanEyeSimulation.LINE_NODE_COUNT - 1) {
            val midX = (lx[i] + lx[i + 1]) * 0.5f
            val midY = (ly[i] + ly[i + 1]) * 0.5f
            linePath.quadTo(lx[i], ly[i], midX, midY)
        }
        linePath.lineTo(lx[OceanEyeSimulation.LINE_NODE_COUNT - 1], ly[OceanEyeSimulation.LINE_NODE_COUNT - 1])

        linePaint.strokeWidth = 0.9f * scale
        linePaint.color = argbF(0.12f * alpha, 4, 24, 42)
        canvas.drawPath(linePath, linePaint)

        linePaint.strokeWidth = 0.50f * scale
        linePaint.color = argbF(0.36f * alpha, 186, 238, 252)
        canvas.drawPath(linePath, linePaint)

        val sunGlint = 0.45f + 0.55f * sin(sim.time * 1.85f)
        canvas.save()
        canvas.translate(tipX, tipY)
        canvas.rotate((hookTilt * 180.0 / PI).toFloat())
        canvas.scale(scale, scale)

        // Lead split-shot oval above eye
        fillPaint.shader = null
        fillPaint.color = argbF(0.72f * alpha, 124, 182, 210)
        canvas.drawOval(leadOval, fillPaint)
        strokePaint.shader = null
        strokePaint.strokeWidth = 0.45f
        strokePaint.color = argbF(0.42f * alpha, 5, 26, 44)
        canvas.drawOval(leadOval, strokePaint)

        // Steel J-hook shadow + metallic body + specular glint
        strokePaint.strokeWidth = 1.35f
        strokePaint.color = argbF(0.42f * alpha, 4, 24, 40)
        canvas.drawPath(hookPath, strokePaint)

        strokePaint.strokeWidth = 0.92f
        strokePaint.color = argbF(0.80f * alpha, 168, 220, 240)
        canvas.drawPath(hookPath, strokePaint)

        strokePaint.strokeWidth = 0.42f
        strokePaint.color = argbF((0.48f + 0.36f * sunGlint) * alpha, 234, 252, 255)
        canvas.drawPath(hookGlintPath, strokePaint)

        // Hook eye ring
        strokePaint.strokeWidth = 0.75f
        strokePaint.color = argbF(0.48f * alpha, 8, 34, 54)
        canvas.drawCircle(0f, 0f, 1.05f, strokePaint)
        fillPaint.color = argbF(0.78f * alpha, 190, 232, 248)
        canvas.drawCircle(0f, 0f, 0.56f, fillPaint)

        canvas.restore()
    }

    private fun drawTranslucentFluidBag(
        canvas: Canvas,
        w: Float,
        h: Float,
        scale: Float,
        sim: OceanEyeSimulation,
    ) {
        val alpha = sim.bagAlpha.coerceIn(0f, 1f)
        val safeS = max(scale, 0.01f)
        val sx = sim.bagSkirtLagX / safeS
        val sy = sim.bagSkirtLagY / safeS
        val hx = sim.bagHandleLagX / safeS
        val hy = sim.bagHandleLagY / safeS
        val stretch = sim.bagStretch.coerceIn(0.90f, 1.35f)
        val invStretch = 1f / sqrt(stretch)

        val nx = sim.bagX / max(w, 1f)
        val ny = sim.bagY / max(h, 1f)
        val dxSun = (nx - 0.695f) * 1.15f
        val dySun = (ny - 0.07f) * 1.15f
        val sunProx = (1f - sqrt(dxSun * dxSun + dySun * dySun) * 0.85f).coerceIn(0.42f, 1f)

        val ph = sim.bagBillowPhase
        val r1 = sin(ph) * 1.9f
        val r2 = cos(ph * 1.35f + 0.9f) * 1.6f
        val r3 = sin(ph * 0.78f + 2.2f) * 1.7f
        val snagged = sim.trashPhase == OceanEyePhase.TRASH_SNAG || sim.trashPhase == OceanEyePhase.TRASH_REEL_UP
        val pinch = if (snagged) 0.50f else 1.0f

        canvas.save()
        canvas.translate(sim.bagX, sim.bagY)
        canvas.rotate((sim.bagAngle * 180.0 / PI).toFloat())
        canvas.scale(scale * 1.18f * invStretch, scale * 1.18f * stretch)

        val fillAlpha = (alpha * (0.72f + 0.28f * sunProx) * 255f).roundToInt().coerceIn(0, 255)
        val glintAlpha = (alpha * sunProx * 255f).roundToInt().coerceIn(0, 255)

        // 1. Two asymmetric billowing handles
        fillPaint.color = Color.WHITE
        fillPaint.alpha = fillAlpha
        bagPath.apply {
            reset()
            moveTo(-2.6f * pinch, -3.6f)
            cubicTo(-5.8f + hx * 1.2f + r2 * 0.4f, -6.8f + hy * 0.8f, -9.2f + hx * 1.6f + r1 * 0.5f, -4.2f + hy * 0.9f, -6.6f + hx * 1.1f + r3 * 0.4f, -0.8f + hy * 0.5f)
            quadTo(-4.8f + hx * 0.5f, -2.6f + hy * 0.3f, -1.2f * pinch, -3.8f)
            close()
        }
        fillPaint.shader = bagHandleLeftShader
        canvas.drawPath(bagPath, fillPaint)

        bagPath.apply {
            reset()
            moveTo(0.8f * pinch, -4.0f)
            cubicTo(3.2f + hx * 0.6f + r1 * 0.3f, -7.4f + hy * 0.7f, 6.4f + hx * 0.9f - r2 * 0.4f, -6.2f + hy * 0.6f, 5.2f + hx * 0.7f + r3 * 0.3f, -2.8f + hy * 0.4f)
            quadTo(3.4f + hx * 0.3f, -4.2f, 2.2f * pinch, -3.2f)
            close()
        }
        fillPaint.shader = bagHandleRightShader
        canvas.drawPath(bagPath, fillPaint)

        // 2. Outer translucent jellyfish-like body membrane
        bagPath.apply {
            reset()
            moveTo(-3.4f * pinch, -3.8f)
            cubicTo(-8.4f + r1 + sx * 0.32f, -0.4f + sy * 0.25f, -10.6f + sx * 0.72f - r2, 6.0f + sy * 0.68f, -7.4f + sx * 1.05f + r3 * 0.7f, 11.6f + sy * 0.96f)
            cubicTo(-4.2f + sx * 0.85f, 13.8f + sy * 1.08f + r2 * 0.4f, -1.0f + sx * 0.75f + r1 * 0.5f, 9.8f + sy * 0.86f, 2.2f + sx * 0.82f - r3 * 0.5f, 12.4f + sy * 1.02f)
            cubicTo(6.4f + sx * 0.92f + r2 * 0.5f, 13.2f + sy * 0.92f, 9.4f + sx * 0.58f + r1 * 0.5f, 6.8f + sy * 0.55f, 8.2f + sx * 0.26f - r2 * 0.3f, 0.6f + sy * 0.22f)
            cubicTo(7.2f + sx * 0.14f, -2.6f + hy * 0.2f, 3.8f * pinch, -4.4f, 0.4f * pinch, -4.0f)
            quadTo(-1.6f * pinch, -3.5f, -3.4f * pinch, -3.8f)
            close()
        }
        fillPaint.shader = bagOuterShader
        canvas.drawPath(bagPath, fillPaint)

        // 3. Two folded inner plastic layers
        bagPath.apply {
            reset()
            moveTo(-1.2f * pinch, -3.0f)
            cubicTo(-5.4f + sx * 0.42f + r2 * 0.5f, 1.2f + sy * 0.32f, -6.2f + sx * 0.78f - r1 * 0.4f, 7.8f + sy * 0.76f, -2.6f + sx * 0.88f + r3 * 0.4f, 10.4f + sy * 0.90f)
            cubicTo(1.6f + sx * 0.65f, 9.4f + sy * 0.72f, 4.2f + sx * 0.45f + r2 * 0.4f, 5.0f + sy * 0.45f, 3.6f + sx * 0.18f, -1.2f + sy * 0.12f)
            close()
        }
        fillPaint.shader = bagInnerLeftShader
        canvas.drawPath(bagPath, fillPaint)

        bagPath.apply {
            reset()
            moveTo(1.8f * pinch, -3.4f)
            cubicTo(6.4f + sx * 0.30f + r1 * 0.4f, -0.6f + sy * 0.20f, 7.6f + sx * 0.58f - r3 * 0.4f, 5.8f + sy * 0.58f, 4.4f + sx * 0.76f + r2 * 0.4f, 10.2f + sy * 0.88f)
            cubicTo(2.0f + sx * 0.52f, 7.6f + sy * 0.62f, 1.4f + sx * 0.28f, 2.6f + sy * 0.24f, 1.8f * pinch, -3.4f)
            close()
        }
        fillPaint.shader = bagInnerRightShader
        canvas.drawPath(bagPath, fillPaint)
        fillPaint.shader = null
        fillPaint.alpha = 255

        // 4. Three open Fresnel sunlit arcs on sunward creases
        strokePaint.color = Color.WHITE
        strokePaint.alpha = glintAlpha
        bagPath.apply {
            reset()
            moveTo(0.8f * pinch, -3.9f)
            cubicTo(4.6f + sx * 0.14f, -3.8f + hy * 0.15f, 7.4f + sx * 0.22f - r2 * 0.25f, -1.2f + sy * 0.18f, 8.2f + sx * 0.34f + r1 * 0.35f, 3.6f + sy * 0.38f)
        }
        strokePaint.strokeWidth = 1.15f
        strokePaint.shader = bagFresnelTopShader
        canvas.drawPath(bagPath, strokePaint)

        bagPath.apply {
            reset()
            moveTo(2.4f + sx * 0.10f, -1.6f)
            quadTo(4.4f + sx * 0.35f + r1 * 0.35f, 2.8f + sy * 0.32f, 2.8f + sx * 0.62f - r2 * 0.3f, 7.8f + sy * 0.68f)
        }
        strokePaint.strokeWidth = 0.88f
        strokePaint.shader = bagFresnelMidShader
        canvas.drawPath(bagPath, strokePaint)

        bagPath.apply {
            reset()
            moveTo(1.2f + sx * 0.72f, 11.4f + sy * 0.94f)
            quadTo(5.2f + sx * 0.85f + r2 * 0.4f, 12.4f + sy * 0.96f, 7.6f + sx * 0.62f + r1 * 0.4f, 8.2f + sy * 0.64f)
        }
        strokePaint.strokeWidth = 0.65f
        strokePaint.shader = bagFresnelBottomShader
        canvas.drawPath(bagPath, strokePaint)
        strokePaint.shader = null
        strokePaint.alpha = 255

        canvas.restore()
    }

    /**
     * Exact 1:1 port of `_DemoBlinkPainter` — 3D almond eyelid, upper cast shadow,
     * corneal gloss arcs, corner sphere vignette, seamless backdrop cover, crease & wet lower waterline.
     */
    fun drawEyelids(
        canvas: Canvas,
        w: Float,
        h: Float,
        top: Float,
        boxH: Float,
        openness: Float,
    ) {
        if (w <= 0f || h <= 0f) return
        ensureBlinkResources(w, h, top, boxH)

        val open = openness.coerceIn(0f, 1f)
        val closed = 1f - open
        val cx = OceanEyeSimulation.EYE_CENTER_X * w
        val cy = OceanEyeSimulation.EYE_CENTER_Y * h
        val b = OceanEyeSimulation.EYE_RADIUS_Y * h
        val topY = cy - OceanEyeSimulation.BLINK_OPEN_UPPER * b
        val bottomY = cy + OceanEyeSimulation.BLINK_OPEN_LOWER * b
        val meetY = topY + OceanEyeSimulation.BLINK_UPPER_SHARE * (bottomY - topY)
        val cornerY = meetY - OceanEyeSimulation.BLINK_CLOSED_BOW * b
        val upperApex = topY + (meetY - topY) * closed
        val lowerApex = bottomY + (meetY - bottomY) * closed
        fun ctrlY(apex: Float): Float = (apex - 0.25f * cornerY) / 0.75f

        val hw = w * OceanEyeSimulation.BLINK_HALF_WIDTH_FACTOR
        val leftX = cx - hw
        val rightX = cx + hw
        val k = hw * 0.55f
        val upperCtrl = ctrlY(upperApex)
        val lowerCtrl = ctrlY(lowerApex)

        upperPath.apply {
            reset()
            moveTo(leftX, cornerY)
            cubicTo(cx - k, upperCtrl, cx + k, upperCtrl, rightX, cornerY)
        }
        lowerPath.apply {
            reset()
            moveTo(leftX, cornerY)
            cubicTo(cx - k, lowerCtrl, cx + k, lowerCtrl, rightX, cornerY)
        }
        val inflate = w * 0.04f
        val fullyClosed = open <= 0.008f

        if (fullyClosed) {
            // CRITICAL: At full closure (open == 0f), upperCtrl == lowerCtrl so `lensPath`
            // becomes a degenerate zero-area self-retracing cubic curve. Adding it to an EVEN_ODD
            // `coverPath` causes Skia/HWUI GPU rasterization glitches across the closed lid seam!
            // Fill a clean solid rect instead so blinking (including during plastic bag reset) is 100% artifact-free.
            canvas.drawRect(-inflate, -inflate, w + inflate, h + inflate, lidPaint)

            // Upper lid crease + clean single closed lash line
            canvas.save()
            canvas.translate(0f, -b * 0.10f)
            canvas.drawPath(upperPath, creasePaint)
            canvas.restore()
            canvas.drawPath(upperPath, upperLinePaint)
            return
        }

        lensPath.apply {
            reset()
            moveTo(leftX, cornerY)
            cubicTo(cx - k, upperCtrl, cx + k, upperCtrl, rightX, cornerY)
            cubicTo(cx + k, lowerCtrl, cx - k, lowerCtrl, leftX, cornerY)
            close()
        }
        coverPath.apply {
            reset()
            fillType = Path.FillType.EVEN_ODD
            addRect(-inflate, -inflate, w + inflate, h + inflate, Path.Direction.CW)
            addPath(lensPath)
        }

        val openAlpha = (open * 255f).roundToInt().coerceIn(0, 255)
        if (open > 0.04f) {
            canvas.save()
            canvas.clipPath(lensPath)

            canvas.save()
            canvas.translate(0f, upperApex)
            upperCastShadowPaint.alpha = openAlpha
            canvas.drawRect(upperCastRect, upperCastShadowPaint)
            corneaArcPaint.alpha = openAlpha
            canvas.drawPath(corneaArcPath, corneaArcPaint)
            corneaGlintRPaint.alpha = openAlpha
            canvas.drawPath(corneaGlintRPath, corneaGlintRPaint)
            canvas.restore()

            vignettePaint.alpha = openAlpha
            canvas.drawRect(fullEyeRect, vignettePaint)
            canvas.restore()
        }

        canvas.drawPath(upperPath, wideShadowPaint)
        canvas.drawPath(upperPath, narrowShadowPaint)
        canvas.drawPath(coverPath, lidPaint)

        // Upper lid crease
        canvas.save()
        canvas.translate(0f, -b * (0.10f + 0.12f * open))
        canvas.drawPath(upperPath, creasePaint)
        canvas.restore()

        canvas.drawPath(upperPath, upperLinePaint)
        canvas.drawPath(lowerPath, lowerLinePaint)
        if (0.26f * open > 0.01f) {
            lowerGlowPaint.alpha = openAlpha
            canvas.save()
            canvas.translate(0f, b * 0.015f)
            canvas.drawPath(lowerPath, lowerGlowPaint)
            canvas.restore()

            glintPaint.alpha = openAlpha
            canvas.save()
            canvas.translate(0f, -b * 0.025f)
            canvas.drawPath(lowerPath, glintPaint)
            canvas.restore()
        }
    }

    fun drawBelowEyeBubbles(
        canvas: Canvas,
        boxW: Float,
        boxH: Float,
        sim: OceanEyeSimulation,
        textures: OceanEyeTextures,
    ) {
        if (sim.bubbleCount <= 0) return
        val moteBmp = textures.moteAtlas
        if (moteBmp.isRecycled) return
        sim.ensureBubblesInitialized(boxW, boxH)
        if (useBatchedVertices) {
            val inset = OceanEyeSpriteBatcher.UV_INSET
            val maxQuads = OceanEyeSpriteBatcher.MAX_BUBBLE_QUADS
            val rgb = OceanEyeSpriteBatcher.ATMO_RGB[OceanEyeSimulation.COLOR_BUBBLE]
            var quadCount = 0
            for (i in 0 until sim.bubbleCount) {
                if (quadCount >= maxQuads) break
                val a = sim.bubAlpha[i]
                if (a <= 0) continue
                quadCount = OceanEyeSpriteBatcher.appendAxisAlignedQuad(
                    verts = bubVerts,
                    texs = bubTexs,
                    colors = bubColors,
                    quadIndex = quadCount,
                    cx = sim.bubPx[i],
                    cy = sim.bubPy[i],
                    halfSize = 64f * sim.bubScale[i],
                    u0 = inset,
                    v0 = inset,
                    u1 = 128f - inset,
                    v1 = 128f - inset,
                    argb = OceanEyeSpriteBatcher.argbWithRgb24(a, rgb),
                )
            }
            if (quadCount > 0) {
                canvas.drawVertices(
                    Canvas.VertexMode.TRIANGLES,
                    quadCount * 8,
                    bubVerts,
                    0,
                    bubTexs,
                    0,
                    bubColors,
                    0,
                    quadIndices,
                    0,
                    quadCount * 6,
                    ensureMoteBatchPaint(moteBmp),
                )
            }
            return
        }
        srcRect.set(0, 0, 128, 128)
        atlasPaint.colorFilter = atmoFilters[OceanEyeSimulation.COLOR_BUBBLE]
        for (i in 0 until sim.bubbleCount) {
            val a = sim.bubAlpha[i]
            if (a <= 0) continue
            val half = 64f * sim.bubScale[i]
            val cx = sim.bubPx[i]
            val cy = sim.bubPy[i]
            dstRect.set(cx - half, cy - half, cx + half, cy + half)
            atlasPaint.alpha = a
            canvas.drawBitmap(moteBmp, srcRect, dstRect, atlasPaint)
        }
        atlasPaint.colorFilter = null
        atlasPaint.alpha = 255
    }

    companion object {
        private val BLADE_POSITIONS = floatArrayOf(0.055f, 0.082f, 0.11f, 0.89f, 0.918f, 0.945f)
        private val BOAT_BASE_X = floatArrayOf(-1.08f, -0.78f, -0.34f, 0.16f, 0.62f, 0.86f, 0.92f, 0.86f, 0.54f, 0.06f, -0.46f, -0.84f)
        private val BOAT_BASE_Y = floatArrayOf(-0.24f, 0.24f, 0.56f, 0.62f, 0.50f, 0.36f, -0.02f, -0.34f, -0.44f, -0.44f, -0.36f, -0.28f)

        private fun argbF(alpha: Float, r: Int, g: Int, b: Int): Int {
            val a = (alpha.coerceIn(0f, 1f) * 255f).roundToInt().coerceIn(0, 255)
            return Color.argb(a, r, g, b)
        }

        private fun taperShader(leftX: Float, rightX: Float, rgb: Int, alpha: Float): Shader {
            val r = (rgb shr 16) and 0xFF
            val g = (rgb shr 8) and 0xFF
            val b = rgb and 0xFF
            val mid = argbF(alpha, r, g, b)
            val end = Color.argb(0, r, g, b)
            return LinearGradient(
                leftX, 0f, rightX, 0f,
                intArrayOf(end, mid, mid, end),
                floatArrayOf(0f, 0.22f, 0.78f, 1f),
                Shader.TileMode.CLAMP,
            )
        }
    }
}

/**
 * Native 24fps Choreographer-driven `View` hosting the Ocean Eye dynamic scene in **logical dp**.
 * Directly invalidates itself, the unclipped 3D eyelids view (ONLY when blinkOpenness changes!),
 * and the below-eye bubbles view — 0 Compose recompositions/sec and 100% immune to R8 release
 * dead-read optimizations!
 */
private class OceanEyeSceneView(
    context: Context,
    private val sim: OceanEyeSimulation,
    private val renderer: OceanEyeCanvasRenderer,
) : View(context), Choreographer.FrameCallback {

    private var textures: OceanEyeTextures? = null
    private var eyelidsView: OceanEyeEyelidsView? = null
    private var bubblesView: OceanEyeBubblesView? = null
    private var onTrashBurstDone: (() -> Unit)? = null

    private var densityScale: Float = resources.displayMetrics.density.coerceAtLeast(1f)
    private var boxWDp: Float = 0f
    private var boxHDp: Float = 0f
    private var sceneWDp: Float = 0f
    private var sceneHDp: Float = 0f

    private var running: Boolean = false
    private var trashBurstActive: Boolean = false
    private var choreographerPosted: Boolean = false
    private val pacer = FramePaceScheduler(targetFps = 24)
    private var clockElapsedMs: Long = 0L
    private var lastWallMs: Long = 0L
    private var lastBlinkOpenness: Float = 1f

    fun bindPeers(
        eyelids: OceanEyeEyelidsView?,
        bubbles: OceanEyeBubblesView?,
        onTrashDone: () -> Unit,
    ) {
        // Never overwrite an already-attached peer with null during Compose sibling creation order!
        if (eyelids != null) eyelidsView = eyelids
        if (bubbles != null) bubblesView = bubbles
        onTrashBurstDone = onTrashDone
    }

    fun clearPeerIfSame(eyelids: OceanEyeEyelidsView? = null, bubbles: OceanEyeBubblesView? = null) {
        if (eyelids != null && eyelidsView === eyelids) eyelidsView = null
        if (bubbles != null && bubblesView === bubbles) bubblesView = null
    }

    fun updateMetrics(
        tex: OceanEyeTextures?,
        density: Float,
        boxW: Float,
        boxH: Float,
        sceneW: Float,
        sceneH: Float,
    ) {
        val changed = textures !== tex ||
            abs(densityScale - density) > 0.001f ||
            abs(sceneWDp - sceneW) > 0.5f ||
            abs(sceneHDp - sceneH) > 0.5f ||
            abs(boxWDp - boxW) > 0.5f ||
            abs(boxHDp - boxH) > 0.5f
        textures = tex
        densityScale = density.coerceAtLeast(1f)
        boxWDp = boxW
        boxHDp = boxH
        sceneWDp = sceneW
        sceneHDp = sceneH
        if (changed) {
            if (sceneWDp > 0f && sceneHDp > 0f) {
                sim.ensurePhysicsInitialized(sceneWDp, sceneHDp)
                sim.ensureFishInitialized(sceneWDp, sceneHDp)
            }
            if (boxWDp > 0f && boxHDp > 0f) {
                sim.ensureBubblesInitialized(boxWDp, boxHDp)
            }
            invalidate()
            bubblesView?.invalidate()
        }
        syncChoreographer()
    }

    fun setAnimating(animate: Boolean, trashBurst: Boolean) {
        trashBurstActive = trashBurst
        if (running == animate) {
            syncChoreographer()
            return
        }
        running = animate
        if (!running) {
            stopChoreographer()
            if (sim.phase != OceanEyePhase.IDLE || sim.isScattering || sim.trashActive) {
                sim.resetAll(sceneWDp, sceneHDp)
                syncBlinkPeer(force = true)
                invalidate()
                bubblesView?.invalidate()
            }
        } else {
            pacer.reset()
            lastWallMs = SystemClock.elapsedRealtime()
            syncChoreographer()
        }
    }

    fun handleTapPx(tapPxX: Float, tapPxY: Float, canAnimate: Boolean): Boolean {
        if (!canAnimate || textures == null || boxWDp <= 0f || sceneWDp <= 0f) return false
        val ok = sim.triggerTapInBox(
            tapBoxX = tapPxX / densityScale,
            tapBoxY = tapPxY / densityScale,
            boxW = boxWDp,
            boxH = boxHDp,
            sceneW = sceneWDp,
            sceneH = sceneHDp,
            nowMs = clockElapsedMs,
        )
        if (ok) {
            invalidate()
            syncChoreographer()
        }
        return ok
    }

    fun handleTriggerTrash(): Boolean {
        if (textures == null || sceneWDp <= 0f || sceneHDp <= 0f) return false
        val ok = sim.triggerTrashNow(clockElapsedMs, sceneWDp, sceneHDp)
        if (ok) {
            trashBurstActive = true
            running = true
            pacer.reset()
            lastWallMs = SystemClock.elapsedRealtime()
            invalidate()
            syncChoreographer()
        }
        return ok
    }

    private fun syncChoreographer() {
        val shouldPost = isAttachedToWindow && running && textures != null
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

    private fun syncBlinkPeer(force: Boolean = false) {
        val cur = sim.blinkOpenness
        if (force || abs(cur - lastBlinkOpenness) > 0.0005f) {
            lastBlinkOpenness = cur
            eyelidsView?.updateOpenness(cur)
        }
    }

    override fun doFrame(frameTimeNanos: Long) {
        choreographerPosted = false
        if (!isAttachedToWindow || !running || textures == null) {
            pacer.reset()
            return
        }

        val decision = pacer.onFrame(
            frameTimeNanos = frameTimeNanos,
            nowNanos = System.nanoTime(),
            maxDtSec = 0.08f,
        )
        if (decision.shouldStep) {
            val nowWall = SystemClock.elapsedRealtime()
            clockElapsedMs += (nowWall - lastWallMs).coerceIn(0L, 120L)
            lastWallMs = nowWall

            sim.stepFrame(
                dtSec = decision.stepDtSec,
                nowMs = clockElapsedMs,
                sceneW = sceneWDp,
                sceneH = sceneHDp,
                boxW = boxWDp,
                boxH = boxHDp,
            )
            syncBlinkPeer()
            invalidate()
            bubblesView?.invalidate()

            if (trashBurstActive && !sim.trashActive && sim.phase == OceanEyePhase.IDLE) {
                trashBurstActive = false
                onTrashBurstDone?.invoke()
            }
        } else if (lastWallMs == 0L) {
            lastWallMs = SystemClock.elapsedRealtime()
        }

        if (isAttachedToWindow && running && textures != null) {
            choreographerPosted = true
            Choreographer.getInstance().postFrameCallbackDelayed(this, decision.nextDelayMs)
        }
    }

    override fun onDraw(canvas: Canvas) {
        val tex = textures ?: return
        if (sceneWDp <= 0f || sceneHDp <= 0f) return
        if (running && !choreographerPosted && isAttachedToWindow) {
            syncChoreographer()
        }
        val save = canvas.save()
        canvas.scale(densityScale, densityScale)
        renderer.drawSceneContents(canvas, sceneWDp, sceneHDp, sim, tex)
        canvas.restoreToCount(save)
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        pacer.reset()
        lastWallMs = SystemClock.elapsedRealtime()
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
            lastWallMs = SystemClock.elapsedRealtime()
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
 * Full-screen unclipped native `View` drawing the 3D almond eyelids & corneal gloss in logical dp.
 * Translates to `topDp` so `coverPath`'s 4% outer inflate NEVER clips at View edges,
 * and redraws ONLY when `openness` changes (0 fps when eyes are fully open!).
 */
private class OceanEyeEyelidsView(
    context: Context,
    private val renderer: OceanEyeCanvasRenderer,
) : View(context) {
    private var densityScale: Float = resources.displayMetrics.density.coerceAtLeast(1f)
    private var sceneWDp: Float = 0f
    private var sceneHDp: Float = 0f
    private var topDp: Float = 0f
    private var boxHDp: Float = 0f
    private var openness: Float = 1f

    fun updateLayout(density: Float, sceneW: Float, sceneH: Float, top: Float, boxH: Float) {
        val changed = abs(densityScale - density) > 0.001f ||
            abs(sceneWDp - sceneW) > 0.5f ||
            abs(sceneHDp - sceneH) > 0.5f ||
            abs(topDp - top) > 0.5f ||
            abs(boxHDp - boxH) > 0.5f
        densityScale = density.coerceAtLeast(1f)
        sceneWDp = sceneW
        sceneHDp = sceneH
        topDp = top
        boxHDp = boxH
        if (changed) invalidate()
    }

    fun updateOpenness(value: Float) {
        if (abs(openness - value) > 0.0005f) {
            openness = value
            invalidate()
        }
    }

    override fun onDraw(canvas: Canvas) {
        if (sceneWDp <= 0f || sceneHDp <= 0f) return
        val save = canvas.save()
        canvas.scale(densityScale, densityScale)
        canvas.translate(0f, topDp)
        renderer.drawEyelids(canvas, sceneWDp, sceneHDp, topDp, boxHDp, openness)
        canvas.restoreToCount(save)
    }
}

/**
 * Below-eye native `View` drawing the 12 subtle twinkling ambient bubbles strictly within the lower
 * band `[0.42 * boxH .. boxH]` (cutting 42% of 24fps dirty area and never overlapping the HWC video).
 */
private class OceanEyeBubblesView(
    context: Context,
    private val sim: OceanEyeSimulation,
    private val renderer: OceanEyeCanvasRenderer,
) : View(context) {
    private var textures: OceanEyeTextures? = null
    private var densityScale: Float = resources.displayMetrics.density.coerceAtLeast(1f)
    private var boxWDp: Float = 0f
    private var boxHDp: Float = 0f
    private var bandTopDp: Float = 0f

    fun updateMetrics(tex: OceanEyeTextures?, density: Float, boxW: Float, boxH: Float, bandTop: Float) {
        val changed = textures !== tex ||
            abs(densityScale - density) > 0.001f ||
            abs(boxWDp - boxW) > 0.5f ||
            abs(boxHDp - boxH) > 0.5f ||
            abs(bandTopDp - bandTop) > 0.5f
        textures = tex
        densityScale = density.coerceAtLeast(1f)
        boxWDp = boxW
        boxHDp = boxH
        bandTopDp = bandTop
        if (changed) invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        val tex = textures ?: return
        if (boxWDp <= 0f || boxHDp <= 0f) return
        val save = canvas.save()
        canvas.scale(densityScale, densityScale)
        canvas.translate(0f, -bandTopDp)
        renderer.drawBelowEyeBubbles(canvas, boxWDp, boxHDp, sim, tex)
        canvas.restoreToCount(save)
    }
}

/**
 * True 1:1 Native Android port of `OceanEyeDemoBackground` from `nam.apk`:
 * - Exact almond-shaped Ocean Eye positioned at `verticalAlign = -0.55` over `#061E36 -> #051529 -> #030C18`.
 * - Seamless looping `assets/videos/ocean_eye_demo.mp4` on HWC `SurfaceView` (`OceanLoopingVideoView`)
 *   with OneUI route-transition shield, pre-baked elliptical feather overlay & crisp `ocean_eye_demo.png` poster.
 * - Pre-baked 2-layer 8-frame anime mackerel atlas (180 swirling fish + 14 distant bg fish) + 116 atmosphere
 *   sprites rendered in 3 batched `Canvas.drawVertices` calls (API 28+) at 24fps via drift-compensated
 *   `Choreographer.postFrameCallbackDelayed` (0 Compose recompositions/sec).
 * - Merged single quarter-res pre-baked ambient + readability scrim bitmap & scoped lower-band BubblesView.
 * - Strictly hibernates at `0 fps` and releases video decoder whenever off-screen, covered, or backgrounded.
 */
@Composable
fun OceanEyeNativeBackground(
    retainVideo: Boolean,
    animate: Boolean,
    screenLive: Boolean = retainVideo,
    routeSettled: Boolean = true,
    includeBottomScrim: Boolean = false,
    controller: OceanEyeNativeController? = null,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val density = LocalDensity.current

    var textures by remember { mutableStateOf(OceanEyeTextures.peekCached()) }
    LaunchedEffect(Unit) {
        if (textures == null) {
            textures = OceanEyeTextures.acquire(context)
        }
    }

    val sim = remember { OceanEyeSimulation() }
    val renderer = remember { OceanEyeCanvasRenderer() }
    var trashBurstAnimating by remember { mutableStateOf(false) }
    val effectiveAnimate = animate || trashBurstAnimating
    var videoEverActivated by remember(retainVideo) { mutableStateOf(false) }
    if (retainVideo && effectiveAnimate && !videoEverActivated) {
        videoEverActivated = true
    }
    // OneUI SurfaceView Guardrail #1: only hold the HWC video hole while route transition is settled!
    val holdVideo = ((retainVideo && videoEverActivated) || (screenLive && trashBurstAnimating)) && routeSettled
    var videoReady by remember { mutableStateOf(false) }
    if (!holdVideo && videoReady) {
        videoReady = false
    }
    val animatedPosterAlpha by animateFloatAsState(
        targetValue = if (holdVideo && videoReady) 0f else 1f,
        animationSpec = tween(durationMillis = 600),
        label = "oceanEyePosterCover",
    )
    // Snap poster immediately opaque when leaving route so SurfaceView never exposes a black hole.
    val posterAlpha = if (!holdVideo) 1f else animatedPosterAlpha

    var sceneViewRef by remember { mutableStateOf<OceanEyeSceneView?>(null) }
    var eyelidsViewRef by remember { mutableStateOf<OceanEyeEyelidsView?>(null) }
    var bubblesViewRef by remember { mutableStateOf<OceanEyeBubblesView?>(null) }

    val backdropGradient = remember {
        Brush.verticalGradient(
            listOf(
                ComposeColor(0xFF061E36),
                ComposeColor(0xFF051529),
                ComposeColor(0xFF030C18),
            ),
        )
    }

    DisposableEffect(Unit) {
        OceanEyeTextureCache.markMounted(true)
        onDispose { OceanEyeTextureCache.markMounted(false) }
    }

    // Wire interactive controller callbacks cleanly into the native View (tap in px -> converted to dp)
    DisposableEffect(controller, animate, sceneViewRef) {
        val tapHandler: (Offset) -> Boolean = { pos ->
            sceneViewRef?.handleTapPx(pos.x, pos.y, canAnimate = animate) == true
        }
        val trashHandler: () -> Boolean = {
            val ok = sceneViewRef?.handleTriggerTrash() == true
            if (ok) trashBurstAnimating = true
            ok
        }
        controller?.onTap = tapHandler
        controller?.onTriggerTrash = trashHandler
        onDispose {
            if (controller?.onTap === tapHandler) controller.onTap = null
            if (controller?.onTriggerTrash === trashHandler) controller.onTriggerTrash = null
        }
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .background(backdropGradient),
    ) {
        val boxW = constraints.maxWidth.toFloat()
        val boxH = constraints.maxHeight.toFloat()
        val densityVal = density.density.coerceAtLeast(1f)
        val boxWDp = boxW / densityVal
        val boxHDp = boxH / densityVal

        val tex = textures
        val eyeFadeAlpha by animateFloatAsState(
            targetValue = if (tex != null) 1f else 0f,
            animationSpec = tween(durationMillis = 450),
            label = "oceanEyeFadeIn",
        )

        if (tex != null && boxW > 0f && boxH > 0f) {
            val sceneW = boxW
            val sceneH = boxW * tex.sceneHeight.toFloat() / tex.sceneWidth.coerceAtLeast(1).toFloat()
            val topPx = (boxH - sceneH) * (1f + OceanEyeSimulation.VERTICAL_ALIGN) * 0.5f

            val sceneWDpVal = sceneW / densityVal
            val sceneHDpVal = sceneH / densityVal
            val topDpVal = topPx / densityVal

            val sceneWDp = with(density) { sceneW.toDp() }
            val sceneHDp = with(density) { sceneH.toDp() }

            val bandTopPx = (boxH * OceanEyeSpriteBatcher.BUBBLE_BAND_TOP_FRACTION).roundToInt()
                .coerceIn(0, (boxH.roundToInt() - 1).coerceAtLeast(0))
            val bandTopDpVal = bandTopPx / densityVal
            val bandHeightDp = with(density) { (boxH - bandTopPx).coerceAtLeast(1f).toDp() }

            val ambientBmp = remember(boxW.roundToInt(), boxH.roundToInt(), includeBottomScrim) {
                OceanEyeAmbientCache.acquire(boxW.roundToInt(), boxH.roundToInt(), includeBottomScrim)
            }

            // OneUI SurfaceView Guardrail #2: NEVER wrap SurfaceView in `.alpha(< 1f)` (which forces
            // CompositingStrategy.Offscreen and breaks HWC overlay / LTPO). Fade-in is achieved via a
            // short-lived veil ON TOP when `eyeFadeAlpha < 0.999f`.
            Box(modifier = Modifier.fillMaxSize()) {
                // Clipped inner eye layers at exact verticalAlign = -0.55
                Box(
                    modifier = Modifier
                        .offset { IntOffset(0, topPx.roundToInt()) }
                        .width(sceneWDp)
                        .height(sceneHDp)
                        .clipToBounds(),
                ) {
                    // 1. Looping HD ocean water video (`ocean_eye_demo.mp4`) on HWC SurfaceView (0 GPU YUV blit!)
                    AndroidView(
                        modifier = Modifier.fillMaxSize(),
                        factory = { ctx ->
                            OceanLoopingVideoView(
                                context = ctx,
                                assetUri = "file:///android_asset/videos/ocean_eye_demo.mp4",
                                diagKey = "eye",
                                pausedSeekMs = 0L,
                                deferInitMs = 0L,
                                preferSurfaceView = true,
                                onFirstFrameChanged = { ready -> videoReady = ready },
                            )
                        },
                        update = { view ->
                            view.setPlaybackState(
                                retain = holdVideo,
                                play = holdVideo && effectiveAnimate,
                            )
                        },
                        onRelease = { view -> view.releaseNow() },
                    )

                    // 2. Instant crisp elliptical-masked still poster (`ocean_eye_demo.png`) ON TOP of
                    //    SurfaceView — smoothly fades out over 600ms once the first HWC video frame renders!
                    if (posterAlpha > 0.001f) {
                        Image(
                            bitmap = tex.scene.asImageBitmap(),
                            contentDescription = null,
                            contentScale = ContentScale.FillBounds,
                            modifier = Modifier
                                .fillMaxSize()
                                .alpha(posterAlpha),
                        )
                    }

                    // 3. Inverted-ellipse edge feather overlay mounted unconditionally so video never flashes corners
                    Image(
                        bitmap = tex.overlay.asImageBitmap(),
                        contentDescription = null,
                        contentScale = ContentScale.FillBounds,
                        modifier = Modifier.fillMaxSize(),
                    )

                    // 4. Native 24fps Ocean Eye living layers in logical dp (batched drawVertices, 0 GC alloc/frame!)
                    AndroidView(
                        modifier = Modifier.fillMaxSize(),
                        factory = { ctx ->
                            OceanEyeSceneView(ctx, sim, renderer).also { v ->
                                sceneViewRef = v
                                v.bindPeers(eyelidsViewRef, bubblesViewRef) {
                                    trashBurstAnimating = false
                                }
                            }
                        },
                        update = { view ->
                            sceneViewRef = view
                            view.bindPeers(eyelidsViewRef, bubblesViewRef) {
                                trashBurstAnimating = false
                            }
                            view.updateMetrics(tex, densityVal, boxWDp, boxHDp, sceneWDpVal, sceneHDpVal)
                            view.setAnimating(effectiveAnimate, trashBurstAnimating)
                        },
                        onRelease = { view ->
                            if (sceneViewRef === view) sceneViewRef = null
                            view.setAnimating(false, false)
                        },
                    )
                }

                // 5. Full-screen UNCLIPPED 3D almond eyelids (0 fps when fully open!)
                AndroidView(
                    modifier = Modifier.fillMaxSize(),
                    factory = { ctx ->
                        OceanEyeEyelidsView(ctx, renderer).also { v ->
                            eyelidsViewRef = v
                            sceneViewRef?.bindPeers(v, bubblesViewRef) {
                                trashBurstAnimating = false
                            }
                        }
                    },
                    update = { view ->
                        eyelidsViewRef = view
                        sceneViewRef?.bindPeers(view, null) {
                            trashBurstAnimating = false
                        }
                        view.updateLayout(densityVal, sceneWDpVal, sceneHDpVal, topDpVal, boxHDp)
                        view.updateOpenness(sim.blinkOpenness)
                    },
                    onRelease = { view ->
                        sceneViewRef?.clearPeerIfSame(eyelids = view)
                        if (eyelidsViewRef === view) eyelidsViewRef = null
                    },
                )

                // Short-lived fade-in veil while textures first appear (keeps SurfaceView ancestor alpha == 1f)
                if (eyeFadeAlpha < 0.999f) {
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .alpha((1f - eyeFadeAlpha).coerceIn(0f, 1f))
                            .background(backdropGradient),
                    )
                }
            }

            // 6. Single pre-baked quarter-res ambient mist + optional bottom readability scrim bitmap
            //    (collapses 4 full-screen Compose gradient Boxes into 1 texture pass!)
            Image(
                bitmap = ambientBmp.asImageBitmap(),
                contentDescription = null,
                contentScale = ContentScale.FillBounds,
                modifier = Modifier.fillMaxSize(),
            )

            // 7. 12 subtle twinkling ambient bubbles strictly scoped to the lower band below the eye
            AndroidView(
                modifier = Modifier
                    .offset { IntOffset(0, bandTopPx) }
                    .width(sceneWDp)
                    .height(bandHeightDp),
                factory = { ctx ->
                    OceanEyeBubblesView(ctx, sim, renderer).also { v ->
                        bubblesViewRef = v
                        sceneViewRef?.bindPeers(eyelidsViewRef, v) {
                            trashBurstAnimating = false
                        }
                    }
                },
                update = { view ->
                    bubblesViewRef = view
                    sceneViewRef?.bindPeers(null, view) {
                        trashBurstAnimating = false
                    }
                    view.updateMetrics(tex, densityVal, boxWDp, boxHDp, bandTopDpVal)
                },
                onRelease = { view ->
                    sceneViewRef?.clearPeerIfSame(bubbles = view)
                    if (bubblesViewRef === view) bubblesViewRef = null
                },
            )
        }
    }
}
