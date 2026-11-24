import 'dart:async';

import 'package:eight_d_pulse_player/data/audio_engine_adapter.dart';
import 'package:eight_d_pulse_player/data/media_scanner.dart';
import 'package:eight_d_pulse_player/data/song_database.dart';
import 'package:eight_d_pulse_player/data/song_repository.dart';
import 'package:eight_d_pulse_player/domain/player_state.dart';
import 'package:eight_d_pulse_player/domain/repeat_mode.dart';
import 'package:eight_d_pulse_player/domain/shuffle_mode.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:eight_d_pulse_player/l10n/app_localizations.dart';
import 'package:eight_d_pulse_player/presentation/music_controller.dart';
import 'package:eight_d_pulse_player/presentation/now_playing_screen.dart';
import 'package:eight_d_pulse_player/presentation/ocean_waves.dart';
import 'package:eight_d_pulse_player/presentation/queue_screen.dart';
import 'package:eight_d_pulse_player/presentation/widgets/dolphin_reef_scene.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _SilentAdapter implements AudioEngineAdapter {
  final StreamController<AudioEngineEvent> _events =
      StreamController<AudioEngineEvent>.broadcast();
  bool _initialized = false;
  bool _hasActiveTrack = false;
  Duration _position = Duration.zero;
  Duration _duration = const Duration(minutes: 3);

  @override
  String get engineName => 'test_media3';

  @override
  AudioEngineCapabilities get capabilities => const AudioEngineCapabilities(
        handlesSpatialRotationNatively: true,
        pushesTrackCompletionEvents: true,
        requiresIdleDeinit: false,
        supportsSeamlessNextPreload: true,
        supportsNativeCrossfade: true,
        supportsAudioOffload: true,
      );

  @override
  Stream<AudioEngineEvent> get events => _events.stream;

  @override
  bool get isInitialized => _initialized;

  @override
  bool get hasActiveTrack => _hasActiveTrack;

  @override
  bool get isCrossfading => false;

  @override
  Duration get currentPosition => _position;

  @override
  Duration get activeTrackDuration => _duration;

  @override
  Future<void> initialize() async => _initialized = true;

  @override
  Future<void> playTrack(
    AudioTrackSpec track, {
    Duration initialPosition = Duration.zero,
    bool paused = false,
    bool looping = false,
    double volume = 1.0,
  }) async {
    _hasActiveTrack = true;
    _position = initialPosition;
    _duration = track.duration;
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume({bool looping = false}) async {}

  @override
  Future<void> stop() async => _hasActiveTrack = false;

  @override
  Future<void> seek(Duration position) async => _position = position;

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setLooping(bool looping) async {}

  @override
  Future<Duration> getPosition() async => _position;

  @override
  Future<void> applySpatialConfig(
    AudioSpatialConfig config, {
    required bool isPlaying,
  }) async {}

  @override
  Future<void> setNextTrack(AudioTrackSpec? nextTrack) async {}

  @override
  Future<void> startCrossfade(AudioTrackSpec nextTrack, Duration duration) async {}

  @override
  Future<void> cancelCrossfade() async {}

  @override
  Future<void> setUiActive(bool active) async {}

  @override
  Future<void> setOffloadPolicy(AudioOffloadPolicy policy) async {}

  @override
  Future<void> releaseResources() async {
    _initialized = false;
    _hasActiveTrack = false;
  }

  @override
  Future<void> dispose() async => _events.close();
}

Song _song(int id, String title) => Song(
      id: id,
      title: title,
      artist: 'Ocean Artist',
      album: '',
      durationMs: 180000,
      path: '/music/$id.mp3',
      playCount: id,
      moodTags: const ['Chill'],
      addedDate: 0,
    );

class _NoopStateRepository extends SongRepository {
  _NoopStateRepository(super.database, super.scanner);

  @override
  Future<void> savePlayerState(PlayerState state) async {}
}

void main() {
  sqfliteFfiInit();

  Future<MusicController> buildController() async {
    final db = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repo = _NoopStateRepository(db, MediaScanner());
    final songs = [
      _song(1, 'History One'),
      _song(2, 'Current Wave'),
      _song(3, 'Dolphin Song'),
      _song(4, 'Coral Next'),
    ];
    final controller = MusicController(
      repository: repo,
      audioEngine: _SilentAdapter(),
    );
    await controller.player.setCatalog(songs);
    controller.player.restorePlayerState(
      PlayerState(
        currentSongId: songs[1].id,
        positionMs: 15000,
        queueSongIds: songs.map((s) => s.id).toList(),
        queueIndex: 1,
        shuffleMode: ShuffleMode.off,
        selectedMoods: const {},
        isEightDEnabled: false,
      ),
    );
    return controller;
  }

  testWidgets(
      'Dolphin QueueScreen shows strictly 1 upcoming song, swaps cleanly, and handles repeat/empty states',
      (tester) async {
    final controller = await buildController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<MusicController>.value(
        value: controller,
        child: MaterialApp(
          locale: const Locale('vi'),
          navigatorObservers: [oceanWaveRouteObserver],
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const QueueScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Only the 1 preloaded next song ("Dolphin Song") appears on the Dolphin!
    expect(find.byType(DolphinReefScene), findsOneWidget);
    expect(find.byKey(const Key('dolphin-song-crest')), findsOneWidget);
    expect(find.text('Dolphin Song'), findsOneWidget);
    expect(find.text('History One'), findsNothing);
    expect(find.text('Coral Next'), findsNothing);

    // Removing the next song promotes "Coral Next" onto the Dolphin.
    await tester.tap(find.byKey(const Key('queue-remove-next-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Coral Next'), findsOneWidget);
    expect(find.text('Dolphin Song'), findsNothing);

    // RepeatMode.forever shows repeating current song on Dolphin and hides remove button.
    controller.player.setRepeatMode(RepeatMode.forever);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('ĐANG LẶP LẠI'), findsOneWidget);
    expect(find.byKey(const Key('queue-remove-next-button')), findsNothing);

    // Removing the last upcoming song when repeat is off shows serene empty state.
    controller.player.setRepeatMode(RepeatMode.off);
    await tester.pump();
    await tester.tap(find.byKey(const Key('queue-remove-next-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('dolphin-song-crest')), findsNothing);
    expect(find.text('Hàng đợi đang trống'), findsOneWidget);

    // Clean unmount stops scene timer cleanly with zero pending timers.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'Pushing QueueScreen hibernates NowPlayingScreen background and drops live position observer',
      (tester) async {
    final controller = await buildController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<MusicController>.value(
        value: controller,
        child: MaterialApp(
          locale: const Locale('vi'),
          navigatorObservers: [oceanWaveRouteObserver],
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const NowPlayingScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // While NowPlayingScreen is active, eye backdrop is live and live position observer is registered.
    expect(find.byKey(const ValueKey('eye-active')), findsOneWidget);
    expect(controller.player.hasLivePositionObservers, isTrue);

    // Push QueueScreen on top of NowPlayingScreen.
    final queueBtn = find.byKey(const Key('now-playing-queue-button'));
    await tester.ensureVisible(queueBtn);
    await tester.tap(queueBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    // QueueScreen's Dolphin reef is active while NowPlayingScreen's eye & live position observer hibernate!
    expect(find.byKey(const ValueKey('dolphin-reef-active')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('eye-hibernated'), skipOffstage: false),
      findsOneWidget,
    );
    expect(controller.player.hasLivePositionObservers, isFalse);

    // Popping QueueScreen smoothly wakes NowPlayingScreen and re-attaches live position observer!
    Navigator.of(tester.element(find.byType(QueueScreen))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('eye-active')), findsOneWidget);
    expect(controller.player.hasLivePositionObservers, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
