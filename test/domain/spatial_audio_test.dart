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
    test('keeps the baseline filters attached when both modes are off', () {
      final plan = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: false,
      );

      expect(plan.biquad, isTrue);
      expect(plan.equalizer, isFalse);
      expect(plan.echo, isFalse);
      expect(plan.freeverb, isTrue);
    });

    test('does not replace voices when spatial modes share the baseline plan',
        () {
      final baseline = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: false,
      );
      final eightD = spatialFilterPlan(
        eightDEnabled: true,
        liveSpaceEnabled: false,
      );
      final liveSpace = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: true,
      );
      final liveSpaceWithDebugEq = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: true,
        debugEq: true,
      );

      expect(
        spatialFilterPlanRequiresVoiceReplacement(baseline, eightD),
        isFalse,
      );
      expect(
        spatialFilterPlanRequiresVoiceReplacement(baseline, liveSpace),
        isFalse,
      );
      expect(
        spatialFilterPlanRequiresVoiceReplacement(
          baseline,
          liveSpaceWithDebugEq,
        ),
        isTrue,
      );
    });

    test('can independently enable the debug filters in Live Space', () {
      final liveSpace = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: true,
      );
      final echo = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: true,
        debugEcho: true,
        echoEnabled: true,
      );
      final eq = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: true,
        debugEq: true,
      );
      final both = spatialFilterPlan(
        eightDEnabled: false,
        liveSpaceEnabled: true,
        debugEq: true,
        debugEcho: true,
        echoEnabled: true,
      );
      final eightD = spatialFilterPlan(
        eightDEnabled: true,
        liveSpaceEnabled: false,
      );

      expect(liveSpace.biquad, isTrue);
      expect(liveSpace.equalizer, isFalse);
      expect(liveSpace.echo, isFalse);
      expect(liveSpace.freeverb, isTrue);
      expect(echo.equalizer, isFalse);
      expect(echo.echo, isTrue);
      expect(eq.equalizer, isTrue);
      expect(eq.echo, isFalse);
      expect(both.equalizer, isTrue);
      expect(both.echo, isTrue);
      expect(
        spatialFilterPlan(
          eightDEnabled: true,
          liveSpaceEnabled: true,
          debugEq: true,
          debugEcho: true,
          echoEnabled: true,
        ).equalizer,
        isFalse,
      );
      expect(eightD.biquad, isTrue);
      expect(eightD.equalizer, isFalse);
      expect(eightD.echo, isFalse);
      expect(eightD.freeverb, isTrue);
      expect(
        spatialFilterPlan(
          eightDEnabled: false,
          liveSpaceEnabled: false,
        ).matches(liveSpace),
        isTrue,
      );
      expect(
        spatialFilterPlan(
          eightDEnabled: true,
          liveSpaceEnabled: false,
        ).matches(liveSpace),
        isTrue,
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

      expect(headphones.reverbWet, closeTo(0.32895, 1e-6));
      expect(headphones.reverbWet, lessThanOrEqualTo(0.45));
      expect(headphones.roomSize, closeTo(0.826, 1e-9));
      expect(headphones.damp, 0.22);
      expect(headphones.biquadResonance, 0.70);
      expect(headphones.width, closeTo(0.9, 1e-9));
      expect(headphones.biquadFrequencyHz, closeTo(10125.0, 1e-9));
      expect(headphones.biquadWet, closeTo(0.308, 1e-9));
      expect(headphones.echoDelaySeconds, 0.026);
      expect(headphones.echoWet, 0.08);
      expect(headphones.echoDecay, 0.20);
      expect(headphones.echoFilter, 0.35);
      expect(headphones.eqBands, hasLength(8));
      expect(headphones.eqBands[2], 0.95);
      expect(headphones.eqBands[5], 1.05);
      expect(headphones.eqBands.every((gain) => gain >= 0.841 && gain <= 1.189),
          isTrue);
      expect(
        headphones.gainCompensationDb,
        closeTo(-20.0 * log(2.0 + headphones.reverbWet) / ln10, 1e-6),
      );
      expect(
        pow(10.0, headphones.gainCompensationDb / 20.0),
        inInclusiveRange(0.40, 0.50),
      );

      expect(tws.reverbWet, closeTo(0.2709, 1e-6));
      expect(tws.roomSize, closeTo(0.826, 1e-9));
      expect(tws.damp, 0.28);
      expect(tws.biquadResonance, 0.70);
      expect(tws.echoWet, 0.08);
      expect(
        tws.gainCompensationDb,
        closeTo(-20.0 * log(2.0 + tws.reverbWet) / ln10, 1e-6),
      );

      expect(car.reverbWet, closeTo(0.2322, 1e-6));
      expect(car.damp, 0.22);
      expect(car.biquadResonance, 0.70);
      expect(
        car.gainCompensationDb,
        closeTo(-20.0 * log(2.0 + car.reverbWet) / ln10, 1e-6),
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

      expect(narrow.width, 0.60);
      expect(wideDeep.width, 1.0);
      expect(wideDeep.reverbWet, closeTo(0.445536, 1e-9));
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
      expect(extreme.gainCompensationDb, -3.0);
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
        );
        final middle = LiveSpaceAcoustics.forProfile(
          profile,
          room: LiveSpaceRoomPreset.underwater,
          depth: 0.55,
          width: 0.5,
        );
        final deep = LiveSpaceAcoustics.forProfile(
          profile,
          room: LiveSpaceRoomPreset.underwater,
          depth: 1.0,
          width: 0.5,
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
        expect(shallow.biquadResonance, 1.6);
        expect(middle.biquadResonance, 1.6);
        expect(deep.biquadResonance, 1.6);
        expect(shallow.reverbWet, 0.08);
        expect(middle.reverbWet, closeTo(0.146, 1e-9));
        expect(deep.reverbWet, 0.20);
        expect(shallow.roomSize, 0.35);
        expect(middle.roomSize, closeTo(0.4325, 1e-9));
        expect(deep.roomSize, 0.50);
        expect(shallow.damp, 0.9);
        expect(middle.damp, closeTo(0.845, 1e-9));
        expect(deep.damp, 0.8);
        expect(shallow.width, 0.8);
        expect(middle.width, 0.8);
        expect(deep.width, 0.8);
        expect(shallow.stageDistance, 0.72);
        expect(middle.stageDistance, closeTo(0.885, 1e-9));
        expect(deep.stageDistance, 1.02);
        expect(
          shallow.gainCompensationDb,
          closeTo(-20.0 * log(2.0 + shallow.reverbWet) / ln10, 1e-9),
        );
        expect(
          middle.gainCompensationDb,
          closeTo(-20.0 * log(2.0 + middle.reverbWet) / ln10, 1e-9),
        );
        expect(
          deep.gainCompensationDb,
          closeTo(-20.0 * log(2.0 + deep.reverbWet) / ln10, 1e-9),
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
      expect(const AppSettings().liveSpaceSpeed, 1.0);
      expect(
        const AppSettings().copyWith(liveSpaceSpeed: 0.85).liveSpaceSpeed,
        0.85,
      );
      expect(
        const AppSettings()
            .copyWith(liveSpacePreset: LiveSpaceRoomPreset.nightcore)
            .liveSpacePreset,
        LiveSpaceRoomPreset.nightcore,
      );
    });

    test('Live Space preset speed defaults and transitions are stable', () {
      expect(liveSpaceDefaultSpeedFor(LiveSpaceRoomPreset.slowedReverb), 0.85);
      expect(liveSpaceDefaultSpeedFor(LiveSpaceRoomPreset.nightcore), 1.20);
      expect(liveSpaceDefaultSpeedFor(LiveSpaceRoomPreset.liveHall), isNull);

      expect(
        liveSpaceSpeedAfterPresetChange(
          from: LiveSpaceRoomPreset.liveHall,
          to: LiveSpaceRoomPreset.slowedReverb,
          currentSpeed: 1.0,
        ),
        0.85,
      );
      expect(
        liveSpaceSpeedAfterPresetChange(
          from: LiveSpaceRoomPreset.slowedReverb,
          to: LiveSpaceRoomPreset.liveHall,
          currentSpeed: 0.85,
        ),
        1.0,
      );
      expect(
        liveSpaceSpeedAfterPresetChange(
          from: LiveSpaceRoomPreset.slowedReverb,
          to: LiveSpaceRoomPreset.liveHall,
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
          OutputProfile.tws => 0.38,
          OutputProfile.car => 0.32,
          _ => 0.45,
        };

        expect(slowed.reverbWet >= liveHall.reverbWet, isTrue);
        expect(slowed.roomSize > openStage.roomSize, isTrue);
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
  });
}
