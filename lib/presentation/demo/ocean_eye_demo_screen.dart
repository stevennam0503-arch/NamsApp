import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../l10n/app_localizations.dart';
import 'ocean_eye_demo_background.dart';

/// Màn hình bản sao giao diện [NowPlayingScreen] thuần UI, không kèm bộ phát nhạc
/// hay xử lý DSP/CSDL — dùng để trình diễn khung cảnh con mắt đại dương mới.
class OceanEyeDemoScreen extends StatefulWidget {
  const OceanEyeDemoScreen({super.key});

  @override
  State<OceanEyeDemoScreen> createState() => _OceanEyeDemoScreenState();
}

class _OceanEyeDemoScreenState extends State<OceanEyeDemoScreen>
    with WidgetsBindingObserver {
  static const Duration _totalDuration = Duration(minutes: 3, seconds: 10);
  static const Color _dominantColor = Color(0xFF43E0D3);

  final OceanEyeDemoController _eyeController = OceanEyeDemoController();
  final ValueNotifier<Duration> _positionNotifier =
      ValueNotifier<Duration>(const Duration(seconds: 49));
  Timer? _progressTimer;

  bool _appResumed = true;
  bool _isPlaying = true;
  bool _isScrubbing = false;
  bool _isException = false;
  bool _eightDEnabled = false;
  bool _liveSpaceEnabled = true;
  int _repeatState = 0; // 0: off, 1: once, 2: forever
  bool _shuffleActive = true;
  final List<String> _tags = ['duyệt'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appResumed = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _syncProgressTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    _syncProgressTimer();
  }

  void _syncProgressTimer() {
    _progressTimer?.cancel();
    _progressTimer = null;
    if (!_isPlaying || !_appResumed) return;
    _progressTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_isPlaying || _isScrubbing || !_appResumed) return;
      final next = _positionNotifier.value + const Duration(seconds: 1);
      _positionNotifier.value = next >= _totalDuration ? Duration.zero : next;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _progressTimer?.cancel();
    _positionNotifier.dispose();
    super.dispose();
  }

  void _togglePlayback() {
    setState(() {
      _isPlaying = !_isPlaying;
      _syncProgressTimer();
    });
  }

  void _cycleRepeat() {
    setState(() => _repeatState = (_repeatState + 1) % 3);
  }

  void _showDemoNotice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) => _eyeController.triggerTap(event.localPosition),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: OceanEyeDemoBackground(
              animate: _isPlaying && !_isScrubbing,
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
                      Color(0x3D000000),
                      Color(0x74000000),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              iconTheme: const IconThemeData(color: Color(0xCCE0F4FF)),
              leading: IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => _showDemoNotice(
                    'Bản demo chỉ hiển thị giao diện Now Playing.'),
              ),
              title: Text(
                l10n.nowPlaying.toUpperCase(),
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: const Color(0xDCE6F8FF),
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 2.6,
                    ),
              ),
              centerTitle: true,
              actions: [
                IconButton(
                  tooltip: l10n.lyrics,
                  onPressed: _eyeController.triggerTrashNow,
                  icon: const Icon(Icons.lyrics_outlined),
                ),
                IconButton(
                  tooltip: l10n.sleepTimer,
                  onPressed: () => _showDemoNotice(
                      'Bản demo giao diện (không phát âm thanh).'),
                  icon: const Icon(Icons.bedtime_outlined),
                ),
                PopupMenuButton<String>(
                  tooltip: l10n.songOptions,
                  onSelected: (value) {
                    if (value == 'trash') _eyeController.triggerTrashNow();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'trash',
                      child: Text('Thử bịch rác mắc câu ngay'),
                    ),
                  ],
                ),
              ],
            ),
            body: SafeArea(
              top: false,
              child: Column(
                children: [
                  const Expanded(child: SizedBox.expand()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      children: [
                        Text(
                          'Một Ngày Mãi Mãi',
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(
                                color: const Color(0xF5F0FAFF),
                                letterSpacing: 0.25,
                              ),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 5),
                        Text(
                          'Ocean Eye · Visual Demo',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    color: const Color(0xC2CBE8F6),
                                    fontWeight: FontWeight.w400,
                                  ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${l10n.songViews(1)} · ${l10n.leastPlayedChance('0.0427%')}',
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: const Color(0x88A6CADE),
                                  ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 36,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: _DemoGlassChip(
                                    icon: _isException
                                        ? Icons.do_not_disturb_on
                                        : Icons.do_not_disturb_on_outlined,
                                    label: l10n.leastPlayedException,
                                    selected: _isException,
                                    accent: _dominantColor,
                                    onTap: () => setState(
                                      () => _isException = !_isException,
                                    ),
                                  ),
                                ),
                                for (final name in _tags)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: _DemoGlassChip(
                                      label: name,
                                      selected: false,
                                      accent: _dominantColor,
                                      onDeleted: () =>
                                          setState(() => _tags.remove(name)),
                                    ),
                                  ),
                                _DemoGlassChip(
                                  icon: Icons.add_rounded,
                                  label: l10n.addTag,
                                  selected: false,
                                  accent: _dominantColor,
                                  onTap: () {
                                    if (!_tags.contains('san hô')) {
                                      setState(() => _tags.add('san hô'));
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        RepaintBoundary(
                          child: ValueListenableBuilder<Duration>(
                            valueListenable: _positionNotifier,
                            builder: (context, position, _) {
                              final progress = (position.inMilliseconds /
                                      _totalDuration.inMilliseconds)
                                  .clamp(0.0, 1.0);
                              return Column(
                                children: [
                                  SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 2.6,
                                      activeTrackColor: _dominantColor,
                                      inactiveTrackColor:
                                          const Color(0x2884DCF2),
                                      overlayColor: _dominantColor.withValues(
                                        alpha: 0.14,
                                      ),
                                      trackShape:
                                          const _BioluminescentSliderTrackShape(),
                                      thumbShape:
                                          const _BioluminescentThumbShape(),
                                    ),
                                    child: Slider(
                                      value: progress,
                                      onChangeStart: (_) =>
                                          setState(() => _isScrubbing = true),
                                      onChanged: (value) {
                                        _positionNotifier.value = Duration(
                                          milliseconds:
                                              (_totalDuration.inMilliseconds *
                                                      value)
                                                  .round(),
                                        );
                                      },
                                      onChangeEnd: (_) =>
                                          setState(() => _isScrubbing = false),
                                    ),
                                  ),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        _format(position),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: const Color(0xB8C6E6F6),
                                            ),
                                      ),
                                      Text(
                                        _format(_totalDuration),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: const Color(0xB8C6E6F6),
                                            ),
                                      ),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 4),
                        _playbackControls(context),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: Center(
                                child: _DemoModePill(
                                  enabled: _eightDEnabled,
                                  accent: _dominantColor,
                                  dominantColor: _dominantColor,
                                  icon: _eightDEnabled
                                      ? Icons.spatial_audio_rounded
                                      : Icons.spatial_audio_off_rounded,
                                  title: l10n.eightD,
                                  subtitle:
                                      l10n.spacePatternOrbit.toUpperCase(),
                                  onTap: () => setState(() {
                                    _eightDEnabled = !_eightDEnabled;
                                    if (_eightDEnabled) {
                                      _liveSpaceEnabled = false;
                                    }
                                  }),
                                  onLongPress: _eyeController.triggerTrashNow,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Center(
                                child: _DemoModePill(
                                  enabled: _liveSpaceEnabled,
                                  accent: const Color(0xFF48DFC8),
                                  dominantColor: _dominantColor,
                                  icon: Icons.stadium_rounded,
                                  title: l10n.spaceLabel,
                                  subtitle: l10n.spaceLiveHall.toUpperCase(),
                                  onTap: () => setState(() {
                                    _liveSpaceEnabled = !_liveSpaceEnabled;
                                    if (_liveSpaceEnabled) {
                                      _eightDEnabled = false;
                                    }
                                  }),
                                  onLongPress: _eyeController.triggerTrashNow,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            IconButton(
                              tooltip: l10n.shuffleMode,
                              color: _shuffleActive
                                  ? _dominantColor
                                  : Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                              onPressed: () => setState(
                                () => _shuffleActive = !_shuffleActive,
                              ),
                              icon: const Icon(Icons.shuffle_rounded),
                            ),
                            Expanded(
                              child: SizedBox(
                                height: 64,
                                child: Center(
                                  child: Text(
                                    'Và mong em sẽ bình yên giữa lòng đại dương',
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        Theme.of(context).textTheme.titleMedium,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: l10n.queue,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                              onPressed: _eyeController.triggerTrashNow,
                              icon: const Icon(Icons.queue_music_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _playbackControls(BuildContext context) {
    final repeatIcon = switch (_repeatState) {
      1 => const Icon(Icons.repeat_one_rounded, color: _dominantColor),
      2 => const Icon(Icons.repeat_rounded, color: _dominantColor),
      _ => const Icon(Icons.repeat_rounded),
    };
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        SizedBox(
          width: 44,
          child: IconButton(
            onPressed: _cycleRepeat,
            icon: repeatIcon,
          ),
        ),
        IconButton(
          iconSize: 34,
          onPressed: () => _positionNotifier.value = Duration.zero,
          icon: const Icon(Icons.skip_previous_rounded),
        ),
        _LiquidOceanPlayButton(
          key: const Key('demo-play-pause-button'),
          isPlaying: _isPlaying,
          onPressed: _togglePlayback,
        ),
        IconButton(
          iconSize: 34,
          onPressed: _eyeController.triggerTrashNow,
          icon: const Icon(Icons.skip_next_rounded),
        ),
        SizedBox(
          width: 44,
          child: IconButton(
            tooltip: 'Thử bịch rác mắc câu',
            onPressed: _eyeController.triggerTrashNow,
            icon: const Icon(Icons.bookmark_add_outlined),
          ),
        ),
      ],
    );
  }
}

class _DemoGlassChip extends StatelessWidget {
  const _DemoGlassChip({
    required this.label,
    required this.selected,
    required this.accent,
    this.icon,
    this.onTap,
    this.onDeleted,
  });

  final String label;
  final bool selected;
  final Color accent;
  final IconData? icon;
  final VoidCallback? onTap;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final fg =
        selected ? accent : colorScheme.onSurface.withValues(alpha: 0.84);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.only(
            left: icon != null ? 10 : 12,
            right: onDeleted != null ? 8 : 12,
            top: 6,
            bottom: 6,
          ),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.16)
                : const Color(0x14A2E8FA),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.55)
                  : const Color(0x288CE4F8),
              width: 0.85,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: selected ? accent : fg),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.15,
                    ),
              ),
              if (onDeleted != null) ...[
                const SizedBox(width: 4),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onDeleted,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: fg.withValues(alpha: 0.72),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DemoModePill extends StatelessWidget {
  const _DemoModePill({
    required this.enabled,
    required this.accent,
    required this.dominantColor,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.onLongPress,
  });

  final bool enabled;
  final Color accent;
  final Color dominantColor;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = enabled ? accent : dominantColor;
    return AnimatedScale(
      scale: enabled ? 1.015 : 1,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: () async {
            await HapticFeedback.lightImpact();
            onTap();
          },
          onLongPress: onLongPress,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: (enabled ? color : const Color(0xFFA0E6FA)).withValues(
                alpha: enabled ? 0.14 : 0.055,
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: color.withValues(alpha: enabled ? 0.72 : 0.30),
                width: enabled ? 1.2 : 0.8,
              ),
              boxShadow: enabled
                  ? [
                      BoxShadow(
                        color: color.withValues(alpha: 0.18),
                        blurRadius: 16,
                        spreadRadius: 0.5,
                      ),
                      BoxShadow(
                        color: dominantColor.withValues(alpha: 0.08),
                        blurRadius: 22,
                      ),
                    ]
                  : const [],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  color: enabled ? color : colorScheme.onSurfaceVariant,
                  size: 20,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              color: colorScheme.onSurface,
                              fontWeight: FontWeight.w700,
                              height: 1.15,
                            ),
                      ),
                      if (enabled)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            subtitle,
                            maxLines: 1,
                            softWrap: false,
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                  color: color.withValues(alpha: 0.94),
                                  fontSize: 9.8,
                                  letterSpacing: 0.25,
                                  height: 1.2,
                                ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.tune_rounded,
                  size: 15,
                  color: color.withValues(alpha: 0.85),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LiquidOceanPlayButton extends StatelessWidget {
  const _LiquidOceanPlayButton({
    super.key,
    required this.isPlaying,
    required this.onPressed,
  });

  final bool isPlaying;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF42E6DA)
                .withValues(alpha: isPlaying ? 0.34 : 0.16),
            blurRadius: isPlaying ? 26 : 14,
            spreadRadius: isPlaying ? 1.5 : 0.0,
          ),
          BoxShadow(
            color: const Color(0xFF148CB8)
                .withValues(alpha: isPlaying ? 0.24 : 0.12),
            blurRadius: 34,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: Ink(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                center: Alignment(-0.28, -0.36),
                radius: 0.92,
                stops: [0.0, 0.42, 0.82, 1.0],
                colors: [
                  Color(0xFF8CFBF2),
                  Color(0xFF43E0D3),
                  Color(0xFF1898AA),
                  Color(0xFF0C5A70),
                ],
              ),
              border: Border.all(
                color: const Color(0x88C8FCFF),
                width: 1.0,
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Ánh phản quang mặt nước cong mềm ở mép trên giọt kính lỏng.
                IgnorePointer(
                  child: Align(
                    alignment: const Alignment(0, -0.74),
                    child: Container(
                      width: 44,
                      height: 16,
                      decoration: const BoxDecoration(
                        borderRadius:
                            BorderRadius.all(Radius.elliptical(22, 8)),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x58FFFFFF),
                            Color(0x00FFFFFF),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Center(
                  child: Icon(
                    isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    size: 36,
                    color: const Color(0xFF031826),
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

class _BioluminescentSliderTrackShape extends RoundedRectSliderTrackShape {
  const _BioluminescentSliderTrackShape();

  static final Paint _inactivePaint = Paint();
  static final Paint _glowPaint = Paint();
  static final Paint _activePaint = Paint();
  static double _cachedLeft = double.nan;
  static double _cachedRight = double.nan;
  static ui.Shader? _cachedGlowShader;
  static ui.Shader? _cachedActiveShader;

  static void _ensureShaders(double left, double right) {
    if (_cachedLeft == left &&
        _cachedRight == right &&
        _cachedGlowShader != null) {
      return;
    }
    _cachedLeft = left;
    _cachedRight = right;
    _cachedGlowShader = ui.Gradient.linear(
      Offset(left, 0),
      Offset(right, 0),
      const [Color(0x241A96C6), Color(0x4C5AF4EA)],
    );
    _cachedActiveShader = ui.Gradient.linear(
      Offset(left, 0),
      Offset(right, 0),
      const [Color(0xFF1EA2CC), Color(0xFF66F6EC)],
    );
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 0,
  }) {
    final trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final canvas = context.canvas;
    final radius = Radius.circular(trackRect.height * 0.5);

    _inactivePaint.color =
        sliderTheme.inactiveTrackColor ?? const Color(0x2884DCF2);
    canvas.drawRRect(
        RRect.fromRectAndRadius(trackRect, radius), _inactivePaint);

    final activeRight = thumbCenter.dx.clamp(trackRect.left, trackRect.right);
    if (activeRight > trackRect.left) {
      _ensureShaders(trackRect.left, trackRect.right);
      final activeRect = Rect.fromLTRB(
        trackRect.left,
        trackRect.top,
        activeRight,
        trackRect.bottom,
      );
      final glowRect = activeRect.inflate(2.2);
      _glowPaint.shader = _cachedGlowShader;
      canvas.drawRRect(
        RRect.fromRectAndRadius(glowRect, Radius.circular(glowRect.height)),
        _glowPaint,
      );

      _activePaint.shader = _cachedActiveShader;
      canvas.drawRRect(
        RRect.fromRectAndRadius(activeRect, radius),
        _activePaint,
      );
    }
  }
}

class _BioluminescentThumbShape extends SliderComponentShape {
  const _BioluminescentThumbShape();

  static final Paint _haloPaint = Paint()
    ..shader = ui.Gradient.radial(
      Offset.zero,
      12.0,
      const [
        Color(0x5A6CF8EE),
        Color(0x1E38CBE0),
        Color(0x00105064),
      ],
      const [0.0, 0.55, 1.0],
    );

  static final Paint _corePaint = Paint()
    ..shader = ui.Gradient.radial(
      const Offset(-1.74, -2.03),
      5.8,
      const [
        Color(0xFFE6FFFE),
        Color(0xFF56EBE0),
        Color(0xFF1A96AA),
      ],
      const [0.0, 0.55, 1.0],
    );

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(22, 22);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.drawCircle(Offset.zero, 12.0, _haloPaint);
    canvas.drawCircle(Offset.zero, 5.8, _corePaint);
    canvas.restore();
  }
}

String _format(Duration duration) =>
    '${duration.inMinutes.toString().padLeft(2, '0')}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';
