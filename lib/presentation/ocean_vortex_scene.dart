import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'ocean_waves.dart';

class OceanVortexScene extends StatefulWidget {
  const OceanVortexScene({
    super.key,
    required this.animated,
    required this.playing,
    required this.allowAnimation,
    required this.isEightD,
    required this.isLiveSpace,
    required this.orbitSpeedSeconds,
    required this.dominantColor,
  });

  final bool animated;
  final bool playing;
  final bool allowAnimation;
  final bool isEightD;
  final bool isLiveSpace;
  final int orbitSpeedSeconds;
  final Color dominantColor;

  @override
  State<OceanVortexScene> createState() => _OceanVortexSceneState();
}

class _OceanVortexSceneState extends State<OceanVortexScene>
    with WidgetsBindingObserver, RouteAware {
  final ValueNotifier<int> _frameTick = ValueNotifier<int>(0);
  final Stopwatch _clock = Stopwatch();
  Timer? _timer;
  PageRoute<dynamic>? _route;
  bool _routeIsTop = true;
  bool _appResumed = true;

  bool get _shouldAnimate =>
      widget.animated &&
      widget.allowAnimation &&
      widget.playing &&
      _appResumed &&
      _routeIsTop &&
      TickerMode.valuesOf(context).enabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant OceanVortexScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTimer();
  }

  void _syncTimer() {
    if (_shouldAnimate) {
      if (_timer != null) return;
      _clock.start();
      _timer = Timer.periodic(const Duration(milliseconds: 62), (_) {
        _frameTick.value++;
      });
      return;
    }
    _timer?.cancel();
    _timer = null;
    _clock.stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    _syncTimer();
  }

  @override
  void didPush() => _setRouteTop(true);

  @override
  void didPushNext() => _setRouteTop(false);

  @override
  void didPopNext() => _setRouteTop(true);

  @override
  void didPop() => _setRouteTop(false);

  void _setRouteTop(bool isTop) {
    if (_routeIsTop == isTop) return;
    _routeIsTop = isTop;
    _syncTimer();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final backgroundPaint = Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.transparent,
                Colors.transparent,
                Colors.transparent,
              ],
              stops: [0.0, 0.34, 0.68, 1.0],
            ).createShader(Offset.zero & size);
          return RepaintBoundary(
            child: CustomPaint(
              painter: _OceanPainter(
                clock: _clock,
                frameTick: _frameTick,
                size: size,
                backgroundPaint: backgroundPaint,
              ),
              child: const SizedBox.expand(),
            ),
          );
        },
      );

  @override
  void dispose() {
    _timer?.cancel();
    _clock.stop();
    _frameTick.dispose();
    WidgetsBinding.instance.removeObserver(this);
    oceanWaveRouteObserver.unsubscribe(this);
    super.dispose();
  }
}

class _PlanktonSpec {
  const _PlanktonSpec(this.x, this.y, this.phase, this.radius);

  final double x;
  final double y;
  final double phase;
  final double radius;
}

const List<_PlanktonSpec> _planktonSpecs = [
  _PlanktonSpec(0.08, 0.12, 0.0, 1.0),
  _PlanktonSpec(0.21, 0.19, 0.7, 1.2),
  _PlanktonSpec(0.35, 0.09, 1.4, 0.9),
  _PlanktonSpec(0.49, 0.17, 2.1, 1.1),
  _PlanktonSpec(0.62, 0.11, 2.8, 1.3),
  _PlanktonSpec(0.79, 0.20, 3.5, 0.9),
  _PlanktonSpec(0.92, 0.10, 4.2, 1.1),
  _PlanktonSpec(0.13, 0.32, 4.9, 1.2),
  _PlanktonSpec(0.29, 0.41, 5.6, 0.8),
  _PlanktonSpec(0.44, 0.34, 0.4, 1.0),
  _PlanktonSpec(0.57, 0.46, 1.1, 1.3),
  _PlanktonSpec(0.73, 0.38, 1.8, 0.9),
  _PlanktonSpec(0.87, 0.47, 2.5, 1.1),
  _PlanktonSpec(0.06, 0.57, 3.2, 0.9),
  _PlanktonSpec(0.19, 0.68, 3.9, 1.2),
  _PlanktonSpec(0.33, 0.58, 4.6, 1.0),
  _PlanktonSpec(0.51, 0.72, 5.3, 1.3),
  _PlanktonSpec(0.67, 0.61, 6.0, 0.8),
  _PlanktonSpec(0.82, 0.73, 0.2, 1.1),
  _PlanktonSpec(0.95, 0.64, 0.9, 0.9),
  _PlanktonSpec(0.11, 0.87, 1.6, 1.2),
  _PlanktonSpec(0.38, 0.91, 2.3, 0.9),
  _PlanktonSpec(0.64, 0.86, 3.0, 1.1),
  _PlanktonSpec(0.89, 0.92, 3.7, 1.0),
];

class _OceanPainter extends CustomPainter {
  _OceanPainter({
    required this.clock,
    required Listenable frameTick,
    required Size size,
    required Paint backgroundPaint,
  })  : _backgroundPaint = backgroundPaint,
        _wavePaths = _createWavePaths(size),
        _planktonPoints = _planktonSpecs
            .map((mote) => Offset(size.width * mote.x, size.height * mote.y))
            .toList(growable: false),
        super(repaint: frameTick);

  final Stopwatch clock;
  final Paint _backgroundPaint;
  final List<Path> _wavePaths;
  final List<Offset> _planktonPoints;
  static final Paint _wavePaint = Paint()
    ..color = const Color(0xFF43E0D3).withValues(alpha: 0.07)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5;
  static final Paint _planktonPaint = Paint()..isAntiAlias = true;
  static const List<Color> _planktonColors = [
    Color(0x2643E0D3),
    Color(0x3243E0D3),
    Color(0x3E43E0D3),
    Color(0x4A43E0D3),
    Color(0x5643E0D3),
    Color(0x6243E0D3),
    Color(0x7343E0D3),
  ];

  static List<Path> _createWavePaths(Size size) {
    final paths = <Path>[];
    for (var wave = 0; wave < 3; wave++) {
      final centerY = size.height * (0.35 + wave * 0.20);
      final amplitude = 5.0 + wave * 2.0;
      final phase = wave * 1.7;
      final path = Path()..moveTo(0, centerY + math.sin(phase) * amplitude);
      for (var step = 1; step <= 32; step++) {
        final x = size.width * step / 32;
        final angle = step / 32 * math.pi * 2 + phase;
        path.lineTo(x, centerY + math.sin(angle) * amplitude);
      }
      paths.add(path);
    }
    return paths;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPaint(_backgroundPaint);
    for (final path in _wavePaths) {
      canvas.drawPath(path, _wavePaint);
    }
    final timeSeconds = clock.elapsedMicroseconds / 1000000.0;
    for (var index = 0; index < _planktonSpecs.length; index++) {
      final mote = _planktonSpecs[index];
      final pulse = (math.sin(timeSeconds * 0.7 + mote.phase) + 1) * 0.5;
      final colorIndex = (pulse * (_planktonColors.length - 1))
          .round()
          .clamp(0, _planktonColors.length - 1);
      _planktonPaint.color = _planktonColors[colorIndex];
      canvas.drawCircle(_planktonPoints[index], mote.radius, _planktonPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _OceanPainter oldDelegate) =>
      oldDelegate.clock != clock ||
      oldDelegate._backgroundPaint.shader != _backgroundPaint.shader;
}
