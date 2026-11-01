class ListenAccumulator {
  ListenAccumulator({
    this.flushThreshold = const Duration(seconds: 30),
    this.maximumPositionDelta = const Duration(seconds: 2),
  })  : assert(flushThreshold > Duration.zero),
        assert(maximumPositionDelta > Duration.zero);

  final Duration flushThreshold;
  final Duration maximumPositionDelta;
  Duration _pending = Duration.zero;
  Duration? _lastPosition;

  Duration get pending => _pending;

  Duration addPosition(Duration position) {
    final previous = _lastPosition;
    _lastPosition = position;
    if (previous == null) return Duration.zero;
    return addElapsed(position - previous);
  }

  Duration addElapsed(Duration elapsed) {
    if (elapsed <= Duration.zero || elapsed > maximumPositionDelta) {
      return Duration.zero;
    }
    _pending += elapsed;
    if (_pending < flushThreshold) return Duration.zero;
    return flush();
  }

  Duration flush() {
    final result = _pending;
    _pending = Duration.zero;
    return result;
  }

  void resetPosition(Duration position) {
    _lastPosition = position;
  }
}
