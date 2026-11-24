import 'dart:async';

import 'package:flutter/services.dart';

import 'audio_engine_adapter.dart';

const String media3MethodChannelName =
    'com.example.eight_d_pulse_player/media3_audio';
const String media3EventChannelName =
    'com.example.eight_d_pulse_player/media3_audio_events';

/// Android Media3 ExoPlayer implementation of [AudioEngineAdapter].
///
/// Stage 1 provides single-deck PCM playback, built-in Sonic speed/pitch,
/// and 2-slot `[current, next]` gapless pre-buffering with a locally anchored
/// monotonic position clock (zero periodic MethodChannel polling).
class Media3AudioEngineAdapter
    implements AudioEngineAdapter, FszDirectorControl {
  Media3AudioEngineAdapter({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
    Stopwatch? clockWatch,
  })  : _methodChannel =
            methodChannel ?? const MethodChannel(media3MethodChannelName),
        _eventChannel =
            eventChannel ?? const EventChannel(media3EventChannelName),
        _clockWatch = clockWatch ?? Stopwatch();

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final Stopwatch _clockWatch;
  final StreamController<AudioEngineEvent> _events =
      StreamController<AudioEngineEvent>.broadcast();

  StreamSubscription<dynamic>? _nativeEventSubscription;
  bool _initialized = false;
  bool _disposed = false;
  bool _hasActiveTrack = false;
  bool _crossfading = false;
  bool _clockRunning = false;
  Duration _anchorPosition = Duration.zero;
  Duration _activeTrackDuration = Duration.zero;
  Duration _nextTrackDuration = Duration.zero;
  Duration _crossfadeTrackDuration = Duration.zero;
  int? _crossfadeNextSongId;
  double _clockSpeed = 1.0;
  int _lastNativeStateVersion = 0;
  int? _lastPlaybackState;
  bool? _lastPlayWhenReady;

  @override
  String get engineName => 'media3';

  @override
  AudioEngineCapabilities get capabilities => const AudioEngineCapabilities(
        handlesSpatialRotationNatively: true,
        pushesTrackCompletionEvents: true,
        requiresIdleDeinit: false,
        supportsSeamlessNextPreload: true,
        supportsNativeCrossfade: true,
        supportsAudioOffload: true,
      );

  @override
  Stream<AudioEngineEvent> get events => _events.stream;

  @override
  bool get isInitialized => _initialized;

  @override
  bool get hasActiveTrack => _hasActiveTrack;

  @override
  bool get isCrossfading => _crossfading;

  @override
  Duration get activeTrackDuration => _activeTrackDuration;

  @override
  Duration get currentPosition {
    if (!_hasActiveTrack) return Duration.zero;
    if (!_clockRunning) return _clampPosition(_anchorPosition);
    final elapsedMicros =
        (_clockWatch.elapsedMicroseconds * _clockSpeed).round();
    final estimated = _anchorPosition + Duration(microseconds: elapsedMicros);
    return _clampPosition(estimated);
  }

  Duration _clampPosition(Duration value) {
    if (value < Duration.zero) return Duration.zero;
    if (_activeTrackDuration > Duration.zero && value > _activeTrackDuration) {
      return _activeTrackDuration;
    }
    return value;
  }

  bool _syncClockFromMap(
    Map<Object?, Object?>? snapshot, {
    Duration? fallbackPosition,
    bool? fallbackRunning,
    double? fallbackSpeed,
  }) {
    final rawVersion = snapshot?['stateVersion'];
    if (rawVersion is num) {
      final version = rawVersion.toInt();
      if (version < _lastNativeStateVersion) {
        return false;
      }
      _lastNativeStateVersion = version;
    }

    final rawHasMediaItem = snapshot?['hasMediaItem'];
    if (rawHasMediaItem is bool && !rawHasMediaItem) {
      _hasActiveTrack = false;
      _clockRunning = false;
      _anchorPosition = Duration.zero;
      _clockWatch
        ..stop()
        ..reset();
      return true;
    }

    final rawPos = snapshot?['positionMs'];
    final rawDuration = snapshot?['durationMs'];
    final rawPlaying = snapshot?['isPlaying'];
    final rawPlayWhenReady = snapshot?['playWhenReady'];
    final rawPlaybackState = (snapshot?['playbackState'] as num?)?.toInt();
    final rawSpeed = snapshot?['playbackSpeed'];

    final position = rawPos is num
        ? Duration(milliseconds: rawPos.toInt().clamp(0, 1 << 50))
        : (fallbackPosition ?? currentPosition);
    if (rawDuration is num && rawDuration > 0) {
      _activeTrackDuration = Duration(milliseconds: rawDuration.toInt());
    }
    final speed = rawSpeed is num && rawSpeed.isFinite && rawSpeed > 0
        ? rawSpeed.toDouble()
        : (fallbackSpeed ?? _clockSpeed);
    final bool running;
    if (rawPlaying is bool) {
      running = rawPlaying;
    } else if (rawPlayWhenReady is bool && rawPlaybackState == 3) {
      running = rawPlayWhenReady;
    } else {
      running = fallbackRunning ?? _clockRunning;
    }

    _anchorPosition = _clampPosition(position);
    _clockSpeed = speed;
    _clockRunning = running;
    _clockWatch
      ..stop()
      ..reset();
    if (_clockRunning) {
      _clockWatch.start();
    }
    return true;
  }

  @override
  Future<void> initialize() async {
    if (_disposed) return;
    _nativeEventSubscription ??= _eventChannel.receiveBroadcastStream().listen(
      _handleNativeEvent,
      onError: (Object error) {
        if (_disposed || _events.isClosed) return;
        _events.add(AudioPlaybackErrorEvent(error: error));
      },
    );
    if (_initialized) return;
    await _methodChannel.invokeMethod<void>('initialize');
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
    if (!_initialized) await initialize();
    try {
      final response = await _methodChannel.invokeMapMethod<Object?, Object?>(
        'playTrack',
        {
          'track': track.toChannelMap(),
          'initialPositionMs': initialPosition.inMilliseconds,
          'paused': paused,
          'looping': looping,
          'volume': volume,
        },
      );
      _hasActiveTrack = true;
      _crossfading = false;
      _crossfadeTrackDuration = Duration.zero;
      _crossfadeNextSongId = null;
      _activeTrackDuration = track.duration;
      _syncClockFromMap(
        response,
        fallbackPosition: initialPosition,
        fallbackRunning: !paused,
        fallbackSpeed: track.spatialConfig.playbackSpeed,
      );
    } on PlatformException catch (error) {
      if (error.code == 'file_not_found' || error.code == 'load_failed') {
        throw AudioTrackLoadException(
          error.message ?? error.code,
          fileMissing: error.code == 'file_not_found',
          cause: error,
        );
      }
      rethrow;
    }
  }

  @override
  Future<void> pause() async {
    if (!_initialized) return;
    final response =
        await _methodChannel.invokeMapMethod<Object?, Object?>('pause');
    _syncClockFromMap(response, fallbackRunning: false);
  }

  @override
  Future<void> resume({bool looping = false}) async {
    if (!_initialized) return;
    final response = await _methodChannel.invokeMapMethod<Object?, Object?>(
      'resume',
      {'looping': looping},
    );
    _syncClockFromMap(response, fallbackRunning: true);
  }

  @override
  Future<void> stop() async {
    if (!_initialized) {
      _resetLocalState();
      return;
    }
    await _methodChannel.invokeMethod<void>('stop');
    _resetLocalState();
  }

  void _resetLocalState() {
    _hasActiveTrack = false;
    _crossfading = false;
    _clockRunning = false;
    _anchorPosition = Duration.zero;
    _activeTrackDuration = Duration.zero;
    _nextTrackDuration = Duration.zero;
    _crossfadeTrackDuration = Duration.zero;
    _crossfadeNextSongId = null;
    _lastPlaybackState = null;
    _lastPlayWhenReady = null;
    _clockWatch
      ..stop()
      ..reset();
  }

  @override
  Future<void> seek(Duration position) async {
    if (!_initialized || !_hasActiveTrack) return;
    final bounded = _clampPosition(position);
    final response = await _methodChannel.invokeMapMethod<Object?, Object?>(
      'seek',
      {'positionMs': bounded.inMilliseconds},
    );
    _syncClockFromMap(response, fallbackPosition: bounded);
  }

  @override
  Future<void> setVolume(double volume) async {
    if (!_initialized) return;
    await _methodChannel.invokeMethod<void>(
      'setVolume',
      {'volume': volume.clamp(0.0, 1.0)},
    );
  }

  @override
  Future<void> setLooping(bool looping) async {
    if (!_initialized) return;
    await _methodChannel.invokeMethod<void>(
      'setLooping',
      {'looping': looping},
    );
  }

  @override
  Future<Duration> getPosition() async {
    if (!_initialized || !_hasActiveTrack) return Duration.zero;
    final response =
        await _methodChannel.invokeMapMethod<Object?, Object?>('getPosition');
    _syncClockFromMap(response);
    return currentPosition;
  }

  @override
  Future<void> applySpatialConfig(
    AudioSpatialConfig config, {
    required bool isPlaying,
  }) async {
    if (!_initialized) return;
    final response = await _methodChannel.invokeMapMethod<Object?, Object?>(
      'applySpatialConfig',
      {
        'config': config.toChannelMap(),
        'isPlaying': isPlaying,
      },
    );
    _syncClockFromMap(
      response,
      fallbackRunning: isPlaying,
      fallbackSpeed: config.playbackSpeed,
    );
  }

  @override
  Future<void> setNextTrack(AudioTrackSpec? nextTrack) async {
    _nextTrackDuration = nextTrack?.duration ?? Duration.zero;
    if (!_initialized) return;
    await _methodChannel.invokeMethod<void>(
      'setNextTrack',
      {'track': nextTrack?.toChannelMap()},
    );
  }

  @override
  Future<void> startCrossfade(
    AudioTrackSpec nextTrack,
    Duration duration,
  ) async {
    if (!_initialized || !_hasActiveTrack) return;
    _crossfading = true;
    _crossfadeTrackDuration = nextTrack.duration;
    _crossfadeNextSongId = nextTrack.songId;
    try {
      await _methodChannel.invokeMethod<void>(
        'startCrossfade',
        {
          'track': nextTrack.toChannelMap(),
          'durationMs': duration.inMilliseconds,
        },
      );
    } on PlatformException catch (error) {
      _crossfading = false;
      _crossfadeTrackDuration = Duration.zero;
      _crossfadeNextSongId = null;
      if (error.code == 'file_not_found' || error.code == 'load_failed') {
        throw AudioTrackLoadException(
          error.message ?? error.code,
          fileMissing: error.code == 'file_not_found',
          cause: error,
        );
      }
      rethrow;
    } catch (_) {
      _crossfading = false;
      _crossfadeTrackDuration = Duration.zero;
      _crossfadeNextSongId = null;
      rethrow;
    }
  }

  @override
  Future<void> cancelCrossfade() async {
    _crossfading = false;
    _crossfadeTrackDuration = Duration.zero;
    _crossfadeNextSongId = null;
    if (!_initialized) return;
    await _methodChannel.invokeMethod<void>('cancelCrossfade');
  }

  @override
  Future<void> setUiActive(bool active) async {
    if (!_initialized) return;
    await _methodChannel.invokeMethod<void>(
      'setUiActive',
      {'active': active},
    );
  }

  @override
  Future<void> setOffloadPolicy(AudioOffloadPolicy policy) async {
    if (!_initialized) return;
    await _methodChannel.invokeMethod<void>(
      'setOffloadPolicy',
      policy.toChannelMap(),
    );
  }

  @override
  Future<void> setFszLockedScene(String? scene) async {
    if (!_initialized) await initialize();
    await _methodChannel.invokeMethod<void>(
      'setFszLockedScene',
      {'scene': scene},
    );
  }

  @override
  Future<void> setFszTelemetryEnabled(bool enabled) async {
    if (!_initialized) {
      if (!enabled) return;
      await initialize();
    }
    await _methodChannel.invokeMethod<void>(
      'setFszTelemetryEnabled',
      {'enabled': enabled},
    );
  }

  @override
  Future<void> releaseResources() async {
    final wasInitialized = _initialized;
    _initialized = false;
    _resetLocalState();
    if (!wasInitialized) return;
    try {
      await _methodChannel.invokeMethod<void>('releaseResources');
    } on MissingPluginException {
      // Ignore during engine teardown or headless tests.
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _nativeEventSubscription?.cancel();
    _nativeEventSubscription = null;
    final wasInitialized = _initialized;
    _initialized = false;
    _resetLocalState();
    if (wasInitialized) {
      try {
        await _methodChannel.invokeMethod<void>('dispose');
      } on MissingPluginException {
        // Ignore during engine teardown or headless tests.
      }
    }
    if (!_events.isClosed) {
      await _events.close();
    }
  }

  void _handleNativeEvent(dynamic rawEvent) {
    if (_disposed || _events.isClosed || rawEvent is! Map) return;
    final map = rawEvent.cast<Object?, Object?>();
    final type = map['type'] as String?;
    switch (type) {
      case 'trackEnded':
        _clockRunning = false;
        _clockWatch
          ..stop()
          ..reset();
        final songId = (map['songId'] as num?)?.toInt();
        _events.add(AudioTrackEndedEvent(songId: songId));
      case 'trackLooped':
        final songId = (map['songId'] as num?)?.toInt();
        final posMs =
            ((map['positionMs'] as num?)?.toInt() ?? 0).clamp(0, 1 << 50);
        _syncClockFromMap(map, fallbackPosition: Duration(milliseconds: posMs));
        _events.add(
          AudioTrackLoopedEvent(
            songId: songId,
            position: Duration(milliseconds: posMs),
          ),
        );
      case 'gaplessTransition':
        final songId = (map['songId'] as num?)?.toInt();
        if (songId == null) return;
        final posMs =
            ((map['positionMs'] as num?)?.toInt() ?? 0).clamp(0, 1 << 50);
        final durationMs = (map['durationMs'] as num?)?.toInt() ?? 0;
        _hasActiveTrack = true;
        _activeTrackDuration = durationMs > 0
            ? Duration(milliseconds: durationMs)
            : _nextTrackDuration;
        _nextTrackDuration = Duration.zero;
        _syncClockFromMap(map, fallbackPosition: Duration(milliseconds: posMs));
        _lastPlaybackState = (map['playbackState'] as num?)?.toInt();
        _lastPlayWhenReady = map['playWhenReady'] as bool?;
        _events.add(
          AudioGaplessTransitionEvent(
            songId: songId,
            position: Duration(milliseconds: posMs),
            duration: _activeTrackDuration > Duration.zero
                ? _activeTrackDuration
                : null,
          ),
        );
      case 'crossfadeCompleted':
        final songId = (map['songId'] as num?)?.toInt();
        if (songId == null) return;
        final posMs =
            ((map['positionMs'] as num?)?.toInt() ?? 0).clamp(0, 1 << 50);
        final durationMs = (map['durationMs'] as num?)?.toInt() ?? 0;
        _crossfading = false;
        _hasActiveTrack = true;
        _activeTrackDuration = durationMs > 0
            ? Duration(milliseconds: durationMs)
            : _crossfadeTrackDuration;
        _crossfadeTrackDuration = Duration.zero;
        _crossfadeNextSongId = null;
        _syncClockFromMap(map, fallbackPosition: Duration(milliseconds: posMs));
        _lastPlaybackState = (map['playbackState'] as num?)?.toInt();
        _lastPlayWhenReady = map['playWhenReady'] as bool?;
        _events.add(
          AudioCrossfadeCompletedEvent(
            songId: songId,
            position: Duration(milliseconds: posMs),
            duration: _activeTrackDuration > Duration.zero
                ? _activeTrackDuration
                : null,
          ),
        );
      case 'playbackError':
        final songId = (map['songId'] as num?)?.toInt();
        final code = map['code'] as String? ?? 'playback_error';
        final message = map['message'] as String? ?? code;
        final fileMissing = map['fileMissing'] == true;
        final isIncomingCrossfadeFailure = _crossfading &&
            _crossfadeNextSongId != null &&
            songId == _crossfadeNextSongId;
        _crossfading = false;
        _crossfadeTrackDuration = Duration.zero;
        _crossfadeNextSongId = null;
        if (!isIncomingCrossfadeFailure) {
          _clockRunning = false;
          _clockWatch
            ..stop()
            ..reset();
        }
        _events.add(
          AudioPlaybackErrorEvent(
            songId: songId,
            error: AudioTrackLoadException(
              message,
              fileMissing: fileMissing,
            ),
            fileMissing: fileMissing,
          ),
        );
      case 'offloadStateChanged':
        final active = map['offloadActive'] == true;
        final reason = map['reason'] as String? ?? 'unknown';
        _events.add(
          AudioOffloadStateChangedEvent(
            offloadActive: active,
            reason: reason,
          ),
        );
      case 'positionSync':
        final before = currentPosition;
        final wasRunning = _clockRunning;
        final prevDuration = _activeTrackDuration;
        final prevPlaybackState = _lastPlaybackState;
        final prevPlayWhenReady = _lastPlayWhenReady;
        final applied = _syncClockFromMap(map);
        if (!applied) return;
        final after = currentPosition;
        final rawIsPlaying = map['isPlaying'] as bool?;
        final rawPlayWhenReady = map['playWhenReady'] as bool?;
        final rawHasMediaItem = map['hasMediaItem'] as bool?;
        final rawPlaybackState = (map['playbackState'] as num?)?.toInt();
        _lastPlaybackState = rawPlaybackState;
        _lastPlayWhenReady = rawPlayWhenReady;
        final durationChanged = _activeTrackDuration > Duration.zero &&
            (prevDuration <= Duration.zero ||
                (_activeTrackDuration - prevDuration).abs() >=
                    const Duration(milliseconds: 500));
        if ((after - before).abs() >= const Duration(milliseconds: 80) ||
            !_clockRunning ||
            wasRunning != _clockRunning ||
            rawHasMediaItem == false ||
            rawPlaybackState != prevPlaybackState ||
            rawPlayWhenReady != prevPlayWhenReady ||
            durationChanged) {
          _events.add(
            AudioPositionSyncEvent(
              after,
              duration: _activeTrackDuration > Duration.zero
                  ? _activeTrackDuration
                  : null,
              isPlaying: rawIsPlaying,
              playWhenReady: rawPlayWhenReady,
              hasMediaItem: rawHasMediaItem,
              playbackState: rawPlaybackState,
            ),
          );
        }
      case 'fszTelemetry':
        final activeScene = map['activeScene'] as String? ?? 'core';
        final lockedScene = map['lockedScene'] as String?;
        final beatPulse = (map['beatPulse'] as num?)?.toDouble() ?? 0.0;
        final storyboardReady = map['storyboardReady'] == true;
        final scanning = map['scanning'] == true;
        final archetype = map['archetype'] as String?;
        final section = map['section'] as String?;
        final nextScene = map['nextScene'] as String?;
        final nextCueInSec = (map['nextCueInSec'] as num?)?.toDouble() ?? -1.0;
        final nextDropInSec =
            (map['nextDropInSec'] as num?)?.toDouble() ?? -1.0;
        final cueCount = (map['cueCount'] as num?)?.toInt() ?? 0;
        final rawWeights = map['weights'];
        final weights = <String, double>{};
        if (rawWeights is Map) {
          for (final entry in rawWeights.entries) {
            final k = entry.key;
            final v = entry.value;
            if (k is String && v is num && v.isFinite) {
              weights[k] = v.toDouble().clamp(0.0, 1.0);
            }
          }
        }
        _events.add(
          AudioFszTelemetryEvent(
            FszDirectorTelemetry(
              activeScene: activeScene,
              lockedScene: lockedScene,
              weights: weights,
              beatPulse: beatPulse.clamp(0.0, 1.0),
              storyboardReady: storyboardReady,
              scanning: scanning,
              archetype: archetype,
              section: section,
              nextScene: nextScene,
              nextCueInSec: nextCueInSec.isFinite ? nextCueInSec : -1.0,
              nextDropInSec: nextDropInSec.isFinite ? nextDropInSec : -1.0,
              cueCount: cueCount,
            ),
          ),
        );
    }
  }
}
