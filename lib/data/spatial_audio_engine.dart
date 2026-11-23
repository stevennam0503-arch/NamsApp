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
  double _liveSpaceWidth = defaultLiveSpaceWidth;
  double _liveSpaceDepth = defaultLiveSpaceDepth;
  LiveSpaceRoomPreset _liveSpacePreset = LiveSpaceRoomPreset.liveHall;
  LiveSpaceTonePreset _liveSpaceTone = LiveSpaceTonePreset.balanced;
  bool _globalBiquadActive = false;
  bool _globalEqualizerActive = false;
  bool _globalEchoActive = false;
  bool _globalFreeverbActive = false;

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
        liveSpaceTone: _liveSpaceTone,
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
    required LiveSpaceTonePreset tone,
  }) {
    _liveSpaceWidth = width.clamp(0.0, 1.0);
    _liveSpaceDepth = depth.clamp(0.0, 1.0);
    _liveSpacePreset = preset;
    _liveSpaceTone = tone;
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

  ({
    ({bool Function() isActive, void Function() activate}) biquad,
    ({bool Function() isActive, void Function() activate}) equalizer,
    ({bool Function() isActive, void Function() activate}) echo,
    ({bool Function() isActive, void Function() activate}) freeverb,
    ({bool Function() isActive, void Function() activate}) pitchShift,
  }) sourceFilterControls(AudioSource source) {
    final filters = source.filters;
    return (
      biquad: (
        isActive: () => filters.biquadFilter.isActive,
        activate: filters.biquadFilter.activate,
      ),
      equalizer: (
        isActive: () => filters.equalizerFilter.isActive,
        activate: filters.equalizerFilter.activate,
      ),
      echo: (
        isActive: () => filters.echoFilter.isActive,
        activate: filters.echoFilter.activate,
      ),
      freeverb: (
        isActive: () => filters.freeverbFilter.isActive,
        activate: filters.freeverbFilter.activate,
      ),
      pitchShift: (
        isActive: () => filters.pitchShiftFilter.isActive,
        activate: filters.pitchShiftFilter.activate,
      ),
    );
  }

  ({
    ({
      bool Function() isActive,
      void Function() activate,
      void Function() deactivate,
    }) biquad,
    ({
      bool Function() isActive,
      void Function() activate,
      void Function() deactivate,
    }) equalizer,
    ({
      bool Function() isActive,
      void Function() activate,
      void Function() deactivate,
    }) echo,
    ({
      bool Function() isActive,
      void Function() activate,
      void Function() deactivate,
    }) freeverb,
  }) globalFilterControls() {
    final filters = _soloud.filters;
    return (
      biquad: (
        isActive: () => filters.biquadResonantFilter.isActive,
        activate: filters.biquadResonantFilter.activate,
        deactivate: filters.biquadResonantFilter.deactivate,
      ),
      equalizer: (
        isActive: () => filters.equalizerFilter.isActive,
        activate: filters.equalizerFilter.activate,
        deactivate: filters.equalizerFilter.deactivate,
      ),
      echo: (
        isActive: () => filters.echoFilter.isActive,
        activate: filters.echoFilter.activate,
        deactivate: filters.echoFilter.deactivate,
      ),
      freeverb: (
        isActive: () => filters.freeverbFilter.isActive,
        activate: filters.freeverbFilter.activate,
        deactivate: filters.freeverbFilter.deactivate,
      ),
    );
  }

  void initializeActivatedGlobalFilter(String kind) {
    final filters = _soloud.filters;
    switch (kind) {
      case 'biquad':
        final biquad = filters.biquadResonantFilter;
        biquad.wet.value = 0.0;
        biquad.type.value = 0.0;
        biquad.frequency.value = 16000.0;
        biquad.resonance.value = 0.65;
      case 'freeverb':
        final freeverb = filters.freeverbFilter;
        freeverb.wet.value = 0.0;
        freeverb.damp.value = 0.5;
        freeverb.width.value = 1.0;
        freeverb.roomSize.value = 0.35;
      case 'echo':
        final echo = filters.echoFilter;
        echo.wet.value = 0.0;
        echo.delay.value = 0.08;
        echo.decay.value = 0.25;
        echo.filter.value = 0.5;
      case 'equalizer':
        filters.equalizerFilter.wet.value = 0.0;
    }
  }

  void resetGlobalFilterCache() {
    _globalBiquadActive = false;
    _globalEqualizerActive = false;
    _globalEchoActive = false;
    _globalFreeverbActive = false;
    _voiceDspStates.clear();
  }

  void syncGlobalSpatialFilters(SpatialFilterPlan plan) {
    final controls = globalFilterControls();

    if (plan.biquad && !controls.biquad.isActive()) {
      controls.biquad.activate();
      initializeActivatedGlobalFilter('biquad');
    }
    _globalBiquadActive = plan.biquad;

    if (plan.freeverb && !controls.freeverb.isActive()) {
      controls.freeverb.activate();
      initializeActivatedGlobalFilter('freeverb');
    }
    _globalFreeverbActive = plan.freeverb;

    if (plan.equalizer && !controls.equalizer.isActive()) {
      controls.equalizer.activate();
      initializeActivatedGlobalFilter('equalizer');
    }
    _globalEqualizerActive = plan.equalizer;

    if (plan.echo && !controls.echo.isActive()) {
      controls.echo.activate();
      initializeActivatedGlobalFilter('echo');
    }
    _globalEchoActive = plan.echo;

    // Deactivate unneeded global filters in reverse activation order so SoLoud
    // removes from the tail of the global filter array without slot shifting.
    if (!plan.echo && controls.echo.isActive()) {
      controls.echo.deactivate();
    }
    if (!plan.equalizer && controls.equalizer.isActive()) {
      controls.equalizer.deactivate();
    }
    if (!plan.freeverb && controls.freeverb.isActive()) {
      controls.freeverb.deactivate();
    }
    if (!plan.biquad && controls.biquad.isActive()) {
      controls.biquad.deactivate();
    }

    if (!plan.biquad && !plan.freeverb && !plan.equalizer && !plan.echo) {
      _voiceDspStates.clear();
    }
  }

  void attachSpatialFilters(
    AudioSource source, {
    required SpatialFilterPlan plan,
    bool syncGlobal = true,
  }) {
    final filters = sourceFilterControls(source);
    final removesFilter = (filters.biquad.isActive() && !plan.biquad) ||
        (filters.equalizer.isActive() && !plan.equalizer) ||
        (filters.echo.isActive() && !plan.echo) ||
        (filters.freeverb.isActive() && !plan.freeverb) ||
        (filters.pitchShift.isActive() && !plan.pitchShift);
    if (removesFilter) {
      throw StateError(
        'Cannot remove per-source filters from an AudioSource; replace it instead.',
      );
    }
    if (plan.pitchShift && !filters.pitchShift.isActive()) {
      filters.pitchShift.activate();
    }
    if (syncGlobal) {
      syncGlobalSpatialFilters(plan);
    }
  }

  bool pitchShiftFilterActive(AudioSource source) =>
      sourceFilterControls(source).pitchShift.isActive();

  void setPitchShiftFilterActive(
    AudioSource source, {
    required bool active,
  }) {
    final filter = sourceFilterControls(source).pitchShift;
    if (active && !filter.isActive()) {
      filter.activate();
    } else if (!active && filter.isActive()) {
      throw StateError(
        'Cannot deactivate pitch-shift filter on an existing AudioSource.',
      );
    }
  }

  void setPitchShiftForVoice(
    AudioSource source,
    SoundHandle handle, {
    required double shift,
    required double wet,
  }) {
    final filter = source.filters.pitchShiftFilter;
    if (wet == 0) {
      filter.wet(soundHandle: handle).value = 0.0;
      return;
    }
    filter.shift(soundHandle: handle).value = shift;
    filter.wet(soundHandle: handle).value = wet;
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
    bool updateFilters = true,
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
    final previous = _voiceDspStates[handle.id];
    if (force ||
        previous == null ||
        !_near(previous.panLeft, left, 0.002) ||
        !_near(previous.panRight, right, 0.002)) {
      _soloud.setPanAbsolute(handle, left, right);
    }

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
      liveSpaceTone: _liveSpaceTone,
    );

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

    if (updateFilters &&
        (lowPassChanged ||
            reverbWetChanged ||
            biquadWetChanged ||
            initializeStaticFilters)) {
      _setSourceFilters(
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
      panLeft: left,
      panRight: right,
      lowPass: updateFilters && lowPassChanged ? lowPass : previous?.lowPass,
      biquadWet:
          updateFilters && biquadWetChanged ? biquadWet : previous?.biquadWet,
      reverbWet:
          updateFilters && reverbWetChanged ? reverbWet : previous?.reverbWet,
      roomSize: updateFilters && initializeStaticFilters
          ? roomSize
          : previous?.roomSize,
      profile: _profile,
      liveSpaceEnabled: false,
      liveSpaceWidth: _liveSpaceWidth,
      liveSpaceDepth: _liveSpaceDepth,
      liveSpacePreset: _liveSpacePreset,
      liveSpaceTone: _liveSpaceTone,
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
    bool updateFilters = true,
  }) {
    if (!_liveSpaceEnabled && !force) return;
    if (!_soloud.getIsValidVoiceHandle(handle)) return;

    final acoustics = LiveSpaceAcoustics.forProfile(
      _profile,
      room: _liveSpacePreset,
      width: _liveSpaceWidth,
      depth: _liveSpaceDepth,
      tone: _liveSpaceTone,
      debugEq: liveSpaceDebugEq,
    );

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
      liveSpaceTone: _liveSpaceTone,
    );

    final previous = _voiceDspStates[handle.id];
    final liveTuningChanged = force ||
        previous == null ||
        !_near(previous.liveSpaceWidth, _liveSpaceWidth, 0.02) ||
        !_near(previous.liveSpaceDepth, _liveSpaceDepth, 0.02) ||
        previous.liveSpacePreset != _liveSpacePreset ||
        previous.liveSpaceTone != _liveSpaceTone ||
        previous.profile != _profile ||
        previous.liveSpaceEnabled != true;

    if (updateFilters && liveTuningChanged) {
      _setLiveSpaceFilters(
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
      liveSpaceTone: _liveSpaceTone,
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

    final clampedVolume = volume.clamp(0.0, 1.0).toDouble();
    _soloud.setVolume(handle, clampedVolume);
    if (clampedVolume >= 0.01) {
      _soloud.set3dSourcePosition(handle, 0.0, 0.0, 1.0);
    }
    _soloud.setPanAbsolute(handle, 1.0, 1.0);
    _voiceDspStates.remove(handle.id);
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
    final filters = _soloud.filters;
    if (initializeStaticParameters && _globalEqualizerActive) {
      filters.equalizerFilter.wet.value = equalizerWetForSpatialMode(
        liveSpaceEnabled: false,
        room: _liveSpacePreset,
        tone: _liveSpaceTone,
      );
    }
    if (initializeStaticParameters && _globalEchoActive) {
      filters.echoFilter.wet.value = 0.0;
    }

    if (spatialDebugEightDFilters && _globalBiquadActive) {
      final biquad = filters.biquadResonantFilter;
      if (initializeStaticParameters) {
        biquad.type.value = 0.0;
        biquad.resonance.value = 0.65;
      }
      if (initializeStaticParameters || updateBiquadWet) {
        biquad.wet.value = biquadWet.clamp(0.0, 1.0);
      }
      if (updateLowPass) {
        biquad.frequency.value = cutoffHz.clamp(10.0, 16000.0);
      }
    }

    if (spatialDebugEightDFilters && _globalFreeverbActive) {
      final freeverb = filters.freeverbFilter;
      if (initializeStaticParameters) {
        freeverb.damp.value = isTws ? 0.75 : 0.5;
        freeverb.width.value = 1.0;
        freeverb.roomSize.value = roomSize.clamp(0.0, 1.0);
      }
      if (updateReverbWet) {
        freeverb.wet.value = reverbWet.clamp(0.0, 1.0);
      }
    }
  }

  void _setLiveSpaceFilters(
    LiveSpaceAcoustics acoustics, {
    required bool smoothBiquadTransition,
  }) {
    final filters = _soloud.filters;
    if (_globalBiquadActive) {
      final biquad = filters.biquadResonantFilter;
      biquad.type.value = 0.0;
      final frequency = biquad.frequency;
      final wet = biquad.wet;
      final targetFrequency = acoustics.biquadFrequencyHz.clamp(10.0, 16000.0);
      final targetWet = acoustics.biquadWet.clamp(0.0, 1.0);
      if (smoothBiquadTransition) {
        try {
          frequency.fadeFilterParameter(
            to: targetFrequency,
            time: _underwaterFilterFadeDuration,
          );
        } on Object {
          frequency.value = targetFrequency;
        }
        try {
          wet.fadeFilterParameter(
            to: targetWet,
            time: _underwaterFilterFadeDuration,
          );
        } on Object {
          wet.value = targetWet;
        }
      } else {
        frequency.value = targetFrequency;
        wet.value = targetWet;
      }
      biquad.resonance.value = acoustics.biquadResonance.clamp(0.1, 20.0);
    }

    if (liveSpaceDebugReverb && _globalFreeverbActive) {
      final freeverb = filters.freeverbFilter;
      freeverb.damp.value = acoustics.damp;
      freeverb.width.value = acoustics.width;
      freeverb.wet.value = acoustics.reverbWet.clamp(0.0, 1.0);
      freeverb.roomSize.value = acoustics.roomSize.clamp(0.0, 1.0);
    }

    if (_globalEchoActive) {
      final echo = filters.echoFilter;
      if (_liveSpacePreset == LiveSpaceRoomPreset.underwater) {
        echo.wet.value = 0.0;
      } else {
        echo.delay.value = acoustics.echoDelaySeconds;
        echo.decay.value = acoustics.echoDecay;
        echo.filter.value = acoustics.echoFilter;
        echo.wet.value = acoustics.echoWet.clamp(0.0, 0.10);
      }
    }

    if (_globalEqualizerActive) {
      final equalizer = filters.equalizerFilter;
      final eqWet = equalizerWetForSpatialMode(
        liveSpaceEnabled: true,
        room: _liveSpacePreset,
        tone: _liveSpaceTone,
        debugEq: liveSpaceDebugEq,
      );
      equalizer.wet.value = eqWet;
      if (eqWet > 0) {
        final bands = acoustics.eqBands;
        equalizer.band1.value = bands[0];
        equalizer.band2.value = bands[1];
        equalizer.band3.value = bands[2];
        equalizer.band4.value = bands[3];
        equalizer.band5.value = bands[4];
        equalizer.band6.value = bands[5];
        equalizer.band7.value = bands[6];
        equalizer.band8.value = bands[7];
      }
    }
  }

  void dispose() {
    _sourceToHandle.clear();
    resetGlobalFilterCache();
    _phase.pause();
  }

  bool _near(double? left, double right, double threshold) =>
      left != null && (left - right).abs() < threshold;
}

class _VoiceDspState {
  const _VoiceDspState({
    this.panLeft,
    this.panRight,
    this.lowPass,
    this.biquadWet,
    this.reverbWet,
    this.roomSize,
    this.profile,
    this.liveSpaceEnabled,
    this.liveSpaceWidth,
    this.liveSpaceDepth,
    this.liveSpacePreset,
    this.liveSpaceTone,
    required this.effectiveVolume,
  });

  final double? panLeft;
  final double? panRight;
  final double? lowPass;
  final double? biquadWet;
  final double? reverbWet;
  final double? roomSize;
  final OutputProfile? profile;
  final bool? liveSpaceEnabled;
  final double? liveSpaceWidth;
  final double? liveSpaceDepth;
  final LiveSpaceRoomPreset? liveSpacePreset;
  final LiveSpaceTonePreset? liveSpaceTone;
  final double? effectiveVolume;
}
