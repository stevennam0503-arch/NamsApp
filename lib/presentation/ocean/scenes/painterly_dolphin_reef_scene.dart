import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../ocean_design_system.dart';
import '../ocean_scene_host.dart';

/// Tầng 3 — Lòng biển rạn san hô sặc sỡ & Cá heo mang đúng 1 bài nạp sẵn.
///
/// Milestone 3 artistic overhaul:
/// - **Zero flat vector sticker clash:** 100% cohesive underwater light-and-depth
///   watercolor palette matching Tier 0, Tier 1, and Tier 2.
/// - **Pre-baked 3-plane Coral Sanctuary (`Frame 0`, 0ms):** far misty reef
///   arches, mid-depth colorful sea fans & corals veiled in underwater haze,
///   and rim-lit foreground coral silhouettes baked ONCE per viewport size.
/// - **Staged `0 -> 4.5s` Reveal via [OceanSceneHost]:**
///   1. Stage 1 (Atmosphere): overhead Snell's window glow, drifting sun shafts,
///      suspended marine snow motes.
///   2. Stage 2 (Structure): swaying translucent kelp/anemone fronds + 18
///      depth-misted colorful tropical reef fish across 5 species with soft
///      dorsal rim-light (no harsh cartoon outlines).
///   3. Stage 3 (Life): articulated 10-station Bottlenose Dolphin with animated
///      sun-caustic spine shimmer, gossamer tail flukes, bubble trail, and
///      spring-tethered bioluminescent next-song crest!
class PainterlyDolphinReefScene extends StatefulWidget {
  const PainterlyDolphinReefScene({
    super.key,
    this.sceneId = 'tier3-dolphin-reef',
    this.sceneLabel = 'Rạn san hô & Cá heo (Hàng đợi)',
    this.controller,
    required this.hasDolphinSong,
    required this.badgeLabel,
    required this.songTitle,
    required this.songSubtitle,
    required this.tapHint,
    this.isLoopingCurrent = false,
    this.reducedMotion = false,
    this.paused = false,
    this.modalOpen = false,
    this.onDolphinTap,
    this.onWaterTap,
    this.ambientFps = 22,
    this.revealDuration = const Duration(milliseconds: 4500),
  });

  final String sceneId;
  final String sceneLabel;
  final OceanSceneController? controller;
  final bool hasDolphinSong;
  final String badgeLabel;
  final String songTitle;
  final String songSubtitle;
  final String tapHint;
  final bool isLoopingCurrent;
  final bool reducedMotion;
  final bool paused;
  final bool modalOpen;
  final VoidCallback? onDolphinTap;
  final ValueChanged<TapUpDetails>? onWaterTap;
  final int ambientFps;
  final Duration revealDuration;

  @override
  State<PainterlyDolphinReefScene> createState() =>
      PainterlyDolphinReefSceneState();
}

class PainterlyDolphinReefSceneState extends State<PainterlyDolphinReefScene> {
  final OceanSceneController _internalController = OceanSceneController();
  final _PainterlyReefSim _sim = _PainterlyReefSim();
  final ValueNotifier<Offset> _crestAnchor =
      ValueNotifier<Offset>(const Offset(0.50, 0.29));

  ui.Image? _frame0ReefImage;
  Size _frame0Size = Size.zero;
  Size _viewportSize = Size.zero;

  OceanSceneController get _effectiveController =>
      widget.controller ?? _internalController;

  @override
  void didUpdateWidget(covariant PainterlyDolphinReefScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.songTitle != widget.songTitle && widget.hasDolphinSong) {
      triggerDolphinSurge(gentle: true);
    }
  }

  /// Triggers a joyful sunlit surge & sparkling bubble trail on the dolphin.
  void triggerDolphinSurge({bool gentle = false}) {
    _sim.triggerDolphinSurge(gentle: gentle);
    _effectiveController.requestInteractiveBoost(
      Duration(milliseconds: gentle ? 1600 : 2200),
      fps: 28,
    );
  }

  void _handleTap(TapUpDetails details) {
    widget.onWaterTap?.call(details);
    if (_viewportSize.isEmpty) return;
    final nx = (details.localPosition.dx / _viewportSize.width).clamp(0.0, 1.0);
    final ny = (details.localPosition.dy / _viewportSize.height).clamp(0.0, 1.0);
    _sim.addRipple(nx, ny);
    _sim.scatterFishAround(nx, ny);
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2000),
      fps: 28,
    );

    if (widget.hasDolphinSong && widget.onDolphinTap != null) {
      final d = _sim.dolphinPos;
      final dx = (nx - d.dx) * _viewportSize.width;
      final dy = (ny - d.dy) * _viewportSize.height;
      if (dx * dx + dy * dy <= 108 * 108) {
        _triggerDolphinPlay();
        return;
      }
    }
    HapticFeedback.selectionClick();
  }

  void _triggerDolphinPlay() {
    if (!widget.hasDolphinSong || widget.onDolphinTap == null) return;
    final d = _sim.dolphinPos;
    _sim.addRipple(d.dx, d.dy, strong: true);
    triggerDolphinSurge(gentle: false);
    HapticFeedback.lightImpact();
    widget.onDolphinTap?.call();
  }

  void _ensureFrame0Baked(Size size) {
    if (size.isEmpty) return;
    if (_frame0ReefImage != null &&
        (_frame0Size.width - size.width).abs() < 8 &&
        (_frame0Size.height - size.height).abs() < 8) {
      return;
    }
    try {
      final w = (size.width * 0.65).clamp(220.0, 680.0).round();
      final h = (size.height * 0.65).clamp(320.0, 1100.0).round();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      _paintPrebakedReefSanctuary(canvas, Size(w.toDouble(), h.toDouble()));
      final picture = recorder.endRecording();
      final img = picture.toImageSync(w, h);
      picture.dispose();
      _frame0ReefImage?.dispose();
      _frame0ReefImage = img;
      _frame0Size = size;
    } on Object {
      // Graceful fallback gradient in headless test environments.
    }
  }

  @override
  void dispose() {
    _crestAnchor.dispose();
    _frame0ReefImage?.dispose();
    _frame0ReefImage = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          _viewportSize = size;
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTapUp: _handleTap,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: OceanSceneHost(
                    sceneId: widget.sceneId,
                    sceneLabel: widget.sceneLabel,
                    depthTier: 'Tầng 3',
                    hibernatedColor: OceanPalette.trenchInk,
                    controller: _effectiveController,
                    revealDuration: widget.revealDuration,
                    ambientFps: widget.ambientFps,
                    reducedMotion: widget.reducedMotion,
                    paused: widget.paused,
                    modalOpen: widget.modalOpen,
                    onTickFrame: (frame) {
                      _sim.step(
                        frame.deltaSeconds,
                        hasDolphin: widget.hasDolphinSong,
                      );
                      final anchor = _sim.crestAnchor;
                      if ((anchor - _crestAnchor.value).distanceSquared > 1e-6) {
                        _crestAnchor.value = anchor;
                      }
                    },
                    staticBackdropBuilder: (context, vpSize) {
                      _ensureFrame0Baked(vpSize);
                      final baked = _frame0ReefImage;
                      if (baked != null) {
                        return RawImage(
                          key: const ValueKey('painterly-reef-frame0'),
                          image: baked,
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.medium,
                        );
                      }
                      return const DecoratedBox(
                        key: ValueKey('painterly-reef-frame0'),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0xFF0C4363),
                              Color(0xFF062542),
                              Color(0xFF04152A),
                              Color(0xFF020B17),
                            ],
                          ),
                        ),
                      );
                    },
                    animatedLayerBuilder: (context, vpSize, frameListenable) =>
                        CustomPaint(
                      key: const ValueKey('painterly-reef-animated'),
                      painter: _PainterlyReefPainter(
                        sim: _sim,
                        frameListenable: frameListenable,
                        showDolphin: widget.hasDolphinSong,
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
                if (widget.hasDolphinSong)
                  _buildBioluminescentCrest(context, size),
              ],
            ),
          );
        },
      );

  Widget _buildBioluminescentCrest(BuildContext context, Size size) {
    final cardWidth = (size.width - 48).clamp(216.0, 316.0);
    return ValueListenableBuilder<Offset>(
      valueListenable: _crestAnchor,
      builder: (context, anchor, child) {
        final cx = (anchor.dx * size.width).clamp(
          cardWidth * 0.5 + 20,
          math.max(cardWidth * 0.5 + 20, size.width - cardWidth * 0.5 - 20),
        );
        final cy = (anchor.dy * size.height).clamp(
          118.0,
          math.max(118.0, size.height - 224.0),
        );
        return Positioned(
          left: cx - cardWidth * 0.5,
          top: cy - 56,
          width: cardWidth,
          child: child!,
        );
      },
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 360),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(anim),
            child: child,
          ),
        ),
        child: OceanGlassSurface(
          key: ValueKey('crest-${widget.songTitle}-${widget.badgeLabel}'),
          deep: true,
          highlighted: true,
          borderRadius: 24,
          padding: const EdgeInsets.fromLTRB(16, 11, 16, 12),
          onTap: _triggerDolphinPlay,
          child: Column(
            key: const Key('painterly-dolphin-crest'),
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6.5,
                    height: 6.5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.isLoopingCurrent
                          ? OceanPalette.warmAmber
                          : OceanPalette.biolumAqua,
                      boxShadow: [
                        BoxShadow(
                          color: (widget.isLoopingCurrent
                                  ? OceanPalette.warmAmber
                                  : OceanPalette.biolumAqua)
                              .withValues(alpha: 0.78),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    widget.badgeLabel.toUpperCase(),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: OceanPalette.lanternGlow,
                          letterSpacing: 1.9,
                          fontWeight: FontWeight.w700,
                          fontSize: 10.2,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                widget.songTitle,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: OceanPalette.foamPrimary,
                      fontWeight: FontWeight.w600,
                      height: 1.24,
                    ),
              ),
              if (widget.songSubtitle.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  widget.songSubtitle,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: oceanTabularStyle(
                    Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 11.5,
                        ),
                    color: OceanPalette.mistSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 5),
              Text(
                widget.tapHint,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: OceanPalette.biolumAqua.withValues(alpha: 0.78),
                      fontSize: 10.2,
                      letterSpacing: 0.25,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pre-bakes the sunlit deep-water sanctuary & 3 atmospheric coral depth planes
/// ONCE per viewport size so Frame 0 renders at 0ms with zero per-frame coral
/// geometry overhead.
void _paintPrebakedReefSanctuary(Canvas canvas, Size size) {
  final rect = Offset.zero & size;

  // 1. Deep pelagic-to-reef watercolor wash
  canvas.drawRect(
    rect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, 0.28, 0.65, 1.0],
        colors: [
          Color(0xFF0E4B6C),
          Color(0xFF082E4D),
          Color(0xFF041930),
          Color(0xFF020A16),
        ],
      ).createShader(rect),
  );

  // 2. Soft Snell's Window overhead sunlit glow
  canvas.drawRect(
    rect,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.05, -0.92),
        radius: 1.15,
        colors: [
          const Color(0xFF67F3EC).withValues(alpha: 0.34),
          const Color(0xFF1F8CA8).withValues(alpha: 0.14),
          Colors.transparent,
        ],
      ).createShader(rect),
  );

  // 3. Far hazy reef canyon ridge (atmospheric depth plane 1)
  final farRidge = Path()..moveTo(0, size.height);
  for (var x = 0.0; x <= size.width + 16; x += 16) {
    final nx = x / math.max(1.0, size.width);
    final h = size.height *
        (0.70 +
            math.sin(nx * math.pi * 2.4 + 0.6) * 0.045 +
            math.cos(nx * math.pi * 5.2) * 0.02);
    farRidge.lineTo(x, h);
  }
  farRidge
    ..lineTo(size.width, size.height)
    ..close();
  canvas.drawPath(
    farRidge,
    Paint()
      ..color = const Color(0xFF072844).withValues(alpha: 0.72)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
  );

  // 4. Mid-depth colorful coral silhouettes veiled in underwater teal mist
  void drawPainterlyCoralMound(
    double cxNorm,
    double cyNorm,
    double radiusNorm,
    Color baseColor,
    Color rimColor,
    int branches,
  ) {
    final cx = size.width * cxNorm;
    final cy = size.height * cyNorm;
    final r = size.width * radiusNorm;
    final basePaint = Paint()
      ..color = baseColor.withValues(alpha: 0.56)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5.5);
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, cy), width: r * 2.1, height: r * 1.15),
      basePaint,
    );

    final fanPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2);
    for (var i = 0; i < branches; i++) {
      final frac = branches == 1 ? 0.0 : (i / (branches - 1)) * 2.0 - 1.0;
      final angle = -math.pi * 0.5 + frac * 0.85;
      final len = r * (0.75 + 0.35 * math.cos(frac * 1.6));
      final tip = Offset(cx + math.cos(angle) * len, cy + math.sin(angle) * len);
      final ctrl = Offset(
        cx + math.cos(angle - frac * 0.2) * len * 0.58,
        cy + math.sin(angle) * len * 0.55,
      );
      final path = Path()
        ..moveTo(cx + frac * r * 0.25, cy + r * 0.1)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, tip.dx, tip.dy);
      fanPaint
        ..strokeWidth = (r * 0.14).clamp(3.0, 9.0)
        ..color = Color.lerp(baseColor, rimColor, 0.52)!.withValues(alpha: 0.48);
      canvas.drawPath(path, fanPaint);

      // Soft sunlit rim tip
      canvas.drawCircle(
        tip,
        (r * 0.09).clamp(2.4, 6.5),
        Paint()
          ..color = rimColor.withValues(alpha: 0.42)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0),
      );
    }
  }

  // Harmonious muted reef palette (coral rose, amber ochre, violet sea-fan, lagoon jade)
  drawPainterlyCoralMound(
    0.14,
    0.84,
    0.15,
    const Color(0xFF8C3E5B),
    const Color(0xFFFF9A8B),
    7,
  );
  drawPainterlyCoralMound(
    0.34,
    0.88,
    0.13,
    const Color(0xFF9C6B32),
    const Color(0xFFFFD17A),
    6,
  );
  drawPainterlyCoralMound(
    0.58,
    0.87,
    0.14,
    const Color(0xFF4F3E7A),
    const Color(0xFFA78BFA),
    7,
  );
  drawPainterlyCoralMound(
    0.84,
    0.83,
    0.16,
    const Color(0xFF1D6E73),
    const Color(0xFF5EEAD4),
    8,
  );

  // 5. Foreground seabed sandy glow + bottom contrast vignette
  final floorPath = Path()..moveTo(0, size.height);
  for (var x = 0.0; x <= size.width + 16; x += 16) {
    final nx = x / math.max(1.0, size.width);
    final y = size.height *
        (0.87 + math.sin(nx * math.pi * 2.0 + 1.2) * 0.025);
    floorPath.lineTo(x, y);
  }
  floorPath
    ..lineTo(size.width, size.height)
    ..close();
  canvas.drawPath(
    floorPath,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0x9906243B),
          Color(0xE6020C18),
        ],
      ).createShader(
        Rect.fromLTWH(0, size.height * 0.84, size.width, size.height * 0.16),
      ),
  );
}

enum _ReefSpecies { clownfish, regalTang, butterfly, anthias, chromis }

class _ReefFish {
  _ReefFish({
    required this.x,
    required this.y,
    required this.depth,
    required this.baseSpeed,
    required this.dir,
    required this.phase,
    required this.species,
  });

  double x;
  double y;
  final double depth; // 0.35 (far hazy) -> 1.0 (near vibrant)
  final double baseSpeed;
  double dir;
  double vxBoost = 0;
  double vyBoost = 0;
  final double phase;
  final _ReefSpecies species;
}

class _ReefBubble {
  _ReefBubble({
    required this.x,
    required this.y,
    required this.radius,
    required this.speed,
    required this.alpha,
    required this.wobblePhase,
  });

  double x;
  double y;
  final double radius;
  final double speed;
  double alpha;
  final double wobblePhase;
}

class _WaterRipple {
  _WaterRipple({
    required this.x,
    required this.y,
    required this.strong,
  });

  final double x;
  final double y;
  final bool strong;
  double age = 0;
}

class _PainterlyReefSim {
  _PainterlyReefSim() {
    final rng = math.Random(202603);
    const speciesList = _ReefSpecies.values;
    for (var i = 0; i < 18; i++) {
      final depth = 0.38 + (i / 17.0) * 0.62;
      final dir = rng.nextBool() ? 1.0 : -1.0;
      fish.add(
        _ReefFish(
          x: rng.nextDouble(),
          y: 0.44 + rng.nextDouble() * 0.38,
          depth: depth,
          baseSpeed: (0.022 + rng.nextDouble() * 0.028) * (0.65 + 0.55 * depth),
          dir: dir,
          phase: rng.nextDouble() * math.pi * 2,
          species: speciesList[i % speciesList.length],
        ),
      );
    }
    fish.sort((a, b) => a.depth.compareTo(b.depth));
  }

  final List<_ReefFish> fish = [];
  final List<_ReefBubble> bubbles = [];
  final List<_WaterRipple> ripples = [];

  double time = 0;
  double _dolphinPhase = 0;
  double _surgeBoost = 0;
  double _bubbleAccum = 0;

  Offset dolphinPos = const Offset(0.50, 0.45);
  double dolphinHeading = 0;
  Offset crestAnchor = const Offset(0.50, 0.28);

  void triggerDolphinSurge({required bool gentle}) {
    _surgeBoost = math.max(_surgeBoost, gentle ? 0.65 : 1.15);
    final rng = math.Random();
    for (var i = 0; i < (gentle ? 5 : 10); i++) {
      bubbles.add(
        _ReefBubble(
          x: dolphinPos.dx + (rng.nextDouble() - 0.5) * 0.09,
          y: dolphinPos.dy + (rng.nextDouble() - 0.5) * 0.05,
          radius: 1.8 + rng.nextDouble() * 2.8,
          speed: 0.065 + rng.nextDouble() * 0.06,
          alpha: 0.48 + rng.nextDouble() * 0.28,
          wobblePhase: rng.nextDouble() * math.pi * 2,
        ),
      );
    }
  }

  void addRipple(double nx, double ny, {bool strong = false}) {
    ripples.add(_WaterRipple(x: nx, y: ny, strong: strong));
    if (ripples.length > 6) ripples.removeAt(0);
  }

  void scatterFishAround(double nx, double ny) {
    for (final f in fish) {
      final dx = f.x - nx;
      final dy = f.y - ny;
      final distSq = dx * dx + dy * dy;
      if (distSq < 0.09 && distSq > 1e-6) {
        final dist = math.sqrt(distSq);
        final impulse = (1.0 - dist / 0.30) * 0.24;
        f.vxBoost += (dx / dist) * impulse;
        f.vyBoost += (dy / dist) * impulse * 0.55;
        if (dx.abs() > 0.02) f.dir = dx >= 0 ? 1.0 : -1.0;
      }
    }
  }

  void step(double dt, {required bool hasDolphin}) {
    time += dt;
    _surgeBoost = math.max(0.0, _surgeBoost - dt * 0.72);

    // 1. Update 18 tropical reef fish
    for (final f in fish) {
      f.vxBoost *= math.pow(0.18, dt).toDouble();
      f.vyBoost *= math.pow(0.18, dt).toDouble();
      f.x += (f.baseSpeed * f.dir + f.vxBoost) * dt;
      f.y += (math.sin(time * 1.4 + f.phase) * 0.010 + f.vyBoost) * dt;
      f.y = f.y.clamp(0.38, 0.83);
      if (f.x > 1.12) {
        f.x = -0.10;
      } else if (f.x < -0.12) {
        f.x = 1.10;
      }
    }

    // 2. Update hero dolphin graceful figure-8 sanctuary glide
    if (hasDolphin) {
      final prevPos = dolphinPos;
      _dolphinPhase += dt * (0.42 + _surgeBoost * 0.65);
      final targetX = 0.50 + math.sin(_dolphinPhase) * 0.26;
      final targetY = 0.45 +
          math.sin(_dolphinPhase * 2.0) * 0.048 -
          _surgeBoost * 0.032;
      dolphinPos = Offset(targetX, targetY);
      final dx = dolphinPos.dx - prevPos.dx;
      final dy = dolphinPos.dy - prevPos.dy;
      if (dx.abs() + dy.abs() > 1e-6) {
        dolphinHeading = math.atan2(dy, dx);
      }

      // Spring-damped floating song crest smoothly tethered above dolphin
      final targetCrest = Offset(
        0.50 + (dolphinPos.dx - 0.50) * 0.42,
        dolphinPos.dy - 0.165,
      );
      final lerpK = (1.0 - math.pow(0.06, dt)).toDouble();
      crestAnchor = Offset.lerp(crestAnchor, targetCrest, lerpK)!;

      // Subtle rising dolphin wake micro-bubbles
      _bubbleAccum += dt;
      if (_bubbleAccum >= 0.42 && bubbles.length < 24) {
        _bubbleAccum = 0;
        bubbles.add(
          _ReefBubble(
            x: dolphinPos.dx - math.cos(dolphinHeading) * 0.07,
            y: dolphinPos.dy - math.sin(dolphinHeading) * 0.03,
            radius: 1.4 + (time % 1.0) * 1.8,
            speed: 0.048,
            alpha: 0.34,
            wobblePhase: time * 2.1,
          ),
        );
      }
    }

    // 3. Update rising bubbles & fading touch ripples
    for (var i = bubbles.length - 1; i >= 0; i--) {
      final b = bubbles[i];
      b.y -= b.speed * dt;
      b.x += math.sin(time * 2.5 + b.wobblePhase) * 0.008 * dt;
      b.alpha -= dt * 0.14;
      if (b.y < 0.05 || b.alpha <= 0.01) bubbles.removeAt(i);
    }
    for (var i = ripples.length - 1; i >= 0; i--) {
      ripples[i].age += dt;
      if (ripples[i].age > 1.8) ripples.removeAt(i);
    }
  }
}

class _PainterlyReefPainter extends CustomPainter {
  _PainterlyReefPainter({
    required this.sim,
    required this.frameListenable,
    required this.showDolphin,
  }) : super(repaint: frameListenable);

  final _PainterlyReefSim sim;
  final ValueListenable<OceanSceneFrame> frameListenable;
  final bool showDolphin;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final frame = frameListenable.value;
    final p = frame.progress;
    final t = sim.time;

    // Stage 1: Volumetric overhead sunbeams & gentle drifting marine snow
    if (p.atmosphere > 0.01) {
      _paintSunbeams(canvas, size, t, p.atmosphere);
      _paintMarineSnow(canvas, size, t, p.atmosphere);
    }

    // Stage 2: Swaying translucent sea kelp + 18 depth-misted colorful reef fish
    if (p.structure > 0.01) {
      _paintSwayingKelp(canvas, size, t, p.structure);
      for (final f in sim.fish) {
        _paintPainterlyFish(canvas, size, f, t, p.structure);
      }
    }

    // Stage 3: Hero articulated watercolor-lit Bottlenose Dolphin + bubbles + ripples
    if (showDolphin && p.life > 0.01) {
      _paintPainterlyDolphin(canvas, size, t, p.life);
    }
    if (p.life > 0.01) {
      _paintBubblesAndRipples(canvas, size, p.life);
    }
  }

  void _paintSunbeams(Canvas canvas, Size size, double t, double alpha) {
    for (var i = 0; i < 4; i++) {
      final sway = math.sin(t * (0.24 + i * 0.05) + i * 1.7) * size.width * 0.05;
      final topX = size.width * (0.18 + i * 0.22) + sway;
      final spread = size.width * (0.09 + (i % 2) * 0.04);
      final beam = Path()
        ..moveTo(topX - spread * 0.45, 0)
        ..lineTo(topX + spread * 0.45, 0)
        ..lineTo(topX + spread * 1.45 + size.width * 0.08, size.height * 0.78)
        ..lineTo(topX - spread * 0.35 + size.width * 0.04, size.height * 0.78)
        ..close();
      final shimmer = 0.65 + 0.35 * math.sin(t * 0.6 + i * 2.1);
      canvas.drawPath(
        beam,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFF7AFBF0).withValues(alpha: 0.11 * shimmer * alpha),
              const Color(0xFF39C8DC).withValues(alpha: 0.04 * shimmer * alpha),
              Colors.transparent,
            ],
          ).createShader(Rect.fromLTWH(0, 0, size.width, size.height * 0.78))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
    }
  }

  void _paintMarineSnow(Canvas canvas, Size size, double t, double alpha) {
    final paint = Paint()..style = PaintingStyle.fill;
    for (var i = 0; i < 20; i++) {
      final seed = i * 2.31;
      final x = size.width * ((0.06 + 0.88 * ((math.sin(seed * 4.3) + 1) * 0.5)) +
          math.sin(t * 0.35 + seed) * 0.025);
      final y = size.height * ((i / 20.0 + t * 0.008) % 0.88);
      final glow = 0.25 + 0.75 * ((math.sin(t * 1.3 + seed) + 1) * 0.5);
      paint.color = OceanPalette.lanternGlow
          .withValues(alpha: 0.22 * glow * alpha);
      canvas.drawCircle(Offset(x, y), 1.0 + (i % 3) * 0.5, paint);
    }
  }

  void _paintSwayingKelp(Canvas canvas, Size size, double t, double alpha) {
    const anchors = [0.07, 0.11, 0.26, 0.73, 0.89, 0.94];
    for (var i = 0; i < anchors.length; i++) {
      final bx = size.width * anchors[i];
      final by = size.height * 0.96;
      final height = size.height * (0.14 + (i % 3) * 0.045);
      final sway = math.sin(t * (0.95 + i * 0.1) + i * 1.4) * 18.0;
      final path = Path()
        ..moveTo(bx, by)
        ..quadraticBezierTo(
          bx + sway * 0.55,
          by - height * 0.52,
          bx + sway,
          by - height,
        );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 3.2 - (i % 2) * 0.8
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.8)
          ..color = (i.isEven
                  ? const Color(0xFF2CC5B4)
                  : const Color(0xFF42A8C9))
              .withValues(alpha: 0.30 * alpha),
      );
    }
  }

  void _paintPainterlyFish(
    Canvas canvas,
    Size size,
    _ReefFish f,
    double t,
    double alpha,
  ) {
    final pos = Offset(f.x * size.width, f.y * size.height);
    final scale = (9.5 + f.depth * 13.5);
    final wag = math.sin(t * (6.2 + f.depth * 2.5) + f.phase);
    final pitch = math.sin(t * 1.4 + f.phase) * 0.09;

    final (Color bodyMain, Color rimAccent, Color finGlow) = switch (f.species) {
      _ReefSpecies.clownfish => (
          const Color(0xFFE86A3B),
          const Color(0xFFFFC9A9),
          const Color(0xFFFF8E53),
        ),
      _ReefSpecies.regalTang => (
          const Color(0xFF286BE0),
          const Color(0xFF7DD3FC),
          const Color(0xFFFDE047),
        ),
      _ReefSpecies.butterfly => (
          const Color(0xFFE5B44A),
          const Color(0xFFFFF4C2),
          const Color(0xFFFBBF24),
        ),
      _ReefSpecies.anthias => (
          const Color(0xFFE05A7A),
          const Color(0xFFFFBDD0),
          const Color(0xFFFB7185),
        ),
      _ReefSpecies.chromis => (
          const Color(0xFF26BDB5),
          const Color(0xFF9DFDF8),
          const Color(0xFF5EEAD4),
        ),
    };

    // Underwater atmospheric haze: far fish blend softly into deep lagoon water
    final hazeBlend = (1.0 - f.depth) * 0.58;
    final mistyBody =
        Color.lerp(bodyMain, const Color(0xFF0A3A57), hazeBlend)!;
    final mistyRim =
        Color.lerp(rimAccent, const Color(0xFF67E8F9), hazeBlend * 0.6)!;
    final fishAlpha = (0.45 + 0.50 * f.depth) * alpha;

    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    if (f.dir < 0) canvas.scale(-1, 1);
    canvas.rotate(pitch);

    // Gossamer tail fin with gentle wave flex
    final tailTipY = wag * scale * 0.22;
    final tail = Path()
      ..moveTo(-scale * 0.62, 0)
      ..quadraticBezierTo(
        -scale * 0.96,
        -scale * 0.42 + tailTipY,
        -scale * 1.18,
        -scale * 0.30 + tailTipY,
      )
      ..quadraticBezierTo(
        -scale * 0.94,
        tailTipY * 0.5,
        -scale * 1.18,
        scale * 0.30 + tailTipY,
      )
      ..quadraticBezierTo(
        -scale * 0.96,
        scale * 0.42 + tailTipY,
        -scale * 0.62,
        0,
      )
      ..close();
    canvas.drawPath(
      tail,
      Paint()
        ..color = finGlow.withValues(alpha: fishAlpha * 0.55)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, (1.0 - f.depth) * 2.2),
    );

    // Soft shaded fish silhouette (overhead sunlit top -> deep shaded belly)
    final bodyRect = Rect.fromCenter(
      center: Offset.zero,
      width: scale * 1.48,
      height: scale * 0.72,
    );
    final body = Path()
      ..moveTo(scale * 0.74, 0)
      ..quadraticBezierTo(scale * 0.22, -scale * 0.44, -scale * 0.66, 0)
      ..quadraticBezierTo(scale * 0.22, scale * 0.42, scale * 0.74, 0)
      ..close();
    canvas.drawPath(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            mistyRim.withValues(alpha: fishAlpha),
            mistyBody.withValues(alpha: fishAlpha * 0.92),
            const Color(0xFF041A2E).withValues(alpha: fishAlpha * 0.85),
          ],
        ).createShader(bodyRect)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, (1.0 - f.depth) * 1.8),
    );

    // Soft overhead rim highlight along dorsal curve
    final rim = Path()
      ..moveTo(scale * 0.56, -scale * 0.08)
      ..quadraticBezierTo(scale * 0.14, -scale * 0.34, -scale * 0.42, -scale * 0.08);
    canvas.drawPath(
      rim,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: fishAlpha * 0.42),
    );

    canvas.restore();
  }

  /// Paints the articulated Bottlenose Dolphin with soft volumetric underwater
  /// lighting, moving sun-caustic spine shimmer, and organic fluke propulsion.
  void _paintPainterlyDolphin(
    Canvas canvas,
    Size size,
    double t,
    double alpha,
  ) {
    final center = Offset(
      sim.dolphinPos.dx * size.width,
      sim.dolphinPos.dy * size.height,
    );
    final len = size.width.clamp(280.0, 460.0) * 0.34;
    final facingLeft = math.cos(sim.dolphinHeading) < 0;
    final pitch = facingLeft
        ? math.atan2(
            math.sin(sim.dolphinHeading),
            -math.cos(sim.dolphinHeading),
          )
        : sim.dolphinHeading;
    final clampedPitch = pitch.clamp(-0.32, 0.32);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    if (facingLeft) canvas.scale(-1, 1);
    canvas.rotate(clampedPitch);

    // 10-station articulated dolphin spine with graceful vertical propulsion wave
    const stations = 10;
    final spineX = <double>[];
    final spineY = <double>[];
    const halfWidths = [
      0.032, // rostrum tip
      0.068, // melon forehead
      0.118, // shoulders
      0.132, // mid-torso (dorsal fin)
      0.118,
      0.095,
      0.070,
      0.045,
      0.028, // peduncle
      0.016, // fluke root
    ];
    for (var i = 0; i < stations; i++) {
      final s = i / (stations - 1); // 0 = nose, 1 = tail
      final x = (0.50 - s) * len;
      final waveAmp = len * 0.095 * math.pow(s, 1.55);
      final y = math.sin(t * 3.4 - s * 3.3) * waveAmp;
      spineX.add(x);
      spineY.add(y);
    }

    // Soft bioluminescent aura enveloping dolphin silhouette in sunlit water
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: len * 1.12, height: len * 0.44),
      Paint()
        ..shader = RadialGradient(
          colors: [
            OceanPalette.biolumAqua.withValues(alpha: 0.16 * alpha),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCenter(
            center: Offset.zero,
            width: len * 1.12,
            height: len * 0.44,
          ),
        ),
    );

    // Sculpted upper & lower body silhouette
    final bodyPath = Path()..moveTo(spineX[0] + len * 0.055, spineY[0] + len * 0.01);
    for (var i = 0; i < stations; i++) {
      final w = halfWidths[i] * len;
      bodyPath.lineTo(spineX[i], spineY[i] - w);
    }
    for (var i = stations - 1; i >= 0; i--) {
      final w = halfWidths[i] * len * 0.88;
      bodyPath.lineTo(spineX[i], spineY[i] + w);
    }
    bodyPath.close();

    // Tail flukes fanning gracefully from tail station
    final tx = spineX.last;
    final ty = spineY.last;
    final fluke = Path()
      ..moveTo(tx + len * 0.02, ty)
      ..quadraticBezierTo(
        tx - len * 0.07,
        ty - len * 0.13,
        tx - len * 0.13,
        ty - len * 0.09,
      )
      ..quadraticBezierTo(tx - len * 0.06, ty, tx - len * 0.13, ty + len * 0.09)
      ..quadraticBezierTo(
        tx - len * 0.07,
        ty + len * 0.13,
        tx + len * 0.02,
        ty,
      )
      ..close();
    canvas.drawPath(
      fluke,
      Paint()
        ..color = const Color(0xFF438EB5).withValues(alpha: 0.78 * alpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2),
    );

    // Swept dorsal fin catching sunlit rim glow
    final dx = spineX[3];
    final dy = spineY[3] - halfWidths[3] * len;
    final dorsal = Path()
      ..moveTo(dx + len * 0.055, dy + len * 0.015)
      ..quadraticBezierTo(
        dx - len * 0.015,
        dy - len * 0.12,
        dx - len * 0.085,
        dy - len * 0.09,
      )
      ..quadraticBezierTo(
        dx - len * 0.045,
        dy - len * 0.02,
        dx - len * 0.065,
        dy + len * 0.02,
      )
      ..close();
    canvas.drawPath(
      dorsal,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF9DF7F2).withValues(alpha: 0.84 * alpha),
            const Color(0xFF28688F).withValues(alpha: 0.88 * alpha),
          ],
        ).createShader(Rect.fromLTWH(dx - len * 0.1, dy - len * 0.14, len * 0.18, len * 0.18)),
    );

    // Main volumetric shaded dolphin body (sunlit cerulean back -> pearlescent belly)
    final bodyBounds = Rect.fromCenter(
      center: Offset.zero,
      width: len * 1.1,
      height: len * 0.34,
    );
    canvas.drawPath(
      bodyPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.34, 0.68, 1.0],
          colors: [
            const Color(0xFF8BE9EC).withValues(alpha: 0.94 * alpha),
            const Color(0xFF3A83AD).withValues(alpha: 0.94 * alpha),
            const Color(0xFF1D4F76).withValues(alpha: 0.92 * alpha),
            const Color(0xFFBDEAF5).withValues(alpha: 0.78 * alpha),
          ],
        ).createShader(bodyBounds),
    );

    // Animated sun-caustic shimmer ribbon dancing along the dolphin's spine
    final causticRibbon = Path()..moveTo(spineX[1], spineY[1] - halfWidths[1] * len * 0.62);
    for (var i = 2; i < stations - 1; i++) {
      causticRibbon.lineTo(
        spineX[i],
        spineY[i] - halfWidths[i] * len * 0.62,
      );
    }
    final causticPulse = 0.55 + 0.45 * math.sin(t * 2.6);
    canvas.drawPath(
      causticRibbon,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5)
        ..color = Colors.white.withValues(alpha: 0.44 * causticPulse * alpha),
    );

    // Graceful pectoral flipper banking smoothly
    final fx = spineX[2];
    final fy = spineY[2] + halfWidths[2] * len * 0.52;
    final flipper = Path()
      ..moveTo(fx + len * 0.03, fy)
      ..quadraticBezierTo(
        fx - len * 0.02,
        fy + len * 0.11,
        fx - len * 0.11,
        fy + len * 0.12,
      )
      ..quadraticBezierTo(
        fx - len * 0.05,
        fy + len * 0.04,
        fx - len * 0.04,
        fy - len * 0.01,
      )
      ..close();
    canvas.drawPath(
      flipper,
      Paint()
        ..color = const Color(0xFF225B84).withValues(alpha: 0.85 * alpha),
    );

    // Subtle dark gleaming eye
    canvas.drawCircle(
      Offset(spineX[1] + len * 0.012, spineY[1] - len * 0.01),
      (len * 0.014).clamp(1.6, 2.8),
      Paint()..color = const Color(0xFF041322).withValues(alpha: 0.86 * alpha),
    );

    canvas.restore();
  }

  void _paintBubblesAndRipples(Canvas canvas, Size size, double alpha) {
    for (final b in sim.bubbles) {
      final pos = Offset(b.x * size.width, b.y * size.height);
      canvas.drawCircle(
        pos,
        b.radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9
          ..color = OceanPalette.foamPrimary
              .withValues(alpha: b.alpha * alpha),
      );
      canvas.drawCircle(
        pos + Offset(-b.radius * 0.3, -b.radius * 0.3),
        b.radius * 0.32,
        Paint()
          ..color = Colors.white.withValues(alpha: b.alpha * 0.7 * alpha),
      );
    }

    for (final r in sim.ripples) {
      final k = (r.age / 1.8).clamp(0.0, 1.0);
      final center = Offset(r.x * size.width, r.y * size.height);
      final maxR = r.strong ? 145.0 : 105.0;
      canvas.drawCircle(
        center,
        14 + k * maxR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (r.strong ? 2.2 : 1.5) * (1 - k)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5)
          ..color = OceanPalette.biolumAqua
              .withValues(alpha: (r.strong ? 0.45 : 0.30) * (1 - k) * alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PainterlyReefPainter oldDelegate) =>
      oldDelegate.showDolphin != showDolphin;
}
