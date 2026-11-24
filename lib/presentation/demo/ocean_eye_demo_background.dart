import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show ValueListenable, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerPhase;
import 'package:flutter/services.dart' show HapticFeedback, rootBundle;
import 'package:video_player/video_player.dart';

import '../ocean_waves.dart'
    show
        enqueueVideoDisposal,
        oceanWaveRouteObserver,
        waitForVideoDisposalBarrier;

const List<Color> _demoOceanBackdropColors = [
  Color(0xFF061E36),
  Color(0xFF051529),
  Color(0xFF030C18),
];

/// Giải phóng toàn bộ texture con mắt đang lưu trong cache tĩnh (dùng cho test).
@visibleForTesting
void clearOceanEyeDemoTextureCache() => _CoralEyeTextures.clearCache();

@visibleForTesting
int get debugOceanEyeDemoTextureBakeCount => _CoralEyeTextures.debugBakeCount;

/// Điều khiển tương tác cho [OceanEyeDemoBackground].
class OceanEyeDemoController {
  void Function(Offset localPosition)? _onTap;
  VoidCallback? _onTriggerTrash;

  /// Chạm vào con ngươi đàn cá để tán nhẹ rồi chớp mắt gom lại.
  void triggerTap(Offset localPosition) => _onTap?.call(localPosition);

  /// Kích hoạt ngay chu trình bịch rác trôi qua, mắc câu, kéo lên và chớp mắt.
  void triggerTrashNow() => _onTriggerTrash?.call();

  void _attach(
    void Function(Offset localPosition) onTap,
    VoidCallback onTriggerTrash,
  ) {
    _onTap = onTap;
    _onTriggerTrash = onTriggerTrash;
  }

  void _detach(
    void Function(Offset localPosition) onTap,
    VoidCallback onTriggerTrash,
  ) {
    if (_onTap == onTap) _onTap = null;
    if (_onTriggerTrash == onTriggerTrash) _onTriggerTrash = null;
  }
}

/// Cảnh nền con mắt đại dương bản demo UI thuần:
/// - Nền video đại dương động riêng (`assets/videos/ocean_eye_demo.mp4` với poster
///   `assets/images/ocean_eye_demo.png` và mặt nạ viền elip nướng sẵn) chuyển động
///   mặt nước đồng đều toàn khung, đã xóa toàn bộ cá cận cảnh ngoài vòng tròn nhưng
///   vẫn giữ các bóng cá nhỏ ở xa cùng tia nắng và rạn san hô đáy biển.
/// - Đàn cá thu anime kích thước đồng bộ bản Nam xếp vòng tròn 1 chiều theo chiều
///   kim đồng hồ, biết lách né mềm dẻo theo vận tốc quanh bịch rác, giật mình theo
///   sóng chấn động khi mắc câu, tách luồng tránh dây cước rồi tụ lại sau nhịp
///   chớp mắt.
/// - Bóng thuyền gỗ ngược nắng nổi rõ trên trần nước sáng, dây cước Verlet 10 đốt
///   mảnh và móc câu thép nhỏ cân đối.
/// - Chu kỳ chớp mắt thống nhất 20–35s với 30% xác suất bịch nilon trong mờ trôi vật lý.
class OceanEyeDemoBackground extends StatefulWidget {
  const OceanEyeDemoBackground({
    super.key,
    this.asset = 'assets/images/ocean_eye_demo.png',
    this.videoAsset = 'assets/videos/ocean_eye_demo.mp4',
    this.swirlCenter = const Offset(0.506, 0.488),
    this.eyeCenter = const Offset(0.506, 0.446),
    this.eyeRadiusY = 0.345,
    this.irisRadiusFactor = 0.386,
    this.secondsPerRevolution = 60,
    this.clockwise = true,
    this.verticalAlign = -0.55,
    this.bubbleCount = 12,
    this.animate = true,
    this.blinkEnabled = true,
    this.blinkMinSeconds = 20,
    this.blinkMaxSeconds = 35,
    this.blinkCloseMillis = 850,
    this.blinkHoldMillis = 200,
    this.blinkOpenMillis = 1100,
    this.framesPerSecond = 24,
    this.fishCount = 180,
    this.trashProbability = 0.30,
    this.random,
    this.controller,
  })  : assert(irisRadiusFactor > 0 && irisRadiusFactor <= 0.5),
        assert(eyeRadiusY > 0 && eyeRadiusY <= 0.5),
        assert(trashProbability >= 0.0 && trashProbability <= 1.0),
        assert(secondsPerRevolution > 0),
        assert(blinkMinSeconds > 0 && blinkMaxSeconds >= blinkMinSeconds),
        assert(
          blinkCloseMillis > 0 && blinkHoldMillis >= 0 && blinkOpenMillis > 0,
        ),
        assert(framesPerSecond >= 10 && framesPerSecond <= 60),
        assert(fishCount >= 0);

  final String asset;

  /// Video nền đại dương động đồng bộ bản Nam. Ảnh tĩnh [asset] làm khung chờ
  /// và fallback mượt nếu không khởi tạo được trình phát video.
  final String? videoAsset;
  final Offset swirlCenter;
  final Offset eyeCenter;
  final double eyeRadiusY;
  final double irisRadiusFactor;
  final int secondsPerRevolution;
  final bool clockwise;
  final double verticalAlign;
  final int bubbleCount;
  final bool animate;
  final bool blinkEnabled;
  final int blinkMinSeconds;
  final int blinkMaxSeconds;
  final int blinkCloseMillis;
  final int blinkHoldMillis;
  final int blinkOpenMillis;
  final int framesPerSecond;
  final int fishCount;
  final double trashProbability;
  final math.Random? random;
  final OceanEyeDemoController? controller;

  @override
  State<OceanEyeDemoBackground> createState() => _OceanEyeDemoBackgroundState();
}

enum _DemoPhase {
  idle,
  idleBlink,
  scatterDelay,
  scatterBlink,
  trashDriftIn,
  trashSnag,
  trashReelUp,
  trashBlink,
}

class _OceanEyeDemoBackgroundState extends State<OceanEyeDemoBackground>
    with WidgetsBindingObserver, RouteAware {
  final ValueNotifier<int> _frameTick = ValueNotifier<int>(0);
  final ValueNotifier<double> _blink = ValueNotifier<double>(1.0);
  final Stopwatch _clock = Stopwatch();
  late final math.Random _rng = widget.random ?? math.Random();
  Timer? _timer;
  ValueListenable<TickerModeData>? _tickerMode;
  PageRoute<dynamic>? _route;
  bool _routeIsTop = true;
  bool _appResumed = true;
  int _lastMicros = 0;

  _CoralEyeTextures? _textures;
  late _DemoSimulation _sim;
  Size _lastBoxSize = Size.zero;
  Size _lastSwirlSize = Size.zero;

  _DemoPhase _phase = _DemoPhase.idle;
  int _phaseStartMs = 0;
  int _nextCycleMs = 0;
  bool _trashResetDoneInHold = false;
  bool _scatterRegroupDone = false;
  int _loadGeneration = 0;

  VideoPlayerController? _video;
  Future<bool>? _videoInit;
  bool _videoReady = false;
  bool _videoFailed = false;

  bool get _shouldRetainVideo =>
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
    _sim = _DemoSimulation(
      fishCount: widget.fishCount,
      bubbleCount: widget.bubbleCount,
      secondsPerRevolution: widget.secondsPerRevolution,
      rng: _rng,
    );
    widget.controller?._attach(_handleTap, _handleTriggerTrash);
    final initialKey = (widget.asset, widget.videoAsset != null);
    final cached = _CoralEyeTextures.retainCached(initialKey);
    if (cached != null) {
      _textures = cached;
    } else {
      unawaited(_prepareTextures());
    }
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
  void didUpdateWidget(covariant OceanEyeDemoBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._detach(_handleTap, _handleTriggerTrash);
      widget.controller?._attach(_handleTap, _handleTriggerTrash);
    }
    if (oldWidget.fishCount != widget.fishCount ||
        oldWidget.bubbleCount != widget.bubbleCount ||
        oldWidget.secondsPerRevolution != widget.secondsPerRevolution) {
      _sim = _DemoSimulation(
        fishCount: widget.fishCount,
        bubbleCount: widget.bubbleCount,
        secondsPerRevolution: widget.secondsPerRevolution,
        rng: _rng,
      );
      _phase = _DemoPhase.idle;
      _setBlink(1.0);
    }
    if (oldWidget.videoAsset != widget.videoAsset) {
      _releaseVideo(notify: false);
      _videoFailed = false;
    }
    if (oldWidget.asset != widget.asset ||
        (oldWidget.videoAsset == null) != (widget.videoAsset == null)) {
      _loadGeneration++;
      _releaseRetainedTextures();
      final nextKey = (widget.asset, widget.videoAsset != null);
      final cached = _CoralEyeTextures.retainCached(nextKey);
      if (cached != null) {
        _textures = cached;
      } else {
        _textures = null;
        unawaited(_prepareTextures());
      }
    }
    if (!widget.blinkEnabled) {
      if (_phase == _DemoPhase.idleBlink) {
        _phase = _DemoPhase.idle;
        _setBlink(1.0);
      }
      if (widget.trashProbability <= 0) {
        _nextCycleMs = 0;
      }
    } else if (oldWidget.blinkMinSeconds != widget.blinkMinSeconds ||
        oldWidget.blinkMaxSeconds != widget.blinkMaxSeconds) {
      _nextCycleMs = 0;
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
  void didHaveMemoryPressure() {
    _CoralEyeTextures.evictUnused();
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
          library: 'ocean eye demo background',
          context: ErrorDescription('while initializing the ocean demo video'),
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
      final nowMs = _clock.elapsedMilliseconds;
      if (_nextCycleMs == 0 && _phase == _DemoPhase.idle) {
        _scheduleNextCycle(nowMs);
      }
      _timer = Timer.periodic(
        Duration(microseconds: (1000000 / widget.framesPerSecond).round()),
        (_) {
          final nowMicros = _clock.elapsedMicroseconds;
          final rawDt = (nowMicros - _lastMicros) / 1000000.0;
          final dt = rawDt.clamp(0.001, 0.08);
          _lastMicros = nowMicros;
          _updateStateMachine(nowMicros ~/ 1000);
          _sim.step(
            dt,
            swirlSize: _lastSwirlSize,
            boxSize: _lastBoxSize,
            swirlCenter: widget.swirlCenter,
            eyeCenter: widget.eyeCenter,
            eyeRadiusY: widget.eyeRadiusY,
            irisRadiusFactor: widget.irisRadiusFactor,
            clockwise: widget.clockwise,
            trashPhase: _phase,
          );
          _frameTick.value++;
        },
      );
    } else {
      _timer?.cancel();
      _timer = null;
      _clock.stop();
      if (_phase != _DemoPhase.idle || _sim.isScattering || _sim.trashActive) {
        _phase = _DemoPhase.idle;
        _sim.resetAll(
          swirlSize: _lastSwirlSize,
          swirlCenter: widget.swirlCenter,
          eyeCenter: widget.eyeCenter,
          eyeRadiusY: widget.eyeRadiusY,
          irisRadiusFactor: widget.irisRadiusFactor,
          clockwise: widget.clockwise,
        );
      }
      _setBlink(1.0);
    }
  }

  void _handleTap(Offset localPosition) {
    final textures = _textures;
    if (!widget.animate ||
        textures == null ||
        _lastBoxSize.isEmpty ||
        _phase != _DemoPhase.idle) {
      return;
    }
    final w = _lastBoxSize.width;
    final h = w * textures.sceneHeight / textures.sceneWidth;
    final top = (_lastBoxSize.height - h) * (1 + widget.verticalAlign) / 2;
    final lx = localPosition.dx;
    final ly = localPosition.dy - top;
    final cx = widget.swirlCenter.dx * w;
    final cy = widget.swirlCenter.dy * h;
    final irisR = h * widget.irisRadiusFactor * 1.12;
    final dx = (lx - cx) / math.max(irisR, 1.0);
    final dy = (ly - cy) / math.max(irisR, 1.0);
    if (dx * dx + dy * dy > 1.0) return;

    final swirlSize = _lastSwirlSize.isEmpty ? Size(w, h) : _lastSwirlSize;
    _sim.ensureFishInitialized(
      swirlSize,
      swirlCenter: widget.swirlCenter,
      eyeCenter: widget.eyeCenter,
      eyeRadiusY: widget.eyeRadiusY,
      irisRadiusFactor: widget.irisRadiusFactor,
      clockwise: widget.clockwise,
    );
    _sim.triggerScatter(lx, ly);
    unawaited(HapticFeedback.lightImpact());
    _phase = _DemoPhase.scatterDelay;
    _phaseStartMs = _clock.elapsedMilliseconds;
    _scatterRegroupDone = false;
    _setBlink(1.0);
  }

  void _handleTriggerTrash() {
    if (!widget.animate || _textures == null || _lastSwirlSize.isEmpty) return;
    if (_phase != _DemoPhase.idle) return;
    _startTrashDrift(_clock.elapsedMilliseconds);
  }

  void _startTrashDrift(int nowMs) {
    _setBlink(1.0);
    _phase = _DemoPhase.trashDriftIn;
    _phaseStartMs = nowMs;
    _trashResetDoneInHold = false;
    _sim.startTrashEvent(
      fromLeft: _rng.nextBool(),
      swirlSize: _lastSwirlSize,
      swirlCenter: widget.swirlCenter,
    );
  }

  void _updateStateMachine(int now) {
    switch (_phase) {
      case _DemoPhase.scatterDelay:
        if (now - _phaseStartMs >= 680) {
          _phase = _DemoPhase.scatterBlink;
          _phaseStartMs = now;
          _scatterRegroupDone = false;
        }
        return;

      case _DemoPhase.scatterBlink:
        const closeMs = 380;
        const holdMs = 260;
        const openMs = 700;
        final elapsed = now - _phaseStartMs;
        if (elapsed < closeMs) {
          _setBlink(1.0 - Curves.easeInOutCubic.transform(elapsed / closeMs));
        } else if (elapsed < closeMs + holdMs) {
          _setBlink(0.0);
          if (!_scatterRegroupDone) {
            _scatterRegroupDone = true;
            _sim.resetFishToCircle(
              swirlSize: _lastSwirlSize,
              swirlCenter: widget.swirlCenter,
              eyeCenter: widget.eyeCenter,
              eyeRadiusY: widget.eyeRadiusY,
              irisRadiusFactor: widget.irisRadiusFactor,
              clockwise: widget.clockwise,
            );
          }
        } else if (elapsed < closeMs + holdMs + openMs) {
          _setBlink(
            Curves.easeInOutSine.transform(
              (elapsed - closeMs - holdMs) / openMs,
            ),
          );
        } else {
          _setBlink(1.0);
          _phase = _DemoPhase.idle;
          _scheduleNextCycle(now);
        }
        return;

      case _DemoPhase.trashDriftIn:
        final t = ((now - _phaseStartMs) / 7200.0).clamp(0.0, 1.0);
        _sim.setTrashTiming(phase: _DemoPhase.trashDriftIn, progress: t);
        if (t >= 1.0) {
          _phase = _DemoPhase.trashSnag;
          _phaseStartMs = now;
          _sim.onTrashSnagStart(_lastSwirlSize);
        }
        return;

      case _DemoPhase.trashSnag:
        final t = ((now - _phaseStartMs) / 1100.0).clamp(0.0, 1.0);
        _sim.setTrashTiming(phase: _DemoPhase.trashSnag, progress: t);
        if (t >= 1.0) {
          _phase = _DemoPhase.trashReelUp;
          _phaseStartMs = now;
        }
        return;

      case _DemoPhase.trashReelUp:
        final t = ((now - _phaseStartMs) / 3400.0).clamp(0.0, 1.0);
        _sim.setTrashTiming(phase: _DemoPhase.trashReelUp, progress: t);
        if (t >= 1.0) {
          _phase = _DemoPhase.trashBlink;
          _phaseStartMs = now;
          _trashResetDoneInHold = false;
        }
        return;

      case _DemoPhase.trashBlink:
        const closeMs = 420;
        const holdMs = 280;
        const openMs = 780;
        final elapsed = now - _phaseStartMs;
        if (elapsed < closeMs) {
          _setBlink(1.0 - Curves.easeInOutCubic.transform(elapsed / closeMs));
        } else if (elapsed < closeMs + holdMs) {
          _setBlink(0.0);
          if (!_trashResetDoneInHold) {
            _trashResetDoneInHold = true;
            _sim.resetTrashToIdleHook(_lastSwirlSize, widget.swirlCenter);
            _sim.resetFishToCircle(
              swirlSize: _lastSwirlSize,
              swirlCenter: widget.swirlCenter,
              eyeCenter: widget.eyeCenter,
              eyeRadiusY: widget.eyeRadiusY,
              irisRadiusFactor: widget.irisRadiusFactor,
              clockwise: widget.clockwise,
            );
          }
        } else if (elapsed < closeMs + holdMs + openMs) {
          _setBlink(
            Curves.easeInOutSine.transform(
              (elapsed - closeMs - holdMs) / openMs,
            ),
          );
        } else {
          _setBlink(1.0);
          _phase = _DemoPhase.idle;
          _scheduleNextCycle(now);
        }
        return;

      case _DemoPhase.idleBlink:
        final elapsed = now - _phaseStartMs;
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
          _phase = _DemoPhase.idle;
          _scheduleNextCycle(now);
        }
        return;

      case _DemoPhase.idle:
        if (!widget.blinkEnabled && widget.trashProbability <= 0) {
          _nextCycleMs = 0;
          _setBlink(1.0);
          return;
        }
        if (_nextCycleMs == 0) {
          _scheduleNextCycle(now);
          return;
        }
        if (now >= _nextCycleMs) {
          if (widget.trashProbability > 0 &&
              _rng.nextDouble() < widget.trashProbability) {
            _startTrashDrift(now);
          } else if (widget.blinkEnabled) {
            _phase = _DemoPhase.idleBlink;
            _phaseStartMs = now;
          } else {
            _scheduleNextCycle(now);
          }
        }
        return;
    }
  }

  void _scheduleNextCycle(int now) {
    final delaySeconds = widget.blinkMinSeconds +
        _rng.nextInt(widget.blinkMaxSeconds - widget.blinkMinSeconds + 1);
    _nextCycleMs = now + delaySeconds * 1000;
  }

  void _setBlink(double value) {
    if (_blink.value != value) _blink.value = value;
  }

  void _releaseRetainedTextures() {
    final textures = _textures;
    _textures = null;
    textures?.release();
  }

  Future<void> _prepareTextures() async {
    final gen = ++_loadGeneration;
    try {
      final textures = await _CoralEyeTextures.acquire(
        asset: widget.asset,
        bakeVideoOverlay: widget.videoAsset != null,
      );
      if (!mounted || gen != _loadGeneration) {
        textures.release();
        return;
      }
      _releaseRetainedTextures();
      setState(() => _textures = textures);
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'ocean eye demo background',
          context: ErrorDescription('while preparing ocean eye demo textures'),
        ),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    oceanWaveRouteObserver.unsubscribe(this);
    _tickerMode?.removeListener(_syncTimer);
    widget.controller?._detach(_handleTap, _handleTriggerTrash);
    _timer?.cancel();
    _clock.stop();
    _releaseVideo(notify: false);
    _frameTick.dispose();
    _blink.dispose();
    _releaseRetainedTextures();
    _textures = null;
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
                    colors: _demoOceanBackdropColors,
                  ),
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 420),
                reverseDuration: const Duration(milliseconds: 160),
                switchInCurve: Curves.easeOutCubic,
                child: hibernating
                    ? const SizedBox.expand(key: ValueKey('eye-hibernated'))
                    : Stack(
                        key: const ValueKey('eye-active'),
                        fit: StackFit.expand,
                        children: [
                          Align(
                            alignment: Alignment(0, widget.verticalAlign),
                            child: AnimatedOpacity(
                              opacity: textures != null ? 1.0 : 0.0,
                              duration: const Duration(milliseconds: 450),
                              curve: Curves.easeOut,
                              child: textures != null
                                  ? _buildEyeLayers(
                                      textures,
                                      box.maxWidth,
                                      box.maxHeight,
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ),
                          // Lớp sương sáng đại dương cực dịu phủ mượt phía trên & phía dưới mí mắt
                          // (gộp vào 1 RepaintBoundary tĩnh duy nhất để GPU cache 1 lần thay vì blend 3 lớp mỗi frame).
                          const RepaintBoundary(
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: RadialGradient(
                                      center: Alignment(0.0, -0.92),
                                      radius: 0.56,
                                      stops: [0.0, 0.58, 1.0],
                                      colors: [
                                        Color(0x161B80A8),
                                        Color(0x080B3B58),
                                        Color(0x00030C18),
                                      ],
                                    ),
                                  ),
                                ),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: RadialGradient(
                                      center: Alignment(0.0, 0.24),
                                      radius: 0.72,
                                      stops: [0.0, 0.42, 0.78, 1.0],
                                      colors: [
                                        Color(0x2226A2C8),
                                        Color(0x10125B7C),
                                        Color(0x05082A42),
                                        Color(0x00030C18),
                                      ],
                                    ),
                                  ),
                                ),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      stops: [0.0, 0.50, 0.78, 1.0],
                                      colors: [
                                        Color(0x00030B16),
                                        Color(0x00030B16),
                                        Color(0x64030B16),
                                        Color(0xB4030B16),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (textures != null && widget.bubbleCount > 0)
                            RepaintBoundary(
                              child: CustomPaint(
                                painter: _DemoBubbleAtlasPainter(
                                  atlas: textures.moteAtlas,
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

  Widget _buildEyeLayers(
    _CoralEyeTextures textures,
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
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: ClipRect(
              child: Stack(
                children: [
                  _buildSceneLayer(textures, w, h),
                  // Gộp 3 lớp động cùng nhịp _frameTick vào 1 RepaintBoundary duy nhất
                  // thay vì 3 offscreen framebuffer tách rời mỗi frame.
                  RepaintBoundary(
                    child: Stack(
                      children: [
                        CustomPaint(
                          key: const ValueKey('ocean-eye-demo-surface-boat'),
                          size: Size(w, h),
                          painter: _OceanSurfaceAndBoatPainter(
                            moteAtlas: textures.moteAtlas,
                            swirlCenter: widget.swirlCenter,
                            simulation: _sim,
                            repaint: _frameTick,
                          ),
                        ),
                        CustomPaint(
                          key: const ValueKey('ocean-eye-demo-school'),
                          size: Size(w, h),
                          painter: _DemoSchoolAtlasPainter(
                            atlas: textures.atlas,
                            simulation: _sim,
                            swirlCenter: widget.swirlCenter,
                            eyeCenter: widget.eyeCenter,
                            eyeRadiusY: widget.eyeRadiusY,
                            irisRadiusFactor: widget.irisRadiusFactor,
                            clockwise: widget.clockwise,
                            repaint: _frameTick,
                          ),
                        ),
                        CustomPaint(
                          key: const ValueKey('ocean-eye-demo-hook-trash'),
                          size: Size(w, h),
                          painter: _HookAndTrashPainter(
                            swirlCenter: widget.swirlCenter,
                            simulation: _sim,
                            repaint: _frameTick,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          RepaintBoundary(
            child: CustomPaint(
              key: const ValueKey('ocean-eye-demo-blink'),
              size: Size(w, h),
              painter: _DemoBlinkPainter(
                size: Size(w, h),
                center: Offset(
                  widget.eyeCenter.dx * w,
                  widget.eyeCenter.dy * h,
                ),
                radiusY: widget.eyeRadiusY * h,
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

  Widget _buildSceneLayer(_CoralEyeTextures textures, double w, double h) {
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
        key: const ValueKey('ocean-eye-demo-still'),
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
    return SizedBox(
      key: const ValueKey('ocean-eye-demo-scene'),
      width: w,
      height: h,
      child: RepaintBoundary(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 600),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          child: child,
        ),
      ),
    );
  }
}

class _PendingCoralEyeLoad {
  late Future<_CoralEyeTextures> future;
  int waiters = 0;
}

class _CoralEyeTextures {
  _CoralEyeTextures({
    required this.scene,
    required this.atlas,
    required this.moteAtlas,
    required this.sceneWidth,
    required this.sceneHeight,
    this.overlay,
  });

  final ui.Image scene;
  final ui.Image atlas;
  final ui.Image moteAtlas;
  final int sceneWidth;
  final int sceneHeight;
  final ui.Image? overlay;
  bool _cached = false;
  int _activeRefs = 0;
  bool _disposed = false;

  void retain() {
    _activeRefs++;
  }

  void release() {
    if (_activeRefs > 0) _activeRefs--;
    if (_activeRefs == 0 && !_cached) {
      dispose();
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    scene.dispose();
    overlay?.dispose();
    atlas.dispose();
    moteAtlas.dispose();
  }

  static const List<Color> _fadeColors = [
    Colors.white,
    Colors.white,
    Color(0x00FFFFFF),
  ];

  static final Map<(String, bool), _CoralEyeTextures> _cache = {};
  static final Map<(String, bool), _PendingCoralEyeLoad> _pending = {};
  static int _cacheGeneration = 0;
  static int debugBakeCount = 0;

  static _CoralEyeTextures? retainCached((String, bool) key) {
    final cached = _cache[key];
    if (cached == null) return null;
    cached.retain();
    return cached;
  }

  static Future<_CoralEyeTextures> acquire({
    required String asset,
    bool bakeVideoOverlay = false,
  }) async {
    final key = (asset, bakeVideoOverlay);
    final cached = retainCached(key);
    if (cached != null) return cached;
    final generation = _cacheGeneration;
    final pending = _pending.putIfAbsent(key, () {
      final entry = _PendingCoralEyeLoad();
      entry.future = _loadAndStore(key, generation, entry);
      return entry;
    });
    pending.waiters++;
    return pending.future;
  }

  static Future<_CoralEyeTextures> _loadAndStore(
    (String, bool) key,
    int generation,
    _PendingCoralEyeLoad entry,
  ) async {
    try {
      final textures = await load(
        asset: key.$1,
        bakeVideoOverlay: key.$2,
      );
      textures._activeRefs += entry.waiters;
      if (generation == _cacheGeneration) {
        final previous = _cache[key];
        if (previous != null && !identical(previous, textures)) {
          previous._cached = false;
          if (previous._activeRefs <= 0) {
            previous.dispose();
          }
        }
        textures._cached = true;
        _cache[key] = textures;
      } else if (textures._activeRefs <= 0) {
        textures.dispose();
      }
      return textures;
    } finally {
      if (identical(_pending[key], entry)) {
        _pending.remove(key);
      }
    }
  }

  static void evictUnused() {
    final keys = _cache.keys.toList(growable: false);
    for (final key in keys) {
      final cached = _cache[key];
      if (cached != null && cached._activeRefs <= 0) {
        _cache.remove(key);
        cached._cached = false;
        cached.dispose();
      }
    }
  }

  static void clearCache() {
    _cacheGeneration++;
    for (final textures in _cache.values) {
      textures._cached = false;
      if (textures._activeRefs <= 0) {
        textures.dispose();
      }
    }
    _cache.clear();
    _pending.clear();
    debugBakeCount = 0;
  }

  static Future<_CoralEyeTextures> load({
    required String asset,
    bool bakeVideoOverlay = false,
  }) async {
    debugBakeCount++;
    final atlas = await _bakeAtlas();
    final moteAtlas = await _bakeMoteAtlas();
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
          return _CoralEyeTextures(
            scene: scene,
            atlas: atlas,
            moteAtlas: moteAtlas,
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
      moteAtlas.dispose();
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
    canvas.drawImageRect(
      source,
      srcRect,
      full,
      Paint()
        ..filterQuality = FilterQuality.high
        ..isAntiAlias = true,
    );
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

  /// Atlas 2 tầng chiều sâu trong 1 texture 2048x256 duy nhất:
  /// - Hàng 0 (y = 0..128): cá lớp gần/trung sắc nét với viền chàm dịu, vảy ánh bạc.
  /// - Hàng 1 (y = 128..256): cá lớp sâu hòa sắc xanh nước biển, bỏ viền đen gắt.
  static Future<ui.Image> _bakeAtlas() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 2048, 256));

    for (var frame = 0; frame < 8; frame++) {
      final phase = (frame / 8.0) * math.pi * 2.0;

      canvas.save();
      canvas.translate(frame * 256.0, 0);
      canvas.scale(1.6, 1.6);
      _drawFishFrame(canvas, phase, deepLayer: false);
      canvas.restore();

      canvas.save();
      canvas.translate(frame * 256.0, 128.0);
      canvas.scale(1.6, 1.6);
      _drawFishFrame(canvas, phase, deepLayer: true);
      canvas.restore();
    }

    final picture = recorder.endRecording();
    try {
      return await picture.toImage(2048, 256);
    } finally {
      picture.dispose();
    }
  }

  /// Atlas 256x128 nướng 1 lần cho toàn bộ quầng phát quang & hạt bụi nước:
  /// - Ô 0 (0..128): quầng radial mềm thuần trắng để nhuộm màu bằng drawRawAtlas (thay cho hàng chục Gradient.radial mỗi frame).
  /// - Ô 1 (128..256): lõi điểm sáng mềm nét cho hạt bụi nước, đốm san hô và phù du.
  static Future<ui.Image> _bakeMoteAtlas() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 256, 128));
    const haloCenter = Offset(64, 64);
    canvas.drawCircle(
      haloCenter,
      48.0,
      Paint()
        ..shader = ui.Gradient.radial(
          haloCenter,
          48.0,
          const [
            Color(0xFFFFFFFF),
            Color(0x5AFFFFFF),
            Color(0x00FFFFFF),
          ],
          const [0.0, 0.45, 1.0],
        ),
    );
    const coreCenter = Offset(192, 64);
    canvas.drawCircle(
      coreCenter,
      48.0,
      Paint()
        ..shader = ui.Gradient.radial(
          coreCenter,
          48.0,
          const [
            Color(0xFFFFFFFF),
            Color(0xF2FFFFFF),
            Color(0x00FFFFFF),
          ],
          const [0.0, 0.74, 1.0],
        ),
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(256, 128);
    } finally {
      picture.dispose();
    }
  }

  static void _drawFishFrame(
    Canvas canvas,
    double phase, {
    required bool deepLayer,
  }) {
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
          deepLayer
              ? const [Color(0xB81E5D84), Color(0x96327BA4)]
              : const [Color(0xE01A557B), Color(0xC2327BA4)],
        ),
    );
    if (!deepLayer) {
      canvas.drawPath(
        tail,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.95
          ..color = const Color(0x88082840),
      );
    }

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
      Paint()
        ..color = deepLayer ? const Color(0xA8246A92) : const Color(0xD8246890),
    );
    if (!deepLayer) {
      canvas.drawPath(
        dorsalFin,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85
          ..color = const Color(0x7C082840),
      );
    }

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
      Paint()
        ..color = deepLayer ? const Color(0x90347EA4) : const Color(0xC03880A6),
    );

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
          deepLayer
              ? const [
                  Color(0xCC165A86),
                  Color(0xD62E7EA8),
                  Color(0xDC6EBAD8),
                  Color(0xE29AD6EA),
                  Color(0xCC2C7098),
                ]
              : const [
                  Color(0xFF175B87),
                  Color(0xFF338BB8),
                  Color(0xFFB4E4F4),
                  Color(0xFFF2FCFF),
                  Color(0xFF478CAE),
                ],
          const [0.0, 0.30, 0.48, 0.78, 1.0],
        ),
    );

    final stripePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = deepLayer ? 1.3 : 1.55
      ..strokeCap = StrokeCap.round
      ..color = deepLayer ? const Color(0x360C3654) : const Color(0x6E0A2B45);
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

    if (!deepLayer) {
      final gillX = noseX - 23.0;
      final gillY = waveY(0.24);
      final gillPath = Path()
        ..moveTo(gillX, gillY - 3.5)
        ..quadraticBezierTo(gillX - 4.0, gillY + 0.8, gillX - 2.6, gillY + 4.8);
      canvas.drawPath(
        gillPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..strokeCap = StrokeCap.round
          ..color = const Color(0x980A2D48),
      );
    }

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
    canvas.drawPath(
      pecFin,
      Paint()
        ..color = deepLayer ? const Color(0x883D84A8) : const Color(0xC64D92B4),
    );
    if (!deepLayer) {
      canvas.drawPath(
        pecFin,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85
          ..color = const Color(0x70082840),
      );
    }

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
        ..strokeWidth = deepLayer ? 1.15 : 1.55
        ..strokeCap = StrokeCap.round
        ..color = deepLayer ? const Color(0x52B4EAFA) : const Color(0xBCEEFAFF),
    );

    // Viền thân mềm hòa sắc đại dương (lớp sâu gần như không có viền đen gắt).
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = deepLayer ? 0.85 : 1.15
        ..color = deepLayer ? const Color(0x380B3B5C) : const Color(0xA407243A),
    );

    final eyeCenter = Offset(noseX - 11.5, waveY(0.11) - 1.6);
    if (deepLayer) {
      canvas.drawCircle(
        eyeCenter,
        2.1,
        Paint()..color = const Color(0x7A092C44),
      );
    } else {
      canvas.drawCircle(
        eyeCenter,
        3.0,
        Paint()..color = const Color(0xE8D8F2FF),
      );
      canvas.drawCircle(
        eyeCenter,
        1.85,
        Paint()..color = const Color(0xE6051A2C),
      );
      canvas.drawCircle(
        eyeCenter + const Offset(0.65, -0.65),
        0.80,
        Paint()..color = Colors.white,
      );
    }
  }
}

class _DemoSimulation {
  _DemoSimulation({
    required this.fishCount,
    required this.bubbleCount,
    required this.secondsPerRevolution,
    required math.Random rng,
  })  : _rng = rng,
        _angle = Float32List(fishCount),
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
        _fishSpooked = Uint8List(fishCount),
        _avoidX = Float32List(fishCount),
        _avoidY = Float32List(fishCount),
        _avoidVx = Float32List(fishCount),
        _avoidVy = Float32List(fishCount),
        _panicEnergy = Float32List(fishCount),
        _fishTurnBias = Float32List(fishCount),
        _fishSensitivity = Float32List(fishCount),
        _shockReacted = Uint8List(fishCount),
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
      final depth = fishCount <= 1 ? 1.0 : i / (fishCount - 1);
      _depth[i] = depth;

      final arm = i % 3;
      final along = rnd.nextDouble();
      final armAngle = arm * (math.pi * 2.0 / 3.0) +
          along * math.pi * 2.0 +
          (rnd.nextDouble() - 0.5) * 0.55;
      _angle[i] = armAngle % (math.pi * 2.0);

      // Giữ tâm đồng tử thông thoáng cho móc câu với rìa trong/ngoài nhấp nhô tự nhiên.
      final u = (rnd.nextDouble() + rnd.nextDouble()) * 0.5;
      final clusterRipple = math.sin(armAngle * 3.0 + arm * 1.4) * 0.032;
      _orbitR[i] = (0.39 + u * 0.62 + clusterRipple).clamp(0.38, 1.03);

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
      _fishTurnBias[i] = rnd.nextBool() ? 1.0 : -1.0;
      _fishSensitivity[i] = rnd.nextDouble();
    }
    for (var i = 0; i < bubbleCount; i++) {
      _bubbleX[i] = rnd.nextDouble();
      _bubbleY[i] = rnd.nextDouble();
      _bubbleSpeed[i] = 0.022 + rnd.nextDouble() * 0.036;
      _bubbleScale[i] = 0.024 + rnd.nextDouble() * 0.036;
      _bubblePhase[i] = rnd.nextDouble() * math.pi * 2.0;
      final o = i * 4;
      bubbleRects[o] = 0.0;
      bubbleRects[o + 1] = 0.0;
      bubbleRects[o + 2] = 128.0;
      bubbleRects[o + 3] = 128.0;
    }

    // 32 hạt bụi nước mảnh lấp lánh nhẹ trong luồng nắng (không vẽ bọt tròn phẳng).
    for (var i = 0; i < moteCount; i++) {
      moteX[i] = 0.10 + rnd.nextDouble() * 0.80;
      moteY[i] = 0.14 + rnd.nextDouble() * 0.72;
      _moteDriftX[i] = (rnd.nextDouble() - 0.5) * 0.010;
      _moteDriftY[i] = -0.006 + (rnd.nextDouble() - 0.5) * 0.010;
      _moteRadius[i] = 0.55 + rnd.nextDouble() * 0.90;
      _motePhase[i] = rnd.nextDouble() * math.pi * 2.0;
    }

    // 14 đốm phát quang sinh học (Pandora bioluminescence) thở chậm ẩn trong 2 góc rạn san hô tối.
    for (var i = 0; i < reefBioCount; i++) {
      final isLeft = i < 7;
      reefBioX[i] = isLeft
          ? 0.07 + rnd.nextDouble() * 0.21
          : 0.72 + rnd.nextDouble() * 0.20;
      reefBioY[i] = 0.72 + rnd.nextDouble() * 0.15;
      _reefBioPhase[i] = rnd.nextDouble() * math.pi * 2.0;
      _reefBioSize[i] = 0.85 + rnd.nextDouble() * 0.70;
      _reefBioCyan[i] = rnd.nextDouble();
    }

    // 28 hạt phù du phát quang sinh học phản ứng bừng sáng khi bịch rác hoặc cú chạm khuấy nước.
    for (var i = 0; i < bioPlanktonCount; i++) {
      bioX[i] = 0.12 + rnd.nextDouble() * 0.76;
      bioY[i] = 0.16 + rnd.nextDouble() * 0.68;
      _bioDriftX[i] = (rnd.nextDouble() - 0.5) * 0.014;
      _bioDriftY[i] = -0.007 + (rnd.nextDouble() - 0.5) * 0.012;
      _bioPhase[i] = rnd.nextDouble() * math.pi * 2.0;
      bioGlow[i] = 0.06;
    }

    // 14 bóng cá nhỏ ở xa bơi lững lờ xuôi dòng gần rạn san hô sâu (sống động thay vì cá nền tĩnh).
    for (var i = 0; i < bgFishCount; i++) {
      // Chia thành 3 tầng sâu tự nhiên rải đều 2 cánh trái/phải & sát đáy biển (hướng mũi phải để vây lưng xuôi chiều).
      final band = i % 3;
      final baseX =
          (i / bgFishCount) * 0.84 + 0.08 + (rnd.nextDouble() - 0.5) * 0.06;
      _bgFishX[i] = baseX.clamp(0.06, 0.94);
      _bgFishY[i] = switch (band) {
        0 => 0.72 + rnd.nextDouble() * 0.13, // sát rạn san hô đáy
        1 => 0.54 + rnd.nextDouble() * 0.15, // tầm trung xa 2 bên vòng cá
        _ => 0.34 + rnd.nextDouble() * 0.16, // vùng nước sáng phía trên
      };
      _bgFishVx[i] = 0.024 + rnd.nextDouble() * 0.024;
      _bgFishScale[i] = 0.052 + rnd.nextDouble() * 0.024;
      _bgFishSwim[i] = rnd.nextDouble() * 8.0;
      _bgFishBob[i] = rnd.nextDouble() * math.pi * 2.0;
    }

    // Khởi tạo sẵn source rect cố định cho 116 sprite khí quyển (32 hạt bụi + 14*2 san hô + 28*2 phù du)
    // để vẽ toàn bộ bằng 1 lệnh drawRawAtlas duy nhất (0 Gradient.radial mỗi frame).
    var slot = 0;
    for (var i = 0; i < moteCount; i++) {
      final o = slot * 4;
      atmoRects[o] = 128.0;
      atmoRects[o + 1] = 0.0;
      atmoRects[o + 2] = 256.0;
      atmoRects[o + 3] = 128.0;
      slot++;
    }
    for (var i = 0; i < reefBioCount; i++) {
      final oHalo = slot * 4;
      atmoRects[oHalo] = 0.0;
      atmoRects[oHalo + 1] = 0.0;
      atmoRects[oHalo + 2] = 128.0;
      atmoRects[oHalo + 3] = 128.0;
      slot++;
      final oCore = slot * 4;
      atmoRects[oCore] = 128.0;
      atmoRects[oCore + 1] = 0.0;
      atmoRects[oCore + 2] = 256.0;
      atmoRects[oCore + 3] = 128.0;
      slot++;
    }
    for (var i = 0; i < bioPlanktonCount; i++) {
      final oHalo = slot * 4;
      atmoRects[oHalo] = 0.0;
      atmoRects[oHalo + 1] = 0.0;
      atmoRects[oHalo + 2] = 128.0;
      atmoRects[oHalo + 3] = 128.0;
      slot++;
      final oCore = slot * 4;
      atmoRects[oCore] = 128.0;
      atmoRects[oCore + 1] = 0.0;
      atmoRects[oCore + 2] = 256.0;
      atmoRects[oCore + 3] = 128.0;
      slot++;
    }
  }

  static const double _anchorX = 144.0;
  static const double _anchorY = 64.0;
  static const int lineNodeCount = 10;
  static const int moteCount = 32;
  static const int reefBioCount = 14;
  static const int bioPlanktonCount = 28;
  static const int atmoSpriteCount =
      moteCount + reefBioCount * 2 + bioPlanktonCount * 2;
  static const int bgFishCount = 14;

  final math.Random _rng;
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
  final Uint8List _fishSpooked;
  final Float32List _avoidX;
  final Float32List _avoidY;
  final Float32List _avoidVx;
  final Float32List _avoidVy;
  final Float32List _panicEnergy;
  final Float32List _fishTurnBias;
  final Float32List _fishSensitivity;
  final Uint8List _shockReacted;

  final Float32List _bubbleX;
  final Float32List _bubbleY;
  final Float32List _bubbleSpeed;
  final Float32List _bubbleScale;
  final Float32List _bubblePhase;

  final Float32List moteX = Float32List(moteCount);
  final Float32List moteY = Float32List(moteCount);
  final Float32List _moteDriftX = Float32List(moteCount);
  final Float32List _moteDriftY = Float32List(moteCount);
  final Float32List _moteRadius = Float32List(moteCount);
  final Float32List _motePhase = Float32List(moteCount);

  final Float32List reefBioX = Float32List(reefBioCount);
  final Float32List reefBioY = Float32List(reefBioCount);
  final Float32List _reefBioPhase = Float32List(reefBioCount);
  final Float32List _reefBioSize = Float32List(reefBioCount);
  final Float32List _reefBioCyan = Float32List(reefBioCount);

  final Float32List bioX = Float32List(bioPlanktonCount);
  final Float32List bioY = Float32List(bioPlanktonCount);
  final Float32List _bioDriftX = Float32List(bioPlanktonCount);
  final Float32List _bioDriftY = Float32List(bioPlanktonCount);
  final Float32List _bioPhase = Float32List(bioPlanktonCount);
  final Float32List bioGlow = Float32List(bioPlanktonCount);

  final Float32List _bgFishX = Float32List(bgFishCount);
  final Float32List _bgFishY = Float32List(bgFishCount);
  final Float32List _bgFishVx = Float32List(bgFishCount);
  final Float32List _bgFishScale = Float32List(bgFishCount);
  final Float32List _bgFishSwim = Float32List(bgFishCount);
  final Float32List _bgFishBob = Float32List(bgFishCount);

  final Float32List bgFishTransforms = Float32List(bgFishCount * 4);
  final Float32List bgFishRects = Float32List(bgFishCount * 4);
  final Int32List bgFishColors = Int32List(bgFishCount);

  final Float32List atmoTransforms = Float32List(atmoSpriteCount * 4);
  final Float32List atmoRects = Float32List(atmoSpriteCount * 4);
  final Int32List atmoColors = Int32List(atmoSpriteCount);

  final Float32List fishTransforms;
  final Float32List fishRects;
  final Int32List fishColors;

  final Float32List bubbleTransforms;
  final Float32List bubbleRects;
  final Int32List bubbleColors;

  // Chuỗi Verlet 10 đốt cho dây câu cước mảnh trong dòng nước.
  final Float32List lineX = Float32List(lineNodeCount);
  final Float32List lineY = Float32List(lineNodeCount);
  final Float32List _linePrevX = Float32List(lineNodeCount);
  final Float32List _linePrevY = Float32List(lineNodeCount);

  bool _scattering = false;
  bool _fishInitialized = false;
  bool _bubblesInitialized = false;
  bool _physicsInitialized = false;
  double _settleBoost = 1.0;
  double _scatterElapsed = 0.0;
  double _tapX = 0.0;
  double _tapY = 0.0;
  double _time = 0.0;
  Size _lastFishSize = Size.zero;
  Size _lastBubbleSize = Size.zero;
  Size _lastPhysicsSize = Size.zero;
  final math.Random _scatterRandom = math.Random(715);

  // Vật lý thuyền nhỏ, lực kéo dây & xung kích thích đàn cá
  double boatX = 0.0;
  double boatY = 0.0;
  double _boatVelY = 0.0;
  double boatAngle = 0.0;
  double _boatAngularVel = 0.0;
  double _boatTugImpulse = 0.0;
  double hookAngle = 0.0;
  double hookAlpha = 1.0;
  double _snagPullX = 0.0;
  double _snagPullY = 0.0;
  double _prevHookTipX = 0.0;
  double _prevHookTipY = 0.0;
  double snagRipple = -1.0;
  double _snagShockX = 0.0;
  double _snagShockY = 0.0;
  double _snagWaveRadius = 0.0;
  double _bagFishBuffetX = 0.0;
  double _bagFishBuffetY = 0.0;
  double _bagFishTurbulence = 0.0;

  // Vật lý bịch nilon biến dạng mềm theo dòng chảy 2D
  bool trashActive = false;
  bool trashFromLeft = true;
  _DemoPhase trashPhase = _DemoPhase.idle;
  double trashProgress = 0.0;
  double bagX = 0.0;
  double bagY = 0.0;
  double bagVx = 0.0;
  double bagVy = 0.0;
  double bagAngle = 0.0;
  double bagOmega = 0.0;
  double bagAlpha = 0.0;
  double bagSkirtLagX = 0.0;
  double bagSkirtLagY = 0.0;
  double bagHandleLagX = 0.0;
  double bagHandleLagY = 0.0;
  double bagStretch = 1.0;
  double bagBillowPhase = 0.0;

  bool get isScattering => _scattering;
  double get scatterElapsed => _scatterElapsed;
  double get tapX => _tapX;
  double get tapY => _tapY;
  double get time => _time;

  double moteRadiusAt(int index) => _moteRadius[index];
  double motePhaseAt(int index) => _motePhase[index];
  double reefBioPhaseAt(int index) => _reefBioPhase[index];
  double reefBioSizeAt(int index) => _reefBioSize[index];
  double reefBioCyanAt(int index) => _reefBioCyan[index];
  double bioPhaseAt(int index) => _bioPhase[index];

  Offset get boatLineAnchor {
    final h = _lastPhysicsSize.height;
    final s = h > 0 ? (h / 202.0).clamp(0.65, 1.6) : 1.0;
    const localX = 5.4;
    const localY = 4.2;
    final ca = math.cos(boatAngle);
    final sa = math.sin(boatAngle);
    return Offset(
      boatX + (localX * ca - localY * sa) * s,
      boatY + (localX * sa + localY * ca) * s,
    );
  }

  double surfaceWaveDisplacement(double nx, double t, double scale) {
    final s1 = math.sin(nx * math.pi * 3.2 - t * 1.15);
    final s2 = math.sin(nx * math.pi * 6.2 + t * 1.65 + 0.9) * 0.55;
    final s3 = math.sin(nx * math.pi * 11.6 - t * 2.45 + 2.1) * 0.25;
    return (s1 + s2 + s3) * 2.1 * scale;
  }

  /// Trần mặt nước sáng phía trên tạo khoảng thở thanh thoát giữa mí mắt trên và vòng cá.
  double surfaceYAt(double x, Size size, double t) {
    final w = size.width;
    final h = size.height;
    final s = (h / 202.0).clamp(0.65, 1.6);
    final nx = (x / math.max(w, 1.0)).clamp(0.0, 1.0);
    final u = (nx - 0.5) * 2.0;
    final perspectiveArch = (0.124 + 0.034 * u * u) * h;
    return perspectiveArch + surfaceWaveDisplacement(nx, t, s);
  }

  void ensurePhysicsInitialized(Size size, {required Offset swirlCenter}) {
    if (size.isEmpty) return;
    if (!_physicsInitialized || _lastPhysicsSize != size) {
      _lastPhysicsSize = size;
      _initBoatAndChain(size, swirlCenter);
      _stepAtmosphereParticles(0.0, size, trashPhase);
      _physicsInitialized = true;
    }
  }

  void _initBoatAndChain(Size size, Offset swirlCenter) {
    final w = size.width;
    final h = size.height;
    final s = (h / 202.0).clamp(0.65, 1.6);
    final boatLen = w * 0.20;
    final halfLen = boatLen * 0.5;
    boatX = w * 0.486 + math.sin(_time * 0.42) * 4.5 * s;
    final yBow = surfaceYAt(boatX - halfLen, size, _time);
    final yStern = surfaceYAt(boatX + halfLen, size, _time);
    boatY = (yBow + yStern) * 0.5 - 0.3 * s;
    boatAngle =
        -0.068 + math.atan2(yStern - yBow, math.max(boatLen, 1.0)) * 0.95;
    _boatVelY = 0.0;
    _boatAngularVel = 0.0;

    final anchor = boatLineAnchor;
    final tipX = swirlCenter.dx * w;
    final tipY = swirlCenter.dy * h;
    for (var i = 0; i < lineNodeCount; i++) {
      final frac = i / (lineNodeCount - 1);
      final nx = anchor.dx + (tipX - anchor.dx) * frac;
      final ny = anchor.dy + (tipY - anchor.dy) * frac;
      lineX[i] = nx;
      lineY[i] = ny;
      _linePrevX[i] = nx;
      _linePrevY[i] = ny;
    }
    _prevHookTipX = lineX[lineNodeCount - 1];
    _prevHookTipY = lineY[lineNodeCount - 1];
    hookAngle = 0.0;
    hookAlpha = 1.0;
  }

  void _clearBagInteractionBuffers({bool clearDisplacement = true}) {
    _shockReacted.fillRange(0, fishCount, 0);
    _snagWaveRadius = 0.0;
    _bagFishBuffetX = 0.0;
    _bagFishBuffetY = 0.0;
    _bagFishTurbulence = 0.0;
    if (clearDisplacement) {
      _avoidX.fillRange(0, fishCount, 0.0);
      _avoidY.fillRange(0, fishCount, 0.0);
      _avoidVx.fillRange(0, fishCount, 0.0);
      _avoidVy.fillRange(0, fishCount, 0.0);
      _panicEnergy.fillRange(0, fishCount, 0.0);
    }
  }

  void startTrashEvent({
    required bool fromLeft,
    Size swirlSize = Size.zero,
    Offset swirlCenter = const Offset(0.506, 0.488),
  }) {
    trashActive = true;
    trashFromLeft = fromLeft;
    trashPhase = _DemoPhase.trashDriftIn;
    trashProgress = 0.0;
    snagRipple = -1.0;
    _fishSpooked.fillRange(0, fishCount, 0);
    _clearBagInteractionBuffers(clearDisplacement: true);

    final size = swirlSize.isEmpty ? _lastPhysicsSize : swirlSize;
    if (!size.isEmpty) {
      ensurePhysicsInitialized(size, swirlCenter: swirlCenter);
      final w = size.width;
      final h = size.height;
      final s = (h / 202.0).clamp(0.65, 1.6);
      final dir = fromLeft ? 1.0 : -1.0;
      bagX = fromLeft ? w * 0.05 : w * 0.95;
      bagY =
          swirlCenter.dy * h + (_rng.nextDouble() - 0.5) * 18.0 * s + 6.0 * s;
      bagVx = dir * 15.0 * s;
      bagVy = (_rng.nextDouble() - 0.5) * 4.0 * s;
      bagAngle = dir * 0.10;
      bagOmega = 0.0;
      bagAlpha = 0.0;
      bagSkirtLagX = -dir * 2.5 * s;
      bagSkirtLagY = 0.0;
      bagHandleLagX = -dir * 1.2 * s;
      bagHandleLagY = -1.0 * s;
      bagStretch = 1.0;
    }
  }

  void onTrashSnagStart(Size swirlSize) {
    final size = swirlSize.isEmpty ? _lastPhysicsSize : swirlSize;
    final h = size.height > 0 ? size.height : 202.0;
    final s = (h / 202.0).clamp(0.65, 1.6);
    final dir = trashFromLeft ? 1.0 : -1.0;
    _boatTugImpulse = 3.2 * s;
    _snagPullX = dir * 165.0 * s;
    _snagPullY = 90.0 * s;
    bagOmega += -dir * 1.4;
    snagRipple = 0.0;
    _snagWaveRadius = 0.0;
    _shockReacted.fillRange(0, fishCount, 0);
    _snagShockX = lineX[lineNodeCount - 1];
    _snagShockY = lineY[lineNodeCount - 1];
  }

  void setTrashTiming({required _DemoPhase phase, required double progress}) {
    trashActive = true;
    trashPhase = phase;
    trashProgress = progress;
  }

  void resetTrashToIdleHook([
    Size swirlSize = Size.zero,
    Offset swirlCenter = const Offset(0.506, 0.488),
  ]) {
    trashActive = false;
    trashPhase = _DemoPhase.idle;
    trashProgress = 0.0;
    bagAlpha = 0.0;
    bagVx = 0.0;
    bagVy = 0.0;
    bagOmega = 0.0;
    bagSkirtLagX = 0.0;
    bagSkirtLagY = 0.0;
    bagHandleLagX = 0.0;
    bagHandleLagY = 0.0;
    bagStretch = 1.0;
    hookAlpha = 1.0;
    _boatTugImpulse = 0.0;
    _snagPullX = 0.0;
    _snagPullY = 0.0;
    snagRipple = -1.0;
    _clearBagInteractionBuffers(clearDisplacement: false);

    final size = swirlSize.isEmpty ? _lastPhysicsSize : swirlSize;
    if (!size.isEmpty) {
      _initBoatAndChain(size, swirlCenter);
    }
  }

  void ensureFishInitialized(
    Size swirlSize, {
    required Offset swirlCenter,
    required Offset eyeCenter,
    required double eyeRadiusY,
    required double irisRadiusFactor,
    required bool clockwise,
  }) {
    if (fishCount == 0 || swirlSize.isEmpty) return;
    if (!_fishInitialized || _lastFishSize != swirlSize) {
      _lastFishSize = swirlSize;
      _stepBgFish(
        0.0,
        swirlSize,
        eyeCenter: eyeCenter,
        eyeRadiusY: eyeRadiusY,
      );
      _stepFish(
        0.0,
        swirlSize,
        swirlCenter: swirlCenter,
        eyeCenter: eyeCenter,
        eyeRadiusY: eyeRadiusY,
        irisRadiusFactor: irisRadiusFactor,
        clockwise: clockwise,
        trashPhase: trashPhase,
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
    _fishSpooked.fillRange(0, fishCount, 0);
    _clearBagInteractionBuffers(clearDisplacement: true);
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
      final speed =
          (78.0 + 107.0 * (1.0 - (dist / 320.0).clamp(0.0, 1.0))) * widthScale;
      _velX[i] = rxDir * speed;
      _velY[i] = ryDir * speed;
      _targetHeading[i] = math.atan2(_velY[i], _velX[i]);
    }
  }

  void resetFishToCircle({
    required Size swirlSize,
    required Offset swirlCenter,
    required Offset eyeCenter,
    required double eyeRadiusY,
    required double irisRadiusFactor,
    required bool clockwise,
  }) {
    _scattering = false;
    _scatterElapsed = 0.0;
    _settleBoost = 1.25;
    _fled.fillRange(0, fishCount, 0);
    _fishSpooked.fillRange(0, fishCount, 0);
    _clearBagInteractionBuffers(clearDisplacement: true);
    for (var i = 0; i < fishCount; i++) {
      _velX[i] = 0.0;
      _velY[i] = 0.0;
    }
    if (!swirlSize.isEmpty && fishCount > 0) {
      _lastFishSize = swirlSize;
      _stepFish(
        0.0,
        swirlSize,
        swirlCenter: swirlCenter,
        eyeCenter: eyeCenter,
        eyeRadiusY: eyeRadiusY,
        irisRadiusFactor: irisRadiusFactor,
        clockwise: clockwise,
        trashPhase: _DemoPhase.idle,
      );
      _fishInitialized = true;
    }
  }

  void resetAll({
    required Size swirlSize,
    required Offset swirlCenter,
    required Offset eyeCenter,
    required double eyeRadiusY,
    required double irisRadiusFactor,
    required bool clockwise,
  }) {
    resetTrashToIdleHook(swirlSize, swirlCenter);
    resetFishToCircle(
      swirlSize: swirlSize,
      swirlCenter: swirlCenter,
      eyeCenter: eyeCenter,
      eyeRadiusY: eyeRadiusY,
      irisRadiusFactor: irisRadiusFactor,
      clockwise: clockwise,
    );
  }

  void step(
    double dt, {
    required Size swirlSize,
    required Size boxSize,
    required Offset swirlCenter,
    required Offset eyeCenter,
    required double eyeRadiusY,
    required double irisRadiusFactor,
    required bool clockwise,
    required _DemoPhase trashPhase,
  }) {
    _time += dt;
    if (_settleBoost > 1.0) {
      _settleBoost = math.max(1.0, _settleBoost - 0.40 * dt);
    }
    if (!swirlSize.isEmpty) {
      ensurePhysicsInitialized(swirlSize, swirlCenter: swirlCenter);
      final substeps = trashActive && dt > 0.030 ? 2 : 1;
      final subDt = dt / substeps;
      for (var k = 0; k < substeps; k++) {
        _stepBoatAndLine(subDt, swirlSize, swirlCenter, trashPhase);
        _stepTrashBag(
          subDt,
          swirlSize,
          swirlCenter,
          trashPhase,
          irisRadiusFactor: irisRadiusFactor,
          clockwise: clockwise,
        );
      }
      _stepAtmosphereParticles(dt, swirlSize, trashPhase);
    }
    if (fishCount > 0 && !swirlSize.isEmpty) {
      _lastFishSize = swirlSize;
      _stepBgFish(
        dt,
        swirlSize,
        eyeCenter: eyeCenter,
        eyeRadiusY: eyeRadiusY,
      );
      _stepFish(
        dt,
        swirlSize,
        swirlCenter: swirlCenter,
        eyeCenter: eyeCenter,
        eyeRadiusY: eyeRadiusY,
        irisRadiusFactor: irisRadiusFactor,
        clockwise: clockwise,
        trashPhase: trashPhase,
      );
      _fishInitialized = true;
    }
    if (bubbleCount > 0 && !boxSize.isEmpty) {
      _lastBubbleSize = boxSize;
      _stepBubbles(dt, boxSize);
      _bubblesInitialized = true;
    }
  }

  void _stepAtmosphereParticles(double dt, Size swirlSize, _DemoPhase phase) {
    final w = math.max(swirlSize.width, 1.0);
    final h = math.max(swirlSize.height, 1.0);
    final s = (h / 202.0).clamp(0.65, 1.6);
    const invAtlasRadius = 1.0 / 48.0;

    var slot = 0;
    for (var i = 0; i < moteCount; i++) {
      var x = moteX[i] +
          (_moteDriftX[i] + math.sin(_time * 0.55 + _motePhase[i]) * 0.005) *
              dt;
      var y = moteY[i] + _moteDriftY[i] * dt;
      if (x < 0.08) x += 0.84;
      if (x > 0.92) x -= 0.84;
      if (y < 0.12) y += 0.76;
      if (y > 0.88) y -= 0.76;
      moteX[i] = x;
      moteY[i] = y;

      final sunBoost = (1.0 - (x - 0.62).abs() * 1.55).clamp(0.18, 1.0) *
          (1.0 - y * 0.48).clamp(0.28, 1.0);
      final twinkle = 0.40 + 0.60 * math.sin(_time * 2.1 + _motePhase[i]);
      final alpha = (0.30 * sunBoost * twinkle * 255.0).round().clamp(8, 82);
      final scale = _moteRadius[i] * s * 1.18 * invAtlasRadius;
      final o = slot * 4;
      atmoTransforms[o] = scale;
      atmoTransforms[o + 1] = 0.0;
      atmoTransforms[o + 2] = x * w - 64.0 * scale;
      atmoTransforms[o + 3] = y * h - 64.0 * scale;
      atmoColors[slot] = (alpha << 24) | 0xD8FAFF;
      slot++;
    }

    // 14 đốm phát quang sinh học rạn san hô (vẽ bằng drawRawAtlas, 0 Gradient.radial).
    for (var i = 0; i < reefBioCount; i++) {
      final bx = reefBioX[i] * w;
      final by = reefBioY[i] * h;
      final pulse =
          0.22 + 0.78 * (0.5 + 0.5 * math.sin(_time * 0.85 + _reefBioPhase[i]));
      final rCore = _reefBioSize[i] * s;
      final isSeafoam = _reefBioCyan[i] > 0.42;
      final rHalo = rCore * (3.6 + 1.4 * pulse);

      final haloScale = rHalo * invAtlasRadius;
      final oHalo = slot * 4;
      atmoTransforms[oHalo] = haloScale;
      atmoTransforms[oHalo + 1] = 0.0;
      atmoTransforms[oHalo + 2] = bx - 64.0 * haloScale;
      atmoTransforms[oHalo + 3] = by - 64.0 * haloScale;
      final haloAlpha =
          ((isSeafoam ? 0.28 : 0.26) * pulse * 255.0).round().clamp(0, 255);
      atmoColors[slot] = (haloAlpha << 24) | (isSeafoam ? 0x5EF8EC : 0x60C6FF);
      slot++;

      final coreScale = rCore * 0.82 * invAtlasRadius;
      final oCore = slot * 4;
      atmoTransforms[oCore] = coreScale;
      atmoTransforms[oCore + 1] = 0.0;
      atmoTransforms[oCore + 2] = bx - 64.0 * coreScale;
      atmoTransforms[oCore + 3] = by - 64.0 * coreScale;
      final coreAlpha =
          ((isSeafoam ? 0.62 : 0.58) * pulse * 255.0).round().clamp(0, 255);
      atmoColors[slot] = (coreAlpha << 24) | (isSeafoam ? 0xBAFFF8 : 0xB6E8FF);
      slot++;
    }

    // Phù du phát quang sinh học (Pandora plankton) tự bừng sáng nhẹ khi có nhiễu động nước.
    final bioDecay = math.exp(-1.15 * dt);
    final bagDisturb = trashActive &&
        bagAlpha > 0.08 &&
        (phase == _DemoPhase.trashDriftIn ||
            phase == _DemoPhase.trashSnag ||
            phase == _DemoPhase.trashReelUp);
    final disturbRadius = 62.0 * s;
    final disturbRadiusSq = disturbRadius * disturbRadius;
    final tapWaveR = _scattering ? (14.0 + _scatterElapsed * 150.0) * s : -1.0;

    for (var i = 0; i < bioPlanktonCount; i++) {
      var x = bioX[i] +
          (_bioDriftX[i] + math.sin(_time * 0.7 + _bioPhase[i]) * 0.006) * dt;
      var y = bioY[i] + _bioDriftY[i] * dt;
      if (x < 0.10) x += 0.80;
      if (x > 0.90) x -= 0.80;
      if (y < 0.14) y += 0.72;
      if (y > 0.86) y -= 0.72;
      bioX[i] = x;
      bioY[i] = y;

      var glow = 0.06 + (bioGlow[i] - 0.06) * bioDecay;
      final px = x * w;
      final py = y * h;

      if (bagDisturb) {
        final dx = px - bagX;
        final dy = py - bagY;
        final distSq = dx * dx + dy * dy;
        if (distSq < disturbRadiusSq) {
          final excite =
              (1.0 - math.sqrt(distSq) / disturbRadius).clamp(0.0, 1.0);
          glow = math.max(glow, 0.25 + 0.75 * excite);
        }
      }
      if (phase == _DemoPhase.trashSnag && _snagWaveRadius > 1.0) {
        final dx = px - _snagShockX;
        final dy = py - _snagShockY;
        final d = math.sqrt(dx * dx + dy * dy);
        if ((d - _snagWaveRadius).abs() < 22.0 * s) {
          glow = math.max(glow, 0.92);
        }
      }
      if (_scattering && tapWaveR > 0.0 && _scatterElapsed < 0.85) {
        final dx = px - _tapX;
        final dy = py - _tapY;
        final d = math.sqrt(dx * dx + dy * dy);
        if ((d - tapWaveR).abs() < 26.0 * s) {
          glow = math.max(glow, 0.95);
        }
      }
      glow = glow.clamp(0.05, 1.0);
      bioGlow[i] = glow;

      if (glow <= 0.08) {
        final oHalo = slot * 4;
        atmoTransforms[oHalo] = 0.0;
        atmoTransforms[oHalo + 1] = 0.0;
        atmoTransforms[oHalo + 2] = 0.0;
        atmoTransforms[oHalo + 3] = 0.0;
        atmoColors[slot] = 0;
        slot++;
        final oCore = slot * 4;
        atmoTransforms[oCore] = 0.0;
        atmoTransforms[oCore + 1] = 0.0;
        atmoTransforms[oCore + 2] = 0.0;
        atmoTransforms[oCore + 3] = 0.0;
        atmoColors[slot] = 0;
        slot++;
        continue;
      }

      final twinkle = 0.7 + 0.3 * math.sin(_time * 3.8 + _bioPhase[i]);
      final g = (glow * twinkle).clamp(0.0, 1.0);

      final haloScale = (2.6 + 3.4 * g) * s * invAtlasRadius;
      final oHalo = slot * 4;
      atmoTransforms[oHalo] = haloScale;
      atmoTransforms[oHalo + 1] = 0.0;
      atmoTransforms[oHalo + 2] = px - 64.0 * haloScale;
      atmoTransforms[oHalo + 3] = py - 64.0 * haloScale;
      atmoColors[slot] =
          ((0.42 * g * 255.0).round().clamp(0, 255) << 24) | 0x6EFCF4;
      slot++;

      final coreScale = (0.72 + 0.55 * g) * s * invAtlasRadius;
      final oCore = slot * 4;
      atmoTransforms[oCore] = coreScale;
      atmoTransforms[oCore + 1] = 0.0;
      atmoTransforms[oCore + 2] = px - 64.0 * coreScale;
      atmoTransforms[oCore + 3] = py - 64.0 * coreScale;
      atmoColors[slot] =
          ((0.75 * g * 255.0).round().clamp(0, 255) << 24) | 0xDEFFFC;
      slot++;
    }
  }

  void _stepBoatAndLine(
    double dt,
    Size size,
    Offset swirlCenter,
    _DemoPhase phase,
  ) {
    final w = size.width;
    final h = size.height;
    final s = (h / 202.0).clamp(0.65, 1.6);

    final boatLen = w * 0.20;
    final halfLen = boatLen * 0.5;
    boatX = w * 0.486 + math.sin(_time * 0.42) * 4.5 * s;
    final yBow = surfaceYAt(boatX - halfLen, size, _time);
    final yStern = surfaceYAt(boatX + halfLen, size, _time);
    final targetY = (yBow + yStern) * 0.5 - 0.3 * s;
    final targetAngle =
        -0.068 + math.atan2(yStern - yBow, math.max(boatLen, 1.0)) * 0.95;

    _boatTugImpulse *= math.exp(-3.2 * dt);
    _boatVelY +=
        ((targetY + _boatTugImpulse - boatY) * 28.0 - _boatVelY * 7.5) * dt;
    boatY += _boatVelY * dt;
    _boatAngularVel +=
        ((targetAngle - boatAngle) * 24.0 - _boatAngularVel * 6.2) * dt;
    boatAngle += _boatAngularVel * dt;

    final anchor = boatLineAnchor;
    final baseLen = math.max(10.0 * s, swirlCenter.dy * h - anchor.dy);
    var activeLen = baseLen;
    var reelT = 0.0;
    if (phase == _DemoPhase.trashReelUp) {
      reelT = Curves.easeInOutCubic.transform(trashProgress.clamp(0.0, 1.0));
      activeLen = baseLen * (1.0 - reelT * 0.86);
    } else if (phase == _DemoPhase.trashBlink) {
      reelT = 1.0;
      activeLen = baseLen * 0.14;
    }
    final segLen = activeLen / (lineNodeCount - 1);

    final isReeling =
        phase == _DemoPhase.trashReelUp || phase == _DemoPhase.trashBlink;
    final damping = math.exp(-(isReeling ? 6.4 : 4.2) * dt).clamp(0.70, 0.97);
    final dtSq = dt * dt;
    _snagPullX *= math.exp(-4.5 * dt);
    _snagPullY *= math.exp(-4.5 * dt);

    lineX[0] = anchor.dx;
    lineY[0] = anchor.dy;
    _linePrevX[0] = anchor.dx;
    _linePrevY[0] = anchor.dy;

    final minReelVy = -110.0 * s * dt;
    for (var i = 1; i < lineNodeCount; i++) {
      final curX = lineX[i];
      final curY = lineY[i];
      final vx = (curX - _linePrevX[i]) * damping;
      var vy = (curY - _linePrevY[i]) * damping;
      if (isReeling && vy < minReelVy) {
        vy = minReelVy;
      }
      _linePrevX[i] = curX;
      _linePrevY[i] = curY;

      final depthFrac = i / (lineNodeCount - 1);
      final flowScale = isReeling ? (0.35 * (1.0 - reelT * 0.6)) : 1.0;
      final currentAx = (math.sin(_time * 0.92 - depthFrac * 2.1) * 44.0 +
              math.cos(_time * 1.54 + depthFrac * 1.4) * 18.0) *
          s *
          flowScale;
      final gravityAy = (isReeling ? 260.0 : 220.0) * s;

      var ax = currentAx;
      var ay = gravityAy;
      if (isReeling) {
        ax += (anchor.dx - curX) * (8.0 + 16.0 * reelT);
      }
      if (i == lineNodeCount - 1 && phase == _DemoPhase.trashSnag) {
        ax += _snagPullX;
        ay += _snagPullY;
      }

      lineX[i] = curX + vx + ax * dtSq;
      var nextY = curY + vy + ay * dtSq;
      // Giữ mọi đốt dây câu luôn nằm dưới đáy thuyền, triệt tiêu quán tính vọt ngược qua mí mắt trên.
      final minNodeY = anchor.dy + segLen * i * 0.45;
      if (nextY < minNodeY) {
        nextY = minNodeY;
        if (_linePrevY[i] > minNodeY) _linePrevY[i] = minNodeY;
      }
      lineY[i] = nextY;
    }

    final constraintIters = isReeling || phase == _DemoPhase.trashSnag ? 6 : 4;
    for (var iter = 0; iter < constraintIters; iter++) {
      lineX[0] = anchor.dx;
      lineY[0] = anchor.dy;
      for (var i = 1; i < lineNodeCount; i++) {
        final dx = lineX[i] - lineX[i - 1];
        final dy = lineY[i] - lineY[i - 1];
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist < 1e-4) {
          lineY[i] = lineY[i - 1] + segLen;
          continue;
        }
        final diff = (dist - segLen) / dist;
        if (i == 1) {
          lineX[i] -= dx * diff;
          lineY[i] -= dy * diff;
        } else {
          final corrX = dx * diff * 0.5;
          final corrY = dy * diff * 0.5;
          lineX[i - 1] += corrX;
          lineY[i - 1] += corrY;
          lineX[i] -= corrX;
          lineY[i] -= corrY;
        }
        final floorY = math.max(
          anchor.dy + 1.0,
          lineY[i - 1] + segLen * 0.25,
        );
        if (lineY[i] < floorY) {
          lineY[i] = floorY;
        }
      }
    }

    if (isReeling) {
      for (var i = 1; i < lineNodeCount; i++) {
        final minNodeY = anchor.dy + segLen * i * 0.35;
        if (lineY[i] < minNodeY) lineY[i] = minNodeY;
        if (_linePrevY[i] < anchor.dy) _linePrevY[i] = lineY[i];
      }
    }

    final tipDx = lineX[lineNodeCount - 1] - lineX[lineNodeCount - 2];
    final tipDy = lineY[lineNodeCount - 1] - lineY[lineNodeCount - 2];
    final targetHookAngle = -math.atan2(tipDx, math.max(tipDy, 0.5)) * 0.85 +
        math.sin(_time * 1.4) * 0.04;
    hookAngle += (targetHookAngle - hookAngle) * (1.0 - math.exp(-10.0 * dt));
  }

  void _stepTrashBag(
    double dt,
    Size size,
    Offset swirlCenter,
    _DemoPhase phase, {
    required double irisRadiusFactor,
    required bool clockwise,
  }) {
    final h = size.height;
    final s = (h / 202.0).clamp(0.65, 1.6);
    bagBillowPhase += dt * (3.2 + _bagFishTurbulence * 3.0);

    final tipX = lineX[lineNodeCount - 1];
    final tipY = lineY[lineNodeCount - 1];
    final snagTargetX = tipX - math.sin(hookAngle) * 5.2 * s;
    final snagTargetY = tipY + math.cos(hookAngle) * 5.6 * s;

    final tipVx = (tipX - _prevHookTipX) / math.max(dt, 1e-3);
    final tipVy = (tipY - _prevHookTipY) / math.max(dt, 1e-3);
    _prevHookTipX = tipX;
    _prevHookTipY = tipY;

    if (!trashActive) {
      hookAlpha = 1.0;
      bagAlpha = 0.0;
      snagRipple = -1.0;
      final wakeDecay = math.exp(-4.5 * dt);
      _bagFishBuffetX *= wakeDecay;
      _bagFishBuffetY *= wakeDecay;
      _bagFishTurbulence *= wakeDecay;
      return;
    }

    switch (phase) {
      case _DemoPhase.trashDriftIn:
        hookAlpha = 1.0;
        final p = trashProgress.clamp(0.0, 1.0);
        bagAlpha = (p / 0.14).clamp(0.0, 1.0);
        snagRipple = -1.0;

        final toX = snagTargetX - bagX;
        final toY = snagTargetY - bagY;
        final remainingSec = math.max(0.25, (1.0 - p) * 7.2);
        final eddyVy =
            math.sin(_time * 1.45 + bagX * 0.025) * 10.5 * s * (1.0 - p * 0.65);

        final swDx = bagX - swirlCenter.dx * size.width;
        final swDy = bagY - swirlCenter.dy * h;
        final distC = math.sqrt(swDx * swDx + swDy * swDy);
        final rNorm = distC / math.max(h * irisRadiusFactor, 1.0);
        var vortexVx = 0.0;
        var vortexVy = 0.0;
        if (rNorm > 0.36 && rNorm < 1.12 && distC > 1.0) {
          final ringBand =
              math.sin(((rNorm - 0.36) / 0.76).clamp(0.0, 1.0) * math.pi);
          final ringFade = 1.0 - ((p - 0.58) / 0.36).clamp(0.0, 1.0);
          final swirlDir = clockwise ? 1.0 : -1.0;
          final tanX = -swirlDir * swDy / distC;
          final tanY = swirlDir * swDx / distC;
          final vortexSpeed = 19.0 * s * ringBand * ringFade;
          vortexVx = tanX * vortexSpeed + _bagFishBuffetX * ringFade;
          vortexVy = tanY * vortexSpeed + _bagFishBuffetY * ringFade;
          bagOmega += math.sin(_time * 6.4) * _bagFishTurbulence * 1.8 * dt;
        }

        final desiredVx = toX / remainingSec + vortexVx;
        final desiredVy = toY / remainingSec + eddyVy + vortexVy;

        final blend = (1.0 - math.exp(-2.8 * dt)).clamp(0.0, 1.0);
        bagVx += (desiredVx - bagVx) * blend;
        bagVy += (desiredVy - bagVy) * blend;
        final speed = math.sqrt(bagVx * bagVx + bagVy * bagVy);
        final dragFactor = math.exp(-(0.65 + 0.012 * speed) * dt);
        bagVx *= dragFactor;
        bagVy *= dragFactor;

        bagX += bagVx * dt;
        bagY += bagVy * dt;

        final targetTilt = (bagVy * 0.012 - bagVx * 0.008).clamp(-0.34, 0.34) +
            math.sin(_time * 1.65) * 0.09;
        bagOmega += ((targetTilt - bagAngle) * 14.0 - bagOmega * 5.2) * dt;
        bagAngle += bagOmega * dt;

        final lagLerp = 1.0 - math.exp(-6.5 * dt);
        bagSkirtLagX += (-bagVx * 0.16 - bagSkirtLagX) * lagLerp;
        bagSkirtLagY += (-bagVy * 0.16 + 1.2 * s - bagSkirtLagY) * lagLerp;
        bagHandleLagX += (-bagVx * 0.10 - bagHandleLagX) * lagLerp;
        bagHandleLagY += (-bagVy * 0.08 - bagHandleLagY) * lagLerp;
        final targetStretch =
            (1.0 + (speed / (180.0 * s)) * 0.14).clamp(0.92, 1.18);
        bagStretch += (targetStretch - bagStretch) * lagLerp;
        break;

      case _DemoPhase.trashSnag:
        hookAlpha = 1.0;
        bagAlpha = 1.0;
        snagRipple = trashProgress.clamp(0.0, 1.0);
        bagX = snagTargetX;
        bagY = snagTargetY + 4.2 * s;
        bagVx = tipVx;
        bagVy = tipVy;

        final springAlpha = 1.0 - math.exp(-7.0 * dt);
        final pendTarget = (-tipVx * 0.0045).clamp(-0.42, 0.42);
        bagOmega += ((pendTarget - bagAngle) * 22.0 - bagOmega * 4.2) * dt;
        bagAngle += bagOmega * dt;
        bagSkirtLagX += (-tipVx * 0.08 - bagSkirtLagX) * springAlpha;
        bagSkirtLagY += (2.8 * s - bagSkirtLagY) * springAlpha;
        bagHandleLagX *= math.exp(-8.0 * dt);
        bagHandleLagY *= math.exp(-8.0 * dt);
        bagStretch += (1.10 - bagStretch) * springAlpha;
        break;

      case _DemoPhase.trashReelUp:
        snagRipple = -1.0;
        final p = trashProgress.clamp(0.0, 1.0);
        // Mờ tan êm dưới bóng đáy thuyền ngay trong lòng mắt (không vượt quá mặt nước/mí trên).
        final exitFade = p > 0.56 ? (1.0 - (p - 0.56) / 0.30) : 1.0;
        bagAlpha = exitFade.clamp(0.0, 1.0);
        hookAlpha = p > 0.72 ? (1.0 - (p - 0.72) / 0.20).clamp(0.0, 1.0) : 1.0;

        bagX = snagTargetX;
        bagY = math.max(boatY + 5.5 * s, snagTargetY + 4.8 * s);
        bagVx = tipVx;
        bagVy = tipVy;

        final lagAlpha = 1.0 - math.exp(-8.5 * dt);
        final pendTarget =
            (-tipVx * 0.004 + math.sin(_time * 4.8) * 0.05).clamp(-0.35, 0.35);
        bagOmega += ((pendTarget - bagAngle) * 24.0 - bagOmega * 5.0) * dt;
        bagAngle += bagOmega * dt;

        final upwardSpeed = (-tipVy).clamp(0.0, 180.0 * s);
        final targetLagY =
            (2.6 * s + upwardSpeed * 0.045).clamp(1.5 * s, 7.2 * s);
        bagSkirtLagX += (-tipVx * 0.06 - bagSkirtLagX) * lagAlpha;
        bagSkirtLagY += (targetLagY - bagSkirtLagY) * lagAlpha;
        bagHandleLagX += (-tipVx * 0.04 - bagHandleLagX) * lagAlpha;
        bagHandleLagY += (-1.2 * s - bagHandleLagY) * lagAlpha;
        final targetStretch =
            (1.08 + (upwardSpeed / (90.0 * s)) * 0.22).clamp(1.04, 1.32);
        bagStretch += (targetStretch - bagStretch) * lagAlpha;
        break;

      case _DemoPhase.trashBlink:
        snagRipple = -1.0;
        hookAlpha = 0.0;
        bagAlpha = 0.0;
        break;

      case _DemoPhase.idle:
      case _DemoPhase.idleBlink:
      case _DemoPhase.scatterDelay:
      case _DemoPhase.scatterBlink:
        snagRipple = -1.0;
        hookAlpha = 1.0;
        bagAlpha = 0.0;
        break;
    }

    final wakeDecay = math.exp(-4.5 * dt);
    _bagFishBuffetX *= wakeDecay;
    _bagFishBuffetY *= wakeDecay;
    _bagFishTurbulence *= wakeDecay;
  }

  void _stepFish(
    double dt,
    Size size, {
    required Offset swirlCenter,
    required Offset eyeCenter,
    required double eyeRadiusY,
    required double irisRadiusFactor,
    required bool clockwise,
    required _DemoPhase trashPhase,
  }) {
    if (_scattering) _scatterElapsed += dt;
    final w = size.width;
    final h = size.height;
    final s = (h / 202.0).clamp(0.65, 1.6);
    final cx = swirlCenter.dx * w;
    final cy = swirlCenter.dy * h;
    final rCircle = h * irisRadiusFactor;
    final widthScale = (w / 360.0).clamp(0.75, 1.35);
    final damping = (1.0 - 0.90 * dt).clamp(0.0, 1.0);
    final fleeDamping = math.exp(-1.10 * dt).clamp(0.0, 1.0);
    final dir = clockwise ? 1.0 : -1.0;
    final turnT = _scattering ? (_scatterElapsed / 0.10).clamp(0.0, 1.0) : 1.0;

    final eyeCx = eyeCenter.dx * w;
    final eyeCy = eyeCenter.dy * h;
    final eyeB = eyeRadiusY * h;
    final topY = eyeCy - _DemoBlinkPainter._openUpper * eyeB;
    final bottomY = eyeCy + _DemoBlinkPainter._openLower * eyeB;
    final meetY = topY + _DemoBlinkPainter._upperShare * (bottomY - topY);
    final cornerY = meetY - _DemoBlinkPainter._closedBow * eyeB;
    final eyeHw = w * _DemoBlinkPainter._halfWidthFactor;
    final lidFadeBand = math.max(14.0, eyeB * 0.24);
    final sideFadeBand = math.max(20.0, w * 0.07);
    final eyeRx = w * 0.46;
    final eyeRy = eyeB * 1.22;

    if (trashPhase == _DemoPhase.trashSnag) {
      _snagWaveRadius += rCircle * 2.35 * dt;
    }

    final anchor = boatLineAnchor;
    final bagInteract = trashActive &&
        bagAlpha > 0.05 &&
        (trashPhase == _DemoPhase.trashDriftIn ||
            trashPhase == _DemoPhase.trashSnag);
    final leadX = bagX + bagVx * 0.22;
    final leadY = bagY + bagVy * 0.22;
    final senseRadius = 58.0 * s;
    final coreRadius = 25.0 * s;
    final hardRadius = 21.0 * s;
    final halfPiDir = clockwise ? math.pi * 0.5 : -math.pi * 0.5;
    final idleDrag = math.exp(-3.3 * dt);
    final nearBagDrag = math.exp(-2.8 * dt);
    final fleeTurnAlpha = (1.0 - math.exp(-12.5 * dt)).clamp(0.0, 1.0);
    final idleTurnAlpha = (1.0 - math.exp(-8.5 * dt)).clamp(0.0, 1.0);
    final invW = 1.0 / math.max(w, 1.0);
    final invH = 1.0 / math.max(h, 1.0);
    final invRCircle = 1.0 / math.max(rCircle, 1.0);

    var buffetAccX = 0.0;
    var buffetAccY = 0.0;
    var turbAcc = 0.0;

    for (var i = 0; i < fishCount; i++) {
      final o = i * 4;
      final inFlight = _scattering || _fishSpooked[i] == 1;
      if (inFlight && _fled[i] == 1) {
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
      double swimRateMult = 1.0;
      double shockGlint = 0.0;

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
        swimRateMult = 1.85;
      } else if (_fishSpooked[i] == 1) {
        _velX[i] *= fleeDamping;
        _velY[i] *= fleeDamping;
        px = _curX[i] + _velX[i] * dt;
        py = _curY[i] + _velY[i] * dt;
        _targetHeading[i] = math.atan2(_velY[i], _velX[i]);
        final diff = math.atan2(
          math.sin(_targetHeading[i] - _curHeading[i]),
          math.cos(_targetHeading[i] - _curHeading[i]),
        );
        heading = _curHeading[i] + diff * fleeTurnAlpha;
        swimRateMult = 2.15;
        shockGlint = 0.20;
      } else {
        var ang = _angle[i] + dir * _angSpeed[i] * _settleBoost * dt;
        ang %= math.pi * 2.0;
        if (ang < 0) ang += math.pi * 2.0;
        _angle[i] = ang;

        final bob = math.sin(_time * 1.15 + _radialBobPhase[i]) * 0.016;
        var radiusNorm = (_orbitR[i] + bob).clamp(0.37, 1.04);
        if (trashPhase == _DemoPhase.trashReelUp) {
          radiusNorm = (radiusNorm + 0.05 * trashProgress).clamp(0.37, 1.08);
        }

        final r = rCircle * radiusNorm;
        final ca = math.cos(ang);
        final sa = math.sin(ang);
        final baseX = cx + ca * r;
        final baseY = cy + sa * r;
        final orbitalHeading = ang + halfPiDir;
        final hasAvoidState = _avoidX[i] != 0.0 ||
            _avoidY[i] != 0.0 ||
            _avoidVx[i] != 0.0 ||
            _avoidVy[i] != 0.0 ||
            _panicEnergy[i] != 0.0;

        if (!bagInteract &&
            trashPhase != _DemoPhase.trashSnag &&
            trashPhase != _DemoPhase.trashReelUp &&
            !hasAvoidState) {
          // Fast path cho 95% thời gian bơi quỹ đạo bình thường: 0 sqrt/atan2/exp.
          px = baseX;
          py = baseY;
          heading = orbitalHeading;
        } else {
          final orbSpeed = r * dir * _angSpeed[i] * _settleBoost;
          final orbVx = -sa * orbSpeed;
          final orbVy = ca * orbSpeed;

          final curPx = baseX + _avoidX[i];
          final curPy = baseY + _avoidY[i];
          var nearBag = false;

          // A. Né dòng chảy liên tục tích phân vận tốc quanh bịch rác.
          if (bagInteract) {
            final dx = curPx - bagX;
            final dy = curPy - bagY;
            final dist = math.sqrt(dx * dx + dy * dy);
            final ldx = curPx - leadX;
            final ldy = curPy - leadY;
            final leadDist = math.sqrt(ldx * ldx + ldy * ldy);
            final effDist = math.min(dist, leadDist);

            if (effDist < senseRadius) {
              nearBag = true;
              final safeDist = math.max(dist, 0.5);
              final nx = dx / safeDist;
              final ny = dy / safeDist;
              final prox =
                  ((senseRadius - effDist) / senseRadius).clamp(0.0, 1.0);
              final corePush =
                  dist < coreRadius ? (coreRadius - dist) / coreRadius : 0.0;

              final perpX = -ny;
              final perpY = nx;
              final dotSide = perpX * orbVx + perpY * orbVy;
              final sideSign = dotSide.abs() < 2.0
                  ? _fishTurnBias[i]
                  : (dotSide >= 0.0 ? 1.0 : -1.0);
              final flowX = perpX * sideSign;
              final flowY = perpY * sideSign;

              final radialAccel = (prox * prox * 165.0 + corePush * 360.0) * s;
              final tangentialAccel = prox * (1.0 - 0.3 * corePush) * 110.0 * s;
              _avoidVx[i] += (nx * radialAccel + flowX * tangentialAccel) * dt;
              _avoidVy[i] += (ny * radialAccel + flowY * tangentialAccel) * dt;

              _panicEnergy[i] = math.max(
                _panicEnergy[i],
                (prox * 0.55 + corePush * 0.35).clamp(0.0, 0.85),
              );
              buffetAccX += (-nx * 0.45 * s + orbVx * 0.010) * prox;
              buffetAccY += (-ny * 0.45 * s + orbVy * 0.010) * prox;
              turbAcc += prox * 0.055;
            }
          }

          // B. Sóng chấn động lan tỏa theo khoảng cách khi bịch rác mắc câu.
          if (trashPhase == _DemoPhase.trashSnag && _shockReacted[i] == 0) {
            final sx = curPx - _snagShockX;
            final sy = curPy - _snagShockY;
            final sDist = math.sqrt(sx * sx + sy * sy);
            final triggerR = sDist * (0.88 + 0.24 * _fishSensitivity[i]);
            if (_snagWaveRadius >= triggerR) {
              _shockReacted[i] = 1;
              final proxShock = (1.18 - sDist / math.max(rCircle * 1.25, 1.0))
                  .clamp(0.22, 1.0);
              final imp = (62.0 + 78.0 * proxShock) * s;
              final safeSDist = math.max(sDist, 1.0);
              _avoidVx[i] += (sx / safeSDist) * imp;
              _avoidVy[i] += (sy / safeSDist) * imp;
              _panicEnergy[i] = math.max(
                _panicEnergy[i],
                (0.55 + 0.45 * proxShock).clamp(0.0, 1.0),
              );
            }
          }

          // C. Tích phân độ dạt & hồi về quỹ đạo mượt sau khi bịch rác đi qua.
          final springK = nearBag ? 0.55 : 2.4;
          final drag = nearBag ? nearBagDrag : idleDrag;
          _avoidVx[i] = (_avoidVx[i] - _avoidX[i] * springK * dt) * drag;
          _avoidVy[i] = (_avoidVy[i] - _avoidY[i] * springK * dt) * drag;
          _avoidX[i] += _avoidVx[i] * dt;
          _avoidY[i] += _avoidVy[i] * dt;

          if (!nearBag &&
              _avoidX[i].abs() < 0.05 &&
              _avoidY[i].abs() < 0.05 &&
              _avoidVx[i].abs() < 0.05 &&
              _avoidVy[i].abs() < 0.05) {
            _avoidX[i] = 0.0;
            _avoidY[i] = 0.0;
            _avoidVx[i] = 0.0;
            _avoidVy[i] = 0.0;
          }

          if (bagInteract) {
            final adx = (baseX + _avoidX[i]) - bagX;
            final ady = (baseY + _avoidY[i]) - bagY;
            final distAfter = math.sqrt(adx * adx + ady * ady);
            if (distAfter < hardRadius && distAfter > 1e-3) {
              final pushOut = hardRadius - distAfter;
              _avoidX[i] += (adx / distAfter) * pushOut;
              _avoidY[i] += (ady / distAfter) * pushOut;
            }
          }

          final maxOffset = rCircle * 0.58;
          final offSq = _avoidX[i] * _avoidX[i] + _avoidY[i] * _avoidY[i];
          if (offSq > maxOffset * maxOffset) {
            final k = maxOffset / math.sqrt(offSq);
            _avoidX[i] *= k;
            _avoidY[i] *= k;
          }

          px = baseX + _avoidX[i];
          py = baseY + _avoidY[i];

          final totalVx = orbVx + _avoidVx[i];
          final totalVy = orbVy + _avoidVy[i];
          final desiredHeading = (totalVx * totalVx + totalVy * totalVy) > 0.25
              ? math.atan2(totalVy, totalVx)
              : orbitalHeading;
          if (!_fishInitialized || dt <= 0.0) {
            heading = desiredHeading;
          } else {
            final turnAlpha = _panicEnergy[i] > 0.0
                ? (1.0 - math.exp(-(8.5 + 6.5 * _panicEnergy[i]) * dt))
                    .clamp(0.0, 1.0)
                : idleTurnAlpha;
            final hDiff = math.atan2(
              math.sin(desiredHeading - _curHeading[i]),
              math.cos(desiredHeading - _curHeading[i]),
            );
            heading = _curHeading[i] + hDiff * turnAlpha;
          }

          _panicEnergy[i] = math.max(0.0, _panicEnergy[i] - 0.85 * dt);
          swimRateMult = 1.0 + 1.35 * _panicEnergy[i];
          shockGlint = 0.28 * _panicEnergy[i];

          // D. Tách luồng trái/phải & hiệu ứng domino giật mình khi bịch rác bị kéo vụt lên.
          if (trashPhase == _DemoPhase.trashReelUp) {
            final dxBag = px - bagX;
            final dyBag = py - bagY;
            final distBag = math.sqrt(dxBag * dxBag + dyBag * dyBag);
            final segDx = bagX - anchor.dx;
            final segDy = bagY - anchor.dy;
            final segLenSq = segDx * segDx + segDy * segDy;
            final proj = segLenSq > 1.0
                ? (((px - anchor.dx) * segDx + (py - anchor.dy) * segDy) /
                        segLenSq)
                    .clamp(0.0, 1.0)
                : 0.0;
            final closestX = anchor.dx + proj * segDx;
            final closestY = anchor.dy + proj * segDy;
            final dxLine = px - closestX;
            final dyLine = py - closestY;
            final distLine = math.sqrt(dxLine * dxLine + dyLine * dyLine);

            var angFromTop = (ang + math.pi * 0.5) % (math.pi * 2.0);
            if (angFromTop > math.pi) {
              angFromTop = math.pi * 2.0 - angFromTop;
            }
            final waveSpan = ((trashProgress - 0.18) / 0.65).clamp(0.0, 1.0) *
                math.pi *
                0.90;
            final bagTriggerR =
                (44.0 + trashProgress * 58.0 - _fishSensitivity[i] * 18.0) * s;
            final lineTriggerR =
                (28.0 + trashProgress * 36.0 - _fishSensitivity[i] * 14.0) * s;
            final dominoHit = trashProgress > 0.22 &&
                angFromTop < waveSpan &&
                _fishSensitivity[i] < 0.72;

            if (distBag < bagTriggerR || distLine < lineTriggerR || dominoHit) {
              _fishSpooked[i] = 1;
              _startHeading[i] = heading;
              final sideSign = px >= bagX ? 1.0 : -1.0;
              final rxOut = ca;
              final ryOut = sa;
              final rawEx = sideSign * 0.85 + rxOut * 0.65;
              final rawEy = 0.25 + ryOut * 0.55;
              final exLen =
                  math.max(math.sqrt(rawEx * rawEx + rawEy * rawEy), 1e-3);
              final nx = rawEx / exLen;
              final ny = rawEy / exLen;
              final spread = _scatterRandom.nextDouble() * 0.70 - 0.35;
              final cs = math.cos(spread);
              final sn = math.sin(spread);
              final escX = nx * cs - ny * sn;
              final escY = nx * sn + ny * cs;
              final speed =
                  (105.0 + _scatterRandom.nextDouble() * 90.0) * widthScale;
              _velX[i] = totalVx * 0.25 + escX * speed;
              _velY[i] = totalVy * 0.25 + escY * speed;
              _targetHeading[i] = math.atan2(_velY[i], _velX[i]);
              _panicEnergy[i] = 1.0;
              swimRateMult = 2.15;
              shockGlint = 0.20;
            }
          }
        }
      }

      if (_scattering || _fishSpooked[i] == 1) {
        final u = ((px - eyeCx) / math.max(eyeHw, 1.0)).clamp(-1.0, 1.0);
        final arch = (1.0 - 0.85 * u * u).clamp(0.0, 1.0);
        final upperRimY = cornerY + (topY - cornerY) * arch;
        final lowerRimY = cornerY + (bottomY - cornerY) * arch;
        final lidDist = math.min(py - upperRimY, lowerRimY - py);
        final lidFade = (lidDist / lidFadeBand).clamp(0.0, 1.0);

        final sideDist = math.min(px, w - px);
        final sideFade = (sideDist / sideFadeBand).clamp(0.0, 1.0);

        final ex = (px - eyeCx) / math.max(eyeRx, 1.0);
        final ey = (py - eyeCy) / math.max(eyeRy, 1.0);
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
      }

      _curX[i] = px;
      _curY[i] = py;
      _curHeading[i] = heading;

      var phase = _swimPhase[i] + _swimFreq[i] * swimRateMult * dt;
      if (phase >= 8.0) phase %= 8.0;
      _swimPhase[i] = phase;
      final frame = phase.floor() & 7;

      final depth = _depth[i];
      final isDeepLayer = depth < 0.48;
      final nx = ((px - cx) * invRCircle).clamp(-1.0, 1.0);
      final ny = ((py - cy) * invRCircle).clamp(-1.0, 1.0);
      final sun = (0.40 + 0.40 * nx - 0.36 * ny).clamp(0.0, 1.0);

      // Sunbeam Subsurface Bloom tối ưu không dùng atan2/sqrt: bỏ qua nửa trái ngoài nón nắng.
      final fxNorm = px * invW;
      final fyNorm = py * invH;
      var beamBloom = 0.0;
      final dsy = fyNorm - 0.055;
      if (dsy > 0.02) {
        final dsx = (fxNorm - 0.695) * 1.778;
        final absX = dsx.abs();
        if (absX < dsy * 0.72) {
          final relAngle = -dsx / dsy;
          final beamAlign =
              (1.0 - (relAngle + 0.0108).abs() * 1.613).clamp(0.0, 1.0);
          if (beamAlign > 0.0) {
            final sunDist =
                dsy >= absX ? dsy + 0.414 * absX : absX + 0.414 * dsy;
            final beamShaft = 0.62 +
                0.38 * math.sin((1.5708 + relAngle) * 16.0 + _time * 0.85);
            beamBloom = beamAlign *
                beamAlign *
                beamShaft *
                (1.0 - sunDist * 0.72).clamp(0.22, 1.0);
          }
        }
      }
      final shadowDip = ((0.46 - fxNorm) * 1.4).clamp(0.0, 0.28);

      final glint =
          (math.sin(_time * 2.4 + _shimmerPhase[i] + _angle[i] * 2.0) + 1.0) *
              0.5;
      final light = (depth * 0.48 +
              sun * 0.28 +
              glint * 0.12 +
              beamBloom * 0.42 +
              shockGlint -
              shadowDip)
          .clamp(0.0, 1.0);

      final outerSoft = _orbitR[i] > 0.92
          ? (1.0 - (_orbitR[i] - 0.92) / 0.22).clamp(0.68, 1.0)
          : 1.0;
      final innerSoft = _orbitR[i] < 0.44
          ? (0.78 + ((_orbitR[i] - 0.38) / 0.06).clamp(0.0, 1.0) * 0.22)
          : 1.0;
      final edgeSoft = outerSoft * innerSoft;

      // Chiều sâu nước: lớp cá sâu hòa vào sắc xanh đại dương dịu mắt, lớp gần sắc & ánh bạc.
      final baseAlpha = isDeepLayer
          ? (122 + 54 * (depth / 0.48) + 26 * sun + 24 * beamBloom)
          : (192 +
              52 * ((depth - 0.48) / 0.52) * 0.72 +
              16 * sun +
              18 * beamBloom);
      final alpha = (baseAlpha * edgeSoft * rimFade).round().clamp(0, 255);
      final red = isDeepLayer
          ? (78 + 106 * light).round().clamp(78, 226)
          : (108 + 147 * light).round().clamp(108, 255);
      final green = isDeepLayer
          ? (154 + 80 * light).round().clamp(154, 242)
          : (170 + 85 * light).round().clamp(170, 255);
      final blue = isDeepLayer
          ? (202 + 50 * light).round().clamp(202, 255)
          : (208 + 47 * light).round().clamp(208, 255);
      fishColors[i] = (alpha << 24) | (red << 16) | (green << 8) | blue;

      final shrinkAtRim = inFlight ? (0.78 + 0.22 * rimFade) : 1.0;
      final scale = _sizeScale[i] * widthScale * shrinkAtRim;
      final scos = math.cos(heading) * scale;
      final ssin = math.sin(heading) * scale;
      fishTransforms[o] = scos;
      fishTransforms[o + 1] = ssin;
      fishTransforms[o + 2] = px - scos * _anchorX + ssin * _anchorY;
      fishTransforms[o + 3] = py - ssin * _anchorX - scos * _anchorY;

      final left = frame * 256.0;
      final rowTop = isDeepLayer ? 128.0 : 0.0;
      fishRects[o] = left;
      fishRects[o + 1] = rowTop;
      fishRects[o + 2] = left + 256.0;
      fishRects[o + 3] = rowTop + 128.0;
    }

    if (bagInteract && dt > 0.0) {
      final wakeBlend = (1.0 - math.exp(-7.0 * dt)).clamp(0.0, 1.0);
      final maxBuffet = 22.0 * s;
      _bagFishBuffetX +=
          (buffetAccX.clamp(-maxBuffet, maxBuffet) - _bagFishBuffetX) *
              wakeBlend;
      _bagFishBuffetY +=
          (buffetAccY.clamp(-maxBuffet, maxBuffet) - _bagFishBuffetY) *
              wakeBlend;
      _bagFishTurbulence +=
          (turbAcc.clamp(0.0, 1.4) - _bagFishTurbulence) * wakeBlend;
    }
  }

  /// Bước di chuyển cho 14 bóng cá nền sâu ở xa (ngoài vòng tròn) bơi lững lờ xuôi dòng
  /// qua rạn san hô và luồng nắng, tạo chiều sâu đại dương sống động hoàn toàn.
  void _stepBgFish(
    double dt,
    Size size, {
    required Offset eyeCenter,
    required double eyeRadiusY,
  }) {
    final w = size.width;
    final h = size.height;
    final widthScale = (w / 360.0).clamp(0.75, 1.35);
    final eyeCx = eyeCenter.dx * w;
    final eyeCy = eyeCenter.dy * h;
    final eyeRx = w * 0.46;
    final eyeRy = eyeRadiusY * h * 1.18;

    for (var i = 0; i < bgFishCount; i++) {
      var nx = _bgFishX[i] + _bgFishVx[i] * dt;
      if (nx > 1.06) nx -= 1.12;
      if (nx < -0.06) nx += 1.12;
      _bgFishX[i] = nx;

      final bobFreq = 0.72 + (i % 3) * 0.16;
      final bobOffset = math.sin(_time * bobFreq + _bgFishBob[i]) * 0.018;
      final bobDeriv =
          math.cos(_time * bobFreq + _bgFishBob[i]) * 0.018 * bobFreq;
      final ny = (_bgFishY[i] + bobOffset).clamp(0.24, 0.88);
      final px = nx * w;
      final py = ny * h;

      // Tính góc bơi mềm theo đường lượn dọc (luôn hướng sang phải nên vây lưng tự nhiên).
      final vxPx = _bgFishVx[i] * w;
      final vyPx = bobDeriv * h;
      final heading = math.atan2(vyPx, math.max(vxPx, 1.0)).clamp(-0.24, 0.24);

      var swim = _bgFishSwim[i] + (5.2 + (i % 4) * 0.45) * dt;
      if (swim >= 8.0) swim %= 8.0;
      _bgFishSwim[i] = swim;
      final frame = swim.floor() & 7;

      // Mờ êm ở 2 khóe mắt và viền elip để không lộ điểm xuất hiện/biến mất.
      final ex = (px - eyeCx) / math.max(eyeRx, 1.0);
      final ey = (py - eyeCy) / math.max(eyeRy, 1.0);
      final eDist = math.sqrt(ex * ex + ey * ey);
      final ellipseFade = ((1.0 - eDist) / 0.24).clamp(0.0, 1.0);
      final edgeXFade = (math.min(nx, 1.0 - nx) / 0.12).clamp(0.0, 1.0);
      final fade = ellipseFade * edgeXFade;

      final o = i * 4;
      if (fade <= 0.01) {
        bgFishTransforms[o] = 0.0;
        bgFishTransforms[o + 1] = 0.0;
        bgFishTransforms[o + 2] = 0.0;
        bgFishTransforms[o + 3] = 0.0;
        bgFishColors[i] = 0;
        continue;
      }

      // Cá đi qua vùng nắng sáng bên phải mang sắc bóng ngược nắng rõ nét hơn, bên trái dịu sáng xanh nước sâu.
      final rightSun = ((nx - 0.38) / 0.44).clamp(0.0, 1.0);
      final alpha = ((165 + 65 * rightSun) * fade).round().clamp(0, 236);
      final red = (82 - 64 * rightSun).round().clamp(14, 92);
      final green = (168 - 98 * rightSun).round().clamp(62, 182);
      final blue = (212 - 102 * rightSun).round().clamp(100, 224);
      bgFishColors[i] = (alpha << 24) | (red << 16) | (green << 8) | blue;

      final scale = _bgFishScale[i] * widthScale;
      final scos = math.cos(heading) * scale;
      final ssin = math.sin(heading) * scale;
      bgFishTransforms[o] = scos;
      bgFishTransforms[o + 1] = ssin;
      bgFishTransforms[o + 2] = px - scos * _anchorX + ssin * _anchorY;
      bgFishTransforms[o + 3] = py - ssin * _anchorX - scos * _anchorY;

      final left = frame * 256.0;
      bgFishRects[o] = left;
      bgFishRects[o + 1] = 128.0;
      bgFishRects[o + 2] = left + 256.0;
      bgFishRects[o + 3] = 256.0;
    }
  }

  void _stepBubbles(double dt, Size boxSize) {
    final w = boxSize.width;
    final h = boxSize.height;
    for (var i = 0; i < bubbleCount; i++) {
      var y = _bubbleY[i] - _bubbleSpeed[i] * dt;
      if (y < 0.40) y += 0.64;
      _bubbleY[i] = y;
      final px = _bubbleX[i] * w + math.sin(_time * 0.9 + _bubblePhase[i]) * 7;
      final py = y * h;
      final scale = _bubbleScale[i];
      final o = i * 4;
      bubbleTransforms[o] = scale;
      bubbleTransforms[o + 1] = 0.0;
      bubbleTransforms[o + 2] = px - 64.0 * scale;
      bubbleTransforms[o + 3] = py - 64.0 * scale;

      // Chỉ lấp lánh dịu ở nền tối bên dưới mí mắt, không tạo bọt tròn phẳng trong lòng mắt.
      final belowEyeFade = ((y - 0.44) / 0.14).clamp(0.0, 1.0);
      final bottomFade = ((1.0 - y) * 5.0).clamp(0.0, 1.0);
      final twinkle = 0.45 + 0.55 * math.sin(_time * 1.9 + _bubblePhase[i]);
      final alpha =
          (belowEyeFade * bottomFade * twinkle * 88).round().clamp(0, 255);
      bubbleColors[i] = (alpha << 24) | 0x8CEEFD;
    }
  }
}

class _OceanSurfaceAndBoatPainter extends CustomPainter {
  _OceanSurfaceAndBoatPainter({
    required this.moteAtlas,
    required this.swirlCenter,
    required this.simulation,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final ui.Image moteAtlas;
  final Offset swirlCenter;
  final _DemoSimulation simulation;

  final Paint _fillPaint = Paint()..isAntiAlias = true;
  final Paint _strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true;
  final Paint _atmoPaint = Paint()..filterQuality = FilterQuality.low;

  final Path _bladePath = Path();
  final Path _oarPath = Path();
  final Path _boatPath = Path();
  final Path _shimmerPath = Path();
  final Float32List _boatPts = Float32List(24);

  Size _cachedBoatSize = Size.zero;
  ui.Shader? _outerMistShader;
  ui.Shader? _midRefractionShader;
  ui.Shader? _coreHullShader;
  ui.Shader? _innerKeelShader;
  ui.Shader? _sunRimTopShader;
  ui.Shader? _waterShimmerShader;

  void _ensureBoatShaders(Size size, double halfW, double boatH, double s) {
    if (_cachedBoatSize == size && _outerMistShader != null) return;
    _cachedBoatSize = size;
    _outerMistShader = ui.Gradient.radial(
      Offset(-halfW * 0.10, 1.2 * s),
      halfW * 1.25,
      const [
        Color(0x30031426),
        Color(0x1605213A),
        Color(0x0005213A),
      ],
      const [0.0, 0.58, 1.0],
    );
    _midRefractionShader = ui.Gradient.linear(
      Offset(-halfW, boatH * 0.6),
      Offset(halfW, -boatH * 0.5),
      const [
        Color(0x4E031424),
        Color(0x4007253F),
        Color(0x260E4266),
      ],
      const [0.0, 0.55, 1.0],
    );
    _coreHullShader = ui.Gradient.linear(
      Offset(-halfW, boatH * 0.55),
      Offset(halfW, -boatH * 0.45),
      const [
        Color(0xC8031222),
        Color(0xB807243D),
        Color(0x940F4062),
      ],
      const [0.0, 0.56, 1.0],
    );
    _innerKeelShader = ui.Gradient.linear(
      Offset(-halfW * 0.7, 0),
      Offset(halfW * 0.7, 0),
      const [
        Color(0x54010A14),
        Color(0x4202101E),
        Color(0x20051E34),
      ],
      const [0.0, 0.55, 1.0],
    );
    _sunRimTopShader = ui.Gradient.linear(
      Offset(-halfW * 0.15, -boatH * 0.48),
      Offset(halfW * 0.88, -boatH * 0.24),
      const [
        Color(0x00A4F0FF),
        Color(0x76C8F8FF),
        Color(0x9CE8FEFF),
        Color(0x00E8FEFF),
      ],
      const [0.0, 0.35, 0.78, 1.0],
    );
    _waterShimmerShader = ui.Gradient.linear(
      Offset(-halfW * 0.6, boatH * 0.68),
      Offset(halfW * 0.75, boatH * 0.48),
      const [
        Color(0x008EE6F8),
        Color(0x46B8F4FF),
        Color(0x66DCF9FF),
        Color(0x00DCF9FF),
      ],
      const [0.0, 0.35, 0.75, 1.0],
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    simulation.ensurePhysicsInitialized(size, swirlCenter: swirlCenter);
    final h = size.height;
    final s = (h / 202.0).clamp(0.65, 1.6);
    final t = simulation.time;

    _drawSeabedDepthDetails(canvas, size, s, t);
    _drawFloatingBoat(canvas, size, s, t);
  }

  void _drawSeabedDepthDetails(
    Canvas canvas,
    Size size,
    double s,
    double t,
  ) {
    final w = size.width;
    final h = size.height;

    // 1. 6 lá rong biển mảnh đung đưa khẽ ở 2 mép rạn san hô đáy trái và đáy phải (gộp 1 Path).
    const bladePositions = [0.055, 0.082, 0.11, 0.89, 0.918, 0.945];
    _bladePath.reset();
    for (var i = 0; i < bladePositions.length; i++) {
      final bx = w * bladePositions[i];
      final by = h * (0.96 - (i % 3) * 0.03);
      final bladeH = (16.0 + (i % 2) * 7.0) * s;
      final sway = math.sin(t * 0.95 + i * 1.4) * 5.0 * s;
      _bladePath
        ..moveTo(bx, by)
        ..quadraticBezierTo(
          bx + sway * 0.45,
          by - bladeH * 0.55,
          bx + sway,
          by - bladeH,
        );
    }
    _strokePaint
      ..shader = null
      ..strokeWidth = 1.5 * s
      ..color = const Color(0x52083A52);
    canvas.drawPath(_bladePath, _strokePaint);

    // 2. Toàn bộ 32 hạt bụi nước + 14 đốm phát quang san hô + 28 phù du sinh học
    // vẽ trong ĐÚNG 1 lệnh drawRawAtlas (xóa bỏ 14..42 Gradient.radial/frame).
    canvas.drawRawAtlas(
      moteAtlas,
      simulation.atmoTransforms,
      simulation.atmoRects,
      simulation.atmoColors,
      BlendMode.modulate,
      Offset.zero & size,
      _atmoPaint,
    );
  }

  /// Tạo đường biên bóng đáy thuyền đã uốn khúc xạ mềm theo sóng nước mặt trên
  /// dùng lại bộ đệm [_boatPts] & [_boatPath] (0 cấp phát List/Path mỗi frame).
  Path _fillRefractedBoatPath(
    double halfW,
    double boatH,
    double s,
    double t, {
    double scaleX = 1.0,
    double scaleY = 1.0,
    double shiftX = 0.0,
    double shiftY = 0.0,
    double phaseShift = 0.0,
    double wobbleAmp = 1.0,
  }) {
    const basePts = <(double, double)>[
      (-1.08, -0.24),
      (-0.78, 0.24),
      (-0.34, 0.56),
      (0.16, 0.62),
      (0.62, 0.50),
      (0.86, 0.36),
      (0.92, -0.02),
      (0.86, -0.34),
      (0.54, -0.44),
      (0.06, -0.44),
      (-0.46, -0.36),
      (-0.84, -0.28),
    ];

    const n = 12;
    final sxW = halfW * scaleX;
    final syH = boatH * scaleY;
    for (var i = 0; i < n; i++) {
      final bx = basePts[i].$1;
      final by = basePts[i].$2;
      final w1 = math.sin(t * 2.15 + bx * 4.4 + by * 3.0 + phaseShift);
      final w2 = math.cos(t * 3.35 - bx * 6.8 + phaseShift * 1.4) * 0.45;
      final dx = (w1 * 0.85 + w2 * 0.55) * s * wobbleAmp;
      final dy = (w1 * 0.58 - w2 * 0.38) * s * wobbleAmp;
      _boatPts[i * 2] = bx * sxW + shiftX + dx;
      _boatPts[i * 2 + 1] = by * syH + shiftY + dy;
    }

    _boatPath.reset();
    final startMidX = (_boatPts[(n - 1) * 2] + _boatPts[0]) * 0.5;
    final startMidY = (_boatPts[(n - 1) * 2 + 1] + _boatPts[1]) * 0.5;
    _boatPath.moveTo(startMidX, startMidY);
    for (var i = 0; i < n; i++) {
      final px = _boatPts[i * 2];
      final py = _boatPts[i * 2 + 1];
      final next = (i + 1) % n;
      final nx = _boatPts[next * 2];
      final ny = _boatPts[next * 2 + 1];
      _boatPath.quadraticBezierTo(px, py, (px + nx) * 0.5, (py + ny) * 0.5);
    }
    _boatPath.close();
    return _boatPath;
  }

  void _drawFloatingBoat(Canvas canvas, Size size, double s, double t) {
    final boatW = size.width * 0.20;
    final halfW = boatW * 0.5;
    final boatH = 11.2 * s;
    final bx = simulation.boatX;
    final by = simulation.boatY;

    _ensureBoatShaders(size, halfW, boatH, s);

    canvas.save();
    canvas.translate(bx, by);
    canvas.rotate(simulation.boatAngle);

    // 1. Bóng khúc xạ mềm phía trên mặt nước của mái chèo gác mạn trái bị sóng bẻ nhẹ.
    final waveShearA = math.sin(t * 2.3 + 0.5) * 1.1 * s;
    final waveShearB = math.cos(t * 3.1 - 0.8) * 0.9 * s;
    _fillPaint.shader = null;

    _oarPath
      ..reset()
      ..moveTo(-halfW * 0.14, -boatH * 0.30)
      ..quadraticBezierTo(
        -halfW * 0.30 + waveShearA * 0.6,
        -boatH * 0.62,
        -halfW * 0.52 + waveShearB,
        -boatH * 0.90,
      )
      ..quadraticBezierTo(
        -halfW * 0.60 + waveShearB,
        -boatH * 0.98,
        -halfW * 0.50 + waveShearB,
        -boatH * 1.02,
      )
      ..quadraticBezierTo(
        -halfW * 0.36 + waveShearA * 0.4,
        -boatH * 0.84,
        -halfW * 0.06,
        -boatH * 0.34,
      )
      ..close();
    _fillPaint.color = const Color(0x2E041A2E);
    canvas.drawPath(_oarPath, _fillPaint);
    canvas.save();
    canvas.translate(0.5 * s, 0.4 * s);
    _fillPaint.color = const Color(0x46031424);
    canvas.drawPath(_oarPath, _fillPaint);
    canvas.restore();

    // 2. Các lớp bóng khúc xạ mềm xếp chồng theo mặt nước cho thân đáy thuyền gỗ (dùng shader cache).
    _fillPaint
      ..color = Colors.white
      ..shader = _outerMistShader;
    canvas.drawPath(
      _fillRefractedBoatPath(
        halfW,
        boatH,
        s,
        t,
        scaleX: 1.16,
        scaleY: 1.38,
        shiftX: -2.0 * s,
        shiftY: 1.6 * s,
        phaseShift: 0.7,
        wobbleAmp: 1.30,
      ),
      _fillPaint,
    );

    _fillPaint.shader = _midRefractionShader;
    canvas.drawPath(
      _fillRefractedBoatPath(
        halfW,
        boatH,
        s,
        t,
        scaleX: 1.07,
        scaleY: 1.16,
        shiftX: -0.9 * s,
        shiftY: 0.8 * s,
        phaseShift: 1.6,
        wobbleAmp: 1.05,
      ),
      _fillPaint,
    );

    // 3. Thân bóng đáy thuyền chính mờ biên, đậm phía khuất sáng (trái) và dịu ánh nước phía mặt trời (phải).
    _fillPaint.shader = _coreHullShader;
    canvas.drawPath(
      _fillRefractedBoatPath(
        halfW,
        boatH,
        s,
        t,
        scaleX: 1.0,
        scaleY: 1.0,
        phaseShift: 0.0,
        wobbleAmp: 0.85,
      ),
      _fillPaint,
    );

    // 4. Lõi bóng sống đáy sâu mờ bên trong tạo khối 3D mềm.
    _fillPaint.shader = _innerKeelShader;
    canvas.drawPath(
      _fillRefractedBoatPath(
        halfW,
        boatH,
        s,
        t,
        scaleX: 0.72,
        scaleY: 0.42,
        shiftX: -0.7 * s,
        shiftY: 0.35 * s,
        phaseShift: 2.3,
        wobbleAmp: 0.60,
      ),
      _fillPaint,
    );
    _fillPaint.shader = null;

    // 5. Vài vệt sáng khúc xạ đứt đoạn lăn tăn dọc mép mạn phía hướng mặt trời (góc trên-phải).
    final wShift = math.sin(t * 2.2) * 2.0 * s;
    final wWave = math.cos(t * 2.8) * 0.75 * s;

    _shimmerPath
      ..reset()
      ..moveTo(-halfW * 0.15 + wShift * 0.4, -boatH * 0.42 + wWave)
      ..quadraticBezierTo(
        halfW * 0.42 + wShift * 0.3,
        -boatH * 0.48 - wWave * 0.8,
        halfW * 0.86,
        -boatH * 0.28 + wWave * 0.5,
      );
    _strokePaint
      ..strokeWidth = 1.35 * s
      ..color = Colors.white
      ..shader = _sunRimTopShader;
    canvas.drawPath(_shimmerPath, _strokePaint);

    _shimmerPath
      ..reset()
      ..moveTo(-halfW * 0.62 - wShift * 0.3, boatH * 0.58 - wWave)
      ..quadraticBezierTo(
        halfW * 0.08 + wShift * 0.4,
        boatH * 0.76 + wWave,
        halfW * 0.74 + wShift * 0.2,
        boatH * 0.48 - wWave * 0.5,
      );
    _strokePaint
      ..strokeWidth = 1.0 * s
      ..shader = _waterShimmerShader;
    canvas.drawPath(_shimmerPath, _strokePaint);
    _strokePaint.shader = null;

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OceanSurfaceAndBoatPainter oldDelegate) =>
      oldDelegate.moteAtlas != moteAtlas ||
      oldDelegate.swirlCenter != swirlCenter ||
      oldDelegate.simulation != simulation;
}

class _DemoSchoolAtlasPainter extends CustomPainter {
  _DemoSchoolAtlasPainter({
    required this.atlas,
    required this.simulation,
    required this.swirlCenter,
    required this.eyeCenter,
    required this.eyeRadiusY,
    required this.irisRadiusFactor,
    required this.clockwise,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final ui.Image atlas;
  final _DemoSimulation simulation;
  final Offset swirlCenter;
  final Offset eyeCenter;
  final double eyeRadiusY;
  final double irisRadiusFactor;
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
      swirlCenter: swirlCenter,
      eyeCenter: eyeCenter,
      eyeRadiusY: eyeRadiusY,
      irisRadiusFactor: irisRadiusFactor,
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
      simulation.bgFishTransforms,
      simulation.bgFishRects,
      simulation.bgFishColors,
      BlendMode.modulate,
      Offset.zero & size,
      _atlasPaint,
    );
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
  bool shouldRepaint(covariant _DemoSchoolAtlasPainter oldDelegate) =>
      oldDelegate.atlas != atlas ||
      oldDelegate.simulation != simulation ||
      oldDelegate.swirlCenter != swirlCenter ||
      oldDelegate.eyeCenter != eyeCenter ||
      oldDelegate.eyeRadiusY != eyeRadiusY ||
      oldDelegate.irisRadiusFactor != irisRadiusFactor ||
      oldDelegate.clockwise != clockwise;
}

class _HookAndTrashPainter extends CustomPainter {
  _HookAndTrashPainter({
    required this.swirlCenter,
    required this.simulation,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final Offset swirlCenter;
  final _DemoSimulation simulation;

  final Paint _linePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true;
  final Paint _strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;
  final Paint _fillPaint = Paint()..isAntiAlias = true;
  final Paint _ripplePaint = Paint()
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;
  final Path _linePath = Path();
  final Path _bagPath = Path();
  static final Path _hookPath = Path()
    ..moveTo(0.0, 0.0)
    ..lineTo(0.0, 6.4)
    ..cubicTo(0.0, 10.6, 5.6, 10.6, 5.6, 6.2)
    ..lineTo(5.6, 3.8)
    ..lineTo(4.1, 5.3);
  static final Path _glintPath = Path()
    ..moveTo(0.25, 0.8)
    ..lineTo(0.25, 5.8);

  // 8 shader cục bộ tĩnh cho bịch nilon (0 cấp phát Shader/List/saveLayer mỗi frame;
  // độ mờ & ánh nắng điều biến trực tiếp qua Paint.color alpha của Skia/Impeller).
  static final ui.Shader _bagHandleLeftShader = ui.Gradient.linear(
    const Offset(2.0, -7.0),
    const Offset(-9.0, 0.0),
    const [
      Color.fromRGBO(196, 240, 252, 0.22),
      Color.fromRGBO(94, 174, 208, 0.08),
    ],
  );
  static final ui.Shader _bagHandleRightShader = ui.Gradient.linear(
    const Offset(6.0, -7.0),
    const Offset(0.0, -2.0),
    const [
      Color.fromRGBO(224, 248, 255, 0.28),
      Color.fromRGBO(110, 188, 220, 0.10),
    ],
  );
  static final ui.Shader _bagOuterShader = ui.Gradient.linear(
    const Offset(8.5, -5.0),
    const Offset(-9.5, 12.5),
    const [
      Color.fromRGBO(226, 250, 255, 0.38),
      Color.fromRGBO(136, 214, 240, 0.14),
      Color.fromRGBO(82, 166, 206, 0.16),
      Color.fromRGBO(28, 94, 138, 0.24),
    ],
    const [0.0, 0.38, 0.72, 1.0],
  );
  static final ui.Shader _bagInnerLeftShader = ui.Gradient.linear(
    const Offset(4.5, -3.0),
    const Offset(-5.5, 10.5),
    const [
      Color.fromRGBO(236, 252, 255, 0.26),
      Color.fromRGBO(114, 198, 230, 0.08),
      Color.fromRGBO(20, 74, 114, 0.18),
    ],
    const [0.0, 0.52, 1.0],
  );
  static final ui.Shader _bagInnerRightShader = ui.Gradient.linear(
    const Offset(7.5, -2.5),
    const Offset(1.0, 9.5),
    const [
      Color.fromRGBO(240, 253, 255, 0.32),
      Color.fromRGBO(140, 218, 244, 0.05),
    ],
  );
  static final ui.Shader _bagFresnelTopShader = ui.Gradient.linear(
    const Offset(0.5, -4.0),
    const Offset(8.4, 4.2),
    const [
      Color.fromRGBO(216, 248, 255, 0.0),
      Color.fromRGBO(244, 254, 255, 0.62),
      Color.fromRGBO(202, 244, 255, 0.32),
      Color.fromRGBO(196, 242, 255, 0.0),
    ],
    const [0.0, 0.38, 0.78, 1.0],
  );
  static final ui.Shader _bagFresnelMidShader = ui.Gradient.linear(
    const Offset(2.4, -1.6),
    const Offset(2.8, 7.8),
    const [
      Color.fromRGBO(232, 252, 255, 0.0),
      Color.fromRGBO(244, 254, 255, 0.48),
      Color.fromRGBO(176, 232, 250, 0.0),
    ],
    const [0.0, 0.45, 1.0],
  );
  static final ui.Shader _bagFresnelBottomShader = ui.Gradient.linear(
    const Offset(1.2, 11.4),
    const Offset(7.6, 8.2),
    const [
      Color.fromRGBO(186, 236, 252, 0.0),
      Color.fromRGBO(214, 246, 255, 0.24),
      Color.fromRGBO(214, 246, 255, 0.0),
    ],
    const [0.0, 0.55, 1.0],
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    simulation.ensurePhysicsInitialized(size, swirlCenter: swirlCenter);
    final h = size.height;
    final s = (h / 202.0).clamp(0.65, 1.6);

    final tipX = simulation.lineX[_DemoSimulation.lineNodeCount - 1];
    final tipY = simulation.lineY[_DemoSimulation.lineNodeCount - 1];
    final hookEye = Offset(tipX, tipY);

    if (simulation.snagRipple >= 0.0 && simulation.snagRipple <= 1.0) {
      final sr = simulation.snagRipple;
      _ripplePaint
        ..strokeWidth = 1.15 * s
        ..color = Color.fromRGBO(155, 244, 255, (1.0 - sr) * 0.42);
      canvas.drawCircle(
        Offset(tipX + 2.5 * s, tipY + 5.5 * s),
        (4.0 + sr * 26.0) * s,
        _ripplePaint,
      );
    }

    if (simulation.hookAlpha > 0.01) {
      _drawVerletLineAndHook(
        canvas,
        hookEye: hookEye,
        hookTilt: simulation.hookAngle,
        scale: s,
        alpha: simulation.hookAlpha,
      );
    }

    if (simulation.trashActive &&
        simulation.trashPhase == _DemoPhase.trashReelUp &&
        simulation.bagAlpha > 0.05) {
      final p = simulation.trashProgress.clamp(0.0, 1.0);
      final fade = (p > 0.56 ? 1.0 - (p - 0.56) / 0.30 : 1.0).clamp(0.0, 1.0);
      for (var b = 0; b < 4; b++) {
        final bx = simulation.bagX +
            math.sin(simulation.time * 4.5 + b * 1.8) * 3.8 * s;
        final by = simulation.bagY + (b + 1) * 4.8 * s;
        _fillPaint.color = Color.fromRGBO(196, 242, 255, 0.24 * fade);
        canvas.drawCircle(Offset(bx, by), (0.75 + b * 0.18) * s, _fillPaint);
      }
    }

    if (simulation.trashActive && simulation.bagAlpha > 0.01) {
      _drawTranslucentFluidBag(
        canvas,
        sceneSize: size,
        scale: s,
      );
    }
  }

  void _drawVerletLineAndHook(
    Canvas canvas, {
    required Offset hookEye,
    required double hookTilt,
    required double scale,
    required double alpha,
  }) {
    final lx = simulation.lineX;
    final ly = simulation.lineY;
    _linePath
      ..reset()
      ..moveTo(lx[0], ly[0]);
    for (var i = 1; i < _DemoSimulation.lineNodeCount - 1; i++) {
      final midX = (lx[i] + lx[i + 1]) * 0.5;
      final midY = (ly[i] + ly[i + 1]) * 0.5;
      _linePath.quadraticBezierTo(lx[i], ly[i], midX, midY);
    }
    _linePath.lineTo(
      lx[_DemoSimulation.lineNodeCount - 1],
      ly[_DemoSimulation.lineNodeCount - 1],
    );

    _linePaint
      ..strokeWidth = 0.9 * scale
      ..color = Color.fromRGBO(4, 24, 42, 0.12 * alpha);
    canvas.drawPath(_linePath, _linePaint);

    _linePaint
      ..strokeWidth = 0.50 * scale
      ..color = Color.fromRGBO(186, 238, 252, 0.36 * alpha);
    canvas.drawPath(_linePath, _linePaint);

    final sunGlint = 0.45 + 0.55 * math.sin(simulation.time * 1.85);
    canvas.save();
    canvas.translate(hookEye.dx, hookEye.dy);
    canvas.rotate(hookTilt);
    canvas.scale(scale, scale);

    _fillPaint.shader = null;
    _fillPaint.color = Color.fromRGBO(124, 182, 210, 0.72 * alpha);
    canvas.drawOval(const Rect.fromLTWH(-1.0, -2.5, 2.0, 1.6), _fillPaint);
    _strokePaint
      ..shader = null
      ..strokeWidth = 0.45
      ..color = Color.fromRGBO(5, 26, 44, 0.42 * alpha);
    canvas.drawOval(const Rect.fromLTWH(-1.0, -2.5, 2.0, 1.6), _strokePaint);

    _strokePaint
      ..strokeWidth = 1.35
      ..color = Color.fromRGBO(4, 24, 40, 0.42 * alpha);
    canvas.drawPath(_hookPath, _strokePaint);

    _strokePaint
      ..strokeWidth = 0.92
      ..color = Color.fromRGBO(168, 220, 240, 0.80 * alpha);
    canvas.drawPath(_hookPath, _strokePaint);

    _strokePaint
      ..strokeWidth = 0.42
      ..color = Color.fromRGBO(234, 252, 255, (0.48 + 0.36 * sunGlint) * alpha);
    canvas.drawPath(_glintPath, _strokePaint);

    _strokePaint
      ..strokeWidth = 0.75
      ..color = Color.fromRGBO(8, 34, 54, 0.48 * alpha);
    canvas.drawCircle(Offset.zero, 1.05, _strokePaint);
    _fillPaint.color = Color.fromRGBO(190, 232, 248, 0.78 * alpha);
    canvas.drawCircle(Offset.zero, 0.56, _fillPaint);

    canvas.restore();
  }

  /// Bịch nilon trong mờ bất đối xứng mềm rũ như sứa, bỏ nét viền cứng khép kín
  /// và chỉ bắt sáng nhẹ trên các nếp gấp hướng về nguồn nắng góc trên-phải.
  void _drawTranslucentFluidBag(
    Canvas canvas, {
    required Size sceneSize,
    required double scale,
  }) {
    final alpha = simulation.bagAlpha.clamp(0.0, 1.0);
    final s = scale;
    final sx = simulation.bagSkirtLagX / math.max(s, 0.01);
    final sy = simulation.bagSkirtLagY / math.max(s, 0.01);
    final hx = simulation.bagHandleLagX / math.max(s, 0.01);
    final hy = simulation.bagHandleLagY / math.max(s, 0.01);
    final stretch = simulation.bagStretch.clamp(0.90, 1.35);
    final invStretch = 1.0 / math.sqrt(stretch);

    final nx = simulation.bagX / math.max(sceneSize.width, 1.0);
    final ny = simulation.bagY / math.max(sceneSize.height, 1.0);
    final dxSun = (nx - 0.695) * 1.15;
    final dySun = (ny - 0.07) * 1.15;
    final sunProx = (1.0 - math.sqrt(dxSun * dxSun + dySun * dySun) * 0.85)
        .clamp(0.42, 1.0);

    final ph = simulation.bagBillowPhase;
    final r1 = math.sin(ph) * 1.9;
    final r2 = math.cos(ph * 1.35 + 0.9) * 1.6;
    final r3 = math.sin(ph * 0.78 + 2.2) * 1.7;
    final snagged = simulation.trashPhase == _DemoPhase.trashSnag ||
        simulation.trashPhase == _DemoPhase.trashReelUp;
    final pinch = snagged ? 0.50 : 1.0;

    canvas.save();
    canvas.translate(simulation.bagX, simulation.bagY);
    canvas.rotate(simulation.bagAngle);
    canvas.scale(s * 1.18 * invStretch, s * 1.18 * stretch);

    // 1. Hai quai nilon mềm rũ bất đối xứng xuôi theo dòng nước (tái sử dụng _bagPath & shader tĩnh, 0 cấp phát).
    final fillAlpha =
        (alpha * (0.72 + 0.28 * sunProx) * 255.0).round().clamp(0, 255);
    final glintAlpha = (alpha * sunProx * 255.0).round().clamp(0, 255);
    _fillPaint.color = Color.fromARGB(fillAlpha, 255, 255, 255);
    _bagPath
      ..reset()
      ..moveTo(-2.6 * pinch, -3.6)
      ..cubicTo(
        -5.8 + hx * 1.2 + r2 * 0.4,
        -6.8 + hy * 0.8,
        -9.2 + hx * 1.6 + r1 * 0.5,
        -4.2 + hy * 0.9,
        -6.6 + hx * 1.1 + r3 * 0.4,
        -0.8 + hy * 0.5,
      )
      ..quadraticBezierTo(
        -4.8 + hx * 0.5,
        -2.6 + hy * 0.3,
        -1.2 * pinch,
        -3.8,
      )
      ..close();
    _fillPaint.shader = _bagHandleLeftShader;
    canvas.drawPath(_bagPath, _fillPaint);

    _bagPath
      ..reset()
      ..moveTo(0.8 * pinch, -4.0)
      ..cubicTo(
        3.2 + hx * 0.6 + r1 * 0.3,
        -7.4 + hy * 0.7,
        6.4 + hx * 0.9 - r2 * 0.4,
        -6.2 + hy * 0.6,
        5.2 + hx * 0.7 + r3 * 0.3,
        -2.8 + hy * 0.4,
      )
      ..quadraticBezierTo(3.4 + hx * 0.3, -4.2, 2.2 * pinch, -3.2)
      ..close();
    _fillPaint.shader = _bagHandleRightShader;
    canvas.drawPath(_bagPath, _fillPaint);

    // 2. Màng nilon ngoài phồng rũ bất đối xứng như tán sứa trôi trong nước.
    _bagPath
      ..reset()
      ..moveTo(-3.4 * pinch, -3.8)
      ..cubicTo(
        -8.4 + r1 + sx * 0.32,
        -0.4 + sy * 0.25,
        -10.6 + sx * 0.72 - r2,
        6.0 + sy * 0.68,
        -7.4 + sx * 1.05 + r3 * 0.7,
        11.6 + sy * 0.96,
      )
      ..cubicTo(
        -4.2 + sx * 0.85,
        13.8 + sy * 1.08 + r2 * 0.4,
        -1.0 + sx * 0.75 + r1 * 0.5,
        9.8 + sy * 0.86,
        2.2 + sx * 0.82 - r3 * 0.5,
        12.4 + sy * 1.02,
      )
      ..cubicTo(
        6.4 + sx * 0.92 + r2 * 0.5,
        13.2 + sy * 0.92,
        9.4 + sx * 0.58 + r1 * 0.5,
        6.8 + sy * 0.55,
        8.2 + sx * 0.26 - r2 * 0.3,
        0.6 + sy * 0.22,
      )
      ..cubicTo(
        7.2 + sx * 0.14,
        -2.6 + hy * 0.2,
        3.8 * pinch,
        -4.4,
        0.4 * pinch,
        -4.0,
      )
      ..quadraticBezierTo(-1.6 * pinch, -3.5, -3.4 * pinch, -3.8)
      ..close();

    // Sáng nhẹ ở mép trên-phải (hướng mặt trời), trong suốt ở giữa, tối dịu ở góc dưới-trái.
    _fillPaint.shader = _bagOuterShader;
    canvas.drawPath(_bagPath, _fillPaint);

    // 3. Lớp màng gập chồng bất đối xứng bên trong (hiệu ứng hai lớp nilon mỏng đè lên nhau).
    _bagPath
      ..reset()
      ..moveTo(-1.2 * pinch, -3.0)
      ..cubicTo(
        -5.4 + sx * 0.42 + r2 * 0.5,
        1.2 + sy * 0.32,
        -6.2 + sx * 0.78 - r1 * 0.4,
        7.8 + sy * 0.76,
        -2.6 + sx * 0.88 + r3 * 0.4,
        10.4 + sy * 0.90,
      )
      ..cubicTo(
        1.6 + sx * 0.65,
        9.4 + sy * 0.72,
        4.2 + sx * 0.45 + r2 * 0.4,
        5.0 + sy * 0.45,
        3.6 + sx * 0.18,
        -1.2 + sy * 0.12,
      )
      ..close();
    _fillPaint.shader = _bagInnerLeftShader;
    canvas.drawPath(_bagPath, _fillPaint);

    _bagPath
      ..reset()
      ..moveTo(1.8 * pinch, -3.4)
      ..cubicTo(
        6.4 + sx * 0.30 + r1 * 0.4,
        -0.6 + sy * 0.20,
        7.6 + sx * 0.58 - r3 * 0.4,
        5.8 + sy * 0.58,
        4.4 + sx * 0.76 + r2 * 0.4,
        10.2 + sy * 0.88,
      )
      ..cubicTo(
        2.0 + sx * 0.52,
        7.6 + sy * 0.62,
        1.4 + sx * 0.28,
        2.6 + sy * 0.24,
        1.8 * pinch,
        -3.4,
      )
      ..close();
    _fillPaint.shader = _bagInnerRightShader;
    canvas.drawPath(_bagPath, _fillPaint);
    _fillPaint.shader = null;

    // 4. Vệt sáng khúc xạ mở (open Fresnel arcs) chỉ bắt sáng ở mặt hướng về góc trên-phải.
    _bagPath
      ..reset()
      ..moveTo(0.8 * pinch, -3.9)
      ..cubicTo(
        4.6 + sx * 0.14,
        -3.8 + hy * 0.15,
        7.4 + sx * 0.22 - r2 * 0.25,
        -1.2 + sy * 0.18,
        8.2 + sx * 0.34 + r1 * 0.35,
        3.6 + sy * 0.38,
      );
    _strokePaint
      ..strokeWidth = 1.15
      ..color = Color.fromARGB(glintAlpha, 255, 255, 255)
      ..shader = _bagFresnelTopShader;
    canvas.drawPath(_bagPath, _strokePaint);

    _bagPath
      ..reset()
      ..moveTo(2.4 + sx * 0.10, -1.6)
      ..quadraticBezierTo(
        4.4 + sx * 0.35 + r1 * 0.35,
        2.8 + sy * 0.32,
        2.8 + sx * 0.62 - r2 * 0.3,
        7.8 + sy * 0.68,
      );
    _strokePaint
      ..strokeWidth = 0.88
      ..shader = _bagFresnelMidShader;
    canvas.drawPath(_bagPath, _strokePaint);

    _bagPath
      ..reset()
      ..moveTo(1.2 + sx * 0.72, 11.4 + sy * 0.94)
      ..quadraticBezierTo(
        5.2 + sx * 0.85 + r2 * 0.4,
        12.4 + sy * 0.96,
        7.6 + sx * 0.62 + r1 * 0.4,
        8.2 + sy * 0.64,
      );
    _strokePaint
      ..strokeWidth = 0.65
      ..shader = _bagFresnelBottomShader;
    canvas.drawPath(_bagPath, _strokePaint);
    _strokePaint.shader = null;

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HookAndTrashPainter oldDelegate) =>
      oldDelegate.swirlCenter != swirlCenter ||
      oldDelegate.simulation != simulation;
}

class _DemoBubbleAtlasPainter extends CustomPainter {
  _DemoBubbleAtlasPainter({
    required this.atlas,
    required this.simulation,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final ui.Image atlas;
  final _DemoSimulation simulation;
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
  bool shouldRepaint(covariant _DemoBubbleAtlasPainter oldDelegate) =>
      oldDelegate.atlas != atlas || oldDelegate.simulation != simulation;
}

class _DemoBlinkPainter extends CustomPainter {
  _DemoBlinkPainter({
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
            _demoOceanBackdropColors,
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
          ..strokeWidth = size.width * 0.004
          ..shader = ui.Gradient.linear(
            Offset(center.dx - size.width * _halfWidthFactor, 0),
            Offset(center.dx + size.width * _halfWidthFactor, 0),
            const [
              Color(0x008BE4F4),
              Color.fromRGBO(139, 228, 244, 0.26 * 0.65),
              Color.fromRGBO(216, 252, 255, 0.26 * 1.15),
              Color(0x008BE4F4),
            ],
            const [0.0, 0.34, 0.68, 1.0],
          ),
        _lowerGlowPaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * 0.022
          ..shader = _taper(
            Offset(center.dx - size.width * _halfWidthFactor, 0),
            Offset(center.dx + size.width * _halfWidthFactor, 0),
            const Color(0xFF42C8E8),
            0.15,
          ),
        _corneaArcPaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * 0.011
          ..shader = ui.Gradient.linear(
            Offset(center.dx - size.width * _halfWidthFactor * 0.52,
                radiusY * 0.52),
            Offset(center.dx + size.width * _halfWidthFactor * 0.18,
                radiusY * 0.12),
            const [
              Color(0x00E4FDFF),
              Color.fromRGBO(228, 253, 255, 0.16),
              Color.fromRGBO(236, 254, 255, 0.09),
              Color(0x00E4FDFF),
            ],
            const [0.0, 0.34, 0.72, 1.0],
          ),
        _corneaGlintRPaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * 0.0065
          ..shader = ui.Gradient.linear(
            Offset(center.dx + size.width * _halfWidthFactor * 0.34,
                radiusY * 0.24),
            Offset(center.dx + size.width * _halfWidthFactor * 0.55,
                radiusY * 0.50),
            const [
              Color(0x00E8FEFF),
              Color.fromRGBO(232, 254, 255, 0.18),
              Color(0x00E8FEFF),
            ],
            const [0.0, 0.48, 1.0],
          ),
        _upperCastShadowPaint = Paint()
          ..isAntiAlias = true
          ..shader = ui.Gradient.linear(
            Offset(center.dx, 0),
            Offset(center.dx, radiusY * 0.36),
            const [
              Color.fromRGBO(2, 10, 22, 0.42),
              Color.fromRGBO(3, 14, 28, 0.14),
              Color(0x00030E1C),
            ],
            const [0.0, 0.45, 1.0],
          ),
        _vignettePaint = Paint()
          ..isAntiAlias = true
          ..shader = _CoralEyeTextures._ellipseShader(
            Offset(center.dx, center.dy + radiusY * 0.04),
            math.max(size.width * 0.56, 1.0),
            math.max(radiusY * 1.48, 1.0),
            const [
              Color(0x00020B18),
              Color(0x00020B18),
              Color.fromRGBO(2, 11, 24, 0.44),
            ],
            const [0.0, 0.64, 1.0],
          ),
        _corneaArcPath = Path()
          ..moveTo(
            center.dx - size.width * _halfWidthFactor * 0.52,
            radiusY * 0.52,
          )
          ..cubicTo(
            center.dx - size.width * _halfWidthFactor * 0.30,
            radiusY * 0.14,
            center.dx - size.width * _halfWidthFactor * 0.02,
            radiusY * 0.10,
            center.dx + size.width * _halfWidthFactor * 0.16,
            radiusY * 0.14,
          ),
        _corneaGlintRPath = Path()
          ..moveTo(
            center.dx + size.width * _halfWidthFactor * 0.34,
            radiusY * 0.24,
          )
          ..quadraticBezierTo(
            center.dx + size.width * _halfWidthFactor * 0.47,
            radiusY * 0.34,
            center.dx + size.width * _halfWidthFactor * 0.55,
            radiusY * 0.50,
          ),
        _upperCastRect = Rect.fromLTWH(0, 0, size.width, radiusY * 0.38),
        super(repaint: openness);

  static const Color _lineBase = Color(0xFF010610);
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
  final Paint _lowerGlowPaint;
  final Paint _corneaArcPaint;
  final Paint _corneaGlintRPaint;
  final Paint _upperCastShadowPaint;
  final Paint _vignettePaint;
  final Path _corneaArcPath;
  final Path _corneaGlintRPath;
  final Rect _upperCastRect;
  final Path _upperPath = Path();
  final Path _lowerPath = Path();
  final Path _lensPath = Path();
  final Path _coverPath = Path();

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
    if (size.isEmpty) return;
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
    final leftX = center.dx - hw;
    final rightX = center.dx + hw;
    final k = hw * 0.55;
    final upperCtrl = ctrlY(upperApex);
    final lowerCtrl = ctrlY(lowerApex);

    _upperPath
      ..reset()
      ..moveTo(leftX, cornerY)
      ..cubicTo(
        center.dx - k,
        upperCtrl,
        center.dx + k,
        upperCtrl,
        rightX,
        cornerY,
      );
    _lowerPath
      ..reset()
      ..moveTo(leftX, cornerY)
      ..cubicTo(
        center.dx - k,
        lowerCtrl,
        center.dx + k,
        lowerCtrl,
        rightX,
        cornerY,
      );
    _lensPath
      ..reset()
      ..moveTo(leftX, cornerY)
      ..cubicTo(
        center.dx - k,
        upperCtrl,
        center.dx + k,
        upperCtrl,
        rightX,
        cornerY,
      )
      ..cubicTo(
        center.dx + k,
        lowerCtrl,
        center.dx - k,
        lowerCtrl,
        leftX,
        cornerY,
      )
      ..close();
    final coverInflate = size.width * 0.04;
    _coverPath
      ..reset()
      ..fillType = PathFillType.evenOdd
      ..addRect(
        Rect.fromLTRB(
          -coverInflate,
          -coverInflate,
          size.width + coverInflate,
          size.height + coverInflate,
        ),
      )
      ..addPath(_lensPath, Offset.zero);

    final openAlpha = (open * 255.0).round().clamp(0, 255);
    final openTint = Color.fromARGB(openAlpha, 255, 255, 255);

    // Chiều sâu nhãn cầu 3D: bóng đổ mí mắt trên, độ cong cầu ở 2 khóe mắt & phản quang giác mạc mỏng.
    if (open > 0.04) {
      canvas.save();
      canvas.clipPath(_lensPath);

      // 1. Bóng đổ mềm sâu từ mí mắt trên hắt xuống vùng nước sát mí (dịch theo upperApex, 0 cấp phát).
      canvas.save();
      canvas.translate(0, upperApex);
      _upperCastShadowPaint.color = openTint;
      canvas.drawRect(_upperCastRect, _upperCastShadowPaint);

      // 3. Ánh phản chiếu giác mạc (corneal gloss) cong siêu mỏng theo độ cầu nhãn cầu.
      _corneaArcPaint.color = openTint;
      canvas.drawPath(_corneaArcPath, _corneaArcPaint);
      _corneaGlintRPaint.color = openTint;
      canvas.drawPath(_corneaGlintRPath, _corneaGlintRPaint);
      canvas.restore();

      // 2. Độ cong cầu tối nhẹ quanh 2 khóe mắt giúp tròng mắt có khối tròn thay vì lỗ cắt phẳng.
      _vignettePaint.color = openTint;
      canvas.drawRect(Offset.zero & size, _vignettePaint);

      canvas.restore();
    }

    canvas.drawPath(_upperPath, _wideShadowPaint);
    canvas.drawPath(_upperPath, _narrowShadowPaint);
    canvas.drawPath(_coverPath, _lidPaint);

    // Nếp mí trên: translate trực tiếp thay cho upper.shift() (shader ngang nên không lệch).
    canvas.save();
    canvas.translate(0, -b * (0.10 + 0.12 * open));
    canvas.drawPath(_upperPath, _creasePaint);
    canvas.restore();

    canvas.drawPath(_upperPath, _upperLinePaint);
    canvas.drawPath(_lowerPath, _lowerLinePaint);
    if (0.26 * open > 0.01) {
      _lowerGlowPaint.color = openTint;
      canvas.save();
      canvas.translate(0, b * 0.015);
      canvas.drawPath(_lowerPath, _lowerGlowPaint);
      canvas.restore();

      // Viền mí dưới ẩm ướt lấp lánh (wet waterline) bắt sáng mạnh hơn ở nửa phải hướng nắng.
      _glintPaint.color = openTint;
      canvas.save();
      canvas.translate(0, -b * 0.025);
      canvas.drawPath(_lowerPath, _glintPaint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _DemoBlinkPainter oldDelegate) =>
      oldDelegate.size != size ||
      oldDelegate.center != center ||
      oldDelegate.radiusY != radiusY ||
      oldDelegate.backdropTop != backdropTop ||
      oldDelegate.backdropHeight != backdropHeight ||
      oldDelegate.openness != openness;
}
