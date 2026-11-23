import 'dart:collection';
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../domain/song.dart';

class ArtworkThumbnailCache {
  ArtworkThumbnailCache({required this.maximumBytes})
      : assert(maximumBytes > 0);

  final int maximumBytes;
  final LinkedHashMap<String, Uint8List> _thumbnails =
      LinkedHashMap<String, Uint8List>();
  int _cachedBytes = 0;

  int get cachedBytes => _cachedBytes;

  Uint8List? get(String key) {
    final thumbnail = _thumbnails.remove(key);
    if (thumbnail != null) _thumbnails[key] = thumbnail;
    return thumbnail;
  }

  void put(String key, Uint8List thumbnail) {
    final previous = _thumbnails.remove(key);
    if (previous != null) _cachedBytes -= previous.length;
    if (thumbnail.length > maximumBytes) return;
    _thumbnails[key] = thumbnail;
    _cachedBytes += thumbnail.length;
    while (_cachedBytes > maximumBytes) {
      final oldestKey = _thumbnails.keys.first;
      _cachedBytes -= _thumbnails.remove(oldestKey)!.length;
    }
  }
}

class ArtworkDecodeLimiter {
  ArtworkDecodeLimiter({required this.maximumConcurrent})
      : assert(maximumConcurrent > 0);

  final int maximumConcurrent;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();
  int _active = 0;

  Future<T> withPermit<T>(Future<T> Function() action) async {
    await _acquire();
    try {
      return await action();
    } finally {
      _release();
    }
  }

  Future<void> _acquire() async {
    if (_active < maximumConcurrent) {
      _active++;
      return;
    }
    final waiter = Completer<void>();
    _waiters.add(waiter);
    await waiter.future;
  }

  void _release() {
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete();
    } else {
      _active--;
    }
  }
}

class ArtworkCache {
  static const _maximumBytes = 4 * 1024 * 1024;
  static const _maximumThumbnailBytes = 1024 * 1024;
  static const _maximumArtworkFiles = 30;
  static final _decodeLimiter = ArtworkDecodeLimiter(maximumConcurrent: 2);
  static final _thumbnails = ArtworkThumbnailCache(maximumBytes: _maximumBytes);
  static final Map<String, Future<Uint8List?>> _pending = {};
  static final Map<String, Future<Uri?>> _pendingMediaItems = {};
  static final LinkedHashMap<String, Uri> _mediaItemUris =
      LinkedHashMap<String, Uri>();
  static Future<void>? _cleanupFuture;
  static Future<void>? _initialCleanup;
  static int _tempFileCounter = 0;

  static Future<Uint8List?> load(Song song) {
    final key = '${song.path}:${song.fileModifiedMs}:${song.fileSizeBytes}';
    final cached = _thumbnails.get(key);
    if (cached != null) {
      return Future.value(cached);
    }
    return _pending.putIfAbsent(key, () => _load(key, song));
  }

  static Future<Uri?> mediaItemUri(Song song) async {
    await (_initialCleanup ??= _cleanupTemporaryArtwork());
    final key = '${song.path}:${song.fileModifiedMs}:${song.fileSizeBytes}';
    final cached = _mediaItemUris.remove(key);
    if (cached != null && await File.fromUri(cached).exists()) {
      _mediaItemUris[key] = cached;
      return cached;
    }
    final uri = await _pendingMediaItems.putIfAbsent(
      key,
      () => _writeMediaItem(song, key),
    );
    if (uri != null) {
      _mediaItemUris[key] = uri;
      while (_mediaItemUris.length > _maximumArtworkFiles) {
        final evictedKey = _mediaItemUris.keys.first;
        final evictedUri = _mediaItemUris.remove(evictedKey);
        if (evictedUri != null && !_mediaItemUris.containsValue(evictedUri)) {
          unawaited(_deleteEvictedArtwork(evictedUri));
        }
      }
    }
    return uri;
  }

  static Future<Uri?> _writeMediaItem(Song song, String key) async {
    try {
      final thumbnail = await load(song);
      if (thumbnail == null) return null;
      final filename =
          'namsapp-artwork-${song.id}-${song.fileModifiedMs}-${song.fileSizeBytes}.jpg';
      final file = File('${Directory.systemTemp.path}/$filename');
      if (await file.exists()) {
        await file.setLastModified(DateTime.now());
      } else {
        final tempFile = File(
          '${file.path}.${DateTime.now().microsecondsSinceEpoch}.${_tempFileCounter++}.tmp',
        );
        try {
          await tempFile.writeAsBytes(thumbnail, flush: false);
          await tempFile.rename(file.path);
        } on Object {
          if (await tempFile.exists()) {
            try {
              await tempFile.delete();
            } on Object catch (_) {}
          }
          rethrow;
        }
      }
      return Uri.file(file.path);
    } finally {
      _pendingMediaItems.remove(key);
    }
  }

  static Future<void> _deleteEvictedArtwork(Uri uri) async {
    try {
      await File.fromUri(uri).delete();
    } on FileSystemException catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'artwork cache',
          context: ErrorDescription('while deleting evicted temporary artwork'),
        ),
      );
    }
  }

  static Future<void> _cleanupTemporaryArtwork() {
    final cleanup = (_cleanupFuture ?? Future<void>.value())
        .then((_) => _performTemporaryArtworkCleanup());
    _cleanupFuture = cleanup;
    return cleanup;
  }

  static Future<void> _performTemporaryArtworkCleanup() async {
    final directory = Directory.systemTemp;
    if (!await directory.exists()) return;
    final artworkFiles = <File>[];
    final staleTempFiles = <File>[];
    final jpgPattern = RegExp(r'^namsapp-artwork-.*\.jpg$');
    final tmpPattern = RegExp(r'^namsapp-artwork-.*\.tmp$');
    await for (final entry in directory.list()) {
      if (entry is! File) continue;
      final name = entry.uri.pathSegments.last;
      if (jpgPattern.hasMatch(name)) {
        artworkFiles.add(entry);
      } else if (tmpPattern.hasMatch(name)) {
        staleTempFiles.add(entry);
      }
    }
    for (final tempFile in staleTempFiles) {
      if (await tempFile.exists()) {
        try {
          await tempFile.delete();
        } on FileSystemException catch (_) {}
      }
    }
    if (artworkFiles.length <= _maximumArtworkFiles) return;
    final modifiedTimes = await Future.wait(
      artworkFiles
          .map((file) async => MapEntry(file, (await file.stat()).modified)),
    );
    modifiedTimes.sort((a, b) => a.value.compareTo(b.value));
    for (final entry
        in modifiedTimes.take(artworkFiles.length - _maximumArtworkFiles)) {
      if (await entry.key.exists()) await entry.key.delete();
    }
  }

  static Future<Uint8List?> _load(String key, Song song) async {
    try {
      final thumbnail = await _decodeLimiter.withPermit(
        () => Isolate.run(() => _createThumbnail(song.path)),
      );
      if (thumbnail == null || thumbnail.length > _maximumThumbnailBytes) {
        return thumbnail;
      }
      _thumbnails.put(key, thumbnail);
      return thumbnail;
    } finally {
      _pending.remove(key);
    }
  }
}

Uint8List? _createThumbnail(String path) {
  final metadata = readMetadata(File(path), getImage: true);
  if (metadata.pictures.isEmpty) return null;
  final picture = metadata.pictures.firstWhere(
    (item) => item.pictureType == PictureType.coverFront,
    orElse: () => metadata.pictures.first,
  );
  final bytes = picture.bytes;
  final isJpeg = bytes.length > 2 && bytes[0] == 0xff && bytes[1] == 0xd8;
  final img.Image? decoded;
  if (isJpeg) {
    final info = img.JpegDecoder().startDecode(bytes);
    final minDim = info == null ? 0 : math.min(info.width, info.height);
    final scale = minDim >= 1024 ? 4 : (minDim >= 512 ? 2 : 1);
    decoded = img.decodeJpg(bytes, scale: scale);
  } else {
    decoded = img.decodeImage(bytes);
  }
  if (decoded == null) return null;
  final thumbnail = (decoded.width > 256 || decoded.height > 256)
      ? img.copyResize(
          decoded,
          width: 256,
          height: 256,
          maintainAspect: true,
          backgroundColor: img.ColorRgba8(0, 0, 0, 0),
        )
      : decoded;
  return Uint8List.fromList(img.encodeJpg(thumbnail, quality: 78));
}
