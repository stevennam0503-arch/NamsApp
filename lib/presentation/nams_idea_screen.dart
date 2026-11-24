import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/song.dart';
import '../domain/song_spatial_preset.dart';
import '../domain/spatial_audio.dart';
import '../l10n/app_localizations.dart';
import 'music_controller.dart';
import 'ocean_waves.dart';

enum NamsIdeaSpatialMode { off, eightD, liveSpace }

class NamsIdeaScreen extends StatefulWidget {
  const NamsIdeaScreen({required this.song, super.key});

  final Song song;

  @override
  State<NamsIdeaScreen> createState() => _NamsIdeaScreenState();
}

class _NamsIdeaScreenState extends State<NamsIdeaScreen>
    with WidgetsBindingObserver, RouteAware {
  static const _aqua = Color(0xFF43E0D3);
  static const _navy = Color(0xFF06162D);

  late final MusicController _controller;
  late SongSpatialPreset _preset;
  int? _selectedSegmentIndex;
  bool _saved = false;
  bool _saving = false;
  PageRoute<dynamic>? _route;
  bool _routeIsTop = true;
  bool _appResumed = true;
  bool _observingPosition = false;

  bool get _screenActive => _routeIsTop && _appResumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appResumed = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _controller = context.read<MusicController>();
    final savedPreset = widget.song.spatialPreset;
    _preset = savedPreset ??
        SongSpatialPreset.fromSettings(
          _controller.settings,
          eightDEnabled: _controller.isEightDEnabled,
          liveSpaceEnabled: _controller.isLiveSpaceEnabled,
        );
    final activeSegment =
        _preset.segmentAt(_controller.player.position.inMilliseconds);
    if (activeSegment != null) {
      _selectedSegmentIndex = _preset.segments.indexOf(activeSegment);
    }
    _controller.player.setSegmentAutomationPaused(true);
    _syncPositionObserver();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _route) {
      if (_route != null) oceanWaveRouteObserver.unsubscribe(this);
      _route = route;
      oceanWaveRouteObserver.subscribe(this, route);
      _routeIsTop = route.isCurrent;
      _syncPositionObserver();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    _syncPositionObserver();
    if (mounted) setState(() {});
  }

  @override
  void didPush() => _setRouteTop(true);

  @override
  void didPushNext() => _setRouteTop(false);

  @override
  void didPopNext() => _setRouteTop(true);

  @override
  void didPop() => _setRouteTop(false);

  void _setRouteTop(bool isTop) {
    if (_routeIsTop == isTop) return;
    _routeIsTop = isTop;
    _syncPositionObserver();
    if (mounted) setState(() {});
  }

  void _syncPositionObserver() {
    if (_screenActive && !_observingPosition) {
      _observingPosition = true;
      _controller.player.addLivePositionObserver();
    } else if (!_screenActive && _observingPosition) {
      _observingPosition = false;
      _controller.player.removeLivePositionObserver();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_route != null) oceanWaveRouteObserver.unsubscribe(this);
    if (_observingPosition) {
      _observingPosition = false;
      _controller.player.removeLivePositionObserver();
    }
    if (!_saved) unawaited(_controller.endSegmentPreview());
    super.dispose();
  }

  SongSpatialSegment get _draft {
    final selected = _selectedSegment;
    if (selected != null) return selected;
    return SongSpatialSegment(
      startMs: 0,
      eightDEnabled: _preset.eightDEnabled,
      liveSpaceEnabled: _preset.liveSpaceEnabled,
      pitchSemitones: _preset.pitchSemitones,
      playbackSpeed: _preset.playbackSpeed,
      liveSpacePreservePitch: _preset.liveSpacePreservePitch,
      outputProfile: _preset.outputProfile,
      carSeatPosition: _preset.carSeatPosition,
      spatialPattern: _preset.spatialPattern,
      orbitSpeedSeconds: _preset.orbitSpeedSeconds,
      orbitRadius: _preset.orbitRadius,
      spatialDepth: _preset.spatialDepth,
      panWidth: _preset.panWidth,
      warmth: _preset.warmth,
      liveSpacePreset: _preset.liveSpacePreset,
      liveSpaceTone: _preset.liveSpaceTone,
      liveSpaceWidth: _preset.liveSpaceWidth,
      liveSpaceDepth: _preset.liveSpaceDepth,
    );
  }

  SongSpatialSegment? get _selectedSegment {
    final index = _selectedSegmentIndex;
    if (index == null || index < 0 || index >= _preset.segments.length) {
      return null;
    }
    return _preset.segments[index];
  }

  bool get _editingSegment => _selectedSegment != null;

  int get _positionMs => _controller.player.position.inMilliseconds
      .clamp(0, math.max(0, widget.song.durationMs))
      .toInt();

  void _updateDraft(SongSpatialSegment Function(SongSpatialSegment) update) {
    final changed = update(_draft);
    setState(() {
      if (_editingSegment) {
        final index = _selectedSegmentIndex!;
        final segments = [..._preset.segments];
        segments[index] = changed;
        _preset = _preset.copyWith(segments: segments);
        _selectedSegmentIndex = _preset.segments.indexOf(changed);
      } else {
        _preset = _preset.copyWith(
          eightDEnabled: changed.eightDEnabled,
          liveSpaceEnabled: changed.liveSpaceEnabled,
          outputProfile: changed.outputProfile,
          carSeatPosition: changed.carSeatPosition,
          spatialPattern: changed.spatialPattern,
          orbitSpeedSeconds: changed.orbitSpeedSeconds,
          orbitRadius: changed.orbitRadius,
          spatialDepth: changed.spatialDepth,
          panWidth: changed.panWidth,
          warmth: changed.warmth,
          liveSpacePreset: changed.liveSpacePreset,
          liveSpaceTone: changed.liveSpaceTone,
          liveSpaceWidth: changed.liveSpaceWidth,
          liveSpaceDepth: changed.liveSpaceDepth,
          liveSpaceSpeed: changed.liveSpaceEnabled
              ? changed.playbackSpeed
              : _preset.liveSpaceSpeed,
          liveSpacePreservePitch: changed.liveSpacePreservePitch,
          pitchSemitones: changed.pitchSemitones,
          playbackSpeed: changed.playbackSpeed,
        );
      }
    });
    unawaited(_preview(changed));
  }

  Future<void> _preview(SongSpatialSegment segment) async {
    try {
      await _controller.previewSegmentSettings(segment);
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.namsIdeaPreviewFailure),
        ),
      );
    }
  }

  SongSpatialSegment _makeSegment(int startMs, int? endMs) {
    final source = _selectedSegment ?? _draft;
    return source.copyWith(
      startMs: startMs,
      endMs: endMs,
      clearEndMs: endMs == null,
    );
  }

  void _addSegment() {
    final position =
        _positionMs.clamp(0, math.max(0, widget.song.durationMs)).toInt();
    final existing = _preset.segmentAt(position);
    final segments = [..._preset.segments];
    if (existing != null && position > existing.startMs) {
      final index = segments.indexOf(existing);
      segments[index] = existing.copyWith(endMs: position);
      final next = _makeSegment(position, existing.endMs);
      segments.add(next);
      _preset = _preset.copyWith(segments: segments);
      _selectedSegmentIndex = _preset.segments.indexOf(next);
    } else {
      if (existing?.startMs == position) {
        _selectedSegmentIndex = segments.indexOf(existing!);
        setState(() {});
        return;
      }
      final next = _makeSegment(position, null);
      segments.add(next);
      _preset = _preset.copyWith(segments: segments);
      _selectedSegmentIndex = _preset.segments.indexOf(next);
    }
    setState(() {});
    final selected = _selectedSegment;
    if (selected != null) unawaited(_preview(selected));
  }

  void _applyToWholeSong() {
    final segment = _draft;
    setState(() {
      _selectedSegmentIndex = null;
      _preset = _preset.copyWith(
        segments: const [],
        eightDEnabled: segment.eightDEnabled,
        liveSpaceEnabled: segment.liveSpaceEnabled,
        outputProfile: segment.outputProfile,
        carSeatPosition: segment.carSeatPosition,
        spatialPattern: segment.spatialPattern,
        orbitSpeedSeconds: segment.orbitSpeedSeconds,
        orbitRadius: segment.orbitRadius,
        spatialDepth: segment.spatialDepth,
        panWidth: segment.panWidth,
        warmth: segment.warmth,
        liveSpacePreset: segment.liveSpacePreset,
        liveSpaceTone: segment.liveSpaceTone,
        liveSpaceWidth: segment.liveSpaceWidth,
        liveSpaceDepth: segment.liveSpaceDepth,
        liveSpacePreservePitch: segment.liveSpacePreservePitch,
        pitchSemitones: segment.pitchSemitones,
        playbackSpeed: segment.playbackSpeed,
      );
    });
    unawaited(_preview(_draft));
  }

  void _selectSegment(SongSpatialSegment segment) {
    setState(() {
      _selectedSegmentIndex = _preset.segments.indexOf(segment);
    });
    unawaited(_seek(segment.startMs));
  }

  void _updateBoundary({required bool start, required int value}) {
    final selected = _selectedSegment;
    if (selected == null) return;
    final bounded = value.clamp(0, math.max(0, widget.song.durationMs)).toInt();
    final updated = start
        ? (bounded < (selected.endMs ?? widget.song.durationMs)
            ? selected.copyWith(startMs: bounded)
            : selected)
        : (bounded > selected.startMs
            ? selected.copyWith(endMs: bounded)
            : selected.copyWith(clearEndMs: true));
    final segments = [..._preset.segments];
    segments[_selectedSegmentIndex!] = updated;
    setState(() {
      _preset = _preset.copyWith(segments: segments);
      _selectedSegmentIndex = _preset.segments.indexOf(updated);
    });
    unawaited(_preview(updated));
  }

  void _deleteSegment() {
    final index = _selectedSegmentIndex;
    if (index == null) return;
    final segments = [..._preset.segments]..removeAt(index);
    setState(() {
      _preset = _preset.copyWith(segments: segments);
      _selectedSegmentIndex =
          segments.isEmpty ? null : math.min(index, segments.length - 1);
    });
    if (_selectedSegment == null) {
      unawaited(_preview(_draft));
    } else {
      unawaited(_preview(_selectedSegment!));
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await _controller.saveSongSpatialPreset(widget.song, _preset);
      if (!mounted) return;
      _saved = true;
      _controller.player.setSegmentAutomationPaused(false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)!
                .songSpatialPresetSaved(widget.song.title),
          ),
        ),
      );
      Navigator.of(context).pop();
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)!
                .songSpatialPresetSaveFailure(error.toString()),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clearPreset() async {
    final l10n = AppLocalizations.of(context)!;
    final shouldClear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.songSpatialPresetClearTitle),
        content:
            Text(l10n.songSpatialPresetClearConfirmation(widget.song.title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.songSpatialPresetRemoveAction),
          ),
        ],
      ),
    );
    if (shouldClear != true) return;
    try {
      await _controller.clearSongSpatialPreset(widget.song);
      if (!mounted) return;
      _saved = true;
      _controller.player.setSegmentAutomationPaused(false);
      Navigator.of(context).pop();
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.songSpatialPresetSaveFailure(error.toString())),
        ),
      );
    }
  }

  Future<void> _seek(int milliseconds) async {
    final bounded =
        milliseconds.clamp(0, math.max(0, widget.song.durationMs)).toInt();
    await _controller.seek(Duration(milliseconds: bounded));
    if (mounted) await _preview(_draft);
  }

  Future<void> _togglePlayback() async {
    await _controller.togglePlayback();
    if (mounted) await _preview(_draft);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.namsIdea),
        actions: [
          if (widget.song.spatialPreset != null)
            IconButton(
              tooltip: l10n.songSpatialPresetRemoveAction,
              onPressed: _clearPreset,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_rounded),
              label: Text(l10n.save),
            ),
          ),
        ],
      ),
      body: TickerMode(
        enabled: _screenActive,
        child: StreamBuilder<Duration>(
          stream: _screenActive ? _controller.player.positionStream : null,
          initialData: _controller.player.position,
          builder: (context, snapshot) {
          final position = snapshot.data ?? Duration.zero;
          final duration = Duration(milliseconds: widget.song.durationMs);
          final maxMs = math.max(1, duration.inMilliseconds);
          final currentMs = position.inMilliseconds.clamp(0, maxMs);
          return ListView(
            key: const Key('nams-idea-list'),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              _buildTrackCard(theme, position, duration, currentMs, maxMs),
              const SizedBox(height: 12),
              _buildTimeline(l10n),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    key: const Key('nams-idea-add-segment'),
                    onPressed: _addSegment,
                    icon: const Icon(Icons.add_rounded),
                    label: Text(
                      '${l10n.namsIdeaAddSegment} · ${_formatMs(_positionMs)}',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _applyToWholeSong,
                    icon: const Icon(Icons.all_inclusive_rounded),
                    label: Text(l10n.namsIdeaApplyWholeSong),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _buildEditor(l10n, theme),
            ],
          );
        },
        ),
      ),
    );
  }

  Widget _buildTrackCard(
    ThemeData theme,
    Duration position,
    Duration duration,
    int currentMs,
    int maxMs,
  ) {
    final l10n = AppLocalizations.of(context)!;
    return Card(
      color: _navy.withValues(
          alpha: theme.brightness == Brightness.dark ? 0.9 : 0.08),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.song.title, style: theme.textTheme.titleLarge),
            Text(
              widget.song.artist,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Row(
              children: [
                IconButton(
                  tooltip: _controller.isPlaying ? l10n.pause : l10n.play,
                  onPressed: _togglePlayback,
                  icon: Icon(
                    _controller.isPlaying
                        ? Icons.pause_circle_filled_rounded
                        : Icons.play_circle_fill_rounded,
                    size: 38,
                    color: _aqua,
                  ),
                ),
                Expanded(
                  child: Slider(
                    key: const Key('nams-idea-position-slider'),
                    value: currentMs.toDouble(),
                    max: maxMs.toDouble(),
                    onChanged: (value) => unawaited(_seek(value.round())),
                  ),
                ),
                Text(
                    '${_formatDuration(position)} / ${_formatDuration(duration)}'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimeline(AppLocalizations l10n) {
    final durationMs = math.max(1, widget.song.durationMs);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.namsIdeaTimeline,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) => GestureDetector(
                key: const Key('nams-idea-timeline'),
                behavior: HitTestBehavior.opaque,
                onTapUp: (details) {
                  final ms = (details.localPosition.dx /
                          constraints.maxWidth *
                          durationMs)
                      .round();
                  final segment = _preset.segmentAt(ms);
                  if (segment != null) _selectSegment(segment);
                },
                child: SizedBox(
                  height: 68,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _TimelinePainter(
                      durationMs: durationMs,
                      segments: _preset.segments,
                      selectedIndex: _selectedSegmentIndex,
                      normalColor:
                          Theme.of(context).colorScheme.surfaceContainerHighest,
                    ),
                  ),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_formatMs(0)),
                Text(_formatMs(durationMs)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditor(AppLocalizations l10n, ThemeData theme) {
    final segment = _draft;
    final mode = segment.eightDEnabled
        ? NamsIdeaSpatialMode.eightD
        : segment.liveSpaceEnabled
            ? NamsIdeaSpatialMode.liveSpace
            : NamsIdeaSpatialMode.off;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _editingSegment
                  ? l10n.namsIdeaSegmentSettings
                  : l10n.namsIdeaWholeSong,
              style: theme.textTheme.titleLarge,
            ),
            if (_editingSegment) ...[
              const SizedBox(height: 8),
              _buildSegmentTimeControls(segment, l10n),
            ],
            const SizedBox(height: 12),
            _buildValueSlider(
              key: const Key('nams-idea-pitch-slider'),
              title: l10n.namsIdeaPitch,
              value: segment.pitchSemitones,
              min: -12,
              max: 12,
              divisions: 48,
              valueLabel: segment.pitchSemitones.abs() < 0.01
                  ? '0.0 st (${l10n.namsIdeaOriginalPitch})'
                  : '${segment.pitchSemitones > 0 ? '+' : ''}${segment.pitchSemitones.toStringAsFixed(1)} st',
              onChanged: (value) => _updateDraft(
                  (current) => current.copyWith(pitchSemitones: value)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: l10n.namsIdeaPreview,
                    onPressed: () => unawaited(_preview(_draft)),
                    icon: const Icon(Icons.play_arrow_rounded),
                  ),
                  IconButton(
                    tooltip: l10n.namsIdeaResetPitch,
                    onPressed: () => _updateDraft(
                      (current) => current.copyWith(pitchSemitones: 0),
                    ),
                    icon: const Icon(Icons.restart_alt_rounded),
                  ),
                ],
              ),
            ),
            _buildValueSlider(
              key: const Key('nams-idea-speed-slider'),
              title: l10n.namsIdeaSpeed,
              value: segment.playbackSpeed,
              min: liveSpaceMinSpeed,
              max: liveSpaceMaxSpeed,
              divisions: 75,
              valueLabel: '${segment.playbackSpeed.toStringAsFixed(2)}x',
              onChanged: (value) => _updateDraft(
                  (current) => current.copyWith(playbackSpeed: value)),
              trailing: IconButton(
                tooltip: l10n.namsIdeaResetSpeed,
                onPressed: () => _updateDraft(
                  (current) => current.copyWith(playbackSpeed: 1.0),
                ),
                icon: const Icon(Icons.restart_alt_rounded),
              ),
            ),
            const SizedBox(height: 12),
            Text(l10n.namsIdeaSpatialMode, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<NamsIdeaSpatialMode>(
              key: const Key('nams-idea-mode-selector'),
              segments: [
                ButtonSegment(
                  value: NamsIdeaSpatialMode.off,
                  label: Text(l10n.off),
                ),
                ButtonSegment(
                  value: NamsIdeaSpatialMode.eightD,
                  label: Text(l10n.eightD),
                ),
                ButtonSegment(
                  value: NamsIdeaSpatialMode.liveSpace,
                  label: Text(l10n.spaceLabel),
                ),
              ],
              selected: {mode},
              onSelectionChanged: (selection) {
                final value = selection.first;
                _updateDraft(
                  (current) => current.copyWith(
                    eightDEnabled: value == NamsIdeaSpatialMode.eightD,
                    liveSpaceEnabled: value == NamsIdeaSpatialMode.liveSpace,
                  ),
                );
              },
            ),
            if (mode == NamsIdeaSpatialMode.eightD) ...[
              const SizedBox(height: 12),
              _buildDropdown<OutputProfile>(
                label: l10n.spaceOutputProfile,
                value: segment.outputProfile,
                values: OutputProfile.values,
                display: (value) => switch (value) {
                  OutputProfile.auto => l10n.outputProfileAuto,
                  OutputProfile.headphones => l10n.outputProfileHeadphones,
                  OutputProfile.car => l10n.outputProfileCar,
                  OutputProfile.speaker => l10n.outputProfileSpeaker,
                  OutputProfile.tws => l10n.spaceTwsSynergy,
                },
                onChanged: (value) => _updateDraft(
                  (current) => current.copyWith(outputProfile: value),
                ),
              ),
              _buildDropdown<SpatialPattern>(
                label: l10n.spacePattern,
                value: segment.spatialPattern,
                values: SpatialPattern.values,
                display: (value) => switch (value) {
                  SpatialPattern.orbit => l10n.spacePatternOrbit,
                  SpatialPattern.dome => l10n.spacePatternDome,
                  SpatialPattern.figureEight => l10n.spacePatternFigureEight,
                  SpatialPattern.sway => l10n.spacePatternSway,
                  SpatialPattern.studioStage => l10n.spacePatternStudioStage,
                  SpatialPattern.wildBreeze => l10n.spacePatternWildBreeze,
                  SpatialPattern.fsz => l10n.spacePatternFsz,
                },
                onChanged: (value) => _updateDraft(
                  (current) => current.copyWith(spatialPattern: value),
                ),
              ),
              _buildValueSlider(
                title: l10n.orbitSpeed,
                value: segment.orbitSpeedSeconds.toDouble(),
                min: 1,
                max: 120,
                divisions: 119,
                valueLabel: l10n.seconds(segment.orbitSpeedSeconds),
                onChanged: (value) => _updateDraft(
                  (current) =>
                      current.copyWith(orbitSpeedSeconds: value.round()),
                ),
              ),
              _buildValueSlider(
                title: l10n.spaceWidth,
                value: segment.panWidth,
                min: 0,
                max: 1,
                divisions: 100,
                valueLabel: '${(segment.panWidth * 100).round()}%',
                onChanged: (value) => _updateDraft(
                  (current) => current.copyWith(panWidth: value),
                ),
              ),
              _buildValueSlider(
                title: l10n.spaceLiveUnderwaterDepth,
                value: segment.spatialDepth,
                min: 0,
                max: 1,
                divisions: 100,
                valueLabel: '${(segment.spatialDepth * 100).round()}%',
                onChanged: (value) => _updateDraft(
                  (current) => current.copyWith(spatialDepth: value),
                ),
              ),
              _buildValueSlider(
                title: l10n.spaceWarmth,
                value: segment.warmth,
                min: -3,
                max: 3,
                divisions: 60,
                valueLabel: segment.warmth.toStringAsFixed(1),
                onChanged: (value) =>
                    _updateDraft((current) => current.copyWith(warmth: value)),
              ),
            ],
            if (mode == NamsIdeaSpatialMode.liveSpace) ...[
              const SizedBox(height: 12),
              _buildDropdown<LiveSpaceRoomPreset>(
                label: l10n.namsIdeaRoom,
                value: segment.liveSpacePreset,
                values: LiveSpaceRoomPreset.values,
                display: (value) => switch (value) {
                  LiveSpaceRoomPreset.smallClub => l10n.spaceLiveSmallClub,
                  LiveSpaceRoomPreset.liveHall => l10n.spaceLiveHall,
                  LiveSpaceRoomPreset.openStage => l10n.spaceLiveOpenStage,
                  LiveSpaceRoomPreset.slowedReverb =>
                    l10n.spaceLiveSlowedReverb,
                  LiveSpaceRoomPreset.nightcore => l10n.spaceLiveNightcore,
                  LiveSpaceRoomPreset.underwater => l10n.spaceLiveUnderwater,
                },
                onChanged: (value) => _updateDraft((current) {
                  final defaults = liveSpaceDefaultsFor(value);
                  if (defaults != null) {
                    return current.copyWith(
                      liveSpacePreset: value,
                      liveSpaceTone: defaults.tone,
                      liveSpaceWidth: defaults.width,
                      liveSpaceDepth: defaults.depth,
                      playbackSpeed: defaults.speed,
                      liveSpacePreservePitch: defaults.preservePitch,
                    );
                  }
                  return current.copyWith(
                    liveSpacePreset: value,
                    playbackSpeed: liveSpaceSpeedAfterPresetChange(
                      from: current.liveSpacePreset,
                      to: value,
                      currentSpeed: current.playbackSpeed,
                    ),
                  );
                }),
              ),
              _buildDropdown<LiveSpaceTonePreset>(
                label: l10n.spaceLiveTone,
                value: segment.liveSpaceTone,
                values: LiveSpaceTonePreset.values,
                display: (value) => switch (value) {
                  LiveSpaceTonePreset.acoustic => l10n.spaceToneAcoustic,
                  LiveSpaceTonePreset.balanced => l10n.spaceToneBalanced,
                  LiveSpaceTonePreset.bassBoost => l10n.spaceToneBassBoost,
                },
                onChanged: (value) => _updateDraft(
                  (current) => current.copyWith(liveSpaceTone: value),
                ),
              ),
              _buildValueSlider(
                title: l10n.spaceLiveWidth,
                value: segment.liveSpaceWidth,
                min: 0,
                max: 1,
                divisions: 100,
                valueLabel: '${(segment.liveSpaceWidth * 100).round()}%',
                onChanged: (value) => _updateDraft(
                  (current) => current.copyWith(liveSpaceWidth: value),
                ),
              ),
              _buildValueSlider(
                title: l10n.spaceLiveDepth,
                value: segment.liveSpaceDepth,
                min: 0,
                max: 1,
                divisions: 100,
                valueLabel: '${(segment.liveSpaceDepth * 100).round()}%',
                onChanged: (value) => _updateDraft(
                  (current) => current.copyWith(liveSpaceDepth: value),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.spaceLivePitchPreserve),
                value: segment.liveSpacePreservePitch,
                onChanged: (value) => _updateDraft(
                  (current) => current.copyWith(liveSpacePreservePitch: value),
                ),
              ),
            ],
            if (_editingSegment)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _deleteSegment,
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: Text(l10n.namsIdeaDeleteSegment),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSegmentTimeControls(
    SongSpatialSegment segment,
    AppLocalizations l10n,
  ) {
    final index = _selectedSegmentIndex!;
    final isLast = index == _preset.segments.length - 1;
    final end = segment.endMs ?? widget.song.durationMs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${l10n.namsIdeaFrom} ${_formatMs(segment.startMs)}  →  '
          '${l10n.namsIdeaTo} ${segment.endMs == null || (isLast && end >= widget.song.durationMs) ? l10n.namsIdeaEndOfSong : _formatMs(end)}',
        ),
        Wrap(
          spacing: 4,
          children: [
            TextButton(
              onPressed: () => _updateBoundary(start: true, value: _positionMs),
              child: Text('${l10n.namsIdeaSetStart} ${_formatMs(_positionMs)}'),
            ),
            TextButton(
              onPressed: () =>
                  _updateBoundary(start: false, value: _positionMs),
              child: Text('${l10n.namsIdeaSetEnd} ${_formatMs(_positionMs)}'),
            ),
          ],
        ),
        Row(
          children: [
            Text(l10n.namsIdeaFrom),
            IconButton(
              tooltip: '-1s',
              onPressed: () => _updateBoundary(
                start: true,
                value: math.max(0, segment.startMs - 1000).toInt(),
              ),
              icon: const Icon(Icons.remove_circle_outline_rounded),
            ),
            IconButton(
              tooltip: '+1s',
              onPressed: () => _updateBoundary(
                start: true,
                value: math.min(end - 1, segment.startMs + 1000).toInt(),
              ),
              icon: const Icon(Icons.add_circle_outline_rounded),
            ),
            const Spacer(),
            Text(l10n.namsIdeaTo),
            IconButton(
              tooltip: '-1s',
              onPressed: () => _updateBoundary(
                start: false,
                value: math.max(segment.startMs + 1, end - 1000).toInt(),
              ),
              icon: const Icon(Icons.remove_circle_outline_rounded),
            ),
            IconButton(
              tooltip: '+1s',
              onPressed: () => _updateBoundary(
                start: false,
                value: math.min(widget.song.durationMs, end + 1000).toInt(),
              ),
              icon: const Icon(Icons.add_circle_outline_rounded),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildValueSlider({
    Key? key,
    required String title,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required String valueLabel,
    required ValueChanged<double> onChanged,
    Widget? trailing,
  }) =>
      Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(title)),
              Text(
                valueLabel,
                style: const TextStyle(
                  color: _aqua,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          Slider(
            key: key,
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ],
      );

  Widget _buildDropdown<T extends Enum>({
    required String label,
    required T value,
    required List<T> values,
    required String Function(T value) display,
    required ValueChanged<T> onChanged,
  }) =>
      DropdownButtonFormField<T>(
        initialValue: value,
        decoration: InputDecoration(labelText: label),
        items: values
            .map(
              (item) => DropdownMenuItem<T>(
                value: item,
                child: Text(display(item)),
              ),
            )
            .toList(),
        onChanged: (item) {
          if (item != null) onChanged(item);
        },
      );
}

String _formatMs(int milliseconds) {
  final seconds = milliseconds ~/ 1000;
  return '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
      '${(seconds % 60).toString().padLeft(2, '0')}';
}

String _formatDuration(Duration duration) => _formatMs(duration.inMilliseconds);

class _TimelinePainter extends CustomPainter {
  _TimelinePainter({
    required this.durationMs,
    required this.segments,
    required this.selectedIndex,
    required this.normalColor,
  });

  final int durationMs;
  final List<SongSpatialSegment> segments;
  final int? selectedIndex;
  final Color normalColor;

  @override
  void paint(Canvas canvas, Size size) {
    const top = 14.0;
    const height = 40.0;
    final background = Paint()..color = normalColor;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, top, size.width, height),
        const Radius.circular(9),
      ),
      background,
    );
    for (var index = 0; index < segments.length; index++) {
      final segment = segments[index];
      final start =
          (segment.startMs / durationMs * size.width).clamp(0.0, size.width);
      final endMs = segment.endMs ?? durationMs;
      final end = (endMs / durationMs * size.width).clamp(start, size.width);
      final rect = Rect.fromLTWH(start, top, math.max(1, end - start), height);
      final color = segment.eightDEnabled
          ? const Color(0xFF43E0D3)
          : segment.liveSpaceEnabled
              ? const Color(0xFF5DE2A5)
              : const Color(0xFF7890A8);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(7)),
        Paint()..color = color,
      );
      if (selectedIndex == index) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect.deflate(1), const Radius.circular(7)),
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      final time = _formatMs(segment.startMs);
      final pitch = segment.pitchSemitones.abs() < 0.01
          ? ''
          : ' ${segment.pitchSemitones > 0 ? '+' : ''}'
              '${segment.pitchSemitones.toStringAsFixed(0)} st';
      final text = TextPainter(
        text: TextSpan(
          text: '$time$pitch',
          style: const TextStyle(
            color: Color(0xFF06162D),
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: math.max(0, rect.width - 6));
      if (text.width <= rect.width - 6) {
        text.paint(canvas, Offset(start + 4, top + (height - text.height) / 2));
      }
    }
  }

  @override
  bool shouldRepaint(_TimelinePainter oldDelegate) =>
      durationMs != oldDelegate.durationMs ||
      selectedIndex != oldDelegate.selectedIndex ||
      normalColor != oldDelegate.normalColor ||
      !identical(segments, oldDelegate.segments);
}
