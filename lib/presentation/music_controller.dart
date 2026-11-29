import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart'
    show listEquals, ValueListenable, ValueNotifier;
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';

import '../core/app_constants.dart';
import '../data/audio_engine_adapter.dart';
import '../data/audio_focus_coordinator.dart';
import '../data/media_scanner.dart';
import '../data/player_manager.dart';
import '../data/pulse_audio_handler.dart';
import '../data/song_database.dart';
import '../data/song_repository.dart';
import '../domain/sleep_timer.dart';
import '../domain/app_settings.dart';
import '../domain/least_played_rules.dart';
import '../domain/shuffle_algorithms.dart';
import '../domain/shuffle_mode.dart';
import '../domain/song.dart';
import '../domain/song_spatial_preset.dart';
import '../domain/spatial_audio.dart';
import '../domain/tag_item.dart';
import '../domain/repeat_mode.dart';
import '../domain/user_playlist.dart';
import '../l10n/app_localizations.dart';

enum LibraryTab { all, mostPlayed, moods, folders, artists }

class LeastPlayedImbalanceEvent {
  const LeastPlayedImbalanceEvent({
    required this.song,
    required this.moods,
    required this.blockedCount,
    required this.threshold,
    this.autoAdvanceOnRescue = false,
  });

  final Song song;
  final Set<String> moods;
  final int blockedCount;
  final int threshold;
  final bool autoAdvanceOnRescue;
}

class MusicController extends ChangeNotifier with WidgetsBindingObserver {
  MusicController({
    SongRepository? repository,
    AudioEngineAdapter? audioEngine,
  }) {
    WidgetsBinding.instance.addObserver(this);
    _repository = repository ?? SongRepository(SongDatabase(), MediaScanner());
    _playerManager = PlayerManager(_repository, audioEngine: audioEngine);
    _playerManager.onStateChanged = _queuePlayerStateSave;
    _playerManager.onPlaybackError = (song, error) {
      _error = _localizations.cannotPlay(song.title, error.toString());
      notifyListeners();
    };
    _playerManager.onPlayingChanged = (playing) {
      if (playing && _error != null) {
        _error = null;
        notifyListeners();
      }
    };
    _playerManager.onAudioEngineError = (error) {
      _audioError = _localizations.audioStartupFailure(error.toString());
      notifyListeners();
    };
    _playerManager.onListenTimeChanged =
        (song, duration) => _repository.recordListen(song.id, duration);
    _sleepTimer = SleepTimer(
      getVolume: () => _playerManager.volume,
      setVolume: _playerManager.setVolume,
      pause: _playerManager.pause,
      fadeDuration: const Duration(seconds: sleepFadeDurationSeconds),
      onActiveChanged: _playerManager.setSleepTimerActive,
      onError: (error) {
        _error = _localizations.sleepTimerFailure(error.toString());
        notifyListeners();
      },
    );
    _playerManager.onPersistPlayerState = _persistPlayerState;
    _playerManager.onTaskRemovalCleanup = () async {
      _stateSaveTimer?.cancel();
      _stateSaveTimer = null;
      _playerStateCheckpointTimer?.cancel();
      _playerStateCheckpointTimer = null;
      _playerStateCheckpointInterval = null;
      _sleepTimer.dispose();
      setScrubbing(false);
      _playerManager.setSleepAtTrackEnd(false);
    };
    _playerManager.onPlayCountChanged = _refreshPlayCount;
    _playerManager.onNoLeastPlayedCandidate = () {
      _notice = _localizations.noSongMeetsCondition;
      if (!_disposed) notifyListeners();
    };
    _playerManager.onLeastPlayedImbalance = (
      soleSong,
      moods,
      blockedCount,
      threshold, {
      required bool autoAdvanceOnRescue,
    }) {
      _imbalanceEvent = LeastPlayedImbalanceEvent(
        song: _songsById[soleSong.id] ?? soleSong,
        moods: moods,
        blockedCount: blockedCount,
        threshold: threshold,
        autoAdvanceOnRescue: autoAdvanceOnRescue,
      );
      if (!_disposed) notifyListeners();
    };
    _playerManager.onLeastPlayedImbalanceCleared = () {
      if (_imbalanceEvent == null) return;
      _imbalanceEvent = null;
      if (!_disposed) notifyListeners();
    };
    _playerManager.onRepeatModeChanged = (mode) {
      if (_globalSettings.repeatMode == mode && _settings.repeatMode == mode) {
        return;
      }
      _globalSettings = _globalSettings.copyWith(repeatMode: mode);
      _settings = _settings.copyWith(repeatMode: mode);
      if (!_disposed) notifyListeners();
    };
    _playerManager.onSpatialModeChanged = () {
      if (!_disposed) notifyListeners();
    };
    _playerManager.onOffloadStateChanged = () {
      if (!_disposed) notifyListeners();
    };
    _playerManager.onPlayCountError = (song, error) {
      _error = _localizations.playCountUpdateFailure(error.toString());
      notifyListeners();
    };
    _playingSubscription =
        _playerManager.playingStream.listen(_handlePlaybackChange);
    _songSubscription = _playerManager.songStream.listen(_handleSongChanged);
    _positionSubscription =
        _playerManager.positionStream.listen(_handlePosition);
    _playerManager.setLivePositionDemandManaged(true);
  }

  void setScrubbing(bool scrubbing) {
    if (_isScrubbing == scrubbing) return;
    _isScrubbing = scrubbing;
    _scrubbingNotifier.value = scrubbing;
  }

  late final StreamSubscription<bool> _playingSubscription;
  late final StreamSubscription<Song?> _songSubscription;
  late final StreamSubscription<Duration> _positionSubscription;
  late final SongRepository _repository;
  late final PlayerManager _playerManager;
  List<Song> _songs = [];
  late LeastPlayedRules _leastPlayedRules = LeastPlayedRules(_songs);
  List<Song> _songsView = const [];
  Map<int, Song> _songsById = {};
  Map<int, int> _songIndexById = {};
  bool _loading = false;
  bool _initialized = false;
  bool _disposed = false;
  String? _error;
  String _searchQuery = '';
  String _searchInput = '';
  AppSettings _settings = const AppSettings();
  AppSettings _globalSettings = const AppSettings();
  int? _settingsSongId;
  SongSpatialPreset? _settingsSongPreset;
  List<UserPlaylist> _playlists = [];
  List<TagItem> _tags = [];
  List<TagItem> _tagsView = const [];
  List<Map<String, Object?>> _listenStatistics = [];
  List<Map<String, Object?>> _dailyListenStatistics = [];
  Timer? _searchTimer;
  Timer? _playerStateCheckpointTimer;
  Duration? _playerStateCheckpointInterval;
  bool _appResumed = true;
  LibraryTab _tab = LibraryTab.all;
  Set<String> _moodFilter = {};
  Set<String> _moodFilterView = const {};
  List<Song>? _visibleSongsCache;
  final Map<int, String> _normalizedSongSearchCache = {};
  double _totalLeastPlayedWeight = 0;
  int _songsRevision = 0;
  int? _cachedMoodRulesRevision;
  String? _cachedMoodRulesKey;
  int? _cachedMoodRulesMaxGap;
  LeastPlayedRules? _cachedMoodRules;
  double _cachedMoodTotalWeight = 0;
  final Expando<Map<int, Map<String, int>>> _tagOffsetUndo =
      Expando('tag-scoped least-played undo');
  late final SleepTimer _sleepTimer;
  Timer? _stateSaveTimer;
  AudioHandler? _audioHandler;
  static const _systemSoundChannel =
      MethodChannel('com.example.eight_d_pulse_player/system_sounds');
  AudioFocusCoordinator? _audioFocusCoordinator;
  String? _audioError;
  String? _notice;
  LeastPlayedImbalanceEvent? _imbalanceEvent;
  Future<void> _settingsOperation = Future<void>.value();
  bool _isScrubbing = false;
  final ValueNotifier<bool> _scrubbingNotifier = ValueNotifier<bool>(false);

  AppLocalizations get _localizations {
    final languageCode = _settings.languageCode == 'system'
        ? WidgetsBinding.instance.platformDispatcher.locale.languageCode
        : _settings.languageCode;
    return lookupAppLocalizations(Locale(languageCode == 'vi' ? 'vi' : 'en'));
  }

  List<Song> get songs => _songsView;
  String? get notice => _notice;
  LeastPlayedImbalanceEvent? get imbalanceEvent => _imbalanceEvent;
  LeastPlayedRules get leastPlayedRules => _leastPlayedRules;
  bool get loading => _loading;
  String? get error => _error;
  LibraryTab get tab => _tab;
  Set<String> get moodFilter => _moodFilterView;
  PlayerManager get player => _playerManager;
  Song? get currentSong {
    final currentId = _playerManager.currentSong?.id;
    return currentId == null
        ? null
        : _songsById[currentId] ?? _playerManager.currentSong;
  }

  bool get currentSongSpatialPresetMatchesSettings {
    final preset = currentSong?.spatialPreset;
    return preset != null &&
        preset.matches(
          _settings,
          eightDEnabled: _playerManager.isEightDEnabled,
          liveSpaceEnabled: _playerManager.isLiveSpaceEnabled,
        );
  }

  ShuffleMode get shuffleMode => _playerManager.shuffleMode;
  RepeatMode get repeatMode => _playerManager.repeatMode;
  AudioHandler? get audioHandler => _audioHandler;
  String? get audioError => _audioError;
  bool get isEightDEnabled => _playerManager.isEightDEnabled;
  bool get isLiveSpaceEnabled => _playerManager.isLiveSpaceEnabled;
  bool get isPlaying => _playerManager.isPlaying;
  bool get isScrubbing => _isScrubbing;
  ValueListenable<bool> get scrubbingListenable => _scrubbingNotifier;
  String get searchInput => _searchInput;
  AppSettings get settings => _settings;
  List<UserPlaylist> get playlists => List.unmodifiable(_playlists);
  List<TagItem> get tags => _tagsView;
  List<Map<String, Object?>> get listenStatistics =>
      List.unmodifiable(_listenStatistics);
  List<Map<String, Object?>> get dailyListenStatistics =>
      List.unmodifiable(_dailyListenStatistics);
  List<Song> get queue => _playerManager.queue;
  String? takeNotice() {
    final notice = _notice;
    _notice = null;
    return notice;
  }

  LeastPlayedImbalanceEvent? takeImbalanceEvent() {
    final event = _imbalanceEvent;
    _imbalanceEvent = null;
    return event;
  }

  Future<Map<int, int>> rescueImbalanceAndContinue(
    LeastPlayedImbalanceEvent event,
  ) async {
    final previousCounts = await rescueLowestSongs(
      {event.song.id},
      moods: event.moods,
    );
    _playerManager.refreshLeastPlayedCandidate();
    if (event.autoAdvanceOnRescue &&
        !_playerManager.isPlaying &&
        previousCounts.isNotEmpty) {
      await _playerManager.next();
    }
    return previousCounts;
  }

  String _normalizedSongSearchText(Song song) {
    final cached = _normalizedSongSearchCache[song.id];
    if (cached != null) return cached;
    final value = normalizeVietnameseSearch(
      '${song.title} ${song.artist} ${song.moodTags.join(' ')}',
    );
    _normalizedSongSearchCache[song.id] = value;
    return value;
  }

  List<Song> get visibleSongs {
    final cached = _visibleSongsCache;
    if (cached != null) return cached;
    var result = switch (_tab) {
      LibraryTab.mostPlayed =>
        (_songs.where((song) => song.playCount > 0).toList()
              ..sort((a, b) => b.playCount.compareTo(a.playCount)))
            .take(20)
            .toList(),
      LibraryTab.moods => () {
          final normalizedFilter =
              _moodFilter.map((mood) => mood.toLowerCase()).toSet();
          return _songs.where((song) {
            if (song.moodTags.isEmpty) return false;
            return normalizedFilter.isEmpty ||
                song.moodTags.any(
                    (mood) => normalizedFilter.contains(mood.toLowerCase()));
          }).toList();
        }(),
      LibraryTab.folders => _songs.toList()
        ..sort((a, b) => a.path.compareTo(b.path)),
      LibraryTab.artists => _songs.toList()
        ..sort((a, b) => a.artist.compareTo(b.artist)),
      LibraryTab.all => _songs,
    };
    final query = normalizeVietnameseSearch(_searchQuery);
    if (query.isNotEmpty) {
      result = result.where((song) {
        final normalizedText = _normalizedSongSearchText(song);
        return normalizedText.contains(query);
      }).toList(growable: false);
    }
    _visibleSongsCache = List.unmodifiable(result);
    return _visibleSongsCache!;
  }

  double leastPlayedSelectionProbabilityFor(Song song) {
    final librarySong = _songsById[song.id];
    if (librarySong == null) return 0;
    final moods = _playerManager.shuffleMode == ShuffleMode.leastPlayedMood
        ? _playerManager.selectedMoods
        : const <String>{};
    final (rules, totalWeight) = _cachedRulesAndWeightForMoods(moods);
    final eligible = rules.isEligible(librarySong) &&
        rules.songs.any((candidate) => candidate.id == librarySong.id);
    return leastPlayedSelectionProbabilityWithTotal(
      rules.weightOf(librarySong),
      totalWeight,
      eligible: eligible,
    );
  }

  (LeastPlayedRules, double) _cachedRulesAndWeightForMoods(Set<String> moods) {
    if (moods.isEmpty) {
      return (_leastPlayedRules, _totalLeastPlayedWeight);
    }
    final maxGap = _globalSettings.leastPlayedMaxGap;
    final sorted = moods.map((mood) => mood.toLowerCase()).toList()..sort();
    final key = sorted.join('\u0000');
    final cached = _cachedMoodRules;
    if (cached != null &&
        _cachedMoodRulesRevision == _songsRevision &&
        _cachedMoodRulesMaxGap == maxGap &&
        _cachedMoodRulesKey == key) {
      return (cached, _cachedMoodTotalWeight);
    }
    final rules = LeastPlayedRules(_songs, moods: moods, maxGap: maxGap);
    final totalWeight = rules.totalWeight();
    _cachedMoodRules = rules;
    _cachedMoodTotalWeight = totalWeight;
    _cachedMoodRulesRevision = _songsRevision;
    _cachedMoodRulesMaxGap = maxGap;
    _cachedMoodRulesKey = key;
    return (rules, totalWeight);
  }

  Future<void> initializeAudioService() async {
    _audioError = null;
    try {
      if (!_initialized) {
        _playerManager.setDefaultSpatialSettings(_globalSettings);
        await _configureSpatialSettings(_settings);
        await _playerManager.setCrossfadeDuration(
          Duration(seconds: _settings.crossfadeSeconds),
        );
      }
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      await _audioFocusCoordinator?.dispose();
      _audioFocusCoordinator = AudioFocusCoordinator(
        interruptions: session.interruptionEventStream,
        becomingNoisy: session.becomingNoisyEventStream,
        isPlaying: () => _playerManager.isPlaying,
        pauseTransient: _playerManager.pauseForTransientInterruption,
        pause: _playerManager.pauseForFocusLoss,
        play: _playerManager.play,
        onError: (error) {
          _audioError = _localizations.audioFocusFailure(error.toString());
          notifyListeners();
        },
      );
      _playerManager.onAudioSessionActiveChanged = (active) async {
        final granted = await session.setActive(active);
        if (active && !granted) {
          throw StateError(_localizations.audioFocusDenied);
        }
      };
      _audioHandler = await AudioService.init<PulseAudioHandler>(
        builder: () => PulseAudioHandler(
          _playerManager,
          onExternalCommand: () =>
              _audioFocusCoordinator?.cancelPendingResume(),
        ),
        config: const AudioServiceConfig(
          androidNotificationChannelId: audioNotificationChannelId,
          androidNotificationChannelName: audioNotificationChannelName,
          // Keep Foreground Service & WakeLock alive across transient pauses
          // (notification chimes, brief focus loss) so OEM power managers cannot
          // freeze/kill playback before AUDIOFOCUS_GAIN resumes. PulseAudioHandler
          // transitions to idle after 5 minutes paused to stop the service cleanly.
          androidNotificationOngoing: false,
          androidStopForegroundOnPause: false,
        ),
      );
    } catch (error) {
      _audioError = _localizations.audioStartupFailure(error.toString());
      notifyListeners();
    }
  }

  Future<void> initializeApp() async {
    await initialize();
    await initializeAudioService();
  }

  Future<void> initialize() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final (songs, tags, loadedSettings, playerState, playlists) = await (
        _repository.loadSongs(),
        _repository.loadTags(),
        _repository.loadSettings(),
        _repository.loadPlayerState(),
        _repository.loadPlaylists(),
      ).wait;
      _replaceSongs(songs);
      _replaceTags(tags);
      _globalSettings = loadedSettings;
      _settings = _globalSettings;
      _playlists = playlists;
      _rebuildLeastPlayedRules();
      _playerManager.setLeastPlayedMaxGap(_globalSettings.leastPlayedMaxGap);
      _playerManager.setDefaultSpatialSettings(_globalSettings);
      await _playerManager.setCatalog(_songs);
      _playerManager.restorePlayerState(
        playerState,
        availableMoods: _tags.map((tag) => tag.name).toSet(),
        applySpatialSettings: false,
      );
      _settings = _settingsForSong(_playerManager.currentSong);
      _playerManager.setRepeatMode(_globalSettings.repeatMode);
      await _playerManager.applySpatialSettingsForCurrentSong();
      await _playerManager.setCrossfadeDuration(
        Duration(seconds: _globalSettings.crossfadeSeconds),
      );
      _initialized = true;
    } catch (error) {
      _error = _localizations.databaseOpenFailure(error.toString());
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> scan() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final result = await _repository.scanAndSynchronize(
        directories: _settings.scanDirectories,
        excludedDirectories: _settings.excludedDirectories,
        minimumDurationMs: _settings.minimumDurationSeconds * 1000,
      );
      _replaceSongs(result.songs);
      if (result.errors.isNotEmpty) {
        _error = result.errors.join('\n');
      }
      await _playerManager.setCatalog(_songs);
    } catch (error) {
      _error = error.toString();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  void setSearchInput(String value) {
    _searchInput = value;
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 300), () {
      _searchQuery = value;
      _invalidateVisibleSongs();
      notifyListeners();
    });
  }

  Future<void> updateSettings(AppSettings value) {
    final normalized = _normalizeSettings(value);
    final operation = _settingsOperation.then((_) async {
      final previousGlobal = _globalSettings;
      final previousSettings = _settings;
      final hasSongPreset = currentSong?.spatialPreset != null;
      final nextGlobal = hasSongPreset
          ? _globalSettings.copyWith(
              minimumDurationSeconds: normalized.minimumDurationSeconds,
              leastPlayedMaxGap: normalized.leastPlayedMaxGap,
              scanDirectories: normalized.scanDirectories,
              excludedDirectories: normalized.excludedDirectories,
              languageCode: normalized.languageCode,
              themePreference: normalized.themePreference,
              crossfadeSeconds: normalized.crossfadeSeconds,
              repeatMode: normalized.repeatMode,
              animatedBackgroundEnabled: normalized.animatedBackgroundEnabled,
              autoSuggestProfile: normalized.autoSuggestProfile,
              outputProfileByDevice: normalized.outputProfileByDevice,
            )
          : normalized;
      await _repository.saveSettings(nextGlobal);
      _globalSettings = nextGlobal;
      _settings = normalized;
      if (previousGlobal.leastPlayedMaxGap !=
          _globalSettings.leastPlayedMaxGap) {
        _rebuildLeastPlayedRules();
        _playerManager.setLeastPlayedMaxGap(_globalSettings.leastPlayedMaxGap);
      }
      _playerManager.setDefaultSpatialSettings(_globalSettings);
      if (_spatialSettingsChanged(previousSettings, _settings)) {
        await _configureSpatialSettings(_settings);
      }
      if (previousGlobal.crossfadeSeconds != _globalSettings.crossfadeSeconds) {
        await _playerManager.setCrossfadeDuration(
          Duration(seconds: _globalSettings.crossfadeSeconds),
        );
      }
      if (_playerManager.repeatMode != _globalSettings.repeatMode) {
        _playerManager.setRepeatMode(_globalSettings.repeatMode);
      }
      if (!_disposed) notifyListeners();
    });
    _settingsOperation = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return operation;
  }

  bool _spatialSettingsChanged(AppSettings previous, AppSettings next) =>
      previous.eightDEnabled != next.eightDEnabled ||
      previous.liveSpaceEnabled != next.liveSpaceEnabled ||
      previous.orbitSpeedSeconds != next.orbitSpeedSeconds ||
      previous.orbitRadius != next.orbitRadius ||
      previous.spatialDepth != next.spatialDepth ||
      previous.outputProfile != next.outputProfile ||
      previous.spatialPattern != next.spatialPattern ||
      previous.panWidth != next.panWidth ||
      previous.liveSpaceWidth != next.liveSpaceWidth ||
      previous.liveSpaceDepth != next.liveSpaceDepth ||
      previous.liveSpacePreset != next.liveSpacePreset ||
      previous.liveSpaceTone != next.liveSpaceTone ||
      previous.liveSpaceSpeed != next.liveSpaceSpeed ||
      previous.liveSpacePreservePitch != next.liveSpacePreservePitch ||
      previous.warmth != next.warmth ||
      previous.carSeatPosition != next.carSeatPosition;

  Future<void> previewSpatialSettings(AppSettings value) async {
    _settings = _normalizeSettings(value);
    await _configureSpatialSettings(_settings);
    notifyListeners();
  }

  ValueListenable<FszDirectorTelemetry> get fszTelemetryListenable =>
      player.fszTelemetryListenable;

  Future<void> setFszLockedScene(String? scene) =>
      player.setFszLockedScene(scene);

  Future<void> setFszTelemetryEnabled(bool enabled) =>
      player.setFszTelemetryEnabled(enabled);

  AppSettings _normalizeSettings(AppSettings value) {
    if (value.minimumDurationSeconds < 0 ||
        value.minimumDurationSeconds > 3600) {
      throw ArgumentError.value(
        value.minimumDurationSeconds,
        'minimumDurationSeconds',
      );
    }
    if (value.leastPlayedMaxGap < minLeastPlayedMaxGap ||
        value.leastPlayedMaxGap > maxLeastPlayedMaxGap) {
      throw ArgumentError.value(
        value.leastPlayedMaxGap,
        'leastPlayedMaxGap',
      );
    }
    var normalized = value.eightDEnabled && value.liveSpaceEnabled
        ? value.copyWith(liveSpaceEnabled: false)
        : value;
    if (normalized.outputProfile == OutputProfile.car) {
      normalized = normalized.copyWith(
        orbitSpeedSeconds: normalized.orbitSpeedSeconds < 12
            ? 24
            : normalized.orbitSpeedSeconds,
        orbitRadius: normalized.orbitRadius < 0.1
            ? 0.8
            : normalized.orbitRadius.clamp(0.1, 1.5),
        panWidth: normalized.panWidth <= 0
            ? 0.35
            : normalized.panWidth.clamp(0.0, 0.6),
        warmth: normalized.warmth.clamp(-3.0, 3.0),
      );
    }
    if (normalized.orbitSpeedSeconds < 1 ||
        normalized.orbitSpeedSeconds > 120 ||
        normalized.orbitRadius < 0.1 ||
        normalized.orbitRadius > 20 ||
        normalized.panWidth < 0 ||
        normalized.panWidth > 1 ||
        normalized.warmth < -3.0 ||
        normalized.warmth > 3.0 ||
        !normalized.spatialDepth.isFinite ||
        normalized.spatialDepth < 0 ||
        normalized.spatialDepth > 1 ||
        !normalized.liveSpaceWidth.isFinite ||
        normalized.liveSpaceWidth < 0 ||
        normalized.liveSpaceWidth > 1 ||
        !normalized.liveSpaceDepth.isFinite ||
        normalized.liveSpaceDepth < 0 ||
        normalized.liveSpaceDepth > 1 ||
        !normalized.liveSpaceSpeed.isFinite ||
        normalized.liveSpaceSpeed < liveSpaceMinSpeed ||
        normalized.liveSpaceSpeed > liveSpaceMaxSpeed ||
        normalized.crossfadeSeconds < 0 ||
        normalized.crossfadeSeconds > 12) {
      throw ArgumentError('Audio settings are outside supported limits.');
    }
    return normalized;
  }

  AppSettings _settingsForSong(Song? song) =>
      song?.spatialPreset?.applyTo(_globalSettings) ?? _globalSettings;

  Future<void> _configureSpatialSettings(AppSettings settings) async {
    await _playerManager.setSpatialSettings(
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
    await _playerManager.setSpatialMode(
      eightDEnabled: settings.eightDEnabled,
      liveSpaceEnabled: settings.liveSpaceEnabled,
    );
  }

  void _handleSongChanged(Song? song) {
    final songId = song?.id;
    final preset = song?.spatialPreset;
    if (_settingsSongId != songId || _settingsSongPreset != preset) {
      _settings = _settingsForSong(song);
    }
    _settingsSongId = songId;
    _settingsSongPreset = preset;
    notifyListeners();
  }

  Future<void> saveCurrentSongSpatialPreset() async {
    final song = currentSong;
    if (song == null) {
      throw StateError('Cannot save a spatial preset without a current song.');
    }
    final preset = SongSpatialPreset.fromSettings(
      _settings,
      eightDEnabled: _playerManager.isEightDEnabled,
      liveSpaceEnabled: _playerManager.isLiveSpaceEnabled,
    );
    await saveSongSpatialPreset(song, preset);
  }

  Future<void> clearCurrentSongSpatialPreset() async {
    final song = currentSong;
    if (song == null || song.spatialPreset == null) return;
    await clearSongSpatialPreset(song);
  }

  Future<void> saveSongSpatialPreset(
    Song song,
    SongSpatialPreset preset,
  ) async {
    await _repository.setSongSpatialPreset(song.id, preset);
    final storedSong = _songsById[song.id] ?? song;
    final updated = storedSong.copyWith(spatialPreset: preset);
    _patchSongs([updated]);
    if (_playerManager.currentSong?.id == song.id) {
      _settings = preset.applyTo(_globalSettings);
      await _playerManager.applySpatialSettingsForCurrentSong();
    }
    notifyListeners();
  }

  Future<void> clearSongSpatialPreset(Song song) async {
    if ((_songsById[song.id] ?? song).spatialPreset == null) return;
    await _repository.setSongSpatialPreset(song.id, null);
    final storedSong = _songsById[song.id] ?? song;
    _patchSongs([storedSong.copyWith(clearSpatialPreset: true)]);
    if (_playerManager.currentSong?.id == song.id) {
      _playerManager.setDefaultSpatialSettings(_globalSettings);
      _settings = _globalSettings;
      await _playerManager.applySpatialSettingsForCurrentSong();
    }
    notifyListeners();
  }

  Future<void> previewSegmentSettings(SongSpatialSegment segment) async {
    _playerManager.setSegmentAutomationPaused(true);
    await _playerManager.applySegmentSettings(segment);
    notifyListeners();
  }

  Future<void> endSegmentPreview() async {
    _playerManager.setSegmentAutomationPaused(false);
    _settings = _settingsForSong(currentSong);
    await _playerManager.applySpatialSettingsForCurrentSong();
    notifyListeners();
  }

  Future<UserPlaylist> createPlaylist(String name) async {
    final id = await _repository.createPlaylist(name);
    await _refreshPlaylists();
    return _playlists.singleWhere((playlist) => playlist.id == id);
  }

  Future<void> renamePlaylist(int id, String name) async {
    await _repository.renamePlaylist(id, name);
    await _refreshPlaylists();
  }

  Future<void> deletePlaylist(int id) async {
    await _repository.deletePlaylist(id);
    await _refreshPlaylists();
  }

  Future<void> savePlaylist(UserPlaylist playlist, List<Song> songs) async {
    await _repository.setPlaylistSongs(playlist.id, songs);
    await _refreshPlaylists();
  }

  Future<void> removeSongsFromPlaylist(
    UserPlaylist playlist,
    Set<int> songIds,
  ) async {
    final songs = playlist.songs
        .where((song) => !songIds.contains(song.id))
        .toList(growable: false);
    await savePlaylist(playlist, songs);
  }

  Future<void> playPlaylist(UserPlaylist playlist, Song song) async {
    _audioFocusCoordinator?.cancelPendingResume();
    await _playerManager.playSong(song, playlist: playlist.songs);
    notifyListeners();
  }

  Future<void> _refreshPlaylists() async {
    _playlists = await _repository.loadPlaylists();
    notifyListeners();
  }

  Future<void> loadStatistics() async {
    _listenStatistics = await _repository.loadListenStatistics();
    _dailyListenStatistics = await _repository.loadDailyListenStatistics();
    notifyListeners();
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) =>
      _playerManager.reorderQueue(oldIndex, newIndex);

  Future<void> removeFromQueue(int index) =>
      _playerManager.removeFromQueue(index);

  Future<void> playNext(Song song) => _playerManager.playNext(song);

  Future<void> playQueue() {
    _audioFocusCoordinator?.cancelPendingResume();
    return _playerManager.playQueue();
  }

  void selectTab(LibraryTab tab, {Set<String> moodFilter = const {}}) {
    _tab = tab;
    _moodFilter = tab == LibraryTab.moods ? Set.of(moodFilter) : {};
    _moodFilterView = Set.unmodifiable(_moodFilter);
    _invalidateVisibleSongs();
    notifyListeners();
  }

  Future<void> play(Song song) async {
    _audioFocusCoordinator?.cancelPendingResume();
    await _playerManager.playSong(song, playlist: visibleSongs);
    notifyListeners();
  }

  Future<void> addSongToPlaylist(UserPlaylist playlist, Song song) async {
    final songs = [...playlist.songs];
    if (songs.any((existing) => existing.id == song.id)) return;
    songs.add(song);
    await savePlaylist(playlist, songs);
  }

  Future<void> next() {
    _audioFocusCoordinator?.cancelPendingResume();
    return _playerManager.next();
  }

  Future<void> previous() {
    _audioFocusCoordinator?.cancelPendingResume();
    return _playerManager.previous();
  }

  Future<void> seek(Duration position) => _playerManager.seek(position);
  Future<void> togglePlayback() {
    _audioFocusCoordinator?.cancelPendingResume();
    return _playerManager.togglePlayback();
  }

  Future<void> toggleEightD(bool enabled) => _toggleSpatialMode(
        _settings.copyWith(
          eightDEnabled: enabled,
          liveSpaceEnabled: enabled ? false : _settings.liveSpaceEnabled,
        ),
      );

  Future<void> toggleLiveSpace(bool enabled) => _toggleSpatialMode(
        _settings.copyWith(
          eightDEnabled: enabled ? false : _settings.eightDEnabled,
          liveSpaceEnabled: enabled,
        ),
      );

  Future<void> _toggleSpatialMode(AppSettings value) async {
    final normalized = _normalizeSettings(value);
    final hasSongPreset = currentSong?.spatialPreset != null;
    if (!hasSongPreset) {
      _globalSettings = normalized;
      _playerManager.setDefaultSpatialSettings(_globalSettings);
    }
    _settings = normalized;
    notifyListeners();
    final modeFuture = _playerManager.setSpatialMode(
      eightDEnabled: _settings.eightDEnabled,
      liveSpaceEnabled: _settings.liveSpaceEnabled,
    );
    final saveFuture = hasSongPreset
        ? Future<void>.value()
        : _repository.saveSettings(_globalSettings);
    await Future.wait([modeFuture, saveFuture]);
  }

  Future<RepeatMode> cycleRepeatMode() async {
    final nextMode = switch (_playerManager.repeatMode) {
      RepeatMode.off => RepeatMode.once,
      RepeatMode.once => RepeatMode.forever,
      RepeatMode.forever => RepeatMode.off,
    };
    _playerManager.setRepeatMode(nextMode);
    _globalSettings = _globalSettings.copyWith(repeatMode: nextMode);
    _settings = _settings.copyWith(repeatMode: nextMode);
    await _repository.saveSettings(_globalSettings);
    notifyListeners();
    return nextMode;
  }

  Future<void> setSongAsRingtone(Song song) =>
      _setSongAsSystemSound(song, 'setRingtone');

  Future<void> setSongAsAlarm(Song song) =>
      _setSongAsSystemSound(song, 'setAlarm');

  Future<void> _setSongAsSystemSound(Song song, String method) async {
    await _systemSoundChannel.invokeMethod<void>(method, {
      'path': song.path,
      'title': song.title,
    });
  }

  Future<void> setShuffle(
    ShuffleMode mode, {
    Set<String> moods = const {},
  }) async {
    await _playerManager.setShuffleMode(mode, selectedMoods: moods);
    notifyListeners();
  }

  void setSleepAtTrackEnd(bool enabled) {
    _sleepTimer.setAtTrackEnd(enabled);
    _playerManager.setSleepAtTrackEnd(enabled);
    notifyListeners();
  }

  void setSleepTimer(Duration duration) {
    _playerManager.setSleepAtTrackEnd(false);
    _sleepTimer.start(duration);
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTimer.cancel();
    _playerManager.setSleepAtTrackEnd(false);
    notifyListeners();
  }

  void _handlePosition(Duration position) {
    _sleepTimer.onPosition(position, _playerManager.duration);
  }

  void _syncPlayerStateCheckpointTimer() {
    if (_disposed ||
        !_playerManager.isPlaying ||
        (!_appResumed && _playerManager.usesEventDrivenBackground)) {
      _playerStateCheckpointTimer?.cancel();
      _playerStateCheckpointTimer = null;
      _playerStateCheckpointInterval = null;
      return;
    }
    final interval =
        _appResumed ? const Duration(seconds: 30) : const Duration(seconds: 60);
    if (_playerStateCheckpointTimer != null &&
        _playerStateCheckpointInterval == interval) {
      return;
    }
    _playerStateCheckpointTimer?.cancel();
    _playerStateCheckpointInterval = interval;
    _playerStateCheckpointTimer = Timer.periodic(interval, (_) {
      if (_disposed || !_playerManager.isPlaying) {
        _syncPlayerStateCheckpointTimer();
        return;
      }
      unawaited(_persistPlayerState());
    });
  }

  void _handlePlaybackChange(bool playing) {
    _syncPlayerStateCheckpointTimer();
    final song = currentSong;
    if (song != null &&
        _sleepTimer.onPlaybackChanged(
          playing,
          _playerManager.position,
          song.duration,
        )) {
      _playerManager.setSleepAtTrackEnd(false);
    }
    notifyListeners();
  }

  void _queuePlayerStateSave() {
    _stateSaveTimer?.cancel();
    _stateSaveTimer = Timer(const Duration(milliseconds: 200), () {
      _stateSaveTimer = null;
      unawaited(_persistPlayerState());
    });
    if (!_disposed) notifyListeners();
  }

  Future<void> _persistPlayerState() async {
    try {
      await _repository.savePlayerState(_playerManager.playerState);
    } catch (error) {
      _error = _localizations.playerStateSaveFailure(error.toString());
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    _playerManager.setUiActive(_appResumed);
    _syncPlayerStateCheckpointTimer();
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _playerManager.flushListenTime();
      _stateSaveTimer?.cancel();
      _stateSaveTimer = null;
      unawaited(_persistPlayerState());
    }
  }

  Future<void> toggleLeastPlayedException(Song song) async {
    final current = _songsById[song.id] ?? song;
    final updated = current.copyWith(
      isLeastPlayedException: !current.isLeastPlayedException,
    );
    await _repository.setLeastPlayedException(
      current,
      updated.isLeastPlayedException,
    );
    _patchSongs([updated]);
    notifyListeners();
  }

  Future<Set<int>> disableLeastPlayedExceptions(Set<int> songIds) async {
    final updatedSongs = <Song>[];
    for (final id in songIds) {
      final song = _songsById[id];
      if (song != null && song.isLeastPlayedException) {
        updatedSongs.add(song.copyWith(isLeastPlayedException: false));
      }
    }
    if (updatedSongs.isEmpty) return const {};
    final changedIds = updatedSongs.map((song) => song.id).toSet();
    await _repository.setLeastPlayedExceptions(changedIds, false);
    _patchSongs(updatedSongs);
    _playerManager.refreshLeastPlayedCandidate();
    notifyListeners();
    return changedIds;
  }

  Future<void> restoreLeastPlayedExceptions(Set<int> songIds) async {
    final updatedSongs = <Song>[];
    for (final id in songIds) {
      final song = _songsById[id];
      if (song != null && !song.isLeastPlayedException) {
        updatedSongs.add(song.copyWith(isLeastPlayedException: true));
      }
    }
    if (updatedSongs.isEmpty) return;
    await _repository.setLeastPlayedExceptions(
      updatedSongs.map((song) => song.id).toSet(),
      true,
    );
    _patchSongs(updatedSongs);
    _playerManager.refreshLeastPlayedCandidate();
    notifyListeners();
  }

  Future<Map<int, int>> releaseBlockedSongs(
    Set<int> songIds, {
    Set<String> moods = const {},
    Map<int, Set<String>>? moodsBySong,
  }) async {
    final maxGap = _globalSettings.leastPlayedMaxGap;
    final previousCounts = <int, int>{};
    final updatedGlobalSongs = <Song>[];
    final oldOffsetsBySong = <int, Map<String, int>>{};
    final newOffsetsBySong = <int, Map<String, int>>{};
    for (final songId in songIds) {
      final song = _songsById[songId];
      if (song == null) continue;
      final songMoods = moodsBySong?[songId] ?? moods;
      final rules = songMoods.isEmpty
          ? _leastPlayedRules
          : LeastPlayedRules(_songs, moods: songMoods, maxGap: maxGap);
      if (songMoods.isEmpty) {
        final target = rules.releasePlayCounts({songId})[songId];
        if (target == null) continue;
        previousCounts[songId] = song.playCount;
        updatedGlobalSongs.add(song.copyWith(playCount: target));
        continue;
      }
      final selectedMoodNames =
          songMoods.map((mood) => mood.toLowerCase()).toSet();
      final scopedTags = song.moodTags
          .where((mood) => selectedMoodNames.contains(mood.toLowerCase()))
          .toSet();
      if (scopedTags.isEmpty) {
        final target = rules.releasePlayCounts({songId})[songId];
        if (target == null) continue;
        previousCounts[songId] = song.playCount;
        updatedGlobalSongs.add(song.copyWith(playCount: target));
        continue;
      }
      final updatedOffsets = rules.scopedReleaseTagOffsets(song, scopedTags);
      if (updatedOffsets.isEmpty) continue;
      previousCounts[songId] = song.playCount;
      oldOffsetsBySong[songId] = {
        for (final tag in updatedOffsets.keys) tag: _tagOffsetFor(song, tag),
      };
      newOffsetsBySong[songId] = updatedOffsets;
    }
    if (previousCounts.isEmpty) return const {};
    if (newOffsetsBySong.isNotEmpty) {
      await _repository.setSongTagOffsets(newOffsetsBySong);
      _patchSongs([
        for (final entry in newOffsetsBySong.entries)
          _songsById[entry.key]!.copyWith(
            tagOffsets: {
              ..._songsById[entry.key]!.tagOffsets,
              ...entry.value,
            },
          ),
      ]);
      _tagOffsetUndo[previousCounts] = oldOffsetsBySong;
    }
    if (updatedGlobalSongs.isNotEmpty) {
      await _applyPlayCountChanges(updatedGlobalSongs);
    } else {
      notifyListeners();
    }
    return previousCounts;
  }

  Future<Map<int, int>> rescueLowestSongs(
    Set<int> songIds, {
    Set<String> moods = const {},
    Map<int, Set<String>>? moodsBySong,
  }) async {
    final maxGap = _globalSettings.leastPlayedMaxGap;
    final idsByScopeKey = <String, Set<int>>{};
    final scopeByKey = <String, Set<String>>{};
    for (final songId in songIds) {
      if (!_songsById.containsKey(songId)) continue;
      final songMoods = moodsBySong?[songId] ?? moods;
      final sorted = songMoods.map((mood) => mood.toLowerCase()).toList()
        ..sort();
      final key = sorted.join('\u0000');
      idsByScopeKey.putIfAbsent(key, () => <int>{}).add(songId);
      scopeByKey.putIfAbsent(key, () => Set<String>.of(songMoods));
    }
    final previousCounts = <int, int>{};
    final updatedGlobalSongs = <Song>[];
    final oldOffsetsBySong = <int, Map<String, int>>{};
    final newOffsetsBySong = <int, Map<String, int>>{};
    for (final scopeEntry in idsByScopeKey.entries) {
      final scopeMoods = scopeByKey[scopeEntry.key]!;
      final scopeIds = scopeEntry.value;
      final rules = scopeMoods.isEmpty
          ? _leastPlayedRules
          : LeastPlayedRules(_songs, moods: scopeMoods, maxGap: maxGap);
      final rescued = rules.rescuePlayCounts(scopeIds);
      if (rescued.isEmpty) continue;
      final selectedMoodNames =
          scopeMoods.map((mood) => mood.toLowerCase()).toSet();
      for (final entry in rescued.entries) {
        final song = _songsById[entry.key]!;
        final scopedTags = scopeMoods.isEmpty
            ? const <String>{}
            : song.moodTags
                .where(
                  (mood) => selectedMoodNames.contains(mood.toLowerCase()),
                )
                .toSet();
        if (scopedTags.isEmpty) {
          previousCounts[entry.key] = song.playCount;
          updatedGlobalSongs.add(song.copyWith(playCount: entry.value));
          continue;
        }
        final updatedOffsets = rules.scopedRescueTagOffsets(
          song,
          scopedTags,
          batchSongIds: scopeIds,
        );
        if (updatedOffsets.isEmpty) continue;
        previousCounts[entry.key] = song.playCount;
        oldOffsetsBySong[entry.key] = {
          for (final tag in updatedOffsets.keys) tag: _tagOffsetFor(song, tag),
        };
        newOffsetsBySong[entry.key] = updatedOffsets;
      }
    }
    if (previousCounts.isEmpty) return const {};
    if (newOffsetsBySong.isNotEmpty) {
      await _repository.setSongTagOffsets(newOffsetsBySong);
      _patchSongs([
        for (final entry in newOffsetsBySong.entries)
          _songsById[entry.key]!.copyWith(
            tagOffsets: {
              ..._songsById[entry.key]!.tagOffsets,
              ...entry.value,
            },
          ),
      ]);
      _tagOffsetUndo[previousCounts] = oldOffsetsBySong;
    }
    if (updatedGlobalSongs.isNotEmpty) {
      await _applyPlayCountChanges(updatedGlobalSongs);
    } else {
      notifyListeners();
    }
    return previousCounts;
  }

  int _tagOffsetFor(Song song, String tagName) {
    for (final entry in song.tagOffsets.entries) {
      if (entry.key.toLowerCase() == tagName.toLowerCase()) {
        return entry.value;
      }
    }
    return 0;
  }

  Future<void> restorePlayCounts(Map<int, int> playCounts) async {
    final oldTagOffsets = _tagOffsetUndo[playCounts] ?? const {};
    final updatedSongs = <Song>[];
    for (final entry in playCounts.entries) {
      if (oldTagOffsets.containsKey(entry.key)) continue;
      final song = _songsById[entry.key];
      if (song != null) {
        updatedSongs.add(song.copyWith(playCount: entry.value));
      }
    }
    if (updatedSongs.isNotEmpty) {
      await _applyPlayCountChanges(updatedSongs);
    }
    if (oldTagOffsets.isNotEmpty) {
      await _repository.setSongTagOffsets(oldTagOffsets);
      _patchSongs([
        for (final entry in oldTagOffsets.entries)
          if (_songsById[entry.key] case final song?)
            song.copyWith(
              tagOffsets: {...song.tagOffsets, ...entry.value},
            ),
      ]);
      _tagOffsetUndo[playCounts] = null;
      notifyListeners();
    }
  }

  Future<void> _applyPlayCountChanges(List<Song> updatedSongs) async {
    final playCounts = {
      for (final song in updatedSongs) song.id: song.playCount,
    };
    await _repository.setPlayCounts(
      playCounts,
      preserveTagEffectiveCounts: true,
    );
    final adjustedSongs = [
      for (final song in updatedSongs)
        () {
          final previous = _songsById[song.id];
          if (previous == null ||
              (previous.tagOffsets.isEmpty && previous.moodTags.isEmpty) ||
              previous.playCount == song.playCount) {
            return song;
          }
          final delta = previous.playCount - song.playCount;
          final adjustedOffsets = <String, int>{
            for (final entry in previous.tagOffsets.entries)
              entry.key: entry.value + delta,
          };
          final existingLower =
              adjustedOffsets.keys.map((key) => key.toLowerCase()).toSet();
          for (final tag in previous.moodTags) {
            if (!existingLower.contains(tag.toLowerCase())) {
              adjustedOffsets[tag] = delta;
            }
          }
          return song.copyWith(tagOffsets: adjustedOffsets);
        }(),
    ];
    _patchSongs(adjustedSongs, allowPlayCountDecrease: true);
    _listenStatistics = _listenStatistics.map((row) {
      final playCount = playCounts[row['id'] as int];
      return playCount == null ? row : {...row, 'play_count': playCount};
    }).toList()
      ..sort(
        (a, b) => (b['play_count'] as int).compareTo(a['play_count'] as int),
      );
    notifyListeners();
  }

  Future<void> saveMoods(Song song, List<String> moods) async {
    await _repository.setMoods(song, moods);
    await _refreshSongIds({song.id}, refreshTags: true);
    await _reconcileMoodShuffleAfterSongTagChange();
  }

  Future<void> loadTags() async {
    _replaceTags(await _repository.loadTags());
    notifyListeners();
  }

  Future<TagItem> createTag(String name) async {
    final id = await _repository.createTag(name);
    await loadTags();
    return _tags.singleWhere((tag) => tag.id == id);
  }

  Future<void> renameTag(int id, String name) async {
    final oldName = _tags.singleWhere((tag) => tag.id == id).name;
    await _repository.renameTag(id, name);
    await loadTags();
    final newName = _tags.singleWhere((tag) => tag.id == id).name;
    _moodFilter = {
      for (final mood in _moodFilter)
        if (mood.toLowerCase() == oldName.toLowerCase()) newName else mood,
    };
    _moodFilterView = Set.unmodifiable(_moodFilter);
    _patchMoodName(oldName, newName);
    final turnedOff = await _playerManager.reconcileMoodTags(
      _tags.map((tag) => tag.name).toSet(),
      oldName: oldName,
      newName: newName,
    );
    if (turnedOff) _notice = _localizations.moodShuffleDisabled;
    notifyListeners();
  }

  Future<int> deleteTag(int id) async {
    final oldName = _tags.singleWhere((tag) => tag.id == id).name;
    final removedFromSongs = await _repository.deleteTag(id);
    await loadTags();
    _moodFilter.removeWhere(
      (mood) => mood.toLowerCase() == oldName.toLowerCase(),
    );
    _moodFilterView = Set.unmodifiable(_moodFilter);
    _patchMoodName(oldName, null);
    final turnedOff = await _playerManager.reconcileMoodTags(
      _tags.map((tag) => tag.name).toSet(),
    );
    if (turnedOff) _notice = _localizations.moodShuffleDisabled;
    notifyListeners();
    return removedFromSongs;
  }

  Future<void> setSongTags(
    Song song, {
    Set<int>? tagIds,
    Set<String>? names,
  }) async {
    final selectedIds = tagIds ?? <int>{};
    if (tagIds == null && names != null) {
      for (final name in names) {
        final matches = _tags.where(
          (tag) => name.toLowerCase() == tag.name.toLowerCase(),
        );
        if (matches.isEmpty) throw const TagException(TagError.missing);
        selectedIds.add(matches.first.id);
      }
    }
    await _repository.setSongTags(song.id, selectedIds);
    await _refreshSongIds({song.id}, refreshTags: true);
    await _reconcileMoodShuffleAfterSongTagChange();
  }

  Future<void> _reconcileMoodShuffleAfterSongTagChange() async {
    if (_playerManager.shuffleMode != ShuffleMode.mood &&
        _playerManager.shuffleMode != ShuffleMode.leastPlayedMood) {
      return;
    }
    final turnedOff = await _playerManager.reconcileMoodTags(
      _tags.map((tag) => tag.name).toSet(),
    );
    if (turnedOff) {
      _notice = _localizations.moodShuffleDisabled;
      notifyListeners();
    }
  }

  Future<void> addTagsToSongs(Set<int> songIds, Set<int> tagIds) async {
    await _repository.addTagsToSongs(songIds, tagIds);
    await _refreshSongIds(songIds, refreshTags: true);
    final turnedOff = await _playerManager.reconcileMoodTags(
      _tags.map((tag) => tag.name).toSet(),
    );
    if (turnedOff) _notice = _localizations.moodShuffleDisabled;
    notifyListeners();
  }

  Future<void> removeTagsFromSongs(Set<int> songIds, Set<int> tagIds) async {
    await _repository.removeTagsFromSongs(songIds, tagIds);
    await _refreshSongIds(songIds, refreshTags: true);
    final turnedOff = await _playerManager.reconcileMoodTags(
      _tags.map((tag) => tag.name).toSet(),
    );
    if (turnedOff) _notice = _localizations.moodShuffleDisabled;
    notifyListeners();
  }

  Future<void> toggleSongTag(Song song, TagItem tag) async {
    final selectedIds = {
      for (final item in _tags)
        if (song.moodTags.any(
          (name) => name.toLowerCase() == item.name.toLowerCase(),
        ))
          item.id,
    };
    if (!selectedIds.add(tag.id)) selectedIds.remove(tag.id);
    await setSongTags(song, tagIds: selectedIds);
  }

  Future<void> _refreshPlayCount(Song song) async {
    final existing = _songsById[song.id];
    final merged =
        existing == null ? song : existing.copyWith(playCount: song.playCount);
    _patchSongs([merged]);
    if (_listenStatistics.isNotEmpty) {
      _listenStatistics = _listenStatistics.map((row) {
        if (row['id'] as int != merged.id) return row;
        return {...row, 'play_count': merged.playCount};
      }).toList()
        ..sort(
          (a, b) => (b['play_count'] as int).compareTo(a['play_count'] as int),
        );
    }
    _stateSaveTimer?.cancel();
    _stateSaveTimer = null;
    unawaited(_persistPlayerState());
    notifyListeners();
  }

  Future<void> _refreshSongIds(
    Set<int> songIds, {
    bool refreshTags = false,
  }) async {
    _patchSongs(await _repository.loadSongsByIds(songIds));
    if (refreshTags) _replaceTags(await _repository.loadTags());
    notifyListeners();
  }

  void _patchMoodName(String oldName, String? newName) {
    final updated = <Song>[];
    for (final song in _songs) {
      if (!song.moodTags.any(
        (mood) => mood.toLowerCase() == oldName.toLowerCase(),
      )) {
        continue;
      }
      final moods = song.moodTags
          .where((mood) => mood.toLowerCase() != oldName.toLowerCase())
          .toList();
      if (newName != null) moods.add(newName);
      final updatedOffsets = <String, int>{};
      for (final entry in song.tagOffsets.entries) {
        if (entry.key.toLowerCase() == oldName.toLowerCase()) {
          if (newName != null) updatedOffsets[newName] = entry.value;
        } else {
          updatedOffsets[entry.key] = entry.value;
        }
      }
      updated.add(song.copyWith(moodTags: moods, tagOffsets: updatedOffsets));
    }
    _patchSongs(updated);
  }

  void _patchSongs(
    Iterable<Song> updates, {
    bool allowPlayCountDecrease = false,
  }) {
    final changed = <Song>[];
    for (final song in updates) {
      final index = _songIndexById[song.id];
      final previous = _songsById[song.id];
      if (index == null || previous == null) continue;
      final patchedSong =
          (!allowPlayCountDecrease && song.playCount < previous.playCount)
              ? song.copyWith(playCount: previous.playCount)
              : song;
      if (previous.title != song.title ||
          previous.artist != song.artist ||
          !listEquals(previous.moodTags, song.moodTags)) {
        _normalizedSongSearchCache.remove(song.id);
      }
      _songs[index] = patchedSong;
      _songsById[song.id] = patchedSong;
      changed.add(patchedSong);
    }
    if (changed.isNotEmpty) {
      _songsRevision++;
      _rebuildLeastPlayedRules();
    }
    _songsView = List.unmodifiable(_songs);
    _invalidateVisibleSongs();
    _playerManager.updateSongs(changed);
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _searchTimer?.cancel();
    _stateSaveTimer?.cancel();
    _playerStateCheckpointTimer?.cancel();
    unawaited(_persistPlayerState());
    unawaited(_playingSubscription.cancel());
    unawaited(_songSubscription.cancel());
    unawaited(_positionSubscription.cancel());
    _sleepTimer.dispose();
    unawaited(_audioFocusCoordinator?.dispose());
    unawaited(_playerManager.dispose());
    _scrubbingNotifier.dispose();
    super.dispose();
  }

  void _replaceSongs(List<Song> songs) {
    _songs = songs;
    _songsView = List.unmodifiable(_songs);
    _songsById = {for (final song in songs) song.id: song};
    _songIndexById = {
      for (var index = 0; index < songs.length; index++) songs[index].id: index,
    };
    _songsRevision++;
    _rebuildLeastPlayedRules();
    _normalizedSongSearchCache.clear();
    _invalidateVisibleSongs();
  }

  void _rebuildLeastPlayedRules() {
    _leastPlayedRules = LeastPlayedRules(
      _songs,
      maxGap: _globalSettings.leastPlayedMaxGap,
    );
    _totalLeastPlayedWeight = _leastPlayedRules.totalWeight();
    _cachedMoodRules = null;
  }

  void _replaceTags(List<TagItem> tags) {
    _tags = tags;
    _tagsView = List.unmodifiable(tags);
  }

  void _invalidateVisibleSongs() {
    _visibleSongsCache = null;
  }
}
