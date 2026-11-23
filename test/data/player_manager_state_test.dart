import 'dart:io';
import 'dart:math';

import 'package:eight_d_pulse_player/data/media_scanner.dart';
import 'package:eight_d_pulse_player/data/player_manager.dart';
import 'package:eight_d_pulse_player/data/pulse_audio_handler.dart';
import 'package:eight_d_pulse_player/data/song_database.dart';
import 'package:eight_d_pulse_player/data/song_repository.dart';
import 'package:eight_d_pulse_player/data/spatial_audio_engine.dart';
import 'package:eight_d_pulse_player/domain/listen_accumulator.dart';
import 'package:eight_d_pulse_player/domain/app_settings.dart';
import 'package:eight_d_pulse_player/domain/player_state.dart';
import 'package:eight_d_pulse_player/domain/repeat_mode.dart';
import 'package:eight_d_pulse_player/domain/shuffle_mode.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:eight_d_pulse_player/domain/song_spatial_preset.dart';
import 'package:eight_d_pulse_player/domain/spatial_audio.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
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
      moodTags: const ['Chill'],
      addedDate: 0,
    );

Future<void> _waitForPlayCount(PlayerManager manager, int expected) async {
  final deadline = DateTime.now().add(const Duration(seconds: 6));
  while (manager.currentSong?.playCount != expected) {
    if (DateTime.now().isAfter(deadline)) {
      fail('playCount did not reach $expected before the timeout.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

class _FailingLoadSoLoud implements SoLoud {
  _FailingLoadSoLoud({this.loadError});

  final Object? loadError;

  @override
  Future<void> init({
    Duration timeout = const Duration(seconds: 10),
    PlaybackDevice? device,
    bool automaticCleanup = false,
    int sampleRate = 44100,
    int bufferSize = 2048,
    Channels channels = Channels.stereo,
  }) async {}

  @override
  void set3dListenerParameters(
    double posX,
    double posY,
    double posZ,
    double atX,
    double atY,
    double atZ,
    double upX,
    double upY,
    double upZ,
    double velocityX,
    double velocityY,
    double velocityZ,
  ) {}

  @override
  Future<AudioSource> loadFile(
    String path, {
    LoadMode mode = LoadMode.memory,
  }) async {
    throw loadError ?? StateError('Test stops before loading audio.');
  }

  @override
  void deinit() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LastChoiceRandom implements Random {
  @override
  bool nextBool() => true;

  @override
  double nextDouble() => 0.99;

  @override
  int nextInt(int max) => max - 1;
}

class _TestSongRepository extends SongRepository {
  _TestSongRepository(SongDatabase database) : super(database, MediaScanner());

  int deleteCalls = 0;
  int playCountAttempts = 0;
  int playCountFailuresRemaining = 0;
  int playCountSuccesses = 0;

  @override
  Future<bool> hasAudioPermission() async => true;

  @override
  Future<void> deleteSong(Song song) async {
    deleteCalls++;
    await super.deleteSong(song);
  }

  @override
  Future<int?> incrementPlayCount(Song song) async {
    playCountAttempts++;
    if (playCountFailuresRemaining > 0) {
      playCountFailuresRemaining--;
      throw StateError('Transient play-count write failure.');
    }
    playCountSuccesses++;
    return super.incrementPlayCount(song);
  }
}

class _ClockSoLoud implements SoLoud {
  bool _initialized = false;
  bool _validHandle = false;
  bool _paused = true;
  Duration _position = Duration.zero;
  double _relativePlaySpeed = 1.0;
  double _volume = 1.0;
  Stopwatch? _clock;
  int initCount = 0;
  bool failNextLoadAfterDeinit = false;
  bool failNextPlayAfterDeinit = false;

  Duration get _currentPosition =>
      _position + (_paused ? Duration.zero : _clock?.elapsed ?? Duration.zero);

  @override
  Future<void> init({
    Duration timeout = const Duration(seconds: 10),
    PlaybackDevice? device,
    bool automaticCleanup = false,
    int sampleRate = 44100,
    int bufferSize = 2048,
    Channels channels = Channels.stereo,
  }) async {
    initCount++;
    _initialized = true;
  }

  @override
  void set3dListenerParameters(
    double posX,
    double posY,
    double posZ,
    double atX,
    double atY,
    double atZ,
    double upX,
    double upY,
    double upZ,
    double velocityX,
    double velocityY,
    double velocityZ,
  ) {}

  @override
  Future<AudioSource> loadFile(
    String path, {
    LoadMode mode = LoadMode.memory,
  }) async {
    if (failNextLoadAfterDeinit) {
      failNextLoadAfterDeinit = false;
      _initialized = false;
      throw const SoLoudBackendNotInitedException();
    }
    if (!_initialized) throw const SoLoudBackendNotInitedException();
    // ignore: invalid_use_of_internal_member
    return AudioSource(const SoundHash(1));
  }

  @override
  Future<SoundHandle> play3d(
    AudioSource sound,
    double posX,
    double posY,
    double posZ, {
    double velX = 0,
    double velY = 0,
    double velZ = 0,
    double volume = 1,
    bool paused = false,
    bool looping = false,
    Duration loopingStartAt = Duration.zero,
  }) async {
    if (failNextPlayAfterDeinit) {
      failNextPlayAfterDeinit = false;
      _initialized = false;
      throw const SoLoudBackendNotInitedException();
    }
    if (!_initialized) throw const SoLoudBackendNotInitedException();
    _validHandle = true;
    _position = Duration.zero;
    _volume = volume;
    _paused = paused;
    _clock = Stopwatch()..start();
    // ignore: invalid_use_of_internal_member
    return const SoundHandle(1);
  }

  @override
  void setPause(SoundHandle handle, bool pause) {
    if (_paused == pause) return;
    _position = _currentPosition;
    _paused = pause;
    _clock = Stopwatch()..start();
  }

  @override
  void set3dSourceAttenuation(
    SoundHandle handle,
    int attenuationModel,
    double attenuationRolloffFactor,
  ) {}

  @override
  void set3dSourceMinMaxDistance(
    SoundHandle handle,
    double minDistance,
    double maxDistance,
  ) {}

  @override
  void set3dSourceDopplerFactor(SoundHandle handle, double dopplerFactor) {}

  @override
  void set3dSourcePosition(
    SoundHandle handle,
    double posX,
    double posY,
    double posZ,
  ) {}

  @override
  double getVolume(SoundHandle handle) => _volume;

  @override
  void setVolume(SoundHandle handle, double volume) {
    _volume = volume;
  }

  @override
  void setLooping(SoundHandle handle, bool enable) {}

  @override
  void setPanAbsolute(
    SoundHandle handle,
    double panLeft,
    double panRight,
  ) {}

  @override
  double getRelativePlaySpeed(SoundHandle handle) => _relativePlaySpeed;

  @override
  void setRelativePlaySpeed(SoundHandle handle, double speed) {
    _relativePlaySpeed = speed;
  }

  @override
  Duration getPosition(SoundHandle handle) => _currentPosition;

  @override
  bool getIsValidVoiceHandle(SoundHandle handle) => _validHandle;

  @override
  void seek(SoundHandle handle, Duration position) {
    _position = position;
    _clock = Stopwatch()..start();
  }

  @override
  Future<void> stop(SoundHandle handle) async {
    _position = _currentPosition;
    _validHandle = false;
    _paused = true;
  }

  @override
  Future<void> disposeSource(AudioSource source) async {}

  @override
  void deinit() {
    _initialized = false;
    _validHandle = false;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #isInitialized) return _initialized;
    return super.noSuchMethod(invocation);
  }
}

class _TransitionClockSoLoud extends _ClockSoLoud {
  int _nextHandleId = 0;
  final Set<int> _validHandles = {};
  final Map<int, double> _volumes = {};
  int loadCount = 0;

  @override
  Future<AudioSource> loadFile(
    String path, {
    LoadMode mode = LoadMode.memory,
  }) async {
    loadCount++;
    return super.loadFile(path, mode: mode);
  }

  @override
  Future<SoundHandle> play3d(
    AudioSource sound,
    double posX,
    double posY,
    double posZ, {
    double velX = 0,
    double velY = 0,
    double velZ = 0,
    double volume = 1,
    bool paused = false,
    bool looping = false,
    Duration loopingStartAt = Duration.zero,
  }) async {
    await super.play3d(
      sound,
      posX,
      posY,
      posZ,
      velX: velX,
      velY: velY,
      velZ: velZ,
      volume: volume,
      paused: paused,
      looping: looping,
      loopingStartAt: loopingStartAt,
    );
    // ignore: invalid_use_of_internal_member
    final handle = SoundHandle(++_nextHandleId);
    _validHandles.add(handle.id);
    _volumes[handle.id] = volume;
    return handle;
  }

  @override
  bool getIsValidVoiceHandle(SoundHandle handle) =>
      _validHandles.contains(handle.id);

  @override
  bool getPause(SoundHandle handle) => _paused;

  @override
  double getVolume(SoundHandle handle) => _volumes[handle.id] ?? 1.0;

  @override
  void setVolume(SoundHandle handle, double volume) {
    _volumes[handle.id] = volume;
  }

  @override
  Future<void> stop(SoundHandle handle) async {
    _validHandles.remove(handle.id);
    _volumes.remove(handle.id);
    if (_validHandles.isEmpty) await super.stop(handle);
  }

  @override
  void deinit() {
    _validHandles.clear();
    _volumes.clear();
    super.deinit();
  }
}

class _NoFiltersSpatialAudioEngine extends SpatialAudioEngine {
  _NoFiltersSpatialAudioEngine(super.soloud);
  double? lastPitchShift;
  double? lastPitchWet;
  int pitchShiftActivationCount = 0;
  final List<bool> attachedPitchShiftPlans = [];
  final Map<String, bool> globalActiveFilters = {
    'biquad': false,
    'equalizer': false,
    'echo': false,
    'freeverb': false,
  };

  @override
  ({
    ({
      bool Function() isActive,
      void Function() activate,
      void Function() deactivate,
    }) biquad,
    ({
      bool Function() isActive,
      void Function() activate,
      void Function() deactivate,
    }) equalizer,
    ({
      bool Function() isActive,
      void Function() activate,
      void Function() deactivate,
    }) echo,
    ({
      bool Function() isActive,
      void Function() activate,
      void Function() deactivate,
    }) freeverb,
  }) globalFilterControls() => (
        biquad: (
          isActive: () => globalActiveFilters['biquad']!,
          activate: () => globalActiveFilters['biquad'] = true,
          deactivate: () => globalActiveFilters['biquad'] = false,
        ),
        equalizer: (
          isActive: () => globalActiveFilters['equalizer']!,
          activate: () => globalActiveFilters['equalizer'] = true,
          deactivate: () => globalActiveFilters['equalizer'] = false,
        ),
        echo: (
          isActive: () => globalActiveFilters['echo']!,
          activate: () => globalActiveFilters['echo'] = true,
          deactivate: () => globalActiveFilters['echo'] = false,
        ),
        freeverb: (
          isActive: () => globalActiveFilters['freeverb']!,
          activate: () => globalActiveFilters['freeverb'] = true,
          deactivate: () => globalActiveFilters['freeverb'] = false,
        ),
      );

  @override
  void initializeActivatedGlobalFilter(String kind) {}

  @override
  void attachSpatialFilters(
    AudioSource source, {
    required SpatialFilterPlan plan,
    bool syncGlobal = true,
  }) {
    attachedPitchShiftPlans.add(plan.pitchShift);
    if (syncGlobal) {
      syncGlobalSpatialFilters(plan);
    }
  }

  @override
  void resetVoice(
    SoundHandle handle, {
    AudioSource? source,
    required double volume,
  }) {}

  @override
  void applyEightDVoice(
    SoundHandle handle, {
    AudioSource? source,
    required double phase,
    double depth = 0.0,
    double volume = 1.0,
    bool force = false,
    bool updateVolume = true,
    bool updateFilters = true,
  }) {}

  @override
  void applyLiveSpaceVoice(
    SoundHandle handle, {
    AudioSource? source,
    double volume = 1.0,
    bool force = false,
    bool updateVolume = true,
    bool updateFilters = true,
  }) {}

  @override
  bool pitchShiftFilterActive(AudioSource source) => true;

  @override
  void setPitchShiftFilterActive(
    AudioSource source, {
    required bool active,
  }) {
    if (active) pitchShiftActivationCount++;
  }

  @override
  void setPitchShiftForVoice(
    AudioSource source,
    SoundHandle handle, {
    required double shift,
    required double wet,
  }) {
    lastPitchShift = shift;
    lastPitchWet = wet;
  }
}

void main() {
  test('uses a one-minute idle release delay after an in-app pause', () {
    expect(audioIdleReleaseDelay, const Duration(minutes: 1));
  });

  test('releases the audio engine after the configured idle delay', () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
      idleReleaseDelay: const Duration(milliseconds: 25),
    );
    final song = _song(1);
    await manager.setCatalog([song]);
    await manager.playSong(song);
    await manager.pause();

    expect(engine._initialized, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(engine._initialized, isFalse);

    await manager.dispose();
    await database.close();
  });

  test('ignores media-session play while dormant and wakes on UI playback',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    final song = _song(1);
    final nextSong = _song(2);
    await manager.setCatalog([song, nextSong]);
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 1,
        positionMs: 12000,
        queueSongIds: [1, 2],
        shuffleMode: ShuffleMode.off,
        selectedMoods: {},
        isEightDEnabled: false,
      ),
    );
    var previousPlayingCallbackCalled = false;
    manager.onPlayingChanged = (playing) {
      if (playing) previousPlayingCallbackCalled = true;
    };
    var externalCommandCount = 0;
    final handler = PulseAudioHandler(
      manager,
      dormantAfter: const Duration(milliseconds: 25),
      onExternalCommand: () => externalCommandCount++,
    );

    await handler.play();
    expect(manager.isPlaying, isFalse);
    expect(externalCommandCount, 1);
    expect(
        handler.playbackState.value.processingState, AudioProcessingState.idle);

    await manager.play();
    expect(manager.isPlaying, isTrue);
    expect(previousPlayingCallbackCalled, isTrue);
    expect(handler.playbackState.value.playing, isTrue);

    await manager.pause();
    final pausedPosition = manager.position;
    final pausedQueue = manager.queue.map((entry) => entry.id).toList();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(
        handler.playbackState.value.processingState, AudioProcessingState.idle);
    await handler.play();
    expect(manager.isPlaying, isFalse);
    expect(manager.position, pausedPosition);
    expect(manager.queue.map((entry) => entry.id), pausedQueue);

    final dormantSong = manager.currentSong;
    await handler.skipToNext();
    expect(manager.currentSong, same(dormantSong));
    expect(manager.isPlaying, isFalse);
    await handler.skipToPrevious();
    expect(manager.currentSong, same(dormantSong));
    expect(manager.isPlaying, isFalse);
    await handler.skipToQueueItem(1);
    expect(manager.currentSong, same(dormantSong));
    expect(manager.isPlaying, isFalse);
    expect(externalCommandCount, 5);

    await handler.onTaskRemoved();
    await manager.dispose();
    await database.close();
  });

  test('counts play time across pause and audio resource release', () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    await manager.setCatalog([_song(1)]);

    await manager.playSong(_song(1));
    await Future<void>.delayed(const Duration(seconds: 1));
    await manager.pause();
    manager.setUiActive(false);
    manager.setUiActive(true);
    await manager.play();
    await Future<void>.delayed(const Duration(milliseconds: 2600));
    await _waitForPlayCount(manager, _song(1).playCount + 1);

    await manager.dispose();
    await database.close();
  });

  test('counts resumed playback restored below the three-second threshold',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    final song = _song(1);
    await manager.setCatalog([song]);
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 1,
        positionMs: 1500,
        queueSongIds: [1],
        shuffleMode: ShuffleMode.off,
        selectedMoods: {},
        isEightDEnabled: false,
      ),
    );

    await manager.play();
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    await _waitForPlayCount(manager, song.playCount + 1);

    await manager.dispose();
    await database.close();
  });

  test('resumes an uncounted play from a saved position and avoids recounting',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = _TestSongRepository(database);
    final song = _song(1);
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      repository,
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    await manager.setCatalog([song]);
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 1,
        positionMs: 80000,
        queueSongIds: [1],
        shuffleMode: ShuffleMode.off,
        selectedMoods: {},
        isEightDEnabled: false,
        playCountAccumulatedMs: 1000,
      ),
    );

    await manager.play();
    await _waitForPlayCount(manager, song.playCount + 1);
    expect(repository.playCountAttempts, 1);
    expect(manager.playerState.playCountCounted, isTrue);
    await repository.savePlayerState(manager.playerState);
    await manager.dispose();

    final resumedEngine = _ClockSoLoud();
    final resumedManager = PlayerManager(
      repository,
      engine: resumedEngine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(resumedEngine),
    );
    await resumedManager
        .setCatalog([song.copyWith(playCount: song.playCount + 1)]);
    resumedManager.restorePlayerState(await repository.loadPlayerState());
    await resumedManager.play();
    await Future<void>.delayed(const Duration(milliseconds: 3200));

    expect(repository.playCountAttempts, 1);
    expect(resumedManager.playerState.playCountCounted, isTrue);
    await resumedManager.dispose();
    await database.close();
  });

  test('retries a failed play-count write on subsequent playback ticks',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = _TestSongRepository(database)
      ..playCountFailuresRemaining = 1;
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      repository,
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    var playCountErrors = 0;
    manager.onPlayCountError = (song, error) => playCountErrors++;
    final song = _song(1);
    await manager.setCatalog([song]);
    await manager.playSong(song);

    await _waitForPlayCount(manager, song.playCount + 1);

    expect(repository.playCountAttempts, greaterThanOrEqualTo(2));
    expect(repository.playCountSuccesses, 1);
    expect(playCountErrors, 1);
    expect(manager.playerState.playCountCounted, isTrue);
    await manager.dispose();
    await database.close();
  });

  test('reinitializes a released audio engine when skipping to the next song',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final songs = [_song(1), _song(2)];
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    await manager.setCatalog(songs);
    await manager.playSong(songs.first);
    await manager.pauseAndReleaseAudio();

    expect(engine._initialized, isFalse);
    engine
      ..failNextLoadAfterDeinit = true
      ..failNextPlayAfterDeinit = true;
    await manager.next();

    expect(engine._initialized, isTrue);
    expect(engine.initCount, 4);
    expect(manager.currentSong?.id, songs.last.id);
    expect(manager.isPlaying, isTrue);

    await Future<void>.delayed(const Duration(milliseconds: 3200));
    await _waitForPlayCount(manager, songs.last.playCount + 1);

    await manager.dispose();
    await database.close();
  });

  test(
      'keeps position polling responsive in the UI and relaxes when backgrounded',
      () {
    expect(soloudBufferSize, 4096);
    expect(
      positionPollingIntervalFor(uiActive: true, crossfadeEnabled: false),
      const Duration(milliseconds: 200),
    );
    expect(
      positionPollingIntervalFor(
        uiActive: false,
        crossfadeEnabled: true,
        approachingCrossfade: true,
      ),
      const Duration(milliseconds: 200),
    );
    expect(
      positionPollingIntervalFor(
        uiActive: false,
        crossfadeEnabled: true,
        approachingCrossfade: false,
      ),
      const Duration(seconds: 1),
    );
    expect(
      positionPollingIntervalFor(
        uiActive: false,
        crossfadeEnabled: false,
        fastBackgroundPolling: true,
      ),
      const Duration(milliseconds: 500),
    );
    expect(
      positionPollingIntervalFor(uiActive: false, crossfadeEnabled: false),
      const Duration(seconds: 1),
    );
    expect(
      spatialRotationIntervalFor(uiActive: true),
      const Duration(milliseconds: 50),
    );
    expect(
      spatialRotationIntervalFor(uiActive: false),
      const Duration(milliseconds: 80),
    );
  });

  test('flushes pending listen time to the previous song when selecting a song',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final songA = _song(1);
    final songB = _song(2);
    final accumulator = ListenAccumulator()
      ..addElapsed(const Duration(seconds: 2))
      ..addElapsed(const Duration(seconds: 2))
      ..addElapsed(const Duration(seconds: 2))
      ..addElapsed(const Duration(seconds: 2))
      ..addElapsed(const Duration(seconds: 2))
      ..addElapsed(const Duration(seconds: 2));
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: _FailingLoadSoLoud(),
      listenAccumulator: accumulator,
    );
    await manager.setCatalog([songA, songB]);
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 1,
        positionMs: 0,
        queueSongIds: [1, 2],
        shuffleMode: ShuffleMode.off,
        selectedMoods: {},
        isEightDEnabled: false,
        pendingListenMs: 12000,
      ),
    );
    final listenedSongs = <Song>[];
    final listenedDurations = <Duration>[];
    manager.onListenTimeChanged = (song, duration) async {
      listenedSongs.add(song);
      listenedDurations.add(duration);
    };

    final playFuture = manager.playSong(songB);

    expect(manager.currentSong?.id, songB.id);
    expect(listenedSongs, [songA]);
    expect(listenedDurations, [const Duration(seconds: 12)]);
    await expectLater(playFuture, throwsA(isA<StateError>()));

    await manager.dispose();
    await database.close();
  });

  test('pre-playback settings and state restoration do not require SoLoud',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final manager = PlayerManager(SongRepository(database, MediaScanner()));

    await manager.setSpatialSettings(
      rotationSeconds: 7,
      radius: 1,
      liveSpaceSpeed: 0.5,
      liveSpacePreservePitch: true,
      liveSpaceTone: LiveSpaceTonePreset.acoustic,
    );
    await manager.setSpatialMode(
      eightDEnabled: false,
      liveSpaceEnabled: true,
    );
    await manager.setVolume(0.5);
    manager.setRepeatMode(RepeatMode.forever);
    await manager.setCatalog([_song(1)]);
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 1,
        positionMs: 12000,
        queueSongIds: [1],
        shuffleMode: ShuffleMode.off,
        selectedMoods: {},
        isEightDEnabled: false,
        isLiveSpaceEnabled: true,
      ),
    );

    expect(manager.currentSong?.id, 1);
    expect(manager.position, const Duration(seconds: 12));
    expect(manager.isLiveSpaceEnabled, isTrue);
    expect(manager.playbackSpeed, 0.5);
    expect(manager.activeSpatialFilterPlan.pitchShift, isTrue);
    expect(manager.liveSpaceTone, LiveSpaceTonePreset.acoustic);
    expect(manager.volume, 0.5);
    expect(manager.repeatMode, RepeatMode.forever);
    await manager.setSpatialSettings(
      rotationSeconds: 7,
      radius: 1,
      liveSpacePreservePitch: false,
    );
    expect(manager.activeSpatialFilterPlan.pitchShift, isFalse);

    await manager.dispose();
    await database.close();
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
    expect(manager.activeSpatialFilterPlan.biquad, isFalse);
    expect(manager.activeSpatialFilterPlan.equalizer, isFalse);
    expect(manager.activeSpatialFilterPlan.freeverb, isFalse);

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

  test('pausing in the UI keeps the audio session active until idle release',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final manager = PlayerManager(SongRepository(database, MediaScanner()));
    await manager.setCatalog([_song(1)]);
    final sessionChanges = <bool>[];
    manager.onAudioSessionActiveChanged = (active) async {
      sessionChanges.add(active);
    };

    await manager.pause();

    expect(sessionChanges, isEmpty);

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

  test('turning shuffle off restores the active playlist queue', () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    final catalog = [_song(1), _song(2), _song(3), _song(4)];
    final playlist = [catalog[1], catalog[2]];
    await manager.setCatalog(catalog);

    await manager.playFrom(playlist, playlist.first);
    await manager.setShuffleMode(ShuffleMode.uniform);
    await manager.setShuffleMode(ShuffleMode.off);

    expect(manager.queue.map((song) => song.id), [2, 3]);
    expect(manager.currentSong?.id, 2);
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
    expect(manager.activeSpatialFilterPlan.biquad, isFalse);
    expect(manager.activeSpatialFilterPlan.equalizer, isFalse);
    expect(manager.activeSpatialFilterPlan.echo, isFalse);
    expect(manager.activeSpatialFilterPlan.freeverb, isFalse);

    await manager.dispose();
    await database.close();
  });

  for (final mode in [
    ShuffleMode.leastPlayed,
    ShuffleMode.leastPlayedMood,
  ]) {
    test(
        'restores the latest duplicate and reselects an eligible next song '
        'in $mode', () async {
      sqfliteFfiInit();
      final database = SongDatabase(
        factory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      final manager = PlayerManager(SongRepository(database, MediaScanner()));
      final current = _song(1).copyWith(playCount: 10);
      final staleSuccessor = _song(2).copyWith(playCount: 100);
      final history = _song(3).copyWith(
        playCount: 100,
        moodTags: const ['Workout'],
      );
      final eligible = _song(4).copyWith(playCount: 10);
      await manager.setCatalog([current, staleSuccessor, history, eligible]);
      manager.restorePlayerState(
        PlayerState(
          currentSongId: current.id,
          positionMs: 12000,
          queueSongIds: const [1, 2, 3, 1, 4],
          shuffleMode: mode,
          selectedMoods:
              mode == ShuffleMode.leastPlayedMood ? const {'Chill'} : const {},
          isEightDEnabled: false,
        ),
      );

      expect(manager.queueIndex, 3);

      await expectLater(manager.next(), throwsA(isA<ArgumentError>()));

      expect(manager.currentSong?.id, eligible.id);
      expect(manager.currentSong?.id, isNot(staleSuccessor.id));
      await manager.dispose();
      await database.close();
    });
  }

  test('playNext preserves the current duplicate queue entry', () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final manager = PlayerManager(SongRepository(database, MediaScanner()));
    await manager.setCatalog([_song(1), _song(2)]);
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 1,
        positionMs: 12000,
        queueSongIds: [1, 2, 1],
        shuffleMode: ShuffleMode.leastPlayed,
        selectedMoods: {},
        isEightDEnabled: false,
      ),
    );

    await manager.playNext(_song(1));

    expect(manager.queueIndex, 2);
    expect(manager.queue.map((song) => song.id), [1, 2, 1, 1, 2]);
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

  test('turns least-played mood shuffle off when its tags are removed',
      () async {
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
        shuffleMode: ShuffleMode.leastPlayedMood,
        selectedMoods: {'Chill'},
        isEightDEnabled: false,
      ),
    );

    expect(await manager.reconcileMoodTags({}), isTrue);
    expect(manager.shuffleMode, ShuffleMode.off);
    expect(manager.playerState.selectedMoods, isEmpty);
    await manager.dispose();
    await database.close();
  });

  test('least-played mood pauses and reports when no song meets both filters',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final manager = PlayerManager(SongRepository(database, MediaScanner()));
    final current = _song(7).copyWith(
      playCount: 7,
      moodTags: const ['Workout'],
    );
    final other = _song(1).copyWith(
      playCount: 1,
      moodTags: const ['Workout'],
    );
    await manager.setCatalog([other, current]);
    var noticeCount = 0;
    manager.onNoLeastPlayedCandidate = () => noticeCount++;
    manager.restorePlayerState(
      PlayerState(
        currentSongId: current.id,
        positionMs: 0,
        queueSongIds: [current.id],
        shuffleMode: ShuffleMode.leastPlayedMood,
        selectedMoods: const {'Chill'},
        isEightDEnabled: false,
      ),
    );

    await manager.next();

    expect(manager.isPlaying, isFalse);
    expect(noticeCount, 1);
    expect(manager.currentSong?.id, current.id);
    await manager.dispose();
    await database.close();
  });

  test('refreshes only the queued least-played candidate after tag changes',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final manager = PlayerManager(SongRepository(database, MediaScanner()));
    final history = _song(4).copyWith(moodTags: const ['Workout']);
    final current = _song(1);
    final candidate = _song(2);
    final replacement = _song(3).copyWith(moodTags: const ['Workout']);
    await manager.setCatalog([history, current, candidate, replacement]);
    manager.restorePlayerState(
      PlayerState(
        currentSongId: current.id,
        positionMs: 12000,
        queueSongIds: [history.id, current.id, candidate.id],
        shuffleMode: ShuffleMode.leastPlayedMood,
        selectedMoods: const {'Chill'},
        isEightDEnabled: false,
      ),
    );
    expect(manager.queue.map((song) => song.id),
        [history.id, current.id, candidate.id]);

    manager.updateSongs([
      candidate.copyWith(moodTags: const ['Workout']),
      replacement.copyWith(moodTags: const ['Chill']),
    ]);

    expect(manager.queue.map((song) => song.id),
        [history.id, current.id, replacement.id]);
    expect(manager.currentSong?.id, current.id);
    expect(manager.position, const Duration(seconds: 12));
    await manager.dispose();
    await database.close();
  });

  test(
      'keeps an eligible least-played successor during restore and catalog updates',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      random: _LastChoiceRandom(),
    );
    final current = _song(1).copyWith(playCount: 10);
    final savedCandidate = _song(2).copyWith(playCount: 10);
    final otherCandidate = _song(3).copyWith(playCount: 10);
    final catalog = [current, savedCandidate, otherCandidate];
    await manager.setCatalog(catalog);
    manager.restorePlayerState(
      PlayerState(
        currentSongId: current.id,
        positionMs: 12000,
        queueSongIds: [current.id, savedCandidate.id],
        shuffleMode: ShuffleMode.leastPlayed,
        selectedMoods: const {},
        isEightDEnabled: false,
      ),
    );
    expect(manager.queue[manager.queueIndex + 1].id, savedCandidate.id);

    await manager.setCatalog(catalog);
    expect(manager.queue[manager.queueIndex + 1].id, savedCandidate.id);

    final updatedCandidate = savedCandidate.copyWith(title: 'Updated');
    manager.updateSongs([updatedCandidate]);
    expect(manager.queue[manager.queueIndex + 1].id, savedCandidate.id);
    expect(manager.queue[manager.queueIndex + 1].title, 'Updated');

    await manager.dispose();
    await database.close();
  });

  test('keeps a catalog song when SoLoud load fails but its file exists',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final directory = await Directory.systemTemp.createTemp('namsapp-audio-');
    final file = File.fromUri(directory.uri.resolve('existing.mp3'));
    await file.writeAsBytes([1, 2, 3]);
    final song = Song(
      id: 1,
      title: 'Song 1',
      artist: 'Artist',
      album: 'Album',
      durationMs: 90000,
      path: file.path,
      playCount: 1,
      moodTags: const ['Chill'],
      addedDate: 0,
    );
    final nextSong = _song(2);
    await database.synchronize([song, nextSong]);
    final repository = _TestSongRepository(database);
    final engine = _FailingLoadSoLoud(
      loadError: const SoLoudFileNotFoundException(),
    );
    final manager = PlayerManager(
      repository,
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    await manager.setCatalog([song, nextSong]);

    await manager.playFrom([song, nextSong], song);

    expect(manager.isPlaying, isFalse);
    expect(manager.currentSong?.id, song.id);
    expect(manager.queue.map((entry) => entry.id), [song.id, nextSong.id]);
    expect(repository.deleteCalls, 0);
    expect((await database.getSongs()).map((entry) => entry.id),
        contains(song.id));

    await manager.dispose();
    await database.close();
    await directory.delete(recursive: true);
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

  test('applies a song preset and restores global spatial settings on next',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    final preset = SongSpatialPreset.fromSettings(
      const AppSettings(
        orbitSpeedSeconds: 30,
        orbitRadius: 0.6,
        outputProfile: OutputProfile.headphones,
      ),
      eightDEnabled: false,
      liveSpaceEnabled: false,
    );
    final firstSong = _song(1).copyWith(spatialPreset: preset);
    final nextSong = _song(2);
    manager.setDefaultSpatialSettings(
      const AppSettings(
        outputProfile: OutputProfile.car,
        orbitRadius: 1.4,
        orbitSpeedSeconds: 14,
      ),
    );
    await manager.setCatalog([firstSong, nextSong]);

    await manager.playFrom([firstSong, nextSong], firstSong);
    expect(manager.isEightDEnabled, isFalse);
    expect(manager.isLiveSpaceEnabled, isFalse);
    expect(manager.activeSpatialSettings.orbitSpeedSeconds, 30);
    expect(manager.activeSpatialSettings.orbitRadius, 0.6);
    expect(
      manager.activeSpatialSettings.outputProfile,
      OutputProfile.headphones,
    );

    await manager.next();

    expect(manager.currentSong?.id, nextSong.id);
    expect(manager.isEightDEnabled, isFalse);
    expect(manager.isLiveSpaceEnabled, isFalse);
    expect(manager.activeSpatialSettings.orbitSpeedSeconds, 14);
    expect(
      manager.activeSpatialSettings.outputProfile,
      OutputProfile.car,
    );
    expect(manager.activeSpatialSettings.orbitRadius, 1.4);

    await manager.dispose();
    await database.close();
  });

  test('applies segment pitch and speed on seek and resets for the next song',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final spatialEngine = _NoFiltersSpatialAudioEngine(engine);
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: spatialEngine,
    );
    final preset = SongSpatialPreset.fromSettings(
      const AppSettings(),
      eightDEnabled: false,
      liveSpaceEnabled: false,
    ).copyWith(
      segments: [
        SongSpatialSegment(
          startMs: 0,
          endMs: 20000,
          eightDEnabled: true,
          pitchSemitones: 2,
          playbackSpeed: 0.8,
        ),
        SongSpatialSegment(
          startMs: 20000,
          liveSpaceEnabled: true,
          pitchSemitones: -3,
          playbackSpeed: 1.2,
          liveSpacePreservePitch: true,
        ),
      ],
    );
    final firstSong = _song(1).copyWith(spatialPreset: preset);
    final nextSong = _song(2);
    manager.setDefaultSpatialSettings(const AppSettings());
    await manager.setCatalog([firstSong, nextSong]);

    await manager.playFrom([firstSong, nextSong], firstSong);
    expect(manager.pitchSemitones, 2);
    expect(manager.playbackSpeed, 0.8);
    expect(manager.activeSpatialFilterPlan.pitchShift, isTrue);
    expect(spatialEngine.lastPitchWet, 1.0);
    expect(spatialEngine.lastPitchShift, closeTo(1.122462, 0.00001));
    expect(manager.isEightDEnabled, isTrue);

    await manager.seek(const Duration(seconds: 25));
    expect(manager.pitchSemitones, -3);
    expect(manager.playbackSpeed, 1.2);
    expect(manager.activeSpatialFilterPlan.pitchShift, isTrue);
    expect(
      spatialEngine.lastPitchShift,
      closeTo((1 / 1.2) * pow(2, -3 / 12), 0.00001),
    );
    expect(manager.isLiveSpaceEnabled, isTrue);

    await manager.seek(const Duration(seconds: 10));
    expect(manager.pitchSemitones, 2);
    expect(manager.playbackSpeed, 0.8);
    expect(manager.isEightDEnabled, isTrue);

    await manager.next();
    expect(manager.currentSong?.id, nextSong.id);
    expect(manager.pitchSemitones, 0);
    expect(manager.playbackSpeed, 1);
    expect(manager.isEightDEnabled, isFalse);
    expect(manager.isLiveSpaceEnabled, isFalse);

    await manager.dispose();
    await database.close();
  });

  test('replaces a playing voice when pitch shift is first required', () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _TransitionClockSoLoud();
    final spatialEngine = _NoFiltersSpatialAudioEngine(engine);
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: spatialEngine,
    );
    final song = _song(1);
    manager.setDefaultSpatialSettings(const AppSettings());
    await manager.setCatalog([song]);
    await manager.playFrom([song], song);

    expect(engine.loadCount, 1);
    expect(manager.activeSpatialFilterPlan.pitchShift, isFalse);

    await manager.applySegmentSettings(
      SongSpatialSegment(startMs: 0, pitchSemitones: 2),
    );

    expect(engine.loadCount, 2);
    expect(spatialEngine.attachedPitchShiftPlans, [false, true]);
    expect(spatialEngine.pitchShiftActivationCount, 0);
    expect(manager.activeSpatialFilterPlan.pitchShift, isTrue);

    await manager.dispose();
    await database.close();
  });

  test(
    'turning 8D and Live Space on and off updates global filters in place without reloading or silencing voice',
    () async {
      final database = SongDatabase(
        factory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      await database.synchronize([
        const Song(
          id: 0,
          title: 'Nam Spatial Track',
          artist: 'Artist',
          album: 'Album',
          durationMs: 240000,
          path: '/tmp/nam_spatial_track.mp3',
          playCount: 0,
          moodTags: [],
          addedDate: 1,
        ),
      ]);
      final storedSong = (await database.getSongs()).single;
      final engine = _StrictSoLoud();
      final spatialEngine = _StrictNoFiltersSpatialAudioEngine(engine);
      final manager = PlayerManager(
        SongRepository(database, MediaScanner()),
        engine: engine,
        spatialAudioEngine: spatialEngine,
      );

      await manager.setCatalog([storedSong]);
      await manager.playSong(storedSong, playlist: [storedSong]);
      expect(manager.isPlaying, isTrue);
      expect(engine.loadCount, 1);
      expect(engine.activeHandles.length, 1);
      final initialHandle = engine.activeHandles.single;
      expect(engine.isAudible(initialHandle), isTrue);

      await manager.setEightDEnabled(true);
      expect(engine.loadCount, 1);
      expect(engine.aliasedLoadCount, 0);
      expect(engine.activeHandles.length, 1);
      expect(engine.activeHandles.single.id, initialHandle.id);
      expect(engine.isAudible(initialHandle), isTrue);
      expect(spatialEngine.globalActiveFilters['biquad'], isTrue);
      expect(spatialEngine.globalActiveFilters['freeverb'], isTrue);

      await manager.setEightDEnabled(false);
      expect(engine.loadCount, 1);
      expect(engine.aliasedLoadCount, 0);
      expect(engine.liveHashes.length, 1);
      expect(engine.activeHandles.length, 1);
      final afterEightDOff = engine.activeHandles.single;
      expect(afterEightDOff.id, initialHandle.id);
      expect(engine.getIsValidVoiceHandle(afterEightDOff), isTrue);
      expect(engine.isAudible(afterEightDOff), isTrue);
      expect(engine.getPause(afterEightDOff), isFalse);
      expect(engine.getVolume(afterEightDOff), closeTo(manager.volume, 1e-6));
      expect(spatialEngine.globalActiveFilters['biquad'], isFalse);
      expect(spatialEngine.globalActiveFilters['freeverb'], isFalse);

      await manager.setLiveSpaceEnabled(true);
      expect(engine.loadCount, 1);
      expect(engine.aliasedLoadCount, 0);
      expect(engine.activeHandles.length, 1);
      expect(engine.activeHandles.single.id, initialHandle.id);
      expect(engine.isAudible(initialHandle), isTrue);
      expect(spatialEngine.globalActiveFilters['biquad'], isTrue);
      expect(spatialEngine.globalActiveFilters['freeverb'], isTrue);

      await manager.setLiveSpaceEnabled(false);
      expect(engine.loadCount, 1);
      expect(engine.aliasedLoadCount, 0);
      expect(engine.liveHashes.length, 1);
      expect(engine.activeHandles.length, 1);
      final afterSpaceOff = engine.activeHandles.single;
      expect(afterSpaceOff.id, initialHandle.id);
      expect(engine.getIsValidVoiceHandle(afterSpaceOff), isTrue);
      expect(engine.isAudible(afterSpaceOff), isTrue);
      expect(engine.getPause(afterSpaceOff), isFalse);
      expect(engine.getVolume(afterSpaceOff), closeTo(manager.volume, 1e-6));
      expect(spatialEngine.globalActiveFilters['biquad'], isFalse);
      expect(spatialEngine.globalActiveFilters['freeverb'], isFalse);

      await manager.dispose();
      await database.close();
    },
  );

  test(
    'round-trip and rapid concurrent spatial mode toggles preserve playing voice and final OFF state',
    () async {
      final database = SongDatabase(
        factory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      await database.synchronize([
        const Song(
          id: 0,
          title: 'Round Trip Track',
          artist: 'Artist',
          album: 'Album',
          durationMs: 240000,
          path: '/tmp/nam_round_trip.mp3',
          playCount: 0,
          moodTags: [],
          addedDate: 1,
        ),
      ]);
      final storedSong = (await database.getSongs()).single;
      final engine = _StrictSoLoud();
      final spatialEngine = _StrictNoFiltersSpatialAudioEngine(engine);
      final manager = PlayerManager(
        SongRepository(database, MediaScanner()),
        engine: engine,
        spatialAudioEngine: spatialEngine,
      );

      await manager.setCatalog([storedSong]);
      await manager.playSong(storedSong, playlist: [storedSong]);

      await manager.setEightDEnabled(true);
      await manager.setLiveSpaceEnabled(true);
      await manager.setLiveSpaceEnabled(false);
      await manager.setLiveSpaceEnabled(true);
      await manager.setLiveSpaceEnabled(false);

      expect(manager.isEightDEnabled, isFalse);
      expect(manager.isLiveSpaceEnabled, isFalse);
      expect(engine.loadCount, 1);
      expect(engine.aliasedLoadCount, 0);
      expect(engine.liveHashes.length, 1);
      expect(engine.activeHandles.length, 1);
      expect(engine.isAudible(engine.activeHandles.single), isTrue);

      await Future.wait([
        manager.setEightDEnabled(true),
        manager.setLiveSpaceEnabled(true),
        manager.setLiveSpaceEnabled(false),
      ]);

      expect(manager.isEightDEnabled, isFalse);
      expect(manager.isLiveSpaceEnabled, isFalse);
      expect(engine.loadCount, 1);
      expect(engine.aliasedLoadCount, 0);
      expect(engine.liveHashes.length, 1);
      expect(engine.activeHandles.length, 1);
      final finalHandle = engine.activeHandles.single;
      expect(engine.getIsValidVoiceHandle(finalHandle), isTrue);
      expect(engine.isAudible(finalHandle), isTrue);
      expect(engine.getPause(finalHandle), isFalse);
      expect(engine.getVolume(finalHandle), closeTo(manager.volume, 1e-6));
      expect(spatialEngine.globalActiveFilters['biquad'], isFalse);
      expect(spatialEngine.globalActiveFilters['equalizer'], isFalse);
      expect(spatialEngine.globalActiveFilters['echo'], isFalse);
      expect(spatialEngine.globalActiveFilters['freeverb'], isFalse);
      expect(
        spatialEngine
            .plansBySourceHash[
                engine.sourceForHandle(finalHandle)!.soundHash.hash]!
            .pitchShift,
        isFalse,
      );

      await manager.dispose();
      await database.close();
    },
  );

  test(
    'pitch-shift voice replacement disposes old source first and keeps replacement voice audible',
    () async {
      final database = SongDatabase(
        factory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      await database.synchronize([
        const Song(
          id: 0,
          title: 'Pitch Replace Track',
          artist: 'Artist',
          album: 'Album',
          durationMs: 240000,
          path: '/tmp/nam_pitch_replace.mp3',
          playCount: 0,
          moodTags: [],
          addedDate: 1,
        ),
      ]);
      final storedSong = (await database.getSongs()).single;
      final engine = _StrictSoLoud();
      final spatialEngine = _StrictNoFiltersSpatialAudioEngine(engine);
      final manager = PlayerManager(
        SongRepository(database, MediaScanner()),
        engine: engine,
        spatialAudioEngine: spatialEngine,
      );

      await manager.setCatalog([storedSong]);
      await manager.playSong(storedSong, playlist: [storedSong]);
      final initialHandle = engine.activeHandles.single;
      expect(engine.loadCount, 1);
      expect(engine.isAudible(initialHandle), isTrue);

      await manager.applySegmentSettings(
        SongSpatialSegment(startMs: 0, pitchSemitones: 3),
      );
      expect(engine.loadCount, 2);
      expect(engine.aliasedLoadCount, 0);
      expect(engine.liveHashes.length, 1);
      expect(engine.activeHandles.length, 1);
      final replacementHandle = engine.activeHandles.single;
      expect(replacementHandle.id, isNot(initialHandle.id));
      expect(engine.getIsValidVoiceHandle(replacementHandle), isTrue);
      expect(engine.isAudible(replacementHandle), isTrue);
      expect(engine.getPause(replacementHandle), isFalse);
      expect(
        engine.getVolume(replacementHandle),
        closeTo(manager.volume, 1e-6),
      );
      final load2Index = engine.lifecycleLog.indexOf('load:2');
      final dispose1Index = engine.lifecycleLog.indexOf('dispose:1');
      expect(dispose1Index, lessThan(load2Index));

      await manager.dispose();
      await database.close();
    },
  );

  test(
    'SpatialAudioEngine.resetVoice avoids INAUDIBLE trap at zero volume and keeps pan centered after 3D update',
    () async {
      final engine = _StrictSoLoud();
      final spatial = _FilterTrackableSpatialAudioEngine(engine);
      await engine.init();
      final source = await engine.loadFile('/tmp/reset_voice_test.mp3');
      final handle = await engine.play3d(source, 0.0, 0.0, 1.0, volume: 0.8);

      spatial.resetVoice(handle, source: source, volume: 0.0);
      expect(engine.isAudible(handle), isTrue);
      expect(engine.getVolume(handle), closeTo(0.0, 1e-6));
      expect(engine.panForHandle(handle), (left: 1.0, right: 1.0));

      spatial.resetVoice(handle, source: source, volume: 0.8);
      expect(engine.isAudible(handle), isTrue);
      expect(engine.getVolume(handle), closeTo(0.8, 1e-6));
      expect(engine.posForHandle(handle), (x: 0.0, y: 0.0, z: 1.0));
      expect(engine.panForHandle(handle), (left: 1.0, right: 1.0));

      await engine.stop(handle);
      await engine.disposeSource(source);
      engine.deinit();
    },
  );

  test(
    'SpatialAudioEngine.attachSpatialFilters uses global bus for spatial filters and protects per-source pitchShift',
    () {
      final engine = _TransitionClockSoLoud();
      final spatial = _FilterTrackableSpatialAudioEngine(engine);
      // ignore: invalid_use_of_internal_member
      final source = AudioSource(const SoundHash(42));
      expect(source.handles, isEmpty);

      spatial.attachSpatialFilters(
        source,
        plan: const SpatialFilterPlan(
          biquad: true,
          equalizer: false,
          echo: false,
          freeverb: true,
          pitchShift: false,
        ),
      );
      expect(spatial.flagsFor(source)['biquad'], isFalse);
      expect(spatial.flagsFor(source)['freeverb'], isFalse);
      expect(spatial.activeGlobalFilters['biquad'], isTrue);
      expect(spatial.activeGlobalFilters['freeverb'], isTrue);

      spatial.attachSpatialFilters(
        source,
        plan: const SpatialFilterPlan(
          biquad: false,
          equalizer: false,
          echo: false,
          freeverb: false,
          pitchShift: false,
        ),
      );
      expect(spatial.activeGlobalFilters['biquad'], isFalse);
      expect(spatial.activeGlobalFilters['freeverb'], isFalse);
      expect(
        spatial.globalFilterLog.indexOf('deactivate:freeverb'),
        lessThan(spatial.globalFilterLog.indexOf('deactivate:biquad')),
      );

      spatial.attachSpatialFilters(
        source,
        plan: const SpatialFilterPlan(
          biquad: true,
          equalizer: false,
          echo: false,
          freeverb: true,
          pitchShift: true,
        ),
      );
      expect(spatial.pitchShiftFilterActive(source), isTrue);
      expect(
        () => spatial.attachSpatialFilters(
          source,
          plan: const SpatialFilterPlan(
            biquad: false,
            equalizer: false,
            echo: false,
            freeverb: false,
            pitchShift: false,
          ),
        ),
        throwsStateError,
      );
      expect(
        () => spatial.setPitchShiftFilterActive(source, active: false),
        throwsStateError,
      );
    },
  );

  test('seek after restore and audio release still counts play after 3 seconds',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    final song = _song(1);
    await manager.setCatalog([song]);
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 1,
        positionMs: 10000,
        queueSongIds: [1],
        shuffleMode: ShuffleMode.off,
        selectedMoods: {},
        isEightDEnabled: false,
        playCountCounted: false,
      ),
    );

    // V1: User drags seekbar before tapping Play on restored state
    await manager.seek(const Duration(seconds: 30));
    expect(manager.isPlaying, isFalse);
    await manager.play();
    await Future<void>.delayed(const Duration(milliseconds: 3300));
    await _waitForPlayCount(manager, song.playCount + 1);

    await manager.dispose();
    await database.close();
  });

  test(
      'backward seek does not trigger phantom play count before 3 real seconds',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    final song = _song(1);
    await manager.setCatalog([song]);
    await manager.playSong(song);
    await manager.seek(const Duration(seconds: 50));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await manager.seek(const Duration(seconds: 10));
    manager.flushListenTime();
    await Future<void>.delayed(const Duration(milliseconds: 300));

    expect(manager.currentSong?.playCount, song.playCount);
    expect(manager.playerState.playCountCounted, isFalse);

    await manager.dispose();
    await database.close();
  });

  test(
      'caps leastPlayed history at 50, restores queueIndex, and removes by index',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    final songs = [
      for (var i = 1; i <= 5; i++) _song(i).copyWith(playCount: 1)
    ];
    await manager.setCatalog(songs);

    // S1: Restore exact queueIndex when duplicate IDs exist
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 1,
        positionMs: 0,
        queueSongIds: [1, 2, 1, 3],
        queueIndex: 0,
        shuffleMode: ShuffleMode.leastPlayed,
        selectedMoods: {},
        isEightDEnabled: false,
      ),
    );
    expect(manager.queueIndex, 0);

    // S1: Removing a duplicate copy of currentSong at another index must NOT stop playback
    await manager.playSong(songs.first);
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 1,
        positionMs: 0,
        queueSongIds: [1, 2, 1, 3],
        queueIndex: 2,
        shuffleMode: ShuffleMode.leastPlayed,
        selectedMoods: {},
        isEightDEnabled: false,
      ),
    );
    await manager.removeFromQueue(0);
    expect(manager.currentSong?.id, 1);
    expect(manager.queueIndex, 1);
    expect(manager.queue.map((s) => s.id), [2, 1, 3]);

    // S1: History cap at maxLeastPlayedHistory (50)
    final longHistory = [for (var i = 0; i < 65; i++) (i % 5) + 1];
    manager.restorePlayerState(
      PlayerState(
        currentSongId: longHistory.last,
        positionMs: 0,
        queueSongIds: longHistory,
        queueIndex: longHistory.length - 1,
        shuffleMode: ShuffleMode.leastPlayed,
        selectedMoods: const {},
        isEightDEnabled: false,
      ),
    );
    expect(
      manager.queueIndex,
      lessThanOrEqualTo(PlayerManager.maxLeastPlayedHistory),
    );

    await manager.dispose();
    await database.close();
  });

  test('reorderQueue matches Flutter onReorderItem adjusted indices', () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final manager = PlayerManager(SongRepository(database, MediaScanner()));
    await manager.setCatalog([_song(1), _song(2), _song(3)]);
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 1,
        positionMs: 0,
        queueSongIds: [1, 2, 3],
        queueIndex: 0,
        shuffleMode: ShuffleMode.off,
        selectedMoods: {},
        isEightDEnabled: false,
      ),
    );

    // Drag index 0 down by 1 -> [2, 1, 3]
    await manager.reorderQueue(0, 1);
    expect(manager.queue.map((s) => s.id), [2, 1, 3]);
    expect(manager.queueIndex, 1);

    // Drag index 1 to the very end (index 2) -> [2, 3, 1]
    await manager.reorderQueue(1, 2);
    expect(manager.queue.map((s) => s.id), [2, 3, 1]);
    expect(manager.queueIndex, 2);

    // Drag index 2 back to top (index 0) -> [1, 2, 3]
    await manager.reorderQueue(2, 0);
    expect(manager.queue.map((s) => s.id), [1, 2, 3]);
    expect(manager.queueIndex, 0);

    await manager.dispose();
    await database.close();
  });

  test('mood shuffle never loops an off-mood current song into the next cycle',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    final offMood = _song(1).copyWith(moodTags: const ['Workout']);
    final chillOne = _song(2).copyWith(moodTags: const ['Chill']);
    await manager.setCatalog([offMood, chillOne]);
    manager.restorePlayerState(
      PlayerState(
        currentSongId: offMood.id,
        positionMs: 0,
        queueSongIds: [offMood.id],
        queueIndex: 0,
        shuffleMode: ShuffleMode.mood,
        selectedMoods: const {'Chill'},
        isEightDEnabled: false,
      ),
    );

    await manager.next();
    expect(manager.queue.map((s) => s.id), [chillOne.id]);
    expect(manager.currentSong?.id, chillOne.id);

    await manager.dispose();
    await database.close();
  });

  test('fires onLeastPlayedImbalance instead of picking blocked songs',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    final loneLow = _song(1).copyWith(playCount: 0);
    final blockedA = _song(2).copyWith(playCount: 10);
    final blockedB = _song(3).copyWith(playCount: 11);
    await manager.setCatalog([loneLow, blockedA, blockedB]);
    Song? reportedSong;
    int? reportedBlocked;
    int? reportedThreshold;
    bool? reportedAutoAdvance;
    manager.onLeastPlayedImbalance = (
      song,
      moods,
      blockedCount,
      threshold, {
      required bool autoAdvanceOnRescue,
    }) {
      reportedSong = song;
      reportedBlocked = blockedCount;
      reportedThreshold = threshold;
      reportedAutoAdvance = autoAdvanceOnRescue;
    };

    await manager.setShuffleMode(ShuffleMode.leastPlayed);
    await manager.playSong(loneLow);
    expect(reportedSong?.id, loneLow.id);
    expect(reportedBlocked, 2);
    expect(reportedThreshold, 4);
    expect(reportedAutoAdvance, isFalse);
    expect(manager.queue.map((s) => s.id), [loneLow.id]);

    reportedSong = null;
    reportedAutoAdvance = null;
    await manager.next();
    expect(manager.isPlaying, isFalse);
    expect(reportedSong?.id, loneLow.id);
    expect(reportedAutoAdvance, isTrue);
    expect(manager.currentSong?.id, loneLow.id);

    await manager.dispose();
    await database.close();
  });

  test('uniform shuffle persists and restores cycleSongIds scope', () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    final playlistSongs = [_song(1), _song(2)];
    final extraLibrarySong = _song(3);
    await manager.setCatalog([...playlistSongs, extraLibrarySong]);
    await manager.setShuffleMode(ShuffleMode.uniform);
    await manager.playFrom(playlistSongs, playlistSongs.first);
    final savedState = manager.playerState;
    expect(savedState.cycleSongIds, [1, 2]);

    final restored = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    await restored.setCatalog([...playlistSongs, extraLibrarySong]);
    restored.restorePlayerState(savedState);
    expect(restored.playerState.cycleSongIds, [1, 2]);
    // Advance past end of current cycle -> next cycle must still stay within [1, 2]
    await restored.next();
    await restored.next();
    expect(restored.queue.map((s) => s.id).toSet(), {1, 2});

    await manager.dispose();
    await restored.dispose();
    await database.close();
  });

  test('PulseAudioHandler windows large queues to protect Binder IPC limits',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    final songs = [for (var i = 1; i <= 150; i++) _song(i)];
    await manager.setCatalog(songs);
    final handler = PulseAudioHandler(manager);
    await manager.playFrom(songs, songs[80]);

    expect(
      handler.queue.value.length,
      PulseAudioHandler.maxMediaSessionQueueItems,
    );
    final currentWindowIndex = handler.playbackState.value.queueIndex!;
    expect(handler.queue.value[currentWindowIndex].id, songs[80].id.toString());

    await handler.skipToQueueItem(currentWindowIndex + 1);
    expect(manager.currentSong?.id, songs[81].id);

    await handler.onTaskRemoved();
    await manager.dispose();
    await database.close();
  });

  test(
      'playNext preserves auto least-played candidate across previous and reorder',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    final songs = [
      _song(1).copyWith(playCount: 1),
      _song(2).copyWith(playCount: 1),
      _song(3).copyWith(playCount: 1),
    ];
    await manager.setCatalog(songs);
    manager.restorePlayerState(
      const PlayerState(
        currentSongId: 2,
        positionMs: 0,
        queueSongIds: [1, 2, 3],
        queueIndex: 1,
        shuffleMode: ShuffleMode.leastPlayed,
        selectedMoods: {},
        isEightDEnabled: false,
      ),
    );

    // Insert manual playNext(1) -> queue becomes [1, 2*, 1(manual), 3(auto)]
    await manager.playNext(songs[0]);
    expect(manager.queue.map((s) => s.id), [1, 2, 1, 3]);

    // Step back to index 0 -> auto candidate 3 is still at index 3; block 3 -> should reroll 3 without touching manual 1
    await manager.previous();
    expect(manager.queueIndex, 0);
    manager.updateSongs([songs[2].copyWith(playCount: 20)]);
    expect(manager.queue[2].id, 1);
    expect(manager.queue[3].id, isNot(3));

    await manager.dispose();
    await database.close();
  });

  test('double background audio release while paused preserves play count',
      () async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final engine = _ClockSoLoud();
    final manager = PlayerManager(
      SongRepository(database, MediaScanner()),
      engine: engine,
      spatialAudioEngine: _NoFiltersSpatialAudioEngine(engine),
    );
    final song = _song(1);
    await manager.setCatalog([song]);

    await manager.playSong(song);
    await Future<void>.delayed(const Duration(seconds: 1));
    await manager.pause();

    // First background release
    manager.setUiActive(false);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // User wakes screen briefly without hitting Play, then locks again (second release)
    manager.setUiActive(true);
    manager.setUiActive(false);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    manager.setUiActive(true);

    await manager.play();
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    await _waitForPlayCount(manager, song.playCount + 1);

    await manager.dispose();
    await database.close();
  });
}

class _FilterTrackableSpatialAudioEngine extends SpatialAudioEngine {
  _FilterTrackableSpatialAudioEngine(super.soloud);

  final Map<int, Map<String, bool>> activeBySourceHash = {};
  final Map<String, bool> activeGlobalFilters = {
    'biquad': false,
    'equalizer': false,
    'echo': false,
    'freeverb': false,
  };
  final List<String> globalFilterLog = [];

  @override
  ({
    ({
      bool Function() isActive,
      void Function() activate,
      void Function() deactivate,
    }) biquad,
    ({
      bool Function() isActive,
      void Function() activate,
      void Function() deactivate,
    }) equalizer,
    ({
      bool Function() isActive,
      void Function() activate,
      void Function() deactivate,
    }) echo,
    ({
      bool Function() isActive,
      void Function() activate,
      void Function() deactivate,
    }) freeverb,
  }) globalFilterControls() => (
        biquad: _globalControl('biquad'),
        equalizer: _globalControl('equalizer'),
        echo: _globalControl('echo'),
        freeverb: _globalControl('freeverb'),
      );

  ({
    bool Function() isActive,
    void Function() activate,
    void Function() deactivate,
  }) _globalControl(String key) => (
        isActive: () => activeGlobalFilters[key]!,
        activate: () {
          activeGlobalFilters[key] = true;
          globalFilterLog.add('activate:$key');
        },
        deactivate: () {
          activeGlobalFilters[key] = false;
          globalFilterLog.add('deactivate:$key');
        },
      );

  @override
  void initializeActivatedGlobalFilter(String kind) {
    globalFilterLog.add('init:$kind');
  }

  Map<String, bool> flagsFor(AudioSource source) =>
      activeBySourceHash.putIfAbsent(
        source.soundHash.hash,
        () => <String, bool>{
          'biquad': false,
          'equalizer': false,
          'echo': false,
          'freeverb': false,
          'pitchShift': false,
        },
      );

  ({bool Function() isActive, void Function() activate}) _control(
    AudioSource source,
    String key,
  ) =>
      (
        isActive: () => flagsFor(source)[key]!,
        activate: () {
          flagsFor(source)[key] = true;
        },
      );

  @override
  ({
    ({bool Function() isActive, void Function() activate}) biquad,
    ({bool Function() isActive, void Function() activate}) equalizer,
    ({bool Function() isActive, void Function() activate}) echo,
    ({bool Function() isActive, void Function() activate}) freeverb,
    ({bool Function() isActive, void Function() activate}) pitchShift,
  }) sourceFilterControls(AudioSource source) => (
        biquad: _control(source, 'biquad'),
        equalizer: _control(source, 'equalizer'),
        echo: _control(source, 'echo'),
        freeverb: _control(source, 'freeverb'),
        pitchShift: _control(source, 'pitchShift'),
      );
}

class _StrictNoFiltersSpatialAudioEngine extends _NoFiltersSpatialAudioEngine {
  _StrictNoFiltersSpatialAudioEngine(super.soloud);

  final Map<int, SpatialFilterPlan> plansBySourceHash = {};

  @override
  void attachSpatialFilters(
    AudioSource source, {
    required SpatialFilterPlan plan,
    bool syncGlobal = true,
  }) {
    final previous = plansBySourceHash[source.soundHash.hash];
    if (previous != null && previous.pitchShift && !plan.pitchShift) {
      throw StateError(
        'Cannot remove per-source filters from AudioSource ${source.soundHash.hash}.',
      );
    }
    plansBySourceHash[source.soundHash.hash] = plan;
    super.attachSpatialFilters(source, plan: plan, syncGlobal: syncGlobal);
  }
}

class _StrictSoLoud extends _TransitionClockSoLoud {
  int _nextSoundHashId = 1;
  final Map<String, int> _loadedHashByPath = {};
  final Map<int, String> _pathByHash = {};
  final Set<int> _liveHashes = {};
  final Map<int, int> _handleToHash = {};
  final Map<int, AudioSource> _handleToSource = {};
  final Set<int> _activeHandleIds = {};
  final Set<int> _inaudibleHandleIds = {};
  final Map<int, ({double left, double right})> _panByHandle = {};
  final Map<int, ({double x, double y, double z})> _posByHandle = {};
  final Map<int, SoundHandle> _handleObjects = {};
  final List<String> lifecycleLog = [];
  int aliasedLoadCount = 0;

  List<SoundHandle> get activeHandles =>
      _activeHandleIds.map((id) => _handleObjects[id]!).toList();

  Set<int> get liveHashes => Set<int>.unmodifiable(_liveHashes);

  AudioSource? sourceForHandle(SoundHandle handle) =>
      _handleToSource[handle.id];

  bool isAudible(SoundHandle handle) =>
      getIsValidVoiceHandle(handle) && !_inaudibleHandleIds.contains(handle.id);

  ({double left, double right})? panForHandle(SoundHandle handle) =>
      _panByHandle[handle.id];

  ({double x, double y, double z})? posForHandle(SoundHandle handle) =>
      _posByHandle[handle.id];

  @override
  Future<AudioSource> loadFile(
    String completeFileName, {
    LoadMode mode = LoadMode.memory,
  }) async {
    await super.loadFile(
      completeFileName,
      mode: mode,
    );
    final existingHash = _loadedHashByPath[completeFileName];
    if (existingHash != null) {
      aliasedLoadCount += 1;
      lifecycleLog.add('load_alias:$existingHash');
      // ignore: invalid_use_of_internal_member
      return AudioSource(SoundHash(existingHash));
    }
    final id = _nextSoundHashId++;
    _loadedHashByPath[completeFileName] = id;
    _pathByHash[id] = completeFileName;
    _liveHashes.add(id);
    lifecycleLog.add('load:$id');
    // ignore: invalid_use_of_internal_member
    return AudioSource(SoundHash(id));
  }

  @override
  Future<SoundHandle> play3d(
    AudioSource source,
    double posX,
    double posY,
    double posZ, {
    double velX = 0.0,
    double velY = 0.0,
    double velZ = 0.0,
    double volume = 1.0,
    bool paused = false,
    bool looping = false,
    Duration loopingStartAt = Duration.zero,
  }) async {
    if (!_liveHashes.contains(source.soundHash.hash)) {
      throw StateError(
        'Cannot play disposed AudioSource ${source.soundHash.hash}.',
      );
    }
    final handle = await super.play3d(
      source,
      posX,
      posY,
      posZ,
      velX: velX,
      velY: velY,
      velZ: velZ,
      volume: volume,
      paused: paused,
      looping: looping,
      loopingStartAt: loopingStartAt,
    );
    _handleToHash[handle.id] = source.soundHash.hash;
    _handleToSource[handle.id] = source;
    _handleObjects[handle.id] = handle;
    _activeHandleIds.add(handle.id);
    _posByHandle[handle.id] = (x: posX, y: posY, z: posZ);
    _panByHandle[handle.id] = (left: 1.0, right: 1.0);
    if (volume < 0.001) {
      _inaudibleHandleIds.add(handle.id);
    }
    // ignore: invalid_use_of_internal_member
    source.handlesInternal.add(handle);
    lifecycleLog.add('play:${source.soundHash.hash}:${handle.id}');
    return handle;
  }

  @override
  void set3dSourcePosition(
    SoundHandle handle,
    double posX,
    double posY,
    double posZ,
  ) {
    super.set3dSourcePosition(handle, posX, posY, posZ);
    _posByHandle[handle.id] = (x: posX, y: posY, z: posZ);
    // Simulate C++ SoLoud::update3dAudio() overwriting stereo pan and latching
    // INAUDIBLE permanently when mOverallVolume < 0.001.
    _panByHandle[handle.id] = (left: 0.707, right: 0.707);
    if (getVolume(handle) < 0.001) {
      _inaudibleHandleIds.add(handle.id);
    }
  }

  @override
  void setPanAbsolute(
    SoundHandle handle,
    double panLeft,
    double panRight,
  ) {
    super.setPanAbsolute(handle, panLeft, panRight);
    _panByHandle[handle.id] = (left: panLeft, right: panRight);
  }

  @override
  Future<void> stop(SoundHandle handle) async {
    final hashId = _handleToHash[handle.id];
    // ignore: invalid_use_of_internal_member
    _handleToSource[handle.id]?.handlesInternal.remove(handle);
    _activeHandleIds.remove(handle.id);
    _inaudibleHandleIds.remove(handle.id);
    _panByHandle.remove(handle.id);
    _posByHandle.remove(handle.id);
    lifecycleLog.add('stop:$hashId:${handle.id}');
    await super.stop(handle);
  }

  @override
  Future<void> disposeSource(AudioSource source) async {
    final hashId = source.soundHash.hash;
    lifecycleLog.add('dispose:$hashId');
    _liveHashes.remove(hashId);
    final path = _pathByHash.remove(hashId);
    if (path != null && _loadedHashByPath[path] == hashId) {
      _loadedHashByPath.remove(path);
    }
    final doomedIds = _activeHandleIds
        .where((handleId) => _handleToHash[handleId] == hashId)
        .toList();
    for (final handleId in doomedIds) {
      final doomedHandle = _handleObjects[handleId]!;
      // ignore: invalid_use_of_internal_member
      _handleToSource[handleId]?.handlesInternal.remove(doomedHandle);
      _activeHandleIds.remove(handleId);
      _inaudibleHandleIds.remove(handleId);
      _panByHandle.remove(handleId);
      _posByHandle.remove(handleId);
      await super.stop(doomedHandle);
    }
    await super.disposeSource(source);
  }

  @override
  bool getIsValidVoiceHandle(SoundHandle handle) {
    final hashId = _handleToHash[handle.id];
    if (hashId == null || !_liveHashes.contains(hashId)) return false;
    return super.getIsValidVoiceHandle(handle);
  }
}
