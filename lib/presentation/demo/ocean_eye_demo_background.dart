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

part 'ocean_eye_demo_textures.dart';
part 'ocean_eye_demo_simulation.dart';
part 'ocean_eye_demo_painters.dart';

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
