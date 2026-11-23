import 'package:flutter/material.dart';

import '../domain/shuffle_mode.dart';
import '../domain/song.dart';
import '../domain/tag_item.dart';
import '../l10n/app_localizations.dart';

typedef MoodShuffleChoice = ({ShuffleMode mode, Set<String> moods});

Future<MoodShuffleChoice?> showMoodShuffleScreen(
  BuildContext context, {
  required List<TagItem> tags,
  required Set<String> initialMoods,
  required ShuffleMode initialMode,
}) {
  return Navigator.of(context).push<MoodShuffleChoice>(
    MaterialPageRoute<MoodShuffleChoice>(
      builder: (_) => _MoodShuffleScreen(
        tags: tags,
        initialMoods: initialMoods,
        initialMode: initialMode,
      ),
    ),
  );
}

class _MoodShuffleScreen extends StatefulWidget {
  const _MoodShuffleScreen({
    required this.tags,
    required this.initialMoods,
    required this.initialMode,
  });

  final List<TagItem> tags;
  final Set<String> initialMoods;
  final ShuffleMode initialMode;

  @override
  State<_MoodShuffleScreen> createState() => _MoodShuffleScreenState();
}

class _MoodShuffleScreenState extends State<_MoodShuffleScreen> {
  late final TextEditingController _searchController;
  late final Set<String> _selectedMoods;
  late ShuffleMode _mode;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _selectedMoods = Set.of(widget.initialMoods);
    _mode = widget.initialMode;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final query = normalizeVietnameseSearch(_searchController.text);
    final visibleTags = widget.tags.where((tag) {
      return normalizeVietnameseSearch(tag.name).contains(query);
    }).toList(growable: false);
    final allVisibleSelected = visibleTags.isNotEmpty &&
        visibleTags.every((tag) => _selectedMoods.contains(tag.name));

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.playbackMode),
        actions: [
          IconButton(
            tooltip: allVisibleSelected ? l10n.deselectAll : l10n.selectAll,
            onPressed: visibleTags.isEmpty
                ? null
                : () => setState(() {
                      if (allVisibleSelected) {
                        _selectedMoods.removeAll(
                          visibleTags.map((tag) => tag.name),
                        );
                      } else {
                        _selectedMoods.addAll(
                          visibleTags.map((tag) => tag.name),
                        );
                      }
                    }),
            icon: Icon(
              allVisibleSelected ? Icons.deselect : Icons.select_all,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<ShuffleMode>(
                  segments: [
                    ButtonSegment(
                      value: ShuffleMode.leastPlayedMood,
                      label: Text(l10n.leastPlayedShuffle),
                    ),
                    ButtonSegment(
                      value: ShuffleMode.mood,
                      label: Text(l10n.byMood),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (selection) {
                    setState(() => _mode = selection.first);
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  _mode == ShuffleMode.leastPlayedMood
                      ? l10n.leastPlayedMoodDescription
                      : l10n.playSelectedMood,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: l10n.searchHint,
                    prefixIcon: const Icon(Icons.search),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: visibleTags.length,
              itemBuilder: (context, index) {
                final tag = visibleTags[index];
                return CheckboxListTile(
                  value: _selectedMoods.contains(tag.name),
                  title: Text(tag.name),
                  subtitle: Text(l10n.tagSongCount(tag.songCount)),
                  onChanged: (selected) {
                    setState(() {
                      if (selected == true) {
                        _selectedMoods.add(tag.name);
                      } else {
                        _selectedMoods.remove(tag.name);
                      }
                    });
                  },
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Text(l10n.selectedCount(_selectedMoods.length)),
              const Spacer(),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.cancel),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _selectedMoods.isEmpty
                    ? null
                    : () => Navigator.of(context).pop(
                          (
                            mode: _mode,
                            moods: Set<String>.of(_selectedMoods),
                          ),
                        ),
                child: Text(l10n.apply),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
