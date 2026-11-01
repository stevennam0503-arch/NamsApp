import 'dart:io';

import 'package:eight_d_pulse_player/data/media_scanner.dart';
import 'package:eight_d_pulse_player/data/song_database.dart';
import 'package:eight_d_pulse_player/data/song_repository.dart';
import 'package:eight_d_pulse_player/domain/app_settings.dart';
import 'package:eight_d_pulse_player/domain/player_state.dart';
import 'package:eight_d_pulse_player/domain/repeat_mode.dart';
import 'package:eight_d_pulse_player/domain/shuffle_mode.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:eight_d_pulse_player/domain/spatial_audio.dart';
import 'package:eight_d_pulse_player/domain/tag_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Song _song({
  required int id,
  required String path,
  String title = 'Track',
}) =>
    Song(
      id: id,
      title: title,
      artist: 'Artist',
      album: 'Album',
      durationMs: 60000,
      path: path,
      playCount: 0,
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

    test('round trips playback state', () async {
      const state = PlayerState(
        currentSongId: 12,
        positionMs: 42000,
        queueSongIds: [12, 7, 9],
        shuffleMode: ShuffleMode.mood,
        selectedMoods: {'Chill', 'Buồn'},
        isEightDEnabled: true,
        isLiveSpaceEnabled: true,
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
        expect(await db.getVersion(), 8);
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

      await database.addTagsToSongs({1, 2}, addedTags);
      await database.addTagsToSongs({1, 2}, addedTags);

      final songs = await database.getSongs();
      expect(songs.singleWhere((song) => song.id == 1).moodTags.toSet(),
          {'Chill', 'Workout', 'Buồn'});
      expect(songs.singleWhere((song) => song.id == 2).moodTags.toSet(),
          {'Workout', 'Buồn'});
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
      expect(daily.single['plays'], 2);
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
      expect(loaded.liveSpaceWidth, 0.75);
      expect(loaded.liveSpaceDepth, 0.55);
      expect(loaded.liveSpacePreset, LiveSpaceRoomPreset.liveHall);
      await repository.saveSettings(
        loaded.copyWith(
          outputProfile: OutputProfile.headphones,
          liveSpaceWidth: 0.92,
          liveSpaceDepth: 0.81,
          liveSpacePreset: LiveSpaceRoomPreset.underwater,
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
      await database.saveSettings({'live_space_preset': 'unexpected-room'});
      expect(
        (await repository.loadSettings()).liveSpacePreset,
        LiveSpaceRoomPreset.liveHall,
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
  });
}
