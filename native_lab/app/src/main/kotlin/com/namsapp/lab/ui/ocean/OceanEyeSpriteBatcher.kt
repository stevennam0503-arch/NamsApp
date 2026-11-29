package com.namsapp.lab.ui.ocean

import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * Pure-Kotlin, zero-allocation quad mesh packer for `Canvas.drawVertices` (API 28+ HWUI batching).
 *
 * Packs all 116 atmosphere motes, all 194 fish (14 bgFish + 180 mackerel), and all 12 below-eye
 * bubbles into 3 single batched GPU draw calls with exact per-vertex ARGB modulation matching the
 * legacy `LightingColorFilter(rgb, 0)` + `paint.alpha` tables 1:1.
 */
internal object OceanEyeSpriteBatcher {

    /**
     * Vertical top fraction for `OceanEyeBubblesView`.
     * `OceanEyeSimulation.stepBubbles` strictly fades all bubbles to `alpha == 0` for `y <= 0.44f`,
     * so clamping the bubble band to `[0.42f .. 1.0f]` eliminates 42% of 24fps dirty-rect area
     * and prevents any overlap with the Ocean Eye HWC video rectangle above it.
     */
    const val BUBBLE_BAND_TOP_FRACTION = 0.42f

    /** Half-texel inset to prevent bilinear filtering bleed across adjacent atlas tiles. */
    const val UV_INSET = 0.5f

    const val MAX_FISH_QUADS = OceanEyeSimulation.BG_FISH_COUNT + 180
    const val MAX_ATMO_QUADS = OceanEyeSimulation.ATMO_SPRITE_COUNT
    const val MAX_BUBBLE_QUADS = 16

    val NEAR_FISH_RGB: IntArray = IntArray(32) { idx ->
        val light = idx / 31f
        val r = (108 + 147 * light).roundToInt().coerceIn(108, 255)
        val g = (170 + 85 * light).roundToInt().coerceIn(170, 255)
        val b = (208 + 47 * light).roundToInt().coerceIn(208, 255)
        (r shl 16) or (g shl 8) or b
    }

    val DEEP_FISH_RGB: IntArray = IntArray(32) { idx ->
        val light = idx / 31f
        val r = (78 + 106 * light).roundToInt().coerceIn(78, 226)
        val g = (154 + 80 * light).roundToInt().coerceIn(154, 242)
        val b = (202 + 50 * light).roundToInt().coerceIn(202, 255)
        (r shl 16) or (g shl 8) or b
    }

    val BG_FISH_RGB: IntArray = IntArray(16) { idx ->
        val rightSun = idx / 15f
        val r = (82 - 64 * rightSun).roundToInt().coerceIn(14, 92)
        val g = (168 - 98 * rightSun).roundToInt().coerceIn(62, 182)
        val b = (212 - 102 * rightSun).roundToInt().coerceIn(100, 224)
        (r shl 16) or (g shl 8) or b
    }

    val ATMO_RGB: IntArray = intArrayOf(
        0x00D8FAFF,
        0x005EF8EC,
        0x0060C6FF,
        0x00BAFFF8,
        0x00B6E8FF,
        0x006EFCF4,
        0x00DEFFFC,
        0x008CEEFD,
    )

    fun argbWithRgb24(alpha: Int, rgb24: Int): Int {
        val a = alpha.coerceIn(0, 255)
        return (a shl 24) or (rgb24 and 0x00FFFFFF)
    }

    fun buildQuadIndices(maxQuads: Int): ShortArray {
        val out = ShortArray(maxQuads * 6)
        for (q in 0 until maxQuads) {
            val v = q * 4
            val i = q * 6
            out[i] = v.toShort()
            out[i + 1] = (v + 1).toShort()
            out[i + 2] = (v + 2).toShort()
            out[i + 3] = v.toShort()
            out[i + 4] = (v + 2).toShort()
            out[i + 5] = (v + 3).toShort()
        }
        return out
    }

    fun appendAxisAlignedQuad(
        verts: FloatArray,
        texs: FloatArray,
        colors: IntArray,
        quadIndex: Int,
        cx: Float,
        cy: Float,
        halfSize: Float,
        u0: Float,
        v0: Float,
        u1: Float,
        v1: Float,
        argb: Int,
    ): Int {
        val f = quadIndex * 8
        val c = quadIndex * 4
        val left = cx - halfSize
        val top = cy - halfSize
        val right = cx + halfSize
        val bottom = cy + halfSize

        verts[f] = left
        verts[f + 1] = top
        verts[f + 2] = right
        verts[f + 3] = top
        verts[f + 4] = right
        verts[f + 5] = bottom
        verts[f + 6] = left
        verts[f + 7] = bottom

        texs[f] = u0
        texs[f + 1] = v0
        texs[f + 2] = u1
        texs[f + 3] = v0
        texs[f + 4] = u1
        texs[f + 5] = v1
        texs[f + 6] = u0
        texs[f + 7] = v1

        colors[c] = argb
        colors[c + 1] = argb
        colors[c + 2] = argb
        colors[c + 3] = argb
        return quadIndex + 1
    }

    fun appendRotatedFishQuad(
        verts: FloatArray,
        texs: FloatArray,
        colors: IntArray,
        quadIndex: Int,
        px: Float,
        py: Float,
        headingRad: Float,
        scale: Float,
        anchorX: Float,
        anchorY: Float,
        tileW: Float,
        tileH: Float,
        u0: Float,
        v0: Float,
        u1: Float,
        v1: Float,
        argb: Int,
    ): Int {
        val f = quadIndex * 8
        val c = quadIndex * 4

        val lx0 = -anchorX * scale
        val ly0 = -anchorY * scale
        val lx1 = (tileW - anchorX) * scale
        val ly1 = (tileH - anchorY) * scale

        val cs = cos(headingRad)
        val sn = sin(headingRad)

        val x0cs = lx0 * cs
        val x0sn = lx0 * sn
        val x1cs = lx1 * cs
        val x1sn = lx1 * sn
        val y0cs = ly0 * cs
        val y0sn = ly0 * sn
        val y1cs = ly1 * cs
        val y1sn = ly1 * sn

        // Top-left (lx0, ly0)
        verts[f] = px + x0cs - y0sn
        verts[f + 1] = py + x0sn + y0cs
        // Top-right (lx1, ly0)
        verts[f + 2] = px + x1cs - y0sn
        verts[f + 3] = py + x1sn + y0cs
        // Bottom-right (lx1, ly1)
        verts[f + 4] = px + x1cs - y1sn
        verts[f + 5] = py + x1sn + y1cs
        // Bottom-left (lx0, ly1)
        verts[f + 6] = px + x0cs - y1sn
        verts[f + 7] = py + x0sn + y1cs

        texs[f] = u0
        texs[f + 1] = v0
        texs[f + 2] = u1
        texs[f + 3] = v0
        texs[f + 4] = u1
        texs[f + 5] = v1
        texs[f + 6] = u0
        texs[f + 7] = v1

        colors[c] = argb
        colors[c + 1] = argb
        colors[c + 2] = argb
        colors[c + 3] = argb
        return quadIndex + 1
    }
}
