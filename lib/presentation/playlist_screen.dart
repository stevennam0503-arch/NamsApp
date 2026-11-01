import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/song.dart';
import '../domain/user_playlist.dart';
import '../l10n/app_localizations.dart';
import 'music_controller.dart';

class PlaylistScreen extends StatelessWidget {
  const PlaylistScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<MusicController>();
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.playlists),
        actions: [
          IconButton(
            tooltip: l10n.createPlaylist,
            onPressed: () => _createPlaylist(context, controller),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: controller.playlists.isEmpty
          ? Center(child: Text(l10n.playlistEmptyPrompt))
          : ListView.builder(
              itemCount: controller.playlists.length,
              itemBuilder: (context, index) {
                final playlist = controller.playlists[index];
                return ListTile(
                  leading: const Icon(Icons.queue_music),
                  title: Text(playlist.name),
                  subtitle: Text(l10n.songCount(playlist.songs.length)),
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) async {
                      if (action == 'rename') {
                        await _renamePlaylist(context, controller, playlist);
                      } else {
                        await controller.deletePlaylist(playlist.id);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'rename', child: Text(l10n.rename)),
                      PopupMenuItem(value: 'delete', child: Text(l10n.delete)),
                    ],
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _PlaylistDetail(playlist: playlist),
                    ),
                  ),
                );
              },
            ),
    );
  }

  Future<void> _createPlaylist(
    BuildContext context,
    MusicController controller,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final name = await _askName(context, l10n.createPlaylist);
    if (name == null || name.trim().isEmpty) return;
    await controller.createPlaylist(name);
  }

  Future<void> _renamePlaylist(
    BuildContext context,
    MusicController controller,
    UserPlaylist playlist,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final name = await _askName(
      context,
      l10n.renamePlaylistTitle,
      playlist.name,
    );
    if (name == null || name.trim().isEmpty) return;
    await controller.renamePlaylist(playlist.id, name);
  }
}

class _PlaylistDetail extends StatefulWidget {
  const _PlaylistDetail({required this.playlist});

  final UserPlaylist playlist;

  @override
  State<_PlaylistDetail> createState() => _PlaylistDetailState();
}

class _PlaylistDetailState extends State<_PlaylistDetail> {
  bool _isSelecting = false;
  final Set<int> _selectedSongIds = {};

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<MusicController>();
    final l10n = AppLocalizations.of(context)!;
    final playlist = controller.playlists.firstWhere(
      (item) => item.id == widget.playlist.id,
      orElse: () => widget.playlist,
    );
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
              : playlist.name),
          actions: [
            if (_isSelecting) ...[
              IconButton(
                tooltip: _allPlaylistSongsSelected(playlist)
                    ? l10n.deselectAll
                    : l10n.selectAll,
                onPressed: () => _toggleSelectAll(playlist),
                icon: Icon(_allPlaylistSongsSelected(playlist)
                    ? Icons.deselect
                    : Icons.select_all),
              ),
              IconButton(
                tooltip: l10n.removeSelected,
                onPressed: _selectedSongIds.isEmpty
                    ? null
                    : () => _removeSelected(context, playlist, controller),
                icon: const Icon(Icons.delete_outline),
              ),
            ] else
              IconButton(
                tooltip: l10n.addSong,
                onPressed: () => _addSongs(context, playlist, controller),
                icon: const Icon(Icons.add),
              ),
          ],
        ),
        body: playlist.songs.isEmpty
            ? Center(child: Text(l10n.playlistEmpty))
            : ListView.builder(
                itemCount: playlist.songs.length,
                itemBuilder: (context, index) {
                  final song = playlist.songs[index];
                  return ListTile(
                    leading: _isSelecting
                        ? Checkbox(
                            value: _selectedSongIds.contains(song.id),
                            onChanged: (_) => _toggleSong(song.id),
                          )
                        : const Icon(Icons.music_note),
                    title: Text(song.title),
                    subtitle: Text(
                      '${song.artist} · ${l10n.songViews(song.playCount)}',
                    ),
                    trailing: _isSelecting
                        ? null
                        : IconButton(
                            tooltip: l10n.removeFromPlaylist,
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () async {
                              final updated = [...playlist.songs]
                                ..removeAt(index);
                              await controller.savePlaylist(playlist, updated);
                            },
                          ),
                    onLongPress: () => _enterSelectionMode(song.id),
                    onTap: () {
                      if (_isSelecting) {
                        _toggleSong(song.id);
                      } else {
                        controller.playPlaylist(playlist, song);
                      }
                    },
                  );
                },
              ),
      ),
    );
  }

  void _enterSelectionMode(int songId) {
    setState(() {
      _isSelecting = true;
      _selectedSongIds.add(songId);
    });
  }

  void _toggleSong(int songId) {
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

  bool _allPlaylistSongsSelected(UserPlaylist playlist) =>
      playlist.songs.isNotEmpty &&
      playlist.songs.every((song) => _selectedSongIds.contains(song.id));

  void _toggleSelectAll(UserPlaylist playlist) {
    setState(() {
      if (_allPlaylistSongsSelected(playlist)) {
        _selectedSongIds.removeAll(playlist.songs.map((song) => song.id));
      } else {
        _selectedSongIds.addAll(playlist.songs.map((song) => song.id));
      }
    });
  }

  Future<void> _removeSelected(
    BuildContext context,
    UserPlaylist playlist,
    MusicController controller,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final count = _selectedSongIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.removeSelected),
        content: Text(l10n.deleteSelectedFromPlaylist(count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await controller.removeSongsFromPlaylist(
      playlist,
      Set<int>.of(_selectedSongIds),
    );
    if (mounted) _exitSelectionMode();
  }

  Future<void> _addSongs(
    BuildContext context,
    UserPlaylist playlist,
    MusicController controller,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final searchController = TextEditingController();
    final selected = playlist.songs.map((song) => song.id).toSet();
    try {
      final songs = await showDialog<List<Song>>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) {
            final query = normalizeVietnameseSearch(searchController.text);
            final visibleSongs = controller.songs.where((song) {
              if (query.isEmpty) return true;
              return [
                song.title,
                song.artist,
                song.album,
              ].any(
                  (value) => normalizeVietnameseSearch(value).contains(query));
            }).toList(growable: false);
            final allVisibleSelected = visibleSongs.isNotEmpty &&
                visibleSongs.every((song) => selected.contains(song.id));
            return AlertDialog(
              title: Text(l10n.addSong),
              content: SizedBox(
                width: 420,
                height: MediaQuery.sizeOf(context).height * 0.6,
                child: Column(
                  children: [
                    TextField(
                      controller: searchController,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        hintText: l10n.searchHint,
                        prefixIcon: const Icon(Icons.search),
                      ),
                    ),
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: visibleSongs.isEmpty
                              ? null
                              : () => setDialogState(() {
                                    if (allVisibleSelected) {
                                      selected.removeAll(
                                        visibleSongs.map((song) => song.id),
                                      );
                                    } else {
                                      selected.addAll(
                                        visibleSongs.map((song) => song.id),
                                      );
                                    }
                                  }),
                          icon: Icon(allVisibleSelected
                              ? Icons.deselect
                              : Icons.select_all),
                          label: Text(allVisibleSelected
                              ? l10n.deselectAll
                              : l10n.selectAll),
                        ),
                        const Spacer(),
                        Text(l10n.selectedCount(selected.length)),
                      ],
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: visibleSongs.length,
                        itemBuilder: (context, index) {
                          final song = visibleSongs[index];
                          return CheckboxListTile(
                            value: selected.contains(song.id),
                            title: Text(song.title),
                            subtitle: Text(
                              '${song.artist} · ${song.album}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onChanged: (checked) => setDialogState(() {
                              if (checked == true) {
                                selected.add(song.id);
                              } else {
                                selected.remove(song.id);
                              }
                            }),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(l10n.cancel),
                ),
                FilledButton(
                  onPressed: () {
                    final retained = playlist.songs
                        .where((song) => selected.contains(song.id))
                        .toList();
                    final retainedIds = retained.map((song) => song.id).toSet();
                    final additions = controller.songs.where((song) =>
                        selected.contains(song.id) &&
                        !retainedIds.contains(song.id));
                    Navigator.pop(dialogContext, [...retained, ...additions]);
                  },
                  child: Text(l10n.save),
                ),
              ],
            );
          },
        ),
      );
      if (!mounted || songs == null) return;
      await controller.savePlaylist(playlist, songs);
    } finally {
      searchController.dispose();
    }
  }
}

Future<String?> _askName(
  BuildContext context,
  String title, [
  String initial = '',
]) async {
  final text = TextEditingController(text: initial);
  final l10n = AppLocalizations.of(context)!;
  try {
    return await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: text,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: l10n.playlistName),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, text.text),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
  } finally {
    text.dispose();
  }
}
