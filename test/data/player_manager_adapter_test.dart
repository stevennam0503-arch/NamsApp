import 'dart:async';
import 'dart:math';

import 'package:eight_d_pulse_player/data/audio_engine_adapter.dart';
import 'package:eight_d_pulse_player/data/media_scanner.dart';
import 'package:eight_d_pulse_player/data/player_manager.dart';
import 'package:eight_d_pulse_player/data/song_database.dart';
import 'package:eight_d_pulse_player/data/song_repository.dart';
import 'package:eight_d_pulse_player/domain/repeat_mode.dart';
import 'package:eight_d_pulse_player/domain/shuffle_mode.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:eight_d_pulse_player/domain/song_spatial_preset.dart';
import 'package:eight_d_pulse_player/domain/spatial_audio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeAudioEngineAdapter implements AudioEngineAdapter {
  @override
  String get engineName => 'fake_media3';

  @override
  final AudioEngineCapabilities capabilities = const AudioEngineCapabilities(
    handlesSpatialRotationNatively: true,
    pushesTrackCompletionEvents: true,
    requiresIdleDeinit: false,
    supportsSeamlessNextPreload: true,
    supportsNativeCrossfade: true,
    supportsAudioOffload: true,
  );

  final StreamController<AudioEngineEvent> _events =
      StreamController<AudioEngineEvent>.broadcast();

  @override
  Stream<AudioEngineEvent> get events => _events.stream;

  bool _initialized = false;
  bool _hasActiveTrack = false;
  bool _crossfading = false;
  bool _paused = true;
  bool looping = false;
  double volume = 1.0;
  Duration _position = Duration.zero;
  AudioTrackSpec? activeTrack;
  AudioTrackSpec? preloadedNextTrack;
  final List<AudioTrackSpec> playedTracks = [];
  final List<AudioSpatialConfig> spatialConfigs = [];
  final List<AudioOffloadPolicy> offloadPolicies = [];
  final List<AudioTrackSpec?> nextTrackUpdates = [];
  final List<Duration> seeks = [];
  final Set<String> missingPaths = {};
  int initializeCalls = 0;
  int pauseCalls = 0;
  int resumeCalls = 0;
  int stopCalls = 0;
  int releaseCalls = 0;
  int disposeCalls = 0;
  int startCrossfadeCalls = 0;
  int cancelCrossfadeCalls = 0;
  bool uiActive = true;

  @override
  bool get isInitialized => _initialized;

  @override
  bool get hasActiveTrack => _hasActiveTrack;

  @override
  bool get isCrossfading => _crossfading;

  @override
  Duration get currentPosition => _position;

  @override
  Duration get activeTrackDuration => activeTrack?.duration ?? Duration.zero;

  set currentPosition(Duration value) => _position = value;

  void emit(AudioEngineEvent event) => _events.add(event);

  @override
  Future<void> initialize() async {
    initializeCalls++;
    _initialized = true;
  }

  @override
  Future<void> playTrack(
    AudioTrackSpec track, {
    Duration initialPosition = Duration.zero,
    bool paused = false,
    bool looping = false,
    double volume = 1.0,
  }) async {
    if (missingPaths.contains(track.path)) {
      throw AudioTrackLoadException(
        'Missing ${track.path}',
        fileMissing: true,
      );
    }
    activeTrack = track;
    playedTracks.add(track);
    _hasActiveTrack = true;
    _paused = paused;
    this.looping = looping;
    this.volume = volume;
    _position = initialPosition;
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    _paused = true;
  }

  @override
  Future<void> resume({bool looping = false}) async {
    resumeCalls++;
    this.looping = looping;
    _paused = false;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    _hasActiveTrack = false;
    _paused = true;
    activeTrack = null;
    preloadedNextTrack = null;
    _crossfading = false;
  }

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    _position = position;
  }

  @override
  Future<void> setVolume(double volume) async {
    this.volume = volume;
  }

  @override
  Future<void> setLooping(bool looping) async {
    this.looping = looping;
  }

  @override
  Future<Duration> getPosition() async => _position;

  @override
  Future<void> applySpatialConfig(
    AudioSpatialConfig config, {
    required bool isPlaying,
  }) async {
    spatialConfigs.add(config);
  }

  @override
  Future<void> setNextTrack(AudioTrackSpec? nextTrack) async {
    preloadedNextTrack = nextTrack;
    nextTrackUpdates.add(nextTrack);
  }

  @override
  Future<void> startCrossfade(
    AudioTrackSpec nextTrack,
    Duration duration,
  ) async {
    startCrossfadeCalls++;
    _crossfading = true;
    preloadedNextTrack = nextTrack;
  }

  @override
  Future<void> cancelCrossfade() async {
    cancelCrossfadeCalls++;
    _crossfading = false;
  }

  @override
  Future<void> setUiActive(bool active) async {
    uiActive = active;
  }

  @override
  Future<void> setOffloadPolicy(AudioOffloadPolicy policy) async {
    offloadPolicies.add(policy);
  }

  @override
  Future<void> releaseResources() async {
    releaseCalls++;
    _hasActiveTrack = false;
    _initialized = false;
    _paused = true;
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
    await _events.close();
  }

  bool get isPaused => _paused;
}

class _FakeStopwatch extends Stopwatch {
  int _micros = 0;
  bool _running = false;

  @override
  bool get isRunning => _running;

  @override
  int get elapsedMicroseconds => _micros;

  @override
  int get elapsedMilliseconds => _micros ~/ 1000;

  @override
  Duration get elapsed => Duration(microseconds: _micros);

  @override
  void start() => _running = true;

  @override
  void stop() => _running = false;

  @override
  void reset() => _micros = 0;

  void advance(Duration delta) {
    if (_running) _micros += delta.inMicroseconds;
  }
}

class _TestRepository extends SongRepository {
  _TestRepository(SongDatabase database) : super(database, MediaScanner());

  @override
  Future<bool> hasAudioPermission() async => true;
}

/// Avoids sqflite_common_ffi real-isolate calls inside synchronous fakeAsync tests.
class _FakeAsyncRepository extends _TestRepository {
  _FakeAsyncRepository(super.database);

  final Map<int, int> counts = {};

  @override
  Future<int> incrementPlayCount(Song song) async {
    final next = (counts[song.id] ?? song.playCount) + 1;
    counts[song.id] = next;
    return next;
  }
}

Song _song(
  int id, {
  int playCount = 0,
  SongSpatialPreset? spatialPreset,
}) =>
    Song(
      id: id,
      title: 'Track $id',
      artist: 'Artist',
      album: 'Album',
      durationMs: 90000,
      path: '/fake/music/$id.mp3',
      playCount: playCount,
      moodTags: const ['Chill'],
      addedDate: 0,
      spatialPreset: spatialPreset,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('delegates play, pause, resume, seek, volume, and next preload cleanly',
      () async {
    final db = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repo = _TestRepository(db);
    await db.synchronize([_song(1), _song(2), _song(3)]);
    final songs = await db.getSongs();
    final adapter = _FakeAudioEngineAdapter();
    final manager = PlayerManager(
      repo,
      audioEngine: adapter,
      random: Random(1),
    );
    await manager.setCatalog(songs);

    expect(manager.audioEngineName, 'fake_media3');

    await manager.playFrom(songs, songs.first);
    expect(adapter.initializeCalls, 1);
    expect(adapter.activeTrack?.songId, songs.first.id);
    expect(adapter.preloadedNextTrack?.songId, songs[1].id);
    expect(manager.isPlaying, isTrue);

    await manager.seek(const Duration(seconds: 25));
    expect(adapter.seeks, [const Duration(seconds: 25)]);
    expect(manager.position, const Duration(seconds: 25));

    await manager.setVolume(0.65);
    expect(adapter.volume, closeTo(0.65, 1e-6));

    await manager.pause();
    expect(adapter.pauseCalls, 1);
    expect(manager.isPlaying, isFalse);
    // Media3 adapter does not require idle deinit on pause.
    expect(adapter.releaseCalls, 0);

    await manager.play();
    expect(adapter.resumeCalls, 1);
    expect(manager.isPlaying, isTrue);

    // RepeatMode.forever clears next-track preload and enables looping.
    manager.setRepeatMode(RepeatMode.forever);
    expect(adapter.looping, isTrue);
    expect(adapter.preloadedNextTrack, isNull);

    await manager.dispose();
    await db.close();
    expect(adapter.disposeCalls, 1);
  });

  test('handles gapless transition, missing file fallback, and offload policy',
      () async {
    final db = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repo = _TestRepository(db);
    final presetWithSegment = SongSpatialPreset(
      eightDEnabled: false,
      liveSpaceEnabled: false,
      outputProfile: OutputProfile.auto,
      carSeatPosition: CarSeatPosition.center,
      spatialPattern: SpatialPattern.orbit,
      orbitSpeedSeconds: 7,
      orbitRadius: 1.0,
      spatialDepth: 1.0,
      panWidth: 0.85,
      warmth: 0.0,
      liveSpacePreset: LiveSpaceRoomPreset.liveHall,
      liveSpaceTone: LiveSpaceTonePreset.balanced,
      liveSpaceWidth: defaultLiveSpaceWidth,
      liveSpaceDepth: defaultLiveSpaceDepth,
      liveSpaceSpeed: 1.0,
      liveSpacePreservePitch: false,
      segments: [
        SongSpatialSegment(
          startMs: 10000,
          endMs: 20000,
          eightDEnabled: true,
          liveSpaceEnabled: false,
        ),
      ],
    );
    await db.synchronize([_song(1), _song(2), _song(3)]);
    var songs = await db.getSongs();
    await repo.setSongSpatialPreset(songs[2].id, presetWithSegment);
    songs = await db.getSongs();

    final adapter = _FakeAudioEngineAdapter();
    adapter.missingPaths.add(songs[0].path);
    final manager = PlayerManager(
      repo,
      audioEngine: adapter,
      random: Random(2),
    );
    await manager.setCatalog(songs);

    // Missing song 1 falls back cleanly to song 2 without throwing.
    await manager.playFrom(songs, songs[0]);
    expect(manager.currentSong?.id, songs[1].id);
    expect(adapter.preloadedNextTrack?.songId, songs[2].id);

    // Foreground keeps offload disabled.
    expect(adapter.offloadPolicies.last.allowOffload, isFalse);
    expect(adapter.offloadPolicies.last.reason, 'uiActive');

    // Background plain playback keeps Hardware Offload permanently locked OFF
    // (PCM stability lock prevents OEM DSP stalls / WakeLock release).
    manager.setUiActive(false);
    expect(adapter.offloadPolicies.last.allowOffload, isFalse);
    expect(adapter.offloadPolicies.last.reason, 'pcmStabilityLock');

    // Enabling 8D keeps offload disabled and pushes spatial config.
    await manager.setEightDEnabled(true);
    expect(adapter.offloadPolicies.last.allowOffload, isFalse);
    expect(adapter.offloadPolicies.last.reason, 'dspActive');
    expect(adapter.spatialConfigs.last.eightDEnabled, isTrue);

    // Disabling 8D in background stays on PCM stability lock (never re-enables Offload).
    await manager.setEightDEnabled(false);
    expect(adapter.offloadPolicies.last.allowOffload, isFalse);
    expect(adapter.offloadPolicies.last.reason, 'pcmStabilityLock');

    // Enabling crossfade notifies native crossfadeEnabled = true and keeps offload off.
    await manager.setCrossfadeDuration(const Duration(seconds: 5));
    expect(adapter.offloadPolicies.last.allowOffload, isFalse);
    expect(adapter.offloadPolicies.last.reason, 'crossfadeEnabled');
    expect(adapter.offloadPolicies.last.crossfadeEnabled, isTrue);
    await manager.setCrossfadeDuration(Duration.zero);
    expect(adapter.offloadPolicies.last.allowOffload, isFalse);
    expect(adapter.offloadPolicies.last.crossfadeEnabled, isFalse);

    // Native gapless transition to song 3 (which has segments) updates state cleanly.
    adapter.emit(
      AudioGaplessTransitionEvent(
        songId: songs[2].id,
        position: Duration.zero,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(manager.currentSong?.id, songs[2].id);
    expect(adapter.offloadPolicies.last.allowOffload, isFalse);
    expect(adapter.offloadPolicies.last.reason, 'hasSegments');

    // Offload telemetry event updates public getters.
    adapter.emit(
      const AudioOffloadStateChangedEvent(
        offloadActive: true,
        reason: 'active_mp3',
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(manager.isAudioOffloadActive, isTrue);
    expect(manager.audioOffloadReason, 'active_mp3');

    await manager.dispose();
    await db.close();
  });

  test('audioBackendKindFromName parses media3 and falls back to soloud', () {
    expect(audioBackendKindFromName('media3'), AudioBackendKind.media3);
    expect(audioBackendKindFromName('MEDIA3'), AudioBackendKind.media3);
    expect(audioBackendKindFromName('soloud'), AudioBackendKind.soloud);
    expect(audioBackendKindFromName(''), AudioBackendKind.soloud);
    expect(audioBackendKindFromName('unknown'), AudioBackendKind.soloud);
  });

  test('refreshes preloaded next track when shuffle mode changes', () async {
    final db = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repo = _TestRepository(db);
    await db.synchronize([_song(1), _song(2), _song(3)]);
    final songs = await db.getSongs();
    final adapter = _FakeAudioEngineAdapter();
    final manager = PlayerManager(
      repo,
      audioEngine: adapter,
      random: Random(7),
    );
    await manager.setCatalog(songs);
    await manager.playFrom(songs, songs[0]);
    expect(adapter.preloadedNextTrack?.songId, songs[1].id);

    await manager.setShuffleMode(ShuffleMode.leastPlayed);
    expect(adapter.preloadedNextTrack, isNotNull);
    expect(adapter.preloadedNextTrack!.songId, isNot(songs[0].id));

    await manager.dispose();
    await db.close();
  });

  test(
      'background one-shot timer eliminates periodic polling after 3s view count',
      () async {
    final db = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repo = _FakeAsyncRepository(db);
    await db.synchronize([_song(1), _song(2)]);
    final songs = await db.getSongs();

    final adapter = _FakeAudioEngineAdapter();
    final playClock = _FakeStopwatch();
    var playCountCalls = 0;
    late PlayerManager manager;

    fakeAsync((async) {
      manager = PlayerManager(
        repo,
        audioEngine: adapter,
        random: Random(3),
        playCountStopwatch: playClock,
      );
      manager.onPlayCountChanged = (_) async => playCountCalls++;
      manager.setCatalog(songs);
      async.flushMicrotasks();

      void advanceBoth(Duration delta) {
        playClock.advance(delta);
        async.elapse(delta);
      }

      manager.playFrom(songs, songs[0]);
      async.flushMicrotasks();

      // Switch to background immediately while playing plain track.
      manager.setUiActive(false);
      async.flushMicrotasks();

      // Only the 3-second view-count one-shot timer is scheduled.
      expect(manager.usesEventDrivenBackground, isTrue);
      expect(manager.hasScheduledPositionTimer, isTrue);

      // Before 3s: view not yet counted.
      advanceBoth(const Duration(seconds: 2));
      expect(playCountCalls, 0);

      // Past 3s (+25ms margin): one-shot fires, counts +1 view, and clears all timers!
      advanceBoth(const Duration(milliseconds: 1100));
      expect(playCountCalls, 1);
      expect(
        manager.hasScheduledPositionTimer,
        isFalse,
        reason: 'No periodic timer should wake CPU after 3s view on plain song',
      );

      // Elapse 3 full minutes in background: zero timers fire!
      advanceBoth(const Duration(minutes: 3));
      expect(manager.hasScheduledPositionTimer, isFalse);

      // Native gapless transition to song 2 re-arms the 3s one-shot for song 2.
      adapter.emit(
        AudioGaplessTransitionEvent(
          songId: songs[1].id,
          position: Duration.zero,
        ),
      );
      async.flushMicrotasks();
      expect(manager.currentSong?.id, songs[1].id);
      expect(manager.hasScheduledPositionTimer, isTrue);

      advanceBoth(const Duration(milliseconds: 3100));
      expect(playCountCalls, 2);
      expect(manager.hasScheduledPositionTimer, isFalse);
    });

    await manager.dispose();
    await db.close();
  });

  test(
      'background one-shot timer triggers NamsIdea segment boundaries accurately',
      () async {
    final db = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repo = _FakeAsyncRepository(db);
    final segmentedPreset = SongSpatialPreset(
      eightDEnabled: false,
      liveSpaceEnabled: false,
      outputProfile: OutputProfile.auto,
      carSeatPosition: CarSeatPosition.center,
      spatialPattern: SpatialPattern.orbit,
      orbitSpeedSeconds: 7,
      orbitRadius: 1.0,
      spatialDepth: 1.0,
      panWidth: 0.85,
      warmth: 0.0,
      liveSpacePreset: LiveSpaceRoomPreset.liveHall,
      liveSpaceTone: LiveSpaceTonePreset.balanced,
      liveSpaceWidth: defaultLiveSpaceWidth,
      liveSpaceDepth: defaultLiveSpaceDepth,
      liveSpaceSpeed: 1.0,
      liveSpacePreservePitch: false,
      segments: [
        SongSpatialSegment(
          startMs: 10000,
          endMs: 20000,
          eightDEnabled: true,
          liveSpaceEnabled: false,
        ),
      ],
    );
    await db.synchronize([_song(1)]);
    var songs = await db.getSongs();
    await repo.setSongSpatialPreset(songs[0].id, segmentedPreset);
    songs = await db.getSongs();

    final adapter = _FakeAudioEngineAdapter();
    final playClock = _FakeStopwatch();
    final manager = PlayerManager(
      repo,
      audioEngine: adapter,
      random: Random(5),
      playCountStopwatch: playClock,
    );
    await manager.setCatalog(songs);

    fakeAsync((async) {
      manager.playFrom(songs, songs[0]);
      async.flushMicrotasks();
      manager.setUiActive(false);
      async.flushMicrotasks();

      expect(manager.isEightDEnabled, isFalse);

      // Advance to 3.1s: view counts, next one-shot is scheduled for 10s segment start.
      adapter.currentPosition = const Duration(milliseconds: 3100);
      playClock.advance(const Duration(milliseconds: 3100));
      async.elapse(const Duration(milliseconds: 3100));
      expect(manager.hasScheduledPositionTimer, isTrue);
      expect(manager.isEightDEnabled, isFalse);

      // Advance to 10.1s: segment start boundary activates 8D!
      adapter.currentPosition = const Duration(milliseconds: 10100);
      playClock.advance(const Duration(milliseconds: 7000));
      async.elapse(const Duration(milliseconds: 7000));
      expect(manager.isEightDEnabled, isTrue);
      expect(manager.hasScheduledPositionTimer, isTrue);

      // Advance to 20.1s: segment end boundary turns 8D off and leaves zero timers!
      adapter.currentPosition = const Duration(milliseconds: 20100);
      playClock.advance(const Duration(milliseconds: 10000));
      async.elapse(const Duration(milliseconds: 10000));
      expect(manager.isEightDEnabled, isFalse);
      expect(manager.hasScheduledPositionTimer, isFalse);
    });

    await manager.dispose();
    await db.close();
  });

  test(
      'native dual-deck crossfade triggers via one-shot timer, isolates presets, resets 3s view session, and handles cancel/errors cleanly',
      () async {
    final db = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repo = _FakeAsyncRepository(db);
    final slowedPreset = SongSpatialPreset(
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
      liveSpaceWidth: 0.4,
      liveSpaceDepth: 0.6,
      liveSpaceSpeed: 0.9,
      liveSpacePreservePitch: false,
      playbackSpeed: 0.9,
    );
    await db.synchronize([_song(1), _song(2), _song(3)]);
    var songs = await db.getSongs();
    await repo.setSongSpatialPreset(songs[1].id, slowedPreset);
    songs = await db.getSongs();

    final adapter = _FakeAudioEngineAdapter();
    final playClock = _FakeStopwatch();
    final countedSongIds = <int>[];
    final errorSongIds = <int>[];

    fakeAsync((async) {
      final manager = PlayerManager(
        repo,
        audioEngine: adapter,
        random: Random(9),
        playCountStopwatch: playClock,
      );
      manager.onPlayCountChanged = (song) async => countedSongIds.add(song.id);
      manager.onPlaybackError = (song, _) => errorSongIds.add(song.id);
      manager.setCatalog(songs);
      async.flushMicrotasks();

      void advanceBoth(Duration delta) {
        playClock.advance(delta);
        adapter.currentPosition = adapter.currentPosition + delta;
        async.elapse(delta);
      }

      manager.setCrossfadeDuration(const Duration(seconds: 5));
      async.flushMicrotasks();

      manager.playFrom(songs, songs[0]);
      async.flushMicrotasks();

      // With native crossfade enabled, Deck A does not duplicate-preload Song 2
      // and Offload policy explicitly carries crossfadeEnabled = true.
      expect(adapter.preloadedNextTrack, isNull);
      expect(adapter.offloadPolicies.last.crossfadeEnabled, isTrue);

      manager.setUiActive(false);
      async.flushMicrotasks();
      expect(adapter.offloadPolicies.last.allowOffload, isFalse);
      expect(adapter.offloadPolicies.last.reason, 'crossfadeEnabled');

      // After 3s real listening on Song 1 -> +1 view counted.
      advanceBoth(const Duration(milliseconds: 3100));
      expect(countedSongIds, [songs[0].id]);

      // Advance to t = 85.1s (4.9s remaining on 90s track) -> one-shot triggers native crossfade!
      advanceBoth(const Duration(seconds: 82));
      expect(adapter.startCrossfadeCalls, 1);
      expect(adapter.isCrossfading, isTrue);
      expect(adapter.preloadedNextTrack?.songId, songs[1].id);
      expect(
        adapter.preloadedNextTrack?.spatialConfig.liveSpacePreset,
        LiveSpaceRoomPreset.slowedReverb,
      );
      expect(adapter.preloadedNextTrack?.spatialConfig.playbackSpeed, 0.9);
      // Outgoing Song 1 stays unaffected while crossfading.
      expect(manager.currentSong?.id, songs[0].id);
      expect(manager.isLiveSpaceEnabled, isFalse);

      // Native completes crossfade -> Song 2 becomes active with its Slowed preset!
      adapter.currentPosition = const Duration(milliseconds: 4500);
      adapter.emit(
        AudioCrossfadeCompletedEvent(
          songId: songs[1].id,
          position: const Duration(milliseconds: 4500),
        ),
      );
      async.flushMicrotasks();
      expect(manager.currentSong?.id, songs[1].id);
      expect(manager.isLiveSpaceEnabled, isTrue);
      expect(manager.playbackSpeed, 0.9);

      // After 3s real listening on Song 2 -> +1 view counted for Song 2!
      advanceBoth(const Duration(milliseconds: 3100));
      expect(countedSongIds, [songs[0].id, songs[1].id]);

      // Advance to Song 2's crossfade window (90s track @ 0.9x -> trigger at 85.5s, wall delta ~86.6s).
      adapter.currentPosition = const Duration(milliseconds: 86000);
      async.elapse(const Duration(seconds: 95));
      expect(adapter.startCrossfadeCalls, 2);
      expect(adapter.isCrossfading, isTrue);

      // Incoming Deck B error during crossfade keeps Song 2 playing cleanly!
      adapter.emit(
        AudioPlaybackErrorEvent(
          songId: songs[2].id,
          error: const AudioTrackLoadException('Corrupt deck B'),
        ),
      );
      async.flushMicrotasks();
      expect(manager.isPlaying, isTrue);
      expect(manager.currentSong?.id, songs[1].id);
      expect(errorSongIds, [songs[2].id]);

      // Disabling crossfade (0s) notifies native crossfadeEnabled = false (to free Deck B)
      // and restores Deck A's 2-slot gapless next preloading.
      manager.setCrossfadeDuration(Duration.zero);
      async.flushMicrotasks();
      expect(adapter.offloadPolicies.last.crossfadeEnabled, isFalse);
      expect(adapter.preloadedNextTrack?.songId, songs[2].id);

      manager.dispose();
      async.flushMicrotasks();
    });

    await db.close();
  });
}
