class ListenAccumulator {
  ListenAccumulator({
    this.flushThreshold = const Duration(seconds: 30),
    this.maximumPositionDelta = const Duration(seconds: 2),
    Duration initialPending = Duration.zero,
  })  : _pending = initialPending,
        assert(flushThreshold > Duration.zero),
        assert(initialPending >= Duration.zero),
        assert(maximumPositionDelta > Duration.zero);

  final Duration flushThreshold;
  final Duration maximumPositionDelta;
  Duration _pending;
  Duration? _lastPosition;

  Duration get pending => _pending;

  Duration addPosition(Duration position) {
    final previous = _lastPosition;
    _lastPosition = position;
    if (previous == null) return Duration.zero;
    final elapsed = position - previous;
    if (elapsed <= Duration.zero || elapsed > maximumPositionDelta) {
      return Duration.zero;
    }
    return addElapsed(elapsed);
  }

  Duration addElapsed(Duration elapsed) {
    if (elapsed <= Duration.zero) return Duration.zero;
    _pending += elapsed;
    if (_pending < flushThreshold) return Duration.zero;
    return flushWholeSeconds();
  }

  Duration flush() {
    final result = _pending;
    _pending = Duration.zero;
    return result;
  }

  Duration flushWholeSeconds() {
    final result = Duration(seconds: _pending.inSeconds);
    _pending -= result;
    return result;
  }

  void restorePending(Duration pending) {
    if (pending.isNegative) {
      throw ArgumentError.value(pending, 'pending');
    }
    _pending = pending;
  }

  void resetPosition(Duration position) {
    _lastPosition = position;
  }
}
