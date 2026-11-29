package com.namsapp.lab.ui.ocean

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlin.math.PI
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * 1:1 Native Android port of `_CoralEyeTextures` from
 * `lib/presentation/demo/ocean_eye_demo_textures.dart`.
 *
 * Pre-bakes all heavy bitmaps ONCE on `Dispatchers.Default` and caches them cleanly:
 * - `scene`: `assets/images/ocean_eye_demo.png` (max 1280px width) feathered with an elliptical alpha mask.
 * - `overlay`: Half-res inverted elliptical vignette matching the backdrop gradient so the rectangular
 *   `TextureView` (`ocean_eye_demo.mp4`) blends seamlessly into the dark ocean backdrop.
 * - `fishAtlas`: `2048 x 256` 2-row anime mackerel atlas (8 smooth sinusoidal swim frames x 2 depth layers).
 * - `moteAtlas`: `256 x 128` 2-tile soft radial halo + crisp core atlas for water motes, reef glow, plankton & bubbles.
 */
object OceanEyeTextureCache {
    @Volatile
    private var activeMountCount: Int = 0

    fun markMounted(mounted: Boolean) {
        synchronized(this) {
            activeMountCount = (activeMountCount + if (mounted) 1 else -1).coerceAtLeast(0)
        }
    }

    fun evictIfUnused() {
        val shouldEvict = synchronized(this) { activeMountCount == 0 }
        if (shouldEvict) {
            OceanEyeTextures.evictCached()
            OceanEyeAmbientCache.evict()
        }
    }
}

/**
 * Single quarter-resolution pre-baked ambient mist + optional bottom readability scrim bitmap.
 * Replaces 4 stacked full-screen Compose gradient `Box` layers (3 ambient layers + NowPlaying scrim)
 * with 1 single texture pass, cutting ambient full-screen overdraw by 75% with mathematically
 * identical SRC_OVER gradient composition.
 */
internal object OceanEyeAmbientCache {
    private var cachedKey: Long = 0L
    private var cachedBitmap: Bitmap? = null

    fun acquire(boxWPx: Int, boxHPx: Int, includeBottomScrim: Boolean): Bitmap {
        val targetW = (boxWPx / 4).coerceIn(64, 512)
        val targetH = (boxHPx / 4).coerceIn(64, 1024)
        val key = (targetW.toLong() shl 20) or (targetH.toLong() shl 1) or if (includeBottomScrim) 1L else 0L
        synchronized(this) {
            val existing = cachedBitmap
            if (existing != null && !existing.isRecycled && cachedKey == key) {
                return existing
            }
            existing?.takeIf { !it.isRecycled }?.recycle()
            val bmp = bake(targetW, targetH, includeBottomScrim)
            cachedBitmap = bmp
            cachedKey = key
            return bmp
        }
    }

    fun evict() {
        synchronized(this) {
            cachedBitmap?.takeIf { !it.isRecycled }?.recycle()
            cachedBitmap = null
            cachedKey = 0L
        }
    }

    private fun bake(w: Int, h: Int, includeBottomScrim: Boolean): Bitmap {
        val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val wf = w.toFloat()
        val hf = h.toFloat()
        val shortest = kotlin.math.min(wf, hf).coerceAtLeast(1f)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG)

        // 1. Top radial aqua mist (`ocean_eye_demo_background.dart:791-803`)
        paint.shader = RadialGradient(
            wf * 0.5f,
            hf * 0.04f,
            (shortest * 0.56f).coerceAtLeast(1f),
            intArrayOf(0x161B80A8, 0x080B3B58, 0x00030C18),
            floatArrayOf(0f, 0.58f, 1f),
            Shader.TileMode.CLAMP,
        )
        canvas.drawRect(0f, 0f, wf, hf, paint)

        // 2. Lower-center ambient cyan glow (`ocean_eye_demo_background.dart:804-820`)
        paint.shader = RadialGradient(
            wf * 0.5f,
            hf * 0.62f,
            (shortest * 0.72f).coerceAtLeast(1f),
            intArrayOf(0x2226A2C8, 0x10125B7C, 0x05082A42, 0x00030C18),
            floatArrayOf(0f, 0.42f, 0.78f, 1f),
            Shader.TileMode.CLAMP,
        )
        canvas.drawRect(0f, 0f, wf, hf, paint)

        // 3. Lower dark depth vignette (`ocean_eye_demo_background.dart:821-834`)
        paint.shader = LinearGradient(
            0f,
            0f,
            0f,
            hf,
            intArrayOf(0x00030B16, 0x00030B16, 0x64030B16, 0xB4030B16.toInt()),
            floatArrayOf(0f, 0.50f, 0.78f, 1f),
            Shader.TileMode.CLAMP,
        )
        canvas.drawRect(0f, 0f, wf, hf, paint)

        // 4. Optional NowPlaying bottom readability scrim (`now_playing_screen.dart:297-315`)
        if (includeBottomScrim) {
            paint.shader = LinearGradient(
                0f,
                0f,
                0f,
                hf,
                intArrayOf(0x00000000, 0x00000000, 0x3D000000, 0x74000000),
                floatArrayOf(0f, 0.48f, 0.78f, 1f),
                Shader.TileMode.CLAMP,
            )
            canvas.drawRect(0f, 0f, wf, hf, paint)
        }
        return out
    }
}

class OceanEyeTextures private constructor(
    val scene: Bitmap,
    val overlay: Bitmap,
    val fishAtlas: Bitmap,
    val moteAtlas: Bitmap,
    val sceneWidth: Int,
    val sceneHeight: Int,
) {
    fun recycleAll() {
        if (!scene.isRecycled) scene.recycle()
        if (!overlay.isRecycled) overlay.recycle()
        if (!fishAtlas.isRecycled) fishAtlas.recycle()
        if (!moteAtlas.isRecycled) moteAtlas.recycle()
    }

    companion object {
        private val lock = Mutex()
        @Volatile
        private var cached: OceanEyeTextures? = null

        fun peekCached(): OceanEyeTextures? = cached?.takeIf { !it.scene.isRecycled }

        fun evictCached() {
            val old = cached
            cached = null
            old?.recycleAll()
        }

        suspend fun acquire(context: Context): OceanEyeTextures {
            peekCached()?.let { return it }
            return lock.withLock {
                peekCached()?.let { return it }
                val built = withContext(Dispatchers.Default) {
                    bakeAll(context.applicationContext)
                }
                cached = built
                built
            }
        }

        private fun bakeAll(context: Context): OceanEyeTextures {
            val fishAtlas = bakeFishAtlas()
            val moteAtlas = bakeMoteAtlas()
            val source = context.assets.open("images/ocean_eye_demo.png").use {
                BitmapFactory.decodeStream(it)
            } ?: Bitmap.createBitmap(1280, 720, Bitmap.Config.ARGB_8888).apply {
                eraseColor(0xFF0A3960.toInt())
            }
            val scene = bakeScene(source)
            if (source !== scene) source.recycle()
            val overlay = bakeOverlay(scene.width, scene.height)
            return OceanEyeTextures(
                scene = scene,
                overlay = overlay,
                fishAtlas = fishAtlas,
                moteAtlas = moteAtlas,
                sceneWidth = scene.width,
                sceneHeight = scene.height,
            )
        }

        private fun bakeScene(source: Bitmap): Bitmap {
            val targetW = if (source.width > 1280) 1280 else source.width.coerceAtLeast(1)
            val targetH = ((source.height.toFloat() * targetW) / source.width.coerceAtLeast(1))
                .roundToInt()
                .coerceAtLeast(1)
            val out = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(out)
            val full = RectF(0f, 0f, targetW.toFloat(), targetH.toFloat())
            val src = Rect(0, 0, source.width, source.height)

            val imgPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            canvas.drawBitmap(source, src, full, imgPaint)

            val maskPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN)
                shader = createEllipseShader(
                    cx = targetW * 0.5f,
                    cy = targetH * 0.5f,
                    rx = targetW * 0.5f,
                    ry = targetH * 0.5f,
                    colors = intArrayOf(Color.WHITE, Color.WHITE, 0x00FFFFFF),
                    stops = floatArrayOf(0f, 0.93f, 1f),
                )
            }
            canvas.drawRect(full, maskPaint)
            return out
        }

        private fun bakeOverlay(width: Int, height: Int): Bitmap {
            val targetW = (width / 2).coerceIn(1, width)
            val targetH = (height / 2).coerceIn(1, height)
            val out = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(out)
            val w = targetW.toFloat()
            val h = targetH.toFloat()
            val full = RectF(0f, 0f, w, h)

            val saved = canvas.saveLayer(full, null)
            canvas.drawRect(
                full,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(
                        0f,
                        0f,
                        0f,
                        h,
                        intArrayOf(0xFF061B32.toInt(), 0xFF05162A.toInt()),
                        null,
                        Shader.TileMode.CLAMP,
                    )
                },
            )
            canvas.drawRect(
                full,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN)
                    shader = createEllipseShader(
                        cx = w * 0.5f,
                        cy = h * 0.5f,
                        rx = w * 0.5f,
                        ry = h * 0.5f,
                        colors = intArrayOf(0x00FFFFFF, 0x00FFFFFF, Color.WHITE),
                        stops = floatArrayOf(0f, 0.93f, 1f),
                    )
                },
            )
            canvas.restoreToCount(saved)
            return out
        }

        fun createEllipseShader(
            cx: Float,
            cy: Float,
            rx: Float,
            ry: Float,
            colors: IntArray,
            stops: FloatArray,
        ): Shader {
            val shader = RadialGradient(
                0f,
                0f,
                1f,
                colors,
                stops,
                Shader.TileMode.CLAMP,
            )
            val matrix = Matrix().apply {
                setScale(rx.coerceAtLeast(1f), ry.coerceAtLeast(1f))
                postTranslate(cx, cy)
            }
            shader.setLocalMatrix(matrix)
            return shader
        }

        /**
         * 2048 x 256 2-row mackerel atlas:
         * - Row 0 (y = 0..128): crisp near/mid mackerel with silver gradient, 6 stripes, gill, fins, eye highlight.
         * - Row 1 (y = 128..256): soft deep-water ocean-blended mackerel without harsh dark outlines.
         */
        private fun bakeFishAtlas(): Bitmap {
            val bmp = Bitmap.createBitmap(2048, 256, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bmp)
            for (frame in 0 until 8) {
                val phase = (frame / 8.0) * PI * 2.0

                canvas.save()
                canvas.translate(frame * 256f, 0f)
                canvas.scale(1.6f, 1.6f)
                drawFishFrame(canvas, phase, deepLayer = false)
                canvas.restore()

                canvas.save()
                canvas.translate(frame * 256f, 128f)
                canvas.scale(1.6f, 1.6f)
                drawFishFrame(canvas, phase, deepLayer = true)
                canvas.restore()
            }
            return bmp
        }

        /**
         * 256 x 128 2-tile soft glow atlas (pure white so `LightingColorFilter` tints cleanly at 0 alloc/frame):
         * - Tile 0 (0..128): soft radial halo
         * - Tile 1 (128..256): bright soft-edged core dot
         */
        private fun bakeMoteAtlas(): Bitmap {
            val bmp = Bitmap.createBitmap(256, 128, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bmp)
            val haloPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = RadialGradient(
                    64f,
                    64f,
                    48f,
                    intArrayOf(0xFFFFFFFF.toInt(), 0x5AFFFFFF, 0x00FFFFFF),
                    floatArrayOf(0f, 0.45f, 1f),
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawCircle(64f, 64f, 48f, haloPaint)

            val corePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = RadialGradient(
                    192f,
                    64f,
                    48f,
                    intArrayOf(0xFFFFFFFF.toInt(), 0xF2FFFFFF.toInt(), 0x00FFFFFF),
                    floatArrayOf(0f, 0.74f, 1f),
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawCircle(192f, 64f, 48f, corePaint)
            return bmp
        }

        private fun drawFishFrame(canvas: Canvas, phase: Double, deepLayer: Boolean) {
            val noseX = 142f
            val bodyLen = 96f
            val steps = 16

            fun waveY(t: Double): Float =
                (40.0 + sin(phase - t * 4.2) * (0.06 + 0.94 * t * t) * 7.8).toFloat()

            fun halfW(t: Double): Float {
                if (t < 0.28) return (sin((t / 0.28) * (PI * 0.5)) * 9.4).toFloat()
                val u = (t - 0.28) / 0.72
                return (9.4 * (1.0 - u).pow(1.35) + 1.3).toFloat()
            }

            val pedX = noseX - bodyLen
            val pedY = waveY(1.0)
            val tailTipX = pedX - 26f
            val tailNotchX = pedX - 11f
            val tailY = waveY(1.25)

            // 1. Forked mackerel tail
            val tail = Path().apply {
                moveTo(pedX + 5f, pedY - 2f)
                quadTo(pedX - 9f, tailY - 10.5f, tailTipX, tailY - 14.5f)
                quadTo(pedX - 13.5f, tailY - 4.8f, tailNotchX, tailY)
                quadTo(pedX - 13.5f, tailY + 4.8f, tailTipX, tailY + 14.5f)
                quadTo(pedX - 9f, tailY + 10.5f, pedX + 5f, pedY + 2f)
                close()
            }
            canvas.drawPath(
                tail,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(
                        pedX,
                        tailY,
                        tailTipX,
                        tailY,
                        if (deepLayer) intArrayOf(0xB81E5D84.toInt(), 0x96327BA4.toInt())
                        else intArrayOf(0xE01A557B.toInt(), 0xC2327BA4.toInt()),
                        null,
                        Shader.TileMode.CLAMP,
                    )
                },
            )
            if (!deepLayer) {
                canvas.drawPath(
                    tail,
                    Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.STROKE
                        strokeWidth = 0.95f
                        color = 0x88082840.toInt()
                    },
                )
            }

            // 2. Dorsal fin
            val dorsalFin = Path().apply {
                moveTo(noseX - 0.38f * bodyLen, waveY(0.38) - halfW(0.38) + 1.2f)
                quadTo(
                    noseX - 0.50f * bodyLen,
                    waveY(0.50) - halfW(0.50) - 8.2f,
                    noseX - 0.60f * bodyLen,
                    waveY(0.60) - halfW(0.60) + 1.2f,
                )
                close()
            }
            canvas.drawPath(
                dorsalFin,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = if (deepLayer) 0xA8246A92.toInt() else 0xD8246890.toInt()
                },
            )
            if (!deepLayer) {
                canvas.drawPath(
                    dorsalFin,
                    Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.STROKE
                        strokeWidth = 0.85f
                        color = 0x7C082840
                    },
                )
            }

            // 3. Anal fin
            val analFin = Path().apply {
                moveTo(noseX - 0.62f * bodyLen, waveY(0.62) + halfW(0.62) - 1.0f)
                quadTo(
                    noseX - 0.71f * bodyLen,
                    waveY(0.71) + halfW(0.71) + 5.2f,
                    noseX - 0.78f * bodyLen,
                    waveY(0.78) + halfW(0.78) - 0.8f,
                )
                close()
            }
            canvas.drawPath(
                analFin,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = if (deepLayer) 0x90347EA4.toInt() else 0xC03880A6.toInt()
                },
            )

            // 4. Streamlined body contour
            val body = Path().apply {
                moveTo(noseX, waveY(0.0))
                for (i in 1..steps) {
                    val t = i.toDouble() / steps
                    lineTo(noseX - (t * bodyLen).toFloat(), waveY(t) - halfW(t))
                }
                for (i in steps downTo 1) {
                    val t = i.toDouble() / steps
                    lineTo(noseX - (t * bodyLen).toFloat(), waveY(t) + halfW(t))
                }
                close()
            }
            canvas.drawPath(
                body,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(
                        94f,
                        30f,
                        94f,
                        50f,
                        if (deepLayer) {
                            intArrayOf(
                                0xCC165A86.toInt(),
                                0xD62E7EA8.toInt(),
                                0xDC6EBAD8.toInt(),
                                0xE29AD6EA.toInt(),
                                0xCC2C7098.toInt(),
                            )
                        } else {
                            intArrayOf(
                                0xFF175B87.toInt(),
                                0xFF338BB8.toInt(),
                                0xFFB4E4F4.toInt(),
                                0xFFF2FCFF.toInt(),
                                0xFF478CAE.toInt(),
                            )
                        },
                        floatArrayOf(0f, 0.30f, 0.48f, 0.78f, 1f),
                        Shader.TileMode.CLAMP,
                    )
                },
            )

            // 5. 6 mackerel tiger stripes along back
            val stripePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = if (deepLayer) 1.3f else 1.55f
                strokeCap = Paint.Cap.ROUND
                color = if (deepLayer) 0x360C3654 else 0x6E0A2B45
            }
            for (s in 0 until 6) {
                val t = 0.22 + s * 0.095
                val sx = noseX - (t * bodyLen).toFloat()
                val sy = waveY(t)
                val hw = halfW(t)
                canvas.drawLine(sx, sy - hw * 0.86f, sx - 4.2f, sy - hw * 0.06f, stripePaint)
            }

            // 6. Gill curve
            if (!deepLayer) {
                val gillX = noseX - 23f
                val gillY = waveY(0.24)
                val gillPath = Path().apply {
                    moveTo(gillX, gillY - 3.5f)
                    quadTo(gillX - 4f, gillY + 0.8f, gillX - 2.6f, gillY + 4.8f)
                }
                canvas.drawPath(
                    gillPath,
                    Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.STROKE
                        strokeWidth = 1.2f
                        strokeCap = Paint.Cap.ROUND
                        color = 0x980A2D48.toInt()
                    },
                )
            }

            // 7. Pectoral fin
            val finY = waveY(0.30)
            val pecFin = Path().apply {
                moveTo(noseX - 0.24f * bodyLen, finY + 2.2f)
                quadTo(noseX - 0.36f * bodyLen, finY + 13.0f, noseX - 0.44f * bodyLen, finY + 8.0f)
                quadTo(noseX - 0.34f * bodyLen, finY + 5.2f, noseX - 0.24f * bodyLen, finY + 2.2f)
                close()
            }
            canvas.drawPath(
                pecFin,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = if (deepLayer) 0x883D84A8.toInt() else 0xC64D92B4.toInt()
                },
            )
            if (!deepLayer) {
                canvas.drawPath(
                    pecFin,
                    Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.STROKE
                        strokeWidth = 0.85f
                        color = 0x70082840
                    },
                )
            }

            // 8. Dorsal silver sheen
            val sheen = Path().apply {
                moveTo(noseX - 11f, waveY(0.12) - 2.2f)
                quadTo(noseX - 44f, waveY(0.46) - 4.0f, noseX - 74f, waveY(0.78) - 1.4f)
            }
            canvas.drawPath(
                sheen,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    strokeWidth = if (deepLayer) 1.15f else 1.55f
                    strokeCap = Paint.Cap.ROUND
                    color = if (deepLayer) 0x52B4EAFA else 0xBCEEFAFF.toInt()
                },
            )

            // 9. Soft ocean body outline
            canvas.drawPath(
                body,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    strokeWidth = if (deepLayer) 0.85f else 1.15f
                    color = if (deepLayer) 0x380B3B5C else 0xA407243A.toInt()
                },
            )

            // 10. Anime eye
            val eyeX = noseX - 11.5f
            val eyeY = waveY(0.11) - 1.6f
            if (deepLayer) {
                canvas.drawCircle(eyeX, eyeY, 2.1f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x7A092C44 })
            } else {
                canvas.drawCircle(eyeX, eyeY, 3.0f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xE8D8F2FF.toInt() })
                canvas.drawCircle(eyeX, eyeY, 1.85f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xE6051A2C.toInt() })
                canvas.drawCircle(eyeX + 0.65f, eyeY - 0.65f, 0.80f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE })
            }
        }
    }
}
