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
}
