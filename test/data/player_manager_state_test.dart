import 'package:eight_d_pulse_player/data/media_scanner.dart';
import 'package:eight_d_pulse_player/data/player_manager.dart';
import 'package:eight_d_pulse_player/data/pulse_audio_handler.dart';
import 'package:eight_d_pulse_player/data/song_database.dart';
import 'package:eight_d_pulse_player/data/song_repository.dart';
import 'package:eight_d_pulse_player/domain/player_state.dart';
import 'package:eight_d_pulse_player/domain/shuffle_mode.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Song _song(int id) => Song(
      id: id,
      title: 'Song $id',
      artist: 'Artist',
      album: 'Album',
      durationMs: 90000,
      path: '/music/$id.mp3',
      playCount: id,
      isFavorite: false,
      moodTags: const ['Chill'],
      addedDate: 0,
    );

void main() {
  test('uses a short idle release delay after an in-app pause', () {
    expect(audioIdleReleaseDelay, const Duration(seconds: 10));
  });

  test('rapid spatial mode changes keep the final mode in headless tests',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final manager = PlayerManager(SongRepository(database, MediaScanner()));

    for (var index = 0; index < 30; index++) {
      await manager.setSpatialMode(
        eightDEnabled: index.isEven,
        liveSpaceEnabled: index.isOdd,
      );
    }
    await manager.setSpatialMode(
      eightDEnabled: false,
      liveSpaceEnabled: false,
    );

    expect(manager.isEightDEnabled, isFalse);
    expect(manager.isLiveSpaceEnabled, isFalse);
    expect(manager.activeSpatialFilterPlan.biquad, isTrue);
    expect(manager.activeSpatialFilterPlan.freeverb, isTrue);

    await manager.dispose();
    await database.close();
  });

  test('pausing while UI is inactive releases audio focus immediately',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final manager = PlayerManager(SongRepository(database, MediaScanner()));
    await manager.setCatalog([_song(1), _song(2), _song(3)]);
    final sessionChanges = <bool>[];
    manager.onAudioSessionActiveChanged = (active) async {
      sessionChanges.add(active);
    };
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 2,
        positionMs: 42000,
        queueSongIds: [1, 2, 3],
        shuffleMode: ShuffleMode.uniform,
        selectedMoods: {},
        isEightDEnabled: false,
        isLiveSpaceEnabled: true,
      ),
    );
    manager.setUiActive(false);

    await manager.pause();

    expect(sessionChanges, [false]);
    expect(manager.currentSong?.id, 2);
    expect(manager.position, const Duration(seconds: 42));
    expect(manager.queue.map((song) => song.id), [1, 2, 3]);
    expect(manager.shuffleMode, ShuffleMode.uniform);
    expect(manager.isLiveSpaceEnabled, isTrue);

    await manager.dispose();
    await database.close();
  });

  test('task removal saves player state before deactivating audio session',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final manager = PlayerManager(SongRepository(database, MediaScanner()));
    await manager.setCatalog([_song(1), _song(2), _song(3)]);
    final events = <String>[];
    manager.onTaskRemovalCleanup = () async {
      events.add('cleanup');
    };
    manager.onPersistPlayerState = () async {
      events.add('persist');
      expect(manager.currentSong?.id, 2);
      expect(manager.position, const Duration(seconds: 42));
      expect(manager.queue.map((song) => song.id), [1, 2, 3]);
    };
    manager.onAudioSessionActiveChanged = (active) async {
      events.add('session:$active');
    };
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 2,
        positionMs: 42000,
        queueSongIds: [1, 2, 3],
        shuffleMode: ShuffleMode.off,
        selectedMoods: {},
        isEightDEnabled: true,
        isLiveSpaceEnabled: false,
      ),
    );

    final handler = PulseAudioHandler(manager);
    await handler.onTaskRemoved();

    expect(events, ['persist', 'cleanup', 'session:false']);
    expect(manager.currentSong?.id, 2);
    expect(manager.position, const Duration(seconds: 42));
    expect(manager.queue.map((song) => song.id), [1, 2, 3]);
    expect(manager.isEightDEnabled, isTrue);
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.idle,
    );

    await manager.dispose();
    await database.close();
  });

  test('changing shuffle mode keeps the current song and position', () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final manager = PlayerManager(SongRepository(database, MediaScanner()));
    final songs = [_song(1), _song(2), _song(3)];
    await manager.setCatalog(songs);
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 2,
        positionMs: 42000,
        queueSongIds: [1, 2, 3],
        shuffleMode: ShuffleMode.off,
        selectedMoods: {},
        isEightDEnabled: false,
      ),
    );

    await manager.setShuffleMode(ShuffleMode.uniform);
    expect(manager.currentSong?.id, 2);
    expect(manager.position, const Duration(seconds: 42));

    await manager.setShuffleMode(ShuffleMode.leastPlayed);
    expect(manager.currentSong?.id, 2);
    expect(manager.position, const Duration(seconds: 42));
    expect(manager.queue.take(2).map((song) => song.id), [1, 2]);

    await manager.dispose();
    await database.close();
  });

  test('restores current song, position, queue, shuffle mode, and spatial mode',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final manager = PlayerManager(SongRepository(database, MediaScanner()));
    final songs = [_song(1), _song(2), _song(3)];
    await manager.setCatalog(songs);

    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 2,
        positionMs: 42000,
        queueSongIds: [1, 2, 3],
        shuffleMode: ShuffleMode.mood,
        selectedMoods: {'Chill'},
        isEightDEnabled: false,
        isLiveSpaceEnabled: true,
      ),
    );

    expect(manager.currentSong?.id, 2);
    expect(manager.position, const Duration(seconds: 42));
    expect(manager.queue.map((song) => song.id), [1, 2, 3]);
    expect(manager.shuffleMode, ShuffleMode.mood);
    expect(manager.isEightDEnabled, isFalse);
    expect(manager.isLiveSpaceEnabled, isTrue);
    expect(manager.activeSpatialFilterPlan.freeverb, isTrue);
    expect(manager.activeSpatialFilterPlan.biquad, isTrue);
    expect(manager.activeSpatialFilterPlan.equalizer, isFalse);
    expect(manager.activeSpatialFilterPlan.echo, isFalse);
    expect(manager.playerState.selectedMoods, {'Chill'});

    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 2,
        positionMs: 42000,
        queueSongIds: [1, 2, 3],
        shuffleMode: ShuffleMode.mood,
        selectedMoods: {'Chill'},
        isEightDEnabled: true,
        isLiveSpaceEnabled: true,
      ),
    );
    expect(manager.isEightDEnabled, isTrue);
    expect(manager.isLiveSpaceEnabled, isFalse);
    expect(manager.activeSpatialFilterPlan.biquad, isTrue);
    expect(manager.activeSpatialFilterPlan.freeverb, isTrue);

    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 2,
        positionMs: 42000,
        queueSongIds: [1, 2, 3],
        shuffleMode: ShuffleMode.mood,
        selectedMoods: {'Chill'},
        isEightDEnabled: false,
        isLiveSpaceEnabled: false,
      ),
    );
    expect(manager.activeSpatialFilterPlan.biquad, isTrue);
    expect(manager.activeSpatialFilterPlan.equalizer, isFalse);
    expect(manager.activeSpatialFilterPlan.echo, isFalse);
    expect(manager.activeSpatialFilterPlan.freeverb, isTrue);

    await manager.dispose();
    await database.close();
  });

  test('turns mood shuffle off when its remaining tags are removed', () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final manager = PlayerManager(SongRepository(database, MediaScanner()));
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: null,
        positionMs: 0,
        queueSongIds: [],
        shuffleMode: ShuffleMode.mood,
        selectedMoods: {'Chill'},
        isEightDEnabled: false,
      ),
    );

    final turnedOff = await manager.reconcileMoodTags({});

    expect(turnedOff, isTrue);
    expect(manager.shuffleMode, ShuffleMode.off);
    expect(manager.playerState.selectedMoods, isEmpty);
    await manager.dispose();
    await database.close();
  });

  test('switching spatial mode preserves the paused player position', () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final manager = PlayerManager(SongRepository(database, MediaScanner()));
    await manager.setCatalog([_song(1)]);
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 1,
        positionMs: 37000,
        queueSongIds: [1],
        shuffleMode: ShuffleMode.off,
        selectedMoods: {},
        isEightDEnabled: false,
        isLiveSpaceEnabled: false,
      ),
    );

    await manager.setSpatialMode(
      eightDEnabled: true,
      liveSpaceEnabled: false,
    );
    expect(manager.position, const Duration(seconds: 37));
    expect(manager.isPlaying, isFalse);
    expect(manager.isEightDEnabled, isTrue);
    expect(manager.isLiveSpaceEnabled, isFalse);

    await manager.setSpatialMode(
      eightDEnabled: false,
      liveSpaceEnabled: true,
    );
    expect(manager.position, const Duration(seconds: 37));
    expect(manager.isPlaying, isFalse);
    expect(manager.isEightDEnabled, isFalse);
    expect(manager.isLiveSpaceEnabled, isTrue);

    await manager.dispose();
    await database.close();
  });
}
