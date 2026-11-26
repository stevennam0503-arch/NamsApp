import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:provider/provider.dart';

import '../ocean/audit_mode_controller.dart';
import '../ocean/ocean_design_system.dart';
import '../ocean_waves.dart' show oceanWaveRouteObserver;
import 'ocean_demo_telemetry_hud.dart';
import 'ocean_eye_demo_background.dart';

/// Immutable demo track descriptor shared across Ocean Art Demo Studio screens.
@immutable
class DemoStudioSong {
  const DemoStudioSong({
    required this.id,
    required this.title,
    required this.artist,
    required this.folder,
    required this.duration,
    required this.playCount,
    required this.probabilityPct,
    required this.tags,
    required this.sampleLyric,
    this.isException = false,
    this.hasNamsIdeaPreset = false,
  });

  final int id;
  final String title;
  final String artist;
  final String folder;
  final Duration duration;
  final int playCount;
  final double probabilityPct;
  final List<String> tags;
  final String sampleLyric;
  final bool isException;
  final bool hasNamsIdeaPreset;
}

/// Tầng 2 — Con Mắt Đại Dương (Cinematic Pure Art NowPlaying Screen).
///
/// Milestone 2 upgrades:
/// - Preserves the full signature `OceanEyeDemoBackground` (Makoto Shinkai eye,
///   180 fish swirl, blink, hook/trash cycle) with strict covered hibernation.
/// - Pure Art Mode: unobstructed upper 55% for the living ocean eye, clean
///   song title (hides "Unknown artist"), subtle lyric whisper, crystal-clear
///   labeled glass pills for `8D` & `Live Space`, tabular-digit seek clock,
///   balanced transport controls.
/// - Natural gestures: swipe down anywhere to dismiss back to Home; swipe left
///   or right across the track title to skip with animated slide transition.
/// - Triple-Tap Audit Mode: reveals play count, `0.xxxx%` probability,
///   Least-Played exception chip, Mood Tag chips + add tag, Audio Engine /
///   Offload / NamsIdea status, and the live FPS/hibernation HUD.
class DemoNowPlayingScreen extends StatefulWidget {
  const DemoNowPlayingScreen({
    super.key,
    required this.songs,
    required this.initialIndex,
    required this.initialPlaying,
    required this.onSongIndexChanged,
    required this.onPlayingChanged,
    required this.onOpenQueue,
    required this.onOpenLyrics,
    required this.onOpenNamsIdea,
  });

  final List<DemoStudioSong> songs;
  final int initialIndex;
  final bool initialPlaying;
  final ValueChanged<int> onSongIndexChanged;
  final ValueChanged<bool> onPlayingChanged;
  final VoidCallback onOpenQueue;
  final ValueChanged<DemoStudioSong> onOpenLyrics;
  final VoidCallback onOpenNamsIdea;

  @override
  State<DemoNowPlayingScreen> createState() => _DemoNowPlayingScreenState();
}

class _DemoNowPlayingScreenState extends State<DemoNowPlayingScreen>
    with WidgetsBindingObserver, RouteAware {
  final OceanEyeDemoController _eyeController = OceanEyeDemoController();
  final ValueNotifier<Duration> _positionNotifier =
      ValueNotifier<Duration>(const Duration(seconds: 54));

  PageRoute<dynamic>? _route;
  Timer? _clockTimer;
  bool _routeIsTop = true;
  bool _appResumed = true;

  late int _index;
  late bool _isPlaying;
  bool _scrubbing = false;
  bool _eightDEnabled = false;
  bool _liveSpaceEnabled = true;
  bool _shuffleOn = true;
  int _repeatMode = 0; // 0: off, 1: once, 2: forever
  int _slideDirection = 1;
  final Map<int, bool> _exceptionOverrides = {};
  final Map<int, List<String>> _tagOverrides = {};

  DemoStudioSong get _song => widget.songs[_index];
  bool get _isException => _exceptionOverrides[_song.id] ?? _song.isException;
  List<String> get _tags => _tagOverrides[_song.id] ?? _song.tags;

  bool get _screenActive => _routeIsTop && _appResumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appResumed = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _index = widget.initialIndex.clamp(0, widget.songs.length - 1);
    _isPlaying = widget.initialPlaying;
    _syncClock();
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
      _syncClock();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    _syncClock();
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
    _syncClock();
    if (mounted) setState(() {});
  }

  void _syncClock() {
    _clockTimer?.cancel();
    _clockTimer = null;
    if (!_isPlaying || !_screenActive) return;
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_isPlaying || _scrubbing || !_screenActive) return;
      final next = _positionNotifier.value + const Duration(seconds: 1);
      if (next >= _song.duration) {
        _positionNotifier.value = Duration.zero;
      } else {
        _positionNotifier.value = next;
      }
    });
  }

  void _togglePlaying() {
    setState(() => _isPlaying = !_isPlaying);
    widget.onPlayingChanged(_isPlaying);
    _syncClock();
    HapticFeedback.lightImpact();
  }

  void _stepSong(int delta) {
    final nextIndex = (_index + delta + widget.songs.length) % widget.songs.length;
    setState(() {
      _slideDirection = delta >= 0 ? 1 : -1;
      _index = nextIndex;
      _positionNotifier.value = Duration.zero;
    });
    widget.onSongIndexChanged(nextIndex);
    HapticFeedback.selectionClick();
  }

  void _toggleEightD() {
    setState(() {
      _eightDEnabled = !_eightDEnabled;
      if (_eightDEnabled) _liveSpaceEnabled = false;
    });
    HapticFeedback.selectionClick();
  }

  void _toggleLiveSpace() {
    setState(() {
      _liveSpaceEnabled = !_liveSpaceEnabled;
      if (_liveSpaceEnabled) _eightDEnabled = false;
    });
    HapticFeedback.selectionClick();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_route != null) oceanWaveRouteObserver.unsubscribe(this);
    _clockTimer?.cancel();
    _positionNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final audit = context.watch<AuditModeController>();
    final cleanArtist = formatOceanArtist(_song.artist);

    return TickerMode(
      enabled: _screenActive,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 380) {
            HapticFeedback.selectionClick();
            Navigator.of(context).maybePop();
          }
        },
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (e) {
            if (_screenActive) _eyeController.triggerTap(e.localPosition);
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Signature living Ocean Eye (hibernates automatically when covered!)
              Positioned.fill(
                child: OceanEyeDemoBackground(
                  animate: _isPlaying &&
                      !audit.reducedMotion &&
                      !_scrubbing &&
                      _screenActive,
                  framesPerSecond: 24,
                  controller: _eyeController,
                ),
              ),
              // Cinema-grade bottom vignette protecting title & control legibility
              const Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.0, 0.42, 0.72, 1.0],
                        colors: [
                          Color(0x36020A16),
                          Color(0x00000000),
                          Color(0x52020B18),
                          Color(0xB8020812),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // Empty backdrop triple-tap trigger
              const Positioned.fill(
                child: OceanTripleTapZone(
                  key: Key('now-playing-backdrop-triple-tap'),
                  child: SizedBox.expand(),
                ),
              ),
              Scaffold(
                backgroundColor: Colors.transparent,
                appBar: AppBar(
                  centerTitle: true,
                  leading: IconButton(
                    key: const Key('now-playing-back-button'),
                    tooltip: 'Quay lại',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 28),
                  ),
                  title: const OceanTripleTapZone(
                    key: Key('now-playing-title-triple-tap'),
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      child: Text(
                        'ĐANG PHÁT',
                        style: TextStyle(
                          color: OceanPalette.foamPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 3.0,
                        ),
                      ),
                    ),
                  ),
                  actions: [
                    IconButton(
                      key: const Key('now-playing-lyrics-button'),
                      tooltip: 'Lời bài hát · Vịnh lân tinh đêm',
                      onPressed: () => widget.onOpenLyrics(_song),
                      icon: const Icon(Icons.lyrics_outlined),
                    ),
                    IconButton(
                      key: const Key('now-playing-queue-button'),
                      tooltip: 'Hàng đợi · Lòng biển cá heo',
                      onPressed: widget.onOpenQueue,
                      icon: const Icon(Icons.queue_music_rounded),
                    ),
                  ],
                ),
                body: SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      const OceanDemoTelemetryHud(),
                      // Upper breathing sanctuary for the Ocean Eye
                      const Expanded(child: SizedBox.expand()),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Swipe left/right track stage
                            GestureDetector(
                              key: const Key('now-playing-swipe-track-stage'),
                              behavior: HitTestBehavior.opaque,
                              onHorizontalDragEnd: (details) {
                                final v = details.primaryVelocity ?? 0;
                                if (v < -220) {
                                  _stepSong(1);
                                } else if (v > 220) {
                                  _stepSong(-1);
                                }
                              },
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 280),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                transitionBuilder: (child, anim) {
                                  final beginX = 0.12 * _slideDirection;
                                  return FadeTransition(
                                    opacity: anim,
                                    child: SlideTransition(
                                      position: Tween<Offset>(
                                        begin: Offset(beginX, 0),
                                        end: Offset.zero,
                                      ).animate(anim),
                                      child: child,
                                    ),
                                  );
                                },
                                child: Column(
                                  key: ValueKey(_song.id),
                                  children: [
                                    Text(
                                      _song.title,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .headlineSmall
                                          ?.copyWith(
                                            color: OceanPalette.foamPrimary,
                                            fontWeight: FontWeight.w600,
                                            letterSpacing: 0.2,
                                            height: 1.2,
                                          ),
                                    ),
                                    if (cleanArtist != null) ...[
                                      const SizedBox(height: 5),
                                      Text(
                                        cleanArtist,
                                        textAlign: TextAlign.center,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(
                                              color: OceanPalette.mistSecondary,
                                              fontWeight: FontWeight.w400,
                                            ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                            // Subtle whispered lyric line (tap to rise to Tầng 1A Swells)
                            const SizedBox(height: 10),
                            GestureDetector(
                              onTap: () => widget.onOpenLyrics(_song),
                              child: Text(
                                _song.sampleLyric,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: OceanPalette.sunlitCyan
                                          .withValues(alpha: 0.72),
                                      fontStyle: FontStyle.italic,
                                      letterSpacing: 0.2,
                                    ),
                              ),
                            ),
                            // Hidden Audit / Management layer (only revealed on triple-tap!)
                            AuditRevealSection(
                              visible: audit.isAuditVisible,
                              child: Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: OceanGlassSurface(
                                  deep: true,
                                  borderRadius: 18,
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    10,
                                    12,
                                    10,
                                  ),
                                  child: Column(
                                    children: [
                                      Text(
                                        '${_song.playCount} lượt nghe · Xác suất ${_song.probabilityPct.toStringAsFixed(4)}%',
                                        key: const Key('now-playing-audit-stats'),
                                        style: oceanTabularStyle(
                                          Theme.of(context)
                                              .textTheme
                                              .labelMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                          color: OceanPalette.biolumAqua,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Engine: Media3 · Offload OFF${_song.hasNamsIdeaPreset ? ' · NamsIdea Preset' : ''}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              color: OceanPalette.subtleTertiary,
                                              fontSize: 10.5,
                                            ),
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        alignment: WrapAlignment.center,
                                        children: [
                                          OceanGlassPill(
                                            key: const Key(
                                              'now-playing-audit-exception-chip',
                                            ),
                                            compact: true,
                                            primary: _isException,
                                            icon: _isException
                                                ? Icons.do_not_disturb_on
                                                : Icons
                                                    .do_not_disturb_on_outlined,
                                            label: 'Ngoại lệ Nghe ít nhất',
                                            onTap: () => setState(() {
                                              _exceptionOverrides[_song.id] =
                                                  !_isException;
                                            }),
                                          ),
                                          for (final tag in _tags)
                                            OceanGlassPill(
                                              compact: true,
                                              label: tag,
                                              icon: Icons.close_rounded,
                                              onTap: () => setState(() {
                                                final next = List<String>.of(_tags)
                                                  ..remove(tag);
                                                _tagOverrides[_song.id] = next;
                                              }),
                                            ),
                                          OceanGlassPill(
                                            compact: true,
                                            icon: Icons.add_rounded,
                                            label: 'Gắn tag',
                                            onTap: () => setState(() {
                                              final next = List<String>.of(_tags);
                                              if (!next.contains('San hô')) {
                                                next.add('San hô');
                                              }
                                              _tagOverrides[_song.id] = next;
                                            }),
                                          ),
                                          OceanGlassPill(
                                            compact: true,
                                            icon: Icons.auto_fix_high_rounded,
                                            label: 'NamsIdea',
                                            accent: OceanPalette.warmAmber,
                                            onTap: widget.onOpenNamsIdea,
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            // Crystal-clear labeled spatial pills (no cryptic stadium icon!)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                OceanGlassPill(
                                  key: const Key('now-playing-8d-pill'),
                                  compact: true,
                                  primary: _eightDEnabled,
                                  icon: Icons.threed_rotation_rounded,
                                  label: '8D Không gian',
                                  onTap: _toggleEightD,
                                ),
                                const SizedBox(width: 10),
                                OceanGlassPill(
                                  key: const Key('now-playing-livespace-pill'),
                                  compact: true,
                                  primary: _liveSpaceEnabled,
                                  icon: Icons.surround_sound_rounded,
                                  label: 'Live Space',
                                  onTap: _toggleLiveSpace,
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            // Bioluminescent seek bar with tabular digits
                            ValueListenableBuilder<Duration>(
                              valueListenable: _positionNotifier,
                              builder: (context, position, _) {
                                final totalMs = _song.duration.inMilliseconds;
                                final progress = totalMs <= 0
                                    ? 0.0
                                    : (position.inMilliseconds / totalMs)
                                        .clamp(0.0, 1.0);
                                return Column(
                                  children: [
                                    SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: 2.8,
                                        thumbShape: const RoundSliderThumbShape(
                                          enabledThumbRadius: 6,
                                        ),
                                        overlayShape:
                                            const RoundSliderOverlayShape(
                                          overlayRadius: 15,
                                        ),
                                      ),
                                      child: Slider(
                                        value: progress,
                                        onChangeStart: (_) =>
                                            setState(() => _scrubbing = true),
                                        onChanged: (v) {
                                          _positionNotifier.value = Duration(
                                            milliseconds: (totalMs * v).round(),
                                          );
                                        },
                                        onChangeEnd: (_) =>
                                            setState(() => _scrubbing = false),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            _formatClock(position),
                                            style: oceanTabularStyle(
                                              Theme.of(context)
                                                  .textTheme
                                                  .labelSmall,
                                              color: OceanPalette.mistSecondary,
                                            ),
                                          ),
                                          Text(
                                            _formatClock(_song.duration),
                                            style: oceanTabularStyle(
                                              Theme.of(context)
                                                  .textTheme
                                                  .labelSmall,
                                              color: OceanPalette.mistSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 10),
                            // Balanced cinematic transport bar
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                IconButton(
                                  tooltip: 'Phát ngẫu nhiên',
                                  onPressed: () {
                                    setState(() => _shuffleOn = !_shuffleOn);
                                    HapticFeedback.selectionClick();
                                  },
                                  icon: Icon(
                                    Icons.shuffle_rounded,
                                    size: 22,
                                    color: _shuffleOn
                                        ? OceanPalette.biolumAqua
                                        : OceanPalette.subtleTertiary,
                                  ),
                                ),
                                IconButton(
                                  key: const Key('now-playing-prev-button'),
                                  iconSize: 32,
                                  color: OceanPalette.foamPrimary,
                                  onPressed: () => _stepSong(-1),
                                  icon: const Icon(Icons.skip_previous_rounded),
                                ),
                                OceanGlassSurface(
                                  key: const Key('now-playing-play-button'),
                                  borderRadius: 999,
                                  deep: true,
                                  highlighted: true,
                                  padding: const EdgeInsets.all(15),
                                  onTap: _togglePlaying,
                                  child: Icon(
                                    _isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    size: 32,
                                    color: OceanPalette.foamPrimary,
                                  ),
                                ),
                                IconButton(
                                  key: const Key('now-playing-next-button'),
                                  iconSize: 32,
                                  color: OceanPalette.foamPrimary,
                                  onPressed: () => _stepSong(1),
                                  icon: const Icon(Icons.skip_next_rounded),
                                ),
                                IconButton(
                                  tooltip: 'Lặp lại',
                                  onPressed: () {
                                    setState(
                                      () => _repeatMode = (_repeatMode + 1) % 3,
                                    );
                                    HapticFeedback.selectionClick();
                                  },
                                  icon: Icon(
                                    _repeatMode == 1
                                        ? Icons.repeat_one_rounded
                                        : Icons.repeat_rounded,
                                    size: 22,
                                    color: _repeatMode == 0
                                        ? OceanPalette.subtleTertiary
                                        : OceanPalette.biolumAqua,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _formatClock(Duration duration) =>
    '${duration.inMinutes.toString().padLeft(2, '0')}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';
