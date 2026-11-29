package com.namsapp.lab.domain

import kotlin.random.Random

const val MAX_LEAST_PLAYED_HISTORY = 50

data class LeastPlayedRefreshOutcome(
    val queue: List<Song>,
    val queueIndex: Int,
    val candidateIndex: Int?,
    val candidateId: Long?,
    val changed: Boolean,
    val shouldCancelCrossfade: Boolean,
)

data class RestoredQueueOutcome(
    val queue: List<Song>,
    val queueIndex: Int,
    val candidateIndex: Int?,
    val candidateId: Long?,
)

data class MoodQueueReconcileOutcome(
    val queue: List<Song>,
    val changed: Boolean,
    val shouldCancelCrossfade: Boolean,
)

data class UnavailableRecoveryOutcome(
    val queue: List<Song>,
    val queueIndex: Int,
    val nextSongToPlay: Song?,
    val noCandidate: Boolean,
)

data class CrossfadeFailureOutcome(
    val queue: List<Song>,
    val candidateIndex: Int?,
    val candidateId: Long?,
    val changed: Boolean,
)

fun songMatchesMoods(song: Song, moods: Set<String>): Boolean {
    if (moods.isEmpty()) return false
    val lower = moods.map { it.lowercase() }.toSet()
    return song.moodTags.any { it.lowercase() in lower }
}

/**
 * Validates whether [candidate] is still a lawful auto-picked Least-Played successor:
 * - Still present in [catalogIds]
 * - Inside [rules] scope (mood containment) and eligible (not blocked)
 * - If self-repeating ([precedingId] == candidate.id), ONLY allowed when [rules.blockedSongs]
 *   is empty AND no other eligible song exists (enforces L4).
 */
fun isValidAutoLeastPlayedCandidate(
    candidate: Song,
    catalogIds: Set<Long>,
    rules: LeastPlayedRules,
    precedingId: Long?,
): Boolean {
    if (candidate.id !in catalogIds) return false
    if (rules.songs.none { it.id == candidate.id }) return false
    if (!rules.isEligible(candidate)) return false
    if (precedingId != null && candidate.id == precedingId) {
        val hasOtherEligible = rules.songs.any { it.id != precedingId && rules.isEligible(it) }
        if (hasOtherEligible || rules.blockedSongs.isNotEmpty()) {
            return false
        }
    }
    return true
}

/**
 * Picks a weighted Least-Played successor from [rules] excluding all [excludedIds]
 * without altering the full-catalog [rules] bounds (used for L7 broken crossfade
 * replacement and queue-item swap).
 */
fun pickLeastPlayedCandidateExcluding(
    rules: LeastPlayedRules,
    excludedIds: Set<Long>,
    random: Random = Random,
): Song? {
    val candidates = rules.songs.filter { it.id !in excludedIds && rules.isEligible(it) }
    if (candidates.isEmpty()) return null
    val weights = candidates.map(rules::weightOf)
    val totalWeight = weights.sum()
    var choice = random.nextDouble() * totalWeight
    for (i in candidates.indices) {
        choice -= weights[i]
        if (choice <= 0.0) return candidates[i]
    }
    return candidates.last()
}

/**
 * Resolves restored queue cursor & trims stale trailing Least-Played suffixes past `queueIndex + 1` (L5).
 */
fun restoreQueueWithInvariants(
    restoredQueue: List<Song>,
    currentSongId: Long?,
    savedQueueIndex: Int,
    shuffleMode: ShuffleMode,
): RestoredQueueOutcome {
    if (restoredQueue.isEmpty()) {
        return RestoredQueueOutcome(emptyList(), -1, null, null)
    }
    val mutable = restoredQueue.toMutableList()
    val expectedIdx = savedQueueIndex.takeIf { it in mutable.indices }
    var resolvedIndex = if (currentSongId != null) {
        if (shuffleMode.isLeastPlayed) {
            resolveQueueIndex(mutable, currentSongId, expectedIndex = expectedIdx)
        } else {
            if (expectedIdx != null && mutable[expectedIdx].id == currentSongId) {
                expectedIdx
            } else {
                mutable.indexOfFirst { it.id == currentSongId }
            }
        }
    } else {
        expectedIdx ?: 0
    }
    if (resolvedIndex < 0) resolvedIndex = expectedIdx ?: 0

    if (shuffleMode.isLeastPlayed) {
        if (resolvedIndex > MAX_LEAST_PLAYED_HISTORY) {
            val excess = resolvedIndex - MAX_LEAST_PLAYED_HISTORY
            repeat(excess) { mutable.removeAt(0) }
            resolvedIndex -= excess
        }
        if (mutable.size > resolvedIndex + 2) {
            mutable.subList(resolvedIndex + 2, mutable.size).clear()
        }
    }

    val candIdx = if (shuffleMode.isLeastPlayed && resolvedIndex + 1 < mutable.size) {
        resolvedIndex + 1
    } else {
        null
    }
    return RestoredQueueOutcome(
        queue = mutable,
        queueIndex = resolvedIndex,
        candidateIndex = candIdx,
        candidateId = candIdx?.let { mutable[it].id },
    )
}

/**
 * Enforces Least-Played successor invariants without rerolling a still-valid queued successor:
 * - Preserves eligible successor on restore/scan/update (`Notee.md`)
 * - Revokes 1-song self-repeat when `blockedSongs` becomes non-empty or new songs join (L4)
 * - Audits & trims stale multi-item queues at `queueIndex + 1` instead of early-returning (L5)
 * - Flags active crossfade cancellation if the incoming auto candidate became invalid.
 */
fun reconcileLeastPlayedNextCandidate(
    queue: List<Song>,
    queueIndex: Int,
    candidateIndex: Int?,
    candidateId: Long?,
    catalog: List<Song>,
    rules: LeastPlayedRules,
    moods: Set<String>,
    maxGap: Int,
    isCrossfading: Boolean,
    crossfadeIncomingSong: Song?,
    random: Random = Random,
): LeastPlayedRefreshOutcome {
    if (queueIndex !in queue.indices) {
        return LeastPlayedRefreshOutcome(queue, queueIndex, candidateIndex, candidateId, false, false)
    }
    val currentSong = queue[queueIndex]
    val catalogIds = catalog.map { it.id }.toSet()

    if (isCrossfading) {
        val shouldCancel = crossfadeIncomingSong != null &&
            crossfadeIncomingSong.id == candidateId &&
            !isValidAutoLeastPlayedCandidate(
                candidate = crossfadeIncomingSong,
                catalogIds = catalogIds,
                rules = rules,
                precedingId = currentSong.id,
            )
        return LeastPlayedRefreshOutcome(queue, queueIndex, candidateIndex, candidateId, false, shouldCancel)
    }

    val mutable = queue.toMutableList()
    var qIdx = queueIndex
    var cIdx = candidateIndex
    var cId = candidateId
    var changed = false

    if (qIdx > MAX_LEAST_PLAYED_HISTORY) {
        val excess = qIdx - MAX_LEAST_PLAYED_HISTORY
        repeat(excess) { mutable.removeAt(0) }
        qIdx -= excess
        if (cIdx != null) {
            val shifted = cIdx - excess
            if (shifted > qIdx) {
                cIdx = shifted
            } else {
                cIdx = null
                cId = null
            }
        }
        changed = true
    }

    if (cIdx != null && (cIdx <= qIdx || cIdx >= mutable.size || mutable[cIdx].id != cId)) {
        cIdx = null
        cId = null
    }

    if (cIdx != null) {
        val queuedCandidate = mutable[cIdx]
        val precedingId = if (cIdx > 0) mutable[cIdx - 1].id else currentSong.id
        if (isValidAutoLeastPlayedCandidate(queuedCandidate, catalogIds, rules, precedingId)) {
            return LeastPlayedRefreshOutcome(mutable, qIdx, cIdx, cId, changed, false)
        }
        val next = weightedLeastPlayedChoice(
            songs = catalog,
            random = random,
            excludingId = precedingId,
            moods = moods,
            maxGap = maxGap,
            precomputedRules = rules,
        )
        if (next == null) {
            mutable.removeAt(cIdx)
            cIdx = null
            cId = null
        } else {
            mutable[cIdx] = next
            cId = next.id
        }
        return LeastPlayedRefreshOutcome(mutable, qIdx, cIdx, cId, true, false)
    }

    if (qIdx == mutable.lastIndex) {
        val next = weightedLeastPlayedChoice(
            songs = catalog,
            random = random,
            excludingId = currentSong.id,
            moods = moods,
            maxGap = maxGap,
            precomputedRules = rules,
        )
        if (next != null) {
            mutable.add(next)
            cIdx = mutable.lastIndex
            cId = next.id
            changed = true
        }
        return LeastPlayedRefreshOutcome(mutable, qIdx, cIdx, cId, changed, false)
    }

    // L5: queue has untracked trailing items past qIdx (e.g. stale multi-item restore).
    // Audit qIdx + 1 strictly before preloading into Media3.
    val nextIndex = qIdx + 1
    val upcoming = mutable[nextIndex]
    if (isValidAutoLeastPlayedCandidate(upcoming, catalogIds, rules, currentSong.id)) {
        return LeastPlayedRefreshOutcome(mutable, qIdx, nextIndex, upcoming.id, changed, false)
    }
    val next = weightedLeastPlayedChoice(
        songs = catalog,
        random = random,
        excludingId = currentSong.id,
        moods = moods,
        maxGap = maxGap,
        precomputedRules = rules,
    )
    if (next == null) {
        mutable.subList(nextIndex, mutable.size).clear()
        cIdx = null
        cId = null
    } else {
        mutable[nextIndex] = next
        if (mutable.size > nextIndex + 1) {
            mutable.subList(nextIndex + 1, mutable.size).clear()
        }
        cIdx = nextIndex
        cId = next.id
    }
    return LeastPlayedRefreshOutcome(mutable, qIdx, cIdx, cId, true, false)
}

/**
 * Reconciles a `ShuffleMode.MOOD` queue after tag or catalog updates (L3):
 * prunes off-mood/deleted upcoming tracks, inserts newly matching tracks, and flags
 * off-mood crossfade cancellation.
 */
fun reconcileMoodQueue(
    queue: List<Song>,
    queueIndex: Int,
    catalog: List<Song>,
    selectedMoods: Set<String>,
    updatedSongs: Collection<Song> = emptyList(),
    isCrossfading: Boolean = false,
    crossfadeIncomingSong: Song? = null,
    random: Random = Random,
): MoodQueueReconcileOutcome {
    if (queueIndex !in queue.indices) {
        return MoodQueueReconcileOutcome(queue, changed = false, shouldCancelCrossfade = false)
    }
    val currentSong = queue[queueIndex]
    val shouldCancel = isCrossfading &&
        crossfadeIncomingSong != null &&
        !songMatchesMoods(crossfadeIncomingSong, selectedMoods)
    val catalogIds = catalog.map { it.id }.toSet()
    val mutable = queue.toMutableList()
    var changed = false

    for (i in mutable.lastIndex downTo (queueIndex + 1)) {
        val song = mutable[i]
        if (song.id !in catalogIds || !songMatchesMoods(song, selectedMoods)) {
            mutable.removeAt(i)
            changed = true
        }
    }
    if (updatedSongs.isNotEmpty()) {
        val queuedIds = mutable.map { it.id }.toMutableSet()
        for (song in updatedSongs) {
            if (song.id == currentSong.id ||
                song.id in queuedIds ||
                song.id !in catalogIds ||
                !songMatchesMoods(song, selectedMoods)
            ) {
                continue
            }
            val remainingSlots = mutable.size - queueIndex
            val insertAt = queueIndex + 1 + random.nextInt(remainingSlots.coerceAtLeast(1))
            mutable.add(insertAt, song)
            queuedIds.add(song.id)
            changed = true
        }
    }
    return MoodQueueReconcileOutcome(mutable, changed = changed, shouldCancelCrossfade = shouldCancel)
}

/**
 * Handles missing-file recovery in Least-Played mode (L1 & L6):
 * NEVER clamps `queueIndex` backward onto a blocked song; selects a lawful replacement
 * via `weightedLeastPlayedChoice` or signals `noCandidate` for the imbalance prompt.
 */
fun recoverUnavailableSongInLeastPlayed(
    queue: List<Song>,
    queueIndex: Int,
    failedSongId: Long,
    previousTrackId: Long?,
    catalogWithoutFailed: List<Song>,
    moods: Set<String>,
    maxGap: Int,
    random: Random = Random,
): UnavailableRecoveryOutcome {
    val failedIndex = resolveQueueIndex(queue, failedSongId, expectedIndex = queueIndex)
    val retainedBeforeFailed = if (failedIndex < 0) {
        0
    } else {
        queue.take(failedIndex).count { it.id != failedSongId }
    }
    val remainingQueue = queue.filterNot { it.id == failedSongId }.toMutableList()
    val rules = LeastPlayedRules(catalogWithoutFailed, moods = moods, maxGap = maxGap)
    val catalogIds = catalogWithoutFailed.map { it.id }.toSet()

    val precedingId = if (retainedBeforeFailed > 0 && retainedBeforeFailed <= remainingQueue.size) {
        remainingQueue[retainedBeforeFailed - 1].id
    } else {
        null
    }
    val hasValidUpcoming = retainedBeforeFailed < remainingQueue.size &&
        isValidAutoLeastPlayedCandidate(
            candidate = remainingQueue[retainedBeforeFailed],
            catalogIds = catalogIds,
            rules = rules,
            precedingId = precedingId,
        )
    if (hasValidUpcoming) {
        if (remainingQueue.size > retainedBeforeFailed + 1) {
            remainingQueue.subList(retainedBeforeFailed + 1, remainingQueue.size).clear()
        }
        return UnavailableRecoveryOutcome(
            queue = remainingQueue,
            queueIndex = retainedBeforeFailed,
            nextSongToPlay = remainingQueue[retainedBeforeFailed],
            noCandidate = false,
        )
    }

    val rawHistory = remainingQueue.take(retainedBeforeFailed)
    val history = if (rawHistory.size > MAX_LEAST_PLAYED_HISTORY) {
        rawHistory.takeLast(MAX_LEAST_PLAYED_HISTORY)
    } else {
        rawHistory
    }
    val excludingId = when {
        history.isNotEmpty() -> history.last().id
        previousTrackId != null && previousTrackId != failedSongId -> previousTrackId
        else -> failedSongId
    }
    val next = weightedLeastPlayedChoice(
        songs = catalogWithoutFailed,
        random = random,
        excludingId = excludingId,
        moods = moods,
        maxGap = maxGap,
        precomputedRules = rules,
    )
    if (next == null) {
        return if (history.isEmpty()) {
            UnavailableRecoveryOutcome(emptyList(), -1, null, noCandidate = true)
        } else {
            UnavailableRecoveryOutcome(history, history.lastIndex, null, noCandidate = true)
        }
    }
    val nextQueue = history + next
    return UnavailableRecoveryOutcome(
        queue = nextQueue,
        queueIndex = history.size,
        nextSongToPlay = next,
        noCandidate = false,
    )
}

/**
 * Replaces or removes a failed incoming crossfade track at `queueIndex + 1` (L7).
 * Keeps fixed sequential playlists intact in `ShuffleMode.OFF`.
 */
fun replaceFailedCrossfadeCandidateInQueue(
    queue: List<Song>,
    queueIndex: Int,
    candidateIndex: Int?,
    candidateId: Long?,
    failedSongId: Long,
    shuffleMode: ShuffleMode,
    catalog: List<Song>,
    moods: Set<String>,
    maxGap: Int,
    random: Random = Random,
): CrossfadeFailureOutcome {
    val nextIndex = queueIndex + 1
    if (queueIndex !in queue.indices || nextIndex !in queue.indices || queue[nextIndex].id != failedSongId) {
        return CrossfadeFailureOutcome(queue, candidateIndex, candidateId, changed = false)
    }
    val mutable = queue.toMutableList()
    return when (shuffleMode) {
        ShuffleMode.OFF -> CrossfadeFailureOutcome(queue, candidateIndex, candidateId, changed = false)
        ShuffleMode.UNIFORM, ShuffleMode.MOOD -> {
            mutable.removeAt(nextIndex)
            CrossfadeFailureOutcome(mutable, null, null, changed = true)
        }
        ShuffleMode.LEAST_PLAYED, ShuffleMode.LEAST_PLAYED_MOOD -> {
            if (candidateIndex != null && candidateIndex > nextIndex) {
                mutable.removeAt(nextIndex)
                CrossfadeFailureOutcome(mutable, candidateIndex - 1, candidateId, changed = true)
            } else {
                val rules = LeastPlayedRules(catalog, moods = moods, maxGap = maxGap)
                val excluded = setOf(queue[queueIndex].id, failedSongId)
                val replacement = pickLeastPlayedCandidateExcluding(rules, excluded, random)
                if (replacement == null) {
                    mutable.removeAt(nextIndex)
                    CrossfadeFailureOutcome(mutable, null, null, changed = true)
                } else {
                    mutable[nextIndex] = replacement
                    CrossfadeFailureOutcome(mutable, nextIndex, replacement.id, changed = true)
                }
            }
        }
    }
}
