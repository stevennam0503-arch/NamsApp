import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:provider/provider.dart';

import '../ocean/audit_mode_controller.dart';
import '../ocean/ocean_design_system.dart';
import '../ocean/ocean_scene_host.dart';
import '../ocean/scenes/abyssal_shipwreck_scene.dart';
import 'demo_now_playing_screen.dart';
import 'ocean_demo_telemetry_hud.dart';

/// Destination tabs inside the Tầng 4 Abyssal Shipwreck sanctuary.
enum DemoAbyssalSection { settings, tags, namsIdea, leastPlayedAudit }

/// Tầng 4 — Cài đặt, Quản lý Tag, NamsIdea & Soát lỗi Nghe ít nhất trên nền
/// Đáy đại dương đen ngòm chạm phát sáng lộ tàu đắm (Milestone 5).
class DemoAbyssalExplorerScreen extends StatefulWidget {
  const DemoAbyssalExplorerScreen({
    super.key,
    required this.songs,
    this.initialSection = DemoAbyssalSection.settings,
  });

  final List<DemoStudioSong> songs;
  final DemoAbyssalSection initialSection;

  @override
  State<DemoAbyssalExplorerScreen> createState() =>
      _DemoAbyssalExplorerScreenState();
}

class _DemoAbyssalExplorerScreenState extends State<DemoAbyssalExplorerScreen> {
  final GlobalKey<AbyssalShipwreckSceneState> _abyssKey =
      GlobalKey<AbyssalShipwreckSceneState>();
  final OceanSceneController _sceneController = OceanSceneController();
  final ValueNotifier<bool> _scrolling = ValueNotifier<bool>(false);
  Timer? _scrollResumeTimer;

  late DemoAbyssalSection _section;
  double _maxGap = 4;
  double _orbitSeconds = 14;
  double _spatialDepth = 0.85;
  int _selectedSegment = 0;
  final List<String> _customTags = [
    'Đêm khuya',
    'Chill',
    'Lofi',
    'Hoài niệm',
    'Mưa đêm',
    'Ballad',
  ];

  static const _namsIdeaSegments = [
    (start: '00:00', end: '01:15', mode: '8D Orbit', detail: '14s · Độ sâu 85%'),
    (start: '01:15', end: '02:30', mode: 'Live Space Hall', detail: 'Ấm · 0.96×'),
    (start: '02:30', end: '03:42', mode: 'FSZ Director', detail: 'Tự động theo nhịp'),
  ];

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection;
  }

  bool _handleScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollStartNotification) {
      _scrollResumeTimer?.cancel();
      if (!_scrolling.value) _scrolling.value = true;
    } else if (notification is ScrollEndNotification) {
      _scrollResumeTimer?.cancel();
      _scrollResumeTimer = Timer(const Duration(milliseconds: 180), () {
        if (mounted && _scrolling.value) _scrolling.value = false;
      });
    }
    return false;
  }

  String get _sectionTitle => switch (_section) {
        DemoAbyssalSection.settings => 'CÀI ĐẶT',
        DemoAbyssalSection.tags => 'QUẢN LÝ TAG',
        DemoAbyssalSection.namsIdea => 'NAMSIDEA',
        DemoAbyssalSection.leastPlayedAudit => 'SOÁT LỖI NGHE ÍT NHẤT',
      };

  @override
  void dispose() {
    _scrollResumeTimer?.cancel();
    _scrolling.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final audit = context.watch<AuditModeController>();

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportSize = constraints.biggest;
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (e) => _abyssKey.currentState
              ?.igniteLanternDown(e.localPosition, viewportSize),
          onPointerMove: (e) => _abyssKey.currentState
              ?.dragLantern(e.localPosition, viewportSize),
          onPointerUp: (_) => _abyssKey.currentState?.releaseLantern(),
          onPointerCancel: (_) => _abyssKey.currentState?.releaseLantern(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: AbyssalShipwreckScene(
                  key: _abyssKey,
                  controller: _sceneController,
                  scrollListenable: _scrolling,
                  reducedMotion: audit.reducedMotion,
                ),
              ),
              const Positioned.fill(
                child: OceanTripleTapZone(
                  key: Key('abyssal-backdrop-triple-tap'),
                  child: SizedBox.expand(),
                ),
              ),
              Scaffold(
                backgroundColor: Colors.transparent,
                appBar: AppBar(
                  centerTitle: true,
                  title: OceanTripleTapZone(
                    key: const Key('abyssal-title-triple-tap'),
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      child: Text(
                        _sectionTitle,
                        style: const TextStyle(
                          color: OceanPalette.foamPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 2.8,
                        ),
                      ),
                    ),
                  ),
                  actions: [
                    IconButton(
                      key: const Key('abyssal-sonar-button'),
                      tooltip: 'Quét đèn pha toàn thân xác tàu đắm',
                      onPressed: () =>
                          _abyssKey.currentState?.triggerSonarSweep(),
                      icon: const Icon(
                        Icons.flashlight_on_rounded,
                        color: OceanPalette.diverBeam,
                      ),
                    ),
                  ],
                ),
                body: SafeArea(
                  top: false,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _handleScroll,
                    child: ListView(
                      key: const Key('demo-abyssal-list'),
                      padding: const EdgeInsets.fromLTRB(0, 4, 0, 42),
                      children: [
                        OceanDemoTelemetryHud(
                          activeController: _sceneController,
                        ),
                        // Segmented switcher across all 4 Tier-4 screens
                        SizedBox(
                          height: 40,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            children: [
                              _SectionChip(
                                key: const Key('abyss-tab-settings'),
                                label: 'Cài đặt',
                                icon: Icons.tune_rounded,
                                selected:
                                    _section == DemoAbyssalSection.settings,
                                onTap: () => setState(
                                  () => _section = DemoAbyssalSection.settings,
                                ),
                              ),
                              _SectionChip(
                                key: const Key('abyss-tab-tags'),
                                label: 'Tag',
                                icon: Icons.sell_outlined,
                                selected: _section == DemoAbyssalSection.tags,
                                onTap: () => setState(
                                  () => _section = DemoAbyssalSection.tags,
                                ),
                              ),
                              _SectionChip(
                                key: const Key('abyss-tab-namsidea'),
                                label: 'NamsIdea',
                                icon: Icons.auto_fix_high_rounded,
                                selected:
                                    _section == DemoAbyssalSection.namsIdea,
                                onTap: () => setState(
                                  () => _section = DemoAbyssalSection.namsIdea,
                                ),
                              ),
                              _SectionChip(
                                key: const Key('abyss-tab-audit'),
                                label: 'Soát lỗi LP',
                                icon: Icons.troubleshoot_rounded,
                                selected: _section ==
                                    DemoAbyssalSection.leastPlayedAudit,
                                onTap: () => setState(
                                  () => _section =
                                      DemoAbyssalSection.leastPlayedAudit,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        // Open murky deep-sea exploration window right over the
                        // rusted steel hull so the user can drag their diver's
                        // flashlight immediately before scrolling into settings!
                        SizedBox(
                          height: (viewportSize.height * 0.16)
                              .clamp(84.0, 148.0)
                              .toDouble(),
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                'Chạm hoặc rê tay để soi đèn pin thợ lặn vào xác tàu đắm',
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: OceanPalette.diverBeam
                                          .withValues(alpha: 0.70),
                                      letterSpacing: 0.3,
                                      fontSize: 11,
                                    ),
                              ),
                            ),
                          ),
                        ),
                        // Main content cards rendered with ultra-translucent
                        // abyssal hairline glass so the diver flashlight reveals
                        // rusted hull & barnacles right behind the cards!
                        switch (_section) {
                          DemoAbyssalSection.settings =>
                            _buildSettingsContent(context, audit),
                          DemoAbyssalSection.tags =>
                            _buildTagsContent(context),
                          DemoAbyssalSection.namsIdea =>
                            _buildNamsIdeaContent(context),
                          DemoAbyssalSection.leastPlayedAudit =>
                            _buildLeastPlayedAuditContent(context),
                        },
                        // Open pitch-black exploration trench at bottom
                        const SizedBox(height: 170),
                        Center(
                          child: Text(
                            'Mặc định ngủ 0 fps · Nhấn biểu tượng đèn pha góc phải để quét toàn thân tàu',
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                  color: OceanPalette.subtleTertiary
                                      .withValues(alpha: 0.62),
                                  fontSize: 10.5,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSettingsContent(BuildContext context, AuditModeController audit) =>
      Column(
        children: [
          _AbyssalHairlineCard(
            title: 'HIỂN THỊ & PIN',
            child: SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Chế độ Tối giản Tiết kiệm Pin',
                style: TextStyle(
                  color: OceanPalette.foamPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              subtitle: const Text(
                'Tắt chuyển động nền (0 fps), chỉ giữ khung cảnh tĩnh',
                style: TextStyle(
                  color: OceanPalette.subtleTertiary,
                  fontSize: 12,
                ),
              ),
              value: audit.reducedMotion,
              activeTrackColor: OceanPalette.biolumAqua.withValues(alpha: 0.55),
              onChanged: audit.setReducedMotion,
            ),
          ),
          _AbyssalHairlineCard(
            title: 'KHÔNG GIAN ÂM THANH & NGHE ÍT NHẤT',
            child: Column(
              children: [
                _AbyssSliderRow(
                  label: 'Biên độ Nghe ít nhất',
                  valueLabel: '+${_maxGap.round()} lượt',
                  value: _maxGap,
                  min: 1,
                  max: 15,
                  divisions: 14,
                  onChanged: (v) => setState(() => _maxGap = v),
                ),
                _AbyssSliderRow(
                  label: 'Tốc độ xoay 8D',
                  valueLabel: '${_orbitSeconds.round()}s / vòng',
                  value: _orbitSeconds,
                  min: 6,
                  max: 30,
                  divisions: 24,
                  onChanged: (v) => setState(() => _orbitSeconds = v),
                ),
                _AbyssSliderRow(
                  label: 'Độ sâu trường âm',
                  valueLabel: '${(_spatialDepth * 100).round()}%',
                  value: _spatialDepth,
                  min: 0.2,
                  max: 1.0,
                  divisions: 16,
                  onChanged: (v) => setState(() => _spatialDepth = v),
                ),
              ],
            ),
          ),
          const _AbyssalHairlineCard(
            title: 'THƯ MỤC NHẠC (THAY Ô GÕ ĐƯỜNG DẪN THÔ)',
            child: Column(
              children: [
                _FolderChipTile(
                  name: 'Nhac_YT',
                  path: '/Music/Nhac_YT',
                  count: '871 bài',
                ),
                Divider(height: 16),
                _FolderChipTile(
                  name: 'Nhac_YT2',
                  path: '/Music/Nhac_YT2',
                  count: '99 bài',
                ),
                Divider(height: 16),
                _FolderChipTile(
                  name: 'NamsApp',
                  path: '/Music/NamsApp',
                  count: '2 bài',
                ),
              ],
            ),
          ),
          // Deep diagnostics visible strictly in Triple-Tap Audit Mode!
          AuditRevealSection(
            visible: audit.isAuditVisible,
            child: const _AbyssalHairlineCard(
              key: Key('abyssal-audit-diagnostics-card'),
              title: 'CHẨN ĐOÁN KỸ THUẬT (CHẠM 3 LẦN)',
              accent: OceanPalette.warmAmber,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _DiagLine('Audio Engine', 'Media3 ExoPlayer 1.9.2'),
                  SizedBox(height: 6),
                  _DiagLine('Audio Offload', 'LOCKED OFF (Chống nhảy giây)'),
                  SizedBox(height: 6),
                  _DiagLine('Spatial DSP', 'C++17 libnams_spatial_dsp.so'),
                  SizedBox(height: 6),
                  _DiagLine('Database Schema', 'SQLite v12 · Ngưỡng 3.0s thực'),
                ],
              ),
            ),
          ),
        ],
      );

  Widget _buildTagsContent(BuildContext context) => _AbyssalHairlineCard(
        key: const Key('abyssal-tags-card'),
        title: 'CHÒM SAO TAG MOOD',
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final tag in _customTags)
              OceanGlassPill(
                compact: true,
                icon: Icons.sell_outlined,
                label: tag,
                onTap: () => HapticFeedback.selectionClick(),
              ),
            OceanGlassPill(
              compact: true,
              primary: true,
              icon: Icons.add_rounded,
              label: 'Tạo tag mới',
              onTap: () {
                if (!_customTags.contains('Đáy vực')) {
                  setState(() => _customTags.add('Đáy vực'));
                }
                _abyssKey.currentState?.triggerSonarSweep();
              },
            ),
          ],
        ),
      );

  Widget _buildNamsIdeaContent(BuildContext context) => _AbyssalHairlineCard(
        key: const Key('abyssal-namsidea-card'),
        title: 'NAMSIDEA · PHÂN ĐOẠN KHÔNG GIAN',
        child: Column(
          children: [
            // Visual timeline bar
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 8,
                child: Row(
                  children: [
                    Expanded(
                      flex: 35,
                      child: Container(
                        color: OceanPalette.biolumAqua
                            .withValues(alpha: _selectedSegment == 0 ? 0.95 : 0.35),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      flex: 35,
                      child: Container(
                        color: OceanPalette.sunlitCyan
                            .withValues(alpha: _selectedSegment == 1 ? 0.95 : 0.35),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      flex: 30,
                      child: Container(
                        color: OceanPalette.warmAmber
                            .withValues(alpha: _selectedSegment == 2 ? 0.95 : 0.35),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < _namsIdeaSegments.length; i++)
              GestureDetector(
                onTap: () {
                  setState(() => _selectedSegment = i);
                  HapticFeedback.selectionClick();
                },
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: _selectedSegment == i
                        ? OceanPalette.biolumAqua.withValues(alpha: 0.14)
                        : Colors.white.withValues(alpha: 0.03),
                    border: Border.all(
                      color: _selectedSegment == i
                          ? OceanPalette.biolumAqua.withValues(alpha: 0.55)
                          : OceanPalette.glassBorder.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Text(
                        '${_namsIdeaSegments[i].start}–${_namsIdeaSegments[i].end}',
                        style: oceanTabularStyle(
                          Theme.of(context).textTheme.labelSmall,
                          color: OceanPalette.biolumAqua,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _namsIdeaSegments[i].mode,
                          style: const TextStyle(
                            color: OceanPalette.foamPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      Text(
                        _namsIdeaSegments[i].detail,
                        style: const TextStyle(
                          color: OceanPalette.subtleTertiary,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );

  Widget _buildLeastPlayedAuditContent(BuildContext context) {
    final exceptions = widget.songs.where((s) => s.isException).toList();
    final lowest = widget.songs.where((s) => s.playCount <= 1).toList();
    return Column(
      children: [
        _AbyssalHairlineCard(
          key: const Key('abyssal-least-played-card'),
          title: 'BÀI LƯỢT NGHE THẤP NHẤT (${lowest.length} BÀI)',
          child: Column(
            children: [
              for (final s in lowest)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: OceanPalette.foamPrimary,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      Text(
                        '${s.playCount} lượt · ${s.probabilityPct.toStringAsFixed(4)}%',
                        style: oceanTabularStyle(
                          Theme.of(context).textTheme.labelSmall,
                          color: OceanPalette.biolumAqua,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        _AbyssalHairlineCard(
          title: 'NGOẠI LỆ NGHE ÍT NHẤT (${exceptions.length} BÀI)',
          accent: OceanPalette.warmAmber,
          child: Column(
            children: [
              for (final s in exceptions)
                Row(
                  children: [
                    const Icon(
                      Icons.do_not_disturb_on,
                      size: 16,
                      color: OceanPalette.warmAmber,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.title,
                        style: const TextStyle(
                          color: OceanPalette.foamPrimary,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                    Text(
                      '${s.playCount} lượt',
                      style: oceanTabularStyle(
                        Theme.of(context).textTheme.labelSmall,
                        color: OceanPalette.mistSecondary,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionChip extends StatelessWidget {
  const _SectionChip({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: OceanGlassPill(
          compact: true,
          primary: selected,
          icon: icon,
          label: label,
          onTap: onTap,
        ),
      );
}

/// Ultra-translucent abyssal hairline container letting the diver's flashlight
/// and rusted shipwreck details shine right through behind Settings / Tags / NamsIdea.
class _AbyssalHairlineCard extends StatelessWidget {
  const _AbyssalHairlineCard({
    super.key,
    required this.title,
    required this.child,
    this.accent = OceanPalette.diverBeam,
  });

  final String title;
  final Widget child;
  final Color accent;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: const Color(0x40020810),
          border: Border.all(color: accent.withValues(alpha: 0.22), width: 0.85),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: accent,
                      letterSpacing: 1.6,
                      fontWeight: FontWeight.w700,
                      fontSize: 10.5,
                    ),
              ),
              const SizedBox(height: 10),
              child,
            ],
          ),
        ),
      );
}

class _AbyssSliderRow extends StatelessWidget {
  const _AbyssSliderRow({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: OceanPalette.foamPrimary,
                  fontSize: 13,
                ),
              ),
              Text(
                valueLabel,
                style: oceanTabularStyle(
                  Theme.of(context).textTheme.labelMedium,
                  color: OceanPalette.biolumAqua,
                ),
              ),
            ],
          ),
          Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ],
      );
}

class _FolderChipTile extends StatelessWidget {
  const _FolderChipTile({
    required this.name,
    required this.path,
    required this.count,
  });

  final String name;
  final String path;
  final String count;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          const Icon(
            Icons.folder_outlined,
            size: 19,
            color: OceanPalette.biolumAqua,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    color: OceanPalette.foamPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                ),
                Text(
                  path,
                  style: const TextStyle(
                    color: OceanPalette.subtleTertiary,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          Text(
            count,
            style: oceanTabularStyle(
              Theme.of(context).textTheme.labelSmall,
              color: OceanPalette.mistSecondary,
            ),
          ),
        ],
      );
}

class _DiagLine extends StatelessWidget {
  const _DiagLine(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: OceanPalette.mistSecondary,
              fontSize: 12,
            ),
          ),
          Text(
            value,
            style: oceanTabularStyle(
              const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              color: OceanPalette.foamPrimary,
            ),
          ),
        ],
      );
}
