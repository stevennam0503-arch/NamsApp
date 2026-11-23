import 'dart:convert';
import 'dart:math';

import 'song_spatial_preset.dart';

final filenameIdSuffixRegex = RegExp(r'\s*\[[a-zA-Z0-9_-]{11}\]$');

const _vietnameseSearchCharacterMap = <int, int>{
  0x0111: 0x0064,
  0x00e0: 0x0061,
  0x00e1: 0x0061,
  0x1ea3: 0x0061,
  0x00e3: 0x0061,
  0x1ea1: 0x0061,
  0x00e2: 0x0061,
  0x1ea7: 0x0061,
  0x1ea5: 0x0061,
  0x1ea9: 0x0061,
  0x1eab: 0x0061,
  0x1ead: 0x0061,
  0x0103: 0x0061,
  0x1eb1: 0x0061,
  0x1eaf: 0x0061,
  0x1eb3: 0x0061,
  0x1eb5: 0x0061,
  0x1eb7: 0x0061,
  0x00e8: 0x0065,
  0x00e9: 0x0065,
  0x1ebb: 0x0065,
  0x1ebd: 0x0065,
  0x1eb9: 0x0065,
  0x00ea: 0x0065,
  0x1ec1: 0x0065,
  0x1ebf: 0x0065,
  0x1ec3: 0x0065,
  0x1ec5: 0x0065,
  0x1ec7: 0x0065,
  0x00ec: 0x0069,
  0x00ed: 0x0069,
  0x1ec9: 0x0069,
  0x0129: 0x0069,
  0x1ecb: 0x0069,
  0x00f2: 0x006f,
  0x00f3: 0x006f,
  0x1ecf: 0x006f,
  0x00f5: 0x006f,
  0x1ecd: 0x006f,
  0x00f4: 0x006f,
  0x1ed3: 0x006f,
  0x1ed1: 0x006f,
  0x1ed5: 0x006f,
  0x1ed7: 0x006f,
  0x1ed9: 0x006f,
  0x01a1: 0x006f,
  0x1edd: 0x006f,
  0x1edb: 0x006f,
  0x1edf: 0x006f,
  0x1ee1: 0x006f,
  0x1ee3: 0x006f,
  0x00f9: 0x0075,
  0x00fa: 0x0075,
  0x1ee7: 0x0075,
  0x0169: 0x0075,
  0x1ee5: 0x0075,
  0x01b0: 0x0075,
  0x1eeb: 0x0075,
  0x1ee9: 0x0075,
  0x1eed: 0x0075,
  0x1eef: 0x0075,
  0x1ef1: 0x0075,
  0x1ef3: 0x0079,
  0x00fd: 0x0079,
  0x1ef7: 0x0079,
  0x1ef9: 0x0079,
  0x1ef5: 0x0079,
};

String normalizeVietnameseSearch(String input) {
  final normalized = String.fromCharCodes(
    input
        .toLowerCase()
        .runes
        .map((rune) => _vietnameseSearchCharacterMap[rune] ?? rune),
  )
      .replaceAll(RegExp(r'[\u0300-\u036f]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return normalized;
}

({String artist, String title})? parseArtistTitleFromFilename(
  String filenameStem,
) {
  final cleaned = filenameStem.replaceAll(filenameIdSuffixRegex, '').trim();
  if (cleaned.isEmpty) return null;

  final candidates = <({String separator, int index})>[];
  for (final separator in [' - ', ' – ', ' — ']) {
    final index = cleaned.indexOf(separator);
    if (index >= 0) {
      candidates.add((separator: separator, index: index));
    }
  }
  if (candidates.isEmpty) return null;

  candidates.sort((a, b) => a.index.compareTo(b.index));
  final match = candidates.first;
  final before = cleaned.substring(0, match.index).trim();
  final after = cleaned.substring(match.index + match.separator.length).trim();
  if (before.isEmpty || after.isEmpty) return null;
  if (RegExp(r'^\d+$').hasMatch(before)) return null;
  return (artist: before, title: after);
}

class Song {
  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
    required this.path,
    required this.playCount,
    required this.moodTags,
    required this.addedDate,
    this.isLeastPlayedException = false,
    this.fileModifiedMs = 0,
    this.fileSizeBytes = 0,
    this.tagOffsets = const {},
    this.spatialPreset,
  });

  final int id;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final String path;
  final int playCount;
  final List<String> moodTags;
  final int addedDate;
  final bool isLeastPlayedException;
  final int fileModifiedMs;
  final int fileSizeBytes;
  final Map<String, int> tagOffsets;
  final SongSpatialPreset? spatialPreset;

  Duration get duration => Duration(milliseconds: durationMs);
  bool get hasSpatialPreset => spatialPreset != null;

  int effectivePlayCount([Set<String> moods = const {}]) {
    if (moods.isEmpty) return max(0, playCount);
    final selectedMoods = moods.map((mood) => mood.toLowerCase()).toSet();
    final offsetsByMood = {
      for (final entry in tagOffsets.entries)
        entry.key.toLowerCase(): entry.value,
    };
    final matchingCounts = moodTags
        .where((mood) => selectedMoods.contains(mood.toLowerCase()))
        .map((mood) =>
            max(0, playCount + (offsetsByMood[mood.toLowerCase()] ?? 0)));
    if (matchingCounts.isEmpty) return max(0, playCount);
    return matchingCounts.reduce(min);
  }

  factory Song.fromMap(Map<String, Object?> map) {
    final rawTags = map['mood_tags'] as String? ?? '';
    final List<String> tags;
    if (rawTags.isEmpty || rawTags == '[]') {
      tags = const <String>[];
    } else if (rawTags.startsWith('[')) {
      tags = (jsonDecode(rawTags) as List<dynamic>).cast<String>();
    } else {
      tags = rawTags
          .split(',')
          .map((tag) => tag.trim())
          .where((tag) => tag.isNotEmpty)
          .toList(growable: false);
    }
    final rawTagOffsets = map['tag_offsets'];
    final Map<String, int> tagOffsets;
    if (rawTagOffsets == null || rawTagOffsets == '{}' || rawTagOffsets == '') {
      tagOffsets = const <String, int>{};
    } else {
      final decodedTagOffsets =
          rawTagOffsets is String ? jsonDecode(rawTagOffsets) : rawTagOffsets;
      tagOffsets = decodedTagOffsets is Map && decodedTagOffsets.isNotEmpty
          ? decodedTagOffsets.map(
              (key, value) => MapEntry(
                key.toString(),
                value is num ? value.toInt() : int.parse(value.toString()),
              ),
            )
          : const <String, int>{};
    }
    final rawSpatialPreset = map['spatial_preset'];
    SongSpatialPreset? spatialPreset;
    if (rawSpatialPreset is String && rawSpatialPreset.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawSpatialPreset);
        if (decoded is Map) {
          spatialPreset = SongSpatialPreset.fromJson(
            decoded.map(
              (key, value) => MapEntry(key.toString(), value),
            ),
          );
        }
      } on FormatException {
        spatialPreset = null;
      }
    }
    return Song(
      id: map['id'] as int,
      title: map['title'] as String? ?? 'Unknown title',
      artist: map['artist'] as String? ?? 'Unknown artist',
      album: map['album'] as String? ?? 'Unknown album',
      durationMs: map['duration'] as int? ?? 0,
      path: map['path'] as String,
      playCount: map['play_count'] as int? ?? 0,
      moodTags: tags,
      addedDate: map['added_date'] as int? ?? 0,
      isLeastPlayedException: (map['least_played_exception'] as int? ?? 0) == 1,
      fileModifiedMs: map['file_modified_ms'] as int? ?? 0,
      fileSizeBytes: map['file_size_bytes'] as int? ?? 0,
      tagOffsets: tagOffsets,
      spatialPreset: spatialPreset,
    );
  }

  Map<String, Object?> toDatabaseMap() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'duration': durationMs,
        'path': path,
        'play_count': playCount,
        'mood_tags': jsonEncode(moodTags),
        'added_date': addedDate,
        'least_played_exception': isLeastPlayedException ? 1 : 0,
        'file_modified_ms': fileModifiedMs,
        'file_size_bytes': fileSizeBytes,
        'tag_offsets': jsonEncode(tagOffsets),
        'spatial_preset':
            spatialPreset == null ? null : jsonEncode(spatialPreset!.toJson()),
      };

  Song copyWith({
    int? playCount,
    bool? isLeastPlayedException,
    List<String>? moodTags,
    int? durationMs,
    String? title,
    String? artist,
    String? album,
    Map<String, int>? tagOffsets,
    SongSpatialPreset? spatialPreset,
    bool clearSpatialPreset = false,
  }) =>
      Song(
        id: id,
        title: title ?? this.title,
        artist: artist ?? this.artist,
        album: album ?? this.album,
        durationMs: durationMs ?? this.durationMs,
        path: path,
        playCount: playCount ?? this.playCount,
        moodTags: moodTags ?? this.moodTags,
        addedDate: addedDate,
        isLeastPlayedException:
            isLeastPlayedException ?? this.isLeastPlayedException,
        fileModifiedMs: fileModifiedMs,
        fileSizeBytes: fileSizeBytes,
        tagOffsets: tagOffsets ?? this.tagOffsets,
        spatialPreset:
            clearSpatialPreset ? null : spatialPreset ?? this.spatialPreset,
      );
}
