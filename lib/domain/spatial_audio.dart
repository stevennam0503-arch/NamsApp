import 'dart:math';

enum SpatialPattern {
  orbit,
  dome,
  figureEight,
  sway,
  studioStage,
  wildBreeze,
  fsz,
}

enum OutputProfile { auto, headphones, car, speaker, tws }

enum CarSeatPosition { center, driver, passenger }

enum LiveSpaceRoomPreset {
  smallClub,
  liveHall,
  openStage,
  slowedReverb,
  nightcore,
  underwater,
}

enum LiveSpaceTonePreset { balanced, acoustic, bassBoost }

const double liveSpaceMinSpeed = 0.5;
const double liveSpaceMaxSpeed = 1.25;
const double defaultLiveSpaceWidth = 0.51;
const double defaultLiveSpaceDepth = 0.53;

class LiveSpaceRoomDefaults {
  const LiveSpaceRoomDefaults({
    required this.tone,
    required this.width,
    required this.depth,
    required this.speed,
    required this.preservePitch,
  });

  final LiveSpaceTonePreset tone;
  final double width;
  final double depth;
  final double speed;
  final bool preservePitch;
}

LiveSpaceRoomDefaults? liveSpaceDefaultsFor(LiveSpaceRoomPreset preset) =>
    switch (preset) {
      LiveSpaceRoomPreset.liveHall => const LiveSpaceRoomDefaults(
          tone: LiveSpaceTonePreset.balanced,
          width: defaultLiveSpaceWidth,
          depth: defaultLiveSpaceDepth,
          speed: 1.0,
          preservePitch: false,
        ),
      LiveSpaceRoomPreset.slowedReverb => const LiveSpaceRoomDefaults(
          tone: LiveSpaceTonePreset.balanced,
          width: 0.0,
          depth: 0.0,
          speed: 0.90,
          preservePitch: false,
        ),
      _ => null,
    };

double pitchCompensationFor(double speed) {
  if (!speed.isFinite || speed <= 0) {
    throw ArgumentError.value(speed, 'speed');
  }
  return 1 / speed;
}

double? liveSpaceDefaultSpeedFor(LiveSpaceRoomPreset preset) =>
    switch (preset) {
      LiveSpaceRoomPreset.liveHall => 1.0,
      LiveSpaceRoomPreset.slowedReverb => 0.90,
      LiveSpaceRoomPreset.nightcore => 1.20,
      _ => null,
    };

double liveSpaceSpeedAfterPresetChange({
  required LiveSpaceRoomPreset from,
  required LiveSpaceRoomPreset to,
  required double currentSpeed,
}) {
  final defaultTo = liveSpaceDefaultSpeedFor(to);
  if (defaultTo != null) return defaultTo;
  final defaultFrom = liveSpaceDefaultSpeedFor(from);
  if (defaultFrom != null && (currentSpeed - defaultFrom).abs() < 0.001) {
    return 1.0;
  }
  return currentSpeed;
}

const spatialDebugAttachFiltersWhenOff = false;
const lazyBaselineFilters = true;
const liveSpaceDebugEq = false;
const liveSpaceDebugEcho = false;
const liveSpaceDebugReverb = true;
const spatialDebugEightDFilters = true;
const liveSpaceDebugExtraHeadroomDb = 0.0;
const spatialDebugModeTransitionTiming = false;
const liveSpaceEchoEnabled = false;
const liveSpaceDebugExtreme = false;
const underwaterGainOffsetDb = 0.0;
const liveSpaceCoordinates = SpatialCoordinates(
  x: 0.0,
  frontBack: 0.88,
  elevation: 0.08,
  rearness: 0.06,
);

class SpatialFilterPlan {
  const SpatialFilterPlan({
    required this.biquad,
    required this.equalizer,
    required this.echo,
    required this.freeverb,
    required this.pitchShift,
  });

  final bool biquad;
  final bool equalizer;
  final bool echo;
  final bool freeverb;
  final bool pitchShift;

  bool matches(SpatialFilterPlan other) =>
      biquad == other.biquad &&
      equalizer == other.equalizer &&
      echo == other.echo &&
      freeverb == other.freeverb &&
      pitchShift == other.pitchShift;
}

SpatialFilterPlan spatialFilterPlan({
  required bool eightDEnabled,
  required bool liveSpaceEnabled,
  LiveSpaceTonePreset liveSpaceTone = LiveSpaceTonePreset.balanced,
  LiveSpaceRoomPreset liveSpaceRoom = LiveSpaceRoomPreset.liveHall,
  bool debugEq = liveSpaceDebugEq,
  bool debugEcho = liveSpaceDebugEcho,
  bool echoEnabled = liveSpaceEchoEnabled,
  double liveSpaceSpeed = 1.0,
  bool liveSpacePreservePitch = false,
  double pitchSemitones = 0.0,
  bool forceAttachPitchShift = false,
  bool lazyBaselineFiltersEnabled = lazyBaselineFilters,
  bool spatialEffectsUsedForCurrentSong = false,
}) {
  final spatialActive = eightDEnabled || liveSpaceEnabled;
  return SpatialFilterPlan(
    biquad: spatialActive,
    equalizer: false,
    echo: false,
    freeverb: spatialActive,
    pitchShift: forceAttachPitchShift ||
        pitchSemitones.abs() >= 0.01 ||
        (liveSpaceEnabled &&
            liveSpacePreservePitch &&
            (liveSpaceSpeed - 1.0).abs() >= 0.01),
  );
}

bool spatialFilterPlanRequiresVoiceReplacement(
  SpatialFilterPlan? currentPlan,
  SpatialFilterPlan targetPlan,
) =>
    targetPlan.pitchShift && (currentPlan == null || !currentPlan.pitchShift);

double equalizerWetForSpatialMode({
  required bool liveSpaceEnabled,
  required LiveSpaceRoomPreset room,
  required LiveSpaceTonePreset tone,
  bool debugEq = liveSpaceDebugEq,
}) =>
    0.0;

class LiveSpaceAcoustics {
  const LiveSpaceAcoustics({
    required this.reverbWet,
    required this.roomSize,
    required this.damp,
    required this.width,
    required this.biquadFrequencyHz,
    required this.biquadWet,
    required this.biquadResonance,
    required this.echoDelaySeconds,
    required this.echoWet,
    required this.echoDecay,
    required this.echoFilter,
    required this.eqBands,
    required this.eqPeakGain,
    required this.gainCompensationDb,
    required this.stageDistance,
  });

  final double reverbWet;
  final double roomSize;
  final double damp;
  final double width;
  final double biquadFrequencyHz;
  final double biquadWet;
  final double biquadResonance;
  final double echoDelaySeconds;
  final double echoWet;
  final double echoDecay;
  final double echoFilter;
  final List<double> eqBands;
  final double eqPeakGain;
  final double gainCompensationDb;
  final double stageDistance;

  static LiveSpaceAcoustics forProfile(
    OutputProfile profile, {
    LiveSpaceRoomPreset room = LiveSpaceRoomPreset.liveHall,
    double width = 0.75,
    double depth = 0.55,
    LiveSpaceTonePreset tone = LiveSpaceTonePreset.balanced,
    bool debugExtreme = liveSpaceDebugExtreme,
    bool debugEq = liveSpaceDebugEq,
  }) {
    final normalizedWidth = width.clamp(0.0, 1.0);
    final normalizedDepth = depth.clamp(0.0, 1.0);
    final isTws = profile == OutputProfile.tws;
    final isCar = profile == OutputProfile.car;
    final debugEqBands = isCar
        ? const [0.90, 0.94, 0.98, 1.0, 1.02, 1.05, 1.10, 1.15]
        : const [0.85, 0.90, 0.95, 1.0, 1.02, 1.05, 1.12, 1.18];
    final eqBands = debugEq && tone == LiveSpaceTonePreset.balanced
        ? debugEqBands
        : switch (tone) {
            LiveSpaceTonePreset.balanced => const [
                1.0,
                1.0,
                1.0,
                1.0,
                1.0,
                1.0,
                1.0,
                1.0
              ],
            LiveSpaceTonePreset.acoustic => const [
                0.92,
                1.08,
                0.90,
                1.02,
                1.16,
                1.28,
                1.32,
                1.22
              ],
            LiveSpaceTonePreset.bassBoost => isCar
                ? const [1.28, 1.24, 1.04, 0.94, 0.98, 1.06, 1.10, 1.04]
                : const [1.38, 1.32, 1.06, 0.92, 0.98, 1.08, 1.12, 1.05],
          };
    if (room == LiveSpaceRoomPreset.underwater) {
      final reverbWet = 0.08 + normalizedDepth * 0.12;
      final freeverbPeakGain = 1.15 + 0.75 * reverbWet;
      return LiveSpaceAcoustics(
        reverbWet: reverbWet,
        roomSize: 0.42 + normalizedDepth * 0.15,
        damp: 0.9 - normalizedDepth * 0.1,
        width: (0.55 + normalizedWidth * 0.45).clamp(0.55, 1.0),
        biquadFrequencyHz: 900.0 * pow(350.0 / 900.0, normalizedDepth),
        biquadWet: 0.95 + normalizedDepth * 0.05,
        biquadResonance: 1.1,
        echoDelaySeconds: 0.0,
        echoWet: 0.0,
        echoDecay: 0.0,
        echoFilter: 0.0,
        eqBands: eqBands,
        eqPeakGain: eqBands.reduce(max),
        gainCompensationDb:
            (-20.0 * log(freeverbPeakGain) / ln10) + underwaterGainOffsetDb,
        stageDistance: (0.72 + normalizedDepth * 0.30).clamp(0.5, 1.2),
      );
    }

    if (debugExtreme) {
      const eqBands = [0.85, 0.90, 0.95, 1.0, 1.02, 1.05, 1.12, 1.18];
      return LiveSpaceAcoustics(
        reverbWet: 0.7,
        roomSize: 0.95,
        damp: 0.1,
        width: 1.0,
        biquadFrequencyHz: 3000.0,
        biquadWet: 0.8,
        biquadResonance: 0.65,
        echoDelaySeconds: 0.026,
        echoWet: 0.08,
        echoDecay: 0.20,
        echoFilter: 0.35,
        eqBands: eqBands,
        eqPeakGain: eqBands.reduce(max),
        gainCompensationDb: -3.0,
        stageDistance: (0.72 +
                normalizedDepth * 0.30 +
                switch (room) {
                  LiveSpaceRoomPreset.smallClub => -0.08,
                  LiveSpaceRoomPreset.liveHall => 0.0,
                  LiveSpaceRoomPreset.openStage => 0.08,
                  LiveSpaceRoomPreset.slowedReverb => 0.10,
                  LiveSpaceRoomPreset.nightcore => 0.0,
                  LiveSpaceRoomPreset.underwater => 0.0,
                })
            .clamp(0.5, 1.2),
      );
    }

    final isZeroFloorRoom = room == LiveSpaceRoomPreset.slowedReverb ||
        room == LiveSpaceRoomPreset.nightcore;
    final roomSizeBase = switch (room) {
      LiveSpaceRoomPreset.smallClub => 0.65,
      LiveSpaceRoomPreset.liveHall => 0.84,
      LiveSpaceRoomPreset.openStage => 0.94,
      LiveSpaceRoomPreset.slowedReverb => 0.60,
      LiveSpaceRoomPreset.nightcore => 0.30,
      LiveSpaceRoomPreset.underwater => 0.42,
    };
    final roomWetScale = switch (room) {
      LiveSpaceRoomPreset.smallClub => 0.85,
      LiveSpaceRoomPreset.liveHall => 1.0,
      LiveSpaceRoomPreset.openStage => 1.12,
      LiveSpaceRoomPreset.slowedReverb => 1.30,
      LiveSpaceRoomPreset.nightcore => 0.55,
      LiveSpaceRoomPreset.underwater => 1.0,
    };
    final profileWet = isTws
        ? 0.35
        : isCar
            ? 0.30
            : 0.42;
    final maxReverbWet = isTws
        ? 0.48
        : isCar
            ? 0.42
            : 0.55;
    var reverbWet = switch (room) {
      LiveSpaceRoomPreset.slowedReverb =>
        (maxReverbWet * (normalizedDepth * (1.96 - 0.96 * normalizedDepth)))
            .clamp(0.0, maxReverbWet),
      LiveSpaceRoomPreset.nightcore =>
        (profileWet * roomWetScale * (normalizedDepth * 1.25))
            .clamp(0.0, maxReverbWet),
      _ => (profileWet * roomWetScale * (0.78 + normalizedDepth * 0.45))
          .clamp(0.0, maxReverbWet),
    };
    final roomSize = switch (room) {
      LiveSpaceRoomPreset.slowedReverb =>
        (roomSizeBase + normalizedDepth * 0.75).clamp(0.0, 1.0),
      LiveSpaceRoomPreset.nightcore =>
        (roomSizeBase + normalizedDepth * 0.38).clamp(0.0, 1.0),
      _ => (roomSizeBase + normalizedDepth * 0.12).clamp(0.0, 1.0),
    };
    final balancedDamp = switch (room) {
      LiveSpaceRoomPreset.smallClub => isTws ? 0.38 : 0.32,
      LiveSpaceRoomPreset.liveHall => isTws ? 0.28 : 0.22,
      LiveSpaceRoomPreset.openStage => isTws ? 0.20 : 0.16,
      LiveSpaceRoomPreset.slowedReverb => isTws ? 0.46 : 0.40,
      LiveSpaceRoomPreset.nightcore => isTws ? 0.14 : 0.10,
      LiveSpaceRoomPreset.underwater => 0.9,
    };
    var damp = balancedDamp;
    final stereoWidth = isZeroFloorRoom
        ? normalizedWidth
        : (0.55 + normalizedWidth * 0.45).clamp(0.55, 1.0);
    var biquadFrequencyHz = switch (room) {
      LiveSpaceRoomPreset.smallClub => 13500.0 - normalizedDepth * 2500.0,
      LiveSpaceRoomPreset.liveHall => 12500.0 - normalizedDepth * 2500.0,
      LiveSpaceRoomPreset.openStage => 14000.0 - normalizedDepth * 2000.0,
      LiveSpaceRoomPreset.slowedReverb =>
        (8500.0 - normalizedDepth * 2500.0).clamp(6000.0, 8500.0),
      LiveSpaceRoomPreset.nightcore =>
        (16000.0 - normalizedDepth * 1500.0).clamp(14500.0, 16000.0),
      LiveSpaceRoomPreset.underwater => 11500.0 - normalizedDepth * 2500.0,
    };
    var biquadResonance = 0.707;
    var biquadWet = switch (room) {
      LiveSpaceRoomPreset.slowedReverb =>
        (normalizedDepth * 0.60).clamp(0.0, 0.60),
      LiveSpaceRoomPreset.nightcore =>
        (normalizedDepth * 0.18).clamp(0.0, 0.18),
      LiveSpaceRoomPreset.smallClub ||
      LiveSpaceRoomPreset.liveHall ||
      LiveSpaceRoomPreset.openStage =>
        (0.20 + normalizedDepth * 0.15).clamp(0.20, 0.35),
      LiveSpaceRoomPreset.underwater =>
        (0.22 + normalizedDepth * 0.16).clamp(0.20, 0.40),
    };
    final echoWet = isZeroFloorRoom ? 0.08 * normalizedDepth : 0.08;
    final echoDelaySeconds = switch (room) {
      LiveSpaceRoomPreset.smallClub => 0.018,
      LiveSpaceRoomPreset.liveHall => 0.028,
      LiveSpaceRoomPreset.openStage => 0.038,
      LiveSpaceRoomPreset.slowedReverb => 0.045,
      LiveSpaceRoomPreset.nightcore => 0.015,
      LiveSpaceRoomPreset.underwater => 0.0,
    };
    if (tone == LiveSpaceTonePreset.acoustic) {
      biquadFrequencyHz = 17500.0;
      biquadResonance = 0.75;
      biquadWet = 0.04;
      reverbWet = (reverbWet * 1.08).clamp(0.0, maxReverbWet);
      damp = (balancedDamp * 0.45).clamp(0.05, 0.18);
    } else if (tone == LiveSpaceTonePreset.bassBoost) {
      biquadFrequencyHz =
          (4800.0 - normalizedDepth * 1200.0).clamp(3200.0, 4800.0);
      biquadResonance = 0.80;
      biquadWet = (0.38 + normalizedDepth * 0.14).clamp(0.35, 0.52);
      reverbWet = (reverbWet * 0.95).clamp(0.0, maxReverbWet);
      damp = (balancedDamp + 0.25).clamp(0.40, 0.72);
    }
    final freeverbPeakGain = isZeroFloorRoom
        ? 1.0 + 0.15 * normalizedDepth + 0.75 * reverbWet
        : 1.15 + 0.75 * reverbWet;
    final eqPeakGain = eqBands.reduce(max);
    return LiveSpaceAcoustics(
      reverbWet: reverbWet,
      roomSize: roomSize,
      damp: damp,
      width: stereoWidth,
      biquadFrequencyHz: biquadFrequencyHz,
      biquadWet: biquadWet,
      biquadResonance: biquadResonance,
      echoDelaySeconds: echoDelaySeconds,
      echoWet: echoWet,
      echoDecay: 0.20,
      echoFilter: 0.35,
      eqBands: eqBands,
      eqPeakGain: eqPeakGain,
      gainCompensationDb: (-20.0 * log(freeverbPeakGain) / ln10) +
          liveSpaceDebugExtraHeadroomDb,
      stageDistance: (0.72 +
              normalizedDepth * 0.30 +
              switch (room) {
                LiveSpaceRoomPreset.smallClub => -0.08,
                LiveSpaceRoomPreset.liveHall => 0.0,
                LiveSpaceRoomPreset.openStage => 0.08,
                LiveSpaceRoomPreset.slowedReverb => 0.10,
                LiveSpaceRoomPreset.nightcore => 0.0,
                LiveSpaceRoomPreset.underwater => 0.0,
              })
          .clamp(0.5, 1.2),
    );
  }
}

SpatialCoordinates liveSpaceCoordinatesFor(
  OutputProfile profile, {
  LiveSpaceRoomPreset room = LiveSpaceRoomPreset.liveHall,
  double width = 0.75,
  double depth = 0.55,
}) {
  final acoustics = LiveSpaceAcoustics.forProfile(
    profile,
    room: room,
    width: width,
    depth: depth,
  );
  return SpatialCoordinates(
    x: liveSpaceCoordinates.x,
    frontBack: acoustics.stageDistance,
    elevation: liveSpaceCoordinates.elevation,
    rearness: (1.0 - acoustics.stageDistance).clamp(0.0, 1.0),
  );
}

class StereoPan {
  const StereoPan({required this.left, required this.right});

  final double left;
  final double right;
}

class SpatialCoordinates {
  const SpatialCoordinates({
    required this.x,
    required this.frontBack,
    required this.elevation,
    required this.rearness,
  });

  final double x;
  final double frontBack;
  final double elevation;
  final double rearness;
}

double spatialVoiceTargetVolume({
  required double baseVolume,
  required bool eightDEnabled,
  required bool liveSpaceEnabled,
  required double phase,
  required double depth,
  required OutputProfile profile,
  required SpatialPattern pattern,
  required double warmthDb,
  required double liveSpaceWidth,
  required double liveSpaceDepth,
  required LiveSpaceRoomPreset liveSpacePreset,
  LiveSpaceTonePreset liveSpaceTone = LiveSpaceTonePreset.balanced,
}) {
  if (!eightDEnabled && !liveSpaceEnabled) {
    return baseVolume.clamp(0.0, 1.0);
  }
  if (liveSpaceEnabled) {
    final acoustics = LiveSpaceAcoustics.forProfile(
      profile,
      room: liveSpacePreset,
      width: liveSpaceWidth,
      depth: liveSpaceDepth,
      tone: liveSpaceTone,
    );
    final headroomGain =
        pow(10.0, (acoustics.gainCompensationDb / 20.0)).clamp(0.1, 1.0);
    return (baseVolume * headroomGain).clamp(0.0, 1.0);
  }

  final preset = SpatialPresetCatalog.forProfile(profile, pattern: pattern);
  final coordinates = spatialCoordinatesFor(pattern, phase);
  final warmthGain = pow(10.0, ((warmthDb + preset.warmthDb) / 20.0)).clamp(
    0.7,
    1.4,
  );
  final headroomGain = pow(10.0, (preset.headroomDb / 20.0)).clamp(0.1, 1.0);
  final distanceGain = 1.0 +
      (0.06 * coordinates.frontBack * depth) -
      (0.04 * coordinates.elevation);
  return (baseVolume * warmthGain * headroomGain * distanceGain)
      .clamp(0.0, 1.0);
}

SpatialCoordinates spatialCoordinatesFor(SpatialPattern pattern, double phase) {
  double shapedLateral(double p) => asin(0.88 * sin(p)) / asin(0.88);

  final lateral = shapedLateral(phase);
  final frontBackRaw = switch (pattern) {
    SpatialPattern.orbit => cos(phase),
    SpatialPattern.dome => cos(phase) * 0.9,
    SpatialPattern.figureEight => sin(phase * 2.0),
    SpatialPattern.sway => 0.25 + 0.75 * cos(phase),
    SpatialPattern.studioStage => 0.45 + 0.55 * cos(phase),
    SpatialPattern.wildBreeze => cos(phase) * (0.85 + 0.15 * sin(phase * 0.5)),
    SpatialPattern.fsz => cos(phase) * (0.88 + 0.12 * sin(phase * 0.5)),
  };
  final centerArch = (1.0 - lateral * lateral).clamp(0.0, 1.0);
  final elevation = switch (pattern) {
    SpatialPattern.dome => (0.25 + 0.75 * centerArch).clamp(0.0, 1.0),
    SpatialPattern.orbit =>
      (0.15 + 0.55 * centerArch * (0.6 + 0.4 * frontBackRaw.clamp(0.0, 1.0)))
          .clamp(0.0, 1.0),
    SpatialPattern.sway => (0.2 + 0.65 * centerArch).clamp(0.0, 1.0),
    SpatialPattern.figureEight => (0.15 + 0.5 * centerArch).clamp(0.0, 1.0),
    SpatialPattern.studioStage => (0.2 + 0.5 * centerArch).clamp(0.0, 1.0),
    SpatialPattern.wildBreeze =>
      (0.20 + 0.80 * (0.5 + 0.5 * sin(phase * 1.5)) * (0.4 + 0.6 * centerArch))
          .clamp(0.0, 1.0),
    SpatialPattern.fsz =>
      (0.20 + 0.80 * (0.5 + 0.5 * sin(phase * 1.5)) * (0.4 + 0.6 * centerArch))
          .clamp(0.0, 1.0),
  };
  final x = switch (pattern) {
    SpatialPattern.orbit => lateral,
    SpatialPattern.dome => lateral * 0.92,
    SpatialPattern.figureEight => lateral,
    SpatialPattern.sway => lateral * 0.85,
    SpatialPattern.studioStage => lateral * 0.78,
    SpatialPattern.wildBreeze => asin(0.95 * sin(phase)) / asin(0.95),
    SpatialPattern.fsz => asin(0.96 * sin(phase)) / asin(0.96),
  };

  return SpatialCoordinates(
    x: x.clamp(-1.0, 1.0),
    frontBack: frontBackRaw.clamp(-1.0, 1.0),
    elevation: elevation,
    rearness: ((1.0 - frontBackRaw) * 0.5).clamp(0.0, 1.0),
  );
}

class SpatialAudioPreset {
  const SpatialAudioPreset({
    required this.name,
    required this.rotationSeconds,
    required this.panWidth,
    required this.spatialDepth,
    required this.warmthDb,
    required this.reverbWet,
    required this.lowPassCutoffHz,
    required this.headroomDb,
    required this.oppositeFloor,
  });

  final String name;
  final double rotationSeconds;
  final double panWidth;
  final double spatialDepth;
  final double warmthDb;
  final double reverbWet;
  final double lowPassCutoffHz;
  final double headroomDb;
  final double oppositeFloor;

  SpatialAudioPreset copyWith({
    String? name,
    double? rotationSeconds,
    double? panWidth,
    double? spatialDepth,
    double? warmthDb,
    double? reverbWet,
    double? lowPassCutoffHz,
    double? headroomDb,
    double? oppositeFloor,
  }) =>
      SpatialAudioPreset(
        name: name ?? this.name,
        rotationSeconds: rotationSeconds ?? this.rotationSeconds,
        panWidth: panWidth ?? this.panWidth,
        spatialDepth: spatialDepth ?? this.spatialDepth,
        warmthDb: warmthDb ?? this.warmthDb,
        reverbWet: reverbWet ?? this.reverbWet,
        lowPassCutoffHz: lowPassCutoffHz ?? this.lowPassCutoffHz,
        headroomDb: headroomDb ?? this.headroomDb,
        oppositeFloor: oppositeFloor ?? this.oppositeFloor,
      );
}

class SpatialPhaseIntegrator {
  SpatialPhaseIntegrator({double initialPhase = 0.0}) : _phase = initialPhase;

  double _phase;
  double _lastTimestampSeconds = 0;
  bool _running = false;
  final Stopwatch _clock = Stopwatch()..start();

  double get phase => _phase;
  bool get isRunning => _running;

  void start() {
    if (_running) return;
    _running = true;
    _lastTimestampSeconds = _clock.elapsedMicroseconds / 1000000.0;
  }

  void pause() {
    if (!_running) return;
    _running = false;
    _lastTimestampSeconds = _clock.elapsedMicroseconds / 1000000.0;
  }

  void reset({double phase = 0.0}) {
    _phase = phase;
    _lastTimestampSeconds = _clock.elapsedMicroseconds / 1000000.0;
  }

  void advanceBySeconds(double seconds, {required double rotationSeconds}) {
    if (!seconds.isFinite || seconds < 0) return;
    final period = rotationSeconds <= 0 ? 1.0 : rotationSeconds;
    _phase = (_phase + (2 * pi * seconds) / period).wrapAt(2 * pi);
  }

  void syncToClock({required double rotationSeconds}) {
    if (!_running) return;
    final now = _clock.elapsedMicroseconds / 1000000.0;
    final delta = now - _lastTimestampSeconds;
    if (delta <= 0) return;
    advanceBySeconds(delta, rotationSeconds: rotationSeconds);
    _lastTimestampSeconds = now;
  }
}

extension _WrapDouble on double {
  double wrapAt(double upperBound) {
    if (!isFinite) return 0;
    final wrapped = this % upperBound;
    return wrapped < 0 ? wrapped + upperBound : wrapped;
  }
}

StereoPan constantPowerPan({
  required double x,
  double bias = 0,
  double panWidth = 0.85,
  double oppositeFloor = 0.25,
}) {
  final normalizedPan = (bias + panWidth * x).clamp(-1.0, 1.0);
  final theta = ((normalizedPan + 1.0) / 2.0) * (pi / 2.0);
  var left = cos(theta);
  var right = sin(theta);
  final minFloor = oppositeFloor.clamp(0.0, 0.5);

  if (left.abs() < minFloor) {
    left = left >= 0 ? minFloor : -minFloor;
  }
  if (right.abs() < minFloor) {
    right = right >= 0 ? minFloor : -minFloor;
  }

  final magnitude = sqrt(left * left + right * right);
  if (magnitude > 0) {
    left /= magnitude;
    right /= magnitude;
  }

  return StereoPan(
    left: left.clamp(-1.0, 1.0),
    right: right.clamp(-1.0, 1.0),
  );
}

double spatialDepthToReverb(double depth) =>
    (depth.clamp(0.0, 1.0) * 0.18).clamp(0.0, 0.24);

double rearnessToLowPassCutoffHz(double rearness) {
  final value = rearness.clamp(0.0, 1.0);
  return (18000.0 - (value * 11500.0)).clamp(6500.0, 18000.0);
}

double elevationToEqGainDb(double elevation) =>
    (elevation.clamp(-1.0, 1.0) * 3.0).clamp(-2.5, 2.5);

double headphonesRearCutoffFor(double presetCutoffHz, double depth) =>
    (presetCutoffHz * (1.0 - depth.clamp(0.0, 1.0) * 0.42))
        .clamp(5500.0, 7200.0);

double spatialBiquadWetFor(double rearness, double depth) =>
    (0.2 + 0.75 * rearness.clamp(0.0, 1.0) + 0.05 * depth.clamp(0.0, 1.0))
        .clamp(0.15, 1.0);

class SpatialPresetCatalog {
  const SpatialPresetCatalog._();

  static const SpatialAudioPreset headphonesOrbit = SpatialAudioPreset(
    name: 'Headphones Orbit',
    rotationSeconds: 7.0,
    panWidth: 0.9,
    spatialDepth: 0.74,
    warmthDb: 0.0,
    reverbWet: 0.15,
    lowPassCutoffHz: 9000.0,
    headroomDb: 0.0,
    oppositeFloor: 0.25,
  );

  static const SpatialAudioPreset carClean = SpatialAudioPreset(
    name: 'Car – Clean',
    rotationSeconds: 24,
    panWidth: 0.28,
    spatialDepth: 0.38,
    warmthDb: 1.2,
    reverbWet: 0.03,
    lowPassCutoffHz: 16500.0,
    headroomDb: -1.5,
    oppositeFloor: 0.45,
  );

  static const SpatialAudioPreset speakerWide = SpatialAudioPreset(
    name: 'Speaker Wide',
    rotationSeconds: 16,
    panWidth: 0.6,
    spatialDepth: 0.34,
    warmthDb: 0.8,
    reverbWet: 0.08,
    lowPassCutoffHz: 11800.0,
    headroomDb: -0.5,
    oppositeFloor: 0.25,
  );

  static const SpatialAudioPreset twsInEar = SpatialAudioPreset(
    name: 'TWS · JBL Synergy',
    rotationSeconds: 7.0,
    panWidth: 0.78,
    spatialDepth: 0.38,
    warmthDb: 0.0,
    reverbWet: 0.025,
    lowPassCutoffHz: 18000.0,
    headroomDb: -1.5,
    oppositeFloor: 0.34,
  );

  static SpatialAudioPreset forProfile(
    OutputProfile profile, {
    SpatialPattern pattern = SpatialPattern.orbit,
  }) {
    final base = switch (profile) {
      OutputProfile.auto => headphonesOrbit,
      OutputProfile.headphones => headphonesOrbit,
      OutputProfile.car => carClean,
      OutputProfile.speaker => speakerWide,
      OutputProfile.tws => twsInEar,
    };

    switch (pattern) {
      case SpatialPattern.orbit:
        return base;
      case SpatialPattern.dome:
        return base.copyWith(
          rotationSeconds: base.rotationSeconds,
          panWidth: (base.panWidth * 0.72).clamp(0.0, 1.0),
          spatialDepth: (base.spatialDepth + 0.2).clamp(0.0, 1.0),
          reverbWet: (base.reverbWet + 0.04)
              .clamp(0.0, profile == OutputProfile.tws ? 0.045 : 0.5),
          lowPassCutoffHz: (base.lowPassCutoffHz * 0.85).clamp(500.0, 18000.0),
        );
      case SpatialPattern.figureEight:
        return base.copyWith(
          rotationSeconds: base.rotationSeconds * 0.85,
          panWidth: (base.panWidth * 1.18).clamp(0.0, 1.0),
          spatialDepth: (base.spatialDepth + 0.14).clamp(0.0, 1.0),
          reverbWet: (base.reverbWet + 0.02)
              .clamp(0.0, profile == OutputProfile.tws ? 0.045 : 0.5),
          lowPassCutoffHz: (base.lowPassCutoffHz * 0.9).clamp(500.0, 18000.0),
        );
      case SpatialPattern.sway:
        return base.copyWith(
          rotationSeconds: base.rotationSeconds,
          panWidth: (base.panWidth * 0.68).clamp(0.0, 1.0),
          spatialDepth: (base.spatialDepth + 0.12).clamp(0.0, 1.0),
          reverbWet: (base.reverbWet + 0.06)
              .clamp(0.0, profile == OutputProfile.tws ? 0.045 : 0.5),
          lowPassCutoffHz: (base.lowPassCutoffHz * 0.8).clamp(500.0, 18000.0),
        );
      case SpatialPattern.studioStage:
        return base.copyWith(
          rotationSeconds: base.rotationSeconds * 1.05,
          panWidth: (base.panWidth * 0.85).clamp(0.0, 1.0),
          spatialDepth: (base.spatialDepth * 0.75).clamp(0.0, 1.0),
          reverbWet: (base.reverbWet * 0.8)
              .clamp(0.0, profile == OutputProfile.tws ? 0.045 : 0.5),
          lowPassCutoffHz: (base.lowPassCutoffHz * 0.98).clamp(500.0, 18000.0),
        );
      case SpatialPattern.wildBreeze:
        return base.copyWith(
          rotationSeconds: (base.rotationSeconds * 0.92).clamp(4.5, 30.0),
          panWidth: 1.0,
          spatialDepth: 1.0,
          reverbWet: profile == OutputProfile.car ? 0.14 : 0.28,
          lowPassCutoffHz: 18000.0,
          oppositeFloor: profile == OutputProfile.car ? 0.20 : 0.06,
        );
      case SpatialPattern.fsz:
        return base.copyWith(
          rotationSeconds: (base.rotationSeconds * 0.92).clamp(4.5, 30.0),
          panWidth: 1.0,
          spatialDepth: 1.0,
          reverbWet: profile == OutputProfile.car ? 0.14 : 0.24,
          lowPassCutoffHz: 18000.0,
          oppositeFloor: profile == OutputProfile.car ? 0.18 : 0.025,
        );
    }
  }
}

class SpatialPresets {
  const SpatialPresets._();

  static const SpatialAudioPreset defaultHeadphones =
      SpatialPresetCatalog.headphonesOrbit;
  static const SpatialAudioPreset defaultCar = SpatialPresetCatalog.carClean;
  static const SpatialAudioPreset defaultSpeaker =
      SpatialPresetCatalog.speakerWide;
  static const SpatialAudioPreset defaultTws = SpatialPresetCatalog.twsInEar;

  static SpatialAudioPreset fromProfile(OutputProfile profile) =>
      SpatialPresetCatalog.forProfile(profile);
}
