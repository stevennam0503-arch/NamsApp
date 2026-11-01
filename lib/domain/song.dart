import 'dart:convert';

class Song {
  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
    required this.path,
    required this.playCount,
    required this.isFavorite,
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
  final bool isFavorite;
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
      isFavorite: (map['is_favorite'] as int? ?? 0) == 1,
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
        'is_favorite': isFavorite ? 1 : 0,
        'mood_tags': jsonEncode(moodTags),
        'added_date': addedDate,
        'least_played_exception': isLeastPlayedException ? 1 : 0,
        'file_modified_ms': fileModifiedMs,
        'file_size_bytes': fileSizeBytes,
      };

  Song copyWith({
    int? playCount,
    bool? isFavorite,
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
        isFavorite: isFavorite ?? this.isFavorite,
        moodTags: moodTags ?? this.moodTags,
        addedDate: addedDate,
        isLeastPlayedException:
            isLeastPlayedException ?? this.isLeastPlayedException,
        fileModifiedMs: fileModifiedMs,
        fileSizeBytes: fileSizeBytes,
      );
}
