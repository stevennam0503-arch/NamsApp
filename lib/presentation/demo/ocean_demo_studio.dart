import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:provider/provider.dart';

import '../ocean/audit_mode_controller.dart';
import '../ocean/ocean_design_system.dart';
import '../ocean/ocean_scene_host.dart';
import '../ocean/scenes/great_blue_hole_scene.dart';
import '../ocean_route_lifecycle.dart';
import 'demo_abyssal_screens.dart';
import 'demo_now_playing_screen.dart';
import 'demo_surface_screens.dart';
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
    sampleLyric: '“Nhìn mưa rơi vỡ sáng trên mặt biển đêm nay…”',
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

/// Interactive multi-depth Demo Studio root — Tầng 0: *The Great Blue Hole*
/// (Hố Xanh Đại Dương nhìn từ trên cao, *The Acoustic Abyss*).
///
/// Design highlights:
/// - Real nadir aerial photography (`great_blue_hole.webp`) + physical-optics
///   GPU GLSL shader (`great_blue_hole.frag`) with sunlit coral-shelf caustics,
///   progressive `0 -> 4.5s` arrival, and interactive water-surface ripples.
/// - Airy editorial gallery layout: generous open-water breathing stage framing
///   the Great Blue Hole beneath `N A M S A P P`, borderless minimalist track
///   rows floating smoothly over the dark deep-ocean water without heavy slabs.
/// - Strict single-active-scene hibernation (`0 fps` when diving into deeper
///   tiers) and Triple-Tap Audit Mode for all management/debug tools.
class OceanDemoStudioHome extends StatefulWidget {
  const OceanDemoStudioHome({super.key});

  @override
  State<OceanDemoStudioHome> createState() => _OceanDemoStudioHomeState();
}

class _OceanDemoStudioHomeState extends State<OceanDemoStudioHome> {
  final GlobalKey<GreatBlueHoleSceneState> _blueHoleKey =
      GlobalKey<GreatBlueHoleSceneState>();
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
    unawaited(
      Navigator.of(context).push(
        OceanDepthPageRoute<void>(builder: (_) => screen),
      ),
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
        onOpenNamsIdea: () => _openAbyssal(DemoAbyssalSection.namsIdea),
      ),
    );
  }

  void _openQueue() {
    _openDepth(
      DemoQueueReefScreen(
        songs: _demoLibrary,
        initialCurrentIndex: _currentIndex,
        initialNextIndex: _nextIndex,
        isPlaying: _isPlaying,
        onQueueUpdated: (curIdx, nextIdx) => setState(() {
          _currentIndex = curIdx;
          _nextIndex = nextIdx;
        }),
      ),
    );
  }

  void _openLyrics([DemoStudioSong? song]) {
    _openDepth(DemoSwellLyricsScreen(song: song ?? _currentSong));
  }

  void _openSeaOfStars({int initialTab = 0}) {
    _openDepth(
      DemoBreachingSurfaceHubScreen(
        songs: _demoLibrary,
        initialTab: initialTab,
      ),
    );
  }

  void _openAbyssal([
    DemoAbyssalSection section = DemoAbyssalSection.settings,
  ]) {
    _openDepth(
      DemoAbyssalExplorerScreen(
        songs: _demoLibrary,
        initialSection: section,
      ),
    );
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
            // Tầng 0: The Great Blue Hole (Aerial Photography + GPU Caustics Shader)
            Positioned.fill(
              child: GreatBlueHoleScene(
                key: _blueHoleKey,
                controller: _sceneController,
                scrollListenable: _scrolling,
                reducedMotion: audit.reducedMotion,
                paused: !_isPlaying,
              ),
            ),
            // Empty-backdrop triple-tap + single-tap water ripple trigger
            Positioned.fill(
              child: OceanTripleTapZone(
                key: const Key('home-backdrop-triple-tap'),
                onSingleTap: (d) => _blueHoleKey.currentState
                    ?.triggerWaterRipple(d.localPosition, viewportSize),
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
                    child: OceanWordmark(subtitle: 'The Acoustic Abyss · 6 tầng'),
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
                    tooltip: 'Hàng đợi · Lòng biển cá heo',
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
                          _openSeaOfStars(initialTab: 0);
                        case 'stats':
                          _openSeaOfStars(initialTab: 1);
                        case 'settings':
                          _openAbyssal(DemoAbyssalSection.settings);
                        case 'tags':
                          _openAbyssal(DemoAbyssalSection.tags);
                        case 'least_played_audit':
                          _openAbyssal(DemoAbyssalSection.leastPlayedAudit);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'lyrics',
                        child: Text('Lời bài hát · Vịnh lân tinh đêm'),
                      ),
                      const PopupMenuItem(
                        value: 'playlists',
                        child: Text('Danh sách phát · Tảo phát quang'),
                      ),
                      const PopupMenuItem(
                        value: 'stats',
                        child: Text('Thống kê · Tảo phát quang'),
                      ),
                      const PopupMenuItem(
                        value: 'settings',
                        child: Text('Cài đặt · Xác tàu đắm'),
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
                    padding: const EdgeInsets.fromLTRB(0, 4, 0, 192),
                    children: [
                      // Expandable translucent search field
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
                                onTap: () => _openAbyssal(
                                  DemoAbyssalSection.leastPlayedAudit,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Generous responsive gallery window framing The Great Blue Hole!
                      // Uses Listener.onPointerDown for instant 0ms multi-ripple
                      // superposition on rapid consecutive taps (zero jitter!).
                      Listener(
                        key: const Key('home-blue-hole-window'),
                        behavior: HitTestBehavior.translucent,
                        onPointerDown: (e) => _blueHoleKey.currentState
                            ?.triggerWaterRipple(e.position, viewportSize),
                        child: SizedBox(
                          height: _searchExpanded
                              ? 44.0
                              : (viewportSize.height * 0.22)
                                  .clamp(96.0, 200.0)
                                  .toDouble(),
                          child: Align(
                            alignment: Alignment.bottomLeft,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                              child: Text(
                                'Hố Xanh Đại Dương · Chạm liên tục tạo nhiều vòng sóng giao thoa',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: OceanPalette.mistSecondary
                                          .withValues(alpha: 0.78),
                                      letterSpacing: 0.25,
                                    ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Airy depth-journey portal strip across all 6 Acoustic Abyss tiers
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 2, 18, 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'THE ACOUSTIC ABYSS · 6 TẦNG',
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
                        height: 84,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          children: [
                            _DepthPortalCard(
                              key: const Key('portal-tier4-abyss'),
                              tier: 'Tầng 4',
                              title: 'Xác tàu đắm',
                              subtitle: 'Đèn pin mờ · Cài đặt',
                              icon: Icons.flashlight_on_rounded,
                              accent: OceanPalette.diverBeam,
                              onTap: () =>
                                  _openAbyssal(DemoAbyssalSection.settings),
                            ),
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
                              title: 'Lòng biển cá heo',
                              subtitle: 'Cá sặc sỡ · Cá heo 3D',
                              icon: Icons.water_rounded,
                              accent: OceanPalette.sunlitCyan,
                              onTap: _openQueue,
                            ),
                            _DepthPortalCard(
                              key: const Key('portal-tier1a-swells'),
                              tier: 'Tầng 1A',
                              title: 'Vịnh lân tinh đêm',
                              subtitle: 'Lời bài hát · Dịu mắt',
                              icon: Icons.nights_stay_rounded,
                              accent: const Color(0xFF60A5FA),
                              onTap: _openLyrics,
                            ),
                            _DepthPortalCard(
                              key: const Key('portal-tier1b-breach'),
                              tier: 'Tầng 1B',
                              title: 'Tảo phát quang',
                              subtitle: 'Sea of Stars · Dịu mắt',
                              icon: Icons.auto_awesome_rounded,
                              accent: OceanPalette.bioElectric,
                              onTap: () => _openSeaOfStars(initialTab: 0),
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
                        padding: const EdgeInsets.fromLTRB(18, 18, 18, 6),
                        child: Text(
                          switch (_homeTab) {
                            1 => 'NGHE NHIỀU NHẤT',
                            2 => _selectedMood == null
                                ? 'THEO MOOD'
                                : 'MOOD · ${_selectedMood!.toUpperCase()}',
                            3 => 'THƯ MỤC NHẠC',
                            _ => 'THƯ VIỆN',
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
                          _AiryFolderRow(
                            name: entry.key,
                            count: entry.value.length,
                            onTap: () => setState(() => _homeTab = 0),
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
                              width: 38,
                              height: 38,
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
                                size: 19,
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
          width: 162,
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: onTap,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  color: const Color(0x5E031020),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.30),
                    width: 0.85,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(icon, size: 14, color: accent),
                        const SizedBox(width: 6),
                        Text(
                          tier.toUpperCase(),
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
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
                          style:
                              Theme.of(context).textTheme.labelLarge?.copyWith(
                                    color: OceanPalette.foamPrimary,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12.5,
                                  ),
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: OceanPalette.subtleTertiary,
                                    fontSize: 10.5,
                                  ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class _AiryFolderRow extends StatelessWidget {
  const _AiryFolderRow({
    required this.name,
    required this.count,
    required this.onTap,
  });

  final String name;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.07),
                    width: 0.7,
                  ),
                ),
              ),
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
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style:
                              Theme.of(context).textTheme.titleSmall?.copyWith(
                                    color: OceanPalette.foamPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                        Text(
                          '$count bài hát',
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
          ),
        ),
      );
}

/// Airy borderless gallery song row so The Great Blue Hole breathes right
/// behind the library without chunky dark boxes covering the ocean.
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 1),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: isCurrent
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    color: const Color(0x4A062036),
                    border: Border.all(
                      color: OceanPalette.biolumAqua.withValues(alpha: 0.42),
                      width: 0.9,
                    ),
                  )
                : BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: Colors.white.withValues(alpha: 0.06),
                        width: 0.7,
                      ),
                    ),
                  ),
            child: Row(
              children: [
                Icon(
                  isCurrent
                      ? Icons.graphic_eq_rounded
                      : Icons.music_note_rounded,
                  size: 18,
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
          ),
        ),
      ),
    );
  }
}

String _formatDuration(Duration duration) =>
    '${duration.inMinutes.toString().padLeft(2, '0')}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';
