import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/shuffle_mode.dart';
import '../l10n/app_localizations.dart';
import 'mood_shuffle_screen.dart';
import 'music_controller.dart';

Future<void> showShuffleModeSheet(BuildContext context) async {
  final controller = context.read<MusicController>();
  final l10n = AppLocalizations.of(context)!;
  final selectedMoods = Set<String>.of(controller.player.selectedMoods);
  final selectedMode = await showModalBottomSheet<ShuffleMode>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        child: StatefulBuilder(
          builder: (context, setSheetState) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.playbackMode,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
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
                  leading: const Icon(Icons.label_outline),
                  title: Text(l10n.leastPlayedMoodShuffle),
                  subtitle: Text(l10n.leastPlayedMoodDescription),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final choice = await showMoodShuffleScreen(
                      sheetContext,
                      tags: controller.tags,
                      initialMoods: selectedMoods,
                      initialMode: controller.shuffleMode == ShuffleMode.mood
                          ? ShuffleMode.mood
                          : ShuffleMode.leastPlayedMood,
                    );
                    if (!sheetContext.mounted || choice == null) return;
                    selectedMoods
                      ..clear()
                      ..addAll(choice.moods);
                    Navigator.pop(sheetContext, choice.mode);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  if (!context.mounted || selectedMode == null) return;
  try {
    await controller.setShuffle(
      selectedMode,
      moods: switch (selectedMode) {
        ShuffleMode.mood || ShuffleMode.leastPlayedMood => selectedMoods,
        ShuffleMode.off ||
        ShuffleMode.uniform ||
        ShuffleMode.leastPlayed =>
          const {},
      },
    );
  } on ArgumentError catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.message?.toString() ?? l10n.invalidSelection),
        ),
      );
    }
  }
}

Widget _shuffleOption(
  BuildContext context,
  String title,
  String subtitle,
  ShuffleMode mode, {
  required bool selected,
}) =>
    ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: selected ? const Icon(Icons.check) : null,
      onTap: () => Navigator.pop(context, mode),
    );
