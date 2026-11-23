class ScrubPositionHold {
  Duration? _target;

  Duration? get target => _target;

  void hold(Duration target) {
    _target = target;
  }

  bool update(Duration position) {
    final target = _target;
    if (target == null) return false;
    final difference = position - target;
    final distance = difference.isNegative
        ? Duration(microseconds: -difference.inMicroseconds)
        : difference;
    if (distance >= const Duration(seconds: 1)) return false;
    _target = null;
    return true;
  }

  void clear() {
    _target = null;
  }
}
