import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../ocean_art_plate_loader.dart';
import '../ocean_design_system.dart';
import '../ocean_scene_host.dart';

/// Tầng 0 — *The Great Blue Hole* (Hố Xanh Đại Dương — Đa Sóng Khúc Xạ Mượt).
///
/// Uses a **6-slot independent wave superposition buffer** so tapping rapidly
/// anywhere on the ocean surface spawns multiple overlapping concentric optical
/// refraction rings that cross and interfere physically — ZERO snap or jitter!
class GreatBlueHoleScene extends StatefulWidget {
  const GreatBlueHoleScene({
    super.key,
    this.controller,
    this.scrollListenable,
    this.reducedMotion = false,
    this.paused = false,
    this.modalOpen = false,
  });

  final OceanSceneController? controller;
  final ValueListenable<bool>? scrollListenable;
  final bool reducedMotion;
  final bool paused;
  final bool modalOpen;

  @override
  State<GreatBlueHoleScene> createState() => GreatBlueHoleSceneState();
}

class _WaterRippleSlot {
  double x = 0.5;
  double y = 0.4;
  double age = 1.2;
  double power = 0.0;

  bool get isActive => age < 1.0 && power > 0.005;
}

class GreatBlueHoleSceneState extends State<GreatBlueHoleScene> {
  static const int _maxRipples = 6;

  late final OceanSceneController _effectiveController =
      widget.controller ?? OceanSceneController();

  ui.FragmentProgram? _program;
  ui.Image? _holePlate;

  final List<_WaterRippleSlot> _ripples = List<_WaterRippleSlot>.generate(
    _maxRipples,
    (_) => _WaterRippleSlot(),
  );
  int _nextSlot = 0;
  int _rippleCount = 0;

  /// Total ripples triggered since mount (diagnostic / tests).
  int get rippleCount => _rippleCount;

  /// Count of currently active simultaneously expanding ripples (proves zero overwrite!).
  int get activeRippleCount => _ripples.where((r) => r.isActive).length;

  @override
  void initState() {
    super.initState();
    _program = OceanArtAssets.cachedProgram(OceanArtAssets.greatBlueHoleShader);
    _holePlate = OceanArtAssets.cachedPlate(OceanArtAssets.greatBlueHolePlate);
    unawaited(_loadAssets());
  }

  Future<void> _loadAssets() async {
    final results = await Future.wait<Object?>([
      OceanArtAssets.loadProgram(OceanArtAssets.greatBlueHoleShader),
      OceanArtAssets.loadPlate(OceanArtAssets.greatBlueHolePlate),
    ]);
    if (!mounted) return;
    setState(() {
      _program = results[0] as ui.FragmentProgram?;
      _holePlate = results[1] as ui.Image?;
    });
  }

  /// Spawns a new independent optical refraction ripple in the next free/oldest
  /// slot so rapid taps create multiple intersecting waves with zero jitter.
  void triggerWaterRipple(Offset localPosition, Size viewportSize) {
    if (viewportSize.width <= 0 || viewportSize.height <= 0) return;
    // Prefer an inactive slot first; only recycle the oldest slot if all 6 are live.
    var slotIndex = _ripples.indexWhere((r) => !r.isActive);
    if (slotIndex < 0) {
      slotIndex = _nextSlot;
      _nextSlot = (_nextSlot + 1) % _maxRipples;
    } else {
      _nextSlot = (slotIndex + 1) % _maxRipples;
    }

    final slot = _ripples[slotIndex];
    slot
      ..x = (localPosition.dx / viewportSize.width).clamp(0.03, 0.97)
      ..y = (localPosition.dy / viewportSize.height).clamp(0.03, 0.97)
      ..age = 0.001
      ..power = 1.0;

    _rippleCount++;
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2600),
      fps: 30,
    );
  }

  void _stepPhysics(OceanSceneFrame frame) {
    final dt = frame.deltaSeconds.clamp(0.0, 0.08);
    if (dt <= 0) return;
    for (final r in _ripples) {
      if (r.age < 1.0) {
        r.age = (r.age + dt * 0.44).clamp(0.0, 1.05);
        r.power = (1.0 - r.age).clamp(0.0, 1.0);
      } else {
        r.power = 0.0;
      }
    }
  }

  @override
  Widget build(BuildContext context) => OceanSceneHost(
        sceneId: 'tier0-great-blue-hole',
        sceneLabel: 'Hố Xanh Đại Dương',
        depthTier: 'Tầng 0',
        hibernatedColor: OceanPalette.abyssBlack,
        controller: _effectiveController,
        revealDuration: const Duration(milliseconds: 4500),
        ambientFps: 20,
        reducedMotion: widget.reducedMotion,
        paused: widget.paused,
        modalOpen: widget.modalOpen,
        scrollListenable: widget.scrollListenable,
        onTickFrame: _stepPhysics,
        staticBackdropBuilder: (context, size) => Stack(
          key: const ValueKey('great-blue-hole-frame0'),
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: OceanPalette.trenchInk),
            Image.asset(
              OceanArtAssets.greatBlueHolePlate,
              fit: BoxFit.cover,
              alignment: const Alignment(0, -0.35),
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.0, 0.14, 0.56, 1.0],
                  colors: [
                    Color(0x50020A16),
                    Color(0x00020A16),
                    Color(0x16020A16),
                    Color(0x80020812),
                  ],
                ),
              ),
            ),
          ],
        ),
        animatedLayerBuilder: (context, size, frameListenable) => CustomPaint(
          key: const ValueKey('great-blue-hole-animated'),
          painter: _GreatBlueHolePainter(
            frameListenable: frameListenable,
            program: _program,
            holePlate: _holePlate,
            ripples: _ripples,
          ),
          size: size,
        ),
      );
}

class _GreatBlueHolePainter extends CustomPainter {
  _GreatBlueHolePainter({
    required this.frameListenable,
    required this.program,
    required this.holePlate,
    required this.ripples,
  }) : super(repaint: frameListenable);

  final ValueListenable<OceanSceneFrame> frameListenable;
  final ui.FragmentProgram? program;
  final ui.Image? holePlate;
  final List<_WaterRippleSlot> ripples;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final prog = program;
    final plate = holePlate;
    if (prog == null || plate == null) return;

    final frame = frameListenable.value;
    final uvRect = OceanArtAssets.computeCoverUvRect(
      size,
      plate.width,
      plate.height,
      verticalBias: -0.35,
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
      ..setFloat(7, frame.progress.overall);

    for (var i = 0; i < 6; i++) {
      final base = 8 + i * 4;
      final r = ripples[i];
      shader
        ..setFloat(base, r.x)
        ..setFloat(base + 1, r.y)
        ..setFloat(base + 2, r.age)
        ..setFloat(base + 3, r.power);
    }
    shader.setImageSampler(0, plate);

    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _GreatBlueHolePainter oldDelegate) =>
      oldDelegate.program != program || oldDelegate.holePlate != holePlate;
}
