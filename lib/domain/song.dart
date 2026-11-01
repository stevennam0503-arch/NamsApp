import 'dart:convert';

final filenameIdSuffixRegex = RegExp(r'\s*\[[a-zA-Z0-9_-]{11}\]$');

String normalizeVietnameseSearch(String input) {
  final normalized = input
      .toLowerCase()
      .replaceAll('đ', 'd')
      .replaceAll('à', 'a')
      .replaceAll('á', 'a')
      .replaceAll('ả', 'a')
      .replaceAll('ã', 'a')
      .replaceAll('ạ', 'a')
      .replaceAll('â', 'a')
      .replaceAll('ầ', 'a')
      .replaceAll('ấ', 'a')
      .replaceAll('ẩ', 'a')
      .replaceAll('ẫ', 'a')
      .replaceAll('ậ', 'a')
      .replaceAll('ă', 'a')
      .replaceAll('ằ', 'a')
      .replaceAll('ắ', 'a')
      .replaceAll('ẳ', 'a')
      .replaceAll('ẵ', 'a')
      .replaceAll('ặ', 'a')
      .replaceAll('è', 'e')
      .replaceAll('é', 'e')
      .replaceAll('ẻ', 'e')
      .replaceAll('ẽ', 'e')
      .replaceAll('ẹ', 'e')
      .replaceAll('ê', 'e')
      .replaceAll('ề', 'e')
      .replaceAll('ế', 'e')
      .replaceAll('ể', 'e')
      .replaceAll('ễ', 'e')
      .replaceAll('ệ', 'e')
      .replaceAll('ì', 'i')
      .replaceAll('í', 'i')
      .replaceAll('ỉ', 'i')
      .replaceAll('ĩ', 'i')
      .replaceAll('ị', 'i')
      .replaceAll('ò', 'o')
      .replaceAll('ó', 'o')
      .replaceAll('ỏ', 'o')
      .replaceAll('õ', 'o')
      .replaceAll('ọ', 'o')
      .replaceAll('ô', 'o')
      .replaceAll('ồ', 'o')
      .replaceAll('ố', 'o')
      .replaceAll('ổ', 'o')
      .replaceAll('ỗ', 'o')
      .replaceAll('ộ', 'o')
      .replaceAll('ơ', 'o')
      .replaceAll('ờ', 'o')
      .replaceAll('ớ', 'o')
      .replaceAll('ở', 'o')
      .replaceAll('ỡ', 'o')
      .replaceAll('ợ', 'o')
      .replaceAll('ù', 'u')
      .replaceAll('ú', 'u')
      .replaceAll('ủ', 'u')
      .replaceAll('ũ', 'u')
      .replaceAll('ụ', 'u')
      .replaceAll('ư', 'u')
      .replaceAll('ừ', 'u')
      .replaceAll('ứ', 'u')
      .replaceAll('ử', 'u')
      .replaceAll('ữ', 'u')
      .replaceAll('ự', 'u')
      .replaceAll('ỳ', 'y')
      .replaceAll('ý', 'y')
      .replaceAll('ỷ', 'y')
      .replaceAll('ỹ', 'y')
      .replaceAll('ỵ', 'y')
      .replaceAll('đ', 'd')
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

  Duration get duration => Duration(milliseconds: durationMs);

  factory Song.fromMap(Map<String, Object?> map) {
    final rawTags = map['mood_tags'] as String? ?? '';
    final tags = rawTags.startsWith('[')
        ? (jsonDecode(rawTags) as List<dynamic>).cast<String>()
        : rawTags
            .split(',')
            .map((tag) => tag.trim())
            .where((tag) => tag.isNotEmpty)
            .toList(growable: false);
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
      };

  Song copyWith({
    int? playCount,
    bool? isLeastPlayedException,
    List<String>? moodTags,
    int? durationMs,
    String? title,
    String? artist,
    String? album,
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
      );
}
