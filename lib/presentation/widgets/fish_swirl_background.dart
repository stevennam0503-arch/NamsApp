import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerPhase;
import 'package:flutter/services.dart' show HapticFeedback, rootBundle;
import 'package:video_player/video_player.dart';

import '../ocean_waves.dart'
    show
        enqueueVideoDisposal,
        oceanWaveRouteObserver,
        waitForVideoDisposalBarrier;

const List<Color> _oceanBackdropColors = [
  Color(0xFF061E36),
  Color(0xFF051529),
  Color(0xFF030C18),
];

class FishSwirlTouchController {
  void Function(Offset localPosition)? _onTap;

  void triggerTap(Offset localPosition) => _onTap?.call(localPosition);

  void _attach(void Function(Offset localPosition) listener) {
    _onTap = listener;
  }

  void _detach(void Function(Offset localPosition) listener) {
    if (_onTap == listener) _onTap = null;
  }
}

class FishSwirlBackground extends StatefulWidget {
  const FishSwirlBackground({
    super.key,
    this.asset = 'assets/images/fish_swirl.png',
    this.videoAsset,
    this.swirlCenter = const Offset(0.506, 0.446),
    this.swirlRadius = const Offset(0.285, 0.345),
    this.secondsPerRevolution = 60,
    this.ringCount = 1,
    this.irisScale = 1.0,
    this.clockwise = true,
    this.verticalAlign = -0.55,
    this.bubbleCount = 8,
    this.animate = true,
    this.showSwirl = true,
    this.blinkEnabled = true,
    this.blinkMinSeconds = 20,
    this.blinkMaxSeconds = 35,
    this.blinkCloseMillis = 850,
    this.blinkHoldMillis = 200,
    this.blinkOpenMillis = 1100,
    this.framesPerSecond = 30,
    this.fishCount = 180,
    this.touchController,
  })  : assert(ringCount == 1 || ringCount == 3),
        assert((ringCount == 1 ? 120 : 360) % secondsPerRevolution == 0),
        assert(irisScale > 0 && irisScale <= 1),
        assert(blinkMinSeconds > 0 && blinkMaxSeconds >= blinkMinSeconds),
        assert(blinkCloseMillis > 0 &&
            blinkHoldMillis >= 0 &&
            blinkOpenMillis > 0),
        assert(framesPerSecond >= 10 && framesPerSecond <= 60),
        assert(fishCount >= 0);

  final String asset;

  /// Video nền động thay cho ảnh tĩnh [asset]. Ảnh tĩnh vẫn được dùng làm
  /// khung chờ (poster) cho tới khi video sẵn sàng, rồi crossfade mượt sang
  /// video. Hình học con mắt/đàn cá vẫn tính theo ảnh tĩnh nên không đổi.
  final String? videoAsset;
  final Offset swirlCenter;
  final Offset swirlRadius;
  final int secondsPerRevolution;
  final int ringCount;
  final double irisScale;
  final bool clockwise;
  final double verticalAlign;
  final int bubbleCount;
  final bool animate;
  final bool showSwirl;
  final bool blinkEnabled;
  final int blinkMinSeconds;
  final int blinkMaxSeconds;
  final int blinkCloseMillis;
  final int blinkHoldMillis;
  final int blinkOpenMillis;
  final int framesPerSecond;
  final int fishCount;
  final FishSwirlTouchController? touchController;

  @override
  State<FishSwirlBackground> createState() => _FishSwirlBackgroundState();
}

enum _InteractionPhase { idle, scatterDelay, interactiveBlink }

class _FishSwirlBackgroundState extends State<FishSwirlBackground>
    with WidgetsBindingObserver, RouteAware {
  final ValueNotifier<int> _frameTick = ValueNotifier<int>(0);
  final ValueNotifier<double> _blink = ValueNotifier<double>(1.0);
  final Stopwatch _clock = Stopwatch();
  final math.Random _blinkRandom = math.Random();
  Timer? _timer;
  ValueListenable<TickerModeData>? _tickerMode;
  PageRoute<dynamic>? _route;
  bool _routeIsTop = true;
  bool _appResumed = true;
  int _lastMicros = 0;

  _SwirlTextures? _textures;
  late _SchoolSimulation _sim;
  int _nextBlinkMs = 0;
  int? _blinkStartMs;
  Size _lastBoxSize = Size.zero;
  Size _lastSwirlSize = Size.zero;
  _InteractionPhase _phase = _InteractionPhase.idle;
  int _scatterStartMs = 0;
  bool _regroupedDuringBlink = false;
  int _loadGeneration = 0;

  VideoPlayerController? _video;
  Future<bool>? _videoInit;
  bool _videoReady = false;
  bool _videoFailed = false;

  bool get _shouldRetainVideo =>
      widget.showSwirl &&
      widget.videoAsset != null &&
      _appResumed &&
      _routeIsTop &&
      (_tickerMode?.value.enabled ?? true);

  bool get _shouldRun =>
      widget.animate &&
      _appResumed &&
      _routeIsTop &&
      (_tickerMode?.value.enabled ?? true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appResumed = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _sim = _SchoolSimulation(
      fishCount: widget.showSwirl ? widget.fishCount : 0,
      bubbleCount: widget.bubbleCount,
      secondsPerRevolution: widget.secondsPerRevolution,
    );
    widget.touchController?._attach(_handleTap);
    unawaited(_prepareTextures());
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
    _syncTimer(allowNotify: false);
  }

  @override
  void didUpdateWidget(covariant FishSwirlBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.touchController != widget.touchController) {
      oldWidget.touchController?._detach(_handleTap);
      widget.touchController?._attach(_handleTap);
    }
    if (oldWidget.showSwirl != widget.showSwirl ||
        oldWidget.fishCount != widget.fishCount ||
        oldWidget.bubbleCount != widget.bubbleCount ||
        oldWidget.secondsPerRevolution != widget.secondsPerRevolution) {
      _sim = _SchoolSimulation(
        fishCount: widget.showSwirl ? widget.fishCount : 0,
        bubbleCount: widget.bubbleCount,
        secondsPerRevolution: widget.secondsPerRevolution,
      );
      _phase = _InteractionPhase.idle;
      _blinkStartMs = null;
      _setBlink(1.0);
    }
    if (oldWidget.videoAsset != widget.videoAsset ||
        oldWidget.showSwirl != widget.showSwirl) {
      _releaseVideo(notify: false);
      _videoFailed = false;
    }
    if (oldWidget.asset != widget.asset ||
        (oldWidget.videoAsset == null) != (widget.videoAsset == null) ||
        oldWidget.showSwirl != widget.showSwirl) {
      _textures?.dispose();
      _textures = null;
      unawaited(_prepareTextures());
    }
    if (!widget.blinkEnabled || !widget.showSwirl) {
      _blinkStartMs = null;
      _phase = _InteractionPhase.idle;
      _nextBlinkMs = 0;
      _setBlink(1.0);
    }
    if (oldWidget.framesPerSecond != widget.framesPerSecond) {
      _timer?.cancel();
      _timer = null;
    }
    _syncTimer(allowNotify: false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    _syncTimer();
    if (mounted) setState(() {});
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
    if (mounted) setState(() {});
  }

  void _syncVideo({bool allowNotify = true}) {
    if (!_shouldRetainVideo) {
      _releaseVideo(notify: allowNotify);
      return;
    }
    final asset = widget.videoAsset;
    if (asset == null) {
      _releaseVideo(notify: allowNotify);
      return;
    }
    final controller = _video;
    if (controller == null) {
      // Chỉ khởi tạo bộ giải mã khi nền thật sự cần chạy (đã qua route
      // transition, nhạc đang phát) để không giật lúc mở màn hình.
      if (_shouldRun && !_videoFailed) _createVideo(asset);
      return;
    }
    if (!_videoReady) return;
    if (_shouldRun) {
      if (!controller.value.isPlaying) unawaited(controller.play());
    } else if (controller.value.isPlaying) {
      unawaited(controller.pause());
    }
  }

  void _createVideo(String asset) {
    final controller = VideoPlayerController.asset(
      asset,
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _video = controller;
    _videoReady = false;
    _videoInit = _initializeVideo(controller);
  }

  Future<bool> _initializeVideo(VideoPlayerController controller) async {
    try {
      await waitForVideoDisposalBarrier();
      if (!mounted || !_shouldRetainVideo || _video != controller) {
        return false;
      }
      await controller.initialize();
      if (!mounted || !_shouldRetainVideo || _video != controller) {
        return false;
      }
      await controller.setLooping(true);
      await controller.setVolume(0);
      if (!mounted || !_shouldRetainVideo || _video != controller) {
        return false;
      }
      if (_shouldRun) {
        await controller.play();
      } else {
        await controller.seekTo(Duration.zero);
        await controller.pause();
      }
      if (!mounted || !_shouldRetainVideo || _video != controller) {
        return false;
      }
      setState(() => _videoReady = true);
      return true;
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'fish swirl background',
          context: ErrorDescription('while initializing the swirl video'),
        ),
      );
      if (mounted && _video == controller) {
        _videoFailed = true;
        _releaseVideo(notify: true);
      }
      return false;
    }
  }

  void _releaseVideo({bool notify = true}) {
    final wasReady = _videoReady;
    final controller = _video;
    final init = _videoInit;
    _video = null;
    _videoInit = null;
    _videoReady = false;
    if (notify && wasReady && mounted) {
      if (WidgetsBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
      } else {
        setState(() {});
      }
    }
    if (controller == null) return;
    enqueueVideoDisposal(() async {
      if (init != null) await init;
      await controller.dispose();
    });
  }

  void _syncTimer({bool allowNotify = true}) {
    if (!mounted) return;
    _syncVideo(allowNotify: allowNotify);
    if (_shouldRun) {
      if (_timer != null) return;
      _clock.start();
      _lastMicros = _clock.elapsedMicroseconds;
      if (widget.blinkEnabled &&
          widget.showSwirl &&
          _nextBlinkMs == 0 &&
          _phase == _InteractionPhase.idle) {
        _nextBlinkMs =
            _clock.elapsedMilliseconds + 12000 + _blinkRandom.nextInt(8001);
      }
      _timer = Timer.periodic(
        Duration(microseconds: (1000000 / widget.framesPerSecond).round()),
        (_) {
          final nowMicros = _clock.elapsedMicroseconds;
          final dt = ((nowMicros - _lastMicros) / 1000000.0).clamp(0.001, 0.06);
          _lastMicros = nowMicros;
          _sim.step(
            dt,
            swirlSize: _lastSwirlSize,
            boxSize: _lastBoxSize,
            center: widget.swirlCenter,
            radius: widget.swirlRadius,
            irisScale: widget.irisScale,
            clockwise: widget.clockwise,
          );
          _updateBlinkAndInteraction(nowMicros ~/ 1000);
          _frameTick.value++;
        },
      );
    } else {
      _timer?.cancel();
      _timer = null;
      _clock.stop();
      if (_phase == _InteractionPhase.interactiveBlink ||
          _phase == _InteractionPhase.scatterDelay ||
          _sim.isScattering) {
        _phase = _InteractionPhase.idle;
        _sim.resetToCircle(
          swirlSize: _lastSwirlSize,
          center: widget.swirlCenter,
          radius: widget.swirlRadius,
          irisScale: widget.irisScale,
          clockwise: widget.clockwise,
        );
      }
      if (_blinkStartMs != null) {
        _blinkStartMs = null;
        _setBlink(1.0);
      }
    }
  }

  void _handleTap(Offset localPosition) {
    final textures = _textures;
    if (!widget.showSwirl ||
        !widget.animate ||
        textures == null ||
        textures.scene == null ||
        _lastBoxSize.isEmpty ||
        _phase != _InteractionPhase.idle) {
      return;
    }
    final w = _lastBoxSize.width;
    final h = w * textures.sceneHeight / textures.sceneWidth;
    final top = (_lastBoxSize.height - h) * (1 + widget.verticalAlign) / 2;
    final lx = localPosition.dx;
    final ly = localPosition.dy - top;
    final cx = widget.swirlCenter.dx * w;
    final cy = widget.swirlCenter.dy * h;
    // Khớp đúng vùng con ngươi tròn của đàn cá để chạm nhầm ngoài không kích hoạt.
    final irisR = widget.swirlRadius.dy * h * widget.irisScale * 1.18;
    final dx = (lx - cx) / math.max(irisR, 1.0);
    final dy = (ly - cy) / math.max(irisR, 1.0);
    if (dx * dx + dy * dy > 1.0) return;

    final swirlSize = _lastSwirlSize.isEmpty ? Size(w, h) : _lastSwirlSize;
    _sim.ensureFishInitialized(
      swirlSize,
      center: widget.swirlCenter,
      radius: widget.swirlRadius,
      irisScale: widget.irisScale,
      clockwise: widget.clockwise,
    );
    _sim.triggerScatter(lx, ly);
    unawaited(HapticFeedback.lightImpact());
    _phase = _InteractionPhase.scatterDelay;
    _scatterStartMs = _clock.elapsedMilliseconds;
    _blinkStartMs = null;
    _setBlink(1.0);
  }

  void _updateBlinkAndInteraction(int now) {
    if (!widget.showSwirl) {
      _blinkStartMs = null;
      _phase = _InteractionPhase.idle;
      _nextBlinkMs = 0;
      _setBlink(1.0);
      return;
    }
    if (_phase == _InteractionPhase.scatterDelay) {
      if (now - _scatterStartMs >= 680) {
        _phase = _InteractionPhase.interactiveBlink;
        _blinkStartMs = now;
        _regroupedDuringBlink = false;
      }
      return;
    }
    if (_phase == _InteractionPhase.interactiveBlink) {
      const closeMs = 380;
      const holdMs = 260;
      const openMs = 700;
      final elapsed = now - (_blinkStartMs ?? now);
      if (elapsed < closeMs) {
        _setBlink(1.0 - Curves.easeInOutCubic.transform(elapsed / closeMs));
      } else if (elapsed < closeMs + holdMs) {
        _setBlink(0.0);
        if (!_regroupedDuringBlink) {
          _regroupedDuringBlink = true;
          _sim.resetToCircle(
            swirlSize: _lastSwirlSize,
            center: widget.swirlCenter,
            radius: widget.swirlRadius,
            irisScale: widget.irisScale,
            clockwise: widget.clockwise,
          );
        }
      } else if (elapsed < closeMs + holdMs + openMs) {
        final t = (elapsed - closeMs - holdMs) / openMs;
        _setBlink(Curves.easeInOutSine.transform(t));
      } else {
        _setBlink(1.0);
        _blinkStartMs = null;
        _phase = _InteractionPhase.idle;
        final delaySeconds = widget.blinkMinSeconds +
            _blinkRandom.nextInt(
              widget.blinkMaxSeconds - widget.blinkMinSeconds + 1,
            );
        _nextBlinkMs = now + delaySeconds * 1000;
      }
      return;
    }

    if (!widget.blinkEnabled) {
      _blinkStartMs = null;
      _nextBlinkMs = 0;
      _setBlink(1.0);
      return;
    }
    if (_nextBlinkMs == 0) {
      _nextBlinkMs = now + 12000 + _blinkRandom.nextInt(8001);
      return;
    }
    final start = _blinkStartMs;
    if (start == null) {
      if (now >= _nextBlinkMs) _blinkStartMs = now;
      return;
    }
    final elapsed = now - start;
    final closeMs = widget.blinkCloseMillis;
    final holdEndMs = closeMs + widget.blinkHoldMillis;
    final totalMs = holdEndMs + widget.blinkOpenMillis;
    if (elapsed < closeMs) {
      _setBlink(1.0 - Curves.easeInOutSine.transform(elapsed / closeMs));
    } else if (elapsed < holdEndMs) {
      _setBlink(0.0);
    } else if (elapsed < totalMs) {
      _setBlink(
        Curves.easeInOutSine.transform(
          (elapsed - holdEndMs) / widget.blinkOpenMillis,
        ),
      );
    } else {
      _setBlink(1.0);
      _blinkStartMs = null;
      final delaySeconds = widget.blinkMinSeconds +
          _blinkRandom.nextInt(
            widget.blinkMaxSeconds - widget.blinkMinSeconds + 1,
          );
      _nextBlinkMs = now + delaySeconds * 1000;
    }
  }

  void _setBlink(double value) {
    if (_blink.value != value) _blink.value = value;
  }

  Future<void> _prepareTextures() async {
    final gen = ++_loadGeneration;
    try {
      final textures = await _SwirlTextures.load(
        asset: widget.asset,
        loadScene: widget.showSwirl,
        bakeVideoOverlay: widget.videoAsset != null,
      );
      if (!mounted || gen != _loadGeneration) {
        textures.dispose();
        return;
      }
      setState(() => _textures = textures);
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'fish swirl background',
          context: ErrorDescription('while preparing the fish swirl textures'),
        ),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    oceanWaveRouteObserver.unsubscribe(this);
    _tickerMode?.removeListener(_syncTimer);
    widget.touchController?._detach(_handleTap);
    _timer?.cancel();
    _clock.stop();
    _releaseVideo(notify: false);
    _frameTick.dispose();
    _blink.dispose();
    _textures?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textures = _textures;
    final hibernating = !_routeIsTop || !_appResumed;
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, box) {
          _lastBoxSize = box.biggest;
          return Stack(
            fit: StackFit.expand,
            children: [
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: _oceanBackdropColors,
                  ),
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 420),
                reverseDuration: const Duration(milliseconds: 160),
                switchInCurve: Curves.easeOutCubic,
                child: hibernating
                    ? const SizedBox.expand(key: ValueKey('swirl-hibernated'))
                    : Stack(
                        key: const ValueKey('swirl-active'),
                        fit: StackFit.expand,
                        children: [
                          if (widget.showSwirl)
                            Align(
                              alignment: Alignment(0, widget.verticalAlign),
                              child: _buildSwirl(
                                textures,
                                box.maxWidth,
                                box.maxHeight,
                              ),
                            ),
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: [0.0, 0.48, 0.74, 1.0],
                                colors: [
                                  Color(0x00030B16),
                                  Color(0x00030B16),
                                  Color(0x88030B16),
                                  Color(0xCC030B16),
                                ],
                              ),
                            ),
                          ),
                          if (textures != null && widget.bubbleCount > 0)
                            RepaintBoundary(
                              child: CustomPaint(
                                painter: _BubbleAtlasPainter(
                                  atlas: textures.atlas,
                                  simulation: _sim,
                                  repaint: _frameTick,
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSwirl(_SwirlTextures? textures, double w, double boxHeight) {
    final ready = textures != null && textures.scene != null;
    return AnimatedOpacity(
      opacity: ready ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOut,
      child: ready
          ? _buildSwirlLayers(textures, w, boxHeight)
          : const SizedBox.shrink(),
    );
  }

  Widget _buildSwirlLayers(
    _SwirlTextures textures,
    double w,
    double boxHeight,
  ) {
    final h = w * textures.sceneHeight / textures.sceneWidth;
    final top = (boxHeight - h) * (1 + widget.verticalAlign) / 2;
    _lastSwirlSize = Size(w, h);
    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        children: [
          _buildSceneLayer(textures, w, h),
          RepaintBoundary(
            child: CustomPaint(
              key: const ValueKey('fish-swirl-scatter'),
              size: Size(w, h),
              painter: _SchoolAtlasPainter(
                atlas: textures.atlas,
                simulation: _sim,
                center: widget.swirlCenter,
                radius: widget.swirlRadius,
                irisScale: widget.irisScale,
                clockwise: widget.clockwise,
                repaint: _frameTick,
              ),
            ),
          ),
          RepaintBoundary(
            child: CustomPaint(
              key: const ValueKey('fish-swirl-blink'),
              size: Size(w, h),
              painter: _BlinkPainter(
                size: Size(w, h),
                center: Offset(
                  widget.swirlCenter.dx * w,
                  widget.swirlCenter.dy * h,
                ),
                radiusY: widget.swirlRadius.dy * h,
                backdropTop: top,
                backdropHeight: boxHeight,
                openness: _blink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

extension on _FishSwirlBackgroundState {
  /// Lớp nền của con mắt: ảnh tĩnh làm poster, crossfade sang video khi sẵn
  /// sàng. Video được phủ đúng lớp nước/tia nắng/dòng xoáy và mặt nạ mờ viền
  /// giống hệt ảnh tĩnh đã nướng, nên đàn cá, chớp mắt và chạm-tán-cá giữ
  /// nguyên.
  Widget _buildSceneLayer(_SwirlTextures textures, double w, double h) {
    final controller = _video;
    final overlay = textures.overlay;
    final showVideo = _videoReady &&
        controller != null &&
        overlay != null &&
        controller.value.isInitialized;
    final Widget child;
    if (showVideo) {
      child = SizedBox(
        key: ValueKey(controller),
        width: w,
        height: h,
        child: Stack(
          fit: StackFit.expand,
          children: [
            VideoPlayer(controller),
            RawImage(
              image: overlay,
              width: w,
              height: h,
              fit: BoxFit.fill,
              filterQuality: FilterQuality.low,
            ),
          ],
        ),
      );
    } else {
      child = SizedBox(
        key: const ValueKey('fish-swirl-still'),
        width: w,
        height: h,
        child: RawImage(
          image: textures.scene,
          width: w,
          height: h,
          fit: BoxFit.fill,
          filterQuality: FilterQuality.low,
        ),
      );
    }
    return RepaintBoundary(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 600),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        child: child,
      ),
    );
  }
}

/// Nướng 1 lần duy nhất:
/// - `scene`: ảnh nền tối đa 1280px ngang (đồng bộ frame 0 của video đại dương trong),
///   chỉ làm mờ viền ngoài hình elip để tan mượt vào nền app.
/// - `overlay`: lớp phủ viền mờ elip ngoài cho video nền.
/// - `atlas`: sprite sheet 2048x256 gồm 8 frame cá thu anime màu xanh thép
///   khớp phong cách tranh vẽ của video (256x128) + bong bóng (128x128) + hạt sáng (128x128).
class _SwirlTextures {
  _SwirlTextures({
    required this.scene,
    required this.atlas,
    required this.sceneWidth,
    required this.sceneHeight,
    this.overlay,
  });

  final ui.Image? scene;
  final ui.Image atlas;
  final int sceneWidth;
  final int sceneHeight;

  /// Lớp phủ viền mờ elip ngoài cho video nền, đúng kích thước [scene].
  final ui.Image? overlay;

  void dispose() {
    scene?.dispose();
    overlay?.dispose();
    atlas.dispose();
  }

  static const List<Color> _fadeColors = [
    Colors.white,
    Colors.white,
    Color(0x00FFFFFF),
  ];

  static Future<_SwirlTextures> load({
    required String asset,
    required bool loadScene,
    bool bakeVideoOverlay = false,
  }) async {
    final atlas = loadScene ? await _bakeAtlas() : await _bakeBubbleAtlas();
    if (!loadScene) {
      return _SwirlTextures(
        scene: null,
        atlas: atlas,
        sceneWidth: 1,
        sceneHeight: 1,
      );
    }

    try {
      final data = await rootBundle.load(asset);
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      try {
        final frame = await codec.getNextFrame();
        final source = frame.image;
        try {
          final scene = await _bakeScene(source);
          ui.Image? overlay;
          if (bakeVideoOverlay) {
            try {
              overlay = await _bakeOverlay(scene.width, scene.height);
            } on Object {
              scene.dispose();
              rethrow;
            }
          }
          return _SwirlTextures(
            scene: scene,
            atlas: atlas,
            sceneWidth: scene.width,
            sceneHeight: scene.height,
            overlay: overlay,
          );
        } finally {
          source.dispose();
        }
      } finally {
        codec.dispose();
      }
    } on Object {
      atlas.dispose();
      rethrow;
    }
  }

  static Future<ui.Image> _bakeScene(ui.Image source) async {
    final targetW = source.width > 1280 ? 1280 : source.width;
    final targetH = (source.height * targetW / source.width).round();
    final w = targetW.toDouble();
    final h = targetH.toDouble();
    final full = Rect.fromLTWH(0, 0, w, h);
    final srcRect = Rect.fromLTWH(
      0,
      0,
      source.width.toDouble(),
      source.height.toDouble(),
    );

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, full);

    // 1) Vẽ nền đại dương trong suốt đã bỏ đàn cá 2 chiều tĩnh cũ.
    canvas.drawImageRect(
      source,
      srcRect,
      full,
      Paint()
        ..filterQuality = FilterQuality.high
        ..isAntiAlias = true,
    );

    // 2) Mờ viền ngoài hình elip để tan mượt vào nền app
    canvas.drawRect(
      full,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = _ellipseShader(
          Offset(w / 2, h / 2),
          w / 2,
          h / 2,
          _fadeColors,
          const [0.0, 0.93, 1.0],
        ),
    );

    final picture = recorder.endRecording();
    try {
      return await picture.toImage(targetW, targetH);
    } finally {
      picture.dispose();
    }
  }

  static Future<ui.Image> _bakeOverlay(int width, int height) async {
    final targetWidth = (width / 2).round().clamp(1, width);
    final targetHeight = (height / 2).round().clamp(1, height);
    final w = targetWidth.toDouble();
    final h = targetHeight.toDouble();
    final full = Rect.fromLTWH(0, 0, w, h);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, full);
    // Nướng sẵn viền mờ elip (0.93 -> 1.0) bằng màu nền đại dương vào overlay
    // để không cần ShaderMask saveLayer mỗi khung hình khi phát video.
    canvas.saveLayer(full, Paint());
    canvas.drawRect(
      full,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, h),
          const [Color(0xFF061B32), Color(0xFF05162A)],
        ),
    );
    canvas.drawRect(
      full,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = _ellipseShader(
          Offset(w / 2, h / 2),
          w / 2,
          h / 2,
          const [Color(0x00FFFFFF), Color(0x00FFFFFF), Colors.white],
          const [0.0, 0.93, 1.0],
        ),
    );
    canvas.restore();
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(targetWidth, targetHeight);
    } finally {
      picture.dispose();
    }
  }

  static ui.Shader _ellipseShader(
    Offset c,
    double a,
    double b,
    List<Color> colors,
    List<double> stops,
  ) {
    final matrix = Matrix4.fromList(<double>[
      a, 0.0, 0.0, 0.0, //
      0.0, b, 0.0, 0.0, //
      0.0, 0.0, 1.0, 0.0, //
      c.dx, c.dy, 0.0, 1.0,
    ]);
    return ui.Gradient.radial(
      Offset.zero,
      1.0,
      colors,
      stops,
      TileMode.clamp,
      matrix.storage,
    );
  }

  static Future<ui.Image> _bakeBubbleAtlas() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 256, 256));
    _drawBubbleAndSparkleSprites(canvas);
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(256, 256);
    } finally {
      picture.dispose();
    }
  }

  static Future<ui.Image> _bakeAtlas() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 2048, 256));

    // Hàng trên (y: 0..128): 8 frame cá thu anime sắc nét (mỗi ô 256x128)
    for (var frame = 0; frame < 8; frame++) {
      canvas.save();
      canvas.translate(frame * 256.0, 0);
      canvas.scale(1.6, 1.6);
      _drawFishFrame(canvas, (frame / 8.0) * math.pi * 2.0);
      canvas.restore();
    }

    _drawBubbleAndSparkleSprites(canvas);

    final picture = recorder.endRecording();
    try {
      return await picture.toImage(2048, 256);
    } finally {
      picture.dispose();
    }
  }

  static void _drawBubbleAndSparkleSprites(Canvas canvas) {
    // Hàng dưới ô 0 (x: 0..128, y: 128..256): Bong bóng nước sắc nét
    const bc = Offset(64, 192);
    const br = 40.0;
    canvas.drawCircle(
      bc,
      br,
      Paint()
        ..shader = ui.Gradient.radial(
          bc,
          br,
          const [
            Color(0x10FFFFFF),
            Color(0x36C8F4FF),
            Color(0xB8FFFFFF),
          ],
          const [0.0, 0.74, 1.0],
        ),
    );
    canvas.drawCircle(
      const Offset(50.0, 178.0),
      9.6,
      Paint()..color = const Color(0xF0FFFFFF),
    );
    canvas.drawCircle(
      const Offset(78.0, 206.0),
      4.0,
      Paint()..color = const Color(0x88E8FCFF),
    );

    // Hàng dưới ô 1 (x: 128..256, y: 128..256): Hạt sáng nước lấp lánh
    const mc = Offset(192, 192);
    canvas.drawCircle(
      mc,
      36.0,
      Paint()
        ..shader = ui.Gradient.radial(
          mc,
          36.0,
          const [
            Color(0xFFFFFFFF),
            Color(0xAA88F4FF),
            Color(0x0043E0D3),
          ],
          const [0.0, 0.35, 1.0],
        ),
    );
  }

  static void _drawFishFrame(Canvas canvas, double phase) {
    const noseX = 142.0;
    const bodyLen = 96.0;
    const steps = 16;

    double waveY(double t) =>
        40.0 + math.sin(phase - t * 4.2) * (0.06 + 0.94 * t * t) * 7.8;

    double halfW(double t) {
      if (t < 0.28) return math.sin((t / 0.28) * (math.pi * 0.5)) * 9.4;
      final u = (t - 0.28) / 0.72;
      return 9.4 * math.pow(1.0 - u, 1.35) + 1.3;
    }

    // 1) Đuôi xẻ chữ V sâu thanh mảnh, uốn theo nhịp sóng
    final pedX = noseX - bodyLen;
    final pedY = waveY(1.0);
    final tailTipX = pedX - 26.0;
    final tailNotchX = pedX - 11.0;
    final tailY = waveY(1.25);
    final tail = Path()
      ..moveTo(pedX + 5.0, pedY - 2.0)
      ..quadraticBezierTo(pedX - 9.0, tailY - 10.5, tailTipX, tailY - 14.5)
      ..quadraticBezierTo(pedX - 13.5, tailY - 4.8, tailNotchX, tailY)
      ..quadraticBezierTo(pedX - 13.5, tailY + 4.8, tailTipX, tailY + 14.5)
      ..quadraticBezierTo(pedX - 9.0, tailY + 10.5, pedX + 5.0, pedY + 2.0)
      ..close();
    canvas.drawPath(
      tail,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(pedX, tailY),
          Offset(tailTipX, tailY),
          const [Color(0xEE184E72), Color(0xCC2E7298)],
        ),
    );
    canvas.drawPath(
      tail,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = const Color(0xDC051A2C),
    );

    // 2) Vây lưng tam giác + vây hậu môn khớp hoàn toàn silhouette cá thu anime trong video
    final dorsalStartY = waveY(0.38) - halfW(0.38) + 1.2;
    final dorsalMidY = waveY(0.50) - halfW(0.50) - 8.2;
    final dorsalEndY = waveY(0.60) - halfW(0.60) + 1.2;
    final dorsalFin = Path()
      ..moveTo(noseX - 0.38 * bodyLen, dorsalStartY)
      ..quadraticBezierTo(
        noseX - 0.50 * bodyLen,
        dorsalMidY,
        noseX - 0.60 * bodyLen,
        dorsalEndY,
      )
      ..close();
    canvas.drawPath(
      dorsalFin,
      Paint()..color = const Color(0xE422648C),
    );
    canvas.drawPath(
      dorsalFin,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..color = const Color(0xD0051A2C),
    );

    final analStartY = waveY(0.62) + halfW(0.62) - 1.0;
    final analMidY = waveY(0.71) + halfW(0.71) + 5.2;
    final analEndY = waveY(0.78) + halfW(0.78) - 0.8;
    final analFin = Path()
      ..moveTo(noseX - 0.62 * bodyLen, analStartY)
      ..quadraticBezierTo(
        noseX - 0.71 * bodyLen,
        analMidY,
        noseX - 0.78 * bodyLen,
        analEndY,
      )
      ..close();
    canvas.drawPath(
      analFin,
      Paint()..color = const Color(0xCC357CA0),
    );

    // 3) Thân cá thuôn 3D cel-shaded sắc nét: lưng xanh cobalt -> hông xanh ngọc -> bụng bạc sáng trong
    final body = Path()..moveTo(noseX, waveY(0.0));
    for (var i = 1; i <= steps; i++) {
      final t = i / steps;
      body.lineTo(noseX - t * bodyLen, waveY(t) - halfW(t));
    }
    for (var i = steps; i >= 1; i--) {
      final t = i / steps;
      body.lineTo(noseX - t * bodyLen, waveY(t) + halfW(t));
    }
    body.close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(94, 30),
          const Offset(94, 50),
          const [
            Color(0xFF14547E),
            Color(0xFF2F84B2),
            Color(0xFFB4E2F2),
            Color(0xFFF0FBFF),
            Color(0xFF4788AB),
          ],
          const [0.0, 0.30, 0.48, 0.78, 1.0],
        ),
    );

    // 4) 6 sọc lưng chéo đặc trưng cá thu
    final stripePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..color = const Color(0x9A07243B);
    for (var s = 0; s < 6; s++) {
      final t = 0.22 + s * 0.095;
      final sx = noseX - t * bodyLen;
      final sy = waveY(t);
      final hw = halfW(t);
      canvas.drawLine(
        Offset(sx, sy - hw * 0.86),
        Offset(sx - 4.2, sy - hw * 0.06),
        stripePaint,
      );
    }

    // 5) Đường mang cá uốn cong tinh tế sau đầu
    final gillX = noseX - 23.0;
    final gillY = waveY(0.24);
    final gillPath = Path()
      ..moveTo(gillX, gillY - 3.5)
      ..quadraticBezierTo(gillX - 4.0, gillY + 0.8, gillX - 2.6, gillY + 4.8);
    canvas.drawPath(
      gillPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xD807243B),
    );

    // 6) Vây ngực vuốt xuôi ra sau trên hông
    final finY = waveY(0.30);
    final pecFin = Path()
      ..moveTo(noseX - 0.24 * bodyLen, finY + 2.2)
      ..quadraticBezierTo(
        noseX - 0.36 * bodyLen,
        finY + 13.0,
        noseX - 0.44 * bodyLen,
        finY + 8.0,
      )
      ..quadraticBezierTo(
        noseX - 0.34 * bodyLen,
        finY + 5.2,
        noseX - 0.24 * bodyLen,
        finY + 2.2,
      )
      ..close();
    canvas.drawPath(pecFin, Paint()..color = const Color(0xD04A8FB0));
    canvas.drawPath(
      pecFin,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xA8051A2C),
    );

    // 7) Ánh bạc dọc thân trên tăng độ tách khối rõ nét
    final sheen = Path()
      ..moveTo(noseX - 11.0, waveY(0.12) - 2.2)
      ..quadraticBezierTo(
        noseX - 44.0,
        waveY(0.46) - 4.0,
        noseX - 74.0,
        waveY(0.78) - 1.4,
      );
    canvas.drawPath(
      sheen,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xB8ECFAFF),
    );

    // 8) Viền mực xanh navy đậm sắc sảo kiểu anime
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.65
        ..color = const Color(0xF004182B),
    );

    // 9) Mắt cá anime 3 lớp sắc nét gần mõm
    final eyeCenter = Offset(noseX - 11.5, waveY(0.11) - 1.6);
    canvas.drawCircle(
      eyeCenter,
      3.2,
      Paint()..color = const Color(0xF8DCF4FF),
    );
    canvas.drawCircle(
      eyeCenter,
      2.0,
      Paint()..color = const Color(0xFF041422),
    );
    canvas.drawCircle(
      eyeCenter + const Offset(0.7, -0.7),
      0.85,
      Paint()..color = Colors.white,
    );
  }
}

class _SchoolSimulation {
  _SchoolSimulation({
    required this.fishCount,
    required this.bubbleCount,
    required this.secondsPerRevolution,
  })  : _angle = Float32List(fishCount),
        _orbitR = Float32List(fishCount),
        _depth = Float32List(fishCount),
        _angSpeed = Float32List(fishCount),
        _sizeScale = Float32List(fishCount),
        _swimPhase = Float32List(fishCount),
        _swimFreq = Float32List(fishCount),
        _radialBobPhase = Float32List(fishCount),
        _shimmerPhase = Float32List(fishCount),
        _velX = Float32List(fishCount),
        _velY = Float32List(fishCount),
        _curX = Float32List(fishCount),
        _curY = Float32List(fishCount),
        _curHeading = Float32List(fishCount),
        _startHeading = Float32List(fishCount),
        _targetHeading = Float32List(fishCount),
        _fled = Uint8List(fishCount),
        _bubbleX = Float32List(bubbleCount),
        _bubbleY = Float32List(bubbleCount),
        _bubbleSpeed = Float32List(bubbleCount),
        _bubbleScale = Float32List(bubbleCount),
        _bubblePhase = Float32List(bubbleCount),
        fishTransforms = Float32List(fishCount * 4),
        fishRects = Float32List(fishCount * 4),
        fishColors = Int32List(fishCount),
        bubbleTransforms = Float32List(bubbleCount * 4),
        bubbleRects = Float32List(bubbleCount * 4),
        bubbleColors = Int32List(bubbleCount) {
    final rnd = math.Random(613);
    final basePeriod = (secondsPerRevolution * 0.36).clamp(16.0, 26.0);
    for (var i = 0; i < fishCount; i++) {
      // Sắp sẵn từ lớp sâu (0.0) lên lớp gần (1.0) => vẽ có chiều sâu 3D, 0 tốn CPU sort
      final depth = fishCount <= 1 ? 1.0 : i / (fishCount - 1);
      _depth[i] = depth;

      final arm = i % 3;
      final along = rnd.nextDouble();
      final armAngle = arm * (math.pi * 2.0 / 3.0) +
          along * math.pi * 2.0 +
          (rnd.nextDouble() - 0.5) * 0.55;
      _angle[i] = armAngle % (math.pi * 2.0);

      // Chừa tâm đồng tử tròn (0..0.40), tập trung dày ở vòng mống mắt 0.40..1.00
      final u = (rnd.nextDouble() + rnd.nextDouble()) * 0.5;
      _orbitR[i] = (0.40 + u * 0.60).clamp(0.40, 1.00);

      _angSpeed[i] =
          (math.pi * 2.0 / (basePeriod * (0.88 + rnd.nextDouble() * 0.24))) *
              (1.12 - _orbitR[i] * 0.18);
      _sizeScale[i] = (0.072 +
              0.048 * depth +
              rnd.nextDouble() * 0.022 +
              _orbitR[i] * 0.013)
          .clamp(0.070, 0.156);
      _swimPhase[i] = rnd.nextDouble() * 8.0;
      _swimFreq[i] = 7.2 + rnd.nextDouble() * 4.2;
      _radialBobPhase[i] = rnd.nextDouble() * math.pi * 2.0;
      _shimmerPhase[i] = rnd.nextDouble() * math.pi * 2.0;
    }
    for (var i = 0; i < bubbleCount; i++) {
      _bubbleX[i] = rnd.nextDouble();
      _bubbleY[i] = rnd.nextDouble();
      _bubbleSpeed[i] = 0.032 + rnd.nextDouble() * 0.055;
      final isSparkle = i.isOdd;
      _bubbleScale[i] = isSparkle
          ? (0.045 + rnd.nextDouble() * 0.070)
          : (0.055 + rnd.nextDouble() * 0.090);
      _bubblePhase[i] = rnd.nextDouble() * math.pi * 2.0;
      final o = i * 4;
      bubbleRects[o] = isSparkle ? 128.0 : 0.0;
      bubbleRects[o + 1] = 128.0;
      bubbleRects[o + 2] = isSparkle ? 256.0 : 128.0;
      bubbleRects[o + 3] = 256.0;
    }
  }

  static const double _anchorX = 144.0;
  static const double _anchorY = 64.0;

  final int fishCount;
  final int bubbleCount;
  final int secondsPerRevolution;

  final Float32List _angle;
  final Float32List _orbitR;
  final Float32List _depth;
  final Float32List _angSpeed;
  final Float32List _sizeScale;
  final Float32List _swimPhase;
  final Float32List _swimFreq;
  final Float32List _radialBobPhase;
  final Float32List _shimmerPhase;
  final Float32List _velX;
  final Float32List _velY;
  final Float32List _curX;
  final Float32List _curY;
  final Float32List _curHeading;
  final Float32List _startHeading;
  final Float32List _targetHeading;
  final Uint8List _fled;

  final Float32List _bubbleX;
  final Float32List _bubbleY;
  final Float32List _bubbleSpeed;
  final Float32List _bubbleScale;
  final Float32List _bubblePhase;

  final Float32List fishTransforms;
  final Float32List fishRects;
  final Int32List fishColors;

  final Float32List bubbleTransforms;
  final Float32List bubbleRects;
  final Int32List bubbleColors;

  bool _scattering = false;
  bool _fishInitialized = false;
  bool _bubblesInitialized = false;
  double _settleBoost = 1.0;
  double _scatterElapsed = 0.0;
  double _tapX = 0.0;
  double _tapY = 0.0;
  double _time = 0.0;
  Size _lastFishSize = Size.zero;
  Size _lastBubbleSize = Size.zero;
  final math.Random _scatterRandom = math.Random(715);

  bool get isScattering => _scattering;
  double get scatterElapsed => _scatterElapsed;
  double get tapX => _tapX;
  double get tapY => _tapY;

  void ensureFishInitialized(
    Size swirlSize, {
    required Offset center,
    required Offset radius,
    required double irisScale,
    required bool clockwise,
  }) {
    if (fishCount == 0 || swirlSize.isEmpty) return;
    if (!_fishInitialized || _lastFishSize != swirlSize) {
      _lastFishSize = swirlSize;
      _stepFish(
        0.0,
        swirlSize,
        center: center,
        radius: radius,
        irisScale: irisScale,
        clockwise: clockwise,
      );
      _fishInitialized = true;
    }
  }

  void ensureBubblesInitialized(Size boxSize) {
    if (bubbleCount == 0 || boxSize.isEmpty) return;
    if (!_bubblesInitialized || _lastBubbleSize != boxSize) {
      _lastBubbleSize = boxSize;
      _stepBubbles(0.0, boxSize);
      _bubblesInitialized = true;
    }
  }

  void triggerScatter(double tapX, double tapY) {
    if (fishCount == 0) return;
    _scattering = true;
    _scatterElapsed = 0.0;
    _tapX = tapX;
    _tapY = tapY;
    _fled.fillRange(0, fishCount, 0);
    final widthScale = _lastFishSize.isEmpty
        ? 1.0
        : (_lastFishSize.width / 360.0).clamp(0.75, 1.35);
    for (var i = 0; i < fishCount; i++) {
      _startHeading[i] = _curHeading[i];
      var dx = _curX[i] - tapX;
      var dy = _curY[i] - tapY;
      var dist = math.sqrt(dx * dx + dy * dy);
      if (dist < 1.0) {
        dx = math.cos(_angle[i]);
        dy = math.sin(_angle[i]);
        dist = 1.0;
      }
      final nx = dx / dist;
      final ny = dy / dist;
      final noise = _scatterRandom.nextDouble() * 1.30 - 0.65;
      final cn = math.cos(noise);
      final sn = math.sin(noise);
      final rxDir = nx * cn - ny * sn;
      final ryDir = nx * sn + ny * cn;
      // Giảm tốc độ bỏ chạy (78..185 px/s) để đàn cá tản ra mượt mà, dễ nhìn.
      final speed =
          (78.0 + 107.0 * (1.0 - (dist / 320.0).clamp(0.0, 1.0))) * widthScale;
      _velX[i] = rxDir * speed;
      _velY[i] = ryDir * speed;
      _targetHeading[i] = math.atan2(_velY[i], _velX[i]);
    }
  }

  void resetToCircle({
    required Size swirlSize,
    required Offset center,
    required Offset radius,
    required double irisScale,
    required bool clockwise,
  }) {
    _scattering = false;
    _scatterElapsed = 0.0;
    _settleBoost = 1.25;
    _fled.fillRange(0, fishCount, 0);
    for (var i = 0; i < fishCount; i++) {
      _velX[i] = 0.0;
      _velY[i] = 0.0;
    }
    if (!swirlSize.isEmpty && fishCount > 0) {
      _lastFishSize = swirlSize;
      _stepFish(
        0.0,
        swirlSize,
        center: center,
        radius: radius,
        irisScale: irisScale,
        clockwise: clockwise,
      );
      _fishInitialized = true;
    }
  }

  void step(
    double dt, {
    required Size swirlSize,
    required Size boxSize,
    required Offset center,
    required Offset radius,
    required double irisScale,
    required bool clockwise,
  }) {
    _time += dt;
    if (_settleBoost > 1.0) {
      _settleBoost = math.max(1.0, _settleBoost - 0.40 * dt);
    }
    if (fishCount > 0 && !swirlSize.isEmpty) {
      _lastFishSize = swirlSize;
      _stepFish(
        dt,
        swirlSize,
        center: center,
        radius: radius,
        irisScale: irisScale,
        clockwise: clockwise,
      );
      _fishInitialized = true;
    }
    if (bubbleCount > 0 && !boxSize.isEmpty) {
      _lastBubbleSize = boxSize;
      _stepBubbles(dt, boxSize);
      _bubblesInitialized = true;
    }
  }

  void _stepFish(
    double dt,
    Size size, {
    required Offset center,
    required Offset radius,
    required double irisScale,
    required bool clockwise,
  }) {
    if (_scattering) _scatterElapsed += dt;
    final w = size.width;
    final h = size.height;
    final cx = center.dx * w;
    final cy = center.dy * h;
    // Khớp 1:1 hình tròn con ngươi mắt với video & _BlinkPainter
    final rCircle = radius.dy * h * irisScale * 1.12;
    final widthScale = (w / 360.0).clamp(0.75, 1.35);
    final damping = (1.0 - 0.90 * dt).clamp(0.0, 1.0);
    final dir = clockwise ? 1.0 : -1.0;
    final turnT = _scattering ? (_scatterElapsed / 0.10).clamp(0.0, 1.0) : 1.0;

    // Hình học rìa con mắt mở (khớp _BlinkPainter) để cá chạm rìa là khuất hẳn
    final eyeB = radius.dy * h;
    final topY = cy - _BlinkPainter._openUpper * eyeB;
    final bottomY = cy + _BlinkPainter._openLower * eyeB;
    final meetY = topY + _BlinkPainter._upperShare * (bottomY - topY);
    final cornerY = meetY - _BlinkPainter._closedBow * eyeB;
    final eyeHw = w * _BlinkPainter._halfWidthFactor;
    final lidFadeBand = math.max(14.0, eyeB * 0.24);
    final sideFadeBand = math.max(20.0, w * 0.07);
    final eyeRx = w * 0.46;
    final eyeRy = eyeB * 1.22;

    for (var i = 0; i < fishCount; i++) {
      final o = i * 4;
      if (_scattering && _fled[i] == 1) {
        fishTransforms[o] = 0.0;
        fishTransforms[o + 1] = 0.0;
        fishTransforms[o + 2] = 0.0;
        fishTransforms[o + 3] = 0.0;
        fishColors[i] = 0;
        continue;
      }

      double px;
      double py;
      double heading;
      double rimFade = 1.0;

      if (_scattering) {
        _velX[i] *= damping;
        _velY[i] *= damping;
        px = _curX[i] + _velX[i] * dt;
        py = _curY[i] + _velY[i] * dt;
        final diff = math.atan2(
          math.sin(_targetHeading[i] - _startHeading[i]),
          math.cos(_targetHeading[i] - _startHeading[i]),
        );
        heading = _startHeading[i] + diff * turnT;

        // Tính khoảng cách vào rìa mi trên/mi dưới + rìa elip + 2 mép khóe mắt
        final u = ((px - cx) / math.max(eyeHw, 1.0)).clamp(-1.0, 1.0);
        final arch = (1.0 - 0.85 * u * u).clamp(0.0, 1.0);
        final upperRimY = cornerY + (topY - cornerY) * arch;
        final lowerRimY = cornerY + (bottomY - cornerY) * arch;
        final lidDist = math.min(py - upperRimY, lowerRimY - py);
        final lidFade = (lidDist / lidFadeBand).clamp(0.0, 1.0);

        final sideDist = math.min(px, w - px);
        final sideFade = (sideDist / sideFadeBand).clamp(0.0, 1.0);

        final ex = (px - cx) / math.max(eyeRx, 1.0);
        final ey = (py - cy) / math.max(eyeRy, 1.0);
        final eDist = math.sqrt(ex * ex + ey * ey);
        final ellipseFade = ((1.0 - eDist) / 0.22).clamp(0.0, 1.0);

        rimFade = math.min(lidFade, math.min(sideFade, ellipseFade));
        if (rimFade <= 0.01) {
          _fled[i] = 1;
          fishTransforms[o] = 0.0;
          fishTransforms[o + 1] = 0.0;
          fishTransforms[o + 2] = 0.0;
          fishTransforms[o + 3] = 0.0;
          fishColors[i] = 0;
          continue;
        }
      } else {
        var ang = _angle[i] + dir * _angSpeed[i] * _settleBoost * dt;
        ang %= math.pi * 2.0;
        if (ang < 0) ang += math.pi * 2.0;
        _angle[i] = ang;

        final bob = math.sin(_time * 1.15 + _radialBobPhase[i]) * 0.014;
        final r = rCircle * (_orbitR[i] + bob).clamp(0.40, 1.00);
        final ca = math.cos(ang);
        final sa = math.sin(ang);
        px = cx + ca * r;
        py = cy + sa * r;
        heading = clockwise ? math.atan2(ca, -sa) : math.atan2(-ca, sa);
      }
      _curX[i] = px;
      _curY[i] = py;
      _curHeading[i] = heading;

      var phase =
          _swimPhase[i] + _swimFreq[i] * (_scattering ? 1.85 : 1.0) * dt;
      if (phase >= 8.0) phase %= 8.0;
      _swimPhase[i] = phase;
      final frame = phase.floor() & 7;

      // Chiếu sáng 3D sắc nét, hòa tông xanh cobalt/bạc sáng trong với video
      final depth = _depth[i];
      final nx = ((px - cx) / math.max(rCircle, 1.0)).clamp(-1.0, 1.0);
      final ny = ((py - cy) / math.max(rCircle, 1.0)).clamp(-1.0, 1.0);
      final sun = (0.46 + 0.36 * nx - 0.34 * ny).clamp(0.0, 1.0);
      final glint =
          (math.sin(_time * 2.4 + _shimmerPhase[i] + _angle[i] * 2.0) + 1.0) *
              0.5;
      final light = (depth * 0.54 + sun * 0.36 + glint * 0.14).clamp(0.0, 1.0);

      final edgeSoft = _orbitR[i] > 0.94
          ? (1.0 - (_orbitR[i] - 0.94) / 0.24).clamp(0.78, 1.0)
          : 1.0;

      final alpha =
          ((198 + 57 * (depth * 0.72 + sun * 0.28)) * edgeSoft * rimFade)
              .round()
              .clamp(0, 255);
      final red = (108 + 147 * light).round().clamp(108, 255);
      final green = (168 + 87 * light).round().clamp(168, 255);
      final blue = (204 + 51 * light).round().clamp(204, 255);
      fishColors[i] = (alpha << 24) | (red << 16) | (green << 8) | blue;

      final shrinkAtRim = _scattering ? (0.78 + 0.22 * rimFade) : 1.0;
      final scale = _sizeScale[i] * widthScale * shrinkAtRim;
      final scos = math.cos(heading) * scale;
      final ssin = math.sin(heading) * scale;
      fishTransforms[o] = scos;
      fishTransforms[o + 1] = ssin;
      fishTransforms[o + 2] = px - scos * _anchorX + ssin * _anchorY;
      fishTransforms[o + 3] = py - ssin * _anchorX - scos * _anchorY;

      final left = frame * 256.0;
      fishRects[o] = left;
      fishRects[o + 1] = 0.0;
      fishRects[o + 2] = left + 256.0;
      fishRects[o + 3] = 128.0;
    }
  }

  void _stepBubbles(double dt, Size boxSize) {
    final w = boxSize.width;
    final h = boxSize.height;
    for (var i = 0; i < bubbleCount; i++) {
      var y = _bubbleY[i] - _bubbleSpeed[i] * dt;
      if (y < -0.06) y += 1.12;
      _bubbleY[i] = y;
      final px = _bubbleX[i] * w + math.sin(_time * 1.1 + _bubblePhase[i]) * 9;
      final py = y * h;
      final scale = _bubbleScale[i];
      final o = i * 4;
      bubbleTransforms[o] = scale;
      bubbleTransforms[o + 1] = 0.0;
      bubbleTransforms[o + 2] = px - 64.0 * scale;
      bubbleTransforms[o + 3] = py - 64.0 * scale;

      final fade = (math.min(y, 1.0 - y) * 5.0).clamp(0.0, 1.0);
      final twinkle = i.isOdd
          ? (0.55 + 0.45 * math.sin(_time * 2.2 + _bubblePhase[i]))
          : 1.0;
      final alpha = (fade * twinkle * 175).round().clamp(0, 255);
      bubbleColors[i] = (alpha << 24) | (i.isOdd ? 0x8AF4FF : 0xD8F7FF);
    }
  }
}

class _SchoolAtlasPainter extends CustomPainter {
  _SchoolAtlasPainter({
    required this.atlas,
    required this.simulation,
    required this.center,
    required this.radius,
    required this.irisScale,
    required this.clockwise,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final ui.Image atlas;
  final _SchoolSimulation simulation;
  final Offset center;
  final Offset radius;
  final double irisScale;
  final bool clockwise;
  final Paint _atlasPaint = Paint()..filterQuality = FilterQuality.medium;
  final Paint _ripplePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6
    ..isAntiAlias = true;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || simulation.fishCount == 0) return;
    simulation.ensureFishInitialized(
      size,
      center: center,
      radius: radius,
      irisScale: irisScale,
      clockwise: clockwise,
    );
    if (simulation.isScattering) {
      final elapsed = simulation.scatterElapsed;
      if (elapsed >= 0.0 && elapsed < 0.35) {
        final t = (elapsed / 0.35).clamp(0.0, 1.0);
        final rippleAlpha = ((1.0 - t) * 0.26).clamp(0.0, 1.0);
        _ripplePaint.color =
            const Color(0xFF8AEFFF).withValues(alpha: rippleAlpha);
        canvas.drawCircle(
          Offset(simulation.tapX, simulation.tapY),
          8.0 + t * 90.0,
          _ripplePaint,
        );
      }
    }
    canvas.drawRawAtlas(
      atlas,
      simulation.fishTransforms,
      simulation.fishRects,
      simulation.fishColors,
      BlendMode.modulate,
      Offset.zero & size,
      _atlasPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _SchoolAtlasPainter oldDelegate) =>
      oldDelegate.atlas != atlas ||
      oldDelegate.simulation != simulation ||
      oldDelegate.center != center ||
      oldDelegate.radius != radius ||
      oldDelegate.irisScale != irisScale ||
      oldDelegate.clockwise != clockwise;
}

class _BubbleAtlasPainter extends CustomPainter {
  _BubbleAtlasPainter({
    required this.atlas,
    required this.simulation,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final ui.Image atlas;
  final _SchoolSimulation simulation;
  final Paint _paint = Paint()..filterQuality = FilterQuality.low;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || simulation.bubbleCount == 0) return;
    simulation.ensureBubblesInitialized(size);
    canvas.drawRawAtlas(
      atlas,
      simulation.bubbleTransforms,
      simulation.bubbleRects,
      simulation.bubbleColors,
      BlendMode.modulate,
      Offset.zero & size,
      _paint,
    );
  }

  @override
  bool shouldRepaint(covariant _BubbleAtlasPainter oldDelegate) =>
      oldDelegate.atlas != atlas || oldDelegate.simulation != simulation;
}

class _BlinkPainter extends CustomPainter {
  _BlinkPainter({
    required this.size,
    required this.center,
    required this.radiusY,
    required this.backdropTop,
    required this.backdropHeight,
    required this.openness,
  })  : _lidPaint = Paint()
          ..isAntiAlias = true
          ..shader = ui.Gradient.linear(
            Offset(0, -backdropTop),
            Offset(0, backdropHeight - backdropTop),
            _oceanBackdropColors,
            const [0.0, 0.5, 1.0],
          ),
        _wideShadowPaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.018
          ..color = const Color(0x18030C18),
        _narrowShadowPaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.009
          ..color = const Color(0x38030C18),
        _creasePaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * 0.006
          ..shader = _taper(
            Offset(center.dx - size.width * _halfWidthFactor, 0),
            Offset(center.dx + size.width * _halfWidthFactor, 0),
            _lineBase,
            0.30,
          ),
        _upperLinePaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * 0.011
          ..shader = _taper(
            Offset(center.dx - size.width * _halfWidthFactor, 0),
            Offset(center.dx + size.width * _halfWidthFactor, 0),
            _lineBase,
            0.62,
          ),
        _lowerLinePaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * 0.006
          ..shader = _taper(
            Offset(center.dx - size.width * _halfWidthFactor, 0),
            Offset(center.dx + size.width * _halfWidthFactor, 0),
            _lineBase,
            0.38,
          ),
        _glintPaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * 0.004,
        super(repaint: openness);

  static const Color _lineBase = Color(0xFF010610);
  static const Color _glintBase = Color(0xFF7FDCEB);
  static const double _halfWidthFactor = 0.68;
  static const double _openUpper = 1.30;
  static const double _openLower = 1.30;
  static const double _upperShare = 0.80;
  static const double _closedBow = 0.12;

  final Size size;
  final Offset center;
  final double radiusY;
  final double backdropTop;
  final double backdropHeight;
  final ValueListenable<double> openness;
  final Paint _lidPaint;
  final Paint _wideShadowPaint;
  final Paint _narrowShadowPaint;
  final Paint _creasePaint;
  final Paint _upperLinePaint;
  final Paint _lowerLinePaint;
  final Paint _glintPaint;

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  static ui.Shader _taper(
    Offset left,
    Offset right,
    Color color,
    double alpha,
  ) {
    return ui.Gradient.linear(
      left,
      right,
      [
        color.withValues(alpha: 0),
        color.withValues(alpha: alpha),
        color.withValues(alpha: alpha),
        color.withValues(alpha: 0),
      ],
      const [0.0, 0.22, 0.78, 1.0],
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final open = openness.value.clamp(0.0, 1.0).toDouble();
    final closed = 1.0 - open;
    final b = radiusY;
    final topY = center.dy - _openUpper * b;
    final bottomY = center.dy + _openLower * b;
    final meetY = topY + _upperShare * (bottomY - topY);
    final cornerY = meetY - _closedBow * b;
    final upperApex = _lerp(topY, meetY, closed);
    final lowerApex = _lerp(bottomY, meetY, closed);

    double ctrlY(double apex) => (apex - 0.25 * cornerY) / 0.75;
    final hw = size.width * _halfWidthFactor;
    final left = Offset(center.dx - hw, cornerY);
    final right = Offset(center.dx + hw, cornerY);
    final k = hw * 0.55;
    final upperCtrl = ctrlY(upperApex);
    final lowerCtrl = ctrlY(lowerApex);

    final upper = Path()
      ..moveTo(left.dx, left.dy)
      ..cubicTo(
        center.dx - k,
        upperCtrl,
        center.dx + k,
        upperCtrl,
        right.dx,
        right.dy,
      );
    final lower = Path()
      ..moveTo(left.dx, left.dy)
      ..cubicTo(
        center.dx - k,
        lowerCtrl,
        center.dx + k,
        lowerCtrl,
        right.dx,
        right.dy,
      );
    final lens = Path()
      ..addPath(upper, Offset.zero)
      ..cubicTo(
        center.dx + k,
        lowerCtrl,
        center.dx - k,
        lowerCtrl,
        left.dx,
        left.dy,
      )
      ..close();
    final cover = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect((Offset.zero & size).inflate(size.width * 0.04))
      ..addPath(lens, Offset.zero);

    canvas.drawPath(upper, _wideShadowPaint);
    canvas.drawPath(upper, _narrowShadowPaint);
    canvas.drawPath(cover, _lidPaint);

    final crease = upper.shift(Offset(0, -b * (0.10 + 0.12 * open)));
    canvas.drawPath(crease, _creasePaint);
    canvas.drawPath(upper, _upperLinePaint);
    canvas.drawPath(lower, _lowerLinePaint);
    final glint = 0.20 * open;
    if (glint > 0.01) {
      _glintPaint.color = _glintBase.withValues(alpha: glint);
      canvas.drawPath(lower.shift(Offset(0, -b * 0.03)), _glintPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _BlinkPainter oldDelegate) =>
      oldDelegate.size != size ||
      oldDelegate.center != center ||
      oldDelegate.radiusY != radiusY ||
      oldDelegate.backdropTop != backdropTop ||
      oldDelegate.backdropHeight != backdropHeight ||
      oldDelegate.openness != openness;
}
