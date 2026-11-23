import 'dart:async';
import 'dart:developer' as developer;

import 'package:audio_service/audio_service.dart';

import 'artwork_cache.dart';
import '../domain/song.dart';
import 'player_manager.dart';

class PulseAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  PulseAudioHandler(
    this._playerManager, {
    this.onExternalCommand,
    Duration dormantAfter = const Duration(minutes: 5),
  }) : _dormantAfter = dormantAfter {
    _playerManager.onQueueChanged = _onQueueChanged;
    _playerManager.onSongChanged = _onSongChanged;
    _playerManager.onPositionDiscontinuity =
        () => _publishPlaybackState(force: true);
    final previousOnPlayingChanged = _playerManager.onPlayingChanged;
    _playerManager.onPlayingChanged = (playing) {
      previousOnPlayingChanged?.call(playing);
      _onPlayingChanged(playing);
    };
    _onQueueChanged(_playerManager.queue, _playerManager.queueIndex);
    _onSongChanged(_playerManager.currentSong);
    _publishPlaybackState();
  }

  static const int maxMediaSessionQueueItems = 100;

  final PlayerManager _playerManager;
  final Duration _dormantAfter;
  final void Function()? onExternalCommand;
  List<Song> _lastQueueSongs = const [];
  int _queueWindowOffset = 0;
  Map<int, ({Song song, MediaItem item})> _queueMediaItems = {};
  Timer? _dormancyTimer;
  bool _dormant = true;
  String? _lastPublishedSongKey;
  String? _lastPublishedMediaKey;
  String? _inFlightMediaSongKey;
  (
    int?,
    bool,
    AudioProcessingState,
    double,
    int,
    int,
    int?
  )? _lastPlaybackSignature;
  DateTime? _lastPlaybackPublishedAt;

  @override
  Future<void> play() {
    _logExternalCommand('play');
    onExternalCommand?.call();
    if (_playerManager.currentSong == null || _dormant) {
      developer.log(
        '${DateTime.now()} ignored external play',
        name: 'NamsApp.MediaSession',
      );
      return Future<void>.value();
    }
    return _playerManager.play();
  }

  @override
  Future<void> pause() {
    _logExternalCommand('pause');
    onExternalCommand?.call();
    return _playerManager.pause();
  }

  @override
  Future<void> stop() async {
    _logExternalCommand('stop');
    onExternalCommand?.call();
    _dormancyTimer?.cancel();
    _dormancyTimer = null;
    try {
      await _playerManager.stop();
    } finally {
      _dormancyTimer?.cancel();
      _dormancyTimer = null;
      _dormant = true;
      _lastPublishedSongKey = null;
      _lastPublishedMediaKey = null;
      _inFlightMediaSongKey = null;
      await super.stop();
      _publishPlaybackState(idle: true, force: true);
    }
  }

  @override
  Future<void> click([MediaButton button = MediaButton.media]) {
    _logExternalCommand('click $button');
    return super.click(button);
  }

  @override
  Future<void> onTaskRemoved() async {
    _dormancyTimer?.cancel();
    _dormancyTimer = null;
    try {
      await _playerManager.shutdownForTaskRemoval();
    } finally {
      _dormancyTimer?.cancel();
      _dormancyTimer = null;
      _dormant = true;
      _lastPublishedSongKey = null;
      _lastPublishedMediaKey = null;
      _inFlightMediaSongKey = null;
      await super.stop();
      _publishPlaybackState(idle: true, force: true);
    }
  }

  @override
  Future<void> seek(Duration position) => _playerManager.seek(position);

  @override
  Future<void> skipToNext() =>
      _runExternalSkip('skipToNext', _playerManager.next);

  @override
  Future<void> skipToPrevious() =>
      _runExternalSkip('skipToPrevious', _playerManager.previous);

  @override
  Future<void> skipToQueueItem(int index) => _runExternalSkip(
        'skipToQueueItem',
        () => _playerManager.skipToQueueItem(index + _queueWindowOffset),
      );

  Future<void> _runExternalSkip(
    String command,
    Future<void> Function() action,
  ) {
    _logExternalCommand(command);
    onExternalCommand?.call();
    if (_dormant) {
      developer.log(
        '${DateTime.now()} ignored external $command',
        name: 'NamsApp.MediaSession',
      );
      return Future<void>.value();
    }
    return action();
  }

  void _logExternalCommand(String command) {
    developer.log(
      '${DateTime.now()} external $command',
      name: 'NamsApp.MediaSession',
    );
  }

  void _onPlayingChanged(bool playing) {
    _dormancyTimer?.cancel();
    _dormancyTimer = null;
    if (playing) {
      if (_dormant) {
        _dormant = false;
        final song = _playerManager.currentSong;
        if (song != null) unawaited(_publishMediaItem(song, force: true));
      }
    } else if (!_dormant && _playerManager.currentSong != null) {
      _dormancyTimer = Timer(_dormantAfter, () {
        _dormancyTimer = null;
        if (_playerManager.isPlaying || _dormant) return;
        _dormant = true;
        _lastPublishedSongKey = null;
        _lastPublishedMediaKey = null;
        _publishPlaybackState(force: true);
      });
    }
    _publishPlaybackState();
  }

  void _onQueueChanged(List<Song> songs, int index) {
    final int windowStart;
    final int windowEnd;
    if (songs.length <= maxMediaSessionQueueItems) {
      windowStart = 0;
      windowEnd = songs.length;
    } else {
      final anchor = index >= 0 && index < songs.length ? index : 0;
      final half = maxMediaSessionQueueItems ~/ 2;
      final maxStart = songs.length - maxMediaSessionQueueItems;
      windowStart = (anchor - half).clamp(0, maxStart).toInt();
      windowEnd = windowStart + maxMediaSessionQueueItems;
    }
    final windowedSongs = songs.sublist(windowStart, windowEnd);
    var sameQueue = _queueWindowOffset == windowStart &&
        windowedSongs.length == _lastQueueSongs.length;
    for (var i = 0; sameQueue && i < windowedSongs.length; i++) {
      sameQueue = identical(windowedSongs[i], _lastQueueSongs[i]);
    }
    if (!sameQueue) {
      final nextQueueItems = <MediaItem>[];
      final nextQueueMediaItems = <int, ({Song song, MediaItem item})>{};
      for (final song in windowedSongs) {
        final cached = _queueMediaItems[song.id];
        final item = cached != null && identical(cached.song, song)
            ? cached.item
            : _toMediaItem(song);
        nextQueueItems.add(item);
        nextQueueMediaItems[song.id] = (song: song, item: item);
      }
      _queueWindowOffset = windowStart;
      _lastQueueSongs = List<Song>.of(windowedSongs, growable: false);
      _queueMediaItems = nextQueueMediaItems;
      queue.add(nextQueueItems);
    }
    if (index >= 0 && index < songs.length) {
      unawaited(_publishMediaItem(songs[index]));
    }
    _publishPlaybackState();
  }

  void _onSongChanged(Song? song) {
    if (song == null) {
      _lastPublishedSongKey = null;
      _lastPublishedMediaKey = null;
      _inFlightMediaSongKey = null;
      if (mediaItem.valueOrNull != null) {
        mediaItem.add(null);
      }
    } else {
      unawaited(_publishMediaItem(song));
    }
    _publishPlaybackState();
  }

  String _songMediaKey(Song song) =>
      '${song.id}|${song.title}|${song.artist}|${song.album}|${song.durationMs}|'
      '${song.path}|${song.fileModifiedMs}|${song.fileSizeBytes}';

  Future<void> _publishMediaItem(Song song, {bool force = false}) async {
    final songKey = _songMediaKey(song);
    if (!force &&
        _lastPublishedSongKey == songKey &&
        _lastPublishedMediaKey != null &&
        mediaItem.valueOrNull?.id == song.id.toString()) {
      return;
    }
    if (!force && _inFlightMediaSongKey == songKey) {
      return;
    }
    _inFlightMediaSongKey = songKey;
    try {
      final artworkUri = await ArtworkCache.mediaItemUri(song);
      if (_playerManager.currentSong?.id != song.id) return;
      final mediaKey = '$songKey|${artworkUri ?? ''}';
      if (!force &&
          _lastPublishedMediaKey == mediaKey &&
          mediaItem.valueOrNull?.id == song.id.toString()) {
        return;
      }
      _lastPublishedSongKey = songKey;
      _lastPublishedMediaKey = mediaKey;
      mediaItem.add(_toMediaItem(song, artworkUri: artworkUri));
    } on Object catch (_) {
      if (_playerManager.currentSong?.id == song.id) {
        final mediaKey = '$songKey|';
        if (!force &&
            _lastPublishedMediaKey == mediaKey &&
            mediaItem.valueOrNull?.id == song.id.toString()) {
          return;
        }
        _lastPublishedSongKey = songKey;
        _lastPublishedMediaKey = mediaKey;
        mediaItem.add(_toMediaItem(song));
      }
    } finally {
      if (_inFlightMediaSongKey == songKey) {
        _inFlightMediaSongKey = null;
      }
    }
  }

  MediaItem _toMediaItem(Song song, {Uri? artworkUri}) => MediaItem(
        id: song.id.toString(),
        title: song.title,
        artist: song.artist,
        album: song.album,
        duration: song.duration,
        artUri: artworkUri,
        extras: {'path': song.path},
      );

  void _publishPlaybackState({bool idle = false, bool force = false}) {
    final isPlaying = !idle && !_dormant && _playerManager.isPlaying;
    final queueIndex = _playerManager.queueIndex;
    final queueLength = _playerManager.queueLength;
    final resolvedQueueIndex = queueIndex >= 0 && queueIndex < queueLength
        ? queueIndex
        : _playerManager.queue.indexWhere(
            (song) => song.id == _playerManager.currentSong?.id,
          );
    final windowedQueueIndex = resolvedQueueIndex >= _queueWindowOffset &&
            resolvedQueueIndex < _queueWindowOffset + _lastQueueSongs.length
        ? resolvedQueueIndex - _queueWindowOffset
        : null;
    final processingState =
        idle || _dormant || _playerManager.currentSong == null
            ? AudioProcessingState.idle
            : AudioProcessingState.ready;
    final speed = _playerManager.playbackSpeed;
    final position = _playerManager.position;
    final duration = _playerManager.duration;
    final now = DateTime.now();
    final signature = (
      _playerManager.currentSong?.id,
      isPlaying,
      processingState,
      speed,
      position.inMilliseconds,
      duration.inMilliseconds,
      windowedQueueIndex,
    );
    final isFreshDuplicate = _lastPlaybackPublishedAt != null &&
        now.difference(_lastPlaybackPublishedAt!).abs() <
            const Duration(milliseconds: 250);
    if (!force &&
        _lastPlaybackSignature == signature &&
        (!isPlaying || isFreshDuplicate)) {
      return;
    }
    _lastPlaybackSignature = signature;
    _lastPlaybackPublishedAt = now;
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          isPlaying ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: processingState,
        playing: isPlaying,
        speed: speed,
        updatePosition: position,
        updateTime: now,
        bufferedPosition: duration,
        queueIndex: windowedQueueIndex,
      ),
    );
  }
}
