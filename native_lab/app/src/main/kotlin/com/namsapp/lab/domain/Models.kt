package com.namsapp.lab.domain

import com.example.eight_d_pulse_player.SpatialCarSeat
import com.example.eight_d_pulse_player.SpatialLiveRoomPreset
import com.example.eight_d_pulse_player.SpatialLiveTonePreset
import com.example.eight_d_pulse_player.SpatialOutputProfile
import com.example.eight_d_pulse_player.SpatialPatternKind
import java.io.File
import kotlin.math.abs
import kotlin.math.max

const val SONG_DATABASE_NAME = "eight_d_pulse.db"
const val MINIMUM_TRACK_DURATION_MS = 30_000L
const val SLEEP_FADE_DURATION_SECONDS = 10
const val PLAY_COUNT_THRESHOLD_MS = 3_000L
const val LIVE_SPACE_MIN_SPEED = 0.5
const val LIVE_SPACE_MAX_SPEED = 1.25
const val DEFAULT_LIVE_SPACE_WIDTH = 0.51
const val DEFAULT_LIVE_SPACE_DEPTH = 0.53

enum class ShuffleMode(val wireName: String) {
    OFF("off"),
    UNIFORM("uniform"),
    LEAST_PLAYED("leastPlayed"),
    MOOD("mood"),
    LEAST_PLAYED_MOOD("leastPlayedMood");

    val isLeastPlayed: Boolean
        get() = this == LEAST_PLAYED || this == LEAST_PLAYED_MOOD

    val requiresMoods: Boolean
        get() = this == MOOD || this == LEAST_PLAYED_MOOD

    companion object {
        fun fromWireName(raw: String?): ShuffleMode =
            entries.firstOrNull { it.wireName == raw } ?: OFF
    }
}

enum class RepeatMode(val wireName: String) {
    OFF("off"),
    ONCE("once"),
    FOREVER("forever");

    companion object {
        fun fromWireName(raw: String?): RepeatMode = when (raw?.lowercase()) {
            "once", "all" -> ONCE
            "forever", "one" -> FOREVER
            else -> OFF
        }
    }
}

enum class ThemePreference(val wireName: String) {
    SYSTEM("system"),
    LIGHT("light"),
    DARK("dark");

    companion object {
        fun fromWireName(raw: String?): ThemePreference =
            entries.firstOrNull { it.wireName == raw } ?: SYSTEM
    }
}

enum class LibraryTab {
    ALL,
    MOST_PLAYED,
    MOODS,
    FOLDERS,
    ARTISTS,
}

data class LiveSpaceRoomDefaults(
    val tone: SpatialLiveTonePreset,
    val width: Double,
    val depth: Double,
    val speed: Double,
    val preservePitch: Boolean,
)

fun liveSpaceDefaultsFor(preset: SpatialLiveRoomPreset): LiveSpaceRoomDefaults? = when (preset) {
    SpatialLiveRoomPreset.LIVE_HALL -> LiveSpaceRoomDefaults(
        tone = SpatialLiveTonePreset.BALANCED,
        width = DEFAULT_LIVE_SPACE_WIDTH,
        depth = DEFAULT_LIVE_SPACE_DEPTH,
        speed = 1.0,
        preservePitch = false,
    )
    SpatialLiveRoomPreset.SLOWED_REVERB -> LiveSpaceRoomDefaults(
        tone = SpatialLiveTonePreset.BALANCED,
        width = 0.0,
        depth = 0.0,
        speed = 0.90,
        preservePitch = false,
    )
    else -> null
}

fun liveSpaceDefaultSpeedFor(preset: SpatialLiveRoomPreset): Double? = when (preset) {
    SpatialLiveRoomPreset.LIVE_HALL -> 1.0
    SpatialLiveRoomPreset.SLOWED_REVERB -> 0.90
    SpatialLiveRoomPreset.NIGHTCORE -> 1.20
    else -> null
}

fun liveSpaceSpeedAfterPresetChange(
    from: SpatialLiveRoomPreset,
    to: SpatialLiveRoomPreset,
    currentSpeed: Double,
): Double {
    val defaultTo = liveSpaceDefaultSpeedFor(to)
    if (defaultTo != null) return defaultTo
    val defaultFrom = liveSpaceDefaultSpeedFor(from)
    if (defaultFrom != null && abs(currentSpeed - defaultFrom) < 0.001) {
        return 1.0
    }
    return currentSpeed
}

fun SpatialOutputProfile.toWireName(): String = when (this) {
    SpatialOutputProfile.AUTO -> "auto"
    SpatialOutputProfile.HEADPHONES -> "headphones"
    SpatialOutputProfile.CAR -> "car"
    SpatialOutputProfile.SPEAKER -> "speaker"
    SpatialOutputProfile.TWS -> "tws"
}

fun SpatialPatternKind.toWireName(): String = when (this) {
    SpatialPatternKind.ORBIT -> "orbit"
    SpatialPatternKind.DOME -> "dome"
    SpatialPatternKind.FIGURE_EIGHT -> "figureEight"
    SpatialPatternKind.SWAY -> "sway"
    SpatialPatternKind.STUDIO_STAGE -> "studioStage"
    SpatialPatternKind.WILD_BREEZE -> "wildBreeze"
    SpatialPatternKind.FSZ -> "fsz"
}

fun SpatialCarSeat.toWireName(): String = when (this) {
    SpatialCarSeat.CENTER -> "center"
    SpatialCarSeat.DRIVER -> "driver"
    SpatialCarSeat.PASSENGER -> "passenger"
}

fun SpatialLiveRoomPreset.toWireName(): String = when (this) {
    SpatialLiveRoomPreset.SMALL_CLUB -> "smallClub"
    SpatialLiveRoomPreset.LIVE_HALL -> "liveHall"
    SpatialLiveRoomPreset.OPEN_STAGE -> "openStage"
    SpatialLiveRoomPreset.SLOWED_REVERB -> "slowedReverb"
    SpatialLiveRoomPreset.NIGHTCORE -> "nightcore"
    SpatialLiveRoomPreset.UNDERWATER -> "underwater"
}

fun SpatialLiveTonePreset.toWireName(): String = when (this) {
    SpatialLiveTonePreset.BALANCED -> "balanced"
    SpatialLiveTonePreset.ACOUSTIC -> "acoustic"
    SpatialLiveTonePreset.BASS_BOOST -> "bassBoost"
}

private val FILENAME_ID_SUFFIX_REGEX = Regex("\\s*\\[[a-zA-Z0-9_-]{11}]$")
private val COMBINING_DIACRITICS_REGEX = Regex("[\\u0300-\\u036f]")
private val WHITESPACE_REGEX = Regex("\\s+")
private val DIGITS_ONLY_REGEX = Regex("^\\d+$")

private val VIETNAMESE_SEARCH_MAP: Map<Char, Char> = mapOf(
    'đ' to 'd',
    'à' to 'a', 'á' to 'a', 'ả' to 'a', 'ã' to 'a', 'ạ' to 'a',
    'â' to 'a', 'ầ' to 'a', 'ấ' to 'a', 'ẩ' to 'a', 'ẫ' to 'a', 'ậ' to 'a',
    'ă' to 'a', 'ằ' to 'a', 'ắ' to 'a', 'ẳ' to 'a', 'ẵ' to 'a', 'ặ' to 'a',
    'è' to 'e', 'é' to 'e', 'ẻ' to 'e', 'ẽ' to 'e', 'ẹ' to 'e',
    'ê' to 'e', 'ề' to 'e', 'ế' to 'e', 'ể' to 'e', 'ễ' to 'e', 'ệ' to 'e',
    'ì' to 'i', 'í' to 'i', 'ỉ' to 'i', 'ĩ' to 'i', 'ị' to 'i',
    'ò' to 'o', 'ó' to 'o', 'ỏ' to 'o', 'õ' to 'o', 'ọ' to 'o',
    'ô' to 'o', 'ồ' to 'o', 'ố' to 'o', 'ổ' to 'o', 'ỗ' to 'o', 'ộ' to 'o',
    'ơ' to 'o', 'ờ' to 'o', 'ớ' to 'o', 'ở' to 'o', 'ỡ' to 'o', 'ợ' to 'o',
    'ù' to 'u', 'ú' to 'u', 'ủ' to 'u', 'ũ' to 'u', 'ụ' to 'u',
    'ư' to 'u', 'ừ' to 'u', 'ứ' to 'u', 'ử' to 'u', 'ữ' to 'u', 'ự' to 'u',
    'ỳ' to 'y', 'ý' to 'y', 'ỷ' to 'y', 'ỹ' to 'y', 'ỵ' to 'y',
)

fun normalizeVietnameseSearch(input: String): String {
    val sb = StringBuilder(input.length)
    for (ch in input.lowercase()) {
        sb.append(VIETNAMESE_SEARCH_MAP[ch] ?: ch)
    }
    return sb.toString()
        .replace(COMBINING_DIACRITICS_REGEX, "")
        .replace(WHITESPACE_REGEX, " ")
        .trim()
}

data class ParsedFilename(val artist: String, val title: String)

/**
 * Removes trailing 11-character YouTube video IDs appended by downloaders like `yt-dlp`
 * (e.g. `"So Long (Full Song) [ew4Y22J_p8s]"` -> `"So Long (Full Song)"`), while preserving
 * regular bracketed tags such as `"[Live]"` or `"[Remaster]"`.
 */
fun stripYouTubeIdSuffix(raw: String): String {
    val trimmed = raw.trim()
    if (trimmed.isEmpty()) return trimmed
    val cleaned = trimmed.replace(FILENAME_ID_SUFFIX_REGEX, "").trim()
    return cleaned.ifEmpty { trimmed }
}

fun parseArtistTitleFromFilename(filenameStem: String): ParsedFilename? {
    val cleaned = filenameStem.replace(FILENAME_ID_SUFFIX_REGEX, "").trim()
    if (cleaned.isEmpty()) return null
    val separators = listOf(" - ", " – ", " — ")
    var bestIndex = Int.MAX_VALUE
    var bestSep = ""
    for (sep in separators) {
        val idx = cleaned.indexOf(sep)
        if (idx in 0 until bestIndex) {
            bestIndex = idx
            bestSep = sep
        }
    }
    if (bestIndex == Int.MAX_VALUE) return null
    val before = cleaned.substring(0, bestIndex).trim()
    val after = cleaned.substring(bestIndex + bestSep.length).trim()
    if (before.isEmpty() || after.isEmpty()) return null
    if (DIGITS_ONLY_REGEX.matches(before)) return null
    return ParsedFilename(artist = before, title = after)
}

enum class LeastPlayedExceptionTier(val dbValue: Int) {
    /** Regular song — subject to `minViews + maxGap` blocking & normal decay. */
    NONE(0),

    /** Tier 1 (Lowest exception): never blocked; when `eff > minViews`, pinned to `min + 1` (`0.5 * lowestRatio`). */
    MIN_PLUS_ONE(1),

    /** Tier 2 (Balanced exception): never blocked; when `eff > minViews`, receives the mean weight of eligible regular songs. */
    REGULAR_AVERAGE(2),

    /** Tier 3 (Maximum exception): never blocked; always receives `1.0` equal to `minViews` (legacy behavior). */
    MIN_VIEWS(3);

    val isActive: Boolean get() = this != NONE

    companion object {
        fun fromDbValue(raw: Int): LeastPlayedExceptionTier = when {
            raw <= 0 -> NONE
            raw == 1 -> MIN_PLUS_ONE
            raw == 2 -> REGULAR_AVERAGE
            else -> MIN_VIEWS
        }
    }
}

data class Song(
    val id: Long,
    val title: String,
    val artist: String,
    val album: String = "",
    val durationMs: Long,
    val path: String,
    val contentUri: String? = null,
    val playCount: Int = 0,
    val moodTags: List<String> = emptyList(),
    val addedDate: Long = 0L,
    val leastPlayedExceptionTier: LeastPlayedExceptionTier = LeastPlayedExceptionTier.NONE,
    val fileModifiedMs: Long = 0L,
    val fileSizeBytes: Long = 0L,
    val tagOffsets: Map<String, Int> = emptyMap(),
    val spatialPreset: SongSpatialPreset? = null,
) {
    val isLeastPlayedException: Boolean get() = leastPlayedExceptionTier.isActive

    val hasSpatialPreset: Boolean get() = spatialPreset != null

    val folderPath: String
        get() = File(path).parent ?: ""

    val folderName: String
        get() = File(path).parentFile?.name?.ifBlank { "Root" } ?: "Root"

    fun effectivePlayCount(moods: Set<String> = emptySet()): Int {
        if (moods.isEmpty()) return max(0, playCount)
        val selected = moods.map { it.lowercase() }.toSet()
        val offsetsLower = tagOffsets.entries.associate { it.key.lowercase() to it.value }
        var minCount = Int.MAX_VALUE
        for (mood in moodTags) {
            val lower = mood.lowercase()
            if (lower in selected) {
                val c = max(0, playCount + (offsetsLower[lower] ?: 0))
                if (c < minCount) minCount = c
            }
        }
        return if (minCount == Int.MAX_VALUE) max(0, playCount) else minCount
    }
}

data class TagItem(
    val id: Long,
    val name: String,
    val createdAt: Long = 0L,
)

data class UserPlaylist(
    val id: Long,
    val name: String,
    val createdAt: Long = 0L,
    val songCount: Int = 0,
)

data class PlayerState(
    val currentSongId: Long? = null,
    val positionMs: Long = 0L,
    val queueSongIds: List<Long> = emptyList(),
    val shuffleMode: ShuffleMode = ShuffleMode.OFF,
    val selectedMoods: Set<String> = emptySet(),
    val isEightDEnabled: Boolean = false,
    val isLiveSpaceEnabled: Boolean = false,
    val playCountCounted: Boolean = false,
    val playCountAccumulatedMs: Long = 0L,
    val pendingListenMs: Long = 0L,
    val queueIndex: Int = -1,
    val cycleSongIds: List<Long> = emptyList(),
)

data class AppSettings(
    val minimumDurationSeconds: Int = 30,
    val leastPlayedMaxGap: Int = LEAST_PLAYED_MAX_GAP,
    val scanDirectories: List<String> = emptyList(),
    val excludedDirectories: List<String> = emptyList(),
    val languageCode: String = "system",
    val themePreference: ThemePreference = ThemePreference.DARK,
    val eightDEnabled: Boolean = false,
    val liveSpaceEnabled: Boolean = false,
    val orbitSpeedSeconds: Int = 7,
    val orbitRadius: Double = 1.0,
    val spatialDepth: Double = 1.0,
    val crossfadeSeconds: Int = 0,
    val repeatMode: RepeatMode = RepeatMode.OFF,
    val animatedBackgroundEnabled: Boolean = true,
    val outputProfile: SpatialOutputProfile = SpatialOutputProfile.AUTO,
    val spatialPattern: SpatialPatternKind = SpatialPatternKind.ORBIT,
    val panWidth: Double = 0.85,
    val liveSpaceWidth: Double = DEFAULT_LIVE_SPACE_WIDTH,
    val liveSpaceDepth: Double = DEFAULT_LIVE_SPACE_DEPTH,
    val liveSpacePreset: SpatialLiveRoomPreset = SpatialLiveRoomPreset.LIVE_HALL,
    val liveSpaceTone: SpatialLiveTonePreset = SpatialLiveTonePreset.BALANCED,
    val liveSpaceSpeed: Double = 1.0,
    val liveSpacePreservePitch: Boolean = false,
    val warmth: Double = 0.0,
    val carSeatPosition: SpatialCarSeat = SpatialCarSeat.CENTER,
    val autoSuggestProfile: Boolean = false,
    val hardwareOffloadEnabled: Boolean = true,
) {
    fun withLiveSpacePreset(room: SpatialLiveRoomPreset): AppSettings {
        val defaults = liveSpaceDefaultsFor(room)
        if (defaults != null) {
            return copy(
                liveSpacePreset = room,
                liveSpaceTone = defaults.tone,
                liveSpaceWidth = defaults.width,
                liveSpaceDepth = defaults.depth,
                liveSpaceSpeed = defaults.speed,
                liveSpacePreservePitch = defaults.preservePitch,
            )
        }
        return copy(
            liveSpacePreset = room,
            liveSpaceSpeed = liveSpaceSpeedAfterPresetChange(
                from = liveSpacePreset,
                to = room,
                currentSpeed = liveSpaceSpeed,
            ),
        )
    }
}

data class TopSongStat(
    val songId: Long,
    val title: String,
    val artist: String,
    val playCount: Int,
    val listenedSeconds: Long,
)

data class DailyListenStat(
    val day: String,
    val listenedSeconds: Long,
    val topMood: String,
)

data class ListenStats(
    val totalListenSeconds: Long = 0L,
    val todayListenSeconds: Long = 0L,
    val last7DaysSeconds: Long = 0L,
    val last30DaysSeconds: Long = 0L,
    val totalPlays: Int = 0,
    val topSongs: List<Song> = emptyList(),
    val topSongStats: List<TopSongStat> = emptyList(),
    val dailyStats: List<DailyListenStat> = emptyList(),
)

data class FszDirectorTelemetry(
    val activeScene: String = "core",
    val lockedScene: String? = null,
    val weights: Map<String, Double> = emptyMap(),
    val beatPulse: Double = 0.0,
    val storyboardReady: Boolean = false,
    val scanning: Boolean = false,
    val archetype: String? = null,
    val section: String? = null,
    val nextScene: String? = null,
    val nextCueInSec: Double = -1.0,
    val nextDropInSec: Double = -1.0,
    val cueCount: Int = 0,
) {
    fun weightOf(sceneId: String): Double = (weights[sceneId] ?: 0.0).coerceIn(0.0, 1.0)
}

data class LeastPlayedImbalanceEvent(
    val song: Song,
    val moods: Set<String>,
    val blockedCount: Int,
    val threshold: Int,
    val autoAdvanceOnRescue: Boolean = false,
)
