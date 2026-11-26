import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../ocean_art_plate_loader.dart';
import '../ocean_design_system.dart';
import '../ocean_scene_host.dart';

/// Tầng 0 — *The Great Blue Hole* (Hố Xanh Đại Dương nhìn từ trên cao).
///
/// Combines nadir aerial photography (`assets/ocean/great_blue_hole.webp`) with
/// a lightweight physical-optics GLSL FragmentShader (`shaders/great_blue_hole.frag`)
/// adding sunlit caustics strictly over the shallow turquoise coral reef ring,
/// ultra-slow abyssal drop-off current motion, `0 -> 4.5s` progressive arrival,
/// and concentric optical water ripples on touch.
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

class GreatBlueHoleSceneState extends State<GreatBlueHoleScene> {
  late final OceanSceneController _effectiveController =
      widget.controller ?? OceanSceneController();

  ui.FragmentProgram? _program;
  ui.Image? _holePlate;

  Offset _ripplePos = const Offset(0.5, 0.37);
  double _rippleAge = 1.2;
  double _ripplePower = 0.0;
  int _rippleCount = 0;

  /// Diagnostic counter for widget tests.
  int get rippleCount => _rippleCount;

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

  /// Emits an expanding concentric optical water ripple at [localPosition].
  void triggerWaterRipple(Offset localPosition, Size viewportSize) {
    if (viewportSize.width <= 0 || viewportSize.height <= 0) return;
    _ripplePos = Offset(
      (localPosition.dx / viewportSize.width).clamp(0.04, 0.96),
      (localPosition.dy / viewportSize.height).clamp(0.04, 0.96),
    );
    _rippleAge = 0.001;
    _ripplePower = 1.0;
    _rippleCount++;
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2200),
      fps: 30,
    );
  }

  void _stepPhysics(OceanSceneFrame frame) {
    final dt = frame.deltaSeconds.clamp(0.0, 0.08);
    if (_rippleAge < 1.0) {
      _rippleAge = (_rippleAge + dt * 0.56).clamp(0.0, 1.05);
      _ripplePower = (1.0 - _rippleAge).clamp(0.0, 1.0);
    } else {
      _ripplePower = 0.0;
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
                    Color(0x55020A16),
                    Color(0x00020A16),
                    Color(0x18020A16),
                    Color(0x88020812),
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
            readRipple: () => (
              pos: _ripplePos,
              age: _rippleAge,
              power: _ripplePower,
            ),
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
    required this.readRipple,
  }) : super(repaint: frameListenable);

  final ValueListenable<OceanSceneFrame> frameListenable;
  final ui.FragmentProgram? program;
  final ui.Image? holePlate;
  final ({Offset pos, double age, double power}) Function() readRipple;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final prog = program;
    final plate = holePlate;
    if (prog == null || plate == null) return;

    final frame = frameListenable.value;
    final ripple = readRipple();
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
      ..setFloat(7, frame.progress.overall)
      ..setFloat(8, ripple.pos.dx)
      ..setFloat(9, ripple.pos.dy)
      ..setFloat(10, ripple.age)
      ..setFloat(11, ripple.power)
      ..setImageSampler(0, plate);

    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _GreatBlueHolePainter oldDelegate) =>
      oldDelegate.program != program || oldDelegate.holePlate != holePlate;
}
