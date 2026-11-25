import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../ocean_design_system.dart';
import '../ocean_scene_host.dart';

/// Tầng 4 — Đáy đại dương đen ngòm, chạm/vuốt phát sáng lân tinh + sóng sonar
/// soi lộ con tàu đắm cổ đại ẩn sâu dưới đáy vực thẳm.
///
/// Zero-delay artistic & thermal engineering:
/// - **Pre-baked Sunken Galleon Architectural Map (`ui.Image`)**: rich 17th-
///   century shipwreck (broken curved hull with timber ribs, ornate arched
///   stern cabin, snapped masts & tangled rigging, draped tattered sail, heavy
///   iron anchor + chain links, abyssal trench ledges & deep-sea corals) baked
///   ONCE per viewport size and fed into `shaders/abyssal_shipwreck.frag`.
/// - **0ms Instant Touch & Drag Lantern + Sonar Sweep (`45 fps` boost)**:
///   touching or dragging anywhere immediately ignites a luminous diver lantern
///   under your finger AND launches an expanding sonar pulse wave across the
///   entire trench that flashes the full shipwreck architecture in ghostly aqua
///   before fading smoothly back into obsidian darkness.
/// - **Event-Driven Abyssal Life (`0 fps` idle sleep -> self-lit creature wake)**:
///   sleeps at true `0 fps` between events; every 5–10s randomly (plus a quick
///   welcoming drift at ~0.9s) wakes for ~3.5s at `24 fps` as either a pulsing
///   bioluminescent jellyfish, deep-sea anglerfish lure, or rising cabin
///   bubbles glide past — casting REAL dynamic light onto the shipwreck planks!
class AbyssalShipwreckScene extends StatefulWidget {
  const AbyssalShipwreckScene({
    super.key,
    this.sceneId = 'tier4-abyssal-shipwreck',
    this.sceneLabel = 'Đáy tàu đắm (Vực thẳm)',
    this.controller,
    this.scrollListenable,
    this.reducedMotion = false,
    this.modalOpen = false,
    this.onTelemetryChanged,
  });

  final String sceneId;
  final String sceneLabel;
  final OceanSceneController? controller;
  final ValueListenable<bool>? scrollListenable;
  final bool reducedMotion;
  final bool modalOpen;
  final ValueChanged<OceanSceneTelemetry>? onTelemetryChanged;

  @override
  State<AbyssalShipwreckScene> createState() => AbyssalShipwreckSceneState();
}

enum _AbyssalCreatureKind { jellyfish, anglerLure, bubbleStream }

class _AbyssalParticle {
  _AbyssalParticle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.radius,
    required this.life,
    required this.maxLife,
    required this.color,
  });

  double x;
  double y;
  double vx;
  double vy;
  final double radius;
  double life;
  final double maxLife;
  final Color color;
}

class _AbyssalCreature {
  _AbyssalCreature({
    required this.kind,
    required this.startX,
    required this.startY,
    required this.vx,
    required this.vy,
    required this.duration,
    required this.phase,
  })  : x = startX,
        y = startY;

  final _AbyssalCreatureKind kind;
  final double startX;
  final double startY;
  double x;
  double y;
  final double vx;
  final double vy;
  final double duration;
  final double phase;
  double age = 0;

  double get intensity {
    final k = (age / duration).clamp(0.0, 1.0);
    // Smooth sine fade in & fade out
    return math.sin(k * math.pi);
  }

  bool get done => age >= duration;
}

class _AbyssalSim {
  final math.Random _rng = math.Random(9042);
  final List<_AbyssalParticle> particles = [];
  _AbyssalCreature? creature;

  double time = 0;
  Offset touchPos = const Offset(0.5, 0.62);
  double touchPower = 0;
  Offset trailPos = const Offset(0.5, 0.62);
  double trailPower = 0;
  Offset sonarOrigin = const Offset(0.5, 0.62);
  double sonarProgress = 2.0; // >= 1.0 = inactive
  bool pointerActive = false;

  int sonarTriggerCount = 0;
  int creatureSpawnCount = 0;

  void startTouch(Offset normPos, {bool launchSonar = true}) {
    if (touchPower > 0.15) {
      trailPos = touchPos;
      trailPower = math.max(trailPower, touchPower * 0.85);
    }
    touchPos = normPos;
    touchPower = 1.0;
    pointerActive = true;
    if (launchSonar) {
      sonarOrigin = normPos;
      sonarProgress = 0.001;
      sonarTriggerCount++;
    }
    _spawnBiolumParticles(normPos, count: launchSonar ? 12 : 3);
  }

  void moveTouch(Offset normPos) {
    final dist = (normPos - touchPos).distance;
    if (dist > 0.05) {
      trailPos = Offset.lerp(trailPos, touchPos, 0.45)!;
      trailPower = math.max(trailPower, 0.68);
      _spawnBiolumParticles(normPos, count: 2);
    }
    touchPos = normPos;
    touchPower = 1.0;
    pointerActive = true;
  }

  void endTouch() {
    pointerActive = false;
  }

  void spawnAutonomousCreature({_AbyssalCreatureKind? forcedKind}) {
    final kinds = _AbyssalCreatureKind.values;
    final kind = forcedKind ?? kinds[_rng.nextInt(kinds.length)];
    creatureSpawnCount++;
    switch (kind) {
      case _AbyssalCreatureKind.jellyfish:
        final fromLeft = _rng.nextBool();
        creature = _AbyssalCreature(
          kind: kind,
          startX: fromLeft ? 0.12 : 0.88,
          startY: 0.48 + _rng.nextDouble() * 0.24,
          vx: fromLeft ? 0.085 : -0.085,
          vy: -0.022,
          duration: 3.8,
          phase: _rng.nextDouble() * math.pi * 2,
        );
      case _AbyssalCreatureKind.anglerLure:
        final fromLeft = _rng.nextBool();
        creature = _AbyssalCreature(
          kind: kind,
          startX: fromLeft ? 0.08 : 0.92,
          startY: 0.60 + _rng.nextDouble() * 0.18,
          vx: fromLeft ? 0.12 : -0.12,
          vy: 0.006,
          duration: 3.4,
          phase: _rng.nextDouble() * math.pi * 2,
        );
      case _AbyssalCreatureKind.bubbleStream:
        final bx = 0.28 + _rng.nextDouble() * 0.46;
        creature = _AbyssalCreature(
          kind: kind,
          startX: bx,
          startY: 0.74,
          vx: 0.008,
          vy: -0.14,
          duration: 3.2,
          phase: _rng.nextDouble() * math.pi * 2,
        );
        for (var i = 0; i < 10; i++) {
          particles.add(
            _AbyssalParticle(
              x: bx + (_rng.nextDouble() - 0.5) * 0.07,
              y: 0.72 + _rng.nextDouble() * 0.08,
              vx: (_rng.nextDouble() - 0.5) * 0.015,
              vy: -(0.09 + _rng.nextDouble() * 0.08),
              radius: 1.5 + _rng.nextDouble() * 2.6,
              life: 0,
              maxLife: 2.2 + _rng.nextDouble() * 1.1,
              color: OceanPalette.lanternGlow,
            ),
          );
        }
    }
  }

  void _spawnBiolumParticles(Offset normPos, {required int count}) {
    for (var i = 0; i < count; i++) {
      if (particles.length >= 44) break;
      final angle = _rng.nextDouble() * math.pi * 2;
      final speed = 0.018 + _rng.nextDouble() * 0.055;
      particles.add(
        _AbyssalParticle(
          x: normPos.dx + (_rng.nextDouble() - 0.5) * 0.03,
          y: normPos.dy + (_rng.nextDouble() - 0.5) * 0.03,
          vx: math.cos(angle) * speed,
          vy: math.sin(angle) * speed - 0.025,
          radius: 1.1 + _rng.nextDouble() * 2.1,
          life: 0,
          maxLife: 1.4 + _rng.nextDouble() * 1.2,
          color: i % 4 == 0
              ? OceanPalette.warmAmber
              : OceanPalette.lanternGlow,
        ),
      );
    }
  }

  void step(double dt) {
    time += dt;

    if (!pointerActive) {
      touchPower = math.max(0.0, touchPower - dt * 0.42);
    }
    trailPower = math.max(0.0, trailPower - dt * 0.36);

    if (sonarProgress < 1.0) {
      sonarProgress += dt * 0.62; // sweeps whole trench in ~1.6s
    }

    final c = creature;
    if (c != null) {
      c.age += dt;
      c.x += c.vx * dt;
      c.y += c.vy * dt + math.sin(time * 2.8 + c.phase) * 0.012 * dt;
      if (c.done) creature = null;
    }

    for (var i = particles.length - 1; i >= 0; i--) {
      final pt = particles[i];
      pt.life += dt;
      pt.x += pt.vx * dt + math.sin(time * 3.0 + i) * 0.006 * dt;
      pt.y += pt.vy * dt;
      pt.vx *= math.pow(0.45, dt).toDouble();
      if (pt.life >= pt.maxLife) {
        particles.removeAt(i);
      }
    }
  }
}

class AbyssalShipwreckSceneState extends State<AbyssalShipwreckScene> {
  static ui.FragmentProgram? _cachedProgram;
  static Future<ui.FragmentProgram?>? _programLoad;

  final OceanSceneController _internalController = OceanSceneController();
  final _AbyssalSim _sim = _AbyssalSim();

  ui.FragmentProgram? _program;
  ui.Image? _shipTexture;
  Size _bakedSize = Size.zero;
  Timer? _idleCreatureTimer;
  final math.Random _timerRng = math.Random();

  OceanSceneController get _effectiveController =>
      widget.controller ?? _internalController;

  int get sonarTriggerCount => _sim.sonarTriggerCount;
  int get creatureSpawnCount => _sim.creatureSpawnCount;

  @override
  void initState() {
    super.initState();
    _program = _cachedProgram;
    if (_program == null) {
      unawaited(_loadShader());
    }
    // Quick welcoming abyssal creature drift (~0.9s) so the abyss never feels dead!
    _scheduleCreature(const Duration(milliseconds: 900));
  }

  Future<void> _loadShader() async {
    _programLoad ??= ui.FragmentProgram.fromAsset(
      'shaders/abyssal_shipwreck.frag',
    ).then<ui.FragmentProgram?>((program) {
      _cachedProgram = program;
      return program;
    }).catchError((Object _, StackTrace __) => null);

    final loaded = await _programLoad;
    if (!mounted || loaded == null) return;
    setState(() => _program = loaded);
  }

  void _scheduleCreature(Duration delay) {
    _idleCreatureTimer?.cancel();
    _idleCreatureTimer = Timer(delay, () {
      if (!mounted) return;
      final state = _effectiveController.telemetry?.state;
      final isVisible = state != OceanSceneLifecycleState.hibernated &&
          !widget.reducedMotion &&
          !widget.modalOpen;
      if (isVisible && !_sim.pointerActive) {
        _sim.spawnAutonomousCreature();
        _effectiveController.wakeForAmbientEvent(
          const Duration(milliseconds: 3900),
          fps: 24,
        );
      }
      // Next random abyssal life drift in 6-11 seconds
      _scheduleCreature(Duration(seconds: 6 + _timerRng.nextInt(6)));
    });
  }

  /// Immediately ignites the bioluminescent diver lantern + sonar pulse wave
  /// at [localPosition] with 0ms delay and silky 45 fps tracking!
  void igniteLanternDown(Offset localPosition, Size viewportSize) {
    if (viewportSize.isEmpty) return;
    final norm = Offset(
      (localPosition.dx / viewportSize.width).clamp(0.0, 1.0),
      (localPosition.dy / viewportSize.height).clamp(0.0, 1.0),
    );
    _sim.startTouch(norm, launchSonar: true);
    HapticFeedback.selectionClick();
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 3200),
      fps: 45,
    );
  }

  /// Smoothly drags the bioluminescent lantern beam across the sunken ship hull.
  void dragLantern(Offset localPosition, Size viewportSize) {
    if (viewportSize.isEmpty) return;
    final norm = Offset(
      (localPosition.dx / viewportSize.width).clamp(0.0, 1.0),
      (localPosition.dy / viewportSize.height).clamp(0.0, 1.0),
    );
    _sim.moveTouch(norm);
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2800),
      fps: 45,
    );
  }

  void releaseLantern() {
    _sim.endTouch();
  }

  /// Launches a full-screen sonar pulse from center to reveal the whole galleon.
  void triggerSonarSweep() {
    _sim.startTouch(const Offset(0.50, 0.62), launchSonar: true);
    HapticFeedback.lightImpact();
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 3200),
      fps: 45,
    );
  }

  void _ensureShipBaked(Size size) {
    if (size.isEmpty) return;
    if (_shipTexture != null &&
        (_bakedSize.width - size.width).abs() < 12 &&
        (_bakedSize.height - size.height).abs() < 12) {
      return;
    }
    try {
      final w = (size.width * 0.72).clamp(240.0, 720.0).round();
      final h = (size.height * 0.72).clamp(360.0, 1200.0).round();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      _paintDetailedSunkenGalleonMap(canvas, Size(w.toDouble(), h.toDouble()));
      final picture = recorder.endRecording();
      final img = picture.toImageSync(w, h);
      picture.dispose();
      _shipTexture?.dispose();
      _shipTexture = img;
      _bakedSize = size;
    } on Object {
      // Headless test fallback cleanly skips texture.
    }
  }

  @override
  void dispose() {
    _idleCreatureTimer?.cancel();
    _shipTexture?.dispose();
    _shipTexture = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OceanSceneHost(
        sceneId: widget.sceneId,
        sceneLabel: widget.sceneLabel,
        depthTier: 'Tầng 4',
        hibernatedColor: OceanPalette.abyssBlack,
        controller: _effectiveController,
        revealDuration: const Duration(milliseconds: 600),
        ambientFps: 24,
        eventDrivenIdle: true,
        reducedMotion: widget.reducedMotion,
        modalOpen: widget.modalOpen,
        scrollListenable: widget.scrollListenable,
        onTelemetryChanged: widget.onTelemetryChanged,
        onTickFrame: (frame) => _sim.step(frame.deltaSeconds),
        staticBackdropBuilder: (context, size) {
          _ensureShipBaked(size);
          return const ColoredBox(
            key: ValueKey('abyssal-shipwreck-frame0'),
            color: OceanPalette.abyssBlack,
          );
        },
        animatedLayerBuilder: (context, size, frameListenable) {
          _ensureShipBaked(size);
          return CustomPaint(
            key: const ValueKey('abyssal-shipwreck-animated'),
            painter: _AbyssalShipwreckPainter(
              program: _program,
              shipTexture: _shipTexture,
              sim: _sim,
              frameListenable: frameListenable,
            ),
            child: const SizedBox.expand(),
          );
        },
      );
}

/// Pre-bakes the intricate sunken 17th-century galleon relief map ONCE per
/// viewport size into RGB channels read by `abyssal_shipwreck.frag`:
/// - Blue channel: abyssal seabed cliffs, sandy dunes & deep corals
/// - Green channel: solid curved ship hull, quarterdeck, keel & masts
/// - Red channel: crisp architectural highlights (wooden ribs, planking seams,
///   broken gunports, arched stern cabin windows, rigging ropes, anchor chain,
///   tattered sail strips)
void _paintDetailedSunkenGalleonMap(Canvas canvas, Size size) {
  final w = size.width;
  final h = size.height;

  // 1. Abyssal canyon floor & rocky trench ridges (Blue channel)
  final floorPaint = Paint()..color = const Color.fromARGB(255, 18, 35, 195);
  final farTrench = Path()
    ..moveTo(0, h)
    ..lineTo(0, h * 0.72)
    ..quadraticBezierTo(w * 0.18, h * 0.65, w * 0.34, h * 0.74)
    ..quadraticBezierTo(w * 0.62, h * 0.80, w * 0.84, h * 0.69)
    ..lineTo(w, h * 0.73)
    ..lineTo(w, h)
    ..close();
  canvas.drawPath(farTrench, floorPaint);

  final nearDune = Path()
    ..moveTo(0, h)
    ..lineTo(0, h * 0.82)
    ..quadraticBezierTo(w * 0.25, h * 0.78, w * 0.52, h * 0.85)
    ..quadraticBezierTo(w * 0.78, h * 0.88, w, h * 0.80)
    ..lineTo(w, h)
    ..close();
  canvas.drawPath(
    nearDune,
    Paint()..color = const Color.fromARGB(255, 28, 52, 235),
  );

  // 2. Tilted 17th-century sunken galleon resting at -14 degrees on seabed
  canvas.save();
  canvas.translate(w * 0.52, h * 0.64);
  canvas.rotate(-0.22); // resting dramatically tilted in the abyss!

  final shipLen = w * 0.86;
  final shipH = shipLen * 0.36;

  // Main curved wooden hull silhouette (Green channel volume)
  final hullFill = Paint()..color = const Color.fromARGB(255, 65, 225, 95);
  final hullPath = Path()
    ..moveTo(-shipLen * 0.48, -shipH * 0.16) // sharp bowsprit prow
    ..quadraticBezierTo(
      -shipLen * 0.34,
      shipH * 0.46,
      -shipLen * 0.04,
      shipH * 0.50,
    )
    ..lineTo(shipLen * 0.34, shipH * 0.44)
    ..quadraticBezierTo(
      shipLen * 0.46,
      shipH * 0.24,
      shipLen * 0.48,
      -shipH * 0.36, // tall ornate stern castle!
    )
    ..lineTo(shipLen * 0.24, -shipH * 0.30)
    ..lineTo(shipLen * 0.18, -shipH * 0.12)
    ..lineTo(-shipLen * 0.14, -shipH * 0.08)
    // Dramatic jagged hull breach midships!
    ..lineTo(-shipLen * 0.19, shipH * 0.10)
    ..lineTo(-shipLen * 0.25, -shipH * 0.07)
    ..lineTo(-shipLen * 0.48, -shipH * 0.16)
    ..close();
  canvas.drawPath(hullPath, hullFill);

  // High-contrast structural details (Red channel -> gleams electric aqua/gold!)
  final detailStroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..color = const Color.fromARGB(255, 245, 195, 70);

  // Outer hull outline & keel beam
  canvas.drawPath(hullPath, detailStroke..strokeWidth = 2.6);

  // Curved timber plank strakes running bow to stern
  detailStroke.strokeWidth = 1.4;
  for (var i = 0; i < 4; i++) {
    final dy = -shipH * 0.02 + i * shipH * 0.115;
    final strake = Path()
      ..moveTo(-shipLen * 0.42 + i * 10, dy)
      ..quadraticBezierTo(0, dy + shipH * 0.09, shipLen * 0.42 - i * 4, dy - shipH * 0.08);
    canvas.drawPath(strake, detailStroke);
  }

  // Exposed curved wooden hull ribs inside the midship hull breach!
  detailStroke.strokeWidth = 2.2;
  for (var i = 0; i < 5; i++) {
    final rx = -shipLen * 0.28 + i * shipLen * 0.036;
    canvas.drawLine(
      Offset(rx, -shipH * 0.15),
      Offset(rx + 4, shipH * 0.28),
      detailStroke,
    );
  }

  // Row of dark recessed cannon gunports along the broadside
  final portFill = Paint()..color = const Color.fromARGB(255, 10, 28, 30);
  final portRim = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.3
    ..color = const Color.fromARGB(255, 255, 215, 80);
  for (var i = 0; i < 5; i++) {
    final px = -shipLen * 0.06 + i * shipLen * 0.078;
    final py = shipH * 0.08 - i * 2.5;
    final r = Rect.fromCenter(center: Offset(px, py), width: 10, height: 9);
    canvas.drawRect(r, portFill);
    canvas.drawRect(r, portRim);
  }

  // Ornate arched captain's stern cabin windows (catches warm amber lantern glow!)
  for (var i = 0; i < 3; i++) {
    final wx = shipLen * 0.28 + i * shipLen * 0.055;
    final wy = -shipH * 0.17 - i * 3.0;
    final win = RRect.fromRectAndCorners(
      Rect.fromCenter(center: Offset(wx, wy), width: 11, height: 18),
      topLeft: const Radius.circular(6),
      topRight: const Radius.circular(6),
    );
    canvas.drawRRect(win, Paint()..color = const Color.fromARGB(255, 255, 235, 110));
    canvas.drawRRect(win, portRim);
  }

  // Bowsprit spar jutting dramatically forward-left
  detailStroke.strokeWidth = 3.2;
  canvas.drawLine(
    Offset(-shipLen * 0.44, -shipH * 0.14),
    Offset(-shipLen * 0.66, -shipH * 0.44),
    detailStroke,
  );

  // Main mast (snapped cleanly partway up!) + crow's nest + yardarm
  detailStroke.strokeWidth = 4.6;
  canvas.drawLine(
    Offset(shipLen * 0.02, -shipH * 0.08),
    Offset(shipLen * 0.06, -shipH * 1.42),
    detailStroke,
  );
  // Broken top-mast splintered diagonally across
  detailStroke.strokeWidth = 3.0;
  canvas.drawLine(
    Offset(shipLen * 0.06, -shipH * 1.42),
    Offset(shipLen * 0.24, -shipH * 1.05),
    detailStroke,
  );
  // Cross yardarm & crow's nest platform
  detailStroke.strokeWidth = 2.8;
  canvas.drawLine(
    Offset(-shipLen * 0.16, -shipH * 0.92),
    Offset(shipLen * 0.26, -shipH * 0.80),
    detailStroke,
  );
  canvas.drawRect(
    Rect.fromCenter(
      center: Offset(shipLen * 0.045, -shipH * 1.06),
      width: 24,
      height: 7,
    ),
    Paint()..color = const Color.fromARGB(255, 240, 210, 80),
  );

  // Second snapped foremast leaning forward
  detailStroke.strokeWidth = 3.6;
  canvas.drawLine(
    Offset(-shipLen * 0.24, -shipH * 0.09),
    Offset(-shipLen * 0.30, -shipH * 0.96),
    detailStroke,
  );

  // Ghostly tattered sail drapes hanging from yardarm
  final sailFill = Paint()..color = const Color.fromARGB(255, 150, 175, 100);
  final sailPath = Path()
    ..moveTo(-shipLen * 0.13, -shipH * 0.90)
    ..lineTo(shipLen * 0.22, -shipH * 0.81)
    ..quadraticBezierTo(shipLen * 0.16, -shipH * 0.42, shipLen * 0.10, -shipH * 0.34)
    ..lineTo(shipLen * 0.04, -shipH * 0.54)
    ..lineTo(-shipLen * 0.03, -shipH * 0.36)
    ..lineTo(-shipLen * 0.09, -shipH * 0.58)
    ..close();
  canvas.drawPath(sailPath, sailFill);
  canvas.drawPath(sailPath, detailStroke..strokeWidth = 1.2);

  // Tangled rigging shrouds & stays (delicate spiderweb lines catching sonar!)
  detailStroke.strokeWidth = 1.1;
  final riggingPairs = [
    (Offset(shipLen * 0.045, -shipH * 1.06), Offset(-shipLen * 0.44, -shipH * 0.14)),
    (Offset(shipLen * 0.045, -shipH * 1.06), Offset(shipLen * 0.42, -shipH * 0.30)),
    (Offset(shipLen * 0.06, -shipH * 1.40), Offset(-shipLen * 0.62, -shipH * 0.40)),
    (Offset(-shipLen * 0.30, -shipH * 0.96), Offset(-shipLen * 0.64, -shipH * 0.42)),
    (Offset(-shipLen * 0.30, -shipH * 0.96), Offset(shipLen * 0.04, -shipH * 0.72)),
  ];
  for (final pair in riggingPairs) {
    canvas.drawLine(pair.$1, pair.$2, detailStroke);
  }
  // Rope ladder shroud ratlines
  for (var i = 0; i < 6; i++) {
    final t = i / 5.0;
    final y = -shipH * 0.18 - t * shipH * 0.68;
    final x1 = shipLen * 0.05 + (1 - t) * shipLen * 0.10;
    final x2 = shipLen * 0.05 + (1 - t) * shipLen * 0.18;
    canvas.drawLine(Offset(x1, y), Offset(x2, y), detailStroke);
  }

  canvas.restore();

  // 3. Heavy iron anchor + chain links trailing down-left onto the seabed
  final chainPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.0
    ..color = const Color.fromARGB(255, 250, 210, 75);
  var cx = w * 0.19;
  var cy = h * 0.66;
  for (var i = 0; i < 11; i++) {
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, cy), width: 7, height: 11),
      chainPaint,
    );
    cx += (i < 5 ? -3.0 : 5.5);
    cy += 11.5;
  }
  // Anchor flukes & crossbar buried in seabed silt
  final ax = cx + 4;
  final ay = cy + 6;
  chainPaint.strokeWidth = 3.2;
  canvas.drawLine(Offset(ax, ay - 22), Offset(ax, ay + 14), chainPaint);
  canvas.drawLine(Offset(ax - 12, ay - 14), Offset(ax + 12, ay - 14), chainPaint);
  final anchorArc = Path()
    ..moveTo(ax - 22, ay + 2)
    ..quadraticBezierTo(ax, ay + 24, ax + 22, ay + 2);
  canvas.drawPath(anchorArc, chainPaint);

  // 4. Deep-sea coral fans & sea-grass colonizing the wreck floor
  final coralStroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.8
    ..color = const Color.fromARGB(255, 195, 145, 240);
  for (final bx in [0.11, 0.26, 0.78, 0.88]) {
    final base = Offset(w * bx, h * 0.84);
    for (var b = -2; b <= 2; b++) {
      canvas.drawLine(
        base,
        base + Offset(b * 9.0, -24.0 - (2 - b.abs()) * 9.0),
        coralStroke,
      );
    }
  }
}

class _AbyssalShipwreckPainter extends CustomPainter {
  _AbyssalShipwreckPainter({
    required this.program,
    required this.shipTexture,
    required this.sim,
    required this.frameListenable,
  }) : super(repaint: frameListenable);

  final ui.FragmentProgram? program;
  final ui.Image? shipTexture;
  final _AbyssalSim sim;
  final ValueListenable<OceanSceneFrame> frameListenable;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final creature = sim.creature;
    final creaturePos = creature != null
        ? Offset(creature.x, creature.y)
        : const Offset(-1.0, -1.0);
    final creaturePower = creature?.intensity ?? 0.0;

    // 1. GPU Per-Pixel Dynamic Lantern + Sonar Sweep + Shipwreck Caustic Shader
    final shaderProgram = program;
    final tex = shipTexture;
    var renderedShader = false;
    if (shaderProgram != null && tex != null) {
      try {
        final shader = shaderProgram.fragmentShader()
          ..setFloat(0, size.width)
          ..setFloat(1, size.height)
          ..setFloat(2, sim.time)
          ..setFloat(3, sim.touchPos.dx)
          ..setFloat(4, sim.touchPos.dy)
          ..setFloat(5, sim.touchPower)
          ..setFloat(6, sim.trailPos.dx)
          ..setFloat(7, sim.trailPos.dy)
          ..setFloat(8, sim.trailPower)
          ..setFloat(9, sim.sonarOrigin.dx)
          ..setFloat(10, sim.sonarOrigin.dy)
          ..setFloat(11, sim.sonarProgress)
          ..setFloat(12, creaturePos.dx)
          ..setFloat(13, creaturePos.dy)
          ..setFloat(14, creaturePower)
          ..setImageSampler(0, tex);
        canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
        renderedShader = true;
      } on Object {
        renderedShader = false;
      }
    }

    if (!renderedShader) {
      _paintCanvasFallback(canvas, size, creaturePos, creaturePower);
    }

    // 2. Crisp overlay of the autonomous abyssal creature (jellyfish / angler lure)
    if (creature != null && creaturePower > 0.02) {
      _paintAbyssalCreature(canvas, size, creature, creaturePower);
    }

    // 3. Bioluminescent plankton & bubble sparkles drifting from touch/ship
    final pPaint = Paint()..style = PaintingStyle.fill;
    for (final pt in sim.particles) {
      final k = (pt.life / pt.maxLife).clamp(0.0, 1.0);
      final fade = math.sin(k * math.pi);
      pPaint.color = pt.color.withValues(alpha: 0.72 * fade);
      canvas.drawCircle(
        Offset(pt.x * size.width, pt.y * size.height),
        pt.radius * (0.65 + 0.35 * fade),
        pPaint,
      );
    }
  }

  void _paintAbyssalCreature(
    Canvas canvas,
    Size size,
    _AbyssalCreature c,
    double power,
  ) {
    final pos = Offset(c.x * size.width, c.y * size.height);
    final t = sim.time;
    switch (c.kind) {
      case _AbyssalCreatureKind.jellyfish:
        final pulse = math.sin(t * 3.8 + c.phase);
        final bellW = 24.0 + pulse * 4.5;
        final bellH = 17.0 - pulse * 2.5;
        // Soft ethereal translucent jellyfish bell
        final bell = Path()
          ..moveTo(pos.dx - bellW * 0.5, pos.dy)
          ..quadraticBezierTo(pos.dx, pos.dy - bellH * 1.45, pos.dx + bellW * 0.5, pos.dy)
          ..quadraticBezierTo(pos.dx, pos.dy + bellH * 0.25, pos.dx - bellW * 0.5, pos.dy)
          ..close();
        canvas.drawPath(
          bell,
          Paint()
            ..shader = RadialGradient(
              colors: [
                OceanPalette.lanternGlow.withValues(alpha: 0.78 * power),
                OceanPalette.biolumAqua.withValues(alpha: 0.34 * power),
                Colors.transparent,
              ],
            ).createShader(
              Rect.fromCenter(center: pos, width: bellW * 1.5, height: bellH * 2.0),
            ),
        );
        // Trailing sinuous bioluminescent tentacles
        final tentaclePaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..strokeCap = StrokeCap.round
          ..color = OceanPalette.sunlitCyan.withValues(alpha: 0.52 * power);
        for (var i = -2; i <= 2; i++) {
          final sx = pos.dx + i * 4.2;
          final len = 26.0 + (2 - i.abs()) * 10.0;
          final sway = math.sin(t * 4.0 + i + c.phase) * 7.0;
          final trail = Path()
            ..moveTo(sx, pos.dy + 2)
            ..quadraticBezierTo(sx + sway, pos.dy + len * 0.55, sx - sway * 0.6, pos.dy + len);
          canvas.drawPath(trail, tentaclePaint);
        }
      case _AbyssalCreatureKind.anglerLure:
        // Glowing deep-sea angler esca orb + faint dark-aqua dorsal fin shadow
        canvas.drawCircle(
          pos,
          16,
          Paint()
            ..shader = RadialGradient(
              colors: [
                OceanPalette.warmAmber.withValues(alpha: 0.65 * power),
                OceanPalette.biolumAqua.withValues(alpha: 0.18 * power),
                Colors.transparent,
              ],
            ).createShader(Rect.fromCircle(center: pos, radius: 16)),
        );
        canvas.drawCircle(
          pos,
          3.2,
          Paint()..color = Colors.white.withValues(alpha: 0.90 * power),
        );
      case _AbyssalCreatureKind.bubbleStream:
        // Illuminated by rising bubbles + shader aura already
        break;
    }
  }

  void _paintCanvasFallback(
    Canvas canvas,
    Size size,
    Offset creaturePos,
    double creaturePower,
  ) {
    canvas.drawRect(Offset.zero & size, Paint()..color = OceanPalette.abyssBlack);

    void drawLightPool(Offset norm, double power, double radius) {
      if (power <= 0.01) return;
      final center = Offset(norm.dx * size.width, norm.dy * size.height);
      final rect = Rect.fromCircle(center: center, radius: radius);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              OceanPalette.lanternGlow.withValues(alpha: 0.34 * power),
              const Color(0xFF0A3E52).withValues(alpha: 0.16 * power),
              Colors.transparent,
            ],
          ).createShader(rect),
      );
    }

    drawLightPool(sim.touchPos, sim.touchPower, 155);
    drawLightPool(sim.trailPos, sim.trailPower * 0.7, 115);
    if (creaturePower > 0.02) drawLightPool(creaturePos, creaturePower, 120);

    if (sim.sonarProgress > 0 && sim.sonarProgress < 1.0) {
      final center = Offset(
        sim.sonarOrigin.dx * size.width,
        sim.sonarOrigin.dy * size.height,
      );
      final fade = 1.0 - sim.sonarProgress;
      canvas.drawCircle(
        center,
        sim.sonarProgress * size.longestSide * 0.85,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4 * fade
          ..color = OceanPalette.lanternGlow.withValues(alpha: 0.65 * fade),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AbyssalShipwreckPainter oldDelegate) =>
      oldDelegate.program != program || oldDelegate.shipTexture != shipTexture;
}
