import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/song.dart';
import '../l10n/app_localizations.dart';
import 'music_controller.dart';

class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<MusicController>();
    final queue = controller.queue;
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.queue),
        actions: [
          IconButton(
            tooltip: l10n.queuePlay,
            onPressed: queue.isEmpty ? null : controller.playQueue,
            icon: const Icon(Icons.play_arrow),
          ),
        ],
      ),
      body: queue.isEmpty
          ? Center(child: Text(l10n.queueEmpty))
          : ReorderableListView.builder(
              itemCount: queue.length,
              onReorderItem: controller.reorderQueue,
              itemBuilder: (context, index) {
                final song = queue[index];
                var occurrence = 0;
                for (var i = 0; i < index; i++) {
                  if (queue[i].id == song.id) occurrence++;
                }
                final isCurrent = index == controller.player.queueIndex;
                return ListTile(
                  key: ValueKey('${song.id}#$occurrence'),
                  leading: Icon(
                    isCurrent ? Icons.equalizer : Icons.music_note,
                    color: isCurrent
                        ? Theme.of(context).colorScheme.primary
                        : null,
                  ),
                  title: Text(song.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    '${song.artist} · ${l10n.songViews(song.playCount)}',
                  ),
                  trailing: IconButton(
                    tooltip: l10n.removeFromQueue,
                    icon: const Icon(Icons.close),
                    onPressed: () => controller.removeFromQueue(index),
                  ),
                  onTap: () => controller.player.skipToQueueItem(index),
                );
              },
            ),
    );
  }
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
