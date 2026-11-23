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

class _TestRepository extends SongRepository {
  _TestRepository(SongDatabase database) : super(database, MediaScanner());

  @override
  Future<bool> hasAudioPermission() async => true;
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

    // Background plain playback allows offload.
    manager.setUiActive(false);
    expect(adapter.offloadPolicies.last.allowOffload, isTrue);
    expect(adapter.offloadPolicies.last.reason, 'eligible');

    // Enabling 8D disables offload immediately and pushes spatial config.
    await manager.setEightDEnabled(true);
    expect(adapter.offloadPolicies.last.allowOffload, isFalse);
    expect(adapter.offloadPolicies.last.reason, 'dspActive');
    expect(adapter.spatialConfigs.last.eightDEnabled, isTrue);

    // Disabling 8D re-enables offload in background.
    await manager.setEightDEnabled(false);
    expect(adapter.offloadPolicies.last.allowOffload, isTrue);

    // Enabling crossfade disables offload.
    await manager.setCrossfadeDuration(const Duration(seconds: 5));
    expect(adapter.offloadPolicies.last.allowOffload, isFalse);
    expect(adapter.offloadPolicies.last.reason, 'crossfadeEnabled');
    await manager.setCrossfadeDuration(Duration.zero);
    expect(adapter.offloadPolicies.last.allowOffload, isTrue);

    // Native gapless transition to song 3 (which has segments) updates state and disables offload.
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
}
