import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../ocean_art_plate_loader.dart';
import '../ocean_design_system.dart';
import '../ocean_scene_host.dart';

/// Tầng 3 — *52Hz Solitary Call* (Cá Heo Đơn Độc Trong Sương Nắng Pelagic).
///
/// Replaces the old vector coral reef with vast open-ocean pelagic photography
/// (`assets/ocean/pelagic_sunbeams.webp`) driven by `shaders/pelagic_sunbeams.frag`
/// plus ONE realistic backlit solitary dolphin silhouette (`solitary_dolphin.webp`)
/// drifting slowly through the diagonal sunbeams, tethered cleanly to the single
/// preloaded upcoming track card.
class PelagicSolitaryScene extends StatefulWidget {
  const PelagicSolitaryScene({
    super.key,
    required this.hasUpcomingSong,
    required this.badgeLabel,
    required this.songTitle,
    required this.songSubtitle,
    required this.tapHint,
    this.controller,
    this.reducedMotion = false,
    this.paused = false,
    this.modalOpen = false,
    this.onDolphinTap,
  });

  final bool hasUpcomingSong;
  final String badgeLabel;
  final String songTitle;
  final String songSubtitle;
  final String tapHint;
  final OceanSceneController? controller;
  final bool reducedMotion;
  final bool paused;
  final bool modalOpen;
  final VoidCallback? onDolphinTap;

  @override
  State<PelagicSolitaryScene> createState() => PelagicSolitarySceneState();
}

class PelagicSolitarySceneState extends State<PelagicSolitaryScene> {
  late final OceanSceneController _effectiveController =
      widget.controller ?? OceanSceneController();

  ui.FragmentProgram? _program;
  ui.Image? _pelagicPlate;
  ui.Image? _dolphinPlate;

  // Normalized solitary dolphin position & gentle glide heading
  final ValueNotifier<_SolitaryDolphinPose> _poseNotifier =
      ValueNotifier<_SolitaryDolphinPose>(
    const _SolitaryDolphinPose(
      normalizedPos: Offset(0.50, 0.39),
      tiltRadians: -0.06,
      facingRight: true,
      reveal: 1.0,
    ),
  );

  // 52Hz acoustic ring wave state
  Offset _pulsePos = const Offset(0.50, 0.39);
  double _pulseAge = 1.2;
  double _pulsePower = 0.0;
  int _pulseCount = 0;

  // Distant atmospheric micro-fish specks for thalassophobia scale
  late final List<_PelagicSpeck> _distantSpecks = _buildDistantSpecks();

  int get pulseCount => _pulseCount;

  static List<_PelagicSpeck> _buildDistantSpecks() {
    final rng = math.Random(5200);
    return List<_PelagicSpeck>.generate(14, (i) {
      return _PelagicSpeck(
        baseX: rng.nextDouble(),
        baseY: 0.24 + rng.nextDouble() * 0.42,
        speed: 0.008 + rng.nextDouble() * 0.012,
        size: 1.4 + rng.nextDouble() * 1.4,
        phase: rng.nextDouble() * math.pi * 2,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    _program =
        OceanArtAssets.cachedProgram(OceanArtAssets.pelagicSunbeamsShader);
    _pelagicPlate =
        OceanArtAssets.cachedPlate(OceanArtAssets.pelagicSunbeamsPlate);
    _dolphinPlate =
        OceanArtAssets.cachedPlate(OceanArtAssets.solitaryDolphinPlate);
    unawaited(_loadAssets());
  }

  Future<void> _loadAssets() async {
    final results = await Future.wait<Object?>([
      OceanArtAssets.loadProgram(OceanArtAssets.pelagicSunbeamsShader),
      OceanArtAssets.loadPlate(OceanArtAssets.pelagicSunbeamsPlate),
      OceanArtAssets.loadPlate(OceanArtAssets.solitaryDolphinPlate),
    ]);
    if (!mounted) return;
    setState(() {
      _program = results[0] as ui.FragmentProgram?;
      _pelagicPlate = results[1] as ui.Image?;
      _dolphinPlate = results[2] as ui.Image?;
    });
  }

  /// Sends a quiet 52Hz sonar refraction ripple outward through the blue haze.
  void triggerAcousticPulse(Offset localPosition, Size viewportSize) {
    if (viewportSize.width <= 0 || viewportSize.height <= 0) return;
    _pulsePos = Offset(
      (localPosition.dx / viewportSize.width).clamp(0.05, 0.95),
      (localPosition.dy / viewportSize.height).clamp(0.05, 0.95),
    );
    _pulseAge = 0.001;
    _pulsePower = 1.0;
    _pulseCount++;
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2400),
      fps: 30,
    );
  }

  void _stepSimulation(OceanSceneFrame frame) {
    final dt = frame.deltaSeconds.clamp(0.0, 0.08);
    if (_pulseAge < 1.0) {
      _pulseAge = (_pulseAge + dt * 0.48).clamp(0.0, 1.05);
      _pulsePower = (1.0 - _pulseAge).clamp(0.0, 1.0);
    } else {
      _pulsePower = 0.0;
    }

    // Slow, meditative figure-8 pelagic glide through the cathedral sunbeams
    final t = frame.elapsedSeconds;
    final nx = 0.50 + math.sin(t * 0.24) * 0.14;
    final ny = 0.39 + math.sin(t * 0.48) * 0.036 + math.cos(t * 0.19) * 0.014;
    final vx = math.cos(t * 0.24) * 0.14 * 0.24;
    final vy = math.cos(t * 0.48) * 0.036 * 0.48;
    final tilt = (vy / math.max(vx.abs() + 0.06, 0.06)).clamp(-0.22, 0.22);

    _poseNotifier.value = _SolitaryDolphinPose(
      normalizedPos: Offset(nx, ny),
      tiltRadians: tilt * 0.45,
      facingRight: true,
      reveal: frame.progress.structure,
    );
  }

  @override
  void dispose() {
    _poseNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final viewportSize = constraints.biggest;
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTapUp: (d) =>
                triggerAcousticPulse(d.localPosition, viewportSize),
            child: Stack(
              fit: StackFit.expand,
              children: [
                OceanSceneHost(
                  sceneId: 'tier3-pelagic-52hz',
                  sceneLabel: 'Tiếng gọi 52Hz · Sương nắng pelagic',
                  depthTier: 'Tầng 3',
                  hibernatedColor: OceanPalette.trenchInk,
                  controller: _effectiveController,
                  revealDuration: const Duration(milliseconds: 4500),
                  ambientFps: 22,
                  reducedMotion: widget.reducedMotion,
                  paused: widget.paused,
                  modalOpen: widget.modalOpen,
                  onTickFrame: _stepSimulation,
                  staticBackdropBuilder: (context, size) => Stack(
                    key: const ValueKey('pelagic-52hz-frame0'),
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: OceanPalette.trenchInk),
                      Image.asset(
                        OceanArtAssets.pelagicSunbeamsPlate,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ],
                  ),
                  animatedLayerBuilder: (context, size, frameListenable) =>
                      CustomPaint(
                    key: const ValueKey('pelagic-52hz-animated'),
                    painter: _PelagicSolitaryPainter(
                      frameListenable: frameListenable,
                      program: _program,
                      pelagicPlate: _pelagicPlate,
                      dolphinPlate: _dolphinPlate,
                      specks: _distantSpecks,
                      readPose: () => _poseNotifier.value,
                      readPulse: () => (
                        pos: _pulsePos,
                        age: _pulseAge,
                        power: _pulsePower,
                      ),
                    ),
                    size: size,
                  ),
                ),
                // Tethered single preloaded song card floating serenely beneath
                // the solitary dolphin silhouette (strictly 1 preloaded track!).
                if (widget.hasUpcomingSong)
                  ValueListenableBuilder<_SolitaryDolphinPose>(
                    valueListenable: _poseNotifier,
                    builder: (context, pose, _) {
                      final anchorX =
                          (pose.normalizedPos.dx * viewportSize.width)
                              .clamp(
                                124.0,
                                math.max(124.0, viewportSize.width - 124.0),
                              )
                              .toDouble();
                      final anchorY =
                          (pose.normalizedPos.dy * viewportSize.height + 64.0)
                              .clamp(
                                170.0,
                                math.max(170.0, viewportSize.height - 230.0),
                              )
                              .toDouble();
                      final cardWidth = (viewportSize.width - 48.0)
                          .clamp(220.0, 316.0)
                          .toDouble();
                      return Positioned(
                        left: (anchorX - cardWidth * 0.5)
                            .clamp(
                              20.0,
                              math.max(
                                20.0,
                                viewportSize.width - cardWidth - 20.0,
                              ),
                            )
                            .toDouble(),
                        top: anchorY,
                        width: cardWidth,
                        child: _SolitarySongCard(
                          key: const Key('pelagic-solitary-song-card'),
                          badgeLabel: widget.badgeLabel,
                          songTitle: widget.songTitle,
                          songSubtitle: widget.songSubtitle,
                          tapHint: widget.tapHint,
                          onTap: () {
                            HapticFeedback.lightImpact();
                            triggerAcousticPulse(
                              Offset(
                                pose.normalizedPos.dx * viewportSize.width,
                                pose.normalizedPos.dy * viewportSize.height,
                              ),
                              viewportSize,
                            );
                            widget.onDolphinTap?.call();
                          },
                        ),
                      );
                    },
                  ),
              ],
            ),
          );
        },
      );
}

class _SolitaryDolphinPose {
  const _SolitaryDolphinPose({
    required this.normalizedPos,
    required this.tiltRadians,
    required this.facingRight,
    required this.reveal,
  });

  final Offset normalizedPos;
  final double tiltRadians;
  final bool facingRight;
  final double reveal;
}

class _PelagicSpeck {
  const _PelagicSpeck({
    required this.baseX,
    required this.baseY,
    required this.speed,
    required this.size,
    required this.phase,
  });

  final double baseX;
  final double baseY;
  final double speed;
  final double size;
  final double phase;
}

class _PelagicSolitaryPainter extends CustomPainter {
  _PelagicSolitaryPainter({
    required this.frameListenable,
    required this.program,
    required this.pelagicPlate,
    required this.dolphinPlate,
    required this.specks,
    required this.readPose,
    required this.readPulse,
  }) : super(repaint: frameListenable);

  final ValueListenable<OceanSceneFrame> frameListenable;
  final ui.FragmentProgram? program;
  final ui.Image? pelagicPlate;
  final ui.Image? dolphinPlate;
  final List<_PelagicSpeck> specks;
  final _SolitaryDolphinPose Function() readPose;
  final ({Offset pos, double age, double power}) Function() readPulse;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final frame = frameListenable.value;
    final prog = program;
    final bg = pelagicPlate;
    final pulse = readPulse();

    if (prog != null && bg != null) {
      final uvRect = OceanArtAssets.computeCoverUvRect(
        size,
        bg.width,
        bg.height,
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
        ..setFloat(8, pulse.pos.dx)
        ..setFloat(9, pulse.pos.dy)
        ..setFloat(10, pulse.age)
        ..setFloat(11, pulse.power)
        ..setImageSampler(0, bg);
      canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
    }

    // Distant tiny pelagic specks drifting in deep haze (scale reference)
    final lifeAlpha = frame.progress.life;
    if (lifeAlpha > 0.02) {
      final speckPaint = Paint()
        ..color = Color.fromRGBO(5, 22, 38, 0.42 * lifeAlpha)
        ..style = PaintingStyle.fill;
      for (final s in specks) {
        final x = ((s.baseX + frame.elapsedSeconds * s.speed) % 1.12 - 0.06) *
            size.width;
        final y = (s.baseY +
                math.sin(frame.elapsedSeconds * 0.7 + s.phase) * 0.014) *
            size.height;
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(x, y),
            width: s.size * 2.2,
            height: s.size,
          ),
          speckPaint,
        );
      }
    }

    // 3D sunlit photographic dolphin gliding through the cathedral sunbeams,
    // dynamically eating brighter sunlit aquamarine glow when swimming into the
    // right-hand sunbeam column (matching Ocean Eye's Avatar lighting!).
    final dolphin = dolphinPlate;
    final pose = readPose();
    final sunCatch = ((pose.normalizedPos.dx - 0.32) / 0.36).clamp(0.0, 1.0);
    final dolphinOpacity = (0.28 + 0.66 * pose.reveal).clamp(0.0, 0.94);
    if (dolphin != null && dolphinOpacity > 0.01) {
      final center = Offset(
        pose.normalizedPos.dx * size.width,
        pose.normalizedPos.dy * size.height,
      );
      final targetW = (size.shortestSide * 0.58).clamp(192.0, 276.0);
      final targetH = targetW * (dolphin.height / math.max(dolphin.width, 1));
      final src = Rect.fromLTWH(
        0,
        0,
        dolphin.width.toDouble(),
        dolphin.height.toDouble(),
      );
      final dst = Rect.fromCenter(
        center: Offset.zero,
        width: targetW,
        height: targetH,
      );

      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(pose.tiltRadians);
      final breathe = 1.0 + math.sin(frame.elapsedSeconds * 0.9) * 0.016;
      canvas.scale(breathe, breathe);

      // Sunlit golden-aquamarine volumetric scatter intensifying inside sunbeams
      final haloRadius = targetW * 0.56;
      canvas.drawCircle(
        const Offset(14, -18),
        haloRadius,
        Paint()
          ..shader = ui.Gradient.radial(
            const Offset(14, -18),
            haloRadius,
            [
              Color.fromRGBO(
                130,
                228,
                245,
                (0.14 + 0.14 * sunCatch) * pose.reveal,
              ),
              const Color(0x00000000),
            ],
          ),
      );

      // Draw authentic 3D sunlit aquamarine/sapphire dolphin
      canvas.drawImageRect(
        dolphin,
        src,
        dst,
        Paint()
          ..filterQuality = FilterQuality.high
          ..color = Color.fromRGBO(255, 255, 255, dolphinOpacity),
      );

      // Subtle trailing sunlit micro-bubbles slipping off the tail fluke
      if (lifeAlpha > 0.15) {
        final bPaint = Paint()
          ..color = Color.fromRGBO(178, 240, 255, 0.34 * lifeAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9;
        for (var i = 0; i < 4; i++) {
          final p = (frame.elapsedSeconds * 0.55 + i * 0.25) % 1.0;
          final bx = -targetW * 0.44 - p * 34.0;
          final by = targetH * 0.22 - p * 26.0 + math.sin(p * 8.0 + i) * 4.0;
          canvas.drawCircle(Offset(bx, by), 1.3 + (1.0 - p) * 1.5, bPaint);
        }
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _PelagicSolitaryPainter oldDelegate) =>
      oldDelegate.program != program ||
      oldDelegate.pelagicPlate != pelagicPlate ||
      oldDelegate.dolphinPlate != dolphinPlate;
}

class _SolitarySongCard extends StatelessWidget {
  const _SolitarySongCard({
    super.key,
    required this.badgeLabel,
    required this.songTitle,
    required this.songSubtitle,
    required this.tapHint,
    required this.onTap,
  });

  final String badgeLabel;
  final String songTitle;
  final String songSubtitle;
  final String tapHint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: const Color(0x78041426),
            border: Border.all(
              color: OceanPalette.sunlitCyan.withValues(alpha: 0.28),
              width: 0.9,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.34),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                badgeLabel.toUpperCase(),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: OceanPalette.sunlitCyan.withValues(alpha: 0.85),
                      letterSpacing: 1.8,
                      fontWeight: FontWeight.w600,
                      fontSize: 10,
                    ),
              ),
              const SizedBox(height: 5),
              Text(
                songTitle,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: OceanPalette.foamPrimary,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
              ),
              if (songSubtitle.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  songSubtitle,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: OceanPalette.mistSecondary,
                      ),
                ),
              ],
              const SizedBox(height: 6),
              Text(
                tapHint,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: OceanPalette.subtleTertiary,
                      fontSize: 10.5,
                    ),
              ),
            ],
          ),
        ),
      );
}
