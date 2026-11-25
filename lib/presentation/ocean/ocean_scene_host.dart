import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;

import '../ocean_waves.dart' show oceanWaveRouteObserver;

/// Lifecycle state of an ocean depth scene managed by [OceanSceneHost].
enum OceanSceneLifecycleState {
  /// Route is covered, app is backgrounded, modal sheet is open, or ticker
  /// mode is disabled. Timer cancelled, 0 fps, heavy painters unmounted.
  hibernated,

  /// Route just appeared (0ms) or reduced-motion mode is active: shows only the
  /// pre-baked static Frame 0 with zero per-frame simulation work.
  staticFrame0,

  /// Route transition settled; scene is progressively drawing its layers from
  /// `0.0 -> 1.0` over [OceanSceneHost.revealDuration] (2.5s - 5.0s).
  progressiveReveal,

  /// Steady low-power ambient motion at [OceanSceneHost.ambientFps].
  steadyAmbient,

  /// Temporarily boosted (e.g. 30 fps for ~1.8-3.5s) during user touch,
  /// breaching fish splash, or abyssal bioluminescent lantern reveal.
  interactiveBoost,

  /// Frozen at 0 fps while user scrolls a list over this scene.
  scrollFrozen,

  /// Event-driven deep sleep (e.g. Abyssal Shipwreck between random 7-14s
  /// bioluminescent creature drifts or touch lantern events): 0 fps idle.
  idleSleep,
}

/// Three-stage progressive reveal progress (`0.0 -> 1.0`) designed to spread
/// visual arrival gracefully over 2.5s - 5.0s and avoid frame-1 thermal spikes.
@immutable
class OceanDrawProgress {
  const OceanDrawProgress({
    required this.overall,
    required this.atmosphere,
    required this.structure,
    required this.life,
  });

  static const OceanDrawProgress zero = OceanDrawProgress(
    overall: 0,
    atmosphere: 0,
    structure: 0,
    life: 0,
  );

  static const OceanDrawProgress complete = OceanDrawProgress(
    overall: 1,
    atmosphere: 1,
    structure: 1,
    life: 1,
  );

  factory OceanDrawProgress.fromOverall(double raw) {
    final t = raw.clamp(0.0, 1.0);
    double stage(double start, double end) {
      if (t <= start) return 0;
      if (t >= end) return 1;
      return Curves.easeOutCubic.transform((t - start) / (end - start));
    }

    return OceanDrawProgress(
      overall: t,
      atmosphere: stage(0.00, 0.34),
      structure: stage(0.24, 0.68),
      life: stage(0.54, 1.00),
    );
  }

  /// Overall draw-in fraction `0.0 -> 1.0`.
  final double overall;

  /// Stage 1 (`0% -> 34%`): light beams, currents glow, water depth fog.
  final double atmosphere;

  /// Stage 2 (`24% -> 68%`): coral silhouettes, wave bodies, sunken ship hull.
  final double structure;

  /// Stage 3 (`54% -> 100%`): reef fish, dolphin, breaching arcs, plankton.
  final double life;

  bool get isFrame0 => overall <= 0.001;
  bool get isComplete => overall >= 0.999;

  @override
  bool operator ==(Object other) =>
      other is OceanDrawProgress &&
      (overall - other.overall).abs() < 1e-4 &&
      (atmosphere - other.atmosphere).abs() < 1e-4 &&
      (structure - other.structure).abs() < 1e-4 &&
      (life - other.life).abs() < 1e-4;

  @override
  int get hashCode => Object.hash(
        (overall * 1000).round(),
        (atmosphere * 1000).round(),
        (structure * 1000).round(),
        (life * 1000).round(),
      );
}

/// Live frame data handed to a scene's animated builder on every tick.
@immutable
class OceanSceneFrame {
  const OceanSceneFrame({
    required this.elapsedSeconds,
    required this.deltaSeconds,
    required this.progress,
    required this.state,
    required this.tickCount,
    required this.boostIntensity,
  });

  final double elapsedSeconds;
  final double deltaSeconds;
  final OceanDrawProgress progress;
  final OceanSceneLifecycleState state;
  final int tickCount;

  /// `0.0` in steady ambient, smoothly decays `1.0 -> 0.0` during boost window.
  final double boostIntensity;
}

/// Diagnostic snapshot exposed to the hidden triple-tap Demo HUD & tests.
@immutable
class OceanSceneTelemetry {
  const OceanSceneTelemetry({
    required this.sceneId,
    required this.sceneLabel,
    required this.depthTier,
    required this.state,
    required this.measuredFps,
    required this.targetFps,
    required this.progress,
    required this.tickCount,
  });

  final String sceneId;
  final String sceneLabel;
  final String depthTier;
  final OceanSceneLifecycleState state;
  final double measuredFps;
  final int targetFps;
  final OceanDrawProgress progress;
  final int tickCount;

  bool get isTicking =>
      state == OceanSceneLifecycleState.progressiveReveal ||
      state == OceanSceneLifecycleState.steadyAmbient ||
      state == OceanSceneLifecycleState.interactiveBoost;
}

/// Global lightweight registry of mounted [OceanSceneHost] instances so the
/// DemoUI triple-tap HUD (and unit tests) can prove at most ONE ocean scene is
/// active/ticking at any instant while covered routes sit at `0 fps`.
class OceanSceneRegistry extends ChangeNotifier {
  OceanSceneRegistry._();

  static final OceanSceneRegistry instance = OceanSceneRegistry._();

  final Map<String, OceanSceneTelemetry> _entries = <String, OceanSceneTelemetry>{};
  bool _notifyScheduled = false;

  UnmodifiableMapView<String, OceanSceneTelemetry> get entries =>
      UnmodifiableMapView(_entries);

  List<OceanSceneTelemetry> get all => _entries.values.toList(growable: false);

  int get activeTickingCount =>
      _entries.values.where((entry) => entry.isTicking).length;

  void _notifySafe() {
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      if (_notifyScheduled) return;
      _notifyScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _notifyScheduled = false;
        notifyListeners();
      });
      return;
    }
    notifyListeners();
  }

  void _report(OceanSceneTelemetry telemetry) {
    final prev = _entries[telemetry.sceneId];
    if (prev != null &&
        prev.state == telemetry.state &&
        prev.targetFps == telemetry.targetFps &&
        (prev.measuredFps - telemetry.measuredFps).abs() < 0.4 &&
        (prev.progress.overall - telemetry.progress.overall).abs() < 0.015 &&
        prev.tickCount == telemetry.tickCount) {
      return;
    }
    _entries[telemetry.sceneId] = telemetry;
    _notifySafe();
  }

  void _unregister(String sceneId) {
    if (_entries.remove(sceneId) != null) {
      _notifySafe();
    }
  }

  @visibleForTesting
  void clearForTest() {
    _entries.clear();
    _notifyScheduled = false;
    notifyListeners();
  }
}

/// Imperative handle allowing a scene (or user touch handler) to request a
/// short high-fps interactive burst or wake an event-driven scene from sleep.
class OceanSceneController {
  void Function(Duration duration, int fps)? _onRequestBoost;
  VoidCallback? _onResetReveal;
  OceanSceneTelemetry? Function()? _onReadTelemetry;

  OceanSceneTelemetry? get telemetry => _onReadTelemetry?.call();

  /// Boosts the scene temporarily (e.g., 30 fps for ~1.8s on fish breach or
  /// ~3.0s on abyssal lantern touch) before gracefully dropping back down.
  void requestInteractiveBoost(
    Duration duration, {
    int fps = 30,
  }) {
    _onRequestBoost?.call(duration, fps);
  }

  /// Wakes an `eventDrivenIdle` scene for an ambient creature/bubble drift.
  void wakeForAmbientEvent(
    Duration duration, {
    int fps = 22,
  }) {
    _onRequestBoost?.call(duration, fps);
  }

  /// Restarts the staged 0 -> 1 draw-in animation from Frame 0.
  void resetReveal() {
    _onResetReveal?.call();
  }

  void _attach({
    required void Function(Duration duration, int fps) onRequestBoost,
    required VoidCallback onResetReveal,
    required OceanSceneTelemetry Function() onReadTelemetry,
  }) {
    _onRequestBoost = onRequestBoost;
    _onResetReveal = onResetReveal;
    _onReadTelemetry = onReadTelemetry;
  }

  void _detach() {
    _onRequestBoost = null;
    _onResetReveal = null;
    _onReadTelemetry = null;
  }
}

typedef OceanStaticBackdropBuilder = Widget Function(
  BuildContext context,
  Size size,
);

typedef OceanAnimatedLayerBuilder = Widget Function(
  BuildContext context,
  Size size,
  ValueListenable<OceanSceneFrame> frameListenable,
);

/// Authoritative lifecycle, thermal, and progressive draw-in host for all 6
/// NamsApp ocean depth scenes.
///
/// Guarantees:
/// - **0ms Frame 0:** immediately paints [staticBackdropBuilder] during route
///   transitions so navigation never stutters audio or frames.
/// - **Staged 2.5s - 5.0s Reveal:** begins progressive 3-stage draw-in only
///   after the route transition completes.
/// - **Single-Active-Scene Hibernation:** immediately cancels timers and
///   unmounts heavy animated layers (`0 fps`) whenever covered by another
///   route, backgrounded, or obscured by a modal sheet.
/// - **Scroll Freeze & Adaptive FPS:** freezes at `0 fps` while scrolling a
///   foreground list; supports temporary high-fps interactive bursts and
///   event-driven deep sleep (for the Abyssal Shipwreck floor).
class OceanSceneHost extends StatefulWidget {
  const OceanSceneHost({
    super.key,
    required this.sceneId,
    required this.sceneLabel,
    required this.depthTier,
    required this.hibernatedColor,
    required this.staticBackdropBuilder,
    required this.animatedLayerBuilder,
    this.controller,
    this.revealDuration = const Duration(milliseconds: 3600),
    this.ambientFps = 20,
    this.reducedMotion = false,
    this.paused = false,
    this.modalOpen = false,
    this.eventDrivenIdle = false,
    this.scrollListenable,
    this.onTickFrame,
    this.onTelemetryChanged,
  }) : assert(ambientFps >= 8 && ambientFps <= 60);

  final String sceneId;
  final String sceneLabel;
  final String depthTier;

  /// Deep ocean solid color kept when the scene is hibernating behind another
  /// route (zero painter / shader cost).
  final Color hibernatedColor;

  /// Lightweight pre-baked / static Frame 0 rendered immediately on mount and
  /// while [reducedMotion] is active.
  final OceanStaticBackdropBuilder staticBackdropBuilder;

  /// Animated ocean art layer mounted strictly while active and driven by
  /// [frameListenable].
  final OceanAnimatedLayerBuilder animatedLayerBuilder;

  final OceanSceneController? controller;

  /// Duration for the 3-stage progressive draw-in (`2.5s - 5.0s` recommended).
  final Duration revealDuration;

  /// Steady low-power ambient frame rate (`18 - 24 fps` recommended).
  final int ambientFps;

  /// When true ("Chế độ Tối giản Tiết kiệm Pin"), stays on static Frame 0 at
  /// `0 fps` with zero simulation timers.
  final bool reducedMotion;

  /// Optional playback-paused freeze (can still wake briefly on user touch via
  /// [OceanSceneController.requestInteractiveBoost]).
  final bool paused;

  /// True while a modal bottom sheet or dialog covers the scene.
  final bool modalOpen;

  /// When true (Abyssal Shipwreck), after progressive reveal settles, drops to
  /// `0 fps` idle sleep until woken by user touch or periodic creature events.
  final bool eventDrivenIdle;

  /// Optional list-scroll notifier: freezes scene at `0 fps` while scrolling.
  final ValueListenable<bool>? scrollListenable;

  /// Invoked strictly inside the timer tick (outside Flutter's build/paint
  /// phases) so physics sims and tethered overlay anchors can advance cleanly.
  final ValueChanged<OceanSceneFrame>? onTickFrame;

  final ValueChanged<OceanSceneTelemetry>? onTelemetryChanged;

  @override
  State<OceanSceneHost> createState() => _OceanSceneHostState();
}

class _OceanSceneHostState extends State<OceanSceneHost>
    with WidgetsBindingObserver, RouteAware {
  final ValueNotifier<OceanSceneFrame> _frameNotifier =
      ValueNotifier<OceanSceneFrame>(
    const OceanSceneFrame(
      elapsedSeconds: 0,
      deltaSeconds: 0,
      progress: OceanDrawProgress.zero,
      state: OceanSceneLifecycleState.staticFrame0,
      tickCount: 0,
      boostIntensity: 0,
    ),
  );

  final Stopwatch _clock = Stopwatch();
  final List<int> _recentTickMicros = <int>[];

  Timer? _timer;
  int _timerFps = 0;
  int _lastTickMicros = 0;
  double _elapsedSeconds = 0;
  double _revealElapsedSeconds = 0;
  int _tickCount = 0;

  double _boostRemainingSeconds = 0;
  double _boostTotalSeconds = 0;
  int _boostFps = 30;

  PageRoute<dynamic>? _route;
  Animation<double>? _routeAnimation;
  ValueListenable<TickerModeData>? _tickerMode;
  bool _routeIsTop = true;
  bool _routeTransitionComplete = true;
  bool _appResumed = true;
  bool _scrolling = false;

  bool get _hibernating =>
      !_routeIsTop ||
      !_appResumed ||
      widget.modalOpen ||
      !(_tickerMode?.value.enabled ?? true);

  bool get _hasActiveBoost => _boostRemainingSeconds > 0.001;

  bool get _revealFinished =>
      widget.revealDuration.inMilliseconds <= 0 ||
      _revealElapsedSeconds >= widget.revealDuration.inMilliseconds / 1000.0;

  OceanSceneLifecycleState _computeState() {
    if (_hibernating) return OceanSceneLifecycleState.hibernated;
    if (widget.reducedMotion || !_routeTransitionComplete) {
      return OceanSceneLifecycleState.staticFrame0;
    }
    if (_scrolling) return OceanSceneLifecycleState.scrollFrozen;
    if (_hasActiveBoost) return OceanSceneLifecycleState.interactiveBoost;
    if (widget.paused) return OceanSceneLifecycleState.staticFrame0;
    if (!_revealFinished) return OceanSceneLifecycleState.progressiveReveal;
    if (widget.eventDrivenIdle) return OceanSceneLifecycleState.idleSleep;
    return OceanSceneLifecycleState.steadyAmbient;
  }

  int _targetFpsFor(OceanSceneLifecycleState state) => switch (state) {
        OceanSceneLifecycleState.hibernated ||
        OceanSceneLifecycleState.staticFrame0 ||
        OceanSceneLifecycleState.scrollFrozen ||
        OceanSceneLifecycleState.idleSleep =>
          0,
        OceanSceneLifecycleState.progressiveReveal ||
        OceanSceneLifecycleState.steadyAmbient =>
          widget.ambientFps,
        OceanSceneLifecycleState.interactiveBoost =>
          math.max(widget.ambientFps, _boostFps),
      };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appResumed = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _scrolling = widget.scrollListenable?.value ?? false;
    widget.scrollListenable?.addListener(_handleScrollChanged);
    _attachController(widget.controller);
  }

  void _attachController(OceanSceneController? controller) {
    controller?._attach(
      onRequestBoost: _handleBoostRequest,
      onResetReveal: _handleResetReveal,
      onReadTelemetry: _buildTelemetry,
    );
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
      final animation = route.animation;
      if (_routeAnimation != animation) {
        _routeAnimation?.removeStatusListener(_handleRouteAnimationStatus);
        _routeAnimation = animation;
        _routeTransitionComplete =
            animation == null || animation.status == AnimationStatus.completed;
        animation?.addStatusListener(_handleRouteAnimationStatus);
      }
    }
    final notifier = TickerMode.getValuesNotifier(context);
    if (!identical(notifier, _tickerMode)) {
      _tickerMode?.removeListener(_syncEngine);
      _tickerMode = notifier..addListener(_syncEngine);
    }
    _syncEngine();
  }

  @override
  void didUpdateWidget(covariant OceanSceneHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller?._detach();
      _attachController(widget.controller);
    }
    if (!identical(oldWidget.scrollListenable, widget.scrollListenable)) {
      oldWidget.scrollListenable?.removeListener(_handleScrollChanged);
      _scrolling = widget.scrollListenable?.value ?? false;
      widget.scrollListenable?.addListener(_handleScrollChanged);
    }
    if (oldWidget.sceneId != widget.sceneId) {
      OceanSceneRegistry.instance._unregister(oldWidget.sceneId);
    }
    _syncEngine();
  }

  void _handleRouteAnimationStatus(AnimationStatus status) {
    final completed = status == AnimationStatus.completed;
    if (_routeTransitionComplete == completed) return;
    _routeTransitionComplete = completed;
    _syncEngine();
    if (mounted) setState(() {});
  }

  void _handleScrollChanged() {
    final scrolling = widget.scrollListenable?.value ?? false;
    if (_scrolling == scrolling) return;
    _scrolling = scrolling;
    _syncEngine();
  }

  void _handleBoostRequest(Duration duration, int fps) {
    if (!mounted || _hibernating || widget.reducedMotion) return;
    final seconds = duration.inMilliseconds / 1000.0;
    if (seconds <= 0) return;
    _boostRemainingSeconds = math.max(_boostRemainingSeconds, seconds);
    _boostTotalSeconds = math.max(_boostTotalSeconds, seconds);
    _boostFps = fps.clamp(12, 60);
    _syncEngine();
  }

  void _handleResetReveal() {
    _revealElapsedSeconds = 0;
    _recentTickMicros.clear();
    _publishFrame(deltaSeconds: 0);
    _syncEngine();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    if (!_appResumed) {
      _clearBoost();
    } else if (_routeIsTop) {
      _revealElapsedSeconds = 0;
    }
    _syncEngine();
    if (mounted) setState(() {});
  }

  @override
  void didPush() => _setRouteTop(true, resetReveal: true);

  @override
  void didPushNext() => _setRouteTop(false, resetReveal: false);

  @override
  void didPopNext() => _setRouteTop(true, resetReveal: true);

  @override
  void didPop() => _setRouteTop(false, resetReveal: false);

  void _setRouteTop(bool isTop, {required bool resetReveal}) {
    if (_routeIsTop == isTop) return;
    _routeIsTop = isTop;
    if (!isTop) {
      _clearBoost();
    } else if (resetReveal) {
      _revealElapsedSeconds = 0;
    }
    _syncEngine();
    if (mounted) setState(() {});
  }

  void _clearBoost() {
    _boostRemainingSeconds = 0;
    _boostTotalSeconds = 0;
  }

  void _syncEngine() {
    if (!mounted) return;
    final state = _computeState();
    final targetFps = _targetFpsFor(state);

    if (targetFps <= 0) {
      _stopTimer();
      _recentTickMicros.clear();
      _publishFrame(deltaSeconds: 0, overrideState: state);
      _emitTelemetry(state, targetFps: 0, measuredFps: 0);
      return;
    }

    if (_timer != null && _timerFps == targetFps) {
      _emitTelemetry(state, targetFps: targetFps);
      return;
    }

    _timer?.cancel();
    _timerFps = targetFps;
    if (!_clock.isRunning) {
      _clock.start();
    }
    _lastTickMicros = _clock.elapsedMicroseconds;
    final interval = Duration(microseconds: (1000000 / targetFps).round());
    _timer = Timer.periodic(interval, (_) => _onTick());
    _emitTelemetry(state, targetFps: targetFps);
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
    _timerFps = 0;
    _clock.stop();
  }

  void _onTick() {
    if (!mounted) {
      _stopTimer();
      return;
    }
    final nowMicros = _clock.elapsedMicroseconds;
    final rawDt = (nowMicros - _lastTickMicros) / 1000000.0;
    final scheduledDt = _timerFps > 0 ? 1.0 / _timerFps : 0.05;
    final dt = (rawDt < 0.004 ? scheduledDt : rawDt).clamp(0.008, 0.080);
    _lastTickMicros = nowMicros;
    _elapsedSeconds += dt;
    _tickCount++;

    final revealSecs = widget.revealDuration.inMilliseconds / 1000.0;
    if (revealSecs <= 0) {
      _revealElapsedSeconds = 1;
    } else if (_revealElapsedSeconds < revealSecs) {
      _revealElapsedSeconds = math.min(revealSecs, _revealElapsedSeconds + dt);
    }

    if (_boostRemainingSeconds > 0) {
      _boostRemainingSeconds = math.max(0, _boostRemainingSeconds - dt);
      if (_boostRemainingSeconds <= 0.001) {
        _clearBoost();
      }
    }

    _recentTickMicros.add(nowMicros);
    while (_recentTickMicros.length > 24 &&
        nowMicros - _recentTickMicros.first > 1200000) {
      _recentTickMicros.removeAt(0);
    }

    final nextState = _computeState();
    final nextTargetFps = _targetFpsFor(nextState);
    _publishFrame(deltaSeconds: dt, overrideState: nextState);
    widget.onTickFrame?.call(_frameNotifier.value);

    if (nextTargetFps != _timerFps) {
      _syncEngine();
    } else {
      _emitTelemetry(nextState, targetFps: nextTargetFps);
    }
  }

  double _measureFps() {
    if (_timer == null || _recentTickMicros.length < 2) return 0;
    final spanMicros = _recentTickMicros.last - _recentTickMicros.first;
    if (spanMicros <= 0) return 0;
    return ((_recentTickMicros.length - 1) * 1000000.0) / spanMicros;
  }

  OceanDrawProgress _currentProgress() {
    if (widget.reducedMotion) return OceanDrawProgress.zero;
    final revealSecs = widget.revealDuration.inMilliseconds / 1000.0;
    if (revealSecs <= 0) return OceanDrawProgress.complete;
    return OceanDrawProgress.fromOverall(_revealElapsedSeconds / revealSecs);
  }

  void _publishFrame({
    required double deltaSeconds,
    OceanSceneLifecycleState? overrideState,
  }) {
    final state = overrideState ?? _computeState();
    final boostIntensity = _boostTotalSeconds > 0
        ? (_boostRemainingSeconds / _boostTotalSeconds).clamp(0.0, 1.0)
        : 0.0;
    _frameNotifier.value = OceanSceneFrame(
      elapsedSeconds: _elapsedSeconds,
      deltaSeconds: deltaSeconds,
      progress: _currentProgress(),
      state: state,
      tickCount: _tickCount,
      boostIntensity: boostIntensity,
    );
  }

  OceanSceneTelemetry _buildTelemetry([
    OceanSceneLifecycleState? state,
    int? targetFps,
    double? measuredFps,
  ]) {
    final resolvedState = state ?? _computeState();
    final resolvedTarget = targetFps ?? _targetFpsFor(resolvedState);
    return OceanSceneTelemetry(
      sceneId: widget.sceneId,
      sceneLabel: widget.sceneLabel,
      depthTier: widget.depthTier,
      state: resolvedState,
      measuredFps: measuredFps ?? _measureFps(),
      targetFps: resolvedTarget,
      progress: _currentProgress(),
      tickCount: _tickCount,
    );
  }

  void _emitTelemetry(
    OceanSceneLifecycleState state, {
    required int targetFps,
    double? measuredFps,
  }) {
    final telemetry = _buildTelemetry(state, targetFps, measuredFps);
    OceanSceneRegistry.instance._report(telemetry);
    widget.onTelemetryChanged?.call(telemetry);
  }

  @override
  void dispose() {
    widget.controller?._detach();
    widget.scrollListenable?.removeListener(_handleScrollChanged);
    WidgetsBinding.instance.removeObserver(this);
    if (_route != null) oceanWaveRouteObserver.unsubscribe(this);
    _routeAnimation?.removeStatusListener(_handleRouteAnimationStatus);
    _tickerMode?.removeListener(_syncEngine);
    _stopTimer();
    _frameNotifier.dispose();
    OceanSceneRegistry.instance._unregister(widget.sceneId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hibernating = _hibernating;
    final showAnimated =
        !hibernating && !widget.reducedMotion && _routeTransitionComplete;

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: widget.hibernatedColor),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 360),
              reverseDuration: const Duration(milliseconds: 140),
              switchInCurve: Curves.easeOutCubic,
              child: hibernating
                  ? SizedBox.expand(
                      key: ValueKey('ocean-scene-hibernated-${widget.sceneId}'),
                    )
                  : Stack(
                      key: ValueKey('ocean-scene-active-${widget.sceneId}'),
                      fit: StackFit.expand,
                      children: [
                        RepaintBoundary(
                          child: widget.staticBackdropBuilder(context, size),
                        ),
                        if (showAnimated)
                          RepaintBoundary(
                            child: widget.animatedLayerBuilder(
                              context,
                              size,
                              _frameNotifier,
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}
