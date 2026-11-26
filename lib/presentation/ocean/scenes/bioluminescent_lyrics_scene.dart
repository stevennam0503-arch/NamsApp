import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../ocean_art_plate_loader.dart';
import '../ocean_design_system.dart';
import '../ocean_scene_host.dart';

/// Tầng 1A — *Vịnh Lân Tinh Đêm* (Pandora Nocturnal Bioluminescent Lyrics Sanctuary).
///
/// Replaces the scrapped Rain scene with the soothing velvet midnight-sapphire &
/// gentle electric-blue bioluminescent palette the user praised: slow silky
/// underwater currents, rising pinpoint bioluminescent spores, and 4 simultaneous
/// non-jittering acoustic light ripples when tapping or stepping lyric lines.
class BioluminescentLyricsScene extends StatefulWidget {
  const BioluminescentLyricsScene({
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
  State<BioluminescentLyricsScene> createState() =>
      BioluminescentLyricsSceneState();
}

class _BioLyricRipple {
  double x = 0.5;
  double y = 0.4;
  double age = 1.2;
  double power = 0.0;

  bool get isActive => age < 1.0 && power > 0.005;
}

class BioluminescentLyricsSceneState extends State<BioluminescentLyricsScene> {
  static const int _maxRipples = 4;

  late final OceanSceneController _effectiveController =
      widget.controller ?? OceanSceneController();

  ui.FragmentProgram? _program;
  final List<_BioLyricRipple> _ripples = List<_BioLyricRipple>.generate(
    _maxRipples,
    (_) => _BioLyricRipple(),
  );
  int _nextSlot = 0;
  int _rippleTriggerCount = 0;

  int get rippleTriggerCount => _rippleTriggerCount;

  @override
  void initState() {
    super.initState();
    _program = OceanArtAssets.cachedProgram(
      OceanArtAssets.bioluminescentLyricsShader,
    );
    unawaited(_loadAssets());
  }

  Future<void> _loadAssets() async {
    final prog = await OceanArtAssets.loadProgram(
      OceanArtAssets.bioluminescentLyricsShader,
    );
    if (!mounted) return;
    setState(() => _program = prog);
  }

  /// Emits a gentle overlapping bioluminescent light ring without interrupting active rings.
  void triggerLightRipple(Offset localPosition, Size viewportSize) {
    if (viewportSize.width <= 0 || viewportSize.height <= 0) return;
    var slotIdx = _ripples.indexWhere((r) => !r.isActive);
    if (slotIdx < 0) {
      slotIdx = _nextSlot;
      _nextSlot = (_nextSlot + 1) % _maxRipples;
    } else {
      _nextSlot = (slotIdx + 1) % _maxRipples;
    }
    _ripples[slotIdx]
      ..x = (localPosition.dx / viewportSize.width).clamp(0.05, 0.95)
      ..y = (localPosition.dy / viewportSize.height).clamp(0.05, 0.95)
      ..age = 0.001
      ..power = 1.0;

    _rippleTriggerCount++;
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2200),
      fps: 30,
    );
  }

  void _stepPhysics(OceanSceneFrame frame) {
    final dt = frame.deltaSeconds.clamp(0.0, 0.08);
    if (dt <= 0) return;
    for (final r in _ripples) {
      if (r.age < 1.0) {
        r.age = (r.age + dt * 0.45).clamp(0.0, 1.05);
        r.power = (1.0 - r.age).clamp(0.0, 1.0);
      } else {
        r.power = 0.0;
      }
    }
  }

  @override
  Widget build(BuildContext context) => OceanSceneHost(
        sceneId: 'tier1a-bioluminescent-lyrics',
        sceneLabel: 'Vịnh lân tinh đêm · Lời bài hát',
        depthTier: 'Tầng 1A',
        hibernatedColor: OceanPalette.abyssBlack,
        controller: _effectiveController,
        revealDuration: const Duration(milliseconds: 4000),
        ambientFps: 22,
        reducedMotion: widget.reducedMotion,
        modalOpen: widget.modalOpen,
        scrollListenable: widget.scrollListenable,
        onTickFrame: _stepPhysics,
        staticBackdropBuilder: (context, size) => const DecoratedBox(
          key: ValueKey('bio-lyrics-frame0'),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFF04142B),
                Color(0xFF030D1E),
                Color(0xFF020812),
              ],
            ),
          ),
          child: SizedBox.expand(),
        ),
        animatedLayerBuilder: (context, size, frameListenable) => CustomPaint(
          key: const ValueKey('bio-lyrics-animated'),
          painter: _BioluminescentLyricsPainter(
            frameListenable: frameListenable,
            program: _program,
            ripples: _ripples,
          ),
          size: size,
        ),
      );
}

class _BioluminescentLyricsPainter extends CustomPainter {
  _BioluminescentLyricsPainter({
    required this.frameListenable,
    required this.program,
    required this.ripples,
  }) : super(repaint: frameListenable);

  final ValueListenable<OceanSceneFrame> frameListenable;
  final ui.FragmentProgram? program;
  final List<_BioLyricRipple> ripples;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final prog = program;
    if (prog == null) return;

    final frame = frameListenable.value;
    final shader = prog.fragmentShader();
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, frame.elapsedSeconds)
      ..setFloat(3, frame.progress.overall);

    for (var i = 0; i < 4; i++) {
      final base = 4 + i * 4;
      final r = ripples[i];
      shader
        ..setFloat(base, r.x)
        ..setFloat(base + 1, r.y)
        ..setFloat(base + 2, r.age)
        ..setFloat(base + 3, r.power);
    }

    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _BioluminescentLyricsPainter oldDelegate) =>
      oldDelegate.program != program;
}
