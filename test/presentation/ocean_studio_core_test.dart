import 'package:eight_d_pulse_player/ocean_studio_demo_main.dart';
import 'package:eight_d_pulse_player/presentation/demo/demo_abyssal_screens.dart';
import 'package:eight_d_pulse_player/presentation/demo/demo_now_playing_screen.dart';
import 'package:eight_d_pulse_player/presentation/demo/demo_surface_screens.dart';
import 'package:eight_d_pulse_player/presentation/ocean/audit_mode_controller.dart';
import 'package:eight_d_pulse_player/presentation/ocean/ocean_art_plate_loader.dart';
import 'package:eight_d_pulse_player/presentation/ocean/ocean_design_system.dart';
import 'package:eight_d_pulse_player/presentation/ocean/ocean_scene_host.dart';
import 'package:eight_d_pulse_player/presentation/ocean/scenes/abyssal_shipwreck_scene.dart';
import 'package:eight_d_pulse_player/presentation/ocean/scenes/bioluminescent_lyrics_scene.dart';
import 'package:eight_d_pulse_player/presentation/ocean/scenes/bioluminescent_tide_scene.dart';
import 'package:eight_d_pulse_player/presentation/ocean/scenes/great_blue_hole_scene.dart';
import 'package:eight_d_pulse_player/presentation/ocean/scenes/pelagic_solitary_scene.dart';
import 'package:eight_d_pulse_player/presentation/ocean_waves.dart'
    show oceanWaveRouteObserver;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    OceanSceneRegistry.instance.clearForTest();
  });

  group('OceanDesignSystem, Cover UV Math & TripleTapSequenceTracker', () {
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

    test('computeCoverUvRect preserves aspect ratio without stretching', () {
      // Narrow tall phone (20:9 = 0.45) displaying a 9:16 (0.5625) portrait plate
      final tallPhone = OceanArtAssets.computeCoverUvRect(
        const Size(1080, 2400),
        900,
        1600,
      );
      expect(tallPhone.sy, closeTo(1.0, 1e-6));
      expect(tallPhone.oy, closeTo(0.0, 1e-6));
      expect(tallPhone.sx, closeTo(0.8, 1e-4));
      expect(tallPhone.ox, closeTo(0.1, 1e-4));

      // Wide viewport (800x600) displaying a 9:16 plate with upward vertical bias
      final wideTop = OceanArtAssets.computeCoverUvRect(
        const Size(800, 600),
        900,
        1600,
        verticalBias: -1.0,
      );
      expect(wideTop.sx, closeTo(1.0, 1e-6));
      expect(wideTop.ox, closeTo(0.0, 1e-6));
      expect(wideTop.sy, closeTo(0.421875, 1e-4));
      expect(wideTop.oy, closeTo(0.0, 1e-6));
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

      await tester.pump(const Duration(milliseconds: 450));
      final mid = controller.telemetry!;
      expect(mid.state, OceanSceneLifecycleState.progressiveReveal);
      expect(mid.progress.overall, greaterThan(0.2));
      expect(mid.progress.overall, lessThan(1.0));

      scrolling.value = true;
      await tester.pump();
      final frozenTicks = controller.telemetry!.tickCount;
      expect(controller.telemetry!.state, OceanSceneLifecycleState.scrollFrozen);
      await tester.pump(const Duration(milliseconds: 400));
      expect(controller.telemetry!.tickCount, frozenTicks);

      scrolling.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      expect(controller.telemetry!.state, OceanSceneLifecycleState.idleSleep);
      expect(controller.telemetry!.targetFps, 0);
      final sleepTicks = controller.telemetry!.tickCount;
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.telemetry!.tickCount, sleepTicks);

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

  group('The Acoustic Abyss DemoUI — All 6 Tiers, Pure Art & Hibernation', () {
    testWidgets(
        'boots on Tier 0 Great Blue Hole in Pure Art Mode, reveals Audit on triple-tap, and hibernates Home when diving into Tier 4 Sunken Wreck',
        (tester) async {
      await tester.pumpWidget(const OceanStudioDemoApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('NAMSAPP'), findsOneWidget);
      expect(find.text('Unknown artist'), findsNothing);
      expect(find.byKey(const Key('demo-telemetry-hud')), findsNothing);
      expect(find.byKey(const Key('home-audit-scan-button')), findsNothing);
      expect(find.byKey(const Key('home-audit-untagged-filter')), findsNothing);
      expect(
        find.byKey(const ValueKey('ocean-scene-active-tier0-great-blue-hole')),
        findsOneWidget,
      );

      // Triple-tap NAMSAPP wordmark -> smoothly reveals Audit Mode & Telemetry HUD.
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

      // Triple-tap again -> cleanly returns to Pure Art Mode.
      await tester.tap(wordmark);
      await tester.pump(const Duration(milliseconds: 90));
      await tester.tap(wordmark);
      await tester.pump(const Duration(milliseconds: 90));
      await tester.tap(wordmark);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));

      expect(find.byKey(const Key('demo-telemetry-hud')), findsNothing);
      expect(find.byKey(const Key('home-audit-scan-button')), findsNothing);

      // Dive into Tier 4 (Sunken Wreck) -> Home MUST hibernate at 0 fps!
      await tester.tap(find.byKey(const Key('portal-tier4-abyss')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(
        find.byKey(
          const ValueKey('ocean-scene-hibernated-tier0-great-blue-hole'),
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

    testWidgets(
        'Tier 0 GreatBlueHole ripples on water tap, search works, and Tier 2 Ocean Eye supports swipe track + triple-tap audit + pop wakeup',
        (tester) async {
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.library == 'ocean eye demo background') return;
        originalOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = originalOnError);

      await tester.pumpWidget(const OceanStudioDemoApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byType(GreatBlueHoleScene), findsOneWidget);
      expect(find.byKey(const ValueKey('great-blue-hole-frame0')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('great-blue-hole-animated')),
        findsOneWidget,
      );

      // Tapping the Great Blue Hole gallery window 4 times rapidly MUST spawn 4
      // simultaneously active overlapping ripples (zero overwrite/jitter!).
      final holeState = tester.state<GreatBlueHoleSceneState>(
        find.byType(GreatBlueHoleScene),
      );
      final blueWindow = find.byKey(const Key('home-blue-hole-window'));
      for (var i = 0; i < 4; i++) {
        await tester.tap(blueWindow);
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(holeState.rippleCount, greaterThanOrEqualTo(4));
      expect(holeState.activeRippleCount, greaterThanOrEqualTo(4));

      // Expandable translucent search filters cleanly.
      await tester.tap(find.byKey(const Key('home-search-toggle-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.byKey(const Key('home-search-field')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('home-search-field')),
        'JaceL',
      );
      await tester.pump();
      expect(find.text('Ngủ Quên'), findsOneWidget);
      expect(find.text('Hoa Vô Sắc'), findsNothing);
      await tester.tap(find.byKey(const Key('home-search-toggle-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      // Dive into Tier 2 (Ocean Eye NowPlaying).
      await tester.tap(find.byKey(const Key('portal-tier2-eye')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.byType(DemoNowPlayingScreen), findsOneWidget);
      expect(
        find.byKey(
          const ValueKey('ocean-scene-hibernated-tier0-great-blue-hole'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('now-playing-audit-stats')), findsNothing);
      expect(find.byKey(const Key('now-playing-8d-pill')), findsOneWidget);
      expect(
        find.byKey(const Key('now-playing-livespace-pill')),
        findsOneWidget,
      );

      // Swipe left switches song 1 -> song 2 ("Dạo Này") with no "Unknown artist".
      expect(find.text('Một Ngày Mãi Mãi'), findsOneWidget);
      await tester.fling(
        find.byKey(const Key('now-playing-swipe-track-stage')),
        const Offset(-280, 0),
        900,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Dạo Này'), findsOneWidget);
      expect(find.text('Unknown artist'), findsNothing);

      // Triple-tap reveals play count, 0.xxxx% probability & exception chip.
      final titleTrigger = find.byKey(const Key('now-playing-title-triple-tap'));
      await tester.tap(titleTrigger);
      await tester.pump(const Duration(milliseconds: 90));
      await tester.tap(titleTrigger);
      await tester.pump(const Duration(milliseconds: 90));
      await tester.tap(titleTrigger);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));

      expect(find.byKey(const Key('now-playing-audit-stats')), findsOneWidget);
      expect(
        find.byKey(const Key('now-playing-audit-exception-chip')),
        findsOneWidget,
      );

      // Pop back to Home -> wakes Tier 0 Great Blue Hole cleanly.
      await tester.tap(find.byKey(const Key('now-playing-back-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(
        find.byKey(const ValueKey('ocean-scene-active-tier0-great-blue-hole')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets(
        'Tier 3 (52Hz Pelagic), Tier 1A (Underwater Rain), and Tier 1B (Sea of Stars) animate cleanly, respond to touch, and hibernate Home',
        (tester) async {
      await tester.pumpWidget(const OceanStudioDemoApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // 1. Tier 3 — 52Hz Pelagic Solitary Dolphin Queue (1 preloaded track)
      final pelagicPortal = find.byKey(const Key('portal-tier3-dolphin'));
      await tester.scrollUntilVisible(
        pelagicPortal,
        120,
        scrollable: find.byType(Scrollable).at(1),
      );
      await tester.tap(pelagicPortal);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(DemoQueueReefScreen), findsOneWidget);
      expect(find.byType(PelagicSolitaryScene), findsOneWidget);
      final pelagicState = tester.state<PelagicSolitarySceneState>(
        find.byType(PelagicSolitaryScene),
      );
      expect(pelagicState.colorfulFishCount, greaterThanOrEqualTo(30));
      expect(find.byKey(const ValueKey('pelagic-52hz-frame0')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('pelagic-52hz-animated')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('pelagic-solitary-song-card')), findsOneWidget);
      expect(find.text('Dạo Này'), findsOneWidget);
      expect(find.text('Unknown artist'), findsNothing);
      expect(
        find.byKey(
          const ValueKey('ocean-scene-hibernated-tier0-great-blue-hole'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('demo-queue-swap-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      expect(find.text('Vòng Suy Nghĩ (feat. Mai Âm Nhạc)'), findsOneWidget);

      Navigator.of(tester.element(find.byType(DemoQueueReefScreen))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      // 2. Tier 1A — Vịnh Lân Tinh Đêm (Pandora Bioluminescent Lyrics)
      final bioLyricsPortal = find.byKey(const Key('portal-tier1a-swells'));
      await tester.scrollUntilVisible(
        bioLyricsPortal,
        120,
        scrollable: find.byType(Scrollable).at(1),
      );
      await tester.tap(bioLyricsPortal);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(DemoSwellLyricsScreen), findsOneWidget);
      expect(find.byType(BioluminescentLyricsScene), findsOneWidget);
      expect(
        find.byKey(const ValueKey('bio-lyrics-frame0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('bio-lyrics-animated')),
        findsOneWidget,
      );
      final bioLyricsState = tester.state<BioluminescentLyricsSceneState>(
        find.byType(BioluminescentLyricsScene),
      );
      await tester.tap(find.byKey(const Key('lyrics-bio-header')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(bioLyricsState.rippleTriggerCount, greaterThanOrEqualTo(1));
      expect(OceanSceneRegistry.instance.activeTickingCount, lessThanOrEqualTo(1));

      Navigator.of(tester.element(find.byType(DemoSwellLyricsScreen))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      // 3. Tier 1B — Sea of Stars (Bioluminescent Volcanic Shore Playlists & Stats)
      final starsPortal = find.byKey(const Key('portal-tier1b-breach'));
      await tester.scrollUntilVisible(
        starsPortal,
        120,
        scrollable: find.byType(Scrollable).at(1),
      );
      await tester.tap(starsPortal);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(DemoBreachingSurfaceHubScreen), findsOneWidget);
      expect(find.byType(BioluminescentTideScene), findsOneWidget);
      expect(
        find.byKey(const ValueKey('bioluminescent-tide-frame0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('bioluminescent-tide-animated')),
        findsOneWidget,
      );

      final tideState = tester.state<BioluminescentTideSceneState>(
        find.byType(BioluminescentTideScene),
      );
      await tester.tap(find.byKey(const Key('sea-of-stars-shore-window')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(tideState.planktonIgnitionCount, greaterThanOrEqualTo(1));
      expect(
        OceanSceneRegistry.instance.entries['tier1b-sea-of-stars']?.targetFps,
        30,
      );

      await tester.tap(find.byKey(const Key('surface-tab-stats')));
      await tester.pump();
      expect(find.byKey(const Key('demo-stats-weekly-card')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets(
        'Tier 4 Sunken Wreck ignites diver flashlight & headlamp sweep at 45 fps, wakes subtle ambient drift, switches Settings/Tags/NamsIdea/Audit tabs, and hibernates Home',
        (tester) async {
      await tester.pumpWidget(const OceanStudioDemoApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      await tester.tap(find.byKey(const Key('portal-tier4-abyss')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.byType(DemoAbyssalExplorerScreen), findsOneWidget);
      expect(find.byType(AbyssalShipwreckScene), findsOneWidget);
      expect(
        find.byKey(const ValueKey('abyssal-shipwreck-frame0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('abyssal-shipwreck-animated')),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const ValueKey('ocean-scene-hibernated-tier0-great-blue-hole'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('abyssal-audit-diagnostics-card')),
        findsNothing,
      );

      final abyssState = tester.state<AbyssalShipwreckSceneState>(
        find.byType(AbyssalShipwreckScene),
      );
      await tester.pump(const Duration(milliseconds: 1100));
      expect(abyssState.ambientEventCount, greaterThanOrEqualTo(1));

      await tester.tap(find.byKey(const Key('abyssal-sonar-button')));
      await tester.pump(const Duration(milliseconds: 60));
      expect(abyssState.sonarTriggerCount, greaterThanOrEqualTo(1));
      expect(
        OceanSceneRegistry.instance.entries['tier4-abyssal-shipwreck']?.targetFps,
        45,
      );

      await tester.tap(find.byKey(const Key('abyss-tab-tags')));
      await tester.pump();
      expect(find.byKey(const Key('abyssal-tags-card')), findsOneWidget);

      await tester.tap(find.byKey(const Key('abyss-tab-namsidea')));
      await tester.pump();
      expect(find.byKey(const Key('abyssal-namsidea-card')), findsOneWidget);

      await tester.tap(find.byKey(const Key('abyss-tab-audit')));
      await tester.pump();
      expect(find.byKey(const Key('abyssal-least-played-card')), findsOneWidget);

      await tester.tap(find.byKey(const Key('abyss-tab-settings')));
      await tester.pump();
      final titleTrigger = find.byKey(const Key('abyssal-title-triple-tap'));
      await tester.tap(titleTrigger);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(titleTrigger);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(titleTrigger);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      expect(
        find.byKey(const Key('abyssal-audit-diagnostics-card')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
