import 'package:eight_d_pulse_player/presentation/widgets/fish_swirl_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

CustomPainter _blinkPainter(WidgetTester tester) => tester
    .widget<CustomPaint>(
      find.byKey(const ValueKey('fish-swirl-blink')),
    )
    .painter!;

void main() {
  test('ring count is limited to one or three', () {
    expect(() => const FishSwirlBackground(ringCount: 1), returnsNormally);
    expect(() => const FishSwirlBackground(ringCount: 3), returnsNormally);
    expect(() => FishSwirlBackground(ringCount: 2), throwsAssertionError);
  });

  testWidgets('bakes both supported ring configurations', (tester) async {
    for (final ringCount in [1, 3]) {
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 360,
            height: 640,
            child: FishSwirlBackground(
              ringCount: ringCount,
              animate: false,
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const ValueKey('fish-swirl-blink')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('stops bubble animation when animate changes to false',
      (tester) async {
    var animate = true;
    late StateSetter update;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return SizedBox(
              width: 360,
              height: 640,
              child: FishSwirlBackground(
                animate: animate,
                showSwirl: false,
              ),
            );
          },
        ),
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 125));

    update(() => animate = false);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(FishSwirlBackground), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('does not blink when animation is disabled', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SizedBox(
          width: 360,
          height: 640,
          child: FishSwirlBackground(animate: false),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('fish-swirl-blink')), findsOneWidget);

    var repaintCount = 0;
    _blinkPainter(tester).addListener(() => repaintCount++);
    await tester.pump(const Duration(seconds: 25));

    expect(repaintCount, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('opens the eye when the timer stops during a blink',
      (tester) async {
    var animate = false;
    late StateSetter update;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return SizedBox(
              width: 360,
              height: 640,
              child: FishSwirlBackground(animate: animate),
            );
          },
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('fish-swirl-blink')), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    update(() => animate = true);
    await tester.pump();

    var repaintCount = 0;
    _blinkPainter(tester).addListener(() => repaintCount++);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 21)),
    );
    await tester.pump(const Duration(seconds: 21));
    for (var i = 0; i < 12 && repaintCount == 0; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(repaintCount, greaterThan(0));

    final countBeforeStop = repaintCount;
    update(() => animate = false);
    await tester.pump();
    expect(repaintCount, greaterThan(countBeforeStop));

    final countAfterStop = repaintCount;
    await tester.pump(const Duration(seconds: 1));
    expect(repaintCount, countAfterStop);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'touch scatter and blink sequence leaves button interactions usable',
      (tester) async {
    final controller = FishSwirlTouchController();
    var pressed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 360,
            height: 600,
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (event) =>
                  controller.triggerTap(event.localPosition),
              child: Stack(
                children: [
                  SizedBox.expand(
                    child: FishSwirlBackground(
                      animate: true,
                      showSwirl: true,
                      touchController: controller,
                    ),
                  ),
                  Positioned(
                    bottom: 24,
                    left: 24,
                    child: ElevatedButton(
                      onPressed: () => pressed++,
                      child: const Text('Tap'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    controller.triggerTap(const Offset(182, 190));
    await tester.pump(const Duration(milliseconds: 680));
    await tester.pump(const Duration(milliseconds: 380));
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.byKey(const ValueKey('fish-swirl-blink')), findsOneWidget);
    expect(find.byKey(const ValueKey('fish-swirl-scatter')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Tap'));
    await tester.pump();
    expect(pressed, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('bakes video overlay cleanly when videoAsset is set and paused',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SizedBox(
          width: 360,
          height: 640,
          child: FishSwirlBackground(
            videoAsset: 'assets/videos/fish_swirl.mp4',
            animate: false,
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('fish-swirl-still')), findsOneWidget);
    expect(find.byKey(const ValueKey('fish-swirl-scatter')), findsOneWidget);
    expect(find.byKey(const ValueKey('fish-swirl-blink')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'keeps still poster, blink, and touch scatter when video init fails',
      (tester) async {
    final originalOnError = FlutterError.onError;
    final videoErrors = <FlutterErrorDetails>[];
    FlutterError.onError = (details) {
      if (details.library == 'fish swirl background') {
        videoErrors.add(details);
        return;
      }
      originalOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = originalOnError);

    final controller = FishSwirlTouchController();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 360,
            height: 600,
            child: FishSwirlBackground(
              videoAsset: 'assets/videos/fish_swirl.mp4',
              animate: true,
              showSwirl: true,
              touchController: controller,
            ),
          ),
        ),
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('fish-swirl-still')), findsOneWidget);
    expect(videoErrors, isNotEmpty);

    // Tapping outside the circular iris leaves blink idle; tapping iris scatters & blinks.
    var blinkRepaints = 0;
    _blinkPainter(tester).addListener(() => blinkRepaints++);
    controller.triggerTap(const Offset(20, 20));
    await tester.pump(const Duration(milliseconds: 700));
    expect(blinkRepaints, 0);

    controller.triggerTap(const Offset(182, 190));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 750)),
    );
    await tester.pump(const Duration(milliseconds: 750));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 420)),
    );
    await tester.pump(const Duration(milliseconds: 420));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 280)),
    );
    await tester.pump(const Duration(milliseconds: 280));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 720)),
    );
    await tester.pump(const Duration(milliseconds: 720));

    expect(blinkRepaints, greaterThan(0));
    expect(find.byKey(const ValueKey('fish-swirl-blink')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
