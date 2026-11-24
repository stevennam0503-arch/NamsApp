import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/audio_engine_adapter.dart';
import '../data/lyrics_repository.dart';
import '../domain/app_settings.dart';
import '../domain/lyric_line.dart';
import '../domain/repeat_mode.dart';
import '../domain/scrub_position_hold.dart';
import '../domain/shuffle_mode.dart';
import '../domain/song.dart';
import '../domain/spatial_audio.dart';
import '../domain/tag_item.dart';
import '../l10n/app_localizations.dart';
import 'demo/ocean_eye_demo_background.dart';
import 'least_played_screens.dart';
import 'lyrics_screen.dart';
import 'music_controller.dart';
import 'nams_idea_screen.dart';
import 'ocean_route_lifecycle.dart';
import 'ocean_waves.dart' show oceanWaveRouteObserver;
import 'queue_screen.dart';
import 'shuffle_mode_sheet.dart';
import 'song_tags_sheet.dart';

typedef _NowPlayingSelection = ({
  Song? song,
  bool animatedBackgroundEnabled,
  bool isEightDEnabled,
  bool isLiveSpaceEnabled,
  bool isPlaying,
  bool hasSongSpatialPreset,
  bool songSpatialPresetMatchesSettings,
  int orbitSpeedSeconds,
  OutputProfile outputProfile,
  SpatialPattern spatialPattern,
  LiveSpaceRoomPreset liveSpacePreset,
  ShuffleMode shuffleMode,
  RepeatMode repeatMode,
  int leastPlayedMaxGap,
  double leastPlayedProbability,
  List<TagItem> tags,
});

class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen>
    with WidgetsBindingObserver, RouteAware {
  final OceanEyeDemoController _eyeController = OceanEyeDemoController();
  PageRoute<dynamic>? _route;
  Animation<double>? _routeAnimation;
  bool _routeIsTop = true;
  bool _routeTransitionComplete = false;
  bool _appResumed = true;
  bool _imbalanceDialogOpen = false;
  int _openModalSheets = 0;
  String? _lastShownPlaybackError;
  static const Color _dominantColor = Color(0xFF43E0D3);
  MusicController? _musicController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final controller = context.read<MusicController>();
    _musicController = controller;
    controller.addListener(_handleControllerChanged);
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
        if (_routeTransitionComplete) _enableDeferredWork(rebuild: false);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    if (mounted) setState(() {});
  }

  @override
  void didPush() => _setRouteTop(true);

  @override
  void didPushNext() => _setRouteTop(false);

  @override
  void didPopNext() {
    _setRouteTop(true);
    _handleControllerChanged();
  }

  @override
  void didPop() => _setRouteTop(false);

  void _handleRouteAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _enableDeferredWork();
  }

  void _enableDeferredWork({bool rebuild = true}) {
    final transitioned = !_routeTransitionComplete;
    _routeTransitionComplete = true;
    if (rebuild && transitioned && mounted) setState(() {});
  }

  void _setRouteTop(bool isTop) {
    _routeIsTop = isTop;
    if (mounted) setState(() {});
  }

  void _handleControllerChanged() {
    final controller = _musicController;
    if (controller == null || !_routeIsTop) return;
    final activeError = controller.error ?? controller.audioError;
    if (activeError == null) {
      _lastShownPlaybackError = null;
    }
    final hasNewError =
        activeError != null && activeError != _lastShownPlaybackError;
    if (controller.notice == null &&
        controller.imbalanceEvent == null &&
        !hasNewError) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_routeIsTop) return;
      final notice = controller.takeNotice();
      if (notice != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(notice)));
      }
      final err = controller.error ?? controller.audioError;
      if (err != null && err != _lastShownPlaybackError) {
        _lastShownPlaybackError = err;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(err)));
      }
      if (!_imbalanceDialogOpen && controller.imbalanceEvent != null) {
        final event = controller.takeImbalanceEvent();
        if (event != null) {
          _imbalanceDialogOpen = true;
          unawaited(
            showLeastPlayedImbalanceDialog(context, controller, event)
                .whenComplete(() => _imbalanceDialogOpen = false),
          );
        }
      }
    });
  }

  Future<T?> _withModalSheetPaused<T>(Future<T?> Function() openSheet) async {
    if (mounted) setState(() => _openModalSheets++);
    try {
      return await openSheet();
    } finally {
      if (mounted && _openModalSheets > 0) {
        setState(() => _openModalSheets--);
      }
    }
  }

  Future<void> _showEightDTuning(
    BuildContext context,
    MusicController controller,
  ) =>
      _withModalSheetPaused(
        () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => _EightDTuningSheet(
            controller: controller,
            initialSettings: controller.settings,
          ),
        ),
      );

  Future<void> _showSpaceTuning(
    BuildContext context,
    MusicController controller,
  ) =>
      _withModalSheetPaused(
        () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => _SpaceTuningSheet(
            controller: controller,
            initialSettings: controller.settings,
          ),
        ),
      );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    oceanWaveRouteObserver.unsubscribe(this);
    _routeAnimation?.removeStatusListener(_handleRouteAnimationStatus);
    _musicController?.removeListener(_handleControllerChanged);
    _musicController = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Selector<MusicController, _NowPlayingSelection>(
        selector: (_, controller) => (
          song: controller.currentSong,
          animatedBackgroundEnabled:
              controller.settings.animatedBackgroundEnabled,
          isEightDEnabled: controller.isEightDEnabled,
          isLiveSpaceEnabled: controller.isLiveSpaceEnabled,
          isPlaying: controller.isPlaying,
          hasSongSpatialPreset:
              controller.currentSong?.hasSpatialPreset ?? false,
          songSpatialPresetMatchesSettings:
              controller.currentSongSpatialPresetMatchesSettings,
          orbitSpeedSeconds: controller.settings.orbitSpeedSeconds,
          outputProfile: controller.settings.outputProfile,
          spatialPattern: controller.settings.spatialPattern,
          liveSpacePreset: controller.settings.liveSpacePreset,
          shuffleMode: controller.shuffleMode,
          repeatMode: controller.repeatMode,
          leastPlayedMaxGap: controller.settings.leastPlayedMaxGap,
          leastPlayedProbability: (controller.shuffleMode ==
                          ShuffleMode.leastPlayed ||
                      controller.shuffleMode == ShuffleMode.leastPlayedMood) &&
                  controller.currentSong != null
              ? controller
                  .leastPlayedSelectionProbabilityFor(controller.currentSong!)
              : -1.0,
          tags: controller.tags,
        ),
        builder: (context, selection, _) {
          final controller = context.read<MusicController>();
          final l10n = AppLocalizations.of(context)!;
          final song = selection.song;
          if (song == null) {
            return Scaffold(
              appBar: AppBar(),
              body: Center(child: Text(l10n.noSongSelected)),
            );
          }
          final screenActive = _routeIsTop && _appResumed;
          return TickerMode(
            enabled: screenActive,
            child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (event) =>
                _eyeController.triggerTap(event.localPosition),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: controller.scrubbingListenable,
                    builder: (context, isScrubbing, _) =>
                        OceanEyeDemoBackground(
                      animate: selection.animatedBackgroundEnabled &&
                          selection.isPlaying &&
                          _routeIsTop &&
                          _appResumed &&
                          _routeTransitionComplete &&
                          _openModalSheets == 0 &&
                          !isScrubbing,
                      fishCount: 180,
                      framesPerSecond: 24,
                      controller: _eyeController,
                    ),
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
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => LyricsScreen(song: song),
                          ),
                        ),
                        icon: const Icon(Icons.lyrics_outlined),
                      ),
                      IconButton(
                        tooltip: l10n.sleepTimer,
                        onPressed: () => _showSleepTimer(context, controller),
                        icon: const Icon(Icons.bedtime_outlined),
                      ),
                      PopupMenuButton<String>(
                        tooltip: l10n.songOptions,
                        onSelected: (value) => _setSystemSound(
                          controller,
                          song,
                          alarm: value == 'alarm',
                        ),
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'ringtone',
                            child: Text(l10n.setAsRingtone),
                          ),
                          PopupMenuItem(
                            value: 'alarm',
                            child: Text(l10n.setAsAlarm),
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
                                song.title,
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
                                song.artist,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(
                                      color: const Color(0xC2CBE8F6),
                                      fontWeight: FontWeight.w400,
                                    ),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                selection.leastPlayedProbability >= 0
                                    ? '${l10n.songViews(song.playCount)} · '
                                        '${l10n.leastPlayedChance(
                                        '${(selection.leastPlayedProbability * 100).toStringAsFixed(4)}%',
                                      )}'
                                    : l10n.songViews(song.playCount),
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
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
                                        padding:
                                            const EdgeInsets.only(right: 6),
                                        child: Tooltip(
                                          message: song.isLeastPlayedException
                                              ? l10n.leastPlayedExceptionOn
                                              : l10n.leastPlayedExceptionOff,
                                          child: FilterChip(
                                            avatar: Icon(
                                              song.isLeastPlayedException
                                                  ? Icons.do_not_disturb_on
                                                  : Icons
                                                      .do_not_disturb_on_outlined,
                                              size: 15,
                                              color: song.isLeastPlayedException
                                                  ? _dominantColor
                                                  : const Color(0xD6EBF8FF),
                                            ),
                                            label: Text(
                                              l10n.leastPlayedException,
                                            ),
                                            labelStyle: Theme.of(context)
                                                .textTheme
                                                .labelMedium
                                                ?.copyWith(
                                                  color:
                                                      song.isLeastPlayedException
                                                          ? _dominantColor
                                                          : const Color(
                                                              0xD6EBF8FF,
                                                            ),
                                                  fontWeight: FontWeight.w500,
                                                  letterSpacing: 0.15,
                                                ),
                                            selected:
                                                song.isLeastPlayedException,
                                            showCheckmark: false,
                                            backgroundColor:
                                                const Color(0x14A2E8FA),
                                            selectedColor: _dominantColor
                                                .withValues(alpha: 0.16),
                                            surfaceTintColor:
                                                Colors.transparent,
                                            elevation: 0,
                                            pressElevation: 0,
                                            shape: const StadiumBorder(),
                                            side: BorderSide(
                                              color: song.isLeastPlayedException
                                                  ? _dominantColor.withValues(
                                                      alpha: 0.55,
                                                    )
                                                  : const Color(0x288CE4F8),
                                              width: 0.85,
                                            ),
                                            visualDensity: const VisualDensity(
                                              horizontal: -2,
                                              vertical: -3,
                                            ),
                                            materialTapTargetSize:
                                                MaterialTapTargetSize
                                                    .shrinkWrap,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 0,
                                            ),
                                            onSelected: (_) => controller
                                                .toggleLeastPlayedException(
                                              song,
                                            ),
                                          ),
                                        ),
                                      ),
                                      for (final name in song.moodTags)
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(right: 6),
                                          child: InputChip(
                                            label: Text(name),
                                            labelStyle: Theme.of(context)
                                                .textTheme
                                                .labelMedium
                                                ?.copyWith(
                                                  color:
                                                      const Color(0xD6EBF8FF),
                                                  fontWeight: FontWeight.w500,
                                                  letterSpacing: 0.15,
                                                ),
                                            deleteIcon: const Icon(
                                              Icons.close_rounded,
                                              size: 14,
                                              color: Color(0x9AEBF8FF),
                                            ),
                                            backgroundColor:
                                                const Color(0x14A2E8FA),
                                            surfaceTintColor:
                                                Colors.transparent,
                                            elevation: 0,
                                            pressElevation: 0,
                                            shape: const StadiumBorder(),
                                            side: const BorderSide(
                                              color: Color(0x288CE4F8),
                                              width: 0.85,
                                            ),
                                            visualDensity: const VisualDensity(
                                              horizontal: -2,
                                              vertical: -3,
                                            ),
                                            materialTapTargetSize:
                                                MaterialTapTargetSize
                                                    .shrinkWrap,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 0,
                                            ),
                                            onDeleted: () {
                                              final tag = controller.tags.where(
                                                (item) =>
                                                    item.name.toLowerCase() ==
                                                    name.toLowerCase(),
                                              );
                                              if (tag.isNotEmpty) {
                                                controller.toggleSongTag(
                                                  song,
                                                  tag.first,
                                                );
                                              }
                                            },
                                          ),
                                        ),
                                      ActionChip(
                                        avatar: const Icon(
                                          Icons.add_rounded,
                                          size: 15,
                                          color: Color(0xD6EBF8FF),
                                        ),
                                        label: Text(l10n.addTag),
                                        labelStyle: Theme.of(context)
                                            .textTheme
                                            .labelMedium
                                            ?.copyWith(
                                              color: const Color(0xD6EBF8FF),
                                              fontWeight: FontWeight.w500,
                                              letterSpacing: 0.15,
                                            ),
                                        backgroundColor:
                                            const Color(0x14A2E8FA),
                                        surfaceTintColor: Colors.transparent,
                                        elevation: 0,
                                        pressElevation: 0,
                                        shape: const StadiumBorder(),
                                        side: const BorderSide(
                                          color: Color(0x288CE4F8),
                                          width: 0.85,
                                        ),
                                        visualDensity: const VisualDensity(
                                          horizontal: -2,
                                          vertical: -3,
                                        ),
                                        materialTapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 0,
                                        ),
                                        onPressed: () => _withModalSheetPaused(
                                          () => showSongTagsSheet(
                                            context,
                                            controller,
                                            song,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              RepaintBoundary(
                                child: _PlaybackProgress(
                                  song: song,
                                  active: screenActive,
                                ),
                              ),
                              const SizedBox(height: 4),
                              _playbackControls(context, controller),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Expanded(
                                    child: Center(
                                      child: _EightDButton(
                                        enabled: selection.isEightDEnabled,
                                        pattern: selection.spatialPattern,
                                        dominantColor: _dominantColor,
                                        compact: true,
                                        onTap: controller.toggleEightD,
                                        onLongPress: () => _showEightDTuning(
                                          context,
                                          controller,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Center(
                                      child: _SpaceButton(
                                        enabled: selection.isLiveSpaceEnabled,
                                        preset: selection.liveSpacePreset,
                                        dominantColor: _dominantColor,
                                        compact: true,
                                        onTap: controller.toggleLiveSpace,
                                        onLongPress: () => _showSpaceTuning(
                                          context,
                                          controller,
                                        ),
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
                                    key: const Key(
                                      'now-playing-shuffle-button',
                                    ),
                                    tooltip: l10n.shuffleMode,
                                    color:
                                        selection.shuffleMode != ShuffleMode.off
                                            ? const Color(0xFF43E0D3)
                                            : const Color(0xB8C6E4F4),
                                    onPressed: () => _withModalSheetPaused(
                                      () => showShuffleModeSheet(context),
                                    ),
                                    icon: const Icon(Icons.shuffle_rounded),
                                  ),
                                  Expanded(
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: () => Navigator.of(context).push(
                                        MaterialPageRoute<void>(
                                          builder: (_) =>
                                              LyricsScreen(song: song),
                                        ),
                                      ),
                                      child: RepaintBoundary(
                                        child: _Lyrics(
                                          song: song,
                                          enabled: _routeTransitionComplete &&
                                              screenActive,
                                        ),
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    key: const Key('now-playing-queue-button'),
                                    tooltip: l10n.queue,
                                    color: const Color(0xB8C6E4F4),
                                    onPressed: () => Navigator.of(context).push(
                                      OceanDepthPageRoute<void>(
                                        builder: (_) => const QueueScreen(),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.queue_music_rounded,
                                    ),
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
          ),
          );
        },
      );

  Widget _playbackControls(
    BuildContext context,
    MusicController controller,
  ) =>
      StreamBuilder(
        stream: controller.player.playingStream,
        builder: (context, snapshot) {
          final playing = snapshot.data ?? controller.player.isPlaying;
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              SizedBox(
                width: 44,
                child: IconButton(
                  tooltip: _repeatModeLabel(
                    AppLocalizations.of(context)!,
                    controller.repeatMode,
                  ),
                  onPressed: () => _toggleRepeat(controller),
                  icon: _repeatIcon(context, controller),
                ),
              ),
              IconButton(
                iconSize: 34,
                color: const Color(0xE8E8F8FF),
                onPressed: controller.previous,
                icon: const Icon(Icons.skip_previous_rounded),
              ),
              _LiquidOceanPlayButton(
                isPlaying: playing,
                onPressed: controller.togglePlayback,
              ),
              IconButton(
                iconSize: 34,
                color: const Color(0xE8E8F8FF),
                onPressed: controller.next,
                icon: const Icon(Icons.skip_next_rounded),
              ),
              SizedBox(
                width: 44,
                child: IconButton(
                  key: const Key('song-spatial-preset-button'),
                  tooltip: controller.currentSong?.hasSpatialPreset == true
                      ? AppLocalizations.of(context)!
                          .songSpatialPresetSavedTooltip
                      : AppLocalizations.of(context)!
                          .songSpatialPresetSaveTooltip,
                  onPressed: controller.currentSong == null
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => NamsIdeaScreen(
                                song: controller.currentSong!,
                              ),
                            ),
                          ),
                  onLongPress: controller.currentSong?.hasSpatialPreset == true
                      ? () => _confirmClearSongSpatialPreset(controller)
                      : null,
                  icon: _songSpatialPresetIcon(context, controller),
                ),
              ),
            ],
          );
        },
      );

  Widget _songSpatialPresetIcon(
    BuildContext context,
    MusicController controller,
  ) {
    final song = controller.currentSong;
    if (song?.spatialPreset == null) {
      return const Icon(
        Icons.bookmark_add_outlined,
        color: Color(0xB8C6E4F4),
      );
    }
    const accent = Color(0xFF43E0D3);
    final matches = controller.currentSongSpatialPresetMatchesSettings;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(
          matches ? Icons.bookmark_added_rounded : Icons.bookmark_add_rounded,
          color: accent,
        ),
        if (!matches)
          const Positioned(
            right: -3,
            top: -3,
            child: DecoratedBox(
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              child: SizedBox(width: 7, height: 7),
            ),
          ),
      ],
    );
  }

  Future<void> _confirmClearSongSpatialPreset(
    MusicController controller,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final song = controller.currentSong;
    if (song?.spatialPreset == null) return;
    final shouldClear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.songSpatialPresetClearTitle),
        content: Text(l10n.songSpatialPresetClearConfirmation(song!.title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.songSpatialPresetRemoveAction),
          ),
        ],
      ),
    );
    if (shouldClear != true) return;
    try {
      await controller.clearCurrentSongSpatialPreset();
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.songSpatialPresetCleared(song!.title))),
      );
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(l10n.songSpatialPresetSaveFailure(error.toString()))),
      );
    }
  }

  Widget _repeatIcon(BuildContext context, MusicController controller) {
    final mode = controller.repeatMode;
    final color = mode == RepeatMode.off
        ? const Color(0xB8C6E4F4)
        : const Color(0xFF43E0D3);
    final icon = mode == RepeatMode.once ? Icons.repeat_one : Icons.repeat;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon, color: color),
        if (mode == RepeatMode.forever)
          Positioned(
            right: -5,
            top: -7,
            child: Text(
              '∞',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.bold,
                  ),
            ),
          ),
      ],
    );
  }

  Future<void> _toggleRepeat(MusicController controller) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final mode = await controller.cycleRepeatMode();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.repeatModeChanged(_repeatModeLabel(l10n, mode))),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.repeatSaveFailure(error.toString()))),
        );
      }
    }
  }

  Future<void> _setSystemSound(
    MusicController controller,
    Song song, {
    required bool alarm,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      if (alarm) {
        await controller.setSongAsAlarm(song);
      } else {
        await controller.setSongAsRingtone(song);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              alarm ? l10n.soundSetAsAlarm : l10n.soundSetAsRingtone,
            ),
          ),
        );
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      final message = switch (error.code) {
        'write_settings_denied' => l10n.writeSettingsPermissionRequired,
        'storage_permission_denied' => l10n.storagePermissionRequiredForSound,
        'source_not_found' => l10n.songFileUnavailable,
        _ => l10n.systemSoundFailure(error.message ?? error.code),
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.systemSoundFailure(error.toString()))),
        );
      }
    }
  }

  Future<void> _showSleepTimer(
    BuildContext context,
    MusicController controller,
  ) async {
    final choice = await _withModalSheetPaused(
      () => showModalBottomSheet<int>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(AppLocalizations.of(context)!.timer15Minutes),
                onTap: () => Navigator.pop(context, 15),
              ),
              ListTile(
                title: Text(AppLocalizations.of(context)!.timer30Minutes),
                onTap: () => Navigator.pop(context, 30),
              ),
              ListTile(
                title: Text(AppLocalizations.of(context)!.timer60Minutes),
                onTap: () => Navigator.pop(context, 60),
              ),
              ListTile(
                title: Text(AppLocalizations.of(context)!.atTrackEnd),
                onTap: () => Navigator.pop(context, 0),
              ),
              ListTile(
                title: Text(AppLocalizations.of(context)!.cancelTimer),
                onTap: () => Navigator.pop(context, -1),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice < 0) {
      controller.cancelSleepTimer();
    } else if (choice == 0) {
      controller.setSleepAtTrackEnd(true);
    } else {
      controller.setSleepTimer(Duration(minutes: choice));
    }
  }
}

class _PlaybackProgress extends StatefulWidget {
  const _PlaybackProgress({required this.song, required this.active});

  final Song song;
  final bool active;

  @override
  State<_PlaybackProgress> createState() => _PlaybackProgressState();
}

class _PlaybackProgressState extends State<_PlaybackProgress> {
  double? _dragValue;
  final ScrubPositionHold _positionHold = ScrubPositionHold();
  Timer? _holdTimeout;
  MusicController? _controller;
  bool _observingPosition = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextController = context.read<MusicController>();
    if (!identical(_controller, nextController)) {
      if (_observingPosition) {
        _controller?.player.removeLivePositionObserver();
        _observingPosition = false;
      }
      _controller = nextController;
    }
    _syncPositionObserver();
  }

  void _syncPositionObserver() {
    final controller = _controller;
    if (controller == null) return;
    if (widget.active && !_observingPosition) {
      _observingPosition = true;
      controller.player.addLivePositionObserver();
    } else if (!widget.active && _observingPosition) {
      _observingPosition = false;
      controller.player.removeLivePositionObserver();
    }
  }

  void _finishScrubbing(MusicController controller) {
    _holdTimeout?.cancel();
    _holdTimeout = null;
    _positionHold.clear();
    controller.setScrubbing(false);
    if (mounted) setState(() => _dragValue = null);
  }

  @override
  void didUpdateWidget(covariant _PlaybackProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.id != widget.song.id) {
      _finishScrubbing(context.read<MusicController>());
    }
    if (oldWidget.active != widget.active) {
      _syncPositionObserver();
    }
  }

  @override
  void dispose() {
    _holdTimeout?.cancel();
    final controller = _controller;
    if (_observingPosition) {
      _observingPosition = false;
      controller?.player.removeLivePositionObserver();
    }
    if (controller != null && controller.isScrubbing) {
      controller.setScrubbing(false);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.read<MusicController>();
    return StreamBuilder<Duration>(
      stream: widget.active ? controller.player.positionStream : null,
      initialData: controller.player.position,
      builder: (context, snapshot) {
        final position = snapshot.data ?? controller.player.position;
        final totalMs = controller.player.duration.inMilliseconds > 0
            ? controller.player.duration.inMilliseconds
            : widget.song.durationMs;
        final progress = totalMs == 0
            ? 0.0
            : (position.inMilliseconds / totalMs).clamp(0.0, 1.0).toDouble();
        if (_positionHold.update(position)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _finishScrubbing(controller);
          });
        }
        final shown = _dragValue ?? progress;
        final shownPosition = _dragValue == null
            ? position
            : Duration(milliseconds: (totalMs * shown).round());
        return Column(
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2.6,
                activeTrackColor: const Color(0xFF43E0D3),
                inactiveTrackColor: const Color(0x2884DCF2),
                overlayColor: const Color(0xFF43E0D3).withValues(alpha: 0.14),
                trackShape: const _BioluminescentSliderTrackShape(),
                thumbShape: const _BioluminescentThumbShape(),
              ),
              child: Slider(
                value: shown,
                onChangeStart: (_) {
                  controller.setScrubbing(true);
                },
                onChanged: (value) => setState(() {
                  _dragValue = value;
                  if (!controller.isScrubbing) controller.setScrubbing(true);
                }),
                onChangeEnd: (value) async {
                  final target =
                      Duration(milliseconds: (totalMs * value).round());
                  setState(() {
                    _dragValue = value;
                    _positionHold.hold(target);
                  });
                  _holdTimeout?.cancel();
                  _holdTimeout = Timer(const Duration(seconds: 2), () {
                    _finishScrubbing(controller);
                  });
                  try {
                    await controller.seek(target);
                  } catch (_) {
                    _finishScrubbing(controller);
                    rethrow;
                  }
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _format(shownPosition),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: const Color(0xB8C6E6F6)),
                ),
                Text(
                  _format(widget.song.duration),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: const Color(0xB8C6E6F6)),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Lyrics extends StatefulWidget {
  const _Lyrics({required this.song, required this.enabled});

  final Song song;
  final bool enabled;

  @override
  State<_Lyrics> createState() => _LyricsState();
}

class _LyricsState extends State<_Lyrics> {
  Future<List<LyricLine>>? _lyrics;

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _loadLyrics();
  }

  @override
  void didUpdateWidget(covariant _Lyrics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled &&
        (!oldWidget.enabled || oldWidget.song.path != widget.song.path)) {
      _loadLyrics();
    }
  }

  void _loadLyrics() {
    _lyrics = LyricsRepository().load(widget.song);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return const SizedBox(height: 64);
    final lyrics = _lyrics;
    if (lyrics == null) return const SizedBox(height: 64);
    return FutureBuilder<List<LyricLine>>(
      future: lyrics,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Text(AppLocalizations.of(context)!.embeddedLyricsUnavailable);
        }
        final lines = snapshot.data;
        if (lines == null || lines.isEmpty) {
          return Text(
            AppLocalizations.of(context)!.lyricsNotFound,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: const Color(0x99B4D6E8)),
          );
        }
        return StreamBuilder<Duration>(
          stream: widget.enabled
              ? context.read<MusicController>().player.positionStream
              : null,
          initialData: context.read<MusicController>().player.position,
          builder: (context, positionSnapshot) {
            final position = positionSnapshot.data ?? Duration.zero;
            final active = activeLyricLineIndex(lines, position);
            return SizedBox(
              height: 64,
              child: Center(
                child: Text(
                  lines[active].text,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(color: const Color(0xEBEDF9FF)),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

String _format(Duration duration) =>
    '${duration.inMinutes.toString().padLeft(2, '0')}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';

String _repeatModeLabel(AppLocalizations l10n, RepeatMode mode) =>
    switch (mode) {
      RepeatMode.off => l10n.repeatOff,
      RepeatMode.once => l10n.repeatOnce,
      RepeatMode.forever => l10n.repeatForever,
    };

String _outputProfileLabel(AppLocalizations l10n, OutputProfile profile) =>
    switch (profile) {
      OutputProfile.auto => l10n.outputProfileAuto,
      OutputProfile.headphones => l10n.outputProfileHeadphones,
      OutputProfile.car => l10n.outputProfileCar,
      OutputProfile.speaker => l10n.outputProfileSpeaker,
      OutputProfile.tws => l10n.spaceTwsSynergy,
    };

String _spatialPatternLabel(AppLocalizations l10n, SpatialPattern pattern) =>
    switch (pattern) {
      SpatialPattern.orbit => l10n.spacePatternOrbit,
      SpatialPattern.dome => l10n.spacePatternDome,
      SpatialPattern.figureEight => l10n.spacePatternFigureEight,
      SpatialPattern.sway => l10n.spacePatternSway,
      SpatialPattern.studioStage => l10n.spacePatternStudioStage,
      SpatialPattern.wildBreeze => l10n.spacePatternWildBreeze,
      SpatialPattern.fsz => l10n.spacePatternFsz,
    };

String _liveSpacePresetLabel(
  AppLocalizations l10n,
  LiveSpaceRoomPreset preset,
) =>
    switch (preset) {
      LiveSpaceRoomPreset.smallClub => l10n.spaceLiveSmallClub,
      LiveSpaceRoomPreset.liveHall => l10n.spaceLiveHall,
      LiveSpaceRoomPreset.openStage => l10n.spaceLiveOpenStage,
      LiveSpaceRoomPreset.slowedReverb => l10n.spaceLiveSlowedReverb,
      LiveSpaceRoomPreset.nightcore => l10n.spaceLiveNightcore,
      LiveSpaceRoomPreset.underwater => l10n.spaceLiveUnderwater,
    };

class _EightDButton extends StatelessWidget {
  const _EightDButton({
    required this.enabled,
    required this.pattern,
    required this.dominantColor,
    this.compact = false,
    required this.onTap,
    required this.onLongPress,
  });

  final bool enabled;
  final SpatialPattern pattern;
  final Color dominantColor;
  final bool compact;
  final ValueChanged<bool> onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final color = enabled ? const Color(0xFF43E0D3) : dominantColor;
    final patternLabel = _spatialPatternLabel(l10n, pattern).toUpperCase();
    return Tooltip(
      message: enabled ? l10n.turnEightDOff : l10n.turnEightDOn,
      child: AnimatedScale(
        scale: enabled ? 1.015 : 1,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(28),
            onTap: () async {
              await HapticFeedback.lightImpact();
              onTap(!enabled);
            },
            onLongPress: onLongPress,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              width: compact ? double.infinity : null,
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 16,
                vertical: 9,
              ),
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
                mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: compact
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                children: [
                  Icon(
                    enabled
                        ? Icons.spatial_audio_rounded
                        : Icons.spatial_audio_off_rounded,
                    color: enabled ? color : const Color(0xB8C6E4F4),
                    size: 20,
                  ),
                  SizedBox(width: compact ? 6 : 10),
                  Flexible(
                    fit: compact ? FlexFit.tight : FlexFit.loose,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.eightD,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.labelLarge?.copyWith(
                                    color: const Color(0xF0EDF9FF),
                                    fontWeight: FontWeight.w700,
                                    height: 1.15,
                                  ),
                        ),
                        if (enabled)
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              patternLabel,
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
                  SizedBox(width: compact ? 4 : 8),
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
      ),
    );
  }
}

class _SpaceButton extends StatelessWidget {
  const _SpaceButton({
    required this.enabled,
    required this.preset,
    required this.dominantColor,
    this.compact = false,
    required this.onTap,
    required this.onLongPress,
  });

  final bool enabled;
  final LiveSpaceRoomPreset preset;
  final Color dominantColor;
  final bool compact;
  final ValueChanged<bool> onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    const accent = Color(0xFF48DFC8);
    final color = enabled ? accent : dominantColor;
    final presetLabel = (compact && preset == LiveSpaceRoomPreset.slowedReverb
            ? l10n.spaceLiveSlowedShort
            : _liveSpacePresetLabel(l10n, preset))
        .toUpperCase();
    return Tooltip(
      message: enabled ? l10n.turnLiveSpaceOff : l10n.turnLiveSpaceOn,
      child: AnimatedScale(
        scale: enabled ? 1.015 : 1,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(28),
            onTap: () async {
              await HapticFeedback.lightImpact();
              onTap(!enabled);
            },
            onLongPress: onLongPress,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              width: compact ? double.infinity : null,
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 16,
                vertical: 9,
              ),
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
                mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: compact
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                children: [
                  Icon(
                    Icons.stadium_rounded,
                    color: enabled ? color : const Color(0xB8C6E4F4),
                    size: 20,
                  ),
                  SizedBox(width: compact ? 6 : 10),
                  Flexible(
                    fit: compact ? FlexFit.tight : FlexFit.loose,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.spaceLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.labelLarge?.copyWith(
                                    color: const Color(0xF0EDF9FF),
                                    fontWeight: FontWeight.w700,
                                    height: 1.15,
                                  ),
                        ),
                        if (enabled)
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              presetLabel,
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
                  SizedBox(width: compact ? 4 : 8),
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
      ),
    );
  }
}

class _LiquidOceanPlayButton extends StatelessWidget {
  const _LiquidOceanPlayButton({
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

class _EightDTuningSheet extends StatefulWidget {
  const _EightDTuningSheet({
    required this.controller,
    required this.initialSettings,
  });

  final MusicController controller;
  final AppSettings initialSettings;

  @override
  State<_EightDTuningSheet> createState() => _EightDTuningSheetState();
}

class _EightDTuningSheetState extends State<_EightDTuningSheet> {
  late AppSettings _settings = widget.initialSettings;
  bool _saving = false;

  void _update(AppSettings Function(AppSettings) update) {
    final nextSettings = update(_settings);
    setState(() => _settings = nextSettings);
    unawaited(widget.controller.previewSpatialSettings(nextSettings));
  }

  Future<void> _openFszDirectorDeck() async {
    await HapticFeedback.mediumImpact();
    if (!mounted) return;
    if (_settings.spatialPattern != SpatialPattern.fsz ||
        !_settings.eightDEnabled) {
      _update(
        (settings) => settings.copyWith(
          eightDEnabled: true,
          liveSpaceEnabled: false,
          spatialPattern: SpatialPattern.fsz,
        ),
      );
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FszDirectorDeckSheet(controller: widget.controller),
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.controller.updateSettings(_settings);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'eight d tuning',
        ),
      );
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.quickSpaceSaveFailed),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    const accent = Color(0xFF43E0D3);
    final profiles = [
      OutputProfile.tws,
      OutputProfile.headphones,
      OutputProfile.speaker,
      OutputProfile.car,
      OutputProfile.auto,
    ];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: colorScheme.surface.withValues(alpha: 0.97),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: accent.withValues(alpha: 0.28)),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color:
                          colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    const Icon(Icons.spatial_audio_rounded, color: accent),
                    const SizedBox(width: 10),
                    Text(
                      l10n.eightDTuning,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Text(
                  l10n.spaceOutputProfile,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final profile in profiles)
                      ChoiceChip(
                        label: Text(_outputProfileLabel(l10n, profile)),
                        selected: _settings.outputProfile == profile,
                        selectedColor: accent.withValues(alpha: 0.22),
                        side: BorderSide(
                          color: _settings.outputProfile == profile
                              ? accent
                              : colorScheme.outlineVariant,
                        ),
                        onSelected: (_) => _update(
                          (settings) => settings.copyWith(
                            outputProfile: profile,
                          ),
                        ),
                      ),
                  ],
                ),
                if (_settings.outputProfile == OutputProfile.car) ...[
                  const SizedBox(height: 18),
                  Text(
                    l10n.carSeatPosition,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final seat in CarSeatPosition.values)
                        ChoiceChip(
                          label: Text(switch (seat) {
                            CarSeatPosition.center => l10n.carSeatCenter,
                            CarSeatPosition.driver => l10n.carSeatDriver,
                            CarSeatPosition.passenger => l10n.carSeatPassenger,
                          }),
                          selected: _settings.carSeatPosition == seat,
                          selectedColor: accent.withValues(alpha: 0.22),
                          onSelected: (_) => _update(
                            (settings) =>
                                settings.copyWith(carSeatPosition: seat),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                Text(
                  l10n.spacePattern,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final pattern in SpatialPattern.values)
                      if (pattern == SpatialPattern.fsz)
                        GestureDetector(
                          onLongPress: _openFszDirectorDeck,
                          child: ValueListenableBuilder<FszDirectorTelemetry>(
                            valueListenable:
                                widget.controller.fszTelemetryListenable,
                            builder: (context, telemetry, _) {
                              final isLocked = telemetry.lockedScene != null;
                              return ChoiceChip(
                                avatar: Icon(
                                  isLocked
                                      ? Icons.lock_rounded
                                      : Icons.graphic_eq_rounded,
                                  size: 16,
                                ),
                                label: Text(_spatialPatternLabel(l10n, pattern)),
                                selected: _settings.spatialPattern == pattern,
                                selectedColor: accent.withValues(alpha: 0.22),
                                onSelected: (_) => _update(
                                  (settings) => settings.copyWith(
                                    spatialPattern: pattern,
                                  ),
                                ),
                              );
                            },
                          ),
                        )
                      else
                        ChoiceChip(
                          avatar: pattern == SpatialPattern.wildBreeze
                              ? const Icon(Icons.auto_awesome_rounded, size: 16)
                              : null,
                          label: Text(_spatialPatternLabel(l10n, pattern)),
                          selected: _settings.spatialPattern == pattern,
                          selectedColor: accent.withValues(alpha: 0.22),
                          onSelected: (_) => _update(
                            (settings) =>
                                settings.copyWith(spatialPattern: pattern),
                          ),
                        ),
                  ],
                ),
                if (_settings.spatialPattern == SpatialPattern.fsz) ...[
                  const SizedBox(height: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: _openFszDirectorDeck,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.tune_rounded,
                            size: 15,
                            color: accent,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Giữ đè fsz hoặc chạm đây để soi & nghe thử 7 chiêu Đạo diễn',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: accent),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                _SpaceSlider(
                  label: l10n.orbitSpeed,
                  value: _settings.orbitSpeedSeconds.toDouble(),
                  min: 4,
                  max: 30,
                  divisions: 26,
                  onChanged: (value) => _update(
                    (settings) =>
                        settings.copyWith(orbitSpeedSeconds: value.round()),
                  ),
                ),
                _SpaceSlider(
                  label: l10n.spaceWidth,
                  value: _settings.panWidth,
                  min: _settings.outputProfile == OutputProfile.tws &&
                          _settings.spatialPattern !=
                              SpatialPattern.wildBreeze &&
                          _settings.spatialPattern != SpatialPattern.fsz
                      ? 0.15
                      : 0,
                  max: _settings.outputProfile == OutputProfile.tws &&
                          _settings.spatialPattern !=
                              SpatialPattern.wildBreeze &&
                          _settings.spatialPattern != SpatialPattern.fsz
                      ? 0.88
                      : 1,
                  divisions: 100,
                  onChanged: (value) => _update(
                    (settings) => settings.copyWith(panWidth: value),
                  ),
                ),
                _SpaceSlider(
                  label: l10n.spaceWarmth,
                  value: _settings.warmth,
                  min: -3,
                  max: 3,
                  divisions: 60,
                  onChanged: (value) => _update(
                    (settings) => settings.copyWith(warmth: value),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check_rounded),
                    label: Text(l10n.apply),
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

class _SpaceTuningSheet extends StatefulWidget {
  const _SpaceTuningSheet({
    required this.controller,
    required this.initialSettings,
  });

  final MusicController controller;
  final AppSettings initialSettings;

  @override
  State<_SpaceTuningSheet> createState() => _SpaceTuningSheetState();
}

class _SpaceTuningSheetState extends State<_SpaceTuningSheet> {
  late AppSettings _settings = widget.initialSettings;
  bool _saving = false;
  bool _toneUpdating = false;

  void _update(AppSettings Function(AppSettings) update) {
    final nextSettings = update(_settings);
    setState(() => _settings = nextSettings);
    unawaited(widget.controller.previewSpatialSettings(nextSettings));
  }

  Future<void> _setLiveSpaceTone(LiveSpaceTonePreset tone) async {
    if (_toneUpdating || _settings.liveSpaceTone == tone) return;
    final previousSettings = _settings;
    final nextSettings = _settings.copyWith(liveSpaceTone: tone);
    setState(() {
      _settings = nextSettings;
      _toneUpdating = true;
    });
    try {
      await widget.controller.previewSpatialSettings(nextSettings);
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'space tone',
        ),
      );
      if (!mounted) return;
      setState(() {
        _settings = previousSettings;
        _toneUpdating = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.quickSpaceSaveFailed),
        ),
      );
      return;
    }
    if (mounted) setState(() => _toneUpdating = false);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.controller.updateSettings(_settings);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'space tuning',
        ),
      );
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.quickSpaceSaveFailed),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    const accent = Color(0xFF5DE2A5);
    final profiles = [
      OutputProfile.tws,
      OutputProfile.headphones,
      OutputProfile.speaker,
      OutputProfile.car,
      OutputProfile.auto,
    ];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: colorScheme.surface.withValues(alpha: 0.97),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: accent.withValues(alpha: 0.28)),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color:
                          colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    const Icon(Icons.stadium_rounded, color: accent),
                    const SizedBox(width: 10),
                    Text(
                      l10n.spaceTuning,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Text(
                  l10n.spaceOutputProfile,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final profile in profiles)
                      ChoiceChip(
                        label: Text(_outputProfileLabel(l10n, profile)),
                        selected: _settings.outputProfile == profile,
                        selectedColor: accent.withValues(alpha: 0.22),
                        side: BorderSide(
                          color: _settings.outputProfile == profile
                              ? accent
                              : colorScheme.outlineVariant,
                        ),
                        onSelected: (_) => _update(
                          (settings) => settings.copyWith(
                            outputProfile: profile,
                          ),
                        ),
                      ),
                  ],
                ),
                if (_settings.outputProfile == OutputProfile.car) ...[
                  const SizedBox(height: 18),
                  Text(
                    l10n.carSeatPosition,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final seat in CarSeatPosition.values)
                        ChoiceChip(
                          label: Text(switch (seat) {
                            CarSeatPosition.center => l10n.carSeatCenter,
                            CarSeatPosition.driver => l10n.carSeatDriver,
                            CarSeatPosition.passenger => l10n.carSeatPassenger,
                          }),
                          selected: _settings.carSeatPosition == seat,
                          selectedColor: accent.withValues(alpha: 0.22),
                          onSelected: (_) => _update(
                            (settings) =>
                                settings.copyWith(carSeatPosition: seat),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                Text(
                  l10n.spaceLivePreset,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final room in LiveSpaceRoomPreset.values)
                      ChoiceChip(
                        label: Text(_liveSpacePresetLabel(l10n, room)),
                        selected: _settings.liveSpacePreset == room,
                        selectedColor: accent.withValues(alpha: 0.22),
                        onSelected: (_) => _update(
                          (settings) => settings.withLiveSpacePreset(room),
                        ),
                      ),
                  ],
                ),
                if (_settings.liveSpaceEnabled &&
                    _settings.liveSpacePreset !=
                        LiveSpaceRoomPreset.underwater) ...[
                  const SizedBox(height: 18),
                  Text(
                    l10n.spaceLiveTone,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (tone, label, icon) in [
                        (
                          LiveSpaceTonePreset.balanced,
                          l10n.spaceToneBalanced,
                          Icons.tune_rounded,
                        ),
                        (
                          LiveSpaceTonePreset.acoustic,
                          l10n.spaceToneAcoustic,
                          Icons.music_note_rounded,
                        ),
                        (
                          LiveSpaceTonePreset.bassBoost,
                          l10n.spaceToneBassBoost,
                          Icons.speaker_rounded,
                        ),
                      ])
                        ChoiceChip(
                          avatar: Icon(icon, size: 18),
                          label: Text(label),
                          selected: _settings.liveSpaceTone == tone,
                          selectedColor: accent.withValues(alpha: 0.22),
                          onSelected: _toneUpdating
                              ? null
                              : (_) => _setLiveSpaceTone(tone),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 18),
                _SpaceSlider(
                  label: l10n.spaceLiveWidth,
                  value: _settings.liveSpaceWidth,
                  min: 0,
                  max: 1,
                  divisions: 100,
                  onChanged: (value) => _update(
                    (settings) => settings.copyWith(liveSpaceWidth: value),
                  ),
                ),
                _SpaceSlider(
                  label: _settings.liveSpacePreset ==
                          LiveSpaceRoomPreset.underwater
                      ? l10n.spaceLiveUnderwaterDepth
                      : l10n.spaceLiveDepth,
                  value: _settings.liveSpaceDepth,
                  min: 0,
                  max: 1,
                  divisions: 100,
                  onChanged: (value) => _update(
                    (settings) => settings.copyWith(liveSpaceDepth: value),
                  ),
                ),
                const SizedBox(height: 18),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _SpaceSlider(
                            label: l10n.spaceLiveSpeed,
                            value: _settings.liveSpaceSpeed,
                            min: liveSpaceMinSpeed,
                            max: liveSpaceMaxSpeed,
                            divisions: 15,
                            minWidth: 220,
                            onChanged: (value) => _update(
                              (settings) =>
                                  settings.copyWith(liveSpaceSpeed: value),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        TextButton(
                          onPressed: () => _update(
                            (settings) =>
                                settings.copyWith(liveSpaceSpeed: 1.0),
                          ),
                          child: Text(l10n.spaceLiveSpeedReset),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<bool>(
                      segments: [
                        ButtonSegment<bool>(
                          value: false,
                          label: Text(l10n.spaceLivePitchDistort),
                        ),
                        ButtonSegment<bool>(
                          value: true,
                          label: Text(l10n.spaceLivePitchPreserve),
                        ),
                      ],
                      selected: {_settings.liveSpacePreservePitch},
                      onSelectionChanged: (selection) => _update(
                        (settings) => settings.copyWith(
                          liveSpacePreservePitch: selection.first,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      (_settings.liveSpaceSpeed - 1.0).abs() < 0.005
                          ? l10n.spaceLivePitchNeutralHint
                          : l10n.spaceLivePitchHint,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant
                                .withValues(
                                  alpha:
                                      (_settings.liveSpaceSpeed - 1.0).abs() <
                                              0.005
                                          ? 0.68
                                          : 1,
                                ),
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check_rounded),
                    label: Text(l10n.apply),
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

class _SpaceSlider extends StatelessWidget {
  const _SpaceSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    this.minWidth,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final double? minWidth;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: minWidth == null
            ? const BoxConstraints()
            : BoxConstraints(minWidth: minWidth!),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$label · ${value.toStringAsFixed(2)}x'),
            Slider(
              value: value.clamp(min, max).toDouble(),
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ],
        ),
      );
}

class _FszEffectDescriptor {
  const _FszEffectDescriptor({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
}

const List<_FszEffectDescriptor> _fszEffectsCatalog = [
  _FszEffectDescriptor(
    id: 'whisper',
    title: 'Sát tai',
    subtitle: 'ASMR khô tuyệt đối dí sát vành tai',
    icon: Icons.hearing_rounded,
    color: Color(0xFF43E0D3),
  ),
  _FszEffectDescriptor(
    id: 'hollowTwin',
    title: 'Hát bè',
    subtitle: 'Tắt xoay · Dò tone bè quãng 3 & đáp cuối câu',
    icon: Icons.groups_rounded,
    color: Color(0xFF7CE8FF),
  ),
  _FszEffectDescriptor(
    id: 'abyss',
    title: 'Hố đen hút xa',
    subtitle: 'Rút bass vào hang sâu rồi bung mạnh',
    icon: Icons.cyclone_rounded,
    color: Color(0xFF8C9EFF),
  ),
  _FszEffectDescriptor(
    id: 'underwater',
    title: 'Dưới nước',
    subtitle: 'Chuẩn Dưới nước Live Space, ngoi lên khi Drop',
    icon: Icons.water_rounded,
    color: Color(0xFF26C6DA),
  ),
  _FszEffectDescriptor(
    id: 'beatGravity',
    title: 'Nhịp đập theo bass',
    subtitle: 'Vòm cao + sub đập mạnh theo kick',
    icon: Icons.graphic_eq_rounded,
    color: Color(0xFFFF6E91),
  ),
  _FszEffectDescriptor(
    id: 'bandSurround',
    title: 'Ngồi giữa ban nhạc',
    subtitle: 'Ca sĩ đứng trước · nhạc cụ xoay 8D',
    icon: Icons.surround_sound_rounded,
    color: Color(0xFF69F0AE),
  ),
  _FszEffectDescriptor(
    id: 'studioMonitors',
    title: 'Loa phòng thu trước mặt',
    subtitle: 'Tắt xoay 8D · cặp loa cách mặt 1.8m',
    icon: Icons.speaker_group_rounded,
    color: Color(0xFFFFB74D),
  ),
];

class _FszDirectorDeckSheet extends StatefulWidget {
  const _FszDirectorDeckSheet({required this.controller});

  final MusicController controller;

  @override
  State<_FszDirectorDeckSheet> createState() => _FszDirectorDeckSheetState();
}

class _FszDirectorDeckSheetState extends State<_FszDirectorDeckSheet> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.controller.setFszTelemetryEnabled(true));
  }

  @override
  void dispose() {
    unawaited(widget.controller.setFszTelemetryEnabled(false));
    super.dispose();
  }

  String _sceneDisplayName(String sceneId) {
    if (sceneId == 'core') return 'Nền 6D Cốt lõi';
    for (final item in _fszEffectsCatalog) {
      if (item.id == sceneId) return item.title;
    }
    return sceneId;
  }

  String _archetypeDisplayName(String? raw) => switch (raw) {
        'balladVocal' => 'Ballad · Vocal xuyên suốt',
        'edmDrop' => 'EDM · Bass Drop',
        'rapHipHop' => 'Rap · Hip-Hop',
        'fullBand' => 'Pop · Ban nhạc',
        'instrumental' => 'Hòa tấu · Không lời',
        _ => 'Phân tích toàn bài',
      };

  String _sectionDisplayName(String? raw) => switch (raw) {
        'intro' => 'Intro',
        'verseIntimate' => 'Phiên khúc lắng',
        'verseGroove' => 'Phiên khúc nhịp',
        'preChorusBuild' => 'Build-up',
        'dropImpact' => 'Cú Drop!',
        'chorusPeak' => 'Điệp khúc',
        'bridgeBreakdown' => 'Bridge · Lắng sâu',
        'instrumentalSolo' => 'Solo nhạc cụ',
        'outro' => 'Outro',
        _ => '',
      };

  Future<void> _selectScene(String? sceneId) async {
    await HapticFeedback.selectionClick();
    await widget.controller.setFszLockedScene(sceneId);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const accent = Color(0xFF43E0D3);
    return SafeArea(
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        decoration: BoxDecoration(
          color: colorScheme.surface.withValues(alpha: 0.98),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border.all(color: accent.withValues(alpha: 0.34)),
        ),
        child: ValueListenableBuilder<FszDirectorTelemetry>(
          valueListenable: widget.controller.fszTelemetryListenable,
          builder: (context, telemetry, _) {
            final isAuto = telemetry.lockedScene == null;
            final beatGlow = telemetry.beatPulse.clamp(0.0, 1.0);
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colorScheme.onSurfaceVariant
                            .withValues(alpha: 0.42),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        width: 11,
                        height: 11,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: accent.withValues(
                            alpha: (0.55 + 0.45 * beatGlow).clamp(0.0, 1.0),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: accent.withValues(
                                alpha: (0.25 + 0.55 * beatGlow).clamp(0.0, 1.0),
                              ),
                              blurRadius: 6 + 10 * beatGlow,
                              spreadRadius: 1 + 2 * beatGlow,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Đạo diễn fsz · 7 Hiệu ứng',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: (isAuto ? accent : const Color(0xFFFFB74D))
                              .withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: (isAuto ? accent : const Color(0xFFFFB74D))
                                .withValues(alpha: 0.55),
                          ),
                        ),
                        child: Text(
                          isAuto ? 'TỰ ĐỘNG' : 'KHÓA THỬ',
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: isAuto
                                        ? accent
                                        : const Color(0xFFFFB74D),
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.6,
                                  ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Đang chạy: ${_sceneDisplayName(telemetry.activeScene)}',
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        avatar: Icon(
                          isAuto
                              ? Icons.auto_mode_rounded
                              : Icons.lock_open_rounded,
                          size: 16,
                        ),
                        label: const Text('Tự động'),
                        selected: isAuto,
                        selectedColor: accent.withValues(alpha: 0.22),
                        side: BorderSide(
                          color: isAuto ? accent : colorScheme.outlineVariant,
                        ),
                        onSelected: (_) => _selectScene(null),
                      ),
                    ],
                  ),
                  if (isAuto) ...[
                    const SizedBox(height: 10),
                    _buildProducerScriptStrip(context, telemetry, accent),
                  ],
                  const SizedBox(height: 14),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      const gap = 10.0;
                      final tileWidth = (constraints.maxWidth - gap) * 0.5;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (final item in _fszEffectsCatalog)
                            _buildEffectTile(
                              context,
                              item: item,
                              width: tileWidth,
                              weight: telemetry.weightOf(item.id),
                              isActive: telemetry.activeScene == item.id,
                              isLocked: telemetry.lockedScene == item.id,
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Chạm 1 ô để khóa nghe thử ngay chiêu đó · Chạm lại (hoặc chọn Tự động) để giao lại cho Đạo diễn tự biến hóa theo nhạc.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant
                              .withValues(alpha: 0.85),
                        ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildProducerScriptStrip(
    BuildContext context,
    FszDirectorTelemetry telemetry,
    Color accent,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasBoard = telemetry.storyboardReady;
    final sectionLabel = _sectionDisplayName(telemetry.section);
    final dropSoon = hasBoard &&
        telemetry.nextDropInSec >= 0.0 &&
        telemetry.nextDropInSec <= 10.0;
    final cueSoon = hasBoard &&
        telemetry.nextScene != null &&
        telemetry.nextCueInSec >= 0.0 &&
        telemetry.nextCueInSec <= 10.0;

    final String headerText;
    if (hasBoard) {
      final cuesTag =
          telemetry.cueCount > 0 ? ' · ${telemetry.cueCount} cảnh' : '';
      headerText =
          'Kịch bản DJ · ${_archetypeDisplayName(telemetry.archetype)}$cuesTag';
    } else if (telemetry.scanning) {
      headerText = 'Đang quét bản đồ năng lượng toàn bài...';
    } else {
      headerText = 'Đạo diễn trực tiếp (tự biến hóa theo nhạc)';
    }

    String lookaheadText = '';
    if (dropSoon) {
      final secs = telemetry.nextDropInSec.ceil().clamp(1, 10);
      lookaheadText = 'Cú Drop sau ${secs}s → Bung Nền 6D';
    } else if (cueSoon) {
      final secs = telemetry.nextCueInSec.ceil().clamp(1, 10);
      lookaheadText =
          'Sắp tới (${secs}s): ${_sceneDisplayName(telemetry.nextScene!)}';
    }

    final borderCol = dropSoon
        ? const Color(0xFFFFB74D).withValues(alpha: 0.55)
        : (hasBoard
            ? accent.withValues(alpha: 0.36)
            : colorScheme.outlineVariant.withValues(alpha: 0.45));

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderCol, width: 1.0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                hasBoard
                    ? Icons.auto_awesome_rounded
                    : (telemetry.scanning
                        ? Icons.graphic_eq_rounded
                        : Icons.sensors_rounded),
                size: 15,
                color: hasBoard ? accent : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  headerText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: hasBoard
                            ? colorScheme.onSurface
                            : colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
              if (hasBoard && sectionLabel.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    sectionLabel,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: accent,
                          fontWeight: FontWeight.w700,
                          fontSize: 10.5,
                        ),
                  ),
                ),
            ],
          ),
          if (lookaheadText.isNotEmpty) ...[
            const SizedBox(height: 5),
            Row(
              children: [
                Icon(
                  dropSoon
                      ? Icons.bolt_rounded
                      : Icons.fast_forward_rounded,
                  size: 14,
                  color: dropSoon
                      ? const Color(0xFFFFB74D)
                      : accent.withValues(alpha: 0.85),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    lookaheadText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 11.5,
                          color: dropSoon
                              ? const Color(0xFFFFB74D)
                              : colorScheme.onSurfaceVariant,
                          fontWeight:
                              dropSoon ? FontWeight.w700 : FontWeight.w500,
                        ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEffectTile(
    BuildContext context, {
    required _FszEffectDescriptor item,
    required double width,
    required double weight,
    required bool isActive,
    required bool isLocked,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final glowLevel = (isActive || isLocked)
        ? weight.clamp(0.45, 1.0)
        : weight.clamp(0.0, 1.0);
    final lit = isActive || isLocked || weight > 0.14;
    final percent = (weight * 100).round().clamp(0, 100);

    return SizedBox(
      width: width,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _selectScene(isLocked ? null : item.id),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            decoration: BoxDecoration(
              color: lit
                  ? item.color.withValues(alpha: 0.10 + 0.14 * glowLevel)
                  : colorScheme.surfaceContainerHighest.withValues(alpha: 0.36),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: lit
                    ? item.color.withValues(alpha: 0.45 + 0.50 * glowLevel)
                    : colorScheme.outlineVariant.withValues(alpha: 0.45),
                width: lit ? 1.45 : 0.9,
              ),
              boxShadow: lit
                  ? [
                      BoxShadow(
                        color: item.color.withValues(alpha: 0.24 * glowLevel),
                        blurRadius: 14,
                        spreadRadius: 0.5,
                      ),
                    ]
                  : const [],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      item.icon,
                      size: 19,
                      color: lit ? item.color : colorScheme.onSurfaceVariant,
                    ),
                    const Spacer(),
                    if (isLocked)
                      Icon(
                        Icons.lock_rounded,
                        size: 14,
                        color: item.color,
                      )
                    else if (isActive)
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: item.color,
                        ),
                      ),
                    const SizedBox(width: 5),
                    Text(
                      '$percent%',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: lit
                                ? item.color
                                : colorScheme.onSurfaceVariant
                                    .withValues(alpha: 0.72),
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: lit
                            ? colorScheme.onSurface
                            : colorScheme.onSurface.withValues(alpha: 0.88),
                      ),
                ),
                const SizedBox(height: 3),
                Text(
                  item.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 11.2,
                        height: 1.25,
                        color: colorScheme.onSurfaceVariant
                            .withValues(alpha: lit ? 0.95 : 0.72),
                      ),
                ),
                const SizedBox(height: 9),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    height: 4,
                    width: double.infinity,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.30),
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: weight.clamp(0.0, 1.0),
                      child: ColoredBox(color: item.color),
                    ),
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
