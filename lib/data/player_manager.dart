import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter_soloud/flutter_soloud.dart';

import '../core/app_constants.dart';
import '../domain/app_settings.dart';
import '../domain/listen_accumulator.dart';
import '../domain/least_played_rules.dart';
import '../domain/player_state.dart';
import '../domain/queue_index.dart';
import '../domain/repeat_mode.dart';
import '../domain/spatial_audio.dart';
import '../domain/shuffle_algorithms.dart';
import '../domain/shuffle_mode.dart';
import '../domain/song.dart';
import '../domain/song_spatial_preset.dart';
import 'audio_engine_adapter.dart';
import 'song_repository.dart';
import 'spatial_audio_engine.dart';

const audioIdleReleaseDelay = Duration(minutes: 1);
const int soloudBufferSize = 4096;
const debugAudioResumeTiming = false;
const debugSpatialVoiceHealth = false;
const debugPlaybackTiming = false;

Duration positionPollingIntervalFor({
  required bool uiActive,
  required bool crossfadeEnabled,
  bool approachingCrossfade = false,
  bool fastBackgroundPolling = false,
}) {
  if (uiActive) return const Duration(milliseconds: 200);
  if (crossfadeEnabled && approachingCrossfade) {
    return const Duration(milliseconds: 200);
  }
  if (fastBackgroundPolling) return const Duration(milliseconds: 500);
  return const Duration(seconds: 1);
}

Duration spatialRotationIntervalFor({required bool uiActive}) => uiActive
    ? const Duration(milliseconds: 50)
    : const Duration(milliseconds: 80);

class PlayerManager {
  PlayerManager(
    this._repository, {
    SpatialAudioEngine? spatialAudioEngine,
    SoLoud? engine,
    AudioEngineAdapter? audioEngine,
    ListenAccumulator? listenAccumulator,
    Random? random,
    Duration idleReleaseDelay = audioIdleReleaseDelay,
    Stopwatch? playCountStopwatch,
  })  : _spatialAudioEngineInstance = spatialAudioEngine,
        _engineInstance = engine,
        _adapter = audioEngine,
        _listenAccumulator = listenAccumulator ?? ListenAccumulator(),
        _random = random ?? Random(),
        _idleReleaseDelay = idleReleaseDelay,
        _playCountStopwatch = playCountStopwatch ?? Stopwatch() {
    if (_adapter != null) {
      _adapterEventSubscription = _adapter.events.listen(_handleAdapterEvent);
      _audioOffloadReason =
          _adapter.capabilities.supportsAudioOffload ? 'uiActive' : 'disabled';
    }
  }

  static const int maxLeastPlayedHistory = 50;

  final SongRepository _repository;
  final Duration _idleReleaseDelay;
  final AudioEngineAdapter? _adapter;
  StreamSubscription<AudioEngineEvent>? _adapterEventSubscription;
  bool _audioOffloadActive = false;
  String _audioOffloadReason = 'soloud';
  AudioOffloadPolicy? _lastOffloadPolicy;
  Song? _lastPreloadedNextSong;
  SpatialAudioEngine? _spatialAudioEngineInstance;
  SpatialAudioEngine get _spatialAudioEngine =>
      _spatialAudioEngineInstance ??= SpatialAudioEngine(_engine);
  SoLoud? _engineInstance;
  SoLoud get _engine => _engineInstance ??= SoLoud.instance;
  final Random _random;
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<bool> _playingController =
      StreamController<bool>.broadcast();
  final StreamController<Song?> _songController =
      StreamController<Song?>.broadcast();
  final Stopwatch _spatialClock = Stopwatch();
  final Stopwatch _listenStopwatch = Stopwatch();
  final Stopwatch _playCountStopwatch;
  final ListenAccumulator _listenAccumulator;
  Duration _crossfadeDuration = Duration.zero;
  double _orbitRadius = 1;
  Timer? _crossfadeTimer;
  StreamSubscription<StreamSoundEvent>? _currentSourceEventSubscription;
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
  Duration? _positionTimerInterval;
  Timer? _spatialTimer;
  Timer? _audioDeinitTimer;
  Completer<void>? _audioDeinitCompleter;
  Future<void>? _audioReleaseFuture;
  Future<void>? _activePlaybackOperation;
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
  bool _nativeBuffering = false;
  bool _sleepAtTrackEnd = false;
  bool _eightDEnabled = false;
  bool _liveSpaceEnabled = false;
  bool _spatialEffectsUsedForCurrentSong = false;
  Future<void>? _modeTransitionFuture;
  bool _modeTransitionPending = false;
  bool _deferSpatialVoiceTransition = false;
  bool _spatialVoiceTransitionPending = false;
  SpatialFilterPlan? _voiceFilterPlan;
  SpatialFilterPlan? _crossfadeFilterPlan;
  int _rotationSeconds = 7;
  OutputProfile _outputProfile = OutputProfile.auto;
  SpatialPattern _spatialPattern = SpatialPattern.orbit;
  double _spatialDepth = 1.0;
  double _panWidth = 0.85;
  double _warmthDb = 0.0;
  CarSeatPosition _carSeatPosition = CarSeatPosition.center;
  double _liveSpaceWidth = defaultLiveSpaceWidth;
  double _liveSpaceDepth = defaultLiveSpaceDepth;
  double _liveSpaceSpeed = 1.0;
  bool _liveSpacePreservePitch = false;
  double? _playbackSpeedOverride;
  double _pitchSemitones = 0.0;
  int? _activeSegmentIndex;
  bool _segmentAutomationPaused = false;
  LiveSpaceRoomPreset _liveSpacePreset = LiveSpaceRoomPreset.liveHall;
  LiveSpaceTonePreset _liveSpaceTone = LiveSpaceTonePreset.balanced;
  AppSettings? _defaultSpatialSettings;
  bool _completing = false;
  bool _crossfading = false;
  bool _uiActive = true;
  bool _livePositionDemandManaged = false;
  int _livePositionObservers = 0;
  bool _restoredFromState = false;
  bool _resumeWithoutPlayCount = false;
  int _songStartCount = 0;
  int _playbackGeneration = 0;
  int? _lastErrorSongId;
  int _lastErrorGeneration = -1;
  bool _audioSessionActive = false;
  bool _taskRemoved = false;
  bool _playCountEligible = false;
  bool _playCountCounted = false;
  int _playSessionId = 0;
  int? _playCountWritingSessionId;
  Duration _playCountAccumulated = Duration.zero;
  Duration _playCountClockCheckpoint = Duration.zero;
  Duration _listenElapsedCheckpoint = Duration.zero;
  int _leastPlayedMaxGap = leastPlayedMaxGap;
  int? _leastPlayedCandidateIndex;
  int? _previousTrackId;
  String? _lastImbalanceNotificationKey;
  int _queueIndex = -1;
  int? _crossfadeAttemptedSongId;
  int? _leastPlayedNextCandidateId;
  Stopwatch? _pendingPlayTiming;

  bool get _startingSong => _songStartCount > 0;

  Future<void> Function(Song song)? onPlayCountChanged;
  void Function(Song song, Object error)? onPlayCountError;
  void Function(List<Song> songs, int index)? onQueueChanged;
  void Function(Song? song)? onSongChanged;
  void Function(bool playing)? onPlayingChanged;
  void Function(Duration position, Duration duration)? onPositionChanged;
  void Function(Duration duration)? onDurationChanged;
  void Function()? onPositionDiscontinuity;
  void Function()? onStateChanged;
  void Function(Song song, Object error)? onPlaybackError;
  void Function()? onNoLeastPlayedCandidate;
  void Function(
    Song soleSong,
    Set<String> moods,
    int blockedCount,
    int threshold, {
    required bool autoAdvanceOnRescue,
  })? onLeastPlayedImbalance;
  void Function()? onLeastPlayedImbalanceCleared;
  void Function(RepeatMode mode)? onRepeatModeChanged;
  void Function()? onSpatialModeChanged;
  void Function()? onOffloadStateChanged;
  void Function(Object error)? onAudioEngineError;
  Future<void> Function(bool active)? onAudioSessionActiveChanged;
  Future<void> Function(Song song, Duration listened)? onListenTimeChanged;
  Future<void> Function()? onPersistPlayerState;
  Future<void> Function()? onTaskRemovalCleanup;

  Stream<Duration> get positionStream => _positionController.stream;
  Stream<bool> get playingStream => _playingController.stream;
  Stream<Song?> get songStream => _songController.stream;
  List<Song> get queue => List.unmodifiable(_queue);
  int get queueIndex => _queueIndex;
  int get queueLength => _queue.length;
  ShuffleMode get shuffleMode => _shuffleMode;
  RepeatMode get repeatMode => _repeatMode;
  Set<String> get selectedMoods => Set.unmodifiable(_selectedMoods);
  Song? get currentSong => _currentSong;
  Duration get position {
    final adapter = _adapter;
    if (adapter != null &&
        _playing &&
        adapter.hasActiveTrack &&
        !_crossfading) {
      return _boundedPosition(adapter.currentPosition);
    }
    return _position;
  }

  Duration get duration => _duration;
  bool get isPlaying => _playing;
  bool get isBuffering => _playing && _nativeBuffering;
  bool get isEightDEnabled => _eightDEnabled;
  bool get isLiveSpaceEnabled => _liveSpaceEnabled;
  AppSettings get activeSpatialSettings => AppSettings(
        eightDEnabled: _eightDEnabled,
        liveSpaceEnabled: _liveSpaceEnabled,
        orbitSpeedSeconds: _rotationSeconds,
        orbitRadius: _orbitRadius,
        spatialDepth: _spatialDepth,
        outputProfile: _outputProfile,
        spatialPattern: _spatialPattern,
        panWidth: _panWidth,
        warmth: _warmthDb,
        carSeatPosition: _carSeatPosition,
        liveSpacePreset: _liveSpacePreset,
        liveSpaceTone: _liveSpaceTone,
        liveSpaceWidth: _liveSpaceWidth,
        liveSpaceDepth: _liveSpaceDepth,
        liveSpaceSpeed: _liveSpaceSpeed,
        liveSpacePreservePitch: _liveSpacePreservePitch,
      );
  LiveSpaceTonePreset get liveSpaceTone => _liveSpaceTone;
  SpatialFilterPlan get activeSpatialFilterPlan => spatialFilterPlan(
        eightDEnabled: _eightDEnabled,
        liveSpaceEnabled: _liveSpaceEnabled,
        liveSpaceTone: _liveSpaceTone,
        liveSpaceRoom: _liveSpacePreset,
        liveSpaceSpeed: playbackSpeed,
        liveSpacePreservePitch: _liveSpacePreservePitch,
        pitchSemitones: _pitchSemitones,
        forceAttachPitchShift:
            _currentSong?.spatialPreset?.hasPitchAutomation ?? false,
        spatialEffectsUsedForCurrentSong: _spatialEffectsUsedForCurrentSong,
      );
  double get volume => _volume;
  double get playbackSpeed =>
      _playbackSpeedOverride ?? (_liveSpaceEnabled ? _liveSpaceSpeed : 1.0);
  double get pitchSemitones => _pitchSemitones;
  int get leastPlayedMaxGapValue => _leastPlayedMaxGap;
  String get audioEngineName => _adapter?.engineName ?? 'soloud';
  bool get isAudioOffloadActive => _audioOffloadActive;
  String get audioOffloadReason => _audioOffloadReason;
  final ValueNotifier<FszDirectorTelemetry> _fszTelemetry =
      ValueNotifier<FszDirectorTelemetry>(const FszDirectorTelemetry());
  ValueListenable<FszDirectorTelemetry> get fszTelemetryListenable =>
      _fszTelemetry;

  Future<void> setFszLockedScene(String? scene) async {
    final adapter = _adapter;
    if (adapter != null && adapter is FszDirectorControl) {
      await (adapter as FszDirectorControl).setFszLockedScene(scene);
    }
    final cur = _fszTelemetry.value;
    _fszTelemetry.value = FszDirectorTelemetry(
      activeScene: scene ?? cur.activeScene,
      lockedScene: scene,
      weights: cur.weights,
      beatPulse: cur.beatPulse,
    );
  }

  Future<void> setFszTelemetryEnabled(bool enabled) async {
    final adapter = _adapter;
    if (adapter != null && adapter is FszDirectorControl) {
      await (adapter as FszDirectorControl).setFszTelemetryEnabled(enabled);
    }
  }

  bool get usesEventDrivenBackground =>
      _adapter?.capabilities.pushesTrackCompletionEvents ?? false;
  bool get hasScheduledPositionTimer => _positionTimer != null;
  bool get hasLivePositionObservers => _livePositionObservers > 0;

  void setLivePositionDemandManaged(bool managed) {
    if (_livePositionDemandManaged == managed) return;
    _livePositionDemandManaged = managed;
    if (_playing) _syncPositionTimer();
  }

  void addLivePositionObserver() {
    _livePositionObservers++;
    if (_livePositionObservers == 1 && _playing) {
      _updatePosition();
      _syncPositionTimer();
    }
  }

  void removeLivePositionObserver() {
    if (_livePositionObservers <= 0) return;
    _livePositionObservers--;
    if (_livePositionObservers == 0 && _playing) {
      _syncPositionTimer();
    }
  }

  void setLeastPlayedMaxGap(int maxGap) {
    final clamped =
        maxGap.clamp(minLeastPlayedMaxGap, maxLeastPlayedMaxGap).toInt();
    if (_leastPlayedMaxGap == clamped) return;
    _leastPlayedMaxGap = clamped;
    _lastImbalanceNotificationKey = null;
    if (!_isLeastPlayedMode) {
      onLeastPlayedImbalanceCleared?.call();
      return;
    }
    _refreshLeastPlayedNextCandidate();
    if (_currentSong == null || _queueIndex < 0 || _crossfading) {
      _notifyLeastPlayedImbalanceIfNeeded();
    }
  }

  PlayerState get playerState => PlayerState(
        currentSongId: _currentSong?.id,
        positionMs: position.inMilliseconds,
        queueSongIds: _queue.map((song) => song.id).toList(growable: false),
        shuffleMode: _shuffleMode,
        selectedMoods: Set.unmodifiable(_selectedMoods),
        isEightDEnabled: _eightDEnabled,
        isLiveSpaceEnabled: _liveSpaceEnabled,
        playCountCounted: _playCountCounted,
        playCountAccumulatedMs: _playCountAccumulated.inMilliseconds,
        pendingListenMs: _listenAccumulator.pending.inMilliseconds,
        queueIndex: _queueIndex,
        cycleSongIds:
            _cycleSongs.map((song) => song.id).toList(growable: false),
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

  Future<void> _pauseForNoLeastPlayedCandidate() async {
    await _pause();
    final rules = LeastPlayedRules(
      _catalog,
      moods: _leastPlayedMoods,
      maxGap: _leastPlayedMaxGap,
    );
    final soleSong = rules.soleImbalanceSong();
    if (soleSong != null && onLeastPlayedImbalance != null) {
      onLeastPlayedImbalance!.call(
        soleSong,
        Set.unmodifiable(_leastPlayedMoods),
        rules.blockedSongs.length,
        rules.threshold,
        autoAdvanceOnRescue: true,
      );
      return;
    }
    onNoLeastPlayedCandidate?.call();
  }

  void _notifyLeastPlayedImbalanceIfNeeded(
      {LeastPlayedRules? precomputedRules}) {
    if (!_isLeastPlayedMode) {
      _lastImbalanceNotificationKey = null;
      onLeastPlayedImbalanceCleared?.call();
      return;
    }
    final rules = precomputedRules ??
        LeastPlayedRules(
          _catalog,
          moods: _leastPlayedMoods,
          maxGap: _leastPlayedMaxGap,
        );
    final soleSong = rules.soleImbalanceSong();
    if (soleSong == null) {
      _lastImbalanceNotificationKey = null;
      onLeastPlayedImbalanceCleared?.call();
      return;
    }
    if (onLeastPlayedImbalance == null) return;
    final sortedMoods = _leastPlayedMoods.map((m) => m.toLowerCase()).toList()
      ..sort();
    final key =
        '${soleSong.id}|${sortedMoods.join(',')}|${rules.minViews}|${rules.maxGap}';
    if (_lastImbalanceNotificationKey == key) return;
    _lastImbalanceNotificationKey = key;
    onLeastPlayedImbalance!.call(
      soleSong,
      Set.unmodifiable(_leastPlayedMoods),
      rules.blockedSongs.length,
      rules.threshold,
      autoAdvanceOnRescue: false,
    );
  }

  Future<void> _initializeEngine() async {
    final adapter = _adapter;
    if (adapter != null) {
      await _measurePlaybackTiming('adapter.init', adapter.initialize);
      _initialized = true;
      _syncOffloadPolicyToAdapter();
      return;
    }
    await _measurePlaybackTiming(
      'engine.init',
      () => _engine.init(bufferSize: soloudBufferSize),
    );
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
    _spatialAudioEngine.resetGlobalFilterCache();
    _applySpatialEngineSettings();
  }

  AudioSpatialConfig _buildSpatialConfigForSong(
    Song? song, {
    bool forCurrentSong = false,
    bool smoothBiquadTransition = false,
  }) {
    if (forCurrentSong) {
      return AudioSpatialConfig(
        eightDEnabled: _eightDEnabled,
        liveSpaceEnabled: _liveSpaceEnabled,
        outputProfile: _outputProfile,
        spatialPattern: _spatialPattern,
        orbitSpeedSeconds: _rotationSeconds,
        orbitRadius: _orbitRadius,
        spatialDepth: _spatialDepth,
        panWidth: _panWidth,
        warmthDb: _warmthDb,
        carSeatPosition: _carSeatPosition,
        liveSpacePreset: _liveSpacePreset,
        liveSpaceTone: _liveSpaceTone,
        liveSpaceWidth: _liveSpaceWidth,
        liveSpaceDepth: _liveSpaceDepth,
        liveSpaceSpeed: _liveSpaceSpeed,
        liveSpacePreservePitch: _liveSpacePreservePitch,
        playbackSpeed: playbackSpeed,
        pitchSemitones: _pitchSemitones,
        hasPitchAutomation: song?.spatialPreset?.hasPitchAutomation ?? false,
        spatialEffectsUsedForCurrentSong: _spatialEffectsUsedForCurrentSong,
        smoothBiquadTransition: smoothBiquadTransition,
      );
    }
    final base = _settingsForSong(song);
    final preset = song?.spatialPreset;
    final segment = preset?.segmentAt(0);
    final effectiveEightD = segment?.eightDEnabled ?? base.eightDEnabled;
    final effectiveLiveSpace =
        segment?.liveSpaceEnabled ?? base.liveSpaceEnabled;
    final effectiveSpeed = segment?.playbackSpeed ??
        preset?.playbackSpeed ??
        (effectiveLiveSpace ? base.liveSpaceSpeed : 1.0);
    final effectivePitch =
        segment?.pitchSemitones ?? preset?.pitchSemitones ?? 0.0;
    return AudioSpatialConfig(
      eightDEnabled: effectiveEightD,
      liveSpaceEnabled: effectiveLiveSpace,
      outputProfile: segment?.outputProfile ?? base.outputProfile,
      spatialPattern: segment?.spatialPattern ?? base.spatialPattern,
      orbitSpeedSeconds: segment?.orbitSpeedSeconds ?? base.orbitSpeedSeconds,
      orbitRadius: segment?.orbitRadius ?? base.orbitRadius,
      spatialDepth: segment?.spatialDepth ?? base.spatialDepth,
      panWidth: segment?.panWidth ?? base.panWidth,
      warmthDb: segment?.warmth ?? base.warmth,
      carSeatPosition: segment?.carSeatPosition ?? base.carSeatPosition,
      liveSpacePreset: segment?.liveSpacePreset ?? base.liveSpacePreset,
      liveSpaceTone: segment?.liveSpaceTone ?? base.liveSpaceTone,
      liveSpaceWidth: segment?.liveSpaceWidth ?? base.liveSpaceWidth,
      liveSpaceDepth: segment?.liveSpaceDepth ?? base.liveSpaceDepth,
      liveSpaceSpeed: base.liveSpaceSpeed,
      liveSpacePreservePitch:
          segment?.liveSpacePreservePitch ?? base.liveSpacePreservePitch,
      playbackSpeed: effectiveSpeed,
      pitchSemitones: effectivePitch,
      hasPitchAutomation: preset?.hasPitchAutomation ?? false,
      spatialEffectsUsedForCurrentSong: effectiveEightD || effectiveLiveSpace,
      smoothBiquadTransition: smoothBiquadTransition,
    );
  }

  AudioTrackSpec _buildTrackSpec(
    Song song, {
    bool forCurrentSong = false,
  }) =>
      AudioTrackSpec(
        songId: song.id,
        path: song.path,
        title: song.title,
        duration: song.duration,
        spatialConfig: _buildSpatialConfigForSong(
          song,
          forCurrentSong: forCurrentSong,
        ),
        hasSegments: song.spatialPreset?.segments.isNotEmpty ?? false,
      );

  AudioOffloadPolicy _computeOffloadPolicy() {
    final crossfadeEnabled = _crossfadeDuration > Duration.zero || _crossfading;
    if (_uiActive) {
      return AudioOffloadPolicy(
        uiActive: true,
        allowOffload: false,
        reason: 'uiActive',
        crossfadeEnabled: crossfadeEnabled,
      );
    }
    if (_eightDEnabled || _liveSpaceEnabled) {
      return AudioOffloadPolicy(
        uiActive: false,
        allowOffload: false,
        reason: 'dspActive',
        crossfadeEnabled: crossfadeEnabled,
      );
    }
    if ((playbackSpeed - 1.0).abs() >= 0.005 || _pitchSemitones.abs() >= 0.01) {
      return AudioOffloadPolicy(
        uiActive: false,
        allowOffload: false,
        reason: 'speedOrPitchModified',
        crossfadeEnabled: crossfadeEnabled,
      );
    }
    if (crossfadeEnabled) {
      return const AudioOffloadPolicy(
        uiActive: false,
        allowOffload: false,
        reason: 'crossfadeEnabled',
        crossfadeEnabled: true,
      );
    }
    if (_currentSong?.spatialPreset?.segments.isNotEmpty ?? false) {
      return const AudioOffloadPolicy(
        uiActive: false,
        allowOffload: false,
        reason: 'hasSegments',
        crossfadeEnabled: false,
      );
    }
    return const AudioOffloadPolicy(
      uiActive: false,
      allowOffload: false,
      reason: 'pcmStabilityLock',
      crossfadeEnabled: false,
    );
  }

  bool _syncRealDuration(Duration? reportedDuration) {
    if (reportedDuration == null ||
        reportedDuration <= Duration.zero ||
        _currentSong == null) {
      return false;
    }
    if (_duration > Duration.zero &&
        (reportedDuration - _duration).abs() <
            const Duration(milliseconds: 500)) {
      return false;
    }
    _duration = reportedDuration;
    onDurationChanged?.call(_duration);
    return true;
  }

  void _syncOffloadPolicyToAdapter() {
    final adapter = _adapter;
    if (adapter == null || !adapter.capabilities.supportsAudioOffload) return;
    final policy = _computeOffloadPolicy();
    if (_lastOffloadPolicy == policy) return;
    _lastOffloadPolicy = policy;
    unawaited(adapter.setOffloadPolicy(policy));
  }

  void _syncNextTrackToAdapter({bool force = false}) {
    final adapter = _adapter;
    if (adapter == null || !adapter.capabilities.supportsSeamlessNextPreload) {
      return;
    }
    final Song? nextSong;
    final nativeCrossfadeWillHandleNext =
        adapter.capabilities.supportsNativeCrossfade &&
            _crossfadeDuration > Duration.zero &&
            _repeatMode == RepeatMode.off &&
            !_sleepAtTrackEnd;
    if (_shouldLoopCurrentVoice ||
        _sleepAtTrackEnd ||
        nativeCrossfadeWillHandleNext ||
        _queueIndex < 0 ||
        _queueIndex + 1 >= _queue.length) {
      nextSong = null;
    } else {
      nextSong = _queue[_queueIndex + 1];
    }
    if (!force && identical(_lastPreloadedNextSong, nextSong)) return;
    _lastPreloadedNextSong = nextSong;
    unawaited(
      adapter.setNextTrack(
        nextSong == null ? null : _buildTrackSpec(nextSong),
      ),
    );
  }

  void _handleAdapterEvent(AudioEngineEvent event) {
    switch (event) {
      case AudioTrackEndedEvent():
        if (_playing && !_completing) {
          _accumulatePlayCountFromClock();
          _position = _duration;
          _recordShortTrackPlayCount();
          _publishPosition();
          unawaited(_handleTrackCompleted());
        }
      case AudioTrackLoopedEvent(:final position):
        _handleAdapterLoopBoundary(position);
      case AudioGaplessTransitionEvent(
          :final songId,
          :final position,
          :final duration,
        ):
        unawaited(
          _runPlaybackOperation(
            () => _handleAdapterGaplessTransition(
              songId,
              position,
              reportedDuration: duration,
            ),
          ),
        );
      case AudioCrossfadeCompletedEvent(
          :final songId,
          :final position,
          :final duration,
        ):
        unawaited(
          _runPlaybackOperation(
            () => _handleAdapterCrossfadeCompleted(
              songId,
              position,
              reportedDuration: duration,
            ),
          ),
        );
      case AudioPlaybackErrorEvent(:final songId, :final error):
        final failedCrossfadeSong = _crossfading &&
                _crossfadeNextSong != null &&
                songId != null &&
                _crossfadeNextSong!.id == songId
            ? _crossfadeNextSong
            : null;
        if (failedCrossfadeSong != null) {
          _crossfading = false;
          _crossfadeNextSong = null;
          _replaceFailedCrossfadeCandidate(failedCrossfadeSong);
          _syncOffloadPolicyToAdapter();
          _syncPositionTimer();
          onPlaybackError?.call(failedCrossfadeSong, error);
          return;
        }
        _lastErrorSongId = songId ?? _currentSong?.id;
        _lastErrorGeneration = _playbackGeneration;
        _nativeBuffering = false;
        final song = _currentSong != null &&
                (songId == null || _currentSong!.id == songId)
            ? _currentSong
            : null;
        if (_playing) {
          _setPlaying(false);
          unawaited(_setAudioSessionActive(false));
        }
        if (song != null) {
          onPlaybackError?.call(song, error);
        } else {
          onAudioEngineError?.call(error);
        }
      case AudioOffloadStateChangedEvent(:final offloadActive, :final reason):
        final changed = _audioOffloadActive != offloadActive ||
            _audioOffloadReason != reason;
        _audioOffloadActive = offloadActive;
        _audioOffloadReason = reason;
        if (changed) onOffloadStateChanged?.call();
      case AudioPositionSyncEvent(
          position: final syncedPosition,
          duration: final reportedDuration,
          :final isPlaying,
          :final playWhenReady,
          :final hasMediaItem,
          :final playbackState,
        ):
        final previousPosition = _position;
        final wasBuffering = _nativeBuffering;
        final durationChanged = _syncRealDuration(reportedDuration);
        _position = _boundedPosition(syncedPosition);
        final nextBuffering = _playing &&
            !_crossfading &&
            playbackState == 2 &&
            (playWhenReady ?? true);
        _nativeBuffering = nextBuffering;
        var flippedPaused = false;
        if (_playing && !_startingSong && !_crossfading) {
          final stoppedOrPausedInNative = hasMediaItem == false ||
              (playbackState == 1 && isPlaying == false) ||
              (playbackState == 3 &&
                  playWhenReady == false &&
                  isPlaying == false);
          if (stoppedOrPausedInNative) {
            _nativeBuffering = false;
            _setPlaying(false);
            flippedPaused = true;
          }
        }
        _publishPosition();
        if (!flippedPaused &&
            ((_position - previousPosition).abs() >=
                    const Duration(milliseconds: 250) ||
                _nativeBuffering != wasBuffering ||
                durationChanged)) {
          onPositionDiscontinuity?.call();
        }
      case AudioFszTelemetryEvent(:final telemetry):
        _fszTelemetry.value = telemetry;
    }
  }

  void _handleAdapterLoopBoundary(Duration position) {
    _accumulatePlayCountFromClock();
    _position = _boundedPosition(position);
    _listenAccumulator.resetPosition(_position);
    _recordLoopCompletion(_currentSong);
    if (_sleepAtTrackEnd) {
      if (_repeatMode == RepeatMode.once) setRepeatMode(RepeatMode.off);
      final adapter = _adapter;
      if (adapter != null) unawaited(adapter.setLooping(false));
      _position = _duration;
      _publishPosition();
      unawaited(pause());
      return;
    }
    if (_repeatMode == RepeatMode.once && !_repeatOnceReplayPending) {
      _repeatOnceReplayPending = true;
      final adapter = _adapter;
      if (adapter != null) unawaited(adapter.setLooping(false));
      _syncNextTrackToAdapter(force: true);
    }
    _playSessionId++;
    _playCountEligible = true;
    _playCountCounted = false;
    _playCountAccumulated = Duration.zero;
    _resetPlayCountClock();
    if (_playing) _startPlayCountClock();
    _syncPositionTimer();
    _publishPosition(force: true);
    onPositionDiscontinuity?.call();
  }

  Future<void> _handleAdapterGaplessTransition(
    int songId,
    Duration position, {
    Duration? reportedDuration,
  }) async {
    final previousSong = _currentSong;
    if (previousSong?.id == songId) return;
    final expectedIndex = _queueIndex + 1;
    final resolvedIndex = resolveQueueIndex(
      _queue,
      songId,
      expectedIndex: expectedIndex,
    );
    if (resolvedIndex < 0 || resolvedIndex >= _queue.length) return;
    final nextSong = _queue[resolvedIndex];
    _accumulatePlayCountFromClock();
    _recordShortTrackPlayCount();
    _flushListenTime(clearPendingRemainder: true);
    if (_repeatMode == RepeatMode.once && _repeatOnceReplayPending) {
      setRepeatMode(RepeatMode.off);
    }
    _previousTrackId = previousSong?.id;
    _currentSong = nextSong;
    _queueIndex = resolvedIndex;
    if (_leastPlayedCandidateIndex != null &&
        _queueIndex >= _leastPlayedCandidateIndex!) {
      _leastPlayedCandidateIndex = null;
      _leastPlayedNextCandidateId = null;
    }
    _trimLeastPlayedHistory();
    _duration = (reportedDuration != null && reportedDuration > Duration.zero)
        ? reportedDuration
        : nextSong.duration;
    _nativeBuffering = false;
    _position = _boundedPosition(position);
    _resetListenClock();
    _resetPlayCountClock();
    _listenAccumulator.resetPosition(_position);
    _playSessionId++;
    _playCountEligible = true;
    _playCountCounted = false;
    _playCountAccumulated = Duration.zero;
    _completing = false;
    _crossfadeAttemptedSongId = null;
    await _applySpatialSettingsForSong(nextSong);
    if (_playing) {
      _startListenClock();
      _startPlayCountClock();
    }
    _songController.add(nextSong);
    onSongChanged?.call(nextSong);
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    _publishPosition(force: true);
    _refreshLeastPlayedNextCandidate();
    _syncNextTrackToAdapter(force: true);
    _syncOffloadPolicyToAdapter();
    _syncPositionTimer();
    onStateChanged?.call();
  }

  Future<void> _handleAdapterCrossfadeCompleted(
    int songId,
    Duration position, {
    Duration? reportedDuration,
  }) async {
    if (!_crossfading) return;
    final previousSong = _currentSong;
    final nextSong =
        _crossfadeNextSong != null && _crossfadeNextSong!.id == songId
            ? _crossfadeNextSong!
            : _queue.cast<Song?>().firstWhere(
                  (item) => item?.id == songId,
                  orElse: () => null,
                );
    if (nextSong == null) {
      _crossfading = false;
      _crossfadeNextSong = null;
      return;
    }
    _accumulatePlayCountFromClock();
    _recordShortTrackPlayCount();
    _flushListenTime(clearPendingRemainder: true);
    _crossfadeNextSong = null;
    _crossfadeAttemptedSongId = null;
    _completing = false;
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    _previousTrackId = previousSong?.id;
    _currentSong = nextSong;
    _resetListenClock();
    _resetPlayCountClock();
    final expectedIndex = _queueIndex + 1;
    _queueIndex = resolveQueueIndex(
      _queue,
      nextSong.id,
      expectedIndex: expectedIndex,
    );
    if (_leastPlayedCandidateIndex != null &&
        _queueIndex >= _leastPlayedCandidateIndex!) {
      _leastPlayedCandidateIndex = null;
      _leastPlayedNextCandidateId = null;
    }
    _trimLeastPlayedHistory();
    _duration = (reportedDuration != null && reportedDuration > Duration.zero)
        ? reportedDuration
        : nextSong.duration;
    _nativeBuffering = false;
    _position = _boundedPosition(position);
    await _applySpatialSettingsForSong(nextSong);
    _listenAccumulator.resetPosition(_position);
    _playSessionId++;
    _playCountEligible = true;
    _playCountCounted = false;
    _playCountAccumulated = Duration.zero;
    if (_playing) {
      _startListenClock();
      _startPlayCountClock();
    }
    _songController.add(nextSong);
    onSongChanged?.call(nextSong);
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    _publishPosition(force: true);
    _crossfading = false;
    _refreshLeastPlayedNextCandidate();
    _syncNextTrackToAdapter(force: true);
    _syncOffloadPolicyToAdapter();
    _syncPositionTimer();
    onStateChanged?.call();
  }

  void _applySpatialEngineSettings() {
    _spatialAudioEngine
      ..setWarmth(_warmthDb)
      ..setProfile(
        _outputProfile,
        pattern: _spatialPattern,
        rotationSeconds: _rotationSeconds.toDouble(),
        panWidth: _panWidth,
        carSeatPosition: _carSeatPosition,
      )
      ..setLiveSpaceTuning(
        width: _liveSpaceWidth,
        depth: _liveSpaceDepth,
        preset: _liveSpacePreset,
        tone: _liveSpaceTone,
      )
      ..setEnabled(_eightDEnabled)
      ..setLiveSpaceEnabled(_liveSpaceEnabled);
    if (!_playing) _spatialAudioEngine.pauseRotation();
  }

  Future<SoundHandle> _playSource(
    AudioSource source, {
    required double volume,
    bool paused = false,
    SpatialFilterPlan? filterPlan,
    double? speedOverride,
    double? pitchSemitones,
    bool? preservePitchRequested,
    bool isCrossfade = false,
  }) =>
      _measurePlaybackTiming(
        '_playSource',
        () => _playSourceInternal(
          source,
          volume: volume,
          paused: paused,
          filterPlan: filterPlan,
          speedOverride: speedOverride,
          pitchSemitones: pitchSemitones,
          preservePitchRequested: preservePitchRequested,
          isCrossfade: isCrossfade,
        ),
      );

  Future<SoundHandle> _playSourceInternal(
    AudioSource source, {
    required double volume,
    bool paused = false,
    SpatialFilterPlan? filterPlan,
    double? speedOverride,
    double? pitchSemitones,
    bool? preservePitchRequested,
    bool isCrossfade = false,
  }) async {
    _spatialAudioEngine.setLiveSpaceEnabled(_liveSpaceEnabled);
    _spatialAudioEngine.setEnabled(_eightDEnabled);
    if (paused || !_playing) _spatialAudioEngine.pauseRotation();
    final voiceFilterPlan = filterPlan ?? activeSpatialFilterPlan;
    _spatialAudioEngine.attachSpatialFilters(
      source,
      plan: voiceFilterPlan,
      syncGlobal: !isCrossfade,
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
    final clampedVolume = volume.clamp(0.0, 1.0).toDouble();
    final initialPlayVolume = clampedVolume < 0.01 ? 0.01 : clampedVolume;
    final handle = await _engine.play3d(
      source,
      x,
      y,
      z,
      volume: initialPlayVolume,
      paused: true,
    );
    _engine.set3dSourceAttenuation(handle, 0, 0);
    _engine.set3dSourceMinMaxDistance(handle, 0.1, 1000);
    _engine.set3dSourceDopplerFactor(handle, 0);
    // Update 3D position while volume is >= 0.01 so SoLoud never sets INAUDIBLE.
    _engine.set3dSourcePosition(handle, x, y, z);
    if (_eightDEnabled) {
      _spatialAudioEngine.applyEightDVoice(
        handle,
        source: source,
        phase: phase,
        depth: _spatialDepth,
        volume: clampedVolume,
        force: !isCrossfade,
        updateVolume: true,
        updateFilters: !isCrossfade,
      );
    } else if (_liveSpaceEnabled) {
      _spatialAudioEngine.applyLiveSpaceVoice(
        handle,
        source: source,
        volume: clampedVolume,
        force: !isCrossfade,
        updateVolume: true,
        updateFilters: !isCrossfade,
      );
    } else {
      _spatialAudioEngine.resetVoice(
        handle,
        source: source,
        volume: clampedVolume,
      );
    }
    _applyVoiceSpeed(
      handle,
      source: source,
      filterPlan: voiceFilterPlan,
      speedOverride: speedOverride,
      pitchSemitones: pitchSemitones,
      preservePitchRequested: preservePitchRequested,
    );
    _engine.setPause(handle, paused);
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

  void _applyVoiceSpeed(
    SoundHandle handle, {
    AudioSource? source,
    SpatialFilterPlan? filterPlan,
    double? speedOverride,
    double? pitchSemitones,
    bool? preservePitchRequested,
  }) {
    final targetSpeed = speedOverride ?? playbackSpeed;
    final preservePitch = preservePitchRequested ??
        (_liveSpaceEnabled && _liveSpacePreservePitch);
    final targetPitch = pitchSemitones ?? _pitchSemitones;
    final hasPitchShift = filterPlan?.pitchShift == true &&
        source != null &&
        _spatialAudioEngine.pitchShiftFilterActive(source);

    final currentSpeed = _voiceRelativePlaySpeed[handle.id] ??
        (() {
          try {
            return _engine.getRelativePlaySpeed(handle);
          } on Object catch (_) {
            return 1.0;
          }
        })();
    if ((currentSpeed - targetSpeed).abs() >= 0.005) {
      _engine.setRelativePlaySpeed(handle, targetSpeed);
    }
    _voiceRelativePlaySpeed[handle.id] = targetSpeed;

    if (hasPitchShift) {
      final baseCompensation =
          preservePitch && (targetSpeed - 1.0).abs() >= 0.01
              ? pitchCompensationFor(targetSpeed)
              : 1.0;
      final semitoneShift = pow(2.0, targetPitch / 12.0).toDouble();
      final finalShift =
          (baseCompensation * semitoneShift).clamp(0.5, 2.0).toDouble();
      if ((finalShift - 1.0).abs() < 0.005) {
        _spatialAudioEngine.setPitchShiftForVoice(
          source,
          handle,
          shift: finalShift,
          wet: 0.0,
        );
      } else {
        _spatialAudioEngine.setPitchShiftForVoice(
          source,
          handle,
          shift: finalShift,
          wet: 1.0,
        );
      }
    }
  }

  bool _syncVoiceFilterPlanInPlace(
    SoundHandle? handle,
    AudioSource? source,
    SpatialFilterPlan targetPlan, {
    bool crossfade = false,
  }) {
    if (handle == null ||
        source == null ||
        !_engine.getIsValidVoiceHandle(handle)) {
      return false;
    }
    final currentPlan = crossfade ? _crossfadeFilterPlan : _voiceFilterPlan;
    final requiresReplacement = !crossfade &&
        spatialFilterPlanRequiresVoiceReplacement(currentPlan, targetPlan);
    if (requiresReplacement) {
      return true;
    }
    if (!crossfade) {
      _spatialAudioEngine.syncGlobalSpatialFilters(targetPlan);
    }
    if (targetPlan.pitchShift) {
      _spatialAudioEngine.setPitchShiftFilterActive(source, active: true);
    } else if (_spatialAudioEngine.pitchShiftFilterActive(source)) {
      _spatialAudioEngine.setPitchShiftForVoice(
        source,
        handle,
        shift: 1.0,
        wet: 0.0,
      );
    }
    if (crossfade) {
      _crossfadeFilterPlan = targetPlan;
    } else {
      _voiceFilterPlan = targetPlan;
    }
    return false;
  }

  void _forgetVoiceSpeed(SoundHandle handle) {
    _voiceRelativePlaySpeed.remove(handle.id);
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
    if (song == null || !_engine.getIsValidVoiceHandle(handle)) {
      return false;
    }
    final totalWatch = Stopwatch()..start();
    final wasPaused = !_playing || _engine.getPause(handle);
    final previousGain = _engine.getVolume(handle);
    SoundHandle? replacement;
    AudioSource? replacementSource;
    var committed = false;
    var oldVoiceTornDown = false;
    var sourcePreparationMicros = 0;
    var playMicros = 0;
    var parameterMicros = 0;
    var seekMicros = 0;
    var unpauseMicros = 0;
    var fadeMicros = 0;

    try {
      // Phase 1: Fade out the outgoing voice smoothly without touching any
      // per-source filter parameters (especially Freeverb, whose wet=0 yields
      // 2x dry gain).
      if (!wasPaused &&
          previousGain > 0 &&
          _engine.getIsValidVoiceHandle(handle)) {
        final fadeWatch = Stopwatch()..start();
        await _fadeVoiceVolume(
          handle,
          from: previousGain,
          to: 0.0,
          duration: const Duration(milliseconds: 20),
        );
        fadeMicros += fadeWatch.elapsedMicroseconds;
      }

      if (!_initialized ||
          _currentSong?.id != song.id ||
          _handle != handle ||
          !_engine.getIsValidVoiceHandle(handle)) {
        if (_engine.getIsValidVoiceHandle(handle) && !wasPaused) {
          _engine.setVolume(handle, previousGain);
        }
        return false;
      }

      final effectivePlan = activeSpatialFilterPlan;
      if (!spatialFilterPlanRequiresVoiceReplacement(
        _voiceFilterPlan,
        effectivePlan,
      )) {
        _syncVoiceFilterPlanInPlace(handle, source, effectivePlan);
        _applySpatialVoiceImmediately(
          handle,
          source,
          force: true,
          updateVolume: false,
        );
        if (!wasPaused) {
          final targetGain = !_eightDEnabled && !_liveSpaceEnabled
              ? _volume
              : _spatialAudioEngine.targetVoiceVolume(
                  baseVolume: _volume,
                  phase: _spatialAudioEngine.phase,
                  depth: _spatialDepth,
                );
          if (_playing) {
            await _fadeVoiceVolume(
              handle,
              from: _engine.getVolume(handle),
              to: targetGain,
              duration: const Duration(milliseconds: 15),
            );
          } else {
            _engine.setVolume(handle, targetGain);
          }
        }
        if (_playing && _eightDEnabled && !_liveSpaceEnabled) {
          _startSpatialRotation();
        }
        return true;
      }

      // Phase 2: Tear down old handle and AudioSource completely BEFORE
      // calling loadFile(song.path). In flutter_soloud, loadFile(samePath)
      // while the previous AudioSource still exists aliases the same native
      // soundHash/ActiveSound with the old active filters still attached.
      final positionBeforeStop = _engine.getPosition(handle);
      final reloadWatch = Stopwatch()..start();
      _cancelCurrentSourceEndListener();
      _handle = null;
      _audioSource = null;
      _voiceFilterPlan = null;
      oldVoiceTornDown = true;

      if (_engine.getIsValidVoiceHandle(handle)) {
        await _engine.stop(handle);
      }
      _forgetVoiceSpeed(handle);
      await _engine.disposeSource(source);

      if (!_initialized || _currentSong?.id != song.id) {
        return false;
      }

      // Phase 3: Load a clean AudioSource and attach ONLY the target filters
      // (activating filters never triggers Filters::removeFilter).
      var phaseWatch = Stopwatch()..start();
      final candidateSource = await _measurePlaybackTiming(
        'engine.loadFile(spatial transition)',
        () => _engine.loadFile(song.path, mode: LoadMode.disk),
      );
      replacementSource = candidateSource;
      if (!_initialized || _currentSong?.id != song.id) {
        await _engine.disposeSource(candidateSource);
        replacementSource = null;
        return false;
      }

      final applyPlan = activeSpatialFilterPlan;
      _spatialAudioEngine.attachSpatialFilters(
        candidateSource,
        plan: applyPlan,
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

      final targetGain = _volume.clamp(0.0, 1.0).toDouble();
      final initialPlayVolume = targetGain < 0.01 ? 0.01 : targetGain;
      replacement = await _engine.play3d(
        candidateSource,
        x,
        y,
        z,
        volume: initialPlayVolume,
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
      _applyVoiceSpeed(
        replacement,
        source: candidateSource,
        filterPlan: applyPlan,
      );
      if (_shouldLoopCurrentVoice) _engine.setLooping(replacement, true);
      parameterMicros = phaseWatch.elapsedMicroseconds;

      phaseWatch = Stopwatch()..start();
      final targetPosition = wasPaused
          ? positionBeforeStop
          : positionBeforeStop + reloadWatch.elapsed;
      _measurePlaybackTimingSync(
        'engine.seek(spatial transition)',
        () => _engine.seek(replacement!, _boundedPosition(targetPosition)),
      );
      seekMicros = phaseWatch.elapsedMicroseconds;

      final shouldPlay = !wasPaused && _playing;
      final replacementGain = _engine.getVolume(replacement);
      if (shouldPlay) {
        phaseWatch = Stopwatch()..start();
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
          _engine.setPanAbsolute(replacement, 1.0, 1.0);
        }
        _engine.setVolume(replacement, 0);
        _engine.setPause(replacement, false);
        unpauseMicros = phaseWatch.elapsedMicroseconds;

        final fadeWatch = Stopwatch()..start();
        await _fadeVoiceVolume(
          replacement,
          from: 0.0,
          to: replacementGain,
          duration: const Duration(milliseconds: 25),
        );
        fadeMicros += fadeWatch.elapsedMicroseconds;
      } else {
        if (!_eightDEnabled && !_liveSpaceEnabled) {
          if (_engine.getVolume(replacement) >= 0.01) {
            _engine.set3dSourcePosition(replacement, 0, 0, 1);
          }
          _engine.setPanAbsolute(replacement, 1.0, 1.0);
        }
        _engine.setPause(replacement, true);
      }

      if (!_initialized || _currentSong?.id != song.id) {
        if (_engine.getIsValidVoiceHandle(replacement)) {
          await _engine.stop(replacement);
        }
        _forgetVoiceSpeed(replacement);
        await _engine.disposeSource(candidateSource);
        replacement = null;
        replacementSource = null;
        return false;
      }

      final replacementHandle = replacement;
      _engine.setLooping(replacementHandle, _shouldLoopCurrentVoice);
      _handle = replacementHandle;
      _audioSource = candidateSource;
      _listenForCurrentSourceEnd(candidateSource, replacementHandle);
      _voiceFilterPlan = applyPlan;
      committed = true;
      replacement = null;
      replacementSource = null;

      if (_playing && _eightDEnabled && !_liveSpaceEnabled) {
        _startSpatialRotation();
      }
      _debugValidateSpatialVoice('spatial voice switch');
      if (spatialDebugModeTransitionTiming) {
        developer.log(
          'Spatial mode switch: cleanReload=1, '
          'sourcePrepare=${sourcePreparationMicros / 1000}ms, '
          'play3d=${playMicros / 1000}ms, '
          'parameters=${parameterMicros / 1000}ms, '
          'seek=${seekMicros / 1000}ms, '
          'unpause=${unpauseMicros / 1000}ms, '
          'fade=${fadeMicros / 1000}ms, '
          'total=${totalWatch.elapsedMilliseconds}ms',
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
      if (failedReplacement != null) _forgetVoiceSpeed(failedReplacement);
      final failedSource = replacementSource;
      if (failedSource != null) {
        try {
          await _engine.disposeSource(failedSource);
        } catch (_) {}
      }
      if (!oldVoiceTornDown && _engine.getIsValidVoiceHandle(handle)) {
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

  Future<void> _fadeVoiceVolume(
    SoundHandle handle, {
    required double from,
    required double to,
    required Duration duration,
  }) async {
    if (duration <= Duration.zero || !_engine.getIsValidVoiceHandle(handle)) {
      if (_engine.getIsValidVoiceHandle(handle)) {
        _engine.setVolume(handle, to);
      }
      return;
    }
    const step = Duration(milliseconds: 5);
    final elapsed = Stopwatch()..start();
    while (
        elapsed.elapsed < duration && _engine.getIsValidVoiceHandle(handle)) {
      final progress =
          (elapsed.elapsedMicroseconds / duration.inMicroseconds).clamp(
        0.0,
        1.0,
      );
      final eased = (1 - cos(progress * pi)) * 0.5;
      _engine.setVolume(handle, from + (to - from) * eased);
      await Future<void>.delayed(step);
    }
    if (_engine.getIsValidVoiceHandle(handle)) {
      _engine.setVolume(handle, to);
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
    var candidateSong = nextSong;
    var automaticLeastPlayedCandidate = _isQueuedLeastPlayedCandidate(nextSong);
    if (automaticLeastPlayedCandidate &&
        !_isLeastPlayedEligible(candidateSong)) {
      _refreshLeastPlayedNextCandidate();
      if (_queueIndex + 1 >= _queue.length) return;
      candidateSong = _queue[_queueIndex + 1];
      automaticLeastPlayedCandidate =
          _isQueuedLeastPlayedCandidate(candidateSong);
    }
    final previousSong = _currentSong;
    final adapter = _adapter;
    if (adapter != null) {
      if (!adapter.capabilities.supportsNativeCrossfade ||
          previousSong == null ||
          !adapter.hasActiveTrack ||
          candidateSong.path == previousSong.path) {
        return;
      }
      _crossfading = true;
      _crossfadeNextSong = candidateSong;
      _crossfadeAttemptedSongId = previousSong.id;
      _syncOffloadPolicyToAdapter();
      final effectiveDuration = _effectiveNativeCrossfadeDuration();
      if (effectiveDuration <= Duration.zero) {
        _crossfading = false;
        _crossfadeNextSong = null;
        _syncOffloadPolicyToAdapter();
        return;
      }
      try {
        await adapter.startCrossfade(
          _buildTrackSpec(candidateSong),
          effectiveDuration,
        );
      } catch (error) {
        _crossfading = false;
        _crossfadeNextSong = null;
        _replaceFailedCrossfadeCandidate(candidateSong);
        _syncOffloadPolicyToAdapter();
        onPlaybackError?.call(candidateSong, error);
      }
      return;
    }
    final previousHandle = _handle;
    if (previousSong == null ||
        previousHandle == null ||
        !_engine.getIsValidVoiceHandle(previousHandle) ||
        candidateSong.path == previousSong.path) {
      return;
    }
    _crossfading = true;
    _crossfadeNextSong = candidateSong;
    _crossfadeAttemptedSongId = previousSong.id;
    try {
      final source = await _measurePlaybackTiming(
        'engine.loadFile(crossfade)',
        () => _engine.loadFile(candidateSong.path, mode: LoadMode.disk),
      );
      if (!_crossfading || !_playing || _currentSong?.id != previousSong.id) {
        await _engine.disposeSource(source);
        _crossfading = false;
        _crossfadeNextSong = null;
        return;
      }
      if (automaticLeastPlayedCandidate &&
          (!_isLeastPlayedEligible(candidateSong) ||
              !_isQueuedLeastPlayedCandidate(candidateSong))) {
        await _engine.disposeSource(source);
        _crossfading = false;
        _crossfadeNextSong = null;
        _crossfadeAttemptedSongId = null;
        _refreshLeastPlayedNextCandidate();
        _requestPendingModeTransition();
        return;
      }
      final nextSongSettings = _settingsForSong(candidateSong);
      final nextFilterPlan = spatialFilterPlan(
        eightDEnabled: nextSongSettings.eightDEnabled,
        liveSpaceEnabled: nextSongSettings.liveSpaceEnabled,
        liveSpaceTone: nextSongSettings.liveSpaceTone,
        liveSpaceRoom: nextSongSettings.liveSpacePreset,
        liveSpaceSpeed: nextSongSettings.liveSpaceSpeed,
        liveSpacePreservePitch: nextSongSettings.liveSpacePreservePitch,
        pitchSemitones:
            candidateSong.spatialPreset?.segmentAt(0)?.pitchSemitones ??
                candidateSong.spatialPreset?.pitchSemitones ??
                0.0,
        forceAttachPitchShift:
            candidateSong.spatialPreset?.hasPitchAutomation ?? false,
        spatialEffectsUsedForCurrentSong:
            nextSongSettings.eightDEnabled || nextSongSettings.liveSpaceEnabled,
      );
      final nextSegment = candidateSong.spatialPreset?.segmentAt(0);
      final nextHandle = await _playSource(
        source,
        volume: 0,
        filterPlan: nextFilterPlan,
        isCrossfade: true,
        speedOverride: nextSegment?.playbackSpeed ??
            candidateSong.spatialPreset?.playbackSpeed ??
            (nextSongSettings.liveSpaceEnabled
                ? nextSongSettings.liveSpaceSpeed
                : 1.0),
        pitchSemitones: nextSegment?.pitchSemitones ??
            candidateSong.spatialPreset?.pitchSemitones ??
            0.0,
        preservePitchRequested: nextSegment?.liveSpacePreservePitch ??
            nextSongSettings.liveSpacePreservePitch,
      );
      if (!_crossfading ||
          !_playing ||
          _currentSong?.id != previousSong.id ||
          (automaticLeastPlayedCandidate &&
              (!_isLeastPlayedEligible(candidateSong) ||
                  !_isQueuedLeastPlayedCandidate(candidateSong)))) {
        await _engine.stop(nextHandle);
        _forgetVoiceSpeed(nextHandle);
        await _engine.disposeSource(source);
        _crossfading = false;
        _crossfadeNextSong = null;
        _crossfadeAttemptedSongId = null;
        _refreshLeastPlayedNextCandidate();
        _requestPendingModeTransition();
        return;
      }
      final targetVolume = _spatialAudioEngine.targetVoiceVolume(
        baseVolume: _volume,
        phase: _spatialAudioEngine.phase,
        depth: _spatialDepth,
      );
      _crossfadeSource = source;
      _crossfadeHandle = nextHandle;
      _crossfadeFilterPlan = nextFilterPlan;
      _engine.setVolume(nextHandle, 0);
      _engine.fadeVolume(previousHandle, 0, _crossfadeDuration);
      _engine.fadeVolume(nextHandle, targetVolume, _crossfadeDuration);
      _crossfadeTimer = Timer(_crossfadeDuration, () {
        unawaited(
          _finishCrossfade(previousSong, candidateSong, source, nextHandle),
        );
      });
    } catch (error) {
      _crossfading = false;
      _crossfadeNextSong = null;
      _replaceFailedCrossfadeCandidate(candidateSong);
      onPlaybackError?.call(candidateSong, error);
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
    _flushListenTime(clearPendingRemainder: true);
    final previousHandle = _handle;
    final previousSource = _audioSource;
    _cancelCurrentSourceEndListener();
    _handle = handle;
    _audioSource = source;
    _listenForCurrentSourceEnd(source, handle);
    _crossfadeHandle = null;
    _crossfadeSource = null;
    _crossfadeNextSong = null;
    _crossfadeTimer = null;
    _voiceFilterPlan = _crossfadeFilterPlan;
    _crossfadeFilterPlan = null;
    _previousTrackId = previousSong.id;
    _currentSong = nextSong;
    _resetListenClock();
    _resetPlayCountClock();
    _spatialEffectsUsedForCurrentSong = _eightDEnabled || _liveSpaceEnabled;
    final expectedIndex = _queueIndex + 1;
    _queueIndex = resolveQueueIndex(
      _queue,
      nextSong.id,
      expectedIndex: expectedIndex,
    );
    if (_leastPlayedCandidateIndex != null &&
        _queueIndex >= _leastPlayedCandidateIndex!) {
      _leastPlayedCandidateIndex = null;
      _leastPlayedNextCandidateId = null;
    }
    _trimLeastPlayedHistory();
    _duration = nextSong.duration;
    _position = _engine.getPosition(handle);
    await _applySpatialSettingsForSong(nextSong);
    final settledPlan = activeSpatialFilterPlan;
    _spatialAudioEngine.syncGlobalSpatialFilters(settledPlan);
    _voiceFilterPlan = settledPlan;
    _applySpatialVoiceImmediately(handle, source, force: true);
    _listenAccumulator.resetPosition(_position);
    _playSessionId++;
    _playCountEligible = true;
    _playCountCounted = false;
    _playCountAccumulated = Duration.zero;
    if (_playing) {
      _startListenClock();
      _startPlayCountClock();
    }
    _songController.add(nextSong);
    onSongChanged?.call(nextSong);
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    _publishPosition(force: true);
    if (previousHandle != null &&
        _engine.getIsValidVoiceHandle(previousHandle)) {
      await _engine.stop(previousHandle);
    }
    if (previousHandle != null) _forgetVoiceSpeed(previousHandle);
    if (previousSource != null &&
        previousSource.soundHash != source.soundHash) {
      await _engine.disposeSource(previousSource);
    }
    _crossfading = false;
    _refreshLeastPlayedNextCandidate();
    onStateChanged?.call();
    _requestPendingModeTransition();
  }

  Future<void> _cancelCrossfade({bool refreshCandidate = true}) async {
    final adapter = _adapter;
    if (adapter != null) {
      final wasCrossfading = _crossfading || adapter.isCrossfading;
      _crossfadeTimer?.cancel();
      _crossfadeTimer = null;
      _crossfadeAttemptedSongId = null;
      _crossfadeNextSong = null;
      _crossfading = false;
      if (wasCrossfading) {
        await adapter.cancelCrossfade();
        if (refreshCandidate) _refreshLeastPlayedNextCandidate();
        _syncOffloadPolicyToAdapter();
      }
      return;
    }
    final wasCrossfading = _crossfading;
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    _crossfadeAttemptedSongId = null;
    final handle = _crossfadeHandle;
    _crossfadeHandle = null;
    if (handle != null && _engine.getIsValidVoiceHandle(handle)) {
      await _engine.stop(handle);
    }
    if (handle != null) _forgetVoiceSpeed(handle);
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
    if (wasCrossfading && refreshCandidate) _refreshLeastPlayedNextCandidate();
  }

  Future<void> _recordPlayCount(Song song, int sessionId) {
    if ((_playCountCounted && sessionId == _playSessionId) ||
        _playCountWritingSessionId == sessionId) {
      return Future<void>.value();
    }
    _playCountWritingSessionId = sessionId;
    late final Future<void> write;
    write = _writePlayCount(song).then<void>(
      (success) {
        if (_playSessionId == sessionId && _currentSong?.id == song.id) {
          _playCountCounted = success;
          if (!_uiActive && _playing) _syncPositionTimer();
          onStateChanged?.call();
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (_playSessionId == sessionId && _currentSong?.id == song.id) {
          _playCountCounted = false;
          onStateChanged?.call();
        }
        Error.throwWithStackTrace(error, stackTrace);
      },
    ).whenComplete(() {
      if (_playCountWritingSessionId == sessionId) {
        _playCountWritingSessionId = null;
      }
      _playCountWrites.remove(write);
      if (!_uiActive && _playing && _playSessionId == sessionId) {
        _syncPositionTimer();
      }
    });
    _playCountWrites.add(write);
    return write;
  }

  Future<bool> _writePlayCount(Song song) async {
    try {
      await _incrementPlayCount(song);
      return true;
    } catch (error) {
      final callback = onPlayCountError;
      if (callback == null) rethrow;
      callback(song, error);
      return false;
    }
  }

  Future<void> _incrementPlayCount(Song song) async {
    final persistedCount = await _repository.incrementPlayCount(song);
    final latest = _catalog.cast<Song?>().firstWhere(
              (item) => item?.id == song.id,
              orElse: () => null,
            ) ??
        song;
    final updated = latest.copyWith(
      playCount: persistedCount ?? (latest.playCount + 1),
    );
    updateSong(updated);
    await onPlayCountChanged?.call(updated);
    _refreshLeastPlayedNextCandidate();
  }

  void refreshLeastPlayedCandidate() => _refreshLeastPlayedNextCandidate();

  Future<void> setCatalog(List<Song> songs) async {
    _catalog = List.of(songs);
    if (songs.isEmpty) {
      _lastImbalanceNotificationKey = null;
      onLeastPlayedImbalanceCleared?.call();
      _refreshLeastPlayedNextCandidate();
      _reconcileMoodQueue();
    } else {
      updateSongs(songs);
    }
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
    if (updated != null) {
      _currentSong = updated;
      _songController.add(updated);
      onSongChanged?.call(updated);
    }

    _refreshLeastPlayedNextCandidate();
    _reconcileMoodQueue(updatedSongs: replacements.values);
  }

  void setDefaultSpatialSettings(AppSettings settings) {
    _defaultSpatialSettings = settings;
  }

  Future<void> applySpatialSettingsForCurrentSong() =>
      _applySpatialSettingsForSong(_currentSong);

  AppSettings _settingsForSong(Song? song) =>
      song?.spatialPreset?.applyTo(
        _defaultSpatialSettings ?? const AppSettings(),
      ) ??
      _defaultSpatialSettings ??
      activeSpatialSettings;

  Future<void> _applySpatialSettingsForSong(Song? song) async {
    final previousSpeed = playbackSpeed;
    final previousEightD = _eightDEnabled;
    final previousLiveSpace = _liveSpaceEnabled;
    final settings = _settingsForSong(song);
    final preset = song?.spatialPreset;
    _activeSegmentIndex = null;
    _playbackSpeedOverride = preset?.playbackSpeed;
    _pitchSemitones = preset?.pitchSemitones ?? 0.0;
    await _applySpatialConfiguration(settings);
    if (preset != null && preset.segments.isNotEmpty) {
      await _syncSegmentSettingsForPosition(_position, force: true);
    }
    if (_playing && playbackSpeed != previousSpeed) {
      onPositionDiscontinuity?.call();
    }
    if (_eightDEnabled != previousEightD ||
        _liveSpaceEnabled != previousLiveSpace) {
      onSpatialModeChanged?.call();
    }
  }

  Future<void> _applySpatialConfiguration(AppSettings settings) async {
    _deferSpatialVoiceTransition = true;
    _spatialVoiceTransitionPending = false;
    try {
      final settingsUpdate = setSpatialSettings(
        rotationSeconds: settings.orbitSpeedSeconds,
        radius: settings.orbitRadius,
        outputProfile: settings.outputProfile,
        pattern: settings.spatialPattern,
        depth: settings.spatialDepth,
        warmthDb: settings.warmth,
        panWidth: settings.panWidth,
        carSeatPosition: settings.carSeatPosition,
        liveSpaceWidth: settings.liveSpaceWidth,
        liveSpaceDepth: settings.liveSpaceDepth,
        liveSpaceSpeed: settings.liveSpaceSpeed,
        liveSpacePreservePitch: settings.liveSpacePreservePitch,
        liveSpacePreset: settings.liveSpacePreset,
        liveSpaceTone: settings.liveSpaceTone,
      );
      final modeUpdate = setSpatialMode(
        eightDEnabled: settings.eightDEnabled,
        liveSpaceEnabled: settings.liveSpaceEnabled,
      );
      await Future.wait([settingsUpdate, modeUpdate]);
    } finally {
      _deferSpatialVoiceTransition = false;
    }
    if (_spatialVoiceTransitionPending) {
      _spatialVoiceTransitionPending = false;
      await _requestSpatialModeTransition();
    }
    final adapter = _adapter;
    if (adapter != null) {
      await adapter.applySpatialConfig(
        _buildSpatialConfigForSong(_currentSong, forCurrentSong: true),
        isPlaying: _playing,
      );
      _syncOffloadPolicyToAdapter();
      return;
    }
    final handle = _handle;
    final source = _audioSource;
    if (handle != null && source != null) {
      final plan = activeSpatialFilterPlan;
      _applyVoiceSpeed(handle, source: source, filterPlan: plan);
    }
  }

  Future<void> _syncSegmentSettingsForPosition(
    Duration position, {
    bool force = false,
  }) async {
    if (_segmentAutomationPaused && !force) return;
    final previousSpeed = playbackSpeed;
    final preset = _currentSong?.spatialPreset;
    final segments = preset?.segments ?? const <SongSpatialSegment>[];
    if (segments.isEmpty) {
      if (force || _activeSegmentIndex != null) {
        _activeSegmentIndex = null;
        final settings = _settingsForSong(_currentSong);
        _playbackSpeedOverride = preset?.playbackSpeed;
        _pitchSemitones = preset?.pitchSemitones ?? 0.0;
        await _applySpatialConfiguration(settings);
        if (_playing && playbackSpeed != previousSpeed) {
          onPositionDiscontinuity?.call();
        }
      }
      return;
    }

    final segment = preset!.segmentAt(position.inMilliseconds);
    final segmentIndex = segment == null ? null : segments.indexOf(segment);
    if (!force && segmentIndex == _activeSegmentIndex) return;
    _activeSegmentIndex = segmentIndex;
    if (segment == null) {
      _playbackSpeedOverride = preset.playbackSpeed;
      _pitchSemitones = preset.pitchSemitones;
      await _applySpatialConfiguration(_settingsForSong(_currentSong));
      if (_playing && playbackSpeed != previousSpeed) {
        onPositionDiscontinuity?.call();
      }
      return;
    }

    _playbackSpeedOverride = segment.playbackSpeed;
    _pitchSemitones = segment.pitchSemitones;
    final base = preset.applyTo(_defaultSpatialSettings ?? const AppSettings());
    await _applySpatialConfiguration(
      base.copyWith(
        eightDEnabled: segment.eightDEnabled,
        liveSpaceEnabled: segment.liveSpaceEnabled,
        outputProfile: segment.outputProfile,
        carSeatPosition: segment.carSeatPosition,
        spatialPattern: segment.spatialPattern,
        orbitSpeedSeconds: segment.orbitSpeedSeconds,
        orbitRadius: segment.orbitRadius,
        spatialDepth: segment.spatialDepth,
        panWidth: segment.panWidth,
        warmth: segment.warmth,
        liveSpacePreset: segment.liveSpacePreset,
        liveSpaceTone: segment.liveSpaceTone,
        liveSpaceWidth: segment.liveSpaceWidth,
        liveSpaceDepth: segment.liveSpaceDepth,
        liveSpacePreservePitch: segment.liveSpacePreservePitch,
      ),
    );
    if (_playing && playbackSpeed != previousSpeed) {
      onPositionDiscontinuity?.call();
    }
  }

  void setSegmentAutomationPaused(bool paused) {
    _segmentAutomationPaused = paused;
    if (!paused) {
      unawaited(_syncSegmentSettingsForPosition(_position, force: true));
    }
    if (_playing && !_uiActive) _syncPositionTimer();
  }

  Future<void> applySegmentSettings(SongSpatialSegment segment) async {
    _playbackSpeedOverride = segment.playbackSpeed;
    _pitchSemitones = segment.pitchSemitones;
    final base = _settingsForSong(_currentSong);
    await _applySpatialConfiguration(
      base.copyWith(
        eightDEnabled: segment.eightDEnabled,
        liveSpaceEnabled: segment.liveSpaceEnabled,
        outputProfile: segment.outputProfile,
        carSeatPosition: segment.carSeatPosition,
        spatialPattern: segment.spatialPattern,
        orbitSpeedSeconds: segment.orbitSpeedSeconds,
        orbitRadius: segment.orbitRadius,
        spatialDepth: segment.spatialDepth,
        panWidth: segment.panWidth,
        warmth: segment.warmth,
        liveSpacePreset: segment.liveSpacePreset,
        liveSpaceTone: segment.liveSpaceTone,
        liveSpaceWidth: segment.liveSpaceWidth,
        liveSpaceDepth: segment.liveSpaceDepth,
        liveSpacePreservePitch: segment.liveSpacePreservePitch,
      ),
    );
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
    final changed = _repeatMode != mode;
    _repeatMode = mode;
    _repeatOnceReplayPending = false;
    final adapter = _adapter;
    if (adapter != null) {
      if (_initialized && adapter.hasActiveTrack) {
        unawaited(adapter.setLooping(_shouldLoopCurrentVoice));
      }
      _syncNextTrackToAdapter(force: true);
      if (_playing && !_uiActive) _syncPositionTimer();
      if (changed) onRepeatModeChanged?.call(mode);
      onStateChanged?.call();
      return;
    }
    final handle = _handle;
    if (_initialized &&
        handle != null &&
        _engine.getIsValidVoiceHandle(handle)) {
      _engine.setLooping(handle, _shouldLoopCurrentVoice);
    }
    if (changed) onRepeatModeChanged?.call(mode);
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
    bool liveSpacePreservePitch = false,
    LiveSpaceRoomPreset liveSpacePreset = LiveSpaceRoomPreset.liveHall,
    LiveSpaceTonePreset liveSpaceTone = LiveSpaceTonePreset.balanced,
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
        liveSpaceSpeed < liveSpaceMinSpeed ||
        liveSpaceSpeed > liveSpaceMaxSpeed) {
      throw ArgumentError.value(liveSpaceSpeed, 'liveSpaceSpeed');
    }
    final previousPreset = _liveSpacePreset;
    final previousSpeed = playbackSpeed;
    _orbitRadius = radius;
    _outputProfile = outputProfile;
    _spatialPattern = pattern;
    _spatialDepth = depth.clamp(0.0, 1.0);
    _liveSpaceWidth = liveSpaceWidth;
    _liveSpaceDepth = liveSpaceDepth;
    _liveSpaceSpeed =
        liveSpaceSpeed.clamp(liveSpaceMinSpeed, liveSpaceMaxSpeed);
    _liveSpacePreservePitch = liveSpacePreservePitch;
    _liveSpacePreset = liveSpacePreset;
    _liveSpaceTone = liveSpaceTone;
    _warmthDb = warmthDb;
    _rotationSeconds = rotationSeconds;
    _panWidth = panWidth;
    _carSeatPosition = carSeatPosition;
    final adapter = _adapter;
    if (adapter != null) {
      if (_playing && previousSpeed != playbackSpeed) {
        onPositionDiscontinuity?.call();
      }
      if (!_deferSpatialVoiceTransition) {
        final smoothUnderwater =
            _liveSpacePreset == LiveSpaceRoomPreset.underwater ||
                previousPreset == LiveSpaceRoomPreset.underwater;
        await adapter.applySpatialConfig(
          _buildSpatialConfigForSong(
            _currentSong,
            forCurrentSong: true,
            smoothBiquadTransition: smoothUnderwater,
          ),
          isPlaying: _playing,
        );
        _syncOffloadPolicyToAdapter();
      }
      if (_playing && !_uiActive) _syncPositionTimer();
      return;
    }
    if (_initialized) {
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
        tone: _liveSpaceTone,
      );
    }
    if (_playing && previousSpeed != playbackSpeed) {
      onPositionDiscontinuity?.call();
    }
    final targetFilterPlan = activeSpatialFilterPlan;
    final transitionRunning = _modeTransitionFuture != null;
    final transitionRequired = _syncVoiceFilterPlanInPlace(
          _handle,
          _audioSource,
          targetFilterPlan,
        ) ||
        transitionRunning;
    if (_crossfading) {
      _syncVoiceFilterPlanInPlace(
        _crossfadeHandle,
        _crossfadeSource,
        targetFilterPlan,
        crossfade: true,
      );
    }
    if (!transitionRequired) {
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
    if (transitionRequired) {
      if (_deferSpatialVoiceTransition) {
        _spatialVoiceTransitionPending = true;
      } else {
        await _requestSpatialModeTransition();
      }
    }
  }

  Future<void> setCrossfadeDuration(Duration duration) async {
    if (duration.isNegative || duration > const Duration(seconds: 12)) {
      throw ArgumentError.value(duration, 'duration');
    }
    _crossfadeDuration = duration;
    if (duration == Duration.zero) {
      await _cancelCrossfade();
    }
    _syncNextTrackToAdapter(force: true);
    _syncPositionTimer();
    _syncOffloadPolicyToAdapter();
  }

  Duration _effectiveNativeCrossfadeDuration() {
    if (_crossfadeDuration <= Duration.zero ||
        _duration <= const Duration(seconds: 2)) {
      return Duration.zero;
    }
    final speed = playbackSpeed.clamp(liveSpaceMinSpeed, liveSpaceMaxSpeed);
    final halfTrackWallMs = (_duration.inMilliseconds / (2.0 * speed)).floor();
    final clampedMs = _crossfadeDuration.inMilliseconds < halfTrackWallMs
        ? _crossfadeDuration.inMilliseconds
        : halfTrackWallMs;
    if (clampedMs < 250) return Duration.zero;
    return Duration(milliseconds: clampedMs);
  }

  void _syncSpatialEngineState() {
    if (_adapter != null || !_initialized) return;
    _spatialAudioEngine.setEnabled(_eightDEnabled);
    _spatialAudioEngine.setLiveSpaceEnabled(_liveSpaceEnabled);
    if (!_playing) _spatialAudioEngine.pauseRotation();
  }

  void restorePlayerState(
    PlayerState? state, {
    Set<String>? availableMoods,
    bool applySpatialSettings = true,
  }) {
    if (state == null) return;
    // Khôi phục vị trí nhưng chờ người dùng bấm phát.
    if (availableMoods != null) {
      final canonicalByLower = {
        for (final mood in availableMoods) mood.toLowerCase(): mood,
      };
      _selectedMoods = {
        for (final mood in state.selectedMoods)
          if (canonicalByLower[mood.toLowerCase()] case final canonical?)
            canonical,
      };
    } else {
      _selectedMoods = Set.of(state.selectedMoods);
    }
    final requiresMoods = switch (state.shuffleMode) {
      ShuffleMode.mood || ShuffleMode.leastPlayedMood => true,
      ShuffleMode.off ||
      ShuffleMode.uniform ||
      ShuffleMode.leastPlayed =>
        false,
    };
    _shuffleMode = requiresMoods && _selectedMoods.isEmpty
        ? ShuffleMode.off
        : state.shuffleMode;
    _eightDEnabled = state.isEightDEnabled;
    _liveSpaceEnabled = state.isLiveSpaceEnabled && !_eightDEnabled;
    _syncSpatialEngineState();
    final songsById = {for (final song in _catalog) song.id: song};
    _cycleSongs = state.cycleSongIds
        .map((id) => songsById[id])
        .whereType<Song>()
        .toList();
    _queue = state.queueSongIds
        .map((id) => songsById[id])
        .whereType<Song>()
        .toList();
    _currentSong = songsById[state.currentSongId];
    if (_currentSong != null &&
        !_queue.any((song) => song.id == _currentSong!.id)) {
      _queue.insert(0, _currentSong!);
    }
    final savedIndex = state.queueIndex >= 0 ? state.queueIndex : null;
    _queueIndex = _currentSong == null
        ? -1
        : _isLeastPlayedMode
            ? resolveQueueIndex(
                _queue,
                _currentSong!.id,
                expectedIndex: savedIndex,
              )
            : (savedIndex != null &&
                    savedIndex < _queue.length &&
                    _queue[savedIndex].id == _currentSong!.id
                ? savedIndex
                : _queue.indexWhere((song) => song.id == _currentSong!.id));
    _leastPlayedCandidateIndex = null;
    _lastImbalanceNotificationKey = null;
    _spatialEffectsUsedForCurrentSong =
        _currentSong != null && (_eightDEnabled || _liveSpaceEnabled);
    _trimLeastPlayedHistory();
    _leastPlayedHistory
      ..clear()
      ..addAll(_queue.take(_queueIndex < 0 ? 0 : _queueIndex));
    _duration = _currentSong?.duration ?? Duration.zero;
    _position = _boundedPosition(Duration(milliseconds: state.positionMs));
    _restoredFromState = _currentSong != null && _position > Duration.zero;
    _playCountEligible = _currentSong != null && !state.playCountCounted;
    _playCountCounted = state.playCountCounted;
    _playCountWritingSessionId = null;
    _playCountAccumulated =
        Duration(milliseconds: state.playCountAccumulatedMs);
    _resumeWithoutPlayCount = false;
    _listenAccumulator.restorePending(
      Duration(milliseconds: state.pendingListenMs),
    );
    _resetListenClock();
    _resetPlayCountClock();
    if (_isLeastPlayedMode &&
        _queueIndex >= 0 &&
        _queue.length > _queueIndex + 2) {
      _queue.removeRange(_queueIndex + 2, _queue.length);
    }
    _leastPlayedNextCandidateId =
        _isLeastPlayedMode && _queueIndex + 1 < _queue.length
            ? _queue[_queueIndex + 1].id
            : null;
    _leastPlayedCandidateIndex =
        _leastPlayedNextCandidateId != null ? _queueIndex + 1 : null;
    if (applySpatialSettings) {
      unawaited(_applySpatialSettingsForSong(_currentSong));
    }
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    if (_isLeastPlayedMode) _refreshLeastPlayedNextCandidate();
    onSongChanged?.call(_currentSong);
    _publishPosition(force: true);
    _songController.add(_currentSong);
    _syncNextTrackToAdapter(force: true);
    _syncOffloadPolicyToAdapter();
    onStateChanged?.call();
  }

  void setSleepAtTrackEnd(bool enabled) {
    _sleepAtTrackEnd = enabled;
    _syncNextTrackToAdapter(force: true);
    if (_playing && !_uiActive) _syncPositionTimer();
    if (!enabled && !_playing) {
      _scheduleAudioDeinit();
    }
  }

  void setSleepTimerActive(bool active) {
    if (!active && !_playing) {
      _scheduleAudioDeinit();
    }
  }

  Future<void> playFrom(List<Song> songs, Song selected) {
    if (songs.isEmpty) return Future<void>.value();
    final selectedIndex = songs.indexWhere((song) => song.id == selected.id);
    if (selectedIndex < 0) {
      return Future<void>.error(
        ArgumentError('Selected song is not in the playlist.'),
      );
    }
    return _runPlaybackOperation(() => _playFrom(songs, selected));
  }

  Future<void> _playFrom(List<Song> songs, Song selected) async {
    if (songs.isEmpty) return;
    final selectedIndex = songs.indexWhere((song) => song.id == selected.id);
    if (selectedIndex < 0) {
      throw ArgumentError('Selected song is not in the playlist.');
    }
    _cycleSongs = List.of(songs);
    _leastPlayedHistory.clear();
    final (startingQueue, initialIndex) = switch (_shuffleMode) {
      ShuffleMode.off => (List<Song>.of(songs), selectedIndex),
      ShuffleMode.uniform => (
          [
            selected,
            ...fisherYatesShuffle(
              songs.where((song) => song.id != selected.id).toList(),
              _random,
            ),
          ],
          0,
        ),
      ShuffleMode.mood => (
          songsForMoodShuffle(
            _catalog,
            _selectedMoods,
            _random,
            currentSong: selected,
          ),
          0,
        ),
      ShuffleMode.leastPlayed => (_leastPlayedQueue(selected), 0),
      ShuffleMode.leastPlayedMood => (
          _leastPlayedQueue(selected, moods: _selectedMoods),
          0,
        ),
    };
    await _setQueue(startingQueue, initialIndex);
    if (_isLeastPlayedMode) _notifyLeastPlayedImbalanceIfNeeded();
  }

  Future<void> setShuffleMode(
    ShuffleMode mode, {
    Set<String> selectedMoods = const {},
  }) async {
    switch (mode) {
      case ShuffleMode.mood:
      case ShuffleMode.leastPlayedMood:
        if (selectedMoods.isEmpty) {
          throw ArgumentError('Select at least one mood for mood shuffle.');
        }
        break;
      case ShuffleMode.off:
      case ShuffleMode.uniform:
      case ShuffleMode.leastPlayed:
        break;
    }

    final wasCrossfading = _crossfading || (_adapter?.isCrossfading ?? false);
    if (wasCrossfading) {
      await _cancelCrossfade(refreshCandidate: false);
    }

    _shuffleMode = mode;
    _selectedMoods = Set.of(selectedMoods);
    _leastPlayedCandidateIndex = null;
    _lastImbalanceNotificationKey = null;
    final leastPlayedMode = switch (mode) {
      ShuffleMode.leastPlayed || ShuffleMode.leastPlayedMood => true,
      ShuffleMode.off || ShuffleMode.uniform || ShuffleMode.mood => false,
    };
    if (!leastPlayedMode) {
      onLeastPlayedImbalanceCleared?.call();
    }
    onStateChanged?.call();
    final current = _currentSong;
    if (current == null) {
      if (leastPlayedMode) _notifyLeastPlayedImbalanceIfNeeded();
      return;
    }

    final rawHistory = _queue.take(_queueIndex < 0 ? 0 : _queueIndex).toList();
    if (leastPlayedMode && rawHistory.isEmpty) {
      rawHistory.addAll(_leastPlayedHistory);
    }
    final history = leastPlayedMode && rawHistory.length > maxLeastPlayedHistory
        ? rawHistory.sublist(rawHistory.length - maxLeastPlayedHistory)
        : rawHistory;
    final replacementQueue = switch (mode) {
      ShuffleMode.off => () {
          final regularQueue =
              List<Song>.of(_cycleSongs.isEmpty ? _catalog : _cycleSongs);
          if (!regularQueue.any((song) => song.id == current.id)) {
            regularQueue.insert(0, current);
          }
          return regularQueue;
        }(),
      ShuffleMode.uniform => () {
          final source = _cycleSongs.isEmpty ? _catalog : _cycleSongs;
          final remaining =
              source.where((song) => song.id != current.id).toList();
          return [current, ...fisherYatesShuffle(remaining, _random)];
        }(),
      ShuffleMode.mood => songsForMoodShuffle(
          _catalog,
          _selectedMoods,
          _random,
          currentSong: current,
        ),
      ShuffleMode.leastPlayed ||
      ShuffleMode.leastPlayedMood =>
        _leastPlayedQueue(
          current,
          history: history,
          moods: mode == ShuffleMode.leastPlayedMood ? selectedMoods : const {},
        ),
    };
    _replaceQueueKeepingCurrent(
      replacementQueue,
      preferredIndex: leastPlayedMode ? history.length : null,
    );
    _leastPlayedHistory
      ..clear()
      ..addAll(history);
    if (leastPlayedMode) _notifyLeastPlayedImbalanceIfNeeded();
    if (wasCrossfading && _playing) _syncPositionTimer();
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
    _syncNextTrackToAdapter(force: true);
  }

  void _trimLeastPlayedHistory() {
    if (!_isLeastPlayedMode || _queueIndex <= maxLeastPlayedHistory) return;
    final excess = _queueIndex - maxLeastPlayedHistory;
    _queue.removeRange(0, excess);
    _queueIndex -= excess;
    final candidateIndex = _leastPlayedCandidateIndex;
    if (candidateIndex != null) {
      final shifted = candidateIndex - excess;
      _leastPlayedCandidateIndex = shifted > _queueIndex ? shifted : null;
      if (_leastPlayedCandidateIndex == null) {
        _leastPlayedNextCandidateId = null;
      }
    }
    _leastPlayedHistory
      ..clear()
      ..addAll(_queue.take(_queueIndex));
  }

  List<Song> _leastPlayedQueue(
    Song current, {
    List<Song> history = const [],
    Set<String> moods = const {},
    LeastPlayedRules? precomputedRules,
  }) {
    final trimmedHistory = history.length > maxLeastPlayedHistory
        ? history.sublist(history.length - maxLeastPlayedHistory)
        : history;
    final next = weightedLeastPlayedChoice(
      _catalog,
      _random,
      excludingId: current.id,
      moods: moods,
      maxGap: _leastPlayedMaxGap,
      precomputedRules: precomputedRules,
    );
    _leastPlayedNextCandidateId = next?.id;
    _leastPlayedCandidateIndex =
        next == null ? null : trimmedHistory.length + 1;
    return [...trimmedHistory, current, if (next != null) next];
  }

  bool get _isLeastPlayedMode => switch (_shuffleMode) {
        ShuffleMode.leastPlayed || ShuffleMode.leastPlayedMood => true,
        ShuffleMode.off || ShuffleMode.uniform || ShuffleMode.mood => false,
      };

  Set<String> get _leastPlayedMoods => switch (_shuffleMode) {
        ShuffleMode.leastPlayedMood => _selectedMoods,
        ShuffleMode.off ||
        ShuffleMode.uniform ||
        ShuffleMode.leastPlayed ||
        ShuffleMode.mood =>
          const {},
      };

  bool _isLeastPlayedEligible(
    Song song, {
    LeastPlayedRules? precomputedRules,
  }) {
    final moods = _leastPlayedMoods.map((mood) => mood.toLowerCase()).toSet();
    if (moods.isNotEmpty &&
        !song.moodTags.any((mood) => moods.contains(mood.toLowerCase()))) {
      return false;
    }
    final rules = precomputedRules ??
        LeastPlayedRules(
          _catalog,
          moods: moods,
          maxGap: _leastPlayedMaxGap,
        );
    return rules.isEligible(song);
  }

  bool _isQueuedLeastPlayedCandidate(Song song) {
    final candidateIndex = _leastPlayedCandidateIndex;
    return _isLeastPlayedMode &&
        candidateIndex != null &&
        candidateIndex == _queueIndex + 1 &&
        candidateIndex < _queue.length &&
        _queue[candidateIndex].id == song.id &&
        _leastPlayedNextCandidateId == song.id;
  }

  bool _isValidAutoLeastPlayedCandidate(
    Song candidate, {
    required LeastPlayedRules rules,
    int? precedingId,
  }) {
    if (!_catalog.any((song) => song.id == candidate.id)) return false;
    if (!_isLeastPlayedEligible(candidate, precomputedRules: rules)) {
      return false;
    }
    if (precedingId != null && candidate.id == precedingId) {
      final hasOtherEligible = rules.songs.any(
        (song) => song.id != precedingId && rules.isEligible(song),
      );
      if (hasOtherEligible || rules.blockedSongs.isNotEmpty) {
        return false;
      }
    }
    return true;
  }

  Song? _pickLeastPlayedCandidateExcluding(
    Set<int> excludedIds, {
    LeastPlayedRules? precomputedRules,
  }) {
    final rules = precomputedRules ??
        LeastPlayedRules(
          _catalog,
          moods: _leastPlayedMoods,
          maxGap: _leastPlayedMaxGap,
        );
    final candidates = rules.songs
        .where(
          (song) => !excludedIds.contains(song.id) && rules.isEligible(song),
        )
        .toList();
    if (candidates.isEmpty) return null;
    final weights = candidates.map(rules.weightOf).toList();
    final totalWeight = weights.fold<double>(0, (sum, weight) => sum + weight);
    var choice = _random.nextDouble() * totalWeight;
    for (var i = 0; i < candidates.length; i++) {
      choice -= weights[i];
      if (choice <= 0) return candidates[i];
    }
    return candidates.last;
  }

  void _replaceFailedCrossfadeCandidate(Song failedSong) {
    final nextIndex = _queueIndex + 1;
    if (_queueIndex < 0 ||
        nextIndex >= _queue.length ||
        _queue[nextIndex].id != failedSong.id) {
      _syncNextTrackToAdapter(force: true);
      return;
    }
    switch (_shuffleMode) {
      case ShuffleMode.off:
        _syncNextTrackToAdapter(force: true);
        return;
      case ShuffleMode.uniform:
      case ShuffleMode.mood:
        _queue.removeAt(nextIndex);
        onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
        _syncNextTrackToAdapter(force: true);
        onStateChanged?.call();
        return;
      case ShuffleMode.leastPlayed:
      case ShuffleMode.leastPlayedMood:
        if (_leastPlayedCandidateIndex != null &&
            _leastPlayedCandidateIndex! > nextIndex) {
          _queue.removeAt(nextIndex);
          _leastPlayedCandidateIndex = _leastPlayedCandidateIndex! - 1;
          onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
          _refreshLeastPlayedNextCandidate();
          _syncNextTrackToAdapter(force: true);
          onStateChanged?.call();
          return;
        }
        final rules = LeastPlayedRules(
          _catalog,
          moods: _leastPlayedMoods,
          maxGap: _leastPlayedMaxGap,
        );
        final excludedIds = <int>{
          if (_currentSong != null) _currentSong!.id,
          failedSong.id,
        };
        final replacement = _pickLeastPlayedCandidateExcluding(
          excludedIds,
          precomputedRules: rules,
        );
        if (replacement == null) {
          _queue.removeAt(nextIndex);
          _leastPlayedCandidateIndex = null;
          _leastPlayedNextCandidateId = null;
        } else {
          _queue[nextIndex] = replacement;
          _leastPlayedCandidateIndex = nextIndex;
          _leastPlayedNextCandidateId = replacement.id;
        }
        onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
        _syncNextTrackToAdapter(force: true);
        _notifyLeastPlayedImbalanceIfNeeded(precomputedRules: rules);
        onStateChanged?.call();
        return;
    }
  }

  void _reconcileMoodQueue({Iterable<Song> updatedSongs = const []}) {
    if (_shuffleMode != ShuffleMode.mood ||
        _currentSong == null ||
        _queueIndex < 0) {
      return;
    }
    if (_crossfading &&
        _crossfadeNextSong != null &&
        !_songMatchesSelectedMoods(_crossfadeNextSong!)) {
      unawaited(_cancelCrossfade(refreshCandidate: false));
    }
    final catalogIds = {for (final song in _catalog) song.id};
    var changed = false;
    for (var i = _queue.length - 1; i > _queueIndex; i--) {
      final song = _queue[i];
      if (!catalogIds.contains(song.id) || !_songMatchesSelectedMoods(song)) {
        _queue.removeAt(i);
        changed = true;
      }
    }
    if (updatedSongs.isNotEmpty) {
      final queuedIds = {for (final song in _queue) song.id};
      for (final song in updatedSongs) {
        if (song.id == _currentSong!.id ||
            queuedIds.contains(song.id) ||
            !catalogIds.contains(song.id) ||
            !_songMatchesSelectedMoods(song)) {
          continue;
        }
        final remainingSlots = _queue.length - _queueIndex;
        final insertAt = _queueIndex + 1 + _random.nextInt(remainingSlots);
        _queue.insert(insertAt, song);
        queuedIds.add(song.id);
        changed = true;
      }
    }
    if (!changed) return;
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    _syncNextTrackToAdapter(force: true);
    onStateChanged?.call();
  }

  void _refreshLeastPlayedNextCandidate() {
    if (!_isLeastPlayedMode || _currentSong == null || _queueIndex < 0) {
      return;
    }
    final rules = LeastPlayedRules(
      _catalog,
      moods: _leastPlayedMoods,
      maxGap: _leastPlayedMaxGap,
    );
    if (_crossfading) {
      final nextSong = _crossfadeNextSong;
      if (nextSong != null &&
          nextSong.id == _leastPlayedNextCandidateId &&
          !_isValidAutoLeastPlayedCandidate(
            nextSong,
            rules: rules,
            precedingId: _currentSong!.id,
          )) {
        unawaited(_cancelCrossfade());
      }
      return;
    }
    _trimLeastPlayedHistory();
    final candidateIndex = _leastPlayedCandidateIndex;
    if (candidateIndex != null &&
        (candidateIndex <= _queueIndex ||
            candidateIndex >= _queue.length ||
            _queue[candidateIndex].id != _leastPlayedNextCandidateId)) {
      _leastPlayedCandidateIndex = null;
      _leastPlayedNextCandidateId = null;
    }
    final activeCandidateIndex = _leastPlayedCandidateIndex;
    if (activeCandidateIndex != null) {
      final queuedCandidate = _queue[activeCandidateIndex];
      final precedingId = activeCandidateIndex > 0
          ? _queue[activeCandidateIndex - 1].id
          : _currentSong!.id;
      final candidateStillValid = _isValidAutoLeastPlayedCandidate(
        queuedCandidate,
        rules: rules,
        precedingId: precedingId,
      );
      if (candidateStillValid) {
        _notifyLeastPlayedImbalanceIfNeeded(precomputedRules: rules);
        return;
      }
      final next = weightedLeastPlayedChoice(
        _catalog,
        _random,
        excludingId: precedingId,
        moods: _leastPlayedMoods,
        maxGap: _leastPlayedMaxGap,
        precomputedRules: rules,
      );
      if (next == null) {
        _queue.removeAt(activeCandidateIndex);
        _leastPlayedCandidateIndex = null;
        _leastPlayedNextCandidateId = null;
      } else {
        _queue[activeCandidateIndex] = next;
        _leastPlayedNextCandidateId = next.id;
      }
      onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
      _syncNextTrackToAdapter(force: true);
    } else if (_queueIndex == _queue.length - 1) {
      final history = _queue.take(_queueIndex).toList();
      final updated = _leastPlayedQueue(
        _currentSong!,
        history: history,
        moods: _leastPlayedMoods,
        precomputedRules: rules,
      );
      _replaceQueueKeepingCurrent(updated, preferredIndex: history.length);
      _leastPlayedHistory
        ..clear()
        ..addAll(history);
    } else {
      final nextIndex = _queueIndex + 1;
      final upcoming = _queue[nextIndex];
      if (_isValidAutoLeastPlayedCandidate(
        upcoming,
        rules: rules,
        precedingId: _currentSong!.id,
      )) {
        _leastPlayedCandidateIndex = nextIndex;
        _leastPlayedNextCandidateId = upcoming.id;
        _notifyLeastPlayedImbalanceIfNeeded(precomputedRules: rules);
        return;
      }
      final next = weightedLeastPlayedChoice(
        _catalog,
        _random,
        excludingId: _currentSong!.id,
        moods: _leastPlayedMoods,
        maxGap: _leastPlayedMaxGap,
        precomputedRules: rules,
      );
      if (next == null) {
        _queue.removeRange(nextIndex, _queue.length);
        _leastPlayedCandidateIndex = null;
        _leastPlayedNextCandidateId = null;
      } else {
        _queue[nextIndex] = next;
        if (_queue.length > nextIndex + 1) {
          _queue.removeRange(nextIndex + 1, _queue.length);
        }
        _leastPlayedCandidateIndex = nextIndex;
        _leastPlayedNextCandidateId = next.id;
      }
      onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
      _syncNextTrackToAdapter(force: true);
    }
    _notifyLeastPlayedImbalanceIfNeeded(precomputedRules: rules);
    onStateChanged?.call();
  }

  Future<bool> reconcileMoodTags(
    Set<String> availableMoods, {
    String? oldName,
    String? newName,
  }) async {
    final canonicalByLower = {
      for (final mood in availableMoods) mood.toLowerCase(): mood,
    };
    final updated = <String>{};
    for (final mood in _selectedMoods) {
      if (oldName != null && mood.toLowerCase() == oldName.toLowerCase()) {
        final canonicalNew =
            newName == null ? null : canonicalByLower[newName.toLowerCase()];
        if (canonicalNew != null) {
          updated.add(canonicalNew);
        }
      } else if (canonicalByLower[mood.toLowerCase()] case final canonical?) {
        updated.add(canonical);
      }
    }
    final selectionChanged = oldName != null ||
        newName != null ||
        updated.length != _selectedMoods.length ||
        !updated.every(_selectedMoods.contains);
    _selectedMoods = updated;
    final moodMode = switch (_shuffleMode) {
      ShuffleMode.mood || ShuffleMode.leastPlayedMood => true,
      ShuffleMode.off ||
      ShuffleMode.uniform ||
      ShuffleMode.leastPlayed =>
        false,
    };
    final turnedOff = moodMode && updated.isEmpty;
    if (turnedOff) {
      await setShuffleMode(ShuffleMode.off);
    } else if (moodMode && selectionChanged) {
      await setShuffleMode(_shuffleMode, selectedMoods: updated);
    } else if (_shuffleMode == ShuffleMode.mood) {
      if (_crossfading &&
          _crossfadeNextSong != null &&
          !_songMatchesSelectedMoods(_crossfadeNextSong!)) {
        await _cancelCrossfade(refreshCandidate: false);
      }
      _reconcileMoodQueue();
    } else {
      _refreshLeastPlayedNextCandidate();
      onStateChanged?.call();
    }
    return turnedOff;
  }

  bool _songMatchesSelectedMoods(Song song) {
    final selectedMoods =
        _selectedMoods.map((mood) => mood.toLowerCase()).toSet();
    return song.moodTags.any(
      (mood) => selectedMoods.contains(mood.toLowerCase()),
    );
  }

  List<Song> _moodSongs() => _catalog.where(_songMatchesSelectedMoods).toList();

  Future<void> playSong(Song song, {List<Song>? playlist}) =>
      _runPlaybackOperation(() => _playSong(song, playlist: playlist));

  Future<void> _playSong(Song song, {List<Song>? playlist}) async {
    if (song.id != _currentSong?.id) _cancelOnceRepeat();
    switch (_shuffleMode) {
      case ShuffleMode.leastPlayed:
      case ShuffleMode.leastPlayedMood:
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
        if (history.length > maxLeastPlayedHistory) {
          history.removeRange(0, history.length - maxLeastPlayedHistory);
        }
        _leastPlayedHistory
          ..clear()
          ..addAll(history);
        await _setQueue(
          _leastPlayedQueue(
            song,
            history: history,
            moods: _leastPlayedMoods,
          ),
          history.length,
        );
        _notifyLeastPlayedImbalanceIfNeeded();
        return;
      case ShuffleMode.mood:
        final selectedPlaylist = _moodSongs();
        if (!selectedPlaylist.any((candidate) => candidate.id == song.id)) {
          selectedPlaylist.insert(0, song);
        }
        await _playFrom(selectedPlaylist, song);
        return;
      case ShuffleMode.off:
      case ShuffleMode.uniform:
        final selectedPlaylist = playlist ?? _catalog;
        await _playFrom(
          selectedPlaylist.isEmpty ? [song] : selectedPlaylist,
          song,
        );
        return;
    }
  }

  Future<void> _setQueue(List<Song> songs, int index) async {
    if (songs.isEmpty) return;
    if (index < 0 || index >= songs.length) {
      throw RangeError.index(index, songs, 'index');
    }
    final previousId = _currentSong?.id;
    _queue = List.of(songs);
    _queueIndex = index;
    _leastPlayedCandidateIndex = _isLeastPlayedMode &&
            _leastPlayedNextCandidateId != null &&
            index + 1 < _queue.length &&
            _queue[index + 1].id == _leastPlayedNextCandidateId
        ? index + 1
        : null;
    _flushListenTime(clearPendingRemainder: true);
    _resetListenClock();
    _resetPlayCountClock();
    _playCountEligible = false;
    if (previousId != null && previousId != _queue[index].id) {
      _previousTrackId = previousId;
    }
    _currentSong = _queue[index];
    _duration = _currentSong!.duration;
    _position = Duration.zero;
    _listenAccumulator.resetPosition(Duration.zero);
    _songController.add(_currentSong);
    onSongChanged?.call(_currentSong);
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    _publishPosition(force: true);
    onStateChanged?.call();
    await initialize();
    await _startSong(_queue[index], songAlreadyAnnounced: true);
  }

  Future<void> _startSong(
    Song song, {
    Duration initialPosition = Duration.zero,
    bool startPaused = false,
    bool countPlay = true,
    bool playCountCounted = false,
    Duration initialAccumulatedPlayTime = Duration.zero,
    bool songAlreadyAnnounced = false,
  }) async {
    final generation = ++_playbackGeneration;
    _songStartCount++;
    try {
      await _waitForModeTransition();
      if (generation != _playbackGeneration) return;
      _cancelAudioDeinitTimer();
      await _waitForAudioDeinit();
      if (generation != _playbackGeneration) return;
      final switchingSongs =
          _currentSong != null && _currentSong!.id != song.id;
      final previousSongId = _currentSong?.id;
      _flushListenTime(clearPendingRemainder: switchingSongs);
      _resetListenClock();
      _resetPlayCountClock();
      _playCountEligible = false;
      await _cancelCrossfade();
      if (generation != _playbackGeneration) return;
      _modeTransitionPending = false;
      _spatialEffectsUsedForCurrentSong = _eightDEnabled || _liveSpaceEnabled;
      var candidate = song;
      var candidateCountPlay = countPlay;
      var candidatePlayCountCounted = playCountCounted;
      var startPosition = initialPosition;
      var skipSongAnnouncement = songAlreadyAnnounced;
      var recoveredFromUnavailable = false;
      var loadBackendRetries = 0;
      var playBackendRetries = 0;
      candidateLoop:
      while (true) {
        await _stopCurrentSource(markPaused: false);
        if (generation != _playbackGeneration) return;
        if (previousSongId != null && previousSongId != candidate.id) {
          _previousTrackId = previousSongId;
        }
        final isNewSession = previousSongId != candidate.id ||
            (!candidatePlayCountCounted &&
                initialAccumulatedPlayTime == Duration.zero &&
                startPosition == Duration.zero);
        if (isNewSession) {
          _playSessionId++;
        }
        _currentSong = candidate;
        _restoredFromState = false;
        _crossfadeAttemptedSongId = null;
        if (!skipSongAnnouncement) {
          _songController.add(candidate);
        }
        _duration = candidate.duration;
        _position = _boundedPosition(startPosition);
        _listenAccumulator.resetPosition(_position);
        _playCountEligible = candidateCountPlay;
        _playCountCounted = candidatePlayCountCounted;
        _playCountAccumulated = candidate.id == song.id
            ? initialAccumulatedPlayTime
            : Duration.zero;
        _resetPlayCountClock();
        _completing = false;
        await _applySpatialSettingsForSong(candidate);
        if (generation != _playbackGeneration) return;
        if (!skipSongAnnouncement) {
          onSongChanged?.call(candidate);
          _publishPosition(force: true);
        }
        skipSongAnnouncement = false;

        final adapter = _adapter;
        if (adapter != null) {
          if (!startPaused) {
            await _setAudioSessionActive(true, force: !_playing);
            if (generation != _playbackGeneration) return;
          }
          await initialize();
          if (generation != _playbackGeneration) return;
          try {
            await adapter.playTrack(
              _buildTrackSpec(candidate, forCurrentSong: true),
              initialPosition: _position,
              paused: startPaused,
              looping: _shouldLoopCurrentVoice,
              volume: _volume,
            );
          } on AudioTrackLoadException catch (error) {
            final next = await _handleUnavailableSong(candidate, error);
            if (next == null || generation != _playbackGeneration) return;
            recoveredFromUnavailable = true;
            candidate = next;
            candidateCountPlay = true;
            candidatePlayCountCounted = false;
            startPosition = Duration.zero;
            continue candidateLoop;
          } catch (error) {
            await _stopCurrentSource(markPaused: false);
            _setPlaying(false);
            onPlaybackError?.call(candidate, error);
            await _setAudioSessionActive(false);
            rethrow;
          }
          if (generation != _playbackGeneration) return;
          if (_lastErrorGeneration == generation &&
              _lastErrorSongId == candidate.id) {
            _setPlaying(false);
            return;
          }
          _syncRealDuration(adapter.activeTrackDuration);
          if (!startPaused) {
            final wasAlreadyPlaying = _playing;
            _setPlaying(true);
            _startListenClock();
            _startPlayCountClock();
            if (_eightDEnabled &&
                !adapter.capabilities.handlesSpatialRotationNatively) {
              _startSpatialRotation();
            }
            if (wasAlreadyPlaying) {
              onPositionDiscontinuity?.call();
            }
          }
          _publishPosition(force: true);
          if (recoveredFromUnavailable && _isLeastPlayedMode) {
            _refreshLeastPlayedNextCandidate();
          }
          _syncNextTrackToAdapter(force: true);
          _syncOffloadPolicyToAdapter();
          if (!startPaused) _syncPositionTimer();
          onStateChanged?.call();
          return;
        }

        late final AudioSource source;
        while (true) {
          if (!startPaused) {
            await _setAudioSessionActive(true, force: !_playing);
            if (generation != _playbackGeneration) return;
          }
          await initialize();
          if (generation != _playbackGeneration) return;
          try {
            source = await _measurePlaybackTiming(
              'engine.loadFile',
              () => _engine.loadFile(candidate.path, mode: LoadMode.disk),
            );
            loadBackendRetries = 0;
            break;
          } on SoLoudFileNotFoundException catch (error) {
            final next = await _handleUnavailableSong(candidate, error);
            if (next == null || generation != _playbackGeneration) return;
            recoveredFromUnavailable = true;
            candidate = next;
            candidateCountPlay = true;
            candidatePlayCountCounted = false;
            startPosition = Duration.zero;
            loadBackendRetries = 0;
            playBackendRetries = 0;
            continue candidateLoop;
          } on SoLoudFileLoadFailedException catch (error) {
            final next = await _handleUnavailableSong(candidate, error);
            if (next == null || generation != _playbackGeneration) return;
            recoveredFromUnavailable = true;
            candidate = next;
            candidateCountPlay = true;
            candidatePlayCountCounted = false;
            startPosition = Duration.zero;
            loadBackendRetries = 0;
            playBackendRetries = 0;
            continue candidateLoop;
          } on SoLoudBackendNotInitedException {
            _initialized = false;
            if (loadBackendRetries++ >= 1) {
              onPlaybackError?.call(
                candidate,
                const SoLoudBackendNotInitedException(),
              );
              rethrow;
            }
            await initialize();
          }
        }
        if (generation != _playbackGeneration) {
          if (_initialized) await _engine.disposeSource(source);
          return;
        }
        _audioSource = source;
        try {
          if (!_initialized) await initialize();
          final handle = await _playSource(
            source,
            volume: _volume,
            paused: startPaused,
          );
          _handle = handle;
          _listenForCurrentSourceEnd(source, handle);
          _voiceFilterPlan = activeSpatialFilterPlan;
          if (_shouldLoopCurrentVoice) {
            _engine.setLooping(handle, true);
          }
          if (_position > Duration.zero) {
            _measurePlaybackTimingSync(
              'engine.seek(_startSong)',
              () => _engine.seek(handle, _position),
            );
          }
          if (!startPaused) {
            _setPlaying(true);
            _startListenClock();
            _startPlayCountClock();
            if (_eightDEnabled) _startSpatialRotation();
          }
          _publishPosition(force: true);
          if (recoveredFromUnavailable && _isLeastPlayedMode) {
            _refreshLeastPlayedNextCandidate();
          }
          onStateChanged?.call();
        } on SoLoudBackendNotInitedException catch (error) {
          _initialized = false;
          if (playBackendRetries++ >= 1) {
            onPlaybackError?.call(candidate, error);
            rethrow;
          }
          _handle = null;
          _audioSource = null;
          await initialize();
          continue;
        } catch (error) {
          await _stopCurrentSource(markPaused: false);
          _setPlaying(false);
          onPlaybackError?.call(candidate, error);
          await _setAudioSessionActive(false);
          rethrow;
        }
        return;
      }
    } finally {
      _songStartCount--;
      final requiresDeinit =
          _adapter == null || _adapter.capabilities.requiresIdleDeinit;
      if (requiresDeinit && !_startingSong && !_uiActive && !_playing) {
        unawaited(_releaseAudioResources());
      }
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

    if (await File(song.path).exists()) {
      onPlaybackError?.call(song, error);
      await _setAudioSessionActive(false);
      return null;
    }

    onPlaybackError?.call(song, error);
    await _repository.deleteSong(song);
    _catalog.removeWhere((item) => item.id == song.id);
    _cycleSongs.removeWhere((item) => item.id == song.id);
    _leastPlayedHistory.removeWhere((item) => item.id == song.id);
    _leastPlayedCandidateIndex = null;
    _leastPlayedNextCandidateId = null;
    final failedIndex = resolveQueueIndex(
      _queue,
      song.id,
      expectedIndex: _queueIndex,
    );
    final retainedBeforeFailed = failedIndex < 0
        ? 0
        : _queue.take(failedIndex).where((item) => item.id != song.id).length;
    _queue.removeWhere((item) => item.id == song.id);

    if (_isLeastPlayedMode) {
      final rules = LeastPlayedRules(
        _catalog,
        moods: _leastPlayedMoods,
        maxGap: _leastPlayedMaxGap,
      );
      final precedingId =
          retainedBeforeFailed > 0 && retainedBeforeFailed <= _queue.length
              ? _queue[retainedBeforeFailed - 1].id
              : null;
      final hasValidUpcoming = retainedBeforeFailed < _queue.length &&
          _isValidAutoLeastPlayedCandidate(
            _queue[retainedBeforeFailed],
            rules: rules,
            precedingId: precedingId,
          );
      if (hasValidUpcoming) {
        _queueIndex = retainedBeforeFailed;
        if (_queue.length > _queueIndex + 1) {
          _queue.removeRange(_queueIndex + 1, _queue.length);
        }
        _leastPlayedHistory
          ..clear()
          ..addAll(_queue.take(_queueIndex));
        onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
        onStateChanged?.call();
        return _queue[_queueIndex];
      }
      final rawHistory = _queue.take(retainedBeforeFailed).toList();
      final history = rawHistory.length > maxLeastPlayedHistory
          ? rawHistory.sublist(rawHistory.length - maxLeastPlayedHistory)
          : rawHistory;
      final excludingId = history.isNotEmpty
          ? history.last.id
          : (_previousTrackId != null && _previousTrackId != song.id
              ? _previousTrackId
              : song.id);
      final next = weightedLeastPlayedChoice(
        _catalog,
        _random,
        excludingId: excludingId,
        moods: _leastPlayedMoods,
        maxGap: _leastPlayedMaxGap,
        precomputedRules: rules,
      );
      if (next == null) {
        final soleSong = rules.soleImbalanceSong();
        if (soleSong != null && onLeastPlayedImbalance != null) {
          onLeastPlayedImbalance!.call(
            soleSong,
            Set.unmodifiable(_leastPlayedMoods),
            rules.blockedSongs.length,
            rules.threshold,
            autoAdvanceOnRescue: true,
          );
        } else {
          onNoLeastPlayedCandidate?.call();
        }
        if (history.isEmpty) {
          _queue = [];
          _queueIndex = -1;
          _currentSong = null;
          _position = Duration.zero;
          _duration = Duration.zero;
          _songController.add(null);
          onSongChanged?.call(null);
          onQueueChanged?.call(const [], -1);
        } else {
          _queue = history;
          _queueIndex = history.length - 1;
          _currentSong = history.last;
          _leastPlayedHistory
            ..clear()
            ..addAll(_queue.take(_queueIndex));
          _songController.add(_currentSong);
          onSongChanged?.call(_currentSong);
          onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
        }
        _syncNextTrackToAdapter(force: true);
        await _setAudioSessionActive(false);
        onStateChanged?.call();
        return null;
      }
      _queue = [...history, next];
      _queueIndex = history.length;
      _leastPlayedHistory
        ..clear()
        ..addAll(history);
      onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
      onStateChanged?.call();
      return _queue[_queueIndex];
    }

    if (_queue.isEmpty) {
      final fallback = switch (_shuffleMode) {
        ShuffleMode.off =>
          _catalog.where((item) => item.id != song.id).toList(),
        ShuffleMode.uniform => fisherYatesShuffle(
            (_cycleSongs.isEmpty ? _catalog : _cycleSongs)
                .where((item) => item.id != song.id)
                .toList(),
            _random,
          ),
        ShuffleMode.mood => fisherYatesShuffle(
            _moodSongs()..removeWhere((item) => item.id == song.id),
            _random,
          ),
        ShuffleMode.leastPlayed || ShuffleMode.leastPlayedMood => <Song>[],
      };
      if (fallback.isEmpty) {
        _queueIndex = -1;
        _currentSong = null;
        _position = Duration.zero;
        _duration = Duration.zero;
        _songController.add(null);
        onSongChanged?.call(null);
        onQueueChanged?.call(const [], -1);
        _syncNextTrackToAdapter(force: true);
        await _setAudioSessionActive(false);
        onStateChanged?.call();
        return null;
      }
      _queue = fallback;
      _queueIndex = 0;
    } else {
      _queueIndex = retainedBeforeFailed.clamp(0, _queue.length - 1).toInt();
    }
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    onStateChanged?.call();
    return _queue[_queueIndex];
  }

  Future<void> play() {
    if (!debugPlaybackTiming) return _runPlaybackOperation(_play);
    final stopwatch = Stopwatch()..start();
    return _runPlaybackOperation(() async {
      _pendingPlayTiming = stopwatch;
      try {
        await _play();
      } finally {
        if (identical(_pendingPlayTiming, stopwatch)) {
          _pendingPlayTiming = null;
          if (stopwatch.isRunning) stopwatch.stop();
        }
      }
    });
  }

  Future<void> _play() async {
    if (_taskRemoved) return;
    _cancelAudioDeinitTimer();
    final adapter = _adapter;
    if (adapter != null) {
      await _waitForAudioDeinit();
      if (_initialized && adapter.hasActiveTrack) {
        _position = _boundedPosition(adapter.currentPosition);
        await _setAudioSessionActive(true, force: !_playing);
        final resumeGeneration = ++_playbackGeneration;
        await adapter.resume(looping: _shouldLoopCurrentVoice);
        if (resumeGeneration != _playbackGeneration) return;
        if (_lastErrorGeneration == resumeGeneration &&
            _lastErrorSongId == _currentSong?.id) {
          _setPlaying(false);
          return;
        }
        if (adapter.hasActiveTrack) {
          _syncRealDuration(adapter.activeTrackDuration);
          _position = _boundedPosition(adapter.currentPosition);
          _setPlaying(true);
          _startListenClock();
          _startPlayCountClock();
          if (_eightDEnabled &&
              !adapter.capabilities.handlesSpatialRotationNatively) {
            _startSpatialRotation();
          }
          _syncOffloadPolicyToAdapter();
          onPositionDiscontinuity?.call();
          return;
        }
      }
      final song = _currentSong;
      if (song != null) {
        final resumeWatch = Stopwatch()..start();
        await _setAudioSessionActive(true, force: !_playing);
        await initialize();
        final restoredPosition = _position;
        final restoredFromState = _restoredFromState;
        final playCountCounted = _playCountCounted;
        final suppressPlayCount = _resumeWithoutPlayCount || playCountCounted;
        final initialAccumulatedPlayTime = restoredFromState &&
                !playCountCounted &&
                _playCountAccumulated == Duration.zero &&
                restoredPosition < const Duration(seconds: 3)
            ? restoredPosition
            : _playCountAccumulated;
        _restoredFromState = false;
        _resumeWithoutPlayCount = false;
        await _startSong(
          song,
          initialPosition: restoredPosition,
          countPlay: !suppressPlayCount,
          playCountCounted: playCountCounted,
          initialAccumulatedPlayTime: initialAccumulatedPlayTime,
        );
        _logAudioResumeDuration(resumeWatch);
      }
      return;
    }
    final activeHandle = _handle;
    if (_initialized &&
        _audioDeinitCompleter == null &&
        _modeTransitionFuture == null &&
        activeHandle != null &&
        _engine.getIsValidVoiceHandle(activeHandle)) {
      _engine.setLooping(activeHandle, _shouldLoopCurrentVoice);
      _engine.setPause(activeHandle, false);
      _setPlaying(true);
      if (_eightDEnabled) _startSpatialRotation();
      await _setAudioSessionActive(true);
      return;
    }
    await _waitForModeTransition();
    await _waitForAudioDeinit();
    final handle = _handle;
    if (!_initialized ||
        handle == null ||
        !_engine.getIsValidVoiceHandle(handle)) {
      final source = _audioSource;
      if (source == null) {
        final song = _currentSong;
        if (song != null) {
          final resumeWatch = Stopwatch()..start();
          await _setAudioSessionActive(true);
          await initialize();
          final restoredPosition = _position;
          final restoredFromState = _restoredFromState;
          final playCountCounted = _playCountCounted;
          final suppressPlayCount = _resumeWithoutPlayCount || playCountCounted;
          final initialAccumulatedPlayTime = restoredFromState &&
                  !playCountCounted &&
                  _playCountAccumulated == Duration.zero &&
                  restoredPosition < const Duration(seconds: 3)
              ? restoredPosition
              : _playCountAccumulated;
          _restoredFromState = false;
          _resumeWithoutPlayCount = false;
          await _startSong(
            song,
            initialPosition: restoredPosition,
            countPlay: !suppressPlayCount,
            playCountCounted: playCountCounted,
            initialAccumulatedPlayTime: initialAccumulatedPlayTime,
          );
          _logAudioResumeDuration(resumeWatch);
        }
        return;
      }
      await _setAudioSessionActive(true);
      await initialize();
      _playSessionId++;
      _position = Duration.zero;
      _completing = false;
      _playCountEligible = true;
      _playCountCounted = false;
      _playCountAccumulated = Duration.zero;
      _resetPlayCountClock();
      _publishPosition(force: true);
      _handle = await _playSource(source, volume: _volume);
      _listenForCurrentSourceEnd(source, _handle!);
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
    _startListenClock();
    _startPlayCountClock();
    if (_eightDEnabled) {
      _startSpatialRotation();
    }
  }

  Future<void> pause() => _runPlaybackOperation(_pause);

  /// Pauses playback during a transient audio focus loss (e.g. notification or
  /// brief voice prompt) WITHOUT releasing the audio session or abandoning
  /// Android audio focus, so Android delivers `AUDIOFOCUS_GAIN` when done.
  Future<void> pauseForTransientInterruption() =>
      _runPlaybackOperation(_pauseForTransientInterruption);

  /// Pauses playback on permanent audio focus loss or becoming noisy. On Media3
  /// keeps decks warm while marking audio focus inactive so the next `play()`
  /// cleanly re-acquires focus; on legacy SoLoud releases audio resources.
  Future<void> pauseForFocusLoss() => _runPlaybackOperation(_pauseForFocusLoss);

  Future<void> _pauseForTransientInterruption() async {
    _playbackGeneration++;
    final adapter = _adapter;
    if (adapter != null) {
      if (adapter.hasActiveTrack) {
        await adapter.pause();
        _position = adapter.currentPosition;
        _setPlaying(false);
        _publishPosition(force: true);
      } else if (_playing) {
        _setPlaying(false);
      }
      await _cancelCrossfade();
      _flushListenTime();
      _spatialTimer?.cancel();
      _syncOffloadPolicyToAdapter();
      return;
    }
    final handle = _handle;
    if (handle != null && _engine.getIsValidVoiceHandle(handle)) {
      _engine.setPause(handle, true);
      _position = _engine.getPosition(handle);
      _setPlaying(false);
      _publishPosition(force: true);
    } else if (_playing) {
      _setPlaying(false);
    }
    await _cancelCrossfade();
    _flushListenTime();
    _spatialTimer?.cancel();
  }

  Future<void> _pauseForFocusLoss() async {
    await _pause();
    final adapter = _adapter;
    if (adapter != null && !adapter.capabilities.requiresIdleDeinit) {
      await _setAudioSessionActive(false, force: true);
      return;
    }
    await _releaseAudioResources(forceSessionDeactivation: true);
  }

  Future<void> _pause() async {
    _playbackGeneration++;
    final adapter = _adapter;
    if (adapter != null) {
      if (adapter.hasActiveTrack) {
        await adapter.pause();
        _position = adapter.currentPosition;
        _setPlaying(false);
        _publishPosition(force: true);
      } else if (_playing) {
        _setPlaying(false);
      }
      await _cancelCrossfade();
      _flushListenTime();
      _spatialTimer?.cancel();
      _syncOffloadPolicyToAdapter();
      if (adapter.capabilities.requiresIdleDeinit) {
        if (_uiActive && !_playing) _scheduleAudioDeinit();
        if (!_uiActive) {
          await _releaseAudioResources(forceSessionDeactivation: true);
        }
      }
      return;
    }
    final handle = _handle;
    if (handle != null && _engine.getIsValidVoiceHandle(handle)) {
      _engine.setPause(handle, true);
      _position = _engine.getPosition(handle);
      _setPlaying(false);
      _publishPosition(force: true);
    }
    await _waitForModeTransition();
    await _cancelCrossfade();
    if (_modeTransitionPending) {
      _modeTransitionPending = false;
      await _requestSpatialModeTransition();
    }
    _flushListenTime();
    _spatialTimer?.cancel();
    if (_uiActive && !_playing) _scheduleAudioDeinit();
    if (!_uiActive) {
      await _releaseAudioResources(forceSessionDeactivation: true);
    }
  }

  Future<void> pauseAndReleaseAudio() =>
      _runPlaybackOperation(_pauseAndReleaseAudio);

  Future<void> _pauseAndReleaseAudio() async {
    await _pause();
    await _releaseAudioResources();
  }

  Future<void> stop() => _runPlaybackOperation(_stop);

  Future<void> _stop() async {
    _playbackGeneration++;
    await _waitForModeTransition();
    _flushListenTime();
    _playCountEligible = false;
    await _stopCurrentSource();
    _position = Duration.zero;
    _publishPosition(force: true);
    final adapter = _adapter;
    if (adapter != null) {
      await _setAudioSessionActive(false);
      _syncOffloadPolicyToAdapter();
      if (adapter.capabilities.requiresIdleDeinit) {
        if (_uiActive) {
          _scheduleAudioDeinit();
        } else {
          await _releaseAudioResources();
        }
      }
      return;
    }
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
      if (_adapter != null) {
        if (_adapter.hasActiveTrack) {
          await _adapter.pause();
        }
      } else if (handle != null && _engine.getIsValidVoiceHandle(handle)) {
        _engine.setPause(handle, true);
      }
      _setPlaying(false);
      final shouldSuppressResumeCount =
          _playCountCounted || !_playCountEligible;
      _playCountEligible = false;
      _resumeWithoutPlayCount =
          _currentSong != null && shouldSuppressResumeCount;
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

  Future<void> seek(Duration position) =>
      _runPlaybackOperation(() => _seek(position));

  Future<void> _seek(Duration position) async {
    final bounded = _boundedPosition(position);
    _cancelAudioDeinitTimer();
    final adapter = _adapter;
    if (adapter != null) {
      await _cancelCrossfade();
      await _waitForAudioDeinit();
      if (!_initialized || !adapter.hasActiveTrack) {
        final song = _currentSong;
        if (song == null) return;
        final restoredFromState = _restoredFromState;
        final playCountCounted = _playCountCounted;
        final suppressPlayCount = _resumeWithoutPlayCount || playCountCounted;
        final initialAccumulatedPlayTime = restoredFromState &&
                !playCountCounted &&
                _playCountAccumulated == Duration.zero &&
                _position < const Duration(seconds: 3)
            ? _position
            : _playCountAccumulated;
        _restoredFromState = false;
        _resumeWithoutPlayCount = false;
        await initialize();
        await _startSong(
          song,
          initialPosition: bounded,
          startPaused: !_playing,
          countPlay: !suppressPlayCount &&
              (_duration <= Duration.zero || bounded < _duration),
          playCountCounted: playCountCounted,
          initialAccumulatedPlayTime: initialAccumulatedPlayTime,
        );
        _listenAccumulator.resetPosition(bounded);
        onPositionDiscontinuity?.call();
        return;
      }
      _accumulateListenElapsed();
      _accumulatePlayCountFromClock();
      _position = bounded;
      await adapter.seek(bounded);
      await _syncSegmentSettingsForPosition(
        bounded,
        force: !_segmentAutomationPaused,
      );
      if (bounded >= _duration && _duration > Duration.zero) {
        _playCountEligible = false;
      }
      _listenAccumulator.resetPosition(bounded);
      _resetListenClockCheckpoint();
      if (_playing && !_uiActive) _syncPositionTimer();
      _publishPosition(force: true);
      onPositionDiscontinuity?.call();
      onStateChanged?.call();
      return;
    }
    final fastHandle = _handle;
    if (_initialized &&
        _audioDeinitCompleter == null &&
        fastHandle != null &&
        _engine.getIsValidVoiceHandle(fastHandle) &&
        !_crossfading &&
        _modeTransitionFuture == null) {
      _accumulateListenElapsed();
      _accumulatePlayCountFromClock();
      _position = bounded;
      unawaited(
        _syncSegmentSettingsForPosition(
          bounded,
          force: !_segmentAutomationPaused,
        ),
      );
      if (bounded >= _duration && _duration > Duration.zero) {
        _playCountEligible = false;
      }
      _listenAccumulator.resetPosition(bounded);
      _measurePlaybackTimingSync(
        'engine.seek(seek)',
        () => _engine.seek(fastHandle, bounded),
      );
      _resetListenClockCheckpoint();
      _publishPosition(force: true);
      onPositionDiscontinuity?.call();
      onStateChanged?.call();
      return;
    }
    await _waitForModeTransition();
    await _cancelCrossfade();
    if (_modeTransitionPending) {
      _modeTransitionPending = false;
      await _requestSpatialModeTransition();
    }
    _flushListenTime();
    await _waitForAudioDeinit();
    final handle = _handle;
    if (!_initialized ||
        handle == null ||
        !_engine.getIsValidVoiceHandle(handle)) {
      final song = _currentSong;
      if (song == null) return;
      final restoredFromState = _restoredFromState;
      final playCountCounted = _playCountCounted;
      final suppressPlayCount = _resumeWithoutPlayCount || playCountCounted;
      final initialAccumulatedPlayTime = restoredFromState &&
              !playCountCounted &&
              _playCountAccumulated == Duration.zero &&
              _position < const Duration(seconds: 3)
          ? _position
          : _playCountAccumulated;
      _restoredFromState = false;
      _resumeWithoutPlayCount = false;
      await initialize();
      await _startSong(
        song,
        initialPosition: bounded,
        startPaused: !_playing,
        countPlay: !suppressPlayCount &&
            (_duration <= Duration.zero || bounded < _duration),
        playCountCounted: playCountCounted,
        initialAccumulatedPlayTime: initialAccumulatedPlayTime,
      );
      _listenAccumulator.resetPosition(bounded);
      onPositionDiscontinuity?.call();
      return;
    }
    _measurePlaybackTimingSync(
      'engine.seek(seek)',
      () => _engine.seek(handle, bounded),
    );
    _position = bounded;
    await _syncSegmentSettingsForPosition(
      bounded,
      force: !_segmentAutomationPaused,
    );
    if (bounded >= _duration && _duration > Duration.zero) {
      _playCountEligible = false;
    }
    _listenAccumulator.resetPosition(bounded);
    _resetListenClockCheckpoint();
    _publishPosition(force: true);
    onPositionDiscontinuity?.call();
    onStateChanged?.call();
  }

  Future<void> next() => _runPlaybackOperation(_next);

  Future<void> _next() async {
    _cancelOnceRepeat();
    await _cancelCrossfade();
    if (_queue.isEmpty) return;
    if (_isLeastPlayedMode) _refreshLeastPlayedNextCandidate();
    if (_queueIndex + 1 < _queue.length) {
      _queueIndex++;
      if (_leastPlayedCandidateIndex != null &&
          _queueIndex >= _leastPlayedCandidateIndex!) {
        _leastPlayedCandidateIndex = null;
        _leastPlayedNextCandidateId = null;
      }
      _trimLeastPlayedHistory();
      onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
      await _startSong(_queue[_queueIndex]);
      _refreshLeastPlayedNextCandidate();
      return;
    }
    switch (_shuffleMode) {
      case ShuffleMode.off:
        return;
      case ShuffleMode.uniform:
        await _startNextShuffleCycle();
        return;
      case ShuffleMode.mood:
        final current = _currentSong;
        final remaining = _moodSongs()
          ..removeWhere((song) => song.id == current?.id);
        final shuffled = shuffleAvoidingFirst(
          remaining,
          _random,
          avoidFirstIds: {if (_previousTrackId != null) _previousTrackId!},
        );
        if (shuffled.isNotEmpty) {
          await _setQueue(
            [
              ...shuffled,
              if (current != null && _songMatchesSelectedMoods(current))
                current,
            ],
            0,
          );
        } else if (current != null && _songMatchesSelectedMoods(current)) {
          await _setQueue([current], 0);
        } else {
          await _pause();
        }
        return;
      case ShuffleMode.leastPlayed:
      case ShuffleMode.leastPlayedMood:
        final current = _currentSong;
        final next = weightedLeastPlayedChoice(
          _catalog,
          _random,
          excludingId: current?.id,
          moods: _leastPlayedMoods,
          maxGap: _leastPlayedMaxGap,
        );
        if (next == null) {
          await _pauseForNoLeastPlayedCandidate();
          return;
        }
        final rawHistory =
            _queue.take(_queueIndex < 0 ? 0 : _queueIndex + 1).toList();
        final history = rawHistory.length > maxLeastPlayedHistory
            ? rawHistory.sublist(rawHistory.length - maxLeastPlayedHistory)
            : rawHistory;
        _leastPlayedHistory
          ..clear()
          ..addAll(history);
        await _setQueue([...history, next], history.length);
        return;
    }
  }

  Future<void> previous() => _runPlaybackOperation(_previous);

  Future<void> _previous() async {
    _cancelOnceRepeat();
    await _cancelCrossfade();
    if (_position > const Duration(seconds: 3)) {
      await _seek(Duration.zero);
    } else if (_queueIndex > 0) {
      _queueIndex--;
      onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
      await _startSong(_queue[_queueIndex]);
    } else if (_currentSong != null) {
      await _seek(Duration.zero);
    }
  }

  Future<void> skipToQueueItem(int index) =>
      _runPlaybackOperation(() => _skipToQueueItem(index));

  Future<void> _skipToQueueItem(int index) async {
    await _cancelCrossfade();
    if (index < 0 || index >= _queue.length) return;
    if (_queue[index].id != _currentSong?.id) _cancelOnceRepeat();
    _queueIndex = index;
    if (_leastPlayedCandidateIndex != null &&
        _queueIndex >= _leastPlayedCandidateIndex!) {
      _leastPlayedCandidateIndex = null;
      _leastPlayedNextCandidateId = null;
    }
    _trimLeastPlayedHistory();
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    await _startSong(_queue[_queueIndex]);
    if (_isLeastPlayedMode) _refreshLeastPlayedNextCandidate();
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    if (newIndex < 0 || newIndex >= _queue.length) return;
    if (oldIndex == newIndex) return;
    await _cancelCrossfade();
    var currentIndex = _queueIndex;
    var candidateIndex = _leastPlayedCandidateIndex;
    final moved = _queue.removeAt(oldIndex);
    _queue.insert(newIndex, moved);
    if (currentIndex == oldIndex) {
      currentIndex = newIndex;
    } else {
      if (oldIndex < currentIndex) currentIndex--;
      if (newIndex <= currentIndex) currentIndex++;
    }
    if (candidateIndex != null) {
      if (candidateIndex == oldIndex) {
        candidateIndex = newIndex;
      } else {
        if (oldIndex < candidateIndex) candidateIndex--;
        if (newIndex <= candidateIndex) candidateIndex++;
      }
      if (candidateIndex <= currentIndex) {
        candidateIndex = null;
        _leastPlayedNextCandidateId = null;
      }
    }
    _queueIndex = currentIndex;
    _leastPlayedCandidateIndex = candidateIndex;
    if (_isLeastPlayedMode) {
      _leastPlayedHistory
        ..clear()
        ..addAll(_queue.take(_queueIndex < 0 ? 0 : _queueIndex));
    }
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    _syncNextTrackToAdapter(force: true);
    onStateChanged?.call();
  }

  Future<void> removeFromQueue(int index) =>
      _runPlaybackOperation(() => _removeFromQueue(index));

  Future<void> _removeFromQueue(int index) async {
    if (index < 0 || index >= _queue.length) return;
    await _cancelCrossfade();
    final removed = _queue[index];
    final removedCurrent = index == _queueIndex;
    final candidateIndex = _leastPlayedCandidateIndex;
    final removedAutoCandidate = _isLeastPlayedMode &&
        candidateIndex != null &&
        index == candidateIndex &&
        removed.id == _leastPlayedNextCandidateId;
    _queue.removeAt(index);
    if (removedAutoCandidate) {
      _leastPlayedCandidateIndex = null;
      _leastPlayedNextCandidateId = null;
    } else if (candidateIndex != null && index < candidateIndex) {
      _leastPlayedCandidateIndex = candidateIndex - 1;
    }
    if (_queue.isEmpty) {
      _queueIndex = -1;
      _leastPlayedCandidateIndex = null;
      _leastPlayedNextCandidateId = null;
      _leastPlayedHistory.clear();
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
      if (_leastPlayedCandidateIndex != null &&
          _queueIndex >= _leastPlayedCandidateIndex!) {
        _leastPlayedCandidateIndex = null;
        _leastPlayedNextCandidateId = null;
      }
      if (_isLeastPlayedMode) {
        _leastPlayedHistory
          ..clear()
          ..addAll(_queue.take(_queueIndex));
      }
      onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
      await _startSong(_queue[_queueIndex]);
      if (_isLeastPlayedMode) _refreshLeastPlayedNextCandidate();
      return;
    }
    if (index < _queueIndex) {
      _queueIndex--;
      if (_isLeastPlayedMode) {
        _leastPlayedHistory
          ..clear()
          ..addAll(_queue.take(_queueIndex));
      }
    }
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    _syncNextTrackToAdapter(force: true);
    if (removedAutoCandidate) {
      _refreshLeastPlayedNextCandidate();
    } else {
      onStateChanged?.call();
    }
  }

  Future<void> playNext(Song song) =>
      _runPlaybackOperation(() => _playNext(song));

  Future<void> _playNext(Song song) async {
    await _cancelCrossfade();
    if (_queue.isEmpty || _queueIndex < 0) {
      await _setQueue([song], 0);
      return;
    }
    for (var index = _queue.length - 1; index > _queueIndex; index--) {
      if (_queue[index].id == song.id) {
        final candidateIndex = _leastPlayedCandidateIndex;
        final wasAutoCandidate = _isLeastPlayedMode &&
            candidateIndex != null &&
            index == candidateIndex &&
            _queue[index].id == _leastPlayedNextCandidateId;
        _queue.removeAt(index);
        if (wasAutoCandidate) {
          _leastPlayedCandidateIndex = null;
          _leastPlayedNextCandidateId = null;
        } else if (candidateIndex != null && index < candidateIndex) {
          _leastPlayedCandidateIndex = candidateIndex - 1;
        }
      }
    }
    final insertionIndex = _queueIndex + 1;
    _queue.insert(insertionIndex, song);
    if (_leastPlayedCandidateIndex != null &&
        _leastPlayedCandidateIndex! >= insertionIndex) {
      _leastPlayedCandidateIndex = _leastPlayedCandidateIndex! + 1;
    }
    onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
    _syncNextTrackToAdapter(force: true);
    onStateChanged?.call();
  }

  Future<void> playQueue() => _runPlaybackOperation(_playQueue);

  Future<void> _playQueue() async {
    if (_queue.isEmpty) return;
    if (_queueIndex < 0 || _queueIndex >= _queue.length) _queueIndex = 0;
    if (_queue[_queueIndex].id != _currentSong?.id) _cancelOnceRepeat();
    await _startSong(_queue[_queueIndex]);
  }

  Future<void> _startNextShuffleCycle() async {
    final previous = _currentSong;
    final source = _cycleSongs.isEmpty ? _catalog : _cycleSongs;
    final remaining = source.where((song) => song.id != previous?.id).toList();
    final nextCycle = shuffleAvoidingFirst(
      remaining,
      _random,
      avoidFirstIds: {if (_previousTrackId != null) _previousTrackId!},
    );
    if (previous != null) nextCycle.add(previous);
    if (nextCycle.isNotEmpty) await _setQueue(nextCycle, 0);
  }

  Future<void> _handleTrackCompleted() =>
      _runPlaybackOperation(_handleTrackCompletedInternal);

  Future<void> _handleTrackCompletedInternal() async {
    if (_completing) return;
    _completing = true;
    try {
      final completed = _currentSong;
      final decision = decideAfterCompletion(
        _repeatMode,
        sleepAtTrackEnd: _sleepAtTrackEnd,
        onceReplayAlreadyStarted: _repeatOnceReplayPending,
      );
      if (decision == RepeatDecision.pause) {
        if (_repeatMode == RepeatMode.once) setRepeatMode(RepeatMode.off);
        final adapter = _adapter;
        if (adapter != null) {
          if (adapter.hasActiveTrack) {
            unawaited(adapter.setLooping(false));
            _position = _duration;
          }
        } else {
          final handle = _handle;
          if (handle != null && _engine.getIsValidVoiceHandle(handle)) {
            _engine.setLooping(handle, false);
            _position = _duration;
          }
        }
        await _pause();
        return;
      }
      if (decision == RepeatDecision.replayAndKeep) {
        if (completed != null) await _startSong(completed);
        return;
      }
      if (decision == RepeatDecision.replayAndResetToOff) {
        _repeatOnceReplayPending = true;
        if (completed != null) await _startSong(completed);
        return;
      }
      if (_repeatMode == RepeatMode.once && _repeatOnceReplayPending) {
        setRepeatMode(RepeatMode.off);
      }
      if (_isLeastPlayedMode) _refreshLeastPlayedNextCandidate();
      if (_queueIndex + 1 < _queue.length) {
        _queueIndex++;
        if (_leastPlayedCandidateIndex != null &&
            _queueIndex >= _leastPlayedCandidateIndex!) {
          _leastPlayedCandidateIndex = null;
          _leastPlayedNextCandidateId = null;
        }
        _trimLeastPlayedHistory();
        onQueueChanged?.call(List.unmodifiable(_queue), _queueIndex);
        await _startSong(_queue[_queueIndex]);
        _refreshLeastPlayedNextCandidate();
      } else {
        switch (_shuffleMode) {
          case ShuffleMode.off:
            await _pause();
            break;
          case ShuffleMode.uniform:
            await _startNextShuffleCycle();
            break;
          case ShuffleMode.mood:
            final previous = _currentSong;
            final remaining = _moodSongs()
              ..removeWhere((song) => song.id == previous?.id);
            final nextCycle = shuffleAvoidingFirst(
              remaining,
              _random,
              avoidFirstIds: {if (_previousTrackId != null) _previousTrackId!},
            );
            if (previous != null && _songMatchesSelectedMoods(previous)) {
              nextCycle.add(previous);
            }
            if (nextCycle.isNotEmpty) {
              await _setQueue(nextCycle, 0);
            } else {
              await _pause();
            }
            break;
          case ShuffleMode.leastPlayed:
          case ShuffleMode.leastPlayedMood:
            final nextSong = weightedLeastPlayedChoice(
              _catalog,
              _random,
              excludingId: completed?.id,
              moods: _leastPlayedMoods,
              maxGap: _leastPlayedMaxGap,
            );
            if (nextSong == null) {
              await _pauseForNoLeastPlayedCandidate();
            } else {
              final rawHistory = _queue.take(_queueIndex + 1).toList();
              final history = rawHistory.length > maxLeastPlayedHistory
                  ? rawHistory
                      .sublist(rawHistory.length - maxLeastPlayedHistory)
                  : rawHistory;
              _leastPlayedHistory
                ..clear()
                ..addAll(history);
              await _setQueue([...history, nextSong], history.length);
            }
            break;
        }
      }
    } finally {
      _completing = false;
    }
  }

  void _updatePosition() {
    final adapter = _adapter;
    if (adapter != null) {
      if (!_initialized || !adapter.hasActiveTrack) return;
      if (_crossfading) {
        if (_playing) {
          _accumulatePlayCountFromClock();
          _accumulateListenElapsed();
        }
        return;
      }
      _position = _boundedPosition(adapter.currentPosition);
      if (!_segmentAutomationPaused &&
          (_activeSegmentIndex != null ||
              (_currentSong?.spatialPreset?.segments.isNotEmpty ?? false))) {
        unawaited(_syncSegmentSettingsForPosition(_position));
      }
      if (_playing) _accumulatePlayCountFromClock();
      final nativeCrossfade = _effectiveNativeCrossfadeDuration();
      if (adapter.capabilities.supportsNativeCrossfade &&
          nativeCrossfade > Duration.zero &&
          _repeatMode == RepeatMode.off &&
          !_sleepAtTrackEnd &&
          _queueIndex + 1 < _queue.length &&
          _crossfadeAttemptedSongId != _currentSong?.id &&
          _duration - _position <= nativeCrossfade * playbackSpeed &&
          _duration > _position) {
        unawaited(_startCrossfade(_queue[_queueIndex + 1]));
      }
      if (_playing) _accumulateListenElapsed();
      if (!adapter.capabilities.pushesTrackCompletionEvents &&
          _duration > Duration.zero &&
          _position >= _duration &&
          !_completing) {
        _recordShortTrackPlayCount();
        unawaited(_handleTrackCompleted());
        return;
      }
      if (!_uiActive && _playing) _syncPositionTimer();
      _publishPosition();
      return;
    }
    final handle = _handle;
    if (!_initialized || handle == null) {
      return;
    }
    if (_crossfading) {
      final nextHandle = _crossfadeHandle;
      final nextSource = _crossfadeSource;
      final nextSong = _crossfadeNextSong;
      final previousSong = _currentSong;
      if (_engine.getIsValidVoiceHandle(handle)) {
        if (_playing) {
          _accumulatePlayCountFromClock();
          _accumulateListenElapsed();
        }
        return;
      }
      _accumulatePlayCountFromClock();
      _recordShortTrackPlayCount();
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
        _accumulatePlayCountFromClock();
        _position = _duration;
        _recordShortTrackPlayCount();
        _publishPosition();
        unawaited(_handleTrackCompleted());
      }
      return;
    }
    final previousPosition = _position;
    _position = _engine.getPosition(handle);
    if (!_segmentAutomationPaused &&
        (_activeSegmentIndex != null ||
            (_currentSong?.spatialPreset?.segments.isNotEmpty ?? false))) {
      unawaited(_syncSegmentSettingsForPosition(_position));
    }
    final crossedLoopBoundary = _repeatMode != RepeatMode.off &&
        _engine.getLooping(handle) &&
        previousPosition.inMicroseconds > _duration.inMicroseconds ~/ 2 &&
        _position.inMicroseconds < _duration.inMicroseconds ~/ 2;
    if (crossedLoopBoundary) {
      _accumulatePlayCountFromClock();
      _listenAccumulator.resetPosition(_position);
      _recordLoopCompletion(_currentSong);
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
      _playSessionId++;
      _playCountEligible = true;
      _playCountCounted = false;
      _playCountAccumulated = Duration.zero;
      _resetPlayCountClock();
      if (_playing) _startPlayCountClock();
      _publishPosition(force: true);
      onPositionDiscontinuity?.call();
    } else if (_playing) {
      _accumulatePlayCountFromClock();
    }
    if (_crossfadeDuration > Duration.zero &&
        _repeatMode == RepeatMode.off &&
        !_sleepAtTrackEnd &&
        _queueIndex + 1 < _queue.length &&
        _crossfadeAttemptedSongId != _currentSong?.id &&
        _duration - _position <= _crossfadeDuration * playbackSpeed &&
        _duration > _position) {
      unawaited(_startCrossfade(_queue[_queueIndex + 1]));
    }
    if (_playing) _accumulateListenElapsed();
    if (_duration > Duration.zero && _position >= _duration && !_completing) {
      _recordShortTrackPlayCount();
      unawaited(_handleTrackCompleted());
      return;
    }
    if (!_uiActive && _playing) _syncPositionTimer();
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
      if (song != null) unawaited(_recordPlayCount(song, _playSessionId));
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
    if (song != null) unawaited(_recordPlayCount(song, _playSessionId));
  }

  void _publishPosition({bool force = false}) {
    if (_uiActive || force) _positionController.add(_position);
    onPositionChanged?.call(_position, _duration);
  }

  void setUiActive(bool active) {
    if (_uiActive == active) return;
    _uiActive = active;
    final adapter = _adapter;
    if (adapter != null) {
      unawaited(adapter.setUiActive(active));
      _syncOffloadPolicyToAdapter();
    }
    if (active) {
      if (adapter != null && _initialized && adapter.hasActiveTrack) {
        unawaited(_refreshPositionFromAdapter());
      }
      _publishPosition(force: true);
      _syncPositionTimer();
      if (_playing &&
          _eightDEnabled &&
          !_liveSpaceEnabled &&
          !(adapter?.capabilities.handlesSpatialRotationNatively ?? false)) {
        _startSpatialRotation();
      }
    } else if (!_playing) {
      _captureCurrentPosition();
      _flushListenTime();
      _cancelAudioDeinitTimer();
      final shouldRelease =
          adapter == null || adapter.capabilities.requiresIdleDeinit;
      if (shouldRelease && !_startingSong) unawaited(_releaseAudioResources());
    } else {
      _syncPositionTimer();
      if (_eightDEnabled &&
          !_liveSpaceEnabled &&
          !(adapter?.capabilities.handlesSpatialRotationNatively ?? false)) {
        _startSpatialRotation();
      }
    }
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

  void _flushListenTime({bool clearPendingRemainder = false}) {
    final song = _currentSong;
    final adapter = _adapter;
    if (adapter != null) {
      if (_playing && adapter.hasActiveTrack) {
        _position = _boundedPosition(adapter.currentPosition);
      }
    } else {
      final handle = _handle;
      if (_playing && handle != null && _engine.getIsValidVoiceHandle(handle)) {
        _position = _engine.getPosition(handle);
      }
    }
    _accumulatePlayCountFromClock();
    _accumulateListenElapsed();
    _recordListenTime(_listenAccumulator.flushWholeSeconds(), song);
    if (clearPendingRemainder) {
      _listenAccumulator.flush();
    }
    _listenAccumulator.resetPosition(_position);
  }

  void flushListenTime() => _flushListenTime();

  void _startPlayCountClock() {
    if (_playCountStopwatch.isRunning) return;
    _playCountClockCheckpoint = _playCountStopwatch.elapsed;
    _playCountStopwatch.start();
  }

  void _stopPlayCountClock() {
    if (!_playCountStopwatch.isRunning) return;
    _accumulatePlayCountFromClock();
    _playCountStopwatch.stop();
    _playCountClockCheckpoint = _playCountStopwatch.elapsed;
  }

  void _resetPlayCountClock() {
    _playCountStopwatch
      ..stop()
      ..reset();
    _playCountClockCheckpoint = Duration.zero;
  }

  void _accumulatePlayCountFromClock() {
    if (!_playCountStopwatch.isRunning) return;
    final elapsed = _playCountStopwatch.elapsed - _playCountClockCheckpoint;
    _playCountClockCheckpoint = _playCountStopwatch.elapsed;
    _accumulatePlayCount(elapsed);
  }

  void _startListenClock() {
    if (_listenStopwatch.isRunning) return;
    _listenElapsedCheckpoint = _listenStopwatch.elapsed;
    _listenStopwatch.start();
  }

  void _stopListenClock() {
    if (!_listenStopwatch.isRunning) return;
    _accumulateListenElapsed();
    _listenStopwatch.stop();
    _listenElapsedCheckpoint = _listenStopwatch.elapsed;
  }

  void _resetListenClock() {
    _listenStopwatch
      ..stop()
      ..reset();
    _listenElapsedCheckpoint = Duration.zero;
  }

  void _resetListenClockCheckpoint() {
    _listenElapsedCheckpoint = _listenStopwatch.elapsed;
  }

  void _accumulateListenElapsed() {
    if (!_listenStopwatch.isRunning) return;
    final elapsed = _listenStopwatch.elapsed - _listenElapsedCheckpoint;
    _listenElapsedCheckpoint = _listenStopwatch.elapsed;
    _recordListenTime(_listenAccumulator.addElapsed(elapsed), _currentSong);
  }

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
    final previous = _activePlaybackOperation;
    final result = previous == null
        ? Future<void>.sync(operation)
        : previous.then((_) => operation());
    late final Future<void> tracked;
    tracked = result.then<void>(
      (_) {
        if (identical(_activePlaybackOperation, tracked)) {
          _activePlaybackOperation = null;
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (identical(_activePlaybackOperation, tracked)) {
          _activePlaybackOperation = null;
        }
        developer.log(
          'Playback operation failed.',
          name: 'NamsApp.PlayerManager',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );
    _activePlaybackOperation = tracked;
    return result;
  }

  void _captureCurrentPosition() {
    final adapter = _adapter;
    if (adapter != null) {
      if (!adapter.hasActiveTrack) return;
      _position = _boundedPosition(adapter.currentPosition);
      _publishPosition(force: true);
      return;
    }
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
    final adapter = _adapter;
    if (adapter != null) {
      await adapter.setVolume(_volume);
      return;
    }
    for (final voice in [
      (_handle, _audioSource),
      (_crossfadeHandle, _crossfadeSource),
    ]) {
      final handle = voice.$1;
      if (!_initialized ||
          handle == null ||
          !_engine.getIsValidVoiceHandle(handle)) {
        continue;
      }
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
    if (_currentSong != null && (_eightDEnabled || _liveSpaceEnabled)) {
      _spatialEffectsUsedForCurrentSong = true;
    }
    final adapter = _adapter;
    if (adapter != null) {
      if (_playing) {
        onPositionDiscontinuity?.call();
      }
      onStateChanged?.call();
      if (adapter.capabilities.handlesSpatialRotationNatively ||
          !eightDEnabled ||
          !_playing) {
        _spatialTimer?.cancel();
      } else if (eightDEnabled && _playing) {
        _startSpatialRotation();
      }
      if (!_deferSpatialVoiceTransition) {
        await adapter.applySpatialConfig(
          _buildSpatialConfigForSong(_currentSong, forCurrentSong: true),
          isPlaying: _playing,
        );
        _syncOffloadPolicyToAdapter();
      }
      return;
    }
    _syncSpatialEngineState();
    final targetPlan = activeSpatialFilterPlan;
    final transitionRunning = _modeTransitionFuture != null;
    final hasActiveVoice = _initialized &&
        _handle != null &&
        _engine.getIsValidVoiceHandle(_handle!) &&
        _audioSource != null;
    var transitionRequired = transitionRunning;
    if (hasActiveVoice) {
      if (_syncVoiceFilterPlanInPlace(
        _handle,
        _audioSource,
        targetPlan,
      )) {
        transitionRequired = true;
      }
      if (!transitionRequired) {
        _applySpatialVoiceImmediately(_handle, _audioSource, force: true);
        final crossfadeHandle = _crossfadeHandle;
        if (crossfadeHandle != null &&
            _engine.getIsValidVoiceHandle(crossfadeHandle)) {
          _syncVoiceFilterPlanInPlace(
            crossfadeHandle,
            _crossfadeSource,
            targetPlan,
            crossfade: true,
          );
          _applySpatialVoiceImmediately(
            crossfadeHandle,
            _crossfadeSource,
            force: true,
          );
        }
      }
    } else if (!transitionRunning) {
      if (_initialized) {
        _spatialAudioEngine.syncGlobalSpatialFilters(targetPlan);
      }
      _applyCurrentModeToExistingVoice();
    }
    if (_playing) {
      onPositionDiscontinuity?.call();
    }
    onStateChanged?.call();
    if (eightDEnabled &&
        _playing &&
        (!transitionRequired || _deferSpatialVoiceTransition)) {
      _startSpatialRotation();
    } else if (!eightDEnabled || !_playing) {
      _spatialTimer?.cancel();
    }
    if (transitionRequired) {
      if (_deferSpatialVoiceTransition) {
        _spatialVoiceTransitionPending = true;
      } else {
        await _requestSpatialModeTransition();
      }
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
    bool updateVolume = true,
  }) {
    if (!_initialized ||
        handle == null ||
        !_engine.getIsValidVoiceHandle(handle)) {
      return;
    }
    final canUpdate3dPosition =
        !_crossfading && _engine.getVolume(handle) >= 0.01;
    if (_eightDEnabled) {
      final phase = _spatialAudioEngine.phase;
      final coordinates =
          spatialCoordinatesFor(_spatialAudioEngine.pattern, phase);
      if (canUpdate3dPosition) {
        _engine.set3dSourcePosition(
          handle,
          _orbitRadius * coordinates.x,
          _orbitRadius * coordinates.elevation,
          _orbitRadius * coordinates.frontBack,
        );
      }
      _spatialAudioEngine.applyEightDVoice(
        handle,
        source: source,
        phase: phase,
        depth: _spatialDepth,
        volume: _volume,
        force: force,
        updateVolume: updateVolume && !_crossfading,
      );
    } else if (_liveSpaceEnabled) {
      final coordinates = liveSpaceCoordinatesFor(
        _outputProfile,
        room: _liveSpacePreset,
        width: _liveSpaceWidth,
        depth: _liveSpaceDepth,
      );
      if (canUpdate3dPosition) {
        _engine.set3dSourcePosition(
          handle,
          coordinates.x,
          coordinates.elevation,
          coordinates.frontBack,
        );
      }
      _spatialAudioEngine.applyLiveSpaceVoice(
        handle,
        source: source,
        volume: _volume,
        force: force,
        updateVolume: updateVolume && !_crossfading,
      );
    } else {
      _spatialAudioEngine.resetVoice(
        handle,
        source: source,
        volume: (!updateVolume || _crossfading)
            ? _engine.getVolume(handle)
            : _volume,
      );
    }
    _applyVoiceSpeed(
      handle,
      source: source,
      filterPlan: handle.id == _crossfadeHandle?.id
          ? _crossfadeFilterPlan
          : _voiceFilterPlan,
    );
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
    final interval = spatialRotationIntervalFor(uiActive: _uiActive);
    final stepSeconds = interval.inMicroseconds / 1000000.0;
    _spatialTimer = Timer.periodic(
      interval,
      (_) {
        if (_modeTransitionFuture != null) return;
        _spatialAudioEngine.update(stepSeconds);
        final phase = _spatialAudioEngine.phase;
        final handle = _handle;
        if (handle != null && _engine.getIsValidVoiceHandle(handle)) {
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
          _spatialAudioEngine.applyEightDVoice(
            crossfadeHandle,
            source: _crossfadeSource,
            phase: phase,
            depth: _spatialDepth,
            volume: _volume,
            updateVolume: !_crossfading,
            updateFilters: false,
          );
        }
      },
    );
  }

  Future<void> _stopCurrentSource({bool markPaused = true}) async {
    await _cancelCrossfade();
    _spatialTimer?.cancel();
    _playCountEligible = false;
    final adapter = _adapter;
    if (adapter != null) {
      await adapter.stop();
      _lastPreloadedNextSong = null;
      if (markPaused) _setPlaying(false);
      return;
    }
    _cancelCurrentSourceEndListener();
    final handle = _handle;
    _handle = null;
    if (handle != null && _engine.getIsValidVoiceHandle(handle)) {
      await _engine.stop(handle);
    }
    if (handle != null) _forgetVoiceSpeed(handle);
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
    if (playing) {
      _startListenClock();
      _startPlayCountClock();
    } else {
      _stopListenClock();
      _stopPlayCountClock();
    }
    _playing = playing;
    if (playing) {
      final playTiming = _pendingPlayTiming;
      if (playTiming != null && playTiming.isRunning) {
        playTiming.stop();
        _logPlaybackTiming('play() to _setPlaying(true)', playTiming);
        _pendingPlayTiming = null;
      }
      if (!_spatialClock.isRunning) _spatialClock.start();
      _syncPositionTimer();
    } else {
      _spatialClock.stop();
      _nativeBuffering = false;
      if (_adapter == null) {
        try {
          _spatialAudioEngine.pauseRotation();
        } on Object catch (_) {
          // In headless unit tests where native audio FFI is not loaded
        }
      }
      _positionTimer?.cancel();
      _positionTimer = null;
      _positionTimerInterval = null;
      _spatialTimer?.cancel();
      final requiresDeinit =
          _adapter == null || _adapter.capabilities.requiresIdleDeinit;
      if (_taskRemoved || !requiresDeinit) {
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

  bool get _approachingCrossfade {
    if (_crossfading) return true;
    if (_crossfadeDuration <= Duration.zero ||
        _repeatMode != RepeatMode.off ||
        _sleepAtTrackEnd ||
        _queueIndex + 1 >= _queue.length ||
        _crossfadeAttemptedSongId == _currentSong?.id ||
        _duration <= Duration.zero) {
      return false;
    }
    final remaining = _duration - _position;
    final leadWindow =
        _crossfadeDuration * playbackSpeed + const Duration(seconds: 4);
    return remaining <= leadWindow;
  }

  Future<void> _refreshPositionFromAdapter() async {
    final adapter = _adapter;
    if (adapter == null || !_initialized || !adapter.hasActiveTrack) return;
    try {
      final previousPosition = position;
      final pos = await adapter.getPosition();
      if (!_initialized || !adapter.hasActiveTrack) return;
      final durationChanged = _syncRealDuration(adapter.activeTrackDuration);
      _position = _boundedPosition(pos);
      _publishPosition(force: true);
      if ((_position - previousPosition).abs() >=
              const Duration(milliseconds: 250) ||
          durationChanged) {
        onPositionDiscontinuity?.call();
      }
    } on Object {
      // Ignore transient platform channel errors on lifecycle resume.
    }
  }

  bool get _needsFastBackgroundPolling =>
      (_playCountEligible && !_playCountCounted) ||
      (_currentSong?.spatialPreset?.segments.isNotEmpty ?? false);

  Duration? _nextBackgroundWakeupDelay() {
    final adapter = _adapter;
    if (adapter == null || !_playing) return null;

    Duration? nearest;
    void consider(Duration candidate) {
      final clamped = candidate.isNegative ? Duration.zero : candidate;
      if (nearest == null || clamped < nearest!) {
        nearest = clamped;
      }
    }

    // 1. Fixed 3-second real-time view-count threshold (wall-clock, speed-independent).
    if (_playCountEligible &&
        !_playCountCounted &&
        _playCountWritingSessionId != _playSessionId) {
      final liveClockDelta = _playCountStopwatch.isRunning
          ? _playCountStopwatch.elapsed - _playCountClockCheckpoint
          : Duration.zero;
      final totalElapsed = _playCountAccumulated +
          (liveClockDelta.isNegative ? Duration.zero : liveClockDelta);
      final remaining = const Duration(seconds: 3) - totalElapsed;
      consider(
        remaining <= Duration.zero
            ? const Duration(milliseconds: 250)
            : remaining + const Duration(milliseconds: 25),
      );
    }

    final currentPos = _boundedPosition(adapter.currentPosition);
    final posMs = currentPos.inMilliseconds;
    final speed = playbackSpeed.clamp(liveSpaceMinSpeed, liveSpaceMaxSpeed);

    // 2. Next NamsIdea SongSpatialSegment boundary.
    final segments = _currentSong?.spatialPreset?.segments;
    if (!_segmentAutomationPaused && segments != null && segments.isNotEmpty) {
      int? nextBoundaryMs;
      for (final seg in segments) {
        if (seg.startMs > posMs &&
            (nextBoundaryMs == null || seg.startMs < nextBoundaryMs)) {
          nextBoundaryMs = seg.startMs;
        }
        final segEndMs = seg.endMs;
        if (segEndMs != null &&
            segEndMs > posMs &&
            (nextBoundaryMs == null || segEndMs < nextBoundaryMs)) {
          nextBoundaryMs = segEndMs;
        }
      }
      if (nextBoundaryMs != null) {
        final wallMs = ((nextBoundaryMs - posMs) / speed).ceil() + 20;
        consider(Duration(milliseconds: wallMs));
      }
    }

    // 3. Upcoming native crossfade trigger (Stage 4).
    final nativeCrossfade = _effectiveNativeCrossfadeDuration();
    if (adapter.capabilities.supportsNativeCrossfade &&
        !_crossfading &&
        nativeCrossfade > Duration.zero &&
        _repeatMode == RepeatMode.off &&
        !_sleepAtTrackEnd &&
        _queueIndex + 1 < _queue.length &&
        _crossfadeAttemptedSongId != _currentSong?.id &&
        _duration > Duration.zero) {
      final triggerMs = _duration.inMilliseconds -
          (nativeCrossfade.inMilliseconds * speed).round();
      if (triggerMs <= posMs) {
        consider(const Duration(milliseconds: 100));
      } else {
        final wallMs = ((triggerMs - posMs) / speed).ceil() + 20;
        consider(Duration(milliseconds: wallMs));
      }
    }

    // 4. Sleep-at-track-end 10-second fade trigger.
    if (_sleepAtTrackEnd && _duration > Duration.zero) {
      final fadeStartMs =
          _duration.inMilliseconds - sleepFadeDurationSeconds * 1000;
      if (fadeStartMs > posMs) {
        final wallMs = ((fadeStartMs - posMs) / speed).ceil() + 20;
        consider(Duration(milliseconds: wallMs));
      }
    }

    return nearest;
  }

  void _scheduleBackgroundOneShotTimer() {
    _positionTimer?.cancel();
    _positionTimer = null;
    _positionTimerInterval = null;
    final delay = _nextBackgroundWakeupDelay();
    if (delay == null) return;
    final safeDelay = delay < const Duration(milliseconds: 20)
        ? const Duration(milliseconds: 20)
        : delay;
    _positionTimer = Timer(safeDelay, () {
      _positionTimer = null;
      _positionTimerInterval = null;
      if (!_playing) return;
      _updatePosition();
      if (_playing && _positionTimer == null) _syncPositionTimer();
    });
  }

  void _syncPositionTimer() {
    if (!_playing) {
      _positionTimer?.cancel();
      _positionTimer = null;
      _positionTimerInterval = null;
      return;
    }
    final needsForegroundPolling = _uiActive &&
        (!_livePositionDemandManaged || _livePositionObservers > 0);
    if (!needsForegroundPolling && usesEventDrivenBackground) {
      _scheduleBackgroundOneShotTimer();
      return;
    }
    final interval = positionPollingIntervalFor(
      uiActive: _uiActive,
      crossfadeEnabled: _crossfadeDuration > Duration.zero,
      approachingCrossfade: _approachingCrossfade,
      fastBackgroundPolling: _needsFastBackgroundPolling,
    );
    if (_positionTimer != null && _positionTimerInterval == interval) return;
    _positionTimer?.cancel();
    _positionTimerInterval = interval;
    _positionTimer = Timer.periodic(interval, (_) => _updatePosition());
  }

  void _listenForCurrentSourceEnd(AudioSource source, SoundHandle handle) {
    _cancelCurrentSourceEndListener();
    _currentSourceEventSubscription = source.soundEvents.listen((event) {
      if (event.event == SoundEventType.handleIsNoMoreValid &&
          event.handle.id == handle.id &&
          identical(_audioSource, source) &&
          _handle?.id == handle.id) {
        _updatePosition();
      }
    });
  }

  void _cancelCurrentSourceEndListener() {
    final subscription = _currentSourceEventSubscription;
    _currentSourceEventSubscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  void _scheduleAudioDeinit() {
    _audioDeinitTimer?.cancel();
    _audioDeinitTimer = null;
    if (_playing || _crossfading || _startingSong) return;
    _audioDeinitTimer = Timer(_idleReleaseDelay, () {
      _audioDeinitTimer = null;
      if (_playing || _crossfading || _startingSong) return;
      unawaited(_releaseAudioResources());
    });
  }

  Future<void> _releaseAudioResources({
    bool forceSessionDeactivation = false,
  }) async {
    if (_startingSong) return;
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
    final adapter = _adapter;
    final hasLoadedAudio = adapter != null
        ? adapter.hasActiveTrack
        : (_audioSource != null || _handle != null);
    if (_currentSong != null && hasLoadedAudio && !_taskRemoved) {
      _resumeWithoutPlayCount = _playCountCounted || !_playCountEligible;
    }

    try {
      await _stopCurrentSource(markPaused: false);
    } on Object catch (error) {
      onAudioEngineError?.call(error);
    } finally {
      if (_initialized) {
        try {
          if (adapter != null) {
            await adapter.releaseResources();
          } else {
            _engine.deinit();
          }
        } on Object catch (error) {
          onAudioEngineError?.call(error);
        } finally {
          if (adapter == null) _spatialAudioEngine.resetGlobalFilterCache();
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
    Future<void> updateSession() async {
      await onAudioSessionActiveChanged?.call(active);
    }

    if (active) {
      await _measurePlaybackTiming('audioSessionActive(true)', updateSession);
    } else {
      await updateSession();
    }
    _audioSessionActive = active;
  }

  Future<T> _measurePlaybackTiming<T>(
    String operation,
    Future<T> Function() action,
  ) {
    if (!debugPlaybackTiming) return action();
    final stopwatch = Stopwatch()..start();
    try {
      return action().whenComplete(() {
        stopwatch.stop();
        _logPlaybackTiming(operation, stopwatch);
      });
    } on Object {
      stopwatch.stop();
      _logPlaybackTiming(operation, stopwatch);
      rethrow;
    }
  }

  void _measurePlaybackTimingSync(String operation, void Function() action) {
    if (!debugPlaybackTiming) {
      action();
      return;
    }
    final stopwatch = Stopwatch()..start();
    try {
      action();
    } finally {
      stopwatch.stop();
      _logPlaybackTiming(operation, stopwatch);
    }
  }

  void _logPlaybackTiming(String operation, Stopwatch stopwatch) {
    developer.log(
      '$operation: ${stopwatch.elapsedMicroseconds} microseconds '
      '(${stopwatch.elapsedMilliseconds} ms)',
      name: 'NamsApp.Timing',
    );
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
    _stopListenClock();
    _stopPlayCountClock();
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
    await _currentSourceEventSubscription?.cancel();
    _currentSourceEventSubscription = null;
    await _adapterEventSubscription?.cancel();
    _adapterEventSubscription = null;
    await _adapter?.dispose();
    await _positionController.close();
    await _playingController.close();
    await _songController.close();
  }
}
