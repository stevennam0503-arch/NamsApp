package com.namsapp.lab

import com.example.eight_d_pulse_player.SpatialConfigSnapshot
import com.namsapp.lab.audio.OffloadPolicy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class OffloadPolicyTest {

    @Test
    fun equalPowerGainsPreserveConstantPowerAcrossFade() {
        val (out0, in0) = OffloadPolicy.equalPowerGains(0.0)
        assertEquals(1.0f, out0, 1e-4f)
        assertEquals(0.0f, in0, 1e-4f)

        val (out1, in1) = OffloadPolicy.equalPowerGains(1.0)
        assertEquals(0.0f, out1, 1e-4f)
        assertEquals(1.0f, in1, 1e-4f)

        for (step in 0..20) {
            val p = step / 20.0
            val (o, i) = OffloadPolicy.equalPowerGains(p)
            val power = o * o + i * i
            assertTrue("Power must stay 1.0 at p=$p (got $power)", abs(power - 1.0f) < 1e-3f)
        }

        val (outEnded, inMid) = OffloadPolicy.equalPowerGains(0.5, outgoingEndedEarly = true)
        assertEquals(0f, outEnded, 1e-5f)
        assertTrue(inMid > 0.7f)
    }

    @Test
    fun midTrackOffloadRequiresScreenOffPlainAndEnoughRemainingTime() {
        assertTrue(
            OffloadPolicy.shouldEnterOffloadMidTrack(
                offloadSettingEnabled = true,
                screenOffStable = true,
                config = SpatialConfigSnapshot.OFF,
                crossfadeSeconds = 0,
                hasSegments = false,
                codecBlacklisted = false,
                remainingMs = 45_000L,
            ),
        )
        assertFalse(
            OffloadPolicy.shouldEnterOffloadMidTrack(
                offloadSettingEnabled = true,
                screenOffStable = false,
                config = SpatialConfigSnapshot.OFF,
                crossfadeSeconds = 0,
                hasSegments = false,
                codecBlacklisted = false,
                remainingMs = 45_000L,
            ),
        )
        assertFalse(
            OffloadPolicy.shouldEnterOffloadMidTrack(
                offloadSettingEnabled = true,
                screenOffStable = true,
                config = SpatialConfigSnapshot(eightDEnabled = true),
                crossfadeSeconds = 0,
                hasSegments = false,
                codecBlacklisted = false,
                remainingMs = 45_000L,
            ),
        )
        assertFalse(
            OffloadPolicy.shouldEnterOffloadMidTrack(
                offloadSettingEnabled = true,
                screenOffStable = true,
                config = SpatialConfigSnapshot(liveSpaceEnabled = true),
                crossfadeSeconds = 0,
                hasSegments = false,
                codecBlacklisted = false,
                remainingMs = 45_000L,
            ),
        )
        assertFalse(
            OffloadPolicy.shouldEnterOffloadMidTrack(
                offloadSettingEnabled = true,
                screenOffStable = true,
                config = SpatialConfigSnapshot.OFF,
                crossfadeSeconds = 4,
                hasSegments = false,
                codecBlacklisted = false,
                remainingMs = 45_000L,
            ),
        )
        assertFalse(
            OffloadPolicy.shouldEnterOffloadMidTrack(
                offloadSettingEnabled = true,
                screenOffStable = true,
                config = SpatialConfigSnapshot.OFF,
                crossfadeSeconds = 0,
                hasSegments = true,
                codecBlacklisted = false,
                remainingMs = 45_000L,
            ),
        )
        assertFalse(
            OffloadPolicy.shouldEnterOffloadMidTrack(
                offloadSettingEnabled = true,
                screenOffStable = true,
                config = SpatialConfigSnapshot.OFF,
                crossfadeSeconds = 0,
                hasSegments = false,
                codecBlacklisted = false,
                remainingMs = 8_000L,
            ),
        )
        assertNull(
            OffloadPolicy.offloadBlockReason(
                offloadSettingEnabled = true,
                screenOffStable = true,
                config = SpatialConfigSnapshot.OFF,
                crossfadeSeconds = 0,
                hasSegments = false,
                codecBlacklisted = false,
            ),
        )
    }

    @Test
    fun speedAndPitchComputationMatchesNamsAppRules() {
        val (s1, p1) = OffloadPolicy.computeSpeedAndPitch(SpatialConfigSnapshot.OFF)
        assertEquals(1.0f, s1, 1e-4f)
        assertEquals(1.0f, p1, 1e-4f)

        // Slowed 0.90x with preservePitch=false -> pitch drops to 0.90
        val (s2, p2) = OffloadPolicy.computeSpeedAndPitch(
            SpatialConfigSnapshot(liveSpaceEnabled = true, playbackSpeed = 0.90, preservePitch = false),
        )
        assertEquals(0.90f, s2, 1e-4f)
        assertEquals(0.90f, p2, 1e-4f)

        // Slowed 0.90x with preservePitch=true -> pitch stays 1.0
        val (s3, p3) = OffloadPolicy.computeSpeedAndPitch(
            SpatialConfigSnapshot(liveSpaceEnabled = true, playbackSpeed = 0.90, preservePitch = true),
        )
        assertEquals(0.90f, s3, 1e-4f)
        assertEquals(1.0f, p3, 1e-4f)

        // +12 semitones doubles pitch
        val (_, pOct) = OffloadPolicy.computeSpeedAndPitch(
            SpatialConfigSnapshot(pitchSemitones = 12.0, preservePitch = true),
        )
        assertEquals(2.0f, pOct, 1e-3f)
    }

    @Test
    fun startTrackOnOffloadIgnoresRemainingTimeAndRespectsBlacklist() {
        assertTrue(
            OffloadPolicy.shouldStartTrackOnOffload(
                offloadSettingEnabled = true,
                screenOffStable = true,
                config = SpatialConfigSnapshot.OFF,
                crossfadeSeconds = 0,
                hasSegments = false,
                codecBlacklisted = false,
            ),
        )
        assertFalse(
            OffloadPolicy.shouldStartTrackOnOffload(
                offloadSettingEnabled = true,
                screenOffStable = true,
                config = SpatialConfigSnapshot.OFF,
                crossfadeSeconds = 0,
                hasSegments = false,
                codecBlacklisted = true,
            ),
        )
        assertEquals(
            "settingDisabled",
            OffloadPolicy.offloadBlockReason(
                offloadSettingEnabled = false,
                screenOffStable = true,
                config = SpatialConfigSnapshot.OFF,
                crossfadeSeconds = 0,
                hasSegments = false,
                codecBlacklisted = false,
            ),
        )
        assertEquals(
            "sleepTimerActive",
            OffloadPolicy.offloadBlockReason(
                offloadSettingEnabled = true,
                screenOffStable = true,
                config = SpatialConfigSnapshot.OFF,
                crossfadeSeconds = 0,
                hasSegments = false,
                codecBlacklisted = false,
                sleepTimerActive = true,
            ),
        )
        assertTrue(OffloadPolicy.HANDOFF_LEAD_MS > OffloadPolicy.MICRO_CROSSFADE_DURATION_MS)
        assertTrue(OffloadPolicy.HANDOFF_UNPAUSE_ADVANCE_MS in 5L..40L)
    }
}
