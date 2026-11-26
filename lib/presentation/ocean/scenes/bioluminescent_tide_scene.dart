import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../ocean_art_plate_loader.dart';
import '../ocean_design_system.dart';
import '../ocean_scene_host.dart';

/// Tầng 1B — *Sea of Stars* (Bãi Biển Tảo Phát Quang Dịu Mắt + Vệt Chạm 6 Tầng).
///
/// Preserves the exact beloved electric-cobalt & aquamarine Pandora palette at a
/// calmed, velvety brightness level and uses a **6-slot smooth bloom buffer** so
/// rapid tapping or sweeping your finger across the night tide leaves a continuous
/// trail of fading blue starlight with ZERO jump or jitter.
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

class _PlanktonBloomSlot {
  double x = 0.5;
  double y = 0.5;
  double age = 1.2;
  double power = 0.0;

  bool get isActive => age < 1.0 && power > 0.005;
}

class BioluminescentTideSceneState extends State<BioluminescentTideScene> {
  static const int _maxBlooms = 6;

  late final OceanSceneController _effectiveController =
      widget.controller ?? OceanSceneController();

  ui.FragmentProgram? _program;
  ui.Image? _shorePlate;

  final List<_PlanktonBloomSlot> _blooms = List<_PlanktonBloomSlot>.generate(
    _maxBlooms,
    (_) => _PlanktonBloomSlot(),
  );
  int _nextSlot = 0;
  Offset? _lastDragLocal;
  int _ignitionCount = 0;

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

  void _spawnBloom(Offset localPosition, Size viewportSize, double power) {
    if (viewportSize.width <= 0 || viewportSize.height <= 0) return;
    var slotIdx = _blooms.indexWhere((b) => !b.isActive);
    if (slotIdx < 0) {
      slotIdx = _nextSlot;
      _nextSlot = (_nextSlot + 1) % _maxBlooms;
    } else {
      _nextSlot = (slotIdx + 1) % _maxBlooms;
    }
    _blooms[slotIdx]
      ..x = (localPosition.dx / viewportSize.width).clamp(0.02, 0.98)
      ..y = (localPosition.dy / viewportSize.height).clamp(0.02, 0.98)
      ..age = 0.001
      ..power = power;

    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2600),
      fps: 30,
    );
  }

  /// Ignites a new independent smooth-fading bioluminescent plankton bloom.
  void ignitePlankton(Offset localPosition, Size viewportSize) {
    _lastDragLocal = localPosition;
    _spawnBloom(localPosition, viewportSize, 1.0);
    _ignitionCount++;
    HapticFeedback.selectionClick();
  }

  /// Drops continuous smooth glowing blooms along the user's finger trail.
  void dragPlankton(Offset localPosition, Size viewportSize) {
    final last = _lastDragLocal;
    if (last != null && (localPosition - last).distance < 28.0) return;
    _lastDragLocal = localPosition;
    _spawnBloom(localPosition, viewportSize, 0.78);
  }

  void releasePlankton() {
    _lastDragLocal = null;
  }

  void _stepPhysics(OceanSceneFrame frame) {
    final dt = frame.deltaSeconds.clamp(0.0, 0.08);
    if (dt <= 0) return;
    for (final b in _blooms) {
      if (b.age < 1.0) {
        b.age = (b.age + dt * 0.42).clamp(0.0, 1.05);
        b.power = (1.0 - b.age).clamp(0.0, 1.0);
      } else {
        b.power = 0.0;
      }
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
            blooms: _blooms,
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
    required this.blooms,
  }) : super(repaint: frameListenable);

  final ValueListenable<OceanSceneFrame> frameListenable;
  final ui.FragmentProgram? program;
  final ui.Image? shorePlate;
  final List<_PlanktonBloomSlot> blooms;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final prog = program;
    final plate = shorePlate;
    if (prog == null || plate == null) return;

    final frame = frameListenable.value;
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
      ..setFloat(7, frame.progress.overall);

    for (var i = 0; i < 6; i++) {
      final base = 8 + i * 4;
      final b = blooms[i];
      shader
        ..setFloat(base, b.x)
        ..setFloat(base + 1, b.y)
        ..setFloat(base + 2, b.age)
        ..setFloat(base + 3, b.power);
    }
    shader.setImageSampler(0, plate);

    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _BioluminescentTidePainter oldDelegate) =>
      oldDelegate.program != program || oldDelegate.shorePlate != shorePlate;
}
