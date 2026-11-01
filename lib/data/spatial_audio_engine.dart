import 'package:flutter_soloud/flutter_soloud.dart';

import '../domain/spatial_audio.dart';

const _underwaterFilterFadeDuration = Duration(milliseconds: 300);

class SpatialAudioEngine {
  SpatialAudioEngine(this._soloud) : _phase = SpatialPhaseIntegrator();

  final SoLoud _soloud;
  final SpatialPhaseIntegrator _phase;
  final Map<int, int> _sourceToHandle = <int, int>{};
  final Map<int, _VoiceDspState> _voiceDspStates = <int, _VoiceDspState>{};
  bool _enabled = false;
  bool _liveSpaceEnabled = false;
  OutputProfile _profile = OutputProfile.headphones;
  SpatialPattern _pattern = SpatialPattern.orbit;
  double _warmthDb = 0.0;
  double? _rotationSeconds;
  double? _panWidth;
  CarSeatPosition _carSeatPosition = CarSeatPosition.center;
  double _liveSpaceWidth = 0.75;
  double _liveSpaceDepth = 0.55;
  LiveSpaceRoomPreset _liveSpacePreset = LiveSpaceRoomPreset.liveHall;

  bool get enabled => _enabled;
  bool get liveSpaceEnabled => _liveSpaceEnabled;
  OutputProfile get profile => _profile;
  SpatialPattern get pattern => _pattern;
  double get phase => _phase.phase;

  double targetVoiceVolume({
    required double baseVolume,
    required double phase,
    required double depth,
  }) =>
      spatialVoiceTargetVolume(
        baseVolume: baseVolume,
        eightDEnabled: _enabled,
        liveSpaceEnabled: _liveSpaceEnabled,
        phase: phase,
        depth: depth,
        profile: _profile,
        pattern: _pattern,
        warmthDb: _warmthDb,
        liveSpaceWidth: _liveSpaceWidth,
        liveSpaceDepth: _liveSpaceDepth,
        liveSpacePreset: _liveSpacePreset,
      );

  void setWarmth(double warmthDb) {
    _warmthDb = warmthDb.clamp(-3.0, 3.0);
  }

  void attach(dynamic handle, int sourceId) {
    if (sourceId <= 0) return;
    _sourceToHandle[sourceId] = handle is int ? handle : sourceId;
  }

  void detach(int sourceId) {
    _sourceToHandle.remove(sourceId);
  }

  void setEnabled(bool enabled) {
    _enabled = enabled;
    if (!enabled) {
      _phase.pause();
    } else {
      _liveSpaceEnabled = false;
      _phase.start();
    }
  }

  void pauseRotation() => _phase.pause();

  void resumeRotation() {
    if (_enabled) _phase.start();
  }

  void setLiveSpaceEnabled(bool enabled) {
    _liveSpaceEnabled = enabled;
    if (enabled) {
      _enabled = false;
      _phase.pause();
    }
  }

  void setLiveSpaceTuning({
    required double width,
    required double depth,
    required LiveSpaceRoomPreset preset,
  }) {
    _liveSpaceWidth = width.clamp(0.0, 1.0);
    _liveSpaceDepth = depth.clamp(0.0, 1.0);
    _liveSpacePreset = preset;
  }

  void setProfile(OutputProfile profile,
      {SpatialPattern pattern = SpatialPattern.orbit,
      double? rotationSeconds,
      double? panWidth,
      CarSeatPosition carSeatPosition = CarSeatPosition.center,
      bool preservePhase = false}) {
    _profile = profile;
    _pattern = pattern;
    _rotationSeconds = rotationSeconds;
    _panWidth = panWidth;
    _carSeatPosition = carSeatPosition;
    if (!preservePhase) _phase.reset(phase: 0);
  }

  void attachSpatialFilters(
    AudioSource source, {
    required SpatialFilterPlan plan,
  }) {
    final filters = source.filters;
    final removesFilterFromActiveSource = source.handles.isNotEmpty &&
        ((filters.biquadFilter.isActive && !plan.biquad) ||
            (filters.equalizerFilter.isActive && !plan.equalizer) ||
            (filters.echoFilter.isActive && !plan.echo) ||
            (filters.freeverbFilter.isActive && !plan.freeverb));
    if (removesFilterFromActiveSource) {
      throw StateError('Cannot remove filters while source voices are active.');
    }
    if (plan.biquad && !filters.biquadFilter.isActive) {
      filters.biquadFilter.activate();
    } else if (!plan.biquad && filters.biquadFilter.isActive) {
      filters.biquadFilter.deactivate();
    }
    if (plan.equalizer && !filters.equalizerFilter.isActive) {
      filters.equalizerFilter.activate();
    } else if (!plan.equalizer && filters.equalizerFilter.isActive) {
      filters.equalizerFilter.deactivate();
    }
    if (plan.echo && !filters.echoFilter.isActive) {
      filters.echoFilter.activate();
    } else if (!plan.echo && filters.echoFilter.isActive) {
      filters.echoFilter.deactivate();
    }
    if (plan.freeverb && !filters.freeverbFilter.isActive) {
      filters.freeverbFilter.activate();
    } else if (!plan.freeverb && filters.freeverbFilter.isActive) {
      filters.freeverbFilter.deactivate();
    }
  }

  void detachSpatialFilters(AudioSource source) {
    if (source.handles.isNotEmpty) {
      throw StateError('Cannot detach filters while source voices are active.');
    }
    final filters = source.filters;
    if (filters.biquadFilter.isActive) filters.biquadFilter.deactivate();
    if (filters.equalizerFilter.isActive) filters.equalizerFilter.deactivate();
    if (filters.echoFilter.isActive) filters.echoFilter.deactivate();
    if (filters.freeverbFilter.isActive) filters.freeverbFilter.deactivate();
  }

  void update(double dtSeconds) {
    if (_enabled && dtSeconds > 0 && _phase.isRunning) {
      _phase.syncToClock(rotationSeconds: _effectivePreset.rotationSeconds);
    }
  }

  SpatialAudioPreset get _effectivePreset {
    final profilePreset = SpatialPresetCatalog.forProfile(_profile);
    final patternPreset =
        SpatialPresetCatalog.forProfile(_profile, pattern: _pattern);
    final patternRotationScale =
        patternPreset.rotationSeconds / profilePreset.rotationSeconds;
    final patternWidthScale = profilePreset.panWidth == 0
        ? 1.0
        : patternPreset.panWidth / profilePreset.panWidth;
    final panWidth = _profile == OutputProfile.tws
        ? ((_panWidth ?? profilePreset.panWidth) * patternWidthScale)
            .clamp(0.15, 0.88)
        : ((_panWidth ?? profilePreset.panWidth) * patternWidthScale)
            .clamp(0.0, 1.0);
    return patternPreset.copyWith(
      rotationSeconds: (_rotationSeconds ?? profilePreset.rotationSeconds) *
          patternRotationScale,
      panWidth: panWidth,
    );
  }

  void applyEightDVoice(
    SoundHandle handle, {
    AudioSource? source,
    required double phase,
    double depth = 0.0,
    double volume = 1.0,
    bool force = false,
    bool updateVolume = true,
  }) {
    if (!_enabled && !force) return;
    if (!_soloud.getIsValidVoiceHandle(handle)) return;

    final preset = _effectivePreset;
    final normalizedDepth = depth.clamp(0.0, 1.0);
    final isTws = _profile == OutputProfile.tws;
    final coordinates = spatialCoordinatesFor(_pattern, phase);

    final pan = constantPowerPan(
      x: coordinates.x,
      bias: _profile == OutputProfile.car
          ? switch (_carSeatPosition) {
              CarSeatPosition.center => 0.0,
              CarSeatPosition.driver => -0.25,
              CarSeatPosition.passenger => 0.25,
            }
          : 0.0,
      panWidth: preset.panWidth,
      oppositeFloor: preset.oppositeFloor,
    );

    final left = pan.left.clamp(-1.0, 1.0);
    final right = pan.right.clamp(-1.0, 1.0);
    _soloud.setPanAbsolute(handle, left, right);

    final highFrequencyCeiling = isTws ||
            _profile == OutputProfile.headphones ||
            _profile == OutputProfile.auto
        ? 18000.0
        : 16500.0;
    final rearCutoff = isTws
        ? 7800.0 + normalizedDepth * 1200.0
        : _profile == OutputProfile.car
            ? (preset.lowPassCutoffHz * (1.0 - normalizedDepth * 0.25))
                .clamp(11500.0, 15500.0)
            : _profile == OutputProfile.headphones ||
                    _profile == OutputProfile.auto
                ? headphonesRearCutoffFor(
                    preset.lowPassCutoffHz,
                    normalizedDepth,
                  )
                : (preset.lowPassCutoffHz * (1.0 - normalizedDepth * 0.42))
                    .clamp(7800.0, 10500.0);
    final lowPass = (highFrequencyCeiling -
            (highFrequencyCeiling - rearCutoff) * coordinates.rearness +
            1000.0 * coordinates.elevation * (1.0 - coordinates.rearness))
        .clamp(500.0, highFrequencyCeiling);
    final centerArch = (1.0 - coordinates.x * coordinates.x).clamp(0.0, 1.0);
    final reverbWet = (preset.reverbWet *
                (0.35 * (1.0 - coordinates.rearness) +
                    (0.9 + normalizedDepth * 0.8) * coordinates.rearness) +
            0.05 * coordinates.elevation +
            0.06 * centerArch +
            0.08 * coordinates.rearness)
        .clamp(0.0, isTws ? 0.14 : 0.45);
    final biquadWet =
        spatialBiquadWetFor(coordinates.rearness, normalizedDepth);
    final roomSize =
        (preset.spatialDepth * 0.7 + 0.2 + 0.05 * coordinates.elevation)
            .clamp(0.0, 1.0);
    final effectiveVolume = spatialVoiceTargetVolume(
      baseVolume: volume,
      eightDEnabled: true,
      liveSpaceEnabled: false,
      phase: phase,
      depth: normalizedDepth,
      profile: _profile,
      pattern: _pattern,
      warmthDb: _warmthDb,
      liveSpaceWidth: _liveSpaceWidth,
      liveSpaceDepth: _liveSpaceDepth,
      liveSpacePreset: _liveSpacePreset,
    );

    final previous = _voiceDspStates[handle.id];
    final lowPassChanged =
        force || previous == null || !_near(previous.lowPass, lowPass, 20.0);
    final reverbWetChanged = force ||
        previous == null ||
        !_near(previous.reverbWet, reverbWet, 0.01);
    final biquadWetChanged = force ||
        previous == null ||
        !_near(previous.biquadWet, biquadWet, 0.01);
    final profileChanged = force || previous?.profile != _profile;
    final modeChanged = force || previous?.liveSpaceEnabled != false;
    final initializeStaticFilters =
        force || previous == null || profileChanged || modeChanged;

    if (source != null &&
        (lowPassChanged ||
            reverbWetChanged ||
            biquadWetChanged ||
            initializeStaticFilters)) {
      _setSourceFilters(
        source,
        handle,
        lowPass,
        biquadWet,
        reverbWet,
        roomSize,
        updateLowPass: lowPassChanged || profileChanged || modeChanged,
        updateBiquadWet: biquadWetChanged,
        updateReverbWet: reverbWetChanged || profileChanged || modeChanged,
        initializeStaticParameters: initializeStaticFilters,
        isTws: isTws,
      );
    }

    final previousVolume = previous?.effectiveVolume;
    if (updateVolume &&
        (force ||
            previousVolume == null ||
            !_near(previousVolume, effectiveVolume, 0.01))) {
      _soloud.setVolume(handle, effectiveVolume);
    }

    _voiceDspStates[handle.id] = _VoiceDspState(
      lowPass: source != null && lowPassChanged ? lowPass : previous?.lowPass,
      biquadWet:
          source != null && biquadWetChanged ? biquadWet : previous?.biquadWet,
      reverbWet:
          source != null && reverbWetChanged ? reverbWet : previous?.reverbWet,
      roomSize: source != null && initializeStaticFilters
          ? roomSize
          : previous?.roomSize,
      profile: _profile,
      liveSpaceEnabled: false,
      liveSpaceWidth: _liveSpaceWidth,
      liveSpaceDepth: _liveSpaceDepth,
      liveSpacePreset: _liveSpacePreset,
      effectiveVolume:
          updateVolume ? effectiveVolume : previous?.effectiveVolume,
    );
  }

  void applyLiveSpaceVoice(
    SoundHandle handle, {
    AudioSource? source,
    double volume = 1.0,
    bool force = false,
    bool updateVolume = true,
  }) {
    if (!_liveSpaceEnabled && !force) return;
    if (!_soloud.getIsValidVoiceHandle(handle)) return;

    final acoustics = LiveSpaceAcoustics.forProfile(
      _profile,
      room: _liveSpacePreset,
      width: _liveSpaceWidth,
      depth: _liveSpaceDepth,
    );

    // Keep wide stereo pan for stage without collapsing the field
    _soloud.setPanAbsolute(handle, 1.0, 1.0);

    final effectiveVolume = spatialVoiceTargetVolume(
      baseVolume: volume,
      eightDEnabled: false,
      liveSpaceEnabled: true,
      phase: 0.0,
      depth: _liveSpaceDepth,
      profile: _profile,
      pattern: _pattern,
      warmthDb: _warmthDb,
      liveSpaceWidth: _liveSpaceWidth,
      liveSpaceDepth: _liveSpaceDepth,
      liveSpacePreset: _liveSpacePreset,
    );

    final previous = _voiceDspStates[handle.id];
    final liveTuningChanged = force ||
        previous == null ||
        !_near(previous.liveSpaceWidth, _liveSpaceWidth, 0.02) ||
        !_near(previous.liveSpaceDepth, _liveSpaceDepth, 0.02) ||
        previous.liveSpacePreset != _liveSpacePreset ||
        previous.profile != _profile ||
        previous.liveSpaceEnabled != true;

    if (source != null && liveTuningChanged) {
      _setLiveSpaceFilters(
        source,
        handle,
        acoustics,
        smoothBiquadTransition:
            _liveSpacePreset == LiveSpaceRoomPreset.underwater ||
                previous?.liveSpacePreset == LiveSpaceRoomPreset.underwater,
      );
    }

    final previousVolume = previous?.effectiveVolume;
    if (updateVolume &&
        (force ||
            previousVolume == null ||
            !_near(previousVolume, effectiveVolume, 0.01))) {
      _soloud.setVolume(handle, effectiveVolume);
    }

    _voiceDspStates[handle.id] = _VoiceDspState(
      lowPass: null,
      reverbWet: acoustics.reverbWet,
      roomSize: acoustics.roomSize,
      profile: _profile,
      liveSpaceEnabled: true,
      liveSpaceWidth: _liveSpaceWidth,
      liveSpaceDepth: _liveSpaceDepth,
      liveSpacePreset: _liveSpacePreset,
      effectiveVolume:
          updateVolume ? effectiveVolume : previous?.effectiveVolume,
    );
  }

  void applyVoice(
    SoundHandle handle, {
    AudioSource? source,
    required double phase,
    double depth = 0.0,
    double volume = 1.0,
    bool force = false,
    bool updateVolume = true,
  }) {
    if (_liveSpaceEnabled) {
      applyLiveSpaceVoice(
        handle,
        source: source,
        volume: volume,
        force: force,
        updateVolume: updateVolume,
      );
    } else if (_enabled || force) {
      applyEightDVoice(
        handle,
        source: source,
        phase: phase,
        depth: depth,
        volume: volume,
        force: force,
        updateVolume: updateVolume,
      );
    }
  }

  void resetVoice(
    SoundHandle handle, {
    AudioSource? source,
    required double volume,
  }) {
    if (!_soloud.getIsValidVoiceHandle(handle)) return;

    _soloud.set3dSourcePosition(handle, 0.0, 0.0, 1.0);
    _soloud.setPanAbsolute(handle, 1.0, 1.0);
    _voiceDspStates.remove(handle.id);
    if (source != null) {
      if (source.filters.biquadFilter.isActive) {
        final biquad = source.filters.biquadFilter;
        if (_liveSpacePreset == LiveSpaceRoomPreset.underwater) {
          biquad.frequency(soundHandle: handle).fadeFilterParameter(
                to: 11500.0,
                time: _underwaterFilterFadeDuration,
              );
          biquad.wet(soundHandle: handle).fadeFilterParameter(
                to: 0.0,
                time: _underwaterFilterFadeDuration,
              );
        } else {
          biquad.wet(soundHandle: handle).value = 0.0;
        }
      }
      if (source.filters.freeverbFilter.isActive) {
        source.filters.freeverbFilter.wet(soundHandle: handle).value = 0.0;
      }
    }
    _soloud.setVolume(handle, volume.clamp(0.0, 1.0));
  }

  void applyVoiceState(
    SoundHandle handle, {
    required double phase,
    double depth = 0.0,
    double volume = 1.0,
  }) =>
      applyVoice(
        handle,
        phase: phase,
        depth: depth,
        volume: volume,
      );

  void _setSourceFilters(
    AudioSource source,
    SoundHandle handle,
    double cutoffHz,
    double biquadWet,
    double reverbWet,
    double roomSize, {
    required bool updateLowPass,
    required bool updateBiquadWet,
    required bool updateReverbWet,
    required bool initializeStaticParameters,
    required bool isTws,
  }) {
    if (spatialDebugEightDFilters && source.filters.biquadFilter.isActive) {
      if (initializeStaticParameters) {
        source.filters.biquadFilter.type(soundHandle: handle).value = 0.0;
        source.filters.biquadFilter.resonance(soundHandle: handle).value = 0.65;
      }
      if (initializeStaticParameters || updateBiquadWet) {
        source.filters.biquadFilter.wet(soundHandle: handle).value = biquadWet;
      }
      if (updateLowPass) {
        final maximumCutoff = isTws
            ? 18500.0
            : _profile == OutputProfile.headphones ||
                    _profile == OutputProfile.auto
                ? 18000.0
                : 16500.0;
        source.filters.biquadFilter.frequency(soundHandle: handle).value =
            cutoffHz.clamp(10.0, maximumCutoff);
      }
    }

    if (spatialDebugEightDFilters && source.filters.freeverbFilter.isActive) {
      if (initializeStaticParameters) {
        source.filters.freeverbFilter.damp(soundHandle: handle).value =
            isTws ? 0.75 : 0.5;
        source.filters.freeverbFilter.width(soundHandle: handle).value = 1.0;
        source.filters.freeverbFilter.roomSize(soundHandle: handle).value =
            roomSize;
      }
      if (updateReverbWet) {
        source.filters.freeverbFilter.wet(soundHandle: handle).value =
            reverbWet.clamp(0.0, 1.0);
      }
    }
  }

  void _setLiveSpaceFilters(
      AudioSource source, SoundHandle handle, LiveSpaceAcoustics acoustics,
      {required bool smoothBiquadTransition}) {
    if (source.filters.biquadFilter.isActive) {
      final biquad = source.filters.biquadFilter;
      biquad.type(soundHandle: handle).value = 0.0;
      if (smoothBiquadTransition) {
        biquad.frequency(soundHandle: handle).fadeFilterParameter(
              to: acoustics.biquadFrequencyHz,
              time: _underwaterFilterFadeDuration,
            );
        biquad.wet(soundHandle: handle).fadeFilterParameter(
              to: acoustics.biquadWet,
              time: _underwaterFilterFadeDuration,
            );
      } else {
        biquad.frequency(soundHandle: handle).value =
            acoustics.biquadFrequencyHz;
        biquad.wet(soundHandle: handle).value = acoustics.biquadWet;
      }
      biquad.resonance(soundHandle: handle).value = acoustics.biquadResonance;
    }

    if (liveSpaceDebugReverb && source.filters.freeverbFilter.isActive) {
      final freeverb = source.filters.freeverbFilter;
      freeverb.damp(soundHandle: handle).value = acoustics.damp;
      freeverb.width(soundHandle: handle).value = acoustics.width;
      freeverb.wet(soundHandle: handle).value = acoustics.reverbWet;
      freeverb.roomSize(soundHandle: handle).value = acoustics.roomSize;
    }

    if (source.filters.echoFilter.isActive) {
      final echo = source.filters.echoFilter;
      if (_liveSpacePreset == LiveSpaceRoomPreset.underwater) {
        echo.wet(soundHandle: handle).value = 0.0;
      } else {
        echo.delay(soundHandle: handle).value = acoustics.echoDelaySeconds;
        echo.decay(soundHandle: handle).value = acoustics.echoDecay;
        echo.filter(soundHandle: handle).value = acoustics.echoFilter;
        echo.wet(soundHandle: handle).value =
            acoustics.echoWet.clamp(0.0, 0.10);
      }
    }

    if (source.filters.equalizerFilter.isActive) {
      final equalizer = source.filters.equalizerFilter;
      if (_liveSpacePreset == LiveSpaceRoomPreset.underwater) {
        equalizer.wet(soundHandle: handle).value = 0.0;
      } else {
        final bands = acoustics.eqBands;
        equalizer.wet(soundHandle: handle).value = 1.0;
        equalizer.band1(soundHandle: handle).value = bands[0];
        equalizer.band2(soundHandle: handle).value = bands[1];
        equalizer.band3(soundHandle: handle).value = bands[2];
        equalizer.band4(soundHandle: handle).value = bands[3];
        equalizer.band5(soundHandle: handle).value = bands[4];
        equalizer.band6(soundHandle: handle).value = bands[5];
        equalizer.band7(soundHandle: handle).value = bands[6];
        equalizer.band8(soundHandle: handle).value = bands[7];
      }
    }
  }

  void dispose() {
    _sourceToHandle.clear();
    _voiceDspStates.clear();
    _phase.pause();
  }

  bool _near(double? left, double right, double threshold) =>
      left != null && (left - right).abs() < threshold;
}

class _VoiceDspState {
  const _VoiceDspState({
    this.lowPass,
    this.biquadWet,
    this.reverbWet,
    this.roomSize,
    this.profile,
    this.liveSpaceEnabled,
    this.liveSpaceWidth,
    this.liveSpaceDepth,
    this.liveSpacePreset,
    required this.effectiveVolume,
  });

  final double? lowPass;
  final double? biquadWet;
  final double? reverbWet;
  final double? roomSize;
  final OutputProfile? profile;
  final bool? liveSpaceEnabled;
  final double? liveSpaceWidth;
  final double? liveSpaceDepth;
  final LiveSpaceRoomPreset? liveSpacePreset;
  final double? effectiveVolume;
}
