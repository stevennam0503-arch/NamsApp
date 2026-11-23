import 'dart:math';

import 'package:eight_d_pulse_player/core/app_constants.dart';
import 'package:eight_d_pulse_player/domain/app_settings.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:eight_d_pulse_player/domain/spatial_audio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('uses a 7-second default orbit period', () {
    expect(const AppSettings().orbitSpeedSeconds, 7);
    expect(spatialAudioRotationSeconds, 7);
    expect(SpatialPresetCatalog.headphonesOrbit.rotationSeconds, 7.0);
    expect(SpatialPresetCatalog.headphonesOrbit.panWidth, 0.9);
    expect(SpatialPresetCatalog.headphonesOrbit.oppositeFloor, 0.25);
    expect(SpatialPresetCatalog.twsInEar.rotationSeconds, 7.0);
    expect(
      SpatialPresetCatalog.forProfile(
        OutputProfile.headphones,
        pattern: SpatialPattern.dome,
      ).rotationSeconds,
      7.0,
    );
    expect(
      SpatialPresetCatalog.forProfile(
        OutputProfile.headphones,
        pattern: SpatialPattern.sway,
      ).rotationSeconds,
      7.0,
    );
    expect(
      SpatialPresetCatalog.forProfile(
        OutputProfile.headphones,
        pattern: SpatialPattern.figureEight,
      ).rotationSeconds,
      closeTo(5.95, 1e-9),
    );
    expect(
      SpatialPresetCatalog.forProfile(
        OutputProfile.headphones,
        pattern: SpatialPattern.studioStage,
      ).rotationSeconds,
      closeTo(7.35, 1e-9),
    );
  });

  group('SpatialPhaseIntegrator', () {
    test('continues without a discontinuous jump when the period changes', () {
      final integrator = SpatialPhaseIntegrator(initialPhase: 0.2);
      integrator.advanceBySeconds(1.0, rotationSeconds: 4.0);
      final afterFourSeconds = integrator.phase;
      integrator.advanceBySeconds(1.0, rotationSeconds: 6.0);
      expect(afterFourSeconds, inInclusiveRange(0.0, 2 * pi));
      expect(
        (integrator.phase - (afterFourSeconds + (2 * pi) / 6.0)).abs(),
        lessThan(1e-9),
      );
    });

    test('resumes and pauses without a phase jump', () {
      final integrator = SpatialPhaseIntegrator(initialPhase: 0.1);
      integrator.start();
      integrator.advanceBySeconds(0.5, rotationSeconds: 8.0);
      integrator.pause();
      final paused = integrator.phase;
      integrator.start();
      integrator.advanceBySeconds(0.25, rotationSeconds: 8.0);
      expect(paused, inInclusiveRange(0.0, 2 * pi));
      expect(integrator.phase, greaterThan(paused));
    });
  });

  group('constantPowerPan', () {
    test('keeps total power within 0.5 dB across the full orbit', () {
      final powers = <double>[];
      for (var x = -1.0; x <= 1.0; x += 0.1) {
        final pan = constantPowerPan(x: x, bias: 0.0, panWidth: 1.0);
        final power = pan.left * pan.left + pan.right * pan.right;
        expect(pan.left, inInclusiveRange(0.0, 1.0));
        expect(pan.right, inInclusiveRange(0.0, 1.0));
        powers.add(10.0 * log(power.clamp(1e-9, 1.0)) / ln10);
      }
      final maxDb = powers.reduce(max);
      final minDb = powers.reduce(min);
      expect((maxDb - minDb).abs(), lessThanOrEqualTo(0.5));
    });
  });

  group('restored Headphones/Auto 8D tuning', () {
    test('restores pan spread and opposing-ear floor', () {
      final preset = SpatialPresetCatalog.headphonesOrbit;

      expect(preset.panWidth, 0.9);
      expect(preset.oppositeFloor, 0.25);
      expect(preset.rotationSeconds, 7.0);
    });

    test('restores the rear cutoff and phase-dependent biquad wet', () {
      expect(headphonesRearCutoffFor(9000.0, 0.0), 7200.0);
      expect(headphonesRearCutoffFor(9000.0, 1.0), 5500.0);
      expect(spatialBiquadWetFor(0.0, 0.0), 0.2);
      expect(spatialBiquadWetFor(0.5, 0.5), 0.6);
      expect(spatialBiquadWetFor(1.0, 1.0), 1.0);
    });
  });

  group('spatialCoordinatesFor', () {
    test('orbits from behind to directly in front', () {
      final front = spatialCoordinatesFor(SpatialPattern.orbit, 0.0);
      final rear = spatialCoordinatesFor(SpatialPattern.orbit, pi);

      expect(front.frontBack, closeTo(1.0, 1e-9));
      expect(front.rearness, closeTo(0.0, 1e-9));
      expect(rear.frontBack, closeTo(-1.0, 1e-9));
      expect(rear.rearness, closeTo(1.0, 1e-9));
      expect(front.elevation, closeTo(0.70, 1e-9));
      expect(rear.elevation, closeTo(0.48, 1e-9));
    });

    test('raises the dome above the head and converges its horizontal axis',
        () {
      final overCenter = spatialCoordinatesFor(SpatialPattern.dome, 0.0);
      final atEar = spatialCoordinatesFor(SpatialPattern.dome, pi / 2.0);

      expect(overCenter.elevation, closeTo(1.0, 1e-9));
      expect(atEar.elevation, closeTo(0.25, 1e-9));
      expect(overCenter.frontBack, closeTo(0.9, 1e-9));
      expect(atEar.frontBack, closeTo(0.0, 1e-9));
      expect(atEar.x, closeTo(0.92, 1e-9));
    });

    test(
        'uses a front-biased stage for sway and figure eight front/back motion',
        () {
      final swayRear = spatialCoordinatesFor(SpatialPattern.sway, pi);
      final figureEightFront =
          spatialCoordinatesFor(SpatialPattern.figureEight, pi / 4.0);
      final figureEightRear =
          spatialCoordinatesFor(SpatialPattern.figureEight, -pi / 4.0);

      expect(swayRear.frontBack, closeTo(-0.5, 1e-9));
      expect(figureEightFront.frontBack, closeTo(1.0, 1e-9));
      expect(figureEightRear.frontBack, closeTo(-1.0, 1e-9));
    });
  });

  group('SpatialPresetCatalog', () {
    test('keeps preset values inside supported ranges', () {
      final outputProfiles = [
        OutputProfile.auto,
        OutputProfile.headphones,
        OutputProfile.car,
        OutputProfile.speaker,
        OutputProfile.tws,
      ];
      for (final profile in outputProfiles) {
        final preset = SpatialPresetCatalog.forProfile(profile);
        expect(preset.rotationSeconds, inInclusiveRange(5.95, 30.0));
        expect(preset.panWidth, inInclusiveRange(0.0, 1.0));
        expect(preset.spatialDepth, inInclusiveRange(0.0, 1.0));
      }
    });

    test('keeps the TWS preset centered and reverb-light for every pattern',
        () {
      final tws = SpatialPresetCatalog.twsInEar;
      expect(tws.oppositeFloor, 0.34);
      expect(tws.rotationSeconds, 7.0);
      expect(tws.panWidth, 0.78);
      expect(tws.headroomDb, inInclusiveRange(-1.5, -1.0));
      expect(tws.lowPassCutoffHz, greaterThanOrEqualTo(17500));

      const expectedWidthScales = {
        SpatialPattern.orbit: 1.0,
        SpatialPattern.dome: 0.72,
        SpatialPattern.figureEight: 1.18,
        SpatialPattern.sway: 0.68,
        SpatialPattern.studioStage: 0.85,
      };
      const expectedReverb = {
        SpatialPattern.orbit: 0.025,
        SpatialPattern.dome: 0.045,
        SpatialPattern.figureEight: 0.045,
        SpatialPattern.sway: 0.045,
        SpatialPattern.studioStage: 0.02,
      };
      for (final pattern in SpatialPattern.values) {
        final preset = SpatialPresetCatalog.forProfile(
          OutputProfile.tws,
          pattern: pattern,
        );
        if (pattern == SpatialPattern.wildBreeze ||
            pattern == SpatialPattern.fsz) {
          expect(preset.panWidth, 1.0);
          expect(preset.oppositeFloor, lessThanOrEqualTo(0.10));
          expect(preset.reverbWet, greaterThan(0.15));
          continue;
        }
        expect(
          preset.panWidth,
          closeTo(tws.panWidth * expectedWidthScales[pattern]!, 1e-9),
        );
        expect(preset.reverbWet, closeTo(expectedReverb[pattern]!, 1e-9));
        expect(preset.reverbWet, lessThanOrEqualTo(0.045));
      }
    });
  });

  group('spatialFilterPlan', () {
    test('keeps EQ disabled for every spatial mode and tone', () {
      expect(
        equalizerWetForSpatialMode(
          liveSpaceEnabled: false,
          room: LiveSpaceRoomPreset.liveHall,
          tone: LiveSpaceTonePreset.acoustic,
        ),
        0.0,
      );
      expect(
        equalizerWetForSpatialMode(
          liveSpaceEnabled: false,
          room: LiveSpaceRoomPreset.underwater,
          tone: LiveSpaceTonePreset.acoustic,
        ),
        0.0,
      );
      expect(
        equalizerWetForSpatialMode(
          liveSpaceEnabled: true,
          room: LiveSpaceRoomPreset.liveHall,
          tone: LiveSpaceTonePreset.balanced,
        ),
        0.0,
      );
      expect(
        equalizerWetForSpatialMode(
          liveSpaceEnabled: true,
          room: LiveSpaceRoomPreset.liveHall,
          tone: LiveSpaceTonePreset.acoustic,
        ),
        0.0,
      );
      expect(
        equalizerWetForSpatialMode(
          liveSpaceEnabled: true,
          room: LiveSpaceRoomPreset.liveHall,
          tone: LiveSpaceTonePreset.acoustic,
          debugEq: true,
        ),
        0.0,
      );
      expect(
        equalizerWetForSpatialMode(
          liveSpaceEnabled: true,
          room: LiveSpaceRoomPreset.underwater,
          tone: LiveSpaceTonePreset.acoustic,
        ),
        0.0,
      );
      expect(
        spatialFilterPlan(
          eightDEnabled: false,
          liveSpaceEnabled: true,
          liveSpaceTone: LiveSpaceTonePreset.acoustic,
          liveSpaceRoom: LiveSpaceRoomPreset.underwater,
        ).equalizer,
        isFalse,
      );
      expect(
        spatialFilterPlan(
          eightDEnabled: false,
          liveSpaceEnabled: true,
          debugEq: true,
        ).equalizer,
        isFalse,
      );
      expect(
        spatialFilterPlan(
          eightDEnabled: false,
          liveSpaceEnabled: true,
          debugEq: true,
          liveSpaceRoom: LiveSpaceRoomPreset.underwater,
        ).equalizer,
        isFalse,
      );
    });

    test('disables baseline filters when spatial effects are off', () {
      expect(lazyBaselineFilters, isTrue);
      for (final mode in [
        (eightD: false, liveSpace: false),
        (eightD: true, liveSpace: false),
        (eightD: false, liveSpace: true),
      ]) {
        for (final tone in LiveSpaceTonePreset.values) {
          final plan = spatialFilterPlan(
            eightDEnabled: mode.eightD,
            liveSpaceEnabled: mode.liveSpace,
            liveSpaceTone: tone,
          );
          final spatialActive = mode.eightD || mode.liveSpace;
          expect(plan.biquad, spatialActive);
          expect(plan.equalizer, isFalse);
          expect(plan.freeverb, spatialActive);
          expect(plan.echo, isFalse);
        }
      }
    });

    test('changes filter topology only when spatial effects toggle', () {
      final states = [
        for (final mode in [
          (eightD: false, liveSpace: false),
          (eightD: true, liveSpace: false),
          (eightD: false, liveSpace: true),
        ])
          for (final tone in LiveSpaceTonePreset.values)
            spatialFilterPlan(
              eightDEnabled: mode.eightD,
              liveSpaceEnabled: mode.liveSpace,
              liveSpaceTone: tone,
            ),
      ];
      final balanced = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: true,
      );
      final acoustic = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: true,
        liveSpaceTone: LiveSpaceTonePreset.acoustic,
      );
      expect(
        spatialFilterPlanRequiresVoiceReplacement(balanced, balanced),
        isFalse,
      );
      expect(
        spatialFilterPlanRequiresVoiceReplacement(balanced, acoustic),
        isFalse,
      );
      final off = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: false,
      );
      expect(off.biquad, isFalse);
      expect(off.freeverb, isFalse);
      expect(spatialFilterPlanRequiresVoiceReplacement(off, balanced), isFalse);
      expect(spatialFilterPlanRequiresVoiceReplacement(balanced, off), isFalse);
      expect(
        spatialFilterPlanRequiresVoiceReplacement(
          null,
          states.first,
        ),
        isFalse,
      );
    });

    test('enables pitch shift only when preservation changes speed', () {
      final distorted = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: true,
      );
      final preserved = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: true,
        liveSpacePreservePitch: true,
        liveSpaceSpeed: 1.2,
      );

      expect(distorted.pitchShift, isFalse);
      expect(preserved.pitchShift, isTrue);
      expect(
        spatialFilterPlanRequiresVoiceReplacement(distorted, preserved),
        isTrue,
      );
      expect(
        spatialFilterPlanRequiresVoiceReplacement(null, preserved),
        isTrue,
      );
      expect(
        spatialFilterPlanRequiresVoiceReplacement(preserved, distorted),
        isFalse,
      );
      expect(
        spatialFilterPlan(
          eightDEnabled: false,
          liveSpaceEnabled: false,
          liveSpacePreservePitch: true,
        ).pitchShift,
        isFalse,
      );
    });

    test('attaches pitch shift for explicit pitch automation', () {
      expect(
        spatialFilterPlan(
          eightDEnabled: false,
          liveSpaceEnabled: false,
          pitchSemitones: 2,
        ).pitchShift,
        isTrue,
      );
      expect(
        spatialFilterPlan(
          eightDEnabled: false,
          liveSpaceEnabled: false,
          forceAttachPitchShift: true,
        ).pitchShift,
        isTrue,
      );
      expect(
        spatialFilterPlan(
          eightDEnabled: false,
          liveSpaceEnabled: false,
          pitchSemitones: 0.005,
        ).pitchShift,
        isFalse,
      );
    });

    test('keeps echo disabled for every spatial mode', () {
      final liveSpace = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: true,
        liveSpaceTone: LiveSpaceTonePreset.acoustic,
      );
      final echo = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: true,
        liveSpaceTone: LiveSpaceTonePreset.acoustic,
        debugEcho: true,
        echoEnabled: true,
      );
      final eq = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: true,
        liveSpaceTone: LiveSpaceTonePreset.acoustic,
        debugEq: true,
      );
      final both = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: true,
        liveSpaceTone: LiveSpaceTonePreset.acoustic,
        debugEq: true,
        debugEcho: true,
        echoEnabled: true,
      );

      expect(liveSpace.biquad, isTrue);
      expect(liveSpace.equalizer, isFalse);
      expect(liveSpace.echo, isFalse);
      expect(liveSpace.freeverb, isTrue);
      expect(echo.equalizer, isFalse);
      expect(echo.echo, isFalse);
      expect(eq.equalizer, isFalse);
      expect(eq.echo, isFalse);
      expect(both.equalizer, isFalse);
      expect(both.echo, isFalse);
      expect(
        spatialFilterPlan(
          eightDEnabled: false,
          liveSpaceEnabled: false,
          liveSpaceTone: LiveSpaceTonePreset.acoustic,
          debugEcho: true,
          echoEnabled: true,
        ).echo,
        isFalse,
      );
      expect(
        spatialFilterPlan(
          eightDEnabled: true,
          liveSpaceEnabled: false,
          liveSpaceTone: LiveSpaceTonePreset.acoustic,
          debugEcho: true,
          echoEnabled: true,
        ).echo,
        isFalse,
      );
      expect(
        spatialFilterPlan(
          eightDEnabled: false,
          liveSpaceEnabled: true,
          liveSpaceRoom: LiveSpaceRoomPreset.underwater,
        ).echo,
        isFalse,
      );
    });
  });

  group('LiveSpaceAcoustics', () {
    test('uses profile-specific reverb, room, echo, EQ, and gain tuning', () {
      expect(liveSpaceDebugExtreme, isFalse);
      final headphones = LiveSpaceAcoustics.forProfile(
        OutputProfile.headphones,
      );
      final tws = LiveSpaceAcoustics.forProfile(OutputProfile.tws);
      final car = LiveSpaceAcoustics.forProfile(OutputProfile.car);

      expect(headphones.reverbWet, closeTo(0.43155, 1e-6));
      expect(headphones.reverbWet, lessThanOrEqualTo(0.55));
      expect(headphones.roomSize, closeTo(0.906, 1e-9));
      expect(headphones.damp, 0.22);
      expect(headphones.biquadResonance, 0.707);
      expect(headphones.width, closeTo(0.8875, 1e-9));
      expect(headphones.biquadFrequencyHz, closeTo(11125.0, 1e-9));
      expect(headphones.biquadWet, closeTo(0.2825, 1e-9));
      expect(headphones.echoDelaySeconds, 0.028);
      expect(headphones.echoWet, 0.08);
      expect(headphones.echoDecay, 0.20);
      expect(headphones.echoFilter, 0.35);
      expect(headphones.eqBands, hasLength(8));
      expect(headphones.eqBands, everyElement(1.0));
      expect(headphones.eqPeakGain, 1.0);
      expect(headphones.eqBands.every((gain) => gain >= 0.841 && gain <= 1.189),
          isTrue);
      expect(
        headphones.gainCompensationDb,
        closeTo(
          -20.0 * log(1.15 + 0.75 * headphones.reverbWet) / ln10,
          1e-6,
        ),
      );
      expect(
        pow(10.0, headphones.gainCompensationDb / 20.0),
        inInclusiveRange(0.66, 0.70),
      );

      expect(tws.reverbWet, closeTo(0.359625, 1e-6));
      expect(tws.roomSize, closeTo(0.906, 1e-9));
      expect(tws.damp, 0.28);
      expect(tws.biquadResonance, 0.707);
      expect(tws.echoWet, 0.08);
      expect(
        tws.gainCompensationDb,
        closeTo(
          -20.0 * log(1.15 + 0.75 * tws.reverbWet) / ln10,
          1e-6,
        ),
      );

      expect(car.reverbWet, closeTo(0.30825, 1e-6));
      expect(car.damp, 0.22);
      expect(car.biquadResonance, 0.707);
      expect(
        car.gainCompensationDb,
        closeTo(
          -20.0 * log(1.15 + 0.75 * car.reverbWet) / ln10,
          1e-6,
        ),
      );
    });

    test('width, depth, and room preset change the static stage', () {
      final narrow = LiveSpaceAcoustics.forProfile(
        OutputProfile.headphones,
        width: 0.0,
        depth: 0.0,
        room: LiveSpaceRoomPreset.smallClub,
      );
      final wideDeep = LiveSpaceAcoustics.forProfile(
        OutputProfile.headphones,
        width: 1.0,
        depth: 1.0,
        room: LiveSpaceRoomPreset.openStage,
      );
      final narrowPosition = liveSpaceCoordinatesFor(
        OutputProfile.headphones,
        width: 0.0,
        depth: 0.0,
        room: LiveSpaceRoomPreset.smallClub,
      );
      final deepPosition = liveSpaceCoordinatesFor(
        OutputProfile.headphones,
        width: 1.0,
        depth: 1.0,
        room: LiveSpaceRoomPreset.openStage,
      );

      expect(narrow.width, 0.55);
      expect(wideDeep.width, 1.0);
      expect(wideDeep.reverbWet, 0.55);
      expect(wideDeep.echoWet, 0.08);
      expect(narrow.echoWet, 0.08);
      expect(wideDeep.roomSize, greaterThan(narrow.roomSize));
      expect(deepPosition.frontBack, greaterThan(narrowPosition.frontBack));
      expect(deepPosition.x, 0.0);
    });

    test('debug extreme returns the requested un-clamped values', () {
      final extreme = LiveSpaceAcoustics.forProfile(
        OutputProfile.tws,
        width: 0.0,
        depth: 0.0,
        debugExtreme: true,
      );

      expect(extreme.reverbWet, 0.7);
      expect(extreme.roomSize, 0.95);
      expect(extreme.damp, 0.1);
      expect(extreme.biquadFrequencyHz, 3000.0);
      expect(extreme.biquadWet, 0.8);
      expect(extreme.echoDelaySeconds, 0.026);
      expect(extreme.echoDecay, 0.20);
      expect(extreme.echoFilter, 0.35);
      expect(extreme.echoWet, 0.08);
      expect(extreme.eqPeakGain, 1.18);
      expect(extreme.gainCompensationDb, -3.0);
    });

    test('EQ peak gain follows the selected tone and bands', () {
      for (final tone in LiveSpaceTonePreset.values) {
        final production = LiveSpaceAcoustics.forProfile(
          OutputProfile.headphones,
          tone: tone,
        );
        final debug = LiveSpaceAcoustics.forProfile(
          OutputProfile.headphones,
          tone: tone,
          debugEq: true,
        );

        final expectedPeak = switch (tone) {
          LiveSpaceTonePreset.balanced => 1.0,
          LiveSpaceTonePreset.acoustic => 1.32,
          LiveSpaceTonePreset.bassBoost => 1.38,
        };
        expect(production.eqPeakGain, expectedPeak);
        expect(production.eqPeakGain, production.eqBands.reduce(max));
        expect(debug.eqPeakGain, debug.eqBands.reduce(max));
      }
    });

    test('debug extreme tuning is unchanged by the selected tone', () {
      final results = [
        for (final tone in LiveSpaceTonePreset.values)
          LiveSpaceAcoustics.forProfile(
            OutputProfile.tws,
            width: 0.0,
            depth: 0.0,
            tone: tone,
            debugExtreme: true,
          ),
      ];

      for (final result in results.skip(1)) {
        expect(
          [
            result.reverbWet,
            result.roomSize,
            result.damp,
            result.width,
            result.biquadFrequencyHz,
            result.biquadWet,
            result.biquadResonance,
            result.echoDelaySeconds,
            result.echoWet,
            result.echoDecay,
            result.echoFilter,
            result.eqBands,
            result.eqPeakGain,
            result.gainCompensationDb,
            result.stageDistance,
          ],
          [
            results.first.reverbWet,
            results.first.roomSize,
            results.first.damp,
            results.first.width,
            results.first.biquadFrequencyHz,
            results.first.biquadWet,
            results.first.biquadResonance,
            results.first.echoDelaySeconds,
            results.first.echoWet,
            results.first.echoDecay,
            results.first.echoFilter,
            results.first.eqBands,
            results.first.eqPeakGain,
            results.first.gainCompensationDb,
            results.first.stageDistance,
          ],
        );
      }
    });

    test('underwater room tuning preserves the selected tone EQ bands', () {
      for (final profile in OutputProfile.values) {
        final balanced = LiveSpaceAcoustics.forProfile(
          profile,
          room: LiveSpaceRoomPreset.underwater,
          depth: 0.55,
          width: 0.5,
          tone: LiveSpaceTonePreset.balanced,
        );
        for (final tone in [
          LiveSpaceTonePreset.acoustic,
          LiveSpaceTonePreset.bassBoost,
        ]) {
          final acoustics = LiveSpaceAcoustics.forProfile(
            profile,
            room: LiveSpaceRoomPreset.underwater,
            depth: 0.55,
            width: 0.5,
            tone: tone,
          );
          expect(
            [
              acoustics.reverbWet,
              acoustics.roomSize,
              acoustics.damp,
              acoustics.width,
              acoustics.biquadFrequencyHz,
              acoustics.biquadWet,
              acoustics.biquadResonance,
              acoustics.echoDelaySeconds,
              acoustics.echoWet,
              acoustics.echoDecay,
              acoustics.echoFilter,
              acoustics.gainCompensationDb,
              acoustics.stageDistance,
            ],
            [
              balanced.reverbWet,
              balanced.roomSize,
              balanced.damp,
              balanced.width,
              balanced.biquadFrequencyHz,
              balanced.biquadWet,
              balanced.biquadResonance,
              balanced.echoDelaySeconds,
              balanced.echoWet,
              balanced.echoDecay,
              balanced.echoFilter,
              balanced.gainCompensationDb,
              balanced.stageDistance,
            ],
          );
          expect(
            acoustics.eqBands,
            tone == LiveSpaceTonePreset.acoustic
                ? const [0.92, 1.08, 0.90, 1.02, 1.16, 1.28, 1.32, 1.22]
                : profile == OutputProfile.car
                    ? const [1.28, 1.24, 1.04, 0.94, 0.98, 1.06, 1.10, 1.04]
                    : const [1.38, 1.32, 1.06, 0.92, 0.98, 1.08, 1.12, 1.05],
          );
          expect(
            acoustics.eqPeakGain,
            acoustics.eqBands.reduce(max),
          );
        }
      }
    });

    test('acoustic and bass tones use profile-aware tuning and headroom', () {
      const toneCases = [
        (
          profile: OutputProfile.headphones,
          room: LiveSpaceRoomPreset.liveHall,
          depth: 0.6,
          isCar: false,
        ),
        (
          profile: OutputProfile.car,
          room: LiveSpaceRoomPreset.smallClub,
          depth: 0.4,
          isCar: true,
        ),
      ];
      for (final toneCase in toneCases) {
        final balanced = LiveSpaceAcoustics.forProfile(
          toneCase.profile,
          room: toneCase.room,
          depth: toneCase.depth,
        );
        final acoustic = LiveSpaceAcoustics.forProfile(
          toneCase.profile,
          room: toneCase.room,
          depth: toneCase.depth,
          tone: LiveSpaceTonePreset.acoustic,
        );
        final bass = LiveSpaceAcoustics.forProfile(
          toneCase.profile,
          room: toneCase.room,
          depth: toneCase.depth,
          tone: LiveSpaceTonePreset.bassBoost,
        );
        final normalizedDepth = toneCase.depth;

        expect(
          acoustic.biquadFrequencyHz,
          17500.0,
        );
        expect(
          acoustic.biquadFrequencyHz,
          inInclusiveRange(15500.0, 18500.0),
        );
        expect(
          acoustic.biquadWet,
          0.04,
        );
        expect(acoustic.biquadWet, inInclusiveRange(0.03, 0.12));
        expect(acoustic.biquadResonance, 0.75);
        expect(acoustic.reverbWet, closeTo(balanced.reverbWet * 1.08, 1e-9));
        expect(
          acoustic.damp,
          closeTo((balanced.damp * 0.45).clamp(0.05, 0.18), 1e-9),
        );
        expect(
          acoustic.eqBands,
          const [0.92, 1.08, 0.90, 1.02, 1.16, 1.28, 1.32, 1.22],
        );
        expect(acoustic.eqPeakGain, 1.32);

        expect(
          bass.biquadFrequencyHz,
          closeTo(
            (4800.0 - normalizedDepth * 1200.0).clamp(3200.0, 4800.0),
            1e-9,
          ),
        );
        expect(
          bass.biquadFrequencyHz,
          inInclusiveRange(3200.0, 4800.0),
        );
        expect(
          bass.biquadWet,
          closeTo((0.38 + normalizedDepth * 0.14).clamp(0.35, 0.52), 1e-9),
        );
        expect(bass.biquadWet, inInclusiveRange(0.35, 0.52));
        expect(bass.biquadResonance, 0.80);
        expect(bass.reverbWet, closeTo(balanced.reverbWet * 0.95, 1e-9));
        expect(
          bass.damp,
          closeTo((balanced.damp + 0.25).clamp(0.40, 0.72), 1e-9),
        );
        expect(bass.damp, greaterThanOrEqualTo(balanced.damp));
        expect(
          bass.eqBands,
          toneCase.isCar
              ? const [1.28, 1.24, 1.04, 0.94, 0.98, 1.06, 1.10, 1.04]
              : const [1.38, 1.32, 1.06, 0.92, 0.98, 1.08, 1.12, 1.05],
        );
        expect(bass.eqPeakGain, toneCase.isCar ? 1.28 : 1.38);
        expect(
          acoustic.gainCompensationDb,
          closeTo(
            -20.0 * log(1.15 + 0.75 * acoustic.reverbWet) / ln10,
            1e-9,
          ),
        );
        expect(
          bass.gainCompensationDb,
          closeTo(
            -20.0 * log(1.15 + 0.75 * bass.reverbWet) / ln10,
            1e-9,
          ),
        );
      }
    });

    test('balanced keeps legacy room tuning except for flat EQ bands', () {
      for (final profile in OutputProfile.values) {
        for (final room in LiveSpaceRoomPreset.values) {
          if (room == LiveSpaceRoomPreset.underwater) continue;
          final balanced = LiveSpaceAcoustics.forProfile(
            profile,
            room: room,
            tone: LiveSpaceTonePreset.balanced,
          );
          expect(balanced.eqBands, everyElement(1.0));
          expect(balanced.eqPeakGain, 1.0);
        }
      }
    });

    test('underwater preset scales its muffled tone with depth', () {
      expect(LiveSpaceRoomPreset.values.last, LiveSpaceRoomPreset.underwater);
      expect(underwaterGainOffsetDb, 0.0);
      for (final profile in OutputProfile.values) {
        final shallow = LiveSpaceAcoustics.forProfile(
          profile,
          room: LiveSpaceRoomPreset.underwater,
          depth: 0.0,
          width: 0.5,
          tone: LiveSpaceTonePreset.balanced,
        );
        final middle = LiveSpaceAcoustics.forProfile(
          profile,
          room: LiveSpaceRoomPreset.underwater,
          depth: 0.55,
          width: 0.5,
          tone: LiveSpaceTonePreset.acoustic,
        );
        final deep = LiveSpaceAcoustics.forProfile(
          profile,
          room: LiveSpaceRoomPreset.underwater,
          depth: 1.0,
          width: 0.5,
          tone: LiveSpaceTonePreset.bassBoost,
        );

        expect(shallow.biquadFrequencyHz, closeTo(900.0, 1e-9));
        expect(
          middle.biquadFrequencyHz,
          closeTo(900.0 * pow(350.0 / 900.0, 0.55), 1e-9),
        );
        expect(deep.biquadFrequencyHz, closeTo(350.0, 1e-9));
        expect(
            shallow.biquadFrequencyHz, greaterThan(middle.biquadFrequencyHz));
        expect(middle.biquadFrequencyHz, greaterThan(deep.biquadFrequencyHz));
        expect(shallow.biquadWet, 0.95);
        expect(middle.biquadWet, closeTo(0.9775, 1e-9));
        expect(deep.biquadWet, 1.0);
        expect(shallow.biquadResonance, 1.1);
        expect(middle.biquadResonance, 1.1);
        expect(deep.biquadResonance, 1.1);
        expect(shallow.reverbWet, 0.08);
        expect(middle.reverbWet, closeTo(0.146, 1e-9));
        expect(deep.reverbWet, 0.20);
        expect(shallow.roomSize, 0.42);
        expect(middle.roomSize, closeTo(0.5025, 1e-9));
        expect(deep.roomSize, 0.57);
        expect(shallow.damp, 0.9);
        expect(middle.damp, closeTo(0.845, 1e-9));
        expect(deep.damp, 0.8);
        expect(shallow.width, 0.775);
        expect(middle.width, 0.775);
        expect(deep.width, 0.775);
        expect(shallow.stageDistance, 0.72);
        expect(middle.stageDistance, closeTo(0.885, 1e-9));
        expect(deep.stageDistance, 1.02);
        expect(shallow.eqPeakGain, 1.0);
        expect(middle.eqPeakGain, 1.32);
        expect(deep.eqPeakGain, profile == OutputProfile.car ? 1.28 : 1.38);
        expect(
          shallow.gainCompensationDb,
          closeTo(
            -20.0 * log(1.15 + 0.75 * shallow.reverbWet) / ln10,
            1e-9,
          ),
        );
        expect(
          middle.gainCompensationDb,
          closeTo(-20.0 * log(1.15 + 0.75 * middle.reverbWet) / ln10, 1e-9),
        );
        expect(
          deep.gainCompensationDb,
          closeTo(-20.0 * log(1.15 + 0.75 * deep.reverbWet) / ln10, 1e-9),
        );
      }
    });
  });

  group('spatialVoiceTargetVolume', () {
    test('matches 8D gain math and clamps to the playback range', () {
      final preset = SpatialPresetCatalog.forProfile(
        OutputProfile.headphones,
        pattern: SpatialPattern.orbit,
      );
      final expected = (1.0 *
              pow(10.0, ((0.0 + preset.warmthDb) / 20.0)).clamp(0.7, 1.4) *
              pow(10.0, (preset.headroomDb / 20.0)).clamp(0.1, 1.0) *
              (1.0 +
                  0.06 *
                      spatialCoordinatesFor(SpatialPattern.orbit, 0.0)
                          .frontBack *
                      0.5 -
                  0.04 *
                      spatialCoordinatesFor(SpatialPattern.orbit, 0.0)
                          .elevation))
          .clamp(0.0, 1.0);

      expect(
        spatialVoiceTargetVolume(
          baseVolume: 1.0,
          eightDEnabled: true,
          liveSpaceEnabled: false,
          phase: 0.0,
          depth: 0.5,
          profile: OutputProfile.headphones,
          pattern: SpatialPattern.orbit,
          warmthDb: 0.0,
          liveSpaceWidth: 0.75,
          liveSpaceDepth: 0.55,
          liveSpacePreset: LiveSpaceRoomPreset.liveHall,
        ),
        closeTo(expected, 1e-9),
      );
      expect(
        spatialVoiceTargetVolume(
          baseVolume: 3.0,
          eightDEnabled: true,
          liveSpaceEnabled: false,
          phase: 0.0,
          depth: 0.0,
          profile: OutputProfile.headphones,
          pattern: SpatialPattern.orbit,
          warmthDb: 0.0,
          liveSpaceWidth: 0.75,
          liveSpaceDepth: 0.55,
          liveSpacePreset: LiveSpaceRoomPreset.liveHall,
        ),
        1.0,
      );
    });

    test('uses live space headroom for SPACE mode and clamps safely', () {
      final acoustics = LiveSpaceAcoustics.forProfile(
        OutputProfile.headphones,
        room: LiveSpaceRoomPreset.liveHall,
        width: 0.75,
        depth: 0.55,
      );
      final expectedHeadroom =
          pow(10.0, (acoustics.gainCompensationDb / 20.0)).clamp(0.1, 1.0);

      expect(
        spatialVoiceTargetVolume(
          baseVolume: 0.8,
          eightDEnabled: false,
          liveSpaceEnabled: true,
          phase: 0.0,
          depth: 0.5,
          profile: OutputProfile.headphones,
          pattern: SpatialPattern.orbit,
          warmthDb: 0.0,
          liveSpaceWidth: 0.75,
          liveSpaceDepth: 0.55,
          liveSpacePreset: LiveSpaceRoomPreset.liveHall,
        ),
        closeTo((0.8 * expectedHeadroom).clamp(0.0, 1.0), 1e-9),
      );
    });

    test('keeps the default path at base volume when both modes are off', () {
      expect(
        spatialVoiceTargetVolume(
          baseVolume: 0.4,
          eightDEnabled: false,
          liveSpaceEnabled: false,
          phase: 0.0,
          depth: 0.0,
          profile: OutputProfile.headphones,
          pattern: SpatialPattern.orbit,
          warmthDb: 0.0,
          liveSpaceWidth: 0.75,
          liveSpaceDepth: 0.55,
          liveSpacePreset: LiveSpaceRoomPreset.liveHall,
        ),
        0.4,
      );
    });
  });

  group('filename parsing and normalization', () {
    test(
        'parses artist-title pairs from filenames and ignores numeric prefixes',
        () {
      expect(parseArtistTitleFromFilename('Artist - Song Title'), isNotNull);
      expect(parseArtistTitleFromFilename('Artist - Song Title')!.artist,
          'Artist');
      expect(parseArtistTitleFromFilename('Artist - Song Title')!.title,
          'Song Title');

      expect(parseArtistTitleFromFilename('Artist – Song Title'), isNotNull);
      expect(parseArtistTitleFromFilename('Artist – Song Title')!.artist,
          'Artist');
      expect(parseArtistTitleFromFilename('Artist – Song Title')!.title,
          'Song Title');

      expect(
        parseArtistTitleFromFilename('Artist — Song Title [abcdefghijk]'),
        isNotNull,
      );
      expect(
        parseArtistTitleFromFilename('Artist — Song Title [abcdefghijk]')!
            .artist,
        'Artist',
      );
      expect(
        parseArtistTitleFromFilename('Artist — Song Title [abcdefghijk]')!
            .title,
        'Song Title',
      );

      expect(parseArtistTitleFromFilename('01 - Song Title'), isNull);
      expect(parseArtistTitleFromFilename('Only Title'), isNull);
      expect(parseArtistTitleFromFilename('Artist - '), isNull);
    });

    test('normalizes Vietnamese text for search while preserving tag matches',
        () {
      expect(normalizeVietnameseSearch('Sơn Tùng M-TP'), 'son tung m-tp');
      expect(normalizeVietnameseSearch('Buồn'), 'buon');
      expect(normalizeVietnameseSearch('Đường về nhà'), 'duong ve nha');
      expect(
        normalizeVietnameseSearch('S\u0301o n\u0300'),
        'so n',
      );
      expect(normalizeVietnameseSearch('  Buồn   '), 'buon');
    });
  });

  group('Live Space speed rules and settings', () {
    test('AppSettings defaults and copyWith preserve the speed value', () {
      expect(const AppSettings().liveSpacePreset, LiveSpaceRoomPreset.liveHall);
      expect(const AppSettings().liveSpaceWidth, 0.51);
      expect(const AppSettings().liveSpaceDepth, 0.53);
      expect(const AppSettings().liveSpaceSpeed, 1.0);
      expect(const AppSettings().liveSpacePreservePitch, isFalse);
      expect(
        const AppSettings().liveSpaceTone,
        LiveSpaceTonePreset.balanced,
      );
      expect(
        const AppSettings().copyWith(liveSpaceSpeed: 0.85).liveSpaceSpeed,
        0.85,
      );
      expect(
        const AppSettings()
            .copyWith(liveSpacePreservePitch: true)
            .liveSpacePreservePitch,
        isTrue,
      );
      expect(
        const AppSettings()
            .copyWith(liveSpaceTone: LiveSpaceTonePreset.acoustic)
            .liveSpaceTone,
        LiveSpaceTonePreset.acoustic,
      );
      expect(
        const AppSettings()
            .copyWith(liveSpacePreset: LiveSpaceRoomPreset.nightcore)
            .liveSpacePreset,
        LiveSpaceRoomPreset.nightcore,
      );
    });

    test('pitch compensation is reciprocal to playback speed', () {
      expect(pitchCompensationFor(0.5), 2.0);
      expect(pitchCompensationFor(1.0), 1.0);
      expect(pitchCompensationFor(1.25), closeTo(0.8, 1e-12));
      expect(() => pitchCompensationFor(0), throwsArgumentError);
    });

    test('Live Space preset speed defaults and transitions are stable', () {
      expect(liveSpaceDefaultSpeedFor(LiveSpaceRoomPreset.slowedReverb), 0.90);
      expect(liveSpaceDefaultSpeedFor(LiveSpaceRoomPreset.nightcore), 1.20);
      expect(liveSpaceDefaultSpeedFor(LiveSpaceRoomPreset.liveHall), 1.0);
      expect(liveSpaceDefaultSpeedFor(LiveSpaceRoomPreset.smallClub), isNull);

      expect(
        liveSpaceSpeedAfterPresetChange(
          from: LiveSpaceRoomPreset.liveHall,
          to: LiveSpaceRoomPreset.slowedReverb,
          currentSpeed: 1.0,
        ),
        0.90,
      );
      expect(
        liveSpaceSpeedAfterPresetChange(
          from: LiveSpaceRoomPreset.slowedReverb,
          to: LiveSpaceRoomPreset.liveHall,
          currentSpeed: 0.90,
        ),
        1.0,
      );
      expect(
        liveSpaceSpeedAfterPresetChange(
          from: LiveSpaceRoomPreset.slowedReverb,
          to: LiveSpaceRoomPreset.liveHall,
          currentSpeed: 0.95,
        ),
        1.0,
      );
      expect(
        liveSpaceSpeedAfterPresetChange(
          from: LiveSpaceRoomPreset.slowedReverb,
          to: LiveSpaceRoomPreset.smallClub,
          currentSpeed: 0.90,
        ),
        1.0,
      );
      expect(
        liveSpaceSpeedAfterPresetChange(
          from: LiveSpaceRoomPreset.slowedReverb,
          to: LiveSpaceRoomPreset.smallClub,
          currentSpeed: 0.95,
        ),
        0.95,
      );
      expect(
        liveSpaceSpeedAfterPresetChange(
          from: LiveSpaceRoomPreset.liveHall,
          to: LiveSpaceRoomPreset.liveHall,
          currentSpeed: 1.0,
        ),
        1.0,
      );
    });

    test(
        'withLiveSpacePreset auto-applies defaults for slowedReverb and liveHall',
        () {
      final customized = const AppSettings(
        liveSpaceEnabled: true,
        liveSpacePreset: LiveSpaceRoomPreset.openStage,
        liveSpaceTone: LiveSpaceTonePreset.bassBoost,
        liveSpaceWidth: 0.88,
        liveSpaceDepth: 0.77,
        liveSpaceSpeed: 1.15,
        liveSpacePreservePitch: true,
      );

      final slowed = customized.withLiveSpacePreset(
        LiveSpaceRoomPreset.slowedReverb,
      );
      expect(slowed.liveSpacePreset, LiveSpaceRoomPreset.slowedReverb);
      expect(slowed.liveSpaceTone, LiveSpaceTonePreset.balanced);
      expect(slowed.liveSpaceWidth, 0.0);
      expect(slowed.liveSpaceDepth, 0.0);
      expect(slowed.liveSpaceSpeed, 0.90);
      expect(slowed.liveSpacePreservePitch, isFalse);

      final hall = slowed
          .copyWith(
            liveSpaceTone: LiveSpaceTonePreset.acoustic,
            liveSpaceWidth: 0.25,
            liveSpaceDepth: 0.85,
            liveSpaceSpeed: 0.75,
            liveSpacePreservePitch: true,
          )
          .withLiveSpacePreset(LiveSpaceRoomPreset.liveHall);
      expect(hall.liveSpacePreset, LiveSpaceRoomPreset.liveHall);
      expect(hall.liveSpaceTone, LiveSpaceTonePreset.balanced);
      expect(hall.liveSpaceWidth, 0.51);
      expect(hall.liveSpaceDepth, 0.53);
      expect(hall.liveSpaceSpeed, 1.0);
      expect(hall.liveSpacePreservePitch, isFalse);
    });

    test('LiveSpaceAcoustics keeps room tuning within supported ranges', () {
      for (final profile in OutputProfile.values) {
        final openStage = LiveSpaceAcoustics.forProfile(
          profile,
          room: LiveSpaceRoomPreset.openStage,
        );
        final liveHall = LiveSpaceAcoustics.forProfile(
          profile,
          room: LiveSpaceRoomPreset.liveHall,
        );
        final slowed = LiveSpaceAcoustics.forProfile(
          profile,
          room: LiveSpaceRoomPreset.slowedReverb,
        );
        final nightcore = LiveSpaceAcoustics.forProfile(
          profile,
          room: LiveSpaceRoomPreset.nightcore,
        );
        final smallClub = LiveSpaceAcoustics.forProfile(
          profile,
          room: LiveSpaceRoomPreset.smallClub,
        );
        final maxReverbWet = switch (profile) {
          OutputProfile.tws => 0.48,
          OutputProfile.car => 0.42,
          _ => 0.55,
        };

        expect(slowed.reverbWet >= liveHall.reverbWet, isTrue);
        expect(slowed.roomSize >= openStage.roomSize, isTrue);
        expect(
            nightcore.biquadFrequencyHz > liveHall.biquadFrequencyHz, isTrue);
        expect(liveHall.biquadFrequencyHz > slowed.biquadFrequencyHz, isTrue);
        expect(nightcore.reverbWet < smallClub.reverbWet, isTrue);
        expect(nightcore.gainCompensationDb.isFinite, isTrue);
        expect(nightcore.gainCompensationDb <= 0, isTrue);
        expect(slowed.reverbWet <= maxReverbWet, isTrue);
        expect(liveHall.reverbWet <= maxReverbWet, isTrue);
        expect(nightcore.reverbWet <= maxReverbWet, isTrue);
      }
    });

    test(
        'slowedReverb and nightcore completely disable room effects at 0 width/depth while hall and underwater keep base character',
        () {
      for (final profile in OutputProfile.values) {
        for (final room in const [
          LiveSpaceRoomPreset.slowedReverb,
          LiveSpaceRoomPreset.nightcore,
        ]) {
          final dry = LiveSpaceAcoustics.forProfile(
            profile,
            room: room,
            width: 0.0,
            depth: 0.0,
            tone: LiveSpaceTonePreset.balanced,
          );
          final mid = LiveSpaceAcoustics.forProfile(
            profile,
            room: room,
            width: 0.5,
            depth: 0.5,
            tone: LiveSpaceTonePreset.balanced,
          );
          final full = LiveSpaceAcoustics.forProfile(
            profile,
            room: room,
            width: 1.0,
            depth: 1.0,
            tone: LiveSpaceTonePreset.balanced,
          );

          expect(dry.reverbWet, 0.0);
          expect(dry.biquadWet, 0.0);
          expect(dry.width, 0.0);
          expect(dry.echoWet, 0.0);
          expect(dry.gainCompensationDb, closeTo(0.0, 1e-9));

          expect(mid.reverbWet, greaterThan(0.0));
          expect(full.reverbWet, greaterThan(mid.reverbWet));
          expect(mid.width, closeTo(0.5, 1e-9));
          expect(full.width, closeTo(1.0, 1e-9));
          expect(full.biquadWet, greaterThan(mid.biquadWet));
        }

        final hallAtZero = LiveSpaceAcoustics.forProfile(
          profile,
          room: LiveSpaceRoomPreset.liveHall,
          width: 0.0,
          depth: 0.0,
        );
        expect(hallAtZero.reverbWet, greaterThan(0.2));
        expect(hallAtZero.width, closeTo(0.55, 1e-9));

        final underwaterAtZero = LiveSpaceAcoustics.forProfile(
          profile,
          room: LiveSpaceRoomPreset.underwater,
          width: 0.0,
          depth: 0.0,
        );
        expect(underwaterAtZero.biquadWet, closeTo(0.95, 1e-9));
        expect(underwaterAtZero.reverbWet, closeTo(0.08, 1e-9));
      }
    });
  });
}
