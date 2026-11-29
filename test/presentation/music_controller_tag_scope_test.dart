import 'dart:async';

import 'package:eight_d_pulse_player/data/media_scanner.dart';
import 'package:eight_d_pulse_player/data/pulse_audio_handler.dart';
import 'package:eight_d_pulse_player/data/song_database.dart';
import 'package:eight_d_pulse_player/data/song_repository.dart';
import 'package:eight_d_pulse_player/domain/app_settings.dart';
import 'package:eight_d_pulse_player/domain/least_played_rules.dart';
import 'package:eight_d_pulse_player/domain/player_state.dart';
import 'package:eight_d_pulse_player/domain/repeat_mode.dart';
import 'package:eight_d_pulse_player/domain/shuffle_mode.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:eight_d_pulse_player/domain/song_spatial_preset.dart';
import 'package:eight_d_pulse_player/domain/spatial_audio.dart';
import 'package:eight_d_pulse_player/presentation/music_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _ControlledSaveRepository extends SongRepository {
  _ControlledSaveRepository(super.database, super.scanner);

  Future<void> Function(AppSettings settings)? onSaveSettings;
  final List<int> persistedGaps = [];

  @override
  Future<void> saveSettings(AppSettings settings) async {
    final handler = onSaveSettings;
    if (handler != null) {
      await handler(settings);
    }
    await super.saveSettings(settings);
    persistedGaps.add(settings.leastPlayedMaxGap);
  }
}

Song _song(int id, int playCount) => Song(
      id: id,
      title: 'Song $id',
      artist: 'Artist',
      album: 'Album',
      durationMs: 60000,
      path: '/music/$id.mp3',
      playCount: playCount,
      moodTags: const [],
      addedDate: 0,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('tag-scoped rescue and undo update only the tag offset', () async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = SongRepository(database, MediaScanner());
    await database.synchronize([_song(1, 12), _song(2, 40)]);
    await database.setPlayCounts({1: 12, 2: 40});
    final first = (await database.getSongs()).first;
    final second = (await database.getSongs()).last;
    final tagName = 'Tag scope';
    final tagId = await database.createTag(tagName);
    await database.setSongTags(first.id, {tagId});
    await database.setSongTags(second.id, {tagId});
    await database.setSongTagOffsets({
      second.id: {tagName: 20}
    });

    final controller = MusicController(repository: repository);
    await controller.initialize();

    final previousCounts = await controller.rescueLowestSongs(
      {first.id},
      moodsBySong: {
        first.id: {tagName},
      },
    );
    var saved = {
      for (final song in await database.getSongs()) song.id: song,
    };
    expect(previousCounts[first.id], 12);
    expect(saved[first.id]!.playCount, 12);
    expect(saved[first.id]!.tagOffsets[tagName], 44);
    expect(saved[first.id]!.effectivePlayCount({tagName}), 56);

    await controller.restorePlayCounts(previousCounts);
    saved = {
      for (final song in await database.getSongs()) song.id: song,
    };
    expect(saved[first.id]!.playCount, 12);
    expect(saved[first.id]!.tagOffsets[tagName], 0);
    expect(saved[first.id]!.effectivePlayCount({tagName}), 12);

    controller.dispose();
    await database.close();
  });

  test(
      'multi-mood release and rescue isolate healthy single tags and support clean undo (CE-I10d & CE-I7)',
      () async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = SongRepository(database, MediaScanner());
    await database.synchronize([_song(1, 0), _song(2, 0), _song(3, 0)]);
    final stored = await database.getSongs();
    final a0 = stored[0];
    final shared = stored[1];
    final b1 = stored[2];
    await database.setPlayCounts({a0.id: 0, shared.id: 50, b1.id: 50});
    final tagAId = await database.createTag('TagA');
    final tagBId = await database.createTag('TagB');
    await database.setSongTags(a0.id, {tagAId});
    await database.setSongTags(shared.id, {tagAId, tagBId});
    await database.setSongTags(b1.id, {tagBId});
    // Seed TagA=[0, 10] and TagB=[50, 50] (TagB 100% healthy).
    await database.setSongTagOffsets({
      a0.id: {'TagA': 0},
      shared.id: {'TagA': -40, 'TagB': 0},
      b1.id: {'TagB': 0},
    });

    final controller = MusicController(repository: repository);
    await controller.initialize();

    final prevRelease = await controller.releaseBlockedSongs(
      {shared.id},
      moods: const {'TagA', 'TagB'},
    );
    expect(prevRelease, {shared.id: 50});
    var saved = {for (final s in await database.getSongs()) s.id: s};
    // Shared song unblocked in {TagA, TagB} by adjusting ONLY TagA (10 -> 4);
    // TagB remains 100% untouched at [50, 50]!
    expect(saved[shared.id]!.effectivePlayCount(const {'TagA'}), 4);
    expect(saved[shared.id]!.effectivePlayCount(const {'TagB'}), 50);
    expect(saved[shared.id]!.effectivePlayCount(const {'TagA', 'TagB'}), 4);
    expect(
      LeastPlayedRules(saved.values.toList(), moods: const {'TagB'})
          .blockedSongs,
      isEmpty,
    );

    await controller.restorePlayCounts(prevRelease);
    saved = {for (final s in await database.getSongs()) s.id: s};
    expect(saved[shared.id]!.effectivePlayCount(const {'TagA'}), 10);
    expect(saved[shared.id]!.effectivePlayCount(const {'TagB'}), 50);

    // Now test multi-mood rescue on TagA=[0 (shared), 20 (a0)], TagB=[100 (shared), 100 (b1)]:
    await database.setPlayCounts({a0.id: 20, shared.id: 100, b1.id: 100});
    await database.setSongTagOffsets({
      a0.id: {'TagA': 0},
      shared.id: {'TagA': -100, 'TagB': 0},
      b1.id: {'TagB': 0},
    });
    await controller.initialize();

    final prevRescue = await controller.rescueLowestSongs(
      {shared.id},
      moods: const {'TagA', 'TagB'},
    );
    expect(prevRescue, {shared.id: 100});
    saved = {for (final s in await database.getSongs()) s.id: s};
    // Rescue target is capped at remainingMin(20) + 4 = 24 (CE-I7), raising ONLY TagA (0 -> 24)
    // and leaving TagB untouched at 100 (CE-I10d)!
    expect(saved[shared.id]!.effectivePlayCount(const {'TagA'}), 24);
    expect(saved[shared.id]!.effectivePlayCount(const {'TagB'}), 100);
    expect(
      LeastPlayedRules(saved.values.toList(), moods: const {'TagA'})
          .blockedSongs,
      isEmpty,
    );
    expect(
      LeastPlayedRules(saved.values.toList(), moods: const {'TagB'})
          .blockedSongs,
      isEmpty,
    );
    expect(
      LeastPlayedRules(saved.values.toList(), moods: const {'TagA', 'TagB'})
          .soleImbalanceSong(),
      isNull,
    );

    await controller.restorePlayCounts(prevRescue);
    saved = {for (final s in await database.getSongs()) s.id: s};
    expect(saved[shared.id]!.effectivePlayCount(const {'TagA'}), 0);
    expect(saved[shared.id]!.effectivePlayCount(const {'TagB'}), 100);

    controller.dispose();
    await database.close();
  });

  test('global release and undo immediately update RAM and preserve tag counts',
      () async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = SongRepository(database, MediaScanner());
    await database.synchronize([_song(1, 0), _song(2, 0)]);
    final initialSongs = await database.getSongs();
    final low = initialSongs.first;
    final high = initialSongs.last;
    await database.setPlayCounts({low.id: 2, high.id: 10});
    final tagId = await database.createTag('DeepChill');
    await database.setSongTags(low.id, {tagId});
    await database.setSongTags(high.id, {tagId});

    final controller = MusicController(repository: repository);
    await controller.initialize();

    expect(
        controller.leastPlayedRules.isBlocked(
          controller.songs.singleWhere((s) => s.id == high.id),
        ),
        isTrue);

    final previousCounts = await controller.releaseBlockedSongs({high.id});
    expect(previousCounts, {high.id: 10});
    final releasedInRam =
        controller.songs.singleWhere((song) => song.id == high.id);
    expect(releasedInRam.playCount, 6);
    expect(releasedInRam.effectivePlayCount(const {'DeepChill'}), 3);
    expect(controller.leastPlayedRules.isBlocked(releasedInRam), isFalse);

    await controller.restorePlayCounts(previousCounts);
    final restoredInRam =
        controller.songs.singleWhere((song) => song.id == high.id);
    expect(restoredInRam.playCount, 10);
    expect(restoredInRam.effectivePlayCount(const {'DeepChill'}), 3);
    expect(controller.leastPlayedRules.isBlocked(restoredInRam), isTrue);

    controller.dispose();
    await database.close();
  });

  test('persists leastPlayedMaxGap and recalculates eligibility threshold',
      () async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = SongRepository(database, MediaScanner());
    await database.synchronize([_song(1, 0), _song(2, 0)]);
    final initialSongs = await database.getSongs();
    await database.setPlayCounts({
      initialSongs.first.id: 1,
      initialSongs.last.id: 8,
    });

    final controller = MusicController(repository: repository);
    await controller.initialize();
    expect(controller.settings.leastPlayedMaxGap, 4);
    expect(controller.leastPlayedRules.threshold, 5);
    expect(controller.leastPlayedRules.blockedSongs, hasLength(1));

    await controller.updateSettings(
      controller.settings.copyWith(leastPlayedMaxGap: 10),
    );
    expect(controller.settings.leastPlayedMaxGap, 10);
    expect(controller.leastPlayedRules.threshold, 11);
    expect(controller.leastPlayedRules.blockedSongs, isEmpty);

    final loaded = await repository.loadSettings();
    expect(loaded.leastPlayedMaxGap, 10);

    controller.dispose();
    await database.close();
  });

  test(
      'rescueImbalanceAndContinue only auto-advances when autoAdvanceOnRescue is true',
      () async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = SongRepository(database, MediaScanner());
    await database.synchronize([_song(1, 0), _song(2, 0), _song(3, 0)]);
    final stored = await database.getSongs();
    final low = stored[0];
    final highA = stored[1];
    final highB = stored[2];
    await database.setPlayCounts({low.id: 0, highA.id: 10, highB.id: 11});

    final controller = MusicController(repository: repository);
    await controller.initialize();
    controller.player.restorePlayerState(
      PlayerState(
        currentSongId: low.id,
        positionMs: 15000,
        queueSongIds: [low.id],
        queueIndex: 0,
        shuffleMode: ShuffleMode.leastPlayed,
        selectedMoods: const {},
        isEightDEnabled: false,
      ),
    );

    final previous = await controller.rescueImbalanceAndContinue(
      LeastPlayedImbalanceEvent(
        song: controller.songs.singleWhere((s) => s.id == low.id),
        moods: const {},
        blockedCount: 2,
        threshold: 4,
        autoAdvanceOnRescue: false,
      ),
    );

    expect(previous, {low.id: 0});
    expect(controller.songs.singleWhere((s) => s.id == low.id).playCount, 7);
    // Must stay paused on the current song when rescued proactively while paused!
    expect(controller.isPlaying, isFalse);
    expect(controller.currentSong?.id, low.id);
    // And an eligible successor should now be queued!
    expect(controller.queue.length, 2);

    controller.dispose();
    await database.close();
  });

  test(
      'raising leastPlayedMaxGap or leaving least-played clears stale imbalanceEvent',
      () async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = SongRepository(database, MediaScanner());
    await database.synchronize([_song(1, 0), _song(2, 0), _song(3, 0)]);
    final stored = await database.getSongs();
    final low = stored[0];
    final highA = stored[1];
    final highB = stored[2];
    await database.setPlayCounts({low.id: 0, highA.id: 5, highB.id: 5});

    final controller = MusicController(repository: repository);
    await controller.initialize();
    await controller.updateSettings(
      controller.settings.copyWith(leastPlayedMaxGap: 6),
    );
    controller.player.restorePlayerState(
      PlayerState(
        currentSongId: low.id,
        positionMs: 0,
        queueSongIds: [low.id, highA.id],
        queueIndex: 0,
        shuffleMode: ShuffleMode.leastPlayed,
        selectedMoods: const {},
        isEightDEnabled: false,
      ),
    );
    expect(controller.imbalanceEvent, isNull);

    // Lowering gap to 4 triggers a pending sole-imbalance event.
    await controller.updateSettings(
      controller.settings.copyWith(leastPlayedMaxGap: 4),
    );
    expect(controller.imbalanceEvent, isNotNull);
    expect(controller.imbalanceEvent!.song.id, low.id);
    expect(controller.imbalanceEvent!.threshold, 4);

    // Raising gap back to 6 resolves imbalance and MUST clear the stale event.
    await controller.updateSettings(
      controller.settings.copyWith(leastPlayedMaxGap: 6),
    );
    expect(controller.imbalanceEvent, isNull);

    // Trigger imbalance again, then turn off Least Played mode -> clears event.
    await controller.updateSettings(
      controller.settings.copyWith(leastPlayedMaxGap: 3),
    );
    expect(controller.imbalanceEvent, isNotNull);
    await controller.setShuffle(ShuffleMode.uniform);
    expect(controller.imbalanceEvent, isNull);

    controller.dispose();
    await database.close();
  });

  test(
      'updating leastPlayedMaxGap preserves active NamsIdea segment and does not resurrect RepeatMode.once',
      () async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = SongRepository(database, MediaScanner());
    await database.synchronize([_song(1, 0), _song(2, 0)]);
    final stored = await database.getSongs();
    final presetSong = stored.first;
    final segment = SongSpatialSegment(
      startMs: 0,
      endMs: 30000,
      eightDEnabled: true,
      liveSpaceEnabled: false,
      playbackSpeed: 1.2,
    );
    final preset = SongSpatialPreset(
      eightDEnabled: false,
      liveSpaceEnabled: true,
      outputProfile: OutputProfile.auto,
      carSeatPosition: CarSeatPosition.center,
      spatialPattern: SpatialPattern.orbit,
      orbitSpeedSeconds: 7,
      orbitRadius: 1.0,
      spatialDepth: 1.0,
      panWidth: 0.85,
      warmth: 0.0,
      liveSpacePreset: LiveSpaceRoomPreset.slowedReverb,
      liveSpaceTone: LiveSpaceTonePreset.balanced,
      liveSpaceWidth: 0.0,
      liveSpaceDepth: 0.0,
      liveSpaceSpeed: 0.9,
      liveSpacePreservePitch: false,
      segments: [segment],
    );
    await repository.setSongSpatialPreset(presetSong.id, preset);

    final controller = MusicController(repository: repository);
    await controller.initialize();
    controller.player.restorePlayerState(
      PlayerState(
        currentSongId: presetSong.id,
        positionMs: 5000,
        queueSongIds: [presetSong.id],
        queueIndex: 0,
        shuffleMode: ShuffleMode.off,
        selectedMoods: const {},
        isEightDEnabled: false,
      ),
    );
    await controller.player.applySpatialSettingsForCurrentSong();
    // Active timeline segment has eightD=true and speed=1.2.
    expect(controller.player.isEightDEnabled, isTrue);
    expect(controller.player.playbackSpeed, closeTo(1.2, 0.001));

    // Cycle to RepeatMode.once, then simulate PlayerManager auto-resetting it to off.
    expect(await controller.cycleRepeatMode(), RepeatMode.once);
    controller.player.setRepeatMode(RepeatMode.off);
    expect(controller.repeatMode, RepeatMode.off);
    expect(controller.settings.repeatMode, RepeatMode.off);

    // Changing only leastPlayedMaxGap must NOT clobber active segment or resurrect RepeatMode.once.
    await controller.updateSettings(
      controller.settings.copyWith(leastPlayedMaxGap: 11),
    );
    expect(controller.settings.leastPlayedMaxGap, 11);
    expect(controller.player.isEightDEnabled, isTrue);
    expect(controller.player.playbackSpeed, closeTo(1.2, 0.001));
    expect(controller.repeatMode, RepeatMode.off);

    controller.dispose();
    await database.close();
  });

  test(
      'updateSettings serializes rapid writes and keeps RAM unmutated on save failure',
      () async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = _ControlledSaveRepository(database, MediaScanner());
    final controller = MusicController(repository: repository);
    await controller.initialize();

    final firstSaveStarted = Completer<void>();
    final releaseFirstSave = Completer<void>();
    repository.onSaveSettings = (settings) async {
      if (settings.leastPlayedMaxGap == 9 && !firstSaveStarted.isCompleted) {
        firstSaveStarted.complete();
        await releaseFirstSave.future;
      }
    };

    final first = controller.updateSettings(
      controller.settings.copyWith(leastPlayedMaxGap: 9),
    );
    await firstSaveStarted.future;
    final second = controller.updateSettings(
      controller.settings.copyWith(leastPlayedMaxGap: 14),
    );
    releaseFirstSave.complete();
    await Future.wait([first, second]);

    expect(repository.persistedGaps, [9, 14]);
    expect(controller.settings.leastPlayedMaxGap, 14);
    expect((await repository.loadSettings()).leastPlayedMaxGap, 14);

    // On DB error, memory state must remain at 14.
    repository.onSaveSettings = (_) async {
      throw StateError('disk full');
    };
    await expectLater(
      controller.updateSettings(
        controller.settings.copyWith(leastPlayedMaxGap: 3),
      ),
      throwsStateError,
    );
    expect(controller.settings.leastPlayedMaxGap, 14);
    expect(controller.leastPlayedRules.maxGap, 14);
    expect(controller.player.leastPlayedMaxGapValue, 14);

    controller.dispose();
    await database.close();
  });

  test('Song.fromMap fast-paths empty JSON tags and tag_offsets cleanly', () {
    final emptySong = Song.fromMap({
      'id': 1,
      'title': 'Plain',
      'artist': 'Artist',
      'album': 'Album',
      'duration': 60000,
      'path': '/music/1.mp3',
      'play_count': 3,
      'mood_tags': '[]',
      'tag_offsets': '{}',
      'added_date': 0,
    });
    expect(emptySong.moodTags, isEmpty);
    expect(emptySong.tagOffsets, isEmpty);

    final taggedSong = Song.fromMap({
      'id': 2,
      'title': 'Tagged',
      'artist': 'Artist',
      'album': 'Album',
      'duration': 60000,
      'path': '/music/2.mp3',
      'play_count': 5,
      'mood_tags': '["Chill","Night"]',
      'tag_offsets': '{"Chill":-2}',
      'added_date': 0,
    });
    expect(taggedSong.moodTags, ['Chill', 'Night']);
    expect(taggedSong.tagOffsets, {'Chill': -2});
  });

  test('PulseAudioHandler deduplicates identical playbackState and mediaItem',
      () async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = SongRepository(database, MediaScanner());
    await database.synchronize([_song(1, 0), _song(2, 0)]);
    final stored = await database.getSongs();
    final controller = MusicController(repository: repository);
    await controller.initialize();

    final handler = PulseAudioHandler(controller.player);
    var stateEvents = 0;
    var mediaEvents = 0;
    final stateSub = handler.playbackState.listen((_) => stateEvents++);
    final mediaSub = handler.mediaItem.listen((_) => mediaEvents++);
    await Future<void>.delayed(Duration.zero);
    stateEvents = 0;
    mediaEvents = 0;

    // Restoring state triggers onQueueChanged + onSongChanged for the same song/state.
    controller.player.restorePlayerState(
      PlayerState(
        currentSongId: stored.first.id,
        positionMs: 0,
        queueSongIds: [stored.first.id, stored.last.id],
        queueIndex: 0,
        shuffleMode: ShuffleMode.off,
        selectedMoods: const {},
        isEightDEnabled: false,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(stateEvents, lessThanOrEqualTo(1));
    expect(mediaEvents, 1);
    expect(handler.mediaItem.valueOrNull?.title, stored.first.title);
    expect(handler.mediaItem.valueOrNull?.artist, stored.first.artist);
    expect(handler.mediaItem.valueOrNull?.artUri, isNull);
    expect(handler.mediaItem.valueOrNull?.album, isNull);

    await stateSub.cancel();
    await mediaSub.cancel();
    controller.dispose();
    await database.close();
  });

  test('library search matches title, artist, and tags without album',
      () async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = SongRepository(database, MediaScanner());
    await database.synchronize([
      const Song(
        id: 1,
        title: 'Biển Đêm',
        artist: 'Nam Artist',
        album: 'SecretAlbumOnlyToken',
        durationMs: 60000,
        path: '/music/1.mp3',
        playCount: 0,
        moodTags: ['Chill'],
        addedDate: 0,
      ),
    ]);
    final controller = MusicController(repository: repository);
    await controller.initialize();

    controller.setSearchInput('SecretAlbumOnlyToken');
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(controller.visibleSongs, isEmpty);

    controller.setSearchInput('bien dem');
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(controller.visibleSongs.map((song) => song.title), ['Biển Đêm']);

    controller.dispose();
    await database.close();
  });
}
