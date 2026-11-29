package com.namsapp.lab.domain

import com.example.eight_d_pulse_player.SpatialCarSeat
import com.example.eight_d_pulse_player.SpatialConfigSnapshot
import com.example.eight_d_pulse_player.SpatialLiveRoomPreset
import com.example.eight_d_pulse_player.SpatialLiveTonePreset
import com.example.eight_d_pulse_player.SpatialOutputProfile
import com.example.eight_d_pulse_player.SpatialPatternKind
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.abs

fun normalizeAppSettings(value: AppSettings): AppSettings {
    var normalized = if (value.eightDEnabled && value.liveSpaceEnabled) {
        value.copy(liveSpaceEnabled = false)
    } else {
        value
    }
    if (normalized.outputProfile == SpatialOutputProfile.CAR) {
        normalized = normalized.copy(
            orbitSpeedSeconds = if (normalized.orbitSpeedSeconds < 12) 24 else normalized.orbitSpeedSeconds,
            orbitRadius = if (normalized.orbitRadius < 0.1) 0.8 else normalized.orbitRadius.coerceIn(0.1, 1.5),
            panWidth = if (normalized.panWidth <= 0.0) 0.35 else normalized.panWidth.coerceIn(0.0, 0.6),
            warmth = normalized.warmth.coerceIn(-3.0, 3.0),
        )
    }
    return normalized.copy(
        minimumDurationSeconds = normalized.minimumDurationSeconds.coerceIn(0, 3600),
        leastPlayedMaxGap = normalized.leastPlayedMaxGap.coerceIn(MIN_LEAST_PLAYED_MAX_GAP, MAX_LEAST_PLAYED_MAX_GAP),
        orbitSpeedSeconds = normalized.orbitSpeedSeconds.coerceIn(1, 120),
        orbitRadius = normalized.orbitRadius.coerceIn(0.1, 5.0),
        spatialDepth = normalized.spatialDepth.coerceIn(0.0, 1.0),
        panWidth = normalized.panWidth.coerceIn(0.0, 1.0),
        warmth = normalized.warmth.coerceIn(-3.0, 3.0),
        liveSpaceWidth = normalized.liveSpaceWidth.coerceIn(0.0, 1.0),
        liveSpaceDepth = normalized.liveSpaceDepth.coerceIn(0.0, 1.0),
        liveSpaceSpeed = normalized.liveSpaceSpeed.coerceIn(LIVE_SPACE_MIN_SPEED, LIVE_SPACE_MAX_SPEED),
        crossfadeSeconds = normalized.crossfadeSeconds.coerceIn(0, 12),
    )
}

fun normalizeSegments(segments: List<SongSpatialSegment>): List<SongSpatialSegment> {
    if (segments.isEmpty()) return emptyList()
    // Deduplicate identical startMs (keeping latest) so exported JSON NEVER triggers ArgumentError in `nam.apk`!
    val deduped = LinkedHashMap<Long, SongSpatialSegment>()
    for (seg in segments.sortedBy { it.startMs }) {
        deduped[seg.startMs.coerceAtLeast(0L)] = seg.copy(startMs = seg.startMs.coerceAtLeast(0L))
    }
    val sorted = deduped.values.toMutableList()
    for (i in 1 until sorted.size) {
        val prev = sorted[i - 1]
        val cur = sorted[i]
        if (prev.endMs == null || prev.endMs > cur.startMs) {
            sorted[i - 1] = prev.copy(endMs = cur.startMs)
        }
    }
    return sorted
}

data class SongSpatialSegment(
    val startMs: Long,
    val endMs: Long? = null,
    val eightDEnabled: Boolean = false,
    val liveSpaceEnabled: Boolean = false,
    val pitchSemitones: Double = 0.0,
    val playbackSpeed: Double = 1.0,
    val liveSpacePreservePitch: Boolean = false,
    val outputProfile: SpatialOutputProfile = SpatialOutputProfile.AUTO,
    val carSeatPosition: SpatialCarSeat = SpatialCarSeat.CENTER,
    val spatialPattern: SpatialPatternKind = SpatialPatternKind.ORBIT,
    val orbitSpeedSeconds: Int = 7,
    val orbitRadius: Double = 1.0,
    val spatialDepth: Double = 1.0,
    val panWidth: Double = 0.85,
    val warmth: Double = 0.0,
    val liveSpacePreset: SpatialLiveRoomPreset = SpatialLiveRoomPreset.LIVE_HALL,
    val liveSpaceTone: SpatialLiveTonePreset = SpatialLiveTonePreset.BALANCED,
    val liveSpaceWidth: Double = DEFAULT_LIVE_SPACE_WIDTH,
    val liveSpaceDepth: Double = DEFAULT_LIVE_SPACE_DEPTH,
) {
    val effectiveLiveSpace: Boolean get() = liveSpaceEnabled && !eightDEnabled

    fun toJson(): JSONObject = JSONObject().apply {
        put("startMs", startMs)
        put("endMs", endMs ?: JSONObject.NULL)
        put("eightDEnabled", eightDEnabled)
        put("liveSpaceEnabled", effectiveLiveSpace)
        put("pitchSemitones", pitchSemitones)
        put("playbackSpeed", playbackSpeed)
        put("liveSpacePreservePitch", liveSpacePreservePitch)
        put("outputProfile", outputProfile.toWireName())
        put("carSeatPosition", carSeatPosition.toWireName())
        put("spatialPattern", spatialPattern.toWireName())
        put("orbitSpeedSeconds", orbitSpeedSeconds)
        put("orbitRadius", orbitRadius)
        put("spatialDepth", spatialDepth)
        put("panWidth", panWidth)
        put("warmth", warmth)
        put("liveSpacePreset", liveSpacePreset.toWireName())
        put("liveSpaceTone", liveSpaceTone.toWireName())
        put("liveSpaceWidth", liveSpaceWidth)
        put("liveSpaceDepth", liveSpaceDepth)
    }

    companion object {
        fun fromJson(obj: JSONObject): SongSpatialSegment {
            val start = obj.optLong("startMs", 0L).coerceAtLeast(0L)
            val end = if (obj.isNull("endMs")) null else obj.optLong("endMs", -1L).takeIf { it > start }
            val eightD = obj.optBoolean("eightDEnabled", false)
            val liveSpace = obj.optBoolean("liveSpaceEnabled", false) && !eightD
            return SongSpatialSegment(
                startMs = start,
                endMs = end,
                eightDEnabled = eightD,
                liveSpaceEnabled = liveSpace,
                pitchSemitones = obj.optDouble("pitchSemitones", 0.0).coerceIn(-12.0, 12.0),
                playbackSpeed = obj.optDouble("playbackSpeed", 1.0).coerceIn(LIVE_SPACE_MIN_SPEED, LIVE_SPACE_MAX_SPEED),
                liveSpacePreservePitch = obj.optBoolean("liveSpacePreservePitch", false),
                outputProfile = SpatialOutputProfile.fromWireName(obj.optString("outputProfile", "auto")),
                carSeatPosition = SpatialCarSeat.fromWireName(obj.optString("carSeatPosition", "center")),
                spatialPattern = SpatialPatternKind.fromWireName(obj.optString("spatialPattern", "orbit")),
                orbitSpeedSeconds = obj.optInt("orbitSpeedSeconds", 7).coerceIn(1, 120),
                orbitRadius = obj.optDouble("orbitRadius", 1.0).coerceIn(0.1, 20.0),
                spatialDepth = obj.optDouble("spatialDepth", 1.0).coerceIn(0.0, 1.0),
                panWidth = obj.optDouble("panWidth", 0.85).coerceIn(0.0, 1.0),
                warmth = obj.optDouble("warmth", 0.0).coerceIn(-3.0, 3.0),
                liveSpacePreset = SpatialLiveRoomPreset.fromWireName(obj.optString("liveSpacePreset", "liveHall")),
                liveSpaceTone = SpatialLiveTonePreset.fromWireName(obj.optString("liveSpaceTone", "balanced")),
                liveSpaceWidth = obj.optDouble("liveSpaceWidth", DEFAULT_LIVE_SPACE_WIDTH).coerceIn(0.0, 1.0),
                liveSpaceDepth = obj.optDouble("liveSpaceDepth", DEFAULT_LIVE_SPACE_DEPTH).coerceIn(0.0, 1.0),
            )
        }
    }
}

data class SongSpatialPreset(
    val eightDEnabled: Boolean? = null,
    val liveSpaceEnabled: Boolean? = null,
    val playbackSpeed: Double? = null,
    val pitchSemitones: Double? = null,
    val outputProfile: SpatialOutputProfile? = null,
    val carSeatPosition: SpatialCarSeat? = null,
    val spatialPattern: SpatialPatternKind? = null,
    val orbitSpeedSeconds: Int? = null,
    val orbitRadius: Double? = null,
    val spatialDepth: Double? = null,
    val panWidth: Double? = null,
    val warmth: Double? = null,
    val liveSpacePreset: SpatialLiveRoomPreset? = null,
    val liveSpaceTone: SpatialLiveTonePreset? = null,
    val liveSpaceWidth: Double? = null,
    val liveSpaceDepth: Double? = null,
    val liveSpaceSpeed: Double? = null,
    val liveSpacePreservePitch: Boolean? = null,
    val segments: List<SongSpatialSegment> = emptyList(),
) {
    val hasPitchAutomation: Boolean
        get() = abs(pitchSemitones ?: 0.0) >= 0.01 ||
            (liveSpacePreservePitch == true && abs((playbackSpeed ?: 1.0) - 1.0) >= 0.01) ||
            segments.any {
                abs(it.pitchSemitones) >= 0.01 ||
                    (it.liveSpacePreservePitch && abs(it.playbackSpeed - 1.0) >= 0.01)
            }

    fun segmentAt(positionMs: Long): SongSpatialSegment? {
        if (segments.isEmpty()) return null
        var matched: SongSpatialSegment? = null
        for (seg in segments) {
            if (positionMs >= seg.startMs && (seg.endMs == null || positionMs < seg.endMs)) {
                if (matched == null || seg.startMs >= matched.startMs) {
                    matched = seg
                }
            }
        }
        return matched
    }

    fun applyTo(base: AppSettings): AppSettings {
        val eightD = eightDEnabled ?: base.eightDEnabled
        val liveSpace = (liveSpaceEnabled ?: base.liveSpaceEnabled) && !eightD
        return base.copy(
            eightDEnabled = eightD,
            liveSpaceEnabled = liveSpace,
            outputProfile = outputProfile ?: base.outputProfile,
            carSeatPosition = carSeatPosition ?: base.carSeatPosition,
            spatialPattern = spatialPattern ?: base.spatialPattern,
            orbitSpeedSeconds = orbitSpeedSeconds ?: base.orbitSpeedSeconds,
            orbitRadius = orbitRadius ?: base.orbitRadius,
            spatialDepth = spatialDepth ?: base.spatialDepth,
            panWidth = panWidth ?: base.panWidth,
            warmth = warmth ?: base.warmth,
            liveSpacePreset = liveSpacePreset ?: base.liveSpacePreset,
            liveSpaceTone = liveSpaceTone ?: base.liveSpaceTone,
            liveSpaceWidth = liveSpaceWidth ?: base.liveSpaceWidth,
            liveSpaceDepth = liveSpaceDepth ?: base.liveSpaceDepth,
            liveSpaceSpeed = liveSpaceSpeed ?: playbackSpeed ?: base.liveSpaceSpeed,
            liveSpacePreservePitch = liveSpacePreservePitch ?: base.liveSpacePreservePitch,
        )
    }

    /**
     * Exact 1:1 field comparison matching `SongSpatialPreset.matches` in `nam.apk`.
     */
    fun matches(
        settings: AppSettings,
        eightDEnabled: Boolean,
        liveSpaceEnabled: Boolean,
        pitchSemitones: Double = 0.0,
        playbackSpeed: Double = 1.0,
    ): Boolean {
        if (segments.isNotEmpty()) return false
        val effLive = liveSpaceEnabled && !eightDEnabled
        val presetEightD = this.eightDEnabled ?: false
        val presetLive = (this.liveSpaceEnabled ?: false) && !presetEightD
        val presetSpeed = this.playbackSpeed ?: (if (presetLive) (this.liveSpaceSpeed ?: 1.0) else 1.0)
        val presetPitch = this.pitchSemitones ?: 0.0
        return presetEightD == eightDEnabled &&
            presetLive == effLive &&
            (this.outputProfile ?: settings.outputProfile) == settings.outputProfile &&
            (this.carSeatPosition ?: settings.carSeatPosition) == settings.carSeatPosition &&
            (this.spatialPattern ?: settings.spatialPattern) == settings.spatialPattern &&
            (this.orbitSpeedSeconds ?: settings.orbitSpeedSeconds) == settings.orbitSpeedSeconds &&
            abs((this.orbitRadius ?: settings.orbitRadius) - settings.orbitRadius) < 0.001 &&
            abs((this.spatialDepth ?: settings.spatialDepth) - settings.spatialDepth) < 0.001 &&
            abs((this.panWidth ?: settings.panWidth) - settings.panWidth) < 0.001 &&
            abs((this.warmth ?: settings.warmth) - settings.warmth) < 0.001 &&
            (this.liveSpacePreset ?: settings.liveSpacePreset) == settings.liveSpacePreset &&
            (this.liveSpaceTone ?: settings.liveSpaceTone) == settings.liveSpaceTone &&
            abs((this.liveSpaceWidth ?: settings.liveSpaceWidth) - settings.liveSpaceWidth) < 0.001 &&
            abs((this.liveSpaceDepth ?: settings.liveSpaceDepth) - settings.liveSpaceDepth) < 0.001 &&
            abs((this.liveSpaceSpeed ?: presetSpeed) - settings.liveSpaceSpeed) < 0.001 &&
            (this.liveSpacePreservePitch ?: settings.liveSpacePreservePitch) == settings.liveSpacePreservePitch &&
            abs(presetPitch - pitchSemitones) < 0.01 &&
            abs(presetSpeed - playbackSpeed) < 0.005
    }

    fun toJson(): JSONObject = JSONObject().apply {
        eightDEnabled?.let { put("eightDEnabled", it) }
        liveSpaceEnabled?.let { put("liveSpaceEnabled", it) }
        playbackSpeed?.let { put("playbackSpeed", it) }
        pitchSemitones?.let { put("pitchSemitones", it) }
        outputProfile?.let { put("outputProfile", it.toWireName()) }
        carSeatPosition?.let { put("carSeatPosition", it.toWireName()) }
        spatialPattern?.let { put("spatialPattern", it.toWireName()) }
        orbitSpeedSeconds?.let { put("orbitSpeedSeconds", it) }
        orbitRadius?.let { put("orbitRadius", it) }
        spatialDepth?.let { put("spatialDepth", it) }
        panWidth?.let { put("panWidth", it) }
        warmth?.let { put("warmth", it) }
        liveSpacePreset?.let { put("liveSpacePreset", it.toWireName()) }
        liveSpaceTone?.let { put("liveSpaceTone", it.toWireName()) }
        liveSpaceWidth?.let { put("liveSpaceWidth", it) }
        liveSpaceDepth?.let { put("liveSpaceDepth", it) }
        liveSpaceSpeed?.let { put("liveSpaceSpeed", it) }
        liveSpacePreservePitch?.let { put("liveSpacePreservePitch", it) }
        if (segments.isNotEmpty()) {
            val arr = JSONArray()
            normalizeSegments(segments).forEach { arr.put(it.toJson()) }
            put("segments", arr)
        }
    }

    companion object {
        fun fromJsonString(raw: String?): SongSpatialPreset? {
            if (raw.isNullOrBlank()) return null
            return try {
                fromJson(JSONObject(raw))
            } catch (_: Exception) {
                null
            }
        }

        fun fromJson(obj: JSONObject): SongSpatialPreset {
            val segs = mutableListOf<SongSpatialSegment>()
            val arr = obj.optJSONArray("segments")
            if (arr != null) {
                for (i in 0 until arr.length()) {
                    arr.optJSONObject(i)?.let { segs.add(SongSpatialSegment.fromJson(it)) }
                }
            }
            return SongSpatialPreset(
                eightDEnabled = if (obj.has("eightDEnabled") && !obj.isNull("eightDEnabled")) obj.optBoolean("eightDEnabled") else null,
                liveSpaceEnabled = if (obj.has("liveSpaceEnabled") && !obj.isNull("liveSpaceEnabled")) obj.optBoolean("liveSpaceEnabled") else null,
                playbackSpeed = if (obj.has("playbackSpeed") && !obj.isNull("playbackSpeed")) obj.optDouble("playbackSpeed").coerceIn(LIVE_SPACE_MIN_SPEED, LIVE_SPACE_MAX_SPEED) else null,
                pitchSemitones = if (obj.has("pitchSemitones") && !obj.isNull("pitchSemitones")) obj.optDouble("pitchSemitones").coerceIn(-12.0, 12.0) else null,
                outputProfile = if (obj.has("outputProfile") && !obj.isNull("outputProfile")) SpatialOutputProfile.fromWireName(obj.optString("outputProfile")) else null,
                carSeatPosition = if (obj.has("carSeatPosition") && !obj.isNull("carSeatPosition")) SpatialCarSeat.fromWireName(obj.optString("carSeatPosition")) else null,
                spatialPattern = if (obj.has("spatialPattern") && !obj.isNull("spatialPattern")) SpatialPatternKind.fromWireName(obj.optString("spatialPattern")) else null,
                orbitSpeedSeconds = if (obj.has("orbitSpeedSeconds") && !obj.isNull("orbitSpeedSeconds")) obj.optInt("orbitSpeedSeconds").coerceIn(1, 120) else null,
                orbitRadius = if (obj.has("orbitRadius") && !obj.isNull("orbitRadius")) obj.optDouble("orbitRadius").coerceIn(0.1, 20.0) else null,
                spatialDepth = if (obj.has("spatialDepth") && !obj.isNull("spatialDepth")) obj.optDouble("spatialDepth").coerceIn(0.0, 1.0) else null,
                panWidth = if (obj.has("panWidth") && !obj.isNull("panWidth")) obj.optDouble("panWidth").coerceIn(0.0, 1.0) else null,
                warmth = if (obj.has("warmth") && !obj.isNull("warmth")) obj.optDouble("warmth").coerceIn(-3.0, 3.0) else null,
                liveSpacePreset = if (obj.has("liveSpacePreset") && !obj.isNull("liveSpacePreset")) SpatialLiveRoomPreset.fromWireName(obj.optString("liveSpacePreset")) else null,
                liveSpaceTone = if (obj.has("liveSpaceTone") && !obj.isNull("liveSpaceTone")) SpatialLiveTonePreset.fromWireName(obj.optString("liveSpaceTone")) else null,
                liveSpaceWidth = if (obj.has("liveSpaceWidth") && !obj.isNull("liveSpaceWidth")) obj.optDouble("liveSpaceWidth").coerceIn(0.0, 1.0) else null,
                liveSpaceDepth = if (obj.has("liveSpaceDepth") && !obj.isNull("liveSpaceDepth")) obj.optDouble("liveSpaceDepth").coerceIn(0.0, 1.0) else null,
                liveSpaceSpeed = if (obj.has("liveSpaceSpeed") && !obj.isNull("liveSpaceSpeed")) obj.optDouble("liveSpaceSpeed").coerceIn(LIVE_SPACE_MIN_SPEED, LIVE_SPACE_MAX_SPEED) else null,
                liveSpacePreservePitch = if (obj.has("liveSpacePreservePitch") && !obj.isNull("liveSpacePreservePitch")) obj.optBoolean("liveSpacePreservePitch") else null,
                segments = normalizeSegments(segs),
            )
        }
    }
}

fun buildSpatialConfigSnapshot(
    settings: AppSettings,
    song: Song? = null,
    positionMs: Long = 0L,
    useLiveSettingsDirectly: Boolean = false,
    pitchSemitonesOverride: Double = 0.0,
    playbackSpeedOverride: Double? = null,
    smoothBiquadTransition: Boolean = false,
): SpatialConfigSnapshot {
    if (useLiveSettingsDirectly) {
        val speed = playbackSpeedOverride ?: if (settings.liveSpaceEnabled) settings.liveSpaceSpeed else 1.0
        val eightD = settings.eightDEnabled
        val liveSpace = settings.liveSpaceEnabled && !eightD
        return SpatialConfigSnapshot(
            eightDEnabled = eightD,
            liveSpaceEnabled = liveSpace,
            outputProfile = settings.outputProfile,
            spatialPattern = settings.spatialPattern,
            orbitSpeedSeconds = settings.orbitSpeedSeconds.coerceIn(1, 60),
            orbitRadius = settings.orbitRadius.coerceIn(0.1, 3.0),
            spatialDepth = settings.spatialDepth.coerceIn(0.0, 1.0),
            panWidth = settings.panWidth.coerceIn(0.0, 1.0),
            warmthDb = settings.warmth.coerceIn(-3.0, 3.0),
            carSeatPosition = settings.carSeatPosition,
            liveSpacePreset = settings.liveSpacePreset,
            liveSpaceTone = settings.liveSpaceTone,
            liveSpaceWidth = settings.liveSpaceWidth.coerceIn(0.0, 1.0),
            liveSpaceDepth = settings.liveSpaceDepth.coerceIn(0.0, 1.0),
            playbackSpeed = speed.coerceIn(LIVE_SPACE_MIN_SPEED, LIVE_SPACE_MAX_SPEED),
            pitchSemitones = pitchSemitonesOverride.coerceIn(-12.0, 12.0),
            preservePitch = settings.liveSpacePreservePitch,
            smoothBiquadTransition = smoothBiquadTransition,
        )
    }

    val preset = song?.spatialPreset
    val base = preset?.applyTo(settings) ?: settings
    val seg = preset?.segmentAt(positionMs)
    val effectiveEightD = seg?.eightDEnabled ?: base.eightDEnabled
    val effectiveLiveSpace = (seg?.effectiveLiveSpace ?: base.liveSpaceEnabled) && !effectiveEightD
    val effectiveSpeed = seg?.playbackSpeed
        ?: preset?.playbackSpeed
        ?: if (effectiveLiveSpace) base.liveSpaceSpeed else 1.0
    val effectivePitch = seg?.pitchSemitones ?: preset?.pitchSemitones ?: 0.0

    return SpatialConfigSnapshot(
        eightDEnabled = effectiveEightD,
        liveSpaceEnabled = effectiveLiveSpace,
        outputProfile = seg?.outputProfile ?: base.outputProfile,
        spatialPattern = seg?.spatialPattern ?: base.spatialPattern,
        orbitSpeedSeconds = (seg?.orbitSpeedSeconds ?: base.orbitSpeedSeconds).coerceIn(1, 60),
        orbitRadius = (seg?.orbitRadius ?: base.orbitRadius).coerceIn(0.1, 3.0),
        spatialDepth = (seg?.spatialDepth ?: base.spatialDepth).coerceIn(0.0, 1.0),
        panWidth = (seg?.panWidth ?: base.panWidth).coerceIn(0.0, 1.0),
        warmthDb = (seg?.warmth ?: base.warmth).coerceIn(-3.0, 3.0),
        carSeatPosition = seg?.carSeatPosition ?: base.carSeatPosition,
        liveSpacePreset = seg?.liveSpacePreset ?: base.liveSpacePreset,
        liveSpaceTone = seg?.liveSpaceTone ?: base.liveSpaceTone,
        liveSpaceWidth = (seg?.liveSpaceWidth ?: base.liveSpaceWidth).coerceIn(0.0, 1.0),
        liveSpaceDepth = (seg?.liveSpaceDepth ?: base.liveSpaceDepth).coerceIn(0.0, 1.0),
        playbackSpeed = effectiveSpeed.coerceIn(LIVE_SPACE_MIN_SPEED, LIVE_SPACE_MAX_SPEED),
        pitchSemitones = effectivePitch.coerceIn(-12.0, 12.0),
        preservePitch = seg?.liveSpacePreservePitch ?: base.liveSpacePreservePitch,
        smoothBiquadTransition = smoothBiquadTransition,
    )
}
