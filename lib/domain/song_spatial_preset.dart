import 'dart:math';

import 'package:flutter/foundation.dart';

import 'app_settings.dart';
import 'spatial_audio.dart';

@immutable
class SongSpatialSegment {
  SongSpatialSegment({
    required this.startMs,
    int? endMs,
    this.eightDEnabled = false,
    bool liveSpaceEnabled = false,
    double pitchSemitones = 0.0,
    double playbackSpeed = 1.0,
    this.liveSpacePreservePitch = false,
    this.outputProfile = OutputProfile.auto,
    this.carSeatPosition = CarSeatPosition.center,
    this.spatialPattern = SpatialPattern.orbit,
    this.orbitSpeedSeconds = 7,
    this.orbitRadius = 1.0,
    this.spatialDepth = 1.0,
    this.panWidth = 0.85,
    this.warmth = 0.0,
    this.liveSpacePreset = LiveSpaceRoomPreset.liveHall,
    this.liveSpaceTone = LiveSpaceTonePreset.balanced,
    this.liveSpaceWidth = defaultLiveSpaceWidth,
    this.liveSpaceDepth = defaultLiveSpaceDepth,
  })  : endMs = endMs,
        pitchSemitones = _bounded(
          pitchSemitones,
          minimum: -12,
          maximum: 12,
          name: 'pitchSemitones',
        ),
        playbackSpeed = _bounded(
          playbackSpeed,
          minimum: liveSpaceMinSpeed,
          maximum: liveSpaceMaxSpeed,
          name: 'playbackSpeed',
        ),
        liveSpaceEnabled = liveSpaceEnabled && !eightDEnabled {
    if (startMs < 0) throw ArgumentError.value(startMs, 'startMs');
    if (endMs != null && endMs <= startMs) {
      throw ArgumentError.value(endMs, 'endMs');
    }
  }

  final int startMs;
  final int? endMs;
  final bool eightDEnabled;
  final bool liveSpaceEnabled;
  final double pitchSemitones;
  final double playbackSpeed;
  final bool liveSpacePreservePitch;
  final OutputProfile outputProfile;
  final CarSeatPosition carSeatPosition;
  final SpatialPattern spatialPattern;
  final int orbitSpeedSeconds;
  final double orbitRadius;
  final double spatialDepth;
  final double panWidth;
  final double warmth;
  final LiveSpaceRoomPreset liveSpacePreset;
  final LiveSpaceTonePreset liveSpaceTone;
  final double liveSpaceWidth;
  final double liveSpaceDepth;

  double get pitchMultiplier => pow(2.0, pitchSemitones / 12.0).toDouble();

  factory SongSpatialSegment.fromJson(Map<String, Object?> json) {
    const defaults = AppSettings();
    T enumValue<T extends Enum>(List<T> values, Object? raw, T fallback) =>
        values.where((value) => value.name == raw).firstOrNull ?? fallback;
    double decimal(Object? value, double fallback) =>
        value is num && value.toDouble().isFinite ? value.toDouble() : fallback;
    int integer(Object? value, int fallback) =>
        value is num ? value.toInt() : fallback;
    final rawStart = integer(json['startMs'], 0);
    final start = rawStart < 0 ? 0 : rawStart;
    final rawEnd = json['endMs'];
    final end = rawEnd is num ? rawEnd.toInt() : null;
    return SongSpatialSegment(
      startMs: start,
      endMs: end != null && end > start ? end : null,
      eightDEnabled: json['eightDEnabled'] is bool
          ? json['eightDEnabled']! as bool
          : false,
      liveSpaceEnabled: json['liveSpaceEnabled'] is bool
          ? json['liveSpaceEnabled']! as bool
          : false,
      pitchSemitones:
          decimal(json['pitchSemitones'], 0).clamp(-12.0, 12.0).toDouble(),
      playbackSpeed: decimal(json['playbackSpeed'], 1.0)
          .clamp(liveSpaceMinSpeed, liveSpaceMaxSpeed)
          .toDouble(),
      liveSpacePreservePitch: json['liveSpacePreservePitch'] is bool
          ? json['liveSpacePreservePitch']! as bool
          : false,
      outputProfile: enumValue(
        OutputProfile.values,
        json['outputProfile'],
        defaults.outputProfile,
      ),
      carSeatPosition: enumValue(
        CarSeatPosition.values,
        json['carSeatPosition'],
        defaults.carSeatPosition,
      ),
      spatialPattern: enumValue(
        SpatialPattern.values,
        json['spatialPattern'],
        defaults.spatialPattern,
      ),
      orbitSpeedSeconds:
          integer(json['orbitSpeedSeconds'], defaults.orbitSpeedSeconds)
              .clamp(1, 120)
              .toInt(),
      orbitRadius: decimal(json['orbitRadius'], defaults.orbitRadius)
          .clamp(0.1, 20.0)
          .toDouble(),
      spatialDepth: decimal(json['spatialDepth'], defaults.spatialDepth)
          .clamp(0.0, 1.0)
          .toDouble(),
      panWidth: decimal(json['panWidth'], defaults.panWidth)
          .clamp(0.0, 1.0)
          .toDouble(),
      warmth:
          decimal(json['warmth'], defaults.warmth).clamp(-3.0, 3.0).toDouble(),
      liveSpacePreset: enumValue(
        LiveSpaceRoomPreset.values,
        json['liveSpacePreset'],
        defaults.liveSpacePreset,
      ),
      liveSpaceTone: enumValue(
        LiveSpaceTonePreset.values,
        json['liveSpaceTone'],
        defaults.liveSpaceTone,
      ),
      liveSpaceWidth: decimal(json['liveSpaceWidth'], defaults.liveSpaceWidth)
          .clamp(0.0, 1.0)
          .toDouble(),
      liveSpaceDepth: decimal(json['liveSpaceDepth'], defaults.liveSpaceDepth)
          .clamp(0.0, 1.0)
          .toDouble(),
    );
  }

  SongSpatialSegment copyWith({
    int? startMs,
    int? endMs,
    bool clearEndMs = false,
    bool? eightDEnabled,
    bool? liveSpaceEnabled,
    double? pitchSemitones,
    double? playbackSpeed,
    bool? liveSpacePreservePitch,
    OutputProfile? outputProfile,
    CarSeatPosition? carSeatPosition,
    SpatialPattern? spatialPattern,
    int? orbitSpeedSeconds,
    double? orbitRadius,
    double? spatialDepth,
    double? panWidth,
    double? warmth,
    LiveSpaceRoomPreset? liveSpacePreset,
    LiveSpaceTonePreset? liveSpaceTone,
    double? liveSpaceWidth,
    double? liveSpaceDepth,
  }) =>
      SongSpatialSegment(
        startMs: startMs ?? this.startMs,
        endMs: clearEndMs ? null : endMs ?? this.endMs,
        eightDEnabled: eightDEnabled ?? this.eightDEnabled,
        liveSpaceEnabled: liveSpaceEnabled ?? this.liveSpaceEnabled,
        pitchSemitones: pitchSemitones ?? this.pitchSemitones,
        playbackSpeed: playbackSpeed ?? this.playbackSpeed,
        liveSpacePreservePitch:
            liveSpacePreservePitch ?? this.liveSpacePreservePitch,
        outputProfile: outputProfile ?? this.outputProfile,
        carSeatPosition: carSeatPosition ?? this.carSeatPosition,
        spatialPattern: spatialPattern ?? this.spatialPattern,
        orbitSpeedSeconds: orbitSpeedSeconds ?? this.orbitSpeedSeconds,
        orbitRadius: orbitRadius ?? this.orbitRadius,
        spatialDepth: spatialDepth ?? this.spatialDepth,
        panWidth: panWidth ?? this.panWidth,
        warmth: warmth ?? this.warmth,
        liveSpacePreset: liveSpacePreset ?? this.liveSpacePreset,
        liveSpaceTone: liveSpaceTone ?? this.liveSpaceTone,
        liveSpaceWidth: liveSpaceWidth ?? this.liveSpaceWidth,
        liveSpaceDepth: liveSpaceDepth ?? this.liveSpaceDepth,
      );

  Map<String, Object?> toJson() => {
        'startMs': startMs,
        'endMs': endMs,
        'eightDEnabled': eightDEnabled,
        'liveSpaceEnabled': liveSpaceEnabled,
        'pitchSemitones': pitchSemitones,
        'playbackSpeed': playbackSpeed,
        'liveSpacePreservePitch': liveSpacePreservePitch,
        'outputProfile': outputProfile.name,
        'carSeatPosition': carSeatPosition.name,
        'spatialPattern': spatialPattern.name,
        'orbitSpeedSeconds': orbitSpeedSeconds,
        'orbitRadius': orbitRadius,
        'spatialDepth': spatialDepth,
        'panWidth': panWidth,
        'warmth': warmth,
        'liveSpacePreset': liveSpacePreset.name,
        'liveSpaceTone': liveSpaceTone.name,
        'liveSpaceWidth': liveSpaceWidth,
        'liveSpaceDepth': liveSpaceDepth,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SongSpatialSegment &&
          startMs == other.startMs &&
          endMs == other.endMs &&
          eightDEnabled == other.eightDEnabled &&
          liveSpaceEnabled == other.liveSpaceEnabled &&
          pitchSemitones == other.pitchSemitones &&
          playbackSpeed == other.playbackSpeed &&
          liveSpacePreservePitch == other.liveSpacePreservePitch &&
          outputProfile == other.outputProfile &&
          carSeatPosition == other.carSeatPosition &&
          spatialPattern == other.spatialPattern &&
          orbitSpeedSeconds == other.orbitSpeedSeconds &&
          orbitRadius == other.orbitRadius &&
          spatialDepth == other.spatialDepth &&
          panWidth == other.panWidth &&
          warmth == other.warmth &&
          liveSpacePreset == other.liveSpacePreset &&
          liveSpaceTone == other.liveSpaceTone &&
          liveSpaceWidth == other.liveSpaceWidth &&
          liveSpaceDepth == other.liveSpaceDepth;

  @override
  int get hashCode => Object.hashAll([
        startMs,
        endMs,
        eightDEnabled,
        liveSpaceEnabled,
        pitchSemitones,
        playbackSpeed,
        liveSpacePreservePitch,
        outputProfile,
        carSeatPosition,
        spatialPattern,
        orbitSpeedSeconds,
        orbitRadius,
        spatialDepth,
        panWidth,
        warmth,
        liveSpacePreset,
        liveSpaceTone,
        liveSpaceWidth,
        liveSpaceDepth,
      ]);
}

@immutable
class SongSpatialPreset {
  SongSpatialPreset({
    required bool eightDEnabled,
    required bool liveSpaceEnabled,
    required this.outputProfile,
    required this.carSeatPosition,
    required this.spatialPattern,
    required this.orbitSpeedSeconds,
    required this.orbitRadius,
    required this.spatialDepth,
    required this.panWidth,
    required this.warmth,
    required this.liveSpacePreset,
    required this.liveSpaceTone,
    required this.liveSpaceWidth,
    required this.liveSpaceDepth,
    required this.liveSpaceSpeed,
    required this.liveSpacePreservePitch,
    double pitchSemitones = 0.0,
    double playbackSpeed = 1.0,
    List<SongSpatialSegment> segments = const [],
  })  : eightDEnabled = eightDEnabled,
        liveSpaceEnabled = liveSpaceEnabled && !eightDEnabled,
        pitchSemitones = _bounded(
          pitchSemitones,
          minimum: -12,
          maximum: 12,
          name: 'pitchSemitones',
        ),
        playbackSpeed = _bounded(
          playbackSpeed,
          minimum: liveSpaceMinSpeed,
          maximum: liveSpaceMaxSpeed,
          name: 'playbackSpeed',
        ),
        segments = List.unmodifiable(_normalizeSegments(segments));

  final bool eightDEnabled;
  final bool liveSpaceEnabled;
  final OutputProfile outputProfile;
  final CarSeatPosition carSeatPosition;
  final SpatialPattern spatialPattern;
  final int orbitSpeedSeconds;
  final double orbitRadius;
  final double spatialDepth;
  final double panWidth;
  final double warmth;
  final LiveSpaceRoomPreset liveSpacePreset;
  final LiveSpaceTonePreset liveSpaceTone;
  final double liveSpaceWidth;
  final double liveSpaceDepth;
  final double liveSpaceSpeed;
  final bool liveSpacePreservePitch;
  final double pitchSemitones;
  final double playbackSpeed;
  final List<SongSpatialSegment> segments;

  bool get hasPitchAutomation =>
      pitchSemitones.abs() >= 0.01 ||
      (liveSpacePreservePitch && (playbackSpeed - 1.0).abs() >= 0.01) ||
      segments.any(
        (segment) =>
            segment.pitchSemitones.abs() >= 0.01 ||
            (segment.liveSpacePreservePitch &&
                (segment.playbackSpeed - 1.0).abs() >= 0.01),
      );

  SongSpatialSegment? segmentAt(int positionMs) {
    for (var index = segments.length - 1; index >= 0; index--) {
      final segment = segments[index];
      if (segment.startMs <= positionMs &&
          (segment.endMs == null || positionMs < segment.endMs!)) {
        return segment;
      }
    }
    return null;
  }

  factory SongSpatialPreset.fromSettings(
    AppSettings settings, {
    required bool eightDEnabled,
    required bool liveSpaceEnabled,
  }) =>
      SongSpatialPreset(
        eightDEnabled: eightDEnabled,
        liveSpaceEnabled: liveSpaceEnabled,
        outputProfile: settings.outputProfile,
        carSeatPosition: settings.carSeatPosition,
        spatialPattern: settings.spatialPattern,
        orbitSpeedSeconds: settings.orbitSpeedSeconds,
        orbitRadius: settings.orbitRadius,
        spatialDepth: settings.spatialDepth,
        panWidth: settings.panWidth,
        warmth: settings.warmth,
        liveSpacePreset: settings.liveSpacePreset,
        liveSpaceTone: settings.liveSpaceTone,
        liveSpaceWidth: settings.liveSpaceWidth,
        liveSpaceDepth: settings.liveSpaceDepth,
        liveSpaceSpeed: settings.liveSpaceSpeed,
        liveSpacePreservePitch: settings.liveSpacePreservePitch,
      );

  factory SongSpatialPreset.fromJson(Map<String, Object?> json) {
    const defaults = AppSettings();
    T enumValue<T extends Enum>(List<T> values, Object? raw, T fallback) =>
        values.where((value) => value.name == raw).firstOrNull ?? fallback;
    double decimal(Object? value, double fallback) =>
        value is num && value.toDouble().isFinite ? value.toDouble() : fallback;
    int integer(Object? value, int fallback) =>
        value is num ? value.toInt() : fallback;

    final eightDEnabled = json['eightDEnabled'] is bool
        ? json['eightDEnabled']! as bool
        : defaults.eightDEnabled;
    final liveSpaceEnabled = json['liveSpaceEnabled'] is bool
        ? json['liveSpaceEnabled']! as bool
        : defaults.liveSpaceEnabled;
    final liveSpaceSpeed = decimal(
      json['liveSpaceSpeed'],
      defaults.liveSpaceSpeed,
    ).clamp(liveSpaceMinSpeed, liveSpaceMaxSpeed).toDouble();
    final rawSegments = json['segments'];
    final segments = rawSegments is List
        ? rawSegments
            .whereType<Map>()
            .map(
              (segment) => SongSpatialSegment.fromJson(
                segment.map((key, value) => MapEntry(key.toString(), value)),
              ),
            )
            .toList()
        : const <SongSpatialSegment>[];
    return SongSpatialPreset(
      eightDEnabled: eightDEnabled,
      liveSpaceEnabled: liveSpaceEnabled,
      outputProfile: enumValue(
        OutputProfile.values,
        json['outputProfile'],
        defaults.outputProfile,
      ),
      carSeatPosition: enumValue(
        CarSeatPosition.values,
        json['carSeatPosition'],
        defaults.carSeatPosition,
      ),
      spatialPattern: enumValue(
        SpatialPattern.values,
        json['spatialPattern'],
        defaults.spatialPattern,
      ),
      orbitSpeedSeconds: integer(
        json['orbitSpeedSeconds'],
        defaults.orbitSpeedSeconds,
      ).clamp(1, 120),
      orbitRadius: decimal(json['orbitRadius'], defaults.orbitRadius)
          .clamp(0.1, 20.0)
          .toDouble(),
      spatialDepth: decimal(json['spatialDepth'], defaults.spatialDepth)
          .clamp(0.0, 1.0)
          .toDouble(),
      panWidth: decimal(json['panWidth'], defaults.panWidth)
          .clamp(0.0, 1.0)
          .toDouble(),
      warmth:
          decimal(json['warmth'], defaults.warmth).clamp(-3.0, 3.0).toDouble(),
      liveSpacePreset: enumValue(
        LiveSpaceRoomPreset.values,
        json['liveSpacePreset'],
        defaults.liveSpacePreset,
      ),
      liveSpaceTone: enumValue(
        LiveSpaceTonePreset.values,
        json['liveSpaceTone'],
        defaults.liveSpaceTone,
      ),
      liveSpaceWidth: decimal(
        json['liveSpaceWidth'],
        defaults.liveSpaceWidth,
      ).clamp(0.0, 1.0).toDouble(),
      liveSpaceDepth: decimal(
        json['liveSpaceDepth'],
        defaults.liveSpaceDepth,
      ).clamp(0.0, 1.0).toDouble(),
      liveSpaceSpeed: liveSpaceSpeed,
      liveSpacePreservePitch: json['liveSpacePreservePitch'] is bool
          ? json['liveSpacePreservePitch']! as bool
          : defaults.liveSpacePreservePitch,
      pitchSemitones:
          decimal(json['pitchSemitones'], 0).clamp(-12.0, 12.0).toDouble(),
      playbackSpeed: decimal(
        json['playbackSpeed'],
        liveSpaceEnabled ? liveSpaceSpeed : 1.0,
      ).clamp(liveSpaceMinSpeed, liveSpaceMaxSpeed).toDouble(),
      segments: segments,
    );
  }

  SongSpatialPreset copyWith({
    bool? eightDEnabled,
    bool? liveSpaceEnabled,
    OutputProfile? outputProfile,
    CarSeatPosition? carSeatPosition,
    SpatialPattern? spatialPattern,
    int? orbitSpeedSeconds,
    double? orbitRadius,
    double? spatialDepth,
    double? panWidth,
    double? warmth,
    LiveSpaceRoomPreset? liveSpacePreset,
    LiveSpaceTonePreset? liveSpaceTone,
    double? liveSpaceWidth,
    double? liveSpaceDepth,
    double? liveSpaceSpeed,
    bool? liveSpacePreservePitch,
    double? pitchSemitones,
    double? playbackSpeed,
    List<SongSpatialSegment>? segments,
  }) =>
      SongSpatialPreset(
        eightDEnabled: eightDEnabled ?? this.eightDEnabled,
        liveSpaceEnabled: liveSpaceEnabled ?? this.liveSpaceEnabled,
        outputProfile: outputProfile ?? this.outputProfile,
        carSeatPosition: carSeatPosition ?? this.carSeatPosition,
        spatialPattern: spatialPattern ?? this.spatialPattern,
        orbitSpeedSeconds: orbitSpeedSeconds ?? this.orbitSpeedSeconds,
        orbitRadius: orbitRadius ?? this.orbitRadius,
        spatialDepth: spatialDepth ?? this.spatialDepth,
        panWidth: panWidth ?? this.panWidth,
        warmth: warmth ?? this.warmth,
        liveSpacePreset: liveSpacePreset ?? this.liveSpacePreset,
        liveSpaceTone: liveSpaceTone ?? this.liveSpaceTone,
        liveSpaceWidth: liveSpaceWidth ?? this.liveSpaceWidth,
        liveSpaceDepth: liveSpaceDepth ?? this.liveSpaceDepth,
        liveSpaceSpeed: liveSpaceSpeed ?? this.liveSpaceSpeed,
        liveSpacePreservePitch:
            liveSpacePreservePitch ?? this.liveSpacePreservePitch,
        pitchSemitones: pitchSemitones ?? this.pitchSemitones,
        playbackSpeed: playbackSpeed ?? this.playbackSpeed,
        segments: segments ?? this.segments,
      );

  AppSettings applyTo(AppSettings base) => base.copyWith(
        eightDEnabled: eightDEnabled,
        liveSpaceEnabled: liveSpaceEnabled,
        outputProfile: outputProfile,
        carSeatPosition: carSeatPosition,
        spatialPattern: spatialPattern,
        orbitSpeedSeconds: orbitSpeedSeconds,
        orbitRadius: orbitRadius,
        spatialDepth: spatialDepth,
        panWidth: panWidth,
        warmth: warmth,
        liveSpacePreset: liveSpacePreset,
        liveSpaceTone: liveSpaceTone,
        liveSpaceWidth: liveSpaceWidth,
        liveSpaceDepth: liveSpaceDepth,
        liveSpaceSpeed: liveSpaceSpeed,
        liveSpacePreservePitch: liveSpacePreservePitch,
      );

  Map<String, Object?> toJson() => {
        'eightDEnabled': eightDEnabled,
        'liveSpaceEnabled': liveSpaceEnabled,
        'outputProfile': outputProfile.name,
        'carSeatPosition': carSeatPosition.name,
        'spatialPattern': spatialPattern.name,
        'orbitSpeedSeconds': orbitSpeedSeconds,
        'orbitRadius': orbitRadius,
        'spatialDepth': spatialDepth,
        'panWidth': panWidth,
        'warmth': warmth,
        'liveSpacePreset': liveSpacePreset.name,
        'liveSpaceTone': liveSpaceTone.name,
        'liveSpaceWidth': liveSpaceWidth,
        'liveSpaceDepth': liveSpaceDepth,
        'liveSpaceSpeed': liveSpaceSpeed,
        'liveSpacePreservePitch': liveSpacePreservePitch,
        'pitchSemitones': pitchSemitones,
        'playbackSpeed': playbackSpeed,
        'segments': segments.map((segment) => segment.toJson()).toList(),
      };

  bool matches(
    AppSettings settings, {
    required bool eightDEnabled,
    required bool liveSpaceEnabled,
  }) =>
      this ==
      SongSpatialPreset.fromSettings(
        settings,
        eightDEnabled: eightDEnabled,
        liveSpaceEnabled: liveSpaceEnabled,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SongSpatialPreset &&
          eightDEnabled == other.eightDEnabled &&
          liveSpaceEnabled == other.liveSpaceEnabled &&
          outputProfile == other.outputProfile &&
          carSeatPosition == other.carSeatPosition &&
          spatialPattern == other.spatialPattern &&
          orbitSpeedSeconds == other.orbitSpeedSeconds &&
          orbitRadius == other.orbitRadius &&
          spatialDepth == other.spatialDepth &&
          panWidth == other.panWidth &&
          warmth == other.warmth &&
          liveSpacePreset == other.liveSpacePreset &&
          liveSpaceTone == other.liveSpaceTone &&
          liveSpaceWidth == other.liveSpaceWidth &&
          liveSpaceDepth == other.liveSpaceDepth &&
          liveSpaceSpeed == other.liveSpaceSpeed &&
          liveSpacePreservePitch == other.liveSpacePreservePitch &&
          pitchSemitones == other.pitchSemitones &&
          playbackSpeed == other.playbackSpeed &&
          listEquals(segments, other.segments);

  @override
  int get hashCode => Object.hash(
        eightDEnabled,
        liveSpaceEnabled,
        outputProfile,
        carSeatPosition,
        spatialPattern,
        orbitSpeedSeconds,
        orbitRadius,
        spatialDepth,
        panWidth,
        warmth,
        liveSpacePreset,
        liveSpaceTone,
        liveSpaceWidth,
        liveSpaceDepth,
        liveSpaceSpeed,
        liveSpacePreservePitch,
        pitchSemitones,
        playbackSpeed,
        Object.hashAll(segments),
      );
}

double _bounded(
  double value, {
  required double minimum,
  required double maximum,
  required String name,
}) {
  if (!value.isFinite || value < minimum || value > maximum) {
    throw ArgumentError.value(value, name);
  }
  return value;
}

List<SongSpatialSegment> _normalizeSegments(
  List<SongSpatialSegment> segments,
) {
  final sorted = List<SongSpatialSegment>.of(segments)
    ..sort((a, b) => a.startMs.compareTo(b.startMs));
  for (var index = 1; index < sorted.length; index++) {
    if (sorted[index - 1].startMs == sorted[index].startMs) {
      throw ArgumentError('Segments cannot share a start time.');
    }
    final previous = sorted[index - 1];
    if (previous.endMs == null || previous.endMs! > sorted[index].startMs) {
      sorted[index - 1] = previous.copyWith(endMs: sorted[index].startMs);
    }
  }
  return sorted;
}
