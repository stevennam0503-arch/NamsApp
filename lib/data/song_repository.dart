import 'dart:convert';

import '../core/app_constants.dart';
import '../domain/app_settings.dart';
import '../domain/least_played_rules.dart';
import '../domain/song.dart';
import '../domain/song_spatial_preset.dart';
import '../domain/tag_item.dart';
import '../domain/player_state.dart';
import '../domain/repeat_mode.dart';
import '../domain/scan_result.dart';
import '../domain/spatial_audio.dart';
import '../domain/user_playlist.dart';
import 'media_scanner.dart';
import 'song_database.dart';

class SongRepository {
  SongRepository(this._database, this._scanner);

  final SongDatabase _database;
  final MediaScanner _scanner;

  Future<List<Song>> loadSongs() => _database.getSongs();

  Future<List<Song>> loadSongsByIds(Set<int> songIds) =>
      _database.getSongsByIds(songIds);

  Future<ScanResult> scanAndSynchronize({
    List<String>? directories,
    List<String> excludedDirectories = const [],
    int minimumDurationMs = 30000,
  }) async {
    final cachedSongs = await _database.getSongs();
    final scanned = await _scanner.scan(
      directories: directories,
      excludedDirectories: excludedDirectories,
      minimumDurationMs: minimumDurationMs,
      indexedFiles: await _database.getIndexedFileMetadata(),
      cachedSongs: cachedSongs,
    );
    if (cachedSongs.isNotEmpty && scanned.songs.isEmpty) {
      return ScanResult(
        songs: cachedSongs,
        errors: [
          ...scanned.errors,
          'Scan returned no audio files; kept existing library and play counts intact.',
        ],
      );
    }
    await _database.synchronize(scanned.songs);
    await _database.synchronizeFileMetadata(scanned.songs);
    return ScanResult(
        songs: await _database.getSongs(), errors: scanned.errors);
  }

  Future<void> setLeastPlayedException(Song song, bool enabled) =>
      _database.setLeastPlayedException(song.id, enabled);

  Future<void> setSongSpatialPreset(int songId, SongSpatialPreset? preset) =>
      _database.setSongSpatialPreset(songId, preset);

  Future<void> setLeastPlayedExceptions(Set<int> ids, bool enabled) =>
      _database.setLeastPlayedExceptions(ids, enabled);

  Future<void> setMoods(Song song, List<String> moods) =>
      _database.setMoods(song.id, moods);

  Future<List<TagItem>> loadTags() => _database.getTags();

  Future<int> createTag(String name) => _database.createTag(name);

  Future<void> renameTag(int id, String name) => _database.renameTag(id, name);

  Future<int> deleteTag(int id) => _database.deleteTag(id);

  Future<void> setSongTags(int songId, Set<int> tagIds) =>
      _database.setSongTags(songId, tagIds);

  Future<void> addTagsToSongs(Set<int> songIds, Set<int> tagIds) =>
      _database.addTagsToSongs(songIds, tagIds);

  Future<void> removeTagsFromSongs(Set<int> songIds, Set<int> tagIds) =>
      _database.removeTagsFromSongs(songIds, tagIds);

  Future<int?> incrementPlayCount(Song song) =>
      _database.incrementPlayCount(song.id);

  Future<void> setPlayCounts(
    Map<int, int> playCounts, {
    bool preserveTagEffectiveCounts = false,
  }) =>
      _database.setPlayCounts(
        playCounts,
        preserveTagEffectiveCounts: preserveTagEffectiveCounts,
      );

  Future<void> setSongTagOffsets(
    Map<int, Map<String, int>> offsetsBySong,
  ) =>
      _database.setSongTagOffsets(offsetsBySong);

  Future<void> deleteSong(Song song) => _database.deleteSongByPath(song.path);

  Future<bool> hasAudioPermission() => _scanner.hasAudioPermission();

  Future<PlayerState?> loadPlayerState() => _database.getPlayerState();

  Future<void> savePlayerState(PlayerState state) =>
      _database.savePlayerState(state);

  Future<List<UserPlaylist>> loadPlaylists() => _database.getPlaylists();

  Future<int> createPlaylist(String name) => _database.createPlaylist(name);

  Future<void> renamePlaylist(int id, String name) =>
      _database.renamePlaylist(id, name);

  Future<void> deletePlaylist(int id) => _database.deletePlaylist(id);

  Future<void> setPlaylistSongs(int id, List<Song> songs) =>
      _database.setPlaylistSongs(id, songs);

  Future<List<Map<String, Object?>>> loadListenStatistics() =>
      _database.getListenStatistics();

  Future<List<Map<String, Object?>>> loadDailyListenStatistics() =>
      _database.getDailyListenStatistics();

  Future<void> recordListen(int songId, Duration duration) =>
      _database.recordListen(songId, duration);

  Future<AppSettings> loadSettings() async {
    final values = await _database.getSettings();
    final storedOrbitSpeed = int.tryParse(values['orbit_speed_seconds'] ?? '');
    var orbitSpeedSeconds = storedOrbitSpeed ?? spatialAudioRotationSeconds;
    if (values['spatial_rotation_default_v7_migrated'] != 'true') {
      if (storedOrbitSpeed == 8 || storedOrbitSpeed == 10) {
        orbitSpeedSeconds = spatialAudioRotationSeconds;
        await _database.saveSettings({
          'orbit_speed_seconds': orbitSpeedSeconds.toString(),
          'spatial_rotation_default_v7_migrated': 'true',
        });
      } else {
        await _database.saveSettings({
          'spatial_rotation_default_v7_migrated': 'true',
        });
      }
    }

    List<String> decodePaths(String key) =>
        (jsonDecode(values[key] ?? '[]') as List<dynamic>).cast<String>();
    Map<String, String> decodeDeviceMap(String key) {
      final raw = values[key] ?? '{}';
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      return decoded
          .map((key, value) => MapEntry(key.toString(), value.toString()));
    }

    final themeName = values['theme'] ?? 'system';
    final matchingThemes = ThemePreference.values
        .where((preference) => preference.name == themeName);
    final theme =
        matchingThemes.isEmpty ? ThemePreference.system : matchingThemes.first;
    final matchingRepeatModes =
        RepeatMode.values.where((mode) => mode.name == values['repeat_mode']);
    final storedRepeatMode =
        matchingRepeatModes.isEmpty ? null : matchingRepeatModes.first;
    final outputProfileName = values['output_profile'] ?? 'auto';
    final profile = OutputProfile.values.firstWhere(
      (value) => value.name == outputProfileName,
      orElse: () => OutputProfile.auto,
    );
    final spatialPatternName = values['spatial_pattern'] ?? 'orbit';
    final pattern = SpatialPattern.values.firstWhere(
      (value) => value.name == spatialPatternName,
      orElse: () => SpatialPattern.orbit,
    );
    final seatName = values['car_seat_position'] ?? 'center';
    final seat = CarSeatPosition.values.firstWhere(
      (value) => value.name == seatName,
      orElse: () => CarSeatPosition.center,
    );
    final liveSpacePresetName =
        values['live_space_preset'] ?? LiveSpaceRoomPreset.liveHall.name;
    final liveSpacePreset = LiveSpaceRoomPreset.values.firstWhere(
      (value) => value.name == liveSpacePresetName,
      orElse: () => LiveSpaceRoomPreset.liveHall,
    );
    final liveSpaceToneName =
        values['live_space_tone'] ?? LiveSpaceTonePreset.balanced.name;
    final liveSpaceTone = LiveSpaceTonePreset.values.firstWhere(
      (value) => value.name == liveSpaceToneName,
      orElse: () => LiveSpaceTonePreset.balanced,
    );
    final depthValue = double.tryParse(
            values['spatial_depth'] ?? values['orbit_radius'] ?? '') ??
        1.0;
    final liveSpaceSpeed =
        ((double.tryParse(values['live_space_speed'] ?? '') ?? 1.0)
                        .clamp(liveSpaceMinSpeed, liveSpaceMaxSpeed) *
                    100)
                .roundToDouble() /
            100;
    final storedMaxGap =
        int.tryParse(values['least_played_max_gap'] ?? '') ?? leastPlayedMaxGap;
    final clampedMaxGap =
        storedMaxGap.clamp(minLeastPlayedMaxGap, maxLeastPlayedMaxGap).toInt();
    return AppSettings(
      minimumDurationSeconds:
          int.tryParse(values['minimum_duration_seconds'] ?? '') ?? 30,
      leastPlayedMaxGap: clampedMaxGap,
      scanDirectories: decodePaths('scan_directories'),
      excludedDirectories: decodePaths('excluded_directories'),
      languageCode: values['language'] ?? 'system',
      themePreference: theme,
      eightDEnabled: values['eight_d_enabled'] == 'true',
      liveSpaceEnabled: values['live_space_enabled'] == 'true',
      orbitSpeedSeconds: orbitSpeedSeconds,
      orbitRadius: double.tryParse(values['orbit_radius'] ?? '') ?? depthValue,
      spatialDepth: depthValue,
      crossfadeSeconds: int.tryParse(values['crossfade_seconds'] ?? '') ?? 0,
      repeatMode: storedRepeatMode == RepeatMode.forever
          ? RepeatMode.forever
          : RepeatMode.off,
      animatedBackgroundEnabled:
          values['animated_background_enabled'] != 'false',
      outputProfile: profile,
      spatialPattern: pattern,
      panWidth: double.tryParse(values['pan_width'] ?? '') ?? 0.85,
      liveSpaceWidth: double.tryParse(values['live_space_width'] ?? '') ??
          defaultLiveSpaceWidth,
      liveSpaceDepth: double.tryParse(values['live_space_depth'] ?? '') ??
          defaultLiveSpaceDepth,
      liveSpacePreset: liveSpacePreset,
      liveSpaceTone: liveSpaceTone,
      liveSpaceSpeed: liveSpaceSpeed,
      liveSpacePreservePitch: values['live_space_preserve_pitch'] == 'true',
      warmth:
          double.tryParse(values['warmth'] ?? values['warmth_db'] ?? '') ?? 0,
      carSeatPosition: seat,
      autoSuggestProfile: values['auto_suggest_profile'] == 'true',
      outputProfileByDevice: decodeDeviceMap('output_profile_by_device'),
    );
  }

  Future<void> saveSettings(AppSettings settings) => _database.saveSettings({
        'spatial_rotation_default_v7_migrated': 'true',
        'minimum_duration_seconds': settings.minimumDurationSeconds.toString(),
        'least_played_max_gap': settings.leastPlayedMaxGap.toString(),
        'scan_directories': jsonEncode(settings.scanDirectories),
        'excluded_directories': jsonEncode(settings.excludedDirectories),
        'language': settings.languageCode,
        'theme': settings.themePreference.name,
        'eight_d_enabled': settings.eightDEnabled.toString(),
        'live_space_enabled': settings.liveSpaceEnabled.toString(),
        'orbit_speed_seconds': settings.orbitSpeedSeconds.toString(),
        'orbit_radius': settings.orbitRadius.toString(),
        'spatial_depth': settings.spatialDepth.toString(),
        'crossfade_seconds': settings.crossfadeSeconds.toString(),
        'repeat_mode': settings.repeatMode.name,
        'animated_background_enabled':
            settings.animatedBackgroundEnabled.toString(),
        'output_profile': settings.outputProfile.name,
        'spatial_pattern': settings.spatialPattern.name,
        'pan_width': settings.panWidth.toString(),
        'live_space_width': settings.liveSpaceWidth.toString(),
        'live_space_depth': settings.liveSpaceDepth.toString(),
        'live_space_speed': settings.liveSpaceSpeed.toStringAsFixed(2),
        'live_space_preserve_pitch': settings.liveSpacePreservePitch.toString(),
        'live_space_preset': settings.liveSpacePreset.name,
        'live_space_tone': settings.liveSpaceTone.name,
        'warmth': settings.warmth.toString(),
        'warmth_db': settings.warmth.toString(),
        'car_seat_position': settings.carSeatPosition.name,
        'auto_suggest_profile': settings.autoSuggestProfile.toString(),
        'output_profile_by_device': jsonEncode(settings.outputProfileByDevice),
      });
}
