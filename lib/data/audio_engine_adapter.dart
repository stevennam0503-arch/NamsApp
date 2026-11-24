import '../domain/spatial_audio.dart';

/// Identifies which playback backend implementation drives [PlayerManager].
enum AudioBackendKind {
  soloud,
  media3,
}

AudioBackendKind audioBackendKindFromName(String raw) =>
    switch (raw.trim().toLowerCase()) {
      'media3' => AudioBackendKind.media3,
      _ => AudioBackendKind.soloud,
    };

/// Declares native capabilities of an [AudioEngineAdapter] so [PlayerManager]
/// can disable legacy SoLoud workarounds (8D Dart timer, idle deinit, polling)
/// when the underlying engine handles them natively.
class AudioEngineCapabilities {
  const AudioEngineCapabilities({
    this.handlesSpatialRotationNatively = false,
    this.pushesTrackCompletionEvents = false,
    this.requiresIdleDeinit = true,
    this.supportsSeamlessNextPreload = false,
    this.supportsNativeCrossfade = false,
    this.supportsAudioOffload = false,
  });

  final bool handlesSpatialRotationNatively;
  final bool pushesTrackCompletionEvents;
  final bool requiresIdleDeinit;
  final bool supportsSeamlessNextPreload;
  final bool supportsNativeCrossfade;
  final bool supportsAudioOffload;
}

/// Immutable spatial & speed/pitch snapshot passed across the engine boundary
/// (and across the Android MethodChannel in Stage 1/2).
class AudioSpatialConfig {
  const AudioSpatialConfig({
    required this.eightDEnabled,
    required this.liveSpaceEnabled,
    required this.outputProfile,
    required this.spatialPattern,
    required this.orbitSpeedSeconds,
    required this.orbitRadius,
    required this.spatialDepth,
    required this.panWidth,
    required this.warmthDb,
    required this.carSeatPosition,
    required this.liveSpacePreset,
    required this.liveSpaceTone,
    required this.liveSpaceWidth,
    required this.liveSpaceDepth,
    required this.liveSpaceSpeed,
    required this.liveSpacePreservePitch,
    required this.playbackSpeed,
    required this.pitchSemitones,
    required this.hasPitchAutomation,
    required this.spatialEffectsUsedForCurrentSong,
    this.smoothBiquadTransition = false,
  });

  final bool eightDEnabled;
  final bool liveSpaceEnabled;
  final OutputProfile outputProfile;
  final SpatialPattern spatialPattern;
  final int orbitSpeedSeconds;
  final double orbitRadius;
  final double spatialDepth;
  final double panWidth;
  final double warmthDb;
  final CarSeatPosition carSeatPosition;
  final LiveSpaceRoomPreset liveSpacePreset;
  final LiveSpaceTonePreset liveSpaceTone;
  final double liveSpaceWidth;
  final double liveSpaceDepth;
  final double liveSpaceSpeed;
  final bool liveSpacePreservePitch;
  final double playbackSpeed;
  final double pitchSemitones;
  final bool hasPitchAutomation;
  final bool spatialEffectsUsedForCurrentSong;
  final bool smoothBiquadTransition;

  bool get isPlainPlayback =>
      !eightDEnabled &&
      !liveSpaceEnabled &&
      (playbackSpeed - 1.0).abs() < 0.005 &&
      pitchSemitones.abs() < 0.01;

  Map<String, Object?> toChannelMap() => {
        'eightDEnabled': eightDEnabled,
        'liveSpaceEnabled': liveSpaceEnabled,
        'outputProfile': outputProfile.name,
        'spatialPattern': spatialPattern.name,
        'orbitSpeedSeconds': orbitSpeedSeconds,
        'orbitRadius': orbitRadius,
        'spatialDepth': spatialDepth,
        'panWidth': panWidth,
        'warmthDb': warmthDb,
        'carSeatPosition': carSeatPosition.name,
        'liveSpacePreset': liveSpacePreset.name,
        'liveSpaceTone': liveSpaceTone.name,
        'liveSpaceWidth': liveSpaceWidth,
        'liveSpaceDepth': liveSpaceDepth,
        'liveSpaceSpeed': liveSpaceSpeed,
        'liveSpacePreservePitch': liveSpacePreservePitch,
        'playbackSpeed': playbackSpeed,
        'pitchSemitones': pitchSemitones,
        'hasPitchAutomation': hasPitchAutomation,
        'spatialEffectsUsedForCurrentSong': spatialEffectsUsedForCurrentSong,
        'smoothBiquadTransition': smoothBiquadTransition,
      };

  @override
  bool operator ==(Object other) =>
      other is AudioSpatialConfig &&
      other.eightDEnabled == eightDEnabled &&
      other.liveSpaceEnabled == liveSpaceEnabled &&
      other.outputProfile == outputProfile &&
      other.spatialPattern == spatialPattern &&
      other.orbitSpeedSeconds == orbitSpeedSeconds &&
      other.orbitRadius == orbitRadius &&
      other.spatialDepth == spatialDepth &&
      other.panWidth == panWidth &&
      other.warmthDb == warmthDb &&
      other.carSeatPosition == carSeatPosition &&
      other.liveSpacePreset == liveSpacePreset &&
      other.liveSpaceTone == liveSpaceTone &&
      other.liveSpaceWidth == liveSpaceWidth &&
      other.liveSpaceDepth == liveSpaceDepth &&
      other.liveSpaceSpeed == liveSpaceSpeed &&
      other.liveSpacePreservePitch == liveSpacePreservePitch &&
      other.playbackSpeed == playbackSpeed &&
      other.pitchSemitones == pitchSemitones &&
      other.hasPitchAutomation == hasPitchAutomation &&
      other.spatialEffectsUsedForCurrentSong ==
          spatialEffectsUsedForCurrentSong &&
      other.smoothBiquadTransition == smoothBiquadTransition;

  @override
  int get hashCode => Object.hashAll([
        eightDEnabled,
        liveSpaceEnabled,
        outputProfile,
        spatialPattern,
        orbitSpeedSeconds,
        orbitRadius,
        spatialDepth,
        panWidth,
        warmthDb,
        carSeatPosition,
        liveSpacePreset,
        liveSpaceTone,
        liveSpaceWidth,
        liveSpaceDepth,
        liveSpaceSpeed,
        liveSpacePreservePitch,
        playbackSpeed,
        pitchSemitones,
        hasPitchAutomation,
        spatialEffectsUsedForCurrentSong,
        smoothBiquadTransition,
      ]);
}

/// Self-contained specification for loading, preloading, or crossfading a song.
class AudioTrackSpec {
  const AudioTrackSpec({
    required this.songId,
    required this.path,
    required this.title,
    required this.duration,
    required this.spatialConfig,
    this.hasSegments = false,
  });

  final int songId;
  final String path;
  final String title;
  final Duration duration;
  final AudioSpatialConfig spatialConfig;
  final bool hasSegments;

  Map<String, Object?> toChannelMap() => {
        'songId': songId,
        'path': path,
        'title': title,
        'durationMs': duration.inMilliseconds,
        'spatialConfig': spatialConfig.toChannelMap(),
        'hasSegments': hasSegments,
      };
}

/// Foreground PCM vs. Background Hardware Offload policy evaluated by
/// [PlayerManager] and enforced by a supporting [AudioEngineAdapter].
class AudioOffloadPolicy {
  const AudioOffloadPolicy({
    required this.uiActive,
    required this.allowOffload,
    required this.reason,
    this.crossfadeEnabled = false,
  });

  final bool uiActive;
  final bool allowOffload;
  final String reason;
  final bool crossfadeEnabled;

  Map<String, Object?> toChannelMap() => {
        'uiActive': uiActive,
        'allowOffload': allowOffload,
        'reason': reason,
        'crossfadeEnabled': crossfadeEnabled,
      };

  @override
  bool operator ==(Object other) =>
      other is AudioOffloadPolicy &&
      other.uiActive == uiActive &&
      other.allowOffload == allowOffload &&
      other.reason == reason &&
      other.crossfadeEnabled == crossfadeEnabled;

  @override
  int get hashCode =>
      Object.hash(uiActive, allowOffload, reason, crossfadeEnabled);
}

/// Typed load failure thrown by an [AudioEngineAdapter] when an audio file is
/// missing or unreadable so [PlayerManager] can run its standard fallback logic.
class AudioTrackLoadException implements Exception {
  const AudioTrackLoadException(
    this.message, {
    this.fileMissing = false,
    this.cause,
  });

  final String message;
  final bool fileMissing;
  final Object? cause;

  @override
  String toString() => 'AudioTrackLoadException($message)';
}

/// Asynchronous events pushed from an [AudioEngineAdapter] to [PlayerManager].
sealed class AudioEngineEvent {
  const AudioEngineEvent();
}

final class AudioTrackEndedEvent extends AudioEngineEvent {
  const AudioTrackEndedEvent({this.songId});
  final int? songId;
}

final class AudioTrackLoopedEvent extends AudioEngineEvent {
  const AudioTrackLoopedEvent({
    this.songId,
    this.position = Duration.zero,
  });

  final int? songId;
  final Duration position;
}

final class AudioGaplessTransitionEvent extends AudioEngineEvent {
  const AudioGaplessTransitionEvent({
    required this.songId,
    this.position = Duration.zero,
    this.duration,
  });

  final int songId;
  final Duration position;
  final Duration? duration;
}

final class AudioCrossfadeCompletedEvent extends AudioEngineEvent {
  const AudioCrossfadeCompletedEvent({
    required this.songId,
    this.position = Duration.zero,
    this.duration,
  });

  final int songId;
  final Duration position;
  final Duration? duration;
}

final class AudioPlaybackErrorEvent extends AudioEngineEvent {
  const AudioPlaybackErrorEvent({
    required this.error,
    this.songId,
    this.fileMissing = false,
  });

  final Object error;
  final int? songId;
  final bool fileMissing;
}

final class AudioOffloadStateChangedEvent extends AudioEngineEvent {
  const AudioOffloadStateChangedEvent({
    required this.offloadActive,
    required this.reason,
  });

  final bool offloadActive;
  final String reason;
}

final class AudioPositionSyncEvent extends AudioEngineEvent {
  const AudioPositionSyncEvent(
    this.position, {
    this.duration,
    this.isPlaying,
    this.playWhenReady,
    this.hasMediaItem,
    this.playbackState,
  });

  final Duration position;
  final Duration? duration;
  final bool? isPlaying;
  final bool? playWhenReady;
  final bool? hasMediaItem;
  final int? playbackState;
}

class FszDirectorTelemetry {
  const FszDirectorTelemetry({
    this.activeScene = 'core',
    this.lockedScene,
    this.weights = const {'core': 1.0},
    this.beatPulse = 0.0,
    this.storyboardReady = false,
    this.scanning = false,
    this.archetype,
    this.section,
    this.nextScene,
    this.nextCueInSec = -1.0,
    this.nextDropInSec = -1.0,
    this.cueCount = 0,
  });

  final String activeScene;
  final String? lockedScene;
  final Map<String, double> weights;
  final double beatPulse;
  final bool storyboardReady;
  final bool scanning;
  final String? archetype;
  final String? section;
  final String? nextScene;
  final double nextCueInSec;
  final double nextDropInSec;
  final int cueCount;

  double weightOf(String scene) => (weights[scene] ?? 0.0).clamp(0.0, 1.0);
}

final class AudioFszTelemetryEvent extends AudioEngineEvent {
  const AudioFszTelemetryEvent(this.telemetry);
  final FszDirectorTelemetry telemetry;
}

/// Optional control surface implemented by native engines supporting the
/// `fsz` Music-Reactive Spatial Director live monitor and audition deck.
abstract interface class FszDirectorControl {
  Future<void> setFszLockedScene(String? scene);
  Future<void> setFszTelemetryEnabled(bool enabled);
}

/// Pure-Dart playback engine abstraction used by [PlayerManager] when running
/// on a non-SoLoud backend (such as Android Media3 ExoPlayer in NamsApp Lab)
/// or in deterministic unit tests.
abstract interface class AudioEngineAdapter {
  String get engineName;
  AudioEngineCapabilities get capabilities;
  Stream<AudioEngineEvent> get events;
  bool get isInitialized;
  bool get hasActiveTrack;
  bool get isCrossfading;
  Duration get currentPosition;
  Duration get activeTrackDuration;

  Future<void> initialize();

  Future<void> playTrack(
    AudioTrackSpec track, {
    Duration initialPosition = Duration.zero,
    bool paused = false,
    bool looping = false,
    double volume = 1.0,
  });

  Future<void> pause();
  Future<void> resume({bool looping = false});
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> setLooping(bool looping);
  Future<Duration> getPosition();

  Future<void> applySpatialConfig(
    AudioSpatialConfig config, {
    required bool isPlaying,
  });

  Future<void> setNextTrack(AudioTrackSpec? nextTrack);
  Future<void> startCrossfade(AudioTrackSpec nextTrack, Duration duration);
  Future<void> cancelCrossfade();
  Future<void> setUiActive(bool active);
  Future<void> setOffloadPolicy(AudioOffloadPolicy policy);
  Future<void> releaseResources();
  Future<void> dispose();
}
