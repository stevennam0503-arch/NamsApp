package com.namsapp.lab.ui.ocean

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.random.Random

enum class OceanEyePhase {
    IDLE,
    IDLE_BLINK,
    SCATTER_DELAY,
    SCATTER_BLINK,
    TRASH_DRIFT_IN,
    TRASH_SNAG,
    TRASH_REEL_UP,
    TRASH_BLINK,
}

/**
 * Pure Kotlin 1:1 port of `_DemoSimulation` + `_OceanEyeDemoBackgroundState` phase state machine
 * from `lib/presentation/demo/ocean_eye_demo_simulation.dart` & `ocean_eye_demo_background.dart`.
 *
 * Uses strictly pre-allocated primitive arrays (`FloatArray` / `ByteArray` / `IntArray`) for
 * **0 GC allocations per frame at 24 fps**, and has ZERO Android UI dependencies so it can be
 * thoroughly verified by JVM unit tests!
 */
class OceanEyeSimulation(
    val fishCount: Int = 180,
    val bubbleCount: Int = 12,
    val secondsPerRevolution: Int = 60,
    val clockwise: Boolean = true,
    val blinkEnabled: Boolean = true,
    val blinkMinSeconds: Int = 20,
    val blinkMaxSeconds: Int = 35,
    val blinkCloseMillis: Long = 850L,
    val blinkHoldMillis: Long = 200L,
    val blinkOpenMillis: Long = 1100L,
    val trashProbability: Double = 0.30,
    private val rng: Random = Random.Default,
) {
    companion object {
        const val ANCHOR_X = 144f
        const val ANCHOR_Y = 64f
        const val LINE_NODE_COUNT = 10
        const val MOTE_COUNT = 32
        const val REEF_BIO_COUNT = 14
        const val BIO_PLANKTON_COUNT = 28
        const val ATMO_SPRITE_COUNT = MOTE_COUNT + REEF_BIO_COUNT * 2 + BIO_PLANKTON_COUNT * 2
        const val BG_FISH_COUNT = 14

        // Shared exact Ocean Eye geometry constants matching nam.apk
        const val SWIRL_CENTER_X = 0.506f
        const val SWIRL_CENTER_Y = 0.488f
        const val EYE_CENTER_X = 0.506f
        const val EYE_CENTER_Y = 0.446f
        const val EYE_RADIUS_Y = 0.345f
        const val IRIS_RADIUS_FACTOR = 0.386f
        const val VERTICAL_ALIGN = -0.55f

        const val BLINK_HALF_WIDTH_FACTOR = 0.68f
        const val BLINK_OPEN_UPPER = 1.30f
        const val BLINK_OPEN_LOWER = 1.30f
        const val BLINK_UPPER_SHARE = 0.80f
        const val BLINK_CLOSED_BOW = 0.12f

        const val COLOR_MOTE = 0       // 0xD8FAFF
        const val COLOR_REEF_HALO_A = 1 // 0x5EF8EC
        const val COLOR_REEF_HALO_B = 2 // 0x60C6FF
        const val COLOR_REEF_CORE_A = 3 // 0xBAFFF8
        const val COLOR_REEF_CORE_B = 4 // 0xB6E8FF
        const val COLOR_BIO_HALO = 5   // 0x6EFCF4
        const val COLOR_BIO_CORE = 6   // 0xDEFFFC
        const val COLOR_BUBBLE = 7     // 0x8CEEFD

        private const val TWO_PI = (PI * 2.0).toFloat()

        fun easeInOutSine(t: Float): Float {
            val c = t.coerceIn(0f, 1f)
            return (-(cos(PI * c) - 1.0) * 0.5).toFloat()
        }

        fun easeInOutCubic(t: Float): Float {
            val c = t.coerceIn(0f, 1f)
            return if (c < 0.5f) {
                4f * c * c * c
            } else {
                val u = -2f * c + 2f
                1f - (u * u * u) * 0.5f
            }
        }
    }

    // Internal fish state
    private val angle = FloatArray(fishCount)
    private val orbitR = FloatArray(fishCount)
    private val depth = FloatArray(fishCount)
    private val angSpeed = FloatArray(fishCount)
    private val sizeScale = FloatArray(fishCount)
    private val swimPhase = FloatArray(fishCount)
    private val swimFreq = FloatArray(fishCount)
    private val radialBobPhase = FloatArray(fishCount)
    private val shimmerPhase = FloatArray(fishCount)
    private val velX = FloatArray(fishCount)
    private val velY = FloatArray(fishCount)
    private val curX = FloatArray(fishCount)
    private val curY = FloatArray(fishCount)
    private val curHeading = FloatArray(fishCount)
    private val startHeading = FloatArray(fishCount)
    private val targetHeading = FloatArray(fishCount)
    private val fled = ByteArray(fishCount)
    private val fishSpooked = ByteArray(fishCount)
    private val avoidX = FloatArray(fishCount)
    private val avoidY = FloatArray(fishCount)
    private val avoidVx = FloatArray(fishCount)
    private val avoidVy = FloatArray(fishCount)
    private val panicEnergy = FloatArray(fishCount)
    private val fishTurnBias = FloatArray(fishCount)
    private val fishSensitivity = FloatArray(fishCount)
    private val shockReacted = ByteArray(fishCount)

    // Render buffers for 180 swirling fish (0 alloc per frame)
    val fishPx = FloatArray(fishCount)
    val fishPy = FloatArray(fishCount)
    val fishHeading = FloatArray(fishCount)
    val fishScale = FloatArray(fishCount)
    val fishFrame = IntArray(fishCount)
    val fishDeep = BooleanArray(fishCount)
    val fishAlpha = IntArray(fishCount)
    val fishLightBucket = IntArray(fishCount) // 0..31

    // 14 distant background fish
    private val bgFishX = FloatArray(BG_FISH_COUNT)
    private val bgFishY = FloatArray(BG_FISH_COUNT)
    private val bgFishVx = FloatArray(BG_FISH_COUNT)
    private val bgFishScale = FloatArray(BG_FISH_COUNT)
    private val bgFishSwim = FloatArray(BG_FISH_COUNT)
    private val bgFishBob = FloatArray(BG_FISH_COUNT)

    val bgPx = FloatArray(BG_FISH_COUNT)
    val bgPy = FloatArray(BG_FISH_COUNT)
    val bgHeading = FloatArray(BG_FISH_COUNT)
    val bgScale = FloatArray(BG_FISH_COUNT)
    val bgFrame = IntArray(BG_FISH_COUNT)
    val bgAlpha = IntArray(BG_FISH_COUNT)
    val bgSunBucket = IntArray(BG_FISH_COUNT) // 0..15

    // 12 below-eye bubbles
    private val bubbleX = FloatArray(bubbleCount)
    private val bubbleY = FloatArray(bubbleCount)
    private val bubbleSpeed = FloatArray(bubbleCount)
    private val bubbleScaleArr = FloatArray(bubbleCount)
    private val bubblePhase = FloatArray(bubbleCount)

    val bubPx = FloatArray(bubbleCount)
    val bubPy = FloatArray(bubbleCount)
    val bubScale = FloatArray(bubbleCount)
    val bubAlpha = IntArray(bubbleCount)

    // 32 sunlit motes + 14 reef bioluminescence + 28 reactive Pandora plankton -> 116 sprites
    private val moteX = FloatArray(MOTE_COUNT)
    private val moteY = FloatArray(MOTE_COUNT)
    private val moteDriftX = FloatArray(MOTE_COUNT)
    private val moteDriftY = FloatArray(MOTE_COUNT)
    private val moteRadius = FloatArray(MOTE_COUNT)
    private val motePhase = FloatArray(MOTE_COUNT)

    private val reefBioX = FloatArray(REEF_BIO_COUNT)
    private val reefBioY = FloatArray(REEF_BIO_COUNT)
    private val reefBioPhase = FloatArray(REEF_BIO_COUNT)
    private val reefBioSize = FloatArray(REEF_BIO_COUNT)
    private val reefBioCyan = FloatArray(REEF_BIO_COUNT)

    private val bioX = FloatArray(BIO_PLANKTON_COUNT)
    private val bioY = FloatArray(BIO_PLANKTON_COUNT)
    private val bioDriftX = FloatArray(BIO_PLANKTON_COUNT)
    private val bioDriftY = FloatArray(BIO_PLANKTON_COUNT)
    private val bioPhase = FloatArray(BIO_PLANKTON_COUNT)
    private val bioGlow = FloatArray(BIO_PLANKTON_COUNT)

    val atmoCx = FloatArray(ATMO_SPRITE_COUNT)
    val atmoCy = FloatArray(ATMO_SPRITE_COUNT)
    val atmoScale = FloatArray(ATMO_SPRITE_COUNT)
    val atmoIsCore = BooleanArray(ATMO_SPRITE_COUNT)
    val atmoAlpha = IntArray(ATMO_SPRITE_COUNT)
    val atmoColorIdx = IntArray(ATMO_SPRITE_COUNT)

    // 10-node Verlet fishing line
    val lineX = FloatArray(LINE_NODE_COUNT)
    val lineY = FloatArray(LINE_NODE_COUNT)
    private val linePrevX = FloatArray(LINE_NODE_COUNT)
    private val linePrevY = FloatArray(LINE_NODE_COUNT)

    // State machine
    var phase: OceanEyePhase = OceanEyePhase.IDLE
        private set
    var blinkOpenness: Float = 1f
        private set
    private var phaseStartMs: Long = 0L
    private var nextCycleMs: Long = 0L
    private var trashResetDoneInHold: Boolean = false
    private var scatterRegroupDone: Boolean = false

    // Physics scalars
    var isScattering: Boolean = false
        private set
    private var fishInitialized: Boolean = false
    private var bubblesInitialized: Boolean = false
    private var physicsInitialized: Boolean = false
    private var settleBoost: Float = 1f
    var scatterElapsed: Float = 0f
        private set
    var tapX: Float = 0f
        private set
    var tapY: Float = 0f
        private set
    var time: Float = 0f
        private set

    private var lastFishW: Float = 0f
    private var lastFishH: Float = 0f
    private var lastBubbleW: Float = 0f
    private var lastBubbleH: Float = 0f
    private var lastPhysicsW: Float = 0f
    private var lastPhysicsH: Float = 0f
    private val scatterRng = Random(715)

    // Floating wooden boat & fishing hook
    var boatX: Float = 0f
        private set
    var boatY: Float = 0f
        private set
    private var boatVelY: Float = 0f
    var boatAngle: Float = 0f
        private set
    private var boatAngularVel: Float = 0f
    private var boatTugImpulse: Float = 0f
    var hookAngle: Float = 0f
        private set
    var hookAlpha: Float = 1f
        private set
    private var snagPullX: Float = 0f
    private var snagPullY: Float = 0f
    private var prevHookTipX: Float = 0f
    private var prevHookTipY: Float = 0f
    var snagRipple: Float = -1f
        private set
    private var snagShockX: Float = 0f
    private var snagShockY: Float = 0f
    private var snagWaveRadius: Float = 0f
    private var bagFishBuffetX: Float = 0f
    private var bagFishBuffetY: Float = 0f
    private var bagFishTurbulence: Float = 0f

    // Translucent 2D fluid plastic bag
    var trashActive: Boolean = false
        private set
    var trashFromLeft: Boolean = true
        private set
    var trashPhase: OceanEyePhase = OceanEyePhase.IDLE
        private set
    var trashProgress: Float = 0f
        private set
    var bagX: Float = 0f
        private set
    var bagY: Float = 0f
        private set
    var bagVx: Float = 0f
        private set
    var bagVy: Float = 0f
        private set
    var bagAngle: Float = 0f
        private set
    var bagOmega: Float = 0f
        private set
    var bagAlpha: Float = 0f
        private set
    var bagSkirtLagX: Float = 0f
        private set
    var bagSkirtLagY: Float = 0f
        private set
    var bagHandleLagX: Float = 0f
        private set
    var bagHandleLagY: Float = 0f
        private set
    var bagStretch: Float = 1f
        private set
    var bagBillowPhase: Float = 0f
        private set

    init {
        val rnd = Random(613)
        val basePeriod = (secondsPerRevolution * 0.36).coerceIn(16.0, 26.0)
        for (i in 0 until fishCount) {
            val d = if (fishCount <= 1) 1f else i.toFloat() / (fishCount - 1)
            depth[i] = d

            val arm = i % 3
            val along = rnd.nextDouble()
            val armAngle = arm * (PI * 2.0 / 3.0) +
                along * PI * 2.0 +
                (rnd.nextDouble() - 0.5) * 0.55
            angle[i] = ((armAngle % (PI * 2.0)) + PI * 2.0).rem(PI * 2.0).toFloat()

            val u = (rnd.nextDouble() + rnd.nextDouble()) * 0.5
            val clusterRipple = sin(armAngle * 3.0 + arm * 1.4) * 0.032
            orbitR[i] = (0.39 + u * 0.62 + clusterRipple).coerceIn(0.38, 1.03).toFloat()

            angSpeed[i] = ((PI * 2.0 / (basePeriod * (0.88 + rnd.nextDouble() * 0.24))) *
                (1.12 - orbitR[i] * 0.18)).toFloat()
            sizeScale[i] = (0.072 + 0.048 * d + rnd.nextDouble() * 0.022 + orbitR[i] * 0.013)
                .coerceIn(0.070, 0.156).toFloat()
            swimPhase[i] = (rnd.nextDouble() * 8.0).toFloat()
            swimFreq[i] = (7.2 + rnd.nextDouble() * 4.2).toFloat()
            radialBobPhase[i] = (rnd.nextDouble() * PI * 2.0).toFloat()
            shimmerPhase[i] = (rnd.nextDouble() * PI * 2.0).toFloat()
            fishTurnBias[i] = if (rnd.nextBoolean()) 1f else -1f
            fishSensitivity[i] = rnd.nextDouble().toFloat()
        }

        for (i in 0 until bubbleCount) {
            bubbleX[i] = rnd.nextFloat()
            bubbleY[i] = rnd.nextFloat()
            bubbleSpeed[i] = 0.022f + rnd.nextFloat() * 0.036f
            bubbleScaleArr[i] = 0.024f + rnd.nextFloat() * 0.036f
            bubblePhase[i] = rnd.nextFloat() * TWO_PI
        }

        for (i in 0 until MOTE_COUNT) {
            moteX[i] = 0.10f + rnd.nextFloat() * 0.80f
            moteY[i] = 0.14f + rnd.nextFloat() * 0.72f
            moteDriftX[i] = (rnd.nextFloat() - 0.5f) * 0.010f
            moteDriftY[i] = -0.006f + (rnd.nextFloat() - 0.5f) * 0.010f
            moteRadius[i] = 0.55f + rnd.nextFloat() * 0.90f
            motePhase[i] = rnd.nextFloat() * TWO_PI
        }

        for (i in 0 until REEF_BIO_COUNT) {
            val isLeft = i < 7
            reefBioX[i] = if (isLeft) 0.07f + rnd.nextFloat() * 0.21f else 0.72f + rnd.nextFloat() * 0.20f
            reefBioY[i] = 0.72f + rnd.nextFloat() * 0.15f
            reefBioPhase[i] = rnd.nextFloat() * TWO_PI
            reefBioSize[i] = 0.85f + rnd.nextFloat() * 0.70f
            reefBioCyan[i] = rnd.nextFloat()
        }

        for (i in 0 until BIO_PLANKTON_COUNT) {
            bioX[i] = 0.12f + rnd.nextFloat() * 0.76f
            bioY[i] = 0.16f + rnd.nextFloat() * 0.68f
            bioDriftX[i] = (rnd.nextFloat() - 0.5f) * 0.014f
            bioDriftY[i] = -0.007f + (rnd.nextFloat() - 0.5f) * 0.012f
            bioPhase[i] = rnd.nextFloat() * TWO_PI
            bioGlow[i] = 0.06f
        }

        for (i in 0 until BG_FISH_COUNT) {
            val band = i % 3
            val baseX = (i.toFloat() / BG_FISH_COUNT) * 0.84f + 0.08f + (rnd.nextFloat() - 0.5f) * 0.06f
            bgFishX[i] = baseX.coerceIn(0.06f, 0.94f)
            bgFishY[i] = when (band) {
                0 -> 0.72f + rnd.nextFloat() * 0.13f
                1 -> 0.54f + rnd.nextFloat() * 0.15f
                else -> 0.34f + rnd.nextFloat() * 0.16f
            }
            bgFishVx[i] = 0.024f + rnd.nextFloat() * 0.024f
            bgFishScale[i] = 0.052f + rnd.nextFloat() * 0.024f
            bgFishSwim[i] = rnd.nextFloat() * 8f
            bgFishBob[i] = rnd.nextFloat() * TWO_PI
        }
    }

    fun boatLineAnchorX(): Float {
        val s = if (lastPhysicsH > 0f) (lastPhysicsH / 202f).coerceIn(0.65f, 1.6f) else 1f
        val ca = cos(boatAngle)
        val sa = sin(boatAngle)
        return boatX + (5.4f * ca - 4.2f * sa) * s
    }

    fun boatLineAnchorY(): Float {
        val s = if (lastPhysicsH > 0f) (lastPhysicsH / 202f).coerceIn(0.65f, 1.6f) else 1f
        val ca = cos(boatAngle)
        val sa = sin(boatAngle)
        return boatY + (5.4f * sa + 4.2f * ca) * s
    }

    fun surfaceWaveDisplacement(nx: Float, t: Float, scale: Float): Float {
        val s1 = sin(nx * PI.toFloat() * 3.2f - t * 1.15f)
        val s2 = sin(nx * PI.toFloat() * 6.2f + t * 1.65f + 0.9f) * 0.55f
        val s3 = sin(nx * PI.toFloat() * 11.6f - t * 2.45f + 2.1f) * 0.25f
        return (s1 + s2 + s3) * 2.1f * scale
    }

    fun surfaceYAt(x: Float, w: Float, h: Float, t: Float): Float {
        val s = (h / 202f).coerceIn(0.65f, 1.6f)
        val nx = (x / max(w, 1f)).coerceIn(0f, 1f)
        val u = (nx - 0.5f) * 2f
        val perspectiveArch = (0.124f + 0.034f * u * u) * h
        return perspectiveArch + surfaceWaveDisplacement(nx, t, s)
    }

    fun ensurePhysicsInitialized(w: Float, h: Float) {
        if (w <= 0f || h <= 0f) return
        if (!physicsInitialized || lastPhysicsW != w || lastPhysicsH != h) {
            lastPhysicsW = w
            lastPhysicsH = h
            initBoatAndChain(w, h)
            stepAtmosphereParticles(0f, w, h, trashPhase)
            physicsInitialized = true
        }
    }

    private fun initBoatAndChain(w: Float, h: Float) {
        val s = (h / 202f).coerceIn(0.65f, 1.6f)
        val boatLen = w * 0.20f
        val halfLen = boatLen * 0.5f
        boatX = w * 0.486f + sin(time * 0.42f) * 4.5f * s
        val yBow = surfaceYAt(boatX - halfLen, w, h, time)
        val yStern = surfaceYAt(boatX + halfLen, w, h, time)
        boatY = (yBow + yStern) * 0.5f - 0.3f * s
        boatAngle = -0.068f + atan2(yStern - yBow, max(boatLen, 1f)) * 0.95f
        boatVelY = 0f
        boatAngularVel = 0f

        val anchorX = boatLineAnchorX()
        val anchorY = boatLineAnchorY()
        val tipX = SWIRL_CENTER_X * w
        val tipY = SWIRL_CENTER_Y * h
        for (i in 0 until LINE_NODE_COUNT) {
            val frac = i.toFloat() / (LINE_NODE_COUNT - 1)
            val nx = anchorX + (tipX - anchorX) * frac
            val ny = anchorY + (tipY - anchorY) * frac
            lineX[i] = nx
            lineY[i] = ny
            linePrevX[i] = nx
            linePrevY[i] = ny
        }
        prevHookTipX = lineX[LINE_NODE_COUNT - 1]
        prevHookTipY = lineY[LINE_NODE_COUNT - 1]
        hookAngle = 0f
        hookAlpha = 1f
    }

    private fun clearBagInteractionBuffers(clearDisplacement: Boolean) {
        shockReacted.fill(0)
        snagWaveRadius = 0f
        bagFishBuffetX = 0f
        bagFishBuffetY = 0f
        bagFishTurbulence = 0f
        if (clearDisplacement) {
            avoidX.fill(0f)
            avoidY.fill(0f)
            avoidVx.fill(0f)
            avoidVy.fill(0f)
            panicEnergy.fill(0f)
        }
    }

    fun triggerTapInBox(
        tapBoxX: Float,
        tapBoxY: Float,
        boxW: Float,
        boxH: Float,
        sceneW: Float,
        sceneH: Float,
        nowMs: Long,
    ): Boolean {
        if (phase != OceanEyePhase.IDLE || boxW <= 0f || boxH <= 0f || sceneW <= 0f || sceneH <= 0f) {
            return false
        }
        val top = (boxH - sceneH) * (1f + VERTICAL_ALIGN) * 0.5f
        val lx = tapBoxX
        val ly = tapBoxY - top
        val cx = SWIRL_CENTER_X * sceneW
        val cy = SWIRL_CENTER_Y * sceneH
        val irisR = sceneH * IRIS_RADIUS_FACTOR * 1.12f
        val dx = (lx - cx) / max(irisR, 1f)
        val dy = (ly - cy) / max(irisR, 1f)
        if (dx * dx + dy * dy > 1f) return false

        ensureFishInitialized(sceneW, sceneH)
        triggerScatter(lx, ly)
        phase = OceanEyePhase.SCATTER_DELAY
        phaseStartMs = nowMs
        scatterRegroupDone = false
        blinkOpenness = 1f
        return true
    }

    fun triggerTrashNow(nowMs: Long, sceneW: Float, sceneH: Float): Boolean {
        if (sceneW <= 0f || sceneH <= 0f) return false
        if (phase != OceanEyePhase.IDLE) return false
        startTrashDrift(nowMs, sceneW, sceneH)
        return true
    }

    private fun startTrashDrift(nowMs: Long, sceneW: Float, sceneH: Float) {
        blinkOpenness = 1f
        phase = OceanEyePhase.TRASH_DRIFT_IN
        phaseStartMs = nowMs
        trashResetDoneInHold = false
        startTrashEvent(fromLeft = rng.nextBoolean(), w = sceneW, h = sceneH)
    }

    fun startTrashEvent(fromLeft: Boolean, w: Float, h: Float) {
        trashActive = true
        trashFromLeft = fromLeft
        trashPhase = OceanEyePhase.TRASH_DRIFT_IN
        trashProgress = 0f
        snagRipple = -1f
        fishSpooked.fill(0)
        clearBagInteractionBuffers(clearDisplacement = true)

        val useW = if (w > 0f) w else lastPhysicsW
        val useH = if (h > 0f) h else lastPhysicsH
        if (useW > 0f && useH > 0f) {
            ensurePhysicsInitialized(useW, useH)
            val s = (useH / 202f).coerceIn(0.65f, 1.6f)
            val dir = if (fromLeft) 1f else -1f
            bagX = if (fromLeft) useW * 0.05f else useW * 0.95f
            bagY = SWIRL_CENTER_Y * useH + (rng.nextFloat() - 0.5f) * 18f * s + 6f * s
            bagVx = dir * 15f * s
            bagVy = (rng.nextFloat() - 0.5f) * 4f * s
            bagAngle = dir * 0.10f
            bagOmega = 0f
            bagAlpha = 0f
            bagSkirtLagX = -dir * 2.5f * s
            bagSkirtLagY = 0f
            bagHandleLagX = -dir * 1.2f * s
            bagHandleLagY = -1.0f * s
            bagStretch = 1f
        }
    }

    private fun onTrashSnagStart(w: Float, h: Float) {
        val useH = if (h > 0f) h else if (lastPhysicsH > 0f) lastPhysicsH else 202f
        val s = (useH / 202f).coerceIn(0.65f, 1.6f)
        val dir = if (trashFromLeft) 1f else -1f
        boatTugImpulse = 3.2f * s
        snagPullX = dir * 165f * s
        snagPullY = 90f * s
        bagOmega += -dir * 1.4f
        snagRipple = 0f
        snagWaveRadius = 0f
        shockReacted.fill(0)
        snagShockX = lineX[LINE_NODE_COUNT - 1]
        snagShockY = lineY[LINE_NODE_COUNT - 1]
    }

    fun resetTrashToIdleHook(w: Float, h: Float) {
        trashActive = false
        trashPhase = OceanEyePhase.IDLE
        trashProgress = 0f
        bagAlpha = 0f
        bagVx = 0f
        bagVy = 0f
        bagOmega = 0f
        bagSkirtLagX = 0f
        bagSkirtLagY = 0f
        bagHandleLagX = 0f
        bagHandleLagY = 0f
        bagStretch = 1f
        hookAlpha = 1f
        boatTugImpulse = 0f
        snagPullX = 0f
        snagPullY = 0f
        snagRipple = -1f
        clearBagInteractionBuffers(clearDisplacement = false)

        val useW = if (w > 0f) w else lastPhysicsW
        val useH = if (h > 0f) h else lastPhysicsH
        if (useW > 0f && useH > 0f) {
            initBoatAndChain(useW, useH)
        }
    }

    fun triggerScatter(tx: Float, ty: Float) {
        if (fishCount == 0) return
        isScattering = true
        scatterElapsed = 0f
        tapX = tx
        tapY = ty
        fled.fill(0)
        fishSpooked.fill(0)
        clearBagInteractionBuffers(clearDisplacement = true)
        val widthScale = if (lastFishW <= 0f) 1f else (lastFishW / 360f).coerceIn(0.75f, 1.35f)
        for (i in 0 until fishCount) {
            startHeading[i] = curHeading[i]
            var dx = curX[i] - tx
            var dy = curY[i] - ty
            var dist = sqrt(dx * dx + dy * dy)
            if (dist < 1f) {
                dx = cos(angle[i])
                dy = sin(angle[i])
                dist = 1f
            }
            val nx = dx / dist
            val ny = dy / dist
            val noise = scatterRng.nextFloat() * 1.30f - 0.65f
            val cn = cos(noise)
            val sn = sin(noise)
            val rxDir = nx * cn - ny * sn
            val ryDir = nx * sn + ny * cn
            val speed = (78f + 107f * (1f - (dist / 320f).coerceIn(0f, 1f))) * widthScale
            velX[i] = rxDir * speed
            velY[i] = ryDir * speed
            targetHeading[i] = atan2(velY[i], velX[i])
        }
    }

    fun resetFishToCircle(w: Float, h: Float) {
        isScattering = false
        scatterElapsed = 0f
        settleBoost = 1.25f
        fled.fill(0)
        fishSpooked.fill(0)
        clearBagInteractionBuffers(clearDisplacement = true)
        velX.fill(0f)
        velY.fill(0f)
        if (w > 0f && h > 0f && fishCount > 0) {
            lastFishW = w
            lastFishH = h
            stepFish(0f, w, h, OceanEyePhase.IDLE)
            fishInitialized = true
        }
    }

    fun resetAll(sceneW: Float, sceneH: Float) {
        phase = OceanEyePhase.IDLE
        blinkOpenness = 1f
        resetTrashToIdleHook(sceneW, sceneH)
        resetFishToCircle(sceneW, sceneH)
    }

    fun ensureFishInitialized(w: Float, h: Float) {
        if (fishCount == 0 || w <= 0f || h <= 0f) return
        if (!fishInitialized || lastFishW != w || lastFishH != h) {
            lastFishW = w
            lastFishH = h
            stepBgFish(0f, w, h)
            stepFish(0f, w, h, phase)
            fishInitialized = true
        }
    }

    fun ensureBubblesInitialized(boxW: Float, boxH: Float) {
        if (bubbleCount == 0 || boxW <= 0f || boxH <= 0f) return
        if (!bubblesInitialized || lastBubbleW != boxW || lastBubbleH != boxH) {
            lastBubbleW = boxW
            lastBubbleH = boxH
            stepBubbles(0f, boxW, boxH)
            bubblesInitialized = true
        }
    }

    fun stepFrame(
        dtSec: Float,
        nowMs: Long,
        sceneW: Float,
        sceneH: Float,
        boxW: Float,
        boxH: Float,
    ) {
        val dt = dtSec.coerceIn(0.001f, 0.08f)
        updateStateMachine(nowMs, sceneW, sceneH)

        time += dt
        if (settleBoost > 1f) {
            settleBoost = max(1f, settleBoost - 0.40f * dt)
        }
        if (sceneW > 0f && sceneH > 0f) {
            ensurePhysicsInitialized(sceneW, sceneH)
            val substeps = if (trashActive && dt > 0.030f) 2 else 1
            val subDt = dt / substeps
            for (k in 0 until substeps) {
                stepBoatAndLine(subDt, sceneW, sceneH, phase)
                stepTrashBag(subDt, sceneW, sceneH, phase)
            }
            stepAtmosphereParticles(dt, sceneW, sceneH, phase)
        }
        if (fishCount > 0 && sceneW > 0f && sceneH > 0f) {
            lastFishW = sceneW
            lastFishH = sceneH
            stepBgFish(dt, sceneW, sceneH)
            stepFish(dt, sceneW, sceneH, phase)
            fishInitialized = true
        }
        if (bubbleCount > 0 && boxW > 0f && boxH > 0f) {
            lastBubbleW = boxW
            lastBubbleH = boxH
            stepBubbles(dt, boxW, boxH)
            bubblesInitialized = true
        }
    }

    private fun scheduleNextCycle(nowMs: Long) {
        val span = (blinkMaxSeconds - blinkMinSeconds + 1).coerceAtLeast(1)
        val delaySec = blinkMinSeconds + rng.nextInt(span)
        nextCycleMs = nowMs + delaySec * 1000L
    }

    private fun updateStateMachine(now: Long, sceneW: Float, sceneH: Float) {
        when (phase) {
            OceanEyePhase.SCATTER_DELAY -> {
                if (now - phaseStartMs >= 680L) {
                    phase = OceanEyePhase.SCATTER_BLINK
                    phaseStartMs = now
                    scatterRegroupDone = false
                }
            }
            OceanEyePhase.SCATTER_BLINK -> {
                val closeMs = 380L
                val holdMs = 260L
                val openMs = 700L
                val elapsed = now - phaseStartMs
                when {
                    elapsed < closeMs -> {
                        blinkOpenness = 1f - easeInOutCubic(elapsed.toFloat() / closeMs)
                    }
                    elapsed < closeMs + holdMs -> {
                        blinkOpenness = 0f
                        if (!scatterRegroupDone) {
                            scatterRegroupDone = true
                            resetFishToCircle(sceneW, sceneH)
                        }
                    }
                    elapsed < closeMs + holdMs + openMs -> {
                        blinkOpenness = easeInOutSine((elapsed - closeMs - holdMs).toFloat() / openMs)
                    }
                    else -> {
                        blinkOpenness = 1f
                        phase = OceanEyePhase.IDLE
                        scheduleNextCycle(now)
                    }
                }
            }
            OceanEyePhase.TRASH_DRIFT_IN -> {
                val t = ((now - phaseStartMs) / 7200f).coerceIn(0f, 1f)
                trashActive = true
                trashPhase = OceanEyePhase.TRASH_DRIFT_IN
                trashProgress = t
                if (t >= 1f) {
                    phase = OceanEyePhase.TRASH_SNAG
                    phaseStartMs = now
                    onTrashSnagStart(sceneW, sceneH)
                }
            }
            OceanEyePhase.TRASH_SNAG -> {
                val t = ((now - phaseStartMs) / 1100f).coerceIn(0f, 1f)
                trashActive = true
                trashPhase = OceanEyePhase.TRASH_SNAG
                trashProgress = t
                if (t >= 1f) {
                    phase = OceanEyePhase.TRASH_REEL_UP
                    phaseStartMs = now
                }
            }
            OceanEyePhase.TRASH_REEL_UP -> {
                val t = ((now - phaseStartMs) / 3400f).coerceIn(0f, 1f)
                trashActive = true
                trashPhase = OceanEyePhase.TRASH_REEL_UP
                trashProgress = t
                if (t >= 1f) {
                    phase = OceanEyePhase.TRASH_BLINK
                    phaseStartMs = now
                    trashResetDoneInHold = false
                }
            }
            OceanEyePhase.TRASH_BLINK -> {
                val closeMs = 420L
                val holdMs = 280L
                val openMs = 780L
                val elapsed = now - phaseStartMs
                when {
                    elapsed < closeMs -> {
                        blinkOpenness = 1f - easeInOutCubic(elapsed.toFloat() / closeMs)
                    }
                    elapsed < closeMs + holdMs -> {
                        blinkOpenness = 0f
                        if (!trashResetDoneInHold) {
                            trashResetDoneInHold = true
                            resetTrashToIdleHook(sceneW, sceneH)
                            resetFishToCircle(sceneW, sceneH)
                        }
                    }
                    elapsed < closeMs + holdMs + openMs -> {
                        blinkOpenness = easeInOutSine((elapsed - closeMs - holdMs).toFloat() / openMs)
                    }
                    else -> {
                        blinkOpenness = 1f
                        phase = OceanEyePhase.IDLE
                        scheduleNextCycle(now)
                    }
                }
            }
            OceanEyePhase.IDLE_BLINK -> {
                val elapsed = now - phaseStartMs
                val closeMs = blinkCloseMillis
                val holdEndMs = closeMs + blinkHoldMillis
                val totalMs = holdEndMs + blinkOpenMillis
                when {
                    elapsed < closeMs -> {
                        blinkOpenness = 1f - easeInOutSine(elapsed.toFloat() / closeMs)
                    }
                    elapsed < holdEndMs -> {
                        blinkOpenness = 0f
                    }
                    elapsed < totalMs -> {
                        blinkOpenness = easeInOutSine((elapsed - holdEndMs).toFloat() / blinkOpenMillis)
                    }
                    else -> {
                        blinkOpenness = 1f
                        phase = OceanEyePhase.IDLE
                        scheduleNextCycle(now)
                    }
                }
            }
            OceanEyePhase.IDLE -> {
                if (!blinkEnabled && trashProbability <= 0.0) {
                    nextCycleMs = 0L
                    blinkOpenness = 1f
                    return
                }
                if (nextCycleMs == 0L) {
                    scheduleNextCycle(now)
                    return
                }
                if (now >= nextCycleMs) {
                    if (trashProbability > 0.0 && sceneW > 0f && sceneH > 0f && rng.nextDouble() < trashProbability) {
                        startTrashDrift(now, sceneW, sceneH)
                    } else if (blinkEnabled) {
                        phase = OceanEyePhase.IDLE_BLINK
                        phaseStartMs = now
                    } else {
                        scheduleNextCycle(now)
                    }
                }
            }
        }
    }

    private fun stepAtmosphereParticles(dt: Float, w: Float, h: Float, curPhase: OceanEyePhase) {
        val safeW = max(w, 1f)
        val safeH = max(h, 1f)
        val s = (safeH / 202f).coerceIn(0.65f, 1.6f)
        val invAtlasRadius = 1f / 48f

        var slot = 0
        for (i in 0 until MOTE_COUNT) {
            var x = moteX[i] + (moteDriftX[i] + sin(time * 0.55f + motePhase[i]) * 0.005f) * dt
            var y = moteY[i] + moteDriftY[i] * dt
            if (x < 0.08f) x += 0.84f
            if (x > 0.92f) x -= 0.84f
            if (y < 0.12f) y += 0.76f
            if (y > 0.88f) y -= 0.76f
            moteX[i] = x
            moteY[i] = y

            val sunBoost = (1f - abs(x - 0.62f) * 1.55f).coerceIn(0.18f, 1f) *
                (1f - y * 0.48f).coerceIn(0.28f, 1f)
            val twinkle = 0.40f + 0.60f * sin(time * 2.1f + motePhase[i])
            val alpha = (0.30f * sunBoost * twinkle * 255f).roundToInt().coerceIn(8, 82)
            atmoCx[slot] = x * safeW
            atmoCy[slot] = y * safeH
            atmoScale[slot] = moteRadius[i] * s * 1.18f * invAtlasRadius
            atmoIsCore[slot] = true
            atmoAlpha[slot] = alpha
            atmoColorIdx[slot] = COLOR_MOTE
            slot++
        }

        for (i in 0 until REEF_BIO_COUNT) {
            val bx = reefBioX[i] * safeW
            val by = reefBioY[i] * safeH
            val pulse = 0.22f + 0.78f * (0.5f + 0.5f * sin(time * 0.85f + reefBioPhase[i]))
            val rCore = reefBioSize[i] * s
            val isSeafoam = reefBioCyan[i] > 0.42f
            val rHalo = rCore * (3.6f + 1.4f * pulse)

            atmoCx[slot] = bx
            atmoCy[slot] = by
            atmoScale[slot] = rHalo * invAtlasRadius
            atmoIsCore[slot] = false
            atmoAlpha[slot] = ((if (isSeafoam) 0.28f else 0.26f) * pulse * 255f).roundToInt().coerceIn(0, 255)
            atmoColorIdx[slot] = if (isSeafoam) COLOR_REEF_HALO_A else COLOR_REEF_HALO_B
            slot++

            atmoCx[slot] = bx
            atmoCy[slot] = by
            atmoScale[slot] = rCore * 0.82f * invAtlasRadius
            atmoIsCore[slot] = true
            atmoAlpha[slot] = ((if (isSeafoam) 0.62f else 0.58f) * pulse * 255f).roundToInt().coerceIn(0, 255)
            atmoColorIdx[slot] = if (isSeafoam) COLOR_REEF_CORE_A else COLOR_REEF_CORE_B
            slot++
        }

        val bioDecay = exp(-1.15f * dt)
        val bagDisturb = trashActive && bagAlpha > 0.08f &&
            (curPhase == OceanEyePhase.TRASH_DRIFT_IN || curPhase == OceanEyePhase.TRASH_SNAG || curPhase == OceanEyePhase.TRASH_REEL_UP)
        val disturbRadius = 62f * s
        val disturbRadiusSq = disturbRadius * disturbRadius
        val tapWaveR = if (isScattering) (14f + scatterElapsed * 150f) * s else -1f

        for (i in 0 until BIO_PLANKTON_COUNT) {
            var x = bioX[i] + (bioDriftX[i] + sin(time * 0.7f + bioPhase[i]) * 0.006f) * dt
            var y = bioY[i] + bioDriftY[i] * dt
            if (x < 0.10f) x += 0.80f
            if (x > 0.90f) x -= 0.80f
            if (y < 0.14f) y += 0.72f
            if (y > 0.86f) y -= 0.72f
            bioX[i] = x
            bioY[i] = y

            var glow = 0.06f + (bioGlow[i] - 0.06f) * bioDecay
            val px = x * safeW
            val py = y * safeH

            if (bagDisturb) {
                val dx = px - bagX
                val dy = py - bagY
                val distSq = dx * dx + dy * dy
                if (distSq < disturbRadiusSq) {
                    val excite = (1f - sqrt(distSq) / disturbRadius).coerceIn(0f, 1f)
                    glow = max(glow, 0.25f + 0.75f * excite)
                }
            }
            if (curPhase == OceanEyePhase.TRASH_SNAG && snagWaveRadius > 1f) {
                val d = sqrt((px - snagShockX) * (px - snagShockX) + (py - snagShockY) * (py - snagShockY))
                if (abs(d - snagWaveRadius) < 22f * s) {
                    glow = max(glow, 0.92f)
                }
            }
            if (isScattering && tapWaveR > 0f && scatterElapsed < 0.85f) {
                val d = sqrt((px - tapX) * (px - tapX) + (py - tapY) * (py - tapY))
                if (abs(d - tapWaveR) < 26f * s) {
                    glow = max(glow, 0.95f)
                }
            }
            glow = glow.coerceIn(0.05f, 1f)
            bioGlow[i] = glow

            if (glow <= 0.08f) {
                atmoAlpha[slot] = 0
                slot++
                atmoAlpha[slot] = 0
                slot++
                continue
            }

            val twinkle = 0.7f + 0.3f * sin(time * 3.8f + bioPhase[i])
            val g = (glow * twinkle).coerceIn(0f, 1f)

            atmoCx[slot] = px
            atmoCy[slot] = py
            atmoScale[slot] = (2.6f + 3.4f * g) * s * invAtlasRadius
            atmoIsCore[slot] = false
            atmoAlpha[slot] = (0.42f * g * 255f).roundToInt().coerceIn(0, 255)
            atmoColorIdx[slot] = COLOR_BIO_HALO
            slot++

            atmoCx[slot] = px
            atmoCy[slot] = py
            atmoScale[slot] = (0.72f + 0.55f * g) * s * invAtlasRadius
            atmoIsCore[slot] = true
            atmoAlpha[slot] = (0.75f * g * 255f).roundToInt().coerceIn(0, 255)
            atmoColorIdx[slot] = COLOR_BIO_CORE
            slot++
        }
    }

    private fun stepBoatAndLine(dt: Float, w: Float, h: Float, curPhase: OceanEyePhase) {
        val s = (h / 202f).coerceIn(0.65f, 1.6f)
        val boatLen = w * 0.20f
        val halfLen = boatLen * 0.5f
        boatX = w * 0.486f + sin(time * 0.42f) * 4.5f * s
        val yBow = surfaceYAt(boatX - halfLen, w, h, time)
        val yStern = surfaceYAt(boatX + halfLen, w, h, time)
        val targetY = (yBow + yStern) * 0.5f - 0.3f * s
        val targetAngle = -0.068f + atan2(yStern - yBow, max(boatLen, 1f)) * 0.95f

        boatTugImpulse *= exp(-3.2f * dt)
        boatVelY += ((targetY + boatTugImpulse - boatY) * 28f - boatVelY * 7.5f) * dt
        boatY += boatVelY * dt
        boatAngularVel += ((targetAngle - boatAngle) * 24f - boatAngularVel * 6.2f) * dt
        boatAngle += boatAngularVel * dt

        val anchorX = boatLineAnchorX()
        val anchorY = boatLineAnchorY()
        val baseLen = max(10f * s, SWIRL_CENTER_Y * h - anchorY)
        var activeLen = baseLen
        var reelT = 0f
        if (curPhase == OceanEyePhase.TRASH_REEL_UP) {
            reelT = easeInOutCubic(trashProgress.coerceIn(0f, 1f))
            activeLen = baseLen * (1f - reelT * 0.86f)
        } else if (curPhase == OceanEyePhase.TRASH_BLINK) {
            reelT = 1f
            activeLen = baseLen * 0.14f
        }
        val segLen = activeLen / (LINE_NODE_COUNT - 1)

        val isReeling = curPhase == OceanEyePhase.TRASH_REEL_UP || curPhase == OceanEyePhase.TRASH_BLINK
        val damping = exp(-(if (isReeling) 6.4f else 4.2f) * dt).coerceIn(0.70f, 0.97f)
        val dtSq = dt * dt
        snagPullX *= exp(-4.5f * dt)
        snagPullY *= exp(-4.5f * dt)

        lineX[0] = anchorX
        lineY[0] = anchorY
        linePrevX[0] = anchorX
        linePrevY[0] = anchorY

        val minReelVy = -110f * s * dt
        for (i in 1 until LINE_NODE_COUNT) {
            val cx = lineX[i]
            val cy = lineY[i]
            val vx = (cx - linePrevX[i]) * damping
            var vy = (cy - linePrevY[i]) * damping
            if (isReeling && vy < minReelVy) vy = minReelVy
            linePrevX[i] = cx
            linePrevY[i] = cy

            val depthFrac = i.toFloat() / (LINE_NODE_COUNT - 1)
            val flowScale = if (isReeling) 0.35f * (1f - reelT * 0.6f) else 1f
            val currentAx = (sin(time * 0.92f - depthFrac * 2.1f) * 44f +
                cos(time * 1.54f + depthFrac * 1.4f) * 18f) * s * flowScale
            val gravityAy = (if (isReeling) 260f else 220f) * s

            var ax = currentAx
            var ay = gravityAy
            if (isReeling) {
                ax += (anchorX - cx) * (8f + 16f * reelT)
            }
            if (i == LINE_NODE_COUNT - 1 && curPhase == OceanEyePhase.TRASH_SNAG) {
                ax += snagPullX
                ay += snagPullY
            }

            lineX[i] = cx + vx + ax * dtSq
            var nextY = cy + vy + ay * dtSq
            val minNodeY = anchorY + segLen * i * 0.45f
            if (nextY < minNodeY) {
                nextY = minNodeY
                if (linePrevY[i] > minNodeY) linePrevY[i] = minNodeY
            }
            lineY[i] = nextY
        }

        val constraintIters = if (isReeling || curPhase == OceanEyePhase.TRASH_SNAG) 6 else 4
        for (iter in 0 until constraintIters) {
            lineX[0] = anchorX
            lineY[0] = anchorY
            for (i in 1 until LINE_NODE_COUNT) {
                val dx = lineX[i] - lineX[i - 1]
                val dy = lineY[i] - lineY[i - 1]
                val dist = sqrt(dx * dx + dy * dy)
                if (dist < 1e-4f) {
                    lineY[i] = lineY[i - 1] + segLen
                    continue
                }
                val diff = (dist - segLen) / dist
                if (i == 1) {
                    lineX[i] -= dx * diff
                    lineY[i] -= dy * diff
                } else {
                    val corrX = dx * diff * 0.5f
                    val corrY = dy * diff * 0.5f
                    lineX[i - 1] += corrX
                    lineY[i - 1] += corrY
                    lineX[i] -= corrX
                    lineY[i] -= corrY
                }
                val floorY = max(anchorY + 1f, lineY[i - 1] + segLen * 0.25f)
                if (lineY[i] < floorY) lineY[i] = floorY
            }
        }

        if (isReeling) {
            for (i in 1 until LINE_NODE_COUNT) {
                val minNodeY = anchorY + segLen * i * 0.35f
                if (lineY[i] < minNodeY) lineY[i] = minNodeY
                if (linePrevY[i] < anchorY) linePrevY[i] = lineY[i]
            }
        }

        val tipDx = lineX[LINE_NODE_COUNT - 1] - lineX[LINE_NODE_COUNT - 2]
        val tipDy = lineY[LINE_NODE_COUNT - 1] - lineY[LINE_NODE_COUNT - 2]
        val targetHookAngle = -atan2(tipDx, max(tipDy, 0.5f)) * 0.85f + sin(time * 1.4f) * 0.04f
        hookAngle += (targetHookAngle - hookAngle) * (1f - exp(-10f * dt))
    }

    private fun stepTrashBag(dt: Float, w: Float, h: Float, curPhase: OceanEyePhase) {
        val s = (h / 202f).coerceIn(0.65f, 1.6f)
        bagBillowPhase += dt * (3.2f + bagFishTurbulence * 3.0f)

        val tipX = lineX[LINE_NODE_COUNT - 1]
        val tipY = lineY[LINE_NODE_COUNT - 1]
        val snagTargetX = tipX - sin(hookAngle) * 5.2f * s
        val snagTargetY = tipY + cos(hookAngle) * 5.6f * s

        val tipVx = (tipX - prevHookTipX) / max(dt, 1e-3f)
        val tipVy = (tipY - prevHookTipY) / max(dt, 1e-3f)
        prevHookTipX = tipX
        prevHookTipY = tipY

        if (!trashActive) {
            hookAlpha = 1f
            bagAlpha = 0f
            snagRipple = -1f
            val wakeDecay = exp(-4.5f * dt)
            bagFishBuffetX *= wakeDecay
            bagFishBuffetY *= wakeDecay
            bagFishTurbulence *= wakeDecay
            return
        }

        when (curPhase) {
            OceanEyePhase.TRASH_DRIFT_IN -> {
                hookAlpha = 1f
                val p = trashProgress.coerceIn(0f, 1f)
                bagAlpha = (p / 0.14f).coerceIn(0f, 1f)
                snagRipple = -1f

                val toX = snagTargetX - bagX
                val toY = snagTargetY - bagY
                val remainingSec = max(0.25f, (1f - p) * 7.2f)
                val eddyVy = sin(time * 1.45f + bagX * 0.025f) * 10.5f * s * (1f - p * 0.65f)

                val swDx = bagX - SWIRL_CENTER_X * w
                val swDy = bagY - SWIRL_CENTER_Y * h
                val distC = sqrt(swDx * swDx + swDy * swDy)
                val rNorm = distC / max(h * IRIS_RADIUS_FACTOR, 1f)
                var vortexVx = 0f
                var vortexVy = 0f
                if (rNorm > 0.36f && rNorm < 1.12f && distC > 1f) {
                    val ringBand = sin(((rNorm - 0.36f) / 0.76f).coerceIn(0f, 1f) * PI.toFloat())
                    val ringFade = 1f - ((p - 0.58f) / 0.36f).coerceIn(0f, 1f)
                    val swirlDir = if (clockwise) 1f else -1f
                    val tanX = -swirlDir * swDy / distC
                    val tanY = swirlDir * swDx / distC
                    val vortexSpeed = 19f * s * ringBand * ringFade
                    vortexVx = tanX * vortexSpeed + bagFishBuffetX * ringFade
                    vortexVy = tanY * vortexSpeed + bagFishBuffetY * ringFade
                    bagOmega += sin(time * 6.4f) * bagFishTurbulence * 1.8f * dt
                }

                val desiredVx = toX / remainingSec + vortexVx
                val desiredVy = toY / remainingSec + eddyVy + vortexVy

                val blend = (1f - exp(-2.8f * dt)).coerceIn(0f, 1f)
                bagVx += (desiredVx - bagVx) * blend
                bagVy += (desiredVy - bagVy) * blend
                val speed = sqrt(bagVx * bagVx + bagVy * bagVy)
                val dragFactor = exp(-(0.65f + 0.012f * speed) * dt)
                bagVx *= dragFactor
                bagVy *= dragFactor

                bagX += bagVx * dt
                bagY += bagVy * dt

                val targetTilt = (bagVy * 0.012f - bagVx * 0.008f).coerceIn(-0.34f, 0.34f) +
                    sin(time * 1.65f) * 0.09f
                bagOmega += ((targetTilt - bagAngle) * 14f - bagOmega * 5.2f) * dt
                bagAngle += bagOmega * dt

                val lagLerp = 1f - exp(-6.5f * dt)
                bagSkirtLagX += (-bagVx * 0.16f - bagSkirtLagX) * lagLerp
                bagSkirtLagY += (-bagVy * 0.16f + 1.2f * s - bagSkirtLagY) * lagLerp
                bagHandleLagX += (-bagVx * 0.10f - bagHandleLagX) * lagLerp
                bagHandleLagY += (-bagVy * 0.08f - bagHandleLagY) * lagLerp
                val targetStretch = (1f + (speed / (180f * s)) * 0.14f).coerceIn(0.92f, 1.18f)
                bagStretch += (targetStretch - bagStretch) * lagLerp
            }
            OceanEyePhase.TRASH_SNAG -> {
                hookAlpha = 1f
                bagAlpha = 1f
                snagRipple = trashProgress.coerceIn(0f, 1f)
                bagX = snagTargetX
                bagY = snagTargetY + 4.2f * s
                bagVx = tipVx
                bagVy = tipVy

                val springAlpha = 1f - exp(-7.0f * dt)
                val pendTarget = (-tipVx * 0.0045f).coerceIn(-0.42f, 0.42f)
                bagOmega += ((pendTarget - bagAngle) * 22f - bagOmega * 4.2f) * dt
                bagAngle += bagOmega * dt
                bagSkirtLagX += (-tipVx * 0.08f - bagSkirtLagX) * springAlpha
                bagSkirtLagY += (2.8f * s - bagSkirtLagY) * springAlpha
                bagHandleLagX *= exp(-8.0f * dt)
                bagHandleLagY *= exp(-8.0f * dt)
                bagStretch += (1.10f - bagStretch) * springAlpha
            }
            OceanEyePhase.TRASH_REEL_UP -> {
                snagRipple = -1f
                val p = trashProgress.coerceIn(0f, 1f)
                val exitFade = if (p > 0.56f) 1f - (p - 0.56f) / 0.30f else 1f
                bagAlpha = exitFade.coerceIn(0f, 1f)
                hookAlpha = if (p > 0.72f) (1f - (p - 0.72f) / 0.20f).coerceIn(0f, 1f) else 1f

                bagX = snagTargetX
                bagY = max(boatY + 5.5f * s, snagTargetY + 4.8f * s)
                bagVx = tipVx
                bagVy = tipVy

                val lagAlpha = 1f - exp(-8.5f * dt)
                val pendTarget = (-tipVx * 0.004f + sin(time * 4.8f) * 0.05f).coerceIn(-0.35f, 0.35f)
                bagOmega += ((pendTarget - bagAngle) * 24f - bagOmega * 5.0f) * dt
                bagAngle += bagOmega * dt

                val upwardSpeed = (-tipVy).coerceIn(0f, 180f * s)
                val targetLagY = (2.6f * s + upwardSpeed * 0.045f).coerceIn(1.5f * s, 7.2f * s)
                bagSkirtLagX += (-tipVx * 0.06f - bagSkirtLagX) * lagAlpha
                bagSkirtLagY += (targetLagY - bagSkirtLagY) * lagAlpha
                bagHandleLagX += (-tipVx * 0.04f - bagHandleLagX) * lagAlpha
                bagHandleLagY += (-1.2f * s - bagHandleLagY) * lagAlpha
                val targetStretch = (1.08f + (upwardSpeed / (90f * s)) * 0.22f).coerceIn(1.04f, 1.32f)
                bagStretch += (targetStretch - bagStretch) * lagAlpha
            }
            OceanEyePhase.TRASH_BLINK -> {
                snagRipple = -1f
                hookAlpha = 0f
                bagAlpha = 0f
            }
            else -> {
                snagRipple = -1f
                hookAlpha = 1f
                bagAlpha = 0f
            }
        }

        val wakeDecay = exp(-4.5f * dt)
        bagFishBuffetX *= wakeDecay
        bagFishBuffetY *= wakeDecay
        bagFishTurbulence *= wakeDecay
    }

    private fun stepFish(dt: Float, w: Float, h: Float, curPhase: OceanEyePhase) {
        if (isScattering) scatterElapsed += dt
        val s = (h / 202f).coerceIn(0.65f, 1.6f)
        val cx = SWIRL_CENTER_X * w
        val cy = SWIRL_CENTER_Y * h
        val rCircle = h * IRIS_RADIUS_FACTOR
        val widthScale = (w / 360f).coerceIn(0.75f, 1.35f)
        val damping = (1f - 0.90f * dt).coerceIn(0f, 1f)
        val fleeDamping = exp(-1.10f * dt).coerceIn(0f, 1f)
        val dir = if (clockwise) 1f else -1f
        val turnT = if (isScattering) (scatterElapsed / 0.10f).coerceIn(0f, 1f) else 1f

        val eyeCx = EYE_CENTER_X * w
        val eyeCy = EYE_CENTER_Y * h
        val eyeB = EYE_RADIUS_Y * h
        val topY = eyeCy - BLINK_OPEN_UPPER * eyeB
        val bottomY = eyeCy + BLINK_OPEN_LOWER * eyeB
        val meetY = topY + BLINK_UPPER_SHARE * (bottomY - topY)
        val cornerY = meetY - BLINK_CLOSED_BOW * eyeB
        val eyeHw = w * BLINK_HALF_WIDTH_FACTOR
        val lidFadeBand = max(14f, eyeB * 0.24f)
        val sideFadeBand = max(20f, w * 0.07f)
        val eyeRx = w * 0.46f
        val eyeRy = eyeB * 1.22f

        if (curPhase == OceanEyePhase.TRASH_SNAG) {
            snagWaveRadius += rCircle * 2.35f * dt
        }

        val anchorX = boatLineAnchorX()
        val anchorY = boatLineAnchorY()
        val bagInteract = trashActive && bagAlpha > 0.05f &&
            (curPhase == OceanEyePhase.TRASH_DRIFT_IN || curPhase == OceanEyePhase.TRASH_SNAG)
        val leadX = bagX + bagVx * 0.22f
        val leadY = bagY + bagVy * 0.22f
        val senseRadius = 58f * s
        val coreRadius = 25f * s
        val hardRadius = 21f * s
        val halfPiDir = if (clockwise) (PI * 0.5).toFloat() else (-PI * 0.5).toFloat()
        val idleDrag = exp(-3.3f * dt)
        val nearBagDrag = exp(-2.8f * dt)
        val fleeTurnAlpha = (1f - exp(-12.5f * dt)).coerceIn(0f, 1f)
        val idleTurnAlpha = (1f - exp(-8.5f * dt)).coerceIn(0f, 1f)
        val invW = 1f / max(w, 1f)
        val invH = 1f / max(h, 1f)
        val invRCircle = 1f / max(rCircle, 1f)

        var buffetAccX = 0f
        var buffetAccY = 0f
        var turbAcc = 0f

        for (i in 0 until fishCount) {
            val inFlight = isScattering || fishSpooked[i] == 1.toByte()
            if (inFlight && fled[i] == 1.toByte()) {
                fishAlpha[i] = 0
                continue
            }

            var px: Float
            var py: Float
            var heading: Float
            var rimFade = 1f
            var swimRateMult = 1f
            var shockGlint = 0f

            if (isScattering) {
                velX[i] *= damping
                velY[i] *= damping
                px = curX[i] + velX[i] * dt
                py = curY[i] + velY[i] * dt
                val diff = atan2(sin(targetHeading[i] - startHeading[i]), cos(targetHeading[i] - startHeading[i]))
                heading = startHeading[i] + diff * turnT
                swimRateMult = 1.85f
            } else if (fishSpooked[i] == 1.toByte()) {
                velX[i] *= fleeDamping
                velY[i] *= fleeDamping
                px = curX[i] + velX[i] * dt
                py = curY[i] + velY[i] * dt
                targetHeading[i] = atan2(velY[i], velX[i])
                val diff = atan2(sin(targetHeading[i] - curHeading[i]), cos(targetHeading[i] - curHeading[i]))
                heading = curHeading[i] + diff * fleeTurnAlpha
                swimRateMult = 2.15f
                shockGlint = 0.20f
            } else {
                var ang = (angle[i] + dir * angSpeed[i] * settleBoost * dt) % TWO_PI
                if (ang < 0f) ang += TWO_PI
                angle[i] = ang

                val bob = sin(time * 1.15f + radialBobPhase[i]) * 0.016f
                var radiusNorm = (orbitR[i] + bob).coerceIn(0.37f, 1.04f)
                if (curPhase == OceanEyePhase.TRASH_REEL_UP) {
                    radiusNorm = (radiusNorm + 0.05f * trashProgress).coerceIn(0.37f, 1.08f)
                }

                val r = rCircle * radiusNorm
                val ca = cos(ang)
                val sa = sin(ang)
                val baseX = cx + ca * r
                val baseY = cy + sa * r
                val orbitalHeading = ang + halfPiDir
                val hasAvoid = avoidX[i] != 0f || avoidY[i] != 0f || avoidVx[i] != 0f || avoidVy[i] != 0f || panicEnergy[i] != 0f

                if (!bagInteract &&
                    curPhase != OceanEyePhase.TRASH_SNAG &&
                    curPhase != OceanEyePhase.TRASH_REEL_UP &&
                    !hasAvoid
                ) {
                    px = baseX
                    py = baseY
                    heading = orbitalHeading
                } else {
                    val orbSpeed = r * dir * angSpeed[i] * settleBoost
                    val orbVx = -sa * orbSpeed
                    val orbVy = ca * orbSpeed

                    val curPx = baseX + avoidX[i]
                    val curPy = baseY + avoidY[i]
                    var nearBag = false

                    // A. Smooth continuous velocity-integrated avoidance around plastic bag
                    if (bagInteract) {
                        val dx = curPx - bagX
                        val dy = curPy - bagY
                        val dist = sqrt(dx * dx + dy * dy)
                        val ldx = curPx - leadX
                        val ldy = curPy - leadY
                        val leadDist = sqrt(ldx * ldx + ldy * ldy)
                        val effDist = min(dist, leadDist)

                        if (effDist < senseRadius) {
                            nearBag = true
                            val safeDist = max(dist, 0.5f)
                            val nx = dx / safeDist
                            val ny = dy / safeDist
                            val prox = ((senseRadius - effDist) / senseRadius).coerceIn(0f, 1f)
                            val corePush = if (dist < coreRadius) (coreRadius - dist) / coreRadius else 0f

                            val perpX = -ny
                            val perpY = nx
                            val dotSide = perpX * orbVx + perpY * orbVy
                            val sideSign = if (abs(dotSide) < 2f) fishTurnBias[i] else if (dotSide >= 0f) 1f else -1f
                            val flowX = perpX * sideSign
                            val flowY = perpY * sideSign

                            val radialAccel = (prox * prox * 165f + corePush * 360f) * s
                            val tangentialAccel = prox * (1f - 0.3f * corePush) * 110f * s
                            avoidVx[i] += (nx * radialAccel + flowX * tangentialAccel) * dt
                            avoidVy[i] += (ny * radialAccel + flowY * tangentialAccel) * dt

                            panicEnergy[i] = max(panicEnergy[i], (prox * 0.55f + corePush * 0.35f).coerceIn(0f, 0.85f))
                            buffetAccX += (-nx * 0.45f * s + orbVx * 0.010f) * prox
                            buffetAccY += (-ny * 0.45f * s + orbVy * 0.010f) * prox
                            turbAcc += prox * 0.055f
                        }
                    }

                    // B. Expanding shockwave when plastic bag snags the steel hook
                    if (curPhase == OceanEyePhase.TRASH_SNAG && shockReacted[i] == 0.toByte()) {
                        val sx = curPx - snagShockX
                        val sy = curPy - snagShockY
                        val sDist = sqrt(sx * sx + sy * sy)
                        val triggerR = sDist * (0.88f + 0.24f * fishSensitivity[i])
                        if (snagWaveRadius >= triggerR) {
                            shockReacted[i] = 1
                            val proxShock = (1.18f - sDist / max(rCircle * 1.25f, 1f)).coerceIn(0.22f, 1f)
                            val imp = (62f + 78f * proxShock) * s
                            val safeSDist = max(sDist, 1f)
                            avoidVx[i] += (sx / safeSDist) * imp
                            avoidVy[i] += (sy / safeSDist) * imp
                            panicEnergy[i] = max(panicEnergy[i], (0.55f + 0.45f * proxShock).coerceIn(0f, 1f))
                        }
                    }

                    // C. Spring-damped recovery back to orbit
                    val springK = if (nearBag) 0.55f else 2.4f
                    val drag = if (nearBag) nearBagDrag else idleDrag
                    avoidVx[i] = (avoidVx[i] - avoidX[i] * springK * dt) * drag
                    avoidVy[i] = (avoidVy[i] - avoidY[i] * springK * dt) * drag
                    avoidX[i] += avoidVx[i] * dt
                    avoidY[i] += avoidVy[i] * dt

                    if (!nearBag &&
                        abs(avoidX[i]) < 0.05f && abs(avoidY[i]) < 0.05f &&
                        abs(avoidVx[i]) < 0.05f && abs(avoidVy[i]) < 0.05f
                    ) {
                        avoidX[i] = 0f
                        avoidY[i] = 0f
                        avoidVx[i] = 0f
                        avoidVy[i] = 0f
                    }

                    if (bagInteract) {
                        val adx = (baseX + avoidX[i]) - bagX
                        val ady = (baseY + avoidY[i]) - bagY
                        val distAfter = sqrt(adx * adx + ady * ady)
                        if (distAfter < hardRadius && distAfter > 1e-3f) {
                            val pushOut = hardRadius - distAfter
                            avoidX[i] += (adx / distAfter) * pushOut
                            avoidY[i] += (ady / distAfter) * pushOut
                        }
                    }

                    val maxOffset = rCircle * 0.58f
                    val offSq = avoidX[i] * avoidX[i] + avoidY[i] * avoidY[i]
                    if (offSq > maxOffset * maxOffset) {
                        val k = maxOffset / sqrt(offSq)
                        avoidX[i] *= k
                        avoidY[i] *= k
                    }

                    px = baseX + avoidX[i]
                    py = baseY + avoidY[i]

                    val totalVx = orbVx + avoidVx[i]
                    val totalVy = orbVy + avoidVy[i]
                    val desiredHeading = if (totalVx * totalVx + totalVy * totalVy > 0.25f) {
                        atan2(totalVy, totalVx)
                    } else {
                        orbitalHeading
                    }
                    heading = if (!fishInitialized || dt <= 0f) {
                        desiredHeading
                    } else {
                        val turnAlpha = if (panicEnergy[i] > 0f) {
                            (1f - exp(-(8.5f + 6.5f * panicEnergy[i]) * dt)).coerceIn(0f, 1f)
                        } else {
                            idleTurnAlpha
                        }
                        val hDiff = atan2(sin(desiredHeading - curHeading[i]), cos(desiredHeading - curHeading[i]))
                        curHeading[i] + hDiff * turnAlpha
                    }

                    panicEnergy[i] = max(0f, panicEnergy[i] - 0.85f * dt)
                    swimRateMult = 1f + 1.35f * panicEnergy[i]
                    shockGlint = 0.28f * panicEnergy[i]

                    // D. Left/right parting & domino scatter as plastic bag reels up to boat
                    if (curPhase == OceanEyePhase.TRASH_REEL_UP) {
                        val dxBag = px - bagX
                        val dyBag = py - bagY
                        val distBag = sqrt(dxBag * dxBag + dyBag * dyBag)
                        val segDx = bagX - anchorX
                        val segDy = bagY - anchorY
                        val segLenSq = segDx * segDx + segDy * segDy
                        val proj = if (segLenSq > 1f) {
                            (((px - anchorX) * segDx + (py - anchorY) * segDy) / segLenSq).coerceIn(0f, 1f)
                        } else {
                            0f
                        }
                        val closestX = anchorX + proj * segDx
                        val closestY = anchorY + proj * segDy
                        val dxLine = px - closestX
                        val dyLine = py - closestY
                        val distLine = sqrt(dxLine * dxLine + dyLine * dyLine)

                        var angFromTop = ((ang + PI.toFloat() * 0.5f) % TWO_PI + TWO_PI) % TWO_PI
                        if (angFromTop > PI.toFloat()) angFromTop = TWO_PI - angFromTop
                        val waveSpan = ((trashProgress - 0.18f) / 0.65f).coerceIn(0f, 1f) * PI.toFloat() * 0.90f
                        val bagTriggerR = (44f + trashProgress * 58f - fishSensitivity[i] * 18f) * s
                        val lineTriggerR = (28f + trashProgress * 36f - fishSensitivity[i] * 14f) * s
                        val dominoHit = trashProgress > 0.22f && angFromTop < waveSpan && fishSensitivity[i] < 0.72f

                        if (distBag < bagTriggerR || distLine < lineTriggerR || dominoHit) {
                            fishSpooked[i] = 1
                            startHeading[i] = heading
                            val sideSign = if (px >= bagX) 1f else -1f
                            val rawEx = sideSign * 0.85f + ca * 0.65f
                            val rawEy = 0.25f + sa * 0.55f
                            val exLen = max(sqrt(rawEx * rawEx + rawEy * rawEy), 1e-3f)
                            val nx = rawEx / exLen
                            val ny = rawEy / exLen
                            val spread = scatterRng.nextFloat() * 0.70f - 0.35f
                            val cs = cos(spread)
                            val sn = sin(spread)
                            val escX = nx * cs - ny * sn
                            val escY = nx * sn + ny * cs
                            val speed = (105f + scatterRng.nextFloat() * 90f) * widthScale
                            velX[i] = totalVx * 0.25f + escX * speed
                            velY[i] = totalVy * 0.25f + escY * speed
                            targetHeading[i] = atan2(velY[i], velX[i])
                            panicEnergy[i] = 1f
                            swimRateMult = 2.15f
                            shockGlint = 0.20f
                        }
                    }
                }
            }

            if (inFlight) {
                val u = ((px - eyeCx) / max(eyeHw, 1f)).coerceIn(-1f, 1f)
                val arch = (1f - 0.85f * u * u).coerceIn(0f, 1f)
                val upperRimY = cornerY + (topY - cornerY) * arch
                val lowerRimY = cornerY + (bottomY - cornerY) * arch
                val lidDist = min(py - upperRimY, lowerRimY - py)
                val lidFade = (lidDist / lidFadeBand).coerceIn(0f, 1f)

                val sideDist = min(px, w - px)
                val sideFade = (sideDist / sideFadeBand).coerceIn(0f, 1f)

                val ex = (px - eyeCx) / max(eyeRx, 1f)
                val ey = (py - eyeCy) / max(eyeRy, 1f)
                val eDist = sqrt(ex * ex + ey * ey)
                val ellipseFade = ((1f - eDist) / 0.22f).coerceIn(0f, 1f)

                rimFade = min(lidFade, min(sideFade, ellipseFade))
                if (rimFade <= 0.01f) {
                    fled[i] = 1
                    fishAlpha[i] = 0
                    continue
                }
            }

            curX[i] = px
            curY[i] = py
            curHeading[i] = heading

            var swPhase = swimPhase[i] + swimFreq[i] * swimRateMult * dt
            if (swPhase >= 8f) swPhase %= 8f
            swimPhase[i] = swPhase
            val frame = swPhase.toInt() and 7

            val d = depth[i]
            val isDeep = d < 0.48f
            val nx = ((px - cx) * invRCircle).coerceIn(-1f, 1f)
            val ny = ((py - cy) * invRCircle).coerceIn(-1f, 1f)
            val sun = (0.40f + 0.40f * nx - 0.36f * ny).coerceIn(0f, 1f)

            val fxNorm = px * invW
            val fyNorm = py * invH
            var beamBloom = 0f
            val dsy = fyNorm - 0.055f
            if (dsy > 0.02f) {
                val dsx = (fxNorm - 0.695f) * 1.778f
                val absX = abs(dsx)
                if (absX < dsy * 0.72f) {
                    val relAngle = -dsx / dsy
                    val beamAlign = (1f - abs(relAngle + 0.0108f) * 1.613f).coerceIn(0f, 1f)
                    if (beamAlign > 0f) {
                        val sunDist = if (dsy >= absX) dsy + 0.414f * absX else absX + 0.414f * dsy
                        val beamShaft = 0.62f + 0.38f * sin((1.5708f + relAngle) * 16f + time * 0.85f)
                        beamBloom = beamAlign * beamAlign * beamShaft * (1f - sunDist * 0.72f).coerceIn(0.22f, 1f)
                    }
                }
            }
            val shadowDip = ((0.46f - fxNorm) * 1.4f).coerceIn(0f, 0.28f)
            val glint = (sin(time * 2.4f + shimmerPhase[i] + angle[i] * 2f) + 1f) * 0.5f
            val light = (d * 0.48f + sun * 0.28f + glint * 0.12f + beamBloom * 0.42f + shockGlint - shadowDip)
                .coerceIn(0f, 1f)

            val outerSoft = if (orbitR[i] > 0.92f) (1f - (orbitR[i] - 0.92f) / 0.22f).coerceIn(0.68f, 1f) else 1f
            val innerSoft = if (orbitR[i] < 0.44f) 0.78f + ((orbitR[i] - 0.38f) / 0.06f).coerceIn(0f, 1f) * 0.22f else 1f
            val edgeSoft = outerSoft * innerSoft

            val baseAlpha = if (isDeep) {
                122f + 54f * (d / 0.48f) + 26f * sun + 24f * beamBloom
            } else {
                192f + 52f * ((d - 0.48f) / 0.52f) * 0.72f + 16f * sun + 18f * beamBloom
            }
            val alpha = (baseAlpha * edgeSoft * rimFade).roundToInt().coerceIn(0, 255)
            val shrinkAtRim = if (inFlight) 0.78f + 0.22f * rimFade else 1f

            fishPx[i] = px
            fishPy[i] = py
            fishHeading[i] = heading
            fishScale[i] = sizeScale[i] * widthScale * shrinkAtRim
            fishFrame[i] = frame
            fishDeep[i] = isDeep
            fishAlpha[i] = alpha
            fishLightBucket[i] = (light * 31f).roundToInt().coerceIn(0, 31)
        }

        if (bagInteract && dt > 0f) {
            val wakeBlend = (1f - exp(-7.0f * dt)).coerceIn(0f, 1f)
            val maxBuffet = 22f * s
            bagFishBuffetX += (buffetAccX.coerceIn(-maxBuffet, maxBuffet) - bagFishBuffetX) * wakeBlend
            bagFishBuffetY += (buffetAccY.coerceIn(-maxBuffet, maxBuffet) - bagFishBuffetY) * wakeBlend
            bagFishTurbulence += (turbAcc.coerceIn(0f, 1.4f) - bagFishTurbulence) * wakeBlend
        }
    }

    private fun stepBgFish(dt: Float, w: Float, h: Float) {
        val widthScale = (w / 360f).coerceIn(0.75f, 1.35f)
        val eyeCx = EYE_CENTER_X * w
        val eyeCy = EYE_CENTER_Y * h
        val eyeRx = w * 0.46f
        val eyeRy = EYE_RADIUS_Y * h * 1.18f

        for (i in 0 until BG_FISH_COUNT) {
            var nx = bgFishX[i] + bgFishVx[i] * dt
            if (nx > 1.06f) nx -= 1.12f
            if (nx < -0.06f) nx += 1.12f
            bgFishX[i] = nx

            val bobFreq = 0.72f + (i % 3) * 0.16f
            val bobOffset = sin(time * bobFreq + bgFishBob[i]) * 0.018f
            val bobDeriv = cos(time * bobFreq + bgFishBob[i]) * 0.018f * bobFreq
            val ny = (bgFishY[i] + bobOffset).coerceIn(0.24f, 0.88f)
            val px = nx * w
            val py = ny * h

            val vxPx = bgFishVx[i] * w
            val vyPx = bobDeriv * h
            val heading = atan2(vyPx, max(vxPx, 1f)).coerceIn(-0.24f, 0.24f)

            var sw = bgFishSwim[i] + (5.2f + (i % 4) * 0.45f) * dt
            if (sw >= 8f) sw %= 8f
            bgFishSwim[i] = sw

            val ex = (px - eyeCx) / max(eyeRx, 1f)
            val ey = (py - eyeCy) / max(eyeRy, 1f)
            val eDist = sqrt(ex * ex + ey * ey)
            val ellipseFade = ((1f - eDist) / 0.24f).coerceIn(0f, 1f)
            val edgeXFade = (min(nx, 1f - nx) / 0.12f).coerceIn(0f, 1f)
            val fade = ellipseFade * edgeXFade
            if (fade <= 0.01f) {
                bgAlpha[i] = 0
                continue
            }

            val rightSun = ((nx - 0.38f) / 0.44f).coerceIn(0f, 1f)
            bgPx[i] = px
            bgPy[i] = py
            bgHeading[i] = heading
            bgScale[i] = bgFishScale[i] * widthScale
            bgFrame[i] = sw.toInt() and 7
            bgAlpha[i] = ((165f + 65f * rightSun) * fade).roundToInt().coerceIn(0, 236)
            bgSunBucket[i] = (rightSun * 15f).roundToInt().coerceIn(0, 15)
        }
    }

    private fun stepBubbles(dt: Float, boxW: Float, boxH: Float) {
        for (i in 0 until bubbleCount) {
            var y = bubbleY[i] - bubbleSpeed[i] * dt
            if (y < 0.40f) y += 0.64f
            bubbleY[i] = y
            val px = bubbleX[i] * boxW + sin(time * 0.9f + bubblePhase[i]) * 7f
            val py = y * boxH
            val belowEyeFade = ((y - 0.44f) / 0.14f).coerceIn(0f, 1f)
            val bottomFade = ((1f - y) * 5f).coerceIn(0f, 1f)
            val twinkle = 0.45f + 0.55f * sin(time * 1.9f + bubblePhase[i])

            bubPx[i] = px
            bubPy[i] = py
            bubScale[i] = bubbleScaleArr[i]
            bubAlpha[i] = (belowEyeFade * bottomFade * twinkle * 88f).roundToInt().coerceIn(0, 255)
        }
    }
}
