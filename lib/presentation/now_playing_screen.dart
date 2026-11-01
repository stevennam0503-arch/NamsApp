import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import 'package:palette_generator/palette_generator.dart';
import 'package:provider/provider.dart';

import '../data/artwork_cache.dart';
import '../data/lyrics_repository.dart';
import '../domain/app_settings.dart';
import '../domain/lyric_line.dart';
import '../domain/repeat_mode.dart';
import '../domain/shuffle_mode.dart';
import '../domain/song.dart';
import '../domain/spatial_audio.dart';
import '../domain/tag_item.dart';
import '../l10n/app_localizations.dart';
import 'music_controller.dart';
import 'lyrics_screen.dart';
import 'ocean_waves.dart';
import 'song_tags_sheet.dart';

typedef _NowPlayingSelection = ({
  Song? song,
  bool animatedBackgroundEnabled,
  bool isEightDEnabled,
  bool isLiveSpaceEnabled,
  bool isPlaying,
  OutputProfile outputProfile,
  SpatialPattern spatialPattern,
  LiveSpaceRoomPreset liveSpacePreset,
  ShuffleMode shuffleMode,
  RepeatMode repeatMode,
  List<TagItem> tags,
});

class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver, RouteAware {
  late final AnimationController _rotation;
  StreamSubscription<bool>? _playbackSubscription;
  StreamSubscription<Song?>? _songSubscription;
  PageRoute<dynamic>? _route;
  bool _routeIsTop = true;
  bool _appResumed = true;
  Color _dominantColor = const Color(0xFF6B5CE7);
  int? _paletteSongId;
  Future<Uint8List?>? _artworkFuture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _rotation = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    );
    final player = context.read<MusicController>().player;
    _syncRotation(player.isPlaying);
    final currentSong = player.currentSong;
    if (currentSong != null) _loadPalette(currentSong);
    _playbackSubscription = player.playingStream.listen((playing) {
      if (!mounted) return;
      _syncRotation(playing);
    });
    _songSubscription = player.songStream.listen((song) {
      if (mounted && song != null) _loadPalette(song);
    });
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
      _syncRotation(context.read<MusicController>().player.isPlaying);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    _syncRotation(context.read<MusicController>().player.isPlaying);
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
    _routeIsTop = isTop;
    _syncRotation(context.read<MusicController>().player.isPlaying);
  }

  void _syncRotation(bool playing) {
    if (playing && _routeIsTop && _appResumed) {
      if (!_rotation.isAnimating) _rotation.repeat();
    } else {
      _rotation.stop();
    }
  }

  Future<void> _showEightDTuning(
    BuildContext context,
    MusicController controller,
  ) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _EightDTuningSheet(
          controller: controller,
          initialSettings: controller.settings,
        ),
      );

  Future<void> _showSpaceTuning(
    BuildContext context,
    MusicController controller,
  ) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _SpaceTuningSheet(
          controller: controller,
          initialSettings: controller.settings,
        ),
      );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    oceanWaveRouteObserver.unsubscribe(this);
    _playbackSubscription?.cancel();
    _songSubscription?.cancel();
    _rotation.dispose();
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
          outputProfile: controller.settings.outputProfile,
          spatialPattern: controller.settings.spatialPattern,
          liveSpacePreset: controller.settings.liveSpacePreset,
          shuffleMode: controller.shuffleMode,
          repeatMode: controller.repeatMode,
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
          return Scaffold(
            appBar: AppBar(
              title: Text(l10n.nowPlaying),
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
            body: Stack(
              fit: StackFit.expand,
              children: [
                OceanWaveBackdrop(
                  animated: selection.animatedBackgroundEnabled,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          _dominantColor.withValues(alpha: 0.18),
                          Theme.of(context).colorScheme.surface.withValues(
                                alpha: 0.88,
                              ),
                        ],
                        stops: const [0.12, 1],
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      Expanded(
                        child: Center(
                          child: SizedBox(
                            width: 300,
                            height: 300,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                if ((selection.isEightDEnabled ||
                                        selection.isLiveSpaceEnabled) &&
                                    selection.isPlaying)
                                  Positioned.fill(
                                    child: _SpaceAura(
                                      animation: _rotation,
                                      dominantColor: _dominantColor,
                                      isEightD: selection.isEightDEnabled,
                                      isLiveSpace: selection.isLiveSpaceEnabled,
                                    ),
                                  ),
                                RepaintBoundary(
                                  child: RotationTransition(
                                    turns: _rotation,
                                    child:
                                        _VinylArtwork(artwork: _artworkFuture),
                                  ),
                                ),
                                Positioned(
                                  top: 18,
                                  right: 18,
                                  child: Tooltip(
                                    message: song.isLeastPlayedException
                                        ? l10n.leastPlayedExceptionOn
                                        : l10n.leastPlayedExceptionOff,
                                    child: FilterChip(
                                      avatar: Icon(
                                        song.isLeastPlayedException
                                            ? Icons.do_not_disturb_on
                                            : Icons.do_not_disturb_on_outlined,
                                        size: 18,
                                      ),
                                      label: Text(l10n.leastPlayedException),
                                      selected: song.isLeastPlayedException,
                                      onSelected: (_) => controller
                                          .toggleLeastPlayedException(song),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: Column(
                          children: [
                            Text(
                              song.title,
                              style: Theme.of(context).textTheme.headlineSmall,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 6),
                            Text(song.artist,
                                style: Theme.of(context).textTheme.titleMedium),
                            const SizedBox(height: 4),
                            Text(
                              controller.shuffleMode == ShuffleMode.leastPlayed
                                  ? '${l10n.songViews(song.playCount)} · '
                                      '${l10n.leastPlayedChance(
                                      '${(controller.leastPlayedSelectionProbabilityFor(song) * 100).toStringAsFixed(4)}%',
                                    )}'
                                  : l10n.songViews(song.playCount),
                              style: Theme.of(context).textTheme.bodySmall,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              height: 44,
                              child: ListView(
                                scrollDirection: Axis.horizontal,
                                children: [
                                  for (final name in song.moodTags)
                                    InputChip(
                                      label: Text(name),
                                      onDeleted: () {
                                        final tag = controller.tags.where(
                                          (item) =>
                                              item.name.toLowerCase() ==
                                              name.toLowerCase(),
                                        );
                                        if (tag.isNotEmpty) {
                                          controller.toggleSongTag(
                                              song, tag.first);
                                        }
                                      },
                                    ),
                                  Padding(
                                    padding: const EdgeInsets.only(left: 4),
                                    child: ActionChip(
                                      avatar: const Icon(Icons.add, size: 18),
                                      label: Text(l10n.addTag),
                                      onPressed: () => showSongTagsSheet(
                                        context,
                                        controller,
                                        song,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            _PlaybackProgress(song: song),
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
                                      animation: _rotation,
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
                            _Lyrics(song: song),
                            const SizedBox(height: 20),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );

  void _loadPalette(Song song) {
    if (_paletteSongId == song.id) return;
    _paletteSongId = song.id;
    final artwork = ArtworkCache.load(song);
    _artworkFuture = artwork;
    _extractPalette(song.id, artwork);
  }

  Future<void> _extractPalette(
    int songId,
    Future<Uint8List?> artwork,
  ) async {
    try {
      final bytes = await artwork;
      if (bytes == null) return;
      final palette = await PaletteGenerator.fromImageProvider(
        MemoryImage(bytes),
        maximumColorCount: 12,
      );
      if (!mounted || _paletteSongId != songId) return;
      final color = palette.dominantColor?.color ?? const Color(0xFF6B5CE7);
      context.read<MusicController>().setAlbumArtSeedColor(color);
      setState(() => _dominantColor = color);
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'album artwork palette',
        ),
      );
    }
  }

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
                onPressed: controller.previous,
                icon: const Icon(Icons.skip_previous_rounded),
              ),
              FilledButton(
                onPressed: controller.togglePlayback,
                style: FilledButton.styleFrom(
                  shape: const CircleBorder(),
                  padding: const EdgeInsets.all(18),
                ),
                child: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 36,
                ),
              ),
              IconButton(
                iconSize: 34,
                onPressed: controller.next,
                icon: const Icon(Icons.skip_next_rounded),
              ),
              const SizedBox(width: 44),
            ],
          );
        },
      );

  Widget _repeatIcon(BuildContext context, MusicController controller) {
    final mode = controller.repeatMode;
    final color = mode == RepeatMode.off
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : Theme.of(context).colorScheme.primary;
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
    final choice = await showModalBottomSheet<int>(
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

class _VinylArtwork extends StatelessWidget {
  const _VinylArtwork({required this.artwork});

  final Future<Uint8List?>? artwork;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 280,
        height: 280,
        child: Stack(
          alignment: Alignment.center,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF171717),
                border: Border.all(color: Colors.white24, width: 2),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black38,
                    blurRadius: 24,
                    offset: Offset(0, 12),
                  ),
                ],
              ),
              child: const SizedBox.expand(),
            ),
            for (var ring = 0; ring < 5; ring++)
              Container(
                width: 220 - ring * 18,
                height: 220 - ring * 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white12),
                ),
              ),
            ClipOval(
              child: FutureBuilder<Uint8List?>(
                future: artwork,
                builder: (context, snapshot) {
                  final bytes = snapshot.data;
                  if (bytes != null) {
                    return Image.memory(
                      bytes,
                      width: 126,
                      height: 126,
                      fit: BoxFit.cover,
                    );
                  }
                  return Container(
                    width: 126,
                    height: 126,
                    color: Theme.of(context).colorScheme.primary,
                    child:
                        const Icon(Icons.album, size: 68, color: Colors.white),
                  );
                },
              ),
            ),
          ],
        ),
      );
}

class _PlaybackProgress extends StatefulWidget {
  const _PlaybackProgress({required this.song});

  final Song song;

  @override
  State<_PlaybackProgress> createState() => _PlaybackProgressState();
}

class _PlaybackProgressState extends State<_PlaybackProgress> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final controller = context.read<MusicController>();
    return StreamBuilder<Duration>(
      stream: controller.player.positionStream,
      builder: (context, snapshot) {
        final position = snapshot.data ?? Duration.zero;
        final totalMs = controller.player.duration.inMilliseconds > 0
            ? controller.player.duration.inMilliseconds
            : widget.song.durationMs;
        final progress = totalMs == 0
            ? 0.0
            : (position.inMilliseconds / totalMs).clamp(0.0, 1.0).toDouble();
        final shown = _dragValue ?? progress;
        final shownPosition = _dragValue == null
            ? position
            : Duration(milliseconds: (totalMs * shown).round());
        return Column(
          children: [
            Slider(
              value: shown,
              onChanged: (value) => setState(() => _dragValue = value),
              onChangeEnd: (value) async {
                try {
                  await controller.seek(
                    Duration(milliseconds: (totalMs * value).round()),
                  );
                } finally {
                  if (mounted) setState(() => _dragValue = null);
                }
              },
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_format(shownPosition)),
                Text(_format(widget.song.duration)),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Lyrics extends StatefulWidget {
  const _Lyrics({required this.song});

  final Song song;

  @override
  State<_Lyrics> createState() => _LyricsState();
}

class _LyricsState extends State<_Lyrics> {
  late Future<List<LyricLine>> _lyrics;

  @override
  void initState() {
    super.initState();
    _lyrics = LyricsRepository().load(widget.song);
  }

  @override
  void didUpdateWidget(covariant _Lyrics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.path != widget.song.path) {
      _lyrics = LyricsRepository().load(widget.song);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<LyricLine>>(
        future: _lyrics,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Text(
                AppLocalizations.of(context)!.embeddedLyricsUnavailable);
          }
          final lines = snapshot.data;
          if (lines == null || lines.isEmpty) {
            return Text(
              AppLocalizations.of(context)!.lyricsNotFound,
              style: Theme.of(context).textTheme.bodySmall,
            );
          }
          return StreamBuilder<Duration>(
            stream: context.read<MusicController>().player.positionStream,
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
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              );
            },
          );
        },
      );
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

class _SpaceAura extends StatelessWidget {
  const _SpaceAura({
    required this.animation,
    required this.dominantColor,
    required this.isEightD,
    required this.isLiveSpace,
  });

  final Animation<double> animation;
  final Color dominantColor;
  final bool isEightD;
  final bool isLiveSpace;

  @override
  Widget build(BuildContext context) {
    if (!isEightD) {
      return _buildStageAura();
    }
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) => _buildOrbitAura(
        animation.value * 2 * math.pi,
        math.sin(animation.value * 2 * math.pi),
      ),
    );
  }

  Widget _buildStageAura() {
    const emerald = Color(0xFF5DE2A5);
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color:
              Color.lerp(emerald, dominantColor, 0.35)!.withValues(alpha: 0.5),
          width: 1.6,
        ),
        boxShadow: [
          BoxShadow(
            color: emerald.withValues(alpha: 0.22),
            blurRadius: 24,
            spreadRadius: 2,
          ),
          BoxShadow(
            color: dominantColor.withValues(alpha: 0.16),
            blurRadius: 30,
            spreadRadius: 3,
          ),
        ],
      ),
    );
  }

  Widget _buildOrbitAura(double phase, double pulse) {
    const aqua = Color(0xFF43E0D3);
    const emerald = Color(0xFF5DE2A5);
    final primaryGlow = isLiveSpace ? Color.lerp(aqua, emerald, 0.5)! : aqua;
    return Transform.rotate(
      angle: phase,
      child: Transform.scale(
        scale: 1 + pulse * 0.012,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: Color.lerp(primaryGlow, dominantColor, 0.35)!
                  .withValues(alpha: 0.45 + pulse * 0.12),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: primaryGlow.withValues(alpha: 0.16 + pulse * 0.04),
                blurRadius: 18 + pulse * 4,
                spreadRadius: 1,
              ),
              BoxShadow(
                color: dominantColor.withValues(alpha: 0.13),
                blurRadius: 25,
                spreadRadius: 2,
              ),
            ],
          ),
          child: CustomPaint(
            painter: _SpaceOrbitPainter(
              phase: phase,
              color: primaryGlow,
              opacity: 0.65 + pulse * 0.2,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

class _SpaceOrbitPainter extends CustomPainter {
  const _SpaceOrbitPainter({
    required this.phase,
    required this.color,
    required this.opacity,
  });

  final double phase;
  final Color color;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide * 0.49;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..color = color.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, phase, math.pi * 0.28, false, paint);
    canvas.drawArc(rect, phase + math.pi, math.pi * 0.12, false, paint);
  }

  @override
  bool shouldRepaint(covariant _SpaceOrbitPainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.color != color ||
      oldDelegate.opacity != opacity;
}

class _EightDButton extends StatelessWidget {
  const _EightDButton({
    required this.enabled,
    required this.pattern,
    required this.dominantColor,
    required this.animation,
    this.compact = false,
    required this.onTap,
    required this.onLongPress,
  });

  final bool enabled;
  final SpatialPattern pattern;
  final Color dominantColor;
  final Animation<double> animation;
  final bool compact;
  final ValueChanged<bool> onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final color = enabled ? const Color(0xFF43E0D3) : dominantColor;
    final patternLabel = _spatialPatternLabel(l10n, pattern).toUpperCase();
    return Tooltip(
      message: enabled ? l10n.turnEightDOff : l10n.turnEightDOn,
      child: AnimatedScale(
        scale: enabled ? 1.02 : 1,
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
                horizontal: compact ? 8 : 16,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: (enabled ? color : Colors.white).withValues(
                  alpha: enabled ? 0.14 : 0.06,
                ),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: color.withValues(alpha: enabled ? 0.9 : 0.42),
                  width: enabled ? 1.4 : 0.8,
                ),
                boxShadow: enabled
                    ? [
                        BoxShadow(
                          color: color.withValues(alpha: 0.28),
                          blurRadius: 18,
                          spreadRadius: 1,
                        ),
                        BoxShadow(
                          color: dominantColor.withValues(alpha: 0.16),
                          blurRadius: 24,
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
                  AnimatedBuilder(
                    animation: animation,
                    builder: (context, child) => Transform.rotate(
                      angle: enabled ? animation.value * 0.5 : 0,
                      child: child,
                    ),
                    child: Icon(
                      enabled
                          ? Icons.spatial_audio_rounded
                          : Icons.spatial_audio_off_rounded,
                      color: enabled ? color : colorScheme.onSurfaceVariant,
                      size: 22,
                    ),
                  ),
                  SizedBox(width: compact ? 6 : 10),
                  Flexible(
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
                                    color: colorScheme.onSurface,
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                        if (enabled)
                          Text(
                            l10n.eightDStatus(patternLabel),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                  color: color,
                                  letterSpacing: 0.4,
                                ),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(width: compact ? 4 : 8),
                  Icon(
                    Icons.tune_rounded,
                    size: 16,
                    color: color.withValues(alpha: 0.9),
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
    final colorScheme = Theme.of(context).colorScheme;
    const accent = Color(0xFF5DE2A5);
    final color = enabled ? accent : dominantColor;
    final presetLabel = (compact && preset == LiveSpaceRoomPreset.slowedReverb
            ? l10n.spaceLiveSlowedShort
            : _liveSpacePresetLabel(l10n, preset))
        .toUpperCase();
    return Tooltip(
      message: enabled ? l10n.turnLiveSpaceOff : l10n.turnLiveSpaceOn,
      child: AnimatedScale(
        scale: enabled ? 1.02 : 1,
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
                horizontal: compact ? 8 : 16,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: (enabled ? color : Colors.white).withValues(
                  alpha: enabled ? 0.16 : 0.06,
                ),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: color.withValues(alpha: enabled ? 0.9 : 0.42),
                  width: enabled ? 1.4 : 0.8,
                ),
                boxShadow: enabled
                    ? [
                        BoxShadow(
                          color: color.withValues(alpha: 0.28),
                          blurRadius: 18,
                          spreadRadius: 1,
                        ),
                        BoxShadow(
                          color: dominantColor.withValues(alpha: 0.16),
                          blurRadius: 24,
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
                    color: enabled ? color : colorScheme.onSurfaceVariant,
                    size: 22,
                  ),
                  SizedBox(width: compact ? 6 : 10),
                  Flexible(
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
                                    color: colorScheme.onSurface,
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                        if (enabled)
                          Text(
                            l10n.spacePresetStatus(presetLabel),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                  color: color,
                                  letterSpacing: 0.4,
                                ),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(width: compact ? 4 : 8),
                  Icon(
                    Icons.tune_rounded,
                    size: 16,
                    color: color.withValues(alpha: 0.9),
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
    setState(() => _settings = update(_settings));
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
                      ChoiceChip(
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
                  min: _settings.outputProfile == OutputProfile.tws ? 0.15 : 0,
                  max: _settings.outputProfile == OutputProfile.tws ? 0.88 : 1,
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

  void _update(AppSettings Function(AppSettings) update) {
    setState(() => _settings = update(_settings));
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
                          (settings) {
                            final nextSpeed = liveSpaceSpeedAfterPresetChange(
                              from: _settings.liveSpacePreset,
                              to: room,
                              currentSpeed: _settings.liveSpaceSpeed,
                            );
                            return settings.copyWith(
                              liveSpacePreset: room,
                              liveSpaceSpeed: nextSpeed,
                            );
                          },
                        ),
                      ),
                  ],
                ),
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
                            min: 0.75,
                            max: 1.25,
                            divisions: 10,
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
