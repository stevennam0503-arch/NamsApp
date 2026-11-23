import 'package:eight_d_pulse_player/domain/scrub_position_hold.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keeps the target while streamed positions are stale', () {
    final hold = ScrubPositionHold()..hold(const Duration(seconds: 45));

    expect(hold.update(const Duration(seconds: 20)), isFalse);
    expect(hold.target, const Duration(seconds: 45));
  });

  test('releases when the stream reaches within one second of target', () {
    final hold = ScrubPositionHold()..hold(const Duration(seconds: 45));

    expect(hold.update(const Duration(milliseconds: 44999)), isTrue);
    expect(hold.target, isNull);
  });

  test('does not release exactly one second from target', () {
    final hold = ScrubPositionHold()..hold(const Duration(seconds: 45));

    expect(hold.update(const Duration(seconds: 44)), isFalse);
    expect(hold.target, const Duration(seconds: 45));
  });
}
