import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/app_settings.dart';
import '../domain/least_played_rules.dart';
import '../domain/spatial_audio.dart';
import '../l10n/app_localizations.dart';
import 'music_controller.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _minimumLength = TextEditingController();
  final _scanDirectories = TextEditingController();
  final _excludedDirectories = TextEditingController();
  Future<void> _pendingUpdate = Future<void>.value();
  int? _draftLeastPlayedMaxGap;
  int _leastPlayedMaxGapRevision = 0;
  int? _draftOrbitSpeedSeconds;
  int _orbitSpeedRevision = 0;
  double? _draftPanWidth;
  int _panWidthRevision = 0;
  double? _draftSpatialDepth;
  int _spatialDepthRevision = 0;
  double? _draftWarmth;
  int _warmthRevision = 0;
  double? _draftOrbitRadius;
  int _orbitRadiusRevision = 0;
  int _dropdownResetGeneration = 0;

  @override
  void initState() {
    super.initState();
    _syncFields(context.read<MusicController>().settings);
  }

  @override
  void dispose() {
    _minimumLength.dispose();
    _scanDirectories.dispose();
    _excludedDirectories.dispose();
    super.dispose();
  }

  void _syncFields(AppSettings settings) {
    _minimumLength.text = settings.minimumDurationSeconds.toString();
    _scanDirectories.text = settings.scanDirectories.join('\n');
    _excludedDirectories.text = settings.excludedDirectories.join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<MusicController>();
    final liveSettings = controller.settings;
    final displayedLeastPlayedMaxGap =
        _draftLeastPlayedMaxGap ?? liveSettings.leastPlayedMaxGap;
    final displayedOrbitSpeed =
        _draftOrbitSpeedSeconds ?? liveSettings.orbitSpeedSeconds;
    final displayedSpatialDepth =
        _draftSpatialDepth ?? liveSettings.spatialDepth;
    final displayedWarmth = _draftWarmth ?? liveSettings.warmth;
    final displayedOrbitRadius = _draftOrbitRadius ?? liveSettings.orbitRadius;
    final l10n = AppLocalizations.of(context)!;
    final twsWidth = liveSettings.outputProfile == OutputProfile.tws;
    final rawPanWidth = _draftPanWidth ?? liveSettings.panWidth;
    final displayedPanWidth =
        twsWidth ? rawPanWidth.clamp(0.55, 0.65).toDouble() : rawPanWidth;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(l10n.theme, style: Theme.of(context).textTheme.titleLarge),
          DropdownButtonFormField<ThemePreference>(
            key: ValueKey('settings_theme_$_dropdownResetGeneration'),
            initialValue: liveSettings.themePreference,
            decoration: InputDecoration(labelText: l10n.theme),
            items: [
              DropdownMenuItem(
                value: ThemePreference.system,
                child: Text(l10n.system),
              ),
              DropdownMenuItem(
                value: ThemePreference.light,
                child: Text(l10n.light),
              ),
              DropdownMenuItem(
                value: ThemePreference.dark,
                child: Text(l10n.dark),
              ),
            ],
            onChanged: (value) => _update(
              (current) => current.copyWith(themePreference: value),
            ),
          ),
          DropdownButtonFormField<String>(
            key: ValueKey('settings_language_$_dropdownResetGeneration'),
            initialValue: liveSettings.languageCode,
            decoration: InputDecoration(labelText: l10n.language),
            items: [
              DropdownMenuItem(value: 'system', child: Text(l10n.system)),
              DropdownMenuItem(value: 'vi', child: Text(l10n.vietnamese)),
              DropdownMenuItem(value: 'en', child: Text(l10n.english)),
            ],
            onChanged: (value) => _update(
              (current) => current.copyWith(languageCode: value),
            ),
          ),
          const Divider(height: 32),
          Text(l10n.librarySection,
              style: Theme.of(context).textTheme.titleLarge),
          TextField(
            controller: _minimumLength,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: l10n.minimumDuration,
              helperText: l10n.minimumDurationHelp,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _scanDirectories,
            minLines: 1,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: l10n.scanDirectories,
              helperText: l10n.directoryLinesHelp,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _excludedDirectories,
            minLines: 1,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: l10n.excludedDirectories,
              helperText: l10n.excludedLinesHelp,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              final minimum = int.tryParse(_minimumLength.text);
              if (minimum == null || minimum < 0 || minimum > 3600) {
                _showError(l10n.minimumDurationError);
                return;
              }
              final directories = _lines(_scanDirectories.text);
              final excluded = _lines(_excludedDirectories.text);
              final saved = await _update(
                (current) => current.copyWith(
                  minimumDurationSeconds: minimum,
                  scanDirectories: directories,
                  excludedDirectories: excluded,
                ),
              );
              if (!mounted || !saved) return;
              await controller.scan();
              if (mounted && controller.error == null) {
                messenger.showSnackBar(
                  SnackBar(content: Text(l10n.savedAndScanned)),
                );
              }
            },
            icon: const Icon(Icons.folder_open),
            label: Text(l10n.saveAndScan),
          ),
          const SizedBox(height: 16),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.leastPlayedMaxGapTitle(displayedLeastPlayedMaxGap),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 2),
              Text(
                l10n.leastPlayedMaxGapHelp(displayedLeastPlayedMaxGap),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Slider(
                key: const ValueKey('least_played_max_gap_slider'),
                value: displayedLeastPlayedMaxGap
                    .clamp(minLeastPlayedMaxGap, maxLeastPlayedMaxGap)
                    .toDouble(),
                min: minLeastPlayedMaxGap.toDouble(),
                max: maxLeastPlayedMaxGap.toDouble(),
                divisions: maxLeastPlayedMaxGap - minLeastPlayedMaxGap,
                label: '+$displayedLeastPlayedMaxGap',
                onChanged: (value) => setState(() {
                  _leastPlayedMaxGapRevision++;
                  _draftLeastPlayedMaxGap = value.round();
                }),
                onChangeEnd: (value) {
                  final rounded = value.round();
                  final revision = ++_leastPlayedMaxGapRevision;
                  setState(() => _draftLeastPlayedMaxGap = rounded);
                  _update(
                    (current) => current.copyWith(leastPlayedMaxGap: rounded),
                    onSettled: () {
                      if (mounted && _leastPlayedMaxGapRevision == revision) {
                        setState(() => _draftLeastPlayedMaxGap = null);
                      }
                    },
                  );
                },
              ),
            ],
          ),
          const Divider(height: 32),
          Text(l10n.audioSection,
              style: Theme.of(context).textTheme.titleLarge),
          if (controller.player.audioEngineName != 'soloud')
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Text(
                'Audio Engine: ${controller.player.audioEngineName.toUpperCase()} · '
                '${controller.player.isAudioOffloadActive ? 'OFFLOAD' : 'PCM'} '
                '(${controller.player.audioOffloadReason})',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: controller.player.isAudioOffloadActive
                          ? Colors.tealAccent.shade400
                          : Theme.of(context).colorScheme.primary,
                    ),
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.animatedBackground),
            value: liveSettings.animatedBackgroundEnabled,
            onChanged: (value) => _update(
              (current) => current.copyWith(animatedBackgroundEnabled: value),
            ),
          ),
          DropdownButtonFormField<OutputProfile>(
            key: ValueKey('settings_output_profile_$_dropdownResetGeneration'),
            initialValue: liveSettings.outputProfile,
            decoration: InputDecoration(labelText: l10n.outputProfile),
            items: OutputProfile.values
                .map(
                  (profile) => DropdownMenuItem(
                    value: profile,
                    child: Text(_outputProfileLabel(profile, l10n)),
                  ),
                )
                .toList(growable: false),
            onChanged: (value) {
              final profile = value ?? liveSettings.outputProfile;
              _update(
                (current) => current.copyWith(
                  outputProfile: profile,
                  panWidth: profile == OutputProfile.tws
                      ? current.panWidth.clamp(0.55, 0.65).toDouble()
                      : current.panWidth,
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<SpatialPattern>(
            key: ValueKey('settings_spatial_pattern_$_dropdownResetGeneration'),
            initialValue: liveSettings.spatialPattern,
            decoration: const InputDecoration(labelText: 'Spatial effect'),
            items: SpatialPattern.values
                .map(
                  (pattern) => DropdownMenuItem(
                    value: pattern,
                    child: Text(_patternLabel(pattern)),
                  ),
                )
                .toList(growable: false),
            onChanged: (value) => _update(
              (current) => current.copyWith(
                spatialPattern: value ?? current.spatialPattern,
              ),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.carMode),
            value: liveSettings.outputProfile == OutputProfile.car,
            onChanged: (value) {
              final nextProfile =
                  value ? OutputProfile.car : OutputProfile.auto;
              _update(
                  (current) => current.copyWith(outputProfile: nextProfile));
            },
          ),
          if (liveSettings.outputProfile == OutputProfile.car)
            DropdownButtonFormField<CarSeatPosition>(
              key: ValueKey('settings_car_seat_$_dropdownResetGeneration'),
              initialValue: liveSettings.carSeatPosition,
              decoration: InputDecoration(labelText: l10n.carSeatPosition),
              items: CarSeatPosition.values
                  .map(
                    (seat) => DropdownMenuItem(
                      value: seat,
                      child: Text(_carSeatLabel(seat, l10n)),
                    ),
                  )
                  .toList(growable: false),
              onChanged: (value) => _update(
                (current) => current.copyWith(
                  carSeatPosition: value ?? current.carSeatPosition,
                ),
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.eightD),
            value: liveSettings.eightDEnabled,
            onChanged: (value) => _update(
              (current) => current.copyWith(eightDEnabled: value),
            ),
          ),
          _slider(
            label: l10n.rotationPeriod(displayedOrbitSpeed),
            value: displayedOrbitSpeed.toDouble(),
            min: 1,
            max: 30,
            onChanged: (value) => setState(() {
              _orbitSpeedRevision++;
              _draftOrbitSpeedSeconds = value.round();
            }),
            onChangeEnd: (value) {
              final rounded = value.round();
              final revision = ++_orbitSpeedRevision;
              setState(() => _draftOrbitSpeedSeconds = rounded);
              _update(
                (current) => current.copyWith(orbitSpeedSeconds: rounded),
                onSettled: () {
                  if (mounted && _orbitSpeedRevision == revision) {
                    setState(() => _draftOrbitSpeedSeconds = null);
                  }
                },
              );
            },
          ),
          _slider(
            label: 'Width: ${displayedPanWidth.toStringAsFixed(2)}',
            value: displayedPanWidth,
            min: twsWidth ? 0.55 : 0.0,
            max: twsWidth ? 0.65 : 1.0,
            onChanged: (value) => setState(() {
              _panWidthRevision++;
              _draftPanWidth = value;
            }),
            onChangeEnd: (value) {
              final revision = ++_panWidthRevision;
              setState(() => _draftPanWidth = value);
              _update(
                (current) => current.copyWith(panWidth: value),
                onSettled: () {
                  if (mounted && _panWidthRevision == revision) {
                    setState(() => _draftPanWidth = null);
                  }
                },
              );
            },
          ),
          _slider(
            label: 'Depth: ${displayedSpatialDepth.toStringAsFixed(2)}',
            value: displayedSpatialDepth,
            min: 0.0,
            max: 1.0,
            onChanged: (value) => setState(() {
              _spatialDepthRevision++;
              _draftSpatialDepth = value;
            }),
            onChangeEnd: (value) {
              final revision = ++_spatialDepthRevision;
              setState(() => _draftSpatialDepth = value);
              _update(
                (current) => current.copyWith(spatialDepth: value),
                onSettled: () {
                  if (mounted && _spatialDepthRevision == revision) {
                    setState(() => _draftSpatialDepth = null);
                  }
                },
              );
            },
          ),
          _slider(
            label: 'Warmth: ${displayedWarmth.toStringAsFixed(1)} dB',
            value: displayedWarmth,
            min: -3.0,
            max: 3.0,
            onChanged: (value) => setState(() {
              _warmthRevision++;
              _draftWarmth = value;
            }),
            onChangeEnd: (value) {
              final revision = ++_warmthRevision;
              setState(() => _draftWarmth = value);
              _update(
                (current) => current.copyWith(warmth: value),
                onSettled: () {
                  if (mounted && _warmthRevision == revision) {
                    setState(() => _draftWarmth = null);
                  }
                },
              );
            },
          ),
          _slider(
            label: l10n.orbitRadius(displayedOrbitRadius.toStringAsFixed(1)),
            value: displayedOrbitRadius,
            min: 0.1,
            max: 5,
            onChanged: (value) => setState(() {
              _orbitRadiusRevision++;
              _draftOrbitRadius = value;
            }),
            onChangeEnd: (value) {
              final revision = ++_orbitRadiusRevision;
              setState(() => _draftOrbitRadius = value);
              _update(
                (current) => current.copyWith(orbitRadius: value),
                onSettled: () {
                  if (mounted && _orbitRadiusRevision == revision) {
                    setState(() => _draftOrbitRadius = null);
                  }
                },
              );
            },
          ),
          DropdownButtonFormField<int>(
            key: ValueKey('settings_crossfade_$_dropdownResetGeneration'),
            initialValue: liveSettings.crossfadeSeconds,
            decoration: InputDecoration(labelText: l10n.crossfade),
            items: [
              DropdownMenuItem(value: 0, child: Text(l10n.off)),
              DropdownMenuItem(value: 3, child: Text(l10n.seconds(3))),
              DropdownMenuItem(value: 5, child: Text(l10n.seconds(5))),
              DropdownMenuItem(value: 8, child: Text(l10n.seconds(8))),
              DropdownMenuItem(value: 10, child: Text(l10n.seconds(10))),
            ],
            onChanged: (value) => _update(
              (current) => current.copyWith(crossfadeSeconds: value),
            ),
          ),
          const SizedBox(height: 8),
          Text(l10n.soloudFormats),
        ],
      ),
    );
  }

  String _outputProfileLabel(OutputProfile profile, AppLocalizations l10n) {
    return switch (profile) {
      OutputProfile.auto => l10n.outputProfileAuto,
      OutputProfile.headphones => l10n.outputProfileHeadphones,
      OutputProfile.car => l10n.outputProfileCar,
      OutputProfile.speaker => l10n.outputProfileSpeaker,
      OutputProfile.tws => l10n.spaceTwsSynergy,
    };
  }

  String _patternLabel(SpatialPattern pattern) {
    final l10n = AppLocalizations.of(context)!;
    return switch (pattern) {
      SpatialPattern.orbit => l10n.spacePatternOrbit,
      SpatialPattern.dome => l10n.spacePatternDome,
      SpatialPattern.figureEight => l10n.spacePatternFigureEight,
      SpatialPattern.sway => l10n.spacePatternSway,
      SpatialPattern.studioStage => l10n.spacePatternStudioStage,
      SpatialPattern.wildBreeze => l10n.spacePatternWildBreeze,
      SpatialPattern.fsz => l10n.spacePatternFsz,
    };
  }

  String _carSeatLabel(CarSeatPosition seat, AppLocalizations l10n) {
    return switch (seat) {
      CarSeatPosition.center => l10n.carSeatCenter,
      CarSeatPosition.driver => l10n.carSeatDriver,
      CarSeatPosition.passenger => l10n.carSeatPassenger,
    };
  }

  Widget _slider({
    required String label,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onChangeEnd,
  }) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label),
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: ((max - min) * 10).round(),
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ],
      );

  Future<bool> _update(
    AppSettings Function(AppSettings current) transform, {
    VoidCallback? onSettled,
  }) {
    final controller = context.read<MusicController>();
    final operation = _pendingUpdate.then((_) async {
      final updated = transform(controller.settings);
      try {
        await controller.updateSettings(updated);
        return true;
      } catch (error) {
        if (mounted) {
          setState(() => _dropdownResetGeneration++);
          _showError(
            AppLocalizations.of(context)!.saveSettingsError(error.toString()),
          );
        }
        return false;
      } finally {
        onSettled?.call();
      }
    });
    _pendingUpdate = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return operation;
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  List<String> _lines(String value) => value
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toSet()
      .toList(growable: false);
}
