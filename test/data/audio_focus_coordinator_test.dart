import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:eight_d_pulse_player/data/audio_focus_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pauses and resumes only after an interruption of active playback',
      () async {
    final interruptions = StreamController<AudioInterruptionEvent>.broadcast();
    final noisy = StreamController<void>.broadcast();
    var playing = true;
    var pauseCount = 0;
    var releaseCount = 0;
    var playCount = 0;
    final coordinator = AudioFocusCoordinator(
      interruptions: interruptions.stream,
      becomingNoisy: noisy.stream,
      isPlaying: () => playing,
      pause: () async {
        playing = false;
        pauseCount++;
        releaseCount++;
      },
      play: () async {
        playing = true;
        playCount++;
      },
      onError: (error) => fail('$error'),
    );

    interruptions
        .add(AudioInterruptionEvent(true, AudioInterruptionType.pause));
    await Future<void>.delayed(Duration.zero);
    expect(playing, isFalse);
    expect(pauseCount, 1);
    expect(releaseCount, 1);

    interruptions
        .add(AudioInterruptionEvent(false, AudioInterruptionType.pause));
    await Future<void>.delayed(Duration.zero);
    expect(playing, isTrue);
    expect(playCount, 1);

    await coordinator.dispose();
    await interruptions.close();
    await noisy.close();
  });

  test('headphone removal pauses and suppresses automatic resume', () async {
    final interruptions = StreamController<AudioInterruptionEvent>.broadcast();
    final noisy = StreamController<void>.broadcast();
    var playing = true;
    var pauseCount = 0;
    var playCount = 0;
    final coordinator = AudioFocusCoordinator(
      interruptions: interruptions.stream,
      becomingNoisy: noisy.stream,
      isPlaying: () => playing,
      pause: () async {
        playing = false;
        pauseCount++;
      },
      play: () async {
        playing = true;
        playCount++;
      },
      onError: (error) => fail('$error'),
    );

    noisy.add(null);
    await Future<void>.delayed(Duration.zero);
    expect(playing, isFalse);
    expect(pauseCount, 1);

    interruptions
        .add(AudioInterruptionEvent(false, AudioInterruptionType.pause));
    await Future<void>.delayed(Duration.zero);
    expect(playCount, 0);

    await coordinator.dispose();
    await interruptions.close();
    await noisy.close();
  });

  test(
      'does not resume after cancellation or an interruption over five minutes',
      () async {
    final interruptions = StreamController<AudioInterruptionEvent>.broadcast();
    final noisy = StreamController<void>.broadcast();
    var playing = true;
    var now = DateTime(2026, 1, 1);
    var playCount = 0;
    final coordinator = AudioFocusCoordinator(
      interruptions: interruptions.stream,
      becomingNoisy: noisy.stream,
      isPlaying: () => playing,
      pause: () async {
        playing = false;
      },
      play: () async {
        playing = true;
        playCount++;
      },
      onError: (error) => fail('$error'),
      clock: () => now,
    );

    interruptions
        .add(AudioInterruptionEvent(true, AudioInterruptionType.pause));
    await Future<void>.delayed(Duration.zero);
    coordinator.cancelPendingResume();
    interruptions
        .add(AudioInterruptionEvent(false, AudioInterruptionType.pause));
    await Future<void>.delayed(Duration.zero);
    expect(playCount, 0);

    playing = true;
    interruptions
        .add(AudioInterruptionEvent(true, AudioInterruptionType.pause));
    await Future<void>.delayed(Duration.zero);
    now = now.add(const Duration(minutes: 5, seconds: 1));
    interruptions
        .add(AudioInterruptionEvent(false, AudioInterruptionType.pause));
    await Future<void>.delayed(Duration.zero);
    expect(playCount, 0);

    await coordinator.dispose();
    await interruptions.close();
    await noisy.close();
  });

  test(
      'transient interruption uses pauseTransient and resumes even when end arrives before async pause completes',
      () async {
    final interruptions = StreamController<AudioInterruptionEvent>.broadcast();
    final noisy = StreamController<void>.broadcast();
    var playing = true;
    var transientPauseCount = 0;
    var permanentPauseCount = 0;
    var playCount = 0;
    final pauseCompleter = Completer<void>();
    final order = <String>[];
    var queue = Future<void>.value();

    Future<void> enqueue(Future<void> Function() op) {
      final next = queue.then((_) => op());
      queue = next.catchError((_) {});
      return next;
    }

    final coordinator = AudioFocusCoordinator(
      interruptions: interruptions.stream,
      becomingNoisy: noisy.stream,
      isPlaying: () => playing,
      pauseTransient: () => enqueue(() async {
        transientPauseCount++;
        order.add('pauseTransient:start');
        await pauseCompleter.future;
        playing = false;
        order.add('pauseTransient:end');
      }),
      pause: () => enqueue(() async {
        permanentPauseCount++;
        playing = false;
      }),
      play: () => enqueue(() async {
        playCount++;
        playing = true;
        order.add('play');
      }),
      onError: (error) => fail('$error'),
    );

    // Short notification blip: AUDIOFOCUS_GAIN arrives BEFORE async pause finishes
    // (while isPlaying() is still true!).
    interruptions
        .add(AudioInterruptionEvent(true, AudioInterruptionType.pause));
    interruptions
        .add(AudioInterruptionEvent(false, AudioInterruptionType.pause));
    await Future<void>.delayed(Duration.zero);

    pauseCompleter.complete();
    await queue;
    await Future<void>.delayed(Duration.zero);

    expect(transientPauseCount, 1);
    expect(permanentPauseCount, 0);
    expect(playCount, 1);
    expect(playing, isTrue);
    expect(order, ['pauseTransient:start', 'pauseTransient:end', 'play']);

    await coordinator.dispose();
    await interruptions.close();
    await noisy.close();
  });

  test(
      'back-to-back transient interruptions preserve auto-resume, while duck ignores and permanent loss does not auto-resume',
      () async {
    final interruptions = StreamController<AudioInterruptionEvent>.broadcast();
    final noisy = StreamController<void>.broadcast();
    var playing = true;
    var transientPauseCount = 0;
    var permanentPauseCount = 0;
    var playCount = 0;

    final coordinator = AudioFocusCoordinator(
      interruptions: interruptions.stream,
      becomingNoisy: noisy.stream,
      isPlaying: () => playing,
      pauseTransient: () async {
        transientPauseCount++;
        playing = false;
      },
      pause: () async {
        permanentPauseCount++;
        playing = false;
      },
      play: () async {
        playCount++;
        playing = true;
      },
      onError: (error) => fail('$error'),
    );

    // Ducking should not pause or lose focus.
    interruptions.add(AudioInterruptionEvent(true, AudioInterruptionType.duck));
    await Future<void>.delayed(Duration.zero);
    expect(playing, isTrue);
    expect(transientPauseCount, 0);
    expect(permanentPauseCount, 0);

    // Back-to-back transient notifications should still resume on end.
    interruptions
        .add(AudioInterruptionEvent(true, AudioInterruptionType.pause));
    await Future<void>.delayed(Duration.zero);
    expect(playing, isFalse);
    expect(transientPauseCount, 1);

    interruptions
        .add(AudioInterruptionEvent(true, AudioInterruptionType.pause));
    await Future<void>.delayed(Duration.zero);
    expect(transientPauseCount, 1);

    interruptions
        .add(AudioInterruptionEvent(false, AudioInterruptionType.pause));
    await Future<void>.delayed(Duration.zero);
    expect(playing, isTrue);
    expect(playCount, 1);

    // Permanent focus loss (unknown) pauses permanently and never auto-resumes.
    interruptions
        .add(AudioInterruptionEvent(true, AudioInterruptionType.unknown));
    await Future<void>.delayed(Duration.zero);
    expect(playing, isFalse);
    expect(permanentPauseCount, 1);

    interruptions
        .add(AudioInterruptionEvent(false, AudioInterruptionType.unknown));
    await Future<void>.delayed(Duration.zero);
    expect(playing, isFalse);
    expect(playCount, 1);

    await coordinator.dispose();
    await interruptions.close();
    await noisy.close();
  });
}
