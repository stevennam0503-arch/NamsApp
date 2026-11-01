import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

final RouteObserver<PageRoute<dynamic>> oceanWaveRouteObserver =
    RouteObserver<PageRoute<dynamic>>();
Future<void> _videoDisposalBarrier = Future<void>.value();

class OceanWaveBackdrop extends StatefulWidget {
  const OceanWaveBackdrop({
    required this.child,
    required this.animated,
    this.borderRadius,
    super.key,
  });

  final Widget child;
  final bool animated;
  final BorderRadius? borderRadius;

  @override
  State<OceanWaveBackdrop> createState() => _OceanWaveBackdropState();
}

class _OceanWaveBackdropState extends State<OceanWaveBackdrop>
    with WidgetsBindingObserver, RouteAware {
  VideoPlayerController? _videoController;
  Future<bool>? _videoInitialization;
  PageRoute<dynamic>? _route;
  bool _routeIsTop = true;
  bool _appResumed = true;

  bool get _shouldPlay => widget.animated && _routeIsTop && _appResumed;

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
    _syncVideo();
  }

  @override
  void didUpdateWidget(covariant OceanWaveBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animated != widget.animated) _syncVideo();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    _syncVideo();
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
    _syncVideo();
  }

  void _syncVideo() {
    if (!_shouldPlay) {
      _releaseVideo();
      return;
    }

    final existingController = _videoController;
    if (existingController != null) {
      if (!existingController.value.isInitialized) return;
      if (_shouldPlay && !existingController.value.isPlaying) {
        unawaited(existingController.play());
      }
      return;
    }

    final controller = VideoPlayerController.asset(
      'assets/branding/ocean_wave.mp4',
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _videoController = controller;
    _videoInitialization = _initializeVideo(controller);
  }

  Future<bool> _initializeVideo(VideoPlayerController controller) async {
    try {
      await _videoDisposalBarrier;
      if (!mounted || !widget.animated || _videoController != controller) {
        return false;
      }
      await controller.initialize();
      if (!mounted || !widget.animated || _videoController != controller) {
        return false;
      }
      await controller.setLooping(true);
      await controller.setVolume(0);
      if (!mounted || !widget.animated || _videoController != controller) {
        return false;
      }
      if (_shouldPlay) await controller.play();
      if (mounted) setState(() {});
      return true;
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'ocean wave backdrop',
          context: ErrorDescription('while initializing the background video'),
        ),
      );
      if (_videoController == controller) {
        _videoController = null;
        _videoInitialization = null;
      }
      if (mounted) setState(() {});
      return false;
    }
  }

  void _releaseVideo() {
    final controller = _videoController;
    final initialization = _videoInitialization;
    _videoController = null;
    _videoInitialization = null;
    if (controller != null && initialization != null) {
      _videoDisposalBarrier = _videoDisposalBarrier.then((_) async {
        await initialization;
        await controller.dispose();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    oceanWaveRouteObserver.unsubscribe(this);
    _releaseVideo();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = RepaintBoundary(
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF06162D), Color(0xFF092746)],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            FutureBuilder<bool>(
              future: _videoInitialization,
              builder: (context, snapshot) {
                final controller = _videoController;
                if (snapshot.data != true ||
                    controller == null ||
                    !controller.value.isInitialized) {
                  return const SizedBox.shrink();
                }
                final size = controller.value.size;
                if (size.isEmpty) return const SizedBox.shrink();

                return Positioned.fill(
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: size.width,
                      height: size.height,
                      child: VideoPlayer(controller),
                    ),
                  ),
                );
              },
            ),
            const Positioned.fill(
              child: ColoredBox(color: Color(0x3306162D)),
            ),
            widget.child,
          ],
        ),
      ),
    );

    if (widget.borderRadius == null) return content;
    return ClipRRect(
      borderRadius: widget.borderRadius!,
      child: content,
    );
  }
}
