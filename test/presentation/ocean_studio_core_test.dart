import 'package:eight_d_pulse_player/ocean_studio_demo_main.dart';
import 'package:eight_d_pulse_player/presentation/ocean/audit_mode_controller.dart';
import 'package:eight_d_pulse_player/presentation/ocean/ocean_design_system.dart';
import 'package:eight_d_pulse_player/presentation/ocean/ocean_scene_host.dart';
import 'package:eight_d_pulse_player/presentation/ocean_waves.dart'
    show oceanWaveRouteObserver;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    OceanSceneRegistry.instance.clearForTest();
  });

  group('OceanDesignSystem & TripleTapSequenceTracker', () {
    test('formatOceanArtist hides placeholder artists and keeps real ones', () {
      expect(formatOceanArtist(null), isNull);
      expect(formatOceanArtist(''), isNull);
      expect(formatOceanArtist('   '), isNull);
      expect(formatOceanArtist('Unknown artist'), isNull);
      expect(formatOceanArtist('UNKNOWN ARTIST'), isNull);
      expect(formatOceanArtist('<unknown>'), isNull);
      expect(formatOceanArtist('Nghệ sĩ không xác định'), isNull);
      expect(formatOceanArtist('  JaceL  '), 'JaceL');
    });

    test('OceanDrawProgress stages advance monotonically from 0 to 1', () {
      final start = OceanDrawProgress.fromOverall(0.0);
      final early = OceanDrawProgress.fromOverall(0.20);
      final mid = OceanDrawProgress.fromOverall(0.50);
      final done = OceanDrawProgress.fromOverall(1.0);

      expect(start.isFrame0, isTrue);
      expect(early.atmosphere, greaterThan(0));
      expect(early.structure, 0);
      expect(early.life, 0);

      expect(mid.atmosphere, 1.0);
      expect(mid.structure, greaterThan(0));
      expect(mid.life, 0);

      expect(done.isComplete, isTrue);
      expect(done.atmosphere, 1.0);
      expect(done.structure, 1.0);
      expect(done.life, 1.0);
    });

    test('TripleTapSequenceTracker triggers only on 3 rapid nearby taps', () {
      var now = DateTime(2026, 11, 25, 18, 0, 0);
      final tracker = TripleTapSequenceTracker(clock: () => now);

      expect(tracker.registerTap(const Offset(100, 100)), isFalse);
      now = now.add(const Duration(milliseconds: 180));
      expect(tracker.registerTap(const Offset(112, 104)), isFalse);
      now = now.add(const Duration(milliseconds: 180));
      expect(tracker.registerTap(const Offset(105, 98)), isTrue);

      // Sequence resets immediately after firing.
      now = now.add(const Duration(milliseconds: 100));
      expect(tracker.registerTap(const Offset(105, 98)), isFalse);

      // Large spatial jump resets the sequence.
      now = now.add(const Duration(milliseconds: 100));
      expect(tracker.registerTap(const Offset(300, 300)), isFalse);
      now = now.add(const Duration(milliseconds: 100));
      expect(tracker.registerTap(const Offset(302, 302)), isFalse);
      now = now.add(const Duration(milliseconds: 100));
      expect(tracker.registerTap(const Offset(304, 304)), isTrue);

      // Slow taps exceeding window do not trigger.
      now = now.add(const Duration(seconds: 2));
      expect(tracker.registerTap(const Offset(50, 50)), isFalse);
      now = now.add(const Duration(milliseconds: 500));
      expect(tracker.registerTap(const Offset(50, 50)), isFalse);
      now = now.add(const Duration(milliseconds: 500));
      expect(tracker.registerTap(const Offset(50, 50)), isFalse);
    });
  });

  group('OceanSceneHost thermal, progressive reveal & hibernation guarantees',
      () {
    testWidgets(
        'progressively reveals 0->1, freezes on scroll, and sleeps cleanly in eventDrivenIdle',
        (tester) async {
      final controller = OceanSceneController();
      final scrolling = ValueNotifier<bool>(false);
      addTearDown(scrolling.dispose);

      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [oceanWaveRouteObserver],
          home: OceanSceneHost(
            sceneId: 'test-abyss',
            sceneLabel: 'Test Abyss',
            depthTier: 'Tầng 4',
            hibernatedColor: OceanPalette.abyssBlack,
            controller: controller,
            revealDuration: const Duration(milliseconds: 1000),
            ambientFps: 20,
            eventDrivenIdle: true,
            scrollListenable: scrolling,
            staticBackdropBuilder: (_, __) =>
                const ColoredBox(color: OceanPalette.abyssBlack),
            animatedLayerBuilder: (_, __, ___) => const SizedBox.expand(),
          ),
        ),
      );
      await tester.pump();

      // Halfway through 1s reveal -> progressiveReveal.
      await tester.pump(const Duration(milliseconds: 450));
      final mid = controller.telemetry!;
      expect(mid.state, OceanSceneLifecycleState.progressiveReveal);
      expect(mid.progress.overall, greaterThan(0.2));
      expect(mid.progress.overall, lessThan(1.0));

      // Scroll freezes ticking to 0 immediately.
      scrolling.value = true;
      await tester.pump();
      final frozenTicks = controller.telemetry!.tickCount;
      expect(controller.telemetry!.state, OceanSceneLifecycleState.scrollFrozen);
      await tester.pump(const Duration(milliseconds: 400));
      expect(controller.telemetry!.tickCount, frozenTicks);

      // Resume scroll -> finishes reveal and drops into 0-fps idleSleep!
      scrolling.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      expect(controller.telemetry!.state, OceanSceneLifecycleState.idleSleep);
      expect(controller.telemetry!.targetFps, 0);
      final sleepTicks = controller.telemetry!.tickCount;
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.telemetry!.tickCount, sleepTicks);

      // Touch boost wakes at 30 fps then returns to idleSleep automatically.
      controller.requestInteractiveBoost(
        const Duration(milliseconds: 300),
        fps: 30,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        controller.telemetry!.state,
        OceanSceneLifecycleState.interactiveBoost,
      );
      expect(controller.telemetry!.targetFps, 30);

      await tester.pump(const Duration(milliseconds: 400));
      expect(controller.telemetry!.state, OceanSceneLifecycleState.idleSleep);
      expect(controller.telemetry!.targetFps, 0);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('reducedMotion stays permanently on Frame 0 with 0 ticks',
        (tester) async {
      final controller = OceanSceneController();
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [oceanWaveRouteObserver],
          home: OceanSceneHost(
            sceneId: 'test-static',
            sceneLabel: 'Test Static',
            depthTier: 'Tầng 0',
            hibernatedColor: OceanPalette.trenchInk,
            controller: controller,
            reducedMotion: true,
            staticBackdropBuilder: (_, __) => const SizedBox.expand(),
            animatedLayerBuilder: (_, __, ___) => const SizedBox.expand(),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(controller.telemetry!.state, OceanSceneLifecycleState.staticFrame0);
      expect(controller.telemetry!.tickCount, 0);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });

  group('OceanStudioDemoApp Pure Art Mode, Triple-Tap & Route Hibernation', () {
    testWidgets(
        'boots in Pure Art Mode, hides Unknown artist & audit UI, reveals cleanly on triple-tap, and hibernates Home when diving deeper',
        (tester) async {
      await tester.pumpWidget(const OceanStudioDemoApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Pure Art Mode assertions: NAMSAPP visible, Unknown artist & audit UI hidden!
      expect(find.text('NAMSAPP'), findsOneWidget);
      expect(find.text('Unknown artist'), findsNothing);
      expect(find.byKey(const Key('demo-telemetry-hud')), findsNothing);
      expect(find.byKey(const Key('home-audit-scan-button')), findsNothing);
      expect(find.byKey(const Key('home-audit-untagged-filter')), findsNothing);
      expect(
        find.byKey(const ValueKey('ocean-scene-active-tier0-home-aerial')),
        findsOneWidget,
      );

      // Triple-tap NAMSAPP wordmark -> smoothly reveals Audit Mode & Telemetry HUD!
      final wordmark = find.byKey(const Key('home-wordmark-triple-tap'));
      await tester.tap(wordmark);
      await tester.pump(const Duration(milliseconds: 90));
      await tester.tap(wordmark);
      await tester.pump(const Duration(milliseconds: 90));
      await tester.tap(wordmark);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));

      expect(find.byKey(const Key('demo-telemetry-hud')), findsOneWidget);
      expect(find.byKey(const Key('home-audit-scan-button')), findsOneWidget);
      expect(
        find.byKey(const Key('home-audit-untagged-filter')),
        findsOneWidget,
      );

      // Triple-tap again -> cleanly hides Audit Mode back to Pure Art Mode!
      await tester.tap(wordmark);
      await tester.pump(const Duration(milliseconds: 90));
      await tester.tap(wordmark);
      await tester.pump(const Duration(milliseconds: 90));
      await tester.tap(wordmark);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));

      expect(find.byKey(const Key('demo-telemetry-hud')), findsNothing);
      expect(find.byKey(const Key('home-audit-scan-button')), findsNothing);

      // Dive into Tầng 4 (Abyssal Shipwreck) -> Home MUST hibernate at 0 fps!
      final abyssPortal = find.byKey(const Key('portal-tier4-abyss'));
      await tester.scrollUntilVisible(
        abyssPortal,
        120,
        scrollable: find.byType(Scrollable).at(1),
      );
      await tester.tap(abyssPortal);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(
        find.byKey(
          const ValueKey('ocean-scene-hibernated-tier0-home-aerial'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ocean-scene-active-tier4-abyssal-shipwreck')),
        findsOneWidget,
      );
      expect(OceanSceneRegistry.instance.activeTickingCount, lessThanOrEqualTo(1));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
