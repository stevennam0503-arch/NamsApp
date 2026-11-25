import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../ocean_design_system.dart';
import '../ocean_scene_host.dart';

/// Tầng 0 — Góc nhìn từ trên cao nhìn xuống hai vùng biển đang đan xen vào nhau
/// (Aerial Intertwining Seas).
///
/// Architecture & thermal design:
/// - **Frame 0 (`0ms`)**: paints a serene pre-baked bathymetry gradient so route
///   transitions never stutter audio or frames.
/// - **GPU Shader path**: compiles `shaders/aerial_intertwining_seas.frag` once
///   globally and drives a 3-octave domain-warped FBM convergence front at a
///   cool 18-20 fps (briefly boosting to 28 fps for 2.2s on finger eddy touch).
/// - **Graceful Canvas Fallback**: in headless tests or devices without fragment
///   shader support, automatically paints layered translucent watercolor ocean
///   currents & intertwining silk foam ribbons with zero exceptions.
/// - **Staged Reveal (`0 -> 4.2s`)**: Atmosphere -> Intertwining Seafoam Lace ->
///   Sunlit Glints & Interactive Eddies.
class AerialIntertwiningSeasScene extends StatefulWidget {
  const AerialIntertwiningSeasScene({
    super.key,
    this.sceneId = 'tier0-home-aerial',
    this.sceneLabel = 'Biển đan xen (Home)',
    this.controller,
    this.scrollListenable,
    this.reducedMotion = false,
    this.paused = false,
    this.modalOpen = false,
    this.ambientFps = 20,
    this.revealDuration = const Duration(milliseconds: 4200),
    this.onTelemetryChanged,
  });

  final String sceneId;
  final String sceneLabel;
  final OceanSceneController? controller;
  final ValueListenable<bool>? scrollListenable;
  final bool reducedMotion;
  final bool paused;
  final bool modalOpen;
  final int ambientFps;
  final Duration revealDuration;
  final ValueChanged<OceanSceneTelemetry>? onTelemetryChanged;

  @override
  State<AerialIntertwiningSeasScene> createState() =>
      AerialIntertwiningSeasSceneState();
}

class AerialIntertwiningSeasSceneState
    extends State<AerialIntertwiningSeasScene> {
  static ui.FragmentProgram? _cachedProgram;
  static Future<ui.FragmentProgram?>? _programLoad;

  final OceanSceneController _internalController = OceanSceneController();
  ui.FragmentProgram? _program;
  ui.Image? _frame0Image;
  Size _frame0Size = Size.zero;

  Offset _lastTouchNorm = const Offset(0.5, 0.35);
  double _lastTouchBornAt = -10.0;
  double _lastElapsed = 0.0;

  OceanSceneController get _effectiveController =>
      widget.controller ?? _internalController;

  @override
  void initState() {
    super.initState();
    _program = _cachedProgram;
    if (_program == null) {
      unawaited(_loadShader());
    }
  }

  Future<void> _loadShader() async {
    _programLoad ??= ui.FragmentProgram.fromAsset(
      'shaders/aerial_intertwining_seas.frag',
    ).then<ui.FragmentProgram?>((program) {
      _cachedProgram = program;
      return program;
    }).catchError((Object _, StackTrace __) => null);

    final loaded = await _programLoad;
    if (!mounted || loaded == null) return;
    setState(() => _program = loaded);
  }

  /// Triggers a soft vortex eddy & bioluminescent ripple where the user taps
  /// empty ocean water.
  void triggerWaterEddy(Offset localPosition, Size viewportSize) {
    if (viewportSize.isEmpty) return;
    _lastTouchNorm = Offset(
      (localPosition.dx / viewportSize.width).clamp(0.0, 1.0),
      (localPosition.dy / viewportSize.height).clamp(0.0, 1.0),
    );
    _lastTouchBornAt = _lastElapsed;
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2200),
      fps: 28,
    );
  }

  void _ensureFrame0Baked(Size size) {
    if (size.isEmpty) return;
    if (_frame0Image != null &&
        (_frame0Size.width - size.width).abs() < 8 &&
        (_frame0Size.height - size.height).abs() < 8) {
      return;
    }
    try {
      final w = (size.width * 0.5).clamp(160.0, 520.0).round();
      final h = (size.height * 0.5).clamp(240.0, 920.0).round();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      _paintStaticAerialPlate(canvas, Size(w.toDouble(), h.toDouble()));
      final picture = recorder.endRecording();
      final img = picture.toImageSync(w, h);
      picture.dispose();
      _frame0Image?.dispose();
      _frame0Image = img;
      _frame0Size = size;
    } on Object {
      // Graceful fallback to lightweight gradient in headless environments.
    }
  }

  @override
  void dispose() {
    _frame0Image?.dispose();
    _frame0Image = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OceanSceneHost(
        sceneId: widget.sceneId,
        sceneLabel: widget.sceneLabel,
        depthTier: 'Tầng 0',
        hibernatedColor: OceanPalette.trenchInk,
        controller: _effectiveController,
        revealDuration: widget.revealDuration,
        ambientFps: widget.ambientFps,
        reducedMotion: widget.reducedMotion,
        paused: widget.paused,
        modalOpen: widget.modalOpen,
        scrollListenable: widget.scrollListenable,
        onTelemetryChanged: widget.onTelemetryChanged,
        staticBackdropBuilder: (context, size) {
          _ensureFrame0Baked(size);
          final baked = _frame0Image;
          if (baked != null) {
            return RawImage(
              key: const ValueKey('aerial-seas-frame0'),
              image: baked,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
            );
          }
          return const DecoratedBox(
            key: ValueKey('aerial-seas-frame0'),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF0A3956),
                  Color(0xFF061E38),
                  Color(0xFF041226),
                  Color(0xFF030B18),
                ],
              ),
            ),
          );
        },
        animatedLayerBuilder: (context, size, frameListenable) => CustomPaint(
          key: const ValueKey('aerial-seas-animated'),
          painter: _AerialIntertwiningSeasPainter(
            program: _program,
            frameListenable: frameListenable,
            readTouchNorm: () => _lastTouchNorm,
            readTouchBornAt: () => _lastTouchBornAt,
            onElapsed: (t) => _lastElapsed = t,
          ),
          child: const SizedBox.expand(),
        ),
      );
}

void _paintStaticAerialPlate(Canvas canvas, Size size) {
  final rect = Offset.zero & size;
  canvas.drawRect(
    rect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: [0.0, 0.36, 0.68, 1.0],
        colors: [
          Color(0xFF0E4A65),
          Color(0xFF082A48),
          Color(0xFF051832),
          Color(0xFF030B18),
        ],
      ).createShader(rect),
  );

  // Soft sunlit turquoise shelf glow on upper-left
  canvas.drawRect(
    rect,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.55, -0.58),
        radius: 1.05,
        colors: [
          const Color(0xFF28B5B8).withValues(alpha: 0.34),
          const Color(0xFF0F6B82).withValues(alpha: 0.14),
          Colors.transparent,
        ],
      ).createShader(rect),
  );

  // Abyssal cobalt current mass on right/lower-right
  canvas.drawRect(
    rect,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.68, 0.25),
        radius: 1.0,
        colors: [
          const Color(0xFF143C78).withValues(alpha: 0.38),
          const Color(0xFF041026).withValues(alpha: 0.22),
          Colors.transparent,
        ],
      ).createShader(rect),
  );

  // Soft painterly convergence veil
  final seamPath = Path();
  for (var y = -10.0; y <= size.height + 10; y += 16) {
    final ny = y / math.max(1.0, size.height);
    final x = size.width * (0.58 - ny * 0.24) +
        math.sin(ny * math.pi * 2.1) * size.width * 0.08;
    if (y == -10.0) {
      seamPath.moveTo(x, y);
    } else {
      seamPath.lineTo(x, y);
    }
  }
  canvas.drawPath(
    seamPath,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.09
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18)
      ..color = const Color(0xFF5DE8E5).withValues(alpha: 0.14),
  );
  canvas.drawPath(
    seamPath,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3)
      ..color = const Color(0xFFBDF8FF).withValues(alpha: 0.24),
  );
}

class _AerialIntertwiningSeasPainter extends CustomPainter {
  _AerialIntertwiningSeasPainter({
    required this.program,
    required this.frameListenable,
    required this.readTouchNorm,
    required this.readTouchBornAt,
    required this.onElapsed,
  }) : super(repaint: frameListenable);

  final ui.FragmentProgram? program;
  final ValueListenable<OceanSceneFrame> frameListenable;
  final Offset Function() readTouchNorm;
  final double Function() readTouchBornAt;
  final ValueChanged<double> onElapsed;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final frame = frameListenable.value;
    onElapsed(frame.elapsedSeconds);
    final p = frame.progress;
    if (p.overall <= 0.001) return;

    final touchNorm = readTouchNorm();
    final touchAge = frame.elapsedSeconds - readTouchBornAt();
    final activeTouchAge = (touchAge >= 0 && touchAge < 2.6) ? touchAge : 10.0;

    final shaderProgram = program;
    if (shaderProgram != null) {
      try {
        final shader = shaderProgram.fragmentShader()
          ..setFloat(0, size.width)
          ..setFloat(1, size.height)
          ..setFloat(2, frame.elapsedSeconds)
          ..setFloat(3, p.atmosphere)
          ..setFloat(4, p.structure)
          ..setFloat(5, p.life)
          ..setFloat(6, touchNorm.dx)
          ..setFloat(7, touchNorm.dy)
          ..setFloat(8, activeTouchAge);
        canvas.drawRect(
          Offset.zero & size,
          Paint()..shader = shader,
        );
        return;
      } on Object {
        // Fall through cleanly to Canvas watercolor painter if GPU rejects shader.
      }
    }

    _paintPainterlyCanvasFallback(
      canvas,
      size,
      t: frame.elapsedSeconds,
      p: p,
      touchNorm: touchNorm,
      touchAge: activeTouchAge,
    );
  }

  void _paintPainterlyCanvasFallback(
    Canvas canvas,
    Size size, {
    required double t,
    required OceanDrawProgress p,
    required Offset touchNorm,
    required double touchAge,
  }) {
    final rect = Offset.zero & size;

    // Stage 1: Breathing sunlit turquoise & midnight cobalt currents
    if (p.atmosphere > 0.01) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: Alignment(
              -0.54 + math.sin(t * 0.24) * 0.14,
              -0.42 + math.cos(t * 0.19) * 0.08,
            ),
            radius: 1.08,
            colors: [
              const Color(0xFF2ED3CE).withValues(alpha: 0.26 * p.atmosphere),
              const Color(0xFF0E6E85).withValues(alpha: 0.12 * p.atmosphere),
              Colors.transparent,
            ],
          ).createShader(rect),
      );
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: Alignment(
              0.60 + math.cos(t * 0.21) * 0.12,
              0.24 + math.sin(t * 0.17) * 0.08,
            ),
            radius: 1.12,
            colors: [
              const Color(0xFF1A4B91).withValues(alpha: 0.36 * p.atmosphere),
              const Color(0xFF041024).withValues(alpha: 0.18 * p.atmosphere),
              Colors.transparent,
            ],
          ).createShader(rect),
      );
    }

    // Stage 2: Soft silk seafoam lace & intertwining ocean eddies
    if (p.structure > 0.01) {
      for (var i = 0; i < 7; i++) {
        final path = Path();
        final phase = i * 0.92;
        final spread = (i - 3) * size.width * 0.042;
        for (var y = -16.0; y <= size.height + 16; y += 22) {
          final ny = y / math.max(1.0, size.height);
          final spine = size.width * (0.58 - ny * 0.24) + spread;
          final eddy = math.sin(ny * 5.0 - t * (0.42 + i * 0.04) + phase) *
                  (24 + i * 3.5) +
              math.cos(ny * 2.6 + t * 0.28 - phase) * 14;
          final x = spine + eddy;
          if (y == -16.0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        final isFoamCore = i == 3;
        final isAqua = i.isEven;
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = isFoamCore ? 4.2 : (isAqua ? 2.8 : 3.4)
            ..maskFilter = MaskFilter.blur(
              BlurStyle.normal,
              isFoamCore ? 5.0 : 3.0,
            )
            ..color = (isFoamCore
                    ? const Color(0xFFD2FAFF)
                    : (isAqua
                        ? OceanPalette.sunlitCyan
                        : const Color(0xFF4584E8)))
                .withValues(
              alpha: (isFoamCore ? 0.22 : (isAqua ? 0.15 : 0.13)) * p.structure,
            ),
        );
      }
    }

    // Stage 3: Sunlit seafoam sparkles & interactive vortex ripple
    if (p.life > 0.01) {
      final dot = Paint()..style = PaintingStyle.fill;
      for (var i = 0; i < 22; i++) {
        final seed = i * 1.93;
        final ny = (i / 22.0 + t * 0.014) % 1.0;
        final spine = size.width * (0.58 - ny * 0.24);
        final offsetX = math.sin(seed * 3.7 + t * 0.35) * size.width * 0.28;
        final x = (spine + offsetX).clamp(8.0, size.width - 8.0);
        final y = ny * size.height;
        final twinkle = 0.25 + 0.75 * ((math.sin(t * 1.6 + seed) + 1) * 0.5);
        dot.color = OceanPalette.foamPrimary
            .withValues(alpha: 0.22 * twinkle * p.life);
        canvas.drawCircle(Offset(x, y), 1.1 + (i % 3) * 0.55, dot);
      }
    }

    if (touchAge >= 0 && touchAge < 2.6) {
      final k = (touchAge / 2.6).clamp(0.0, 1.0);
      final center = Offset(
        touchNorm.dx * size.width,
        touchNorm.dy * size.height,
      );
      canvas.drawCircle(
        center,
        20 + k * 130,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2 * (1 - k)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5)
          ..color = OceanPalette.biolumAqua.withValues(alpha: 0.42 * (1 - k)),
      );
      canvas.drawCircle(
        center,
        12 + k * 72,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2 * (1 - k)
          ..color = OceanPalette.foamPrimary.withValues(alpha: 0.28 * (1 - k)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AerialIntertwiningSeasPainter oldDelegate) =>
      oldDelegate.program != program;
}
