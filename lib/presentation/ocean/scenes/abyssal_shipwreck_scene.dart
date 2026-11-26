import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../ocean_art_plate_loader.dart';
import '../ocean_design_system.dart';
import '../ocean_scene_host.dart';

/// Tầng 4 — *The Sunken Wreck* (Xác Tàu Đắm & Đèn Pin Thợ Lặn Trong Nước Đục).
///
/// Architectural pivot:
/// - Replaces procedural vector ship lines with real deep-sea rusted steel
///   shipwreck photography (`assets/ocean/abyssal_wreck.webp`) lit strictly
///   by a physical murky-water diver's flashlight GLSL FragmentShader
///   (`shaders/abyssal_shipwreck.frag`).
/// - Untouched state rests in eerie abyssal darkness (`~2.5%` ghostly presence)
///   and sleeps at `0 fps` (`eventDrivenIdle: true`).
/// - Touching or dragging ignites an immediate 0ms soft volumetric diver torch
///   revealing corroded steel, barnacles, hollow doorways, and glinting marine
///   snow strictly inside the illuminated cone (`45 fps` smooth tracking).
/// - Every `7–14s` while idle, a quiet distant overhead beam drift + tiny dark
///   micro-fish specks & rising bubble filament wakes briefly then returns to
///   `0 fps` sleep.
class AbyssalShipwreckScene extends StatefulWidget {
  const AbyssalShipwreckScene({
    super.key,
    this.controller,
    this.scrollListenable,
    this.reducedMotion = false,
    this.modalOpen = false,
  });

  final OceanSceneController? controller;
  final ValueListenable<bool>? scrollListenable;
  final bool reducedMotion;
  final bool modalOpen;

  @override
  State<AbyssalShipwreckScene> createState() => AbyssalShipwreckSceneState();
}

class AbyssalShipwreckSceneState extends State<AbyssalShipwreckScene> {
  late final OceanSceneController _effectiveController =
      widget.controller ?? OceanSceneController();
  final math.Random _rng = math.Random(4049);

  ui.FragmentProgram? _program;
  ui.Image? _wreckPlate;
  Timer? _ambientScheduler;

  // Diver flashlight optical state (normalized 0..1)
  Offset _touchPos = const Offset(0.50, 0.56);
  double _touchPower = 0.0;
  bool _pointerHeld = false;

  Offset _trailPos = const Offset(0.50, 0.56);
  double _trailPower = 0.0;

  // Broad deep-sea headlamp/sonar sweep
  Offset _scanOrigin = const Offset(0.50, 0.56);
  double _scanProgress = 1.2;

  // Periodic subtle ambient deep-water drift (distant shaft + micro-fish specks)
  Offset _ambientPos = const Offset(0.52, 0.34);
  double _ambientPower = 0.0;
  double _ambientAge = 10.0;
  double _ambientDuration = 4.6;
  bool _ambientMovingRight = true;

  // Lightweight micro-fish specks & rising bubble filament (0..1 normalized)
  final List<_AbyssMicroSpeck> _microFish = <_AbyssMicroSpeck>[];
  final List<_AbyssBubble> _bubbles = <_AbyssBubble>[];

  int _sonarTriggerCount = 0;
  int _ambientEventCount = 0;

  /// Diagnostic counter for widget tests.
  int get sonarTriggerCount => _sonarTriggerCount;

  /// Diagnostic counter for periodic idle deep-water events.
  int get ambientEventCount => _ambientEventCount;

  @override
  void initState() {
    super.initState();
    _program = OceanArtAssets.cachedProgram(OceanArtAssets.abyssalWreckShader);
    _wreckPlate = OceanArtAssets.cachedPlate(OceanArtAssets.abyssalWreckPlate);
    unawaited(_loadAssets());
    _scheduleNextAmbientEvent(initial: true);
  }

  Future<void> _loadAssets() async {
    final results = await Future.wait<Object?>([
      OceanArtAssets.loadProgram(OceanArtAssets.abyssalWreckShader),
      OceanArtAssets.loadPlate(OceanArtAssets.abyssalWreckPlate),
    ]);
    if (!mounted) return;
    setState(() {
      _program = results[0] as ui.FragmentProgram?;
      _wreckPlate = results[1] as ui.Image?;
    });
  }

  void _scheduleNextAmbientEvent({bool initial = false}) {
    _ambientScheduler?.cancel();
    if (widget.reducedMotion) return;
    final delayMs = initial ? 950 : 7500 + _rng.nextInt(6500);
    _ambientScheduler = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted || widget.reducedMotion) return;
      _spawnQuietAmbientDrift();
      _scheduleNextAmbientEvent();
    });
  }

  void _spawnQuietAmbientDrift() {
    final state = _effectiveController.telemetry?.state;
    if (state == OceanSceneLifecycleState.hibernated ||
        state == OceanSceneLifecycleState.scrollFrozen ||
        state == OceanSceneLifecycleState.staticFrame0) {
      return;
    }
    _ambientEventCount++;
    _ambientAge = 0.0;
    _ambientDuration = 4.2 + _rng.nextDouble() * 1.4;
    _ambientMovingRight = _rng.nextBool();
    final startX = _ambientMovingRight ? 0.16 : 0.84;
    final baseY = 0.24 + _rng.nextDouble() * 0.26;
    _ambientPos = Offset(startX, baseY);

    // Spawn 7 tiny dark fish specks (2-4px silhouettes) like deep-sea photography
    _microFish.clear();
    for (var i = 0; i < 7; i++) {
      _microFish.add(
        _AbyssMicroSpeck(
          x: startX + (_rng.nextDouble() - 0.5) * 0.14,
          y: baseY + (_rng.nextDouble() - 0.5) * 0.12,
          vx: (_ambientMovingRight ? 1.0 : -1.0) *
              (0.055 + _rng.nextDouble() * 0.035),
          vy: (_rng.nextDouble() - 0.5) * 0.012,
          size: 1.8 + _rng.nextDouble() * 1.6,
          phase: _rng.nextDouble() * math.pi * 2,
        ),
      );
    }

    // Spawn a quiet slow rising bubble filament from the lower wreck hull
    _bubbles.clear();
    final ventX = 0.30 + _rng.nextDouble() * 0.42;
    for (var i = 0; i < 6; i++) {
      _bubbles.add(
        _AbyssBubble(
          x: ventX + (_rng.nextDouble() - 0.5) * 0.05,
          y: 0.72 + _rng.nextDouble() * 0.16,
          vy: -(0.075 + _rng.nextDouble() * 0.055),
          radius: 1.2 + _rng.nextDouble() * 1.8,
          wobblePhase: _rng.nextDouble() * math.pi * 2,
        ),
      );
    }

    _effectiveController.wakeForAmbientEvent(
      Duration(milliseconds: (_ambientDuration * 1000).round()),
      fps: 22,
    );
  }

  /// Immediately ignites the murky-water diver flashlight at [localPosition].
  void igniteLanternDown(Offset localPosition, Size viewportSize) {
    if (viewportSize.width <= 0 || viewportSize.height <= 0) return;
    final nx = (localPosition.dx / viewportSize.width).clamp(0.02, 0.98);
    final ny = (localPosition.dy / viewportSize.height).clamp(0.02, 0.98);
    if (_touchPower > 0.25) {
      _trailPos = _touchPos;
      _trailPower = (_touchPower * 0.72).clamp(0.0, 0.85);
    }
    _touchPos = Offset(nx, ny);
    _touchPower = 1.0;
    _pointerHeld = true;
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 3200),
      fps: 45,
    );
  }

  /// Tracks the diver's flashlight smoothly as the finger drags over the wreck.
  void dragLantern(Offset localPosition, Size viewportSize) {
    if (viewportSize.width <= 0 || viewportSize.height <= 0) return;
    final nx = (localPosition.dx / viewportSize.width).clamp(0.02, 0.98);
    final ny = (localPosition.dy / viewportSize.height).clamp(0.02, 0.98);
    _trailPos = Offset.lerp(_trailPos, _touchPos, 0.24)!;
    _trailPower = math.max(_trailPower, 0.62);
    _touchPos = Offset(nx, ny);
    _touchPower = 1.0;
    _pointerHeld = true;
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2800),
      fps: 45,
    );
  }

  /// Releases pointer hold so the diver's beam softly fades back into abyssal dark.
  void releaseLantern() {
    _pointerHeld = false;
  }

  /// Sweeps a broad underwater searchlight/sonar pulse across the sunken hull.
  void triggerSonarSweep({Offset? origin, Size? viewportSize}) {
    if (origin != null &&
        viewportSize != null &&
        viewportSize.width > 0 &&
        viewportSize.height > 0) {
      _scanOrigin = Offset(
        (origin.dx / viewportSize.width).clamp(0.05, 0.95),
        (origin.dy / viewportSize.height).clamp(0.05, 0.95),
      );
    } else {
      _scanOrigin = _touchPower > 0.15 ? _touchPos : const Offset(0.50, 0.58);
    }
    _scanProgress = 0.001;
    _sonarTriggerCount++;
    HapticFeedback.selectionClick();
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 3000),
      fps: 45,
    );
  }

  void _stepPhysics(OceanSceneFrame frame) {
    final dt = frame.deltaSeconds.clamp(0.0, 0.08);
    if (dt <= 0) return;

    if (!_pointerHeld && _touchPower > 0) {
      _touchPower = (_touchPower - dt * 0.68).clamp(0.0, 1.0);
    }
    if (_trailPower > 0) {
      _trailPos = Offset.lerp(_trailPos, _touchPos, (dt * 3.0).clamp(0.0, 1.0))!;
      _trailPower =
          (_trailPower - dt * (_pointerHeld ? 0.32 : 0.76)).clamp(0.0, 1.0);
    }
    if (_scanProgress < 1.0) {
      _scanProgress = (_scanProgress + dt * 0.42).clamp(0.0, 1.05);
    }

    if (_ambientAge < _ambientDuration) {
      _ambientAge += dt;
      final t = (_ambientAge / _ambientDuration).clamp(0.0, 1.0);
      _ambientPower = math.sin(t * math.pi).clamp(0.0, 1.0);
      final targetX = _ambientMovingRight ? 0.84 : 0.16;
      _ambientPos = Offset(
        ui.lerpDouble(_ambientPos.dx, targetX, dt * 0.45)!,
        _ambientPos.dy + math.sin(frame.elapsedSeconds * 1.1) * dt * 0.012,
      );
      for (final f in _microFish) {
        f.x += f.vx * dt;
        f.y += (f.vy + math.sin(frame.elapsedSeconds * 2.2 + f.phase) * 0.006) *
            dt;
      }
      for (final b in _bubbles) {
        b.y += b.vy * dt;
        b.x += math.sin(frame.elapsedSeconds * 2.8 + b.wobblePhase) * dt * 0.008;
      }
    } else {
      _ambientPower = 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant AbyssalShipwreckScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reducedMotion != widget.reducedMotion) {
      if (widget.reducedMotion) {
        _ambientScheduler?.cancel();
      } else {
        _scheduleNextAmbientEvent(initial: true);
      }
    }
  }

  @override
  void dispose() {
    _ambientScheduler?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OceanSceneHost(
        sceneId: 'tier4-abyssal-shipwreck',
        sceneLabel: 'Xác tàu đắm · Đèn pin thợ lặn',
        depthTier: 'Tầng 4',
        hibernatedColor: OceanPalette.abyssBlack,
        controller: _effectiveController,
        revealDuration: const Duration(milliseconds: 4500),
        ambientFps: 20,
        eventDrivenIdle: true,
        reducedMotion: widget.reducedMotion,
        modalOpen: widget.modalOpen,
        scrollListenable: widget.scrollListenable,
        onTickFrame: _stepPhysics,
        staticBackdropBuilder: (context, size) => ColoredBox(
          key: const ValueKey('abyssal-shipwreck-frame0'),
          color: OceanPalette.abyssBlack,
          child: widget.reducedMotion
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    Opacity(
                      opacity: 0.16,
                      child: Image.asset(
                        OceanArtAssets.abyssalWreckPlate,
                        fit: BoxFit.cover,
                        alignment: const Alignment(0, 0.2),
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0xD9020710),
                            Color(0xA8020812),
                            Color(0xD901050C),
                          ],
                        ),
                      ),
                    ),
                  ],
                )
              : const SizedBox.expand(),
        ),
        animatedLayerBuilder: (context, size, frameListenable) => CustomPaint(
          key: const ValueKey('abyssal-shipwreck-animated'),
          painter: _AbyssalWreckPainter(
            frameListenable: frameListenable,
            program: _program,
            wreckPlate: _wreckPlate,
            readState: () => _AbyssalRenderState(
              touchPos: _touchPos,
              touchPower: _touchPower,
              trailPos: _trailPos,
              trailPower: _trailPower,
              scanOrigin: _scanOrigin,
              scanProgress: _scanProgress,
              ambientPos: _ambientPos,
              ambientPower: _ambientPower,
              microFish: _microFish,
              bubbles: _bubbles,
            ),
          ),
          size: size,
        ),
      );
}

class _AbyssMicroSpeck {
  _AbyssMicroSpeck({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.size,
    required this.phase,
  });

  double x;
  double y;
  final double vx;
  final double vy;
  final double size;
  final double phase;
}

class _AbyssBubble {
  _AbyssBubble({
    required this.x,
    required this.y,
    required this.vy,
    required this.radius,
    required this.wobblePhase,
  });

  double x;
  double y;
  final double vy;
  final double radius;
  final double wobblePhase;
}

class _AbyssalRenderState {
  const _AbyssalRenderState({
    required this.touchPos,
    required this.touchPower,
    required this.trailPos,
    required this.trailPower,
    required this.scanOrigin,
    required this.scanProgress,
    required this.ambientPos,
    required this.ambientPower,
    required this.microFish,
    required this.bubbles,
  });

  final Offset touchPos;
  final double touchPower;
  final Offset trailPos;
  final double trailPower;
  final Offset scanOrigin;
  final double scanProgress;
  final Offset ambientPos;
  final double ambientPower;
  final List<_AbyssMicroSpeck> microFish;
  final List<_AbyssBubble> bubbles;
}

class _AbyssalWreckPainter extends CustomPainter {
  _AbyssalWreckPainter({
    required this.frameListenable,
    required this.program,
    required this.wreckPlate,
    required this.readState,
  }) : super(repaint: frameListenable);

  final ValueListenable<OceanSceneFrame> frameListenable;
  final ui.FragmentProgram? program;
  final ui.Image? wreckPlate;
  final _AbyssalRenderState Function() readState;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final frame = frameListenable.value;
    final st = readState();
    final prog = program;
    final plate = wreckPlate;

    if (prog != null && plate != null) {
      final uvRect = OceanArtAssets.computeCoverUvRect(
        size,
        plate.width,
        plate.height,
        verticalBias: 0.2,
      );
      final shader = prog.fragmentShader();
      shader
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        ..setFloat(2, uvRect.ox)
        ..setFloat(3, uvRect.oy)
        ..setFloat(4, uvRect.sx)
        ..setFloat(5, uvRect.sy)
        ..setFloat(6, frame.elapsedSeconds)
        ..setFloat(7, frame.progress.overall)
        ..setFloat(8, st.touchPos.dx)
        ..setFloat(9, st.touchPos.dy)
        ..setFloat(10, st.touchPower)
        ..setFloat(11, st.trailPos.dx)
        ..setFloat(12, st.trailPos.dy)
        ..setFloat(13, st.trailPower)
        ..setFloat(14, st.scanOrigin.dx)
        ..setFloat(15, st.scanOrigin.dy)
        ..setFloat(16, st.scanProgress)
        ..setFloat(17, st.ambientPos.dx)
        ..setFloat(18, st.ambientPos.dy)
        ..setFloat(19, st.ambientPower)
        ..setImageSampler(0, plate);
      canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
    } else {
      // Minimal dark fallback for headless tests before shader/plate resolve.
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = OceanPalette.abyssBlack,
      );
      if (st.touchPower > 0.02) {
        final center = Offset(
          st.touchPos.dx * size.width,
          st.touchPos.dy * size.height,
        );
        final r = size.shortestSide * 0.42;
        canvas.drawCircle(
          center,
          r,
          Paint()
            ..shader = ui.Gradient.radial(
              center,
              r,
              [
                Color.fromRGBO(160, 215, 224, 0.22 * st.touchPower),
                const Color(0x00000000),
              ],
            ),
        );
      }
    }

    // Subtle distant micro-fish specks & rising bubble filament during ambient wake
    if (st.ambientPower > 0.02) {
      final speckPaint = Paint()
        ..color = Color.fromRGBO(6, 18, 28, 0.58 * st.ambientPower)
        ..style = PaintingStyle.fill;
      for (final f in st.microFish) {
        final p = Offset(f.x * size.width, f.y * size.height);
        canvas.drawOval(
          Rect.fromCenter(center: p, width: f.size * 2.1, height: f.size),
          speckPaint,
        );
      }

      final bubblePaint = Paint()
        ..color = Color.fromRGBO(152, 206, 218, 0.24 * st.ambientPower)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85;
      for (final b in st.bubbles) {
        if (b.y < 0.05 || b.y > 0.96) continue;
        final p = Offset(b.x * size.width, b.y * size.height);
        canvas.drawCircle(p, b.radius, bubblePaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AbyssalWreckPainter oldDelegate) =>
      oldDelegate.program != program || oldDelegate.wreckPlate != wreckPlate;
}
