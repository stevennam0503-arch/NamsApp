package com.namsapp.lab

import com.example.eight_d_pulse_player.SpatialLiveRoomPreset
import com.example.eight_d_pulse_player.SpatialOutputProfile
import com.example.eight_d_pulse_player.SpatialPatternKind
import com.namsapp.lab.domain.AppSettings
import com.namsapp.lab.domain.LeastPlayedExceptionTier
import com.namsapp.lab.domain.LeastPlayedRules
import com.namsapp.lab.domain.Song
import com.namsapp.lab.domain.SongSpatialPreset
import com.namsapp.lab.domain.SongSpatialSegment
import com.namsapp.lab.domain.activeLyricLineIndex
import com.namsapp.lab.domain.buildSpatialConfigSnapshot
import com.namsapp.lab.domain.initialCountForJoin
import com.namsapp.lab.domain.normalizeAppSettings
import com.namsapp.lab.domain.normalizeSegments
import com.namsapp.lab.domain.normalizeVietnameseSearch
import com.namsapp.lab.domain.parseArtistTitleFromFilename
import com.namsapp.lab.domain.parseFlacLyrics
import com.namsapp.lab.domain.parseId3Lyrics
import com.namsapp.lab.domain.parseLrc
import com.namsapp.lab.domain.parseMp4Lyrics
import com.namsapp.lab.domain.parseOggLyrics
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.charset.StandardCharsets

class LeastPlayedAndPresetTest {

    private fun song(
        id: Long,
        plays: Int,
        tags: List<String> = emptyList(),
        offsets: Map<String, Int> = emptyMap(),
        exception: Boolean = false,
        tier: LeastPlayedExceptionTier = if (exception) LeastPlayedExceptionTier.MIN_VIEWS else LeastPlayedExceptionTier.NONE,
    ) = Song(
        id = id,
        title = "Song $id",
        artist = "Artist",
        durationMs = 200_000L,
        path = "/music/song_$id.mp3",
        playCount = plays,
        moodTags = tags,
        tagOffsets = offsets,
        leastPlayedExceptionTier = tier,
    )

    @Test
    fun threeTierExceptionsOnReal920SongLibraryMatchExactMathAndEliminateSpikes() {
        fun buildLibrary(excTier: LeastPlayedExceptionTier): List<Song> = buildList {
            var nextId = 1L
            // 6 exception songs with high play count (50 views)
            repeat(6) { add(song(nextId++, plays = 50, tier = excTier)) }
            // 14 regular songs at minViews = 10
            repeat(14) { add(song(nextId++, plays = 10)) }
            // 900 regular songs distributed across +1, +2, +3 (300 each)
            repeat(300) { add(song(nextId++, plays = 11)) }
            repeat(300) { add(song(nextId++, plays = 12)) }
            repeat(300) { add(song(nextId++, plays = 13)) }
        }

        // Tier 1 (min + 1): weight == 0.5 * (14 / 914), combined 6-song share ~0.27% (zero spike!)
        val t1Songs = buildLibrary(LeastPlayedExceptionTier.MIN_PLUS_ONE)
        val t1Rules = LeastPlayedRules(t1Songs, maxGap = 3)
        val expectedT1Weight = 0.5 * (14.0 / 914.0)
        assertEquals(expectedT1Weight, t1Rules.weightOf(t1Songs[0]), 1e-12)
        val t1CombinedProb = t1Songs.take(6).sumOf { t1Rules.selectionProbability(it) }
        assertTrue("Tier 1 combined share should stay ~0.27%, got $t1CombinedProb", t1CombinedProb in 0.0020..0.0035)

        // Tier 2 (regular average): exact invariant fair share = 6 / 920 (~0.652%) regardless of lowestRatio!
        val t2Songs = buildLibrary(LeastPlayedExceptionTier.REGULAR_AVERAGE)
        val t2Rules = LeastPlayedRules(t2Songs, maxGap = 3)
        assertEquals(t2Rules.regularAverageWeight, t2Rules.weightOf(t2Songs[0]), 1e-12)
        val t2CombinedProb = t2Songs.take(6).sumOf { t2Rules.selectionProbability(it) }
        assertEquals(6.0 / 920.0, t2CombinedProb, 1e-9)

        // Tier 3 (min views legacy): weight == 1.0, combined share ~26.2%
        val t3Songs = buildLibrary(LeastPlayedExceptionTier.MIN_VIEWS)
        val t3Rules = LeastPlayedRules(t3Songs, maxGap = 3)
        assertEquals(1.0, t3Rules.weightOf(t3Songs[0]), 1e-12)
        val t3CombinedProb = t3Songs.take(6).sumOf { t3Rules.selectionProbability(it) }
        assertTrue("Tier 3 legacy combined share should be ~26%, got $t3CombinedProb", t3CombinedProb > 0.20)

        // Strict monotonic tier ordering: 0 < T1 < T2 <= T3 == 1.0
        assertTrue(t1Rules.weightOf(t1Songs[0]) < t2Rules.weightOf(t2Songs[0]))
        assertTrue(t2Rules.weightOf(t2Songs[0]) <= t3Rules.weightOf(t3Songs[0]))
    }

    @Test
    fun threeTierExceptionInvariantsHoldAcrossLowPlayAllExceptionAndDbRoundTrip() {
        // DB value round-trip (schema v12 compatible)
        assertEquals(LeastPlayedExceptionTier.NONE, LeastPlayedExceptionTier.fromDbValue(-1))
        assertEquals(LeastPlayedExceptionTier.NONE, LeastPlayedExceptionTier.fromDbValue(0))
        assertEquals(LeastPlayedExceptionTier.MIN_PLUS_ONE, LeastPlayedExceptionTier.fromDbValue(1))
        assertEquals(LeastPlayedExceptionTier.REGULAR_AVERAGE, LeastPlayedExceptionTier.fromDbValue(2))
        assertEquals(LeastPlayedExceptionTier.MIN_VIEWS, LeastPlayedExceptionTier.fromDbValue(3))
        assertEquals(LeastPlayedExceptionTier.MIN_VIEWS, LeastPlayedExceptionTier.fromDbValue(99))

        // Low-play exception (eff <= minViews) is NEVER penalized below minViews (1.0)
        val lowExc = song(1, plays = 2, tier = LeastPlayedExceptionTier.MIN_PLUS_ONE)
        val highExcT1 = song(2, plays = 500, tier = LeastPlayedExceptionTier.MIN_PLUS_ONE)
        val highExcT2 = song(3, plays = 500, tier = LeastPlayedExceptionTier.REGULAR_AVERAGE)
        val highExcT3 = song(4, plays = 500, tier = LeastPlayedExceptionTier.MIN_VIEWS)
        val regMin = song(5, plays = 5)
        val regPlus1 = song(6, plays = 6)
        val regPlus2 = song(7, plays = 7)
        val regBlocked = song(8, plays = 500)
        val rules = LeastPlayedRules(
            listOf(lowExc, highExcT1, highExcT2, highExcT3, regMin, regPlus1, regPlus2, regBlocked),
            maxGap = 3,
        )

        assertTrue(rules.isEligible(lowExc))
        assertTrue(rules.isEligible(highExcT1))
        assertTrue(rules.isEligible(highExcT2))
        assertTrue(rules.isEligible(highExcT3))
        assertTrue(rules.isBlocked(regBlocked))

        assertEquals(1.0, rules.weightOf(lowExc), 1e-12)
        assertEquals(rules.weightOf(regPlus1), rules.weightOf(highExcT1), 1e-12)
        assertEquals(rules.regularAverageWeight, rules.weightOf(highExcT2), 1e-12)
        assertEquals(1.0, rules.weightOf(highExcT3), 1e-12)
        assertTrue(rules.weightOf(highExcT1) < rules.weightOf(highExcT2))
        assertTrue(rules.weightOf(highExcT2) < rules.weightOf(highExcT3))

        // previewTierProbability steadyStateOverMin differentiates all 3 tiers even on a minViews song
        val p1 = rules.previewTierProbability(regMin, LeastPlayedExceptionTier.MIN_PLUS_ONE, steadyStateOverMin = true)
        val p2 = rules.previewTierProbability(regMin, LeastPlayedExceptionTier.REGULAR_AVERAGE, steadyStateOverMin = true)
        val p3 = rules.previewTierProbability(regMin, LeastPlayedExceptionTier.MIN_VIEWS, steadyStateOverMin = true)
        assertTrue("Expected 0 < p1 ($p1) < p2 ($p2) < p3 ($p3)", p1 > 0.0 && p1 < p2 && p2 < p3)

        // All-exception library (0 regular songs) still stays strictly positive and selectable
        val allExc = listOf(
            song(10, plays = 5, tier = LeastPlayedExceptionTier.MIN_PLUS_ONE),
            song(11, plays = 5, tier = LeastPlayedExceptionTier.REGULAR_AVERAGE),
            song(12, plays = 5, tier = LeastPlayedExceptionTier.MIN_VIEWS),
        )
        val allExcRules = LeastPlayedRules(allExc, maxGap = 4)
        assertTrue(allExcRules.weightOf(allExc[0]) > 0.0)
        assertTrue(allExcRules.weightOf(allExc[1]) > 0.0)
        assertTrue(allExcRules.weightOf(allExc[2]) > 0.0)
        assertEquals(1.0, allExc.sumOf { allExcRules.selectionProbability(it) }, 1e-9)
    }

    @Test
    fun leastPlayedSoleImbalanceAndRescueMatchesFlutterRules() {
        val songs = listOf(
            song(1, plays = 0),
            song(2, plays = 10),
            song(3, plays = 12),
        )
        val rules = LeastPlayedRules(songs, maxGap = 4)
        assertEquals(0, rules.minViews)
        assertEquals(4, rules.threshold)
        assertEquals(2, rules.blockedSongs.size)

        val sole = rules.soleImbalanceSong()
        assertNotNull(sole)
        assertEquals(1L, sole!!.id)

        val rescued = rules.rescuePlayCounts(setOf(1L))
        assertEquals(8, rescued[1L]) // maxViews (12) - maxGap (4) = 8

        val released = rules.releasePlayCounts(setOf(2L, 3L))
        assertEquals(4, released[2L])
        assertEquals(4, released[3L])
    }

    @Test
    fun perMoodOffsetAndInitialJoinCountWorkAccurately() {
        val s1 = song(1, plays = 10, tags = listOf("Chill"), offsets = mapOf("Chill" to -6))
        val s2 = song(2, plays = 5, tags = listOf("Chill"))
        assertEquals(4, s1.effectivePlayCount(setOf("chill")))
        assertEquals(10, s1.effectivePlayCount(emptySet()))

        val rules = LeastPlayedRules(listOf(s1, s2), moods = setOf("Chill"), maxGap = 4)
        assertEquals(4, rules.minViews)
        assertFalse(rules.isBlocked(s2))

        assertEquals(4, initialCountForJoin(playCount = 0, referenceEffectiveCounts = listOf(4, 9)))
        assertEquals(5, initialCountForJoin(playCount = 7, referenceEffectiveCounts = listOf(4, 9)))
    }

    @Test
    fun songSpatialPresetJsonRoundTripMatchesFlutterSchema() {
        val original = SongSpatialPreset(
            eightDEnabled = true,
            spatialPattern = SpatialPatternKind.FSZ,
            playbackSpeed = 1.0,
            pitchSemitones = -2.0,
            segments = listOf(
                SongSpatialSegment(
                    startMs = 15_000L,
                    endMs = 45_000L,
                    liveSpaceEnabled = true,
                    liveSpacePreset = SpatialLiveRoomPreset.SLOWED_REVERB,
                    playbackSpeed = 0.90,
                ),
            ),
        )
        val json = original.toJson().toString()
        val parsed = SongSpatialPreset.fromJsonString(json)
        assertNotNull(parsed)
        assertEquals(true, parsed!!.eightDEnabled)
        assertEquals(SpatialPatternKind.FSZ, parsed.spatialPattern)
        assertEquals(-2.0, parsed.pitchSemitones!!, 1e-4)
        assertEquals(1, parsed.segments.size)
        assertEquals(15_000L, parsed.segments[0].startMs)
        assertEquals(SpatialLiveRoomPreset.SLOWED_REVERB, parsed.segments[0].liveSpacePreset)
        assertNotNull(parsed.segmentAt(20_000L))
    }

    @Test
    fun vietnameseSearchAndLrcParserWorkCleanly() {
        assertEquals("mot ngay mai mai", normalizeVietnameseSearch("Một Ngày Mãi Mãi"))
        assertEquals("dao nay", normalizeVietnameseSearch("Dạo Này"))

        val parsedName = parseArtistTitleFromFilename("MCK - Chỉ Một Đêm Nữa Thôi [dQw4w9WgXcQ]")
        assertNotNull(parsedName)
        assertEquals("MCK", parsedName!!.artist)
        assertEquals("Chỉ Một Đêm Nữa Thôi", parsedName.title)

        val lrc = parseLrc("[00:10.50]Line A\n[00:25.00]Line B")
        assertEquals(2, lrc.size)
        assertEquals(10_500L, lrc[0].atMs)
        assertEquals(0, activeLyricLineIndex(lrc, 12_000L))
        assertEquals(1, activeLyricLineIndex(lrc, 30_000L))
    }

    @Test
    fun buildSpatialConfigSnapshotAppliesSongPresetAndActiveSegment() {
        val preset = SongSpatialPreset(
            eightDEnabled = false,
            liveSpaceEnabled = false,
            segments = listOf(
                SongSpatialSegment(
                    startMs = 20_000L,
                    endMs = 50_000L,
                    eightDEnabled = true,
                    spatialPattern = SpatialPatternKind.WILD_BREEZE,
                ),
            ),
        )
        val track = song(9, plays = 2).copy(spatialPreset = preset)
        val base = com.namsapp.lab.domain.AppSettings(eightDEnabled = false, liveSpaceEnabled = false)

        val before = com.namsapp.lab.domain.buildSpatialConfigSnapshot(base, track, positionMs = 5_000L)
        assertTrue(before.isPlainPlayback)

        val inside = com.namsapp.lab.domain.buildSpatialConfigSnapshot(base, track, positionMs = 30_000L)
        assertTrue(inside.eightDEnabled)
        assertEquals(SpatialPatternKind.WILD_BREEZE, inside.spatialPattern)
        assertFalse(inside.isPlainPlayback)

        val after = buildSpatialConfigSnapshot(base, track, positionMs = 55_000L)
        assertTrue(after.isPlainPlayback)
    }

    @Test
    fun normalizeAppSettingsEnforcesCarTwsAndMutualExclusionParity() {
        val carRaw = AppSettings(
            eightDEnabled = true,
            liveSpaceEnabled = true,
            outputProfile = SpatialOutputProfile.CAR,
            orbitSpeedSeconds = 7,
            orbitRadius = 2.8,
            panWidth = 0.95,
        )
        val carNorm = normalizeAppSettings(carRaw)
        assertTrue(carNorm.eightDEnabled)
        assertFalse(carNorm.liveSpaceEnabled)
        assertEquals(24, carNorm.orbitSpeedSeconds)
        assertEquals(1.5, carNorm.orbitRadius, 1e-4)
        assertEquals(0.6, carNorm.panWidth, 1e-4)

        // TWS panWidth is NOT force-clamped in normalizeAppSettings (parity with nam.apk so Wild Breeze / FSZ use full width)
        val twsRaw = AppSettings(
            outputProfile = SpatialOutputProfile.TWS,
            panWidth = 0.85,
        )
        val twsNorm = normalizeAppSettings(twsRaw)
        assertEquals(0.85, twsNorm.panWidth, 1e-4)
    }

    @Test
    fun songSpatialPresetMatchesAndNormalizeSegmentsWorkAccurately() {
        val settings = AppSettings(
            eightDEnabled = true,
            liveSpaceEnabled = false,
            spatialPattern = SpatialPatternKind.WILD_BREEZE,
            orbitSpeedSeconds = 11,
            orbitRadius = 1.4,
            spatialDepth = 0.85,
            panWidth = 0.80,
            warmth = 1.2,
        )
        val preset = SongSpatialPreset(
            eightDEnabled = true,
            liveSpaceEnabled = false,
            spatialPattern = SpatialPatternKind.WILD_BREEZE,
            orbitSpeedSeconds = 11,
            orbitRadius = 1.4,
            spatialDepth = 0.85,
            panWidth = 0.80,
            warmth = 1.2,
        )
        assertTrue(preset.matches(settings, eightDEnabled = true, liveSpaceEnabled = false))
        assertFalse(preset.matches(settings.copy(orbitSpeedSeconds = 12), eightDEnabled = true, liveSpaceEnabled = false))
        assertFalse(preset.matches(settings, eightDEnabled = true, liveSpaceEnabled = false, pitchSemitones = 1.0))

        val trimmed = normalizeSegments(
            listOf(
                SongSpatialSegment(startMs = 30_000L, endMs = 60_000L, eightDEnabled = true),
                SongSpatialSegment(startMs = 10_000L, endMs = 45_000L, liveSpaceEnabled = true),
                SongSpatialSegment(startMs = 10_000L, endMs = 50_000L, eightDEnabled = true), // duplicate startMs deduped!
            ),
        )
        assertEquals(2, trimmed.size)
        assertEquals(10_000L, trimmed[0].startMs)
        assertEquals(30_000L, trimmed[0].endMs)
        assertTrue(trimmed[0].eightDEnabled)
        assertEquals(30_000L, trimmed[1].startMs)
        assertEquals(60_000L, trimmed[1].endMs)
    }

    @Test
    fun stripYouTubeIdSuffixRemovesElevenCharIdsButPreservesNormalTags() {
        assertEquals(
            "So Long (Full Song)",
            com.namsapp.lab.domain.stripYouTubeIdSuffix("So Long (Full Song) [ew4Y22J_p8s]"),
        )
        assertEquals(
            "Ocean Eyes [Live]",
            com.namsapp.lab.domain.stripYouTubeIdSuffix("Ocean Eyes [Live]"),
        )
        assertEquals(
            "Deep Blue [Remaster]",
            com.namsapp.lab.domain.stripYouTubeIdSuffix("Deep Blue [Remaster]"),
        )
        assertEquals(
            "[ew4Y22J_p8s]",
            com.namsapp.lab.domain.stripYouTubeIdSuffix("[ew4Y22J_p8s]"),
        )
    }

    @Test
    fun embeddedFlacMp4OggAndId3SyltMsLyricsParsersExtractCleanly() {
        // Synthetic FLAC stream with VORBIS_COMMENT block containing LYRICS=...
        val vendor = "NamsTest".toByteArray(StandardCharsets.UTF_8)
        val comment = "LYRICS=[00:05.00]Hello Ocean\n[00:12.50]Deep Blue".toByteArray(StandardCharsets.UTF_8)
        val vorbis = ByteArrayOutputStream().apply {
            write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(vendor.size).array())
            write(vendor)
            write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(1).array())
            write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(comment.size).array())
            write(comment)
        }.toByteArray()
        val flac = ByteArrayOutputStream().apply {
            write("fLaC".toByteArray(StandardCharsets.ISO_8859_1))
            write(0x80 or 4) // last block + VORBIS_COMMENT
            write((vorbis.size shr 16) and 0xFF)
            write((vorbis.size shr 8) and 0xFF)
            write(vorbis.size and 0xFF)
            write(vorbis)
        }.toByteArray()
        val flacLines = parseFlacLyrics(flac)
        assertEquals(2, flacLines.size)
        assertEquals(5_000L, flacLines[0].atMs)
        assertEquals("Hello Ocean", flacLines[0].text)
        assertEquals(12_500L, flacLines[1].atMs)

        // Synthetic OGG Opus stream with OpusTags comment
        val oggOpus = ByteArrayOutputStream().apply {
            write("OggS".toByteArray(StandardCharsets.ISO_8859_1))
            write(ByteArray(24))
            write("OpusTags".toByteArray(StandardCharsets.ISO_8859_1))
            write(vorbis)
        }.toByteArray()
        val oggLines = parseOggLyrics(oggOpus)
        assertEquals(2, oggLines.size)
        assertEquals("Deep Blue", oggLines[1].text)

        // Synthetic ID3v2.3 SYLT frame with spec timestampFormat=2 (milliseconds)
        val syltPayload = ByteArrayOutputStream().apply {
            write(3) // UTF-8
            write("eng".toByteArray(StandardCharsets.ISO_8859_1))
            write(2) // milliseconds per ID3v2 spec
            write(1) // lyrics content type
            write(0) // empty description terminator
            write("Sync Line".toByteArray(StandardCharsets.UTF_8))
            write(0)
            write(ByteBuffer.allocate(4).order(ByteOrder.BIG_ENDIAN).putInt(8500).array())
        }.toByteArray()
        val id3Size = 10 + syltPayload.size
        val id3 = ByteArrayOutputStream().apply {
            write("ID3".toByteArray(StandardCharsets.ISO_8859_1))
            write(3); write(0); write(0)
            write((id3Size shr 21) and 0x7F); write((id3Size shr 14) and 0x7F)
            write((id3Size shr 7) and 0x7F); write(id3Size and 0x7F)
            write("SYLT".toByteArray(StandardCharsets.ISO_8859_1))
            write(ByteBuffer.allocate(4).order(ByteOrder.BIG_ENDIAN).putInt(syltPayload.size).array())
            write(0); write(0)
            write(syltPayload)
        }.toByteArray()
        val syltLines = parseId3Lyrics(id3)
        assertEquals(1, syltLines.size)
        assertEquals(8_500L, syltLines[0].atMs)
        assertEquals("Sync Line", syltLines[0].text)

        // Synthetic MP4/M4A payload with ©lyr -> data atom
        val lyricBytes = "Wave one\nWave two".toByteArray(StandardCharsets.UTF_8)
        val dataSize = 16 + lyricBytes.size
        val lyrSize = 8 + dataSize
        val mp4 = ByteArrayOutputStream().apply {
            write(ByteArray(12)) // leading header padding
            write(ByteBuffer.allocate(4).order(ByteOrder.BIG_ENDIAN).putInt(lyrSize).array())
            write(byteArrayOf(0xA9.toByte(), 'l'.code.toByte(), 'y'.code.toByte(), 'r'.code.toByte()))
            write(ByteBuffer.allocate(4).order(ByteOrder.BIG_ENDIAN).putInt(dataSize).array())
            write("data".toByteArray(StandardCharsets.ISO_8859_1))
            write(ByteArray(8)) // type + locale
            write(lyricBytes)
        }.toByteArray()
        val mp4Lines = parseMp4Lyrics(mp4)
        assertEquals(2, mp4Lines.size)
        assertEquals("Wave one", mp4Lines[0].text)
        assertEquals("Wave two", mp4Lines[1].text)
    }

    @Test
    fun midSongEffectSwitchReconcilesPreloadedNextTrackAndPreventsRevertOnAutoAdvance() {
        val song2 = song(2L, plays = 0)
        // Song 1 started with Effect 1 (8D FSZ) -> Song 2 preloaded with Effect 1.
        val effect1Settings = normalizeAppSettings(
            AppSettings(
                eightDEnabled = true,
                liveSpaceEnabled = false,
                spatialPattern = SpatialPatternKind.FSZ,
            ),
        )
        val preloadedEffect1 = buildSpatialConfigSnapshot(effect1Settings, song = song2, useLiveSettingsDirectly = false)
        assertTrue(preloadedEffect1.eightDEnabled)
        assertFalse(preloadedEffect1.liveSpaceEnabled)
        assertEquals(SpatialPatternKind.FSZ, preloadedEffect1.spatialPattern)

        // Halfway through Song 1, user switches to Effect 2 (Live Space: Live Hall).
        val effect2Settings = normalizeAppSettings(
            effect1Settings.withLiveSpacePreset(SpatialLiveRoomPreset.LIVE_HALL).copy(
                eightDEnabled = false,
                liveSpaceEnabled = true,
            ),
        )
        val updatedEffect2 = buildSpatialConfigSnapshot(effect2Settings, song = song2, useLiveSettingsDirectly = false)
        assertFalse(updatedEffect2.eightDEnabled)
        assertTrue(updatedEffect2.liveSpaceEnabled)
        assertEquals(SpatialLiveRoomPreset.LIVE_HALL, updatedEffect2.liveSpacePreset)

        // If auto-transition happened with stale Effect 1 on processor while UI expects Effect 2,
        // reconciliation MUST trigger and switch DSP back to Effect 2!
        assertTrue(
            com.namsapp.lab.audio.DualPathAudioEngine.needsSpatialReconciliation(
                activeIsOffload = false,
                currentConfig = preloadedEffect1,
                processorConfig = preloadedEffect1,
                targetConfig = updatedEffect2,
            ),
        )

        // Once preloadedNextTrack was refreshed to Effect 2, auto-transition matches 1:1 -> zero-cost no-op!
        assertFalse(
            com.namsapp.lab.audio.DualPathAudioEngine.needsSpatialReconciliation(
                activeIsOffload = false,
                currentConfig = updatedEffect2,
                processorConfig = updatedEffect2,
                targetConfig = updatedEffect2,
            ),
        )

        // Even if active deck was still on Offload Pure (Plain) when transitioning to Effect 2,
        // reconciliation MUST trigger to exit Offload into PCM Spatial!
        assertTrue(
            com.namsapp.lab.audio.DualPathAudioEngine.needsSpatialReconciliation(
                activeIsOffload = true,
                currentConfig = com.example.eight_d_pulse_player.SpatialConfigSnapshot.OFF,
                processorConfig = null,
                targetConfig = updatedEffect2,
            ),
        )

        // Plain -> Plain on Offload Pure stays a zero-cost no-op (preserving Deep Sleep!).
        assertFalse(
            com.namsapp.lab.audio.DualPathAudioEngine.needsSpatialReconciliation(
                activeIsOffload = true,
                currentConfig = com.example.eight_d_pulse_player.SpatialConfigSnapshot.OFF,
                processorConfig = null,
                targetConfig = com.example.eight_d_pulse_player.SpatialConfigSnapshot.OFF,
            ),
        )
    }
}
