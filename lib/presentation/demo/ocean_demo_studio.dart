import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:provider/provider.dart';

import '../ocean/audit_mode_controller.dart';
import '../ocean/ocean_design_system.dart';
import '../ocean/ocean_scene_host.dart';
import '../ocean_route_lifecycle.dart';
import '../widgets/dolphin_reef_scene.dart';
import 'ocean_demo_telemetry_hud.dart';
import 'ocean_eye_demo_background.dart';

/// Immutable mock track used strictly inside DemoUI (`nam_lab.apk`) so we can
/// evaluate every screen, transition, and pure-art vs triple-tap audit layout
/// without touching production SQLite or audio playback.
@immutable
class _DemoSong {
  const _DemoSong({
    required this.id,
    required this.title,
    required this.artist,
    required this.duration,
    required this.playCount,
    required this.probabilityPct,
    required this.tags,
    this.isException = false,
  });

  final int id;
  final String title;
  final String artist;
  final Duration duration;
  final int playCount;
  final double probabilityPct;
  final List<String> tags;
  final bool isException;
}

const List<_DemoSong> _demoLibrary = [
  _DemoSong(
    id: 1,
    title: 'Một Ngày Mãi Mãi',
    artist: 'Ocean Studio',
    duration: Duration(minutes: 3, seconds: 42),
    playCount: 4,
    probabilityPct: 0.0427,
    tags: ['Đêm khuya', 'Chill'],
  ),
  _DemoSong(
    id: 2,
    title: 'Dạo Này',
    artist: 'Unknown artist',
    duration: Duration(minutes: 4, seconds: 11),
    playCount: 1,
    probabilityPct: 0.1428,
    tags: ['Lofi'],
  ),
  _DemoSong(
    id: 3,
    title: 'Vòng Suy Nghĩ (feat. Mai Âm Nhạc)',
    artist: 'Unknown artist',
    duration: Duration(minutes: 3, seconds: 29),
    playCount: 1,
    probabilityPct: 0.1428,
    tags: [],
  ),
  _DemoSong(
    id: 4,
    title: 'Lưu Niên',
    artist: 'Unknown artist',
    duration: Duration(minutes: 4, seconds: 05),
    playCount: 2,
    probabilityPct: 0.0892,
    tags: ['Hoài niệm'],
  ),
  _DemoSong(
    id: 5,
    title: 'Ngủ Quên',
    artist: 'JaceL',
    duration: Duration(minutes: 3, seconds: 54),
    playCount: 1,
    probabilityPct: 0.1428,
    tags: ['Mưa đêm'],
  ),
  _DemoSong(
    id: 6,
    title: 'Hoa Vô Sắc',
    artist: 'Unknown artist',
    duration: Duration(minutes: 4, seconds: 32),
    playCount: 4,
    probabilityPct: 0.0315,
    tags: ['Ballad'],
    isException: true,
  ),
  _DemoSong(
    id: 7,
    title: 'Chỉ Một Đêm Nữa Thôi',
    artist: 'MCK · tlinh',
    duration: Duration(minutes: 2, seconds: 58),
    playCount: 3,
    probabilityPct: 0.0612,
    tags: ['Đêm khuya'],
  ),
];

/// Interactive multi-depth Demo Studio root (Tầng 0: Trên Cao — Biển Đan Xen).
///
/// Milestone 1 validates:
/// - Clean airy Home layout with the `N A M S A P P` signature wordmark
/// - Zero text bleed under the floating glass mini-player
/// - Pure Art Mode vs Triple-Tap Audit Mode reveal & hide
/// - Strict single-active-scene hibernation (`0 fps` when covered)
/// - Staged 0 -> 5s progressive draw-in across all 6 depth destinations
class OceanDemoStudioHome extends StatefulWidget {
  const OceanDemoStudioHome({super.key});

  @override
  State<OceanDemoStudioHome> createState() => _OceanDemoStudioHomeState();
}

class _OceanDemoStudioHomeState extends State<OceanDemoStudioHome> {
  final OceanSceneController _sceneController = OceanSceneController();
  final ValueNotifier<bool> _scrolling = ValueNotifier<bool>(false);
  final List<({Offset normPos, double bornAt})> _ripples = [];
  Timer? _scrollResumeTimer;

  int _currentIndex = 0;
  int _nextIndex = 1;
  bool _isPlaying = true;
  bool _onlyUntagged = false;
  int _navTab = 0;
  double _lastElapsed = 0;

  _DemoSong get _currentSong => _demoLibrary[_currentIndex];
  _DemoSong get _nextSong => _demoLibrary[_nextIndex];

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

  void _addWaterRipple(TapUpDetails details, Size size) {
    if (size.isEmpty) return;
    final nx = (details.localPosition.dx / size.width).clamp(0.0, 1.0);
    final ny = (details.localPosition.dy / size.height).clamp(0.0, 1.0);
    _ripples.add((normPos: Offset(nx, ny), bornAt: _lastElapsed));
    if (_ripples.length > 5) _ripples.removeAt(0);
    _sceneController.requestInteractiveBoost(
      const Duration(milliseconds: 2200),
      fps: 28,
    );
  }

  void _openDepth(Widget screen) {
    Navigator.of(context).push(
      OceanDepthPageRoute<void>(builder: (_) => screen),
    );
  }

  void _openNowPlaying() {
    _openDepth(
      _DemoNowPlayingScreen(
        song: _currentSong,
        nextSong: _nextSong,
        isPlaying: _isPlaying,
        onTogglePlay: () => setState(() => _isPlaying = !_isPlaying),
        onNext: () => setState(() {
          _currentIndex = (_currentIndex + 1) % _demoLibrary.length;
          _nextIndex = (_currentIndex + 1) % _demoLibrary.length;
        }),
        onPrevious: () => setState(() {
          _currentIndex =
              (_currentIndex - 1 + _demoLibrary.length) % _demoLibrary.length;
          _nextIndex = (_currentIndex + 1) % _demoLibrary.length;
        }),
        onOpenQueue: _openQueue,
        onOpenLyrics: _openLyrics,
        onOpenAbyssal: () => _openAbyssal('NamsIdea · Phòng Không Gian'),
      ),
    );
  }

  void _openQueue() {
    _openDepth(
      _DemoQueueScreen(
        currentSong: _currentSong,
        nextSong: _nextSong,
        isPlaying: _isPlaying,
        onPlayNext: () => setState(() {
          _currentIndex = _nextIndex;
          _nextIndex = (_currentIndex + 1) % _demoLibrary.length;
        }),
        onSwapNext: () => setState(() {
          _nextIndex = (_nextIndex + 1) % _demoLibrary.length;
          if (_nextIndex == _currentIndex) {
            _nextIndex = (_nextIndex + 1) % _demoLibrary.length;
          }
        }),
      ),
    );
  }

  void _openLyrics() {
    _openDepth(_DemoOceanSwellLyricsScreen(song: _currentSong));
  }

  void _openBreachingSurface(String title) {
    _openDepth(_DemoBreachingSurfaceScreen(title: title));
  }

  void _openAbyssal(String title) {
    _openDepth(_DemoAbyssalShipwreckScreen(title: title));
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
    final visibleSongs = _onlyUntagged
        ? _demoLibrary.where((s) => s.tags.isEmpty).toList()
        : _demoLibrary;

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportSize = constraints.biggest;
        return Stack(
          fit: StackFit.expand,
          children: [
            // Tầng 0: Aerial Intertwining Seas (Chặng 1 staged canvas preview,
            // upgraded to full GLSL shader in Chặng 2).
            Positioned.fill(
              child: OceanSceneHost(
                sceneId: 'tier0-home-aerial',
                sceneLabel: 'Biển đan xen (Home)',
                depthTier: 'Tầng 0',
                hibernatedColor: OceanPalette.trenchInk,
                controller: _sceneController,
                revealDuration: const Duration(milliseconds: 4000),
                ambientFps: 20,
                reducedMotion: audit.reducedMotion,
                paused: !_isPlaying,
                scrollListenable: _scrolling,
                staticBackdropBuilder: (context, size) => const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF0A3956),
                        Color(0xFF061E38),
                        Color(0xFF041226),
                        Color(0xFF030B18),
                      ],
                    ),
                  ),
                ),
                animatedLayerBuilder: (context, size, frameListenable) =>
                    CustomPaint(
                  painter: _AerialPreviewPainter(
                    frameListenable: frameListenable,
                    ripples: _ripples,
                    onElapsed: (t) => _lastElapsed = t,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            // Empty-backdrop triple-tap + single-tap ripple listener behind UI.
            Positioned.fill(
              child: OceanTripleTapZone(
                key: const Key('home-backdrop-triple-tap'),
                onSingleTap: (d) => _addWaterRipple(d, viewportSize),
                child: const SizedBox.expand(),
              ),
            ),
            Scaffold(
              backgroundColor: Colors.transparent,
              extendBody: true,
              appBar: AppBar(
                titleSpacing: 20,
                title: const OceanTripleTapZone(
                  key: Key('home-wordmark-triple-tap'),
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: OceanWordmark(subtitle: 'Ocean Art Studio · Chặng 1'),
                  ),
                ),
                actions: [
                  if (audit.isAuditVisible)
                    IconButton(
                      key: const Key('home-audit-scan-button'),
                      tooltip: 'Quét thiết bị (Soát lỗi)',
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Demo: Quét thư viện nhạc mẫu hoàn tất.'),
                          ),
                        );
                      },
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  IconButton(
                    tooltip: 'Hàng đợi Cá Heo',
                    onPressed: _openQueue,
                    icon: const Icon(Icons.queue_music_rounded),
                  ),
                  PopupMenuButton<String>(
                    key: const Key('home-menu-button'),
                    icon: const Icon(Icons.more_horiz_rounded),
                    color: OceanPalette.glassFillDeep,
                    onSelected: (value) {
                      switch (value) {
                        case 'lyrics':
                          _openLyrics();
                        case 'playlists':
                          _openBreachingSurface('Danh sách phát');
                        case 'stats':
                          _openBreachingSurface('Thống kê');
                        case 'settings':
                          _openAbyssal('Cài đặt');
                        case 'tags':
                          _openAbyssal('Quản lý Tag');
                        case 'least_played_audit':
                          _openAbyssal('Soát lỗi Nghe ít nhất');
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'lyrics',
                        child: Text('Lời bài hát · Sóng lớn'),
                      ),
                      const PopupMenuItem(
                        value: 'playlists',
                        child: Text('Danh sách phát · Cá nhảy'),
                      ),
                      const PopupMenuItem(
                        value: 'stats',
                        child: Text('Thống kê · Cá nhảy'),
                      ),
                      const PopupMenuItem(
                        value: 'settings',
                        child: Text('Cài đặt · Đáy tàu đắm'),
                      ),
                      if (audit.isAuditVisible) ...[
                        const PopupMenuDivider(),
                        const PopupMenuItem(
                          value: 'tags',
                          child: Text('Quản lý Tag (Soát lỗi)'),
                        ),
                        const PopupMenuItem(
                          value: 'least_played_audit',
                          child: Text('Ngoại lệ / Bị chặn Nghe ít nhất'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              body: SafeArea(
                bottom: false,
                child: NotificationListener<ScrollNotification>(
                  onNotification: _handleScroll,
                  child: ListView(
                    key: const Key('demo-home-list'),
                    padding: const EdgeInsets.fromLTRB(0, 4, 0, 178),
                    children: [
                      OceanDemoTelemetryHud(activeController: _sceneController),
                      AuditRevealSection(
                        visible: audit.isAuditVisible,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OceanGlassPill(
                                key: const Key('home-audit-untagged-filter'),
                                compact: true,
                                icon: _onlyUntagged
                                    ? Icons.filter_alt_rounded
                                    : Icons.filter_alt_outlined,
                                label: 'Chưa gắn tag',
                                primary: _onlyUntagged,
                                onTap: () => setState(
                                  () => _onlyUntagged = !_onlyUntagged,
                                ),
                              ),
                              OceanGlassPill(
                                compact: true,
                                icon: Icons.bug_report_outlined,
                                label: 'Engine: Media3 · Offload OFF',
                                accent: OceanPalette.warmAmber,
                                onTap: () =>
                                    _openAbyssal('Soát lỗi Nghe ít nhất'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Subtle depth-journey quick portal for testing all 6 tiers
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'HÀNH TRÌNH 6 TẦNG ĐẠI DƯƠNG',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(
                                    color: OceanPalette.mistSecondary,
                                    letterSpacing: 1.8,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            Text(
                              'Chạm 3 lần NAMSAPP để soát lỗi',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(
                                    color: OceanPalette.subtleTertiary,
                                    fontSize: 10.5,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        height: 92,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          children: [
                            _DepthPortalCard(
                              key: const Key('portal-tier2-eye'),
                              tier: 'Tầng 2',
                              title: 'Con mắt đại dương',
                              subtitle: 'Đang phát',
                              icon: Icons.visibility_rounded,
                              accent: OceanPalette.biolumAqua,
                              onTap: _openNowPlaying,
                            ),
                            _DepthPortalCard(
                              key: const Key('portal-tier3-dolphin'),
                              tier: 'Tầng 3',
                              title: 'San hô & Cá heo',
                              subtitle: 'Hàng đợi 1 bài',
                              icon: Icons.water_rounded,
                              accent: OceanPalette.sunlitCyan,
                              onTap: _openQueue,
                            ),
                            _DepthPortalCard(
                              key: const Key('portal-tier1a-swells'),
                              tier: 'Tầng 1A',
                              title: 'Mặt biển sóng lớn',
                              subtitle: 'Lời bài hát',
                              icon: Icons.waves_rounded,
                              accent: const Color(0xFF7DD3FC),
                              onTap: _openLyrics,
                            ),
                            _DepthPortalCard(
                              key: const Key('portal-tier1b-breach'),
                              tier: 'Tầng 1B',
                              title: 'Cá nhảy bọt nước',
                              subtitle: 'Playlist · Thống kê',
                              icon: Icons.auto_awesome_rounded,
                              accent: const Color(0xFF93C5FD),
                              onTap: () => _openBreachingSurface(
                                'Playlist & Thống kê',
                              ),
                            ),
                            _DepthPortalCard(
                              key: const Key('portal-tier4-abyss'),
                              tier: 'Tầng 4',
                              title: 'Đáy tàu đắm',
                              subtitle: 'Cài đặt · Soát lỗi',
                              icon: Icons.flashlight_on_rounded,
                              accent: OceanPalette.warmAmber,
                              onTap: () => _openAbyssal('Cài đặt · Đáy Vực'),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                        child: Text(
                          'THƯ VIỆN MẪU',
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: OceanPalette.mistSecondary,
                                    letterSpacing: 1.8,
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                      ),
                      for (final song in visibleSongs)
                        _DemoSongRow(
                          song: song,
                          isCurrent: song.id == _currentSong.id,
                          showAuditMeta: audit.isAuditVisible,
                          onTap: () {
                            final idx =
                                _demoLibrary.indexWhere((s) => s.id == song.id);
                            setState(() {
                              _currentIndex = idx;
                              _nextIndex = (idx + 1) % _demoLibrary.length;
                              _isPlaying = true;
                            });
                          },
                        ),
                    ],
                  ),
                ),
              ),
              bottomNavigationBar: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Floating glass mini-player completely separated from list
                  // content (0 text bleed through!).
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                    child: OceanGlassSurface(
                      key: const Key('demo-mini-player'),
                      deep: true,
                      highlighted: _isPlaying,
                      borderRadius: 24,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      onTap: _openNowPlaying,
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: OceanPalette.biolumAqua
                                  .withValues(alpha: 0.14),
                              border: Border.all(
                                color: OceanPalette.biolumAqua
                                    .withValues(alpha: 0.45),
                              ),
                            ),
                            child: Icon(
                              _isPlaying
                                  ? Icons.graphic_eq_rounded
                                  : Icons.music_note_rounded,
                              color: OceanPalette.biolumAqua,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _currentSong.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleSmall
                                      ?.copyWith(
                                        color: OceanPalette.foamPrimary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                                if (formatOceanArtist(_currentSong.artist)
                                    case final artist?)
                                  Text(
                                    artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: OceanPalette.mistSecondary,
                                        ),
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () =>
                                setState(() => _isPlaying = !_isPlaying),
                            icon: Icon(
                              _isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: OceanPalette.foamPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  NavigationBar(
                    selectedIndex: _navTab,
                    onDestinationSelected: (i) {
                      setState(() => _navTab = i);
                      if (i == 2) _openBreachingSurface('Playlist & Thống kê');
                      if (i == 3) _openAbyssal('Cài đặt · Đáy Vực');
                    },
                    destinations: const [
                      NavigationDestination(
                        icon: Icon(Icons.library_music_outlined),
                        selectedIcon: Icon(Icons.library_music_rounded),
                        label: 'Tất cả',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.trending_up_rounded),
                        label: 'Nghe nhiều',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.waves_rounded),
                        label: 'Mặt biển',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.explore_outlined),
                        selectedIcon: Icon(Icons.explore_rounded),
                        label: 'Đáy vực',
                      ),
                    ],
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

class _DepthPortalCard extends StatelessWidget {
  const _DepthPortalCard({
    super.key,
    required this.tier,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.onTap,
  });

  final String tier;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 10),
        child: SizedBox(
          width: 158,
          child: OceanGlassSurface(
            borderRadius: 18,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 15, color: accent),
                    const SizedBox(width: 6),
                    Text(
                      tier.toUpperCase(),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: accent,
                            letterSpacing: 1.1,
                            fontWeight: FontWeight.w700,
                            fontSize: 10,
                          ),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: OceanPalette.foamPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 12.5,
                          ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: OceanPalette.subtleTertiary,
                            fontSize: 11,
                          ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
}

class _DemoSongRow extends StatelessWidget {
  const _DemoSongRow({
    required this.song,
    required this.isCurrent,
    required this.showAuditMeta,
    required this.onTap,
  });

  final _DemoSong song;
  final bool isCurrent;
  final bool showAuditMeta;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cleanArtist = formatOceanArtist(song.artist);
    final durationLabel = _formatDuration(song.duration);
    return OceanGlassSurface(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      borderRadius: 18,
      highlighted: isCurrent,
      onTap: onTap,
      child: Row(
        children: [
          Icon(
            isCurrent ? Icons.graphic_eq_rounded : Icons.music_note_rounded,
            size: 19,
            color: isCurrent
                ? OceanPalette.biolumAqua
                : OceanPalette.subtleTertiary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: isCurrent
                            ? OceanPalette.biolumAqua
                            : OceanPalette.foamPrimary,
                        fontWeight:
                            isCurrent ? FontWeight.w600 : FontWeight.w500,
                      ),
                ),
                if (cleanArtist != null || showAuditMeta) ...[
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (cleanArtist != null) cleanArtist,
                      if (showAuditMeta) '${song.playCount} lượt nghe',
                      if (showAuditMeta)
                        '${song.probabilityPct.toStringAsFixed(4)}%',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: oceanTabularStyle(
                      Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                          ),
                      color: OceanPalette.mistSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            durationLabel,
            style: oceanTabularStyle(
              Theme.of(context).textTheme.labelSmall,
              color: OceanPalette.subtleTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Tầng 2 — Con Mắt Đại Dương (NowPlaying Demo with Pure Art vs Triple-Tap
/// Audit reveal, swipe-down dismiss, and tabular timestamp digits).
class _DemoNowPlayingScreen extends StatefulWidget {
  const _DemoNowPlayingScreen({
    required this.song,
    required this.nextSong,
    required this.isPlaying,
    required this.onTogglePlay,
    required this.onNext,
    required this.onPrevious,
    required this.onOpenQueue,
    required this.onOpenLyrics,
    required this.onOpenAbyssal,
  });

  final _DemoSong song;
  final _DemoSong nextSong;
  final bool isPlaying;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onOpenQueue;
  final VoidCallback onOpenLyrics;
  final VoidCallback onOpenAbyssal;

  @override
  State<_DemoNowPlayingScreen> createState() => _DemoNowPlayingScreenState();
}

class _DemoNowPlayingScreenState extends State<_DemoNowPlayingScreen> {
  final OceanEyeDemoController _eyeController = OceanEyeDemoController();
  double _sliderValue = 0.28;
  bool _isPlaying = true;
  bool _scrubbing = false;

  @override
  void initState() {
    super.initState();
    _isPlaying = widget.isPlaying;
  }

  @override
  Widget build(BuildContext context) {
    final audit = context.watch<AuditModeController>();
    final cleanArtist = formatOceanArtist(widget.song.artist);
    final elapsed = Duration(
      milliseconds: (widget.song.duration.inMilliseconds * _sliderValue).round(),
    );

    return GestureDetector(
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) > 420) {
          Navigator.of(context).maybePop();
        }
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) => _eyeController.triggerTap(e.localPosition),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: OceanEyeDemoBackground(
                animate: _isPlaying && !audit.reducedMotion && !_scrubbing,
                framesPerSecond: 24,
                controller: _eyeController,
              ),
            ),
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.0, 0.48, 0.78, 1.0],
                      colors: [
                        Color(0x00000000),
                        Color(0x00000000),
                        Color(0x45000000),
                        Color(0x88000000),
                      ],
                    ),
                  ),
                ),
              ),
            ),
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
                title: OceanTripleTapZone(
                  key: const Key('now-playing-title-triple-tap'),
                  behavior: HitTestBehavior.opaque,
                  child: Text(
                    'ĐANG PHÁT',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: OceanPalette.foamPrimary,
                          letterSpacing: 2.8,
                          fontWeight: FontWeight.w500,
                        ),
                  ),
                ),
                actions: [
                  IconButton(
                    tooltip: 'Lời bài hát · Sóng lớn',
                    onPressed: widget.onOpenLyrics,
                    icon: const Icon(Icons.lyrics_outlined),
                  ),
                  IconButton(
                    tooltip: 'Hàng đợi Cá Heo',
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
                    const Expanded(child: SizedBox.expand()),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(26, 0, 26, 20),
                      child: Column(
                        children: [
                          Text(
                            widget.song.title,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(
                                  color: OceanPalette.foamPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          if (cleanArtist != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              cleanArtist,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(color: OceanPalette.mistSecondary),
                            ),
                          ],
                          // Hidden in Pure Art Mode; smoothly fades in on triple-tap!
                          AuditRevealSection(
                            visible: audit.isAuditVisible,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Column(
                                children: [
                                  Text(
                                    '${widget.song.playCount} lượt nghe · Xác suất ${widget.song.probabilityPct.toStringAsFixed(4)}%',
                                    key: const Key('now-playing-audit-stats'),
                                    style: oceanTabularStyle(
                                      Theme.of(context).textTheme.bodySmall,
                                      color: OceanPalette.biolumAqua,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      OceanGlassPill(
                                        compact: true,
                                        icon: Icons.do_not_disturb_on_outlined,
                                        label: 'Ngoại lệ Nghe ít nhất',
                                        onTap: widget.onOpenAbyssal,
                                      ),
                                      for (final tag in widget.song.tags)
                                        OceanGlassPill(
                                          compact: true,
                                          label: tag,
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Slider(
                            value: _sliderValue,
                            onChangeStart: (_) =>
                                setState(() => _scrubbing = true),
                            onChanged: (v) => setState(() => _sliderValue = v),
                            onChangeEnd: (_) =>
                                setState(() => _scrubbing = false),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _formatDuration(elapsed),
                                style: oceanTabularStyle(
                                  Theme.of(context).textTheme.bodySmall,
                                  color: OceanPalette.mistSecondary,
                                ),
                              ),
                              Text(
                                _formatDuration(widget.song.duration),
                                style: oceanTabularStyle(
                                  Theme.of(context).textTheme.bodySmall,
                                  color: OceanPalette.mistSecondary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                iconSize: 30,
                                onPressed: widget.onPrevious,
                                icon: const Icon(Icons.skip_previous_rounded),
                              ),
                              const SizedBox(width: 18),
                              OceanGlassSurface(
                                borderRadius: 999,
                                deep: true,
                                highlighted: true,
                                padding: const EdgeInsets.all(14),
                                onTap: () {
                                  setState(() => _isPlaying = !_isPlaying);
                                  widget.onTogglePlay();
                                },
                                child: Icon(
                                  _isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 32,
                                  color: OceanPalette.foamPrimary,
                                ),
                              ),
                              const SizedBox(width: 18),
                              IconButton(
                                iconSize: 30,
                                onPressed: widget.onNext,
                                icon: const Icon(Icons.skip_next_rounded),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Vuốt xuống để đóng · Chạm 3 lần để xem lượt nghe & tag',
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                  color: OceanPalette.subtleTertiary,
                                  fontSize: 10.5,
                                ),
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
    );
  }
}

/// Tầng 3 — Hàng đợi Cá Heo (live DolphinReefScene preview inside Studio).
class _DemoQueueScreen extends StatelessWidget {
  const _DemoQueueScreen({
    required this.currentSong,
    required this.nextSong,
    required this.isPlaying,
    required this.onPlayNext,
    required this.onSwapNext,
  });

  final _DemoSong currentSong;
  final _DemoSong nextSong;
  final bool isPlaying;
  final VoidCallback onPlayNext;
  final VoidCallback onSwapNext;

  @override
  Widget build(BuildContext context) {
    final audit = context.watch<AuditModeController>();
    final cleanNextArtist = formatOceanArtist(nextSong.artist);
    final subtitle = audit.isAuditVisible
        ? [
            if (cleanNextArtist != null) cleanNextArtist,
            '${nextSong.playCount} lượt nghe · LeastPlayed',
          ].join(' · ')
        : (cleanNextArtist ?? 'Sẵn sàng phát tiếp theo');

    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: OceanPalette.trenchInk,
      appBar: AppBar(
        centerTitle: true,
        title: OceanTripleTapZone(
          behavior: HitTestBehavior.opaque,
          child: Text(
            'HÀNG ĐỢI',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: OceanPalette.foamPrimary,
                  letterSpacing: 2.6,
                ),
          ),
        ),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: DolphinReefScene(
              animate: !audit.reducedMotion,
              hasDolphinSong: true,
              badgeLabel: 'Bài tiếp theo',
              songTitle: nextSong.title,
              songSubtitle: subtitle,
              tapHint: 'Chạm cá heo để phát ngay',
              onDolphinTap: onPlayNext,
            ),
          ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + kToolbarHeight + 4,
            left: 0,
            right: 0,
            child: const OceanDemoTelemetryHud(),
          ),
          Positioned(
            left: 18,
            right: 18,
            bottom: 24,
            child: SafeArea(
              top: false,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OceanGlassPill(
                    icon: Icons.play_arrow_rounded,
                    label: 'Phát ngay',
                    primary: true,
                    onTap: onPlayNext,
                  ),
                  const SizedBox(width: 12),
                  OceanGlassPill(
                    icon: Icons.shuffle_rounded,
                    label: 'Đổi bài khác',
                    onTap: onSwapNext,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tầng 1A — Mặt biển sóng lớn (Lyrics preview; full Gerstner swells in Chặng 4).
class _DemoOceanSwellLyricsScreen extends StatefulWidget {
  const _DemoOceanSwellLyricsScreen({required this.song});

  final _DemoSong song;

  @override
  State<_DemoOceanSwellLyricsScreen> createState() =>
      _DemoOceanSwellLyricsScreenState();
}

class _DemoOceanSwellLyricsScreenState
    extends State<_DemoOceanSwellLyricsScreen> {
  final OceanSceneController _controller = OceanSceneController();

  @override
  Widget build(BuildContext context) {
    final audit = context.watch<AuditModeController>();
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: OceanSceneHost(
            sceneId: 'tier1a-lyrics-swells',
            sceneLabel: 'Mặt biển sóng lớn (Lyrics)',
            depthTier: 'Tầng 1A',
            hibernatedColor: const Color(0xFF031122),
            controller: _controller,
            revealDuration: const Duration(milliseconds: 3500),
            ambientFps: 20,
            reducedMotion: audit.reducedMotion,
            staticBackdropBuilder: (_, __) => const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF071C36),
                    Color(0xFF041326),
                    Color(0xFF020B17),
                  ],
                ),
              ),
            ),
            animatedLayerBuilder: (_, __, frame) => CustomPaint(
              painter: _SwellPreviewPainter(frameListenable: frame),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        const Positioned.fill(
          child: OceanTripleTapZone(child: SizedBox.expand()),
        ),
        Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            centerTitle: true,
            title: const OceanTripleTapZone(
              behavior: HitTestBehavior.opaque,
              child: Text('LỜI BÀI HÁT'),
            ),
          ),
          body: SafeArea(
            child: Column(
              children: [
                OceanDemoTelemetryHud(activeController: _controller),
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.song.title,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(color: OceanPalette.biolumAqua),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            '“Giữa những cơn sóng lớn ngoài khơi đêm,\n'
                            'âm thanh trôi chậm như ánh trăng trên mặt biển…”',
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(
                                  color: OceanPalette.foamPrimary,
                                  height: 1.5,
                                  fontWeight: FontWeight.w400,
                                ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Khung thử nghiệm Tầng 1A · Sóng lớn chi tiết hoàn thiện ở Chặng 4',
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: OceanPalette.subtleTertiary),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Tầng 1B — Mặt biển cá nhảy & bọt nước vật lý (preview in Chặng 1, full
/// ballistic fish & droplet splash physics in Chặng 4).
class _DemoBreachingSurfaceScreen extends StatefulWidget {
  const _DemoBreachingSurfaceScreen({required this.title});

  final String title;

  @override
  State<_DemoBreachingSurfaceScreen> createState() =>
      _DemoBreachingSurfaceScreenState();
}

class _DemoBreachingSurfaceScreenState
    extends State<_DemoBreachingSurfaceScreen> {
  final OceanSceneController _controller = OceanSceneController();

  @override
  Widget build(BuildContext context) {
    final audit = context.watch<AuditModeController>();
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: OceanSceneHost(
            sceneId: 'tier1b-breaching-surface',
            sceneLabel: 'Mặt biển cá nhảy',
            depthTier: 'Tầng 1B',
            hibernatedColor: const Color(0xFF041428),
            controller: _controller,
            revealDuration: const Duration(milliseconds: 4000),
            ambientFps: 20,
            reducedMotion: audit.reducedMotion,
            staticBackdropBuilder: (_, __) => const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF092542),
                    Color(0xFF05182F),
                    Color(0xFF030E1D),
                  ],
                ),
              ),
            ),
            animatedLayerBuilder: (_, __, frame) => CustomPaint(
              painter: _SwellPreviewPainter(
                frameListenable: frame,
                accentColor: const Color(0xFF7DE8F5),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        Positioned.fill(
          child: OceanTripleTapZone(
            onSingleTap: (_) => _controller.requestInteractiveBoost(
              const Duration(milliseconds: 1800),
              fps: 30,
            ),
            child: const SizedBox.expand(),
          ),
        ),
        Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            title: OceanTripleTapZone(
              behavior: HitTestBehavior.opaque,
              child: Text(widget.title),
            ),
          ),
          body: SafeArea(
            child: Column(
              children: [
                OceanDemoTelemetryHud(activeController: _controller),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: OceanGlassSurface(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tầng 1B · Mặt biển cá nhảy & bọt nước vật lý',
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(color: OceanPalette.biolumAqua),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Chạm mặt biển để xem cơ chế boost 30 fps trong 1.8s rồi tự hạ về 20 fps. Hiệu ứng cá phóng & bọt nước vật lý đầy đủ sẽ lên ở Chặng 4.',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: OceanPalette.mistSecondary),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Tầng 4 — Đáy đại dương đen ngòm chạm phát sáng lộ tàu đắm
/// (proves eventDrivenIdle `0 fps` sleep + touch lantern 30 fps wake + random
/// 7-14s idle bioluminescent creature drift right in Chặng 1!).
class _DemoAbyssalShipwreckScreen extends StatefulWidget {
  const _DemoAbyssalShipwreckScreen({required this.title});

  final String title;

  @override
  State<_DemoAbyssalShipwreckScreen> createState() =>
      _DemoAbyssalShipwreckScreenState();
}

class _DemoAbyssalShipwreckScreenState
    extends State<_DemoAbyssalShipwreckScreen> {
  final OceanSceneController _controller = OceanSceneController();
  final List<({Offset normPos, double bornAt})> _lanterns = [];
  Timer? _idleCreatureTimer;
  double _lastElapsed = 0;

  @override
  void initState() {
    super.initState();
    _scheduleNextAbyssalCreature();
  }

  void _scheduleNextAbyssalCreature() {
    _idleCreatureTimer?.cancel();
    // Random 7-14s idle bioluminescent drift so abyss is alive yet sleeps at 0 fps.
    final delaySec = 7 + math.Random().nextInt(8);
    _idleCreatureTimer = Timer(Duration(seconds: delaySec), () {
      if (!mounted) return;
      _lanterns.add((
        normPos: Offset(0.2 + math.Random().nextDouble() * 0.6, 0.58),
        bornAt: _lastElapsed,
      ));
      if (_lanterns.length > 4) _lanterns.removeAt(0);
      _controller.wakeForAmbientEvent(
        const Duration(milliseconds: 3000),
        fps: 22,
      );
      _scheduleNextAbyssalCreature();
    });
  }

  void _igniteLantern(TapUpDetails details, Size size) {
    if (size.isEmpty) return;
    final nx = (details.localPosition.dx / size.width).clamp(0.0, 1.0);
    final ny = (details.localPosition.dy / size.height).clamp(0.0, 1.0);
    _lanterns.add((normPos: Offset(nx, ny), bornAt: _lastElapsed));
    if (_lanterns.length > 4) _lanterns.removeAt(0);
    HapticFeedback.selectionClick();
    _controller.requestInteractiveBoost(
      const Duration(milliseconds: 3000),
      fps: 30,
    );
  }

  @override
  void dispose() {
    _idleCreatureTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final audit = context.watch<AuditModeController>();
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: OceanSceneHost(
                sceneId: 'tier4-abyssal-shipwreck',
                sceneLabel: 'Đáy tàu đắm (Vực thẳm)',
                depthTier: 'Tầng 4',
                hibernatedColor: OceanPalette.abyssBlack,
                controller: _controller,
                revealDuration: const Duration(milliseconds: 2600),
                ambientFps: 22,
                eventDrivenIdle: true,
                reducedMotion: audit.reducedMotion,
                staticBackdropBuilder: (_, __) =>
                    const ColoredBox(color: OceanPalette.abyssBlack),
                animatedLayerBuilder: (_, __, frame) => CustomPaint(
                  painter: _AbyssalPreviewPainter(
                    frameListenable: frame,
                    lanterns: _lanterns,
                    onElapsed: (t) => _lastElapsed = t,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            Positioned.fill(
              child: OceanTripleTapZone(
                key: const Key('abyssal-touch-lantern-zone'),
                onSingleTap: (d) => _igniteLantern(d, size),
                child: const SizedBox.expand(),
              ),
            ),
            Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                title: OceanTripleTapZone(
                  behavior: HitTestBehavior.opaque,
                  child: Text(widget.title),
                ),
              ),
              body: SafeArea(
                child: Column(
                  children: [
                    OceanDemoTelemetryHud(activeController: _controller),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: OceanGlassSurface(
                        deep: true,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tầng 4 · Đáy đại dương đen ngòm',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(color: OceanPalette.lanternGlow),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Chạm bất kỳ chỗ nào vào nền đen để đèn phát quang soi lộ bóng tàu đắm (30 fps trong 3s rồi tự ngủ về 0 fps; 7–14s sẽ có đốm sáng tự trôi qua). Bản tàu đắm nghệ thuật chi tiết sẽ hoàn thiện ở Chặng 5.',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: OceanPalette.mistSecondary),
                            ),
                          ],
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

/// Lightweight Chặng 1 preview painter for Tầng 0 illustrating 3-stage 0->4s
/// progressive reveal (atmosphere -> interlacing currents -> luminous motes).
class _AerialPreviewPainter extends CustomPainter {
  _AerialPreviewPainter({
    required this.frameListenable,
    required this.ripples,
    required this.onElapsed,
  }) : super(repaint: frameListenable);

  final ValueListenable<OceanSceneFrame> frameListenable;
  final List<({Offset normPos, double bornAt})> ripples;
  final ValueChanged<double> onElapsed;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = frameListenable.value;
    onElapsed(frame.elapsedSeconds);
    final t = frame.elapsedSeconds;
    final p = frame.progress;

    // Stage 1: Atmospheric light & two ocean currents glow
    if (p.atmosphere > 0.01) {
      final leftGlow = Paint()
        ..shader = RadialGradient(
          center: Alignment(-0.55 + math.sin(t * 0.28) * 0.14, -0.35),
          radius: 1.05,
          colors: [
            OceanPalette.biolumAqua.withValues(alpha: 0.22 * p.atmosphere),
            Colors.transparent,
          ],
        ).createShader(Offset.zero & size);
      canvas.drawRect(Offset.zero & size, leftGlow);

      final rightGlow = Paint()
        ..shader = RadialGradient(
          center: Alignment(0.62 + math.cos(t * 0.22) * 0.12, 0.25),
          radius: 1.1,
          colors: [
            OceanPalette.deepIndigoCurrent
                .withValues(alpha: 0.34 * p.atmosphere),
            Colors.transparent,
          ],
        ).createShader(Offset.zero & size);
      canvas.drawRect(Offset.zero & size, rightGlow);
    }

    // Stage 2: Intertwining silk-like ocean current ribbons
    if (p.structure > 0.01) {
      for (var i = 0; i < 6; i++) {
        final path = Path();
        final baseX = size.width * (0.28 + i * 0.085);
        for (var y = -20.0; y <= size.height + 20; y += 26) {
          final ny = y / math.max(1.0, size.height);
          final weave = math.sin(ny * 5.2 - t * (0.55 + i * 0.06) + i * 1.1) *
                  (24 + i * 5) +
              math.cos(ny * 2.8 + t * 0.35 - i) * 14;
          final x = baseX + weave;
          if (y == -20.0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        final isAqua = i.isEven;
        final stroke = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (isAqua ? 2.4 : 3.2)
          ..color = (isAqua
                  ? OceanPalette.sunlitCyan
                  : const Color(0xFF4F8DFF))
              .withValues(alpha: (isAqua ? 0.17 : 0.14) * p.structure);
        canvas.drawPath(path, stroke);
      }
    }

    // Stage 3: Soft foam motes & touch ripples
    if (p.life > 0.01) {
      final dotPaint = Paint()..style = PaintingStyle.fill;
      for (var i = 0; i < 18; i++) {
        final seed = i * 1.713;
        final x = size.width *
            ((0.1 + 0.8 * ((math.sin(seed * 3.1) + 1) * 0.5)) +
                math.sin(t * 0.4 + seed) * 0.03);
        final y = (size.height * ((i / 18.0 + t * 0.018) % 1.0));
        dotPaint.color = OceanPalette.foamPrimary.withValues(
          alpha: (0.08 + 0.14 * ((math.sin(t + seed) + 1) * 0.5)) * p.life,
        );
        canvas.drawCircle(Offset(x, y), 1.4 + (i % 3) * 0.6, dotPaint);
      }
    }

    for (final ripple in ripples) {
      final age = t - ripple.bornAt;
      if (age < 0 || age > 2.0) continue;
      final k = (age / 2.0).clamp(0.0, 1.0);
      final center = Offset(
        ripple.normPos.dx * size.width,
        ripple.normPos.dy * size.height,
      );
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * (1 - k)
        ..color = OceanPalette.biolumAqua.withValues(alpha: 0.36 * (1 - k));
      canvas.drawCircle(center, 18 + k * 110, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _AerialPreviewPainter oldDelegate) => false;
}

class _SwellPreviewPainter extends CustomPainter {
  _SwellPreviewPainter({
    required this.frameListenable,
    this.accentColor = OceanPalette.biolumAqua,
  }) : super(repaint: frameListenable);

  final ValueListenable<OceanSceneFrame> frameListenable;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = frameListenable.value;
    final t = frame.elapsedSeconds;
    final p = frame.progress;
    if (p.atmosphere <= 0.01) return;

    for (var layer = 0; layer < 4; layer++) {
      final layerProgress = layer < 2 ? p.atmosphere : p.structure;
      if (layerProgress <= 0.01) continue;
      final baseY = size.height * (0.56 + layer * 0.105);
      final amp = (14.0 + layer * 6.0) * layerProgress;
      final path = Path()..moveTo(0, size.height);
      for (var x = 0.0; x <= size.width + 20; x += 20) {
        final nx = x / math.max(1.0, size.width);
        final y = baseY +
            math.sin(nx * math.pi * (2.2 + layer * 0.5) - t * (0.9 + layer * 0.25) + layer) *
                amp;
        path.lineTo(x, y);
      }
      path.lineTo(size.width, size.height);
      path.close();

      final fill = Paint()
        ..color = Color.lerp(
          const Color(0xFF0A2F4F),
          OceanPalette.abyssBlack,
          layer / 4.2,
        )!
            .withValues(alpha: 0.55 * layerProgress);
      canvas.drawPath(path, fill);

      final crest = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = accentColor.withValues(alpha: (0.28 - layer * 0.05) * p.life);
      canvas.drawPath(path, crest);
    }
  }

  @override
  bool shouldRepaint(covariant _SwellPreviewPainter oldDelegate) => false;
}

class _AbyssalPreviewPainter extends CustomPainter {
  _AbyssalPreviewPainter({
    required this.frameListenable,
    required this.lanterns,
    required this.onElapsed,
  }) : super(repaint: frameListenable);

  final ValueListenable<OceanSceneFrame> frameListenable;
  final List<({Offset normPos, double bornAt})> lanterns;
  final ValueChanged<double> onElapsed;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = frameListenable.value;
    onElapsed(frame.elapsedSeconds);
    final t = frame.elapsedSeconds;

    // Subtle hidden sunken ship silhouette revealed strictly inside lantern glow!
    for (final lantern in lanterns) {
      final age = t - lantern.bornAt;
      if (age < 0 || age > 3.0) continue;
      final life = math.sin((age / 3.0).clamp(0.0, 1.0) * math.pi);
      final center = Offset(
        lantern.normPos.dx * size.width,
        lantern.normPos.dy * size.height,
      );
      final radius = 95 + life * 90;

      canvas.save();
      canvas.clipPath(
        Path()..addOval(Rect.fromCircle(center: center, radius: radius)),
      );
      final glow = Paint()
        ..shader = RadialGradient(
          colors: [
            OceanPalette.lanternGlow.withValues(alpha: 0.30 * life),
            const Color(0xFF0B3F52).withValues(alpha: 0.16 * life),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, glow);

      // Abstract wooden shipwreck hull & broken mast silhouette preview
      final hull = Path()
        ..moveTo(size.width * 0.14, size.height * 0.66)
        ..quadraticBezierTo(
          size.width * 0.48,
          size.height * 0.78,
          size.width * 0.86,
          size.height * 0.61,
        )
        ..lineTo(size.width * 0.78, size.height * 0.79)
        ..lineTo(size.width * 0.22, size.height * 0.80)
        ..close();
      final shipPaint = Paint()
        ..color = const Color(0xFF288B96).withValues(alpha: 0.42 * life)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;
      canvas.drawPath(hull, shipPaint);
      // Broken mast
      canvas.drawLine(
        Offset(size.width * 0.48, size.height * 0.68),
        Offset(size.width * 0.56, size.height * 0.44),
        shipPaint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _AbyssalPreviewPainter oldDelegate) => false;
}

String _formatDuration(Duration duration) =>
    '${duration.inMinutes.toString().padLeft(2, '0')}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';
