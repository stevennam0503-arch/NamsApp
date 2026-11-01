import 'package:eight_d_pulse_player/domain/repeat_mode.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('decideAfterCompletion', () {
    test('off continues normally', () {
      expect(
        decideAfterCompletion(
          RepeatMode.off,
          sleepAtTrackEnd: false,
        ),
        RepeatDecision.continueNormally,
      );
    });

    test('once schedules one replay then continues', () {
      expect(
        decideAfterCompletion(
          RepeatMode.once,
          sleepAtTrackEnd: false,
        ),
        RepeatDecision.replayAndResetToOff,
      );
      expect(
        decideAfterCompletion(
          RepeatMode.once,
          sleepAtTrackEnd: false,
          onceReplayAlreadyStarted: true,
        ),
        RepeatDecision.continueNormally,
      );
    });

    test('forever keeps replaying', () {
      expect(
        decideAfterCompletion(
          RepeatMode.forever,
          sleepAtTrackEnd: false,
        ),
        RepeatDecision.replayAndKeep,
      );
    });

    test('sleep at track end takes priority over every repeat mode', () {
      for (final mode in RepeatMode.values) {
        expect(
          decideAfterCompletion(mode, sleepAtTrackEnd: true),
          RepeatDecision.pause,
        );
      }
    });
  });
}
