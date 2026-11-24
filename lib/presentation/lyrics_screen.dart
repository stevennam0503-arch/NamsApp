import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/lyrics_repository.dart';
import '../domain/lyric_line.dart';
import '../domain/song.dart';
import '../l10n/app_localizations.dart';
import 'music_controller.dart';
import 'ocean_waves.dart' show oceanWaveRouteObserver;

class LyricsScreen extends StatefulWidget {
  const LyricsScreen({required this.song, super.key});

  final Song song;

  @override
  State<LyricsScreen> createState() => _LyricsScreenState();
}

class _LyricsScreenState extends State<LyricsScreen>
    with WidgetsBindingObserver, RouteAware {
  final ScrollController _scrollController = ScrollController();
  late final Future<List<LyricLine>> _lyrics;
  MusicController? _controller;
  StreamSubscription<Duration>? _positionSubscription;
  PageRoute<dynamic>? _route;
  bool _routeIsTop = true;
  bool _appResumed = true;
  bool _observingPosition = false;
  int _activeIndex = -1;

  bool get _isScreenActive => _routeIsTop && _appResumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appResumed = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    final controller = context.read<MusicController>();
    _controller = controller;
    _lyrics = LyricsRepository().load(widget.song);
    _syncPositionListening();
    _lyrics.then((lines) => _updateActiveLine(controller.player.position, lines));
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
      _syncPositionListening();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    _syncPositionListening();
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
    _syncPositionListening();
  }

  void _syncPositionListening() {
    final controller = _controller;
    if (controller == null) return;
    if (_isScreenActive) {
      if (!_observingPosition) {
        _observingPosition = true;
        controller.player.addLivePositionObserver();
      }
      _positionSubscription ??=
          controller.player.positionStream.listen(_updateActiveLine);
      _updateActiveLine(controller.player.position);
    } else {
      if (_observingPosition) {
        _observingPosition = false;
        controller.player.removeLivePositionObserver();
      }
      unawaited(_positionSubscription?.cancel());
      _positionSubscription = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_route != null) oceanWaveRouteObserver.unsubscribe(this);
    if (_observingPosition) {
      _observingPosition = false;
      _controller?.player.removeLivePositionObserver();
    }
    unawaited(_positionSubscription?.cancel());
    _positionSubscription = null;
    _scrollController.dispose();
    super.dispose();
  }

  void _updateActiveLine(Duration position, [List<LyricLine>? supplied]) {
    unawaited(
        (supplied == null ? _lyrics : Future.value(supplied)).then((lines) {
      if (!mounted || lines.isEmpty) return;
      final index = activeLyricLineIndex(lines, position);
      if (index == _activeIndex) return;
      setState(() => _activeIndex = index);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        final offset = (index * 68.0)
            .clamp(0.0, _scrollController.position.maxScrollExtent)
            .toDouble();
        _scrollController.animateTo(
          offset,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      });
    }));
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.read<MusicController>();
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(widget.song.title)),
      body: FutureBuilder<List<LyricLine>>(
        future: _lyrics,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text(l10n.lyricsReadError));
          }
          final lines = snapshot.data;
          if (lines == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (lines.isEmpty) {
            return Center(child: Text(l10n.lyricsNotFound));
          }
          return ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
            itemCount: lines.length,
            itemBuilder: (context, index) {
              final active = index == _activeIndex;
              return InkWell(
                onTap: () => controller.seek(lines[index].at),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  constraints: const BoxConstraints(minHeight: 68),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    lines[index].text,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: active
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: 0.68),
                          fontWeight:
                              active ? FontWeight.bold : FontWeight.normal,
                        ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
