import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../ocean_art_plate_loader.dart';
import '../ocean_design_system.dart';
import '../ocean_scene_host.dart';

/// Tầng 1A — *Looking Up Through Rain* (Ngước Lên Mặt Biển Đang Mưa · Snell's Window).
///
/// Combines upward-looking deep-water photography (`underwater_rain_sky.webp`)
/// with a real-time GPU FragmentShader (`shaders/underwater_rain.frag`) that
/// generates continuous physical raindrop impact rings breaking the stormy night
/// ocean ceiling from underneath, plus interactive touch raindrops.
class UnderwaterRainScene extends StatefulWidget {
  const UnderwaterRainScene({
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
  State<UnderwaterRainScene> createState() => UnderwaterRainSceneState();
}

class UnderwaterRainSceneState extends State<UnderwaterRainScene> {
  late final OceanSceneController _effectiveController =
      widget.controller ?? OceanSceneController();

  ui.FragmentProgram? _program;
  ui.Image? _rainSkyPlate;

  Offset _dropPos = const Offset(0.50, 0.25);
  double _dropAge = 1.2;
  double _dropPower = 0.0;
  int _dropTriggerCount = 0;

  int get dropTriggerCount => _dropTriggerCount;

  @override
  void initState() {
    super.initState();
    _program =
        OceanArtAssets.cachedProgram(OceanArtAssets.underwaterRainShader);
    _rainSkyPlate =
        OceanArtAssets.cachedPlate(OceanArtAssets.underwaterRainSkyPlate);
    unawaited(_loadAssets());
  }

  Future<void> _loadAssets() async {
    final results = await Future.wait<Object?>([
      OceanArtAssets.loadProgram(OceanArtAssets.underwaterRainShader),
      OceanArtAssets.loadPlate(OceanArtAssets.underwaterRainSkyPlate),
    ]);
    if (!mounted) return;
    setState(() {
      _program = results[0] as ui.FragmentProgram?;
      _rainSkyPlate = results[1] as ui.Image?;
    });
  }

  /// Drops an interactive raindrop refraction ring on the overhead water surface.
  void triggerRaindrop(Offset localPosition, Size viewportSize) {
    if (viewportSize.width <= 0 || viewportSize.height <= 0) return;
    _dropPos = Offset(
      (localPosition.dx / viewportSize.width).clamp(0.05, 0.95),
      (localPosition.dy / viewportSize.height).clamp(0.05, 0.85),
    );
    _dropAge = 0.001;
    _dropPower = 1.0;
    _dropTriggerCount++;
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2000),
      fps: 30,
    );
  }

  void _stepPhysics(OceanSceneFrame frame) {
    final dt = frame.deltaSeconds.clamp(0.0, 0.08);
    if (_dropAge < 1.0) {
      _dropAge = (_dropAge + dt * 0.62).clamp(0.0, 1.05);
      _dropPower = (1.0 - _dropAge).clamp(0.0, 1.0);
    } else {
      _dropPower = 0.0;
    }
  }

  @override
  Widget build(BuildContext context) => OceanSceneHost(
        sceneId: 'tier1a-underwater-rain',
        sceneLabel: 'Ngước lên mặt biển mưa',
        depthTier: 'Tầng 1A',
        hibernatedColor: OceanPalette.abyssBlack,
        controller: _effectiveController,
        revealDuration: const Duration(milliseconds: 4000),
        ambientFps: 22,
        reducedMotion: widget.reducedMotion,
        modalOpen: widget.modalOpen,
        scrollListenable: widget.scrollListenable,
        onTickFrame: _stepPhysics,
        staticBackdropBuilder: (context, size) => Stack(
          key: const ValueKey('underwater-rain-frame0'),
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: OceanPalette.abyssBlack),
            Image.asset(
              OceanArtAssets.underwaterRainSkyPlate,
              fit: BoxFit.cover,
              alignment: const Alignment(0, -0.75),
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ],
        ),
        animatedLayerBuilder: (context, size, frameListenable) => CustomPaint(
          key: const ValueKey('underwater-rain-animated'),
          painter: _UnderwaterRainPainter(
            frameListenable: frameListenable,
            program: _program,
            rainSkyPlate: _rainSkyPlate,
            readDrop: () => (
              pos: _dropPos,
              age: _dropAge,
              power: _dropPower,
            ),
          ),
          size: size,
        ),
      );
}

class _UnderwaterRainPainter extends CustomPainter {
  _UnderwaterRainPainter({
    required this.frameListenable,
    required this.program,
    required this.rainSkyPlate,
    required this.readDrop,
  }) : super(repaint: frameListenable);

  final ValueListenable<OceanSceneFrame> frameListenable;
  final ui.FragmentProgram? program;
  final ui.Image? rainSkyPlate;
  final ({Offset pos, double age, double power}) Function() readDrop;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final prog = program;
    final plate = rainSkyPlate;
    if (prog == null || plate == null) return;

    final frame = frameListenable.value;
    final drop = readDrop();
    final uvRect = OceanArtAssets.computeCoverUvRect(
      size,
      plate.width,
      plate.height,
      verticalBias: -0.75,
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
      ..setFloat(8, drop.pos.dx)
      ..setFloat(9, drop.pos.dy)
      ..setFloat(10, drop.age)
      ..setFloat(11, drop.power)
      ..setImageSampler(0, plate);

    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _UnderwaterRainPainter oldDelegate) =>
      oldDelegate.program != program ||
      oldDelegate.rainSkyPlate != rainSkyPlate;
}
