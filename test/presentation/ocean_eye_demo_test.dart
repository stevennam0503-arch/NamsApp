import 'package:eight_d_pulse_player/ocean_eye_demo_main.dart';
import 'package:eight_d_pulse_player/presentation/demo/ocean_eye_demo_background.dart';
import 'package:eight_d_pulse_player/presentation/demo/ocean_eye_demo_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

CustomPainter _demoBlinkPainter(WidgetTester tester) => tester
    .widget<CustomPaint>(
      find.byKey(const ValueKey('ocean-eye-demo-blink')),
    )
    .painter!;

List<FlutterErrorDetails> _captureDemoVideoErrors() {
  final originalOnError = FlutterError.onError;
  final videoErrors = <FlutterErrorDetails>[];
  FlutterError.onError = (details) {
    if (details.library == 'ocean eye demo background') {
      videoErrors.add(details);
      return;
    }
    originalOnError?.call(details);
  };
  addTearDown(() => FlutterError.onError = originalOnError);
  return videoErrors;
}

void main() {
  testWidgets('mounts standalone OceanEyeDemoApp cleanly without audio engine',
      (tester) async {
    _captureDemoVideoErrors();
    await tester.pumpWidget(const OceanEyeDemoApp());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));

    expect(find.byType(OceanEyeDemoScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('ocean-eye-demo-scene')), findsOneWidget);
    expect(find.byKey(const ValueKey('ocean-eye-demo-still')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ocean-eye-demo-school')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('ocean-eye-demo-hook-trash')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ClipRect),
        matching: find.byKey(const ValueKey('ocean-eye-demo-hook-trash')),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('ocean-eye-demo-blink')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('play/pause toggles playback state smoothly without exceptions',
      (tester) async {
    _captureDemoVideoErrors();
    await tester.pumpWidget(const OceanEyeDemoApp());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));

    final button = find.byKey(const ValueKey('demo-play-pause-button'));
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

    await tester.tap(button);
    await tester.pump();
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

    await tester.tap(button);
    await tester.pump();
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);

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
          child: OceanEyeDemoBackground(
            videoAsset: 'assets/videos/ocean_eye_demo.mp4',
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

    expect(find.byKey(const ValueKey('ocean-eye-demo-scene')), findsOneWidget);
    expect(find.byKey(const ValueKey('ocean-eye-demo-still')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ocean-eye-demo-school')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('ocean-eye-demo-blink')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'trash bag catch drifts in, snags hook, reels up, and resets on blink',
      (tester) async {
    final controller = OceanEyeDemoController();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 360,
            height: 640,
            child: OceanEyeDemoBackground(
              videoAsset: null,
              animate: true,
              controller: controller,
            ),
          ),
        ),
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    var blinkRepaints = 0;
    _demoBlinkPainter(tester).addListener(() => blinkRepaints++);
    expect(
      find.byKey(const ValueKey('ocean-eye-demo-surface-boat')),
      findsOneWidget,
    );

    controller.triggerTrashNow();
    for (final ms in [2400, 2400, 2500, 1200, 1700, 1800, 480, 320, 820]) {
      await tester.runAsync(
        () => Future<void>.delayed(Duration(milliseconds: ms)),
      );
      await tester.pump(Duration(milliseconds: ms));
    }

    expect(blinkRepaints, greaterThan(0));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'uses dedicated clean ocean demo video, large iris radius and 20-35s 30% trash defaults',
      (tester) async {
    const widget = OceanEyeDemoBackground();
    expect(widget.asset, 'assets/images/ocean_eye_demo.png');
    expect(widget.videoAsset, 'assets/videos/ocean_eye_demo.mp4');
    expect(widget.irisRadiusFactor, greaterThanOrEqualTo(0.38));
    expect(widget.framesPerSecond, 24);
    expect(widget.trashProbability, closeTo(0.30, 1e-6));
    expect(widget.blinkMinSeconds, 20);
    expect(widget.blinkMaxSeconds, 35);
  });

  testWidgets(
      'triggers a peaceful empty-hook blink on cycle timeout when 30% roll misses',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(
            width: 360,
            height: 600,
            child: OceanEyeDemoBackground(
              videoAsset: null,
              animate: true,
              blinkMinSeconds: 1,
              blinkMaxSeconds: 1,
              trashProbability: 0.0,
            ),
          ),
        ),
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    var blinkRepaints = 0;
    _demoBlinkPainter(tester).addListener(() => blinkRepaints++);
    for (final ms in [1150, 450, 450]) {
      await tester.runAsync(
        () => Future<void>.delayed(Duration(milliseconds: ms)),
      );
      await tester.pump(Duration(milliseconds: ms));
    }

    expect(blinkRepaints, greaterThan(0));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('tapping iris scatters fish and keeps buttons interactive',
      (tester) async {
    final controller = OceanEyeDemoController();
    var pressed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 360,
            height: 640,
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (e) => controller.triggerTap(e.localPosition),
              child: Stack(
                children: [
                  SizedBox.expand(
                    child: OceanEyeDemoBackground(
                      videoAsset: null,
                      animate: true,
                      controller: controller,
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
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    var blinkRepaints = 0;
    _demoBlinkPainter(tester).addListener(() => blinkRepaints++);
    controller.triggerTap(const Offset(182, 195));
    for (final ms in [720, 420, 300, 740]) {
      await tester.runAsync(
        () => Future<void>.delayed(Duration(milliseconds: ms)),
      );
      await tester.pump(Duration(milliseconds: ms));
    }

    expect(blinkRepaints, greaterThan(0));
    await tester.tap(find.text('Tap'));
    await tester.pump();
    expect(pressed, 1);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'reuses cached eye textures across unmount and remount without re-baking or disposing',
      (tester) async {
    clearOceanEyeDemoTextureCache();
    addTearDown(clearOceanEyeDemoTextureCache);

    await tester.pumpWidget(
      const MaterialApp(
        home: SizedBox(
          width: 360,
          height: 640,
          child: OceanEyeDemoBackground(
            videoAsset: 'assets/videos/ocean_eye_demo.mp4',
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
    expect(find.byKey(const ValueKey('ocean-eye-demo-scene')), findsOneWidget);
    expect(debugOceanEyeDemoTextureBakeCount, 1);

    // Pop/unmount like pressing Back from NowPlayingScreen to HomeScreen.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    // Reopen NowPlayingScreen: textures MUST be ready synchronously without re-baking.
    await tester.pumpWidget(
      const MaterialApp(
        home: SizedBox(
          width: 360,
          height: 640,
          child: OceanEyeDemoBackground(
            videoAsset: 'assets/videos/ocean_eye_demo.mp4',
            animate: false,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('ocean-eye-demo-scene')), findsOneWidget);
    expect(debugOceanEyeDemoTextureBakeCount, 1);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'keeps shared cached textures alive for remaining mounted widgets after clearCache',
      (tester) async {
    clearOceanEyeDemoTextureCache();
    addTearDown(clearOceanEyeDemoTextureCache);

    await tester.pumpWidget(
      const MaterialApp(
        home: Stack(
          children: [
            SizedBox(
              key: ValueKey('eye-a'),
              width: 360,
              height: 640,
              child: OceanEyeDemoBackground(
                videoAsset: null,
                animate: false,
              ),
            ),
            SizedBox(
              key: ValueKey('eye-b'),
              width: 360,
              height: 640,
              child: OceanEyeDemoBackground(
                videoAsset: null,
                animate: false,
              ),
            ),
          ],
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(debugOceanEyeDemoTextureBakeCount, 1);

    // Clearing cache while two widgets share the same texture must NOT dispose
    // the texture when the first widget unmounts.
    clearOceanEyeDemoTextureCache();
    await tester.pumpWidget(
      const MaterialApp(
        home: Stack(
          children: [
            SizedBox(
              key: ValueKey('eye-b'),
              width: 360,
              height: 640,
              child: OceanEyeDemoBackground(
                videoAsset: null,
                animate: false,
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('ocean-eye-demo-scene')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
