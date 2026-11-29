package com.example.eight_d_pulse_player

import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Global musical archetype inferred from a full-song acoustic feature scan.
 * Guides the Producer / DJ's choreography palette and pacing strategy.
 */
internal enum class FszTrackArchetype(val wireName: String) {
    /** Singer carries most of the song with lyrical sustain (V-Pop / Ballad / Acoustic / R&B). */
    CONTINUOUS_VOCAL_BALLAD("balladVocal"),

    /** Strong kick grid, heavy sub, and high-contrast Drops (EDM / Dance / Club / Future Bass). */
    EDM_BASS_DROP("edmDrop"),

    /** Rapid syllabic vocal flow with rhythmic beat (Rap / Hip-Hop / Trap) -> strictly blocks Hát bè. */
    RAP_HIPHOP("rapHipHop"),

    /** Balanced stereo band + lead vocal + distinct chorus lifts (Pop / Rock / Indie). */
    FULL_BAND_POP_ROCK("fullBand"),

    /** Predominantly instrumental / ambient / soundtrack (low vocal presence). */
    INSTRUMENTAL_AMBIENT("instrumental");

    companion object {
        fun fromWireName(raw: String?): FszTrackArchetype? = when (raw) {
            "balladVocal" -> CONTINUOUS_VOCAL_BALLAD
            "edmDrop" -> EDM_BASS_DROP
            "rapHipHop" -> RAP_HIPHOP
            "fullBand" -> FULL_BAND_POP_ROCK
            "instrumental" -> INSTRUMENTAL_AMBIENT
            else -> null
        }
    }
}

/**
 * Musical section classification assigned across the song timeline by the Producer.
 */
internal enum class FszSectionKind(val wireName: String) {
    INTRO("intro"),
    VERSE_INTIMATE("verseIntimate"),
    VERSE_GROOVE("verseGroove"),
    PRE_CHORUS_BUILD("preChorusBuild"),
    DROP_IMPACT("dropImpact"),
    CHORUS_PEAK("chorusPeak"),
    BRIDGE_BREAKDOWN("bridgeBreakdown"),
    INSTRUMENTAL_SOLO("instrumentalSolo"),
    OUTRO("outro");

    companion object {
        fun fromWireName(raw: String?): FszSectionKind? = when (raw) {
            "intro" -> INTRO
            "verseIntimate" -> VERSE_INTIMATE
            "verseGroove" -> VERSE_GROOVE
            "preChorusBuild" -> PRE_CHORUS_BUILD
            "dropImpact" -> DROP_IMPACT
            "chorusPeak" -> CHORUS_PEAK
            "bridgeBreakdown" -> BRIDGE_BREAKDOWN
            "instrumentalSolo" -> INSTRUMENTAL_SOLO
            "outro" -> OUTRO
            else -> null
        }
    }
}

/**
 * Compact 0.5-second resolution full-song acoustic feature map produced by [FszTrackAnalyzer]
 * (or synthesized directly in deterministic JVM tests).
 */
internal class FszSongFeatureMap(
    val binDurationSec: Float,
    val totalDurationSec: Float,
    val energy: FloatArray,
    val mid: FloatArray,
    val side: FloatArray,
    val sub: FloatArray,
    val vocal: FloatArray,
    val high: FloatArray,
    val kickFlux: FloatArray,
    val vocalOnsetFlux: FloatArray,
    val vocalSustain: FloatArray,
    val vocalSide: FloatArray? = null,
    val estimatedBpm: Float = 0f,
) {
    val binCount: Int get() = energy.size
}

/**
 * One intentional choreographed cue in the Producer / DJ's full-song script.
 */
internal data class FszCueSegment(
    val startSec: Float,
    val endSec: Float,
    val scene: FszScene,
    val section: FszSectionKind,
    val isDropImpact: Boolean = false,
    val isPreDropSetup: Boolean = false,
)

/**
 * Complete immutable Producer / DJ storyboard attached lock-free (@Volatile) to [FszMusicDirector].
 * Supports O(log N) seek-instant lookup and 10-second forward lookahead!
 */
internal class FszSongStoryboard(
    val trackId: String,
    val totalDurationSec: Float,
    val archetype: FszTrackArchetype,
    val cues: List<FszCueSegment>,
    val dropTimesSec: FloatArray,
    val energyP15: Float,
    val energyP50: Float,
    val energyP90: Float,
    val vocalCoverage: Float,
    val dynamicRangeDb: Float,
) {
    /** Binary-search lookup of active cue at [positionSec] (zero allocation). */
    fun cueIndexAt(positionSec: Float): Int {
        if (cues.isEmpty()) return -1
        val pos = positionSec.coerceIn(0f, max(0f, totalDurationSec))
        var lo = 0
        var hi = cues.lastIndex
        while (lo <= hi) {
            val mid = (lo + hi) ushr 1
            val seg = cues[mid]
            when {
                pos < seg.startSec -> hi = mid - 1
                pos >= seg.endSec && mid < cues.lastIndex -> lo = mid + 1
                else -> return mid
            }
        }
        return lo.coerceIn(0, cues.lastIndex)
    }

    /** Returns the next cue whose scene differs from the active cue within [horizonSec], or null. */
    fun nextCueChangeWithin(positionSec: Float, horizonSec: Float = 10.0f): FszCueSegment? {
        val idx = cueIndexAt(positionSec)
        if (idx < 0) return null
        val curScene = cues[idx].scene
        var i = idx + 1
        while (i < cues.size) {
            val candidate = cues[i]
            if (candidate.startSec - positionSec > horizonSec) return null
            if (candidate.scene != curScene) return candidate
            i++
        }
        return null
    }

    /** Seconds until the next structural Drop within [horizonSec], or -1f if none. */
    fun secondsToNextDrop(positionSec: Float, horizonSec: Float = 10.0f): Float {
        for (d in dropTimesSec) {
            val dt = d - positionSec
            if (dt in 0.0f..horizonSec) return dt
        }
        return -1f
    }

    /**
     * Returns true if [targetScene] is active at [positionSec] OR scheduled to begin within
     * [horizonSec] seconds (O(log N) lookup + tiny forward scan, zero allocation).
     */
    fun hasSceneWithin(positionSec: Float, targetScene: FszScene, horizonSec: Float = 6.0f): Boolean {
        val idx = cueIndexAt(positionSec)
        if (idx < 0) return false
        if (cues[idx].scene == targetScene) return true
        var i = idx + 1
        while (i < cues.size) {
            val candidate = cues[i]
            if (candidate.startSec - positionSec > horizonSec) return false
            if (candidate.scene == targetScene) return true
            i++
        }
        return false
    }
}

/**
 * Pure-Kotlin Producer / DJ Choreography Engine.
 *
 * Converts a full-song 0.5s-binned [FszSongFeatureMap] into a cohesive, high-contrast
 * [FszSongStoryboard] with:
 * - Percentile-normalized song-internal dynamics (solves continuous-vocal ballads!),
 * - Track Archetype profiling (Ballad Vocal, EDM Drop, Rap/Hip-Hop, Full-Band Pop/Rock, Instrumental),
 * - Structural Drop & Section detection (Intro, Intimate Verse, Groove Verse, Pre-Chorus Build,
 *   Drop Impact, Chorus Peak, Bridge/Breakdown, Instrumental Solo, Outro),
 * - 10-second forward lookahead (sets up Underwater/Abyss before Drops, snaps open to CORE_6D
 *   0.5s before Beat 1, reserves Hát bè for genuine lyrical Choruses instead of wasting cooldown!),
 * - Strict anti-vibe-killer vetoes (zero Hát bè on rapid rap or pure instrumentals; zero Beat Gravity
 *   on drumless ballads; anti-boredom max CORE_6D span <= 12.5s; rich multi-effect variety!).
 */
internal object FszProducerPlanner {

    private const val SILENCE_FLOOR = 0.006f
    // Release Pre-Drop tension 0.70s before Beat 1 (paired with 0.13s Drop release tau -> >99% clean Beat-1 punch!).
    private const val PRE_DROP_RELEASE_LEAD_SEC = 0.70f

    fun buildStoryboard(
        trackId: String,
        features: FszSongFeatureMap,
    ): FszSongStoryboard {
        val n = features.binCount
        val binDur = max(0.1f, features.binDurationSec)
        val totalDur = max(features.totalDurationSec, n * binDur)
        if (n < 8) {
            return FszSongStoryboard(
                trackId = trackId,
                totalDurationSec = totalDur,
                archetype = FszTrackArchetype.FULL_BAND_POP_ROCK,
                cues = listOf(FszCueSegment(0f, totalDur, FszScene.CORE_6D, FszSectionKind.INTRO)),
                dropTimesSec = FloatArray(0),
                energyP15 = 0.05f,
                energyP50 = 0.12f,
                energyP90 = 0.22f,
                vocalCoverage = 0.5f,
                dynamicRangeDb = 6f,
            )
        }

        // 1. Collect audible bins and compute song-internal percentiles (immune to mastering loudness!).
        val audibleE = FloatArray(n)
        var audibleCount = 0
        var vocalBins = 0
        var sumKick = 0.0
        var sumSubRatio = 0.0
        var sumSideRatio = 0.0
        var sumVocOnset = 0.0
        var sumVocSustain = 0.0
        var vocFeatureCount = 0

        for (i in 0 until n) {
            val e = features.energy[i]
            if (e >= SILENCE_FLOOR) {
                audibleE[audibleCount++] = e
                val eSafe = max(e, 0.01f)
                val vocR = features.vocal[i] / eSafe
                val subR = features.sub[i] / eSafe
                val ms = max(features.mid[i] + features.side[i], 0.01f)
                val sideR = features.side[i] / ms
                sumKick += features.kickFlux[i]
                sumSubRatio += subR
                sumSideRatio += sideR
                if (vocR >= 0.24f) {
                    vocalBins++
                    sumVocOnset += features.vocalOnsetFlux[i]
                    sumVocSustain += features.vocalSustain[i]
                    vocFeatureCount++
                }
            }
        }

        if (audibleCount < 6) {
            return FszSongStoryboard(
                trackId = trackId,
                totalDurationSec = totalDur,
                archetype = FszTrackArchetype.INSTRUMENTAL_AMBIENT,
                cues = listOf(FszCueSegment(0f, totalDur, FszScene.CORE_6D, FszSectionKind.INTRO)),
                dropTimesSec = FloatArray(0),
                energyP15 = 0.01f,
                energyP50 = 0.02f,
                energyP90 = 0.04f,
                vocalCoverage = 0f,
                dynamicRangeDb = 0f,
            )
        }

        val sortedE = audibleE.copyOf(audibleCount)
        sortedE.sort()
        val eP15 = percentile(sortedE, 0.15f)
        val eP50 = percentile(sortedE, 0.50f)
        val eP75 = percentile(sortedE, 0.75f)
        val eP90 = percentile(sortedE, 0.90f)
        val eSpan = max(eP90 - eP15, eP50 * 0.18f).coerceAtLeast(0.012f)
        val dynamicRangeDb = (20.0 * log10((eP90 / max(eP15, 0.002f)).toDouble())).toFloat().coerceIn(0f, 40f)

        val vocalCoverage = vocalBins.toFloat() / audibleCount.toFloat()
        val avgKick = (sumKick / audibleCount).toFloat()
        val avgSubRatio = (sumSubRatio / audibleCount).toFloat()
        val avgSideRatio = (sumSideRatio / audibleCount).toFloat()
        val avgVocOnset = if (vocFeatureCount > 0) (sumVocOnset / vocFeatureCount).toFloat() else 0f
        val avgVocSustain = if (vocFeatureCount > 0) (sumVocSustain / vocFeatureCount).toFloat() else 0.6f

        // 2. Classify Track Archetype (Producer's genre awareness).
        val archetype = when {
            vocalCoverage < 0.20f -> FszTrackArchetype.INSTRUMENTAL_AMBIENT
            vocalCoverage >= 0.30f && (avgVocOnset >= 3.15f || (avgVocOnset >= 2.55f && avgVocSustain < 0.44f)) ->
                FszTrackArchetype.RAP_HIPHOP
            (avgKick >= 1.35f && avgSubRatio >= 0.25f) ||
                (avgKick >= 1.65f && dynamicRangeDb >= 4.5f) ->
                FszTrackArchetype.EDM_BASS_DROP
            vocalCoverage >= 0.58f && avgKick < 0.85f && avgSideRatio < 0.41f ->
                FszTrackArchetype.CONTINUOUS_VOCAL_BALLAD
            else -> FszTrackArchetype.FULL_BAND_POP_ROCK
        }

        // 3. Smooth per-bin descriptors (~2.5s rolling window = 5 bins) for clean macro phrase curves.
        val smEnergy = smoothBox(features.energy, radius = 2)
        val smSub = smoothBox(features.sub, radius = 2)
        val smVoc = smoothBox(features.vocal, radius = 2)
        val smHigh = smoothBox(features.high, radius = 2)
        val smMid = smoothBox(features.mid, radius = 2)
        val smSide = smoothBox(features.side, radius = 2)
        val smKick = smoothBox(features.kickFlux, radius = 2)
        val smVocOnset = smoothBox(features.vocalOnsetFlux, radius = 2)
        val smVocSustain = smoothBox(features.vocalSustain, radius = 2)
        val smVocSide = features.vocalSide?.let { smoothBox(it, radius = 2) }

        // Song-internal normalized energy in [0..1] (even a 3 dB flat-mastered ballad spans 0..1 cleanly!).
        val normE = FloatArray(n) { i ->
            ((smEnergy[i] - eP15) / eSpan).coerceIn(0f, 1.25f)
        }

        // Spectral Arrangement Novelty Curve (detects instrument/strings/key texture shifts even at constant loudness!).
        val spectralNovelty = FloatArray(n)
        val novWin = (3.0f / binDur).toInt().coerceAtLeast(3)
        for (b in novWin until (n - novWin)) {
            var pSub = 0f; var pVoc = 0f; var pHi = 0f; var pSide = 0f
            var nSub = 0f; var nVoc = 0f; var nHi = 0f; var nSide = 0f
            for (k in (b - novWin) until b) {
                val eS = max(smEnergy[k], 0.012f)
                pSub += smSub[k] / eS; pVoc += smVoc[k] / eS; pHi += smHigh[k] / eS; pSide += smSide[k] / eS
            }
            for (k in b until (b + novWin)) {
                val eS = max(smEnergy[k], 0.012f)
                nSub += smSub[k] / eS; nVoc += smVoc[k] / eS; nHi += smHigh[k] / eS; nSide += smSide[k] / eS
            }
            val invW = 1.0f / novWin.toFloat()
            spectralNovelty[b] = (
                abs(nSub - pSub) + abs(nVoc - pVoc) + abs(nHi - pHi) + abs(nSide - pSide)
                ) * invW
        }

        // BPM-aware musical phrase length (4-bar grid when reliable tempo detected, else archetype defaults).
        val hasBpmGrid = features.estimatedBpm in 68.0f..165.0f
        val fourBarSec = if (hasBpmGrid) {
            (16.0f * 60.0f / features.estimatedBpm).coerceIn(7.0f, 14.5f)
        } else {
            0f
        }

        // 4. Detect Structural Drops (exact 0.5s precision, minimum 16s spacing).
        val dropBins = ArrayList<Int>(8)
        val minDropGapBins = (16.0f / binDur).toInt().coerceAtLeast(10)
        val valleyLookback = (3.5f / binDur).toInt().coerceAtLeast(4)
        val surgeLookahead = (2.5f / binDur).toInt().coerceAtLeast(3)
        var i = valleyLookback + 2
        while (i < n - surgeLookahead - 2) {
            val prevE = rangeMean(features.energy, i - valleyLookback, i)
            val nextE = rangeMean(features.energy, i, i + surgeLookahead)
            val prevSub = rangeMean(features.sub, i - valleyLookback, i)
            val nextSub = rangeMean(features.sub, i, i + surgeLookahead)
            val nextKick = rangeMean(features.kickFlux, i, i + surgeLookahead)

            val energyJumpRatio = nextE / max(prevE, 0.008f)
            val subJumpRatio = nextSub / max(prevSub, 0.006f)
            val normJump = ((nextE - prevE) / eSpan)
            val nextSubRatio = nextSub / max(nextE, 0.01f)
            // Require genuine percussive kick or heavy sub impact so gentle drumless ballad choruses
            // are NEVER misclassified as EDM Bass Drops!
            val hasRealDropImpact = if (archetype == FszTrackArchetype.CONTINUOUS_VOCAL_BALLAD) {
                nextKick >= 1.35f && nextSubRatio >= 0.24f
            } else {
                nextKick >= 1.15f || (nextSubRatio >= 0.26f && subJumpRatio >= 1.35f)
            }

            val isDrop = hasRealDropImpact &&
                nextE >= eP50 * 0.96f &&
                (
                    (energyJumpRatio >= 1.40f && (subJumpRatio >= 1.32f || nextKick >= 1.15f)) ||
                        (normJump >= 0.42f && energyJumpRatio >= 1.26f && (subJumpRatio >= 1.25f || nextKick >= 1.0f))
                    )
            if (isDrop) {
                // Refine across the full forward surge window to lock onto the exact Beat-1 step-up edge!
                var peakBin = i
                var bestDiff = -1f
                for (k in max(1, i)..min(n - 2, i + surgeLookahead)) {
                    val d = features.energy[k] - features.energy[k - 1]
                    if (d > bestDiff) {
                        bestDiff = d
                        peakBin = k
                    }
                }
                if (dropBins.isEmpty() || peakBin - dropBins.last() >= minDropGapBins) {
                    dropBins.add(peakBin)
                    i = peakBin + minDropGapBins
                    continue
                }
            }
            i++
        }
        val dropTimesSec = FloatArray(dropBins.size) { idx -> dropBins[idx] * binDur }

        // 5. Assign Musical Section per bin (Intro / Verse / Pre-Chorus Build / Drop / Chorus / Solo / Bridge / Outro).
        val sections = Array(n) { FszSectionKind.VERSE_GROOVE }
        val introLimitBin = min((12.0f / binDur).toInt(), (n * 0.10f).toInt().coerceAtLeast((5.0f / binDur).toInt()))
        val outroStartBin = max(n - (16.0f / binDur).toInt(), (n * 0.88f).toInt())

        for (b in 0 until n) {
            val e = smEnergy[b]
            val eSafe = max(e, 0.01f)
            val nE = normE[b]
            val vocR = smVoc[b] / eSafe
            val midDom = smMid[b] / max(smMid[b] + smSide[b], 0.01f)
            val kick = smKick[b]
            val tSec = b * binDur

            // Check proximity to an exact detected Drop!
            var nearPostDrop = false
            var nearPreDrop = false
            for (dSec in dropTimesSec) {
                val delta = tSec - dSec
                if (delta in -0.5f..3.0f) nearPostDrop = true
                if (delta in -7.5f..-0.5f) nearPreDrop = true
            }

            // Look ahead 4..8s to detect rising Pre-Chorus / Build-up, and look back 6s for true Bridge contrast!
            val futureStart = min(n - 1, b + (3.0f / binDur).toInt())
            val futureEnd = min(n, b + (8.0f / binDur).toInt())
            val futureNormE = if (futureEnd > futureStart) rangeMean(normE, futureStart, futureEnd) else nE
            val pastStart = max(0, b - (12.0f / binDur).toInt())
            val pastNormE = if (b > pastStart) rangeMean(normE, pastStart, b) else nE
            val isRealBridgeBreakdown = b > introLimitBin && b < outroStartBin && (
                (vocR < 0.26f && nE < 0.34f) ||
                    (b >= (n * 0.48f).toInt() && nE < 0.28f && (pastNormE > nE + 0.16f || nE < 0.15f))
                )

            sections[b] = when {
                nearPostDrop -> FszSectionKind.DROP_IMPACT
                b < introLimitBin && nE < 0.72f -> FszSectionKind.INTRO
                b >= outroStartBin && nE < 0.58f -> FszSectionKind.OUTRO
                nearPreDrop -> FszSectionKind.PRE_CHORUS_BUILD
                nE >= 0.68f || (e >= eP75 * 1.02f && (vocR >= 0.20f || kick >= 1.15f)) -> FszSectionKind.CHORUS_PEAK
                futureNormE >= nE + 0.26f && futureNormE >= 0.66f && nE < 0.65f -> FszSectionKind.PRE_CHORUS_BUILD
                isRealBridgeBreakdown -> FszSectionKind.BRIDGE_BREAKDOWN
                vocR < 0.19f && midDom < 0.58f && nE >= 0.32f -> FszSectionKind.INSTRUMENTAL_SOLO
                vocR >= 0.22f && nE < 0.50f && kick < 1.25f -> FszSectionKind.VERSE_INTIMATE
                else -> FszSectionKind.VERSE_GROOVE
            }
        }

        // 6. Walk the full timeline phrase-by-phrase like a real Producer / DJ to compose the Cue Script!
        val cues = ArrayList<FszCueSegment>(48)
        val lastUsedAtSec = HashMap<FszScene, Float>()
        val useCount = HashMap<FszScene, Int>()
        for (sc in FszScene.entries) {
            lastUsedAtSec[sc] = -999f
            useCount[sc] = 0
        }

        var cursorSec = 0f
        var prevScene = FszScene.CORE_6D
        var consecutiveCoreSec = 0f

        // Helper: inspect average phrase descriptors over [startSec, endSec].
        fun phraseStats(startSec: Float, endSec: Float): PhraseDescriptor {
            val sBin = (startSec / binDur).toInt().coerceIn(0, n - 1)
            val eBin = (endSec / binDur).toInt().coerceIn(sBin + 1, n)
            var sumE = 0f; var sumNE = 0f; var sumSub = 0f; var sumVoc = 0f; var sumVocSide = 0f; var sumHigh = 0f
            var sumMid = 0f; var sumSide = 0f; var sumKick = 0f; var sumOnset = 0f; var sumSust = 0f
            val secVotes = IntArray(FszSectionKind.entries.size)
            for (k in sBin until eBin) {
                sumE += smEnergy[k]
                sumNE += normE[k]
                sumSub += smSub[k]
                sumVoc += smVoc[k]
                if (smVocSide != null) sumVocSide += smVocSide[k]
                sumHigh += smHigh[k]
                sumMid += smMid[k]
                sumSide += smSide[k]
                sumKick += smKick[k]
                sumOnset += smVocOnset[k]
                sumSust += smVocSustain[k]
                secVotes[sections[k].ordinal]++
            }
            val cnt = max(1, eBin - sBin).toFloat()
            val avgE = sumE / cnt
            val eSafe = max(avgE, 0.01f)
            val avgMid = sumMid / cnt
            val avgSide = sumSide / cnt
            val avgVoc = sumVoc / cnt
            val midDom = avgMid / max(avgMid + avgSide, 0.01f)
            val vocCenterPurity = if (smVocSide != null) {
                val avgVocS = sumVocSide / cnt
                avgVoc / max(avgVoc + avgVocS, 0.01f)
            } else {
                midDom
            }
            var domSecIdx = 0
            for (idx in secVotes.indices) {
                if (secVotes[idx] > secVotes[domSecIdx]) domSecIdx = idx
            }
            return PhraseDescriptor(
                avgEnergy = avgE,
                avgNormEnergy = sumNE / cnt,
                subRatio = (sumSub / cnt) / eSafe,
                vocalRatio = avgVoc / eSafe,
                highRatio = (sumHigh / cnt) / eSafe,
                midDominance = midDom,
                vocalCenterPurity = vocCenterPurity,
                hasExactVocalSide = smVocSide != null,
                kickRate = sumKick / cnt,
                vocalOnsetRate = sumOnset / cnt,
                vocalSustain = sumSust / cnt,
                dominantSection = FszSectionKind.entries[domSecIdx],
            )
        }

        fun isHighFrissonSection(kind: FszSectionKind): Boolean = when (kind) {
            FszSectionKind.CHORUS_PEAK,
            FszSectionKind.BRIDGE_BREAKDOWN,
            FszSectionKind.INSTRUMENTAL_SOLO,
            FszSectionKind.PRE_CHORUS_BUILD,
            FszSectionKind.OUTRO -> true
            else -> false
        }

        // Scans forward for a genuine structural turning point (section change OR sharp spectral arrangement shift!)
        // so cues land DEAD ON Beat 1!
        fun findNextFrissonBoundarySec(fromSec: Float, minAheadSec: Float, maxAheadSec: Float): Float {
            val startBin = ((fromSec + minAheadSec) / binDur).toInt().coerceIn(1, n - 3)
            val endBin = ((fromSec + maxAheadSec) / binDur).toInt().coerceIn(startBin, n - 3)
            for (b in startBin until endBin) {
                val sec = sections[b]
                if (sec != sections[b - 1] && isHighFrissonSection(sec)) {
                    if (sections[b + 1] == sec && sections[b + 2] == sec) {
                        return b * binDur
                    }
                }
            }
            // Secondary pass: catch crisp arrangement texture shifts (e.g. strings/band entry at constant loudness).
            var bestNovBin = -1
            var bestNov = 0.26f
            for (b in startBin until endBin) {
                val nv = spectralNovelty[b]
                if (nv >= bestNov && nv >= spectralNovelty[b - 1] && nv >= spectralNovelty[b + 1]) {
                    bestNov = nv
                    bestNovBin = b
                }
            }
            return if (bestNovBin > 0) bestNovBin * binDur else -1f
        }

        // True section-aware end clamping: scans early (from 5.0..6.0s!) so short Choruses/Bridges
        // NEVER overflow awkwardly into a quiet Verse, while full phrases ride cleanly to maxDur!
        fun alignCueEndToSection(startSec: Float, targetSection: FszSectionKind, minExitScanDur: Float, maxDur: Float): Float {
            val scanStartBin = ((startSec + minExitScanDur) / binDur).toInt().coerceIn(1, n - 2)
            val maxBin = ((startSec + maxDur) / binDur).toInt().coerceIn(scanStartBin, n - 1)
            for (b in scanStartBin until maxBin) {
                val cur = sections[b]
                if (cur != targetSection && sections[b + 1] != targetSection) {
                    return b * binDur
                }
            }
            return startSec + maxDur
        }

        fun upcomingDropWithin(fromSec: Float, maxAheadSec: Float): Float {
            for (d in dropTimesSec) {
                val delta = d - fromSec
                if (delta in 0.2f..maxAheadSec) return d
            }
            return -1f
        }

        fun hasUpcomingChorusClimax(fromSec: Float, windowStartSec: Float, windowEndSec: Float): Boolean {
            val sBin = ((fromSec + windowStartSec) / binDur).toInt().coerceIn(0, n)
            val eBin = ((fromSec + windowEndSec) / binDur).toInt().coerceIn(sBin, n)
            var peakBins = 0
            for (k in sBin until eBin) {
                if (sections[k] == FszSectionKind.CHORUS_PEAK) peakBins++
            }
            return peakBins >= max(2, (eBin - sBin) / 2)
        }

        fun addCue(endSecRaw: Float, scene: FszScene, section: FszSectionKind, isDropImpact: Boolean = false, isPreDropSetup: Boolean = false) {
            val endSec = endSecRaw.coerceIn(cursorSec + binDur, totalDur)
            val dur = endSec - cursorSec
            if (dur <= 0.05f) return

            if (cues.isNotEmpty() && cues.last().scene == scene && !isDropImpact && !cues.last().isDropImpact) {
                val prev = cues.removeAt(cues.lastIndex)
                cues.add(prev.copy(endSec = endSec, isPreDropSetup = prev.isPreDropSetup || isPreDropSetup))
            } else {
                cues.add(
                    FszCueSegment(
                        startSec = cursorSec,
                        endSec = endSec,
                        scene = scene,
                        section = section,
                        isDropImpact = isDropImpact,
                        isPreDropSetup = isPreDropSetup,
                    ),
                )
            }
            if (scene == FszScene.CORE_6D) {
                consecutiveCoreSec += dur
            } else {
                consecutiveCoreSec = 0f
                lastUsedAtSec[scene] = endSec
                useCount[scene] = (useCount[scene] ?: 0) + 1
            }
            prevScene = scene
            cursorSec = endSec
        }

        // Opening Intro Anchor: let the song establish its mood cleanly in CORE_6D for 8.0s
        // (snapping naturally if an early Drop arrives sooner).
        val firstDrop = upcomingDropWithin(0f, 14f)
        val openingCoreEnd = if (firstDrop > 0f && firstDrop < 10.0f) {
            max(3.0f, firstDrop - PRE_DROP_RELEASE_LEAD_SEC)
        } else {
            min(totalDur, 8.0f)
        }
        val introDesc = phraseStats(0f, openingCoreEnd)
        addCue(openingCoreEnd, FszScene.CORE_6D, introDesc.dominantSection)

        // Frisson-Synchronized Choreography Loop:
        // Respects human biological goosebump bloom (8.5..13.5s) & subsidence refractory (10..20s),
        // snapping signature moments directly onto real musical section transitions!
        while (cursorSec < totalDur - 0.5f) {
            val remainingSec = totalDur - cursorSec
            if (remainingSec < 4.0f) {
                val tailDesc = phraseStats(cursorSec, totalDur)
                addCue(totalDur, prevScene, tailDesc.dominantSection)
                break
            }

            // 1. 11-Second Structural Drop Lookahead!
            val nextDropSec = upcomingDropWithin(cursorSec, 11.0f)
            if (nextDropSec > 0f) {
                val releaseAtSec = max(cursorSec, nextDropSec - PRE_DROP_RELEASE_LEAD_SEC)
                val distToRelease = releaseAtSec - cursorSec

                // Case 1A: RIGHT AT the Drop -> let Beat 1 explode & breathe 4 bars (6.0..8.0s) in pure punchy CORE_6D!
                if (distToRelease <= 1.2f) {
                    val dropHold = if (hasBpmGrid) fourBarSec.coerceIn(5.5f, 8.0f) else 6.0f
                    val impactEnd = min(totalDur, nextDropSec + dropHold)
                    addCue(impactEnd, FszScene.CORE_6D, FszSectionKind.DROP_IMPACT, isDropImpact = true)
                    continue
                }

                // Case 1B: 2.5s..8.5s BEFORE Drop -> Classic DJ Pre-Drop Tension Setup!
                if (distToRelease in 2.5f..8.5f && prevScene != FszScene.UNDERWATER_DIVE && prevScene != FszScene.ABYSS_VACUUM) {
                    val preDesc = phraseStats(cursorSec, releaseAtSec)
                    val preScene = if (preDesc.subRatio >= 0.22f || archetype == FszTrackArchetype.EDM_BASS_DROP) {
                        FszScene.UNDERWATER_DIVE
                    } else {
                        FszScene.ABYSS_VACUUM
                    }
                    addCue(releaseAtSec, preScene, FszSectionKind.PRE_CHORUS_BUILD, isPreDropSetup = true)
                    continue
                }
            }

            val lookSpan = min(8.0f, remainingSec)
            val desc = phraseStats(cursorSec, cursorSec + lookSpan)

            // Silence / very quiet gap -> rest cleanly in CORE_6D.
            if (desc.avgEnergy < SILENCE_FLOOR * 1.15f) {
                addCue(cursorSec + min(5.0f, remainingSec), FszScene.CORE_6D, desc.dominantSection)
                continue
            }

            // 2. Biological Frisson Refractory Period:
            //    After any signature effect ends, let the listener's goosebumps subside naturally in CORE_6D
            //    for 9..18s (snapping neatly to the next high-frisson section change so we land ON Beat 1!).
            val immediateDramaticContrast =
                (desc.dominantSection == FszSectionKind.BRIDGE_BREAKDOWN && prevScene != FszScene.ABYSS_VACUUM && prevScene != FszScene.UNDERWATER_DIVE) ||
                    (desc.dominantSection == FszSectionKind.CHORUS_PEAK && (prevScene == FszScene.UNDERWATER_DIVE || prevScene == FszScene.WHISPER_RUSH))
            val needBreather = prevScene != FszScene.CORE_6D && !immediateDramaticContrast
            if (needBreather) {
                val defaultRefractory = when (archetype) {
                    FszTrackArchetype.CONTINUOUS_VOCAL_BALLAD -> 12.5f
                    FszTrackArchetype.EDM_BASS_DROP -> 8.5f
                    FszTrackArchetype.FULL_BAND_POP_ROCK -> 11.5f
                    FszTrackArchetype.RAP_HIPHOP -> 11.5f
                    FszTrackArchetype.INSTRUMENTAL_AMBIENT -> 12.0f
                }
                val baseRefractory = if (hasBpmGrid) {
                    // Align biological refractory rest cleanly to 4-bar (ballad/slow) or 6-8 bar (fast EDM) musical grid!
                    val barsTarget = if (fourBarSec < 9.5f && archetype != FszTrackArchetype.EDM_BASS_DROP) {
                        fourBarSec * 1.5f
                    } else {
                        fourBarSec
                    }
                    barsTarget.coerceIn(8.0f, 14.5f)
                } else {
                    defaultRefractory
                }
                var breatherDur = baseRefractory

                // Snap the end of our refractory rest directly onto an upcoming high-frisson turning point
                // (allows snapping as early as baseRefractory - 4.0s so Beat 1 of a Chorus/Solo/Bridge is NEVER missed!).
                val snapSec = findNextFrissonBoundarySec(cursorSec, max(7.0f, baseRefractory - 4.0f), baseRefractory + 6.5f)
                if (snapSec > cursorSec + 6.5f) {
                    breatherDur = snapSec - cursorSec
                }

                // Never overshoot an upcoming Pre-Drop tension window!
                if (nextDropSec > 0f) {
                    val preDropTarget = (nextDropSec - PRE_DROP_RELEASE_LEAD_SEC - 6.0f).coerceAtLeast(cursorSec + 3.0f)
                    val maxBeforeDrop = (nextDropSec - PRE_DROP_RELEASE_LEAD_SEC) - cursorSec
                    if (preDropTarget - cursorSec in 3.0f..breatherDur) {
                        breatherDur = preDropTarget - cursorSec
                    } else if (maxBeforeDrop in 2.5f..breatherDur) {
                        breatherDur = maxBeforeDrop
                    }
                }
                addCue(cursorSec + min(breatherDur, remainingSec), FszScene.CORE_6D, desc.dominantSection)
                continue
            }

            // 3. Exact Section-Boundary Wait (when already resting in CORE_6D):
            //    If a major high-frisson boundary (Chorus Peak, Bridge Breakdown, Guitar Solo, Pre-Chorus)
            //    begins in 1.5..6.5s AND we're not already on a fresh turning point, HOLD CORE_6D right up
            //    to that exact half-second so the effect hits with jaw-dropping "how did it know?!" timing!
            val curBin = (cursorSec / binDur).toInt().coerceIn(0, n - 1)
            val isOnBoundary = curBin > 0 && (
                sections[curBin] != sections[curBin - 1] ||
                    (curBin > 1 && sections[curBin] != sections[curBin - 2])
                )
            if (!isOnBoundary && !isHighFrissonSection(desc.dominantSection) && consecutiveCoreSec < 26.0f) {
                val upcomingBoundary = findNextFrissonBoundarySec(cursorSec, 1.5f, 6.5f)
                if (upcomingBoundary > cursorSec + 1.0f) {
                    val waitDur = min(upcomingBoundary - cursorSec, remainingSec)
                    addCue(cursorSec + waitDur, FszScene.CORE_6D, desc.dominantSection)
                    continue
                }
            }

            // 4. Score Candidate Signature Scenes with Rebalanced High-Conviction Scales + Spectral Novelty!
            val prevNormE = if (curBin >= 4) rangeMean(normE, max(0, curBin - 8), curBin) else desc.avgNormEnergy
            val energyDelta = desc.avgNormEnergy - prevNormE
            val localNovelty = rangeMean(spectralNovelty, max(0, curBin - 1), min(n, curBin + 3))
            val isFinalClimax = (cursorSec >= totalDur * 0.62f) &&
                desc.dominantSection == FszSectionKind.CHORUS_PEAK &&
                desc.avgNormEnergy >= 0.66f

            val isRapPhrase = (archetype == FszTrackArchetype.RAP_HIPHOP) ||
                desc.vocalOnsetRate >= 3.05f ||
                desc.vocalSustain < 0.43f
            val isHeavySubPhrase = desc.subRatio > 0.56f && desc.avgNormEnergy > 0.72f
            val hasVocal = desc.vocalRatio >= 0.18f && archetype != FszTrackArchetype.INSTRUMENTAL_AMBIENT
            val chorusSoon = desc.dominantSection != FszSectionKind.CHORUS_PEAK &&
                hasUpcomingChorusClimax(cursorSec, 2.5f, 10.0f)

            val denseGuitarWall = desc.hasExactVocalSide && desc.vocalCenterPurity < 0.54f

            val scores = HashMap<FszScene, Float>(8)

            // (a) HOLLOW_TWIN ("Hát bè" v3): Soaring, center-pure lyrical peaks & final choruses!
            if (!isRapPhrase && !isHeavySubPhrase && !denseGuitarWall && hasVocal && desc.vocalSustain >= 0.50f) {
                var s = 0.22f
                if (desc.dominantSection == FszSectionKind.CHORUS_PEAK) s += 0.56f
                if (isFinalClimax) s += 0.24f
                if (energyDelta >= 0.14f) s += 0.18f
                if (localNovelty >= 0.16f) s += 0.10f
                if (desc.avgNormEnergy >= 0.58f) s += 0.16f
                if (desc.vocalCenterPurity >= 0.60f) s += 0.14f
                if (archetype == FszTrackArchetype.CONTINUOUS_VOCAL_BALLAD) s += 0.12f
                if (chorusSoon) s -= 0.50f
                scores[FszScene.HOLLOW_TWIN] = s
            }

            // (b) WHISPER_RUSH ("Sát tai"): Intimate close-mic vocal verses & tender outros!
            if (!isHeavySubPhrase && hasVocal && desc.kickRate < 1.75f && desc.avgNormEnergy <= 0.60f) {
                var s = 0.26f
                if (desc.dominantSection == FszSectionKind.VERSE_INTIMATE) s += 0.52f
                if (desc.dominantSection == FszSectionKind.OUTRO) s += 0.48f
                if (desc.avgNormEnergy < 0.46f) s += 0.24f
                if (energyDelta <= -0.10f) s += 0.18f
                if (desc.midDominance >= 0.54f) s += 0.14f
                if (archetype == FszTrackArchetype.CONTINUOUS_VOCAL_BALLAD) s += 0.10f
                scores[FszScene.WHISPER_RUSH] = s
            }

            // (c) BAND_SURROUND ("Ngồi giữa ban nhạc"): Vocal anchored front-center while wide band orbits 360°!
            if (!isHeavySubPhrase && hasVocal && desc.avgNormEnergy >= 0.34f) {
                var s = 0.28f
                if (desc.dominantSection == FszSectionKind.VERSE_GROOVE) s += 0.44f
                if (desc.dominantSection == FszSectionKind.CHORUS_PEAK) s += 0.40f
                if (denseGuitarWall) s += 0.38f
                if (desc.midDominance in 0.36f..0.70f) s += 0.24f
                if (localNovelty >= 0.16f) s += 0.10f
                if (archetype == FszTrackArchetype.FULL_BAND_POP_ROCK) s += 0.16f
                if (archetype == FszTrackArchetype.CONTINUOUS_VOCAL_BALLAD && desc.midDominance < 0.68f) s += 0.14f
                scores[FszScene.BAND_SURROUND] = s
            }

            // (d) BEAT_GRAVITY ("Nhịp đập theo bass"): Festival post-drop & driving kick grooves!
            val hasRealBeat = (desc.kickRate >= 1.15f) ||
                (archetype == FszTrackArchetype.EDM_BASS_DROP && desc.subRatio >= 0.24f && desc.avgNormEnergy >= 0.55f) ||
                (archetype == FszTrackArchetype.RAP_HIPHOP && desc.subRatio >= 0.24f && desc.kickRate >= 0.85f)
            if (hasRealBeat && desc.avgNormEnergy >= 0.48f) {
                var s = 0.28f
                if (desc.kickRate >= 1.45f) s += 0.42f
                if (desc.dominantSection == FszSectionKind.CHORUS_PEAK) s += 0.28f
                if (archetype == FszTrackArchetype.EDM_BASS_DROP) s += 0.30f
                if (archetype == FszTrackArchetype.RAP_HIPHOP) s += 0.28f
                scores[FszScene.BEAT_GRAVITY] = s
            }

            // (e) STUDIO_MONITORS ("Loa phòng thu trước mặt"): Instrumental solos & wide acoustic interludes!
            if (!isHeavySubPhrase && desc.kickRate < 2.2f) {
                var s = 0.24f
                if (desc.dominantSection == FszSectionKind.INSTRUMENTAL_SOLO) s += 0.78f
                if (isOnBoundary && desc.dominantSection == FszSectionKind.INSTRUMENTAL_SOLO) s += 0.18f
                if (desc.midDominance < 0.56f) s += 0.26f
                if (desc.vocalRatio < 0.24f) s += 0.24f
                if (localNovelty >= 0.16f) s += 0.12f
                if (archetype == FszTrackArchetype.INSTRUMENTAL_AMBIENT) s += 0.28f
                if (archetype == FszTrackArchetype.CONTINUOUS_VOCAL_BALLAD && desc.midDominance < 0.66f && desc.avgNormEnergy in 0.35f..0.70f) {
                    s += 0.32f
                }
                scores[FszScene.STUDIO_MONITORS] = s
            }

            // (f) UNDERWATER_DIVE ("Dưới nước"): Submerged pre-chorus tension & mellow bassy bridges!
            if (!isHeavySubPhrase && desc.avgNormEnergy <= 0.72f) {
                var s = 0.24f
                if (desc.dominantSection == FszSectionKind.PRE_CHORUS_BUILD) s += 0.58f
                if (desc.dominantSection == FszSectionKind.BRIDGE_BREAKDOWN) s += 0.50f
                if (desc.subRatio >= 0.20f) s += 0.22f
                if (desc.highRatio < 0.22f) s += 0.20f
                if (localNovelty >= 0.16f) s += 0.12f
                if (archetype == FszTrackArchetype.INSTRUMENTAL_AMBIENT) s += 0.16f
                scores[FszScene.UNDERWATER_DIVE] = s
            }

            // (g) ABYSS_VACUUM ("Hố đen hút xa"): Dramatic sudden contrast drop into quiet bridges & fading outros!
            //     Strictly gated to real contrast/quiet/breakdown moments (NEVER swallows a normal steady singing Verse!).
            val isAbyssMoment = desc.dominantSection == FszSectionKind.BRIDGE_BREAKDOWN ||
                desc.dominantSection == FszSectionKind.OUTRO ||
                desc.dominantSection == FszSectionKind.PRE_CHORUS_BUILD ||
                (desc.avgNormEnergy < 0.28f && desc.vocalRatio < 0.24f) ||
                (energyDelta <= -0.18f && desc.vocalRatio < 0.34f)
            if (isAbyssMoment && !isHeavySubPhrase && desc.kickRate < 1.25f && desc.avgNormEnergy <= 0.52f) {
                var s = 0.24f
                if (desc.dominantSection == FszSectionKind.BRIDGE_BREAKDOWN) s += 0.62f
                if (energyDelta <= -0.14f) s += 0.26f
                if (desc.dominantSection == FszSectionKind.OUTRO) s += 0.52f
                if (desc.avgNormEnergy < 0.38f) s += 0.26f
                if (desc.subRatio < 0.26f) s += 0.14f
                scores[FszScene.ABYSS_VACUUM] = s
            }

            // Rebalanced High-Conviction Selection (calibrated 1:1 with scene scales -> zero starvation!):
            val convictionThreshold = if (consecutiveCoreSec >= 22.0f) 0.56f else 0.70f
            var bestScene = FszScene.CORE_6D
            var bestScore = convictionThreshold

            for ((scene, rawScore) in scores) {
                val sinceLast = cursorSec - (lastUsedAtSec[scene] ?: -999f)
                val count = useCount[scene] ?: 0
                val recencyFactor = when {
                    sinceLast < 24.0f -> 0.12f // Never spam the same trick back-to-back!
                    sinceLast < 38.0f -> 0.64f // High-conviction Chorus/Bridge can return after ~38s!
                    sinceLast < 56.0f -> 0.88f
                    else -> 1.0f
                }
                val freshnessBonus = when (count) {
                    0 -> 0.08f
                    1 -> 0.02f
                    2 -> -0.05f
                    else -> -0.10f
                }
                val finalScore = rawScore * recencyFactor + freshnessBonus
                if (finalScore > bestScore) {
                    bestScore = finalScore
                    bestScene = scene
                }
            }

            if (bestScene == FszScene.CORE_6D) {
                val nextSnap = findNextFrissonBoundarySec(cursorSec, 2.0f, 8.0f)
                var restDur = if (nextSnap > cursorSec + 1.5f) {
                    nextSnap - cursorSec
                } else {
                    4.5f
                }
                if (nextDropSec > 0f) {
                    val preSetupStart = (nextDropSec - PRE_DROP_RELEASE_LEAD_SEC - 6.0f) - cursorSec
                    if (preSetupStart in 2.0f..restDur) {
                        restDur = preSetupStart
                    }
                }
                addCue(cursorSec + min(restDur, remainingSec), FszScene.CORE_6D, desc.dominantSection)
                continue
            }

            // Early section-exit scan (minExitScanDur = 5.0..6.0s) guarantees short Choruses/Bridges NEVER
            // spill into calm Verses, while BPM-aligned maxDur holds full 4-bar / 8-bar musical phrases!
            val bpmMaxSpan = if (hasBpmGrid) {
                (if (fourBarSec < 9.0f) fourBarSec * 1.5f else fourBarSec).coerceIn(9.0f, 14.0f)
            } else {
                13.0f
            }
            val (minExitScanDur, maxCueDur) = when (bestScene) {
                FszScene.HOLLOW_TWIN -> if (desc.dominantSection == FszSectionKind.CHORUS_PEAK) 5.5f to min(14.0f, bpmMaxSpan + 0.5f) else 5.5f to min(12.0f, bpmMaxSpan)
                FszScene.BAND_SURROUND -> 5.5f to min(13.0f, bpmMaxSpan)
                FszScene.BEAT_GRAVITY -> 6.0f to min(13.5f, bpmMaxSpan)
                FszScene.STUDIO_MONITORS -> 5.5f to min(13.5f, bpmMaxSpan)
                FszScene.WHISPER_RUSH -> 5.5f to min(11.5f, bpmMaxSpan)
                FszScene.UNDERWATER_DIVE -> 4.5f to min(10.0f, bpmMaxSpan)
                FszScene.ABYSS_VACUUM -> 5.0f to min(10.5f, bpmMaxSpan)
                FszScene.CORE_6D -> 4.5f to 6.0f
            }
            var cueDur = alignCueEndToSection(cursorSec, desc.dominantSection, minExitScanDur, maxCueDur) - cursorSec

            // Trim cleanly right onto Beat 1 of an upcoming Chorus Peak so Pre-Chorus tension
            // (Underwater / Abyss / Whisper) NEVER bleeds awkwardly past the Chorus explosion!
            if (desc.dominantSection != FszSectionKind.CHORUS_PEAK && bestScene != FszScene.HOLLOW_TWIN) {
                val nextChorusBinStart = ((cursorSec + 2.0f) / binDur).toInt().coerceIn(1, n - 2)
                val nextChorusBinEnd = ((cursorSec + cueDur) / binDur).toInt().coerceIn(nextChorusBinStart, n - 2)
                for (b in nextChorusBinStart until nextChorusBinEnd) {
                    if (sections[b] == FszSectionKind.CHORUS_PEAK &&
                        sections[b - 1] != FszSectionKind.CHORUS_PEAK &&
                        sections[b + 1] == FszSectionKind.CHORUS_PEAK
                    ) {
                        val availToChorus = (b * binDur) - cursorSec
                        if (availToChorus >= 2.5f) {
                            cueDur = availToChorus
                        }
                        break
                    }
                }
            }

            // Trim cleanly if an upcoming Drop falls inside this cue!
            if (nextDropSec > 0f && bestScene != FszScene.BEAT_GRAVITY) {
                val releaseAt = nextDropSec - PRE_DROP_RELEASE_LEAD_SEC
                val avail = releaseAt - cursorSec
                if (avail in 3.0f..cueDur) {
                    cueDur = avail
                }
            }
            cueDur = min(cueDur, remainingSec)

            addCue(cursorSec + cueDur, bestScene, desc.dominantSection)
        }

        return FszSongStoryboard(
            trackId = trackId,
            totalDurationSec = totalDur,
            archetype = archetype,
            cues = cues,
            dropTimesSec = dropTimesSec,
            energyP15 = eP15,
            energyP50 = eP50,
            energyP90 = eP90,
            vocalCoverage = vocalCoverage,
            dynamicRangeDb = dynamicRangeDb,
        )
    }

    private data class PhraseDescriptor(
        val avgEnergy: Float,
        val avgNormEnergy: Float,
        val subRatio: Float,
        val vocalRatio: Float,
        val highRatio: Float,
        val midDominance: Float,
        val vocalCenterPurity: Float,
        val hasExactVocalSide: Boolean,
        val kickRate: Float,
        val vocalOnsetRate: Float,
        val vocalSustain: Float,
        val dominantSection: FszSectionKind,
    )

    private fun percentile(sorted: FloatArray, p: Float): Float {
        if (sorted.isEmpty()) return 0f
        val idx = ((sorted.size - 1) * p.coerceIn(0f, 1f)).toInt().coerceIn(0, sorted.lastIndex)
        return sorted[idx]
    }

    private fun rangeMean(arr: FloatArray, start: Int, endExclusive: Int): Float {
        val s = start.coerceIn(0, arr.size)
        val e = endExclusive.coerceIn(s, arr.size)
        if (e <= s) return 0f
        var acc = 0f
        for (i in s until e) acc += arr[i]
        return acc / (e - s).toFloat()
    }

    private fun smoothBox(src: FloatArray, radius: Int): FloatArray {
        val n = src.size
        val out = FloatArray(n)
        for (i in 0 until n) {
            val lo = max(0, i - radius)
            val hi = min(n - 1, i + radius)
            var sum = 0f
            for (k in lo..hi) sum += src[k]
            out[i] = sum / (hi - lo + 1).toFloat()
        }
        return out
    }
}
