import 'dart:async';

import 'package:audio_session/audio_session.dart';

class AudioFocusCoordinator {
  AudioFocusCoordinator({
    required Stream<AudioInterruptionEvent> interruptions,
    required Stream<void> becomingNoisy,
    required bool Function() isPlaying,
    required Future<void> Function() pause,
    required Future<void> Function() play,
    required this.onError,
    DateTime Function()? clock,
  })  : _isPlaying = isPlaying,
        _pause = pause,
        _play = play,
        _clock = clock ?? DateTime.now {
    _interruptionSubscription = interruptions.listen(_handleInterruption);
    _noisySubscription = becomingNoisy.listen((_) {
      cancelPendingResume();
      if (_isPlaying()) _run(_pause);
    });
  }

  final bool Function() _isPlaying;
  final Future<void> Function() _pause;
  final Future<void> Function() _play;
  final DateTime Function() _clock;
  final void Function(Object error) onError;
  late final StreamSubscription<AudioInterruptionEvent>
      _interruptionSubscription;
  late final StreamSubscription<void> _noisySubscription;
  bool _resumeAfterInterruption = false;
  DateTime? _interruptionStartedAt;

  void cancelPendingResume() {
    _resumeAfterInterruption = false;
    _interruptionStartedAt = null;
  }

  void _handleInterruption(AudioInterruptionEvent event) {
    if (event.begin) {
      _interruptionStartedAt = _clock();
      // Chỉ tự phát lại nếu trước interruption đang phát.
      _resumeAfterInterruption =
          event.type != AudioInterruptionType.duck && _isPlaying();
      if (_resumeAfterInterruption) _run(_pause);
    } else {
      final shouldResume = _resumeAfterInterruption;
      final startedAt = _interruptionStartedAt;
      cancelPendingResume();
      if (shouldResume &&
          !_isPlaying() &&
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
