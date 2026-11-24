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
    INSTRUMENTAL_AMBIENT("instrumental"),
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
    OUTRO("outro"),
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
    private const val PRE_DROP_RELEASE_LEAD_SEC = 0.5f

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

        // Song-internal normalized energy in [0..1] (even a 3 dB flat-mastered ballad spans 0..1 cleanly!).
        val normE = FloatArray(n) { i ->
            ((smEnergy[i] - eP15) / eSpan).coerceIn(0f, 1.25f)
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

            val isDrop = nextE >= eP50 * 0.96f &&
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

            // Look ahead 4..8s to detect rising Pre-Chorus / Build-up!
            val futureStart = min(n - 1, b + (3.0f / binDur).toInt())
            val futureEnd = min(n, b + (8.0f / binDur).toInt())
            val futureNormE = if (futureEnd > futureStart) rangeMean(normE, futureStart, futureEnd) else nE

            sections[b] = when {
                nearPostDrop -> FszSectionKind.DROP_IMPACT
                b < introLimitBin && nE < 0.72f -> FszSectionKind.INTRO
                b >= outroStartBin && nE < 0.58f -> FszSectionKind.OUTRO
                nearPreDrop -> FszSectionKind.PRE_CHORUS_BUILD
                nE >= 0.68f || (e >= eP75 * 1.02f && (vocR >= 0.20f || kick >= 1.15f)) -> FszSectionKind.CHORUS_PEAK
                futureNormE >= nE + 0.26f && futureNormE >= 0.66f && nE < 0.65f -> FszSectionKind.PRE_CHORUS_BUILD
                b > introLimitBin && b < outroStartBin && nE < 0.34f -> FszSectionKind.BRIDGE_BREAKDOWN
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
            var sumE = 0f; var sumNE = 0f; var sumSub = 0f; var sumVoc = 0f; var sumHigh = 0f
            var sumMid = 0f; var sumSide = 0f; var sumKick = 0f; var sumOnset = 0f; var sumSust = 0f
            val secVotes = IntArray(FszSectionKind.entries.size)
            for (k in sBin until eBin) {
                sumE += smEnergy[k]
                sumNE += normE[k]
                sumSub += smSub[k]
                sumVoc += smVoc[k]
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
            var domSecIdx = 0
            for (idx in secVotes.indices) {
                if (secVotes[idx] > secVotes[domSecIdx]) domSecIdx = idx
            }
            return PhraseDescriptor(
                avgEnergy = avgE,
                avgNormEnergy = sumNE / cnt,
                subRatio = (sumSub / cnt) / eSafe,
                vocalRatio = (sumVoc / cnt) / eSafe,
                highRatio = (sumHigh / cnt) / eSafe,
                midDominance = avgMid / max(avgMid + avgSide, 0.01f),
                kickRate = sumKick / cnt,
                vocalOnsetRate = sumOnset / cnt,
                vocalSustain = sumSust / cnt,
                dominantSection = FszSectionKind.entries[domSecIdx],
            )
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

        // Opening Intro Anchor: always ground the listener cleanly in CORE_6D for the first 4.0–5.0s
        // (unless a very early Drop happens sooner!).
        val firstDrop = upcomingDropWithin(0f, 12f)
        val openingCoreEnd = if (firstDrop > 0f && firstDrop < 6.0f) {
            max(2.0f, firstDrop - PRE_DROP_RELEASE_LEAD_SEC)
        } else {
            min(totalDur, 4.5f)
        }
        val introDesc = phraseStats(0f, openingCoreEnd)
        addCue(openingCoreEnd, FszScene.CORE_6D, introDesc.dominantSection)

        // Main Producer Choreography Loop across the rest of the song!
        while (cursorSec < totalDur - 0.5f) {
            val remainingSec = totalDur - cursorSec
            if (remainingSec < 3.5f) {
                val tailDesc = phraseStats(cursorSec, totalDur)
                addCue(totalDur, prevScene, tailDesc.dominantSection)
                break
            }

            // 1. 10-Second Lookahead: Check if a Structural Drop is right around the corner!
            val nextDropSec = upcomingDropWithin(cursorSec, 11.0f)
            if (nextDropSec > 0f) {
                val releaseAtSec = max(cursorSec, nextDropSec - PRE_DROP_RELEASE_LEAD_SEC)
                val distToRelease = releaseAtSec - cursorSec

                // Case 1A: We are RIGHT AT the Drop! Unleash pure CORE_6D Drop Impact punch!
                if (distToRelease <= 1.2f) {
                    val impactEnd = min(totalDur, nextDropSec + 3.2f)
                    addCue(impactEnd, FszScene.CORE_6D, FszSectionKind.DROP_IMPACT, isDropImpact = true)
                    continue
                }

                // Case 1B: 2.5s..9.0s BEFORE the Drop -> Classic DJ Pre-Drop Tension Setup!
                // Submerge into UNDERWATER_DIVE (warm bassy build) or ABYSS_VACUUM (airy build),
                // releasing cleanly at `nextDropSec - 0.5s` so Beat 1 explodes wide open!
                if (distToRelease in 2.5f..9.0f && prevScene != FszScene.UNDERWATER_DIVE && prevScene != FszScene.ABYSS_VACUUM) {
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

            // 2. If we JUST finished a signature effect, insert a crisp CORE_6D breather (4.0..5.5s)
            //    UNLESS we are transitioning straight into a huge Chorus peak or quiet Breakdown!
            val lookSpan = min(7.0f, remainingSec)
            val desc = phraseStats(cursorSec, cursorSec + lookSpan)

            // Silence / very quiet gap -> rest cleanly in CORE_6D.
            if (desc.avgEnergy < SILENCE_FLOOR * 1.15f) {
                addCue(cursorSec + min(4.0f, remainingSec), FszScene.CORE_6D, desc.dominantSection)
                continue
            }

            val needBreather = prevScene != FszScene.CORE_6D &&
                desc.dominantSection != FszSectionKind.BRIDGE_BREAKDOWN &&
                !(desc.dominantSection == FszSectionKind.CHORUS_PEAK && prevScene == FszScene.WHISPER_RUSH)
            if (needBreather) {
                var breatherDur = when (archetype) {
                    FszTrackArchetype.CONTINUOUS_VOCAL_BALLAD -> 5.0f
                    FszTrackArchetype.EDM_BASS_DROP -> 4.2f
                    else -> 5.0f
                }
                // Don't overshoot an upcoming Drop!
                if (nextDropSec > 0f) {
                    val maxBeforePreDrop = (nextDropSec - PRE_DROP_RELEASE_LEAD_SEC) - cursorSec
                    if (maxBeforePreDrop in 2.5f..breatherDur) {
                        breatherDur = maxBeforePreDrop
                    }
                }
                addCue(cursorSec + min(breatherDur, remainingSec), FszScene.CORE_6D, desc.dominantSection)
                continue
            }

            // 3. Choose the BEST Signature Effect for this exact musical phrase (with 10s Lookahead!)
            val isRapPhrase = (archetype == FszTrackArchetype.RAP_HIPHOP) ||
                desc.vocalOnsetRate >= 3.05f ||
                desc.vocalSustain < 0.43f
            val isHeavySubPhrase = desc.subRatio > 0.56f && desc.avgNormEnergy > 0.72f
            val hasVocal = desc.vocalRatio >= 0.18f && archetype != FszTrackArchetype.INSTRUMENTAL_AMBIENT
            val chorusSoon = desc.dominantSection != FszSectionKind.CHORUS_PEAK &&
                hasUpcomingChorusClimax(cursorSec, 3.0f, 10.0f)

            val scores = HashMap<FszScene, Float>(8)

            // (a) HOLLOW_TWIN ("Hát bè"): Crown jewel for sustained lyrical choruses & emotional peaks!
            //     STRICTLY VETOED on rap/staccato, instrumentals, or heavy-sub EDM drops!
            if (!isRapPhrase && !isHeavySubPhrase && hasVocal && desc.vocalSustain >= 0.48f) {
                var s = 0.25f
                if (desc.dominantSection == FszSectionKind.CHORUS_PEAK) s += 0.65f
                if (desc.avgNormEnergy >= 0.58f) s += 0.25f
                if (desc.midDominance >= 0.56f) s += 0.20f
                if (archetype == FszTrackArchetype.CONTINUOUS_VOCAL_BALLAD) s += 0.18f
                // 10s Lookahead Reservation: if the REAL Chorus hits in 3..10s, save Hát bè for the Chorus!
                if (chorusSoon) s -= 0.45f
                scores[FszScene.HOLLOW_TWIN] = s
            }

            // (b) WHISPER_RUSH ("Sát tai"): Intimate, breathy close-mic vocal verse / soft bridge / tender outro!
            if (!isHeavySubPhrase && hasVocal && desc.kickRate < 1.80f && desc.avgNormEnergy <= 0.68f) {
                var s = 0.28f
                if (desc.dominantSection == FszSectionKind.VERSE_INTIMATE) s += 0.55f
                if (desc.dominantSection == FszSectionKind.OUTRO) s += 0.35f
                if (desc.avgNormEnergy < 0.46f) s += 0.25f
                if (desc.midDominance >= 0.55f) s += 0.15f
                if (archetype == FszTrackArchetype.CONTINUOUS_VOCAL_BALLAD) s += 0.14f
                scores[FszScene.WHISPER_RUSH] = s
            }

            // (c) BAND_SURROUND ("Ngồi giữa ban nhạc"): Vocal anchored front-center while stereo band orbits 360°!
            //     Works brilliantly on Verse 2, Chorus grooves, Pop/Rock, AND stereo-backed Ballads!
            if (!isHeavySubPhrase && hasVocal && desc.avgNormEnergy >= 0.28f) {
                var s = 0.26f
                if (desc.dominantSection == FszSectionKind.VERSE_GROOVE) s += 0.42f
                if (desc.dominantSection == FszSectionKind.CHORUS_PEAK) s += 0.32f
                if (desc.midDominance in 0.36f..0.70f) s += 0.26f
                if (archetype == FszTrackArchetype.FULL_BAND_POP_ROCK) s += 0.18f
                if (archetype == FszTrackArchetype.CONTINUOUS_VOCAL_BALLAD) s += 0.14f
                scores[FszScene.BAND_SURROUND] = s
            }

            // (d) BEAT_GRAVITY ("Nhịp đập theo bass"): Festival bass-driven kick grooves & drops!
            //     Never forced onto drumless acoustic ballads!
            val hasRealBeat = (desc.kickRate >= 1.15f) ||
                (archetype == FszTrackArchetype.EDM_BASS_DROP && desc.subRatio >= 0.24f && desc.avgNormEnergy >= 0.55f) ||
                (archetype == FszTrackArchetype.RAP_HIPHOP && desc.subRatio >= 0.24f && desc.kickRate >= 0.85f)
            if (hasRealBeat && desc.avgNormEnergy >= 0.45f) {
                var s = 0.32f
                if (desc.kickRate >= 1.45f) s += 0.38f
                if (desc.dominantSection == FszSectionKind.CHORUS_PEAK) s += 0.28f
                if (archetype == FszTrackArchetype.EDM_BASS_DROP) s += 0.32f
                if (archetype == FszTrackArchetype.RAP_HIPHOP) s += 0.26f
                scores[FszScene.BEAT_GRAVITY] = s
            }

            // (e) STUDIO_MONITORS ("Loa phòng thu trước mặt"): Instrumental solos, wide stereo beds, acoustic interludes!
            if (!isHeavySubPhrase && desc.kickRate < 2.2f) {
                var s = 0.18f
                if (desc.dominantSection == FszSectionKind.INSTRUMENTAL_SOLO) s += 0.72f
                if (desc.dominantSection == FszSectionKind.INTRO && cursorSec >= 4.0f) s += 0.35f
                if (desc.midDominance < 0.56f) s += 0.28f
                if (desc.vocalRatio < 0.24f) s += 0.24f
                if (archetype == FszTrackArchetype.INSTRUMENTAL_AMBIENT) s += 0.30f
                // Even in wide-accompaniment vocal ballads, Studio Monitors gives a gorgeous grounded contrast on Verse 2/Bridge!
                if (archetype == FszTrackArchetype.CONTINUOUS_VOCAL_BALLAD && desc.midDominance < 0.66f && desc.avgNormEnergy in 0.35f..0.70f) {
                    s += 0.22f
                }
                scores[FszScene.STUDIO_MONITORS] = s
            }

            // (f) UNDERWATER_DIVE ("Dưới nước"): Dreamy warm sub-water dive on bridges, pre-chorus builds, mellow bass!
            if (!isHeavySubPhrase && desc.avgNormEnergy <= 0.74f) {
                var s = 0.16f
                if (desc.dominantSection == FszSectionKind.PRE_CHORUS_BUILD) s += 0.48f
                if (desc.dominantSection == FszSectionKind.BRIDGE_BREAKDOWN) s += 0.42f
                if (desc.subRatio >= 0.22f) s += 0.25f
                if (desc.highRatio < 0.20f) s += 0.22f
                if (archetype == FszTrackArchetype.INSTRUMENTAL_AMBIENT) s += 0.18f
                scores[FszScene.UNDERWATER_DIVE] = s
            }

            // (g) ABYSS_VACUUM ("Hố đen hút xa"): Deep dramatic spacious pull on quiet breakdowns, bridges, and fading outros!
            if (!isHeavySubPhrase && desc.kickRate < 1.35f && desc.avgNormEnergy <= 0.55f) {
                var s = 0.18f
                if (desc.dominantSection == FszSectionKind.BRIDGE_BREAKDOWN) s += 0.58f
                if (desc.dominantSection == FszSectionKind.OUTRO) s += 0.46f
                if (desc.avgNormEnergy < 0.34f) s += 0.32f
                if (desc.subRatio < 0.26f) s += 0.18f
                scores[FszScene.ABYSS_VACUUM] = s
            }

            // Apply Producer Variety & Recency Discipline (prevents repeating one trick all song!).
            var bestScene = FszScene.CORE_6D
            var bestScore = if (consecutiveCoreSec >= 9.0f) 0.18f else 0.48f

            for ((scene, rawScore) in scores) {
                val sinceLast = cursorSec - (lastUsedAtSec[scene] ?: -999f)
                val count = useCount[scene] ?: 0
                val recencyFactor = when {
                    sinceLast < 14.0f -> 0.12f // Never spam the same effect back-to-back!
                    sinceLast < 24.0f -> 0.58f
                    sinceLast < 36.0f -> 0.85f
                    else -> 1.0f
                }
                // Mild preference toward fresh unused effects so a 3-min track showcases a rich palette!
                val freshnessBonus = when (count) {
                    0 -> 0.16f
                    1 -> 0.05f
                    else -> -0.06f * (count - 1).coerceAtMost(3)
                }
                val finalScore = rawScore * recencyFactor + freshnessBonus
                if (finalScore > bestScore) {
                    bestScore = finalScore
                    bestScene = scene
                }
            }

            // Anti-boredom floor: never leave continuous music stuck in CORE_6D past 10s!
            if (bestScene == FszScene.CORE_6D && consecutiveCoreSec >= 9.0f && scores.isNotEmpty()) {
                bestScene = scores.entries.maxByOrNull { (sc, scVal) ->
                    val since = cursorSec - (lastUsedAtSec[sc] ?: -999f)
                    val pen = if (since < 14.0f) 0.25f else 1.0f
                    scVal * pen
                }?.key ?: FszScene.CORE_6D
            }

            // Pick a musically natural phrase duration (6.0..9.5s) aligned cleanly before any upcoming Drop!
            var cueDur = when (bestScene) {
                FszScene.CORE_6D -> 4.5f
                FszScene.HOLLOW_TWIN -> if (desc.dominantSection == FszSectionKind.CHORUS_PEAK) 9.0f else 7.5f
                FszScene.BAND_SURROUND -> 8.5f
                FszScene.BEAT_GRAVITY -> 8.5f
                FszScene.STUDIO_MONITORS -> 8.0f
                FszScene.WHISPER_RUSH -> 7.5f
                FszScene.UNDERWATER_DIVE -> 6.5f
                FszScene.ABYSS_VACUUM -> 6.5f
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
