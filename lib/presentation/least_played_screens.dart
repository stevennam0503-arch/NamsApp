import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/least_played_rules.dart';
import '../domain/song.dart';
import '../domain/tag_item.dart';
import '../l10n/app_localizations.dart';
import 'music_controller.dart';

class LeastPlayedExceptionsScreen extends StatefulWidget {
  const LeastPlayedExceptionsScreen({super.key});

  @override
  State<LeastPlayedExceptionsScreen> createState() =>
      _LeastPlayedExceptionsScreenState();
}

class _LeastPlayedExceptionsScreenState
    extends State<LeastPlayedExceptionsScreen> {
  final Set<int> _selectedSongIds = {};
  bool _isSelecting = false;

  @override
  Widget build(BuildContext context) => Consumer<MusicController>(
        builder: (context, controller, _) {
          final l10n = AppLocalizations.of(context)!;
          final songs = controller.leastPlayedRules.exceptionSongs.toList()
            ..sort((a, b) => b.playCount.compareTo(a.playCount));
          final allSelected = songs.isNotEmpty &&
              songs.every((song) => _selectedSongIds.contains(song.id));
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
                    : l10n.leastPlayedExceptionsTitle),
                actions: _isSelecting
                    ? [
                        IconButton(
                          tooltip:
                              allSelected ? l10n.deselectAll : l10n.selectAll,
                          onPressed: songs.isEmpty
                              ? null
                              : () => _toggleSelectAll(songs, allSelected),
                          icon: Icon(
                            allSelected ? Icons.deselect : Icons.select_all,
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.disableSelectedExceptions,
                          onPressed: _selectedSongIds.isEmpty
                              ? null
                              : () => _disableSelected(
                                    controller,
                                    Set.of(_selectedSongIds),
                                  ),
                          icon: const Icon(Icons.do_not_disturb_on_outlined),
                        ),
                      ]
                    : [
                        IconButton(
                          tooltip: l10n.selectSongs,
                          onPressed: songs.isEmpty ? null : _beginSelection,
                          icon: const Icon(Icons.checklist),
                        ),
                      ],
              ),
              body: songs.isEmpty
                  ? Center(child: Text(l10n.noLeastPlayedExceptions))
                  : ListView.builder(
                      itemCount: songs.length,
                      itemBuilder: (context, index) {
                        final song = songs[index];
                        return ListTile(
                          key: ValueKey(song.id),
                          leading: _isSelecting
                              ? Checkbox(
                                  value: _selectedSongIds.contains(song.id),
                                  onChanged: (_) => _toggleSelection(song.id),
                                )
                              : null,
                          title: Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${song.artist} · ${l10n.songViews(song.playCount)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: _isSelecting
                              ? null
                              : Switch(
                                  value: song.isLeastPlayedException,
                                  onChanged: (enabled) async {
                                    try {
                                      await controller
                                          .toggleLeastPlayedException(song);
                                    } on Object catch (error) {
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            l10n.leastPlayedExceptionUpdateFailure(
                                              error.toString(),
                                            ),
                                          ),
                                        ),
                                      );
                                    }
                                  },
                                ),
                          onLongPress: () => _beginSelection(song.id),
                          onTap: _isSelecting
                              ? () => _toggleSelection(song.id)
                              : null,
                        );
                      },
                    ),
            ),
          );
        },
      );

  void _toggleSelectAll(List<Song> songs, bool allSelected) {
    setState(() {
      if (allSelected) {
        _selectedSongIds.removeAll(songs.map((song) => song.id));
      } else {
        _selectedSongIds.addAll(songs.map((song) => song.id));
      }
    });
  }

  void _beginSelection([int? songId]) {
    setState(() {
      _isSelecting = true;
      if (songId != null) _selectedSongIds.add(songId);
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

  Future<void> _disableSelected(
    MusicController controller,
    Set<int> songIds,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final disabledIds =
          await controller.disableLeastPlayedExceptions(songIds);
      if (!mounted) return;
      setState(() {
        _isSelecting = false;
        _selectedSongIds.clear();
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              disabledIds.isEmpty
                  ? l10n.noPlayCountChanges
                  : l10n.exceptionsDisabled(disabledIds.length),
            ),
            action: disabledIds.isEmpty
                ? null
                : SnackBarAction(
                    label: l10n.undo,
                    onPressed: () => unawaited(
                      _restoreExceptions(controller, disabledIds),
                    ),
                  ),
          ),
        );
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.leastPlayedExceptionUpdateFailure(
            error.toString(),
          )),
        ),
      );
    }
  }

  Future<void> _restoreExceptions(
    MusicController controller,
    Set<int> songIds,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      await controller.restoreLeastPlayedExceptions(songIds);
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.leastPlayedExceptionUpdateFailure(
            error.toString(),
          )),
        ),
      );
    }
  }
}

class BlockedLeastPlayedSongsScreen extends StatelessWidget {
  const BlockedLeastPlayedSongsScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const _BulkLeastPlayedSongsScreen(rescue: false);
}

class LowestLeastPlayedSongsScreen extends StatelessWidget {
  const LowestLeastPlayedSongsScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const _BulkLeastPlayedSongsScreen(rescue: true);
}

Future<void> showLeastPlayedImbalanceDialog(
  BuildContext context,
  MusicController controller,
  LeastPlayedImbalanceEvent event,
) async {
  final l10n = AppLocalizations.of(context)!;
  final scopeLabel = event.moods.isEmpty ? null : event.moods.join(', ');
  final rescueConfirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.leastPlayedImbalanceTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (scopeLabel != null) ...[
            Chip(
              avatar: const Icon(Icons.label_outline, size: 16),
              label: Text(scopeLabel),
            ),
            const SizedBox(height: 8),
          ],
          Text(
            l10n.leastPlayedImbalanceMessage(
              event.song.title,
              event.blockedCount,
              event.threshold,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.leastPlayedImbalanceLaterAction),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.leastPlayedImbalanceRescueAction),
        ),
      ],
    ),
  );
  if (rescueConfirmed != true || !context.mounted) return;
  try {
    final previousCounts = await controller.rescueImbalanceAndContinue(event);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            previousCounts.isEmpty
                ? l10n.noPlayCountChanges
                : l10n.rescuedLeastPlayedSongs(previousCounts.length),
          ),
          action: previousCounts.isEmpty
              ? null
              : SnackBarAction(
                  label: l10n.undo,
                  onPressed: () => unawaited(
                    controller.restorePlayCounts(previousCounts),
                  ),
                ),
        ),
      );
  } on Object catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.playCountUpdateFailure(error.toString())),
      ),
    );
  }
}

class _BulkLeastPlayedSongsScreen extends StatefulWidget {
  const _BulkLeastPlayedSongsScreen({required this.rescue});

  final bool rescue;

  @override
  State<_BulkLeastPlayedSongsScreen> createState() =>
      _BulkLeastPlayedSongsScreenState();
}

typedef _ScopedSongSelection = ({int songId, Set<String> moods});

class _BulkLeastPlayedSongsScreenState
    extends State<_BulkLeastPlayedSongsScreen> {
  final Map<String, _ScopedSongSelection> _selectedEntries = {};
  bool _isSelecting = false;
  bool? _cachedRescue;
  int? _cachedMaxGap;
  List<Song>? _cachedSongs;
  List<TagItem>? _cachedTags;
  List<Song> _cachedGlobalSongs = const [];
  List<({TagItem tag, LeastPlayedRules rules, List<Song> songs})>
      _cachedTagSections = const [];
  Map<String, _ScopedSongSelection> _cachedSelectableEntries = const {};
  int _cachedUniqueSongCount = 0;

  static String _selectionKey(int songId, Set<String> moods) {
    final sortedMoods = moods.map((mood) => mood.toLowerCase()).toList()
      ..sort();
    return '${sortedMoods.join(',')}:$songId';
  }

  List<Song> _sectionSongs(LeastPlayedRules rules) {
    final list =
        (widget.rescue ? rules.lowestSongs : rules.blockedSongs).toList();
    list.sort(
      (a, b) => rules.effectiveCountOf(b).compareTo(rules.effectiveCountOf(a)),
    );
    return list;
  }

  @override
  Widget build(BuildContext context) => Consumer<MusicController>(
        builder: (context, controller, _) {
          final l10n = AppLocalizations.of(context)!;
          final rules = controller.leastPlayedRules;
          final maxGap = controller.settings.leastPlayedMaxGap;
          final librarySongs = controller.songs;
          final tags = controller.tags;
          if (_cachedRescue != widget.rescue ||
              _cachedMaxGap != maxGap ||
              !identical(_cachedSongs, librarySongs) ||
              !identical(_cachedTags, tags)) {
            final globalSongs = _sectionSongs(rules);
            final tagSections =
                <({TagItem tag, LeastPlayedRules rules, List<Song> songs})>[];
            final selectableEntries = <String, _ScopedSongSelection>{};
            final uniqueSongIds = <int>{};
            for (final song in globalSongs) {
              final key = _selectionKey(song.id, const {});
              selectableEntries[key] = (songId: song.id, moods: const {});
              uniqueSongIds.add(song.id);
            }
            for (final tag in tags) {
              final tagRules = LeastPlayedRules(
                librarySongs,
                moods: {tag.name},
                maxGap: maxGap,
              );
              if (tagRules.songs.isEmpty) continue;
              final tagMatches = _sectionSongs(tagRules);
              if (!widget.rescue && tagMatches.isEmpty) continue;
              tagSections.add((tag: tag, rules: tagRules, songs: tagMatches));
              for (final song in tagMatches) {
                final moods = {tag.name};
                final key = _selectionKey(song.id, moods);
                selectableEntries[key] = (songId: song.id, moods: moods);
                uniqueSongIds.add(song.id);
              }
            }
            _cachedRescue = widget.rescue;
            _cachedMaxGap = maxGap;
            _cachedSongs = librarySongs;
            _cachedTags = tags;
            _cachedGlobalSongs = globalSongs;
            _cachedTagSections = tagSections;
            _cachedSelectableEntries = selectableEntries;
            _cachedUniqueSongCount = uniqueSongIds.length;
          }
          final globalSongs = _cachedGlobalSongs;
          final tagSections = _cachedTagSections;
          final selectableEntries = _cachedSelectableEntries;
          final uniqueSongCount = _cachedUniqueSongCount;
          final title = widget.rescue
              ? l10n.lowestLeastPlayedTitle
              : l10n.blockedLeastPlayedTitle;
          final actionLabel = widget.rescue
              ? l10n.rescueSelectedLeastPlayedSongs
              : l10n.releaseSelectedLeastPlayedSongs;
          final allSelected = selectableEntries.isNotEmpty &&
              selectableEntries.keys.every(_selectedEntries.containsKey);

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
                title: _isSelecting
                    ? Text(l10n.selectedCount(_selectedEntries.length))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            l10n.songCount(uniqueSongCount),
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                          ),
                        ],
                      ),
                actions: _isSelecting
                    ? [
                        IconButton(
                          tooltip:
                              allSelected ? l10n.deselectAll : l10n.selectAll,
                          onPressed: selectableEntries.isEmpty
                              ? null
                              : () => _toggleSelectAll(
                                    selectableEntries,
                                    allSelected,
                                  ),
                          icon: Icon(
                              allSelected ? Icons.deselect : Icons.select_all),
                        ),
                        IconButton(
                          tooltip: actionLabel,
                          onPressed: _selectedEntries.isEmpty
                              ? null
                              : () => _applySelectedEntries(
                                    controller,
                                    _selectedEntries.values
                                        .toList(growable: false),
                                  ),
                          icon: Icon(widget.rescue
                              ? Icons.volunteer_activism
                              : Icons.lock_open),
                        ),
                      ]
                    : [
                        IconButton(
                          tooltip: l10n.selectSongs,
                          onPressed: selectableEntries.isEmpty
                              ? null
                              : () => _beginSelection(),
                          icon: const Icon(Icons.checklist),
                        ),
                      ],
              ),
              body: _buildSectionedList(
                controller,
                l10n,
                rules,
                globalSongs,
                tagSections,
              ),
            ),
          );
        },
      );

  Widget _buildSectionedList(
    MusicController controller,
    AppLocalizations l10n,
    LeastPlayedRules globalRules,
    List<Song> globalSongs,
    List<({TagItem tag, LeastPlayedRules rules, List<Song> songs})> tagSections,
  ) {
    return ListView(
      children: [
        _buildSectionHeader(
          '${l10n.allSongs} (${globalSongs.length})',
          globalRules,
        ),
        if (globalSongs.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Text(
                widget.rescue
                    ? l10n.noLowestLeastPlayedSongs
                    : l10n.noBlockedLeastPlayedSongs,
              ),
            ),
          )
        else
          for (final song in globalSongs)
            _buildSongTile(
              controller,
              l10n,
              song,
              globalRules,
              const {},
            ),
        for (final section in tagSections)
          Card(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSectionHeader(
                  '${section.tag.name} (${section.songs.length})',
                  section.rules,
                ),
                for (final song in section.songs)
                  _buildSongTile(
                    controller,
                    l10n,
                    song,
                    section.rules,
                    {section.tag.name},
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildSectionHeader(String title, LeastPlayedRules rules) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              AppLocalizations.of(context)!.leastPlayedViewBounds(
                rules.minViews,
                rules.maxViews,
                rules.threshold,
              ),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ],
        ),
      );

  Widget _buildSongTile(
    MusicController controller,
    AppLocalizations l10n,
    Song song,
    LeastPlayedRules rules,
    Set<String> moods,
  ) {
    final key = _selectionKey(song.id, moods);
    final effectiveCount = rules.effectiveCountOf(song);
    final viewText = moods.isEmpty || effectiveCount == song.playCount
        ? l10n.songViews(effectiveCount)
        : l10n.tagEffectiveViews(effectiveCount, song.playCount);
    return ListTile(
      key: ValueKey(key),
      leading: _isSelecting
          ? Checkbox(
              value: _selectedEntries.containsKey(key),
              onChanged: (_) => _toggleSelection(song.id, moods: moods),
            )
          : null,
      title: Text(
        song.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${song.artist} · $viewText',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: _isSelecting
          ? null
          : TextButton(
              onPressed: () => _apply(
                controller,
                {song.id},
                moodsBySong: {song.id: moods},
              ),
              child: Text(
                widget.rescue
                    ? l10n.rescueLeastPlayedSong
                    : l10n.releaseLeastPlayedSong,
              ),
            ),
      onLongPress: () => _beginSelection(songId: song.id, moods: moods),
      onTap:
          _isSelecting ? () => _toggleSelection(song.id, moods: moods) : null,
    );
  }

  void _toggleSelectAll(
    Map<String, _ScopedSongSelection> selectableEntries,
    bool allSelected,
  ) {
    setState(() {
      if (allSelected) {
        _selectedEntries.clear();
      } else {
        _selectedEntries
          ..clear()
          ..addAll(selectableEntries);
      }
    });
  }

  void _beginSelection({
    int? songId,
    Set<String> moods = const {},
  }) {
    setState(() {
      _isSelecting = true;
      if (songId != null) {
        final key = _selectionKey(songId, moods);
        _selectedEntries[key] = (songId: songId, moods: Set.of(moods));
      }
    });
  }

  void _toggleSelection(int songId, {Set<String> moods = const {}}) {
    setState(() {
      final key = _selectionKey(songId, moods);
      if (_selectedEntries.containsKey(key)) {
        _selectedEntries.remove(key);
      } else {
        _selectedEntries[key] = (songId: songId, moods: Set.of(moods));
      }
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelecting = false;
      _selectedEntries.clear();
    });
  }

  Future<void> _applySelectedEntries(
    MusicController controller,
    List<_ScopedSongSelection> entries,
  ) async {
    final globalIds = <int>{};
    final tagMoodsBySong = <int, Set<String>>{};
    for (final entry in entries) {
      if (entry.moods.isEmpty) {
        globalIds.add(entry.songId);
      } else {
        tagMoodsBySong.update(
          entry.songId,
          (existing) => {...existing, ...entry.moods},
          ifAbsent: () => Set.of(entry.moods),
        );
      }
    }
    final overlappingGlobalIds =
        globalIds.intersection(tagMoodsBySong.keys.toSet());
    final disjointGlobalIds = globalIds.difference(overlappingGlobalIds);
    final mergedMoodsBySong = <int, Set<String>>{
      ...tagMoodsBySong,
      for (final id in disjointGlobalIds) id: const {},
    };
    final undoBatches = <Map<int, int>>[];
    final l10n = AppLocalizations.of(context)!;
    try {
      if (mergedMoodsBySong.isNotEmpty) {
        final primaryBatch = widget.rescue
            ? await controller.rescueLowestSongs(
                mergedMoodsBySong.keys.toSet(),
                moodsBySong: mergedMoodsBySong,
              )
            : await controller.releaseBlockedSongs(
                mergedMoodsBySong.keys.toSet(),
                moodsBySong: mergedMoodsBySong,
              );
        if (primaryBatch.isNotEmpty) undoBatches.add(primaryBatch);
      }
      if (overlappingGlobalIds.isNotEmpty) {
        final overlapBatch = widget.rescue
            ? await controller.rescueLowestSongs(overlappingGlobalIds)
            : await controller.releaseBlockedSongs(overlappingGlobalIds);
        if (overlapBatch.isNotEmpty) undoBatches.add(overlapBatch);
      }
      if (!mounted) return;
      setState(() {
        _isSelecting = false;
        _selectedEntries.clear();
      });
      final affectedCount = undoBatches.fold<int>(
        0,
        (sum, batch) => sum + batch.length,
      );
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              affectedCount == 0
                  ? l10n.noPlayCountChanges
                  : widget.rescue
                      ? l10n.rescuedLeastPlayedSongs(affectedCount)
                      : l10n.releasedLeastPlayedSongs(affectedCount),
            ),
            action: undoBatches.isEmpty
                ? null
                : SnackBarAction(
                    label: l10n.undo,
                    onPressed: () => unawaited(
                      _undoAll(controller, undoBatches),
                    ),
                  ),
          ),
        );
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.playCountUpdateFailure(error.toString())),
        ),
      );
    }
  }

  Future<void> _apply(
    MusicController controller,
    Set<int> songIds, {
    Map<int, Set<String>>? moodsBySong,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final previousCounts = widget.rescue
          ? await controller.rescueLowestSongs(
              songIds,
              moodsBySong: moodsBySong,
            )
          : await controller.releaseBlockedSongs(
              songIds,
              moodsBySong: moodsBySong,
            );
      if (!mounted) return;
      setState(() {
        _isSelecting = false;
        _selectedEntries.clear();
      });
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              previousCounts.isEmpty
                  ? l10n.noPlayCountChanges
                  : widget.rescue
                      ? l10n.rescuedLeastPlayedSongs(previousCounts.length)
                      : l10n.releasedLeastPlayedSongs(previousCounts.length),
            ),
            action: previousCounts.isEmpty
                ? null
                : SnackBarAction(
                    label: l10n.undo,
                    onPressed: () => unawaited(
                      _undoAll(controller, [previousCounts]),
                    ),
                  ),
          ),
        );
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.playCountUpdateFailure(error.toString())),
        ),
      );
    }
  }

  Future<void> _undoAll(
    MusicController controller,
    List<Map<int, int>> batches,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      for (final batch in batches.reversed) {
        await controller.restorePlayCounts(batch);
      }
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.playCountUpdateFailure(error.toString())),
        ),
      );
    }
  }
}
