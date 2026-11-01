import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/app_constants.dart';
import '../domain/player_state.dart';
import '../domain/song.dart';
import '../domain/shuffle_mode.dart';
import '../domain/tag_item.dart';
import '../domain/user_playlist.dart';

class SongDatabase {
  static const _databaseName = songDatabaseName;
  static const _table = 'songs';
  static const _playerStateTable = 'player_state';
  static const _playlistTable = 'playlists';
  static const _playlistSongsTable = 'playlist_songs';
  static const _settingsTable = 'app_settings';
  static const _listenEventsTable = 'listen_events';
  static const _scanFilesTable = 'scan_files';
  static const _databaseVersion = 7;
  static const _tagsTable = 'tags';
  static const _songTagsTable = 'song_tags';
  static const _defaultTags = [
    'Chill',
    'Buồn',
    'Năng lượng',
    'Tập trung',
    'Vui vẻ',
    'Lãng mạn',
    'Workout',
  ];

  SongDatabase({DatabaseFactory? factory, String? databasePath})
      : _factory = factory ?? databaseFactory,
        _databasePath = databasePath;

  final DatabaseFactory _factory;
  final String? _databasePath;
  Database? _database;

  Future<Database> get database async {
    if (_database case final database?) return database;
    final path = _databasePath ??
        p.join(await _factory.getDatabasesPath(), _databaseName);
    final database = await _factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _databaseVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await _createSongsTable(db);
          await _createSongIndexes(db);
          await _createPlayerStateTable(db);
          await _upgradeToVersion3(db);
          await _upgradeToVersion4(db);
          await _upgradeToVersion5(db);
          await _upgradeToVersion6(db);
          await _upgradeToVersion7(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 1) {
            await _createSongsTable(db);
            await _createSongIndexes(db);
          }
          if (oldVersion < 2) await _createPlayerStateTable(db);
          if (oldVersion < 3) await _upgradeToVersion3(db);
          if (oldVersion < 4) await _upgradeToVersion4(db);
          if (oldVersion < 5) await _upgradeToVersion5(db);
          if (oldVersion < 6) await _upgradeToVersion6(db);
          if (oldVersion < 7) await _upgradeToVersion7(db);
        },
      ),
    );
    _database = database;
    return database;
  }

  Future<void> _createSongsTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE $_table (
        id INTEGER PRIMARY KEY,
        title TEXT NOT NULL,
        artist TEXT NOT NULL,
        album TEXT NOT NULL,
        duration INTEGER NOT NULL,
        path TEXT NOT NULL UNIQUE,
        play_count INTEGER NOT NULL DEFAULT 0,
        is_favorite INTEGER NOT NULL DEFAULT 0,
        mood_tags TEXT NOT NULL DEFAULT '',
        added_date INTEGER NOT NULL
      )
    ''');
  }

  Future<void> _createSongIndexes(DatabaseExecutor db) async {
    await db.execute(
        'CREATE INDEX songs_title_idx ON $_table(title COLLATE NOCASE)');
    await db.execute(
        'CREATE INDEX songs_artist_idx ON $_table(artist COLLATE NOCASE)');
    await db.execute('CREATE INDEX songs_favorite_idx ON $_table(is_favorite)');
    await db.execute(
        'CREATE INDEX songs_play_count_idx ON $_table(play_count DESC)');
    await db.execute(
        'CREATE INDEX songs_added_date_idx ON $_table(added_date DESC)');
    await db.execute('CREATE INDEX songs_mood_tags_idx ON $_table(mood_tags)');
  }

  Future<void> _createPlayerStateTable(DatabaseExecutor db) => db.execute('''
        CREATE TABLE $_playerStateTable (
          id INTEGER PRIMARY KEY CHECK (id = 1),
          current_song_id INTEGER,
          position_ms INTEGER NOT NULL,
          queue_song_ids TEXT NOT NULL,
          shuffle_mode TEXT NOT NULL,
          selected_moods TEXT NOT NULL,
          is_eight_d_enabled INTEGER NOT NULL
        )
      ''');

  Future<void> _upgradeToVersion3(DatabaseExecutor db) async {
    await db.execute(
        'ALTER TABLE $_table ADD COLUMN file_modified_ms INTEGER NOT NULL DEFAULT 0');
    await db.execute(
        'ALTER TABLE $_table ADD COLUMN file_size_bytes INTEGER NOT NULL DEFAULT 0');
    await db.execute('''
      CREATE TABLE $_playlistTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE COLLATE NOCASE,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE $_playlistSongsTable (
        playlist_id INTEGER NOT NULL REFERENCES $_playlistTable(id) ON DELETE CASCADE,
        song_id INTEGER NOT NULL REFERENCES $_table(id) ON DELETE CASCADE,
        position INTEGER NOT NULL,
        PRIMARY KEY (playlist_id, song_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE $_settingsTable (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE $_listenEventsTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        song_id INTEGER NOT NULL,
        listened_at INTEGER NOT NULL,
        listened_seconds INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE $_scanFilesTable (
        path TEXT PRIMARY KEY,
        modified_ms INTEGER NOT NULL,
        size_bytes INTEGER NOT NULL
      )
    ''');
  }

  Future<void> _upgradeToVersion4(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE $_tagsTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE COLLATE NOCASE,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE $_songTagsTable (
        song_id INTEGER NOT NULL REFERENCES $_table(id) ON DELETE CASCADE,
        tag_id INTEGER NOT NULL REFERENCES $_tagsTable(id) ON DELETE CASCADE,
        PRIMARY KEY (song_id, tag_id)
      )
    ''');
    await db.execute(
      'CREATE INDEX song_tags_tag_id_idx ON $_songTagsTable(tag_id)',
    );
    final createdAt = DateTime.now().millisecondsSinceEpoch;
    for (final name in _defaultTags) {
      await db.insert(_tagsTable, {'name': name, 'created_at': createdAt});
    }

    final songs = await db.query(_table, columns: ['id', 'mood_tags']);
    for (final song in songs) {
      final songId = song['id'] as int;
      final names = (song['mood_tags'] as String)
          .split(',')
          .map(_normalizeLegacyTag)
          .where((name) => name.isNotEmpty)
          .toSet();
      for (final name in names) {
        final existingTagId = await _findTagIdByName(db, name);
        final tagId = existingTagId ??
            await db.insert(_tagsTable, {
              'name': name,
              'created_at': createdAt,
            });
        await db.insert(
          _songTagsTable,
          {'song_id': songId, 'tag_id': tagId},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    }
  }

  Future<void> _upgradeToVersion5(DatabaseExecutor db) => db.execute(
        'ALTER TABLE $_table ADD COLUMN least_played_exception INTEGER NOT NULL DEFAULT 0',
      );

  Future<void> _upgradeToVersion6(DatabaseExecutor db) async {
    await db.execute(
      'CREATE INDEX listen_events_listened_at_idx '
      'ON $_listenEventsTable(listened_at)',
    );
    await db.execute(
      'CREATE INDEX listen_events_song_id_idx '
      'ON $_listenEventsTable(song_id)',
    );
  }

  Future<void> _upgradeToVersion7(DatabaseExecutor db) async {
    final tables = await db.rawQuery(
      'SELECT name FROM sqlite_master WHERE type = ? AND name = ?',
      ['table', _playerStateTable],
    );
    if (tables.isEmpty) await _createPlayerStateTable(db);

    final columns = await db.rawQuery('PRAGMA table_info($_playerStateTable)');
    if (columns.any((column) => column['name'] == 'is_live_space_enabled')) {
      return;
    }
    await db.execute(
      'ALTER TABLE $_playerStateTable ADD COLUMN '
      'is_live_space_enabled INTEGER NOT NULL DEFAULT 0',
    );
  }

  Future<PlayerState?> getPlayerState() async {
    final rows = await (await database).query(
      _playerStateTable,
      where: 'id = 1',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    final modeName = row['shuffle_mode'] as String;
    final mode = ShuffleMode.values.where((value) => value.name == modeName);
    if (mode.isEmpty) {
      throw FormatException('Unsupported stored shuffle mode: $modeName');
    }
    final selectedMoods =
        (jsonDecode(row['selected_moods'] as String) as List<dynamic>)
            .map((mood) => mood as String)
            .toSet();
    final tagRows = await (await database).query(
      _tagsTable,
      columns: ['name'],
    );
    final existingTags = tagRows.map((tag) => tag['name'] as String).toSet();
    selectedMoods.removeWhere((mood) => !existingTags.contains(mood));
    return PlayerState(
      currentSongId: row['current_song_id'] as int?,
      positionMs: row['position_ms'] as int,
      queueSongIds:
          (jsonDecode(row['queue_song_ids'] as String) as List<dynamic>)
              .map((id) => id as int)
              .toList(growable: false),
      shuffleMode: mode.first == ShuffleMode.mood && selectedMoods.isEmpty
          ? ShuffleMode.off
          : mode.first,
      selectedMoods: selectedMoods,
      isEightDEnabled: row['is_eight_d_enabled'] == 1,
      isLiveSpaceEnabled: row['is_live_space_enabled'] == 1,
    );
  }

  Future<void> savePlayerState(PlayerState state) async {
    await (await database).insert(
      _playerStateTable,
      {
        'id': 1,
        'current_song_id': state.currentSongId,
        'position_ms': state.positionMs,
        'queue_song_ids': jsonEncode(state.queueSongIds),
        'shuffle_mode': state.shuffleMode.name,
        'selected_moods': jsonEncode(state.selectedMoods.toList()),
        'is_eight_d_enabled': state.isEightDEnabled ? 1 : 0,
        'is_live_space_enabled': state.isLiveSpaceEnabled ? 1 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteSongByPath(String path) async {
    await (await database).delete(_table, where: 'path = ?', whereArgs: [path]);
  }

  Future<List<Song>> getSongs({String orderBy = 'title COLLATE NOCASE'}) async {
    const validOrderings = {
      'title COLLATE NOCASE',
      'play_count DESC',
      'added_date DESC',
    };
    if (!validOrderings.contains(orderBy)) {
      throw ArgumentError.value(
          orderBy, 'orderBy', 'Unsupported song ordering');
    }
    final rows = await (await database).rawQuery('''
      SELECT s.*,
        COALESCE(json_group_array(t.name)
          FILTER (WHERE t.id IS NOT NULL), '[]') AS mood_tags
      FROM $_table s
      LEFT JOIN $_songTagsTable st ON st.song_id = s.id
      LEFT JOIN $_tagsTable t ON t.id = st.tag_id
      GROUP BY s.id
      ORDER BY ${orderBy.replaceAll('title', 's.title').replaceAll('play_count', 's.play_count').replaceAll('added_date', 's.added_date')}
    ''');
    return rows.map(Song.fromMap).toList(growable: false);
  }

  Future<List<Song>> getSongsByIds(Set<int> songIds) async {
    if (songIds.isEmpty) return const [];
    final db = await database;
    final songs = <Song>[];
    final ids = songIds.toList(growable: false);
    for (var offset = 0; offset < ids.length; offset += 500) {
      final batch = ids.skip(offset).take(500).toList(growable: false);
      final placeholders = List.filled(batch.length, '?').join(',');
      final rows = await db.rawQuery('''
        SELECT s.*,
          COALESCE(json_group_array(t.name)
            FILTER (WHERE t.id IS NOT NULL), '[]') AS mood_tags
        FROM $_table s
        LEFT JOIN $_songTagsTable st ON st.song_id = s.id
        LEFT JOIN $_tagsTable t ON t.id = st.tag_id
        WHERE s.id IN ($placeholders)
        GROUP BY s.id
      ''', batch);
      songs.addAll(rows.map(Song.fromMap));
    }
    return songs;
  }

  Future<void> synchronize(List<Song> songs) async {
    final db = await database;
    await db.transaction((transaction) async {
      final existingPaths = (await transaction.query(_table, columns: ['path']))
          .map((row) => row['path'] as String)
          .toSet();
      final scannedPaths = songs.map((song) => song.path).toSet();
      final batch = transaction.batch();
      for (final stalePath in existingPaths.difference(scannedPaths)) {
        batch.delete(_table, where: 'path = ?', whereArgs: [stalePath]);
      }
      for (final song in songs) {
        batch.rawInsert(
          '''
          INSERT INTO $_table
            (title,artist,album,duration,path,play_count,is_favorite,mood_tags,added_date,file_modified_ms,file_size_bytes)
          VALUES (?,?,?,?,?,0,0,'',?,?,?)
          ON CONFLICT(path) DO UPDATE SET
            title=excluded.title,
            artist=excluded.artist,
            album=excluded.album,
            duration=excluded.duration,
            file_modified_ms=excluded.file_modified_ms,
            file_size_bytes=excluded.file_size_bytes
          ''',
          [
            song.title,
            song.artist,
            song.album,
            song.durationMs,
            song.path,
            song.addedDate,
            song.fileModifiedMs,
            song.fileSizeBytes,
          ],
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> setFavorite(int id, bool favorite) async {
    await (await database).update(
      _table,
      {'is_favorite': favorite ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> setLeastPlayedException(int id, bool enabled) async {
    await (await database).update(
      _table,
      {'least_played_exception': enabled ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> setMoods(int id, List<String> moods) async {
    final db = await database;
    final ids = <int>[];
    for (final mood in moods) {
      final normalized = _normalizeTag(mood);
      final existingTagId = await _findTagIdByName(db, normalized);
      ids.add(existingTagId ?? await createTag(normalized));
    }
    await setSongTags(id, ids.toSet());
  }

  Future<List<TagItem>> getTags() async {
    final rows = await (await database).rawQuery('''
      SELECT t.id, t.name, COUNT(st.song_id) AS song_count
      FROM $_tagsTable t
      LEFT JOIN $_songTagsTable st ON st.tag_id = t.id
      GROUP BY t.id
      ORDER BY t.name COLLATE NOCASE
    ''');
    return rows
        .map((row) => TagItem(
              id: row['id'] as int,
              name: row['name'] as String,
              songCount: row['song_count'] as int,
            ))
        .toList(growable: false);
  }

  Future<int> createTag(String name) async {
    final normalized = _normalizeTag(name);
    await _ensureTagNameAvailable(normalized);
    return (await database).insert(_tagsTable, {
      'name': normalized,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> renameTag(int id, String name) async {
    final normalized = _normalizeTag(name);
    await _ensureTagNameAvailable(normalized, excludingId: id);
    final updated = await (await database).update(
      _tagsTable,
      {'name': normalized},
      where: 'id = ?',
      whereArgs: [id],
    );
    if (updated != 1) throw const TagException(TagError.missing);
  }

  Future<int> deleteTag(int id) async {
    final db = await database;
    final count = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM $_songTagsTable WHERE tag_id = ?',
          [id],
        )) ??
        0;
    await db.delete(_tagsTable, where: 'id = ?', whereArgs: [id]);
    return count;
  }

  Future<void> setSongTags(int songId, Set<int> tagIds) async {
    final db = await database;
    await db.transaction((txn) async {
      final validIds = (await txn.query(_tagsTable, columns: ['id']))
          .map((row) => row['id'] as int)
          .toSet();
      if (!validIds.containsAll(tagIds)) {
        throw const TagException(TagError.missing);
      }
      await txn
          .delete(_songTagsTable, where: 'song_id = ?', whereArgs: [songId]);
      for (final tagId in tagIds) {
        await txn.insert(_songTagsTable, {'song_id': songId, 'tag_id': tagId});
      }
    });
  }

  Future<void> addTagsToSongs(Set<int> songIds, Set<int> tagIds) async {
    final db = await database;
    await db.transaction((txn) async {
      for (final tagId in tagIds) {
        final rows = await txn.query(
          _tagsTable,
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [tagId],
          limit: 1,
        );
        if (rows.isEmpty) throw const TagException(TagError.missing);
      }
      final batch = txn.batch();
      for (final songId in songIds) {
        for (final tagId in tagIds) {
          batch.insert(
            _songTagsTable,
            {'song_id': songId, 'tag_id': tagId},
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> removeTagsFromSongs(Set<int> songIds, Set<int> tagIds) async {
    final db = await database;
    await db.transaction((txn) async {
      for (final tagId in tagIds) {
        final rows = await txn.query(
          _tagsTable,
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [tagId],
          limit: 1,
        );
        if (rows.isEmpty) throw const TagException(TagError.missing);
      }
      final batch = txn.batch();
      for (final songId in songIds) {
        for (final tagId in tagIds) {
          batch.delete(
            _songTagsTable,
            where: 'song_id = ? AND tag_id = ?',
            whereArgs: [songId, tagId],
          );
        }
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> _ensureTagNameAvailable(
    String name, {
    int? excludingId,
  }) async {
    final rows =
        await (await database).query(_tagsTable, columns: ['id', 'name']);
    if (rows.any(
      (row) =>
          row['id'] != excludingId &&
          (row['name'] as String).toLowerCase() == name.toLowerCase(),
    )) {
      throw const TagException(TagError.duplicate);
    }
  }

  Future<int?> _findTagIdByName(DatabaseExecutor db, String name) async {
    final rows = await db.query(_tagsTable, columns: ['id', 'name']);
    for (final row in rows) {
      if ((row['name'] as String).toLowerCase() == name.toLowerCase()) {
        return row['id'] as int;
      }
    }
    return null;
  }

  String _normalizeTag(String name) {
    final normalized = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.isEmpty) throw const TagException(TagError.empty);
    if (normalized.runes.length > 24) {
      throw const TagException(TagError.tooLong);
    }
    return normalized;
  }

  String _normalizeLegacyTag(String name) =>
      name.trim().replaceAll(RegExp(r'\s+'), ' ');

  Future<void> incrementPlayCount(int id) async {
    await (await database).rawUpdate(
      'UPDATE $_table SET play_count = play_count + 1 WHERE id = ?',
      [id],
    );
  }

  Future<List<UserPlaylist>> getPlaylists() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT
        p.id AS playlist_id,
        p.name AS playlist_name,
        p.created_at AS playlist_created_at,
        s.*,
        s.id AS song_id,
        COALESCE(json_group_array(t.name)
          FILTER (WHERE t.id IS NOT NULL), '[]') AS mood_tags
      FROM $_playlistTable p
      LEFT JOIN $_playlistSongsTable ps ON ps.playlist_id = p.id
      LEFT JOIN $_table s ON s.id = ps.song_id
      LEFT JOIN $_songTagsTable st ON st.song_id = s.id
      LEFT JOIN $_tagsTable t ON t.id = st.tag_id
      GROUP BY p.id, s.id
      ORDER BY p.name COLLATE NOCASE, ps.position
    ''');
    final songsByPlaylist = <int, List<Song>>{};
    final playlistInfo = <int, ({String name, int createdAt})>{};
    for (final row in rows) {
      final playlistId = row['playlist_id'] as int;
      playlistInfo.putIfAbsent(
        playlistId,
        () => (
          name: row['playlist_name'] as String,
          createdAt: row['playlist_created_at'] as int,
        ),
      );
      if (row['song_id'] == null) continue;
      songsByPlaylist
          .putIfAbsent(playlistId, () => <Song>[])
          .add(Song.fromMap(row));
    }
    return playlistInfo.entries
        .map(
          (entry) => UserPlaylist(
            id: entry.key,
            name: entry.value.name,
            createdAt: entry.value.createdAt,
            songs: List.unmodifiable(songsByPlaylist[entry.key] ?? const []),
          ),
        )
        .toList(growable: false);
  }

  Future<int> createPlaylist(String name) async {
    final normalized = name.trim();
    if (normalized.isEmpty) throw ArgumentError.value(name, 'name');
    return (await database).insert(_playlistTable, {
      'name': normalized,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> renamePlaylist(int id, String name) async {
    final normalized = name.trim();
    if (normalized.isEmpty) throw ArgumentError.value(name, 'name');
    final changed = await (await database).update(
      _playlistTable,
      {'name': normalized},
      where: 'id = ?',
      whereArgs: [id],
    );
    if (changed != 1) throw StateError('Playlist $id no longer exists.');
  }

  Future<void> deletePlaylist(int id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(_playlistSongsTable,
          where: 'playlist_id = ?', whereArgs: [id]);
      await txn.delete(_playlistTable, where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<void> setPlaylistSongs(int id, List<Song> songs) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(_playlistSongsTable,
          where: 'playlist_id = ?', whereArgs: [id]);
      for (var index = 0; index < songs.length; index++) {
        await txn.insert(_playlistSongsTable, {
          'playlist_id': id,
          'song_id': songs[index].id,
          'position': index,
        });
      }
    });
  }

  Future<Map<String, String>> getSettings() async {
    final rows = await (await database).query(_settingsTable);
    return {
      for (final row in rows) row['key'] as String: row['value'] as String,
    };
  }

  Future<void> saveSettings(Map<String, String> values) async {
    final db = await database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final entry in values.entries) {
        batch.insert(
          _settingsTable,
          {'key': entry.key, 'value': entry.value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> recordListen(int songId, Duration listened) async {
    if (listened.inSeconds <= 0) return;
    await (await database).insert(_listenEventsTable, {
      'song_id': songId,
      'listened_at': DateTime.now().millisecondsSinceEpoch,
      'listened_seconds': listened.inSeconds,
    });
  }

  Future<List<Map<String, Object?>>> getListenStatistics() async =>
      (await database).rawQuery('''
        SELECT s.id, s.title, s.artist, s.play_count,
          COALESCE(SUM(e.listened_seconds), 0) AS listened_seconds
        FROM $_table s
        LEFT JOIN $_listenEventsTable e ON e.song_id = s.id
        GROUP BY s.id
        ORDER BY s.play_count DESC, listened_seconds DESC
      ''');

  Future<List<Map<String, Object?>>> getDailyListenStatistics() async =>
      (await database).rawQuery('''
        WITH daily_totals AS (
          SELECT date(listened_at / 1000, 'unixepoch', 'localtime') AS day,
            SUM(listened_seconds) AS listened_seconds,
            COUNT(*) AS plays
          FROM $_listenEventsTable
          GROUP BY day
        ),
        mood_totals AS (
          SELECT date(e.listened_at / 1000, 'unixepoch', 'localtime') AS day,
            t.id AS tag_id,
            t.name,
            SUM(e.listened_seconds) AS listened_seconds
          FROM $_listenEventsTable e
          INNER JOIN $_songTagsTable st ON st.song_id = e.song_id
          INNER JOIN $_tagsTable t ON t.id = st.tag_id
          GROUP BY day, t.id
        ),
        top_mood_scores AS (
          SELECT day, MAX(listened_seconds) AS listened_seconds
          FROM mood_totals
          GROUP BY day
        ),
        top_moods AS (
          SELECT m.day, MIN(m.name COLLATE NOCASE) AS name
          FROM mood_totals m
          INNER JOIN top_mood_scores s
            ON s.day = m.day AND s.listened_seconds = m.listened_seconds
          GROUP BY m.day
        )
        SELECT d.day, d.listened_seconds, d.plays,
          COALESCE(m.name, '') AS top_mood
        FROM daily_totals d
        LEFT JOIN top_moods m ON m.day = d.day
        ORDER BY d.day DESC
      ''');

  Future<Map<String, List<int>>> getIndexedFileMetadata() async {
    final rows = await (await database).query(_scanFilesTable);
    return {
      for (final row in rows)
        row['path'] as String: [
          row['modified_ms'] as int,
          row['size_bytes'] as int,
        ],
    };
  }

  Future<void> synchronizeFileMetadata(List<Song> songs) async {
    final db = await database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      batch.delete(_scanFilesTable);
      for (final song in songs) {
        batch.insert(_scanFilesTable, {
          'path': song.path,
          'modified_ms': song.fileModifiedMs,
          'size_bytes': song.fileSizeBytes,
        });
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> close() async {
    final db = _database;
    _database = null;
    if (db != null) await db.close();
  }
}
