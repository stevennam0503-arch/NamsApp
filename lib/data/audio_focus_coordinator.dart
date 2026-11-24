import 'dart:async';

import 'package:audio_session/audio_session.dart';

class AudioFocusCoordinator {
  AudioFocusCoordinator({
    required Stream<AudioInterruptionEvent> interruptions,
    required Stream<void> becomingNoisy,
    required bool Function() isPlaying,
    required Future<void> Function() pause,
    Future<void> Function()? pauseTransient,
    required Future<void> Function() play,
    required this.onError,
    DateTime Function()? clock,
  })  : _isPlaying = isPlaying,
        _pause = pause,
        _pauseTransient = pauseTransient ?? pause,
        _play = play,
        _clock = clock ?? DateTime.now {
    _interruptionSubscription = interruptions.listen(_handleInterruption);
    _noisySubscription = becomingNoisy.listen((_) {
      final shouldPause = _isPlaying() || _pausedByInterruption;
      cancelPendingResume();
      if (shouldPause) _run(_pause);
    });
  }

  final bool Function() _isPlaying;
  final Future<void> Function() _pause;
  final Future<void> Function() _pauseTransient;
  final Future<void> Function() _play;
  final DateTime Function() _clock;
  final void Function(Object error) onError;
  late final StreamSubscription<AudioInterruptionEvent>
      _interruptionSubscription;
  late final StreamSubscription<void> _noisySubscription;
  bool _resumeAfterInterruption = false;
  bool _pausedByInterruption = false;
  DateTime? _interruptionStartedAt;

  void cancelPendingResume() {
    _resumeAfterInterruption = false;
    _pausedByInterruption = false;
    _interruptionStartedAt = null;
  }

  void _handleInterruption(AudioInterruptionEvent event) {
    if (event.begin) {
      switch (event.type) {
        case AudioInterruptionType.duck:
          // Keep playing quietly during ducking notifications without losing focus.
          return;
        case AudioInterruptionType.pause:
          // Transient loss (AUDIOFOCUS_LOSS_TRANSIENT): pause playback WITHOUT
          // abandoning audio focus so Android delivers AUDIOFOCUS_GAIN when done.
          final wasPlaying = _isPlaying();
          if (wasPlaying || _pausedByInterruption) {
            _interruptionStartedAt = _clock();
            _resumeAfterInterruption = true;
            _pausedByInterruption = true;
            if (wasPlaying) _run(_pauseTransient);
          } else {
            cancelPendingResume();
          }
        case AudioInterruptionType.unknown:
          // Permanent loss (AUDIOFOCUS_LOSS): another media app took ownership.
          // Pause and do not auto-resume.
          final shouldPause = _isPlaying() || _pausedByInterruption;
          cancelPendingResume();
          if (shouldPause) _run(_pause);
      }
    } else {
      final shouldResume = _resumeAfterInterruption;
      final pausedByUs = _pausedByInterruption;
      final startedAt = _interruptionStartedAt;
      cancelPendingResume();
      // Resume even if AUDIOFOCUS_GAIN arrives before the async transient pause
      // finishes flipping `_isPlaying()` to false (queued after pause in PlayerManager).
      if (shouldResume &&
          (pausedByUs || !_isPlaying()) &&
          startedAt != null &&
          _clock().difference(startedAt) <= const Duration(minutes: 5)) {
        _run(_play);
      }
    }
  }

  void _run(Future<void> Function() action) {
    unawaited(action().catchError((Object error) => onError(error)));
  }

  Future<void> dispose() async {
    await _interruptionSubscription.cancel();
    await _noisySubscription.cancel();
  }
}
