import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/app_constants.dart';
import '../domain/least_played_rules.dart';
import '../domain/player_state.dart';
import '../domain/song.dart';
import '../domain/song_spatial_preset.dart';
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
  static const _databaseVersion = 12;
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
  Future<Database>? _openingDatabase;
  int _openEpoch = 0;

  Future<Database> get database async {
    if (_database case final database?) return database;
    final inFlight = _openingDatabase;
    if (inFlight != null) return inFlight;
    final epoch = _openEpoch;
    final opening = _openDatabase(epoch);
    _openingDatabase = opening;
    try {
      return await opening;
    } finally {
      if (identical(_openingDatabase, opening)) {
        _openingDatabase = null;
      }
    }
  }

  Future<Database> _openDatabase(int epoch) async {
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
          await _upgradeToVersion8(db);
          await _upgradeToVersion9(db);
          await _upgradeToVersion10(db);
          await _upgradeToVersion11(db);
          await _upgradeToVersion12(db);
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
          if (oldVersion < 8) await _upgradeToVersion8(db);
          if (oldVersion < 9) await _upgradeToVersion9(db);
          if (oldVersion < 10) await _upgradeToVersion10(db);
          if (oldVersion < 11) await _upgradeToVersion11(db);
          if (oldVersion < 12) await _upgradeToVersion12(db);
        },
      ),
    );
    if (epoch != _openEpoch) {
      await database.close();
      throw StateError('SongDatabase was closed while opening.');
    }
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

  Future<void> _upgradeToVersion8(DatabaseExecutor db) =>
      db.execute('DROP INDEX IF EXISTS songs_favorite_idx');

  Future<void> _upgradeToVersion9(DatabaseExecutor db) async {
    final columns = await db.rawQuery('PRAGMA table_info($_songTagsTable)');
    if (columns.any((column) => column['name'] == 'lp_offset')) return;
    await db.execute(
      'ALTER TABLE $_songTagsTable '
      'ADD COLUMN lp_offset INTEGER NOT NULL DEFAULT 0',
    );
  }

  Future<void> _upgradeToVersion10(DatabaseExecutor db) async {
    final tables = await db.rawQuery(
      'SELECT name FROM sqlite_master WHERE type = ? AND name = ?',
      ['table', _playerStateTable],
    );
    if (tables.isEmpty) await _createPlayerStateTable(db);
    final columns = await db.rawQuery('PRAGMA table_info($_playerStateTable)');
    final existingColumns =
        columns.map((column) => column['name'] as String).toSet();
    if (!existingColumns.contains('play_count_counted')) {
      await db.execute(
        'ALTER TABLE $_playerStateTable ADD COLUMN '
        'play_count_counted INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (!existingColumns.contains('play_count_accumulated_ms')) {
      await db.execute(
        'ALTER TABLE $_playerStateTable ADD COLUMN '
        'play_count_accumulated_ms INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (!existingColumns.contains('pending_listen_ms')) {
      await db.execute(
        'ALTER TABLE $_playerStateTable ADD COLUMN '
        'pending_listen_ms INTEGER NOT NULL DEFAULT 0',
      );
    }
  }

  Future<void> _upgradeToVersion11(DatabaseExecutor db) async {
    final columns = await db.rawQuery('PRAGMA table_info($_table)');
    if (columns.isEmpty) return;
    if (columns.any((column) => column['name'] == 'spatial_preset')) return;
    await db.execute('ALTER TABLE $_table ADD COLUMN spatial_preset TEXT');
  }

  Future<void> _upgradeToVersion12(DatabaseExecutor db) async {
    final tables = await db.rawQuery(
      'SELECT name FROM sqlite_master WHERE type = ? AND name = ?',
      ['table', _playerStateTable],
    );
    if (tables.isEmpty) await _createPlayerStateTable(db);
    final columns = await db.rawQuery('PRAGMA table_info($_playerStateTable)');
    final existingColumns =
        columns.map((column) => column['name'] as String).toSet();
    if (!existingColumns.contains('queue_index')) {
      await db.execute(
        'ALTER TABLE $_playerStateTable ADD COLUMN '
        'queue_index INTEGER NOT NULL DEFAULT -1',
      );
    }
    if (!existingColumns.contains('cycle_song_ids')) {
      await db.execute(
        "ALTER TABLE $_playerStateTable ADD COLUMN "
        "cycle_song_ids TEXT NOT NULL DEFAULT '[]'",
      );
    }
  }

  Future<void> setSongSpatialPreset(
      int songId, SongSpatialPreset? preset) async {
    await (await database).update(
      _table,
      {
        'spatial_preset': preset == null ? null : jsonEncode(preset.toJson()),
      },
      where: 'id = ?',
      whereArgs: [songId],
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
    final rawSelectedMoods =
        (jsonDecode(row['selected_moods'] as String) as List<dynamic>)
            .map((mood) => mood as String)
            .toList(growable: false);
    final tagRows = await (await database).query(
      _tagsTable,
      columns: ['name'],
    );
    final canonicalTagsByLower = {
      for (final tag in tagRows)
        (tag['name'] as String).toLowerCase(): tag['name'] as String,
    };
    final selectedMoods = <String>{};
    for (final mood in rawSelectedMoods) {
      final canonical = canonicalTagsByLower[mood.toLowerCase()];
      if (canonical != null) selectedMoods.add(canonical);
    }
    final requiresMoods = switch (mode.first) {
      ShuffleMode.mood || ShuffleMode.leastPlayedMood => true,
      ShuffleMode.off ||
      ShuffleMode.uniform ||
      ShuffleMode.leastPlayed =>
        false,
    };
    final rawCycleIds = row['cycle_song_ids'] as String? ?? '[]';
    final cycleSongIds = (jsonDecode(rawCycleIds) as List<dynamic>)
        .map((id) => id as int)
        .toList(growable: false);
    return PlayerState(
      currentSongId: row['current_song_id'] as int?,
      positionMs: row['position_ms'] as int,
      queueSongIds:
          (jsonDecode(row['queue_song_ids'] as String) as List<dynamic>)
              .map((id) => id as int)
              .toList(growable: false),
      shuffleMode:
          requiresMoods && selectedMoods.isEmpty ? ShuffleMode.off : mode.first,
      selectedMoods: selectedMoods,
      isEightDEnabled: row['is_eight_d_enabled'] == 1,
      isLiveSpaceEnabled: row['is_live_space_enabled'] == 1,
      playCountCounted: row['play_count_counted'] == 1,
      playCountAccumulatedMs: row['play_count_accumulated_ms'] as int,
      pendingListenMs: row['pending_listen_ms'] as int,
      queueIndex: row['queue_index'] as int? ?? -1,
      cycleSongIds: cycleSongIds,
    );
  }

  List<int>? _cachedQueueSongIds;
  String? _cachedQueueSongIdsJson;
  List<int>? _cachedCycleSongIds;
  String? _cachedCycleSongIdsJson;
  Set<String>? _cachedSelectedMoods;
  String? _cachedSelectedMoodsJson;

  static bool _intListEquals(List<int>? a, List<int> b) {
    if (a == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _stringSetEquals(Set<String>? a, Set<String> b) =>
      a != null && a.length == b.length && a.containsAll(b);

  Future<void> savePlayerState(PlayerState state) async {
    final queueJson = _intListEquals(_cachedQueueSongIds, state.queueSongIds)
        ? _cachedQueueSongIdsJson!
        : () {
            final encoded = jsonEncode(state.queueSongIds);
            _cachedQueueSongIds = List<int>.of(state.queueSongIds);
            _cachedQueueSongIdsJson = encoded;
            return encoded;
          }();
    final cycleJson = _intListEquals(_cachedCycleSongIds, state.cycleSongIds)
        ? _cachedCycleSongIdsJson!
        : () {
            final encoded = jsonEncode(state.cycleSongIds);
            _cachedCycleSongIds = List<int>.of(state.cycleSongIds);
            _cachedCycleSongIdsJson = encoded;
            return encoded;
          }();
    final moodsJson =
        _stringSetEquals(_cachedSelectedMoods, state.selectedMoods)
            ? _cachedSelectedMoodsJson!
            : () {
                final encoded = jsonEncode(state.selectedMoods.toList());
                _cachedSelectedMoods = Set<String>.of(state.selectedMoods);
                _cachedSelectedMoodsJson = encoded;
                return encoded;
              }();
    await (await database).rawInsert(
      '''
      INSERT INTO $_playerStateTable (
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
          WHEN $_playerStateTable.current_song_id = excluded.current_song_id
            AND $_playerStateTable.play_count_counted = 1
            AND excluded.play_count_counted = 0
            AND excluded.play_count_accumulated_ms >= 2000
          THEN 1
          ELSE excluded.play_count_counted
        END,
        play_count_accumulated_ms = excluded.play_count_accumulated_ms,
        pending_listen_ms = excluded.pending_listen_ms,
        queue_index = excluded.queue_index,
        cycle_song_ids = excluded.cycle_song_ids
      ''',
      [
        state.currentSongId,
        state.positionMs,
        queueJson,
        state.shuffleMode.name,
        moodsJson,
        state.isEightDEnabled ? 1 : 0,
        state.isLiveSpaceEnabled ? 1 : 0,
        state.playCountCounted ? 1 : 0,
        state.playCountAccumulatedMs,
        state.pendingListenMs,
        state.queueIndex,
        cycleJson,
      ],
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
          FILTER (WHERE t.id IS NOT NULL), '[]') AS mood_tags,
        COALESCE(json_group_object(t.name, st.lp_offset)
          FILTER (WHERE t.id IS NOT NULL), '{}') AS tag_offsets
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
            FILTER (WHERE t.id IS NOT NULL), '[]') AS mood_tags,
          COALESCE(json_group_object(t.name, st.lp_offset)
            FILTER (WHERE t.id IS NOT NULL), '{}') AS tag_offsets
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
      final existingRows = await transaction.query(
        _table,
        columns: [
          'id',
          'path',
          'title',
          'artist',
          'duration',
          'file_size_bytes',
          'play_count',
          'least_played_exception',
        ],
      );
      final existingPaths =
          existingRows.map((row) => row['path'] as String).toSet();
      final scannedPaths = songs.map((song) => song.path).toSet();

      final staleRows = existingRows
          .where((row) => !scannedPaths.contains(row['path'] as String))
          .toList(growable: false);
      final seenNewPaths = <String>{};
      final newSongs = songs
          .where((song) =>
              !existingPaths.contains(song.path) && seenNewPaths.add(song.path))
          .toList(growable: false);
      final matchedMoves = _matchMovedSongs(staleRows, newSongs);
      final matchedStaleIds = {
        for (final pair in matchedMoves) pair.$1['id'] as int,
      };
      final matchedNewPaths = {
        for (final pair in matchedMoves) pair.$2.path,
      };

      final survivingRegularPlayCounts = existingRows
          .where((row) =>
              (scannedPaths.contains(row['path']) ||
                  matchedStaleIds.contains(row['id'] as int)) &&
              (row['least_played_exception'] as int? ?? 0) != 1)
          .map((row) => row['play_count'] as int);
      final survivingCounts = survivingRegularPlayCounts.toList();
      final referenceCounts = survivingCounts.isNotEmpty
          ? survivingCounts
          : songs
              .where((song) => !song.isLeastPlayedException)
              .map((song) => song.playCount)
              .toList();
      int? referenceMin;
      for (final count in referenceCounts) {
        if (referenceMin == null || count < referenceMin) {
          referenceMin = count;
        }
      }

      final batch = transaction.batch();
      for (final row in staleRows) {
        if (matchedStaleIds.contains(row['id'] as int)) continue;
        batch.delete(
          _table,
          where: 'path = ?',
          whereArgs: [row['path'] as String],
        );
      }
      for (final (staleRow, movedSong) in matchedMoves) {
        batch.update(
          _table,
          {
            'path': movedSong.path,
            'title': movedSong.title,
            'artist': movedSong.artist,
            'album': movedSong.album,
            'duration': movedSong.durationMs,
            'file_modified_ms': movedSong.fileModifiedMs,
            'file_size_bytes': movedSong.fileSizeBytes,
          },
          where: 'id = ?',
          whereArgs: [staleRow['id'] as int],
        );
      }
      for (final song in songs) {
        if (matchedNewPaths.contains(song.path)) continue;
        final initialPlayCount = referenceMin == null
            ? song.playCount
            : referenceMin +
                (song.playCount - referenceMin).clamp(0, 1).toInt();
        batch.rawInsert(
          '''
          INSERT INTO $_table
            (title,artist,album,duration,path,play_count,mood_tags,added_date,file_modified_ms,file_size_bytes)
          VALUES (?,?,?,?,?,?,'',?,?,?)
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
            initialPlayCount,
            song.addedDate,
            song.fileModifiedMs,
            song.fileSizeBytes,
          ],
        );
      }
      await batch.commit(noResult: true);
    });
  }

  List<(Map<String, Object?>, Song)> _matchMovedSongs(
    List<Map<String, Object?>> staleRows,
    List<Song> newSongs,
  ) {
    if (staleRows.isEmpty || newSongs.isEmpty) return const [];
    final staleByFingerprint = <String, List<Map<String, Object?>>>{};
    for (final row in staleRows) {
      final size = row['file_size_bytes'] as int? ?? 0;
      final duration = row['duration'] as int? ?? 0;
      if (size <= 0 || duration <= 0) continue;
      staleByFingerprint.putIfAbsent('$size:$duration', () => []).add(row);
    }
    if (staleByFingerprint.isEmpty) return const [];
    final newByFingerprint = <String, List<Song>>{};
    for (final song in newSongs) {
      if (song.fileSizeBytes <= 0 || song.durationMs <= 0) continue;
      final key = '${song.fileSizeBytes}:${song.durationMs}';
      if (!staleByFingerprint.containsKey(key)) continue;
      newByFingerprint.putIfAbsent(key, () => []).add(song);
    }
    final matches = <(Map<String, Object?>, Song)>[];
    for (final entry in newByFingerprint.entries) {
      final staleBucket = staleByFingerprint[entry.key]!;
      final newBucket = entry.value;
      if (staleBucket.length == 1 && newBucket.length == 1) {
        matches.add((staleBucket.single, newBucket.single));
        continue;
      }
      final remainingStale = List<Map<String, Object?>>.of(staleBucket);
      final remainingNew = List<Song>.of(newBucket);
      void matchUniqueByKey(
        String Function(Map<String, Object?>) staleKey,
        String Function(Song) newKey,
      ) {
        final staleGroups = <String, List<Map<String, Object?>>>{};
        for (final row in remainingStale) {
          staleGroups.putIfAbsent(staleKey(row), () => []).add(row);
        }
        final newGroups = <String, List<Song>>{};
        for (final song in remainingNew) {
          newGroups.putIfAbsent(newKey(song), () => []).add(song);
        }
        for (final groupEntry in newGroups.entries) {
          final stales = staleGroups[groupEntry.key];
          if (stales != null &&
              stales.length == 1 &&
              groupEntry.value.length == 1) {
            final staleRow = stales.single;
            final newSong = groupEntry.value.single;
            matches.add((staleRow, newSong));
            remainingStale.remove(staleRow);
            remainingNew.remove(newSong);
          }
        }
      }

      matchUniqueByKey(
        (row) => '${(row['title'] as String? ?? '').trim().toLowerCase()}\u0000'
            '${(row['artist'] as String? ?? '').trim().toLowerCase()}',
        (song) => '${song.title.trim().toLowerCase()}\u0000'
            '${song.artist.trim().toLowerCase()}',
      );
      if (remainingStale.isNotEmpty && remainingNew.isNotEmpty) {
        matchUniqueByKey(
          (row) => p
              .basenameWithoutExtension(row['path'] as String? ?? '')
              .trim()
              .toLowerCase(),
          (song) => p.basenameWithoutExtension(song.path).trim().toLowerCase(),
        );
      }
    }
    return matches;
  }

  Future<void> setLeastPlayedException(int id, bool enabled) async {
    await (await database).update(
      _table,
      {'least_played_exception': enabled ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> setLeastPlayedExceptions(
    Set<int> ids,
    bool enabled,
  ) async {
    if (ids.isEmpty) return;
    final db = await database;
    await db.transaction((transaction) async {
      final batch = transaction.batch();
      for (final id in ids) {
        batch.update(
          _table,
          {'least_played_exception': enabled ? 1 : 0},
          where: 'id = ? AND least_played_exception != ?',
          whereArgs: [id, enabled ? 1 : 0],
        );
      }
      await batch.commit(noResult: true);
    });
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
      final songRows = await txn.query(
        _table,
        columns: ['play_count', 'least_played_exception'],
        where: 'id = ?',
        whereArgs: [songId],
        limit: 1,
      );
      if (songRows.isEmpty) throw StateError('Song $songId no longer exists.');
      final songPlayCount = songRows.single['play_count'] as int;
      final isException =
          (songRows.single['least_played_exception'] as int? ?? 0) != 0;
      final currentTagIds = (await txn.query(
        _songTagsTable,
        columns: ['tag_id'],
        where: 'song_id = ?',
        whereArgs: [songId],
      ))
          .map((row) => row['tag_id'] as int)
          .toSet();

      for (final removedTagId in currentTagIds.difference(tagIds)) {
        await txn.delete(
          _songTagsTable,
          where: 'song_id = ? AND tag_id = ?',
          whereArgs: [songId, removedTagId],
        );
      }
      for (final addedTagId in tagIds.difference(currentTagIds)) {
        final reference = await _tagReferenceCount(
          txn,
          addedTagId,
          joiningSongs: [(songPlayCount, isException)],
        );
        final targetEffective = initialCountForJoin(
          playCount: songPlayCount,
          referenceEffectiveCounts: [reference],
        );
        await txn.insert(_songTagsTable, {
          'song_id': songId,
          'tag_id': addedTagId,
          'lp_offset': targetEffective - songPlayCount,
        });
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
      if (songIds.isEmpty || tagIds.isEmpty) return;
      const chunkSize = 400;
      final songIdList = songIds.toList(growable: false);
      final tagIdList = tagIds.toList(growable: false);
      final existingPairKeys = <String>{};
      final songsById = <int, Map<String, Object?>>{};
      for (var songOffset = 0;
          songOffset < songIdList.length;
          songOffset += chunkSize) {
        final songBatch =
            songIdList.skip(songOffset).take(chunkSize).toList(growable: false);
        final songPlaceholders = List.filled(songBatch.length, '?').join(',');
        final songRows = await txn.rawQuery(
          '''
          SELECT id, play_count, least_played_exception
          FROM $_table WHERE id IN ($songPlaceholders)
          ''',
          songBatch,
        );
        for (final row in songRows) {
          songsById[row['id'] as int] = row;
        }
        for (var tagOffset = 0;
            tagOffset < tagIdList.length;
            tagOffset += chunkSize) {
          final tagBatch =
              tagIdList.skip(tagOffset).take(chunkSize).toList(growable: false);
          final tagPlaceholders = List.filled(tagBatch.length, '?').join(',');
          final existingPairs = await txn.rawQuery(
            '''
            SELECT song_id, tag_id FROM $_songTagsTable
            WHERE song_id IN ($songPlaceholders) AND tag_id IN ($tagPlaceholders)
            ''',
            [...songBatch, ...tagBatch],
          );
          for (final row in existingPairs) {
            existingPairKeys.add('${row['song_id']}:${row['tag_id']}');
          }
        }
      }
      final batch = txn.batch();
      for (final tagId in tagIds) {
        final joiningSongs = <(int, bool)>[];
        for (final songId in songIds) {
          if (existingPairKeys.contains('$songId:$tagId')) continue;
          final row = songsById[songId];
          if (row == null) continue;
          joiningSongs.add((
            row['play_count'] as int,
            (row['least_played_exception'] as int? ?? 0) != 0,
          ));
        }
        final reference = await _tagReferenceCount(
          txn,
          tagId,
          joiningSongs: joiningSongs,
        );
        for (final songId in songIds) {
          if (existingPairKeys.contains('$songId:$tagId')) continue;
          final row = songsById[songId];
          if (row == null) {
            batch.insert(
              _songTagsTable,
              {'song_id': songId, 'tag_id': tagId, 'lp_offset': 0},
            );
            continue;
          }
          final songPlayCount = row['play_count'] as int;
          final targetEffective = initialCountForJoin(
            playCount: songPlayCount,
            referenceEffectiveCounts: [reference],
          );
          batch.insert(
            _songTagsTable,
            {
              'song_id': songId,
              'tag_id': tagId,
              'lp_offset': targetEffective - songPlayCount,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }
      await batch.commit(noResult: true);
    });
  }

  Future<int> _tagReferenceCount(
    DatabaseExecutor txn,
    int tagId, {
    required List<(int playCount, bool isException)> joiningSongs,
  }) async {
    final rows = await txn.rawQuery(
      '''
      SELECT MAX(0, s.play_count + st.lp_offset) AS effective_count
      FROM $_songTagsTable st
      JOIN $_table s ON s.id = st.song_id
      WHERE st.tag_id = ? AND s.least_played_exception = 0
      ''',
      [tagId],
    );
    if (rows.isNotEmpty) {
      return rows
          .map((row) => row['effective_count'] as int)
          .reduce((minimum, count) => count < minimum ? count : minimum);
    }
    final joiningRegularCounts =
        joiningSongs.where((song) => !song.$2).map((song) => song.$1).toList();
    if (joiningRegularCounts.isEmpty) return 0;
    return joiningRegularCounts.reduce(
      (minimum, count) => count < minimum ? count : minimum,
    );
  }

  Future<void> setSongTagOffsets(
    Map<int, Map<String, int>> offsetsBySong,
  ) async {
    if (offsetsBySong.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      final tagRows = await txn.query(_tagsTable, columns: ['id', 'name']);
      final tagIdsByLowerName = {
        for (final row in tagRows)
          (row['name'] as String).toLowerCase(): row['id'] as int,
      };
      for (final songEntry in offsetsBySong.entries) {
        for (final offsetEntry in songEntry.value.entries) {
          final tagId = tagIdsByLowerName[offsetEntry.key.toLowerCase()];
          if (tagId == null) {
            throw StateError('Tag "${offsetEntry.key}" no longer exists.');
          }
          final updated = await txn.update(
            _songTagsTable,
            {'lp_offset': offsetEntry.value},
            where: 'song_id = ? AND tag_id = ?',
            whereArgs: [songEntry.key, tagId],
          );
          if (updated != 1) {
            throw StateError(
              'Song ${songEntry.key} is no longer assigned to '
              'tag "${offsetEntry.key}".',
            );
          }
        }
      }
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

  Future<int?> incrementPlayCount(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      await txn.rawUpdate(
        'UPDATE $_table SET play_count = play_count + 1 WHERE id = ?',
        [id],
      );
      await txn.rawUpdate(
        'UPDATE $_playerStateTable SET play_count_counted = 1 '
        'WHERE id = 1 AND current_song_id = ?',
        [id],
      );
      final rows = await txn.query(
        _table,
        columns: ['play_count'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      return rows.isEmpty ? null : rows.single['play_count'] as int;
    });
  }

  Future<void> setPlayCounts(
    Map<int, int> playCounts, {
    bool preserveTagEffectiveCounts = false,
  }) async {
    if (playCounts.isEmpty) return;
    final db = await database;
    await db.transaction((transaction) async {
      final previousCounts = <int, int>{};
      if (preserveTagEffectiveCounts) {
        final ids = playCounts.keys.toList(growable: false);
        for (var offset = 0; offset < ids.length; offset += 400) {
          final chunk = ids.skip(offset).take(400).toList(growable: false);
          final placeholders = List.filled(chunk.length, '?').join(',');
          final rows = await transaction.rawQuery(
            'SELECT id, play_count FROM $_table WHERE id IN ($placeholders)',
            chunk,
          );
          for (final row in rows) {
            previousCounts[row['id'] as int] = row['play_count'] as int;
          }
        }
      }
      final batch = transaction.batch();
      for (final entry in playCounts.entries) {
        if (preserveTagEffectiveCounts) {
          final oldCount = previousCounts[entry.key];
          if (oldCount != null && oldCount != entry.value) {
            batch.rawUpdate(
              'UPDATE $_songTagsTable SET lp_offset = lp_offset + ? '
              'WHERE song_id = ?',
              [oldCount - entry.value, entry.key],
            );
          }
        }
        batch.update(
          _table,
          {'play_count': entry.value},
          where: 'id = ?',
          whereArgs: [entry.key],
        );
      }
      await batch.commit(noResult: true);
    });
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
          FILTER (WHERE t.id IS NOT NULL), '[]') AS mood_tags,
        COALESCE(json_group_object(t.name, st.lp_offset)
          FILTER (WHERE t.id IS NOT NULL), '{}') AS tag_offsets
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
            COUNT(DISTINCT song_id) AS plays,
            COUNT(DISTINCT song_id) AS unique_songs,
            COUNT(*) AS listen_chunks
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
        SELECT d.day, d.listened_seconds, d.plays, d.unique_songs,
          d.listen_chunks, COALESCE(m.name, '') AS top_mood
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
    _openEpoch++;
    _openingDatabase = null;
    final db = _database;
    _database = null;
    if (db != null) await db.close();
  }
}
