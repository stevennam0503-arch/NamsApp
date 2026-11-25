import 'package:eight_d_pulse_player/ocean_studio_demo_main.dart';
import 'package:eight_d_pulse_player/presentation/demo/demo_abyssal_screens.dart';
import 'package:eight_d_pulse_player/presentation/demo/demo_now_playing_screen.dart';
import 'package:eight_d_pulse_player/presentation/demo/demo_surface_screens.dart';
import 'package:eight_d_pulse_player/presentation/ocean/audit_mode_controller.dart';
import 'package:eight_d_pulse_player/presentation/ocean/ocean_design_system.dart';
import 'package:eight_d_pulse_player/presentation/ocean/ocean_scene_host.dart';
import 'package:eight_d_pulse_player/presentation/ocean/scenes/abyssal_shipwreck_scene.dart';
import 'package:eight_d_pulse_player/presentation/ocean/scenes/aerial_intertwining_seas_scene.dart';
import 'package:eight_d_pulse_player/presentation/ocean/scenes/breaching_fish_surface_scene.dart';
import 'package:eight_d_pulse_player/presentation/ocean/scenes/ocean_swell_surface_scene.dart';
import 'package:eight_d_pulse_player/presentation/ocean/scenes/painterly_dolphin_reef_scene.dart';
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

    testWidgets(
        'Milestone 2: AerialIntertwiningSeasScene boosts on touch eddy, search & folders work, and Ocean Eye NowPlaying supports swipe track + triple-tap audit + pop wakeup',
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

      // Tầng 0 Aerial Intertwining Seas scene is live with Frame 0 + animated layer.
      expect(find.byType(AerialIntertwiningSeasScene), findsOneWidget);
      expect(find.byKey(const ValueKey('aerial-seas-frame0')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('aerial-seas-animated')),
        findsOneWidget,
      );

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

      // Dive into Tầng 2 (Ocean Eye NowPlaying).
      await tester.tap(find.byKey(const Key('portal-tier2-eye')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.byType(DemoNowPlayingScreen), findsOneWidget);
      // Home's Tầng 0 scene MUST be hibernated behind NowPlaying!
      expect(
        find.byKey(
          const ValueKey('ocean-scene-hibernated-tier0-home-aerial'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      // Pure Art Mode hides 0.0427% probability & exception chip, shows clear 8D & Live Space pills.
      expect(find.byKey(const Key('now-playing-audit-stats')), findsNothing);
      expect(find.byKey(const Key('now-playing-8d-pill')), findsOneWidget);
      expect(
        find.byKey(const Key('now-playing-livespace-pill')),
        findsOneWidget,
      );

      // Swipe left on track title stage switches cleanly from song 1 -> song 2 ("Dạo Này").
      expect(find.text('Một Ngày Mãi Mãi'), findsOneWidget);
      await tester.fling(
        find.byKey(const Key('now-playing-swipe-track-stage')),
        const Offset(-280, 0),
        900,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Dạo Này'), findsOneWidget);
      // "Dạo Này" has "Unknown artist" -> cleanly omitted!
      expect(find.text('Unknown artist'), findsNothing);

      // Triple-tap "ĐANG PHÁT" title reveals play count, 0.xxxx% probability & exception chip.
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

      // Pop back to Home -> wakes Tầng 0 Aerial Intertwining Seas cleanly!
      await tester.tap(find.byKey(const Key('now-playing-back-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(
        find.byKey(const ValueKey('ocean-scene-active-tier0-home-aerial')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets(
        'Milestone 3 & 4: PainterlyDolphinReef (Tier 3), OceanSwells Lyrics (Tier 1A), and BreachingFish Physics (Tier 1B) animate cleanly and hibernate Home',
        (tester) async {
      await tester.pumpWidget(const OceanStudioDemoApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // 1. Dive into Tier 3 (Painterly Dolphin Reef Queue)
      await tester.tap(find.byKey(const Key('portal-tier3-dolphin')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(DemoQueueReefScreen), findsOneWidget);
      expect(find.byType(PainterlyDolphinReefScene), findsOneWidget);
      expect(find.byKey(const ValueKey('painterly-reef-frame0')), findsOneWidget);
      expect(find.byKey(const ValueKey('painterly-reef-animated')), findsOneWidget);
      expect(find.byKey(const Key('painterly-dolphin-crest')), findsOneWidget);
      expect(find.text('Dạo Này'), findsOneWidget);
      expect(find.text('Unknown artist'), findsNothing);
      expect(
        find.byKey(
          const ValueKey('ocean-scene-hibernated-tier0-home-aerial'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );

      // Swap upcoming song live on the Dolphin!
      await tester.tap(find.byKey(const Key('demo-queue-swap-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      expect(find.text('Vòng Suy Nghĩ (feat. Mai Âm Nhạc)'), findsOneWidget);

      // Return to Home
      Navigator.of(tester.element(find.byType(DemoQueueReefScreen))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      // 2. Dive into Tier 1A (Ocean Swell Surface Lyrics)
      final swellsPortal = find.byKey(const Key('portal-tier1a-swells'));
      await tester.scrollUntilVisible(
        swellsPortal,
        120,
        scrollable: find.byType(Scrollable).at(1),
      );
      await tester.tap(swellsPortal);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(DemoSwellLyricsScreen), findsOneWidget);
      expect(find.byType(OceanSwellSurfaceScene), findsOneWidget);
      expect(find.byKey(const ValueKey('ocean-swells-frame0')), findsOneWidget);
      expect(find.byKey(const ValueKey('ocean-swells-animated')), findsOneWidget);
      expect(OceanSceneRegistry.instance.activeTickingCount, lessThanOrEqualTo(1));

      Navigator.of(tester.element(find.byType(DemoSwellLyricsScreen))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      // 3. Dive into Tier 1B (Breaching Fish & Splash Droplet Physics)
      final breachPortal = find.byKey(const Key('portal-tier1b-breach'));
      await tester.scrollUntilVisible(
        breachPortal,
        120,
        scrollable: find.byType(Scrollable).at(1),
      );
      await tester.tap(breachPortal);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(DemoBreachingSurfaceHubScreen), findsOneWidget);
      expect(find.byType(BreachingFishSurfaceScene), findsOneWidget);
      expect(find.byKey(const ValueKey('breaching-surface-frame0')), findsOneWidget);
      expect(find.byKey(const ValueKey('breaching-surface-animated')), findsOneWidget);

      // Summon breaching fish by tapping the open sea horizon!
      final surfaceState = tester.state<BreachingFishSurfaceSceneState>(
        find.byType(BreachingFishSurfaceScene),
      );
      await tester.tap(find.byKey(const Key('breach-summon-water-window')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(surfaceState.activeBreachCount, greaterThanOrEqualTo(1));
      expect(surfaceState.activeDropletCount, greaterThan(0));
      expect(
        OceanSceneRegistry.instance.entries['tier1b-breaching-surface']?.targetFps,
        30,
      );

      // Switch cleanly from Playlists -> Statistics tab!
      await tester.tap(find.byKey(const Key('surface-tab-stats')));
      await tester.pump();
      expect(find.byKey(const Key('demo-stats-weekly-card')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets(
        'Milestone 5: AbyssalShipwreckScene ignites lantern & sonar at 45 fps, spawns idle creature, switches Settings/Tags/NamsIdea/Audit tabs, and hibernates Home',
        (tester) async {
      await tester.pumpWidget(const OceanStudioDemoApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final abyssPortal = find.byKey(const Key('portal-tier4-abyss'));
      await tester.scrollUntilVisible(
        abyssPortal,
        120,
        scrollable: find.byType(Scrollable).at(1),
      );
      await tester.tap(abyssPortal);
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
          const ValueKey('ocean-scene-hibernated-tier0-home-aerial'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      // Diagnostics card is hidden in Pure Art Mode.
      expect(
        find.byKey(const Key('abyssal-audit-diagnostics-card')),
        findsNothing,
      );

      // Welcoming idle creature wakes cleanly after ~900ms!
      final abyssState = tester.state<AbyssalShipwreckSceneState>(
        find.byType(AbyssalShipwreckScene),
      );
      await tester.pump(const Duration(milliseconds: 1000));
      expect(abyssState.creatureSpawnCount, greaterThanOrEqualTo(1));

      // Trigger sonar sweep -> 0ms instant lantern + 45 fps interactive boost!
      await tester.tap(find.byKey(const Key('abyssal-sonar-button')));
      await tester.pump(const Duration(milliseconds: 60));
      expect(abyssState.sonarTriggerCount, greaterThanOrEqualTo(1));
      expect(
        OceanSceneRegistry.instance.entries['tier4-abyssal-shipwreck']?.targetFps,
        45,
      );

      // Switch cleanly across Tags, NamsIdea, and LeastPlayed Audit tabs!
      await tester.tap(find.byKey(const Key('abyss-tab-tags')));
      await tester.pump();
      expect(find.byKey(const Key('abyssal-tags-card')), findsOneWidget);

      await tester.tap(find.byKey(const Key('abyss-tab-namsidea')));
      await tester.pump();
      expect(find.byKey(const Key('abyssal-namsidea-card')), findsOneWidget);

      await tester.tap(find.byKey(const Key('abyss-tab-audit')));
      await tester.pump();
      expect(find.byKey(const Key('abyssal-least-played-card')), findsOneWidget);

      // Return to Settings & triple-tap title -> reveals diagnostics card!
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
