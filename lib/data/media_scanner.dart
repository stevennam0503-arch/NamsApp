import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';

import '../core/app_constants.dart';
import '../domain/scan_result.dart';
import '../domain/song.dart';

const _soloudExtensions = {'.mp3', '.flac', '.ogg', '.wav'};

class MediaScanner {
  static const MethodChannel _audioLibraryChannel =
      MethodChannel('com.example.eight_d_pulse_player/system_sounds');

  Future<bool> hasAudioPermission() async {
    final androidInfo = await DeviceInfoPlugin().androidInfo;
    final permission = androidInfo.version.sdkInt >= 33
        ? Permission.audio
        : Permission.storage;
    return (await permission.status).isGranted;
  }

  Future<ScanResult> scan({
    List<String>? directories,
    List<String> excludedDirectories = const [],
    int minimumDurationMs = minimumTrackDurationMs,
    Map<String, List<int>> indexedFiles = const {},
    List<Song> cachedSongs = const [],
  }) async {
    final androidInfo = await DeviceInfoPlugin().androidInfo;
    final permissionToRequest = androidInfo.version.sdkInt >= 33
        ? Permission.audio
        : Permission.storage;

    final permission = await permissionToRequest.request();
    if (!permission.isGranted) {
      throw StateError(
        permission.isPermanentlyDenied
            ? 'Quyền truy cập nhạc đã bị từ chối vĩnh viễn. Hãy bật quyền trong Cài đặt.'
            : 'Cần cấp quyền truy cập âm thanh để quét thư viện.',
      );
    }

    if (androidInfo.version.sdkInt >= 33) {
      await Permission.notification.request();
    }

    final indexedAudioPaths = await _audioLibraryChannel
        .invokeListMethod<String>('listAudioFilePaths');
    if (indexedAudioPaths == null) {
      throw StateError('Android returned no device audio library listing.');
    }
    final cachedByPath = {
      for (final song in cachedSongs)
        if (indexedFiles[song.path] case final indexedStat?
            when indexedStat.length >= 2 &&
                indexedStat[0] == song.fileModifiedMs &&
                indexedStat[1] == song.fileSizeBytes)
          song.path: song,
    };
    final result = await Isolate.run(
      () => _scanDirectoryTask({
        'directories': directories ?? const <String>[],
        'mediaPaths': indexedAudioPaths,
        'excludedDirectories': excludedDirectories,
        'minimumDurationMs': minimumDurationMs,
        'indexedFiles': indexedFiles,
        'cachedSongs': {
          for (final entry in cachedByPath.entries)
            entry.key: entry.value.toDatabaseMap(),
        },
      }),
    );
    final payload = result as Map<Object?, Object?>;
    return ScanResult(
      songs: (payload['songs']! as List<Object?>)
          .map((row) => Song.fromMap((row as Map).cast<String, Object?>()))
          .toList(growable: false),
      errors: (payload['errors']! as List<Object?>).cast<String>(),
    );
  }
}

Map<String, Object> _scanDirectoryTask(Map<String, Object?> options) {
  final directories = (options['directories']! as List<Object?>).cast<String>();
  final mediaPaths = (options['mediaPaths']! as List<Object?>).cast<String>();
  final excludedDirectories = (options['excludedDirectories']! as List<Object?>)
      .cast<String>()
      .map(_normalizePath)
      .toList(growable: false);
  final minimumDurationMs = options['minimumDurationMs']! as int;
  final indexedFiles = (options['indexedFiles']! as Map<Object?, Object?>).map(
    (path, values) => MapEntry(
      path as String,
      (values as List<Object?>).cast<int>(),
    ),
  );
  final cachedSongs = options['cachedSongs']! as Map<Object?, Object?>;
  final List<Song> songList = [];
  final errors = <String>[];
  final candidatePaths = <String, String>{
    for (final path in mediaPaths) _deduplicatePath(path): path,
  };
  for (final directoryPath in directories) {
    final dir = Directory(directoryPath);
    if (!dir.existsSync()) {
      errors.add('Thư mục không tồn tại: $directoryPath');
      continue;
    }
    try {
      final entities = dir.listSync(recursive: true, followLinks: false);
      for (final entity in entities) {
        if (entity is! File) continue;
        candidatePaths.putIfAbsent(
          _deduplicatePath(entity.path),
          () => entity.path,
        );
      }
    } on FileSystemException catch (error) {
      errors.add('Không thể quét thư mục "$directoryPath": $error');
    }
  }
  for (final filePath in candidatePaths.values) {
    if (!_soloudExtensions.contains(p.extension(filePath).toLowerCase())) {
      continue;
    }
    if (filePath.contains('_trung_lap')) continue;
    final normalizedFilePath = _normalizePath(filePath);
    if (excludedDirectories.any(
      (excluded) =>
          normalizedFilePath == excluded ||
          normalizedFilePath.startsWith('$excluded/'),
    )) {
      continue;
    }
    final entity = File(filePath);
    FileStat stat;
    try {
      stat = entity.statSync();
      if (stat.type != FileSystemEntityType.file) continue;
    } on FileSystemException catch (error) {
      errors.add('Không thể đọc tệp "$filePath": $error');
      continue;
    }
    final statValues = [
      stat.modified.millisecondsSinceEpoch,
      stat.size,
    ];
    final filenameStem = p.basenameWithoutExtension(filePath);
    final parsedArtistTitle = parseArtistTitleFromFilename(filenameStem);
    final previousStat = indexedFiles[filePath];
    final cached = cachedSongs[filePath];
    final shouldSkipCached = cached != null &&
        cached is Map &&
        (cached['artist'] as String? ?? '') == 'Unknown artist' &&
        parsedArtistTitle != null;
    if (previousStat != null &&
        previousStat[0] == statValues[0] &&
        previousStat[1] == statValues[1] &&
        cached != null &&
        !shouldSkipCached) {
      songList.add(Song.fromMap((cached as Map).cast<String, Object?>()));
      continue;
    }
    final cleanTitle =
        filenameStem.replaceAll(filenameIdSuffixRegex, '').trim();
    try {
      final metadata = readMetadata(entity, getImage: false);
      final duration = metadata.duration?.inMilliseconds ?? 0;
      if (duration < minimumDurationMs) continue;
      final metadataTitle = metadata.title?.trim();
      final metadataArtist = metadata.artist?.trim();
      final resolvedArtist = metadataArtist != null && metadataArtist.isNotEmpty
          ? metadataArtist
          : ((metadataTitle == null || metadataTitle.isEmpty) &&
                  parsedArtistTitle != null
              ? parsedArtistTitle.artist
              : 'Unknown artist');
      final resolvedTitle = metadataTitle != null && metadataTitle.isNotEmpty
          ? metadataTitle
          : ((metadataArtist == null || metadataArtist.isEmpty) &&
                  parsedArtistTitle != null
              ? parsedArtistTitle.title
              : (cleanTitle.isNotEmpty ? cleanTitle : filenameStem));
      songList.add(
        Song(
          id: 0,
          title: resolvedTitle,
          artist: resolvedArtist,
          album: metadata.album?.trim().isNotEmpty == true
              ? metadata.album!.trim()
              : p.basename(p.dirname(filePath)),
          durationMs: duration,
          path: filePath,
          playCount: 0,
          moodTags: const [],
          addedDate: stat.modified.millisecondsSinceEpoch,
          fileModifiedMs: statValues[0],
          fileSizeBytes: statValues[1],
        ),
      );
    } on Object catch (error) {
      errors.add('Bỏ qua tệp không đọc được "$filePath": $error');
    }
  }
  return {
    'songs': songList.map((song) => song.toDatabaseMap()).toList(),
    'errors': errors,
  };
}

String _normalizePath(String path) =>
    path.replaceAll(r'\', '/').replaceAll(RegExp('/+'), '/').toLowerCase();

String _deduplicatePath(String path) =>
    path.replaceAll(r'\', '/').replaceAll(RegExp('/+'), '/');
