import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';

import '../core/app_constants.dart';
import '../data/audio_focus_coordinator.dart';
import '../data/media_scanner.dart';
import '../data/player_manager.dart';
import '../data/pulse_audio_handler.dart';
import '../data/song_database.dart';
import '../data/song_repository.dart';
import '../domain/sleep_timer.dart';
import '../domain/app_settings.dart';
import '../domain/shuffle_algorithms.dart';
import '../domain/shuffle_mode.dart';
import '../domain/song.dart';
import '../domain/spatial_audio.dart';
import '../domain/tag_item.dart';
import '../domain/repeat_mode.dart';
import '../domain/user_playlist.dart';
import '../l10n/app_localizations.dart';

enum LibraryTab { all, mostPlayed, moods, folders, albums, artists }

class MusicController extends ChangeNotifier with WidgetsBindingObserver {
  MusicController() {
    WidgetsBinding.instance.addObserver(this);
    _repository = SongRepository(SongDatabase(), MediaScanner());
    _playerManager = PlayerManager(_repository);
    _playerManager.onStateChanged = _queuePlayerStateSave;
    _playerManager.onPlaybackError = (song, error) {
      _error = _localizations.cannotPlay(song.title, error.toString());
      notifyListeners();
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
      _sleepTimer.dispose();
      _playerManager.setSleepAtTrackEnd(false);
    };
    _playerManager.onPlayCountChanged = _refreshPlayCount;
    _playerManager.onPlayCountError = (song, error) {
      _error = _localizations.playCountUpdateFailure(error.toString());
      notifyListeners();
    };
    _playingSubscription =
        _playerManager.playingStream.listen(_handlePlaybackChange);
    _songSubscription =
        _playerManager.songStream.listen((_) => notifyListeners());
    _positionSubscription =
        _playerManager.positionStream.listen(_handlePosition);
  }

  late final StreamSubscription<bool> _playingSubscription;
  late final StreamSubscription<Song?> _songSubscription;
  late final StreamSubscription<Duration> _positionSubscription;
  late final SongRepository _repository;
  late final PlayerManager _playerManager;
  List<Song> _songs = [];
  List<Song> _songsView = const [];
  Map<int, Song> _songsById = {};
  Map<int, int> _songIndexById = {};
  bool _loading = false;
  bool _disposed = false;
  String? _error;
  String _searchQuery = '';
  String _searchInput = '';
  AppSettings _settings = const AppSettings();
  List<UserPlaylist> _playlists = [];
  List<TagItem> _tags = [];
  List<TagItem> _tagsView = const [];
  List<Map<String, Object?>> _listenStatistics = [];
  List<Map<String, Object?>> _dailyListenStatistics = [];
  Color? _albumArtSeedColor;
  Timer? _searchTimer;
  LibraryTab _tab = LibraryTab.all;
  Set<String> _moodFilter = {};
  Set<String> _moodFilterView = const {};
  List<Song>? _visibleSongsCache;
  final Map<int, String> _normalizedSongSearchCache = {};
  double _totalLeastPlayedWeight = 0;
  late final SleepTimer _sleepTimer;
  Timer? _stateSaveTimer;
  AudioHandler? _audioHandler;
  static const _systemSoundChannel =
      MethodChannel('com.example.eight_d_pulse_player/system_sounds');
  AudioFocusCoordinator? _audioFocusCoordinator;
  String? _audioError;
  String? _notice;

  AppLocalizations get _localizations {
    final languageCode = _settings.languageCode == 'system'
        ? WidgetsBinding.instance.platformDispatcher.locale.languageCode
        : _settings.languageCode;
    return lookupAppLocalizations(Locale(languageCode == 'vi' ? 'vi' : 'en'));
  }

  List<Song> get songs => _songsView;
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

  ShuffleMode get shuffleMode => _playerManager.shuffleMode;
  RepeatMode get repeatMode => _playerManager.repeatMode;
  AudioHandler? get audioHandler => _audioHandler;
  String? get audioError => _audioError;
  bool get isEightDEnabled => _playerManager.isEightDEnabled;
  bool get isLiveSpaceEnabled => _playerManager.isLiveSpaceEnabled;
  bool get isPlaying => _playerManager.isPlaying;
  String get searchInput => _searchInput;
  AppSettings get settings => _settings;
  List<UserPlaylist> get playlists => List.unmodifiable(_playlists);
  List<TagItem> get tags => _tagsView;
  List<Map<String, Object?>> get listenStatistics =>
      List.unmodifiable(_listenStatistics);
  List<Map<String, Object?>> get dailyListenStatistics =>
      List.unmodifiable(_dailyListenStatistics);
  Color? get albumArtSeedColor => _albumArtSeedColor;
  List<Song> get queue => _playerManager.queue;
  String? takeNotice() {
    final notice = _notice;
    _notice = null;
    return notice;
  }

  String _normalizedSongSearchText(Song song) {
    final cached = _normalizedSongSearchCache[song.id];
    if (cached != null) return cached;
    final value = normalizeVietnameseSearch(
      '${song.title} ${song.artist} ${song.album} ${song.moodTags.join(' ')}',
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
      LibraryTab.moods => _songs.where((song) {
          if (song.moodTags.isEmpty) return false;
          return _moodFilter.isEmpty || song.moodTags.any(_moodFilter.contains);
        }).toList(),
      LibraryTab.folders => _songs.toList()
        ..sort((a, b) => a.path.compareTo(b.path)),
      LibraryTab.albums => _songs.toList()
        ..sort((a, b) => a.album.compareTo(b.album)),
      LibraryTab.artists => _songs.toList()
        ..sort((a, b) => a.artist.compareTo(b.artist)),
      LibraryTab.all => _songs,
    };
    final query = normalizeVietnameseSearch(_searchQuery);
    if (query.isNotEmpty) {
      result = result
          .where((song) {
            final normalizedText = _normalizedSongSearchText(song);
            return normalizedText.contains(query);
          })
          .toList(growable: false);
    }
    _visibleSongsCache = List.unmodifiable(result);
    return _visibleSongsCache!;
  }

  double leastPlayedSelectionProbabilityFor(Song song) =>
      leastPlayedSelectionProbabilityWithTotal(song, _totalLeastPlayedWeight);

  Future<void> initializeAudioService() async {
    _audioError = null;
    try {
      await _playerManager.initialize();
      await _playerManager.setSpatialSettings(
        rotationSeconds: _settings.orbitSpeedSeconds,
        radius: _settings.orbitRadius,
        outputProfile: _settings.outputProfile,
        pattern: _settings.spatialPattern,
        depth: _settings.spatialDepth,
        warmthDb: _settings.warmth,
        panWidth: _settings.panWidth,
        carSeatPosition: _settings.carSeatPosition,
        liveSpaceWidth: _settings.liveSpaceWidth,
        liveSpaceDepth: _settings.liveSpaceDepth,
        liveSpaceSpeed: _settings.liveSpaceSpeed,
        liveSpacePreset: _settings.liveSpacePreset,
      );
      await _playerManager.setSpatialMode(
        eightDEnabled: _settings.eightDEnabled,
        liveSpaceEnabled: _settings.liveSpaceEnabled,
      );
      await _playerManager.setCrossfadeDuration(
        Duration(seconds: _settings.crossfadeSeconds),
      );
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      await _audioFocusCoordinator?.dispose();
      _audioFocusCoordinator = AudioFocusCoordinator(
        interruptions: session.interruptionEventStream,
        becomingNoisy: session.becomingNoisyEventStream,
        isPlaying: () => _playerManager.isPlaying,
        pause: _playerManager.pauseAndReleaseAudio,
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
        builder: () => PulseAudioHandler(_playerManager),
        config: const AudioServiceConfig(
          androidNotificationChannelId: audioNotificationChannelId,
          androidNotificationChannelName: audioNotificationChannelName,
          androidNotificationOngoing: true,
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
      _replaceSongs(await _repository.loadSongs());
      _replaceTags(await _repository.loadTags());
      await _playerManager.setCatalog(_songs);
      _playerManager.restorePlayerState(
        await _repository.loadPlayerState(),
        availableMoods: _tags.map((tag) => tag.name).toSet(),
      );
      _settings = await _repository.loadSettings();
      _playerManager.setRepeatMode(_settings.repeatMode);
      await _playerManager.setSpatialSettings(
        rotationSeconds: _settings.orbitSpeedSeconds,
        radius: _settings.orbitRadius,
        outputProfile: _settings.outputProfile,
        pattern: _settings.spatialPattern,
        depth: _settings.spatialDepth,
        warmthDb: _settings.warmth,
        panWidth: _settings.panWidth,
        carSeatPosition: _settings.carSeatPosition,
        liveSpaceWidth: _settings.liveSpaceWidth,
        liveSpaceDepth: _settings.liveSpaceDepth,
        liveSpaceSpeed: _settings.liveSpaceSpeed,
        liveSpacePreset: _settings.liveSpacePreset,
      );
      await _playerManager.setCrossfadeDuration(
        Duration(seconds: _settings.crossfadeSeconds),
      );
      await _playerManager.setSpatialMode(
        eightDEnabled: _settings.eightDEnabled,
        liveSpaceEnabled: _settings.liveSpaceEnabled,
      );
      _playlists = await _repository.loadPlaylists();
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

  Future<void> updateSettings(AppSettings value) async {
    if (value.minimumDurationSeconds < 0 ||
        value.minimumDurationSeconds > 3600) {
      throw ArgumentError.value(
        value.minimumDurationSeconds,
        'minimumDurationSeconds',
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
        normalized.liveSpaceSpeed < 0.75 ||
        normalized.liveSpaceSpeed > 1.25 ||
        normalized.crossfadeSeconds < 0 ||
        normalized.crossfadeSeconds > 12) {
      throw ArgumentError('Audio settings are outside supported limits.');
    }
    _settings = normalized;
    await _repository.saveSettings(normalized);
    await _playerManager.setSpatialSettings(
      rotationSeconds: normalized.orbitSpeedSeconds,
      radius: normalized.orbitRadius,
      outputProfile: normalized.outputProfile,
      pattern: normalized.spatialPattern,
      depth: normalized.spatialDepth,
      warmthDb: normalized.warmth,
      panWidth: normalized.panWidth,
      carSeatPosition: normalized.carSeatPosition,
      liveSpaceWidth: normalized.liveSpaceWidth,
      liveSpaceDepth: normalized.liveSpaceDepth,
      liveSpaceSpeed: normalized.liveSpaceSpeed,
      liveSpacePreset: normalized.liveSpacePreset,
    );
    await _playerManager.setSpatialMode(
      eightDEnabled: normalized.eightDEnabled,
      liveSpaceEnabled: normalized.liveSpaceEnabled,
    );
    await _playerManager.setCrossfadeDuration(
      Duration(seconds: normalized.crossfadeSeconds),
    );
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

  void setAlbumArtSeedColor(Color color) {
    if (_albumArtSeedColor == color) return;
    _albumArtSeedColor = color;
    notifyListeners();
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) =>
      _playerManager.reorderQueue(oldIndex, newIndex);

  Future<void> removeFromQueue(int index) =>
      _playerManager.removeFromQueue(index);

  Future<void> playNext(Song song) => _playerManager.playNext(song);

  Future<void> playQueue() => _playerManager.playQueue();

  void selectTab(LibraryTab tab, {Set<String> moodFilter = const {}}) {
    _tab = tab;
    _moodFilter = tab == LibraryTab.moods ? Set.of(moodFilter) : {};
    _moodFilterView = Set.unmodifiable(_moodFilter);
    _invalidateVisibleSongs();
    notifyListeners();
  }

  Future<void> play(Song song) async {
    await _playerManager.playSong(song, playlist: visibleSongs);
    notifyListeners();
  }

  Future<void> addSongToPlaylist(UserPlaylist playlist, Song song) async {
    final songs = [...playlist.songs];
    if (songs.any((existing) => existing.id == song.id)) return;
    songs.add(song);
    await savePlaylist(playlist, songs);
  }

  Future<void> next() => _playerManager.next();
  Future<void> previous() => _playerManager.previous();
  Future<void> seek(Duration position) => _playerManager.seek(position);
  Future<void> togglePlayback() {
    _audioFocusCoordinator?.cancelPendingResume();
    return _playerManager.togglePlayback();
  }

  Future<void> toggleEightD(bool enabled) async {
    final updated = _settings.copyWith(
      eightDEnabled: enabled,
      liveSpaceEnabled: enabled ? false : _settings.liveSpaceEnabled,
    );
    _settings = updated;
    notifyListeners();
    await _playerManager.setSpatialMode(
      eightDEnabled: updated.eightDEnabled,
      liveSpaceEnabled: updated.liveSpaceEnabled,
    );
    await _repository.saveSettings(updated);
  }

  Future<void> toggleLiveSpace(bool enabled) async {
    final updated = _settings.copyWith(
      eightDEnabled: enabled ? false : _settings.eightDEnabled,
      liveSpaceEnabled: enabled,
    );
    _settings = updated;
    notifyListeners();
    await _playerManager.setSpatialMode(
      eightDEnabled: updated.eightDEnabled,
      liveSpaceEnabled: updated.liveSpaceEnabled,
    );
    await _repository.saveSettings(updated);
  }

  Future<RepeatMode> cycleRepeatMode() async {
    final nextMode = switch (_playerManager.repeatMode) {
      RepeatMode.off => RepeatMode.once,
      RepeatMode.once => RepeatMode.forever,
      RepeatMode.forever => RepeatMode.off,
    };
    _playerManager.setRepeatMode(nextMode);
    _settings = _settings.copyWith(repeatMode: nextMode);
    await _repository.saveSettings(_settings);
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

  void _handlePlaybackChange(bool playing) {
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
    _playerManager.setUiActive(state == AppLifecycleState.resumed);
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

  Future<void> saveMoods(Song song, List<String> moods) async {
    await _repository.setMoods(song, moods);
    await _refreshSongIds({song.id}, refreshTags: true);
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
    _patchSongs([song]);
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
      updated.add(song.copyWith(moodTags: moods));
    }
    _patchSongs(updated);
  }

  void _patchSongs(Iterable<Song> updates) {
    final changed = <Song>[];
    var totalWeight = _totalLeastPlayedWeight;
    for (final song in updates) {
      final index = _songIndexById[song.id];
      final previous = _songsById[song.id];
      if (index == null || previous == null) continue;
      totalWeight -= leastPlayedWeight(previous);
      totalWeight += leastPlayedWeight(song);
      _songs[index] = song;
      _songsById[song.id] = song;
      changed.add(song);
    }
    _totalLeastPlayedWeight = totalWeight;
    _songsView = List.unmodifiable(_songs);
    _normalizedSongSearchCache.clear();
    _invalidateVisibleSongs();
    _playerManager.updateSongs(changed);
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _searchTimer?.cancel();
    _stateSaveTimer?.cancel();
    unawaited(_persistPlayerState());
    unawaited(_playingSubscription.cancel());
    unawaited(_songSubscription.cancel());
    unawaited(_positionSubscription.cancel());
    _sleepTimer.dispose();
    unawaited(_audioFocusCoordinator?.dispose());
    unawaited(_playerManager.dispose());
    super.dispose();
  }

  void _replaceSongs(List<Song> songs) {
    _songs = songs;
    _songsView = List.unmodifiable(_songs);
    _songsById = {for (final song in songs) song.id: song};
    _songIndexById = {
      for (var index = 0; index < songs.length; index++) songs[index].id: index,
    };
    _totalLeastPlayedWeight =
        songs.fold<double>(0, (sum, song) => sum + leastPlayedWeight(song));
    _normalizedSongSearchCache.clear();
    _invalidateVisibleSongs();
  }

  void _replaceTags(List<TagItem> tags) {
    _tags = tags;
    _tagsView = List.unmodifiable(tags);
  }

  void _invalidateVisibleSongs() {
    _visibleSongsCache = null;
  }
}
