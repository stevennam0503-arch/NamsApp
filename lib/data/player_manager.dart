import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math';

import 'package:flutter_soloud/flutter_soloud.dart';

import '../domain/listen_accumulator.dart';
import '../domain/player_state.dart';
import '../domain/repeat_mode.dart';
import '../domain/spatial_audio.dart';
import '../domain/shuffle_algorithms.dart';
import '../domain/shuffle_mode.dart';
import '../domain/song.dart';
import 'song_repository.dart';
import 'spatial_audio_engine.dart';

const audioIdleReleaseDelay = Duration(seconds: 10);
const debugAudioResumeTiming = false;
const debugSpatialVoiceHealth = false;

class PlayerManager {
  PlayerManager(
    this._repository, {
    SpatialAudioEngine? spatialAudioEngine,
    SoLoud? engine,
  })  : _spatialAudioEngineInstance = spatialAudioEngine,
        _engineInstance = engine;

  final SongRepository _repository;
  SpatialAudioEngine? _spatialAudioEngineInstance;
  SpatialAudioEngine get _spatialAudioEngine =>
      _spatialAudioEngineInstance ??= SpatialAudioEngine(_engine);
  SoLoud? _engineInstance;
  SoLoud get _engine => _engineInstance ??= SoLoud.instance;
  final Random _random = Random();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<bool> _playingController =
      StreamController<bool>.broadcast();
  final StreamController<Song?> _songController =
      StreamController<Song?>.broadcast();
  final Stopwatch _spatialClock = Stopwatch();
  final ListenAccumulator _listenAccumulator = ListenAccumulator();
  Duration _crossfadeDuration = Duration.zero;
  double _orbitRadius = 1;
  Timer? _crossfadeTimer;
  AudioSource? _crossfadeSource;
  SoundHandle? _crossfadeHandle;
  Song? _crossfadeNextSong;
  List<Song> _catalog = [];
  List<Song> _cycleSongs = [];
  final List<Song> _leastPlayedHistory = [];
  List<Song> _queue = [];
  AudioSource? _audioSource;
  SoundHandle? _handle;
  Future<void>? _engineInitialization;
  Timer? _positionTimer;
  Timer? _spatialTimer;
  Timer? _audioDeinitTimer;
  Completer<void>? _audioDeinitCompleter;
  Future<void>? _audioReleaseFuture;
  Future<void> _playbackOperation = Future<void>.value();
  final Set<Future<void>> _playCountWrites = {};
  final Set<Future<void>> _listenTimeWrites = {};
  final Map<int, double> _voiceRelativePlaySpeed = {};
  ShuffleMode _shuffleMode = ShuffleMode.off;
  RepeatMode _repeatMode = RepeatMode.off;
  bool _repeatOnceReplayPending = false;
  Set<String> _selectedMoods = {};
  Song? _currentSong;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _volume = 1;
  bool _initialized = false;
  bool _playing = false;
  bool _sleepAtTrackEnd = false;
  bool _eightDEnabled = false;
  bool _liveSpaceEnabled = false;
  Future<void>? _modeTransitionFuture;
  bool _modeTransitionPending = false;
  bool _spatialTransitionScheduled = false;
  SpatialFilterPlan? _voiceFilterPlan;
  SpatialFilterPlan? _crossfadeFilterPlan;
  Duration? _modeTransitionEma;
  OutputProfile _outputProfile = OutputProfile.auto;
  SpatialPattern _spatialPattern = SpatialPattern.orbit;
  double _spatialDepth = 1.0;
  double _liveSpaceWidth = 0.75;
  double _liveSpaceDepth = 0.55;
  double _liveSpaceSpeed = 1.0;
  LiveSpaceRoomPreset _liveSpacePreset = LiveSpaceRoomPreset.liveHall;
  bool _completing = false;
  bool _crossfading = false;
  bool _uiActive = true;
  bool _restoredFromState = false;
  bool _resumeWithoutPlayCount = false;
  bool _audioSessionActive = false;
  bool _taskRemoved = false;
  bool _playCountEligible = false;
  bool _playCountCounted = false;
  Duration _playCountAccumulated = Duration.zero;
  Duration _playCountLastPosition = Duration.zero;
  int _queueIndex = -1;
  int? _crossfadeAttemptedSongId;
  int? _leastPlayedNextCandidateId;

  Future<void> Function(Song song)? onPlayCountChanged;
  void Function(Song song, Object error)? onPlayCountError;
  void Function(List<Song> songs, int index)? onQueueChanged;
  void Function(Song? song)? onSongChanged;
  void Function(bool playing)? onPlayingChanged;
  void Function(Duration position, Duration duration)? onPositionChanged;
  void Function()? onPositionDiscontinuity;
  void Function()? onStateChanged;
  void Function(Song song, Object error)? onPlaybackError;
  void Function(Object error)? onAudioEngineError;
  Future<void> Function(bool active)? onAudioSessionActiveChanged;
  Future<void> Function(Song song, Duration listened)? onListenTimeChanged;
  Future<void> Function()? onPersistPlayerState;
  Future<void> Function()? onTaskRemovalCleanup;

  Stream<Duration> get positionStream => _positionController.stream;
  Stream<bool> get playingStream => _playingController.stream;
  Stream<Song?> get songStream => _songController.stream;
  List<Song> get queue => List.unmodifiable(_queue);
  ShuffleMode get shuffleMode => _shuffleMode;
  RepeatMode get repeatMode => _repeatMode;
  Set<String> get selectedMoods => Set.unmodifiable(_selectedMoods);
  Song? get currentSong => _currentSong;
  Duration get position => _position;
  Duration get duration => _duration;
  bool get isPlaying => _playing;
  bool get isEightDEnabled => _eightDEnabled;
  bool get isLiveSpaceEnabled => _liveSpaceEnabled;
  SpatialFilterPlan get activeSpatialFilterPlan => spatialFilterPlan(
        eightDEnabled: _eightDEnabled,
        liveSpaceEnabled: _liveSpaceEnabled,
      );
  double get volume => _volume;
  double get playbackSpeed => _liveSpaceEnabled ? _liveSpaceSpeed : 1.0;

  PlayerState get playerState => PlayerState(
        currentSongId: _currentSong?.id,
        positionMs: _position.inMilliseconds,
        queueSongIds: _queue.map((song) => song.id).toList(growable: false),
        shuffleMode: _shuffleMode,
        selectedMoods: Set.unmodifiable(_selectedMoods),
        isEightDEnabled: _eightDEnabled,
        isLiveSpaceEnabled: _liveSpaceEnabled,
      );

  Future<void> initialize() async {
    await _waitForAudioDeinit();
    if (_initialized) return;
    final inFlight = _engineInitialization;
    if (inFlight != null) {
      await inFlight;
      return;
    }
    final initialization = _initializeEngine();
    _engineInitialization = initialization;
    try {
      await initialization;
    } finally {
      if (identical(_engineInitialization, initialization)) {
        _engineInitialization = null;
      }
    }
  }

  Future<void> _initializeEngine() async {
    await _engine.init();
    _engine.set3dListenerParameters(
      0,
      0,
      0,
      0,
      0,
      1,
      0,
      1,
      0,
      0,
      0,
      0,
    );
    _initialized = true;
  }

  Future<SoundHandle> _playSource(
    AudioSource source, {
    required double volume,
    bool paused = false,
    SpatialFilterPlan? filterPlan,
  }) async {
    _spatialAudioEngine.setLiveSpaceEnabled(_liveSpaceEnabled);
    _spatialAudioEngine.setEnabled(_eightDEnabled);
    if (paused || !_playing) _spatialAudioEngine.pauseRotation();
    _spatialAudioEngine.attachSpatialFilters(
      source,
      plan: filterPlan ?? activeSpatialFilterPlan,
    );
    final phase = _spatialAudioEngine.phase;
    final double x;
    final double y;
    final double z;
    if (_eightDEnabled) {
      final coordinates = spatialCoordinatesFor(_spatialPattern, phase);
      x = _orbitRadius * coordinates.x;
      y = _orbitRadius * coordinates.elevation;
      z = _orbitRadius * coordinates.frontBack;
    } else if (_liveSpaceEnabled) {
      final coordinates = liveSpaceCoordinatesFor(
        _outputProfile,
        room: _liveSpacePreset,
        width: _liveSpaceWidth,
        depth: _liveSpaceDepth,
      );
      x = coordinates.x;
      y = coordinates.elevation;
      z = coordinates.frontBack;
    } else {
      x = 0.0;
      y = 0.0;
      z = 1.0;
    }
    final handle = await _engine.play3d(
      source,
      x,
      y,
      z,
      volume: volume,
      paused: true,
    );
    _engine.set3dSourceAttenuation(handle, 0, 0);
    _engine.set3dSourceMinMaxDistance(handle, 0.1, 1000);
    _engine.set3dSourceDopplerFactor(handle, 0);
    _engine.setPause(handle, paused);
    _engine.set3dSourcePosition(handle, x, y, z);
    if (_eightDEnabled) {
      _spatialAudioEngine.applyEightDVoice(
        handle,
        source: source,
        phase: phase,
        depth: _spatialDepth,
        volume: volume,
        force: true,
      );
    } else if (_liveSpaceEnabled) {
      _spatialAudioEngine.applyLiveSpaceVoice(
        handle,
        source: source,
        volume: volume,
        force: true,
      );
    } else {
      _spatialAudioEngine.resetVoice(
        handle,
        source: source,
        volume: volume,
      );
    }
    _applyVoiceSpeed(handle);
    return handle;
  }

  Future<void> _requestSpatialModeTransition() async {
    if (_crossfading) {
      _modeTransitionPending = true;
      return;
    }
    final running = _modeTransitionFuture;
    if (running != null) {
      _modeTransitionPending = true;
      await running;
      if (_modeTransitionPending && !_crossfading) {
        _modeTransitionPending = false;
        await _requestSpatialModeTransition();
      }
      return;
    }

    final transition = _runSpatialModeTransitions();
    _modeTransitionFuture = transition;
    try {
      await transition;
    } finally {
      if (identical(_modeTransitionFuture, transition)) {
        _modeTransitionFuture = null;
      }
    }
  }

  void _scheduleSpatialModeTransition() {
    if (_spatialTransitionScheduled) return;
    _spatialTransitionScheduled = true;
    scheduleMicrotask(() {
      _spatialTransitionScheduled = false;
      unawaited(
        _requestSpatialModeTransition().catchError(
          (Object error, StackTrace stackTrace) {
            developer.log(
              'Scheduled spatial voice transition failed.',
              name: 'NamsApp.SpatialAudio',
              error: error,
              stackTrace: stackTrace,
            );
            onAudioEngineError?.call(error);
          },
        ),
      );
    });
  }

  Future<void> _applyVoiceSpeed(SoundHandle handle) {
    final targetSpeed = playbackSpeed;
    final currentSpeed = _voiceRelativePlaySpeed[handle.id] ??
        (() {
          try {
            return _engine.getRelativePlaySpeed(handle);
          } on Object catch (_) {
            return 1.0;
          }
        })();
    if ((currentSpeed - targetSpeed).abs() < 0.005) {
      _voiceRelativePlaySpeed[handle.id] = targetSpeed;
      return Future<void>.value();
    }
    _engine.setRelativePlaySpeed(handle, targetSpeed);
    _voiceRelativePlaySpeed[handle.id] = targetSpeed;
    return Future<void>.value();
  }

  Future<void> _runSpatialModeTransitions() async {
    while (true) {
      _modeTransitionPending = false;
      if (_crossfading) {
        _modeTransitionPending = true;
        return;
      }
      final source = _audioSource;
      final handle = _handle;
      if (source == null ||
          handle == null ||
          !_engine.getIsValidVoiceHandle(handle)) {
        return;
      }
      final targetPlan = activeSpatialFilterPlan;
      final currentPlan = _voiceFilterPlan;
      if (!spatialFilterPlanRequiresVoiceReplacement(
        currentPlan,
        targetPlan,
      )) {
        return;
      }
      if (_duration > Duration.zero &&
          _duration - _engine.getPosition(handle) <
              const Duration(milliseconds: 160)) {
        return;
      }

      final switched = await _switchSpatialVoice(
        handle: handle,
        source: source,
        targetPlan: targetPlan,
      );
      if (!switched) return;
      if (!_modeTransitionPending &&
          _voiceFilterPlan?.matches(activeSpatialFilterPlan) == true) {
        return;
      }
    }
  }

  Future<bool> _switchSpatialVoice({
    required SoundHandle handle,
    required AudioSource source,
    required SpatialFilterPlan targetPlan,
  }) async {
    final song = _currentSong;
    if (song == null) return false;
    final totalWatch = Stopwatch()..start();
    final positionAtStart = _engine.getPosition(handle);
    final wasPaused = !_playing || _engine.getPause(handle);
    final previousGain = _engine.getVolume(handle);
    SoundHandle? replacement;
    AudioSource? replacementSource;
    var committed = false;
    var sourcePreparationMicros = 0;
    var playMicros = 0;
    var parameterMicros = 0;
    var seekMicros = 0;
    var unpauseMicros = 0;
    var crossfadeMicros = 0;
    int? positionOffsetAtCrossfadeMicros;

    try {
      var phaseWatch = Stopwatch()..start();
      final candidateSource = await _engine.loadFile(
        song.path,
        mode: LoadMode.disk,
      );
      replacementSource = candidateSource;
      if (_currentSong?.id != song.id ||
          _handle != handle ||
          !_engine.getIsValidVoiceHandle(handle) ||
          !targetPlan.matches(activeSpatialFilterPlan)) {
        _disposeSourceWhenUnused(candidateSource);
        replacementSource = null;
        return false;
      }
      _spatialAudioEngine.attachSpatialFilters(
        candidateSource,
        plan: targetPlan,
      );
      sourcePreparationMicros = phaseWatch.elapsedMicroseconds;

      phaseWatch = Stopwatch()..start();
      final phase = _spatialAudioEngine.phase;
      final double x;
      final double y;
      final double z;
      if (_eightDEnabled) {
        final coordinates = spatialCoordinatesFor(_spatialPattern, phase);
        x = _orbitRadius * coordinates.x;
        y = _orbitRadius * coordinates.elevation;
        z = _orbitRadius * coordinates.frontBack;
      } else if (_liveSpaceEnabled) {
        final coordinates = liveSpaceCoordinatesFor(
          _outputProfile,
          room: _liveSpacePreset,
          width: _liveSpaceWidth,
          depth: _liveSpaceDepth,
        );
        x = coordinates.x;
        y = coordinates.elevation;
        z = coordinates.frontBack;
      } else {
        x = 0.0;
        y = 0.0;
        z = 1.0;
      }

      replacement = await _engine.play3d(
        candidateSource,
        x,
        y,
        z,
        volume: _volume,
        paused: true,
      );
      playMicros = phaseWatch.elapsedMicroseconds;
      if (!_engine.getIsValidVoiceHandle(replacement)) {
        throw StateError('SoLoud returned an invalid voice handle.');
      }
      _engine.set3dSourceAttenuation(replacement, 0, 0);
      _engine.set3dSourceMinMaxDistance(replacement, 0.1, 1000);
      _engine.set3dSourceDopplerFactor(replacement, 0);

      phaseWatch = Stopwatch()..start();
      _engine.set3dSourcePosition(replacement, x, y, z);
      if (_eightDEnabled) {
        _spatialAudioEngine.applyEightDVoice(
          replacement,
          source: candidateSource,
          phase: phase,
          depth: _spatialDepth,
          volume: _volume,
          force: true,
        );
      } else if (_liveSpaceEnabled) {
        _spatialAudioEngine.applyLiveSpaceVoice(
          replacement,
          source: candidateSource,
          volume: _volume,
          force: true,
        );
      } else {
        _spatialAudioEngine.resetVoice(
          replacement,
          source: candidateSource,
          volume: _volume,
        );
      }
      _applyVoiceSpeed(replacement);
      if (_shouldLoopCurrentVoice) _engine.setLooping(replacement, true);
      parameterMicros = phaseWatch.elapsedMicroseconds;

      phaseWatch = Stopwatch()..start();
      final estimatedPreparation = _modeTransitionEma ??
          Duration(microseconds: totalWatch.elapsedMicroseconds + 5000);
      final targetPosition =
          wasPaused ? positionAtStart : positionAtStart + estimatedPreparation;
      _engine.seek(replacement, _boundedPosition(targetPosition));
      seekMicros = phaseWatch.elapsedMicroseconds;

      if (!wasPaused) {
        phaseWatch = Stopwatch()..start();
        final replacementGain = _engine.getVolume(replacement);
        _engine.setVolume(replacement, 0);
        _engine.setPause(replacement, false);
        if (_eightDEnabled) {
          _spatialAudioEngine.applyEightDVoice(
            replacement,
            source: candidateSource,
            phase: phase,
            depth: _spatialDepth,
            volume: _volume,
            force: true,
            updateVolume: false,
          );
        } else if (_liveSpaceEnabled) {
          _spatialAudioEngine.applyLiveSpaceVoice(
            replacement,
            source: candidateSource,
            volume: _volume,
            force: true,
            updateVolume: false,
          );
        } else {
          _engine.set3dSourcePosition(replacement, 0, 0, 1);
          _engine.setPanAbsolute(replacement, 1.0, 1.0);
        }
        unpauseMicros = phaseWatch.elapsedMicroseconds;
        final preparation = totalWatch.elapsed;
        _modeTransitionEma = _modeTransitionEma == null
            ? preparation
            : Duration(
                microseconds: (_modeTransitionEma!.inMicroseconds * 0.75 +
                        preparation.inMicroseconds * 0.25)
                    .round(),
              );
        if (_engine.getIsValidVoiceHandle(handle)) {
          var oldPosition = _engine.getPosition(handle);
          var newPosition = _engine.getPosition(replacement);
          if (newPosition < oldPosition &&
              oldPosition - newPosition > const Duration(milliseconds: 20)) {
            _engine.seek(
              replacement,
              _boundedPosition(oldPosition + const Duration(milliseconds: 5)),
            );
            oldPosition = _engine.getPosition(handle);
            newPosition = _engine.getPosition(replacement);
          }
          positionOffsetAtCrossfadeMicros =
              (newPosition - oldPosition).inMicroseconds;
          phaseWatch = Stopwatch()..start();
          await _crossfadeModeVoices(
            handle,
            replacement,
            previousGain: previousGain,
            replacementGain: replacementGain,
          );
          crossfadeMicros = phaseWatch.elapsedMicroseconds;
        } else {
          _engine.setVolume(replacement, replacementGain);
        }
      } else {
        _engine.setPause(replacement, true);
      }

      final replacementHandle = replacement;
      if (replacementHandle == null) {
        throw StateError('Spatial replacement voice was not created.');
      }
      _engine.setLooping(replacementHandle, _shouldLoopCurrentVoice);
      if (_engine.getIsValidVoiceHandle(handle)) {
        await _engine.stop(handle);
      }
      _handle = replacementHandle;
      _audioSource = candidateSource;
      _voiceFilterPlan = targetPlan;
      committed = true;
      replacement = null;
      replacementSource = null;
      _disposeSourceWhenUnused(source);
      _debugValidateSpatialVoice('spatial voice switch');
      if (spatialDebugModeTransitionTiming) {
        developer.log(
          'Spatial mode switch: sourceReuse=0ms, '
          'sourcePrepare=${sourcePreparationMicros / 1000}ms, '
          'play3d=${playMicros / 1000}ms, '
          'parameters=${parameterMicros / 1000}ms, '
          'seek=${seekMicros / 1000}ms, '
          'unpause=${unpauseMicros / 1000}ms, '
          'crossfade=${crossfadeMicros / 1000}ms, '
          'total=${totalWatch.elapsedMilliseconds}ms, '
          'positionOffset=${(positionOffsetAtCrossfadeMicros ?? 0) / 1000}ms',
          name: 'NamsApp.SpatialAudio',
        );
      }
      onStateChanged?.call();
      return true;
    } catch (error, stackTrace) {
      if (committed) {
        developer.log(
          'Spatial voice committed but post-switch work failed.',
          error: error,
          stackTrace: stackTrace,
          name: 'NamsApp.SpatialAudio',
        );
        return true;
      }
      final failedReplacement = replacement;
      if (failedReplacement != null &&
          _engine.getIsValidVoiceHandle(failedReplacement)) {
        await _engine.stop(failedReplacement);
      }
      final failedSource = replacementSource;
      if (failedSource != null) _disposeSourceWhenUnused(failedSource);
      if (_engine.getIsValidVoiceHandle(handle)) {
        _engine.setVolume(handle, previousGain);
      }
      developer.log(
        'Could not switch spatial audio voice; keeping the current voice.',
        error: error,
        stackTrace: stackTrace,
        name: 'NamsApp.SpatialAudio',
      );
      onAudioEngineError?.call(error);
      return false;
    }
  }

  void _disposeSourceWhenUnused(AudioSource source) {
    if (!_initialized) return;
    if (source.handles.isNotEmpty) {
      late final StreamSubscription<dynamic> subscription;
      subscription = source.soundEvents.listen((_) {
        if (source.handles.isNotEmpty) return;
        unawaited(subscription.cancel());
        _disposeSourceWhenUnused(source);
      });
      return;
    }
    unawaited(
      _engine.disposeSource(source).catchError(
        (Object error, StackTrace stackTrace) {
          developer.log(
            'Could not dispose an unused spatial source.',
            error: error,
            stackTrace: stackTrace,
            name: 'NamsApp.SpatialAudio',
          );
        },
      ),
    );
  }

  Future<void> _crossfadeModeVoices(
    SoundHandle oldHandle,
    SoundHandle newHandle, {
    required double previousGain,
    required double replacementGain,
  }) async {
    const duration = Duration(milliseconds: 60);
    const step = Duration(milliseconds: 5);
    final elapsed = Stopwatch()..start();
    while (elapsed.elapsed < duration &&
        _engine.getIsValidVoiceHandle(oldHandle) &&
        _engine.getIsValidVoiceHandle(newHandle)) {
      final progress =
          (elapsed.elapsedMicroseconds / duration.inMicroseconds).clamp(0, 1);
      final angle = progress * pi / 2;
      _engine.setVolume(oldHandle, previousGain * cos(angle));
      _engine.setVolume(newHandle, replacementGain * sin(angle));
      await Future<void>.delayed(step);
    }
    if (_engine.getIsValidVoiceHandle(newHandle)) {
      _engine.setVolume(newHandle, replacementGain);
    }
  }

  void _requestPendingModeTransition() {
    if (!_modeTransitionPending || _crossfading) return;
    _modeTransitionPending = false;
    unawaited(_requestSpatialModeTransition());
  }

  Future<void> _waitForModeTransition() async {
    final transition = _modeTransitionFuture;
    if (transition != null) await transition;
  }

  Future<void> _startCrossfade(Song nextSong) async {
    await _waitForModeTransition();
    if (_crossfading || _crossfadeDuration <= Duration.zero) return;
    final previousSong = _currentSong;
    final previousHandle = _handle;
    if (previousSong == null ||
        previousHandle == null ||
        !_engine.getIsValidVoiceHandle(previousHandle)) {
      return;
    }
    _crossfading = true;
    _crossfadeNextSong = nextSong;
    _crossfadeAttemptedSongId = previousSong.id;
    try {
      final source = await _engine.loadFile(nextSong.path, mode: LoadMode.disk);
      if (!_crossfading || !_playing || _currentSong?.id != previousSong.id) {
        await _engine.disposeSource(source);
        _crossfading = false;
        _crossfadeNextSong = null;
        return;
      }
      final nextHandle = await _playSource(source, volume: 0);
      final targetVolume = _spatialAudioEngine.targetVoiceVolume(
        baseVolume: _volume,
        phase: _spatialAudioEngine.phase,
        depth: _spatialDepth,
      );
      _crossfadeSource = source;
      _crossfadeHandle = nextHandle;
      _crossfadeFilterPlan = activeSpatialFilterPlan;
      _engine.setVolume(nextHandle, 0);
      _engine.fadeVolume(previousHandle, 0, _crossfadeDuration);
      _engine.fadeVolume(nextHandle, targetVolume, _crossfadeDuration);
      _crossfadeTimer = Timer(_crossfadeDuration, () {
        unawaited(_finishCrossfade(previousSong, nextSong, source, nextHandle));
      });
    } catch (error) {
      _crossfading = false;
      _crossfadeNextSong = null;
      onPlaybackError?.call(nextSong, error);
      _requestPendingModeTransition();
    }
  }

  Future<void> _finishCrossfade(
    Song previousSong,
    Song nextSong,
    AudioSource source,
    SoundHandle handle,
  ) async {
    if (!_crossfading || _currentSong?.id != previousSong.id) return;
    _flushListenTime();
    final previousHandle = _handle;
    final previousSource = _audioSource;
    _handle = handle;
    _audioSource = source;
    _crossfadeHandle = null;
    _crossfadeSource = null;
    _crossfadeNextSong = null;
    _crossfadeTimer = null;
    _voiceFilterPlan = _crossfadeFilterPlan;
    _crossfadeFilterPlan = null;
    _currentSong = nextSong;
    _queueIndex = _queue.indexWhere((song) => song.id == nextSong.id);
    _duration = nextSong.duration;
    _position = _engine.getPosition(handle);
    _listenAccumulator.resetPosition(_position);
    _playCountEligible = true;
    _playCountCounted = false;
    _playCountAccumulated = Duration.zero;
    _playCountLastPosition = _position;
    _songController.add(nextSong);
    onSongChanged?.call(nextSong);
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    _publishPosition(force: true);
    if (previousHandle != null &&
        _engine.getIsValidVoiceHandle(previousHandle)) {
      await _engine.stop(previousHandle);
    }
    if (previousSource != null) await _engine.disposeSource(previousSource);
    _crossfading = false;
    _refreshLeastPlayedNextCandidate();
    onStateChanged?.call();
    _requestPendingModeTransition();
  }

  Future<void> _cancelCrossfade() async {
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    final handle = _crossfadeHandle;
    _crossfadeHandle = null;
    if (handle != null && _engine.getIsValidVoiceHandle(handle)) {
      await _engine.stop(handle);
    }
    final source = _crossfadeSource;
    _crossfadeSource = null;
    _crossfadeNextSong = null;
    _crossfadeFilterPlan = null;
    if (source != null && _initialized) await _engine.disposeSource(source);
    if (_crossfading) {
      final current = _handle;
      if (current != null && _engine.getIsValidVoiceHandle(current)) {
        _engine.setVolume(current, _volume);
      }
    }
    _crossfading = false;
  }

  Future<void> _recordPlayCount(Song song) {
    if (_playCountCounted && song.id == _currentSong?.id) {
      return Future<void>.value();
    }
    _playCountCounted = true;
    final write = _writePlayCount(song);
    _playCountWrites.add(write);
    unawaited(
      write.then<void>(
        (_) {
          _playCountWrites.remove(write);
        },
        onError: (Object error, StackTrace stackTrace) {
          _playCountWrites.remove(write);
        },
      ),
    );
    return write;
  }

  Future<void> _writePlayCount(Song song) async {
    try {
      await _incrementPlayCount(song);
    } catch (error) {
      final callback = onPlayCountError;
      if (callback == null) rethrow;
      callback(song, error);
    }
  }

  Future<void> _incrementPlayCount(Song song) async {
    await _repository.incrementPlayCount(song);
    final updated = song.copyWith(playCount: song.playCount + 1);
    updateSong(updated);
    await onPlayCountChanged?.call(updated);
    _refreshLeastPlayedNextCandidate();
  }

  Future<void> setCatalog(List<Song> songs) async {
    _catalog = List.of(songs);
  }

  void updateSong(Song song) {
    updateSongs([song]);
  }

  void updateSongs(Iterable<Song> songs) {
    final replacements = {for (final song in songs) song.id: song};
    if (replacements.isEmpty) return;
    _replaceSongs(_catalog, replacements);
    _replaceSongs(_queue, replacements);
    _replaceSongs(_cycleSongs, replacements);
    final current = _currentSong;
    final updated = current == null ? null : replacements[current.id];
    if (updated == null) return;
    _currentSong = updated;
    _songController.add(updated);
    onSongChanged?.call(updated);
  }

  void _replaceSongs(List<Song> songs, Map<int, Song> replacements) {
    for (var index = 0; index < songs.length; index++) {
      final replacement = replacements[songs[index].id];
      if (replacement != null) songs[index] = replacement;
    }
  }

  void setRepeatMode(RepeatMode mode) {
    if (mode != RepeatMode.off && _crossfading) {
      unawaited(_cancelCrossfade());
    }
    _repeatMode = mode;
    _repeatOnceReplayPending = false;
    final handle = _handle;
    if (handle != null && _engine.getIsValidVoiceHandle(handle)) {
      _engine.setLooping(handle, _shouldLoopCurrentVoice);
    }
    onStateChanged?.call();
  }

  void _cancelOnceRepeat() {
    if (_repeatMode == RepeatMode.once) setRepeatMode(RepeatMode.off);
  }

  bool get _shouldLoopCurrentVoice =>
      _repeatMode == RepeatMode.forever ||
      (_repeatMode == RepeatMode.once && !_repeatOnceReplayPending);

  Future<void> setSpatialSettings({
    required int rotationSeconds,
    required double radius,
    OutputProfile outputProfile = OutputProfile.auto,
    SpatialPattern pattern = SpatialPattern.orbit,
    double depth = 1.0,
    double warmthDb = 0.0,
    double panWidth = 0.85,
    CarSeatPosition carSeatPosition = CarSeatPosition.center,
    double liveSpaceWidth = 0.75,
    double liveSpaceDepth = 0.55,
    double liveSpaceSpeed = 1.0,
    LiveSpaceRoomPreset liveSpacePreset = LiveSpaceRoomPreset.liveHall,
  }) async {
    if (rotationSeconds < 1 || rotationSeconds > 120) {
      throw ArgumentError.value(rotationSeconds, 'rotationSeconds');
    }
    if (!radius.isFinite || radius < 0.1 || radius > 20) {
      throw ArgumentError.value(radius, 'radius');
    }
    if (!panWidth.isFinite || panWidth < 0 || panWidth > 1) {
      throw ArgumentError.value(panWidth, 'panWidth');
    }
    if (!liveSpaceWidth.isFinite || liveSpaceWidth < 0 || liveSpaceWidth > 1) {
      throw ArgumentError.value(liveSpaceWidth, 'liveSpaceWidth');
    }
    if (!liveSpaceDepth.isFinite || liveSpaceDepth < 0 || liveSpaceDepth > 1) {
      throw ArgumentError.value(liveSpaceDepth, 'liveSpaceDepth');
    }
    if (!liveSpaceSpeed.isFinite ||
        liveSpaceSpeed < 0.75 ||
        liveSpaceSpeed > 1.25) {
      throw ArgumentError.value(liveSpaceSpeed, 'liveSpaceSpeed');
    }
    final previousSpeed = playbackSpeed;
    _orbitRadius = radius;
    _outputProfile = outputProfile;
    _spatialPattern = pattern;
    _spatialDepth = depth.clamp(0.0, 1.0);
    _liveSpaceWidth = liveSpaceWidth;
    _liveSpaceDepth = liveSpaceDepth;
    _liveSpaceSpeed = liveSpaceSpeed.clamp(0.75, 1.25);
    _liveSpacePreset = liveSpacePreset;
    _spatialAudioEngine.setWarmth(warmthDb);
    _spatialAudioEngine.setProfile(
      _outputProfile,
      pattern: _spatialPattern,
      rotationSeconds: rotationSeconds.toDouble(),
      panWidth: panWidth,
      carSeatPosition: carSeatPosition,
      preservePhase: _eightDEnabled && _playing,
    );
    _spatialAudioEngine.setLiveSpaceTuning(
      width: _liveSpaceWidth,
      depth: _liveSpaceDepth,
      preset: _liveSpacePreset,
    );
    if (_playing && previousSpeed != playbackSpeed) {
      onPositionDiscontinuity?.call();
    }
    if (_eightDEnabled) {
      _applySpatialVoiceImmediately(_handle, _audioSource, force: true);
      if (_crossfading) {
        _applySpatialVoiceImmediately(
          _crossfadeHandle,
          _crossfadeSource,
          force: true,
        );
      }
    }
    if (_playing && _eightDEnabled) _startSpatialRotation();
    if (_liveSpaceEnabled) {
      _spatialTimer?.cancel();
      _applySpatialVoiceImmediately(_handle, _audioSource, force: true);
      if (_crossfading) {
        _applySpatialVoiceImmediately(
          _crossfadeHandle,
          _crossfadeSource,
          force: true,
        );
      }
    }
  }

  Future<void> setCrossfadeDuration(Duration duration) async {
    if (duration.isNegative || duration > const Duration(seconds: 12)) {
      throw ArgumentError.value(duration, 'duration');
    }
    _crossfadeDuration = duration;
  }

  void _syncSpatialEngineState() {
    try {
      _spatialAudioEngine.setEnabled(_eightDEnabled);
      _spatialAudioEngine.setLiveSpaceEnabled(_liveSpaceEnabled);
      if (!_playing) _spatialAudioEngine.pauseRotation();
    } on Object catch (_) {
      // In headless unit tests where native audio FFI is not loaded
    }
  }

  void restorePlayerState(PlayerState? state, {Set<String>? availableMoods}) {
    if (state == null) return;
    // Khôi phục vị trí nhưng chờ người dùng bấm phát.
    _selectedMoods = Set.of(state.selectedMoods);
    if (availableMoods != null) {
      _selectedMoods.removeWhere((mood) => !availableMoods.contains(mood));
    }
    _shuffleMode =
        state.shuffleMode == ShuffleMode.mood && _selectedMoods.isEmpty
            ? ShuffleMode.off
            : state.shuffleMode;
    _eightDEnabled = state.isEightDEnabled;
    _liveSpaceEnabled = state.isLiveSpaceEnabled && !_eightDEnabled;
    _syncSpatialEngineState();
    final songsById = {for (final song in _catalog) song.id: song};
    _queue = state.queueSongIds
        .map((id) => songsById[id])
        .whereType<Song>()
        .toList();
    _currentSong = songsById[state.currentSongId];
    if (_currentSong != null &&
        !_queue.any((song) => song.id == _currentSong!.id)) {
      _queue.insert(0, _currentSong!);
    }
    _queueIndex = _currentSong == null
        ? -1
        : _queue.indexWhere((song) => song.id == _currentSong!.id);
    _leastPlayedHistory
      ..clear()
      ..addAll(_queue.take(_queueIndex < 0 ? 0 : _queueIndex));
    _duration = _currentSong?.duration ?? Duration.zero;
    _position = _boundedPosition(Duration(milliseconds: state.positionMs));
    _restoredFromState = _currentSong != null && _position > Duration.zero;
    _playCountEligible = false;
    _playCountCounted = false;
    _playCountAccumulated = Duration.zero;
    _playCountLastPosition = _position;
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    onSongChanged?.call(_currentSong);
    _publishPosition(force: true);
    _songController.add(_currentSong);
    onStateChanged?.call();
  }

  void setSleepAtTrackEnd(bool enabled) {
    _sleepAtTrackEnd = enabled;
    if (!enabled && !_playing) {
      _scheduleAudioDeinit();
    }
  }

  void setSleepTimerActive(bool active) {
    if (!active && !_playing) {
      _scheduleAudioDeinit();
    }
  }

  Future<void> playFrom(List<Song> songs, Song selected) async {
    if (songs.isEmpty) return;
    final selectedIndex = songs.indexWhere((song) => song.id == selected.id);
    if (selectedIndex < 0) {
      throw ArgumentError('Selected song is not in the playlist.');
    }
    _cycleSongs = List.of(songs);
    _leastPlayedHistory.clear();
    var startingQueue = List<Song>.of(songs);
    var initialIndex = selectedIndex;
    if (_shuffleMode == ShuffleMode.uniform) {
      final remaining = songs.where((song) => song.id != selected.id).toList();
      startingQueue = [selected, ...fisherYatesShuffle(remaining, _random)];
      initialIndex = 0;
    } else if (_shuffleMode == ShuffleMode.mood) {
      startingQueue = songsForMoodShuffle(
        _catalog,
        _selectedMoods,
        _random,
        currentSong: selected,
      );
      initialIndex = 0;
    } else if (_shuffleMode == ShuffleMode.leastPlayed) {
      startingQueue = _leastPlayedQueue(selected);
      initialIndex = 0;
    }
    await _setQueue(startingQueue, initialIndex);
  }

  Future<void> setShuffleMode(
    ShuffleMode mode, {
    Set<String> selectedMoods = const {},
  }) async {
    if (mode == ShuffleMode.mood && selectedMoods.isEmpty) {
      throw ArgumentError('Select at least one mood for mood shuffle.');
    }

    _shuffleMode = mode;
    _selectedMoods = Set.of(selectedMoods);
    onStateChanged?.call();
    final current = _currentSong;
    if (current == null) return;

    final history = _queue.take(_queueIndex < 0 ? 0 : _queueIndex).toList();
    if (mode == ShuffleMode.leastPlayed && history.isEmpty) {
      history.addAll(_leastPlayedHistory);
    }
    if (mode == ShuffleMode.leastPlayed) {
      _replaceQueueKeepingCurrent(
        _leastPlayedQueue(current, history: history),
        preferredIndex: history.length,
      );
    } else if (mode == ShuffleMode.uniform) {
      final source = _cycleSongs.isEmpty ? _catalog : _cycleSongs;
      final remaining = source.where((song) => song.id != current.id).toList();
      _replaceQueueKeepingCurrent(
        [current, ...fisherYatesShuffle(remaining, _random)],
      );
    } else if (mode == ShuffleMode.mood) {
      _replaceQueueKeepingCurrent(
        songsForMoodShuffle(
          _catalog,
          _selectedMoods,
          _random,
          currentSong: current,
        ),
      );
    } else {
      final regularQueue = List<Song>.of(_catalog);
      final index = regularQueue.indexWhere((song) => song.id == current.id);
      if (index >= 0) {
        _replaceQueueKeepingCurrent(regularQueue);
      } else {
        _replaceQueueKeepingCurrent([current, ...regularQueue]);
      }
    }
    _leastPlayedHistory
      ..clear()
      ..addAll(history);
    onStateChanged?.call();
  }

  void _replaceQueueKeepingCurrent(
    List<Song> songs, {
    int? preferredIndex,
  }) {
    final current = _currentSong;
    if (current == null) return;
    final queue = List<Song>.of(songs);
    final hasPreferredCurrent = preferredIndex != null &&
        preferredIndex >= 0 &&
        preferredIndex < queue.length &&
        queue[preferredIndex].id == current.id;
    var index = hasPreferredCurrent
        ? preferredIndex
        : queue.lastIndexWhere((song) => song.id == current.id);
    if (index < 0) {
      queue.insert(0, current);
      index = 0;
    }
    _queue = queue;
    _queueIndex = index;
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
  }

  List<Song> _leastPlayedQueue(Song current, {List<Song> history = const []}) {
    final next = weightedLeastPlayedChoice(
      _catalog,
      _random,
      excludingId: current.id,
    );
    _leastPlayedNextCandidateId = next?.id;
    return [...history, current, if (next != null) next];
  }

  void _refreshLeastPlayedNextCandidate() {
    if (_shuffleMode != ShuffleMode.leastPlayed ||
        _crossfading ||
        _currentSong == null ||
        _queueIndex < 0) {
      return;
    }
    if (_queueIndex == _queue.length - 1) {
      final history = _queue.take(_queueIndex).toList();
      final updated = _leastPlayedQueue(_currentSong!, history: history);
      _replaceQueueKeepingCurrent(updated, preferredIndex: history.length);
      _leastPlayedHistory
        ..clear()
        ..addAll(history);
    } else if (_queue.isNotEmpty &&
        _queue.last.id == _leastPlayedNextCandidateId) {
      final next = weightedLeastPlayedChoice(
        _catalog,
        _random,
        excludingId: _currentSong!.id,
      );
      if (next != null) {
        _queue[_queue.length - 1] = next;
        _leastPlayedNextCandidateId = next.id;
        onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
      }
    } else {
      return;
    }
    onStateChanged?.call();
  }

  Future<bool> reconcileMoodTags(
    Set<String> availableMoods, {
    String? oldName,
    String? newName,
  }) async {
    final updated = <String>{};
    for (final mood in _selectedMoods) {
      if (oldName != null && mood.toLowerCase() == oldName.toLowerCase()) {
        if (newName != null && availableMoods.contains(newName)) {
          updated.add(newName);
        }
      } else if (availableMoods.contains(mood)) {
        updated.add(mood);
      }
    }
    _selectedMoods = updated;
    final turnedOff = _shuffleMode == ShuffleMode.mood && updated.isEmpty;
    if (turnedOff) {
      await setShuffleMode(ShuffleMode.off);
    } else if (_shuffleMode == ShuffleMode.mood) {
      await setShuffleMode(ShuffleMode.mood, selectedMoods: updated);
    } else {
      onStateChanged?.call();
    }
    return turnedOff;
  }

  List<Song> _moodSongs() => _catalog
      .where((song) => song.moodTags.any(_selectedMoods.contains))
      .toList();

  Future<void> playSong(Song song, {List<Song>? playlist}) async {
    if (song.id != _currentSong?.id) _cancelOnceRepeat();
    if (_shuffleMode == ShuffleMode.leastPlayed) {
      final history = List<Song>.of(_leastPlayedHistory)
        ..removeWhere((previous) => previous.id == song.id);
      final current = _currentSong;
      if (current != null) {
        history.removeWhere((previous) => previous.id == current.id);
      }
      if (current != null &&
          current.id != song.id &&
          (history.isEmpty || history.last.id != current.id)) {
        history.add(current);
      }
      _leastPlayedHistory
        ..clear()
        ..addAll(history);
      await _setQueue(
        _leastPlayedQueue(song, history: history),
        history.length,
      );
      return;
    }
    final selectedPlaylist =
        _shuffleMode == ShuffleMode.mood ? _moodSongs() : playlist ?? _catalog;
    if (_shuffleMode == ShuffleMode.mood &&
        !selectedPlaylist.any((candidate) => candidate.id == song.id)) {
      selectedPlaylist.insert(0, song);
    }
    await playFrom(
      selectedPlaylist.isEmpty ? [song] : selectedPlaylist,
      song,
    );
  }

  Future<void> _setQueue(List<Song> songs, int index) async {
    if (songs.isEmpty) return;
    if (index < 0 || index >= songs.length) {
      throw RangeError.index(index, songs, 'index');
    }
    await initialize();
    _queue = List.of(songs);
    _queueIndex = index;
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    onStateChanged?.call();
    await _startSong(_queue[index]);
  }

  Future<void> _startSong(
    Song song, {
    Duration initialPosition = Duration.zero,
    bool startPaused = false,
    bool countPlay = true,
  }) async {
    await _waitForModeTransition();
    _cancelAudioDeinitTimer();
    _flushListenTime();
    _playCountEligible = false;
    await _cancelCrossfade();
    _modeTransitionPending = false;
    var candidate = song;
    var startPosition = initialPosition;
    while (true) {
      await _stopCurrentSource(markPaused: false);
      _currentSong = candidate;
      _restoredFromState = false;
      _crossfadeAttemptedSongId = null;
      _songController.add(candidate);
      _duration = candidate.duration;
      _position = _boundedPosition(startPosition);
      _listenAccumulator.resetPosition(_position);
      _playCountEligible = countPlay;
      _playCountCounted = false;
      _playCountAccumulated = Duration.zero;
      _playCountLastPosition = _position;
      _completing = false;
      onSongChanged?.call(candidate);
      _publishPosition(force: true);

      if (!startPaused) await _setAudioSessionActive(true);
      late final AudioSource source;
      try {
        source = await _engine.loadFile(candidate.path, mode: LoadMode.disk);
      } on SoLoudFileNotFoundException catch (error) {
        final next = await _handleUnavailableSong(candidate, error);
        if (next == null) return;
        candidate = next;
        startPosition = Duration.zero;
        continue;
      } on SoLoudFileLoadFailedException catch (error) {
        final next = await _handleUnavailableSong(candidate, error);
        if (next == null) return;
        candidate = next;
        startPosition = Duration.zero;
        continue;
      }
      _audioSource = source;
      try {
        final handle = await _playSource(
          source,
          volume: _volume,
          paused: startPaused,
        );
        _handle = handle;
        _voiceFilterPlan = activeSpatialFilterPlan;
        if (_shouldLoopCurrentVoice) {
          _engine.setLooping(handle, true);
        }
        if (_position > Duration.zero) _engine.seek(handle, _position);
        if (!startPaused) {
          _setPlaying(true);
          if (_eightDEnabled) _startSpatialRotation();
        }
        _publishPosition(force: true);
        onStateChanged?.call();
      } catch (error) {
        await _stopCurrentSource(markPaused: false);
        _setPlaying(false);
        onPlaybackError?.call(candidate, error);
        await _setAudioSessionActive(false);
        rethrow;
      }
      return;
    }
  }

  Future<Song?> _handleUnavailableSong(Song song, Object error) async {
    _setPlaying(false);
    if (!await _repository.hasAudioPermission()) {
      onPlaybackError?.call(
        song,
        StateError(
            'Quyền truy cập âm thanh đã mất. Hãy cấp quyền rồi thử lại.'),
      );
      await _setAudioSessionActive(false);
      return null;
    }

    onPlaybackError?.call(song, error);
    await _repository.deleteSong(song);
    _catalog.removeWhere((item) => item.id == song.id);
    _cycleSongs.removeWhere((item) => item.id == song.id);
    final failedIndex = _queue.indexWhere((item) => item.id == song.id);
    _queue.removeWhere((item) => item.id == song.id);

    if (_queue.isEmpty) {
      List<Song> fallback;
      if (_shuffleMode == ShuffleMode.leastPlayed) {
        final next = weightedLeastPlayedChoice(
          _catalog,
          _random,
          excludingId: song.id,
        );
        fallback = next == null ? [] : [next];
      } else if (_shuffleMode == ShuffleMode.mood) {
        fallback = fisherYatesShuffle(_moodSongs(), _random);
      } else {
        final source =
            _shuffleMode == ShuffleMode.uniform && _cycleSongs.isNotEmpty
                ? _cycleSongs
                : _catalog;
        fallback = source.where((item) => item.id != song.id).toList();
        if (_shuffleMode == ShuffleMode.uniform) {
          fallback = fisherYatesShuffle(fallback, _random);
        }
      }
      if (fallback.isEmpty) {
        _queueIndex = -1;
        _currentSong = null;
        _position = Duration.zero;
        _duration = Duration.zero;
        _songController.add(null);
        onSongChanged?.call(null);
        onQueueChanged?.call(const [], -1);
        await _setAudioSessionActive(false);
        onStateChanged?.call();
        return null;
      }
      _queue = fallback;
      _queueIndex = 0;
    } else {
      _queueIndex = failedIndex.clamp(0, _queue.length - 1).toInt();
    }
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    onStateChanged?.call();
    return _queue[_queueIndex];
  }

  Future<void> play() => _runPlaybackOperation(_play);

  Future<void> _play() async {
    if (_taskRemoved) return;
    await _waitForModeTransition();
    _cancelAudioDeinitTimer();
    await _waitForAudioDeinit();
    final handle = _handle;
    if (handle == null || !_engine.getIsValidVoiceHandle(handle)) {
      final source = _audioSource;
      if (source == null) {
        final song = _currentSong;
        if (song != null) {
          final resumeWatch = Stopwatch()..start();
          await _setAudioSessionActive(true);
          await initialize();
          final suppressPlayCount = _resumeWithoutPlayCount ||
              (_restoredFromState && _position > Duration.zero);
          _restoredFromState = false;
          _resumeWithoutPlayCount = false;
          await _startSong(
            song,
            initialPosition: _position,
            countPlay: !suppressPlayCount,
          );
          _logAudioResumeDuration(resumeWatch);
        }
        return;
      }
      await _setAudioSessionActive(true);
      await initialize();
      _position = Duration.zero;
      _completing = false;
      _publishPosition(force: true);
      _handle = await _playSource(source, volume: _volume);
      _voiceFilterPlan = activeSpatialFilterPlan;
      if (_shouldLoopCurrentVoice) {
        _engine.setLooping(_handle!, true);
      }
    } else {
      await _setAudioSessionActive(true);
      await initialize();
      _engine.setLooping(handle, _shouldLoopCurrentVoice);
      _engine.setPause(handle, false);
    }
    _setPlaying(true);
    if (_eightDEnabled) {
      _startSpatialRotation();
    }
  }

  Future<void> pause() => _runPlaybackOperation(_pause);

  Future<void> _pause() async {
    await _waitForModeTransition();
    await _cancelCrossfade();
    if (_modeTransitionPending) {
      _modeTransitionPending = false;
      await _requestSpatialModeTransition();
    }
    final handle = _handle;
    if (handle != null && _engine.getIsValidVoiceHandle(handle)) {
      _engine.setPause(handle, true);
      _position = _engine.getPosition(handle);
      if (_position > _playCountLastPosition) {
        _accumulatePlayCount(_position - _playCountLastPosition);
      }
      _playCountLastPosition = _position;
      _accumulateListenPosition(_position);
      _publishPosition(force: true);
    }
    _flushListenTime();
    _spatialTimer?.cancel();
    _setPlaying(false);
    if (_uiActive) {
      await _setAudioSessionActive(false);
    } else {
      await _releaseAudioResources(forceSessionDeactivation: true);
    }
  }

  Future<void> pauseAndReleaseAudio() =>
      _runPlaybackOperation(_pauseAndReleaseAudio);

  Future<void> _pauseAndReleaseAudio() async {
    await _pause();
    await _releaseAudioResources();
  }

  Future<void> stop() async {
    await _waitForModeTransition();
    _flushListenTime();
    _playCountEligible = false;
    await _stopCurrentSource();
    _position = Duration.zero;
    _publishPosition(force: true);
    if (_uiActive) {
      await _setAudioSessionActive(false);
      _scheduleAudioDeinit();
    } else {
      await _releaseAudioResources();
    }
  }

  Future<void> shutdownForTaskRemoval() {
    _taskRemoved = true;
    return _runPlaybackOperation(_shutdownForTaskRemoval);
  }

  Future<void> _shutdownForTaskRemoval() async {
    await _waitForModeTransition();
    _captureCurrentPosition();
    _flushListenTime();
    try {
      final handle = _handle;
      if (handle != null && _engine.getIsValidVoiceHandle(handle)) {
        _engine.setPause(handle, true);
      }
      _setPlaying(false);
      _playCountEligible = false;
      _resumeWithoutPlayCount = _currentSong != null;
      await onPersistPlayerState?.call();
      await _flushPendingPlaybackWrites();
      await onTaskRemovalCleanup?.call();
    } finally {
      _cancelAudioDeinitTimer();
      _positionTimer?.cancel();
      _positionTimer = null;
      _spatialTimer?.cancel();
      _spatialTimer = null;
      _crossfadeTimer?.cancel();
      _crossfadeTimer = null;
      await _releaseAudioResources(forceSessionDeactivation: true);
    }
  }

  Future<void> togglePlayback() => _playing ? pause() : play();

  Future<void> seek(Duration position) async {
    await _waitForModeTransition();
    _cancelAudioDeinitTimer();
    await _cancelCrossfade();
    if (_modeTransitionPending) {
      _modeTransitionPending = false;
      await _requestSpatialModeTransition();
    }
    _flushListenTime();
    final bounded = position < Duration.zero
        ? Duration.zero
        : position > _duration
            ? _duration
            : position;
    await _waitForAudioDeinit();
    final handle = _handle;
    if (handle == null || !_engine.getIsValidVoiceHandle(handle)) {
      final song = _currentSong;
      if (song == null) return;
      await initialize();
      await _startSong(
        song,
        initialPosition: bounded,
        startPaused: !_playing,
        countPlay: _playCountEligible && !_playCountCounted,
      );
      _listenAccumulator.resetPosition(bounded);
      onPositionDiscontinuity?.call();
      return;
    }
    _engine.seek(handle, bounded);
    _position = bounded;
    _playCountLastPosition = bounded;
    if (bounded >= _duration) _playCountEligible = false;
    _listenAccumulator.resetPosition(bounded);
    _publishPosition(force: true);
    onPositionDiscontinuity?.call();
    onStateChanged?.call();
  }

  Future<void> next() async {
    _cancelOnceRepeat();
    await _cancelCrossfade();
    if (_queue.isEmpty) return;
    if (_shuffleMode == ShuffleMode.mood && _queueIndex + 1 >= _queue.length) {
      final current = _currentSong;
      final remaining = _moodSongs()
        ..removeWhere((song) => song.id == current?.id);
      final shuffled = fisherYatesShuffle(remaining, _random);
      if (shuffled.isNotEmpty) {
        await _setQueue(
          [...shuffled, if (current != null) current],
          0,
        );
      } else if (current != null) {
        await _setQueue([current], 0);
      }
      return;
    }
    if (_queueIndex + 1 < _queue.length) {
      _queueIndex++;
      onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
      await _startSong(_queue[_queueIndex]);
      _refreshLeastPlayedNextCandidate();
    } else if (_shuffleMode == ShuffleMode.leastPlayed) {
      final current = _currentSong;
      final next = weightedLeastPlayedChoice(
        _catalog,
        _random,
        excludingId: current?.id,
      );
      if (next != null) {
        final history = _queue.take(_queueIndex < 0 ? 0 : _queueIndex + 1);
        await _setQueue([...history, next], history.length);
      }
    } else if (_shuffleMode == ShuffleMode.uniform) {
      await _startNextShuffleCycle();
    }
  }

  Future<void> previous() async {
    _cancelOnceRepeat();
    await _cancelCrossfade();
    if (_position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
    } else if (_queueIndex > 0) {
      _queueIndex--;
      onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
      await _startSong(_queue[_queueIndex]);
    } else if (_currentSong != null) {
      await seek(Duration.zero);
    }
  }

  Future<void> skipToQueueItem(int index) async {
    await _cancelCrossfade();
    if (index < 0 || index >= _queue.length) return;
    if (_queue[index].id != _currentSong?.id) _cancelOnceRepeat();
    _queueIndex = index;
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    await _startSong(_queue[index]);
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    if (newIndex < 0 || newIndex >= _queue.length) return;
    await _cancelCrossfade();
    final current = _currentSong;
    final moved = _queue.removeAt(oldIndex);
    if (newIndex > oldIndex) newIndex--;
    _queue.insert(newIndex, moved);
    _queueIndex = current == null
        ? -1
        : _queue.indexWhere((song) => song.id == current.id);
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    onStateChanged?.call();
  }

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= _queue.length) return;
    await _cancelCrossfade();
    final removed = _queue[index];
    final removedCurrent = removed.id == _currentSong?.id;
    _queue.removeAt(index);
    if (_queue.isEmpty) {
      _queueIndex = -1;
      _currentSong = null;
      _position = Duration.zero;
      _duration = Duration.zero;
      await _stopCurrentSource();
      _songController.add(null);
      onSongChanged?.call(null);
      onQueueChanged?.call(const [], -1);
      onStateChanged?.call();
      return;
    }
    if (removedCurrent) {
      _cancelOnceRepeat();
      _queueIndex = index.clamp(0, _queue.length - 1).toInt();
      onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
      await _startSong(_queue[_queueIndex]);
      return;
    }
    if (index < _queueIndex) _queueIndex--;
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    onStateChanged?.call();
  }

  Future<void> playNext(Song song) async {
    await _cancelCrossfade();
    if (_queue.isEmpty || _queueIndex < 0) {
      await _setQueue([song], 0);
      return;
    }
    final current = _currentSong!;
    _queue.removeWhere((queued) => queued.id == song.id);
    _queueIndex = _queue.indexWhere((queued) => queued.id == current.id);
    final insertionIndex = _queueIndex + 1;
    _queue.insert(insertionIndex, song);
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    onStateChanged?.call();
  }

  Future<void> playQueue() async {
    if (_queue.isEmpty) return;
    if (_queueIndex < 0 || _queueIndex >= _queue.length) _queueIndex = 0;
    if (_queue[_queueIndex].id != _currentSong?.id) _cancelOnceRepeat();
    await _startSong(_queue[_queueIndex]);
  }

  Future<void> _startNextShuffleCycle() async {
    final previous = _currentSong;
    final source = _cycleSongs.isEmpty ? _catalog : _cycleSongs;
    final remaining = source.where((song) => song.id != previous?.id).toList();
    final nextCycle = fisherYatesShuffle(remaining, _random);
    if (previous != null) nextCycle.add(previous);
    if (nextCycle.isNotEmpty) await _setQueue(nextCycle, 0);
  }

  Future<void> _handleTrackCompleted() async {
    if (_completing) return;
    _completing = true;
    final completed = _currentSong;
    final decision = decideAfterCompletion(
      _repeatMode,
      sleepAtTrackEnd: _sleepAtTrackEnd,
      onceReplayAlreadyStarted: _repeatOnceReplayPending,
    );
    if (decision == RepeatDecision.pause) {
      if (_repeatMode == RepeatMode.once) setRepeatMode(RepeatMode.off);
      final handle = _handle;
      if (handle != null && _engine.getIsValidVoiceHandle(handle)) {
        _engine.setLooping(handle, false);
        _position = _duration;
      }
      await pause();
      _completing = false;
      return;
    }
    if (decision == RepeatDecision.replayAndKeep) {
      if (completed != null) await _startSong(completed);
      _completing = false;
      return;
    }
    if (decision == RepeatDecision.replayAndResetToOff) {
      _repeatOnceReplayPending = true;
      if (completed != null) await _startSong(completed);
      _completing = false;
      return;
    }
    if (_repeatMode == RepeatMode.once && _repeatOnceReplayPending) {
      setRepeatMode(RepeatMode.off);
    }
    if (_queueIndex + 1 < _queue.length) {
      _queueIndex++;
      onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
      await _startSong(_queue[_queueIndex]);
      _refreshLeastPlayedNextCandidate();
    } else if (_shuffleMode == ShuffleMode.leastPlayed) {
      final nextSong = weightedLeastPlayedChoice(
        _catalog,
        _random,
        excludingId: completed?.id,
      );
      if (nextSong != null) {
        final history = _queue.take(_queueIndex + 1).toList();
        await _setQueue([...history, nextSong], history.length);
      } else {
        await pause();
      }
    } else if (_shuffleMode == ShuffleMode.uniform) {
      await _startNextShuffleCycle();
    } else if (_shuffleMode == ShuffleMode.mood) {
      final previous = _currentSong;
      final remaining = _moodSongs()
        ..removeWhere((song) => song.id == previous?.id);
      final nextCycle = fisherYatesShuffle(remaining, _random);
      if (previous != null) nextCycle.add(previous);
      if (nextCycle.isNotEmpty) {
        await _setQueue(nextCycle, 0);
      } else {
        await pause();
      }
    } else {
      await pause();
    }
    _completing = false;
  }

  void _updatePosition() {
    final handle = _handle;
    if (!_initialized || handle == null) {
      return;
    }
    if (_crossfading) {
      final nextHandle = _crossfadeHandle;
      final nextSource = _crossfadeSource;
      final nextSong = _crossfadeNextSong;
      final previousSong = _currentSong;
      if (_engine.getIsValidVoiceHandle(handle)) return;
      if (nextHandle != null &&
          nextSource != null &&
          nextSong != null &&
          previousSong != null &&
          _engine.getIsValidVoiceHandle(nextHandle)) {
        _crossfadeTimer?.cancel();
        unawaited(
          _finishCrossfade(
            previousSong,
            nextSong,
            nextSource,
            nextHandle,
          ),
        );
      } else {
        unawaited(_cancelCrossfade());
      }
      return;
    }
    if (!_engine.getIsValidVoiceHandle(handle)) {
      if (_modeTransitionFuture != null) return;
      if (_playing && !_completing) {
        if (_duration > _playCountLastPosition) {
          _accumulatePlayCount(_duration - _playCountLastPosition);
        }
        _playCountLastPosition = _duration;
        _position = _duration;
        _recordShortTrackPlayCount();
        _publishPosition();
        unawaited(_handleTrackCompleted());
      }
      return;
    }
    final previousPosition = _position;
    _position = _engine.getPosition(handle);
    final countPreviousPosition = _playCountLastPosition;
    final crossedLoopBoundary = _repeatMode != RepeatMode.off &&
        _engine.getLooping(handle) &&
        previousPosition.inMicroseconds > _duration.inMicroseconds ~/ 2 &&
        _position.inMicroseconds < _duration.inMicroseconds ~/ 2;
    if (crossedLoopBoundary) {
      final song = _currentSong;
      _accumulatePlayCount(_duration - countPreviousPosition);
      final listenedAfterLoop = _duration - previousPosition + _position;
      _recordListenTime(_listenAccumulator.addElapsed(listenedAfterLoop), song);
      _listenAccumulator.resetPosition(_position);
      _recordLoopCompletion(song);
      if (_sleepAtTrackEnd) {
        if (_repeatMode == RepeatMode.once) setRepeatMode(RepeatMode.off);
        _engine.setLooping(handle, false);
        _position = _duration;
        _publishPosition();
        unawaited(pause());
        return;
      }
      if (_repeatMode == RepeatMode.once && !_repeatOnceReplayPending) {
        _repeatOnceReplayPending = true;
        _engine.setLooping(handle, false);
      }
      _playCountEligible = true;
      _playCountCounted = false;
      _playCountAccumulated = Duration.zero;
      _accumulatePlayCount(_position);
      _playCountLastPosition = _position;
      _publishPosition(force: true);
      onPositionDiscontinuity?.call();
    }
    if (!crossedLoopBoundary && _position > countPreviousPosition) {
      _accumulatePlayCount(_position - countPreviousPosition);
    }
    _playCountLastPosition = _position;
    if (_crossfadeDuration > Duration.zero &&
        _repeatMode == RepeatMode.off &&
        !_sleepAtTrackEnd &&
        _queueIndex + 1 < _queue.length &&
        _crossfadeAttemptedSongId != _currentSong?.id &&
        _duration - _position <= _crossfadeDuration * playbackSpeed &&
        _duration > _position) {
      unawaited(_startCrossfade(_queue[_queueIndex + 1]));
    }
    if (_playing) _accumulateListenPosition(_position);
    if (_duration > Duration.zero && _position >= _duration && !_completing) {
      _recordShortTrackPlayCount();
      unawaited(_handleTrackCompleted());
      return;
    }
    _publishPosition();
  }

  void _recordLoopCompletion(Song? song) {
    if (song == null || song.duration >= const Duration(seconds: 3)) return;
    _recordShortTrackPlayCount();
  }

  void _accumulatePlayCount(Duration elapsed) {
    if (!_playCountEligible || _playCountCounted || elapsed <= Duration.zero) {
      return;
    }
    _playCountAccumulated += elapsed;
    if (_playCountAccumulated >= const Duration(seconds: 3)) {
      final song = _currentSong;
      if (song != null) unawaited(_recordPlayCount(song));
    }
  }

  void _recordShortTrackPlayCount() {
    if (!_playCountEligible ||
        _playCountCounted ||
        _playCountAccumulated <= Duration.zero ||
        _duration <= Duration.zero ||
        _duration >= const Duration(seconds: 3)) {
      return;
    }
    final song = _currentSong;
    if (song != null) unawaited(_recordPlayCount(song));
  }

  void _publishPosition({bool force = false}) {
    if (_uiActive || force) _positionController.add(_position);
    onPositionChanged?.call(_position, _duration);
  }

  void setUiActive(bool active) {
    if (_uiActive == active) return;
    _uiActive = active;
    if (active) {
      _publishPosition(force: true);
    } else if (!_playing) {
      _captureCurrentPosition();
      _flushListenTime();
      _cancelAudioDeinitTimer();
      unawaited(_releaseAudioResources());
    }
  }

  void _accumulateListenPosition(Duration position) {
    _recordListenTime(
      _listenAccumulator.addPosition(position),
      _currentSong,
    );
  }

  void _recordListenTime(Duration listened, Song? song) {
    if (song == null || listened.inSeconds <= 0) return;
    final write = onListenTimeChanged?.call(song, listened);
    if (write == null) return;
    _listenTimeWrites.add(write);
    unawaited(
      write.then<void>(
        (_) {
          _listenTimeWrites.remove(write);
        },
        onError: (Object error, StackTrace stackTrace) {
          _listenTimeWrites.remove(write);
          developer.log(
            'Failed to persist listen time.',
            name: 'NamsApp.PlayerManager',
            error: error,
            stackTrace: stackTrace,
          );
        },
      ),
    );
  }

  void _flushListenTime() {
    final song = _currentSong;
    final handle = _handle;
    if (_playing && handle != null && _engine.getIsValidVoiceHandle(handle)) {
      _position = _engine.getPosition(handle);
      if (_position > _playCountLastPosition) {
        _accumulatePlayCount(_position - _playCountLastPosition);
      } else if (_position < _playCountLastPosition &&
          _duration > _playCountLastPosition) {
        _accumulatePlayCount(_duration - _playCountLastPosition + _position);
      }
      _playCountLastPosition = _position;
      _accumulateListenPosition(_position);
    }
    _recordListenTime(_listenAccumulator.flush(), song);
    _listenAccumulator.resetPosition(_position);
  }

  void flushListenTime() => _flushListenTime();

  Future<void> _flushPendingPlaybackWrites() async {
    if (_playCountWrites.isNotEmpty) {
      await Future.wait(_playCountWrites.toList(growable: false));
    }
    if (_listenTimeWrites.isNotEmpty) {
      await Future.wait(_listenTimeWrites.toList(growable: false));
    }
  }

  Future<void> _runPlaybackOperation(
    Future<void> Function() operation,
  ) {
    final result = _playbackOperation.then((_) => operation());
    _playbackOperation = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        developer.log(
          'Playback operation failed.',
          name: 'NamsApp.PlayerManager',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );
    return result;
  }

  void _captureCurrentPosition() {
    final handle = _handle;
    if (handle == null || !_engine.getIsValidVoiceHandle(handle)) return;
    _position = _engine.getPosition(handle);
    _publishPosition(force: true);
  }

  Duration _boundedPosition(Duration position) {
    if (position < Duration.zero) return Duration.zero;
    return position > _duration ? _duration : position;
  }

  Future<void> setVolume(double volume) async {
    await _waitForModeTransition();
    _volume = volume.clamp(0.0, 1.0).toDouble();
    for (final voice in [
      (_handle, _audioSource),
      (_crossfadeHandle, _crossfadeSource),
    ]) {
      final handle = voice.$1;
      if (handle == null || !_engine.getIsValidVoiceHandle(handle)) continue;
      if (_eightDEnabled) {
        _spatialAudioEngine.applyEightDVoice(
          handle,
          source: voice.$2,
          phase: _spatialAudioEngine.phase,
          depth: _spatialDepth,
          volume: _volume,
        );
      } else if (_liveSpaceEnabled) {
        _spatialAudioEngine.applyLiveSpaceVoice(
          handle,
          source: voice.$2,
          volume: _volume,
        );
      } else {
        _engine.setVolume(handle, _volume);
      }
    }
  }

  Future<void> setSpatialMode({
    required bool eightDEnabled,
    required bool liveSpaceEnabled,
  }) async {
    if (eightDEnabled && liveSpaceEnabled) {
      throw ArgumentError('8D and Live Space cannot be enabled together.');
    }
    final modeChanged = _eightDEnabled != eightDEnabled ||
        _liveSpaceEnabled != liveSpaceEnabled;
    if (!modeChanged) return;
    _eightDEnabled = eightDEnabled;
    _liveSpaceEnabled = liveSpaceEnabled;
    _syncSpatialEngineState();
    final targetPlan = activeSpatialFilterPlan;
    final hasActiveVoice = _handle != null &&
        _engine.getIsValidVoiceHandle(_handle!) &&
        _audioSource != null;
    if (hasActiveVoice) {
      _applySpatialVoiceImmediately(_handle, _audioSource, force: true);
      if (_voiceFilterPlan?.matches(targetPlan) == true) {
        _voiceFilterPlan = targetPlan;
      }
      final crossfadeHandle = _crossfadeHandle;
      if (crossfadeHandle != null &&
          _engine.getIsValidVoiceHandle(crossfadeHandle)) {
        _applySpatialVoiceImmediately(
          crossfadeHandle,
          _crossfadeSource,
          force: true,
        );
        if (_crossfadeFilterPlan?.matches(targetPlan) == true) {
          _crossfadeFilterPlan = targetPlan;
        }
      }
    } else {
      _applyCurrentModeToExistingVoice();
    }
    if (_playing) {
      onPositionDiscontinuity?.call();
    }
    onStateChanged?.call();
    if (eightDEnabled && _playing) {
      _startSpatialRotation();
    } else {
      _spatialTimer?.cancel();
    }
    if (hasActiveVoice && _voiceFilterPlan?.matches(targetPlan) != true) {
      _scheduleSpatialModeTransition();
    }
    _debugValidateSpatialVoice('setSpatialMode');
  }

  Future<void> setEightDEnabled(bool enabled) => setSpatialMode(
        eightDEnabled: enabled,
        liveSpaceEnabled: enabled ? false : _liveSpaceEnabled,
      );

  Future<void> setLiveSpaceEnabled(bool enabled) => setSpatialMode(
        eightDEnabled: enabled ? false : _eightDEnabled,
        liveSpaceEnabled: enabled,
      );

  void _applyCurrentModeToExistingVoice() {
    final handle = _handle;
    if (handle == null || !_engine.getIsValidVoiceHandle(handle)) return;
    _applySpatialVoiceImmediately(handle, _audioSource, force: true);
    final crossfadeHandle = _crossfadeHandle;
    if (crossfadeHandle != null &&
        _engine.getIsValidVoiceHandle(crossfadeHandle)) {
      _applySpatialVoiceImmediately(
        crossfadeHandle,
        _crossfadeSource,
        force: true,
      );
    }
  }

  void _applySpatialVoiceImmediately(
    SoundHandle? handle,
    AudioSource? source, {
    bool force = false,
  }) {
    if (handle == null || !_engine.getIsValidVoiceHandle(handle)) {
      return;
    }
    if (_eightDEnabled) {
      final phase = _spatialAudioEngine.phase;
      final coordinates =
          spatialCoordinatesFor(_spatialAudioEngine.pattern, phase);
      _engine.set3dSourcePosition(
        handle,
        _orbitRadius * coordinates.x,
        _orbitRadius * coordinates.elevation,
        _orbitRadius * coordinates.frontBack,
      );
      _spatialAudioEngine.applyEightDVoice(
        handle,
        source: source,
        phase: phase,
        depth: _spatialDepth,
        volume: _volume,
        force: force,
        updateVolume: !_crossfading,
      );
    } else if (_liveSpaceEnabled) {
      final coordinates = liveSpaceCoordinatesFor(
        _outputProfile,
        room: _liveSpacePreset,
        width: _liveSpaceWidth,
        depth: _liveSpaceDepth,
      );
      _engine.set3dSourcePosition(
        handle,
        coordinates.x,
        coordinates.elevation,
        coordinates.frontBack,
      );
      _spatialAudioEngine.applyLiveSpaceVoice(
        handle,
        source: source,
        volume: _volume,
        force: force,
        updateVolume: !_crossfading,
      );
    } else {
      _spatialAudioEngine.resetVoice(
        handle,
        source: source,
        volume: _crossfading ? _engine.getVolume(handle) : _volume,
      );
    }
    _applyVoiceSpeed(handle);
  }

  void _debugValidateSpatialVoice(String operation) {
    if (!debugSpatialVoiceHealth ||
        !_initialized ||
        !_playing ||
        _crossfading) {
      return;
    }
    final handle = _handle;
    if (handle == null || !_engine.getIsValidVoiceHandle(handle)) {
      developer.log(
        '$operation left the active spatial voice handle invalid.',
        name: 'NamsApp.SpatialAudio',
      );
      return;
    }
    final voiceVolume = _engine.getVolume(handle);
    if (_volume > 0 && voiceVolume <= 0) {
      developer.log(
        '$operation left the active spatial voice at volume 0.',
        name: 'NamsApp.SpatialAudio',
      );
    }
  }

  void _startSpatialRotation() {
    if (!_eightDEnabled || _liveSpaceEnabled || !_playing) return;
    _spatialTimer?.cancel();
    _spatialAudioEngine.resumeRotation();
    if (!_spatialClock.isRunning) _spatialClock.start();
    _spatialTimer = Timer.periodic(
      const Duration(milliseconds: 33),
      (_) {
        _spatialAudioEngine.update(1.0 / 30.0);
        final phase = _spatialAudioEngine.phase;
        final coordinates = spatialCoordinatesFor(
          _spatialAudioEngine.pattern,
          phase,
        );
        final handle = _handle;
        if (handle != null && _engine.getIsValidVoiceHandle(handle)) {
          _engine.set3dSourcePosition(
            handle,
            _orbitRadius * coordinates.x,
            _orbitRadius * coordinates.elevation,
            _orbitRadius * coordinates.frontBack,
          );
          _spatialAudioEngine.applyEightDVoice(
            handle,
            source: _audioSource,
            phase: phase,
            depth: _spatialDepth,
            volume: _volume,
            updateVolume: !_crossfading,
          );
        }
        final crossfadeHandle = _crossfadeHandle;
        if (crossfadeHandle != null &&
            _engine.getIsValidVoiceHandle(crossfadeHandle)) {
          _engine.set3dSourcePosition(
            crossfadeHandle,
            _orbitRadius * coordinates.x,
            _orbitRadius * coordinates.elevation,
            _orbitRadius * coordinates.frontBack,
          );
          _spatialAudioEngine.applyEightDVoice(
            crossfadeHandle,
            source: _crossfadeSource,
            phase: phase,
            depth: _spatialDepth,
            volume: _volume,
            updateVolume: !_crossfading,
          );
        }
      },
    );
  }

  Future<void> _stopCurrentSource({bool markPaused = true}) async {
    await _cancelCrossfade();
    _spatialTimer?.cancel();
    _playCountEligible = false;
    final handle = _handle;
    _handle = null;
    if (handle != null && _engine.getIsValidVoiceHandle(handle)) {
      await _engine.stop(handle);
    }
    final source = _audioSource;
    _audioSource = null;
    _voiceFilterPlan = null;
    if (source != null && _initialized) {
      await _engine.disposeSource(source);
    }
    if (markPaused) _setPlaying(false);
  }

  void _setPlaying(bool playing) {
    if (_playing == playing) return;
    _playing = playing;
    if (playing) {
      if (!_spatialClock.isRunning) _spatialClock.start();
      _positionTimer ??= Timer.periodic(
        const Duration(milliseconds: 200),
        (_) => _updatePosition(),
      );
    } else {
      _spatialClock.stop();
      try {
        _spatialAudioEngine.pauseRotation();
      } on Object catch (_) {
        // In headless unit tests where native audio FFI is not loaded
      }
      _positionTimer?.cancel();
      _positionTimer = null;
      _spatialTimer?.cancel();
      if (_taskRemoved) {
        _cancelAudioDeinitTimer();
      } else if (_uiActive) {
        _scheduleAudioDeinit();
      } else {
        unawaited(_releaseAudioResources());
      }
    }
    _playingController.add(playing);
    onPlayingChanged?.call(playing);
    onStateChanged?.call();
  }

  void _scheduleAudioDeinit() {
    _audioDeinitTimer?.cancel();
    _audioDeinitTimer = null;
    if (_playing || _crossfading) return;
    _audioDeinitTimer = Timer(audioIdleReleaseDelay, () {
      _audioDeinitTimer = null;
      if (_playing || _crossfading) return;
      unawaited(_releaseAudioResources());
    });
  }

  Future<void> _releaseAudioResources({
    bool forceSessionDeactivation = false,
  }) async {
    _cancelAudioDeinitTimer();
    final runningRelease = _audioReleaseFuture;
    if (runningRelease != null) {
      await runningRelease;
      if (forceSessionDeactivation) {
        await _setAudioSessionActive(false, force: true);
      }
      return;
    }

    final completer = Completer<void>();
    _audioDeinitCompleter = completer;
    final release = _performAudioRelease(
      forceSessionDeactivation: forceSessionDeactivation,
    );
    _audioReleaseFuture = release;
    try {
      await release;
    } finally {
      if (identical(_audioReleaseFuture, release)) {
        _audioReleaseFuture = null;
        _audioDeinitCompleter = null;
        completer.complete();
      }
    }
  }

  Future<void> _performAudioRelease({
    required bool forceSessionDeactivation,
  }) async {
    _captureCurrentPosition();
    _positionTimer?.cancel();
    _positionTimer = null;
    _spatialTimer?.cancel();
    _spatialTimer = null;
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    if (_currentSong != null) _resumeWithoutPlayCount = true;

    try {
      await _stopCurrentSource(markPaused: false);
    } on Object catch (error) {
      onAudioEngineError?.call(error);
    } finally {
      if (_initialized) {
        try {
          _engine.deinit();
        } on Object catch (error) {
          onAudioEngineError?.call(error);
        } finally {
          _initialized = false;
        }
      }
      try {
        await _setAudioSessionActive(
          false,
          force: forceSessionDeactivation,
        );
      } on Object catch (error) {
        onAudioEngineError?.call(error);
      }
    }
  }

  Future<void> _setAudioSessionActive(
    bool active, {
    bool force = false,
  }) async {
    if (!force && _audioSessionActive == active) return;
    await onAudioSessionActiveChanged?.call(active);
    _audioSessionActive = active;
  }

  void _logAudioResumeDuration(Stopwatch stopwatch) {
    if (!debugAudioResumeTiming) return;
    stopwatch.stop();
    developer.log(
      'Audio resume completed in ${stopwatch.elapsedMilliseconds} ms.',
      name: 'NamsApp.PlayerManager',
    );
  }

  void _cancelAudioDeinitTimer() {
    _audioDeinitTimer?.cancel();
    _audioDeinitTimer = null;
  }

  Future<void> _waitForAudioDeinit() async {
    final pending = _audioDeinitCompleter;
    if (pending != null) await pending.future;
  }

  Future<void> dispose() async {
    _flushListenTime();
    _cancelAudioDeinitTimer();
    await _waitForAudioDeinit();
    _positionTimer?.cancel();
    _positionTimer = null;
    _spatialTimer?.cancel();
    _spatialTimer = null;
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    await _releaseAudioResources();
    await _positionController.close();
    await _playingController.close();
    await _songController.close();
  }
}
