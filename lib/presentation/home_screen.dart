import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/app_constants.dart';
import '../domain/shuffle_mode.dart';
import '../domain/song.dart';
import '../domain/tag_item.dart';
import '../l10n/app_localizations.dart';
import 'music_controller.dart';
import 'now_playing_screen.dart';
import 'ocean_waves.dart';
import 'playlist_screen.dart';
import 'queue_screen.dart';
import 'settings_screen.dart';
import 'statistics_screen.dart';
import 'bulk_tags_sheet.dart';
import 'song_tags_sheet.dart';
import 'tag_error_message.dart';
import 'tag_management_screen.dart';

typedef _HomeSelection = ({
  List<Song> songs,
  List<Song> visibleSongs,
  List<TagItem> tags,
  LibraryTab tab,
  bool loading,
  String? error,
  String? audioError,
  bool isEightDEnabled,
  bool isLiveSpaceEnabled,
  bool animatedBackgroundEnabled,
  Set<String> moodFilter,
  Song? currentSong,
});

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  final Set<int> _selectedSongIds = {};
  bool _isSelecting = false;
  bool _onlyUntagged = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(context.read<MusicController>().initializeApp());
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Selector<MusicController, _HomeSelection>(
        selector: (_, controller) => (
          songs: controller.songs,
          visibleSongs: controller.visibleSongs,
          tags: controller.tags,
          tab: controller.tab,
          loading: controller.loading,
          error: controller.error,
          audioError: controller.audioError,
          isEightDEnabled: controller.isEightDEnabled,
          isLiveSpaceEnabled: controller.isLiveSpaceEnabled,
          animatedBackgroundEnabled:
              controller.settings.animatedBackgroundEnabled,
          moodFilter: controller.moodFilter,
          currentSong: controller.currentSong,
        ),
        builder: (context, selection, _) {
          final controller = context.read<MusicController>();
          final l10n = AppLocalizations.of(context)!;
          final songs = _onlyUntagged && selection.tab != LibraryTab.moods
              ? selection.visibleSongs
                  .where((song) => song.moodTags.isEmpty)
                  .toList()
              : selection.visibleSongs;
          return PopScope(
            canPop: !_isSelecting,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && _isSelecting) _exitSelectionMode();
            },
            child: Scaffold(
              appBar: AppBar(
                leading: _isSelecting
                    ? IconButton(
                        tooltip: l10n.cancel,
                        onPressed: _exitSelectionMode,
                        icon: const Icon(Icons.close),
                      )
                    : null,
                title: Text(_isSelecting
                    ? l10n.selectedCount(_selectedSongIds.length)
                    : switch (selection.tab) {
                        LibraryTab.all => l10n.allSongs,
                        LibraryTab.favorites => l10n.favorites,
                        LibraryTab.mostPlayed => l10n.mostPlayed,
                        LibraryTab.moods => l10n.moods,
                        LibraryTab.folders => l10n.folders,
                        LibraryTab.albums => l10n.browseAlbums,
                        LibraryTab.artists => l10n.browseArtists,
                      }),
                actions: _isSelecting
                    ? [
                        IconButton(
                          tooltip: _allSongsSelected(songs)
                              ? l10n.deselectAll
                              : l10n.selectAll,
                          onPressed: songs.isEmpty
                              ? null
                              : () => _toggleSelectAll(songs),
                          icon: Icon(_allSongsSelected(songs)
                              ? Icons.deselect
                              : Icons.select_all),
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
                              : () => _applyBulkTags(context, controller,
                                  remove: true),
                          icon: const Icon(Icons.label_off_outlined),
                        ),
                      ]
                    : [
                        IconButton(
                          tooltip: l10n.scanDevice,
                          onPressed: selection.loading ? null : controller.scan,
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                        IconButton(
                          tooltip: selection.isEightDEnabled
                              ? l10n.turnEightDOff
                              : l10n.turnEightDOn,
                          color: selection.isEightDEnabled
                              ? Theme.of(context).colorScheme.primary
                              : null,
                          onPressed: () => controller
                              .toggleEightD(!selection.isEightDEnabled),
                          icon: const Icon(Icons.threed_rotation),
                        ),
                        IconButton(
                          tooltip: selection.isLiveSpaceEnabled
                              ? l10n.turnLiveSpaceOff
                              : l10n.turnLiveSpaceOn,
                          color: selection.isLiveSpaceEnabled
                              ? const Color(0xFF43E0D3)
                              : null,
                          onPressed: () => controller
                              .toggleLiveSpace(!selection.isLiveSpaceEnabled),
                          icon: const Icon(Icons.stadium_rounded),
                        ),
                        IconButton(
                          tooltip: l10n.shuffleMode,
                          onPressed: () => _showShuffleSheet(context),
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
                                value: 'tags', child: Text(l10n.manageTags)),
                            const PopupMenuDivider(),
                            PopupMenuItem(
                                value: 'albums',
                                child: Text(l10n.browseAlbums)),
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
                                value: 'settings', child: Text(l10n.settings)),
                          ],
                        ),
                      ],
              ),
              body: SafeArea(
                child: Column(
                  children: [
                    if (selection.error != null)
                      MaterialBanner(
                        content: Text(selection.error!),
                        actions: [
                          TextButton(
                            onPressed: controller.scan,
                            child: Text(l10n.retry),
                          ),
                        ],
                      ),
                    if (selection.audioError != null)
                      MaterialBanner(
                        content: Text(selection.audioError!),
                        actions: [
                          TextButton(
                            onPressed: controller.initializeAudioService,
                            child: Text(l10n.retry),
                          ),
                        ],
                      ),
                    if (selection.loading) const LinearProgressIndicator(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: SizedBox(
                        height: 160,
                        child: OceanWaveBackdrop(
                          animated: selection.animatedBackgroundEnabled,
                          borderRadius: BorderRadius.circular(24),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  l10n.appTitle.toUpperCase(),
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelMedium
                                      ?.copyWith(
                                        color: const Color(0xFF8CEFE9),
                                        letterSpacing: 2,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  l10n.songCount(selection.songs.length),
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleLarge
                                      ?.copyWith(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (selection.tab != LibraryTab.moods)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: FilterChip(
                            label: Text(l10n.untaggedOnly),
                            selected: _onlyUntagged,
                            onSelected: (selected) =>
                                setState(() => _onlyUntagged = selected),
                          ),
                        ),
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
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ),
                    if (selection.tab == LibraryTab.moods &&
                        selection.moodFilter.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            l10n.todayMoods(selection.moodFilter.join(' · ')),
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ),
                      ),
                    Expanded(
                      child: songs.isEmpty
                          ? _EmptyLibrary(
                              loading: selection.loading,
                              tab: selection.tab,
                              onScan: controller.scan,
                              hasTags: selection.tags.isNotEmpty,
                              onManageTags: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const TagManagementScreen(),
                                ),
                              ),
                            )
                          : _SongList(
                              songs: songs,
                              controller: controller,
                              scrollController: _scrollController,
                              isSelecting: _isSelecting,
                              selectedSongIds: _selectedSongIds,
                              onToggleSelection: _toggleSelection,
                              onBeginSelection: _beginSelection,
                            ),
                    ),
                    if (selection.currentSong != null)
                      _MiniPlayer(
                        song: selection.currentSong!,
                        onOpen: () => _openNowPlaying(context),
                      ),
                  ],
                ),
              ),
              bottomNavigationBar: NavigationBar(
                selectedIndex:
                    selection.tab.index < 5 ? selection.tab.index : 0,
                onDestinationSelected: (index) {
                  final tab = const [
                    LibraryTab.all,
                    LibraryTab.favorites,
                    LibraryTab.mostPlayed,
                    LibraryTab.moods,
                    LibraryTab.folders,
                  ][index];
                  if (tab == LibraryTab.moods) {
                    _showMoodCheckIn(context, controller);
                  } else {
                    controller.selectTab(tab);
                  }
                },
                destinations: [
                  NavigationDestination(
                    icon: const Icon(Icons.library_music_outlined),
                    selectedIcon: const Icon(Icons.library_music),
                    label: l10n.allSongs,
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.favorite_border),
                    selectedIcon: const Icon(Icons.favorite),
                    label: l10n.favorites,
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
          );
        },
      );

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
      MaterialPageRoute<void>(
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
          MaterialPageRoute<void>(builder: (_) => const QueueScreen()),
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
      case 'albums':
        controller.selectTab(LibraryTab.albums);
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

  Future<void> _showShuffleSheet(BuildContext context) async {
    final controller = context.read<MusicController>();
    final l10n = AppLocalizations.of(context)!;
    final selectedMoods = Set<String>.of(controller.player.selectedMoods);
    final selectedMode = await showModalBottomSheet<ShuffleMode>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.playbackMode,
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              _shuffleOption(
                context,
                l10n.inOrder,
                l10n.inOrderDescription,
                ShuffleMode.off,
                selected: controller.shuffleMode == ShuffleMode.off,
              ),
              _shuffleOption(
                context,
                l10n.uniformShuffle,
                l10n.uniformShuffleDescription,
                ShuffleMode.uniform,
                selected: controller.shuffleMode == ShuffleMode.uniform,
              ),
              _shuffleOption(
                context,
                l10n.leastPlayedShuffle,
                l10n.leastPlayedDescription,
                ShuffleMode.leastPlayed,
                selected: controller.shuffleMode == ShuffleMode.leastPlayed,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.auto_awesome),
                title: Text(l10n.byMood),
                trailing: controller.shuffleMode == ShuffleMode.mood
                    ? const Icon(Icons.check)
                    : null,
                subtitle: Wrap(
                  spacing: 4,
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
                onTap: selectedMoods.isEmpty
                    ? null
                    : () => Navigator.pop(sheetContext, ShuffleMode.mood),
              ),
              if (selectedMoods.isNotEmpty)
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(
                      sheetContext,
                      ShuffleMode.mood,
                    ),
                    child: Text(l10n.playSelectedMood),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (!context.mounted || selectedMode == null) return;
    try {
      await controller.setShuffle(
        selectedMode,
        moods: selectedMode == ShuffleMode.mood ? selectedMoods : const {},
      );
    } on ArgumentError catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content:
                  Text(error.message?.toString() ?? l10n.invalidSelection)),
        );
      }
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

  Widget _shuffleOption(
          BuildContext context, String title, String subtitle, ShuffleMode mode,
          {required bool selected}) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: selected ? const Icon(Icons.check) : null,
        onTap: () => Navigator.pop(context, mode),
      );
}

class _SongList extends StatelessWidget {
  const _SongList({
    required this.songs,
    required this.controller,
    required this.scrollController,
    required this.isSelecting,
    required this.selectedSongIds,
    required this.onToggleSelection,
    required this.onBeginSelection,
  });

  final List<Song> songs;
  final MusicController controller;
  final ScrollController scrollController;
  final bool isSelecting;
  final Set<int> selectedSongIds;
  final ValueChanged<int> onToggleSelection;
  final ValueChanged<int> onBeginSelection;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (controller.tab == LibraryTab.albums ||
        controller.tab == LibraryTab.artists ||
        controller.tab == LibraryTab.folders) {
      return _GroupedSongList(
        songs: songs,
        controller: controller,
        isSelecting: isSelecting,
        selectedSongIds: selectedSongIds,
        onToggleSelection: onToggleSelection,
        onBeginSelection: onBeginSelection,
        groupBy: controller.tab == LibraryTab.albums
            ? (song) => song.album
            : controller.tab == LibraryTab.artists
                ? (song) => song.artist
                : (song) => _folderName(song.path),
      );
    }
    return Stack(
      children: [
        ListView.builder(
          controller: scrollController,
          itemExtent: songRowExtent,
          itemCount: songs.length,
          itemBuilder: (context, index) {
            final song = songs[index];
            return ListTile(
              key: ValueKey(song.id),
              leading: isSelecting
                  ? Checkbox(
                      value: selectedSongIds.contains(song.id),
                      onChanged: (_) => onToggleSelection(song.id),
                    )
                  : CircleAvatar(
                      child: Text(
                        controller.tab == LibraryTab.mostPlayed
                            ? '${index + 1}'
                            : song.title.isNotEmpty
                                ? song.title[0].toUpperCase()
                                : '♪',
                      ),
                    ),
              title: Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                controller.tab == LibraryTab.folders
                    ? '${_folderName(song.path)} · ${l10n.songViews(song.playCount)}'
                    : controller.tab == LibraryTab.moods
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
                              child:
                                  Text(AppLocalizations.of(context)!.playNext),
                            ),
                            PopupMenuItem(
                              value: 'playlist',
                              child: Text(
                                  AppLocalizations.of(context)!.addToPlaylist),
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
                        IconButton(
                          tooltip: song.isFavorite
                              ? l10n.removeFavorite
                              : l10n.addFavorite,
                          icon: Icon(
                            song.isFavorite
                                ? Icons.favorite
                                : Icons.favorite_border,
                            color: song.isFavorite ? Colors.pinkAccent : null,
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => controller.toggleFavorite(song),
                        ),
                      ],
                    ),
              onLongPress: () => onBeginSelection(song.id),
              onTap: () async {
                if (isSelecting) {
                  onToggleSelection(song.id);
                  return;
                }
                await controller.play(song);
                if (context.mounted) {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const NowPlayingScreen(),
                    ),
                  );
                }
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

class _GroupedSongList extends StatelessWidget {
  const _GroupedSongList({
    required this.songs,
    required this.controller,
    required this.isSelecting,
    required this.selectedSongIds,
    required this.onToggleSelection,
    required this.onBeginSelection,
    required this.groupBy,
  });

  final List<Song> songs;
  final MusicController controller;
  final bool isSelecting;
  final Set<int> selectedSongIds;
  final ValueChanged<int> onToggleSelection;
  final ValueChanged<int> onBeginSelection;
  final String Function(Song song) groupBy;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final groups = <String, List<Song>>{};
    for (final song in songs) {
      groups.putIfAbsent(groupBy(song), () => []).add(song);
    }
    final entries = groups.entries.toList(growable: false);
    return ListView.builder(
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        return ExpansionTile(
          key: PageStorageKey('${controller.tab.name}:${entry.key}'),
          title: Text(entry.key.isEmpty ? l10n.unknown : entry.key),
          subtitle: Text(l10n.songCount(entry.value.length)),
          children: [
            for (final song in entry.value)
              ListTile(
                leading: isSelecting
                    ? Checkbox(
                        value: selectedSongIds.contains(song.id),
                        onChanged: (_) => onToggleSelection(song.id),
                      )
                    : const Icon(Icons.music_note),
                title: Text(song.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${song.artist} · ${l10n.songViews(song.playCount)}',
                ),
                onLongPress: () => onBeginSelection(song.id),
                onTap: () async {
                  if (isSelecting) {
                    onToggleSelection(song.id);
                  } else {
                    await controller.play(song);
                    if (context.mounted) {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const NowPlayingScreen(),
                        ),
                      );
                    }
                  }
                },
              ),
          ],
        );
      },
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
  Widget build(BuildContext context) => Material(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: ListTile(
          leading: const Icon(Icons.album),
          title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(song.artist, maxLines: 1),
          trailing: StreamBuilder<bool>(
            stream: context.read<MusicController>().player.playingStream,
            builder: (context, snapshot) {
              final player = context.read<MusicController>().player;
              final playing = snapshot.data ?? player.isPlaying;
              return IconButton(
                icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                onPressed: context.read<MusicController>().togglePlayback,
              );
            },
          ),
          onTap: onOpen,
        ),
      );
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
      LibraryTab.favorites => l10n.emptyFavorites,
      LibraryTab.mostPlayed => l10n.emptyMostPlayed,
      LibraryTab.moods => l10n.emptyMoods,
      LibraryTab.folders => l10n.emptyFolders,
      LibraryTab.albums => l10n.emptyAlbums,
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
