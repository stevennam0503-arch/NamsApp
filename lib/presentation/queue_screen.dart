import 'package:flutter/material.dart' hide RepeatMode;
import 'package:provider/provider.dart';

import '../domain/repeat_mode.dart';
import '../domain/shuffle_mode.dart';
import '../domain/song.dart';
import '../l10n/app_localizations.dart';
import 'music_controller.dart';
import 'ocean_waves.dart' show oceanWaveRouteObserver;
import 'widgets/dolphin_reef_scene.dart';

typedef _QueueScreenSelection = ({
  Song? currentSong,
  Song? nextSong,
  int? nextQueueIndex,
  bool isLoopingCurrent,
  bool isPlaying,
  bool animatedBackgroundEnabled,
  ShuffleMode shuffleMode,
  RepeatMode repeatMode,
});

/// Underwater Dolphin Reef QueueScreen:
/// Media3 ExoPlayer preloads exactly 1 upcoming song (`queueIndex + 1`), so this
/// screen distills the queue to that single preloaded song carried gracefully by
/// a swimming Bottlenose Dolphin amidst vibrant coral reef fish.
class QueueScreen extends StatefulWidget {
  const QueueScreen({super.key});

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen>
    with WidgetsBindingObserver, RouteAware {
  PageRoute<dynamic>? _route;
  Animation<double>? _routeAnimation;
  bool _routeIsTop = true;
  bool _routeTransitionComplete = false;
  bool _appResumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appResumed = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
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
      }
    }
  }

  void _handleRouteAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_routeTransitionComplete) {
      if (mounted) setState(() => _routeTransitionComplete = true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    if (mounted) setState(() => _appResumed = resumed);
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
    if (mounted) setState(() => _routeIsTop = isTop);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_route != null) oceanWaveRouteObserver.unsubscribe(this);
    _routeAnimation?.removeStatusListener(_handleRouteAnimationStatus);
    super.dispose();
  }

  _QueueScreenSelection _selectQueueState(MusicController controller) {
    final queue = controller.queue;
    final queueIndex = controller.player.queueIndex;
    final current = controller.currentSong;
    final repeatMode = controller.repeatMode;

    if (repeatMode == RepeatMode.forever && current != null) {
      return (
        currentSong: current,
        nextSong: current,
        nextQueueIndex: queueIndex >= 0 && queueIndex < queue.length
            ? queueIndex
            : null,
        isLoopingCurrent: true,
        isPlaying: controller.isPlaying,
        animatedBackgroundEnabled:
            controller.settings.animatedBackgroundEnabled,
        shuffleMode: controller.shuffleMode,
        repeatMode: repeatMode,
      );
    }

    Song? upcoming;
    int? upcomingIndex;
    if (queueIndex >= 0 && queueIndex + 1 < queue.length) {
      upcomingIndex = queueIndex + 1;
      upcoming = queue[upcomingIndex];
    } else if (queue.isNotEmpty && current == null) {
      upcomingIndex = 0;
      upcoming = queue.first;
    }

    return (
      currentSong: current,
      nextSong: upcoming,
      nextQueueIndex: upcomingIndex,
      isLoopingCurrent: false,
      isPlaying: controller.isPlaying,
      animatedBackgroundEnabled: controller.settings.animatedBackgroundEnabled,
      shuffleMode: controller.shuffleMode,
      repeatMode: repeatMode,
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenActive = _routeIsTop && _appResumed;
    return TickerMode(
      enabled: screenActive,
      child: Selector<MusicController, _QueueScreenSelection>(
        selector: (_, controller) => _selectQueueState(controller),
        builder: (context, data, _) {
          final controller = context.read<MusicController>();
          final l10n = AppLocalizations.of(context)!;
          final isVi = Localizations.localeOf(context).languageCode == 'vi';
          final nextSong = data.nextSong;
          final nextIndex = data.nextQueueIndex;
          final badgeLabel = data.isLoopingCurrent
              ? (isVi ? 'Đang lặp lại' : 'Repeating')
              : (isVi ? 'Bài tiếp theo' : 'Up next');
          final tapHint = data.isLoopingCurrent
              ? (isVi ? 'Chạm cá heo để phát lại từ đầu' : 'Tap dolphin to replay')
              : (isVi ? 'Chạm cá heo để phát ngay' : 'Tap dolphin to play now');
          final isLeastPlayed = data.shuffleMode == ShuffleMode.leastPlayed ||
              data.shuffleMode == ShuffleMode.leastPlayedMood;

          void playUpcoming() {
            if (nextSong == null) return;
            if (data.isLoopingCurrent) {
              controller.seek(Duration.zero);
              if (!data.isPlaying) controller.player.play();
              return;
            }
            if (nextIndex != null) {
              controller.player.skipToQueueItem(nextIndex);
            } else {
              controller.playQueue();
            }
          }

          return Scaffold(
            extendBodyBehindAppBar: true,
            backgroundColor: const Color(0xFF03101F),
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
              iconTheme: const IconThemeData(color: Color(0xE0E6F7FF)),
              centerTitle: true,
              title: Text(
                l10n.queue,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: const Color(0xF0EAF8FF),
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.4,
                    ),
              ),
              actions: [
                if (nextSong != null)
                  IconButton(
                    tooltip: l10n.queuePlay,
                    onPressed: playUpcoming,
                    icon: const Icon(Icons.play_arrow_rounded),
                  ),
              ],
            ),
            body: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: DolphinReefScene(
                    animate: data.animatedBackgroundEnabled &&
                        screenActive &&
                        _routeTransitionComplete,
                    hasDolphinSong: nextSong != null,
                    badgeLabel: badgeLabel,
                    songTitle: nextSong?.title ?? '',
                    songSubtitle: nextSong == null
                        ? ''
                        : '${nextSong.artist} · ${l10n.songViews(nextSong.playCount)}',
                    tapHint: tapHint,
                    isLoopingCurrent: data.isLoopingCurrent,
                    onDolphinTap: nextSong == null ? null : playUpcoming,
                  ),
                ),
                if (nextSong == null)
                  Center(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 32),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 16,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        color: const Color(0xFF061E36).withValues(alpha: 0.72),
                        border: Border.all(
                          color: const Color(0xFF5CEFE6).withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.waves_rounded,
                            color: Color(0xFF63F2EA),
                            size: 28,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            l10n.queueEmpty,
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(color: const Color(0xFFEAF7FF)),
                          ),
                        ],
                      ),
                    ),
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
                          if (data.currentSong != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(999),
                                color: const Color(0xFF041629)
                                    .withValues(alpha: 0.68),
                                border: Border.all(
                                  color: const Color(0xFF53DCE8)
                                      .withValues(alpha: 0.25),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    data.isPlaying
                                        ? Icons.graphic_eq_rounded
                                        : Icons.pause_rounded,
                                    size: 16,
                                    color: const Color(0xFF5CF5E8),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      '${isVi ? 'Đang phát' : 'Playing'}: ${data.currentSong!.title}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                            color: const Color(0xD8D7F1FF),
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (nextSong != null) ...[
                            const SizedBox(height: 12),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _OceanGlassActionPill(
                                  key: const Key('queue-play-next-button'),
                                  icon: Icons.play_arrow_rounded,
                                  label: data.isLoopingCurrent
                                      ? (isVi ? 'Phát lại' : 'Replay')
                                      : (isVi ? 'Phát ngay' : 'Play next'),
                                  primary: true,
                                  onTap: playUpcoming,
                                ),
                                if (!data.isLoopingCurrent &&
                                    nextIndex != null) ...[
                                  const SizedBox(width: 12),
                                  _OceanGlassActionPill(
                                    key: const Key('queue-remove-next-button'),
                                    icon: isLeastPlayed
                                        ? Icons.shuffle_rounded
                                        : Icons.close_rounded,
                                    label: isLeastPlayed
                                        ? (isVi ? 'Đổi bài khác' : 'Swap next')
                                        : l10n.removeFromQueue,
                                    primary: false,
                                    onTap: () =>
                                        controller.removeFromQueue(nextIndex),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _OceanGlassActionPill extends StatelessWidget {
  const _OceanGlassActionPill({
    super.key,
    required this.icon,
    required this.label,
    required this.primary,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              gradient: primary
                  ? const LinearGradient(
                      colors: [Color(0xFF47E6DC), Color(0xFF33B9F0)],
                    )
                  : null,
              color: primary
                  ? null
                  : const Color(0xFF07233E).withValues(alpha: 0.72),
              border: Border.all(
                color: primary
                    ? const Color(0xFF9DFDF8).withValues(alpha: 0.65)
                    : const Color(0xFF56DCF0).withValues(alpha: 0.35),
              ),
              boxShadow: primary
                  ? [
                      BoxShadow(
                        color: const Color(0xFF43E0D3).withValues(alpha: 0.28),
                        blurRadius: 16,
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: primary
                      ? const Color(0xFF031929)
                      : const Color(0xFFE0F6FF),
                ),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: primary
                            ? const Color(0xFF031929)
                            : const Color(0xFFE0F6FF),
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ],
            ),
          ),
        ),
      );
}

void showAddToPlaylistSheet(BuildContext context, Song song) {
  final controller = context.read<MusicController>();
  final l10n = AppLocalizations.of(context)!;
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.playlist_add),
            title: Text(l10n.createPlaylistNew),
            onTap: () async {
              Navigator.pop(sheetContext);
              final playlist = await controller.createPlaylist(
                l10n.playlistCreatedDefault,
              );
              await controller.addSongToPlaylist(playlist, song);
            },
          ),
          ...controller.playlists.map(
            (playlist) => ListTile(
              leading: const Icon(Icons.queue_music),
              title: Text(playlist.name),
              onTap: () async {
                await controller.addSongToPlaylist(playlist, song);
                if (sheetContext.mounted) Navigator.pop(sheetContext);
              },
            ),
          ),
          if (controller.playlists.isEmpty)
            ListTile(title: Text(l10n.noPlaylists)),
        ],
      ),
    ),
  );
}
