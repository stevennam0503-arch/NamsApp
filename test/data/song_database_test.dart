import 'dart:io';
import 'dart:math';

import 'package:eight_d_pulse_player/data/media_scanner.dart';
import 'package:eight_d_pulse_player/data/song_database.dart';
import 'package:eight_d_pulse_player/data/song_repository.dart';
import 'package:eight_d_pulse_player/domain/app_settings.dart';
import 'package:eight_d_pulse_player/domain/least_played_rules.dart';
import 'package:eight_d_pulse_player/domain/player_state.dart';
import 'package:eight_d_pulse_player/domain/repeat_mode.dart';
import 'package:eight_d_pulse_player/domain/shuffle_mode.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:eight_d_pulse_player/domain/song_spatial_preset.dart';
import 'package:eight_d_pulse_player/domain/shuffle_algorithms.dart';
import 'package:eight_d_pulse_player/domain/spatial_audio.dart';
import 'package:eight_d_pulse_player/domain/tag_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Song _song({
  required int id,
  required String path,
  String title = 'Track',
  int playCount = 0,
}) =>
    Song(
      id: id,
      title: title,
      artist: 'Artist',
      album: 'Album',
      durationMs: 60000,
      path: path,
      playCount: playCount,
      moodTags: const [],
      addedDate: 10,
    );

void main() {
  setUpAll(sqfliteFfiInit);

  group('SongDatabase', () {
    late SongDatabase database;

    setUp(() {
      database = SongDatabase(
        factory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
    });

    test('preserves song spatial preset when synchronizing metadata', () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\one.mp3'),
      ]);
      final preset = SongSpatialPreset.fromSettings(
        const AppSettings(
          liveSpaceEnabled: true,
          liveSpacePreset: LiveSpaceRoomPreset.openStage,
          liveSpaceSpeed: 1.15,
        ),
        eightDEnabled: false,
        liveSpaceEnabled: true,
      );
      await database.setSongSpatialPreset(1, preset);

      await database.synchronize([
        _song(id: 500, path: r'C:\Music\one.mp3', title: 'Updated metadata'),
      ]);

      final song = (await database.getSongs()).single;
      expect(song.title, 'Updated metadata');
      expect(song.spatialPreset, preset);
      await database.setSongSpatialPreset(song.id, null);
      expect((await database.getSongs()).single.spatialPreset, isNull);
    });

    test('round trips a segmented spatial preset in the song row', () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\segmented.mp3'),
      ]);
      final preset = SongSpatialPreset.fromSettings(
        const AppSettings(),
        eightDEnabled: false,
        liveSpaceEnabled: false,
      ).copyWith(
        pitchSemitones: 1.5,
        playbackSpeed: 0.9,
        segments: [
          SongSpatialSegment(
            startMs: 0,
            endMs: 22000,
            eightDEnabled: true,
            pitchSemitones: 2,
            playbackSpeed: 0.75,
            outputProfile: OutputProfile.headphones,
            spatialPattern: SpatialPattern.figureEight,
            orbitSpeedSeconds: 12,
            orbitRadius: 1.4,
            spatialDepth: 0.7,
            panWidth: 0.6,
            warmth: 0.8,
          ),
          SongSpatialSegment(
            startMs: 22000,
            liveSpaceEnabled: true,
            pitchSemitones: -2.5,
            playbackSpeed: 1.15,
            liveSpacePreservePitch: true,
            liveSpacePreset: LiveSpaceRoomPreset.underwater,
            liveSpaceTone: LiveSpaceTonePreset.bassBoost,
            liveSpaceWidth: 0.9,
            liveSpaceDepth: 0.8,
          ),
        ],
      );

      await database.setSongSpatialPreset(1, preset);

      expect((await database.getSongs()).single.spatialPreset, preset);
    });

    test('migrates version ten songs with a nullable spatial preset column',
        () async {
      final directory = await Directory.systemTemp.createTemp('namsapp-v10-');
      final path = p.join(directory.path, 'legacy.db');
      final legacy = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 10,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE songs (
                id INTEGER PRIMARY KEY,
                title TEXT NOT NULL,
                artist TEXT NOT NULL,
                album TEXT NOT NULL,
                duration INTEGER NOT NULL,
                path TEXT NOT NULL UNIQUE,
                play_count INTEGER NOT NULL DEFAULT 0,
                mood_tags TEXT NOT NULL DEFAULT '',
                added_date INTEGER NOT NULL,
                file_modified_ms INTEGER NOT NULL DEFAULT 0,
                file_size_bytes INTEGER NOT NULL DEFAULT 0,
                least_played_exception INTEGER NOT NULL DEFAULT 0
              )
            ''');
          },
        ),
      );
      await legacy.close();

      final upgraded =
          SongDatabase(factory: databaseFactoryFfi, databasePath: path);
      try {
        final db = await upgraded.database;
        expect(await db.getVersion(), 12);
        expect(
          (await db.rawQuery('PRAGMA table_info(songs)'))
              .any((column) => column['name'] == 'spatial_preset'),
          isTrue,
        );
      } finally {
        await upgraded.close();
        await directory.delete(recursive: true);
      }
    });

    tearDown(() => database.close());

    test('synchronizes inserts, metadata updates, and stale removals',
        () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\one.mp3'),
        _song(id: 2, path: r'C:\Music\stale.mp3'),
      ]);
      await database.setMoods(1, ['Chill']);
      await database.setLeastPlayedException(1, true);

      await database.synchronize([
        _song(id: 999, path: r'C:\Music\one.mp3', title: 'Updated'),
        _song(id: 3, path: r'C:\Music\new.mp3'),
      ]);

      final songs = await database.getSongs();
      final updated =
          songs.singleWhere((song) => song.path.endsWith('one.mp3'));
      expect(songs.map((song) => song.id).toSet(), hasLength(2));
      expect(updated.id, 1);
      expect(updated.title, 'Updated');
      expect(updated.isLeastPlayedException, isTrue);
      expect(updated.moodTags, ['Chill']);
      expect(
        songs.singleWhere((song) => song.path.endsWith('new.mp3')).id,
        isNot(1),
      );
    });

    test('increments and persists a song play count', () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\one.mp3'),
      ]);

      await database.incrementPlayCount(1);
      await database.incrementPlayCount(1);

      expect((await database.getSongs()).single.playCount, 2);
    });

    test('new songs join the minimum surviving regular play count', () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\regular.mp3'),
        _song(id: 2, path: r'C:\Music\exception.mp3'),
      ]);
      await database.setPlayCounts({1: 7, 2: 1000});
      await database.setLeastPlayedException(2, true);

      await database.synchronize([
        _song(id: 1, path: r'C:\Music\regular.mp3'),
        _song(id: 2, path: r'C:\Music\exception.mp3'),
        _song(id: 3, path: r'C:\Music\new-one.mp3'),
        _song(id: 4, path: r'C:\Music\new-two.mp3'),
      ]);

      final songs = await database.getSongs();
      expect(songs.singleWhere((song) => song.id == 1).playCount, 7);
      expect(songs.singleWhere((song) => song.id == 2).playCount, 1000);
      expect(songs.singleWhere((song) => song.id == 3).playCount, 7);
      expect(songs.singleWhere((song) => song.id == 4).playCount, 7);
    });

    test('preserves scanned play count when no regular song exists', () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\new.mp3', playCount: 42),
      ]);

      expect((await database.getSongs()).single.playCount, 42);
    });

    test(
        'normalizes a new batch against its regular songs when library is empty',
        () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\new-zero.mp3', playCount: 0),
        _song(id: 2, path: r'C:\Music\new-hundred.mp3', playCount: 100),
      ]);

      final songs = {
        for (final song in await database.getSongs()) song.id: song.playCount,
      };
      expect(songs, {1: 0, 2: 1});
    });

    test('normalizes a new batch when existing songs are all exceptions',
        () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\exception.mp3', playCount: 70),
      ]);
      await database.setLeastPlayedException(1, true);

      await database.synchronize([
        _song(id: 1, path: r'C:\Music\exception.mp3'),
        _song(id: 2, path: r'C:\Music\new-zero.mp3', playCount: 0),
        _song(id: 3, path: r'C:\Music\new-hundred.mp3', playCount: 100),
      ]);

      final songs = {
        for (final song in await database.getSongs()) song.id: song.playCount,
      };
      expect(songs, {1: 70, 2: 0, 3: 1});
    });

    test('surviving library counts exclude stale songs during synchronization',
        () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\stale-zero.mp3'),
        _song(id: 2, path: r'C:\Music\survivor.mp3'),
      ]);
      await database.setPlayCounts({1: 0, 2: 5});

      await database.synchronize([
        _song(id: 2, path: r'C:\Music\survivor.mp3'),
        _song(id: 3, path: r'C:\Music\new.mp3'),
      ]);

      final songs = {
        for (final song in await database.getSongs()) song.id: song
      };
      expect(songs.containsKey(1), isFalse);
      expect(songs[3]!.playCount, 5);
    });

    test('new songs above the reference enter one count above its minimum',
        () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\reference.mp3', playCount: 10),
      ]);
      await database.setPlayCounts({1: 5});

      await database.synchronize([
        _song(id: 1, path: r'C:\Music\reference.mp3'),
        _song(id: 2, path: r'C:\Music\new.mp3', playCount: 20),
      ]);

      expect(
        (await database.getSongs())
            .singleWhere((song) => song.id == 2)
            .playCount,
        6,
      );
    });

    test('new songs start at zero when no regular songs exist', () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\exception.mp3'),
      ]);
      await database.setPlayCounts({1: 1000});
      await database.setLeastPlayedException(1, true);

      await database.synchronize([
        _song(id: 1, path: r'C:\Music\exception.mp3'),
        _song(id: 2, path: r'C:\Music\new.mp3'),
      ]);

      expect(
        (await database.getSongs())
            .singleWhere((song) => song.id == 2)
            .playCount,
        0,
      );
    });

    test('sets multiple play counts through a batch transaction', () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\one.mp3'),
        _song(id: 2, path: r'C:\Music\two.mp3'),
      ]);

      await database.setPlayCounts({1: 12, 2: 5});

      expect(
        {for (final song in await database.getSongs()) song.id: song.playCount},
        {1: 12, 2: 5},
      );
      await database.setPlayCounts({});
    });

    test('sets least-played exceptions for selected IDs in one transaction',
        () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\one.mp3'),
        _song(id: 2, path: r'C:\Music\two.mp3'),
        _song(id: 3, path: r'C:\Music\three.mp3'),
      ]);
      await database.setLeastPlayedException(2, true);

      await database.setLeastPlayedExceptions({1, 2, 999}, true);
      var songs = {for (final song in await database.getSongs()) song.id: song};
      expect(songs[1]!.isLeastPlayedException, isTrue);
      expect(songs[2]!.isLeastPlayedException, isTrue);
      expect(songs[3]!.isLeastPlayedException, isFalse);

      await database.setLeastPlayedExceptions({1, 2}, false);
      songs = {for (final song in await database.getSongs()) song.id: song};
      expect(songs[1]!.isLeastPlayedException, isFalse);
      expect(songs[2]!.isLeastPlayedException, isFalse);
      expect(songs[3]!.isLeastPlayedException, isFalse);
    });

    test('round trips playback state', () async {
      const state = PlayerState(
        currentSongId: 12,
        positionMs: 42000,
        queueSongIds: [12, 7, 9],
        shuffleMode: ShuffleMode.mood,
        selectedMoods: {'Chill', 'Buồn'},
        isEightDEnabled: true,
        isLiveSpaceEnabled: true,
        playCountCounted: true,
        playCountAccumulatedMs: 1250,
        pendingListenMs: 875,
      );

      await database.savePlayerState(state);

      final restored = await database.getPlayerState();
      expect(restored?.currentSongId, state.currentSongId);
      expect(restored?.positionMs, state.positionMs);
      expect(restored?.queueSongIds, state.queueSongIds);
      expect(restored?.shuffleMode, state.shuffleMode);
      expect(restored?.selectedMoods, state.selectedMoods);
      expect(restored?.isEightDEnabled, isTrue);
      expect(restored?.isLiveSpaceEnabled, isTrue);
      expect(restored?.playCountCounted, isTrue);
      expect(restored?.playCountAccumulatedMs, 1250);
      expect(restored?.pendingListenMs, 875);
    });

    test('persists least-played mood shuffle by enum name', () async {
      await database.savePlayerState(
        const PlayerState(
          currentSongId: 1,
          positionMs: 0,
          queueSongIds: [1],
          shuffleMode: ShuffleMode.leastPlayedMood,
          selectedMoods: {'Chill'},
          isEightDEnabled: false,
        ),
      );

      expect(
        (await database.getPlayerState())?.shuffleMode,
        ShuffleMode.leastPlayedMood,
      );
    });

    test('migrates version-three mood strings into normalized tags', () async {
      final directory = await Directory.systemTemp.createTemp('namsapp-v3-');
      final path = p.join(directory.path, 'legacy.db');
      final legacy = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE songs (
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
                file_size_bytes INTEGER NOT NULL DEFAULT 0
              )
            ''');
            await db.execute('''
              CREATE TABLE listen_events (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                song_id INTEGER NOT NULL,
                listened_at INTEGER NOT NULL,
                listened_seconds INTEGER NOT NULL
              )
            ''');
            await db.insert('songs', {
              'id': 7,
              'title': 'Legacy',
              'artist': 'Artist',
              'album': 'Album',
              'duration': 60000,
              'path': 'legacy.mp3',
              'mood_tags': ' Chill,  My   Custom Tag ,chill ',
              'added_date': 10,
            });
          },
        ),
      );
      await legacy.close();

      final upgraded =
          SongDatabase(factory: databaseFactoryFfi, databasePath: path);
      final song = (await upgraded.getSongs()).single;
      expect(song.moodTags.toSet(), {'Chill', 'My Custom Tag'});
      expect((await upgraded.getTags()).map((tag) => tag.name),
          containsAll(['Chill', 'My Custom Tag']));
      final columns = await (await upgraded.database).rawQuery(
        'PRAGMA table_info(songs)',
      );
      expect(columns.map((column) => column['name']), contains('mood_tags'));
      await upgraded.close();
      await directory.delete(recursive: true);
    });

    test('migrates version seven without losing songs, playlists, or tags',
        () async {
      final directory = await Directory.systemTemp.createTemp('namsapp-v7-');
      final path = p.join(directory.path, 'legacy.db');
      final legacy = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 7,
          onConfigure: (db) async {
            await db.execute('PRAGMA foreign_keys = ON');
          },
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE songs (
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
                least_played_exception INTEGER NOT NULL DEFAULT 0
              )
            ''');
            await db.execute('''
              CREATE TABLE player_state (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                current_song_id INTEGER,
                position_ms INTEGER NOT NULL,
                queue_song_ids TEXT NOT NULL,
                shuffle_mode TEXT NOT NULL,
                selected_moods TEXT NOT NULL,
                is_eight_d_enabled INTEGER NOT NULL,
                is_live_space_enabled INTEGER NOT NULL DEFAULT 0
              )
            ''');
            await db.execute('''
              CREATE TABLE playlists (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL UNIQUE COLLATE NOCASE,
                created_at INTEGER NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE playlist_songs (
                playlist_id INTEGER NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
                song_id INTEGER NOT NULL REFERENCES songs(id) ON DELETE CASCADE,
                position INTEGER NOT NULL,
                PRIMARY KEY (playlist_id, song_id)
              )
            ''');
            await db.execute('''
              CREATE TABLE app_settings (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE listen_events (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                song_id INTEGER NOT NULL,
                listened_at INTEGER NOT NULL,
                listened_seconds INTEGER NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE scan_files (
                path TEXT PRIMARY KEY,
                modified_ms INTEGER NOT NULL,
                size_bytes INTEGER NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE tags (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL UNIQUE COLLATE NOCASE,
                created_at INTEGER NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE song_tags (
                song_id INTEGER NOT NULL REFERENCES songs(id) ON DELETE CASCADE,
                tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
                PRIMARY KEY (song_id, tag_id)
              )
            ''');
            await db.execute(
                'CREATE INDEX songs_title_idx ON songs(title COLLATE NOCASE)');
            await db.execute(
                'CREATE INDEX songs_artist_idx ON songs(artist COLLATE NOCASE)');
            await db.execute(
                'CREATE INDEX songs_favorite_idx ON songs(is_favorite)');
            await db.execute(
                'CREATE INDEX songs_play_count_idx ON songs(play_count DESC)');
            await db.execute(
                'CREATE INDEX songs_added_date_idx ON songs(added_date DESC)');
            await db.execute(
                'CREATE INDEX songs_mood_tags_idx ON songs(mood_tags)');
            await db.execute(
                'CREATE INDEX listen_events_listened_at_idx ON listen_events(listened_at)');
            await db.execute(
                'CREATE INDEX listen_events_song_id_idx ON listen_events(song_id)');
            await db.execute(
                'CREATE INDEX song_tags_tag_id_idx ON song_tags(tag_id)');

            await db.insert('songs', {
              'id': 1,
              'title': 'Legacy One',
              'artist': 'Artist',
              'album': 'Album',
              'duration': 60000,
              'path': 'legacy-one.mp3',
              'play_count': 12,
              'is_favorite': 1,
              'added_date': 10,
            });
            await db.insert('songs', {
              'id': 2,
              'title': 'Legacy Two',
              'artist': 'Artist',
              'album': 'Album',
              'duration': 90000,
              'path': 'legacy-two.mp3',
              'play_count': 5,
              'is_favorite': 1,
              'added_date': 20,
            });
            await db.insert('playlists', {
              'id': 4,
              'name': 'Legacy Mix',
              'created_at': 30,
            });
            await db.insert('playlist_songs', {
              'playlist_id': 4,
              'song_id': 2,
              'position': 0,
            });
            await db.insert('playlist_songs', {
              'playlist_id': 4,
              'song_id': 1,
              'position': 1,
            });
            await db.insert('tags', {
              'id': 3,
              'name': 'Chill',
              'created_at': 30,
            });
            await db.insert('tags', {
              'id': 8,
              'name': 'Workout',
              'created_at': 30,
            });
            await db.insert('song_tags', {'song_id': 1, 'tag_id': 3});
            await db.insert('song_tags', {'song_id': 2, 'tag_id': 8});
          },
        ),
      );
      await legacy.close();

      final upgraded =
          SongDatabase(factory: databaseFactoryFfi, databasePath: path);
      try {
        final db = await upgraded.database;
        expect(await db.getVersion(), 12);
        expect(
          await db.rawQuery(
            "SELECT name FROM sqlite_master "
            "WHERE type = 'index' AND name = 'songs_favorite_idx'",
          ),
          isEmpty,
        );
        expect(
          await db.rawQuery('SELECT is_favorite FROM songs ORDER BY id'),
          [
            {'is_favorite': 1},
            {'is_favorite': 1},
          ],
        );

        final songs = await upgraded.getSongs();
        expect(songs.map((song) => song.id).toSet(), {1, 2});
        expect(songs.singleWhere((song) => song.id == 1).playCount, 12);
        expect(songs.singleWhere((song) => song.id == 2).playCount, 5);
        expect(
            songs.every((song) => song.tagOffsets.values.every((v) => v == 0)),
            isTrue);
        expect(
          songs.singleWhere((song) => song.id == 1).moodTags,
          ['Chill'],
        );
        expect(
          songs.singleWhere((song) => song.id == 2).moodTags,
          ['Workout'],
        );

        final playlists = await upgraded.getPlaylists();
        expect(playlists.single.name, 'Legacy Mix');
        expect(
          playlists.single.songs.map((song) => song.id),
          [2, 1],
        );
        final tags = await upgraded.getTags();
        expect(
          tags.map((tag) => '${tag.name}:${tag.songCount}'),
          ['Chill:1', 'Workout:1'],
        );
      } finally {
        await upgraded.close();
        await directory.delete(recursive: true);
      }
    });

    test('migrates version-eight tag links with zero offsets', () async {
      final directory = await Directory.systemTemp.createTemp('namsapp-v8-');
      final path = p.join(directory.path, 'legacy.db');
      final legacy = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 8,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE songs (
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
                least_played_exception INTEGER NOT NULL DEFAULT 0
              )
            ''');
            await db.execute('''
              CREATE TABLE tags (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL UNIQUE COLLATE NOCASE,
                created_at INTEGER NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE song_tags (
                song_id INTEGER NOT NULL REFERENCES songs(id) ON DELETE CASCADE,
                tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
                PRIMARY KEY (song_id, tag_id)
              )
            ''');
            await db.insert('songs', {
              'id': 42,
              'title': 'Legacy v8',
              'artist': 'Artist',
              'album': 'Album',
              'duration': 60000,
              'path': 'legacy-v8.mp3',
              'play_count': 17,
              'added_date': 1,
            });
            await db.insert('tags', {
              'id': 7,
              'name': 'Chill',
              'created_at': 1,
            });
            await db.insert('song_tags', {'song_id': 42, 'tag_id': 7});
          },
        ),
      );
      await legacy.close();

      final upgraded =
          SongDatabase(factory: databaseFactoryFfi, databasePath: path);
      try {
        expect(await (await upgraded.database).getVersion(), 12);
        final song = (await upgraded.getSongs()).single;
        expect(song.id, 42);
        expect(song.playCount, 17);
        expect(song.tagOffsets, {'Chill': 0});
      } finally {
        await upgraded.close();
        await directory.delete(recursive: true);
      }
    });

    test('creates, renames, and deletes tags and removes song links', () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\one.mp3'),
        _song(id: 2, path: r'C:\Music\two.mp3'),
      ]);
      final one = (await database.getSongs())
          .singleWhere((song) => song.path.endsWith('one.mp3'));
      final two = (await database.getSongs())
          .singleWhere((song) => song.path.endsWith('two.mp3'));
      final tagId = await database.createTag('  Deep   Focus ');
      await database.setSongTags(one.id, {tagId});
      await database.setSongTags(two.id, {tagId});
      expect(
        (await database.getTags()).singleWhere((tag) => tag.id == tagId).name,
        'Deep Focus',
      );
      await expectLater(
        database.createTag('deep focus'),
        throwsA(
          isA<TagException>().having(
            (error) => error.error,
            'error',
            TagError.duplicate,
          ),
        ),
      );
      await expectLater(
        database.createTag('BUỒN'),
        throwsA(isA<TagException>()),
      );
      await expectLater(
        database.renameTag(tagId, 'Chill'),
        throwsA(isA<TagException>()),
      );
      await database.renameTag(tagId, 'Focused');
      expect(
        (await database.getSongs())
            .singleWhere((song) => song.id == one.id)
            .moodTags,
        ['Focused'],
      );
      expect(await database.deleteTag(tagId), 2);
      expect((await database.getSongs()).every((song) => song.moodTags.isEmpty),
          isTrue);
    });

    test('adds tags to multiple songs without removing existing tags',
        () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\one.mp3'),
        _song(id: 2, path: r'C:\Music\two.mp3'),
      ]);
      final originalTag =
          (await database.getTags()).singleWhere((tag) => tag.name == 'Chill');
      final addedTags = (await database.getTags())
          .where((tag) => tag.name == 'Workout' || tag.name == 'Buồn')
          .map((tag) => tag.id)
          .toSet();
      await database.setSongTags(1, {originalTag.id});
      await database.setSongTagOffsets({
        1: {originalTag.name.toUpperCase(): -4}
      });

      await database.addTagsToSongs({1, 2}, addedTags);
      await database.addTagsToSongs({1, 2}, addedTags);

      final songs = await database.getSongs();
      expect(songs.singleWhere((song) => song.id == 1).moodTags.toSet(),
          {'Chill', 'Workout', 'Buồn'});
      expect(songs.singleWhere((song) => song.id == 2).moodTags.toSet(),
          {'Workout', 'Buồn'});
      expect(songs.singleWhere((song) => song.id == 1).tagOffsets['Chill'], -4);
    });

    test('bulk tag joins normalize counts and never block new members',
        () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\zero.mp3', playCount: 0),
        _song(id: 2, path: r'C:\Music\hundred.mp3', playCount: 100),
      ]);
      await database.setPlayCounts({1: 0, 2: 100});
      final tagId = await database.createTag('New scope');

      await database.addTagsToSongs({1, 2}, {tagId});

      final songs = await database.getSongsByIds({1, 2});
      final rules = LeastPlayedRules(songs, moods: {'New scope'});
      expect(
          songs
              .singleWhere((song) => song.id == 1)
              .effectivePlayCount({'New scope'}),
          0);
      expect(
          songs
              .singleWhere((song) => song.id == 2)
              .effectivePlayCount({'New scope'}),
          1);
      expect(
          songs.singleWhere((song) => song.id == 1).tagOffsets['New scope'], 0);
      expect(songs.singleWhere((song) => song.id == 2).tagOffsets['New scope'],
          -99);
      expect(rules.maxViews - rules.minViews, lessThanOrEqualTo(1));
      expect(rules.songs.every(rules.isEligible), isTrue);
    });

    test('new songs join a large tagged library without starvation or fallback',
        () async {
      const oldSongCount = 1500;
      const newSongCount = 500;
      await database.synchronize([
        for (var id = 1; id <= 1000; id++)
          _song(
            id: id,
            path: 'C:\\Music\\old-$id.mp3',
            playCount: 12,
          ),
        for (var id = 1001; id <= oldSongCount; id++)
          _song(
            id: id,
            path: 'C:\\Music\\old-$id.mp3',
            playCount: 13,
          ),
        for (var id = oldSongCount + 1; id <= oldSongCount + newSongCount; id++)
          _song(
            id: id,
            path: 'C:\\Music\\new-$id.mp3',
            playCount: 0,
          ),
      ]);
      await database.setPlayCounts({
        for (var id = 1; id <= 1000; id++) id: 12,
        for (var id = 1001; id <= oldSongCount; id++) id: 13,
        for (var id = oldSongCount + 1; id <= oldSongCount + newSongCount; id++)
          id: 0,
      });
      final tagId = await database.createTag('Bulk scope');
      await database.addTagsToSongs(
        {for (var id = 1; id <= oldSongCount; id++) id},
        {tagId},
      );
      await database.addTagsToSongs(
        {
          for (var id = oldSongCount + 1;
              id <= oldSongCount + newSongCount;
              id++)
            id,
        },
        {tagId},
      );

      var songs = await database.getSongs();
      var rules = LeastPlayedRules(songs, moods: {'Bulk scope'});
      expect(rules.minViews, 12);
      expect(rules.maxViews, 13);
      final random = Random(42);
      var previousWasNew = false;
      var currentNewStreak = 0;
      var longestNewStreak = 0;
      var oldSongPlayedInFirstTen = false;
      int? previousSongId;
      for (var play = 0; play < 2500; play++) {
        rules = LeastPlayedRules(songs, moods: {'Bulk scope'});
        final eligibleOtherSongs = rules.songs
            .where(
                (song) => song.id != previousSongId && rules.isEligible(song))
            .toList();
        expect(eligibleOtherSongs, isNotEmpty);
        final selected = weightedLeastPlayedChoice(
          songs,
          random,
          excludingId: previousSongId,
          moods: {'Bulk scope'},
        )!;
        expect(rules.isEligible(selected), isTrue);
        final isNew = selected.id > oldSongCount;
        if (play < 10 && !isNew) oldSongPlayedInFirstTen = true;
        if (isNew) {
          currentNewStreak = previousWasNew ? currentNewStreak + 1 : 1;
          if (currentNewStreak > longestNewStreak) {
            longestNewStreak = currentNewStreak;
          }
        } else {
          currentNewStreak = 0;
        }
        previousWasNew = isNew;
        previousSongId = selected.id;
        songs = [
          for (final song in songs)
            if (song.id == selected.id)
              song.copyWith(playCount: song.playCount + 1)
            else
              song,
        ];
      }

      expect(oldSongPlayedInFirstTen, isTrue);
      expect(longestNewStreak, lessThanOrEqualTo(15));
      rules = LeastPlayedRules(songs, moods: {'Bulk scope'});
      expect(rules.maxViews - rules.minViews, lessThanOrEqualTo(4));
    });

    test(
        'setSongTags preserves retained offsets and renormalizes rejoined tags',
        () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\one.mp3', playCount: 12),
        _song(id: 2, path: r'C:\Music\two.mp3', playCount: 40),
      ]);
      await database.setPlayCounts({1: 12, 2: 40});
      final oldTagId = await database.createTag('Old scope');
      final newTagId = await database.createTag('New scope');
      await database.setSongTags(1, {oldTagId});
      await database.setSongTags(2, {newTagId});
      await database.setSongTagOffsets({
        1: {'Old scope': -4}
      });

      await database.setSongTags(1, {oldTagId, newTagId});
      var first = (await database.getSongsByIds({1})).single;
      expect(first.tagOffsets['Old scope'], -4);
      expect(first.tagOffsets['New scope'], 28);

      await database.setSongTagOffsets({
        2: {'New scope': 20}
      });
      await database.setSongTags(1, {oldTagId});
      await database.setSongTags(1, {oldTagId, newTagId});
      first = (await database.getSongsByIds({1})).single;
      expect(first.tagOffsets['Old scope'], -4);
      expect(first.tagOffsets['New scope'], 48);
    });

    test('song joins retain tag offsets after global play count increments',
        () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\one.mp3', playCount: 10),
      ]);
      final playTagId = await database.createTag('Play scope');
      final otherTagId = await database.createTag('Other scope');
      await database.setSongTags(1, {playTagId, otherTagId});
      await database.setSongTagOffsets({
        1: {'Play scope': -4, 'Other scope': 7}
      });
      final before = (await database.getSongs()).single;

      await database.incrementPlayCount(1);

      final after = (await database.getSongs()).single;
      expect(after.tagOffsets, before.tagOffsets);
      expect(after.playCount, before.playCount + 1);
      expect(
        after.effectivePlayCount({'Play scope'}),
        before.effectivePlayCount({'Play scope'}) + 1,
      );
      expect(
        after.effectivePlayCount({'Other scope'}),
        before.effectivePlayCount({'Other scope'}) + 1,
      );
    });

    test('song tag offsets appear in song, id, and playlist queries', () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\one.mp3', playCount: 10),
      ]);
      final tagId = await database.createTag('Query scope');
      await database.setSongTags(1, {tagId});
      await database.setSongTagOffsets({
        1: {'Query scope': -3}
      });
      final playlistId = await database.createPlaylist('Tagged playlist');
      final song = (await database.getSongs()).single;
      await database.setPlaylistSongs(playlistId, [song]);

      expect(
          (await database.getSongs()).single.tagOffsets, {'Query scope': -3});
      expect(
        (await database.getSongsByIds({song.id})).single.tagOffsets,
        {'Query scope': -3},
      );
      expect(
        (await database.getPlaylists()).single.songs.single.tagOffsets,
        {'Query scope': -3},
      );
    });

    test('removes selected tags from multiple songs', () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\one.mp3'),
        _song(id: 2, path: r'C:\Music\two.mp3'),
      ]);
      final chill =
          (await database.getTags()).singleWhere((tag) => tag.name == 'Chill');
      final workout = (await database.getTags())
          .singleWhere((tag) => tag.name == 'Workout');
      await database.addTagsToSongs({1, 2}, {chill.id, workout.id});

      await database.removeTagsFromSongs({1, 2}, {chill.id});

      expect(
          (await database.getSongs()).every(
            (song) =>
                song.moodTags.contains('Workout') &&
                !song.moodTags.contains('Chill'),
          ),
          isTrue);
    });

    test('rejects missing tag IDs for bulk tag operations', () async {
      await expectLater(
        database.addTagsToSongs({1}, {-1}),
        throwsA(
          isA<TagException>().having(
            (error) => error.error,
            'error',
            TagError.missing,
          ),
        ),
      );
      await expectLater(
        database.removeTagsFromSongs({1}, {-1}),
        throwsA(isA<TagException>()),
      );
    });

    test('daily top mood comes from normalized tag relations', () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\one.mp3'),
      ]);
      final song = (await database.getSongs()).single;
      final workout = (await database.getTags())
          .singleWhere((tag) => tag.name == 'Workout');
      await database.setSongTags(song.id, {workout.id});
      await database.recordListen(song.id, const Duration(seconds: 45));

      final daily = await database.getDailyListenStatistics();
      expect(daily.single['top_mood'], 'Workout');
    });

    test('version-six indexes preserve daily listening statistics', () async {
      final directory = await Directory.systemTemp.createTemp('namsapp-v5-');
      final path = p.join(directory.path, 'legacy.db');
      final legacy = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 5,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE songs (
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
                least_played_exception INTEGER NOT NULL DEFAULT 0
              )
            ''');
            await db.execute('''
              CREATE TABLE listen_events (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                song_id INTEGER NOT NULL,
                listened_at INTEGER NOT NULL,
                listened_seconds INTEGER NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE tags (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL UNIQUE COLLATE NOCASE,
                created_at INTEGER NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE song_tags (
                song_id INTEGER NOT NULL,
                tag_id INTEGER NOT NULL,
                PRIMARY KEY (song_id, tag_id)
              )
            ''');
            final day = DateTime(2024, 5, 12, 12).millisecondsSinceEpoch;
            await db.insert('songs', {
              'id': 1,
              'title': 'One',
              'artist': 'Artist',
              'album': 'Album',
              'duration': 60000,
              'path': 'one.mp3',
              'added_date': 10,
            });
            await db
                .insert('tags', {'id': 1, 'name': 'Chill', 'created_at': 1});
            await db
                .insert('tags', {'id': 2, 'name': 'Workout', 'created_at': 1});
            await db.insert('song_tags', {'song_id': 1, 'tag_id': 2});
            await db.insert('listen_events', {
              'song_id': 1,
              'listened_at': day,
              'listened_seconds': 45,
            });
            await db.insert('listen_events', {
              'song_id': 1,
              'listened_at': day + 1000,
              'listened_seconds': 30,
            });
          },
        ),
      );
      await legacy.close();

      final upgraded =
          SongDatabase(factory: databaseFactoryFfi, databasePath: path);
      final daily = await upgraded.getDailyListenStatistics();
      expect(daily, hasLength(1));
      expect(daily.single['listened_seconds'], 75);
      expect(daily.single['plays'], 1);
      expect(daily.single['unique_songs'], 1);
      expect(daily.single['listen_chunks'], 2);
      expect(daily.single['top_mood'], 'Workout');

      final indexes = await (await upgraded.database).rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index'",
      );
      expect(
        indexes.map((row) => row['name']),
        containsAll([
          'listen_events_listened_at_idx',
          'listen_events_song_id_idx',
        ]),
      );
      await upgraded.close();
      await directory.delete(recursive: true);
    });

    test('restores mood shuffle without references to deleted tags', () async {
      await database.savePlayerState(
        const PlayerState(
          currentSongId: null,
          positionMs: 0,
          queueSongIds: [],
          shuffleMode: ShuffleMode.mood,
          selectedMoods: {'Removed tag'},
          isEightDEnabled: false,
        ),
      );
      final restored = await database.getPlayerState();

      expect(restored?.selectedMoods, isEmpty);
      expect(restored?.shuffleMode, ShuffleMode.off);
    });

    test('persists repeat settings and restores once as off', () async {
      final repository = SongRepository(database, MediaScanner());
      await repository.saveSettings(
        const AppSettings(
          repeatMode: RepeatMode.forever,
          animatedBackgroundEnabled: false,
        ),
      );
      final loaded = await repository.loadSettings();
      expect(loaded.repeatMode, RepeatMode.forever);
      expect(loaded.animatedBackgroundEnabled, isFalse);
      await repository.saveSettings(
        const AppSettings(repeatMode: RepeatMode.once),
      );
      expect((await repository.loadSettings()).repeatMode, RepeatMode.off);
    });

    test('round-trips spatial settings and preserves legacy orbit keys',
        () async {
      final repository = SongRepository(database, MediaScanner());
      await database.saveSettings({
        'eight_d_enabled': 'true',
        'live_space_enabled': 'true',
        'orbit_speed_seconds': '14',
        'orbit_radius': '2.5',
        'output_profile': 'car',
      });
      final loaded = await repository.loadSettings();
      expect(loaded.eightDEnabled, isTrue);
      expect(loaded.liveSpaceEnabled, isTrue);
      expect(loaded.orbitSpeedSeconds, 14);
      expect(loaded.orbitRadius, 2.5);
      expect(loaded.spatialDepth, 2.5);
      expect(loaded.outputProfile, OutputProfile.car);
      expect(loaded.liveSpaceWidth, 0.51);
      expect(loaded.liveSpaceDepth, 0.53);
      expect(loaded.liveSpacePreset, LiveSpaceRoomPreset.liveHall);
      expect(loaded.liveSpaceTone, LiveSpaceTonePreset.balanced);
      expect(loaded.liveSpacePreservePitch, isFalse);
      await repository.saveSettings(
        loaded.copyWith(
          outputProfile: OutputProfile.headphones,
          liveSpaceWidth: 0.92,
          liveSpaceDepth: 0.81,
          liveSpacePreset: LiveSpaceRoomPreset.underwater,
          liveSpaceTone: LiveSpaceTonePreset.bassBoost,
        ),
      );
      expect((await repository.loadSettings()).outputProfile,
          OutputProfile.headphones);
      expect((await repository.loadSettings()).liveSpaceEnabled, isTrue);
      expect((await repository.loadSettings()).panWidth, loaded.panWidth);
      expect((await repository.loadSettings()).spatialDepth, 2.5);
      expect((await repository.loadSettings()).liveSpaceWidth, 0.92);
      expect((await repository.loadSettings()).liveSpaceDepth, 0.81);
      expect(
        (await repository.loadSettings()).liveSpacePreset,
        LiveSpaceRoomPreset.underwater,
      );
      expect(
        (await repository.loadSettings()).liveSpaceTone,
        LiveSpaceTonePreset.bassBoost,
      );
      await repository.saveSettings(
        loaded.copyWith(
          liveSpaceSpeed: 0.5,
          liveSpacePreservePitch: true,
        ),
      );
      final pitchSettings = await repository.loadSettings();
      expect(pitchSettings.liveSpaceSpeed, 0.5);
      expect(pitchSettings.liveSpacePreservePitch, isTrue);

      await database.saveSettings({
        'live_space_speed': '0.49',
      });
      expect(
        (await repository.loadSettings()).liveSpaceSpeed,
        liveSpaceMinSpeed,
      );
      await database.saveSettings({
        'live_space_speed': '1.30',
      });
      expect(
        (await repository.loadSettings()).liveSpaceSpeed,
        liveSpaceMaxSpeed,
      );
      await database.saveSettings({'live_space_preset': 'unexpected-room'});
      expect(
        (await repository.loadSettings()).liveSpacePreset,
        LiveSpaceRoomPreset.liveHall,
      );
      await database.saveSettings({'live_space_tone': 'unexpected-tone'});
      expect(
        (await repository.loadSettings()).liveSpaceTone,
        LiveSpaceTonePreset.balanced,
      );
    });

    test('migrates only legacy orbit defaults to seven seconds once', () async {
      final repository = SongRepository(database, MediaScanner());
      await database.saveSettings({
        'orbit_speed_seconds': '8',
      });

      expect((await repository.loadSettings()).orbitSpeedSeconds, 7);
      expect((await database.getSettings())['orbit_speed_seconds'], '7');

      await database.saveSettings({
        'orbit_speed_seconds': '10',
        'spatial_rotation_default_v7_migrated': 'false',
      });
      expect((await repository.loadSettings()).orbitSpeedSeconds, 7);
      expect((await database.getSettings())['orbit_speed_seconds'], '7');

      await repository.saveSettings(const AppSettings(orbitSpeedSeconds: 8));
      expect((await repository.loadSettings()).orbitSpeedSeconds, 8);

      await database.saveSettings({
        'orbit_speed_seconds': '14',
        'spatial_rotation_default_v7_migrated': 'false',
      });
      expect((await repository.loadSettings()).orbitSpeedSeconds, 14);
    });

    test('stores playlist order, settings, and listening statistics', () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\one.mp3'),
        _song(id: 2, path: r'C:\Music\two.mp3'),
      ]);
      final indexedSongs = await database.getSongs();
      final songOne =
          indexedSongs.singleWhere((song) => song.path.endsWith('one.mp3'));
      final songTwo =
          indexedSongs.singleWhere((song) => song.path.endsWith('two.mp3'));
      final playlistId = await database.createPlaylist('Road Trip');
      await database.setPlaylistSongs(playlistId, [
        songTwo,
        songOne,
      ]);
      await database.saveSettings({
        'language': 'vi',
        'minimum_duration_seconds': '0',
      });
      await database.recordListen(1, const Duration(seconds: 65));

      final playlist = (await database.getPlaylists()).single;
      expect(playlist.name, 'Road Trip');
      expect(playlist.songs.map((song) => song.path),
          [songTwo.path, songOne.path]);
      expect(await database.getSettings(), {
        'language': 'vi',
        'minimum_duration_seconds': '0',
      });
      final stats = await database.getListenStatistics();
      expect(
        stats.singleWhere((row) => row['id'] == songOne.id)['listened_seconds'],
        65,
      );
      await database.synchronize([songOne]);
      expect(
        (await database.getPlaylists()).single.songs.map((song) => song.id),
        [songOne.id],
      );
      await database.renamePlaylist(playlistId, 'Drive');
      expect((await database.getPlaylists()).single.name, 'Drive');
      await database.deletePlaylist(playlistId);
      expect(await database.getPlaylists(), isEmpty);
    });

    test('upgrades a version-one database with the player state table',
        () async {
      final directory = await Directory.systemTemp.createTemp('namsapp-db-');
      final path = p.join(directory.path, 'legacy.db');
      final legacy = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE songs (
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
          },
        ),
      );
      await legacy.close();

      final upgraded =
          SongDatabase(factory: databaseFactoryFfi, databasePath: path);
      await upgraded.savePlayerState(
        const PlayerState(
          currentSongId: null,
          positionMs: 0,
          queueSongIds: [],
          shuffleMode: ShuffleMode.off,
          selectedMoods: {},
          isEightDEnabled: false,
        ),
      );

      expect((await upgraded.getPlayerState())?.shuffleMode, ShuffleMode.off);
      await upgraded.close();
      await directory.delete(recursive: true);
    });

    test('adds playback counters when upgrading a version-nine database',
        () async {
      final directory = await Directory.systemTemp.createTemp('namsapp-db-');
      final path = p.join(directory.path, 'legacy-v9.db');
      final legacy = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 9,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE player_state (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                current_song_id INTEGER,
                position_ms INTEGER NOT NULL,
                queue_song_ids TEXT NOT NULL,
                shuffle_mode TEXT NOT NULL,
                selected_moods TEXT NOT NULL,
                is_eight_d_enabled INTEGER NOT NULL,
                is_live_space_enabled INTEGER NOT NULL DEFAULT 0
              )
            ''');
            await db.execute('CREATE TABLE tags (name TEXT NOT NULL)');
          },
        ),
      );
      await legacy.close();

      final upgraded =
          SongDatabase(factory: databaseFactoryFfi, databasePath: path);
      const state = PlayerState(
        currentSongId: 7,
        positionMs: 80000,
        queueSongIds: [7],
        shuffleMode: ShuffleMode.off,
        selectedMoods: {},
        isEightDEnabled: false,
        playCountAccumulatedMs: 1000,
        pendingListenMs: 2500,
      );
      await upgraded.savePlayerState(state);

      final restored = await upgraded.getPlayerState();
      expect(restored?.playCountCounted, isFalse);
      expect(restored?.playCountAccumulatedMs, 1000);
      expect(restored?.pendingListenMs, 2500);
      expect(restored?.queueIndex, -1);
      expect(restored?.cycleSongIds, isEmpty);
      await upgraded.close();
      await directory.delete(recursive: true);
    });

    test('v12 persists queueIndex, cycleSongIds, and case-insensitive moods',
        () async {
      await database.createTag('MyMood');
      await database.savePlayerState(
        const PlayerState(
          currentSongId: 2,
          positionMs: 4200,
          queueSongIds: [1, 2, 1, 2],
          queueIndex: 1,
          cycleSongIds: [1, 2],
          shuffleMode: ShuffleMode.leastPlayedMood,
          selectedMoods: {'mymood'},
          isEightDEnabled: false,
        ),
      );

      final restored = await database.getPlayerState();
      expect(restored?.queueIndex, 1);
      expect(restored?.cycleSongIds, [1, 2]);
      expect(restored?.selectedMoods, {'MyMood'});
      expect(restored?.shuffleMode, ShuffleMode.leastPlayedMood);
    });

    test('incrementPlayCount atomically marks player_state.play_count_counted',
        () async {
      await database.synchronize([_song(id: 1, path: r'C:\Music\a.mp3')]);
      final song = (await database.getSongs()).single;
      await database.savePlayerState(
        PlayerState(
          currentSongId: song.id,
          positionMs: 3000,
          queueSongIds: [song.id],
          shuffleMode: ShuffleMode.off,
          selectedMoods: const {},
          isEightDEnabled: false,
          playCountCounted: false,
        ),
      );

      final newCount = await database.incrementPlayCount(song.id);
      expect(newCount, 1);
      final state = await database.getPlayerState();
      expect(state?.playCountCounted, isTrue);
    });

    test('synchronize preserves play counts, tags, and playlists on file move',
        () async {
      await database.synchronize([
        const Song(
          id: 1,
          title: 'Drift',
          artist: 'Ocean',
          album: 'Blue',
          durationMs: 185000,
          path: r'C:\Music\old_dir\drift.mp3',
          playCount: 0,
          moodTags: [],
          addedDate: 10,
          fileModifiedMs: 100,
          fileSizeBytes: 5432100,
        ),
      ]);
      final original = (await database.getSongs()).single;
      await database.setPlayCounts({original.id: 14});
      final tagId = await database.createTag('Deep');
      await database.setSongTags(original.id, {tagId});
      final playlistId = await database.createPlaylist('Favorites');
      await database.setPlaylistSongs(playlistId, [original]);

      await database.synchronize([
        const Song(
          id: 0,
          title: 'Drift',
          artist: 'Ocean',
          album: 'Blue',
          durationMs: 185000,
          path: r'C:\Music\new_dir\drift_renamed.mp3',
          playCount: 0,
          moodTags: [],
          addedDate: 20,
          fileModifiedMs: 200,
          fileSizeBytes: 5432100,
        ),
      ]);

      final afterMove = (await database.getSongs()).single;
      expect(afterMove.id, original.id);
      expect(afterMove.path, r'C:\Music\new_dir\drift_renamed.mp3');
      expect(afterMove.playCount, 14);
      expect(afterMove.moodTags, ['Deep']);
      final playlists = await database.getPlaylists();
      expect(playlists.single.songs.single.id, original.id);
    });

    test(
        'setPlayCounts with preserveTagEffectiveCounts prevents negative tag counts',
        () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\one.mp3'),
        _song(id: 2, path: r'C:\Music\two.mp3'),
      ]);
      final songs = await database.getSongs();
      final one = songs.singleWhere((s) => s.path.endsWith('one.mp3'));
      final two = songs.singleWhere((s) => s.path.endsWith('two.mp3'));
      await database.setPlayCounts({one.id: 2, two.id: 10});
      final tagId = await database.createTag('Calm');
      await database.setSongTags(one.id, {tagId});
      await database.setSongTags(two.id, {tagId});
      // two joined Calm at minViews + 1 = 3 -> lp_offset = -7
      var reloadedTwo =
          (await database.getSongs()).singleWhere((s) => s.id == two.id);
      expect(reloadedTwo.tagOffsets['Calm'], -7);
      expect(reloadedTwo.effectivePlayCount(const {'Calm'}), 3);

      await database.setPlayCounts(
        {two.id: 4},
        preserveTagEffectiveCounts: true,
      );
      reloadedTwo =
          (await database.getSongs()).singleWhere((s) => s.id == two.id);
      expect(reloadedTwo.playCount, 4);
      expect(reloadedTwo.tagOffsets['Calm'], -1);
      expect(reloadedTwo.effectivePlayCount(const {'Calm'}), 3);
    });

    test('addTagsToSongs handles more than 1000 songs via SQLite batching',
        () async {
      final bulkSongs = [
        for (var i = 1; i <= 1050; i++)
          _song(id: i, path: 'C:\\Music\\bulk_$i.mp3'),
      ];
      await database.synchronize(bulkSongs);
      final stored = await database.getSongs();
      final tagId = await database.createTag('Massive');
      await database.addTagsToSongs(
        stored.map((s) => s.id).toSet(),
        {tagId},
      );
      final tags = await database.getTags();
      expect(
        tags.singleWhere((t) => t.id == tagId).songCount,
        1050,
      );
    });

    test(
        'savePlayerState does not regress atomic play_count_counted on stale write',
        () async {
      await database.synchronize([_song(id: 1, path: r'C:\Music\race.mp3')]);
      final song = (await database.getSongs()).single;
      await database.savePlayerState(
        PlayerState(
          currentSongId: song.id,
          positionMs: 2500,
          queueSongIds: [song.id],
          shuffleMode: ShuffleMode.off,
          selectedMoods: const {},
          isEightDEnabled: false,
          playCountCounted: false,
          playCountAccumulatedMs: 2500,
        ),
      );
      await database.incrementPlayCount(song.id);

      // Stale in-flight save from just before the 3s threshold must not revert 1 -> 0
      await database.savePlayerState(
        PlayerState(
          currentSongId: song.id,
          positionMs: 2900,
          queueSongIds: [song.id],
          shuffleMode: ShuffleMode.off,
          selectedMoods: const {},
          isEightDEnabled: false,
          playCountCounted: false,
          playCountAccumulatedMs: 2900,
        ),
      );
      expect((await database.getPlayerState())?.playCountCounted, isTrue);

      // Genuine fresh replay from 0ms resets play_count_counted cleanly to false
      await database.savePlayerState(
        PlayerState(
          currentSongId: song.id,
          positionMs: 0,
          queueSongIds: [song.id],
          shuffleMode: ShuffleMode.off,
          selectedMoods: const {},
          isEightDEnabled: false,
          playCountCounted: false,
          playCountAccumulatedMs: 0,
        ),
      );
      expect((await database.getPlayerState())?.playCountCounted, isFalse);
    });

    test('joining a tag clamps legacy negative effective counts at zero',
        () async {
      await database.synchronize([
        _song(id: 1, path: r'C:\Music\legacy.mp3'),
        _song(id: 2, path: r'C:\Music\joiner.mp3'),
      ]);
      final songs = await database.getSongs();
      final legacy = songs.singleWhere((s) => s.path.endsWith('legacy.mp3'));
      final joiner = songs.singleWhere((s) => s.path.endsWith('joiner.mp3'));
      await database.setPlayCounts({legacy.id: 2, joiner.id: 5});
      final tagId = await database.createTag('LegacyNeg');
      await database.setSongTags(legacy.id, {tagId});
      // Simulate legacy corrupt negative offset (-10 -> 2 + (-10) = -8)
      await database.setSongTagOffsets({
        legacy.id: {'LegacyNeg': -10},
      });

      await database.setSongTags(joiner.id, {tagId});
      final reloadedJoiner =
          (await database.getSongs()).singleWhere((s) => s.id == joiner.id);
      // Reference clamped to 0, joiner joins at 0 + 1 = 1 (never negative!)
      expect(reloadedJoiner.effectivePlayCount(const {'LegacyNeg'}), 1);
    });
  });
}
