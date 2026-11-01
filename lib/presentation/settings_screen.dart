import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/app_settings.dart';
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
  late AppSettings _settings;

  @override
  void initState() {
    super.initState();
    _settings = context.read<MusicController>().settings;
    _syncFields();
  }

  @override
  void dispose() {
    _minimumLength.dispose();
    _scanDirectories.dispose();
    _excludedDirectories.dispose();
    super.dispose();
  }

  void _syncFields() {
    _minimumLength.text = _settings.minimumDurationSeconds.toString();
    _scanDirectories.text = _settings.scanDirectories.join('\n');
    _excludedDirectories.text = _settings.excludedDirectories.join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.read<MusicController>();
    final l10n = AppLocalizations.of(context)!;
    final twsWidth = _settings.outputProfile == OutputProfile.tws;
    final displayedPanWidth = twsWidth
        ? _settings.panWidth.clamp(0.55, 0.65).toDouble()
        : _settings.panWidth;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(l10n.theme, style: Theme.of(context).textTheme.titleLarge),
          DropdownButtonFormField<ThemePreference>(
            initialValue: _settings.themePreference,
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
            onChanged: (value) => _update(_settings.copyWith(
              themePreference: value,
            )),
          ),
          DropdownButtonFormField<String>(
            initialValue: _settings.languageCode,
            decoration: InputDecoration(labelText: l10n.language),
            items: [
              DropdownMenuItem(value: 'system', child: Text(l10n.system)),
              DropdownMenuItem(value: 'vi', child: Text(l10n.vietnamese)),
              DropdownMenuItem(value: 'en', child: Text(l10n.english)),
            ],
            onChanged: (value) =>
                _update(_settings.copyWith(languageCode: value)),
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
              await _update(_settings.copyWith(
                minimumDurationSeconds: minimum,
                scanDirectories: directories,
                excludedDirectories: _lines(_excludedDirectories.text),
              ));
              if (!mounted) return;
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
          const Divider(height: 32),
          Text(l10n.audioSection,
              style: Theme.of(context).textTheme.titleLarge),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.animatedBackground),
            value: _settings.animatedBackgroundEnabled,
            onChanged: (value) => _update(
              _settings.copyWith(animatedBackgroundEnabled: value),
            ),
          ),
          DropdownButtonFormField<OutputProfile>(
            initialValue: _settings.outputProfile,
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
              final profile = value ?? _settings.outputProfile;
              _update(
                _settings.copyWith(
                  outputProfile: profile,
                  panWidth: profile == OutputProfile.tws
                      ? _settings.panWidth.clamp(0.55, 0.65).toDouble()
                      : _settings.panWidth,
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<SpatialPattern>(
            initialValue: _settings.spatialPattern,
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
              _settings.copyWith(
                  spatialPattern: value ?? _settings.spatialPattern),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.carMode),
            value: _settings.outputProfile == OutputProfile.car,
            onChanged: (value) {
              final nextProfile =
                  value ? OutputProfile.car : OutputProfile.auto;
              _update(_settings.copyWith(outputProfile: nextProfile));
            },
          ),
          if (_settings.outputProfile == OutputProfile.car)
            DropdownButtonFormField<CarSeatPosition>(
              initialValue: _settings.carSeatPosition,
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
                _settings.copyWith(
                  carSeatPosition: value ?? _settings.carSeatPosition,
                ),
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.eightD),
            value: _settings.eightDEnabled,
            onChanged: (value) =>
                _update(_settings.copyWith(eightDEnabled: value)),
          ),
          _slider(
            label: l10n.rotationPeriod(_settings.orbitSpeedSeconds),
            value: _settings.orbitSpeedSeconds.toDouble(),
            min: 1,
            max: 30,
            onChanged: (value) => setState(() {
              _settings = _settings.copyWith(orbitSpeedSeconds: value.round());
            }),
            onChangeEnd: (value) => _update(
              _settings.copyWith(orbitSpeedSeconds: value.round()),
            ),
          ),
          _slider(
            label: 'Width: ${displayedPanWidth.toStringAsFixed(2)}',
            value: displayedPanWidth,
            min: twsWidth ? 0.55 : 0.0,
            max: twsWidth ? 0.65 : 1.0,
            onChanged: (value) => setState(() {
              _settings = _settings.copyWith(panWidth: value);
            }),
            onChangeEnd: (value) =>
                _update(_settings.copyWith(panWidth: value)),
          ),
          _slider(
            label: 'Depth: ${_settings.spatialDepth.toStringAsFixed(2)}',
            value: _settings.spatialDepth,
            min: 0.0,
            max: 1.0,
            onChanged: (value) => setState(() {
              _settings = _settings.copyWith(spatialDepth: value);
            }),
            onChangeEnd: (value) =>
                _update(_settings.copyWith(spatialDepth: value)),
          ),
          _slider(
            label: 'Warmth: ${_settings.warmth.toStringAsFixed(1)} dB',
            value: _settings.warmth,
            min: -3.0,
            max: 3.0,
            onChanged: (value) => setState(() {
              _settings = _settings.copyWith(warmth: value);
            }),
            onChangeEnd: (value) => _update(_settings.copyWith(warmth: value)),
          ),
          _slider(
            label: l10n.orbitRadius(_settings.orbitRadius.toStringAsFixed(1)),
            value: _settings.orbitRadius,
            min: 0.1,
            max: 5,
            onChanged: (value) => setState(() {
              _settings = _settings.copyWith(orbitRadius: value);
            }),
            onChangeEnd: (value) =>
                _update(_settings.copyWith(orbitRadius: value)),
          ),
          DropdownButtonFormField<int>(
            initialValue: _settings.crossfadeSeconds,
            decoration: InputDecoration(labelText: l10n.crossfade),
            items: [
              DropdownMenuItem(value: 0, child: Text(l10n.off)),
              DropdownMenuItem(value: 3, child: Text(l10n.seconds(3))),
              DropdownMenuItem(value: 5, child: Text(l10n.seconds(5))),
              DropdownMenuItem(value: 8, child: Text(l10n.seconds(8))),
              DropdownMenuItem(value: 10, child: Text(l10n.seconds(10))),
            ],
            onChanged: (value) => _update(
              _settings.copyWith(crossfadeSeconds: value),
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

  Future<void> _update(AppSettings updated) async {
    try {
      await context.read<MusicController>().updateSettings(updated);
      if (mounted) setState(() => _settings = updated);
    } catch (error) {
      if (!mounted) return;
      _showError(
        AppLocalizations.of(context)!.saveSettingsError(error.toString()),
      );
    }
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
