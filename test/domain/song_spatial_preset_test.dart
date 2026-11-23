import 'package:eight_d_pulse_player/domain/app_settings.dart';
import 'package:eight_d_pulse_player/domain/song_spatial_preset.dart';
import 'package:eight_d_pulse_player/domain/spatial_audio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('round trips every spatial setting by value', () {
    final settings = const AppSettings(
      outputProfile: OutputProfile.car,
      carSeatPosition: CarSeatPosition.driver,
      spatialPattern: SpatialPattern.figureEight,
      orbitSpeedSeconds: 18,
      orbitRadius: 1.3,
      spatialDepth: 0.6,
      panWidth: 0.4,
      warmth: 1.2,
      liveSpacePreset: LiveSpaceRoomPreset.underwater,
      liveSpaceTone: LiveSpaceTonePreset.bassBoost,
      liveSpaceWidth: 0.8,
      liveSpaceDepth: 0.7,
      liveSpaceSpeed: 1.1,
      liveSpacePreservePitch: true,
    );
    final preset = SongSpatialPreset.fromSettings(
      settings,
      eightDEnabled: false,
      liveSpaceEnabled: true,
    );
    final restored = SongSpatialPreset.fromJson(preset.toJson());

    expect(restored, preset);
    expect(restored.hashCode, preset.hashCode);
    expect(restored.applyTo(const AppSettings()).liveSpaceSpeed, 1.1);
    expect(
      restored.matches(
        settings,
        eightDEnabled: false,
        liveSpaceEnabled: true,
      ),
      isTrue,
    );
  });

  test('falls back for absent or unknown values and keeps modes exclusive', () {
    final preset = SongSpatialPreset.fromJson({
      'eightDEnabled': true,
      'liveSpaceEnabled': true,
      'outputProfile': 'future-device',
      'spatialPattern': 'future-pattern',
    });

    expect(preset.eightDEnabled, isTrue);
    expect(preset.liveSpaceEnabled, isFalse);
    expect(preset.outputProfile, OutputProfile.auto);
    expect(preset.spatialPattern, SpatialPattern.orbit);
    expect(preset.liveSpacePreset, LiveSpaceRoomPreset.liveHall);
  });

  test('normalizes segments and resolves pitch and speed automation', () {
    final first = SongSpatialSegment(
      startMs: 0,
      endMs: 30000,
      pitchSemitones: 2,
      playbackSpeed: 0.8,
      eightDEnabled: true,
      liveSpaceEnabled: true,
    );
    final second = SongSpatialSegment(
      startMs: 20000,
      pitchSemitones: -3,
      playbackSpeed: 1.2,
      liveSpaceEnabled: true,
      liveSpacePreservePitch: true,
    );
    final preset = SongSpatialPreset.fromSettings(
      const AppSettings(),
      eightDEnabled: false,
      liveSpaceEnabled: false,
    ).copyWith(segments: [second, first]);

    expect(preset.segments, [first.copyWith(endMs: 20000), second]);
    expect(preset.segmentAt(19999)?.pitchSemitones, 2);
    expect(preset.segmentAt(20000)?.pitchSemitones, -3);
    expect(preset.segmentAt(100000), second);
    expect(first.liveSpaceEnabled, isFalse);
    expect(first.pitchMultiplier, closeTo(1.122462, 0.00001));
    expect(preset.hasPitchAutomation, isTrue);
    expect(SongSpatialPreset.fromJson(preset.toJson()), preset);
    expect(
        SongSpatialPreset.fromJson(preset.toJson()).hashCode, preset.hashCode);
  });

  test('retains v11 JSON defaults for newly introduced fields', () {
    final legacy = SongSpatialPreset.fromJson({
      'eightDEnabled': false,
      'liveSpaceEnabled': false,
      'outputProfile': 'auto',
    });

    expect(legacy.pitchSemitones, 0);
    expect(legacy.playbackSpeed, 1);
    expect(legacy.segments, isEmpty);
  });
}
