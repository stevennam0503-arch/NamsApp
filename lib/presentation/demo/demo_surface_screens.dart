import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:provider/provider.dart';

import '../ocean/audit_mode_controller.dart';
import '../ocean/ocean_design_system.dart';
import '../ocean/ocean_scene_host.dart';
import '../ocean/scenes/breaching_fish_surface_scene.dart';
import '../ocean/scenes/ocean_swell_surface_scene.dart';
import '../ocean/scenes/painterly_dolphin_reef_scene.dart';
import 'demo_now_playing_screen.dart';
import 'ocean_demo_telemetry_hud.dart';

/// Tầng 3 — Hàng đợi Cá Heo (Milestone 3 Painterly Coral Reef & Dolphin).
class DemoQueueReefScreen extends StatefulWidget {
  const DemoQueueReefScreen({
    super.key,
    required this.songs,
    required this.initialCurrentIndex,
    required this.initialNextIndex,
    required this.isPlaying,
    required this.onQueueUpdated,
  });

  final List<DemoStudioSong> songs;
  final int initialCurrentIndex;
  final int initialNextIndex;
  final bool isPlaying;
  final void Function(int currentIndex, int nextIndex) onQueueUpdated;

  @override
  State<DemoQueueReefScreen> createState() => _DemoQueueReefScreenState();
}

class _DemoQueueReefScreenState extends State<DemoQueueReefScreen> {
  final OceanSceneController _sceneController = OceanSceneController();
  late int _currentIndex;
  late int _nextIndex;

  DemoStudioSong get _currentSong => widget.songs[_currentIndex];
  DemoStudioSong get _nextSong => widget.songs[_nextIndex];

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialCurrentIndex.clamp(0, widget.songs.length - 1);
    _nextIndex = widget.initialNextIndex.clamp(0, widget.songs.length - 1);
  }

  void _playNextNow() {
    final newCurrent = _nextIndex;
    var newNext = (newCurrent + 1) % widget.songs.length;
    if (newNext == newCurrent && widget.songs.length > 1) {
      newNext = (newNext + 1) % widget.songs.length;
    }
    setState(() {
      _currentIndex = newCurrent;
      _nextIndex = newNext;
    });
    widget.onQueueUpdated(newCurrent, newNext);
  }

  void _swapDemoNext() {
    var candidate = (_nextIndex + 1) % widget.songs.length;
    if (candidate == _currentIndex && widget.songs.length > 1) {
      candidate = (candidate + 1) % widget.songs.length;
    }
    setState(() => _nextIndex = candidate);
    widget.onQueueUpdated(_currentIndex, candidate);
  }

  @override
  Widget build(BuildContext context) {
    final audit = context.watch<AuditModeController>();
    final cleanNextArtist = formatOceanArtist(_nextSong.artist);
    final subtitle = audit.isAuditVisible
        ? [
            if (cleanNextArtist != null) cleanNextArtist,
            '${_nextSong.playCount} lượt nghe · LeastPlayed',
          ].join(' · ')
        : (cleanNextArtist ?? '');

    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: OceanPalette.trenchInk,
      appBar: AppBar(
        centerTitle: true,
        title: const OceanTripleTapZone(
          key: Key('queue-title-triple-tap'),
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Text(
              'HÀNG ĐỢI',
              style: TextStyle(
                color: OceanPalette.foamPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                letterSpacing: 3.0,
              ),
            ),
          ),
        ),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: PainterlyDolphinReefScene(
              controller: _sceneController,
              hasDolphinSong: true,
              badgeLabel: 'Bài tiếp theo',
              songTitle: _nextSong.title,
              songSubtitle: subtitle,
              tapHint: 'Chạm cá heo để phát ngay',
              reducedMotion: audit.reducedMotion,
              paused: !widget.isPlaying,
              onDolphinTap: _playNextNow,
            ),
          ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + kToolbarHeight + 4,
            left: 0,
            right: 0,
            child: OceanDemoTelemetryHud(activeController: _sceneController),
          ),
          Positioned(
            left: 18,
            right: 18,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OceanGlassPill(
                      compact: true,
                      icon: widget.isPlaying
                          ? Icons.graphic_eq_rounded
                          : Icons.pause_rounded,
                      label: 'Đang phát: ${_currentSong.title}',
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        OceanGlassPill(
                          key: const Key('demo-queue-play-next'),
                          icon: Icons.play_arrow_rounded,
                          label: 'Phát ngay',
                          primary: true,
                          onTap: _playNextNow,
                        ),
                        const SizedBox(width: 12),
                        OceanGlassPill(
                          key: const Key('demo-queue-swap-next'),
                          icon: Icons.shuffle_rounded,
                          label: 'Đổi bài khác',
                          onTap: _swapDemoNext,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tầng 1A — Lời bài hát trên Mặt Biển Sóng Lớn (Milestone 4).
class DemoSwellLyricsScreen extends StatefulWidget {
  const DemoSwellLyricsScreen({
    super.key,
    required this.song,
  });

  final DemoStudioSong song;

  @override
  State<DemoSwellLyricsScreen> createState() => _DemoSwellLyricsScreenState();
}

class _DemoSwellLyricsScreenState extends State<DemoSwellLyricsScreen> {
  final GlobalKey<OceanSwellSurfaceSceneState> _swellsKey =
      GlobalKey<OceanSwellSurfaceSceneState>();
  final OceanSceneController _sceneController = OceanSceneController();
  final ValueNotifier<bool> _scrolling = ValueNotifier<bool>(false);
  Timer? _scrollResumeTimer;
  int _activeLine = 2;

  static const List<String> _sampleLines = [
    'Đêm buông nhẹ trên mặt nước bao la',
    'Nghe tiếng sóng cuộn sâu từ phương xa',
    'Ánh trăng tan thành vệt bạc lung linh',
    'Mang theo khúc nhạc cũ về bên mình',
    'Hai dòng biển gặp nhau chẳng vội vã',
    'Gió mang hơi muối dịu mát làn da',
    'Nếu ngoài kia còn muôn ngàn bộn bề',
    'Hãy thả trôi theo từng nhịp sóng vỗ về',
    'Mắt đại dương khẽ chớp giữa đêm thâu',
    'Gói trọn âm thanh lắng đọng đáy sâu',
  ];

  bool _handleScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollStartNotification) {
      _scrollResumeTimer?.cancel();
      if (!_scrolling.value) _scrolling.value = true;
    } else if (notification is ScrollEndNotification) {
      _scrollResumeTimer?.cancel();
      _scrollResumeTimer = Timer(const Duration(milliseconds: 200), () {
        if (mounted && _scrolling.value) _scrolling.value = false;
      });
    }
    return false;
  }

  @override
  void dispose() {
    _scrollResumeTimer?.cancel();
    _scrolling.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final audit = context.watch<AuditModeController>();
    final cleanArtist = formatOceanArtist(widget.song.artist);

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportSize = constraints.biggest;
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: OceanSwellSurfaceScene(
                key: _swellsKey,
                controller: _sceneController,
                scrollListenable: _scrolling,
                reducedMotion: audit.reducedMotion,
              ),
            ),
            // Gentle reading-corridor scrim so lyrics always stay crisp over swells
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.0, 0.25, 0.72, 1.0],
                      colors: [
                        Color(0x52020B17),
                        Color(0x28020B17),
                        Color(0x40020B17),
                        Color(0x9A020812),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: OceanTripleTapZone(
                key: const Key('lyrics-backdrop-triple-tap'),
                onSingleTap: (d) => _swellsKey.currentState
                    ?.triggerWaveTouch(d.localPosition, viewportSize),
                child: const SizedBox.expand(),
              ),
            ),
            Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                centerTitle: true,
                title: const OceanTripleTapZone(
                  key: Key('lyrics-title-triple-tap'),
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Text(
                      'LỜI BÀI HÁT',
                      style: TextStyle(
                        color: OceanPalette.foamPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 3.0,
                      ),
                    ),
                  ),
                ),
              ),
              body: SafeArea(
                top: false,
                child: Column(
                  children: [
                    OceanDemoTelemetryHud(activeController: _sceneController),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 2, 24, 12),
                      child: Column(
                        children: [
                          Text(
                            widget.song.title,
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  color: OceanPalette.biolumAqua,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          if (cleanArtist != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              cleanArtist,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: OceanPalette.mistSecondary),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Expanded(
                      child: NotificationListener<ScrollNotification>(
                        onNotification: _handleScroll,
                        child: ListView.builder(
                          key: const Key('demo-lyrics-list'),
                          padding: const EdgeInsets.fromLTRB(26, 20, 26, 90),
                          itemCount: _sampleLines.length,
                          itemBuilder: (context, index) {
                            final isActive = index == _activeLine;
                            return GestureDetector(
                              onTap: () {
                                setState(() => _activeLine = index);
                                HapticFeedback.selectionClick();
                              },
                              child: AnimatedPadding(
                                duration: const Duration(milliseconds: 260),
                                padding: EdgeInsets.symmetric(
                                  vertical: isActive ? 14 : 9,
                                ),
                                child: AnimatedDefaultTextStyle(
                                  duration: const Duration(milliseconds: 260),
                                  style: (isActive
                                          ? Theme.of(context)
                                              .textTheme
                                              .headlineSmall
                                          : Theme.of(context)
                                              .textTheme
                                              .titleMedium)!
                                      .copyWith(
                                    color: isActive
                                        ? OceanPalette.foamPrimary
                                        : OceanPalette.mistSecondary
                                            .withValues(alpha: 0.45),
                                    fontWeight: isActive
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    height: 1.45,
                                    shadows: isActive
                                        ? [
                                            Shadow(
                                              color: OceanPalette.biolumAqua
                                                  .withValues(alpha: 0.42),
                                              blurRadius: 16,
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: Text(
                                    _sampleLines[index],
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Tầng 1B — Danh sách phát & Thống kê trên Mặt Biển Cá Nhảy Bọt Nước Vật Lý
/// (Milestone 4).
class DemoBreachingSurfaceHubScreen extends StatefulWidget {
  const DemoBreachingSurfaceHubScreen({
    super.key,
    required this.songs,
    this.initialTab = 0, // 0 = Danh sách phát, 1 = Thống kê
  });

  final List<DemoStudioSong> songs;
  final int initialTab;

  @override
  State<DemoBreachingSurfaceHubScreen> createState() =>
      _DemoBreachingSurfaceHubScreenState();
}

class _DemoBreachingSurfaceHubScreenState
    extends State<DemoBreachingSurfaceHubScreen> {
  final GlobalKey<BreachingFishSurfaceSceneState> _surfaceKey =
      GlobalKey<BreachingFishSurfaceSceneState>();
  final OceanSceneController _sceneController = OceanSceneController();
  final ValueNotifier<bool> _scrolling = ValueNotifier<bool>(false);
  Timer? _scrollResumeTimer;
  late int _tab;

  static const _demoPlaylists = [
    (name: 'Đêm khuya ngoài khơi', count: 24, duration: '1 giờ 32 phút'),
    (name: 'Lofi & Mưa nhẹ', count: 41, duration: '2 giờ 18 phút'),
    (name: 'Không gian 8D tuyển chọn', count: 16, duration: '58 phút'),
  ];

  static const _dailyMinutes = [
    (day: 'T2', mins: 34),
    (day: 'T3', mins: 52),
    (day: 'T4', mins: 28),
    (day: 'T5', mins: 67),
    (day: 'T6', mins: 45),
    (day: 'T7', mins: 84),
    (day: 'CN', mins: 61),
  ];

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 1);
  }

  bool _handleScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollStartNotification) {
      _scrollResumeTimer?.cancel();
      if (!_scrolling.value) _scrolling.value = true;
    } else if (notification is ScrollEndNotification) {
      _scrollResumeTimer?.cancel();
      _scrollResumeTimer = Timer(const Duration(milliseconds: 200), () {
        if (mounted && _scrolling.value) _scrolling.value = false;
      });
    }
    return false;
  }

  @override
  void dispose() {
    _scrollResumeTimer?.cancel();
    _scrolling.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final audit = context.watch<AuditModeController>();
    final sortedTop = List<DemoStudioSong>.of(widget.songs)
      ..sort((a, b) => b.playCount.compareTo(a.playCount));

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportSize = constraints.biggest;
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: BreachingFishSurfaceScene(
                key: _surfaceKey,
                controller: _sceneController,
                scrollListenable: _scrolling,
                reducedMotion: audit.reducedMotion,
                waterlineFraction: 0.36,
              ),
            ),
            Positioned.fill(
              child: OceanTripleTapZone(
                key: const Key('breach-backdrop-triple-tap'),
                onSingleTap: (d) => _surfaceKey.currentState
                    ?.triggerBreachAt(d.localPosition, viewportSize),
                child: const SizedBox.expand(),
              ),
            ),
            Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                centerTitle: true,
                title: OceanTripleTapZone(
                  key: const Key('breach-title-triple-tap'),
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Text(
                      _tab == 0 ? 'DANH SÁCH PHÁT' : 'THỐNG KÊ',
                      style: const TextStyle(
                        color: OceanPalette.foamPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 3.0,
                      ),
                    ),
                  ),
                ),
              ),
              body: SafeArea(
                top: false,
                child: NotificationListener<ScrollNotification>(
                  onNotification: _handleScroll,
                  child: ListView(
                    key: const Key('demo-breach-list'),
                    padding: const EdgeInsets.fromLTRB(0, 4, 0, 36),
                    children: [
                      OceanDemoTelemetryHud(activeController: _sceneController),
                      // Open sea horizon window: tap anywhere here to summon a
                      // breaching fish with real splash droplet physics!
                      GestureDetector(
                        key: const Key('breach-summon-water-window'),
                        behavior: HitTestBehavior.translucent,
                        onTapUp: (d) => _surfaceKey.currentState
                            ?.triggerBreachAt(d.globalPosition, viewportSize),
                        child: SizedBox(
                          height: 175,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: OceanGlassPill(
                                compact: true,
                                icon: Icons.touch_app_outlined,
                                label: 'Chạm mặt biển để gọi cá nhảy & bọt nước',
                                onTap: () => _surfaceKey.currentState
                                    ?.triggerBreachAt(
                                  Offset(
                                    viewportSize.width * 0.5,
                                    viewportSize.height * 0.36,
                                  ),
                                  viewportSize,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Clean ocean-glass segmented toggle between Playlists & Statistics
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            OceanGlassPill(
                              key: const Key('surface-tab-playlists'),
                              primary: _tab == 0,
                              icon: Icons.queue_music_rounded,
                              label: 'Danh sách phát',
                              onTap: () => setState(() => _tab = 0),
                            ),
                            const SizedBox(width: 10),
                            OceanGlassPill(
                              key: const Key('surface-tab-stats'),
                              primary: _tab == 1,
                              icon: Icons.bar_chart_rounded,
                              label: 'Thống kê',
                              onTap: () => setState(() => _tab = 1),
                            ),
                          ],
                        ),
                      ),
                      if (_tab == 0) ...[
                        for (final pl in _demoPlaylists)
                          OceanGlassSurface(
                            margin: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 5,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            borderRadius: 20,
                            onTap: () {
                              _surfaceKey.currentState?.triggerBreachAt(
                                Offset(
                                  viewportSize.width * 0.45,
                                  viewportSize.height * 0.36,
                                ),
                                viewportSize,
                              );
                            },
                            child: Row(
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(14),
                                    color: OceanPalette.biolumAqua
                                        .withValues(alpha: 0.14),
                                    border: Border.all(
                                      color: OceanPalette.biolumAqua
                                          .withValues(alpha: 0.36),
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.waves_rounded,
                                    color: OceanPalette.biolumAqua,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        pl.name,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(
                                              color: OceanPalette.foamPrimary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${pl.count} bài hát · ${pl.duration}',
                                        style: oceanTabularStyle(
                                          Theme.of(context).textTheme.bodySmall,
                                          color: OceanPalette.mistSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  color: OceanPalette.subtleTertiary,
                                ),
                              ],
                            ),
                          ),
                      ] else ...[
                        OceanGlassSurface(
                          key: const Key('demo-stats-weekly-card'),
                          margin: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 5,
                          ),
                          padding: const EdgeInsets.all(18),
                          borderRadius: 22,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'THỜI LƯỢNG NGHE 7 NGÀY QUA',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: OceanPalette.biolumAqua,
                                      letterSpacing: 1.6,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '6 giờ 11 phút',
                                style: oceanTabularStyle(
                                  Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                  color: OceanPalette.foamPrimary,
                                ),
                              ),
                              const SizedBox(height: 16),
                              SizedBox(
                                height: 92,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    for (final item in _dailyMinutes)
                                      Expanded(
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.end,
                                          children: [
                                            Container(
                                              width: 18,
                                              height:
                                                  (item.mins / 84.0 * 64.0)
                                                      .clamp(8.0, 64.0),
                                              decoration: BoxDecoration(
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                                gradient: const LinearGradient(
                                                  begin: Alignment.topCenter,
                                                  end: Alignment.bottomCenter,
                                                  colors: [
                                                    OceanPalette.lanternGlow,
                                                    OceanPalette.currentTeal,
                                                  ],
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              item.day,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .labelSmall
                                                  ?.copyWith(
                                                    color: OceanPalette
                                                        .subtleTertiary,
                                                    fontSize: 10.5,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
                          child: Text(
                            'NGHE NHIỀU NHẤT',
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                  color: OceanPalette.mistSecondary,
                                  letterSpacing: 1.7,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                        for (var i = 0; i < 4 && i < sortedTop.length; i++)
                          OceanGlassSurface(
                            margin: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            borderRadius: 18,
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 24,
                                  child: Text(
                                    '#${i + 1}',
                                    style: oceanTabularStyle(
                                      Theme.of(context)
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                      color: OceanPalette.biolumAqua,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    sortedTop[i].title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: OceanPalette.foamPrimary,
                                          fontWeight: FontWeight.w500,
                                        ),
                                  ),
                                ),
                                Text(
                                  '${sortedTop[i].playCount} lượt',
                                  style: oceanTabularStyle(
                                    Theme.of(context).textTheme.labelSmall,
                                    color: OceanPalette.mistSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
