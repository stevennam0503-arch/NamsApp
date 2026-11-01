import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/song.dart';
import '../domain/tag_item.dart';
import '../l10n/app_localizations.dart';
import 'bulk_tags_sheet.dart';
import 'now_playing_screen.dart';
import 'song_tags_sheet.dart';
import 'tag_error_message.dart';
import 'music_controller.dart';

class TagManagementScreen extends StatelessWidget {
  const TagManagementScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<MusicController>();
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.manageTags),
        actions: [
          IconButton(
            tooltip: l10n.addTags,
            onPressed: () => _bulkEditSongs(context, controller),
            icon: const Icon(Icons.playlist_add_check),
          ),
          IconButton(
            tooltip: l10n.removeTags,
            onPressed: () => _bulkEditSongs(context, controller, remove: true),
            icon: const Icon(Icons.label_off_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editTag(context, controller),
        icon: const Icon(Icons.add),
        label: Text(l10n.addTag),
      ),
      body: controller.tags.isEmpty
          ? Center(child: Text(l10n.noTagsPrompt))
          : ListView.builder(
              itemCount: controller.tags.length,
              itemBuilder: (context, index) {
                final tag = controller.tags[index];
                return ListTile(
                  leading: const Icon(Icons.label_outline),
                  title: Text(tag.name),
                  subtitle: Text(l10n.tagSongCount(tag.songCount)),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _TagSongsScreen(tag: tag),
                    ),
                  ),
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) {
                      if (action == 'rename') {
                        _editTag(context, controller, tag: tag);
                      } else {
                        _deleteTag(context, controller, tag);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'rename',
                        child: Text(l10n.rename),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(l10n.delete),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _TagSongsScreen extends StatelessWidget {
  const _TagSongsScreen({required this.tag});

  final TagItem tag;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<MusicController>();
    final l10n = AppLocalizations.of(context)!;
    final songs = controller.songs
        .where((song) => song.moodTags.any(
              (name) => name.toLowerCase() == tag.name.toLowerCase(),
            ))
        .toList(growable: false);
    return Scaffold(
      appBar: AppBar(title: Text(tag.name)),
      body: songs.isEmpty
          ? Center(child: Text(l10n.tagHasNoSongs))
          : ListView.builder(
              itemCount: songs.length,
              itemBuilder: (context, index) {
                final song = songs[index];
                return ListTile(
                  leading: const Icon(Icons.music_note),
                  title: Text(song.title),
                  subtitle: Text(
                    '${song.artist} · ${song.album} · '
                    '${l10n.songViews(song.playCount)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    tooltip: l10n.editMood,
                    onPressed: () => showSongTagsSheet(
                      context,
                      controller,
                      song,
                    ),
                    icon: const Icon(Icons.label_outline),
                  ),
                  onTap: () async {
                    await controller.play(song);
                    if (!context.mounted) return;
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const NowPlayingScreen(),
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}

Future<void> _bulkEditSongs(
  BuildContext context,
  MusicController controller, {
  bool remove = false,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final searchController = TextEditingController();
  final selectedSongIds = <int>{};
  List<Song>? selectedSongs;
  try {
    selectedSongs = await showDialog<List<Song>>(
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
            ].any((value) => normalizeVietnameseSearch(value).contains(query));
          }).toList(growable: false);
          final allVisibleSelected = visibleSongs.isNotEmpty &&
              visibleSongs.every((song) => selectedSongIds.contains(song.id));
          return AlertDialog(
            title: Text(remove ? l10n.removeTags : l10n.addTags),
            content: SizedBox(
              width: 440,
              height: MediaQuery.sizeOf(context).height * 0.62,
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
                                    selectedSongIds.removeAll(
                                      visibleSongs.map((song) => song.id),
                                    );
                                  } else {
                                    selectedSongIds.addAll(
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
                      Text(l10n.selectedCount(selectedSongIds.length)),
                    ],
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: visibleSongs.length,
                      itemBuilder: (context, index) {
                        final song = visibleSongs[index];
                        return CheckboxListTile(
                          value: selectedSongIds.contains(song.id),
                          title: Text(song.title),
                          subtitle: Text(
                            '${song.artist} · ${song.album}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onChanged: (checked) => setDialogState(() {
                            if (checked == true) {
                              selectedSongIds.add(song.id);
                            } else {
                              selectedSongIds.remove(song.id);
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
                onPressed: selectedSongIds.isEmpty
                    ? null
                    : () => Navigator.pop(
                          dialogContext,
                          controller.songs
                              .where(
                                  (song) => selectedSongIds.contains(song.id))
                              .toList(growable: false),
                        ),
                child: Text(l10n.save),
              ),
            ],
          );
        },
      ),
    );
  } finally {
    searchController.dispose();
  }
  if (!context.mounted || selectedSongs == null || selectedSongs.isEmpty) {
    return;
  }
  final tagIds = await showBulkTagsSheet(
    context,
    controller,
    selectedSongs,
    remove: remove,
  );
  if (!context.mounted || tagIds == null || tagIds.isEmpty) return;
  try {
    final songIds = selectedSongs.map((song) => song.id).toSet();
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
  } on TagException catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tagErrorMessage(l10n, error))),
      );
    }
  }
}

Future<void> _editTag(
  BuildContext context,
  MusicController controller, {
  TagItem? tag,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final nameController = TextEditingController(text: tag?.name);
  final name = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(tag == null ? l10n.addTag : l10n.renameTagTitle),
      content: TextField(
        controller: nameController,
        autofocus: true,
        maxLength: 24,
        textInputAction: TextInputAction.done,
        onSubmitted: (value) => Navigator.pop(dialogContext, value),
        decoration: InputDecoration(labelText: l10n.tagName),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, nameController.text),
          child: Text(l10n.save),
        ),
      ],
    ),
  );
  nameController.dispose();
  if (name == null || !context.mounted) return;
  try {
    if (tag == null) {
      await controller.createTag(name);
    } else {
      await controller.renameTag(tag.id, name);
    }
  } on TagException catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tagErrorMessage(l10n, error))),
      );
    }
  }
}

Future<void> _deleteTag(
  BuildContext context,
  MusicController controller,
  TagItem tag,
) async {
  final l10n = AppLocalizations.of(context)!;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.deleteTagTitle),
      content: Text(l10n.deleteTagConfirmation(tag.name, tag.songCount)),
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
  if (confirmed != true || !context.mounted) return;
  final count = await controller.deleteTag(tag.id);
  final notice = controller.takeNotice();
  if (!context.mounted) return;
  final message = notice == null
      ? l10n.tagDeletedFromSongs(count)
      : '${l10n.tagDeletedFromSongs(count)} $notice';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
