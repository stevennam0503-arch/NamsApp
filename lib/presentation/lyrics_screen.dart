import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/lyrics_repository.dart';
import '../domain/lyric_line.dart';
import '../domain/song.dart';
import '../l10n/app_localizations.dart';
import 'music_controller.dart';

class LyricsScreen extends StatefulWidget {
  const LyricsScreen({required this.song, super.key});

  final Song song;

  @override
  State<LyricsScreen> createState() => _LyricsScreenState();
}

class _LyricsScreenState extends State<LyricsScreen> {
  final ScrollController _scrollController = ScrollController();
  late final Future<List<LyricLine>> _lyrics;
  StreamSubscription<Duration>? _positionSubscription;
  int _activeIndex = -1;

  @override
  void initState() {
    super.initState();
    final player = context.read<MusicController>().player;
    _lyrics = LyricsRepository().load(widget.song);
    _positionSubscription = player.positionStream.listen(_updateActiveLine);
    _lyrics.then((lines) => _updateActiveLine(player.position, lines));
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _updateActiveLine(Duration position, [List<LyricLine>? supplied]) {
    unawaited(
        (supplied == null ? _lyrics : Future.value(supplied)).then((lines) {
      if (!mounted || lines.isEmpty) return;
      final index = activeLyricLineIndex(lines, position);
      if (index == _activeIndex) return;
      setState(() => _activeIndex = index);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        final offset = (index * 68.0)
            .clamp(0.0, _scrollController.position.maxScrollExtent)
            .toDouble();
        _scrollController.animateTo(
          offset,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      });
    }));
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.read<MusicController>();
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(widget.song.title)),
      body: FutureBuilder<List<LyricLine>>(
        future: _lyrics,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text(l10n.lyricsReadError));
          }
          final lines = snapshot.data;
          if (lines == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (lines.isEmpty) {
            return Center(child: Text(l10n.lyricsNotFound));
          }
          return ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
            itemCount: lines.length,
            itemBuilder: (context, index) {
              final active = index == _activeIndex;
              return InkWell(
                onTap: () => controller.seek(lines[index].at),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  constraints: const BoxConstraints(minHeight: 68),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    lines[index].text,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: active
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: 0.68),
                          fontWeight:
                              active ? FontWeight.bold : FontWeight.normal,
                        ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
