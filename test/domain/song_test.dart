import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:eight_d_pulse_player/domain/song_spatial_preset.dart';
import 'package:eight_d_pulse_player/domain/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';

Song _song({
  int playCount = 10,
  List<String> moods = const ['Chill', 'Workout'],
  Map<String, int> offsets = const {},
}) =>
    Song(
      id: 1,
      title: 'Song',
      artist: 'Artist',
      album: 'Album',
      durationMs: 60000,
      path: '/music/song.mp3',
      playCount: playCount,
      moodTags: moods,
      addedDate: 0,
      tagOffsets: offsets,
    );

void main() {
  test('uses global play count for an unscoped query', () {
    expect(_song(offsets: const {'Chill': -8}).effectivePlayCount(), 10);
  });

  test('uses the tag offset with case-insensitive tag matching', () {
    expect(
      _song(offsets: const {'cHiLl': -8}).effectivePlayCount({'CHILL'}),
      2,
    );
  });

  test('uses the minimum effective count across a tag union', () {
    expect(
      _song(offsets: const {'Chill': 4, 'Workout': -3})
          .effectivePlayCount({'Chill', 'Workout'}),
      7,
    );
  });

  test('falls back to global count when no requested tag matches', () {
    expect(
      _song(offsets: const {'Chill': -8}).effectivePlayCount({'Other'}),
      10,
    );
  });

  test('copyWith preserves tag offsets when play count changes', () {
    final song = _song(offsets: const {'Chill': -8});
    final updated = song.copyWith(playCount: 11);

    expect(updated.tagOffsets, song.tagOffsets);
    expect(updated.effectivePlayCount({'Chill'}), 3);
  });

  test('serializes tag offsets through database maps', () {
    final song = _song(offsets: const {'Chill': -8});
    final restored = Song.fromMap(song.toDatabaseMap());

    expect(restored.tagOffsets, {'Chill': -8});
  });

  test('serializes and explicitly clears song spatial preset', () {
    final preset = SongSpatialPreset.fromSettings(
      const AppSettings(eightDEnabled: true),
      eightDEnabled: true,
      liveSpaceEnabled: false,
    );
    final song = _song().copyWith(spatialPreset: preset);
    final restored = Song.fromMap(song.toDatabaseMap());

    expect(restored.spatialPreset, preset);
    expect(restored.hasSpatialPreset, isTrue);
    expect(restored.copyWith(clearSpatialPreset: true).spatialPreset, isNull);
  });
}
