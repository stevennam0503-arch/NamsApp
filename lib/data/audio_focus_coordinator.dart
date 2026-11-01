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
  })  : _isPlaying = isPlaying,
        _pause = pause,
        _play = play {
    _interruptionSubscription = interruptions.listen(_handleInterruption);
    _noisySubscription = becomingNoisy.listen((_) {
      _resumeAfterInterruption = false;
      if (_isPlaying()) _run(_pause);
    });
  }

  final bool Function() _isPlaying;
  final Future<void> Function() _pause;
  final Future<void> Function() _play;
  final void Function(Object error) onError;
  late final StreamSubscription<AudioInterruptionEvent>
      _interruptionSubscription;
  late final StreamSubscription<void> _noisySubscription;
  bool _resumeAfterInterruption = false;

  void cancelPendingResume() => _resumeAfterInterruption = false;

  void _handleInterruption(AudioInterruptionEvent event) {
    if (event.begin) {
      // Chỉ tự phát lại nếu trước interruption đang phát.
      _resumeAfterInterruption =
          event.type != AudioInterruptionType.duck && _isPlaying();
      if (_resumeAfterInterruption) _run(_pause);
    } else if (_resumeAfterInterruption) {
      _resumeAfterInterruption = false;
      _run(_play);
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
