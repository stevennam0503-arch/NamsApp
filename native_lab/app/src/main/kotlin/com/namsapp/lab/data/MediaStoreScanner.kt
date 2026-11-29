package com.namsapp.lab.data

import android.content.ContentUris
import android.content.Context
import android.media.MediaMetadataRetriever
import android.os.Build
import android.provider.MediaStore
import com.namsapp.lab.domain.parseArtistTitleFromFilename
import com.namsapp.lab.domain.stripYouTubeIdSuffix
import java.io.File

data class ScannedAudioTrack(
    val mediaStoreId: Long,
    val contentUri: String,
    val title: String,
    val artist: String,
    val album: String,
    val durationMs: Long,
    val path: String,
    val dateModifiedMs: Long,
    val dateAddedMs: Long,
    val sizeBytes: Long,
)

class MediaStoreScanner(private val context: Context) {

    companion object {
        private val SUPPORTED_AUDIO_EXTENSIONS = setOf("mp3", "flac", "ogg", "opus", "wav", "m4a", "aac")
        private val YOUTUBE_ID_SUFFIX = Regex("\\s*\\[[a-zA-Z0-9_-]{11}]$")
    }

    private fun isInsideDir(lowerPath: String, normalizedDir: String): Boolean =
        lowerPath == normalizedDir || lowerPath.startsWith("$normalizedDir/")

    fun scanDeviceAudio(
        minDurationMs: Long = 30_000L,
        includeDirs: List<String> = emptyList(),
        excludeDirs: List<String> = emptyList(),
    ): List<ScannedAudioTrack> {
        val result = mutableListOf<ScannedAudioTrack>()
        val seenPaths = HashSet<String>()
        val volumes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.getExternalVolumeNames(context)
        } else {
            setOf("external")
        }

        val projection = buildList {
            add(MediaStore.Audio.Media._ID)
            add(MediaStore.Audio.Media.TITLE)
            add(MediaStore.Audio.Media.ARTIST)
            add(MediaStore.Audio.Media.DURATION)
            add(MediaStore.Audio.Media.DATE_MODIFIED)
            add(MediaStore.Audio.Media.DATE_ADDED)
            add(MediaStore.Audio.Media.SIZE)
            add(MediaStore.Audio.Media.DISPLAY_NAME)
            @Suppress("DEPRECATION")
            add(MediaStore.Audio.Media.DATA)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                add(MediaStore.Audio.Media.RELATIVE_PATH)
            }
        }.toTypedArray()

        val selectionParts = mutableListOf<String>()
        val selectionArgs = mutableListOf<String>()
        selectionParts.add("${MediaStore.Audio.Media.DURATION} >= ?")
        selectionArgs.add(minDurationMs.coerceAtLeast(0L).toString())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            selectionParts.add("${MediaStore.Audio.Media.IS_PENDING} = 0")
        }
        val selection = selectionParts.joinToString(" AND ")

        val normalizedInclude = includeDirs.map { it.trim().trimEnd('/', '\\').lowercase() }.filter { it.isNotEmpty() }
        val normalizedExclude = excludeDirs.map { it.trim().trimEnd('/', '\\').lowercase() }.filter { it.isNotEmpty() }

        for (volume in volumes) {
            val collection = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                MediaStore.Audio.Media.getContentUri(volume)
            } else {
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
            }
            val cursor = context.contentResolver.query(
                collection,
                projection,
                selection,
                selectionArgs.toTypedArray(),
                "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC",
            ) ?: continue

            cursor.use { c ->
                val idCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                val titleCol = c.getColumnIndex(MediaStore.Audio.Media.TITLE)
                val artistCol = c.getColumnIndex(MediaStore.Audio.Media.ARTIST)
                val durCol = c.getColumnIndex(MediaStore.Audio.Media.DURATION)
                val modCol = c.getColumnIndex(MediaStore.Audio.Media.DATE_MODIFIED)
                val addCol = c.getColumnIndex(MediaStore.Audio.Media.DATE_ADDED)
                val sizeCol = c.getColumnIndex(MediaStore.Audio.Media.SIZE)
                val dispCol = c.getColumnIndex(MediaStore.Audio.Media.DISPLAY_NAME)
                @Suppress("DEPRECATION")
                val dataCol = c.getColumnIndex(MediaStore.Audio.Media.DATA)
                val relCol = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    c.getColumnIndex(MediaStore.Audio.Media.RELATIVE_PATH)
                } else {
                    -1
                }

                while (c.moveToNext()) {
                    val id = c.getLong(idCol)
                    val uri = ContentUris.withAppendedId(collection, id).toString()
                    val displayName = if (dispCol >= 0) c.getString(dispCol).orEmpty() else ""
                    val rawData = if (dataCol >= 0) c.getString(dataCol).orEmpty() else ""
                    val relPath = if (relCol >= 0) c.getString(relCol).orEmpty() else ""
                    val isPrimary = volume == MediaStore.VOLUME_EXTERNAL_PRIMARY || volume == "external"
                    val resolvedPath = rawData.ifBlank {
                        if (isPrimary && relPath.isNotBlank() && displayName.isNotBlank()) {
                            "/storage/emulated/0/$relPath$displayName"
                        } else {
                            ""
                        }
                    }
                    if (resolvedPath.isBlank() || !File(resolvedPath).isFile) continue
                    if (!seenPaths.add(resolvedPath)) continue

                    val lowerPath = resolvedPath.lowercase()
                    if (normalizedExclude.any { isInsideDir(lowerPath, it) }) continue
                    val inExplicitInclude = normalizedInclude.any { isInsideDir(lowerPath, it) }
                    if (!inExplicitInclude && (
                            lowerPath.contains("/alarms/") ||
                                lowerPath.contains("/notifications/") ||
                                lowerPath.contains("/ringtones/") ||
                                lowerPath.contains("_trung_lap")
                            )
                    ) continue

                    val stem = displayName.substringBeforeLast('.').ifBlank {
                        File(resolvedPath).nameWithoutExtension
                    }
                    val cleanStem = stripYouTubeIdSuffix(stem)
                    var title = (if (titleCol >= 0) c.getString(titleCol) else null)?.trim().orEmpty()
                    var artist = (if (artistCol >= 0) c.getString(artistCol) else null)?.trim().orEmpty()
                    if (artist.equals("<unknown>", ignoreCase = true)) artist = ""

                    if (artist.isEmpty() || title.isEmpty() || title.equals(stem, ignoreCase = true)) {
                        val parsed = parseArtistTitleFromFilename(stem)
                        if (parsed != null) {
                            if (artist.isEmpty()) artist = parsed.artist
                            if (title.isEmpty() || title.equals(stem, ignoreCase = true)) title = parsed.title
                        } else if (title.equals(stem, ignoreCase = true) && cleanStem.isNotEmpty()) {
                            title = cleanStem
                        }
                    }
                    title = stripYouTubeIdSuffix(title)
                    if (title.isEmpty()) title = cleanStem.ifBlank { stem.ifBlank { "Unknown title" } }
                    if (artist.isEmpty()) artist = "Unknown artist"

                    // Keep SQLite `songs.album` empty per Notee.md (no album browsing/display).
                    val album = ""
                    val durationMs = if (durCol >= 0) c.getLong(durCol).coerceAtLeast(0L) else 0L
                    val modMs = if (modCol >= 0) c.getLong(modCol) * 1000L else 0L
                    val addMs = if (addCol >= 0) c.getLong(addCol) * 1000L else 0L
                    val size = if (sizeCol >= 0) c.getLong(sizeCol).coerceAtLeast(0L) else 0L

                    result.add(
                        ScannedAudioTrack(
                            mediaStoreId = id,
                            contentUri = uri,
                            title = title,
                            artist = artist,
                            album = album,
                            durationMs = durationMs,
                            path = resolvedPath,
                            dateModifiedMs = modMs,
                            dateAddedMs = addMs,
                            sizeBytes = size,
                        ),
                    )
                }
            }
        }

        // Exact parity with `nam.apk` (`media_scanner.dart:106-127`):
        // `includeDirs` is ADDITIVE — recursively scan extra user directories even if unindexed by MediaStore!
        for (rawDir in includeDirs) {
            val dir = File(rawDir.trim())
            if (!dir.isDirectory) continue
            try {
                dir.walkTopDown().forEach { file ->
                    if (!file.isFile) return@forEach
                    val ext = file.extension.lowercase()
                    if (ext !in SUPPORTED_AUDIO_EXTENSIONS) return@forEach
                    val path = file.absolutePath
                    val lower = path.lowercase()
                    if (normalizedExclude.any { isInsideDir(lower, it) }) return@forEach
                    if (!seenPaths.add(path)) return@forEach

                    var title = ""
                    var artist = ""
                    val album = ""
                    var durationMs = 0L
                    val mmr = MediaMetadataRetriever()
                    try {
                        mmr.setDataSource(path)
                        title = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE)?.trim().orEmpty()
                        artist = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST)?.trim().orEmpty()
                        durationMs = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
                    } catch (_: Exception) {
                    } finally {
                        try { mmr.release() } catch (_: Exception) {}
                    }
                    if (durationMs < minDurationMs) return@forEach
                    val stem = file.nameWithoutExtension
                    val cleanStem = stripYouTubeIdSuffix(stem)
                    if (artist.isEmpty() || title.isEmpty() || title.equals(stem, ignoreCase = true)) {
                        val parsed = parseArtistTitleFromFilename(stem)
                        if (parsed != null) {
                            if (artist.isEmpty()) artist = parsed.artist
                            if (title.isEmpty() || title.equals(stem, ignoreCase = true)) title = parsed.title
                        } else if (title.isEmpty() || title.equals(stem, ignoreCase = true)) {
                            title = cleanStem
                        }
                    }
                    title = stripYouTubeIdSuffix(title)
                    if (title.isEmpty()) title = cleanStem.ifBlank { stem.ifBlank { "Unknown title" } }
                    if (artist.isEmpty()) artist = "Unknown artist"

                    result.add(
                        ScannedAudioTrack(
                            mediaStoreId = 0L,
                            contentUri = "",
                            title = title,
                            artist = artist,
                            album = album,
                            durationMs = durationMs,
                            path = path,
                            dateModifiedMs = file.lastModified(),
                            dateAddedMs = file.lastModified(),
                            sizeBytes = file.length(),
                        ),
                    )
                }
            } catch (_: Exception) {
            }
        }
        return result
    }
}
