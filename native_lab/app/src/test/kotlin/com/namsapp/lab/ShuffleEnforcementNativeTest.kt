package com.namsapp.lab

import com.namsapp.lab.domain.LeastPlayedExceptionTier
import com.namsapp.lab.domain.LeastPlayedRules
import com.namsapp.lab.domain.MAX_LEAST_PLAYED_DECAY_GAP
import com.namsapp.lab.domain.MAX_LEAST_PLAYED_HISTORY
import com.namsapp.lab.domain.ShuffleMode
import com.namsapp.lab.domain.Song
import com.namsapp.lab.domain.isValidAutoLeastPlayedCandidate
import com.namsapp.lab.domain.leastPlayedWeight
import com.namsapp.lab.domain.reconcileLeastPlayedNextCandidate
import com.namsapp.lab.domain.reconcileMoodQueue
import com.namsapp.lab.domain.recoverUnavailableSongInLeastPlayed
import com.namsapp.lab.domain.replaceFailedCrossfadeCandidateInQueue
import com.namsapp.lab.domain.resolveQueueIndex
import com.namsapp.lab.domain.restoreQueueWithInvariants
import com.namsapp.lab.domain.weightedLeastPlayedChoice
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.random.Random

class ShuffleEnforcementNativeTest {

    private fun song(
        id: Long,
        plays: Int = 0,
        moods: List<String> = emptyList(),
        offsets: Map<String, Int> = emptyMap(),
        exception: Boolean = false,
    ) = Song(
        id = id,
        title = "Track $id",
        artist = "Artist",
        album = "",
        durationMs = 120_000L,
        path = "/music/$id.mp3",
        playCount = plays,
        moodTags = moods,
        tagOffsets = offsets,
        leastPlayedExceptionTier = if (exception) LeastPlayedExceptionTier.MIN_VIEWS else LeastPlayedExceptionTier.NONE,
    )

    // ---- Z3 Formal Counterexample Hard Regressions (CE-I7, CE-I10d, CE-I3c, CE-I1b/I2b) ----

    @Test
    fun reg1_ceI7_rescuePlayCountsCapsAtRemainingMinPlusMaxGapToPreventSelfBlockAndCascade() {
        // [0, 10, 50] with maxGap=4: rawTarget = 46 would overshoot 10 and self-block song 1!
        val songs = listOf(song(1, plays = 0), song(2, plays = 10), song(3, plays = 50))
        val rules = LeastPlayedRules(songs, maxGap = 4)
        val rescued = rules.rescuePlayCounts(setOf(1L))
        assertEquals(14, rescued[1L]) // min(50 - 4 = 46, 10 + 4 = 14) = 14

        val after = songs.map { if (it.id == 1L) it.copy(playCount = rescued[1L]!!) else it }
        val postRules = LeastPlayedRules(after, maxGap = 4)
        assertTrue(postRules.isEligible(after[0])) // rescued song 1 (14 <= 10+4) NEVER self-blocks
        assertTrue(postRules.isEligible(after[1])) // intermediate song 2 (10) stays eligible
        assertNull(postRules.soleImbalanceSong()) // NO cascading soleImbalanceSong!
    }

    @Test
    fun reg2_ceI10d_multiMoodScopedReleaseAndRescueIsolateHealthySingleTag() {
        // TagA = [0 (a0), 10 (shared)], TagB = [50 (shared), 50 (b1)] (TagB 100% healthy!)
        val a0 = song(1, plays = 0, moods = listOf("TagA"), offsets = mapOf("TagA" to 0))
        val shared = song(2, plays = 50, moods = listOf("TagA", "TagB"), offsets = mapOf("TagA" to -40, "TagB" to 0))
        val b1 = song(3, plays = 50, moods = listOf("TagB"), offsets = mapOf("TagB" to 0))
        val catalog = listOf(a0, shared, b1)

        val unionRules = LeastPlayedRules(catalog, moods = setOf("TagA", "TagB"), maxGap = 4)
        val releaseOffsets = unionRules.scopedReleaseTagOffsets(shared, setOf("TagA", "TagB"))
        assertEquals(mapOf("TagA" to -46), releaseOffsets) // Only TagA adjusted (50 + -46 = 4); TagB UNTOUCHED!

        val afterRelease = catalog.map { s ->
            if (s.id == shared.id) s.copy(tagOffsets = s.tagOffsets + releaseOffsets) else s
        }
        assertEquals(4, afterRelease[1].effectivePlayCount(setOf("TagA")))
        assertEquals(50, afterRelease[1].effectivePlayCount(setOf("TagB")))
        assertTrue(LeastPlayedRules(afterRelease, moods = setOf("TagB")).blockedSongs.isEmpty())

        // Multi-mood rescue: TagA = [0 (shared), 20 (a0)], TagB = [100 (shared), 100 (b1)]
        val a0High = a0.copy(playCount = 20, tagOffsets = mapOf("TagA" to 0))
        val sharedLowA = shared.copy(playCount = 100, tagOffsets = mapOf("TagA" to -100, "TagB" to 0))
        val b1High = b1.copy(playCount = 100, tagOffsets = mapOf("TagB" to 0))
        val rescueCat = listOf(a0High, sharedLowA, b1High)
        val rescueRules = LeastPlayedRules(rescueCat, moods = setOf("TagA", "TagB"), maxGap = 4)
        val rescueOffsets = rescueRules.scopedRescueTagOffsets(sharedLowA, setOf("TagA", "TagB"))
        assertEquals(mapOf("TagA" to -76), rescueOffsets) // TagA raised 0 -> 24 (capped at 20+4); TagB UNTOUCHED at 100!
    }

    @Test
    fun reg3_ceI3c_selectionProbabilityMatchesSingleEligibleFallbackAndSoleImbalance() {
        // 1-song unblocked fallback: weightedLeastPlayedChoice returns song 1, probability MUST be 1.0!
        val single = listOf(song(1, plays = 5))
        val rSingle = LeastPlayedRules(single, maxGap = 4)
        assertEquals(1L, weightedLeastPlayedChoice(single, Random(1), excludingId = 1L)?.id)
        assertEquals(1.0, rSingle.selectionProbability(single[0], excludingId = 1L), 1e-9)

        // Sole-imbalance: blocked song present -> choice is null AND probability is 0.0!
        val imbalanced = listOf(song(1, plays = 0), song(2, plays = 20))
        val rImb = LeastPlayedRules(imbalanced, maxGap = 4)
        assertNull(weightedLeastPlayedChoice(imbalanced, Random(1), excludingId = 1L))
        assertEquals(0.0, rImb.selectionProbability(imbalanced[0], excludingId = 1L), 1e-9)
    }

    @Test
    fun reg4_ceI1bAndI2b_weightOverflowUnderflowNanGuardsAndSourceSongsRescope() {
        val extreme = song(1, plays = Int.MAX_VALUE)
        assertEquals(0.0, leastPlayedWeight(extreme, minViews = Int.MIN_VALUE), 0.0)
        assertEquals(0.0, leastPlayedWeight(song(2, plays = MAX_LEAST_PLAYED_DECAY_GAP + 1), minViews = 0), 0.0)
        assertTrue(leastPlayedWeight(song(3, plays = MAX_LEAST_PLAYED_DECAY_GAP), minViews = 0) > 0.0)
        assertEquals(0.0, leastPlayedWeight(song(4, plays = 5), minViews = 0, lowestRatio = Double.NaN), 0.0)
        assertEquals(0.0, leastPlayedWeight(song(5, plays = 5), minViews = 0, lowestRatio = Double.NEGATIVE_INFINITY), 0.0)
        assertTrue(leastPlayedWeight(song(6, plays = 1), minViews = 0, lowestRatio = Double.POSITIVE_INFINITY) == 0.5)

        // CE-I2b: totalWeight(moods = M2) rescopes over full sourceSongs (not M1 ∩ M2)!
        val c = listOf(
            song(1, plays = 0, moods = listOf("Chill")),
            song(2, plays = 0, moods = listOf("Hype")),
            song(3, plays = 0, moods = listOf("Hype")),
        )
        val chillRules = LeastPlayedRules(c, moods = setOf("Chill"))
        val hypeRules = LeastPlayedRules(c, moods = setOf("Hype"))
        assertEquals(hypeRules.totalWeight(), chillRules.totalWeight(moods = setOf("Hype")), 1e-9)
    }

    // ---- Runtime Loophole Probes L1–L7 & Notee.md No-Reroll Invariant ----

    @Test
    fun loopholeL1AndL6_unavailableSongRecoveryPicksEligibleNeverBlockedAndRefreshesNext() {
        // Song 1 is BLOCKED (20), Song 2 (missing) & Song 3 are eligible (0).
        val s1 = song(1, plays = 20)
        val s2 = song(2, plays = 0)
        val s3 = song(3, plays = 0)
        val recovered = recoverUnavailableSongInLeastPlayed(
            queue = listOf(s1, s2),
            queueIndex = 1,
            failedSongId = s2.id,
            previousTrackId = s1.id,
            catalogWithoutFailed = listOf(s1, s3),
            moods = emptySet(),
            maxGap = 4,
            random = Random(1),
        )
        assertFalse(recovered.noCandidate)
        assertEquals(s3.id, recovered.nextSongToPlay?.id)
        assertEquals(1, recovered.queueIndex)

        // L6: missing song at index 0 leaving 1-item queue [s2] -> reconcile populates successor [s3]!
        val cat = listOf(song(2, plays = 0), song(3, plays = 0))
        val recL6 = recoverUnavailableSongInLeastPlayed(
            queue = listOf(song(1, plays = 0), cat[0]),
            queueIndex = 0,
            failedSongId = 1L,
            previousTrackId = null,
            catalogWithoutFailed = cat,
            moods = emptySet(),
            maxGap = 4,
            random = Random(1),
        )
        assertEquals(cat[0].id, recL6.nextSongToPlay?.id)
        val refreshed = reconcileLeastPlayedNextCandidate(
            queue = recL6.queue,
            queueIndex = recL6.queueIndex,
            candidateIndex = null,
            candidateId = null,
            catalog = cat,
            rules = LeastPlayedRules(cat),
            moods = emptySet(),
            maxGap = 4,
            isCrossfading = false,
            crossfadeIncomingSong = null,
            random = Random(1),
        )
        assertEquals(2, refreshed.queue.size)
        assertEquals(cat[1].id, refreshed.queue[1].id)
    }

    @Test
    fun loopholeL3_moodQueueReconciliationPrunesOffMoodUpcomingAndFlagsCrossfadeCancel() {
        val s1 = song(1, moods = listOf("AuditMood3"))
        val s2Removed = song(2, moods = emptyList()) // tag removed!
        val s3 = song(3, moods = listOf("AuditMood3"))
        val outcome = reconcileMoodQueue(
            queue = listOf(s1, s2Removed, s3),
            queueIndex = 0,
            catalog = listOf(s1, s2Removed, s3),
            selectedMoods = setOf("AuditMood3"),
            updatedSongs = listOf(s2Removed),
            isCrossfading = true,
            crossfadeIncomingSong = s2Removed,
            random = Random(1),
        )
        assertTrue(outcome.changed)
        assertTrue(outcome.shouldCancelCrossfade)
        assertEquals(listOf(1L, 3L), outcome.queue.map { it.id })
    }

    @Test
    fun loopholeL4_catalogExpansionToImbalanceRevokesSelfRepeatCandidate() {
        val s1 = song(1, plays = 0)
        val expanded = listOf(s1, song(2, plays = 10), song(3, plays = 12))
        val rules = LeastPlayedRules(expanded, maxGap = 4)
        // Queue was [s1, s1] from prior 1-song unblocked fallback
        val refreshed = reconcileLeastPlayedNextCandidate(
            queue = listOf(s1, s1),
            queueIndex = 0,
            candidateIndex = 1,
            candidateId = s1.id,
            catalog = expanded,
            rules = rules,
            moods = emptySet(),
            maxGap = 4,
            isCrossfading = false,
            crossfadeIncomingSong = null,
            random = Random(1),
        )
        assertTrue(refreshed.changed)
        assertEquals(listOf(1L), refreshed.queue.map { it.id })
        assertNull(refreshed.candidateId)
    }

    @Test
    fun loopholeL5_restoreTrimsStaleSuffixAndAuditsBlockedTrailingEntry() {
        val s1 = song(1, plays = 0)
        val s2 = song(2, plays = 0)
        val s3Blocked = song(3, plays = 20)
        val s4 = song(4, plays = 0)
        val catalog = listOf(s1, s2, s3Blocked, s4)

        val restored = restoreQueueWithInvariants(
            restoredQueue = listOf(s1, s2, s3Blocked, s4),
            currentSongId = s1.id,
            savedQueueIndex = 0,
            shuffleMode = ShuffleMode.LEAST_PLAYED,
        )
        assertEquals(listOf(1L, 2L), restored.queue.map { it.id })
        assertEquals(0, restored.queueIndex)
        assertEquals(1, restored.candidateIndex)

        // Even if a stale trailing blocked item sits at qIdx + 1 with candidateIndex == null,
        // reconcileLeastPlayedNextCandidate MUST replace it rather than early-returning!
        val audited = reconcileLeastPlayedNextCandidate(
            queue = listOf(s1, s2, s3Blocked, s4),
            queueIndex = 1,
            candidateIndex = null,
            candidateId = null,
            catalog = catalog,
            rules = LeastPlayedRules(catalog),
            moods = emptySet(),
            maxGap = 4,
            isCrossfading = false,
            crossfadeIncomingSong = null,
            random = Random(1),
        )
        assertTrue(audited.changed)
        assertEquals(3, audited.queue.size)
        assertNotEquals(s3Blocked.id, audited.queue[2].id)
        assertTrue(LeastPlayedRules(catalog).isEligible(audited.queue[2]))
    }

    @Test
    fun loopholeL7_failedIncomingCrossfadeReplacesBrokenCandidateInShuffleAndKeepsOffPlaylist() {
        val catalog = listOf(song(1, plays = 0), song(2, plays = 0), song(3, plays = 0))
        val lpOutcome = replaceFailedCrossfadeCandidateInQueue(
            queue = listOf(catalog[0], catalog[1]),
            queueIndex = 0,
            candidateIndex = 1,
            candidateId = 2L,
            failedSongId = 2L,
            shuffleMode = ShuffleMode.LEAST_PLAYED,
            catalog = catalog,
            moods = emptySet(),
            maxGap = 4,
            random = Random(1),
        )
        assertTrue(lpOutcome.changed)
        assertEquals(3L, lpOutcome.queue[1].id)
        assertEquals(3L, lpOutcome.candidateId)

        // Sequential ShuffleMode.OFF keeps fixed playlist intact
        val offOutcome = replaceFailedCrossfadeCandidateInQueue(
            queue = catalog,
            queueIndex = 1,
            candidateIndex = null,
            candidateId = null,
            failedSongId = 3L,
            shuffleMode = ShuffleMode.OFF,
            catalog = catalog,
            moods = emptySet(),
            maxGap = 4,
            random = Random(1),
        )
        assertFalse(offOutcome.changed)
        assertEquals(3L, offOutcome.queue[2].id)
    }

    @Test
    fun noteeInvariant_doesNotRerollEligibleQueuedSuccessorAndCapsHistoryAt50() {
        val catalog = (1L..5L).map { song(it, plays = 1) }
        val rules = LeastPlayedRules(catalog)
        val first = reconcileLeastPlayedNextCandidate(
            queue = listOf(catalog[0], catalog[1]),
            queueIndex = 0,
            candidateIndex = 1,
            candidateId = 2L,
            catalog = catalog,
            rules = rules,
            moods = emptySet(),
            maxGap = 4,
            isCrossfading = false,
            crossfadeIncomingSong = null,
            random = Random(99),
        )
        assertFalse(first.changed)
        assertEquals(2L, first.queue[1].id)
        assertEquals(1, first.candidateIndex)

        // Long history > 50 gets trimmed cleanly
        val longQueue = (0 until 65).map { catalog[it % catalog.size] }
        val trimmed = restoreQueueWithInvariants(
            restoredQueue = longQueue,
            currentSongId = longQueue.last().id,
            savedQueueIndex = longQueue.lastIndex,
            shuffleMode = ShuffleMode.LEAST_PLAYED,
        )
        assertTrue(trimmed.queueIndex <= MAX_LEAST_PLAYED_HISTORY)
        assertEquals(
            3,
            resolveQueueIndex(listOf(catalog[0], catalog[1], catalog[2], catalog[0], catalog[3]), 1L, expectedIndex = null),
        )
    }

    @Test
    fun stress220Ops_mixedTransitionsNeverSelectBlockedOrOutOfMoodTrack() {
        val rng = Random(20261128)
        var catalog = (1L..54L).map { id ->
            val plays = when {
                id <= 18L -> 0
                id <= 36L -> 2
                else -> 12 // strictly blocked at maxGap=4
            }
            val moods = buildList {
                if (id <= 24L) add("Chill")
                if (id >= 19L) add("Hype")
            }
            song(id, plays = plays, moods = moods)
        }
        var mode = ShuffleMode.LEAST_PLAYED
        var moods = emptySet<String>()
        var queue = listOf(catalog[0])
        var qIdx = 0
        var cIdx: Int? = null
        var cId: Long? = null

        for (step in 0 until 240) {
            if (step % 40 == 15) {
                mode = ShuffleMode.LEAST_PLAYED_MOOD
                moods = setOf("Chill")
                queue = listOf(queue[qIdx])
                qIdx = 0; cIdx = null; cId = null
            } else if (step % 40 == 30) {
                mode = ShuffleMode.LEAST_PLAYED
                moods = emptySet()
                queue = listOf(queue[qIdx])
                qIdx = 0; cIdx = null; cId = null
            }
            val rules = LeastPlayedRules(catalog, moods = moods, maxGap = 4)
            val refreshed = reconcileLeastPlayedNextCandidate(
                queue = queue,
                queueIndex = qIdx,
                candidateIndex = cIdx,
                candidateId = cId,
                catalog = catalog,
                rules = rules,
                moods = moods,
                maxGap = 4,
                isCrossfading = false,
                crossfadeIncomingSong = null,
                random = rng,
            )
            queue = refreshed.queue
            qIdx = refreshed.queueIndex
            cIdx = refreshed.candidateIndex
            cId = refreshed.candidateId

            if (qIdx + 1 < queue.size) {
                val next = queue[qIdx + 1]
                assertTrue(
                    "step=$step invalid next ${next.id}",
                    isValidAutoLeastPlayedCandidate(next, catalog.map { it.id }.toSet(), rules, queue[qIdx].id),
                )
                qIdx++
                if (cIdx != null && qIdx >= cIdx) {
                    cIdx = null
                    cId = null
                }
                // Simulate +1 play count on transitioned song
                val cur = queue[qIdx]
                catalog = catalog.map { if (it.id == cur.id) it.copy(playCount = it.playCount + 1) else it }
                queue = queue.map { s -> catalog.first { it.id == s.id } }
            }
        }
    }
}
