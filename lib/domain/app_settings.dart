import 'least_played_rules.dart' as least_played;
import 'repeat_mode.dart';
import 'spatial_audio.dart';

enum ThemePreference { system, light, dark }

class AppSettings {
  const AppSettings({
    this.minimumDurationSeconds = 30,
    this.leastPlayedMaxGap = least_played.leastPlayedMaxGap,
    this.scanDirectories = const [],
    this.excludedDirectories = const [],
    this.languageCode = 'system',
    this.themePreference = ThemePreference.system,
    this.eightDEnabled = false,
    this.liveSpaceEnabled = false,
    this.orbitSpeedSeconds = 7,
    double? orbitRadius,
    double? spatialDepth,
    this.crossfadeSeconds = 0,
    this.repeatMode = RepeatMode.off,
    this.animatedBackgroundEnabled = true,
    this.outputProfile = OutputProfile.auto,
    this.spatialPattern = SpatialPattern.orbit,
    this.panWidth = 0.85,
    this.liveSpaceWidth = defaultLiveSpaceWidth,
    this.liveSpaceDepth = defaultLiveSpaceDepth,
    this.liveSpacePreset = LiveSpaceRoomPreset.liveHall,
    this.liveSpaceTone = LiveSpaceTonePreset.balanced,
    this.liveSpaceSpeed = 1.0,
    this.liveSpacePreservePitch = false,
    this.warmth = 0.0,
    this.carSeatPosition = CarSeatPosition.center,
    this.autoSuggestProfile = false,
    this.outputProfileByDevice = const {},
  })  : orbitRadius = orbitRadius ?? spatialDepth ?? 1.0,
        spatialDepth = spatialDepth ?? orbitRadius ?? 1.0;

  final int minimumDurationSeconds;
  final int leastPlayedMaxGap;
  final List<String> scanDirectories;
  final List<String> excludedDirectories;
  final String languageCode;
  final ThemePreference themePreference;
  final bool eightDEnabled;
  final bool liveSpaceEnabled;
  final int orbitSpeedSeconds;
  final double orbitRadius;
  final double spatialDepth;
  final int crossfadeSeconds;
  final RepeatMode repeatMode;
  final bool animatedBackgroundEnabled;
  final OutputProfile outputProfile;
  final SpatialPattern spatialPattern;
  final double panWidth;
  final double liveSpaceWidth;
  final double liveSpaceDepth;
  final LiveSpaceRoomPreset liveSpacePreset;
  final LiveSpaceTonePreset liveSpaceTone;
  final double liveSpaceSpeed;
  final bool liveSpacePreservePitch;
  final double warmth;
  final CarSeatPosition carSeatPosition;
  final bool autoSuggestProfile;
  final Map<String, String> outputProfileByDevice;

  AppSettings copyWith({
    int? minimumDurationSeconds,
    int? leastPlayedMaxGap,
    List<String>? scanDirectories,
    List<String>? excludedDirectories,
    String? languageCode,
    ThemePreference? themePreference,
    bool? eightDEnabled,
    bool? liveSpaceEnabled,
    int? orbitSpeedSeconds,
    double? orbitRadius,
    double? spatialDepth,
    int? crossfadeSeconds,
    RepeatMode? repeatMode,
    bool? animatedBackgroundEnabled,
    OutputProfile? outputProfile,
    SpatialPattern? spatialPattern,
    double? panWidth,
    double? liveSpaceWidth,
    double? liveSpaceDepth,
    LiveSpaceRoomPreset? liveSpacePreset,
    LiveSpaceTonePreset? liveSpaceTone,
    double? liveSpaceSpeed,
    bool? liveSpacePreservePitch,
    double? warmth,
    CarSeatPosition? carSeatPosition,
    bool? autoSuggestProfile,
    Map<String, String>? outputProfileByDevice,
  }) =>
      AppSettings(
        minimumDurationSeconds:
            minimumDurationSeconds ?? this.minimumDurationSeconds,
        leastPlayedMaxGap: leastPlayedMaxGap ?? this.leastPlayedMaxGap,
        scanDirectories: scanDirectories ?? this.scanDirectories,
        excludedDirectories: excludedDirectories ?? this.excludedDirectories,
        languageCode: languageCode ?? this.languageCode,
        themePreference: themePreference ?? this.themePreference,
        eightDEnabled: eightDEnabled ?? this.eightDEnabled,
        liveSpaceEnabled: liveSpaceEnabled ?? this.liveSpaceEnabled,
        orbitSpeedSeconds: orbitSpeedSeconds ?? this.orbitSpeedSeconds,
        orbitRadius: orbitRadius ?? this.orbitRadius,
        spatialDepth: spatialDepth ?? this.spatialDepth,
        crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
        repeatMode: repeatMode ?? this.repeatMode,
        animatedBackgroundEnabled:
            animatedBackgroundEnabled ?? this.animatedBackgroundEnabled,
        outputProfile: outputProfile ?? this.outputProfile,
        spatialPattern: spatialPattern ?? this.spatialPattern,
        panWidth: panWidth ?? this.panWidth,
        liveSpaceWidth: liveSpaceWidth ?? this.liveSpaceWidth,
        liveSpaceDepth: liveSpaceDepth ?? this.liveSpaceDepth,
        liveSpacePreset: liveSpacePreset ?? this.liveSpacePreset,
        liveSpaceTone: liveSpaceTone ?? this.liveSpaceTone,
        liveSpaceSpeed: liveSpaceSpeed ?? this.liveSpaceSpeed,
        liveSpacePreservePitch:
            liveSpacePreservePitch ?? this.liveSpacePreservePitch,
        warmth: warmth ?? this.warmth,
        carSeatPosition: carSeatPosition ?? this.carSeatPosition,
        autoSuggestProfile: autoSuggestProfile ?? this.autoSuggestProfile,
        outputProfileByDevice:
            outputProfileByDevice ?? this.outputProfileByDevice,
      );

  AppSettings withLiveSpacePreset(LiveSpaceRoomPreset room) {
    final defaults = liveSpaceDefaultsFor(room);
    if (defaults != null) {
      return copyWith(
        liveSpacePreset: room,
        liveSpaceTone: defaults.tone,
        liveSpaceWidth: defaults.width,
        liveSpaceDepth: defaults.depth,
        liveSpaceSpeed: defaults.speed,
        liveSpacePreservePitch: defaults.preservePitch,
      );
    }
    return copyWith(
      liveSpacePreset: room,
      liveSpaceSpeed: liveSpaceSpeedAfterPresetChange(
        from: liveSpacePreset,
        to: room,
        currentSpeed: liveSpaceSpeed,
      ),
    );
  }
}
