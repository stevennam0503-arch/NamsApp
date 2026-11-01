import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import 'music_controller.dart';

class StatisticsScreen extends StatefulWidget {
  const StatisticsScreen({super.key});

  @override
  State<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends State<StatisticsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => context.read<MusicController>().loadStatistics(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<MusicController>();
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.statisticsTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(l10n.topSongs, style: Theme.of(context).textTheme.titleLarge),
          if (controller.listenStatistics.isEmpty)
            ListTile(title: Text(l10n.noListeningData))
          else
            ...controller.listenStatistics
                .take(20)
                .toList()
                .asMap()
                .entries
                .map((entry) {
              final row = entry.value;
              final plays = row['play_count'] as int? ?? 0;
              final seconds = row['listened_seconds'] as int? ?? 0;
              return ListTile(
                leading: CircleAvatar(child: Text('${entry.key + 1}')),
                title: Text(row['title'] as String? ?? l10n.unknownTitle),
                subtitle: Text(
                  '${row['artist'] ?? l10n.unknownArtist} · ${l10n.playCountDuration(plays, _duration(l10n, seconds))}',
                ),
              );
            }),
          const Divider(height: 32),
          Text(l10n.byDay, style: Theme.of(context).textTheme.titleLarge),
          if (controller.dailyListenStatistics.isEmpty)
            ListTile(title: Text(l10n.noDailyData))
          else
            ...controller.dailyListenStatistics.take(30).map((row) {
              final seconds = row['listened_seconds'] as int? ?? 0;
              final mood = (row['top_mood'] as String? ?? '')
                  .split(',')
                  .where((value) => value.isNotEmpty)
                  .join(', ');
              return ListTile(
                leading: const Icon(Icons.calendar_today),
                title: Text(row['day'] as String? ?? ''),
                subtitle: Text(
                  l10n.dailyListeningMood(
                    _duration(l10n, seconds),
                    mood.isEmpty ? '—' : mood,
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

String _duration(AppLocalizations l10n, int seconds) => l10n.hoursMinutes(
      seconds ~/ 3600,
      (seconds % 3600) ~/ 60,
    );
