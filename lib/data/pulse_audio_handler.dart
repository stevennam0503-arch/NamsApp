import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';

import 'artwork_cache.dart';
import '../domain/song.dart';
import 'player_manager.dart';

class PulseAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  PulseAudioHandler(this._playerManager) {
    _playerManager.onQueueChanged = _onQueueChanged;
    _playerManager.onSongChanged = _onSongChanged;
    _playerManager.onPositionDiscontinuity = _publishPlaybackState;
    _playerManager.onPlayingChanged = (_) {
      _publishPlaybackState();
    };
    _onQueueChanged(_playerManager.queue, -1);
    _onSongChanged(_playerManager.currentSong);
    _publishPlaybackState();
  }

  final PlayerManager _playerManager;
  List<String> _queueSongIds = const [];

  @override
  Future<void> play() => _playerManager.play();

  @override
  Future<void> pause() => _playerManager.pause();

  @override
  Future<void> stop() async {
    await _playerManager.stop();
    await super.stop();
    _publishPlaybackState(idle: true);
  }

  @override
  Future<void> onTaskRemoved() async {
    try {
      await _playerManager.shutdownForTaskRemoval();
    } finally {
      await super.stop();
      _publishPlaybackState(idle: true);
    }
  }

  @override
  Future<void> seek(Duration position) => _playerManager.seek(position);

  @override
  Future<void> skipToNext() => _playerManager.next();

  @override
  Future<void> skipToPrevious() => _playerManager.previous();

  @override
  Future<void> skipToQueueItem(int index) =>
      _playerManager.skipToQueueItem(index);

  void _onQueueChanged(List<Song> songs, int index) {
    final songIds = songs.map((song) => song.id.toString()).toList();
    if (!listEquals(songIds, _queueSongIds)) {
      _queueSongIds = songIds;
      queue.add(songs.map(_toMediaItem).toList(growable: false));
    }
    if (index >= 0 && index < songs.length) {
      unawaited(_publishMediaItem(songs[index]));
    }
    _publishPlaybackState();
  }

  void _onSongChanged(Song? song) {
    if (song == null) {
      mediaItem.add(null);
    } else {
      unawaited(_publishMediaItem(song));
    }
    _publishPlaybackState();
  }

  Future<void> _publishMediaItem(Song song) async {
    try {
      final artworkUri = await ArtworkCache.mediaItemUri(song);
      if (_playerManager.currentSong?.id != song.id) return;
      mediaItem.add(_toMediaItem(song, artworkUri: artworkUri));
    } on Object catch (_) {
      if (_playerManager.currentSong?.id == song.id) {
        mediaItem.add(_toMediaItem(song));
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

  void _publishPlaybackState({bool idle = false}) {
    final isPlaying = !idle && _playerManager.isPlaying;
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          isPlaying ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: idle || _playerManager.currentSong == null
            ? AudioProcessingState.idle
            : AudioProcessingState.ready,
        playing: isPlaying,
        speed: _playerManager.playbackSpeed,
        updatePosition: _playerManager.position,
        updateTime: DateTime.now(),
        bufferedPosition: _playerManager.duration,
        queueIndex: _playerManager.queue.indexWhere(
          (song) => song.id == _playerManager.currentSong?.id,
        ),
      ),
    );
  }
}
