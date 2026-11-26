import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../ocean_art_plate_loader.dart';
import '../ocean_design_system.dart';
import '../ocean_scene_host.dart';

/// Tầng 1B — *Sea of Stars* (Bãi Biển Tảo Phát Quang · Bioluminescent Tide).
///
/// Combines nocturnal black volcanic shoreline photography
/// (`assets/ocean/bioluminescent_shore.webp`) with `shaders/bioluminescent_tide.frag`,
/// rolling calm midnight surf across the wet black sand and igniting thousands
/// of crisp electric-blue bioluminescent plankton stars right along the breaking
/// waterline and wherever the user touches or glides their finger.
class BioluminescentTideScene extends StatefulWidget {
  const BioluminescentTideScene({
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
  State<BioluminescentTideScene> createState() => BioluminescentTideSceneState();
}

class BioluminescentTideSceneState extends State<BioluminescentTideScene> {
  late final OceanSceneController _effectiveController =
      widget.controller ?? OceanSceneController();

  ui.FragmentProgram? _program;
  ui.Image? _shorePlate;

  Offset _touchPos = const Offset(0.50, 0.50);
  double _touchPower = 0.0;
  bool _pointerHeld = false;

  Offset _trailPos = const Offset(0.50, 0.50);
  double _trailPower = 0.0;

  int _ignitionCount = 0;

  /// Diagnostic counter for widget tests.
  int get planktonIgnitionCount => _ignitionCount;

  @override
  void initState() {
    super.initState();
    _program =
        OceanArtAssets.cachedProgram(OceanArtAssets.bioluminescentTideShader);
    _shorePlate =
        OceanArtAssets.cachedPlate(OceanArtAssets.bioluminescentShorePlate);
    unawaited(_loadAssets());
  }

  Future<void> _loadAssets() async {
    final results = await Future.wait<Object?>([
      OceanArtAssets.loadProgram(OceanArtAssets.bioluminescentTideShader),
      OceanArtAssets.loadPlate(OceanArtAssets.bioluminescentShorePlate),
    ]);
    if (!mounted) return;
    setState(() {
      _program = results[0] as ui.FragmentProgram?;
      _shorePlate = results[1] as ui.Image?;
    });
  }

  /// Ignites a burst of electric-blue bioluminescent plankton at [localPosition].
  void ignitePlankton(Offset localPosition, Size viewportSize) {
    if (viewportSize.width <= 0 || viewportSize.height <= 0) return;
    final nx = (localPosition.dx / viewportSize.width).clamp(0.02, 0.98);
    final ny = (localPosition.dy / viewportSize.height).clamp(0.02, 0.98);
    if (_touchPower > 0.20) {
      _trailPos = _touchPos;
      _trailPower = (_touchPower * 0.72).clamp(0.0, 0.9);
    }
    _touchPos = Offset(nx, ny);
    _touchPower = 1.0;
    _pointerHeld = true;
    _ignitionCount++;
    HapticFeedback.selectionClick();
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2400),
      fps: 30,
    );
  }

  /// Trails glowing bioluminescent plankton smoothly along the user's finger.
  void dragPlankton(Offset localPosition, Size viewportSize) {
    if (viewportSize.width <= 0 || viewportSize.height <= 0) return;
    final nx = (localPosition.dx / viewportSize.width).clamp(0.02, 0.98);
    final ny = (localPosition.dy / viewportSize.height).clamp(0.02, 0.98);
    _trailPos = Offset.lerp(_trailPos, _touchPos, 0.25)!;
    _trailPower = math.max(_trailPower, 0.68);
    _touchPos = Offset(nx, ny);
    _touchPower = 1.0;
    _pointerHeld = true;
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2400),
      fps: 30,
    );
  }

  void releasePlankton() {
    _pointerHeld = false;
  }

  void _stepPhysics(OceanSceneFrame frame) {
    final dt = frame.deltaSeconds.clamp(0.0, 0.08);
    if (!_pointerHeld && _touchPower > 0) {
      _touchPower = (_touchPower - dt * 0.45).clamp(0.0, 1.0);
    }
    if (_trailPower > 0) {
      _trailPos = Offset.lerp(_trailPos, _touchPos, (dt * 2.5).clamp(0.0, 1.0))!;
      _trailPower =
          (_trailPower - dt * (_pointerHeld ? 0.28 : 0.55)).clamp(0.0, 1.0);
    }
  }

  @override
  Widget build(BuildContext context) => OceanSceneHost(
        sceneId: 'tier1b-sea-of-stars',
        sceneLabel: 'Bãi biển tảo phát quang',
        depthTier: 'Tầng 1B',
        hibernatedColor: OceanPalette.abyssBlack,
        controller: _effectiveController,
        revealDuration: const Duration(milliseconds: 4500),
        ambientFps: 22,
        reducedMotion: widget.reducedMotion,
        modalOpen: widget.modalOpen,
        scrollListenable: widget.scrollListenable,
        onTickFrame: _stepPhysics,
        staticBackdropBuilder: (context, size) => Stack(
          key: const ValueKey('bioluminescent-tide-frame0'),
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: OceanPalette.abyssBlack),
            Image.asset(
              OceanArtAssets.bioluminescentShorePlate,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ],
        ),
        animatedLayerBuilder: (context, size, frameListenable) => CustomPaint(
          key: const ValueKey('bioluminescent-tide-animated'),
          painter: _BioluminescentTidePainter(
            frameListenable: frameListenable,
            program: _program,
            shorePlate: _shorePlate,
            readTouch: () => (
              pos: _touchPos,
              power: _touchPower,
              trailPos: _trailPos,
              trailPower: _trailPower,
            ),
          ),
          size: size,
        ),
      );
}

class _BioluminescentTidePainter extends CustomPainter {
  _BioluminescentTidePainter({
    required this.frameListenable,
    required this.program,
    required this.shorePlate,
    required this.readTouch,
  }) : super(repaint: frameListenable);

  final ValueListenable<OceanSceneFrame> frameListenable;
  final ui.FragmentProgram? program;
  final ui.Image? shorePlate;
  final ({
    Offset pos,
    double power,
    Offset trailPos,
    double trailPower,
  }) Function() readTouch;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final prog = program;
    final plate = shorePlate;
    if (prog == null || plate == null) return;

    final frame = frameListenable.value;
    final touch = readTouch();
    final uvRect = OceanArtAssets.computeCoverUvRect(
      size,
      plate.width,
      plate.height,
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
      ..setFloat(8, touch.pos.dx)
      ..setFloat(9, touch.pos.dy)
      ..setFloat(10, touch.power)
      ..setFloat(11, touch.trailPos.dx)
      ..setFloat(12, touch.trailPos.dy)
      ..setFloat(13, touch.trailPower)
      ..setImageSampler(0, plate);

    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _BioluminescentTidePainter oldDelegate) =>
      oldDelegate.program != program || oldDelegate.shorePlate != shorePlate;
}
