import 'package:flutter/material.dart';

import '../domain/song.dart';
import '../domain/tag_item.dart';
import '../l10n/app_localizations.dart';
import 'music_controller.dart';
import 'tag_error_message.dart';

Future<Set<int>?> showBulkTagsSheet(
  BuildContext context,
  MusicController controller,
  List<Song> songs, {
  required bool remove,
}) async {
  final nameController = TextEditingController();
  final selectedTagIds = <int>{};
  try {
    return await showModalBottomSheet<Set<int>>(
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

          Future<void> selectOrCreateTag() async {
            if (suggestion != null) {
              setSheetState(() => selectedTagIds.add(suggestion.id));
              return;
            }
            try {
              final tag = await controller.createTag(nameController.text);
              if (!sheetContext.mounted) return;
              setSheetState(() {
                selectedTagIds.add(tag.id);
                nameController.clear();
              });
            } on TagException catch (error) {
              if (sheetContext.mounted) {
                ScaffoldMessenger.of(sheetContext).showSnackBar(
                  SnackBar(
                      content: Text(tagErrorMessage(
                    AppLocalizations.of(sheetContext)!,
                    error,
                  ))),
                );
              }
            }
          }

          final l10n = AppLocalizations.of(context)!;
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                8,
                20,
                MediaQuery.viewInsetsOf(context).bottom + 20,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.82,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      remove ? l10n.removeTags : l10n.addTags,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(l10n.selectedCount(songs.length)),
                    const SizedBox(height: 12),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: controller.tags.map((tag) {
                            final presentCount = songs
                                .where((song) => song.moodTags.any((name) =>
                                    name.toLowerCase() ==
                                    tag.name.toLowerCase()))
                                .length;
                            final membershipIcon = presentCount == songs.length
                                ? Icons.check_box
                                : presentCount == 0
                                    ? Icons.check_box_outline_blank
                                    : Icons.indeterminate_check_box;
                            final membershipLabel = presentCount == songs.length
                                ? l10n.tagOnAllSelectedSongs
                                : presentCount == 0
                                    ? l10n.tagOnNoSelectedSongs
                                    : l10n.tagOnSomeSelectedSongs;
                            return Tooltip(
                              message: membershipLabel,
                              child: FilterChip(
                                avatar: Icon(membershipIcon, size: 18),
                                showCheckmark: false,
                                label: Text(tag.name),
                                selected: selectedTagIds.contains(tag.id),
                                onSelected: remove && presentCount == 0
                                    ? null
                                    : (selected) => setSheetState(() {
                                          if (selected) {
                                            selectedTagIds.add(tag.id);
                                          } else {
                                            selectedTagIds.remove(tag.id);
                                          }
                                        }),
                              ),
                            );
                          }).toList(growable: false),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameController,
                      maxLength: 24,
                      textInputAction: TextInputAction.done,
                      onChanged: (_) => setSheetState(() {}),
                      onSubmitted: suggestion == null
                          ? (_) => selectOrCreateTag()
                          : null,
                      decoration: InputDecoration(
                        labelText: l10n.addNewTag,
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: suggestion == null
                              ? l10n.createTag
                              : l10n.useExistingTag,
                          onPressed: query.isEmpty ? null : selectOrCreateTag,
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
                            () => selectedTagIds.add(suggestion.id),
                          ),
                          child: Text(
                            l10n.existingTagSuggestion(suggestion.name),
                          ),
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
                          onPressed: selectedTagIds.isEmpty
                              ? null
                              : () => Navigator.pop(
                                    sheetContext,
                                    Set<int>.of(selectedTagIds),
                                  ),
                          child: Text(l10n.apply),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  } finally {
    nameController.dispose();
  }
}
