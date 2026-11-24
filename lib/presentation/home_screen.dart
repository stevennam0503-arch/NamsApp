import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/app_constants.dart';
import '../domain/song.dart';
import '../domain/tag_item.dart';
import '../l10n/app_localizations.dart';
import 'music_controller.dart';
import 'now_playing_screen.dart';
import 'ocean_route_lifecycle.dart';
import 'ocean_waves.dart';
import 'playlist_screen.dart';
import 'queue_screen.dart';
import 'settings_screen.dart';
import 'statistics_screen.dart';
import 'least_played_screens.dart';
import 'shuffle_mode_sheet.dart';
import 'bulk_tags_sheet.dart';
import 'song_tags_sheet.dart';
import 'tag_error_message.dart';
import 'tag_management_screen.dart';
import 'widgets/fish_swirl_background.dart';

typedef _HomeBackgroundSelection = ({
  bool animatedBackgroundEnabled,
  bool isPlaying,
});

typedef _HomeAppBarSelection = ({
  LibraryTab tab,
  bool loading,
  bool isEightDEnabled,
  bool isLiveSpaceEnabled,
  List<Song> selectionSongs,
});

typedef _HomeBannerStatusSelection = ({
  String? error,
  String? audioError,
  bool loading,
});

typedef _HomeHeroSelection = ({
  bool animatedBackgroundEnabled,
  bool isPlaying,
  int songCount,
});

typedef _HomeLibrarySelection = ({
  List<Song> visibleSongs,
  List<TagItem> tags,
  LibraryTab tab,
  bool loading,
  Set<String> moodFilter,
});

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with WidgetsBindingObserver, RouteAware {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  final Set<int> _selectedSongIds = {};
  final ValueNotifier<bool> _scrolling = ValueNotifier<bool>(false);
  Timer? _scrollResumeTimer;
  MusicController? _musicController;
  PageRoute<dynamic>? _route;
  bool _routeIsTop = true;
  bool _appResumed = true;
  bool _isSelecting = false;
  bool _onlyUntagged = false;
  bool _imbalanceDialogOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appResumed = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    final controller = context.read<MusicController>();
    _musicController = controller;
    controller.addListener(_handleControllerEvents);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(controller.initializeApp());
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
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    setState(() => _appResumed = resumed);
  }

  @override
  void didPush() {
    if (!_routeIsTop && mounted) setState(() => _routeIsTop = true);
  }

  @override
  void didPushNext() {
    _resetScrolling();
    if (_routeIsTop && mounted) setState(() => _routeIsTop = false);
  }

  @override
  void didPopNext() {
    _resetScrolling();
    if (!_routeIsTop && mounted) setState(() => _routeIsTop = true);
    if (!mounted) return;
    _consumePendingEvents(context.read<MusicController>());
  }

  @override
  void didPop() {
    if (_routeIsTop && mounted) setState(() => _routeIsTop = false);
  }

  void _handleControllerEvents() {
    final controller = _musicController;
    if (!mounted || controller == null) return;
    _consumePendingEvents(controller);
  }

  void _consumePendingEvents(MusicController controller) {
    if (controller.notice == null && controller.imbalanceEvent == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final notice = controller.takeNotice();
      if (notice != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(notice)));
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

  void _resetScrolling() {
    _scrollResumeTimer?.cancel();
    _scrollResumeTimer = null;
    if (_scrolling.value) _scrolling.value = false;
  }

  void _resetScrollingDeferred() {
    _scrollResumeTimer?.cancel();
    _scrollResumeTimer = null;
    if (!_scrolling.value) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrolling.value) _scrolling.value = false;
    });
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollStartNotification) {
      _scrollResumeTimer?.cancel();
      _scrollResumeTimer = null;
      if (!_scrolling.value) _scrolling.value = true;
    } else if (notification is ScrollEndNotification) {
      _scrollResumeTimer?.cancel();
      _scrollResumeTimer = Timer(const Duration(milliseconds: 180), () {
        if (mounted && _scrolling.value) _scrolling.value = false;
      });
    }
    return false;
  }

  List<Song> _filteredSongs(List<Song> visibleSongs, LibraryTab tab) =>
      _onlyUntagged && tab != LibraryTab.moods
          ? visibleSongs.where((song) => song.moodTags.isEmpty).toList()
          : visibleSongs;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_route != null) oceanWaveRouteObserver.unsubscribe(this);
    _musicController?.removeListener(_handleControllerEvents);
    _musicController = null;
    _scrollResumeTimer?.cancel();
    _scrolling.dispose();
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.read<MusicController>();
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenActive = _routeIsTop && _appResumed;
    return TickerMode(
      enabled: screenActive,
      child: PopScope(
        canPop: !_isSelecting,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _isSelecting) _exitSelectionMode();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: isDark
                  ? Selector<MusicController, _HomeBackgroundSelection>(
                      selector: (_, c) => (
                        animatedBackgroundEnabled:
                            c.settings.animatedBackgroundEnabled,
                        isPlaying: c.isPlaying,
                      ),
                      builder: (context, bg, _) => ValueListenableBuilder<bool>(
                        valueListenable: _scrolling,
                        builder: (context, scrolling, _) => FishSwirlBackground(
                          animate: bg.animatedBackgroundEnabled &&
                              bg.isPlaying &&
                              !scrolling &&
                              screenActive,
                          showSwirl: false,
                          framesPerSecond: 20,
                        ),
                      ),
                    )
                  : const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0xFFF4FBFC),
                            Color(0xFFE6F4F7),
                            Color(0xFFD9EEF2),
                          ],
                        ),
                      ),
                    ),
            ),
          Scaffold(
            backgroundColor: Colors.transparent,
            appBar: PreferredSize(
              preferredSize: const Size.fromHeight(kToolbarHeight),
              child: Selector<MusicController, _HomeAppBarSelection>(
                selector: (_, c) => (
                  tab: c.tab,
                  loading: c.loading,
                  isEightDEnabled: c.isEightDEnabled,
                  isLiveSpaceEnabled: c.isLiveSpaceEnabled,
                  selectionSongs:
                      _isSelecting ? c.visibleSongs : const <Song>[],
                ),
                builder: (context, bar, _) {
                  final selectableSongs = _isSelecting
                      ? _filteredSongs(bar.selectionSongs, bar.tab)
                      : const <Song>[];
                  return AppBar(
                    backgroundColor: Colors.transparent,
                    leading: _isSelecting
                        ? IconButton(
                            tooltip: l10n.cancel,
                            onPressed: _exitSelectionMode,
                            icon: const Icon(Icons.close),
                          )
                        : null,
                    title: Text(
                      _isSelecting
                          ? l10n.selectedCount(_selectedSongIds.length)
                          : switch (bar.tab) {
                              LibraryTab.all => l10n.allSongs,
                              LibraryTab.mostPlayed => l10n.mostPlayed,
                              LibraryTab.moods => l10n.moods,
                              LibraryTab.folders => l10n.folders,
                              LibraryTab.artists => l10n.browseArtists,
                            },
                    ),
                    actions: _isSelecting
                        ? [
                            IconButton(
                              tooltip: _allSongsSelected(selectableSongs)
                                  ? l10n.deselectAll
                                  : l10n.selectAll,
                              onPressed: selectableSongs.isEmpty
                                  ? null
                                  : () => _toggleSelectAll(selectableSongs),
                              icon: Icon(
                                _allSongsSelected(selectableSongs)
                                    ? Icons.deselect
                                    : Icons.select_all,
                              ),
                            ),
                            IconButton(
                              tooltip: l10n.addTags,
                              onPressed: _selectedSongIds.isEmpty
                                  ? null
                                  : () => _applyBulkTags(context, controller),
                              icon: const Icon(Icons.label),
                            ),
                            IconButton(
                              tooltip: l10n.removeTags,
                              onPressed: _selectedSongIds.isEmpty
                                  ? null
                                  : () => _applyBulkTags(
                                        context,
                                        controller,
                                        remove: true,
                                      ),
                              icon: const Icon(Icons.label_off_outlined),
                            ),
                          ]
                        : [
                            IconButton(
                              tooltip: l10n.scanDevice,
                              onPressed: bar.loading ? null : controller.scan,
                              icon: const Icon(Icons.refresh_rounded),
                            ),
                            IconButton(
                              tooltip: bar.isEightDEnabled
                                  ? l10n.turnEightDOff
                                  : l10n.turnEightDOn,
                              color: bar.isEightDEnabled
                                  ? Theme.of(context).colorScheme.primary
                                  : null,
                              onPressed: () =>
                                  controller.toggleEightD(!bar.isEightDEnabled),
                              icon: const Icon(Icons.threed_rotation),
                            ),
                            IconButton(
                              tooltip: bar.isLiveSpaceEnabled
                                  ? l10n.turnLiveSpaceOff
                                  : l10n.turnLiveSpaceOn,
                              color: bar.isLiveSpaceEnabled
                                  ? const Color(0xFF43E0D3)
                                  : null,
                              onPressed: () => controller
                                  .toggleLiveSpace(!bar.isLiveSpaceEnabled),
                              icon: const Icon(Icons.stadium_rounded),
                            ),
                            IconButton(
                              tooltip: l10n.shuffleMode,
                              onPressed: () => showShuffleModeSheet(context),
                              icon: const Icon(Icons.shuffle_rounded),
                            ),
                            PopupMenuButton<String>(
                              onSelected: (value) =>
                                  _openLibraryDestination(context, value),
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                    value: 'queue', child: Text(l10n.queue)),
                                PopupMenuItem(
                                    value: 'playlists',
                                    child: Text(l10n.playlists)),
                                PopupMenuItem(
                                    value: 'tags',
                                    child: Text(l10n.manageTags)),
                                PopupMenuItem(
                                  value: 'least_played_exceptions',
                                  child: Text(l10n.leastPlayedExceptionsTitle),
                                ),
                                PopupMenuItem(
                                  value: 'blocked_least_played',
                                  child: Text(l10n.blockedLeastPlayedTitle),
                                ),
                                PopupMenuItem(
                                  value: 'lowest_least_played',
                                  child: Text(l10n.lowestLeastPlayedTitle),
                                ),
                                const PopupMenuDivider(),
                                PopupMenuItem(
                                    value: 'artists',
                                    child: Text(l10n.browseArtists)),
                                PopupMenuItem(
                                    value: 'folders',
                                    child: Text(l10n.browseFolders)),
                                const PopupMenuDivider(),
                                PopupMenuItem(
                                    value: 'statistics',
                                    child: Text(l10n.statistics)),
                                PopupMenuItem(
                                    value: 'settings',
                                    child: Text(l10n.settings)),
                              ],
                            ),
                          ],
                  );
                },
              ),
            ),
            body: SafeArea(
              child: Column(
                children: [
                  Selector<MusicController, _HomeBannerStatusSelection>(
                    selector: (_, c) => (
                      error: c.error,
                      audioError: c.audioError,
                      loading: c.loading,
                    ),
                    builder: (context, status, _) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (status.error != null)
                          MaterialBanner(
                            content: Text(status.error!),
                            actions: [
                              TextButton(
                                onPressed: controller.scan,
                                child: Text(l10n.retry),
                              ),
                            ],
                          ),
                        if (status.audioError != null)
                          MaterialBanner(
                            content: Text(status.audioError!),
                            actions: [
                              TextButton(
                                onPressed: controller.initializeAudioService,
                                child: Text(l10n.retry),
                              ),
                            ],
                          ),
                        if (status.loading) const LinearProgressIndicator(),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Selector<MusicController, _HomeHeroSelection>(
                      selector: (_, c) => (
                        animatedBackgroundEnabled:
                            c.settings.animatedBackgroundEnabled,
                        isPlaying: c.isPlaying,
                        songCount: c.songs.length,
                      ),
                      builder: (context, hero, _) => Container(
                        width: double.infinity,
                        height: 160,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color:
                                const Color(0xFF43E0D3).withValues(alpha: 0.52),
                            width: 1.25,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(23),
                          child: ValueListenableBuilder<bool>(
                            valueListenable: _scrolling,
                            builder: (context, scrolling, _) =>
                                OceanWaveBackdrop(
                              animated: hero.animatedBackgroundEnabled &&
                                  screenActive,
                              paused: !hero.isPlaying || scrolling,
                              borderRadius: BorderRadius.circular(23),
                              child: SizedBox(
                                width: double.infinity,
                                height: double.infinity,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    22,
                                    16,
                                    22,
                                    14,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        l10n.appTitle.toUpperCase(),
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelMedium
                                            ?.copyWith(
                                              color: const Color(0xFF8CEFE9),
                                              letterSpacing: 2.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        l10n.songCount(hero.songCount),
                                        style: Theme.of(context)
                                            .textTheme
                                            .headlineSmall
                                            ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w800,
                                          shadows: const [
                                            Shadow(
                                              color: Colors.black54,
                                              blurRadius: 8,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Selector<MusicController, LibraryTab>(
                    selector: (_, c) => c.tab,
                    builder: (context, tab, _) {
                      if (tab == LibraryTab.moods) {
                        return const SizedBox.shrink();
                      }
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: FilterChip(
                            label: Text(l10n.untaggedOnly),
                            selected: _onlyUntagged,
                            backgroundColor: isDark
                                ? const Color(0xFF0A1E38)
                                    .withValues(alpha: 0.72)
                                : const Color(0xFFEAF6F7),
                            selectedColor: const Color(0xFF43E0D3)
                                .withValues(alpha: isDark ? 0.18 : 0.24),
                            side: BorderSide(
                              color: const Color(0xFF43E0D3)
                                  .withValues(alpha: 0.42),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(24),
                            ),
                            onSelected: (selected) =>
                                setState(() => _onlyUntagged = selected),
                          ),
                        ),
                      );
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _searchController,
                      builder: (context, searchValue, _) => TextField(
                        controller: _searchController,
                        onChanged: controller.setSearchInput,
                        decoration: InputDecoration(
                          hintText: l10n.searchHint,
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: searchValue.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: l10n.clearSearch,
                                  onPressed: () {
                                    _searchController.clear();
                                    controller.setSearchInput('');
                                  },
                                  icon: const Icon(Icons.clear),
                                ),
                          filled: true,
                          fillColor: isDark
                              ? const Color(0xFF0A1E38).withValues(alpha: 0.72)
                              : const Color(0xFFEAF6F7),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide(
                              color: const Color(0xFF43E0D3)
                                  .withValues(alpha: 0.42),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide(
                              color: const Color(0xFF43E0D3)
                                  .withValues(alpha: 0.42),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: const BorderSide(
                              color: Color(0xFF43E0D3),
                              width: 1.25,
                            ),
                          ),
                          isDense: true,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Selector<MusicController, _HomeLibrarySelection>(
                          selector: (_, c) => (
                            visibleSongs: c.visibleSongs,
                            tags: c.tags,
                            tab: c.tab,
                            loading: c.loading,
                            moodFilter: c.moodFilter,
                          ),
                          builder: (context, library, _) {
                            final songs = _filteredSongs(
                              library.visibleSongs,
                              library.tab,
                            );
                            return Column(
                              children: [
                                if (library.tab == LibraryTab.moods &&
                                    library.moodFilter.isNotEmpty)
                                  Padding(
                                    padding:
                                        const EdgeInsets.fromLTRB(16, 8, 16, 4),
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        l10n.todayMoods(
                                          library.moodFilter.join(' · '),
                                        ),
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelLarge,
                                      ),
                                    ),
                                  ),
                                Expanded(
                                  child: songs.isEmpty
                                      ? _EmptyLibrary(
                                          loading: library.loading,
                                          tab: library.tab,
                                          onScan: controller.scan,
                                          hasTags: library.tags.isNotEmpty,
                                          onManageTags: () =>
                                              Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  const TagManagementScreen(),
                                            ),
                                          ),
                                        )
                                      : RepaintBoundary(
                                          child: _ScrollPauseHost(
                                            onDisposed: _resetScrollingDeferred,
                                            child: NotificationListener<
                                                ScrollNotification>(
                                              onNotification:
                                                  _handleScrollNotification,
                                              child: _SongList(
                                                songs: songs,
                                                tab: library.tab,
                                                controller: controller,
                                                scrollController:
                                                    _scrollController,
                                                isSelecting: _isSelecting,
                                                selectedSongIds:
                                                    _selectedSongIds,
                                                onToggleSelection:
                                                    _toggleSelection,
                                                onBeginSelection:
                                                    _beginSelection,
                                              ),
                                            ),
                                          ),
                                        ),
                                ),
                              ],
                            );
                          },
                        ),
                        Selector<MusicController, Song?>(
                          selector: (_, c) => c.currentSong,
                          builder: (context, currentSong, _) {
                            if (currentSong == null) {
                              return const SizedBox.shrink();
                            }
                            return Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              child: _MiniPlayer(
                                song: currentSong,
                                onOpen: () => _openNowPlaying(context),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: Selector<MusicController, LibraryTab>(
              selector: (_, c) => c.tab,
              builder: (context, tab, _) => DecoratedBox(
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF040E1C).withValues(alpha: 0.94)
                      : const Color(0xFFEAF6F7),
                  border: Border(
                    top: BorderSide(
                      color: const Color(0xFF43E0D3).withValues(alpha: 0.2),
                    ),
                  ),
                ),
                child: NavigationBar(
                  backgroundColor: Colors.transparent,
                  selectedIndex: tab.index < 4 ? tab.index : 0,
                  onDestinationSelected: (index) {
                    final nextTab = const [
                      LibraryTab.all,
                      LibraryTab.mostPlayed,
                      LibraryTab.moods,
                      LibraryTab.folders,
                    ][index];
                    if (nextTab == LibraryTab.moods) {
                      _showMoodCheckIn(context, controller);
                    } else {
                      controller.selectTab(nextTab);
                    }
                  },
                  destinations: [
                    NavigationDestination(
                      icon: const Icon(Icons.library_music_outlined),
                      selectedIcon: const Icon(Icons.library_music),
                      label: l10n.allSongs,
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.trending_up),
                      label: l10n.mostPlayed,
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.mood),
                      label: l10n.moods,
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.folder_outlined),
                      label: l10n.folders,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }

  bool _allSongsSelected(List<Song> songs) =>
      songs.isNotEmpty &&
      songs.every((song) => _selectedSongIds.contains(song.id));

  void _toggleSelectAll(List<Song> songs) {
    setState(() {
      if (_allSongsSelected(songs)) {
        _selectedSongIds.removeAll(songs.map((song) => song.id));
      } else {
        _selectedSongIds.addAll(songs.map((song) => song.id));
      }
    });
  }

  void _beginSelection(int songId) {
    setState(() {
      _isSelecting = true;
      _selectedSongIds.add(songId);
    });
  }

  void _toggleSelection(int songId) {
    setState(() {
      if (!_selectedSongIds.add(songId)) _selectedSongIds.remove(songId);
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelecting = false;
      _selectedSongIds.clear();
    });
  }

  Future<void> _applyBulkTags(
    BuildContext context,
    MusicController controller, {
    bool remove = false,
  }) async {
    final selectedSongs = controller.songs
        .where((song) => _selectedSongIds.contains(song.id))
        .toList(growable: false);
    if (selectedSongs.isEmpty) return;
    final tagIds = await showBulkTagsSheet(
      context,
      controller,
      selectedSongs,
      remove: remove,
    );
    if (!context.mounted || tagIds == null || tagIds.isEmpty) return;
    final l10n = AppLocalizations.of(context)!;
    final songIds = selectedSongs.map((song) => song.id).toSet();
    try {
      if (remove) {
        await controller.removeTagsFromSongs(songIds, tagIds);
      } else {
        await controller.addTagsToSongs(songIds, tagIds);
      }
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(remove
              ? l10n.bulkTagsRemoved(tagIds.length, selectedSongs.length)
              : l10n.bulkTagsApplied(tagIds.length, selectedSongs.length)),
        ),
      );
      _exitSelectionMode();
    } on TagException catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tagErrorMessage(l10n, error))),
        );
      }
    }
  }

  Future<void> _openNowPlaying(BuildContext context) async {
    await Navigator.of(context).push(
      OceanDepthPageRoute<void>(
        builder: (_) => const NowPlayingScreen(),
      ),
    );
  }

  Future<void> _openLibraryDestination(
    BuildContext context,
    String destination,
  ) async {
    final controller = context.read<MusicController>();
    switch (destination) {
      case 'queue':
        await Navigator.of(context).push(
          OceanDepthPageRoute<void>(builder: (_) => const QueueScreen()),
        );
      case 'playlists':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const PlaylistScreen()),
        );
      case 'tags':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const TagManagementScreen(),
          ),
        );
      case 'least_played_exceptions':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const LeastPlayedExceptionsScreen(),
          ),
        );
      case 'blocked_least_played':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const BlockedLeastPlayedSongsScreen(),
          ),
        );
      case 'lowest_least_played':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const LowestLeastPlayedSongsScreen(),
          ),
        );
      case 'artists':
        controller.selectTab(LibraryTab.artists);
      case 'folders':
        controller.selectTab(LibraryTab.folders);
      case 'statistics':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const StatisticsScreen()),
        );
      case 'settings':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
        );
    }
  }

  Future<void> _showMoodCheckIn(
    BuildContext context,
    MusicController controller,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    if (controller.tags.isEmpty) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const TagManagementScreen(),
        ),
      );
      return;
    }
    final selectedMoods = <String>{};
    final answer = await showModalBottomSheet<Set<String>>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.moodCheckInTitle,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(l10n.moodCheckInHint),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: controller.tags.map((tag) {
                    final mood = tag.name;
                    return FilterChip(
                      label: Text(mood),
                      selected: selectedMoods.contains(mood),
                      onSelected: (selected) => setSheetState(() {
                        if (selected) {
                          selectedMoods.add(mood);
                        } else {
                          selectedMoods.remove(mood);
                        }
                      }),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(sheetContext, <String>{}),
                      child: Text(l10n.showAllMoods),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: selectedMoods.isEmpty
                          ? null
                          : () => Navigator.pop(
                                sheetContext,
                                Set<String>.of(selectedMoods),
                              ),
                      child: Text(l10n.showSongs),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!context.mounted || answer == null) return;
    controller.selectTab(LibraryTab.moods, moodFilter: answer);
  }
}

class _SongList extends StatelessWidget {
  const _SongList({
    required this.songs,
    required this.tab,
    required this.controller,
    required this.scrollController,
    required this.isSelecting,
    required this.selectedSongIds,
    required this.onToggleSelection,
    required this.onBeginSelection,
  });

  final List<Song> songs;
  final LibraryTab tab;
  final MusicController controller;
  final ScrollController scrollController;
  final bool isSelecting;
  final Set<int> selectedSongIds;
  final ValueChanged<int> onToggleSelection;
  final ValueChanged<int> onBeginSelection;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (tab == LibraryTab.artists || tab == LibraryTab.folders) {
      return _GroupedSongList(
        songs: songs,
        tab: tab,
        controller: controller,
        isSelecting: isSelecting,
        selectedSongIds: selectedSongIds,
        onToggleSelection: onToggleSelection,
        onBeginSelection: onBeginSelection,
        groupBy: tab == LibraryTab.artists
            ? (song) => song.artist
            : (song) => _folderName(song.path),
      );
    }
    return Selector<MusicController, int?>(
      selector: (_, c) => c.currentSong?.id,
      builder: (context, currentSongId, _) => Stack(
        children: [
          ListView.builder(
            controller: scrollController,
            padding: EdgeInsets.only(
              bottom: currentSongId != null ? 88 : 8,
            ),
            itemExtent: songRowExtent,
            itemCount: songs.length,
            itemBuilder: (context, index) {
              final song = songs[index];
              final isCurrent = currentSongId == song.id;
              return ListTile(
                key: ValueKey(song.id),
                leading: SizedBox(
                  width: 48,
                  child: isSelecting
                      ? Center(
                          child: Checkbox(
                            value: selectedSongIds.contains(song.id),
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            onChanged: (_) => onToggleSelection(song.id),
                          ),
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 10,
                              child: isCurrent
                                  ? const DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: Color(0xFF43E0D3),
                                        shape: BoxShape.circle,
                                      ),
                                      child: SizedBox(width: 5, height: 5),
                                    )
                                  : null,
                            ),
                            Text(
                              (index + 1).toString().padLeft(2, '0'),
                              style: TextStyle(
                                color: isCurrent
                                    ? const Color(0xFF43E0D3)
                                    : const Color(
                                        0xFF43E0D3,
                                      ).withValues(alpha: 0.65),
                                fontWeight: isCurrent
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          ],
                        ),
                ),
                title: Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: isCurrent
                      ? const TextStyle(
                          color: Color(0xFF43E0D3),
                          fontWeight: FontWeight.w700,
                        )
                      : null,
                ),
                subtitle: Text(
                  tab == LibraryTab.folders
                      ? '${_folderName(song.path)} · ${l10n.songViews(song.playCount)}'
                      : tab == LibraryTab.moods
                          ? '${song.moodTags.join(' · ')} · ${song.artist} · ${l10n.songViews(song.playCount)}'
                          : '${song.artist} · ${_duration(song.duration.inSeconds)} · ${l10n.songViews(song.playCount)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: isSelecting
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PopupMenuButton<String>(
                            tooltip: l10n.songOptions,
                            onSelected: (value) {
                              switch (value) {
                                case 'play_next':
                                  controller.playNext(song);
                                case 'playlist':
                                  showAddToPlaylistSheet(context, song);
                                case 'ringtone':
                                  _setSystemSound(
                                    context,
                                    controller,
                                    song,
                                    alarm: false,
                                  );
                                case 'alarm':
                                  _setSystemSound(
                                    context,
                                    controller,
                                    song,
                                    alarm: true,
                                  );
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'play_next',
                                child: Text(
                                    AppLocalizations.of(context)!.playNext),
                              ),
                              PopupMenuItem(
                                value: 'playlist',
                                child: Text(AppLocalizations.of(context)!
                                    .addToPlaylist),
                              ),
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
                          IconButton(
                            tooltip: l10n.editMood,
                            icon: const Icon(Icons.label_outline),
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                _editMoods(context, song, controller),
                          ),
                        ],
                      ),
                onLongPress: () => onBeginSelection(song.id),
                onTap: () async {
                  if (isSelecting) {
                    onToggleSelection(song.id);
                    return;
                  }
                  unawaited(controller.play(song));
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const NowPlayingScreen(),
                    ),
                  );
                },
              );
            },
          ),
          if (songs.length > 15)
            Positioned(
              right: 2,
              top: 0,
              bottom: 0,
              child: _AlphabetRail(
                onLetter: (letter) {
                  final index = songs.indexWhere(
                    (song) => song.title.toUpperCase().startsWith(letter),
                  );
                  if (index >= 0 && scrollController.hasClients) {
                    scrollController.jumpTo(
                      min(
                        index * songRowExtent,
                        scrollController.position.maxScrollExtent,
                      ),
                    );
                  }
                },
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _setSystemSound(
    BuildContext context,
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
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
                Text(alarm ? l10n.soundSetAsAlarm : l10n.soundSetAsRingtone),
          ),
        );
      }
    } on PlatformException catch (error) {
      if (!context.mounted) return;
      final message = switch (error.code) {
        'write_settings_denied' => l10n.writeSettingsPermissionRequired,
        'storage_permission_denied' => l10n.storagePermissionRequiredForSound,
        'source_not_found' => l10n.songFileUnavailable,
        _ => l10n.systemSoundFailure(error.message ?? error.code),
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } on Object catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.systemSoundFailure(error.toString()))),
        );
      }
    }
  }

  static String _folderName(String path) {
    final parts = path.split(RegExp(r'[/\\]'));
    return parts.length > 1 ? parts[parts.length - 2] : path;
  }
}

class _AlphabetRail extends StatelessWidget {
  const _AlphabetRail({required this.onLetter});

  final ValueChanged<String> onLetter;
  static const _letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ#';

  @override
  Widget build(BuildContext context) => Container(
        width: 20,
        alignment: Alignment.center,
        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.75),
        child: LayoutBuilder(
          builder: (context, constraints) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragDown: (details) =>
                _select(details.localPosition.dy, constraints.maxHeight),
            onVerticalDragUpdate: (details) =>
                _select(details.localPosition.dy, constraints.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: _letters.split('').map((letter) {
                return Expanded(
                  child: Center(
                    child: Text(
                      letter,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontSize: 8,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      );

  void _select(double y, double height) {
    final index = (y / height * _letters.length)
        .floor()
        .clamp(0, _letters.length - 1)
        .toInt();
    onLetter(_letters[index]);
  }
}

class _GroupedSongList extends StatefulWidget {
  const _GroupedSongList({
    required this.songs,
    required this.tab,
    required this.controller,
    required this.isSelecting,
    required this.selectedSongIds,
    required this.onToggleSelection,
    required this.onBeginSelection,
    required this.groupBy,
  });

  final List<Song> songs;
  final LibraryTab tab;
  final MusicController controller;
  final bool isSelecting;
  final Set<int> selectedSongIds;
  final ValueChanged<int> onToggleSelection;
  final ValueChanged<int> onBeginSelection;
  final String Function(Song song) groupBy;

  @override
  State<_GroupedSongList> createState() => _GroupedSongListState();
}

class _ScrollPauseHost extends StatefulWidget {
  const _ScrollPauseHost({
    required this.onDisposed,
    required this.child,
  });

  final VoidCallback onDisposed;
  final Widget child;

  @override
  State<_ScrollPauseHost> createState() => _ScrollPauseHostState();
}

class _ScrollPauseHostState extends State<_ScrollPauseHost> {
  @override
  void dispose() {
    widget.onDisposed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _GroupedSongListState extends State<_GroupedSongList> {
  List<Song>? _cachedSongs;
  LibraryTab? _cachedTab;
  List<MapEntry<String, List<Song>>> _cachedEntries = const [];
  final Set<String> _expandedKeys = {};
  final Set<String> _builtKeys = {};

  List<MapEntry<String, List<Song>>> _entries() {
    if (identical(_cachedSongs, widget.songs) && _cachedTab == widget.tab) {
      return _cachedEntries;
    }
    final groups = <String, List<Song>>{};
    for (final song in widget.songs) {
      groups.putIfAbsent(widget.groupBy(song), () => []).add(song);
    }
    _cachedSongs = widget.songs;
    _cachedTab = widget.tab;
    _cachedEntries = groups.entries.toList(growable: false);
    return _cachedEntries;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final entries = _entries();
    return Selector<MusicController, bool>(
      selector: (_, c) => c.currentSong != null,
      builder: (context, hasCurrentSong, _) => ListView.builder(
        padding: EdgeInsets.only(bottom: hasCurrentSong ? 88 : 8),
        itemCount: entries.length,
        itemBuilder: (context, index) {
          final entry = entries[index];
          final storageKey = '${widget.tab.name}:${entry.key}';
          final expanded = _expandedKeys.contains(storageKey);
          final buildChildren = expanded || _builtKeys.contains(storageKey);
          return ExpansionTile(
            key: ValueKey(storageKey),
            initiallyExpanded: expanded,
            onExpansionChanged: (isExpanded) {
              setState(() {
                if (isExpanded) {
                  _expandedKeys.add(storageKey);
                  _builtKeys.add(storageKey);
                } else {
                  _expandedKeys.remove(storageKey);
                }
              });
            },
            title: Text(entry.key.isEmpty ? l10n.unknown : entry.key),
            subtitle: Text(l10n.songCount(entry.value.length)),
            children: buildChildren
                ? [
                    for (final song in entry.value)
                      ListTile(
                        leading: widget.isSelecting
                            ? Checkbox(
                                value: widget.selectedSongIds.contains(song.id),
                                onChanged: (_) =>
                                    widget.onToggleSelection(song.id),
                              )
                            : const Icon(Icons.music_note),
                        title: Text(song.title,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          '${song.artist} · ${l10n.songViews(song.playCount)}',
                        ),
                        onLongPress: () => widget.onBeginSelection(song.id),
                        onTap: () async {
                          if (widget.isSelecting) {
                            widget.onToggleSelection(song.id);
                          } else {
                            unawaited(widget.controller.play(song));
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const NowPlayingScreen(),
                              ),
                            );
                          }
                        },
                      ),
                  ]
                : const <Widget>[],
          );
        },
      ),
    );
  }
}

Future<void> _editMoods(
  BuildContext context,
  Song song,
  MusicController controller,
) async {
  await showSongTagsSheet(context, controller, song);
}

class _MiniPlayer extends StatelessWidget {
  const _MiniPlayer({required this.song, required this.onOpen});

  final Song song;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: RepaintBoundary(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                isDark
                    ? const Color(0xFF0D2646).withValues(alpha: 0.92)
                    : const Color(0xFFF4FBFC).withValues(alpha: 0.92),
                isDark
                    ? const Color(0xFF07162C).withValues(alpha: 0.92)
                    : const Color(0xFFEAF6F7).withValues(alpha: 0.92),
              ],
            ),
            border: Border.all(
              color: const Color(0xFF43E0D3).withValues(alpha: 0.48),
            ),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Material(
            color: Colors.transparent,
            child: ListTile(
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFF43E0D3).withValues(alpha: 0.60),
                  ),
                ),
                child: const Icon(
                  Icons.graphic_eq_rounded,
                  color: Color(0xFF43E0D3),
                ),
              ),
              title: Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(song.artist, maxLines: 1),
              trailing: StreamBuilder<bool>(
                stream: context.read<MusicController>().player.playingStream,
                builder: (context, snapshot) {
                  final player = context.read<MusicController>().player;
                  final playing = snapshot.data ?? player.isPlaying;
                  return Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(
                          0xFF43E0D3,
                        ).withValues(alpha: 0.60),
                      ),
                    ),
                    child: IconButton(
                      icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                      onPressed: context.read<MusicController>().togglePlayback,
                    ),
                  );
                },
              ),
              onTap: onOpen,
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({
    required this.loading,
    required this.tab,
    required this.onScan,
    required this.hasTags,
    required this.onManageTags,
  });

  final bool loading;
  final LibraryTab tab;
  final VoidCallback onScan;
  final bool hasTags;
  final VoidCallback onManageTags;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final message = switch (tab) {
      LibraryTab.all => l10n.emptyAllSongs,
      LibraryTab.mostPlayed => l10n.emptyMostPlayed,
      LibraryTab.moods => l10n.emptyMoods,
      LibraryTab.folders => l10n.emptyFolders,
      LibraryTab.artists => l10n.emptyArtists,
    };
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.library_music_outlined, size: 64),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              loading
                  ? l10n.loadingLibrary
                  : tab == LibraryTab.moods && !hasTags
                      ? l10n.noTagsPrompt
                      : message,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 12),
          if (tab == LibraryTab.moods && !hasTags)
            FilledButton.icon(
              onPressed: onManageTags,
              icon: const Icon(Icons.label_outline),
              label: Text(l10n.manageTags),
            )
          else
            FilledButton.icon(
              onPressed: loading ? null : onScan,
              icon: const Icon(Icons.search),
              label: Text(l10n.rescanDevice),
            ),
        ],
      ),
    );
  }
}

String _duration(int seconds) =>
    '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
