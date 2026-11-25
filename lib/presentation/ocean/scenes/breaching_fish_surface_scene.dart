import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../ocean_design_system.dart';
import '../ocean_scene_host.dart';

/// Tầng 1B — Mặt biển đêm lâu lâu có cá nhảy lên với hiệu ứng bọt nước vật lý
/// (Breaching Fish & Splash Droplet Physics Surface).
///
/// Designed for `PlaylistScreen` & `StatisticsScreen`:
/// - **Frame 0 (`0ms`)**: pre-baked glassy open-ocean horizon & moon-cyan sky.
/// - **Steady Calm (`18-20 fps`)**: serene shimmering sea ripples & occasional
///   sub-surface fish silhouettes gliding quietly beneath the glassy surface.
/// - **Occasional Breaching Fish (`6-11s` random cadence + instant tap summon)**:
///   - Automatically boosts to silky **`30 fps` for ~2.2s** during each breach,
///     then gracefully drops back to cool `18-20 fps`!
///   - Ballistic parabolic jump arc (`vx`, `vy`, gravity `g`) with organic curved
///     fish body aligned to instantaneous velocity tangent.
///   - Real water splash physics at BOTH launch emergence & re-entry plunge:
///     sculpted water splash crown, 28-36 ballistic water droplets (gravity +
///     air drag + secondary micro-ring on water impact), perspective elliptical
///     ripples, and dissolving bioluminescent foam trail!
class BreachingFishSurfaceScene extends StatefulWidget {
  const BreachingFishSurfaceScene({
    super.key,
    this.sceneId = 'tier1b-breaching-surface',
    this.sceneLabel = 'Mặt biển cá nhảy & bọt nước',
    this.controller,
    this.scrollListenable,
    this.reducedMotion = false,
    this.paused = false,
    this.modalOpen = false,
    this.ambientFps = 19,
    this.waterlineFraction = 0.44,
    this.revealDuration = const Duration(milliseconds: 4000),
  });

  final String sceneId;
  final String sceneLabel;
  final OceanSceneController? controller;
  final ValueListenable<bool>? scrollListenable;
  final bool reducedMotion;
  final bool paused;
  final bool modalOpen;
  final int ambientFps;
  final double waterlineFraction;
  final Duration revealDuration;

  @override
  State<BreachingFishSurfaceScene> createState() =>
      BreachingFishSurfaceSceneState();
}

class BreachingFishSurfaceSceneState extends State<BreachingFishSurfaceScene> {
  final OceanSceneController _internalController = OceanSceneController();
  late final _BreachingPhysicsSim _sim = _BreachingPhysicsSim(
    waterlineFraction: widget.waterlineFraction,
    onBreachStarted: _handleAutoBreachBoost,
  );

  ui.Image? _frame0Image;
  Size _frame0Size = Size.zero;

  OceanSceneController get _effectiveController =>
      widget.controller ?? _internalController;

  int get activeBreachCount => _sim.breaches.length;
  int get activeDropletCount => _sim.droplets.length;

  void _handleAutoBreachBoost() {
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2300),
      fps: 30,
    );
  }

  /// Summons a graceful breaching fish & splash physics right where the user
  /// taps (or near center if tapped above the horizon).
  void triggerBreachAt(Offset localPosition, Size viewportSize) {
    if (viewportSize.isEmpty) return;
    final nx = (localPosition.dx / viewportSize.width).clamp(0.16, 0.84);
    _sim.spawnBreach(startX: nx);
    HapticFeedback.lightImpact();
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2400),
      fps: 30,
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
      _paintStaticBreachingHorizon(
        canvas,
        Size(w.toDouble(), h.toDouble()),
        widget.waterlineFraction,
      );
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
        depthTier: 'Tầng 1B',
        hibernatedColor: const Color(0xFF030F1F),
        controller: _effectiveController,
        revealDuration: widget.revealDuration,
        ambientFps: widget.ambientFps,
        reducedMotion: widget.reducedMotion,
        paused: widget.paused,
        modalOpen: widget.modalOpen,
        scrollListenable: widget.scrollListenable,
        onTickFrame: (frame) {
          _sim.step(
            frame.deltaSeconds,
            allowBreach: frame.progress.life > 0.75,
          );
        },
        staticBackdropBuilder: (context, size) {
          _ensureFrame0Baked(size);
          final baked = _frame0Image;
          if (baked != null) {
            return RawImage(
              key: const ValueKey('breaching-surface-frame0'),
              image: baked,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
            );
          }
          return const DecoratedBox(
            key: ValueKey('breaching-surface-frame0'),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF071F3B),
                  Color(0xFF041428),
                  Color(0xFF020B17),
                ],
              ),
            ),
          );
        },
        animatedLayerBuilder: (context, size, frameListenable) => CustomPaint(
          key: const ValueKey('breaching-surface-animated'),
          painter: _BreachingSurfacePainter(
            sim: _sim,
            frameListenable: frameListenable,
          ),
          child: const SizedBox.expand(),
        ),
      );
}

void _paintStaticBreachingHorizon(
  Canvas canvas,
  Size size,
  double waterlineFraction,
) {
  final rect = Offset.zero & size;
  final horizonY = size.height * (waterlineFraction - 0.08);
  // Twilight-night marine sky -> glassy sea -> abyssal foreground
  canvas.drawRect(
    rect,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, (horizonY / size.height).clamp(0.15, 0.55), 0.65, 1.0],
        colors: const [
          Color(0xFF05152C),
          Color(0xFF0B3252),
          Color(0xFF061E38),
          Color(0xFF020A16),
        ],
      ).createShader(rect),
  );

  // Luminous horizon mist glow
  canvas.drawRect(
    Rect.fromLTWH(0, horizonY - 30, size.width, 64),
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          const Color(0xFF5CE5EC).withValues(alpha: 0.16),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, horizonY - 30, size.width, 64)),
  );

  // Subtle scattered stars above horizon
  final rng = math.Random(1987);
  final starPaint = Paint()..style = PaintingStyle.fill;
  for (var i = 0; i < 24; i++) {
    final sx = rng.nextDouble() * size.width;
    final sy = rng.nextDouble() * horizonY * 0.85;
    starPaint.color =
        const Color(0xFFD6F7FF).withValues(alpha: 0.12 + rng.nextDouble() * 0.25);
    canvas.drawCircle(Offset(sx, sy), 0.7 + rng.nextDouble() * 1.0, starPaint);
  }
}

class _BreachingFishArc {
  _BreachingFishArc({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.waterY,
    required this.scale,
    required this.tint,
  });

  double x;
  double y;
  double vx;
  double vy;
  final double waterY;
  final double scale;
  final Color tint;
  double age = 0;
  bool plunged = false;
  double plungeAge = 0;
}

class _SplashDroplet {
  _SplashDroplet({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.waterY,
    required this.radius,
    required this.alpha,
  });

  double x;
  double y;
  double vx;
  double vy;
  final double waterY;
  final double radius;
  double alpha;
  bool alive = true;
}

class _SplashCrown {
  _SplashCrown({
    required this.x,
    required this.y,
    required this.scale,
    required this.isPlunge,
  });

  final double x;
  final double y;
  final double scale;
  final bool isPlunge;
  double age = 0;
}

class _SurfaceRing {
  _SurfaceRing({
    required this.x,
    required this.y,
    required this.maxWidth,
    required this.intensity,
  });

  final double x;
  final double y;
  final double maxWidth;
  final double intensity;
  double age = 0;
}

class _FoamPatch {
  _FoamPatch({
    required this.x,
    required this.y,
    required this.radius,
  });

  double x;
  final double y;
  final double radius;
  double age = 0;
}

class _BreachingPhysicsSim {
  _BreachingPhysicsSim({
    required this.waterlineFraction,
    required this.onBreachStarted,
  });

  final double waterlineFraction;
  final VoidCallback onBreachStarted;
  final math.Random _rng = math.Random(4242);

  final List<_BreachingFishArc> breaches = [];
  final List<_SplashDroplet> droplets = [];
  final List<_SplashCrown> crowns = [];
  final List<_SurfaceRing> rings = [];
  final List<_FoamPatch> foamPatches = [];

  double time = 0;
  double _nextAutoBreachAt = 4.6; // Welcoming breach shortly after 4.0s reveal!

  static const double _gravity = 0.78; // normalized viewport heights / s^2

  void spawnBreach({double? startX}) {
    if (breaches.length >= 2) return;
    final x0 = startX ?? (0.20 + _rng.nextDouble() * 0.60);
    final jumpRight = x0 < 0.5 ? true : (x0 > 0.65 ? false : _rng.nextBool());
    final dir = jumpRight ? 1.0 : -1.0;
    final waterY = waterlineFraction + (_rng.nextDouble() - 0.5) * 0.05;
    final vx = dir * (0.14 + _rng.nextDouble() * 0.08);
    final vy = -(0.46 + _rng.nextDouble() * 0.11);
    final scale = 0.85 + _rng.nextDouble() * 0.35;
    final tint = _rng.nextBool()
        ? const Color(0xFF7CF7F0)
        : const Color(0xFFA5D8FF);

    breaches.add(
      _BreachingFishArc(
        x: x0,
        y: waterY + 0.012,
        vx: vx,
        vy: vy,
        waterY: waterY,
        scale: scale,
        tint: tint,
      ),
    );
    _spawnSplashBurst(x0, waterY, scale: scale, isPlunge: false, biasVx: vx);
    onBreachStarted();
  }

  void _spawnSplashBurst(
    double x,
    double y, {
    required double scale,
    required bool isPlunge,
    required double biasVx,
  }) {
    crowns.add(_SplashCrown(x: x, y: y, scale: scale, isPlunge: isPlunge));
    rings.add(
      _SurfaceRing(
        x: x,
        y: y,
        maxWidth: (isPlunge ? 0.36 : 0.28) * scale,
        intensity: isPlunge ? 1.0 : 0.78,
      ),
    );
    rings.add(
      _SurfaceRing(
        x: x,
        y: y,
        maxWidth: (isPlunge ? 0.22 : 0.17) * scale,
        intensity: 0.55,
      ),
    );
    foamPatches.add(_FoamPatch(x: x, y: y, radius: (isPlunge ? 24.0 : 18.0) * scale));

    final count = isPlunge ? 22 : 16;
    for (var i = 0; i < count; i++) {
      if (droplets.length >= 64) break;
      final spread = (_rng.nextDouble() - 0.5) * 2.0; // -1..1
      final speedUp = (isPlunge ? 0.24 : 0.30) + _rng.nextDouble() * 0.24;
      droplets.add(
        _SplashDroplet(
          x: x + spread * 0.015,
          y: y - 0.004,
          vx: spread * (0.14 + _rng.nextDouble() * 0.12) + biasVx * 0.35,
          vy: -speedUp * scale,
          waterY: y,
          radius: 1.1 + _rng.nextDouble() * 2.2,
          alpha: 0.58 + _rng.nextDouble() * 0.36,
        ),
      );
    }
  }

  void step(double dt, {required bool allowBreach}) {
    time += dt;

    if (allowBreach && time >= _nextAutoBreachAt) {
      spawnBreach();
      _nextAutoBreachAt = time + 6.5 + _rng.nextDouble() * 5.0;
    }

    // 1. Update airborne fish ballistic trajectories
    for (var i = breaches.length - 1; i >= 0; i--) {
      final b = breaches[i];
      b.age += dt;
      if (!b.plunged) {
        b.vy += _gravity * dt;
        b.x += b.vx * dt;
        b.y += b.vy * dt;
        // Detect re-entry plunge into waterline!
        if (b.vy > 0 && b.y >= b.waterY + 0.008) {
          b.plunged = true;
          b.plungeAge = 0;
          _spawnSplashBurst(
            b.x,
            b.waterY,
            scale: b.scale * 1.12,
            isPlunge: true,
            biasVx: b.vx * 0.45,
          );
        }
      } else {
        b.plungeAge += dt;
        b.x += b.vx * 0.35 * dt;
        b.y += 0.08 * dt;
        if (b.plungeAge > 0.65) {
          breaches.removeAt(i);
        }
      }
    }

    // 2. Update ballistic splash water droplets (gravity + drag + impact micro-ring)
    final drag = math.pow(0.52, dt).toDouble();
    for (var i = droplets.length - 1; i >= 0; i--) {
      final d = droplets[i];
      d.vx *= drag;
      d.vy += _gravity * 1.15 * dt;
      d.x += d.vx * dt;
      d.y += d.vy * dt;
      d.alpha -= dt * 0.35;
      if (d.vy > 0 && d.y >= d.waterY) {
        if (rings.length < 18 && d.radius > 2.2) {
          rings.add(
            _SurfaceRing(
              x: d.x,
              y: d.waterY,
              maxWidth: 0.055,
              intensity: 0.38,
            ),
          );
        }
        d.alive = false;
      }
      if (!d.alive || d.alpha <= 0.02) {
        droplets.removeAt(i);
      }
    }

    // 3. Update splash crowns, surface perspective rings & dissolving foam
    for (var i = crowns.length - 1; i >= 0; i--) {
      crowns[i].age += dt;
      if (crowns[i].age > 0.55) crowns.removeAt(i);
    }
    for (var i = rings.length - 1; i >= 0; i--) {
      rings[i].age += dt;
      if (rings[i].age > 2.2) rings.removeAt(i);
    }
    for (var i = foamPatches.length - 1; i >= 0; i--) {
      foamPatches[i].age += dt;
      foamPatches[i].x += math.sin(time * 0.7 + i) * 0.004 * dt;
      if (foamPatches[i].age > 2.8) foamPatches.removeAt(i);
    }
  }
}

class _BreachingSurfacePainter extends CustomPainter {
  _BreachingSurfacePainter({
    required this.sim,
    required this.frameListenable,
  }) : super(repaint: frameListenable);

  final _BreachingPhysicsSim sim;
  final ValueListenable<OceanSceneFrame> frameListenable;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final frame = frameListenable.value;
    final p = frame.progress;

    final t = sim.time;
    final waterY = size.height * sim.waterlineFraction;

    // Stage 1: Calm moon-sheen surface reflections
    if (p.atmosphere > 0.01) {
      _paintGlassyWaterPlane(canvas, size, waterY, t, p.atmosphere);
    }

    // Stage 2: Gentle rolling surface ripples & sub-surface silhouettes
    if (p.structure > 0.01) {
      _paintSurfaceRipplesAndShadows(canvas, size, waterY, t, p.structure);
    }

    // Stage 3: Breaching fish arcs, splash crowns, droplets, rings & foam!
    if (p.life > 0.01) {
      _paintRingsAndFoam(canvas, size, p.life);
      _paintBreachingFish(canvas, size, p.life);
      _paintCrownsAndDroplets(canvas, size, p.life);
    }
  }

  void _paintGlassyWaterPlane(
    Canvas canvas,
    Size size,
    double waterY,
    double t,
    double alpha,
  ) {
    final seaRect = Rect.fromLTWH(0, waterY - 8, size.width, size.height - waterY + 8);
    canvas.drawRect(
      seaRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.25, 0.72, 1.0],
          colors: [
            const Color(0xFF0F4466).withValues(alpha: 0.72 * alpha),
            const Color(0xFF072540).withValues(alpha: 0.88 * alpha),
            const Color(0xFF041428).withValues(alpha: 0.94 * alpha),
            const Color(0xFF020914).withValues(alpha: 0.98 * alpha),
          ],
        ).createShader(seaRect),
    );

    // Shimmering horizon reflection ribbons
    final shimmerPaint = Paint()..style = PaintingStyle.stroke;
    for (var i = 0; i < 10; i++) {
      final frac = i / 9.0;
      final y = waterY + 4 + math.pow(frac, 1.45) * (size.height - waterY) * 0.75;
      final halfW = size.width * (0.09 + frac * 0.22) +
          math.sin(t * (1.2 + i * 0.14) + i * 1.9) * 18.0;
      final cx = size.width * 0.52 + math.cos(t * 0.5 + i) * 14.0;
      shimmerPaint
        ..strokeWidth = 1.0 + frac * 1.2
        ..color = OceanPalette.sunlitCyan
            .withValues(alpha: (0.20 * (1.0 - frac * 0.65)) * alpha);
      canvas.drawLine(Offset(cx - halfW, y), Offset(cx + halfW, y), shimmerPaint);
    }
  }

  void _paintSurfaceRipplesAndShadows(
    Canvas canvas,
    Size size,
    double waterY,
    double t,
    double alpha,
  ) {
    // Soft horizon wave lip
    final waveLip = Path();
    for (var x = 0.0; x <= size.width + 16; x += 16) {
      final nx = x / math.max(1.0, size.width);
      final y = waterY +
          math.sin(nx * math.pi * 4.0 - t * 1.1) * 3.2 +
          math.cos(nx * math.pi * 7.0 + t * 0.8) * 1.6;
      if (x == 0.0) {
        waveLip.moveTo(x, y);
      } else {
        waveLip.lineTo(x, y);
      }
    }
    canvas.drawPath(
      waveLip,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.0)
        ..color = OceanPalette.lanternGlow.withValues(alpha: 0.30 * alpha),
    );

    // 3 tranquil sub-surface fish glints swimming beneath the glassy surface
    for (var i = 0; i < 3; i++) {
      final dir = i.isEven ? 1.0 : -1.0;
      final progress = ((t * (0.038 + i * 0.01) + i * 0.37) % 1.25) - 0.12;
      final x = (dir > 0 ? progress : 1.0 - progress) * size.width;
      final y = waterY + size.height * (0.09 + i * 0.09) +
          math.sin(t * 1.5 + i * 2.0) * 6.0;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: 32, height: 8),
        Paint()
          ..color = const Color(0xFF4BE6DA).withValues(alpha: 0.10 * alpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5),
      );
    }
  }

  void _paintRingsAndFoam(Canvas canvas, Size size, double alpha) {
    for (final f in sim.foamPatches) {
      final k = (f.age / 2.8).clamp(0.0, 1.0);
      final fade = (1.0 - k) * (1.0 - k);
      final center = Offset(f.x * size.width, f.y * size.height);
      canvas.drawOval(
        Rect.fromCenter(
          center: center,
          width: f.radius * (1.4 + k * 2.2),
          height: f.radius * (0.36 + k * 0.48),
        ),
        Paint()
          ..color = OceanPalette.foamPrimary.withValues(alpha: 0.24 * fade * alpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6.0),
      );
    }

    for (final r in sim.rings) {
      final k = Curves.easeOutCubic.transform((r.age / 2.2).clamp(0.0, 1.0));
      final fade = 1.0 - k;
      final center = Offset(r.x * size.width, r.y * size.height);
      final w = 16.0 + k * r.maxWidth * size.width;
      final h = w * 0.24;
      canvas.drawOval(
        Rect.fromCenter(center: center, width: w, height: h),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.9 * fade).clamp(0.5, 2.2)
          ..color = OceanPalette.lanternGlow
              .withValues(alpha: 0.48 * r.intensity * fade * alpha),
      );
    }
  }

  void _paintBreachingFish(Canvas canvas, Size size, double alpha) {
    for (final b in sim.breaches) {
      final pos = Offset(b.x * size.width, b.y * size.height);
      final waterPx = b.waterY * size.height;
      final fishLen = size.width.clamp(280.0, 460.0) * 0.135 * b.scale;
      final heading = math.atan2(b.vy, b.vx);
      final facingLeft = b.vx < 0;

      if (!b.plunged) {
        // Clip strictly above waterline so emergence & plunge feel genuinely physical!
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(0, 0, size.width, waterPx + 4));
        canvas.translate(pos.dx, pos.dy);
        canvas.rotate(heading);
        if (facingLeft) canvas.scale(1, -1);

        // Soft glowing arc aura
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset.zero,
            width: fishLen * 1.25,
            height: fishLen * 0.56,
          ),
          Paint()
            ..color = b.tint.withValues(alpha: 0.18 * alpha)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );

        // Curved sleek leaping fish silhouette (arched subtly toward gravity)
        final body = Path()
          ..moveTo(fishLen * 0.54, 0)
          ..quadraticBezierTo(fishLen * 0.12, -fishLen * 0.24, -fishLen * 0.44, 0)
          ..quadraticBezierTo(fishLen * 0.10, fishLen * 0.19, fishLen * 0.54, 0)
          ..close();

        final tail = Path()
          ..moveTo(-fishLen * 0.38, 0)
          ..lineTo(-fishLen * 0.70, -fishLen * 0.22)
          ..quadraticBezierTo(-fishLen * 0.54, 0, -fishLen * 0.70, fishLen * 0.22)
          ..close();

        canvas.drawPath(
          tail,
          Paint()..color = b.tint.withValues(alpha: 0.72 * alpha),
        );
        canvas.drawPath(
          body,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white.withValues(alpha: 0.94 * alpha),
                b.tint.withValues(alpha: 0.92 * alpha),
                const Color(0xFF144E78).withValues(alpha: 0.92 * alpha),
              ],
            ).createShader(
              Rect.fromCenter(
                center: Offset.zero,
                width: fishLen,
                height: fishLen * 0.42,
              ),
            ),
        );

        // Wet moonlit specular dorsal gleam
        canvas.drawLine(
          Offset(fishLen * 0.34, -fishLen * 0.06),
          Offset(-fishLen * 0.24, -fishLen * 0.05),
          Paint()
            ..strokeWidth = 1.6
            ..strokeCap = StrokeCap.round
            ..color = Colors.white.withValues(alpha: 0.76 * alpha),
        );
        canvas.restore();
      } else {
        // Brief glowing underwater trail right after plunging back beneath the sea
        final fade = (1.0 - b.plungeAge / 0.65).clamp(0.0, 1.0);
        canvas.drawOval(
          Rect.fromCenter(
            center: pos,
            width: fishLen * 0.8,
            height: fishLen * 0.25,
          ),
          Paint()
            ..color = b.tint.withValues(alpha: 0.24 * fade * alpha)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
        );
      }
    }
  }

  void _paintCrownsAndDroplets(Canvas canvas, Size size, double alpha) {
    // Sculpted water splash crowns
    for (final c in sim.crowns) {
      final k = (c.age / 0.55).clamp(0.0, 1.0);
      final env = math.sin(k * math.pi);
      final base = Offset(c.x * size.width, c.y * size.height);
      final crownW = (c.isPlunge ? 48.0 : 36.0) * c.scale * (0.65 + k * 0.95);
      final crownH = (c.isPlunge ? 38.0 : 28.0) * c.scale * env;

      final crown = Path()
        ..moveTo(base.dx - crownW * 0.5, base.dy)
        ..quadraticBezierTo(
          base.dx - crownW * 0.42,
          base.dy - crownH * 0.95,
          base.dx - crownW * 0.22,
          base.dy - crownH * 0.75,
        )
        ..quadraticBezierTo(
          base.dx,
          base.dy - crownH * 1.15,
          base.dx + crownW * 0.22,
          base.dy - crownH * 0.75,
        )
        ..quadraticBezierTo(
          base.dx + crownW * 0.42,
          base.dy - crownH * 0.95,
          base.dx + crownW * 0.5,
          base.dy,
        )
        ..close();
      canvas.drawPath(
        crown,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              OceanPalette.foamPrimary.withValues(alpha: 0.62 * env * alpha),
              OceanPalette.sunlitCyan.withValues(alpha: 0.22 * env * alpha),
              Colors.transparent,
            ],
          ).createShader(
            Rect.fromLTWH(base.dx - crownW * 0.6, base.dy - crownH * 1.2, crownW * 1.2, crownH * 1.2 + 4),
          )
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2),
      );
    }

    // Physical ballistic splash droplets
    final dropPaint = Paint()..style = PaintingStyle.fill;
    for (final d in sim.droplets) {
      final pos = Offset(d.x * size.width, d.y * size.height);
      dropPaint.color =
          OceanPalette.foamPrimary.withValues(alpha: d.alpha * alpha);
      canvas.drawCircle(pos, d.radius, dropPaint);
      // Tiny motion streak along velocity vector for physical liquid feel
      canvas.drawLine(
        pos,
        pos - Offset(d.vx * size.width * 0.016, d.vy * size.height * 0.016),
        Paint()
          ..strokeWidth = d.radius * 0.85
          ..strokeCap = StrokeCap.round
          ..color = OceanPalette.sunlitCyan
              .withValues(alpha: d.alpha * 0.45 * alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BreachingSurfacePainter oldDelegate) => false;
}
