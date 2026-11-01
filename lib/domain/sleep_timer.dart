import 'dart:async';

class SleepTimer {
  SleepTimer({
    required this.getVolume,
    required this.setVolume,
    required this.pause,
    required this.fadeDuration,
    this.onError,
    this.onActiveChanged,
  });

  final double Function() getVolume;
  final Future<void> Function(double volume) setVolume;
  final Future<void> Function() pause;
  final Duration fadeDuration;
  final void Function(Object error)? onError;
  final void Function(bool active)? onActiveChanged;

  Timer? _countdown;
  Timer? _fade;
  bool _atTrackEnd = false;
  bool _hasStartedFade = false;
  double _volumeBeforeFade = 1;

  bool get isActive =>
      _atTrackEnd || (_countdown?.isActive ?? false) || _fade != null;

  void setAtTrackEnd(bool enabled) {
    _countdown?.cancel();
    _countdown = null;
    _fade?.cancel();
    _fade = null;
    _restoreVolume();
    _atTrackEnd = enabled;
    _notifyActivityChanged();
  }

  void start(Duration duration) {
    _atTrackEnd = false;
    _countdown?.cancel();
    _fade?.cancel();
    _restoreVolume();
    _countdown = Timer(duration, () {
      _countdown = null;
      _startFade(pauseWhenComplete: true);
    });
    _notifyActivityChanged();
  }

  void cancel() {
    _countdown?.cancel();
    _countdown = null;
    _fade?.cancel();
    _fade = null;
    _atTrackEnd = false;
    _restoreVolume();
    _notifyActivityChanged();
  }

  void onPosition(Duration position, Duration duration) {
    if (!_atTrackEnd || _fade != null) return;
    if (duration > position && duration - position <= fadeDuration) {
      _startFade();
    }
  }

  bool onPlaybackChanged(
    bool playing,
    Duration position,
    Duration duration,
  ) {
    if (playing ||
        !_atTrackEnd ||
        duration - position > const Duration(milliseconds: 250)) {
      return false;
    }
    _atTrackEnd = false;
    _fade?.cancel();
    _fade = null;
    _restoreVolume();
    _notifyActivityChanged();
    return true;
  }

  void dispose() {
    _countdown?.cancel();
    _fade?.cancel();
    _countdown = null;
    _fade = null;
  }

  void _startFade({bool pauseWhenComplete = false}) {
    if (_fade != null) return;
    _volumeBeforeFade = getVolume();
    _hasStartedFade = true;
    var step = 0;
    _fade = Timer.periodic(const Duration(seconds: 1), (timer) {
      step++;
      // Mỗi giây giảm đều; bước cuối đưa âm lượng về 0.
      final volume =
          _volumeBeforeFade * (1 - step / fadeDuration.inSeconds).clamp(0, 1);
      _run(() async {
        await setVolume(volume.toDouble());
        if (step >= fadeDuration.inSeconds) {
          timer.cancel();
          _fade = null;
          if (pauseWhenComplete) {
            await pause();
            await setVolume(_volumeBeforeFade);
            _hasStartedFade = false;
          }
          _notifyActivityChanged();
        }
      });
    });
    _notifyActivityChanged();
  }

  void _restoreVolume() {
    if (!_hasStartedFade) return;
    _hasStartedFade = false;
    _run(() => setVolume(_volumeBeforeFade));
  }

  void _notifyActivityChanged() => onActiveChanged?.call(isActive);

  void _run(Future<void> Function() action) {
    unawaited(action().catchError((Object error) {
      onError?.call(error);
    }));
  }
}
