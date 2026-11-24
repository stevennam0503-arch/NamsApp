import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback, rootBundle;

import '../ocean_waves.dart' show oceanWaveRouteObserver;

const List<Color> _reefDepthColors = [
  Color(0xFF0A3960),
  Color(0xFF062544),
  Color(0xFF04172E),
  Color(0xFF020C1A),
];

/// Interactive underwater coral reef sanctuary for the single-track QueueScreen.
///
/// Design & battery architecture:
/// - Reuses the sunlit anime ocean backdrop (`assets/images/ocean_eye_demo.png`)
///   so diving from NowPlayingScreen into QueueScreen feels 100% continuous.
/// - Pre-bakes the intricate colorful coral reef floor ONCE into an offscreen
///   `ui.Image` texture per viewport size (zero per-frame coral tessellation).
/// - Runs a single capped 24 fps CustomPainter (zero video decoders) animating:
///   1. Drifting diagonal sunlit god-rays & water caustics
///   2. Gently swaying luminous seagrass & sea anemone fronds
///   3. 18 vibrant tropical reef fish across 5 species with depth parallax &
///      touch-ripple scatter
///   4. 1 hero articulated swimming Bottlenose Dolphin (9-node spine physics,
///      vertical fluke propulsion, sun-caustic shimmer, bubble wake) carrying
///      the glowing bioluminescent next-song crest!
/// - Strictly hibernates (cancels timer, stops clock, unmounts heavy painters)
///   whenever covered by another route or app goes to background, then smoothly
///   draws back in on return.
class DolphinReefScene extends StatefulWidget {
  const DolphinReefScene({
    super.key,
    required this.animate,
    required this.hasDolphinSong,
    required this.badgeLabel,
    required this.songTitle,
    required this.songSubtitle,
    required this.tapHint,
    this.isLoopingCurrent = false,
    this.onDolphinTap,
    this.framesPerSecond = 24,
  }) : assert(framesPerSecond >= 10 && framesPerSecond <= 60);

  final bool animate;
  final bool hasDolphinSong;
  final String badgeLabel;
  final String songTitle;
  final String songSubtitle;
  final String tapHint;
  final bool isLoopingCurrent;
  final VoidCallback? onDolphinTap;
  final int framesPerSecond;

  @override
  State<DolphinReefScene> createState() => _DolphinReefSceneState();
}

class _DolphinReefSceneState extends State<DolphinReefScene>
    with WidgetsBindingObserver, RouteAware {
  final ValueNotifier<int> _frameTick = ValueNotifier<int>(0);
  final ValueNotifier<Offset> _crestAnchor =
      ValueNotifier<Offset>(const Offset(0.5, 0.27));
  final Stopwatch _clock = Stopwatch();
  final _ReefSimulation _sim = _ReefSimulation();

  Timer? _timer;
  ValueListenable<TickerModeData>? _tickerMode;
  PageRoute<dynamic>? _route;
  bool _routeIsTop = true;
  bool _appResumed = true;
  int _lastMicros = 0;

  ui.Image? _backdropImage;
  ui.Image? _reefFloorImage;
  Size _bakedFloorSize = Size.zero;
  bool _bakingFloor = false;
  Size _viewportSize = Size.zero;
  int _loadGeneration = 0;

  bool get _hibernating => !_routeIsTop || !_appResumed;

  bool get _shouldAnimate =>
      widget.animate &&
      !_hibernating &&
      (_tickerMode?.value.enabled ?? true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appResumed = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    unawaited(_loadBackdropImage());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _route) {
      if (_route != null) oceanWaveRouteObserver.unsubscribe(this);
      _route = route;
      oceanWaveRouteObserver.subscribe(this, route);
      _routeIsTop = route.isCurrent;
    }
    final notifier = TickerMode.getValuesNotifier(context);
    if (!identical(notifier, _tickerMode)) {
      _tickerMode?.removeListener(_syncTimer);
      _tickerMode = notifier..addListener(_syncTimer);
    }
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant DolphinReefScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.songTitle != widget.songTitle && widget.hasDolphinSong) {
      // Gentle celebratory surge & bubble wake when the upcoming song swaps!
      _sim.triggerDolphinSurge(gentle: true);
    }
    if (oldWidget.framesPerSecond != widget.framesPerSecond) {
      _timer?.cancel();
      _timer = null;
    }
    _syncTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    if (_appResumed && _routeIsTop) {
      _sim.resetReveal();
    }
    _syncTimer();
    if (mounted) setState(() {});
  }

  @override
  void didPush() => _setRouteTop(true);

  @override
  void didPushNext() => _setRouteTop(false);

  @override
  void didPopNext() {
    _sim.resetReveal();
    _setRouteTop(true);
  }

  @override
  void didPop() => _setRouteTop(false);

  void _setRouteTop(bool isTop) {
    if (_routeIsTop == isTop) return;
    _routeIsTop = isTop;
    _syncTimer();
    if (mounted) setState(() {});
  }

  Future<void> _loadBackdropImage() async {
    final gen = ++_loadGeneration;
    try {
      final bytes = await rootBundle.load('assets/images/ocean_eye_demo.png');
      final codec = await ui.instantiateImageCodec(
        bytes.buffer.asUint8List(),
        targetWidth: 720,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted || gen != _loadGeneration) {
        frame.image.dispose();
        return;
      }
      _backdropImage?.dispose();
      _backdropImage = frame.image;
      _frameTick.value++;
    } on Object {
      // Graceful procedural fallback in headless tests or missing asset.
    }
  }

  void _ensureReefFloorBaked(Size size) {
    if (size.isEmpty || _bakingFloor) return;
    if (_reefFloorImage != null &&
        (_bakedFloorSize.width - size.width).abs() < 4 &&
        (_bakedFloorSize.height - size.height).abs() < 4) {
      return;
    }
    _bakingFloor = true;
    try {
      final w = size.width.clamp(240.0, 900.0).round();
      final h = (size.height * 0.36).clamp(160.0, 460.0).round();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      _paintStaticCoralReefFloor(canvas, Size(w.toDouble(), h.toDouble()));
      final picture = recorder.endRecording();
      final img = picture.toImageSync(w, h);
      picture.dispose();
      _reefFloorImage?.dispose();
      _reefFloorImage = img;
      _bakedFloorSize = size;
    } on Object {
      // Ignore transient raster errors.
    } finally {
      _bakingFloor = false;
    }
  }

  void _syncTimer() {
    if (!mounted) return;
    if (_shouldAnimate) {
      if (_timer != null) return;
      _clock.start();
      _lastMicros = _clock.elapsedMicroseconds;
      _timer = Timer.periodic(
        Duration(microseconds: (1000000 / widget.framesPerSecond).round()),
        (_) {
          if (!mounted) return;
          final nowMicros = _clock.elapsedMicroseconds;
          final dt =
              ((nowMicros - _lastMicros) / 1000000.0).clamp(0.008, 0.065);
          _lastMicros = nowMicros;
          _sim.step(dt, hasDolphin: widget.hasDolphinSong);
          final nextAnchor = _sim.crestNormalizedAnchor;
          if ((nextAnchor - _crestAnchor.value).distanceSquared > 1e-6) {
            _crestAnchor.value = nextAnchor;
          }
          _frameTick.value++;
        },
      );
    } else {
      _timer?.cancel();
      _timer = null;
      _clock.stop();
    }
  }

  void _handleWaterTap(TapUpDetails details) {
    if (_hibernating || _viewportSize.isEmpty) return;
    final local = details.localPosition;
    final nx = (local.dx / _viewportSize.width).clamp(0.0, 1.0);
    final ny = (local.dy / _viewportSize.height).clamp(0.0, 1.0);
    _sim.addRipple(nx, ny);
    _sim.scatterFishAround(nx, ny);

    if (widget.hasDolphinSong && widget.onDolphinTap != null) {
      final d = _sim.dolphinNormalizedPos;
      final dx = (nx - d.dx) * _viewportSize.width;
      final dy = (ny - d.dy) * _viewportSize.height;
      if (dx * dx + dy * dy <= 110 * 110) {
        _triggerDolphinPlay();
        return;
      }
    }
    unawaited(HapticFeedback.selectionClick());
    _frameTick.value++;
  }

  void _triggerDolphinPlay() {
    if (!widget.hasDolphinSong || widget.onDolphinTap == null) return;
    final d = _sim.dolphinNormalizedPos;
    _sim.addRipple(d.dx, d.dy, strong: true);
    _sim.triggerDolphinSurge(gentle: false);
    unawaited(HapticFeedback.lightImpact());
    widget.onDolphinTap?.call();
  }

  @override
  void dispose() {
    _loadGeneration++;
    WidgetsBinding.instance.removeObserver(this);
    if (_route != null) oceanWaveRouteObserver.unsubscribe(this);
    _tickerMode?.removeListener(_syncTimer);
    _timer?.cancel();
    _clock.stop();
    _frameTick.dispose();
    _crestAnchor.dispose();
    _backdropImage?.dispose();
    _backdropImage = null;
    _reefFloorImage?.dispose();
    _reefFloorImage = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hibernating = _hibernating;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        _viewportSize = size;
        if (!hibernating && !size.isEmpty) {
          _ensureReefFloorBaked(size);
        }
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapUp: _handleWaterTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: _reefDepthColors,
                  ),
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 460),
                reverseDuration: const Duration(milliseconds: 160),
                switchInCurve: Curves.easeOutCubic,
                child: hibernating
                    ? const SizedBox.expand(
                        key: ValueKey('dolphin-reef-hibernated'),
                      )
                    : Stack(
                        key: const ValueKey('dolphin-reef-active'),
                        fit: StackFit.expand,
                        children: [
                          RepaintBoundary(
                            child: CustomPaint(
                              painter: _DolphinReefPainter(
                                sim: _sim,
                                backdrop: _backdropImage,
                                reefFloor: _reefFloorImage,
                                showDolphin: widget.hasDolphinSong,
                                animate: widget.animate,
                                repaint: _frameTick,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                          if (widget.hasDolphinSong)
                            _buildFloatingDolphinCrest(context, size),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFloatingDolphinCrest(BuildContext context, Size size) {
    final maxCardWidth = (size.width - 44).clamp(210.0, 320.0);
    return ValueListenableBuilder<Offset>(
      valueListenable: _crestAnchor,
      builder: (context, anchor, child) {
        final cx = (anchor.dx * size.width).clamp(
          maxCardWidth * 0.5 + 18,
          math.max(maxCardWidth * 0.5 + 18, size.width - maxCardWidth * 0.5 - 18),
        );
        final cy = (anchor.dy * size.height).clamp(
          112.0,
          math.max(112.0, size.height - 220.0),
        );
        return Positioned(
          left: cx - maxCardWidth * 0.5,
          top: cy - 58,
          width: maxCardWidth,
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
        child: Material(
          key: ValueKey('${widget.songTitle}|${widget.badgeLabel}'),
          color: Colors.transparent,
          child: InkWell(
            key: const Key('dolphin-song-crest'),
            borderRadius: BorderRadius.circular(22),
            onTap: _triggerDolphinPlay,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 11, 16, 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    const Color(0xFF0A3254).withValues(alpha: 0.66),
                    const Color(0xFF051A30).withValues(alpha: 0.78),
                  ],
                ),
                border: Border.all(
                  color: const Color(0xFF66F0EA).withValues(alpha: 0.45),
                  width: 1.1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF39D7E8).withValues(alpha: 0.16),
                    blurRadius: 20,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: widget.isLoopingCurrent
                              ? const Color(0xFFFFD166)
                              : const Color(0xFF5CF5E8),
                          boxShadow: [
                            BoxShadow(
                              color: (widget.isLoopingCurrent
                                      ? const Color(0xFFFFD166)
                                      : const Color(0xFF5CF5E8))
                                  .withValues(alpha: 0.8),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        widget.badgeLabel.toUpperCase(),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: const Color(0xFF9DF7F2),
                              letterSpacing: 1.8,
                              fontWeight: FontWeight.w700,
                              fontSize: 10.5,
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
                          color: const Color(0xFFF2FBFF),
                          fontWeight: FontWeight.w700,
                          height: 1.22,
                          shadows: const [
                            Shadow(
                              color: Color(0x99021120),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.songSubtitle,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: const Color(0xB8C5E8F8),
                        ),
                  ),
                  if (widget.tapHint.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      widget.tapHint,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: const Color(0x907CE9EE),
                            fontSize: 10.5,
                          ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _ReefFishSpecies {
  clownfish,
  blueTang,
  butterflyfish,
  coralAnthias,
  aquaChromis,
}

class _ReefFish {
  _ReefFish({
    required this.species,
    required this.x,
    required this.y,
    required this.depth,
    required this.baseSpeed,
    required this.dir,
    required this.phase,
    required this.sizeScale,
    required this.bobAmp,
    required this.bobFreq,
  });

  final _ReefFishSpecies species;
  double x;
  double y;
  final double depth; // 0.35 (far) .. 1.0 (near)
  final double baseSpeed;
  int dir; // +1 right, -1 left
  double phase;
  final double sizeScale;
  final double bobAmp;
  final double bobFreq;
  double vxBoost = 0;
  double vyBoost = 0;
}

class _ReefBubble {
  _ReefBubble({
    required this.x,
    required this.y,
    required this.radius,
    required this.speed,
    required this.wobblePhase,
    required this.alpha,
  });

  double x;
  double y;
  double radius;
  double speed;
  double wobblePhase;
  double alpha;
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

class _ReefSimulation {
  _ReefSimulation() {
    final rng = math.Random(2026);
    const speciesOrder = _ReefFishSpecies.values;
    for (var i = 0; i < 18; i++) {
      final depth = 0.38 + (i / 17.0) * 0.62;
      final species = speciesOrder[i % speciesOrder.length];
      final goingRight = i.isEven;
      // Distribute colorful fish gracefully across upper-mid & reef zones
      // while leaving a clear luminous lane for the hero dolphin.
      final yBand = i < 6
          ? 0.16 + rng.nextDouble() * 0.20
          : (i < 12
              ? 0.54 + rng.nextDouble() * 0.22
              : 0.64 + rng.nextDouble() * 0.20);
      fishes.add(
        _ReefFish(
          species: species,
          x: rng.nextDouble(),
          y: yBand,
          depth: depth,
          baseSpeed: (0.022 + rng.nextDouble() * 0.028) * (0.65 + depth * 0.55),
          dir: goingRight ? 1 : -1,
          phase: rng.nextDouble() * math.pi * 2,
          sizeScale: (0.62 + depth * 0.58) * (0.85 + rng.nextDouble() * 0.32),
          bobAmp: 0.006 + rng.nextDouble() * 0.011,
          bobFreq: 0.9 + rng.nextDouble() * 0.9,
        ),
      );
    }
    // Sort far -> near so painters render natural depth occlusion cleanly.
    fishes.sort((a, b) => a.depth.compareTo(b.depth));

    for (var i = 0; i < 20; i++) {
      bubbles.add(
        _ReefBubble(
          x: rng.nextDouble(),
          y: rng.nextDouble(),
          radius: 1.5 + rng.nextDouble() * 3.8,
          speed: 0.035 + rng.nextDouble() * 0.055,
          wobblePhase: rng.nextDouble() * math.pi * 2,
          alpha: 0.20 + rng.nextDouble() * 0.35,
        ),
      );
    }
  }

  final List<_ReefFish> fishes = [];
  final List<_ReefBubble> bubbles = [];
  final List<_ReefBubble> wakeBubbles = [];
  final List<_WaterRipple> ripples = [];
  final math.Random _rng = math.Random(77);

  double time = 0.0;
  double reveal = 0.0;
  double dolphinT = 0.25;
  double dolphinTailPhase = 0.0;
  double dolphinSurge = 0.0;
  double _wakeTimer = 0.0;

  Offset dolphinNormalizedPos = const Offset(0.50, 0.44);
  double dolphinHeadingX = 1.0;
  double dolphinPitchRad = 0.0;
  double dolphinFlipSign = 1.0; // smooth +1 (right) .. -1 (left) turn factor
  Offset crestNormalizedAnchor = const Offset(0.50, 0.27);

  void resetReveal() {
    reveal = 0.0;
  }

  void addRipple(double nx, double ny, {bool strong = false}) {
    ripples.add(_WaterRipple(x: nx, y: ny, strong: strong));
    if (ripples.length > 6) ripples.removeAt(0);
  }

  void scatterFishAround(double nx, double ny) {
    for (final fish in fishes) {
      final dx = fish.x - nx;
      final dy = fish.y - ny;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist < 0.28 && dist > 0.001) {
        final strength = (1.0 - dist / 0.28) * 0.24;
        fish.vxBoost += (dx / dist) * strength;
        fish.vyBoost += (dy / dist) * strength * 0.65;
        if (fish.vxBoost.abs() > 0.04) {
          fish.dir = fish.vxBoost >= 0 ? 1 : -1;
        }
      }
    }
  }

  void triggerDolphinSurge({required bool gentle}) {
    dolphinSurge = math.max(dolphinSurge, gentle ? 0.55 : 1.0);
    final burstCount = gentle ? 6 : 12;
    for (var i = 0; i < burstCount; i++) {
      wakeBubbles.add(
        _ReefBubble(
          x: dolphinNormalizedPos.dx -
              dolphinHeadingX * 0.07 +
              (_rng.nextDouble() - 0.5) * 0.05,
          y: dolphinNormalizedPos.dy + (_rng.nextDouble() - 0.5) * 0.035,
          radius: 1.8 + _rng.nextDouble() * 3.4,
          speed: 0.06 + _rng.nextDouble() * 0.07,
          wobblePhase: _rng.nextDouble() * math.pi * 2,
          alpha: 0.45 + _rng.nextDouble() * 0.35,
        ),
      );
    }
  }

  void step(double dt, {required bool hasDolphin}) {
    time += dt;
    if (reveal < 1.0) {
      reveal = (reveal + dt / 0.68).clamp(0.0, 1.0);
    }
    if (dolphinSurge > 0) {
      dolphinSurge = math.max(0.0, dolphinSurge - dt * 1.15);
    }

    // Step hero dolphin along a serene infinity / oceanic current loop.
    if (hasDolphin) {
      final speedMul = 1.0 + dolphinSurge * 1.35;
      dolphinT += dt * 0.29 * speedMul;
      dolphinTailPhase += dt * (4.3 + dolphinSurge * 5.0);

      final nextX = 0.50 + math.sin(dolphinT) * 0.25;
      final nextY = 0.44 + math.sin(dolphinT * 2.0) * 0.052;
      final vx = math.cos(dolphinT) * 0.25;
      final vy = math.cos(dolphinT * 2.0) * 0.104;

      dolphinNormalizedPos = Offset(nextX, nextY);
      dolphinHeadingX = vx >= 0 ? 1.0 : -1.0;
      final targetFlip = vx >= 0 ? 1.0 : -1.0;
      dolphinFlipSign += (targetFlip - dolphinFlipSign) * math.min(1.0, dt * 6.5);
      final absVx = math.max(0.06, vx.abs());
      final rawPitch = math.atan2(vy, absVx * 1.65).clamp(-0.26, 0.26);
      dolphinPitchRad += (rawPitch - dolphinPitchRad) * math.min(1.0, dt * 5.5);

      // Spring-damped floating song crest smoothly trailing slightly above the dolphin.
      final targetCrest = Offset(
        0.50 + (nextX - 0.50) * 0.34,
        (nextY - 0.175).clamp(0.18, 0.34),
      );
      final follow = math.min(1.0, dt * 3.8);
      crestNormalizedAnchor = Offset(
        crestNormalizedAnchor.dx + (targetCrest.dx - crestNormalizedAnchor.dx) * follow,
        crestNormalizedAnchor.dy + (targetCrest.dy - crestNormalizedAnchor.dy) * follow,
      );

      // Delicate fluke bubble wake.
      _wakeTimer += dt * speedMul;
      if (_wakeTimer >= 0.22) {
        _wakeTimer = 0.0;
        if (wakeBubbles.length < 26) {
          wakeBubbles.add(
            _ReefBubble(
              x: nextX - dolphinFlipSign * 0.13 + (_rng.nextDouble() - 0.5) * 0.02,
              y: nextY + 0.01 + (_rng.nextDouble() - 0.5) * 0.015,
              radius: 1.4 + _rng.nextDouble() * 2.2,
              speed: 0.055 + _rng.nextDouble() * 0.045,
              wobblePhase: _rng.nextDouble() * math.pi * 2,
              alpha: 0.42,
            ),
          );
        }
      }
    }

    // Step vibrant colorful reef fish.
    for (final fish in fishes) {
      fish.phase += dt * (5.2 + fish.baseSpeed * 42.0 + fish.vxBoost.abs() * 24.0);
      fish.x += (fish.dir * fish.baseSpeed + fish.vxBoost) * dt;
      fish.y += fish.vyBoost * dt;
      fish.vxBoost *= math.exp(-dt * 2.6);
      fish.vyBoost *= math.exp(-dt * 3.0);

      if (fish.x > 1.14) {
        fish.x = -0.14;
      } else if (fish.x < -0.14) {
        fish.x = 1.14;
      }
      fish.y = fish.y.clamp(0.13, 0.87);
    }

    // Step rising ambient bubbles.
    for (final b in bubbles) {
      b.y -= b.speed * dt;
      b.x += math.sin(time * 1.4 + b.wobblePhase) * 0.008 * dt;
      if (b.y < -0.04) {
        b.y = 1.04;
        b.x = _rng.nextDouble();
      }
    }

    // Step dolphin wake bubbles.
    for (var i = wakeBubbles.length - 1; i >= 0; i--) {
      final b = wakeBubbles[i];
      b.y -= b.speed * dt;
      b.x += math.sin(time * 2.6 + b.wobblePhase) * 0.014 * dt;
      b.alpha -= dt * 0.20;
      if (b.alpha <= 0.02 || b.y < 0.02) {
        wakeBubbles.removeAt(i);
      }
    }

    // Step water ripples.
    for (var i = ripples.length - 1; i >= 0; i--) {
      ripples[i].age += dt;
      if (ripples[i].age >= 1.15) {
        ripples.removeAt(i);
      }
    }
  }
}

class _DolphinReefPainter extends CustomPainter {
  _DolphinReefPainter({
    required this.sim,
    required this.backdrop,
    required this.reefFloor,
    required this.showDolphin,
    required this.animate,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _ReefSimulation sim;
  final ui.Image? backdrop;
  final ui.Image? reefFloor;
  final bool showDolphin;
  final bool animate;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = sim.time;
    final reveal = animate ? Curves.easeOutCubic.transform(sim.reveal) : 1.0;

    // 1. Seamless anime ocean backdrop (matching NowPlayingScreen palette).
    _paintOceanBackdrop(canvas, size, t, reveal);

    // 2. Drifting volumetric sunlight god-rays from Snell's window.
    _paintGodRays(canvas, size, t, reveal);

    // 3. Far-layer tropical fish (behind mid-water dolphin).
    final fishAlpha = ((reveal - 0.18) / 0.65).clamp(0.0, 1.0);
    if (fishAlpha > 0.01) {
      for (final fish in sim.fishes) {
        if (fish.depth < 0.66) {
          _paintTropicalFish(canvas, size, fish, t, fishAlpha);
        }
      }
    }

    // 4. Pre-baked vibrant colorful coral reef garden + gently swaying kelp.
    final reefAlpha = ((reveal - 0.08) / 0.58).clamp(0.0, 1.0);
    if (reefAlpha > 0.01) {
      _paintReefFloorAndSeagrass(canvas, size, t, reefAlpha);
    }

    // 5. Ambient bubbles & dolphin wake bubbles.
    _paintBubbles(canvas, size, sim.bubbles, reveal * 0.85);
    _paintBubbles(canvas, size, sim.wakeBubbles, reveal);

    // 6. Hero Articulated Bottlenose Dolphin + luminous song tether!
    final dolphinAlpha = ((reveal - 0.25) / 0.65).clamp(0.0, 1.0);
    if (showDolphin && dolphinAlpha > 0.01) {
      _paintDolphinCrestTether(canvas, size, dolphinAlpha);
      _paintArticulatedDolphin(canvas, size, t, dolphinAlpha);
    }

    // 7. Near-layer vibrant colorful reef fish swimming across foreground.
    if (fishAlpha > 0.01) {
      for (final fish in sim.fishes) {
        if (fish.depth >= 0.66) {
          _paintTropicalFish(canvas, size, fish, t, fishAlpha);
        }
      }
    }

    // 8. Interactive water touch ripples.
    _paintRipples(canvas, size);
  }

  void _paintOceanBackdrop(Canvas canvas, Size size, double t, double reveal) {
    final img = backdrop;
    if (img != null) {
      final imgAspect = img.width / img.height;
      final viewAspect = size.width / size.height;
      Rect src;
      if (imgAspect > viewAspect) {
        final cropW = img.height * viewAspect;
        final drift = math.sin(t * 0.16) * (img.width - cropW) * 0.08;
        final left = ((img.width - cropW) * 0.5 + drift)
            .clamp(0.0, math.max(0.0, img.width - cropW))
            .toDouble();
        src = Rect.fromLTWH(left, 0, cropW, img.height.toDouble());
      } else {
        final cropH = img.width / viewAspect;
        src = Rect.fromLTWH(
          0,
          (img.height - cropH) * 0.22,
          img.width.toDouble(),
          cropH,
        );
      }
      final paint = Paint()
        ..filterQuality = FilterQuality.low
        ..color = Color.fromRGBO(255, 255, 255, 0.76 * reveal);
      canvas.drawImageRect(img, src, Offset.zero & size, paint);
    }

    // Soft underwater depth veil ensuring foreground fish & dolphin pop vividly.
    final veil = Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, size.height),
        const [
          Color(0x28062A4C),
          Color(0x40051F3B),
          Color(0x6E041428),
          Color(0xC2020B17),
        ],
        const [0.0, 0.35, 0.72, 1.0],
      );
    canvas.drawRect(Offset.zero & size, veil);
  }

  void _paintGodRays(Canvas canvas, Size size, double t, double reveal) {
    final baseAlpha = 0.085 * reveal;
    if (baseAlpha <= 0.002) return;
    final origin = Offset(size.width * 0.68, -size.height * 0.06);
    for (var i = 0; i < 5; i++) {
      final sway = math.sin(t * (0.35 + i * 0.09) + i * 1.3) * 0.035;
      final spreadLeft = -0.34 + i * 0.13 + sway;
      final spreadRight = spreadLeft + 0.085 + (i % 2) * 0.03;
      final pulse = 0.72 + 0.28 * math.sin(t * 0.6 + i * 1.9);
      final path = Path()
        ..moveTo(origin.dx, origin.dy)
        ..lineTo(size.width * (0.5 + spreadLeft * 1.7), size.height * 0.86)
        ..lineTo(size.width * (0.5 + spreadRight * 1.7), size.height * 0.86)
        ..close();
      final rayPaint = Paint()
        ..shader = ui.Gradient.linear(
          origin,
          Offset(size.width * (0.5 + spreadLeft), size.height * 0.82),
          [
            const Color(0xFF9DF8FF).withValues(alpha: baseAlpha * pulse),
            const Color(0xFF47DCEB).withValues(alpha: baseAlpha * 0.42 * pulse),
            const Color(0x0047DCEB),
          ],
          const [0.0, 0.45, 1.0],
        );
      canvas.drawPath(path, rayPaint);
    }
  }

  void _paintReefFloorAndSeagrass(
    Canvas canvas,
    Size size,
    double t,
    double alpha,
  ) {
    final floor = reefFloor;
    final floorTop = size.height * 0.64;
    if (floor != null) {
      final dst = Rect.fromLTWH(0, floorTop, size.width, size.height - floorTop);
      canvas.drawImageRect(
        floor,
        Rect.fromLTWH(0, 0, floor.width.toDouble(), floor.height.toDouble()),
        dst,
        Paint()
          ..filterQuality = FilterQuality.low
          ..color = Color.fromRGBO(255, 255, 255, alpha),
      );
    }

    // Animated gently swaying kelp/seagrass fronds framing left & right reef corners.
    const kelpColors = [
      Color(0xFF1BB8A8),
      Color(0xFF2CD6C4),
      Color(0xFFFF7AA2),
      Color(0xFF46D9F2),
    ];
    for (var i = 0; i < 10; i++) {
      final isLeft = i < 5;
      final frac = isLeft ? (0.02 + i * 0.042) : (0.78 + (i - 5) * 0.045);
      final baseX = size.width * frac;
      final baseY = size.height + 6;
      final bladeH = size.height * (0.12 + (i % 3) * 0.042);
      final sway = math.sin(t * (1.25 + (i % 3) * 0.25) + i * 0.9) * 14.0;
      final bladePath = Path()
        ..moveTo(baseX - 4.5, baseY)
        ..quadraticBezierTo(
          baseX + sway * 0.55 - 3,
          baseY - bladeH * 0.55,
          baseX + sway,
          baseY - bladeH,
        )
        ..quadraticBezierTo(
          baseX + sway * 0.55 + 4,
          baseY - bladeH * 0.52,
          baseX + 4.5,
          baseY,
        )
        ..close();
      final col = kelpColors[i % kelpColors.length];
      canvas.drawPath(
        bladePath,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(baseX, baseY),
            Offset(baseX + sway, baseY - bladeH),
            [
              col.withValues(alpha: 0.22 * alpha),
              col.withValues(alpha: 0.62 * alpha),
            ],
          ),
      );
    }
  }

  void _paintDolphinCrestTether(Canvas canvas, Size size, double alpha) {
    final d = Offset(
      sim.dolphinNormalizedPos.dx * size.width,
      sim.dolphinNormalizedPos.dy * size.height - 20,
    );
    final c = Offset(
      sim.crestNormalizedAnchor.dx * size.width,
      sim.crestNormalizedAnchor.dy * size.height + 46,
    );
    final mid = Offset((d.dx + c.dx) * 0.5, (d.dy + c.dy) * 0.5 + 8);
    final path = Path()
      ..moveTo(d.dx, d.dy)
      ..quadraticBezierTo(mid.dx, mid.dy, c.dx, c.dy);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..shader = ui.Gradient.linear(
          d,
          c,
          [
            const Color(0xFF7AF7FF).withValues(alpha: 0.42 * alpha),
            const Color(0xFF47DCEB).withValues(alpha: 0.18 * alpha),
          ],
        ),
    );
  }

  void _paintArticulatedDolphin(
    Canvas canvas,
    Size size,
    double t,
    double alpha,
  ) {
    final center = Offset(
      sim.dolphinNormalizedPos.dx * size.width,
      sim.dolphinNormalizedPos.dy * size.height,
    );
    final bodyLen = (size.width * 0.44).clamp(150.0, 220.0);
    final scaleX = sim.dolphinFlipSign.abs() < 0.14
        ? (sim.dolphinFlipSign >= 0 ? 0.14 : -0.14)
        : sim.dolphinFlipSign;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(scaleX, 1.0);
    canvas.rotate(sim.dolphinPitchRad);

    // Soft bioluminescent ocean aura behind the hero dolphin.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(-bodyLen * 0.04, 0),
        width: bodyLen * 1.18,
        height: bodyLen * 0.48,
      ),
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(-bodyLen * 0.02, -4),
          bodyLen * 0.58,
          [
            const Color(0xFF6EF5FF).withValues(alpha: (0.17 + sim.dolphinSurge * 0.12) * alpha),
            const Color(0xFF28A4D6).withValues(alpha: 0.06 * alpha),
            const Color(0x0028A4D6),
          ],
          const [0.0, 0.52, 1.0],
        ),
    );

    // 10-station articulated dolphin spine from rostrum tip (i=0) to tail fluke base (i=9).
    // Local coords: nose faces +X, dorsal is -Y, belly is +Y.
    const stations = 10;
    const xFrac = [0.52, 0.42, 0.31, 0.18, 0.04, -0.10, -0.24, -0.36, -0.45, -0.52];
    const dorsalHalf = [0.012, 0.036, 0.095, 0.122, 0.126, 0.108, 0.076, 0.045, 0.024, 0.013];
    const ventralHalf = [0.010, 0.028, 0.068, 0.096, 0.104, 0.088, 0.058, 0.034, 0.020, 0.012];

    final spine = List<Offset>.generate(stations, (i) {
      final s = i / (stations - 1);
      final flexAmp = bodyLen * 0.078 * math.pow(s, 1.72);
      final dy = math.sin(sim.dolphinTailPhase - s * 3.15) * flexAmp;
      return Offset(xFrac[i] * bodyLen, dy);
    });

    // Far pectoral flipper (behind body for depth).
    final pBase = spine[3];
    final farFlipper = Path()
      ..moveTo(pBase.dx + bodyLen * 0.01, pBase.dy + bodyLen * 0.045)
      ..quadraticBezierTo(
        pBase.dx - bodyLen * 0.05,
        pBase.dy + bodyLen * 0.145,
        pBase.dx - bodyLen * 0.125,
        pBase.dy + bodyLen * 0.155,
      )
      ..quadraticBezierTo(
        pBase.dx - bodyLen * 0.08,
        pBase.dy + bodyLen * 0.095,
        pBase.dx - bodyLen * 0.04,
        pBase.dy + bodyLen * 0.055,
      )
      ..close();
    canvas.drawPath(
      farFlipper,
      Paint()..color = const Color(0xFF144A75).withValues(alpha: 0.90 * alpha),
    );

    // Sweeping horizontal cetacean tail flukes driven by tail station angle.
    final tailTip = spine[9];
    final tailPrev = spine[7];
    final tailAngle = math.atan2(tailTip.dy - tailPrev.dy, tailTip.dx - tailPrev.dx);
    final flukeBeat = math.cos(sim.dolphinTailPhase - 3.15);
    canvas.save();
    canvas.translate(tailTip.dx, tailTip.dy);
    canvas.rotate(tailAngle - math.pi);
    final flukeSpan = bodyLen * (0.145 + flukeBeat.abs() * 0.025);
    final flukePath = Path()
      ..moveTo(bodyLen * 0.015, 0)
      ..quadraticBezierTo(
        -bodyLen * 0.045,
        -flukeSpan * 0.58,
        -bodyLen * 0.115,
        -flukeSpan,
      )
      ..quadraticBezierTo(
        -bodyLen * 0.085,
        -flukeSpan * 0.25,
        -bodyLen * 0.055,
        0,
      )
      ..quadraticBezierTo(
        -bodyLen * 0.085,
        flukeSpan * 0.25,
        -bodyLen * 0.115,
        flukeSpan,
      )
      ..quadraticBezierTo(
        -bodyLen * 0.045,
        flukeSpan * 0.58,
        bodyLen * 0.015,
        0,
      )
      ..close();
    canvas.drawPath(
      flukePath,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, -flukeSpan),
          Offset(-bodyLen * 0.10, flukeSpan),
          [
            const Color(0xFF47ACE2).withValues(alpha: 0.96 * alpha),
            const Color(0xFF1D6294).withValues(alpha: 0.96 * alpha),
            const Color(0xFF6CDCF7).withValues(alpha: 0.90 * alpha),
          ],
          const [0.0, 0.55, 1.0],
        ),
    );
    canvas.restore();

    // Sculpted curved dorsal fin mounted cleanly on spine[4..5].
    final dFront = spine[4];
    final dBack = spine[5];
    final dorsalPath = Path()
      ..moveTo(dFront.dx + bodyLen * 0.045, dFront.dy - bodyLen * 0.105)
      ..cubicTo(
        dFront.dx - bodyLen * 0.015,
        dFront.dy - bodyLen * 0.245,
        dBack.dx - bodyLen * 0.075,
        dBack.dy - bodyLen * 0.255,
        dBack.dx - bodyLen * 0.095,
        dBack.dy - bodyLen * 0.225,
      )
      ..quadraticBezierTo(
        dBack.dx - bodyLen * 0.035,
        dBack.dy - bodyLen * 0.145,
        dBack.dx - bodyLen * 0.03,
        dBack.dy - bodyLen * 0.082,
      )
      ..close();
    canvas.drawPath(
      dorsalPath,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(dFront.dx, dFront.dy - bodyLen * 0.25),
          Offset(dBack.dx, dBack.dy - bodyLen * 0.06),
          [
            const Color(0xFF67CEF7).withValues(alpha: 0.96 * alpha),
            const Color(0xFF1C5F90).withValues(alpha: 0.96 * alpha),
          ],
        ),
    );

    // Build smooth upper (dorsal) & lower (ventral) contour points along the spine.
    final upper = <Offset>[];
    final lower = <Offset>[];
    for (var i = 0; i < stations; i++) {
      upper.add(Offset(spine[i].dx, spine[i].dy - dorsalHalf[i] * bodyLen));
      lower.add(Offset(spine[i].dx, spine[i].dy + ventralHalf[i] * bodyLen));
    }

    final bodyPath = Path()..moveTo(spine[0].dx + bodyLen * 0.035, spine[0].dy + 1);
    // Smooth bottlenose rostrum & arched melon forehead -> back -> tail.
    for (var i = 0; i < stations - 1; i++) {
      final p0 = upper[i];
      final p1 = upper[i + 1];
      final mid = Offset((p0.dx + p1.dx) * 0.5, (p0.dy + p1.dy) * 0.5);
      bodyPath.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
    }
    bodyPath.lineTo(upper.last.dx, upper.last.dy);
    bodyPath.lineTo(lower.last.dx, lower.last.dy);
    for (var i = stations - 1; i > 0; i--) {
      final p0 = lower[i];
      final p1 = lower[i - 1];
      final mid = Offset((p0.dx + p1.dx) * 0.5, (p0.dy + p1.dy) * 0.5);
      bodyPath.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
    }
    bodyPath.quadraticBezierTo(
      lower.first.dx,
      lower.first.dy,
      spine[0].dx + bodyLen * 0.035,
      spine[0].dy + 1,
    );
    bodyPath.close();

    // Main luminous ocean-silver dorsal body gradient.
    canvas.drawPath(
      bodyPath,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, -bodyLen * 0.16),
          Offset(0, bodyLen * 0.14),
          [
            const Color(0xFF7BE0FF).withValues(alpha: 0.98 * alpha),
            const Color(0xFF399AD1).withValues(alpha: 0.98 * alpha),
            const Color(0xFF1D6294).withValues(alpha: 0.98 * alpha),
            const Color(0xFFC2F3FF).withValues(alpha: 0.96 * alpha),
          ],
          const [0.0, 0.34, 0.64, 1.0],
        ),
    );

    // Pearlescent counter-shaded moonlight belly band (clipped cleanly to body).
    canvas.save();
    canvas.clipPath(bodyPath);
    final bellyPath = Path()
      ..moveTo(spine[0].dx + bodyLen * 0.04, spine[0].dy + 2);
    for (var i = 1; i < stations - 1; i++) {
      final s = i / (stations - 1);
      final seamY = spine[i].dy + bodyLen * (0.015 + 0.018 * math.sin(s * math.pi));
      bellyPath.lineTo(spine[i].dx, seamY);
    }
    bellyPath.lineTo(lower.last.dx, lower.last.dy + 6);
    for (var i = stations - 1; i >= 0; i--) {
      bellyPath.lineTo(lower[i].dx, lower[i].dy + 4);
    }
    bellyPath.close();
    canvas.drawPath(
      bellyPath,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, bodyLen * 0.12),
          [
            const Color(0xFFC8F6FF).withValues(alpha: 0.88 * alpha),
            const Color(0xFFF0FCFF).withValues(alpha: 0.96 * alpha),
          ],
        ),
    );

    // Living caustic sun-dapple highlight rippling across the dolphin's dorsal spine!
    final shimmerShift = math.sin(t * 1.9) * bodyLen * 0.08;
    final dorsalHighlight = Path()
      ..moveTo(upper[2].dx + shimmerShift * 0.4, upper[2].dy + 3)
      ..quadraticBezierTo(
        upper[4].dx + shimmerShift,
        upper[4].dy + 6,
        upper[6].dx + shimmerShift * 0.5,
        upper[6].dy + 4,
      );
    canvas.drawPath(
      dorsalHighlight,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFD8FFFF).withValues(alpha: 0.48 * alpha),
    );
    canvas.restore();

    // Near pectoral flipper (curved gracefully in front of belly).
    final nearFlipper = Path()
      ..moveTo(pBase.dx + bodyLen * 0.045, pBase.dy + bodyLen * 0.035)
      ..cubicTo(
        pBase.dx - bodyLen * 0.02,
        pBase.dy + bodyLen * 0.165,
        pBase.dx - bodyLen * 0.135,
        pBase.dy + bodyLen * 0.215,
        pBase.dx - bodyLen * 0.165,
        pBase.dy + bodyLen * 0.195,
      )
      ..quadraticBezierTo(
        pBase.dx - bodyLen * 0.085,
        pBase.dy + bodyLen * 0.115,
        pBase.dx - bodyLen * 0.03,
        pBase.dy + bodyLen * 0.055,
      )
      ..close();
    canvas.drawPath(
      nearFlipper,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(pBase.dx, pBase.dy + bodyLen * 0.04),
          Offset(pBase.dx - bodyLen * 0.15, pBase.dy + bodyLen * 0.20),
          [
            const Color(0xFF4BB6E8).withValues(alpha: 0.96 * alpha),
            const Color(0xFF1A5A89).withValues(alpha: 0.96 * alpha),
          ],
        ),
    );

    // Friendly curved bottlenose smile & expressive luminous eye.
    final mouthPath = Path()
      ..moveTo(spine[0].dx + bodyLen * 0.025, spine[0].dy + 2.5)
      ..quadraticBezierTo(
        spine[1].dx + bodyLen * 0.01,
        spine[1].dy + bodyLen * 0.025,
        spine[2].dx + bodyLen * 0.02,
        spine[2].dy + bodyLen * 0.012,
      );
    canvas.drawPath(
      mouthPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF0E3859).withValues(alpha: 0.72 * alpha),
    );

    final eyePos = Offset(spine[2].dx + bodyLen * 0.015, spine[2].dy - bodyLen * 0.012);
    canvas.drawCircle(
      eyePos,
      bodyLen * 0.017,
      Paint()..color = const Color(0xFF061B2E).withValues(alpha: 0.95 * alpha),
    );
    canvas.drawCircle(
      eyePos + Offset(bodyLen * 0.005, -bodyLen * 0.005),
      bodyLen * 0.006,
      Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: 0.92 * alpha),
    );

    canvas.restore();
  }

  void _paintTropicalFish(
    Canvas canvas,
    Size size,
    _ReefFish fish,
    double t,
    double revealAlpha,
  ) {
    final bob = math.sin(t * fish.bobFreq + fish.phase * 0.2) * fish.bobAmp;
    final px = fish.x * size.width;
    final py = (fish.y + bob) * size.height;
    final len = 24.0 * fish.sizeScale;
    final h = len * 0.56;
    final tailWag = math.sin(fish.phase) * len * 0.18;
    final depthAlpha = (0.48 + fish.depth * 0.50) * revealAlpha;

    canvas.save();
    canvas.translate(px, py);
    canvas.scale(fish.dir.toDouble(), 1.0);
    final pitch = (fish.vyBoost * 1.4 + math.cos(t * fish.bobFreq + fish.phase * 0.2) * 0.09)
        .clamp(-0.35, 0.35);
    canvas.rotate(pitch);

    final (primary, secondary, stripe, tailCol) = switch (fish.species) {
      _ReefFishSpecies.clownfish => (
          const Color(0xFFFF7235),
          const Color(0xFFFF9E44),
          const Color(0xFFF6FBFF),
          const Color(0xFFFF5E28),
        ),
      _ReefFishSpecies.blueTang => (
          const Color(0xFF2882FF),
          const Color(0xFF144EC8),
          const Color(0xFF0A1D4D),
          const Color(0xFFFFE14D),
        ),
      _ReefFishSpecies.butterflyfish => (
          const Color(0xFFFFDF4A),
          const Color(0xFFFFAF36),
          const Color(0xFF15294A),
          const Color(0xFFFFF4A8),
        ),
      _ReefFishSpecies.coralAnthias => (
          const Color(0xFFFF5E9A),
          const Color(0xFFFFB266),
          const Color(0xFFFFD8EC),
          const Color(0xFFFF7AA8),
        ),
      _ReefFishSpecies.aquaChromis => (
          const Color(0xFF3EF2E4),
          const Color(0xFF1BA8D4),
          const Color(0xFFC8FFFF),
          const Color(0xFF74FAFF),
        ),
    };

    // Forked / fan caudal tail wagging smoothly.
    final tailPath = Path()
      ..moveTo(-len * 0.36, 0)
      ..quadraticBezierTo(
        -len * 0.62,
        -h * 0.52 + tailWag * 0.6,
        -len * 0.74,
        -h * 0.62 + tailWag,
      )
      ..quadraticBezierTo(
        -len * 0.58,
        tailWag * 0.4,
        -len * 0.74,
        h * 0.62 + tailWag,
      )
      ..quadraticBezierTo(
        -len * 0.62,
        h * 0.52 + tailWag * 0.6,
        -len * 0.36,
        0,
      )
      ..close();
    canvas.drawPath(
      tailPath,
      Paint()..color = tailCol.withValues(alpha: 0.90 * depthAlpha),
    );

    // Graceful dorsal & ventral fins.
    final dorsalFin = Path()
      ..moveTo(len * 0.14, -h * 0.42)
      ..quadraticBezierTo(-len * 0.08, -h * 0.92, -len * 0.30, -h * 0.30)
      ..close();
    canvas.drawPath(
      dorsalFin,
      Paint()..color = secondary.withValues(alpha: 0.80 * depthAlpha),
    );

    // Sleek oval-teardrop tropical body.
    final bodyPath = Path()
      ..moveTo(len * 0.50, 0)
      ..quadraticBezierTo(len * 0.16, -h * 0.72, -len * 0.42, 0)
      ..quadraticBezierTo(len * 0.16, h * 0.72, len * 0.50, 0)
      ..close();
    canvas.drawPath(
      bodyPath,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(len * 0.4, -h * 0.5),
          Offset(-len * 0.3, h * 0.5),
          [
            primary.withValues(alpha: depthAlpha),
            secondary.withValues(alpha: depthAlpha),
          ],
        ),
    );

    // Species signature vibrant markings (clipped to body).
    canvas.save();
    canvas.clipPath(bodyPath);
    if (fish.species == _ReefFishSpecies.clownfish) {
      final barPaint = Paint()..color = stripe.withValues(alpha: 0.94 * depthAlpha);
      canvas.drawRect(Rect.fromLTWH(len * 0.10, -h, len * 0.13, h * 2), barPaint);
      canvas.drawRect(Rect.fromLTWH(-len * 0.16, -h, len * 0.12, h * 2), barPaint);
    } else if (fish.species == _ReefFishSpecies.blueTang ||
        fish.species == _ReefFishSpecies.butterflyfish) {
      canvas.drawPath(
        Path()
          ..moveTo(len * 0.25, -h * 0.8)
          ..quadraticBezierTo(len * 0.05, -h * 0.15, -len * 0.24, -h * 0.25)
          ..lineTo(-len * 0.24, -h * 0.8)
          ..close(),
        Paint()..color = stripe.withValues(alpha: 0.78 * depthAlpha),
      );
    } else {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(len * 0.04, -h * 0.22),
          width: len * 0.55,
          height: h * 0.26,
        ),
        Paint()..color = stripe.withValues(alpha: 0.42 * depthAlpha),
      );
    }
    canvas.restore();

    // Eye & specular glint.
    final eye = Offset(len * 0.28, -h * 0.08);
    canvas.drawCircle(
      eye,
      len * 0.065,
      Paint()..color = const Color(0xFF041320).withValues(alpha: depthAlpha),
    );
    canvas.drawCircle(
      eye + Offset(len * 0.02, -len * 0.02),
      len * 0.024,
      Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: 0.9 * depthAlpha),
    );

    canvas.restore();
  }

  void _paintBubbles(
    Canvas canvas,
    Size size,
    List<_ReefBubble> list,
    double alphaScale,
  ) {
    if (alphaScale <= 0.01) return;
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;
    for (final b in list) {
      final a = (b.alpha * alphaScale).clamp(0.0, 1.0);
      if (a <= 0.01) continue;
      final c = Offset(b.x * size.width, b.y * size.height);
      fillPaint.color = const Color(0xFF9DF7FF).withValues(alpha: a * 0.22);
      rimPaint.color = const Color(0xFFD6FFFF).withValues(alpha: a * 0.65);
      canvas.drawCircle(c, b.radius, fillPaint);
      canvas.drawCircle(c, b.radius, rimPaint);
      canvas.drawCircle(
        c + Offset(-b.radius * 0.3, -b.radius * 0.3),
        b.radius * 0.25,
        Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: a * 0.75),
      );
    }
  }

  void _paintRipples(Canvas canvas, Size size) {
    for (final r in sim.ripples) {
      final p = (r.age / 1.15).clamp(0.0, 1.0);
      final ease = Curves.easeOutCubic.transform(p);
      final maxR = r.strong ? 125.0 : 82.0;
      final radius = 12.0 + ease * maxR;
      final a = (1.0 - p) * (r.strong ? 0.55 : 0.36);
      canvas.drawCircle(
        Offset(r.x * size.width, r.y * size.height),
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r.strong ? 2.2 : 1.4
          ..color = const Color(0xFF8CF8FF).withValues(alpha: a),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DolphinReefPainter oldDelegate) =>
      oldDelegate.backdrop != backdrop ||
      oldDelegate.reefFloor != reefFloor ||
      oldDelegate.showDolphin != showDolphin ||
      oldDelegate.animate != animate;
}

/// Pre-bakes a rich, colorful anime coral reef garden once into an offscreen
/// GPU texture so runtime rendering costs a single drawImageRect call.
void _paintStaticCoralReefFloor(Canvas canvas, Size size) {
  final w = size.width;
  final h = size.height;

  // Back sandy-indigo reef ridge.
  final backRidge = Path()
    ..moveTo(0, h)
    ..lineTo(0, h * 0.56)
    ..quadraticBezierTo(w * 0.22, h * 0.36, w * 0.48, h * 0.58)
    ..quadraticBezierTo(w * 0.76, h * 0.34, w, h * 0.50)
    ..lineTo(w, h)
    ..close();
  canvas.drawPath(
    backRidge,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, h * 0.32),
        Offset(0, h),
        const [Color(0xFF0A2A4A), Color(0xFF030F1F)],
      ),
  );

  // Branching colorful corals along left & right shelves.
  void drawCoralCluster(
    double cx,
    double cy,
    double scale,
    Color baseColor,
    Color tipColor,
    int branches,
  ) {
    for (var i = 0; i < branches; i++) {
      final frac = branches == 1 ? 0.0 : (i / (branches - 1)) * 2 - 1;
      final angle = -math.pi * 0.5 + frac * 0.72;
      final len = (36.0 + (i % 2) * 14.0) * scale;
      final tip = Offset(cx + math.cos(angle) * len, cy + math.sin(angle) * len);
      final ctrl = Offset(
        cx + math.cos(angle - frac * 0.25) * len * 0.55,
        cy + math.sin(angle - frac * 0.25) * len * 0.55,
      );
      final p = Path()
        ..moveTo(cx, cy)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, tip.dx, tip.dy);
      canvas.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (9.5 - (i % 2) * 2.0) * scale
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.linear(
            Offset(cx, cy),
            tip,
            [baseColor, tipColor],
          ),
      );
      // Small fork off-shoot.
      final forkTip = Offset(
        ctrl.dx + math.cos(angle + (i.isEven ? 0.5 : -0.5)) * len * 0.44,
        ctrl.dy + math.sin(angle + (i.isEven ? 0.5 : -0.5)) * len * 0.44,
      );
      canvas.drawLine(
        ctrl,
        forkTip,
        Paint()
          ..strokeWidth = 5.5 * scale
          ..strokeCap = StrokeCap.round
          ..color = tipColor.withValues(alpha: 0.92),
      );
    }
  }

  // Left vibrant coral garden (coral pink, warm amber, lavender).
  drawCoralCluster(w * 0.11, h * 0.70, 1.15, const Color(0xFF9C295B), const Color(0xFFFF7AA4), 6);
  drawCoralCluster(w * 0.24, h * 0.77, 0.92, const Color(0xFFB3541E), const Color(0xFFFFB85C), 5);
  drawCoralCluster(w * 0.04, h * 0.82, 0.85, const Color(0xFF56329B), const Color(0xFFB888FF), 5);

  // Right vibrant coral garden (turquoise sea fan, coral magenta, golden coral).
  drawCoralCluster(w * 0.88, h * 0.68, 1.20, const Color(0xFF0E767E), const Color(0xFF47F0E2), 6);
  drawCoralCluster(w * 0.74, h * 0.78, 0.90, const Color(0xFFA62865), const Color(0xFFFF6D9E), 5);
  drawCoralCluster(w * 0.96, h * 0.82, 0.88, const Color(0xFFA86214), const Color(0xFFFFD166), 5);

  // Foreground dark reef rocks grounding the bottom UI cleanly.
  final frontRocks = Path()
    ..moveTo(0, h)
    ..lineTo(0, h * 0.76)
    ..quadraticBezierTo(w * 0.18, h * 0.68, w * 0.38, h * 0.82)
    ..quadraticBezierTo(w * 0.56, h * 0.92, w * 0.72, h * 0.80)
    ..quadraticBezierTo(w * 0.88, h * 0.68, w, h * 0.75)
    ..lineTo(w, h)
    ..close();
  canvas.drawPath(
    frontRocks,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, h * 0.68),
        Offset(0, h),
        const [Color(0xFF071E38), Color(0xFF020B17)],
      ),
  );

  // Subtle luminous reef dust specks.
  final rng = math.Random(101);
  final dotPaint = Paint();
  for (var i = 0; i < 24; i++) {
    final dx = rng.nextDouble() * w;
    final dy = h * (0.45 + rng.nextDouble() * 0.45);
    dotPaint.color = (i.isEven ? const Color(0xFF7AF6FF) : const Color(0xFFFFA8C8))
        .withValues(alpha: 0.25 + rng.nextDouble() * 0.30);
    canvas.drawCircle(Offset(dx, dy), 1.4 + rng.nextDouble() * 2.0, dotPaint);
  }
}
