import 'dart:math';

import 'package:eight_d_pulse_player/data/audio_engine_adapter.dart';
import 'package:eight_d_pulse_player/data/media3_audio_engine_adapter.dart';
import 'package:eight_d_pulse_player/data/media_scanner.dart';
import 'package:eight_d_pulse_player/data/player_manager.dart';
import 'package:eight_d_pulse_player/data/song_database.dart';
import 'package:eight_d_pulse_player/data/song_repository.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:eight_d_pulse_player/domain/spatial_audio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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

class _FakeMedia3Platform {
  final String methodChannelName = media3MethodChannelName;
  final String eventChannelName = media3EventChannelName;
  final List<MethodCall> calls = [];
  final Set<String> missingPaths = {};
  bool isPlaying = false;
  int positionMs = 0;
  int durationMs = 120000;
  double playbackSpeed = 1.0;

  void attach() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      MethodChannel(methodChannelName),
      _handleMethodCall,
    );
    messenger.setMockStreamHandler(
      EventChannel(eventChannelName),
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          _eventSink = events;
        },
        onCancel: (arguments) {
          _eventSink = null;
        },
      ),
    );
  }

  MockStreamHandlerEventSink? _eventSink;

  void detach() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(MethodChannel(methodChannelName), null);
    messenger.setMockStreamHandler(EventChannel(eventChannelName), null);
    _eventSink = null;
  }

  void emitEvent(Map<String, Object?> payload) {
    _eventSink?.success(payload);
  }

  Future<Object?> _handleMethodCall(MethodCall call) async {
    calls.add(call);
    final args = (call.arguments as Map?)?.cast<Object?, Object?>();
    switch (call.method) {
      case 'initialize':
      case 'setVolume':
      case 'setLooping':
      case 'setNextTrack':
      case 'cancelCrossfade':
      case 'setUiActive':
      case 'setOffloadPolicy':
      case 'releaseResources':
      case 'dispose':
        return null;
      case 'startCrossfade':
        final track = (args?['track'] as Map).cast<Object?, Object?>();
        final path = track['path'] as String;
        if (missingPaths.contains(path)) {
          throw PlatformException(
            code: 'file_not_found',
            message: 'Missing $path',
          );
        }
        return null;
      case 'playTrack':
        final track = (args?['track'] as Map).cast<Object?, Object?>();
        final path = track['path'] as String;
        if (missingPaths.contains(path)) {
          throw PlatformException(
            code: 'file_not_found',
            message: 'Missing $path',
          );
        }
        final spatial =
            (track['spatialConfig'] as Map).cast<Object?, Object?>();
        positionMs = (args?['initialPositionMs'] as num?)?.toInt() ?? 0;
        durationMs = (track['durationMs'] as num?)?.toInt() ?? 120000;
        playbackSpeed = (spatial['playbackSpeed'] as num?)?.toDouble() ?? 1.0;
        isPlaying = !(args?['paused'] as bool? ?? false);
        return {
          'positionMs': positionMs,
          'durationMs': durationMs,
          'isPlaying': isPlaying,
          'playbackSpeed': playbackSpeed,
        };
      case 'pause':
        isPlaying = false;
        return {
          'positionMs': positionMs,
          'durationMs': durationMs,
          'isPlaying': false,
          'playbackSpeed': playbackSpeed,
        };
      case 'resume':
        isPlaying = true;
        return {
          'positionMs': positionMs,
          'durationMs': durationMs,
          'isPlaying': true,
          'playbackSpeed': playbackSpeed,
        };
      case 'stop':
        isPlaying = false;
        positionMs = 0;
        return null;
      case 'seek':
        positionMs = (args?['positionMs'] as num?)?.toInt() ?? 0;
        return {
          'positionMs': positionMs,
          'durationMs': durationMs,
          'isPlaying': isPlaying,
          'playbackSpeed': playbackSpeed,
        };
      case 'getPosition':
        return {
          'positionMs': positionMs,
          'durationMs': durationMs,
          'isPlaying': isPlaying,
          'playbackSpeed': playbackSpeed,
        };
      case 'applySpatialConfig':
        final config = (args?['config'] as Map).cast<Object?, Object?>();
        playbackSpeed = (config['playbackSpeed'] as num?)?.toDouble() ?? 1.0;
        return {
          'positionMs': positionMs,
          'durationMs': durationMs,
          'isPlaying': isPlaying,
          'playbackSpeed': playbackSpeed,
        };
      default:
        throw MissingPluginException(call.method);
    }
  }
}

AudioSpatialConfig _plainSpatial({
  double speed = 1.0,
  double pitchSemitones = 0.0,
  bool preservePitch = false,
  bool liveSpaceEnabled = false,
}) =>
    AudioSpatialConfig(
      eightDEnabled: false,
      liveSpaceEnabled: liveSpaceEnabled,
      outputProfile: OutputProfile.auto,
      spatialPattern: SpatialPattern.orbit,
      orbitSpeedSeconds: 7,
      orbitRadius: 1.0,
      spatialDepth: 1.0,
      panWidth: 0.85,
      warmthDb: 0.0,
      carSeatPosition: CarSeatPosition.center,
      liveSpacePreset: LiveSpaceRoomPreset.liveHall,
      liveSpaceTone: LiveSpaceTonePreset.balanced,
      liveSpaceWidth: defaultLiveSpaceWidth,
      liveSpaceDepth: defaultLiveSpaceDepth,
      liveSpaceSpeed: speed,
      liveSpacePreservePitch: preservePitch,
      playbackSpeed: speed,
      pitchSemitones: pitchSemitones,
      hasPitchAutomation: false,
      spatialEffectsUsedForCurrentSong: liveSpaceEnabled,
    );

AudioTrackSpec _spec(int id, {double speed = 1.0}) => AudioTrackSpec(
      songId: id,
      path: '/music/Track #$id (VN).mp3',
      title: 'Track $id',
      duration: const Duration(seconds: 90),
      spatialConfig: _plainSpatial(speed: speed),
    );

class _TestRepository extends SongRepository {
  _TestRepository(SongDatabase database) : super(database, MediaScanner());

  @override
  Future<bool> hasAudioPermission() async => true;
}

Song _song(int id) => Song(
      id: id,
      title: 'Song $id',
      artist: 'Artist',
      album: '',
      durationMs: 90000,
      path: '/music/$id.mp3',
      playCount: 0,
      moodTags: const ['Chill'],
      addedDate: 0,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('bridges playback commands, speed-scaled local clock, and events',
      () async {
    final platform = _FakeMedia3Platform()..attach();
    addTearDown(platform.detach);
    final watch = _FakeStopwatch();
    final adapter = Media3AudioEngineAdapter(clockWatch: watch);
    final events = <AudioEngineEvent>[];
    final sub = adapter.events.listen(events.add);

    await adapter.initialize();
    expect(adapter.isInitialized, isTrue);
    expect(adapter.engineName, 'media3');
    expect(adapter.capabilities.supportsSeamlessNextPreload, isTrue);
    expect(adapter.capabilities.supportsNativeCrossfade, isTrue);
    expect(adapter.capabilities.supportsAudioOffload, isTrue);
    expect(adapter.capabilities.requiresIdleDeinit, isFalse);

    await adapter.playTrack(
      _spec(1),
      initialPosition: const Duration(seconds: 5),
      looping: false,
      volume: 0.8,
    );
    expect(adapter.hasActiveTrack, isTrue);
    expect(adapter.currentPosition, const Duration(seconds: 5));

    // Clock scales smoothly at 1.0x.
    watch.advance(const Duration(seconds: 4));
    expect(adapter.currentPosition, const Duration(seconds: 9));

    // Speed change to 0.5x re-anchors clock cleanly.
    platform.positionMs = 9000;
    await adapter.applySpatialConfig(
      _plainSpatial(speed: 0.5, liveSpaceEnabled: true),
      isPlaying: true,
    );
    watch.advance(const Duration(seconds: 4));
    expect(adapter.currentPosition, const Duration(seconds: 11));

    // Pause freezes clock at exact native position.
    platform.positionMs = 11250;
    await adapter.pause();
    watch.advance(const Duration(seconds: 10));
    expect(adapter.currentPosition, const Duration(milliseconds: 11250));

    // Seek updates native and local anchor.
    await adapter.seek(const Duration(seconds: 40));
    expect(adapter.currentPosition, const Duration(seconds: 40));

    // Preload next track and receive native gapless transition.
    await adapter.setNextTrack(_spec(2));
    platform.emitEvent({
      'type': 'gaplessTransition',
      'songId': 2,
      'positionMs': 0,
      'durationMs': 90000,
      'isPlaying': true,
      'playbackSpeed': 1.0,
    });
    await Future<void>.delayed(Duration.zero);
    expect(events.whereType<AudioGaplessTransitionEvent>().single.songId, 2);

    // Loop, end, offload, and error events map cleanly.
    platform.emitEvent({
      'type': 'trackLooped',
      'songId': 2,
      'positionMs': 0,
      'isPlaying': true,
      'playbackSpeed': 1.0,
    });
    platform.emitEvent({'type': 'trackEnded', 'songId': 2});
    platform.emitEvent({
      'type': 'offloadStateChanged',
      'offloadActive': true,
      'reason': 'active_mp3',
    });
    platform.emitEvent({
      'type': 'playbackError',
      'songId': 2,
      'code': 'ERROR_CODE_DECODING_FAILED',
      'message': 'Corrupt stream',
      'fileMissing': false,
    });
    await Future<void>.delayed(Duration.zero);

    expect(events.whereType<AudioTrackLoopedEvent>().length, 1);
    expect(events.whereType<AudioTrackEndedEvent>().single.songId, 2);
    expect(
      events.whereType<AudioOffloadStateChangedEvent>().single.offloadActive,
      isTrue,
    );
    final err = events.whereType<AudioPlaybackErrorEvent>().single;
    expect(err.songId, 2);
    expect(err.fileMissing, isFalse);

    await sub.cancel();
    await adapter.dispose();
    expect(adapter.isInitialized, isFalse);
  });

  test('maps file_not_found PlatformException to AudioTrackLoadException',
      () async {
    final platform = _FakeMedia3Platform()..attach();
    addTearDown(platform.detach);
    final track = _spec(42);
    platform.missingPaths.add(track.path);

    final adapter = Media3AudioEngineAdapter();
    await expectLater(
      () => adapter.playTrack(track),
      throwsA(
        isA<AudioTrackLoadException>().having(
          (e) => e.fileMissing,
          'fileMissing',
          isTrue,
        ),
      ),
    );
    await adapter.dispose();
  });

  test(
      'PlayerManager with Media3AudioEngineAdapter handles async error cleanly',
      () async {
    final platform = _FakeMedia3Platform()..attach();
    addTearDown(platform.detach);
    final db = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repo = _TestRepository(db);
    await db.synchronize([_song(1), _song(2)]);
    final songs = await db.getSongs();

    final adapter = Media3AudioEngineAdapter();
    final manager = PlayerManager(
      repo,
      audioEngine: adapter,
      random: Random(1),
    );
    Song? erroredSong;
    manager.onPlaybackError = (song, _) => erroredSong = song;

    await manager.setCatalog(songs);
    await manager.playFrom(songs, songs.first);
    expect(manager.isPlaying, isTrue);
    expect(
      platform.calls.any((call) => call.method == 'setNextTrack'),
      isTrue,
    );

    // Simulate ExoPlayer async decode failure: playback state must flip off cleanly.
    platform.emitEvent({
      'type': 'playbackError',
      'songId': songs.first.id,
      'code': 'ERROR_CODE_DECODING_FAILED',
      'message': 'Bad frame',
      'fileMissing': false,
    });
    await Future<void>.delayed(Duration.zero);

    expect(manager.isPlaying, isFalse);
    expect(erroredSong?.id, songs.first.id);

    await manager.dispose();
    await db.close();
  });

  test(
      'supports native crossfade start, completion clock handoff, cancel, and incoming error isolation',
      () async {
    final platform = _FakeMedia3Platform()..attach();
    addTearDown(platform.detach);
    final watch = _FakeStopwatch();
    final adapter = Media3AudioEngineAdapter(clockWatch: watch);
    final events = <AudioEngineEvent>[];
    final sub = adapter.events.listen(events.add);

    await adapter.initialize();
    await adapter.playTrack(_spec(1, speed: 1.0));
    watch.advance(const Duration(seconds: 85));
    expect(adapter.currentPosition, const Duration(seconds: 85));

    // Start crossfade to song 2 (0.9x Slowed + Reverb).
    final nextSpec = _spec(2, speed: 0.9);
    await adapter.startCrossfade(nextSpec, const Duration(seconds: 5));
    expect(adapter.isCrossfading, isTrue);
    final cfCall =
        platform.calls.lastWhere((call) => call.method == 'startCrossfade');
    expect((cfCall.arguments as Map)['durationMs'], 5000);

    // Native completes crossfade and hands off clock at song 2's 0.9x speed.
    platform.emitEvent({
      'type': 'crossfadeCompleted',
      'songId': 2,
      'positionMs': 4500,
      'durationMs': 90000,
      'isPlaying': true,
      'playbackSpeed': 0.9,
    });
    await Future<void>.delayed(Duration.zero);
    expect(adapter.isCrossfading, isFalse);
    expect(events.whereType<AudioCrossfadeCompletedEvent>().single.songId, 2);
    expect(adapter.currentPosition, const Duration(milliseconds: 4500));
    watch.advance(const Duration(seconds: 10));
    expect(adapter.currentPosition, const Duration(milliseconds: 13500));

    // Incoming crossfade decode error resets crossfade WITHOUT stopping active track's clock!
    final badSpec = _spec(3);
    await adapter.startCrossfade(badSpec, const Duration(seconds: 5));
    expect(adapter.isCrossfading, isTrue);
    platform.emitEvent({
      'type': 'playbackError',
      'songId': 3,
      'code': 'ERROR_CODE_DECODING_FAILED',
      'message': 'Corrupt incoming file',
      'fileMissing': false,
    });
    await Future<void>.delayed(Duration.zero);
    expect(adapter.isCrossfading, isFalse);
    watch.advance(const Duration(seconds: 10));
    expect(adapter.currentPosition, const Duration(milliseconds: 22500));

    // Missing file on startCrossfade throws AudioTrackLoadException and resets state.
    final missingSpec = _spec(4);
    platform.missingPaths.add(missingSpec.path);
    await expectLater(
      () => adapter.startCrossfade(missingSpec, const Duration(seconds: 5)),
      throwsA(
        isA<AudioTrackLoadException>().having(
          (e) => e.fileMissing,
          'fileMissing',
          isTrue,
        ),
      ),
    );
    expect(adapter.isCrossfading, isFalse);

    await sub.cancel();
    await adapter.dispose();
  });
}
