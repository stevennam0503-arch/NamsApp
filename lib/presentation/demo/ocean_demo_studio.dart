import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:provider/provider.dart';

import '../ocean/audit_mode_controller.dart';
import '../ocean/ocean_design_system.dart';
import '../ocean/ocean_scene_host.dart';
import '../ocean/scenes/aerial_intertwining_seas_scene.dart';
import '../ocean_route_lifecycle.dart';
import '../widgets/dolphin_reef_scene.dart';
import 'demo_now_playing_screen.dart';
import 'ocean_demo_telemetry_hud.dart';

const List<DemoStudioSong> _demoLibrary = [
  DemoStudioSong(
    id: 1,
    title: 'Một Ngày Mãi Mãi',
    artist: 'Ocean Studio',
    folder: 'Nhac_YT',
    duration: Duration(minutes: 3, seconds: 42),
    playCount: 4,
    probabilityPct: 0.0427,
    tags: ['Đêm khuya', 'Chill'],
    sampleLyric: '“Ánh sáng lặn sâu qua làn nước biếc đêm nay…”',
    hasNamsIdeaPreset: true,
  ),
  DemoStudioSong(
    id: 2,
    title: 'Dạo Này',
    artist: 'Unknown artist',
    folder: 'Nhac_YT',
    duration: Duration(minutes: 4, seconds: 11),
    playCount: 1,
    probabilityPct: 0.1428,
    tags: ['Lofi'],
    sampleLyric: '“Dạo này em ra sao, những cơn sóng vẫn hiền…”',
  ),
  DemoStudioSong(
    id: 3,
    title: 'Vòng Suy Nghĩ (feat. Mai Âm Nhạc)',
    artist: 'Unknown artist',
    folder: 'Nhac_YT',
    duration: Duration(minutes: 3, seconds: 29),
    playCount: 1,
    probabilityPct: 0.1428,
    tags: [],
    sampleLyric: '“Trôi theo hai dòng hải lưu đan vào nhau không dứt…”',
  ),
  DemoStudioSong(
    id: 4,
    title: 'Lưu Niên',
    artist: 'Unknown artist',
    folder: 'Nhac_YT2',
    duration: Duration(minutes: 4, seconds: 05),
    playCount: 2,
    probabilityPct: 0.0892,
    tags: ['Hoài niệm'],
    sampleLyric: '“Cất giữ thanh âm ngày cũ dưới đáy đại dương…”',
  ),
  DemoStudioSong(
    id: 5,
    title: 'Ngủ Quên',
    artist: 'JaceL',
    folder: 'Nhac_YT',
    duration: Duration(minutes: 3, seconds: 54),
    playCount: 1,
    probabilityPct: 0.1428,
    tags: ['Mưa đêm', 'Chill'],
    sampleLyric: '“Đừng đánh thức biển lặng khi gió vừa ghé qua…”',
  ),
  DemoStudioSong(
    id: 6,
    title: 'Hoa Vô Sắc',
    artist: 'Unknown artist',
    folder: 'Nhac_YT2',
    duration: Duration(minutes: 4, seconds: 32),
    playCount: 4,
    probabilityPct: 0.0315,
    tags: ['Ballad'],
    sampleLyric: '“Sóng vỗ ngoài khơi mang theo hương sắc nhạt nhòa…”',
    isException: true,
  ),
  DemoStudioSong(
    id: 7,
    title: 'Chỉ Một Đêm Nữa Thôi',
    artist: 'MCK · tlinh',
    folder: 'NamsApp',
    duration: Duration(minutes: 2, seconds: 58),
    playCount: 3,
    probabilityPct: 0.0612,
    tags: ['Đêm khuya'],
    sampleLyric: '“Chỉ một đêm nữa thôi nghe tiếng biển thở chậm…”',
  ),
];

/// Interactive multi-depth Demo Studio root (Tầng 0: Trên Cao — Biển Đan Xen).
///
/// Milestone 2 upgrades:
/// - Live GLSL FragmentShader (`AerialIntertwiningSeasScene`) with 3-stage
///   0 -> 4.2s progressive draw-in + finger eddy interaction.
/// - Editorial open-sea breathing header with `N A M S A P P` wordmark
///   (replaces the old empty 160px hero box!).
/// - Minimal 3-button AppBar + smooth expandable translucent search field.
/// - Real working 4-tab switcher (Tất cả / Nghe nhiều / Mood / Thư mục).
/// - Friendly dismissible error banner in Pure Art Mode vs full technical
///   exception details in Triple-Tap Audit Mode.
/// - Clean floating glass mini-player with generous bottom clearance (0 text
///   overlap) and swipe-up gesture to dive into the Ocean Eye.
class OceanDemoStudioHome extends StatefulWidget {
  const OceanDemoStudioHome({super.key});

  @override
  State<OceanDemoStudioHome> createState() => _OceanDemoStudioHomeState();
}

class _OceanDemoStudioHomeState extends State<OceanDemoStudioHome> {
  final GlobalKey<AerialIntertwiningSeasSceneState> _aerialKey =
      GlobalKey<AerialIntertwiningSeasSceneState>();
  final OceanSceneController _sceneController = OceanSceneController();
  final ValueNotifier<bool> _scrolling = ValueNotifier<bool>(false);
  final TextEditingController _searchController = TextEditingController();
  Timer? _scrollResumeTimer;

  int _currentIndex = 0;
  int _nextIndex = 1;
  bool _isPlaying = true;
  bool _onlyUntagged = false;
  bool _searchExpanded = false;
  String _searchQuery = '';
  int _homeTab = 0; // 0: Tất cả, 1: Nghe nhiều, 2: Mood, 3: Thư mục
  String? _selectedMood;
  String? _simulatedError;

  DemoStudioSong get _currentSong => _demoLibrary[_currentIndex];
  DemoStudioSong get _nextSong => _demoLibrary[_nextIndex];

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

  List<DemoStudioSong> _filteredLibrary() {
    var list = List<DemoStudioSong>.of(_demoLibrary);
    if (_homeTab == 1) {
      list.sort((a, b) => b.playCount.compareTo(a.playCount));
    } else if (_homeTab == 2 && _selectedMood != null) {
      list = list.where((s) => s.tags.contains(_selectedMood)).toList();
    }
    if (_onlyUntagged) {
      list = list.where((s) => s.tags.isEmpty).toList();
    }
    final q = _searchQuery.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list
          .where(
            (s) =>
                s.title.toLowerCase().contains(q) ||
                (formatOceanArtist(s.artist)?.toLowerCase().contains(q) ??
                    false),
          )
          .toList();
    }
    return list;
  }

  List<String> _allMoods() {
    final moods = <String>{};
    for (final s in _demoLibrary) {
      moods.addAll(s.tags);
    }
    return moods.toList()..sort();
  }

  Map<String, List<DemoStudioSong>> _folderGroups(List<DemoStudioSong> songs) {
    final groups = <String, List<DemoStudioSong>>{};
    for (final s in songs) {
      groups.putIfAbsent(s.folder, () => []).add(s);
    }
    return groups;
  }

  void _openDepth(Widget screen) {
    Navigator.of(context).push(
      OceanDepthPageRoute<void>(builder: (_) => screen),
    );
  }

  void _openNowPlaying() {
    _openDepth(
      DemoNowPlayingScreen(
        songs: _demoLibrary,
        initialIndex: _currentIndex,
        initialPlaying: _isPlaying,
        onSongIndexChanged: (idx) => setState(() {
          _currentIndex = idx;
          _nextIndex = (idx + 1) % _demoLibrary.length;
        }),
        onPlayingChanged: (playing) => setState(() => _isPlaying = playing),
        onOpenQueue: _openQueue,
        onOpenLyrics: _openLyrics,
        onOpenNamsIdea: () => _openAbyssal('NamsIdea · Phòng Không Gian'),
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

  void _openLyrics([DemoStudioSong? song]) {
    _openDepth(_DemoOceanSwellLyricsScreen(song: song ?? _currentSong));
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
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final audit = context.watch<AuditModeController>();
    final visibleSongs = _filteredLibrary();
    final moods = _allMoods();

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportSize = constraints.biggest;
        return Stack(
          fit: StackFit.expand,
          children: [
            // Tầng 0: Real GLSL FragmentShader Aerial Intertwining Seas
            Positioned.fill(
              child: AerialIntertwiningSeasScene(
                key: _aerialKey,
                controller: _sceneController,
                scrollListenable: _scrolling,
                reducedMotion: audit.reducedMotion,
                paused: !_isPlaying,
              ),
            ),
            // Empty-backdrop triple-tap + single-tap water eddy trigger
            Positioned.fill(
              child: OceanTripleTapZone(
                key: const Key('home-backdrop-triple-tap'),
                onSingleTap: (d) => _aerialKey.currentState
                    ?.triggerWaterEddy(d.localPosition, viewportSize),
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
                    child: OceanWordmark(subtitle: 'Biển đan xen · Chặng 2'),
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
                            content:
                                Text('Demo: Quét 972 bài hát mẫu thành công.'),
                          ),
                        );
                      },
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  IconButton(
                    key: const Key('home-search-toggle-button'),
                    tooltip: 'Tìm kiếm',
                    onPressed: () {
                      setState(() {
                        _searchExpanded = !_searchExpanded;
                        if (!_searchExpanded) {
                          _searchController.clear();
                          _searchQuery = '';
                        }
                      });
                    },
                    icon: Icon(
                      _searchExpanded
                          ? Icons.close_rounded
                          : Icons.search_rounded,
                    ),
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
                    padding: const EdgeInsets.fromLTRB(0, 4, 0, 188),
                    children: [
                      // Expandable translucent search field (zero clutter when closed)
                      AnimatedSize(
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        child: _searchExpanded
                            ? Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 4, 16, 10),
                                child: TextField(
                                  key: const Key('home-search-field'),
                                  controller: _searchController,
                                  autofocus: true,
                                  onChanged: (v) =>
                                      setState(() => _searchQuery = v),
                                  decoration: const InputDecoration(
                                    hintText: 'Tìm bài hát hoặc nghệ sĩ…',
                                    prefixIcon: Icon(
                                      Icons.search_rounded,
                                      color: OceanPalette.mistSecondary,
                                    ),
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 12,
                                    ),
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                      // Friendly dismissible error card (technical detail hidden unless Audit active)
                      if (_simulatedError != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                          child: OceanGlassSurface(
                            key: const Key('home-friendly-error-card'),
                            deep: true,
                            borderRadius: 18,
                            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.info_outline_rounded,
                                  size: 18,
                                  color: OceanPalette.warmAmber,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    audit.isAuditVisible
                                        ? _simulatedError!
                                        : 'Không thể phát bài vừa chọn. Chạm thử lại hoặc bỏ qua.',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: OceanPalette.foamPrimary,
                                        ),
                                  ),
                                ),
                                IconButton(
                                  key: const Key('home-error-dismiss-button'),
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                  ),
                                  onPressed: () =>
                                      setState(() => _simulatedError = null),
                                ),
                              ],
                            ),
                          ),
                        ),
                      OceanDemoTelemetryHud(activeController: _sceneController),
                      // Audit-only management controls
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
                                key: const Key('home-audit-simulate-error'),
                                compact: true,
                                icon: Icons.warning_amber_rounded,
                                label: 'Thử báo lỗi',
                                accent: OceanPalette.warmAmber,
                                onTap: () => setState(() {
                                  _simulatedError =
                                      'AudioTrackLoadException(Unexpected runtime error · /music/SSD.mp3)';
                                }),
                              ),
                              OceanGlassPill(
                                compact: true,
                                icon: Icons.tune_rounded,
                                label: 'Media3 · 972 bài',
                                onTap: () =>
                                    _openAbyssal('Soát lỗi Nghe ít nhất'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Open-sea breathing space: directly appreciate the two
                      // intertwining seas & tap to stir water eddies!
                      GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTapUp: (d) => _aerialKey.currentState
                            ?.triggerWaterEddy(d.globalPosition, viewportSize),
                        child: SizedBox(
                          height: _searchExpanded ? 32 : 84,
                          child: Align(
                            alignment: Alignment.bottomLeft,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                              child: Text(
                                'Hai dòng biển gặp nhau · Chạm mặt nước để khuấy sóng',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: OceanPalette.mistSecondary
                                          .withValues(alpha: 0.72),
                                      letterSpacing: 0.3,
                                    ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Depth-journey portal strip for quick evaluation across all 6 tiers
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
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
                                    letterSpacing: 1.7,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            Text(
                              'Chạm 3 lần NAMSAPP',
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
                        height: 90,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          children: [
                            _DepthPortalCard(
                              key: const Key('portal-tier2-eye'),
                              tier: 'Tầng 2',
                              title: 'Con mắt đại dương',
                              subtitle: 'Đang phát · Vuốt đóng',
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
                      if (_homeTab == 2) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 36,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: OceanGlassPill(
                                  compact: true,
                                  primary: _selectedMood == null,
                                  label: 'Tất cả Mood',
                                  onTap: () =>
                                      setState(() => _selectedMood = null),
                                ),
                              ),
                              for (final mood in moods)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: OceanGlassPill(
                                    compact: true,
                                    primary: _selectedMood == mood,
                                    label: mood,
                                    onTap: () => setState(
                                      () => _selectedMood =
                                          _selectedMood == mood ? null : mood,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        child: Text(
                          switch (_homeTab) {
                            1 => 'NGHE NHIỀU NHẤT',
                            2 => _selectedMood == null
                                ? 'THEO MOOD'
                                : 'MOOD · ${_selectedMood!.toUpperCase()}',
                            3 => 'THƯ MỤC NHẠC',
                            _ => 'TẤT CẢ BÀI HÁT',
                          },
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: OceanPalette.mistSecondary,
                                    letterSpacing: 1.7,
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                      ),
                      if (_homeTab == 3)
                        for (final entry
                            in _folderGroups(visibleSongs).entries)
                          OceanGlassSurface(
                            margin: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            borderRadius: 18,
                            onTap: () => setState(() => _homeTab = 0),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.folder_outlined,
                                  color: OceanPalette.biolumAqua,
                                  size: 20,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        entry.key,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(
                                              color: OceanPalette.foamPrimary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                      Text(
                                        '${entry.value.length} bài hát',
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
                          )
                      else
                        for (final song in visibleSongs)
                          _DemoSongRow(
                            song: song,
                            isCurrent: song.id == _currentSong.id,
                            showAuditMeta: audit.isAuditVisible,
                            onTap: () {
                              final idx = _demoLibrary
                                  .indexWhere((s) => s.id == song.id);
                              setState(() {
                                _currentIndex = idx;
                                _nextIndex = (idx + 1) % _demoLibrary.length;
                                _isPlaying = true;
                              });
                              HapticFeedback.selectionClick();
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
                  // content; tap or swipe up to dive into the Ocean Eye!
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                    child: GestureDetector(
                      onVerticalDragEnd: (details) {
                        if ((details.primaryVelocity ?? 0) < -300) {
                          _openNowPlaying();
                        }
                      },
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
                                      .withValues(alpha: 0.48),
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
                              onPressed: () {
                                setState(() => _isPlaying = !_isPlaying);
                                HapticFeedback.lightImpact();
                              },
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
                  ),
                  NavigationBar(
                    selectedIndex: _homeTab,
                    onDestinationSelected: (i) => setState(() => _homeTab = i),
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
                        icon: Icon(Icons.mood_outlined),
                        selectedIcon: Icon(Icons.mood_rounded),
                        label: 'Mood',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.folder_outlined),
                        selectedIcon: Icon(Icons.folder_rounded),
                        label: 'Thư mục',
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

  final DemoStudioSong song;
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

/// Tầng 3 — Hàng đợi Cá Heo (upgraded to full painterly quality in Chặng 3).
class _DemoQueueScreen extends StatelessWidget {
  const _DemoQueueScreen({
    required this.currentSong,
    required this.nextSong,
    required this.isPlaying,
    required this.onPlayNext,
    required this.onSwapNext,
  });

  final DemoStudioSong currentSong;
  final DemoStudioSong nextSong;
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
        title: const OceanTripleTapZone(
          behavior: HitTestBehavior.opaque,
          child: Text(
            'HÀNG ĐỢI',
            style: TextStyle(
              color: OceanPalette.foamPrimary,
              fontSize: 14,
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

/// Tầng 1A — Mặt biển sóng lớn (full Gerstner swells in Chặng 4).
class _DemoOceanSwellLyricsScreen extends StatefulWidget {
  const _DemoOceanSwellLyricsScreen({required this.song});

  final DemoStudioSong song;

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
                            widget.song.sampleLyric,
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

/// Tầng 1B — Mặt biển cá nhảy & bọt nước vật lý (full physics in Chặng 4).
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
                          'Chạm mặt biển để thử boost 30 fps trong 1.8s rồi tự hạ về 20 fps. Hiệu ứng cá phóng & bọt nước vật lý sẽ hoàn thiện ở Chặng 4.',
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

/// Tầng 4 — Đáy đại dương đen ngòm chạm phát sáng lộ tàu đắm (full abyssal
/// shipwreck & idle bioluminescent life in Chặng 5).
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
                              'Chạm nền đen để soi đèn phát quang lộ bóng tàu đắm (30 fps trong 3s rồi ngủ 0 fps; 7–14s có sinh vật phát quang tự lướt qua). Bản tàu đắm chi tiết hoàn thiện ở Chặng 5.',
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
            math.sin(
                  nx * math.pi * (2.2 + layer * 0.5) -
                      t * (0.9 + layer * 0.25) +
                      layer,
                ) *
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
