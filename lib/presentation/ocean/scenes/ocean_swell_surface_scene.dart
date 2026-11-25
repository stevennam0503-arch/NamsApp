import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../ocean_design_system.dart';
import '../ocean_scene_host.dart';

/// Tầng 1A — Mặt biển đêm với những cơn sóng lớn (Dramatic Ocean Swells).
///
/// Designed for `LyricsScreen`:
/// - **Frame 0 (`0ms`)**: pre-baked moonlit night horizon & deep sea wash so
///   opening Lyrics never hitches audio or frames.
/// - **5-layer Gerstner-inspired Deep Ocean Swells**: rolling troughs with
///   sharpened wave crests, luminous subsurface aqua glow near the crest tip,
///   moonlight specular highlights, and wind-blown mist spray.
/// - **Progressive `0 -> 3.6s` Reveal**: Moonlit Mist -> Rolling Swells ->
///   Crest Seafoam, Wind Spray & Interactive Touch Ripples.
class OceanSwellSurfaceScene extends StatefulWidget {
  const OceanSwellSurfaceScene({
    super.key,
    this.sceneId = 'tier1a-lyrics-swells',
    this.sceneLabel = 'Mặt biển sóng lớn (Lyrics)',
    this.controller,
    this.scrollListenable,
    this.reducedMotion = false,
    this.paused = false,
    this.modalOpen = false,
    this.ambientFps = 20,
    this.revealDuration = const Duration(milliseconds: 3600),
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

  @override
  State<OceanSwellSurfaceScene> createState() => OceanSwellSurfaceSceneState();
}

class OceanSwellSurfaceSceneState extends State<OceanSwellSurfaceScene> {
  final OceanSceneController _internalController = OceanSceneController();
  final List<({Offset normPos, double bornAt})> _splashes = [];

  ui.Image? _frame0Image;
  Size _frame0Size = Size.zero;
  double _lastElapsed = 0;

  OceanSceneController get _effectiveController =>
      widget.controller ?? _internalController;

  /// Triggers an organic wave-crest mist splash & ripple where the user taps.
  void triggerWaveTouch(Offset localPosition, Size viewportSize) {
    if (viewportSize.isEmpty) return;
    final nx = (localPosition.dx / viewportSize.width).clamp(0.0, 1.0);
    final ny = (localPosition.dy / viewportSize.height).clamp(0.0, 1.0);
    _splashes.add((normPos: Offset(nx, ny), bornAt: _lastElapsed));
    if (_splashes.length > 5) _splashes.removeAt(0);
    HapticFeedback.selectionClick();
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2000),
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
      final w = (size.width * 0.55).clamp(180.0, 560.0).round();
      final h = (size.height * 0.55).clamp(280.0, 980.0).round();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      _paintStaticMoonlitHorizon(canvas, Size(w.toDouble(), h.toDouble()));
      final picture = recorder.endRecording();
      final img = picture.toImageSync(w, h);
      picture.dispose();
      _frame0Image?.dispose();
      _frame0Image = img;
      _frame0Size = size;
    } on Object {
      // Headless fallback gradient.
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
        depthTier: 'Tầng 1A',
        hibernatedColor: const Color(0xFF030E1D),
        controller: _effectiveController,
        revealDuration: widget.revealDuration,
        ambientFps: widget.ambientFps,
        reducedMotion: widget.reducedMotion,
        paused: widget.paused,
        modalOpen: widget.modalOpen,
        scrollListenable: widget.scrollListenable,
        staticBackdropBuilder: (context, size) {
          _ensureFrame0Baked(size);
          final baked = _frame0Image;
          if (baked != null) {
            return RawImage(
              key: const ValueKey('ocean-swells-frame0'),
              image: baked,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
            );
          }
          return const DecoratedBox(
            key: ValueKey('ocean-swells-frame0'),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF071B36),
                  Color(0xFF041226),
                  Color(0xFF020A16),
                ],
              ),
            ),
          );
        },
        animatedLayerBuilder: (context, size, frameListenable) => CustomPaint(
          key: const ValueKey('ocean-swells-animated'),
          painter: _OceanSwellsPainter(
            frameListenable: frameListenable,
            splashes: _splashes,
            onElapsed: (t) => _lastElapsed = t,
          ),
          child: const SizedBox.expand(),
        ),
      );
}

void _paintStaticMoonlitHorizon(Canvas canvas, Size size) {
  final rect = Offset.zero & size;
  canvas.drawRect(
    rect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, 0.34, 0.56, 1.0],
        colors: [
          Color(0xFF06162E),
          Color(0xFF0B2B4B),
          Color(0xFF061B34),
          Color(0xFF020914),
        ],
      ).createShader(rect),
  );

  // Soft moonlit atmospheric halo near upper-center sky
  canvas.drawRect(
    rect,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.18, -0.58),
        radius: 0.92,
        colors: [
          const Color(0xFF9DF2FF).withValues(alpha: 0.24),
          const Color(0xFF287FA8).withValues(alpha: 0.11),
          Colors.transparent,
        ],
      ).createShader(rect),
  );

  // Quiet distant moon disc veiled in sea haze
  final moonCenter = Offset(size.width * 0.59, size.height * 0.19);
  canvas.drawCircle(
    moonCenter,
    size.width * 0.085,
    Paint()
      ..color = const Color(0xFFBDF7FF).withValues(alpha: 0.16)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
  );
  canvas.drawCircle(
    moonCenter,
    size.width * 0.036,
    Paint()
      ..color = const Color(0xFFE6FAFF).withValues(alpha: 0.42)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
  );

  // Horizon atmospheric sea-mist glow line
  final horizonY = size.height * 0.43;
  canvas.drawRect(
    Rect.fromLTWH(0, horizonY - 24, size.width, 48),
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          const Color(0xFF47C7DF).withValues(alpha: 0.14),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, horizonY - 24, size.width, 48)),
  );
}

class _OceanSwellsPainter extends CustomPainter {
  _OceanSwellsPainter({
    required this.frameListenable,
    required this.splashes,
    required this.onElapsed,
  }) : super(repaint: frameListenable);

  final ValueListenable<OceanSceneFrame> frameListenable;
  final List<({Offset normPos, double bornAt})> splashes;
  final ValueChanged<double> onElapsed;

  static const _waveCount = 5;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final frame = frameListenable.value;
    onElapsed(frame.elapsedSeconds);
    final t = frame.elapsedSeconds;
    final p = frame.progress;

    // Stage 1: Shimmering moonbeam pillar on the night sea & drifting mist
    if (p.atmosphere > 0.01) {
      final shimmerShift = math.sin(t * 0.45) * size.width * 0.03;
      final beamRect = Rect.fromLTWH(
        size.width * 0.36 + shimmerShift,
        size.height * 0.38,
        size.width * 0.44,
        size.height * 0.62,
      );
      canvas.drawRect(
        beamRect,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(0.0, -0.55),
            radius: 0.95,
            colors: [
              const Color(0xFF7BE8F7).withValues(alpha: 0.18 * p.atmosphere),
              const Color(0xFF1F7FA3).withValues(alpha: 0.06 * p.atmosphere),
              Colors.transparent,
            ],
          ).createShader(beamRect),
      );
    }

    // Stage 2: 5 rolling deep-ocean Gerstner swells (distant -> dramatic foreground)
    if (p.structure > 0.01 || p.atmosphere > 0.01) {
      for (var layer = 0; layer < _waveCount; layer++) {
        final depth = layer / (_waveCount - 1); // 0 = far, 1 = close roller
        final reveal = layer < 2
            ? (p.atmosphere * 0.6 + p.structure * 0.4).clamp(0.0, 1.0)
            : p.structure;
        if (reveal <= 0.01) continue;

        final baseY = size.height * (0.46 + depth * 0.40);
        final amp = (10.0 + depth * 28.0) * reveal;
        final freq = 2.6 - depth * 0.95;
        final speed = 0.58 + depth * 0.62;
        final phase = layer * 1.65;
        final dir = layer.isEven ? 1.0 : -0.82;

        final bodyPath = Path()..moveTo(-16, size.height + 16);
        final crestPath = Path();
        var firstCrest = true;

        const stepPx = 14.0;
        for (var x = -16.0; x <= size.width + 24; x += stepPx) {
          final nx = x / math.max(1.0, size.width);
          final theta1 = nx * math.pi * 2.0 * freq - t * speed * dir + phase;
          final theta2 =
              nx * math.pi * 2.0 * (freq * 1.85) + t * (speed * 0.62) - phase;
          // Trochoidal sharpening: pushes crests higher and troughs broader!
          final s1 = math.sin(theta1);
          final sharp1 = s1 + 0.26 * math.sin(2.0 * theta1 - 0.35);
          final y = baseY - (sharp1 * amp + math.sin(theta2) * amp * 0.28);
          bodyPath.lineTo(x, y);
          if (firstCrest) {
            crestPath.moveTo(x, y);
            firstCrest = false;
          } else {
            crestPath.lineTo(x, y);
          }
        }
        bodyPath
          ..lineTo(size.width + 24, size.height + 16)
          ..close();

        // Deep ocean swell body with subtle translucent aqua glow near top edge
        final topColor = Color.lerp(
          const Color(0xFF0E3F5E),
          const Color(0xFF072540),
          depth,
        )!;
        final bottomColor = Color.lerp(
          const Color(0xFF04182D),
          const Color(0xFF020812),
          depth,
        )!;
        canvas.drawPath(
          bodyPath,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.22, 1.0],
              colors: [
                Color.lerp(topColor, const Color(0xFF39C8D9), 0.16 * reveal)!
                    .withValues(alpha: (0.72 + 0.24 * depth) * reveal),
                topColor.withValues(alpha: (0.84 + 0.14 * depth) * reveal),
                bottomColor.withValues(alpha: 0.96 * reveal),
              ],
            ).createShader(
              Rect.fromLTWH(0, baseY - amp * 1.6, size.width, size.height - baseY + amp * 2),
            ),
        );

        // Luminous moonlight specular rim & soft seafoam veil along wave crest
        if (p.life > 0.01) {
          canvas.drawPath(
            crestPath,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.8 + depth * 2.2
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4.0 + depth * 3.0)
              ..color = OceanPalette.sunlitCyan
                  .withValues(alpha: (0.14 + 0.16 * depth) * p.life),
          );
          canvas.drawPath(
            crestPath,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.0 + depth * 0.7
              ..color = OceanPalette.foamPrimary
                  .withValues(alpha: (0.20 + 0.26 * depth) * p.life),
          );
        }
      }
    }

    // Stage 3: Fine wind-blown sea spray mist & interactive touch wave rings
    if (p.life > 0.01) {
      final mistPaint = Paint()..style = PaintingStyle.fill;
      for (var i = 0; i < 16; i++) {
        final seed = i * 3.17;
        final x = ((i / 16.0 + t * (0.045 + (i % 3) * 0.015)) % 1.0) * size.width;
        final y = size.height * (0.48 + (i % 5) * 0.095) +
            math.sin(t * 1.4 + seed) * 14.0;
        final shimmer = 0.25 + 0.75 * ((math.sin(t * 2.1 + seed) + 1) * 0.5);
        mistPaint.color = OceanPalette.foamPrimary
            .withValues(alpha: 0.22 * shimmer * p.life);
        canvas.drawCircle(Offset(x, y), 1.1 + (i % 3) * 0.65, mistPaint);
      }
    }

    for (final s in splashes) {
      final age = t - s.bornAt;
      if (age < 0 || age > 2.0) continue;
      final k = (age / 2.0).clamp(0.0, 1.0);
      final center = Offset(
        s.normPos.dx * size.width,
        s.normPos.dy * size.height,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: center,
          width: 28 + k * 170,
          height: 10 + k * 48,
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8 * (1 - k)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5)
          ..color = OceanPalette.biolumAqua.withValues(alpha: 0.45 * (1 - k)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OceanSwellsPainter oldDelegate) => false;
}
