package com.namsapp.lab.domain

import kotlin.math.max
import kotlin.math.pow
import kotlin.random.Random

const val LEAST_PLAYED_MAX_GAP = 4
const val MIN_LEAST_PLAYED_MAX_GAP = 1
const val MAX_LEAST_PLAYED_MAX_GAP = 20
const val LEAST_PLAYED_WEIGHT_DECAY = 0.5
// T(45) = 1035 <= 1074 (min positive IEEE-754 double subnormal is 2^-1074),
// whereas T(46) = 1081 > 1074 underflows IEEE-754 double to 0.0.
const val MAX_LEAST_PLAYED_DECAY_GAP = 45

class LeastPlayedRules private constructor(
    val songs: List<Song>,
    private val sourceSongs: List<Song>,
    val minViews: Int,
    val maxViews: Int,
    val maxGap: Int,
    val lowestRatio: Double,
    val regularAverageWeight: Double,
    private val normalizedMoods: Set<String>,
) {
    val threshold: Int get() = minViews + maxGap

    fun effectiveCountOf(song: Song): Int = song.effectivePlayCount(normalizedMoods)

    val blockedSongs: List<Song> get() = songs.filter(::isBlocked)
    val lowestSongs: List<Song> get() = songs.filter(::isLowest)
    val exceptionSongs: List<Song> get() = songs.filter { it.isLeastPlayedException }

    fun isBlocked(song: Song): Boolean =
        !song.isLeastPlayedException && effectiveCountOf(song) > threshold

    fun isEligible(song: Song): Boolean = !isBlocked(song)

    fun isLowest(song: Song): Boolean =
        !song.isLeastPlayedException && effectiveCountOf(song) == minViews

    fun weightOf(song: Song): Double = leastPlayedWeight(
        song = song,
        minViews = minViews,
        lowestRatio = lowestRatio,
        effectivePlayCount = effectiveCountOf(song),
        regularAverageWeight = regularAverageWeight,
    )

    fun soleImbalanceSong(): Song? {
        var soleEligible: Song? = null
        var hasBlocked = false
        for (song in songs) {
            if (isBlocked(song)) {
                hasBlocked = true
                continue
            }
            if (soleEligible != null) return null
            soleEligible = song
        }
        if (soleEligible == null || !hasBlocked) return null
        if (soleEligible.isLeastPlayedException) return null
        if (rescuePlayCounts(setOf(soleEligible.id)).isEmpty()) return null
        return soleEligible
    }

    fun releasePlayCounts(songIds: Set<Long>): Map<Long, Int> = buildMap {
        for (song in songs) {
            if (song.id in songIds && isBlocked(song)) {
                put(song.id, threshold)
            }
        }
    }

    fun rescuePlayCounts(songIds: Set<Long>): Map<Long, Int> {
        val selectedLowest = mutableListOf<Song>()
        var remainingMin: Int? = null
        for (song in songs) {
            if (song.isLeastPlayedException) continue
            val count = effectiveCountOf(song)
            if (song.id in songIds && count == minViews) {
                selectedLowest.add(song)
            } else if (remainingMin == null || count < remainingMin) {
                remainingMin = count
            }
        }
        if (selectedLowest.isEmpty() || remainingMin == null) return emptyMap()
        val rawTarget = maxViews - maxGap
        if (rawTarget <= minViews) return emptyMap()
        // Cap at remainingMin + maxGap (CE-I7) so rescued songs never overshoot an
        // intermediate song, self-block, or trigger a cascading soleImbalanceSong.
        val rescuedViews = if (remainingMin <= rawTarget - maxGap) {
            remainingMin + maxGap
        } else {
            rawTarget
        }
        if (rescuedViews <= minViews) return emptyMap()
        return buildMap {
            for (song in selectedLowest) {
                put(song.id, rescuedViews)
            }
        }
    }

    /**
     * Computes per-tag `lp_offset` updates to release a blocked [song] within this
     * multi-tag (or single-tag) scope without newly blocking any previously-eligible
     * song in any individual tag in [scopedTags] (CE-I10d).
     */
    fun scopedReleaseTagOffsets(
        song: Song,
        scopedTags: Iterable<String>,
    ): Map<String, Int> {
        val target = releasePlayCounts(setOf(song.id))[song.id] ?: return emptyMap()
        data class Eval(val tag: String, val currentEff: Int, val safeFloor: Int)
        val evaluations = mutableListOf<Eval>()
        for (tag in scopedTags) {
            val tagRules = LeastPlayedRules(sourceSongs, moods = setOf(tag), maxGap = maxGap)
            val currentEff = tagRules.effectiveCountOf(song)
            var otherEligibleMax: Int? = null
            for (other in tagRules.songs) {
                if (other.id == song.id || other.isLeastPlayedException || !tagRules.isEligible(other)) {
                    continue
                }
                val count = tagRules.effectiveCountOf(other)
                if (otherEligibleMax == null || count > otherEligibleMax) {
                    otherEligibleMax = count
                }
            }
            val safeFloor = if (otherEligibleMax == null) 0 else max(0, otherEligibleMax - maxGap)
            evaluations.add(Eval(tag = tag, currentEff = currentEff, safeFloor = safeFloor))
        }
        if (evaluations.isEmpty()) return emptyMap()
        val hasSafeDirectTag = evaluations.any { it.safeFloor <= target }
        val offsets = LinkedHashMap<String, Int>()
        if (hasSafeDirectTag) {
            for (entry in evaluations) {
                if (entry.safeFloor <= target && entry.currentEff > target) {
                    offsets[entry.tag] = target - song.playCount
                }
            }
        } else {
            for (entry in evaluations) {
                val safeTarget = max(target, entry.safeFloor)
                if (safeTarget < entry.currentEff) {
                    offsets[entry.tag] = safeTarget - song.playCount
                }
            }
        }
        return offsets
    }

    /**
     * Computes per-tag `lp_offset` updates to rescue a lowest [song] within this
     * multi-tag (or single-tag) scope without lowering any tag whose effective
     * count is already at or above the rescue target (CE-I10d).
     */
    fun scopedRescueTagOffsets(
        song: Song,
        scopedTags: Iterable<String>,
        batchSongIds: Set<Long>? = null,
    ): Map<String, Int> {
        val target = rescuePlayCounts(batchSongIds ?: setOf(song.id))[song.id] ?: return emptyMap()
        val offsets = LinkedHashMap<String, Int>()
        for (tag in scopedTags) {
            val currentEff = song.effectivePlayCount(setOf(tag))
            if (currentEff < target) {
                offsets[tag] = target - song.playCount
            }
        }
        return offsets
    }

    fun initialViewsForNewSong(): Int = initialCountForJoin(
        playCount = 0,
        referenceEffectiveCounts = songs
            .filter { !it.isLeastPlayedException }
            .map(::effectiveCountOf),
    )

    fun totalWeight(
        moods: Set<String> = emptySet(),
        excludingId: Long? = null,
    ): Double {
        val scope = if (moods.isEmpty()) {
            normalizedMoods
        } else {
            moods.map { it.lowercase() }.toSet()
        }
        if (scope != normalizedMoods) {
            return LeastPlayedRules(sourceSongs, moods = scope, maxGap = maxGap)
                .totalWeight(excludingId = excludingId)
        }
        var total = 0.0
        for (song in songs) {
            if (song.id == excludingId || !isEligible(song)) continue
            total += weightOf(song)
        }
        return total
    }

    fun selectionProbability(song: Song, excludingId: Long? = null): Double {
        val matched = songs.firstOrNull { it.id == song.id } ?: return 0.0
        if (!isEligible(matched)) return 0.0
        val total = totalWeight(excludingId = excludingId)
        if (excludingId != null && matched.id == excludingId) {
            // Exact parity with weightedLeastPlayedChoice single-eligible unblocked fallback (CE-I3c).
            return if (total <= 0.0 && blockedSongs.isEmpty()) 1.0 else 0.0
        }
        if (total <= 0.0) return 0.0
        return weightOf(matched) / total
    }

    /**
     * Simulates the exact selection probability of [song] if it were assigned [tier] in this
     * library/mood scope. When [steadyStateOverMin] is true, evaluates the tier's steady-state
     * weight once `effectivePlayCount > minViews` so the user can directly compare Tier 1 / 2 / 3
     * even while inspecting a song currently sitting at `minViews`.
     */
    fun previewTierProbability(
        song: Song,
        tier: LeastPlayedExceptionTier,
        steadyStateOverMin: Boolean = false,
    ): Double {
        val simulatedSongs = sourceSongs.map { s ->
            if (s.id == song.id) s.copy(leastPlayedExceptionTier = tier) else s
        }
        val simulatedRules = LeastPlayedRules(simulatedSongs, moods = normalizedMoods, maxGap = maxGap)
        val matched = simulatedRules.songs.firstOrNull { it.id == song.id } ?: return 0.0
        if (!simulatedRules.isEligible(matched)) return 0.0
        val currentEff = simulatedRules.effectiveCountOf(matched)
        if (!steadyStateOverMin || tier == LeastPlayedExceptionTier.NONE || currentEff > simulatedRules.minViews) {
            return simulatedRules.selectionProbability(matched)
        }
        val steadyWeight = leastPlayedWeight(
            song = matched,
            minViews = simulatedRules.minViews,
            lowestRatio = simulatedRules.lowestRatio,
            effectivePlayCount = simulatedRules.minViews + 1,
            regularAverageWeight = simulatedRules.regularAverageWeight,
        )
        val otherWeight = simulatedRules.totalWeight(excludingId = matched.id)
        val denom = otherWeight + steadyWeight
        return if (denom <= 0.0) 0.0 else steadyWeight / denom
    }

    companion object {
        operator fun invoke(
            songs: List<Song>,
            moods: Set<String> = emptySet(),
            maxGap: Int = LEAST_PLAYED_MAX_GAP,
        ): LeastPlayedRules {
            require(maxGap in MIN_LEAST_PLAYED_MAX_GAP..MAX_LEAST_PLAYED_MAX_GAP) {
                "maxGap must be in $MIN_LEAST_PLAYED_MAX_GAP..$MAX_LEAST_PLAYED_MAX_GAP"
            }
            val normalizedMoods = moods.map { it.lowercase() }.toSet()
            val snapshot = if (normalizedMoods.isEmpty()) {
                songs.toList()
            } else {
                songs.filter { song ->
                    song.moodTags.any { it.lowercase() in normalizedMoods }
                }
            }
            val sourceSnapshot = if (normalizedMoods.isEmpty()) snapshot else songs.toList()
            val regular = snapshot.filter { !it.isLeastPlayedException }
            val (minV, maxV) = viewBounds(regular, normalizedMoods)
            val threshold = minV + maxGap
            var eligibleCount = 0
            var lowestCount = 0
            for (s in regular) {
                val eff = s.effectivePlayCount(normalizedMoods)
                if (eff <= threshold) {
                    eligibleCount++
                    if (eff == minV) lowestCount++
                }
            }
            val lowestRatio = if (eligibleCount == 0) 1.0 else lowestCount.toDouble() / eligibleCount.toDouble()
            val regularAvgWeight = if (eligibleCount == 0) {
                1.0
            } else {
                var regularWeightSum = 0.0
                for (s in regular) {
                    val eff = s.effectivePlayCount(normalizedMoods)
                    if (eff <= threshold) {
                        regularWeightSum += leastPlayedWeight(
                            song = s,
                            minViews = minV,
                            lowestRatio = lowestRatio,
                            effectivePlayCount = eff,
                        )
                    }
                }
                (regularWeightSum / eligibleCount.toDouble()).coerceIn(0.0, 1.0)
            }
            return LeastPlayedRules(
                songs = snapshot,
                sourceSongs = sourceSnapshot,
                minViews = minV,
                maxViews = maxV,
                maxGap = maxGap,
                lowestRatio = lowestRatio,
                regularAverageWeight = regularAvgWeight,
                normalizedMoods = normalizedMoods,
            )
        }

        private fun viewBounds(songs: List<Song>, moods: Set<String>): Pair<Int, Int> {
            if (songs.isEmpty()) return 0 to 0
            var minV = songs.first().effectivePlayCount(moods)
            var maxV = minV
            for (i in 1 until songs.size) {
                val c = songs[i].effectivePlayCount(moods)
                if (c < minV) minV = c
                if (c > maxV) maxV = c
            }
            return minV to maxV
        }
    }
}

fun initialCountForJoin(
    playCount: Int,
    referenceEffectiveCounts: Iterable<Int>,
): Int {
    var found = false
    var ref = 0
    for (c in referenceEffectiveCounts) {
        if (!found || c < ref) {
            ref = c
            found = true
        }
    }
    if (!found) return playCount
    val deltaJoin = (playCount - ref).coerceIn(0, 1)
    return ref + deltaJoin
}

fun leastPlayedWeight(
    song: Song,
    minViews: Int,
    lowestRatio: Double = 1.0,
    effectivePlayCount: Int? = null,
    regularAverageWeight: Double = 1.0,
): Double {
    val count = effectivePlayCount ?: song.playCount
    val clampedRatio = when {
        lowestRatio.isNaN() || lowestRatio <= 0.0 -> 0.0
        lowestRatio >= 1.0 -> 1.0
        else -> lowestRatio
    }
    when (song.leastPlayedExceptionTier) {
        LeastPlayedExceptionTier.MIN_VIEWS -> return 1.0
        LeastPlayedExceptionTier.REGULAR_AVERAGE -> {
            if (count <= minViews) return 1.0
            return if (regularAverageWeight.isNaN() || regularAverageWeight <= 0.0) {
                0.0
            } else {
                regularAverageWeight.coerceAtMost(1.0)
            }
        }
        LeastPlayedExceptionTier.MIN_PLUS_ONE -> {
            if (count <= minViews) return 1.0
            return if (clampedRatio == 0.0) 0.0 else LEAST_PLAYED_WEIGHT_DECAY * clampedRatio
        }
        LeastPlayedExceptionTier.NONE -> Unit
    }
    if (count <= minViews) return 1.0
    if (clampedRatio == 0.0) return 0.0
    // Guard signed subtraction/multiplication overflow and explicit IEEE-754 underflow (CE-I1b).
    val gapLong = count.toLong() - minViews.toLong()
    if (gapLong > MAX_LEAST_PLAYED_DECAY_GAP.toLong()) return 0.0
    val gap = gapLong.toInt()
    val triangularExponent = (gap * (gap + 1)) / 2
    return LEAST_PLAYED_WEIGHT_DECAY.pow(triangularExponent) * clampedRatio
}

fun resolveQueueIndex(
    queue: List<Song>,
    songId: Long,
    expectedIndex: Int? = null,
): Int {
    if (expectedIndex != null && expectedIndex in queue.indices && queue[expectedIndex].id == songId) {
        return expectedIndex
    }
    return queue.indexOfLast { it.id == songId }
}

fun fisherYatesShuffle(songs: List<Song>, random: Random = Random): List<Song> {
    val result = songs.toMutableList()
    for (i in result.lastIndex downTo 1) {
        val j = random.nextInt(i + 1)
        val tmp = result[i]
        result[i] = result[j]
        result[j] = tmp
    }
    return result
}

fun shuffleAvoidingFirst(
    songs: List<Song>,
    random: Random = Random,
    avoidFirstIds: Set<Long> = emptySet(),
): List<Song> {
    val result = fisherYatesShuffle(songs, random).toMutableList()
    if (result.size < 2 || avoidFirstIds.isEmpty() || result.first().id !in avoidFirstIds) {
        return result
    }
    val preferredIndices = (1 until result.size).filter { result[it].id !in avoidFirstIds }
    if (preferredIndices.isEmpty()) return result
    val swapIndex = preferredIndices[random.nextInt(preferredIndices.size)]
    val tmp = result[0]
    result[0] = result[swapIndex]
    result[swapIndex] = tmp
    return result
}

fun weightedLeastPlayedChoice(
    songs: List<Song>,
    random: Random = Random,
    excludingId: Long? = null,
    moods: Set<String> = emptySet(),
    maxGap: Int = LEAST_PLAYED_MAX_GAP,
    precomputedRules: LeastPlayedRules? = null,
): Song? {
    val rules = precomputedRules ?: LeastPlayedRules(songs, moods = moods, maxGap = maxGap)
    val candidates = rules.songs.filter { it.id != excludingId && rules.isEligible(it) }
    if (candidates.isEmpty()) {
        if (rules.blockedSongs.isEmpty()) {
            return rules.songs.firstOrNull { it.id == excludingId && rules.isEligible(it) }
        }
        return null
    }
    val weights = candidates.map(rules::weightOf)
    val totalWeight = weights.sum()
    var choice = random.nextDouble() * totalWeight
    for (i in candidates.indices) {
        choice -= weights[i]
        if (choice <= 0.0) return candidates[i]
    }
    return candidates.last()
}

fun songsForMoodShuffle(
    songs: List<Song>,
    moods: Set<String>,
    random: Random = Random,
    currentSong: Song? = null,
): List<Song> {
    val normalized = moods.map { it.lowercase() }.toSet()
    val matching = songs.filter { song ->
        song.moodTags.any { it.lowercase() in normalized } && song.id != currentSong?.id
    }
    val shuffled = fisherYatesShuffle(matching, random)
    return if (currentSong == null) shuffled else listOf(currentSong) + shuffled
}
