import 'package:eight_d_pulse_player/domain/listen_accumulator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ListenAccumulator', () {
    test('accumulates position changes and flushes at the threshold', () {
      final accumulator = ListenAccumulator();
      accumulator.resetPosition(Duration.zero);

      for (var tick = 1; tick < 150; tick++) {
        expect(
          accumulator.addPosition(Duration(milliseconds: tick * 200)),
          Duration.zero,
        );
      }
      expect(
        accumulator.addPosition(const Duration(seconds: 30)),
        const Duration(seconds: 30),
      );
      expect(accumulator.pending, Duration.zero);
    });

    test('ignores backward and large position jumps', () {
      final accumulator = ListenAccumulator(
        flushThreshold: const Duration(seconds: 1),
      );
      accumulator.resetPosition(const Duration(seconds: 10));

      expect(
        accumulator.addPosition(const Duration(seconds: 9)),
        Duration.zero,
      );
      expect(
        accumulator.addPosition(const Duration(seconds: 20)),
        Duration.zero,
      );
      expect(accumulator.pending, Duration.zero);
      expect(
        accumulator.addPosition(const Duration(seconds: 21)),
        const Duration(seconds: 1),
      );
    });

    test('counts delayed elapsed time and restores pending milliseconds', () {
      final accumulator = ListenAccumulator(
        initialPending: const Duration(seconds: 28),
      );

      expect(
        accumulator.addElapsed(const Duration(seconds: 2, milliseconds: 500)),
        const Duration(seconds: 30),
      );
      expect(accumulator.pending, const Duration(milliseconds: 500));
    });

    test('flushes a partial interval at a playback boundary', () {
      final accumulator = ListenAccumulator();
      accumulator.resetPosition(Duration.zero);
      accumulator.addPosition(const Duration(milliseconds: 500));
      accumulator.addPosition(const Duration(seconds: 1));

      expect(accumulator.flush(), const Duration(seconds: 1));
      expect(accumulator.flush(), Duration.zero);
    });

    test('resetting the position does not count a seek as listening', () {
      final accumulator = ListenAccumulator(
        flushThreshold: const Duration(seconds: 2),
      );
      accumulator.resetPosition(const Duration(seconds: 10));
      accumulator.addPosition(const Duration(seconds: 11));
      accumulator.resetPosition(const Duration(seconds: 100));

      expect(
        accumulator.addPosition(const Duration(seconds: 101)),
        const Duration(seconds: 2),
      );
    });
  });
}
