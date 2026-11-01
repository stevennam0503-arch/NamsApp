import 'package:flutter/material.dart';

import '../domain/song.dart';
import '../domain/tag_item.dart';
import '../l10n/app_localizations.dart';
import 'tag_error_message.dart';
import 'music_controller.dart';

Future<void> showSongTagsSheet(
  BuildContext context,
  MusicController controller,
  Song song,
) async {
  final l10n = AppLocalizations.of(context)!;
  final selectedIds = {
    for (final tag in controller.tags)
      if (song.moodTags.any(
        (name) => name.toLowerCase() == tag.name.toLowerCase(),
      ))
        tag.id,
  };
  final nameController = TextEditingController();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setSheetState) {
        final query =
            nameController.text.trim().replaceAll(RegExp(r'\s+'), ' ');
        final existing = controller.tags.where(
          (tag) => tag.name.toLowerCase() == query.toLowerCase(),
        );
        final suggestion = existing.isEmpty ? null : existing.first;
        Future<void> save() async {
          await controller.setSongTags(song, tagIds: selectedIds);
          if (sheetContext.mounted) Navigator.pop(sheetContext);
        }

        Future<void> createAndAttach() async {
          try {
            final tag = await controller.createTag(nameController.text);
            selectedIds.add(tag.id);
            await controller.setSongTags(song, tagIds: selectedIds);
            if (sheetContext.mounted) Navigator.pop(sheetContext);
          } on TagException catch (error) {
            if (sheetContext.mounted) {
              ScaffoldMessenger.of(sheetContext).showSnackBar(
                SnackBar(content: Text(tagErrorMessage(l10n, error))),
              );
            }
          }
        }

        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              8,
              20,
              MediaQuery.viewInsetsOf(context).bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.tagsForSong(song.title),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                if (controller.tags.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(l10n.noTagsPrompt),
                  ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 210),
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: controller.tags.map((tag) {
                        return FilterChip(
                          label: Text(tag.name),
                          selected: selectedIds.contains(tag.id),
                          onSelected: (selected) => setSheetState(() {
                            if (selected) {
                              selectedIds.add(tag.id);
                            } else {
                              selectedIds.remove(tag.id);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameController,
                  maxLength: 24,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setSheetState(() {}),
                  onSubmitted:
                      suggestion == null ? (_) => createAndAttach() : null,
                  decoration: InputDecoration(
                    labelText: l10n.addNewTag,
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: suggestion == null
                          ? l10n.createTag
                          : l10n.useExistingTag,
                      onPressed: query.isEmpty
                          ? null
                          : suggestion == null
                              ? createAndAttach
                              : () => setSheetState(
                                    () => selectedIds.add(suggestion.id),
                                  ),
                      icon: Icon(
                        suggestion == null ? Icons.add : Icons.check,
                      ),
                    ),
                  ),
                ),
                if (suggestion != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => setSheetState(
                        () => selectedIds.add(suggestion.id),
                      ),
                      child: Text(l10n.existingTagSuggestion(suggestion.name)),
                    ),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(sheetContext),
                      child: Text(l10n.cancel),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: save,
                      child: Text(l10n.save),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  nameController.dispose();
}
