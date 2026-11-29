package com.namsapp.lab.data

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import com.example.eight_d_pulse_player.SpatialCarSeat
import com.example.eight_d_pulse_player.SpatialLiveRoomPreset
import com.example.eight_d_pulse_player.SpatialLiveTonePreset
import com.example.eight_d_pulse_player.SpatialOutputProfile
import com.example.eight_d_pulse_player.SpatialPatternKind
import com.namsapp.lab.domain.AppSettings
import com.namsapp.lab.domain.DEFAULT_LIVE_SPACE_DEPTH
import com.namsapp.lab.domain.DEFAULT_LIVE_SPACE_WIDTH
import com.namsapp.lab.domain.LEAST_PLAYED_MAX_GAP
import com.namsapp.lab.domain.ListenStats
import com.namsapp.lab.domain.PlayerState
import com.namsapp.lab.domain.RepeatMode
import com.namsapp.lab.domain.SONG_DATABASE_NAME
import com.namsapp.lab.domain.ShuffleMode
import com.namsapp.lab.domain.Song
import com.namsapp.lab.domain.SongSpatialPreset
import com.namsapp.lab.domain.TagItem
import com.namsapp.lab.domain.ThemePreference
import com.namsapp.lab.domain.UserPlaylist
import com.namsapp.lab.domain.initialCountForJoin
import com.namsapp.lab.domain.stripYouTubeIdSuffix
import com.namsapp.lab.domain.toWireName
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.util.Calendar

/**
 * Exact SQLite Schema v12 implementation compatible 1:1 with NamsApp Flutter `eight_d_pulse.db`.
 * Supports full Export / Import so user libraries, play counts, tags, and NamsIdea presets
 * migrate cleanly without data loss.
 */
class NamsSqliteDatabase(
    private val context: Context,
    dbName: String = SONG_DATABASE_NAME,
) : SQLiteOpenHelper(context, dbName, null, DATABASE_VERSION) {

    companion object {
        const val DATABASE_VERSION = 12
        private val DEFAULT_TAGS = listOf(
            "Chill", "Buồn", "Năng lượng", "Tập trung", "Vui vẻ", "Lãng mạn", "Workout",
        )
    }

    private val dbLock = Any()

    override fun onConfigure(db: SQLiteDatabase) {
        super.onConfigure(db)
        db.setForeignKeyConstraintsEnabled(true)
    }

    override fun onCreate(db: SQLiteDatabase) {
        createSchemaV12(db)
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        // Ensure full v12 schema + missing columns if an older (< v12) exported DB is imported.
        createSchemaV12(db)
        if (oldVersion < 12) {
            ensureColumn(db, "songs", "file_modified_ms", "INTEGER NOT NULL DEFAULT 0")
            ensureColumn(db, "songs", "file_size_bytes", "INTEGER NOT NULL DEFAULT 0")
            ensureColumn(db, "songs", "least_played_exception", "INTEGER NOT NULL DEFAULT 0")
            ensureColumn(db, "songs", "spatial_preset", "TEXT")
            ensureColumn(db, "player_state", "is_live_space_enabled", "INTEGER NOT NULL DEFAULT 0")
            ensureColumn(db, "player_state", "play_count_counted", "INTEGER NOT NULL DEFAULT 0")
            ensureColumn(db, "player_state", "play_count_accumulated_ms", "INTEGER NOT NULL DEFAULT 0")
            ensureColumn(db, "player_state", "pending_listen_ms", "INTEGER NOT NULL DEFAULT 0")
            ensureColumn(db, "player_state", "queue_index", "INTEGER NOT NULL DEFAULT -1")
            ensureColumn(db, "player_state", "cycle_song_ids", "TEXT NOT NULL DEFAULT '[]'")
            ensureColumn(db, "song_tags", "lp_offset", "INTEGER NOT NULL DEFAULT 0")
        }
    }

    private fun ensureColumn(db: SQLiteDatabase, table: String, column: String, definition: String) {
        val cols = HashSet<String>()
        db.rawQuery("PRAGMA table_info($table)", null).use { c ->
            val nameIdx = c.getColumnIndex("name")
            while (c.moveToNext()) {
                if (nameIdx >= 0) cols.add(c.getString(nameIdx).lowercase())
            }
        }
        if (column.lowercase() !in cols) {
            db.execSQL("ALTER TABLE $table ADD COLUMN $column $definition")
        }
    }

    private fun createSchemaV12(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS songs (
                id INTEGER PRIMARY KEY,
                title TEXT NOT NULL,
                artist TEXT NOT NULL,
                album TEXT NOT NULL,
                duration INTEGER NOT NULL,
                path TEXT NOT NULL UNIQUE,
                play_count INTEGER NOT NULL DEFAULT 0,
                is_favorite INTEGER NOT NULL DEFAULT 0,
                mood_tags TEXT NOT NULL DEFAULT '',
                added_date INTEGER NOT NULL,
                file_modified_ms INTEGER NOT NULL DEFAULT 0,
                file_size_bytes INTEGER NOT NULL DEFAULT 0,
                least_played_exception INTEGER NOT NULL DEFAULT 0,
                spatial_preset TEXT
            )
            """.trimIndent(),
        )
        db.execSQL("CREATE INDEX IF NOT EXISTS songs_title_idx ON songs(title COLLATE NOCASE)")
        db.execSQL("CREATE INDEX IF NOT EXISTS songs_artist_idx ON songs(artist COLLATE NOCASE)")
        db.execSQL("CREATE INDEX IF NOT EXISTS songs_play_count_idx ON songs(play_count DESC)")
        db.execSQL("CREATE INDEX IF NOT EXISTS songs_added_date_idx ON songs(added_date DESC)")
        db.execSQL("CREATE INDEX IF NOT EXISTS songs_mood_tags_idx ON songs(mood_tags)")

        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS player_state (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                current_song_id INTEGER,
                position_ms INTEGER NOT NULL,
                queue_song_ids TEXT NOT NULL,
                shuffle_mode TEXT NOT NULL,
                selected_moods TEXT NOT NULL,
                is_eight_d_enabled INTEGER NOT NULL,
                is_live_space_enabled INTEGER NOT NULL DEFAULT 0,
                play_count_counted INTEGER NOT NULL DEFAULT 0,
                play_count_accumulated_ms INTEGER NOT NULL DEFAULT 0,
                pending_listen_ms INTEGER NOT NULL DEFAULT 0,
                queue_index INTEGER NOT NULL DEFAULT -1,
                cycle_song_ids TEXT NOT NULL DEFAULT '[]'
            )
            """.trimIndent(),
        )
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS playlists (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL UNIQUE COLLATE NOCASE,
                created_at INTEGER NOT NULL
            )
            """.trimIndent(),
        )
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS playlist_songs (
                playlist_id INTEGER NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
                song_id INTEGER NOT NULL REFERENCES songs(id) ON DELETE CASCADE,
                position INTEGER NOT NULL,
                PRIMARY KEY (playlist_id, song_id)
            )
            """.trimIndent(),
        )
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS app_settings (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            )
            """.trimIndent(),
        )
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS listen_events (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                song_id INTEGER NOT NULL,
                listened_at INTEGER NOT NULL,
                listened_seconds INTEGER NOT NULL
            )
            """.trimIndent(),
        )
        db.execSQL("CREATE INDEX IF NOT EXISTS listen_events_listened_at_idx ON listen_events(listened_at)")
        db.execSQL("CREATE INDEX IF NOT EXISTS listen_events_song_id_idx ON listen_events(song_id)")
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS scan_files (
                path TEXT PRIMARY KEY,
                modified_ms INTEGER NOT NULL,
                size_bytes INTEGER NOT NULL
            )
            """.trimIndent(),
        )
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS tags (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL UNIQUE COLLATE NOCASE,
                created_at INTEGER NOT NULL
            )
            """.trimIndent(),
        )
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS song_tags (
                song_id INTEGER NOT NULL REFERENCES songs(id) ON DELETE CASCADE,
                tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
                lp_offset INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (song_id, tag_id)
            )
            """.trimIndent(),
        )
        db.execSQL("CREATE INDEX IF NOT EXISTS song_tags_tag_id_idx ON song_tags(tag_id)")

        val now = System.currentTimeMillis()
        for (tag in DEFAULT_TAGS) {
            db.insertWithOnConflict(
                "tags",
                null,
                ContentValues().apply {
                    put("name", tag)
                    put("created_at", now)
                },
                SQLiteDatabase.CONFLICT_IGNORE,
            )
        }
    }

    fun getSongs(orderBy: String = "title COLLATE NOCASE"): List<Song> = synchronized(dbLock) {
        val safeOrder = when (orderBy) {
            "play_count DESC" -> "s.play_count DESC, s.title COLLATE NOCASE ASC"
            "added_date DESC" -> "s.added_date DESC"
            else -> "s.title COLLATE NOCASE ASC"
        }
        val db = readableDatabase
        val tagsBySong = mutableMapOf<Long, MutableList<String>>()
        val offsetsBySong = mutableMapOf<Long, MutableMap<String, Int>>()
        db.rawQuery(
            """
            SELECT st.song_id, t.name, st.lp_offset
            FROM song_tags st
            JOIN tags t ON t.id = st.tag_id
            ORDER BY t.name COLLATE NOCASE ASC
            """.trimIndent(),
            null,
        ).use { c ->
            while (c.moveToNext()) {
                val sid = c.getLong(0)
                val name = c.getString(1)
                val offset = c.getInt(2)
                tagsBySong.getOrPut(sid) { mutableListOf() }.add(name)
                if (offset != 0) {
                    offsetsBySong.getOrPut(sid) { mutableMapOf() }[name] = offset
                }
            }
        }

        val result = mutableListOf<Song>()
        val titlesToClean = mutableListOf<Pair<Long, String>>()
        db.rawQuery(
            """
            SELECT s.id, s.title, s.artist, s.album, s.duration, s.path,
                   s.play_count, s.added_date, s.least_played_exception,
                   s.file_modified_ms, s.file_size_bytes, s.spatial_preset
            FROM songs s
            ORDER BY $safeOrder
            """.trimIndent(),
            null,
        ).use { c ->
            while (c.moveToNext()) {
                val id = c.getLong(0)
                val rawTitle = c.getString(1) ?: "Unknown title"
                val cleanedTitle = stripYouTubeIdSuffix(rawTitle)
                if (cleanedTitle != rawTitle) {
                    titlesToClean.add(id to cleanedTitle)
                }
                result.add(
                    Song(
                        id = id,
                        title = cleanedTitle,
                        artist = c.getString(2) ?: "Unknown artist",
                        album = c.getString(3) ?: "",
                        durationMs = c.getLong(4),
                        path = c.getString(5),
                        playCount = c.getInt(6),
                        moodTags = tagsBySong[id]?.toList().orEmpty(),
                        addedDate = c.getLong(7),
                        leastPlayedExceptionTier = com.namsapp.lab.domain.LeastPlayedExceptionTier.fromDbValue(c.getInt(8)),
                        fileModifiedMs = c.getLong(9),
                        fileSizeBytes = c.getLong(10),
                        tagOffsets = offsetsBySong[id]?.toMap().orEmpty(),
                        spatialPreset = SongSpatialPreset.fromJsonString(c.getString(11)),
                    ),
                )
            }
        }
        if (titlesToClean.isNotEmpty()) {
            try {
                val wdb = writableDatabase
                wdb.beginTransaction()
                try {
                    for ((sid, cleanTitle) in titlesToClean) {
                        wdb.update(
                            "songs",
                            ContentValues().apply { put("title", cleanTitle) },
                            "id = ?",
                            arrayOf(sid.toString()),
                        )
                    }
                    wdb.setTransactionSuccessful()
                } finally {
                    wdb.endTransaction()
                }
            } catch (_: Exception) {
            }
        }
        result
    }

    private data class ExistingSongRow(
        val id: Long,
        val path: String,
        val title: String,
        val artist: String,
        val durationMs: Long,
        val fileSizeBytes: Long,
        val playCount: Int,
        val isException: Boolean,
    )

    private fun matchMovedSongs(
        staleRows: List<ExistingSongRow>,
        newTracks: List<ScannedAudioTrack>,
    ): List<Pair<ExistingSongRow, ScannedAudioTrack>> {
        if (staleRows.isEmpty() || newTracks.isEmpty()) return emptyList()
        val staleByFp = mutableMapOf<String, MutableList<ExistingSongRow>>()
        for (row in staleRows) {
            if (row.fileSizeBytes <= 0L || row.durationMs <= 0L) continue
            staleByFp.getOrPut("${row.fileSizeBytes}:${row.durationMs}") { mutableListOf() }.add(row)
        }
        if (staleByFp.isEmpty()) return emptyList()
        val newByFp = mutableMapOf<String, MutableList<ScannedAudioTrack>>()
        for (track in newTracks) {
            if (track.sizeBytes <= 0L || track.durationMs <= 0L) continue
            val key = "${track.sizeBytes}:${track.durationMs}"
            if (key in staleByFp) {
                newByFp.getOrPut(key) { mutableListOf() }.add(track)
            }
        }
        val matches = mutableListOf<Pair<ExistingSongRow, ScannedAudioTrack>>()
        for ((fp, newBucket) in newByFp) {
            val staleBucket = staleByFp[fp] ?: continue
            if (staleBucket.size == 1 && newBucket.size == 1) {
                matches.add(staleBucket[0] to newBucket[0])
                continue
            }
            val remStale = staleBucket.toMutableList()
            val remNew = newBucket.toMutableList()
            fun matchUnique(staleKey: (ExistingSongRow) -> String, newKey: (ScannedAudioTrack) -> String) {
                val sg = remStale.groupBy(staleKey)
                val ng = remNew.groupBy(newKey)
                for ((k, nl) in ng) {
                    val sl = sg[k]
                    if (sl != null && sl.size == 1 && nl.size == 1) {
                        matches.add(sl[0] to nl[0])
                        remStale.remove(sl[0])
                        remNew.remove(nl[0])
                    }
                }
            }
            matchUnique(
                { "${it.title.trim().lowercase()}\u0000${it.artist.trim().lowercase()}" },
                { "${it.title.trim().lowercase()}\u0000${it.artist.trim().lowercase()}" },
            )
            if (remStale.isNotEmpty() && remNew.isNotEmpty()) {
                matchUnique(
                    { File(it.path).nameWithoutExtension.trim().lowercase() },
                    { File(it.path).nameWithoutExtension.trim().lowercase() },
                )
            }
        }
        return matches
    }

    fun syncScannedTracks(
        scanned: List<ScannedAudioTrack>,
        initialViewsForNewSong: Int,
        removeMissing: Boolean = true,
    ): Int = synchronized(dbLock) {
        val db = writableDatabase
        val existingRows = mutableListOf<ExistingSongRow>()
        val existingByPath = mutableMapOf<String, Long>()
        db.rawQuery(
            "SELECT id, path, title, artist, duration, file_size_bytes, play_count, least_played_exception FROM songs",
            null,
        ).use { c ->
            while (c.moveToNext()) {
                val row = ExistingSongRow(
                    id = c.getLong(0),
                    path = c.getString(1),
                    title = c.getString(2) ?: "",
                    artist = c.getString(3) ?: "",
                    durationMs = c.getLong(4),
                    fileSizeBytes = c.getLong(5),
                    playCount = c.getInt(6),
                    isException = c.getInt(7) != 0,
                )
                existingRows.add(row)
                existingByPath[row.path] = row.id
            }
        }

        val scannedPaths = scanned.map { it.path }.toSet()
        val staleRows = existingRows.filter { it.path !in scannedPaths }
        val seenNewPaths = HashSet<String>()
        val newTracks = scanned.filter { it.path !in existingByPath && seenNewPaths.add(it.path) }
        val movedMatches = matchMovedSongs(staleRows, newTracks)
        val matchedStaleIds = movedMatches.map { it.first.id }.toSet()
        val matchedNewPaths = movedMatches.map { it.second.path }.toSet()

        // Compute initialViews strictly from surviving regular songs (matching `song_database.dart:603-621`)!
        val survivingRegularCounts = existingRows
            .filter { row ->
                !row.isException && (row.path in scannedPaths || row.id in matchedStaleIds || !removeMissing)
            }
            .map { it.playCount.coerceAtLeast(0) }
        val effectiveInitialViews = if (survivingRegularCounts.isEmpty()) {
            0
        } else {
            survivingRegularCounts.minOrNull() ?: initialViewsForNewSong.coerceAtLeast(0)
        }

        var nextId = 1L
        db.rawQuery("SELECT COALESCE(MAX(id), 0) FROM songs", null).use { c ->
            if (c.moveToFirst()) nextId = c.getLong(0) + 1L
        }

        val usedIds = HashSet<Long>(existingByPath.values)
        val presentPaths = HashSet<String>(scanned.size)
        var addedCount = 0
        db.beginTransaction()
        try {
            val now = System.currentTimeMillis()
            // Preserve moved/renamed tracks in place so play_count, tags, playlists & presets are NEVER lost!
            for ((stale, moved) in movedMatches) {
                presentPaths.add(moved.path)
                val cv = ContentValues().apply {
                    put("path", moved.path)
                    put("title", moved.title)
                    put("artist", moved.artist)
                    put("album", moved.album)
                    put("duration", moved.durationMs)
                    put("file_modified_ms", moved.dateModifiedMs)
                    put("file_size_bytes", moved.sizeBytes)
                }
                db.update("songs", cv, "id = ?", arrayOf(stale.id.toString()))
            }

            for (track in scanned) {
                if (track.path in matchedNewPaths) continue
                presentPaths.add(track.path)
                val existingId = existingByPath[track.path]
                if (existingId != null) {
                    val cv = ContentValues().apply {
                        put("title", track.title)
                        put("artist", track.artist)
                        put("album", track.album)
                        put("duration", track.durationMs)
                        put("file_modified_ms", track.dateModifiedMs)
                        put("file_size_bytes", track.sizeBytes)
                    }
                    db.update("songs", cv, "id = ?", arrayOf(existingId.toString()))
                } else {
                    val assignedId = if (track.mediaStoreId > 0L && track.mediaStoreId !in usedIds) {
                        track.mediaStoreId
                    } else {
                        while (nextId in usedIds) nextId++
                        nextId++
                    }
                    usedIds.add(assignedId)
                    val cv = ContentValues().apply {
                        put("id", assignedId)
                        put("title", track.title)
                        put("artist", track.artist)
                        put("album", track.album)
                        put("duration", track.durationMs)
                        put("path", track.path)
                        put("play_count", effectiveInitialViews.coerceAtLeast(0))
                        put("is_favorite", 0)
                        put("mood_tags", "")
                        put("added_date", track.dateAddedMs.takeIf { it > 0 } ?: now)
                        put("file_modified_ms", track.dateModifiedMs)
                        put("file_size_bytes", track.sizeBytes)
                        put("least_played_exception", 0)
                    }
                    val rowId = db.insertWithOnConflict("songs", null, cv, SQLiteDatabase.CONFLICT_IGNORE)
                    if (rowId != -1L) addedCount++
                }
            }
            if (removeMissing && presentPaths.isNotEmpty()) {
                for (row in existingRows) {
                    if (row.id in matchedStaleIds) continue
                    if (row.path !in presentPaths) {
                        db.delete("songs", "id = ?", arrayOf(row.id.toString()))
                    }
                }
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        addedCount
    }

    fun incrementPlayCount(songId: Long): Int? = synchronized(dbLock) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            db.execSQL("UPDATE songs SET play_count = play_count + 1 WHERE id = ?", arrayOf(songId))
            db.execSQL(
                "UPDATE player_state SET play_count_counted = 1 WHERE id = 1 AND current_song_id = ?",
                arrayOf(songId),
            )
            val updated = db.rawQuery("SELECT play_count FROM songs WHERE id = ?", arrayOf(songId.toString())).use { c ->
                if (c.moveToFirst()) c.getInt(0) else null
            }
            db.setTransactionSuccessful()
            updated
        } finally {
            db.endTransaction()
        }
    }

    fun applyPlayCountAdjustments(
        targetCounts: Map<Long, Int>,
        moods: Set<String> = emptySet(),
    ) {
        synchronized(dbLock) {
            if (targetCounts.isEmpty()) return
            val db = writableDatabase
            val lowerMoods = moods.map { it.lowercase() }.toSet()
            db.beginTransaction()
            try {
                if (lowerMoods.isEmpty()) {
                    // Exact `preserveTagEffectiveCounts: true` parity with nam.apk:
                    // shift existing song_tags.lp_offset by (oldCount - newCount) so per-tag effective views stay intact!
                    for ((songId, rawTarget) in targetCounts) {
                        val target = rawTarget.coerceAtLeast(0)
                        val oldCount = db.rawQuery("SELECT play_count FROM songs WHERE id = ?", arrayOf(songId.toString())).use { c ->
                            if (c.moveToFirst()) c.getInt(0) else null
                        }
                        if (oldCount != null && oldCount != target) {
                            db.execSQL(
                                "UPDATE song_tags SET lp_offset = lp_offset + ? WHERE song_id = ?",
                                arrayOf<Any?>(oldCount - target, songId),
                            )
                        }
                        db.execSQL(
                            "UPDATE songs SET play_count = ? WHERE id = ?",
                            arrayOf<Any?>(target, songId),
                        )
                    }
                } else {
                    // Adjust per-mood lp_offset so effectivePlayCount(moods) == target without touching global play_count!
                    val tagIds = mutableListOf<Long>()
                    db.rawQuery("SELECT id, name FROM tags", null).use { c ->
                        while (c.moveToNext()) {
                            if (c.getString(1).lowercase() in lowerMoods) tagIds.add(c.getLong(0))
                        }
                    }
                    for ((songId, target) in targetCounts) {
                        val basePlayCount = db.rawQuery("SELECT play_count FROM songs WHERE id = ?", arrayOf(songId.toString())).use { c ->
                            if (c.moveToFirst()) c.getInt(0) else 0
                        }
                        val newOffset = target.coerceAtLeast(0) - basePlayCount
                        for (tid in tagIds) {
                            db.execSQL(
                                "UPDATE song_tags SET lp_offset = ? WHERE song_id = ? AND tag_id = ?",
                                arrayOf<Any?>(newOffset, songId, tid),
                            )
                        }
                    }
                }
                db.setTransactionSuccessful()
            } finally {
                db.endTransaction()
            }
        }
    }

    fun setSongTagOffsets(offsetsBySong: Map<Long, Map<String, Int>>) {
        synchronized(dbLock) {
            if (offsetsBySong.isEmpty()) return
            val db = writableDatabase
            val tagIdByLower = HashMap<String, Long>()
            db.rawQuery("SELECT id, name FROM tags", null).use { c ->
                while (c.moveToNext()) {
                    tagIdByLower[c.getString(1).lowercase()] = c.getLong(0)
                }
            }
            db.beginTransaction()
            try {
                for ((songId, tagOffsets) in offsetsBySong) {
                    for ((tagName, offset) in tagOffsets) {
                        val tid = tagIdByLower[tagName.lowercase()] ?: continue
                        db.execSQL(
                            "UPDATE song_tags SET lp_offset = ? WHERE song_id = ? AND tag_id = ?",
                            arrayOf<Any?>(offset, songId, tid),
                        )
                    }
                }
                db.setTransactionSuccessful()
            } finally {
                db.endTransaction()
            }
        }
    }

    fun deleteSongById(songId: Long) {
        synchronized(dbLock) {
            writableDatabase.delete("songs", "id = ?", arrayOf(songId.toString()))
        }
    }

    fun setLeastPlayedExceptionTier(songId: Long, tier: com.namsapp.lab.domain.LeastPlayedExceptionTier) {
        synchronized(dbLock) {
            writableDatabase.execSQL(
                "UPDATE songs SET least_played_exception = ? WHERE id = ?",
                arrayOf<Any?>(tier.dbValue, songId),
            )
        }
    }

    fun setLeastPlayedExceptionTiers(tiersBySongId: Map<Long, com.namsapp.lab.domain.LeastPlayedExceptionTier>) {
        synchronized(dbLock) {
            if (tiersBySongId.isEmpty()) return
            val db = writableDatabase
            db.beginTransaction()
            try {
                for ((id, tier) in tiersBySongId) {
                    db.execSQL(
                        "UPDATE songs SET least_played_exception = ? WHERE id = ?",
                        arrayOf<Any?>(tier.dbValue, id),
                    )
                }
                db.setTransactionSuccessful()
            } finally {
                db.endTransaction()
            }
        }
    }

    fun setLeastPlayedException(songId: Long, exception: Boolean) {
        setLeastPlayedExceptionTier(
            songId,
            if (exception) com.namsapp.lab.domain.LeastPlayedExceptionTier.MIN_PLUS_ONE
            else com.namsapp.lab.domain.LeastPlayedExceptionTier.NONE,
        )
    }

    fun setLeastPlayedExceptions(songIds: Set<Long>, exception: Boolean) {
        val tier = if (exception) {
            com.namsapp.lab.domain.LeastPlayedExceptionTier.MIN_PLUS_ONE
        } else {
            com.namsapp.lab.domain.LeastPlayedExceptionTier.NONE
        }
        setLeastPlayedExceptionTiers(songIds.associateWith { tier })
    }

    fun setSongSpatialPreset(songId: Long, preset: SongSpatialPreset?) {
        synchronized(dbLock) {
            val cv = ContentValues().apply {
                if (preset == null) putNull("spatial_preset") else put("spatial_preset", preset.toJson().toString())
            }
            writableDatabase.update("songs", cv, "id = ?", arrayOf(songId.toString()))
        }
    }

    fun recordListen(songId: Long, listenedSeconds: Long) {
        synchronized(dbLock) {
            if (listenedSeconds <= 0L) return
            writableDatabase.insert(
                "listen_events",
                null,
                ContentValues().apply {
                    put("song_id", songId)
                    put("listened_at", System.currentTimeMillis())
                    put("listened_seconds", listenedSeconds)
                },
            )
        }
    }

    fun getListenStats(allSongs: List<Song>): ListenStats = synchronized(dbLock) {
        val db = readableDatabase
        val now = System.currentTimeMillis()
        val cal = Calendar.getInstance().apply {
            timeInMillis = now
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val startOfToday = cal.timeInMillis
        val last7 = now - 7L * 86_400_000L
        val last30 = now - 30L * 86_400_000L

        var totalSec = 0L
        var todaySec = 0L
        var weekSec = 0L
        var monthSec = 0L
        db.rawQuery(
            """
            SELECT
              COALESCE(SUM(listened_seconds), 0),
              COALESCE(SUM(CASE WHEN listened_at >= ? THEN listened_seconds ELSE 0 END), 0),
              COALESCE(SUM(CASE WHEN listened_at >= ? THEN listened_seconds ELSE 0 END), 0),
              COALESCE(SUM(CASE WHEN listened_at >= ? THEN listened_seconds ELSE 0 END), 0)
            FROM listen_events
            """.trimIndent(),
            arrayOf(startOfToday.toString(), last7.toString(), last30.toString()),
        ).use { c ->
            if (c.moveToFirst()) {
                totalSec = c.getLong(0)
                todaySec = c.getLong(1)
                weekSec = c.getLong(2)
                monthSec = c.getLong(3)
            }
        }
        val listenedBySong = mutableMapOf<Long, Long>()
        db.rawQuery(
            "SELECT song_id, COALESCE(SUM(listened_seconds), 0) FROM listen_events GROUP BY song_id",
            null,
        ).use { c ->
            while (c.moveToNext()) listenedBySong[c.getLong(0)] = c.getLong(1)
        }
        val topSongStats = allSongs
            .filter { it.playCount > 0 || (listenedBySong[it.id] ?: 0L) > 0L }
            .sortedWith(
                compareByDescending<Song> { it.playCount }
                    .thenByDescending { listenedBySong[it.id] ?: 0L },
            )
            .take(20)
            .map { s ->
                com.namsapp.lab.domain.TopSongStat(
                    songId = s.id,
                    title = s.title,
                    artist = s.artist,
                    playCount = s.playCount,
                    listenedSeconds = listenedBySong[s.id] ?: 0L,
                )
            }

        val songById = allSongs.associateBy { it.id }
        val daySeconds = linkedMapOf<String, Long>()
        val dayMoodCounts = mutableMapOf<String, MutableMap<String, Long>>()
        db.rawQuery(
            """
            SELECT strftime('%Y-%m-%d', listened_at / 1000, 'unixepoch', 'localtime') AS day,
                   song_id,
                   COALESCE(SUM(listened_seconds), 0)
            FROM listen_events
            GROUP BY day, song_id
            ORDER BY day DESC
            """.trimIndent(),
            null,
        ).use { c ->
            while (c.moveToNext()) {
                val day = c.getString(0) ?: continue
                val sid = c.getLong(1)
                val sec = c.getLong(2)
                daySeconds[day] = (daySeconds[day] ?: 0L) + sec
                val tags = songById[sid]?.moodTags.orEmpty()
                if (tags.isNotEmpty()) {
                    val moodMap = dayMoodCounts.getOrPut(day) { mutableMapOf() }
                    for (t in tags) moodMap[t] = (moodMap[t] ?: 0L) + sec
                }
            }
        }
        val dailyStats = daySeconds.entries.take(30).map { (day, sec) ->
            val topMood = dayMoodCounts[day]
                ?.entries
                ?.sortedByDescending { it.value }
                ?.take(2)
                ?.joinToString(", ") { it.key }
                .orEmpty()
            com.namsapp.lab.domain.DailyListenStat(day = day, listenedSeconds = sec, topMood = topMood)
        }

        ListenStats(
            totalListenSeconds = totalSec,
            todayListenSeconds = todaySec,
            last7DaysSeconds = weekSec,
            last30DaysSeconds = monthSec,
            totalPlays = allSongs.sumOf { it.playCount },
            topSongs = allSongs.sortedByDescending { it.playCount }.take(20),
            topSongStats = topSongStats,
            dailyStats = dailyStats,
        )
    }

    fun getTags(): List<TagItem> = synchronized(dbLock) {
        val list = mutableListOf<TagItem>()
        readableDatabase.rawQuery("SELECT id, name, created_at FROM tags ORDER BY name COLLATE NOCASE ASC", null).use { c ->
            while (c.moveToNext()) {
                list.add(TagItem(c.getLong(0), c.getString(1), c.getLong(2)))
            }
        }
        list
    }

    fun createTag(name: String): Long? = synchronized(dbLock) {
        val clean = name.trim()
        if (clean.isEmpty()) return null
        val id = writableDatabase.insertWithOnConflict(
            "tags",
            null,
            ContentValues().apply {
                put("name", clean)
                put("created_at", System.currentTimeMillis())
            },
            SQLiteDatabase.CONFLICT_IGNORE,
        )
        if (id == -1L) null else id
    }

    fun renameTag(tagId: Long, newName: String): Boolean = synchronized(dbLock) {
        val clean = newName.trim()
        if (clean.isEmpty()) return false
        return try {
            writableDatabase.update("tags", ContentValues().apply { put("name", clean) }, "id = ?", arrayOf(tagId.toString())) > 0
        } catch (_: Exception) {
            false
        }
    }

    fun deleteTag(tagId: Long) = synchronized(dbLock) {
        writableDatabase.delete("tags", "id = ?", arrayOf(tagId.toString()))
    }

    /**
     * Exact 1:1 port of `_tagReferenceCount` from `lib/data/song_database.dart`:
     * Computes min effective count among regular songs already in [tagId],
     * or min play count among regular [joiningSongs] when the tag currently has no regular songs.
     */
    private fun tagReferenceCount(
        db: SQLiteDatabase,
        tagId: Long,
        joiningSongs: List<Pair<Int, Boolean>>,
    ): Int {
        var minExisting: Int? = null
        db.rawQuery(
            """
            SELECT MAX(0, s.play_count + st.lp_offset) AS effective_count
            FROM song_tags st
            JOIN songs s ON s.id = st.song_id
            WHERE st.tag_id = ? AND s.least_played_exception = 0
            """.trimIndent(),
            arrayOf(tagId.toString()),
        ).use { c ->
            while (c.moveToNext()) {
                val v = c.getInt(0)
                val cur = minExisting
                if (cur == null || v < cur) minExisting = v
            }
        }
        minExisting?.let { return it }
        val regularJoining = joiningSongs.filter { !it.second }.map { it.first }
        return regularJoining.minOrNull() ?: 0
    }

    fun setSongTags(songId: Long, tagNames: Set<String>) = synchronized(dbLock) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            var songPlayCount = 0
            var isException = false
            db.rawQuery("SELECT play_count, least_played_exception FROM songs WHERE id = ?", arrayOf(songId.toString())).use { c ->
                if (c.moveToFirst()) {
                    songPlayCount = c.getInt(0)
                    isException = c.getInt(1) != 0
                }
            }
            val tagIdByLower = mutableMapOf<String, Long>()
            db.rawQuery("SELECT id, name FROM tags", null).use { c ->
                while (c.moveToNext()) tagIdByLower[c.getString(1).lowercase()] = c.getLong(0)
            }
            val existingTagIds = mutableSetOf<Long>()
            db.rawQuery("SELECT tag_id FROM song_tags WHERE song_id = ?", arrayOf(songId.toString())).use { c ->
                while (c.moveToNext()) existingTagIds.add(c.getLong(0))
            }
            val desiredTagIds = linkedSetOf<Long>()
            for (raw in tagNames) {
                val clean = raw.trim().replace(Regex("\\s+"), " ")
                if (clean.isEmpty()) continue
                val tid = tagIdByLower[clean.lowercase()] ?: db.insert(
                    "tags",
                    null,
                    ContentValues().apply {
                        put("name", clean)
                        put("created_at", System.currentTimeMillis())
                    },
                ).also { tagIdByLower[clean.lowercase()] = it }
                if (tid > 0L) desiredTagIds.add(tid)
            }
            for (removedTid in existingTagIds - desiredTagIds) {
                db.delete("song_tags", "song_id = ? AND tag_id = ?", arrayOf(songId.toString(), removedTid.toString()))
            }
            for (addedTid in desiredTagIds - existingTagIds) {
                val ref = tagReferenceCount(db, addedTid, listOf(songPlayCount to isException))
                val targetEffective = initialCountForJoin(songPlayCount, listOf(ref))
                db.insertWithOnConflict(
                    "song_tags",
                    null,
                    ContentValues().apply {
                        put("song_id", songId)
                        put("tag_id", addedTid)
                        put("lp_offset", targetEffective - songPlayCount)
                    },
                    SQLiteDatabase.CONFLICT_IGNORE,
                )
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun bulkAddTagToSongs(songIds: Set<Long>, tagName: String) {
        synchronized(dbLock) {
            val clean = tagName.trim().replace(Regex("\\s+"), " ")
            if (clean.isEmpty() || songIds.isEmpty()) return
            val db = writableDatabase
            db.beginTransaction()
            try {
                val tagId = db.rawQuery("SELECT id FROM tags WHERE name = ? COLLATE NOCASE", arrayOf(clean)).use { c ->
                    if (c.moveToFirst()) c.getLong(0) else null
                } ?: db.insert(
                    "tags",
                    null,
                    ContentValues().apply {
                        put("name", clean)
                        put("created_at", System.currentTimeMillis())
                    },
                )
                if (tagId > 0L) {
                    val alreadyInTag = mutableSetOf<Long>()
                    db.rawQuery("SELECT song_id FROM song_tags WHERE tag_id = ?", arrayOf(tagId.toString())).use { c ->
                        while (c.moveToNext()) alreadyInTag.add(c.getLong(0))
                    }
                    val joiningInfo = mutableMapOf<Long, Pair<Int, Boolean>>()
                    for (sid in songIds) {
                        if (sid in alreadyInTag) continue
                        db.rawQuery("SELECT play_count, least_played_exception FROM songs WHERE id = ?", arrayOf(sid.toString())).use { c ->
                            if (c.moveToFirst()) {
                                joiningInfo[sid] = c.getInt(0) to (c.getInt(1) != 0)
                            }
                        }
                    }
                    val ref = tagReferenceCount(db, tagId, joiningInfo.values.toList())
                    for ((sid, info) in joiningInfo) {
                        val targetEffective = initialCountForJoin(info.first, listOf(ref))
                        db.insertWithOnConflict(
                            "song_tags",
                            null,
                            ContentValues().apply {
                                put("song_id", sid)
                                put("tag_id", tagId)
                                put("lp_offset", targetEffective - info.first)
                            },
                            SQLiteDatabase.CONFLICT_IGNORE,
                        )
                    }
                }
                db.setTransactionSuccessful()
            } finally {
                db.endTransaction()
            }
        }
    }

    fun bulkRemoveTagFromSongs(songIds: Set<Long>, tagName: String) {
        synchronized(dbLock) {
            val clean = tagName.trim()
            if (clean.isEmpty() || songIds.isEmpty()) return
            val db = writableDatabase
            val tagId = db.rawQuery("SELECT id FROM tags WHERE name = ? COLLATE NOCASE", arrayOf(clean)).use { c ->
                if (c.moveToFirst()) c.getLong(0) else null
            } ?: return
            db.beginTransaction()
            try {
                for (sid in songIds) {
                    db.delete(
                        "song_tags",
                        "song_id = ? AND tag_id = ?",
                        arrayOf(sid.toString(), tagId.toString()),
                    )
                }
                db.setTransactionSuccessful()
            } finally {
                db.endTransaction()
            }
        }
    }

    fun getPlaylists(): List<UserPlaylist> = synchronized(dbLock) {
        val result = mutableListOf<UserPlaylist>()
        readableDatabase.rawQuery(
            """
            SELECT p.id, p.name, p.created_at, COUNT(ps.song_id)
            FROM playlists p
            LEFT JOIN playlist_songs ps ON ps.playlist_id = p.id
            GROUP BY p.id
            ORDER BY p.name COLLATE NOCASE ASC
            """.trimIndent(),
            null,
        ).use { c ->
            while (c.moveToNext()) {
                result.add(UserPlaylist(c.getLong(0), c.getString(1), c.getLong(2), c.getInt(3)))
            }
        }
        result
    }

    fun createPlaylist(name: String): Long? = synchronized(dbLock) {
        val clean = name.trim()
        if (clean.isEmpty()) return null
        val id = writableDatabase.insertWithOnConflict(
            "playlists",
            null,
            ContentValues().apply {
                put("name", clean)
                put("created_at", System.currentTimeMillis())
            },
            SQLiteDatabase.CONFLICT_IGNORE,
        )
        if (id == -1L) null else id
    }

    fun renamePlaylist(playlistId: Long, newName: String): Boolean = synchronized(dbLock) {
        val clean = newName.trim()
        if (clean.isEmpty()) return false
        return try {
            writableDatabase.update(
                "playlists",
                ContentValues().apply { put("name", clean) },
                "id = ?",
                arrayOf(playlistId.toString()),
            ) > 0
        } catch (_: Exception) {
            false
        }
    }

    fun deletePlaylist(playlistId: Long) = synchronized(dbLock) {
        writableDatabase.delete("playlists", "id = ?", arrayOf(playlistId.toString()))
    }

    fun getPlaylistSongIds(playlistId: Long): List<Long> = synchronized(dbLock) {
        val ids = mutableListOf<Long>()
        readableDatabase.rawQuery(
            "SELECT song_id FROM playlist_songs WHERE playlist_id = ? ORDER BY position ASC",
            arrayOf(playlistId.toString()),
        ).use { c ->
            while (c.moveToNext()) ids.add(c.getLong(0))
        }
        ids
    }

    fun addSongsToPlaylist(playlistId: Long, songIds: List<Long>) = synchronized(dbLock) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            var pos = db.rawQuery(
                "SELECT COALESCE(MAX(position), -1) FROM playlist_songs WHERE playlist_id = ?",
                arrayOf(playlistId.toString()),
            ).use { c -> if (c.moveToFirst()) c.getInt(0) + 1 else 0 }
            for (sid in songIds) {
                val res = db.insertWithOnConflict(
                    "playlist_songs",
                    null,
                    ContentValues().apply {
                        put("playlist_id", playlistId)
                        put("song_id", sid)
                        put("position", pos)
                    },
                    SQLiteDatabase.CONFLICT_IGNORE,
                )
                if (res != -1L) pos++
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun removeSongFromPlaylist(playlistId: Long, songId: Long) = synchronized(dbLock) {
        writableDatabase.delete(
            "playlist_songs",
            "playlist_id = ? AND song_id = ?",
            arrayOf(playlistId.toString(), songId.toString()),
        )
    }

    fun replacePlaylistSongs(playlistId: Long, songIds: List<Long>) = synchronized(dbLock) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            db.delete("playlist_songs", "playlist_id = ?", arrayOf(playlistId.toString()))
            songIds.forEachIndexed { idx, sid ->
                db.insertWithOnConflict(
                    "playlist_songs",
                    null,
                    ContentValues().apply {
                        put("playlist_id", playlistId)
                        put("song_id", sid)
                        put("position", idx)
                    },
                    SQLiteDatabase.CONFLICT_IGNORE,
                )
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun removeSongsFromPlaylist(playlistId: Long, songIds: Set<Long>): Unit = synchronized(dbLock) {
        if (songIds.isEmpty()) return@synchronized
        val db = writableDatabase
        db.beginTransaction()
        try {
            for (sid in songIds) {
                db.delete(
                    "playlist_songs",
                    "playlist_id = ? AND song_id = ?",
                    arrayOf(playlistId.toString(), sid.toString()),
                )
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun getPlayerState(): PlayerState? = synchronized(dbLock) {
        val db = readableDatabase
        val existingTagsLower = HashMap<String, String>()
        db.rawQuery("SELECT name FROM tags", null).use { tc ->
            while (tc.moveToNext()) {
                val n = tc.getString(0)
                existingTagsLower[n.lowercase()] = n
            }
        }
        db.rawQuery("SELECT * FROM player_state WHERE id = 1 LIMIT 1", null).use { c ->
            if (!c.moveToFirst()) return null
            val currentId = if (c.isNull(c.getColumnIndexOrThrow("current_song_id"))) null else c.getLong(c.getColumnIndexOrThrow("current_song_id"))
            val posMs = c.getLong(c.getColumnIndexOrThrow("position_ms"))
            val queueIds = decodeLongList(c.getString(c.getColumnIndexOrThrow("queue_song_ids")))
            val mode = ShuffleMode.fromWireName(c.getString(c.getColumnIndexOrThrow("shuffle_mode")))
            val rawMoods = decodeStringSet(c.getString(c.getColumnIndexOrThrow("selected_moods")))
            val moods = rawMoods.mapNotNull { existingTagsLower[it.lowercase()] }.toSet()
            val eightD = c.getInt(c.getColumnIndexOrThrow("is_eight_d_enabled")) == 1
            val liveSpace = c.getInt(c.getColumnIndexOrThrow("is_live_space_enabled")) == 1
            val counted = c.getInt(c.getColumnIndexOrThrow("play_count_counted")) == 1
            val accMs = c.getLong(c.getColumnIndexOrThrow("play_count_accumulated_ms"))
            val pendingMs = c.getLong(c.getColumnIndexOrThrow("pending_listen_ms"))
            val qIdx = c.getInt(c.getColumnIndexOrThrow("queue_index"))
            val cycleIds = decodeLongList(c.getString(c.getColumnIndexOrThrow("cycle_song_ids")))
            PlayerState(
                currentSongId = currentId,
                positionMs = posMs,
                queueSongIds = queueIds,
                shuffleMode = if (mode.requiresMoods && moods.isEmpty()) ShuffleMode.OFF else mode,
                selectedMoods = moods,
                isEightDEnabled = eightD,
                isLiveSpaceEnabled = liveSpace,
                playCountCounted = counted,
                playCountAccumulatedMs = accMs,
                pendingListenMs = pendingMs,
                queueIndex = qIdx,
                cycleSongIds = cycleIds,
            )
        }
    }

    fun savePlayerState(state: PlayerState) = synchronized(dbLock) {
        val db = writableDatabase
        val queueJson = JSONArray(state.queueSongIds).toString()
        val cycleJson = JSONArray(state.cycleSongIds).toString()
        val moodsJson = JSONArray(state.selectedMoods.toList()).toString()
        db.execSQL(
            """
            INSERT INTO player_state (
                id, current_song_id, position_ms, queue_song_ids, shuffle_mode,
                selected_moods, is_eight_d_enabled, is_live_space_enabled,
                play_count_counted, play_count_accumulated_ms, pending_listen_ms,
                queue_index, cycle_song_ids
            )
            VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                current_song_id = excluded.current_song_id,
                position_ms = excluded.position_ms,
                queue_song_ids = excluded.queue_song_ids,
                shuffle_mode = excluded.shuffle_mode,
                selected_moods = excluded.selected_moods,
                is_eight_d_enabled = excluded.is_eight_d_enabled,
                is_live_space_enabled = excluded.is_live_space_enabled,
                play_count_counted = CASE
                    WHEN player_state.current_song_id = excluded.current_song_id
                      AND player_state.play_count_counted = 1
                      AND excluded.play_count_counted = 0
                      AND excluded.play_count_accumulated_ms >= 2000
                    THEN 1
                    ELSE excluded.play_count_counted
                END,
                play_count_accumulated_ms = excluded.play_count_accumulated_ms,
                pending_listen_ms = excluded.pending_listen_ms,
                queue_index = excluded.queue_index,
                cycle_song_ids = excluded.cycle_song_ids
            """.trimIndent(),
            arrayOf<Any?>(
                state.currentSongId,
                state.positionMs,
                queueJson,
                state.shuffleMode.wireName,
                moodsJson,
                if (state.isEightDEnabled) 1 else 0,
                if (state.isLiveSpaceEnabled) 1 else 0,
                if (state.playCountCounted) 1 else 0,
                state.playCountAccumulatedMs,
                state.pendingListenMs,
                state.queueIndex,
                cycleJson,
            ),
        )
    }

    fun getSettings(): AppSettings = synchronized(dbLock) {
        val map = mutableMapOf<String, String>()
        readableDatabase.rawQuery("SELECT key, value FROM app_settings", null).use { c ->
            while (c.moveToNext()) map[c.getString(0)] = c.getString(1)
        }
        val rawRepeat = RepeatMode.fromWireName(map["repeat_mode"])
        val orbitRadius = (map["orbit_radius"]?.toDoubleOrNull() ?: 1.0).coerceIn(0.1, 5.0)
        val spatialDepth = (map["spatial_depth"]?.toDoubleOrNull() ?: orbitRadius).coerceIn(0.0, 1.0)
        AppSettings(
            minimumDurationSeconds = map["minimum_duration_seconds"]?.toIntOrNull() ?: 30,
            leastPlayedMaxGap = (map["least_played_max_gap"]?.toIntOrNull() ?: LEAST_PLAYED_MAX_GAP).coerceIn(1, 20),
            scanDirectories = decodeStringList(map["scan_directories"]),
            excludedDirectories = decodeStringList(map["excluded_directories"]),
            languageCode = map["language"] ?: map["language_code"] ?: "system",
            themePreference = ThemePreference.fromWireName(map["theme"] ?: map["theme_preference"]),
            eightDEnabled = map["eight_d_enabled"] == "true" || map["eight_d_enabled"] == "1",
            liveSpaceEnabled = map["live_space_enabled"] == "true" || map["live_space_enabled"] == "1",
            orbitSpeedSeconds = (map["orbit_speed_seconds"]?.toIntOrNull() ?: 7).coerceIn(1, 120),
            orbitRadius = orbitRadius,
            spatialDepth = spatialDepth,
            crossfadeSeconds = (map["crossfade_seconds"]?.toIntOrNull() ?: 0).coerceIn(0, 12),
            // Exact parity with `song_repository.dart:223-225`: Repeat ONCE resets to OFF on cold launch!
            repeatMode = if (rawRepeat == RepeatMode.ONCE) RepeatMode.OFF else rawRepeat,
            animatedBackgroundEnabled = map["animated_background_enabled"]?.let { it != "false" && it != "0" } ?: true,
            outputProfile = SpatialOutputProfile.fromWireName(map["output_profile"]),
            spatialPattern = SpatialPatternKind.fromWireName(map["spatial_pattern"]),
            panWidth = (map["pan_width"]?.toDoubleOrNull() ?: 0.85).coerceIn(0.0, 1.0),
            liveSpaceWidth = (map["live_space_width"]?.toDoubleOrNull() ?: DEFAULT_LIVE_SPACE_WIDTH).coerceIn(0.0, 1.0),
            liveSpaceDepth = (map["live_space_depth"]?.toDoubleOrNull() ?: DEFAULT_LIVE_SPACE_DEPTH).coerceIn(0.0, 1.0),
            liveSpacePreset = SpatialLiveRoomPreset.fromWireName(map["live_space_preset"]),
            liveSpaceTone = SpatialLiveTonePreset.fromWireName(map["live_space_tone"]),
            liveSpaceSpeed = (map["live_space_speed"]?.toDoubleOrNull() ?: 1.0).coerceIn(0.5, 1.25),
            liveSpacePreservePitch = map["live_space_preserve_pitch"] == "true" || map["live_space_preserve_pitch"] == "1",
            warmth = ((map["warmth"] ?: map["warmth_db"])?.toDoubleOrNull() ?: 0.0).coerceIn(-3.0, 3.0),
            carSeatPosition = SpatialCarSeat.fromWireName(map["car_seat_position"]),
            autoSuggestProfile = map["auto_suggest_profile"] == "true" || map["auto_suggest_profile"] == "1",
            hardwareOffloadEnabled = map["hardware_offload_enabled"]?.let { it != "false" && it != "0" } ?: true,
        )
    }

    fun saveSettings(s: AppSettings) = synchronized(dbLock) {
        val db = writableDatabase
        val pairs = mapOf(
            "minimum_duration_seconds" to s.minimumDurationSeconds.toString(),
            "least_played_max_gap" to s.leastPlayedMaxGap.toString(),
            "scan_directories" to JSONArray(s.scanDirectories).toString(),
            "excluded_directories" to JSONArray(s.excludedDirectories).toString(),
            // Bidirectional compatibility with `nam.apk` (`song_repository.dart`):
            // exact keys `language` / `theme` and string booleans `"true"` / `"false"`.
            "language" to s.languageCode,
            "theme" to s.themePreference.wireName,
            "eight_d_enabled" to if (s.eightDEnabled) "true" else "false",
            "live_space_enabled" to if (s.liveSpaceEnabled) "true" else "false",
            "orbit_speed_seconds" to s.orbitSpeedSeconds.toString(),
            "spatial_rotation_default_v7_migrated" to "true",
            "orbit_radius" to s.orbitRadius.toString(),
            "spatial_depth" to s.spatialDepth.toString(),
            "crossfade_seconds" to s.crossfadeSeconds.toString(),
            "repeat_mode" to s.repeatMode.wireName,
            "animated_background_enabled" to if (s.animatedBackgroundEnabled) "true" else "false",
            "output_profile" to s.outputProfile.toWireName(),
            "spatial_pattern" to s.spatialPattern.toWireName(),
            "pan_width" to s.panWidth.toString(),
            "live_space_width" to s.liveSpaceWidth.toString(),
            "live_space_depth" to s.liveSpaceDepth.toString(),
            "live_space_preset" to s.liveSpacePreset.toWireName(),
            "live_space_tone" to s.liveSpaceTone.toWireName(),
            "live_space_speed" to s.liveSpaceSpeed.toString(),
            "live_space_preserve_pitch" to if (s.liveSpacePreservePitch) "true" else "false",
            "warmth" to s.warmth.toString(),
            "warmth_db" to s.warmth.toString(),
            "car_seat_position" to s.carSeatPosition.toWireName(),
            "auto_suggest_profile" to if (s.autoSuggestProfile) "true" else "false",
            "hardware_offload_enabled" to if (s.hardwareOffloadEnabled) "true" else "false",
        )
        db.beginTransaction()
        try {
            for ((k, v) in pairs) {
                db.insertWithOnConflict(
                    "app_settings",
                    null,
                    ContentValues().apply {
                        put("key", k)
                        put("value", v)
                    },
                    SQLiteDatabase.CONFLICT_REPLACE,
                )
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun exportDatabase(output: OutputStream): Boolean = synchronized(dbLock) {
        try {
            // Step the cursor via moveToFirst() so Android SQLite actually executes the WAL checkpoint!
            writableDatabase.rawQuery("PRAGMA wal_checkpoint(TRUNCATE)", null).use { it.moveToFirst() }
            close()
            val dbFile = context.getDatabasePath(databaseName)
            if (!dbFile.isFile) return false
            dbFile.inputStream().use { it.copyTo(output) }
            output.flush()
            true
        } catch (_: Exception) {
            false
        }
    }

    fun importDatabase(input: InputStream): Boolean = synchronized(dbLock) {
        val dbFile = context.getDatabasePath(databaseName)
        val tempFile = File(dbFile.parentFile, "${databaseName}.import_tmp")
        val backupFile = File(dbFile.parentFile, "${databaseName}.import_bak")
        try {
            tempFile.outputStream().use { input.copyTo(it) }
            val header = ByteArray(16)
            val bytesRead = tempFile.inputStream().use { it.read(header) }
            if (bytesRead < 16 || String(header, 0, 15, Charsets.US_ASCII) != "SQLite format 3") {
                tempFile.delete()
                return false
            }
            // Validate integrity & required tables BEFORE touching the live database!
            val valid = try {
                SQLiteDatabase.openDatabase(tempFile.path, null, SQLiteDatabase.OPEN_READONLY).use { checkDb ->
                    val integrityOk = checkDb.rawQuery("PRAGMA quick_check", null).use { c ->
                        c.moveToFirst() && c.getString(0).equals("ok", ignoreCase = true)
                    }
                    if (!integrityOk) return@use false
                    val tables = HashSet<String>()
                    checkDb.rawQuery("SELECT name FROM sqlite_master WHERE type='table'", null).use { c ->
                        while (c.moveToNext()) tables.add(c.getString(0).lowercase())
                    }
                    "songs" in tables && "app_settings" in tables
                }
            } catch (_: Exception) {
                false
            }
            if (!valid) {
                tempFile.delete()
                return false
            }

            close()
            File("${dbFile.path}-wal").delete()
            File("${dbFile.path}-shm").delete()
            File("${dbFile.path}-journal").delete()
            backupFile.delete()
            val backedUp = if (dbFile.exists()) dbFile.renameTo(backupFile) else false
            if (!tempFile.renameTo(dbFile)) {
                if (backedUp) backupFile.renameTo(dbFile)
                tempFile.delete()
                return false
            }
            return try {
                // Trigger onUpgrade if imported backup was < v12 and verify opening cleanly
                writableDatabase.rawQuery("SELECT COUNT(*) FROM songs", null).use { it.moveToFirst() }
                backupFile.delete()
                true
            } catch (_: Exception) {
                close()
                dbFile.delete()
                File("${dbFile.path}-wal").delete()
                File("${dbFile.path}-shm").delete()
                File("${dbFile.path}-journal").delete()
                if (backedUp) backupFile.renameTo(dbFile)
                false
            }
        } catch (_: Exception) {
            tempFile.delete()
            false
        }
    }

    private fun decodeLongList(raw: String?): List<Long> {
        if (raw.isNullOrBlank()) return emptyList()
        return try {
            val arr = JSONArray(raw)
            List(arr.length()) { arr.getLong(it) }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun decodeStringList(raw: String?): List<String> {
        if (raw.isNullOrBlank()) return emptyList()
        return try {
            val arr = JSONArray(raw)
            List(arr.length()) { arr.getString(it) }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun decodeStringSet(raw: String?): Set<String> = decodeStringList(raw).toSet()
}
