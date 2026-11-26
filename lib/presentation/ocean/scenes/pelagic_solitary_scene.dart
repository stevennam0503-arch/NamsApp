import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../ocean_art_plate_loader.dart';
import '../ocean_design_system.dart';
import '../ocean_scene_host.dart';

/// Tầng 3 — Lòng Biển Rực Rỡ & Cá Heo Uốn Lượn (Queue 1 bài duy nhất).
///
/// Upgraded directly from user hands-on phone feedback:
/// 1. **Flexible Swimming 3D Dolphin:** renders `solitary_dolphin.webp` through
///    `shaders/swimming_dolphin.frag` driving a biological traveling sine-wave
///    spine/tail undulation + animated sunlit caustics + Pandora iridescent sheen
///    (NEVER stiff!).
/// 2. **Vibrant Colorful Tropical Fish Schools (`những chú cá sặc sỡ`):**
///    38 smoothly animated multi-species reef fish (coral tangerine, electric
///    turquoise-gold, royal sapphire-amber, orchid-pearl, sunlit butterfly gold,
///    mint-aqua chromis) pre-baked into a single crisp cached sprite atlas and
///    drawn via zero-allocation `canvas.drawAtlas` in 2 atmospheric depth layers,
///    gently parting when the user touches the water!
/// 3. **Visibly Rippling Liquid Water Ceiling & Sweeping Sunbeams:** live
///    multi-octave wave motion at the top water surface + 4 simultaneous
///    non-jittering 52Hz sonar rings on rapid taps.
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

class _SonarSlot {
  double x = 0.5;
  double y = 0.4;
  double age = 1.2;
  double power = 0.0;
  bool get isActive => age < 1.0 && power > 0.005;
}

class _ColorfulFish {
  _ColorfulFish({
    required this.species,
    required this.depthLayer, // 0 = distant misty, 1 = vibrant mid-foreground
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.baseSpeed,
    required this.facingRight,
    required this.scale,
    required this.phase,
    required this.bobAmp,
  });

  final int species;
  final int depthLayer;
  double x;
  double y;
  double vx;
  double vy;
  final double baseSpeed;
  final bool facingRight;
  final double scale;
  final double phase;
  final double bobAmp;
}

/// Cached multi-species colorful tropical reef fish sprite atlas (6 species × 2
/// tail-flex frames = 12 sprites on a single 768×128 GPU texture).
abstract final class _TropicalFishAtlasCache {
  static const int speciesCount = 6;
  static const int framesPerSpecies = 2;
  static const double cellSize = 64.0;

  static ui.Image? _atlas;
  static Future<ui.Image?>? _pending;

  static ui.Image? get cached => _atlas;

  static Future<ui.Image?> load() {
    if (_atlas != null) return Future<ui.Image?>.value(_atlas);
    return _pending ??= () async {
      try {
        final img = await _bakeAtlas();
        _atlas = img;
        return img;
      } on Object {
        return null;
      } finally {
        _pending = null;
      }
    }();
  }

  static Future<ui.Image> _bakeAtlas() async {
    const int cols = speciesCount * framesPerSpecies;
    const double width = cols * cellSize;
    // Row 0 = right-facing upright fish; Row 1 = left-facing upright fish (never upside-down!)
    const double height = cellSize * 2.0;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, width, height));

    const palettes = <({
      Color top,
      Color body,
      Color belly,
      Color fin,
      Color accent,
    })>[
      // 0. Coral Tangerine & Warm Gold Anthias
      (
        top: Color(0xFFFF5E3A),
        body: Color(0xFFFF8C42),
        belly: Color(0xFFFFDF8E),
        fin: Color(0xFFFFB703),
        accent: Color(0xFFFFF5E1),
      ),
      // 1. Pandora Turquoise & Electric Gold Tang
      (
        top: Color(0xFF06B6D4),
        body: Color(0xFF22D3EE),
        belly: Color(0xFFA5F3FC),
        fin: Color(0xFFFDE047),
        accent: Color(0xFF0E7490),
      ),
      // 2. Royal Sapphire & Sunlit Amber Damsel
      (
        top: Color(0xFF1D4ED8),
        body: Color(0xFF3B82F6),
        belly: Color(0xFF93C5FD),
        fin: Color(0xFFFBBF24),
        accent: Color(0xFFFEF08A),
      ),
      // 3. Orchid Magenta & Pearl Fairy Basslet
      (
        top: Color(0xFFD946EF),
        body: Color(0xFFF472B6),
        belly: Color(0xFFFCE7F3),
        fin: Color(0xFF7DD3FC),
        accent: Color(0xFFE0F2FE),
      ),
      // 4. Sunlit Lemon & Coral Butterflyfish
      (
        top: Color(0xFFEAB308),
        body: Color(0xFFFDE047),
        belly: Color(0xFFFEF9C3),
        fin: Color(0xFFFB923C),
        accent: Color(0xFF1E3A5F),
      ),
      // 5. Luminous Mint-Aqua Reef Chromis
      (
        top: Color(0xFF0D9488),
        body: Color(0xFF2DD4BF),
        belly: Color(0xFFCCFBF1),
        fin: Color(0xFF67E8F9),
        accent: Color(0xFFECFEFF),
      ),
    ];

    for (var s = 0; s < speciesCount; s++) {
      final p = palettes[s];
      for (var f = 0; f < framesPerSpecies; f++) {
        final col = s * framesPerSpecies + f;
        final cx = col * cellSize + cellSize * 0.5;
        final tailWag = f == 0 ? -4.2 : 4.2;

        for (var dirRow = 0; dirRow < 2; dirRow++) {
          final cy = dirRow * cellSize + cellSize * 0.5;
          canvas.save();
          canvas.translate(cx, cy);
          if (dirRow == 1) {
            // Mirror horizontally so left-swimming fish keep dorsal fin upright!
            canvas.scale(-1.0, 1.0);
          }

          // Translucent flowing tail fin (curved left -> flexes up/down by frame)
          final tailPath = Path()
            ..moveTo(-11, 0)
            ..quadraticBezierTo(-19, -4 + tailWag * 0.6, -26, -10 + tailWag)
            ..quadraticBezierTo(-21, tailWag * 0.4, -26, 10 + tailWag)
            ..quadraticBezierTo(-19, 4 + tailWag * 0.6, -11, 0)
            ..close();
          canvas.drawPath(
            tailPath,
            Paint()
              ..shader = ui.Gradient.linear(
                const Offset(-11, 0),
                const Offset(-26, 0),
                [p.fin.withValues(alpha: 0.88), p.fin.withValues(alpha: 0.28)],
              ),
          );

          // Delicate translucent dorsal & pelvic fins
          final dorsalPath = Path()
            ..moveTo(5, -7)
            ..quadraticBezierTo(-3, -15, -12, -6 + tailWag * 0.25)
            ..close();
          canvas.drawPath(
            dorsalPath,
            Paint()..color = p.fin.withValues(alpha: 0.72),
          );

          final pelvicPath = Path()
            ..moveTo(4, 6)
            ..quadraticBezierTo(-2, 13, -9, 6 + tailWag * 0.2)
            ..close();
          canvas.drawPath(
            pelvicPath,
            Paint()..color = p.fin.withValues(alpha: 0.62),
          );

          // Sleek sculpted 3D shaded tropical fish body (facing right before mirror!)
          final bodyPath = Path()
            ..moveTo(21, 0)
            ..cubicTo(15, -10.5, -2, -10.5, -14, -2 + tailWag * 0.2)
            ..quadraticBezierTo(-15.5, tailWag * 0.25, -14, 2 + tailWag * 0.2)
            ..cubicTo(-2, 10.5, 15, 10.5, 21, 0)
            ..close();

          canvas.drawPath(
            bodyPath,
            Paint()
              ..shader = ui.Gradient.linear(
                const Offset(4, -10),
                const Offset(4, 10),
                [p.top, p.body, p.belly],
                const [0.0, 0.52, 1.0],
              ),
          );

          // Soft glowing tropical iridescence stripe & sunlit dorsal highlight
          canvas.save();
          canvas.clipPath(bodyPath);
          canvas.drawOval(
            Rect.fromCenter(center: const Offset(2, -1), width: 7, height: 18),
            Paint()..color = p.accent.withValues(alpha: 0.34),
          );
          canvas.drawOval(
            Rect.fromCenter(center: const Offset(5, -6.2), width: 18, height: 4.5),
            Paint()..color = Colors.white.withValues(alpha: 0.36),
          );
          canvas.restore();

          // Crisp delicate eye glint
          canvas.drawCircle(
            const Offset(13.5, -1.8),
            2.0,
            Paint()..color = const Color(0xDD041526),
          );
          canvas.drawCircle(
            const Offset(14.1, -2.3),
            0.75,
            Paint()..color = Colors.white.withValues(alpha: 0.9),
          );

          canvas.restore();
        }
      }
    }

    final picture = recorder.endRecording();
    try {
      return await picture.toImage(width.toInt(), height.toInt());
    } finally {
      picture.dispose();
    }
  }
}

class PelagicSolitarySceneState extends State<PelagicSolitaryScene> {
  static const int _maxPulses = 4;
  static const int _fishCount = 38;

  late final OceanSceneController _effectiveController =
      widget.controller ?? OceanSceneController();

  ui.FragmentProgram? _bgProgram;
  ui.FragmentProgram? _dolphinProgram;
  ui.Image? _pelagicPlate;
  ui.Image? _dolphinPlate;
  ui.Image? _fishAtlas;

  final ValueNotifier<_SolitaryDolphinPose> _poseNotifier =
      ValueNotifier<_SolitaryDolphinPose>(
    const _SolitaryDolphinPose(
      normalizedPos: Offset(0.50, 0.39),
      tiltRadians: -0.05,
      reveal: 1.0,
    ),
  );

  // 4-slot non-jittering sonar ripple buffer
  final List<_SonarSlot> _pulses = List<_SonarSlot>.generate(
    _maxPulses,
    (_) => _SonarSlot(),
  );
  int _nextPulseSlot = 0;
  int _pulseCount = 0;

  // Vibrant multi-species colorful tropical fish school
  late final List<_ColorfulFish> _fish = _buildColorfulSchool();

  // Pre-allocated zero-GC drawAtlas buffers
  final List<Rect> _farRects = <Rect>[];
  final List<RSTransform> _farTransforms = <RSTransform>[];
  final List<Color> _farColors = <Color>[];
  final List<Rect> _nearRects = <Rect>[];
  final List<RSTransform> _nearTransforms = <RSTransform>[];
  final List<Color> _nearColors = <Color>[];

  int get pulseCount => _pulseCount;
  int get colorfulFishCount => _fish.length;

  static List<_ColorfulFish> _buildColorfulSchool() {
    final rng = math.Random(5277);
    return List<_ColorfulFish>.generate(_fishCount, (i) {
      final isNear = i >= 14;
      final facingRight = i % 3 != 0;
      final speed = (isNear ? 0.052 : 0.026) + rng.nextDouble() * (isNear ? 0.036 : 0.018);
      return _ColorfulFish(
        species: i % _TropicalFishAtlasCache.speciesCount,
        depthLayer: isNear ? 1 : 0,
        x: rng.nextDouble(),
        y: isNear
            ? 0.24 + rng.nextDouble() * 0.56
            : 0.20 + rng.nextDouble() * 0.52,
        vx: facingRight ? speed : -speed,
        vy: 0.0,
        baseSpeed: speed,
        facingRight: facingRight,
        scale: isNear
            ? (0.48 + rng.nextDouble() * 0.44)
            : (0.24 + rng.nextDouble() * 0.20),
        phase: rng.nextDouble() * math.pi * 2,
        bobAmp: 0.010 + rng.nextDouble() * 0.014,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    _bgProgram =
        OceanArtAssets.cachedProgram(OceanArtAssets.pelagicSunbeamsShader);
    _dolphinProgram =
        OceanArtAssets.cachedProgram(OceanArtAssets.swimmingDolphinShader);
    _pelagicPlate =
        OceanArtAssets.cachedPlate(OceanArtAssets.pelagicSunbeamsPlate);
    _dolphinPlate =
        OceanArtAssets.cachedPlate(OceanArtAssets.solitaryDolphinPlate);
    _fishAtlas = _TropicalFishAtlasCache.cached;
    unawaited(_loadAssets());
  }

  Future<void> _loadAssets() async {
    final results = await Future.wait<Object?>([
      OceanArtAssets.loadProgram(OceanArtAssets.pelagicSunbeamsShader),
      OceanArtAssets.loadProgram(OceanArtAssets.swimmingDolphinShader),
      OceanArtAssets.loadPlate(OceanArtAssets.pelagicSunbeamsPlate),
      OceanArtAssets.loadPlate(OceanArtAssets.solitaryDolphinPlate),
      _TropicalFishAtlasCache.load(),
    ]);
    if (!mounted) return;
    setState(() {
      _bgProgram = results[0] as ui.FragmentProgram?;
      _dolphinProgram = results[1] as ui.FragmentProgram?;
      _pelagicPlate = results[2] as ui.Image?;
      _dolphinPlate = results[3] as ui.Image?;
      _fishAtlas = results[4] as ui.Image?;
    });
  }

  /// Sends a non-jittering 52Hz sonar ripple AND gently scatters nearby colorful fish!
  void triggerAcousticPulse(Offset localPosition, Size viewportSize) {
    if (viewportSize.width <= 0 || viewportSize.height <= 0) return;
    final nx = (localPosition.dx / viewportSize.width).clamp(0.04, 0.96);
    final ny = (localPosition.dy / viewportSize.height).clamp(0.04, 0.96);

    var slotIdx = _pulses.indexWhere((p) => !p.isActive);
    if (slotIdx < 0) {
      slotIdx = _nextPulseSlot;
      _nextPulseSlot = (_nextPulseSlot + 1) % _maxPulses;
    } else {
      _nextPulseSlot = (slotIdx + 1) % _maxPulses;
    }
    _pulses[slotIdx]
      ..x = nx
      ..y = ny
      ..age = 0.001
      ..power = 1.0;

    // Gentle organic fish scatter away from finger touch
    for (final f in _fish) {
      final dx = f.x - nx;
      final dy = f.y - ny;
      final d2 = dx * dx + dy * dy;
      if (d2 < 0.065 && d2 > 1e-5) {
        final d = math.sqrt(d2);
        final push = (1.0 - d / 0.255) * (f.depthLayer == 1 ? 0.14 : 0.05);
        f.vx += (dx / d) * push;
        f.vy += (dy / d) * push;
      }
    }

    _pulseCount++;
    _effectiveController.requestInteractiveBoost(
      const Duration(milliseconds: 2600),
      fps: 30,
    );
  }

  void _stepSimulation(OceanSceneFrame frame) {
    final dt = frame.deltaSeconds.clamp(0.0, 0.08);
    if (dt <= 0) return;

    for (final p in _pulses) {
      if (p.age < 1.0) {
        p.age = (p.age + dt * 0.45).clamp(0.0, 1.05);
        p.power = (1.0 - p.age).clamp(0.0, 1.0);
      } else {
        p.power = 0.0;
      }
    }

    // Graceful fluid swimming arc through the cathedral sunbeams
    final t = frame.elapsedSeconds;
    final nx = 0.50 + math.sin(t * 0.34) * 0.16;
    final ny = 0.38 + math.sin(t * 0.68) * 0.044 + math.cos(t * 0.24) * 0.015;
    final vx = math.cos(t * 0.34) * 0.16 * 0.34;
    final vy = math.cos(t * 0.68) * 0.044 * 0.68;
    // Dynamic natural pitch pitch-angle following real swimming velocity + tail kick!
    final tilt = (vy / math.max(vx.abs() + 0.07, 0.07)).clamp(-0.24, 0.24) * 0.52 +
        math.sin(t * 4.5) * 0.028;

    _poseNotifier.value = _SolitaryDolphinPose(
      normalizedPos: Offset(nx, ny),
      tiltRadians: tilt,
      reveal: frame.progress.structure,
    );

    // Step all 38 vibrant colorful reef fish smoothly
    for (final f in _fish) {
      final targetVx = f.facingRight ? f.baseSpeed : -f.baseSpeed;
      final targetVy = math.sin(t * 1.45 + f.phase) * f.bobAmp;
      f.vx += (targetVx - f.vx) * (dt * 2.4).clamp(0.0, 1.0);
      f.vy += (targetVy - f.vy) * (dt * 2.8).clamp(0.0, 1.0);

      f.x += f.vx * dt;
      f.y = (f.y + f.vy * dt).clamp(0.16, 0.86);

      if (f.facingRight && f.x > 1.12) {
        f.x = -0.12;
      } else if (!f.facingRight && f.x < -0.12) {
        f.x = 1.12;
      }
    }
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
          return Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (e) =>
                triggerAcousticPulse(e.localPosition, viewportSize),
            child: Stack(
              fit: StackFit.expand,
              children: [
                OceanSceneHost(
                  sceneId: 'tier3-pelagic-52hz',
                  sceneLabel: 'Lòng biển rực rỡ & Cá heo',
                  depthTier: 'Tầng 3',
                  hibernatedColor: OceanPalette.trenchInk,
                  controller: _effectiveController,
                  revealDuration: const Duration(milliseconds: 4500),
                  ambientFps: 24,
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
                    painter: _PelagicVibrantPainter(
                      frameListenable: frameListenable,
                      bgProgram: _bgProgram,
                      dolphinProgram: _dolphinProgram,
                      pelagicPlate: _pelagicPlate,
                      dolphinPlate: _dolphinPlate,
                      fishAtlas: _fishAtlas,
                      fish: _fish,
                      pulses: _pulses,
                      farRects: _farRects,
                      farTransforms: _farTransforms,
                      farColors: _farColors,
                      nearRects: _nearRects,
                      nearTransforms: _nearTransforms,
                      nearColors: _nearColors,
                      readPose: () => _poseNotifier.value,
                    ),
                    size: size,
                  ),
                ),
                // Tethered single preloaded song card gliding below the swimming dolphin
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
                          (pose.normalizedPos.dy * viewportSize.height + 68.0)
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
    required this.reveal,
  });

  final Offset normalizedPos;
  final double tiltRadians;
  final double reveal;
}

class _PelagicVibrantPainter extends CustomPainter {
  _PelagicVibrantPainter({
    required this.frameListenable,
    required this.bgProgram,
    required this.dolphinProgram,
    required this.pelagicPlate,
    required this.dolphinPlate,
    required this.fishAtlas,
    required this.fish,
    required this.pulses,
    required this.farRects,
    required this.farTransforms,
    required this.farColors,
    required this.nearRects,
    required this.nearTransforms,
    required this.nearColors,
    required this.readPose,
  }) : super(repaint: frameListenable);

  final ValueListenable<OceanSceneFrame> frameListenable;
  final ui.FragmentProgram? bgProgram;
  final ui.FragmentProgram? dolphinProgram;
  final ui.Image? pelagicPlate;
  final ui.Image? dolphinPlate;
  final ui.Image? fishAtlas;
  final List<_ColorfulFish> fish;
  final List<_SonarSlot> pulses;
  final List<Rect> farRects;
  final List<RSTransform> farTransforms;
  final List<Color> farColors;
  final List<Rect> nearRects;
  final List<RSTransform> nearTransforms;
  final List<Color> nearColors;
  final _SolitaryDolphinPose Function() readPose;

  void _drawFishStratum(
    Canvas canvas,
    ui.Image atlas,
    Size size,
    double time,
    double revealAlpha,
    int layer,
    List<Rect> rects,
    List<RSTransform> transforms,
    List<Color> colors,
  ) {
    if (revealAlpha <= 0.02) return;
    rects.clear();
    transforms.clear();
    colors.clear();

    const cell = _TropicalFishAtlasCache.cellSize;
    const halfCell = cell * 0.5;

    for (final f in fish) {
      if (f.depthLayer != layer) continue;
      final px = f.x * size.width;
      final py = f.y * size.height;
      final movingLeft = f.vx < 0;
      final dirRow = movingLeft ? 1 : 0;
      final rot = movingLeft
          ? math.atan2(-f.vy, -f.vx).clamp(-0.45, 0.45)
          : math.atan2(f.vy, f.vx).clamp(-0.45, 0.45);
      final tailBeat =
          ((time * (layer == 1 ? 6.8 : 4.8) + f.phase).floor() & 1);
      final col = f.species * _TropicalFishAtlasCache.framesPerSpecies + tailBeat;
      rects.add(Rect.fromLTWH(col * cell, dirRow * cell, cell, cell));

      transforms.add(
        RSTransform.fromComponents(
          rotation: rot.toDouble(),
          scale: f.scale,
          anchorX: halfCell,
          anchorY: halfCell,
          translateX: px,
          translateY: py,
        ),
      );

      // Sunlit fish near upper-right sunbeams glow slightly brighter; deep layer blends softly into blue water
      final sunBoost = ((f.x - 0.35) * 0.6 + (0.65 - f.y) * 0.5).clamp(0.0, 1.0);
      if (layer == 0) {
        final a = (revealAlpha * (0.36 + 0.18 * sunBoost)).clamp(0.0, 0.56);
        colors.add(Color.fromRGBO(110, 200, 232, a));
      } else {
        final a = (revealAlpha * (0.78 + 0.20 * sunBoost)).clamp(0.0, 0.96);
        colors.add(Color.fromRGBO(255, 255, 255, a));
      }
    }

    if (rects.isEmpty) return;
    canvas.drawAtlas(
      atlas,
      transforms,
      rects,
      colors,
      BlendMode.modulate,
      null,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final frame = frameListenable.value;
    final prog = bgProgram;
    final bg = pelagicPlate;

    // 1. Live Rippling Water Ceiling + Cathedral Sunbeams + 4-Slot Ripples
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
        ..setFloat(7, frame.progress.overall);
      for (var i = 0; i < 4; i++) {
        final base = 8 + i * 4;
        final p = pulses[i];
        shader
          ..setFloat(base, p.x)
          ..setFloat(base + 1, p.y)
          ..setFloat(base + 2, p.age)
          ..setFloat(base + 3, p.power);
      }
      shader.setImageSampler(0, bg);
      canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
    }

    // 2. Distant atmospheric colorful fish stratum BEHIND the dolphin
    final atlas = fishAtlas;
    final lifeAlpha = frame.progress.life;
    if (atlas != null) {
      _drawFishStratum(
        canvas,
        atlas,
        size,
        frame.elapsedSeconds,
        lifeAlpha,
        0,
        farRects,
        farTransforms,
        farColors,
      );
    }

    // 3. FLEXIBLE SWIMMING 3D DOLPHIN via GPU Undulation + Sunlit Caustics Shader!
    final dolphin = dolphinPlate;
    final pose = readPose();
    final sunCatch = ((pose.normalizedPos.dx - 0.30) / 0.38).clamp(0.0, 1.0);
    final dolphinOpacity = (0.30 + 0.66 * pose.reveal).clamp(0.0, 0.96);

    if (dolphin != null && dolphinOpacity > 0.01) {
      final center = Offset(
        pose.normalizedPos.dx * size.width,
        pose.normalizedPos.dy * size.height,
      );
      final targetW = (size.shortestSide * 0.60).clamp(198.0, 286.0);
      final targetH = targetW * (dolphin.height / math.max(dolphin.width, 1));
      final breathe = 1.0 + math.sin(frame.elapsedSeconds * 1.1) * 0.018;
      final halfW = targetW * 0.5 * breathe;
      final halfH = targetH * 0.5 * breathe;

      // Soft sunlit volumetric glow behind the dolphin intensifying inside sunbeams
      final haloRadius = targetW * 0.56;
      canvas.drawCircle(
        center + const Offset(14, -18),
        haloRadius,
        Paint()
          ..shader = ui.Gradient.radial(
            center + const Offset(14, -18),
            haloRadius,
            [
              Color.fromRGBO(
                130,
                232,
                248,
                (0.14 + 0.16 * sunCatch) * pose.reveal,
              ),
              const Color(0x00000000),
            ],
          ),
      );

      final dProg = dolphinProgram;
      if (dProg != null) {
        // Generously padded axis-aligned rect so swinging tail fluke NEVER clips!
        final pad = math.max(halfW, halfH) * 1.48;
        final drawRect = Rect.fromCenter(
          center: center,
          width: pad * 2,
          height: pad * 2,
        );
        final dShader = dProg.fragmentShader();
        dShader
          ..setFloat(0, center.dx)
          ..setFloat(1, center.dy)
          ..setFloat(2, halfW)
          ..setFloat(3, halfH)
          ..setFloat(4, pose.tiltRadians)
          ..setFloat(5, frame.elapsedSeconds)
          ..setFloat(6, dolphinOpacity)
          ..setFloat(7, sunCatch)
          ..setImageSampler(0, dolphin);
        canvas.drawRect(
          drawRect,
          Paint()
            ..shader = dShader
            ..blendMode = BlendMode.srcOver,
        );
      } else {
        // Headless widget-test fallback
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.rotate(pose.tiltRadians);
        canvas.drawImageRect(
          dolphin,
          Rect.fromLTWH(
            0,
            0,
            dolphin.width.toDouble(),
            dolphin.height.toDouble(),
          ),
          Rect.fromCenter(
            center: Offset.zero,
            width: halfW * 2,
            height: halfH * 2,
          ),
          Paint()
            ..filterQuality = FilterQuality.high
            ..color = Color.fromRGBO(255, 255, 255, dolphinOpacity),
        );
        canvas.restore();
      }

      // Delicate rising micro-bubbles slipping off the undulating tail fluke
      if (lifeAlpha > 0.15) {
        final bPaint = Paint()
          ..color = Color.fromRGBO(184, 242, 255, 0.36 * lifeAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9;
        for (var i = 0; i < 5; i++) {
          final p = (frame.elapsedSeconds * 0.58 + i * 0.20) % 1.0;
          final bx = center.dx - halfW * 0.85 - p * 38.0;
          final by = center.dy +
              halfH * 0.32 -
              p * 30.0 +
              math.sin(p * 8.0 + i) * 4.5;
          canvas.drawCircle(Offset(bx, by), 1.3 + (1.0 - p) * 1.6, bPaint);
        }
      }
    }

    // 4. Vibrant colorful tropical fish swimming freely in mid-foreground!
    if (atlas != null) {
      _drawFishStratum(
        canvas,
        atlas,
        size,
        frame.elapsedSeconds,
        lifeAlpha,
        1,
        nearRects,
        nearTransforms,
        nearColors,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PelagicVibrantPainter oldDelegate) =>
      oldDelegate.bgProgram != bgProgram ||
      oldDelegate.dolphinProgram != dolphinProgram ||
      oldDelegate.pelagicPlate != pelagicPlate ||
      oldDelegate.dolphinPlate != dolphinPlate ||
      oldDelegate.fishAtlas != fishAtlas;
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
            color: const Color(0x74041426),
            border: Border.all(
              color: OceanPalette.sunlitCyan.withValues(alpha: 0.30),
              width: 0.9,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.32),
                blurRadius: 22,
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
                      color: OceanPalette.sunlitCyan.withValues(alpha: 0.88),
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
