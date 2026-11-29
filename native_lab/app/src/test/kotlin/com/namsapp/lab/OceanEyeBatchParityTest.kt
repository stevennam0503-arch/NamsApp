package com.namsapp.lab

import com.namsapp.lab.ui.ocean.OceanEyeSimulation
import com.namsapp.lab.ui.ocean.OceanEyeSpriteBatcher
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs

class OceanEyeBatchParityTest {

    @Test
    fun quadIndicesFormValidTrianglePairs() {
        val indices = OceanEyeSpriteBatcher.buildQuadIndices(4)
        assertEquals(24, indices.size)
        // Quad 0: (0,1,2) & (0,2,3); Quad 3: (12,13,14) & (12,14,15)
        assertEquals(0.toShort(), indices[0])
        assertEquals(1.toShort(), indices[1])
        assertEquals(2.toShort(), indices[2])
        assertEquals(0.toShort(), indices[3])
        assertEquals(2.toShort(), indices[4])
        assertEquals(3.toShort(), indices[5])
        assertEquals(12.toShort(), indices[18])
        assertEquals(15.toShort(), indices[23])
    }

    @Test
    fun rotatedFishQuadMatchesCanvasTranslateRotateScaleMath() {
        val verts = FloatArray(8)
        val texs = FloatArray(8)
        val colors = IntArray(8)
        val next = OceanEyeSpriteBatcher.appendRotatedFishQuad(
            verts = verts,
            texs = texs,
            colors = colors,
            quadIndex = 0,
            px = 100f,
            py = 200f,
            headingRad = (PI / 2.0).toFloat(), // +90 deg clockwise: (x, y) -> (-y, x)
            scale = 0.5f,
            anchorX = 162f,
            anchorY = 64f,
            tileW = 256f,
            tileH = 128f,
            u0 = 0.5f,
            v0 = 0.5f,
            u1 = 255.5f,
            v1 = 127.5f,
            argb = 0x80ABCDEF.toInt(),
        )
        assertEquals(1, next)
        // Local top-left = (-81, -32) rotated +90deg -> (+32, -81) + (100, 200) = (132, 119)
        assertEquals(132f, verts[0], 1e-3f)
        assertEquals(119f, verts[1], 1e-3f)
        // Local bottom-right = (+47, +32) rotated +90deg -> (-32, +47) + (100, 200) = (68, 247)
        assertEquals(68f, verts[4], 1e-3f)
        assertEquals(247f, verts[5], 1e-3f)
        // UV & ARGB parity
        assertEquals(0.5f, texs[0], 1e-5f)
        assertEquals(127.5f, texs[5], 1e-5f)
        for (k in 0 until 4) {
            assertEquals(0x80ABCDEF.toInt(), colors[k])
        }
    }

    @Test
    fun rgbTablesMatchLegacyLightingFilterRanges() {
        assertEquals(32, OceanEyeSpriteBatcher.NEAR_FISH_RGB.size)
        assertEquals(32, OceanEyeSpriteBatcher.DEEP_FISH_RGB.size)
        assertEquals(16, OceanEyeSpriteBatcher.BG_FISH_RGB.size)
        assertEquals(8, OceanEyeSpriteBatcher.ATMO_RGB.size)

        // Brightest near fish (idx 31) must be pure white (255, 255, 255)
        assertEquals(0x00FFFFFF, OceanEyeSpriteBatcher.NEAR_FISH_RGB[31])
        // Darkest near fish (idx 0) must be (108, 170, 208)
        assertEquals((108 shl 16) or (170 shl 8) or 208, OceanEyeSpriteBatcher.NEAR_FISH_RGB[0])
        // ARGB packing preserves all 4 channels cleanly
        assertEquals(0xC86CAAD0.toInt(), OceanEyeSpriteBatcher.argbWithRgb24(200, OceanEyeSpriteBatcher.NEAR_FISH_RGB[0]))
    }

    @Test
    fun bubbleBandNeverClipsVisibleBelowEyeBubbles() {
        val sim = OceanEyeSimulation()
        val boxW = 412f
        val boxH = 915f
        val sceneW = 412f
        val sceneH = 232f
        sim.ensurePhysicsInitialized(sceneW, sceneH)
        sim.ensureFishInitialized(sceneW, sceneH)
        sim.ensureBubblesInitialized(boxW, boxH)

        val bandTopDp = boxH * OceanEyeSpriteBatcher.BUBBLE_BAND_TOP_FRACTION
        // Step through 20 seconds of bubble motion and verify NO visible bubble extends above bandTopDp
        var nowMs = 0L
        for (step in 0 until 480) {
            nowMs += 42L
            sim.stepFrame(
                dtSec = 1f / 24f,
                nowMs = nowMs,
                sceneW = sceneW,
                sceneH = sceneH,
                boxW = boxW,
                boxH = boxH,
            )
            for (i in 0 until sim.bubbleCount) {
                if (sim.bubAlpha[i] > 0) {
                    val topEdge = sim.bubPy[i] - 64f * sim.bubScale[i]
                    assertTrue(
                        "Visible bubble $i (alpha=${sim.bubAlpha[i]}, py=${sim.bubPy[i]}, topEdge=$topEdge) clipped by bandTopDp=$bandTopDp",
                        topEdge >= bandTopDp - 4f,
                    )
                }
            }
        }
        assertTrue("Expected simulation time to advance cleanly", abs(sim.time - 20f) < 0.2f)
    }
}
