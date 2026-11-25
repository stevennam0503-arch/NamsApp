import 'dart:async';
import 'dart:collection';
import 'dart:isolate';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';

import '../domain/id3_lyrics_parser.dart';
import '../domain/lyric_line.dart';
import '../domain/song.dart';

class LyricsRepository {
  static const _maximumCachedSongs = 5;
  static final LinkedHashMap<String, Future<List<LyricLine>>> _cache =
      LinkedHashMap<String, Future<List<LyricLine>>>();

  Future<List<LyricLine>> load(Song song) {
    final key = '${song.path}:${song.fileModifiedMs}';
    final cached = _cache.remove(key);
    if (cached != null) {
      _cache[key] = cached;
      return cached;
    }
    final loading = _loadInIsolate(key, song.path);
    _cache[key] = loading;
    while (_cache.length > _maximumCachedSongs) {
      _cache.remove(_cache.keys.first);
    }
    return loading;
  }

  Future<List<LyricLine>> _loadInIsolate(String key, String path) async {
    try {
      return await Isolate.run(() => _loadLyricsFromFile(path));
    } on Object {
      unawaited(_cache.remove(key));
      rethrow;
    }
  }
}

Future<List<LyricLine>> _loadLyricsFromFile(String path) async {
  final sidecarPath = path.replaceFirst(RegExp(r'\.[^.]+$'), '.lrc');
  final sidecar = File(sidecarPath);
  if (await sidecar.exists()) {
    final lines = parseLrc(await sidecar.readAsString());
    if (lines.isNotEmpty) return lines;
  }

  final audioFile = File(path);
  if (!await audioFile.exists()) return const [];
  final synchronizedBytes = await audioFile
      .openRead(0, 1024 * 1024)
      .fold<List<int>>(<int>[], (buffer, chunk) => buffer..addAll(chunk));
  final synchronized =
      parseId3SynchronizedLyrics(Uint8List.fromList(synchronizedBytes));
  if (synchronized.isNotEmpty) return synchronized;

  final metadata = readMetadata(audioFile, getImage: false);
  final lyrics = metadata.lyrics?.trim();
  if (lyrics == null || lyrics.isEmpty) return const [];
  final timed = parseLrc(lyrics);
  if (timed.isNotEmpty) return timed;
  return lyrics
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .map((line) => LyricLine(Duration.zero, line))
      .toList(growable: false);
}
