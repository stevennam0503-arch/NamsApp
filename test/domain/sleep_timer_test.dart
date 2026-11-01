import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eight_d_pulse_player/domain/sleep_timer.dart';

void main() {
  group('SleepTimer', () {
    test('fades over the final ten seconds of a track', () {
      fakeAsync((async) {
        var volume = 0.8;
        final levels = <double>[];
        final timer = SleepTimer(
          getVolume: () => volume,
          setVolume: (value) async {
            volume = value;
            levels.add(value);
          },
          pause: () async {},
          fadeDuration: const Duration(seconds: 10),
        );

        timer.setAtTrackEnd(true);
        timer.onPosition(
          const Duration(minutes: 3, seconds: 50),
          const Duration(minutes: 4),
        );
        async.elapse(const Duration(seconds: 9));
        async.flushMicrotasks();

        expect(levels, hasLength(9));
        expect(volume, closeTo(0.08, 0.0001));

        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(levels, hasLength(10));
        expect(volume, 0);
        timer.dispose();
      });
    });

    test('countdown pauses after a ten-second fade and restores volume', () {
      fakeAsync((async) {
        var volume = 0.6;
        var pauseCount = 0;
        final timer = SleepTimer(
          getVolume: () => volume,
          setVolume: (value) async => volume = value,
          pause: () async => pauseCount++,
          fadeDuration: const Duration(seconds: 10),
        );

        timer.start(const Duration(seconds: 30));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 30));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 10));
        async.flushMicrotasks();

        expect(pauseCount, 1);
        expect(volume, 0.6);
        timer.dispose();
      });
    });

    test('cancel restores volume and prevents the countdown', () {
      fakeAsync((async) {
        var volume = 1.0;
        var pauseCount = 0;
        final timer = SleepTimer(
          getVolume: () => volume,
          setVolume: (value) async => volume = value,
          pause: () async => pauseCount++,
          fadeDuration: const Duration(seconds: 10),
        );

        timer.start(const Duration(seconds: 5));
        timer.cancel();
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 20));
        async.flushMicrotasks();

        expect(pauseCount, 0);
        expect(volume, 1);
        timer.dispose();
      });
    });

    test('cancel during fade restores the volume captured before fading', () {
      fakeAsync((async) {
        var volume = 0.8;
        final timer = SleepTimer(
          getVolume: () => volume,
          setVolume: (value) async => volume = value,
          pause: () async {},
          fadeDuration: const Duration(seconds: 10),
        );

        timer.setAtTrackEnd(true);
        timer.onPosition(
          const Duration(seconds: 50),
          const Duration(minutes: 1),
        );
        async.elapse(const Duration(seconds: 4));
        async.flushMicrotasks();
        expect(volume, closeTo(0.48, 0.0001));

        timer.cancel();
        async.flushMicrotasks();
        expect(volume, 0.8);
        timer.dispose();
      });
    });
  });
}
