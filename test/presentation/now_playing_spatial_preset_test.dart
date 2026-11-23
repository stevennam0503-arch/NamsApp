import 'package:eight_d_pulse_player/data/media_scanner.dart';
import 'package:eight_d_pulse_player/data/song_database.dart';
import 'package:eight_d_pulse_player/data/song_repository.dart';
import 'package:eight_d_pulse_player/domain/app_settings.dart';
import 'package:eight_d_pulse_player/domain/player_state.dart';
import 'package:eight_d_pulse_player/domain/shuffle_mode.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:eight_d_pulse_player/domain/song_spatial_preset.dart';
import 'package:eight_d_pulse_player/domain/spatial_audio.dart';
import 'package:eight_d_pulse_player/domain/tag_item.dart';
import 'package:eight_d_pulse_player/domain/user_playlist.dart';
import 'package:eight_d_pulse_player/l10n/app_localizations.dart';
import 'package:eight_d_pulse_player/presentation/demo/ocean_eye_demo_background.dart';
import 'package:eight_d_pulse_player/presentation/music_controller.dart';
import 'package:eight_d_pulse_player/presentation/nams_idea_screen.dart';
import 'package:eight_d_pulse_player/presentation/now_playing_screen.dart';
import 'package:eight_d_pulse_player/presentation/queue_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _PresetRepository extends SongRepository {
  _PresetRepository(Song song)
      : songs = [song],
        super(
          SongDatabase(factory: databaseFactoryFfi),
          MediaScanner(),
        );

  List<Song> songs;
  AppSettings settings = const AppSettings();
  PlayerState? state;

  @override
  Future<List<Song>> loadSongs() async => songs;

  @override
  Future<List<TagItem>> loadTags() async => const [];

  @override
  Future<AppSettings> loadSettings() async => settings;

  @override
  Future<PlayerState?> loadPlayerState() async => state;

  @override
  Future<List<UserPlaylist>> loadPlaylists() async => const [];

  @override
  Future<void> saveSettings(AppSettings settings) async {
    this.settings = settings;
  }

  @override
  Future<void> savePlayerState(PlayerState state) async {
    this.state = state;
  }

  @override
  Future<void> setSongSpatialPreset(
      int songId, SongSpatialPreset? preset) async {
    songs = [
      for (final song in songs)
        if (song.id == songId)
          song.copyWith(
            spatialPreset: preset,
            clearSpatialPreset: preset == null,
          )
        else
          song,
    ];
  }

  @override
  Future<void> setLeastPlayedException(Song song, bool enabled) async {
    songs = [
      for (final item in songs)
        if (item.id == song.id)
          item.copyWith(isLeastPlayedException: enabled)
        else
          item,
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'NamsIdea button opens editor, saves segment settings, and clears',
      (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    const song = Song(
      id: 1,
      title: 'Preset track',
      artist: 'Artist',
      album: 'Album',
      durationMs: 60000,
      path: '/music/preset-track.mp3',
      playCount: 0,
      moodTags: [],
      addedDate: 0,
    );
    final repository = _PresetRepository(song)
      ..state = const PlayerState(
        currentSongId: 1,
        positionMs: 0,
        queueSongIds: [1],
        shuffleMode: ShuffleMode.off,
        selectedMoods: {},
        isEightDEnabled: false,
      );
    final controller = MusicController(repository: repository);
    addTearDown(controller.dispose);
    await controller.initialize();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: controller,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NowPlayingScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    final presetButton = find.byKey(const Key('song-spatial-preset-button'));
    expect(presetButton, findsOneWidget);
    expect(find.byIcon(Icons.bookmark_add_outlined), findsOneWidget);
    expect(
      tester.getCenter(presetButton).dx,
      greaterThan(tester.getCenter(find.byIcon(Icons.skip_next_rounded)).dx),
    );
    await controller.updateSettings(controller.settings.copyWith(warmth: 1.0));
    await tester.tap(presetButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('NamsIdea'), findsOneWidget);
    await tester.tap(find.byKey(const Key('nams-idea-add-segment')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final pitchSlider = find.byKey(const Key('nams-idea-pitch-slider'));
    tester.widget<Slider>(pitchSlider).onChanged!(2.0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final modeButton = tester.widget<SegmentedButton<NamsIdeaSpatialMode>>(
      find.byKey(const Key('nams-idea-mode-selector')),
    );
    modeButton.onSelectionChanged!({NamsIdeaSpatialMode.eightD});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Save').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(controller.currentSong?.hasSpatialPreset, isTrue);
    expect(repository.songs.single.spatialPreset!.segments, hasLength(1));
    expect(
      repository.songs.single.spatialPreset!.segments.single.pitchSemitones,
      isNot(0),
    );
    expect(
      repository.songs.single.spatialPreset!.segments.single.eightDEnabled,
      isTrue,
    );
    expect(find.byIcon(Icons.bookmark_add_rounded), findsOneWidget);

    await controller.updateSettings(controller.settings.copyWith(warmth: 2.0));
    await tester.pump();
    expect(controller.settings.warmth, 2.0);
    expect(repository.settings.warmth, 1.0);
    expect(controller.currentSongSpatialPresetMatchesSettings, isFalse);
    expect(find.byIcon(Icons.bookmark_add_rounded), findsOneWidget);

    await tester.longPress(presetButton);
    await tester.pump();
    expect(find.text("Remove this song's spatial preset?"), findsOneWidget);
    await tester.tap(find.text('Remove').last);
    await tester.pump();

    expect(controller.currentSong?.hasSpatialPreset, isFalse);
    expect(controller.settings.warmth, 1.0);
    expect(repository.songs.single.spatialPreset, isNull);
    expect(find.byIcon(Icons.bookmark_add_outlined), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Now Playing shuffle, queue, and exception chip work',
      (tester) async {
    const song = Song(
      id: 1,
      title: 'Control track',
      artist: 'Artist',
      album: 'Album',
      durationMs: 60000,
      path: '/music/control-track.mp3',
      playCount: 0,
      moodTags: [],
      addedDate: 0,
    );
    final repository = _PresetRepository(song)
      ..state = const PlayerState(
        currentSongId: 1,
        positionMs: 0,
        queueSongIds: [1],
        shuffleMode: ShuffleMode.off,
        selectedMoods: {},
        isEightDEnabled: false,
      );
    final controller = MusicController(repository: repository);
    addTearDown(controller.dispose);
    await controller.initialize();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: controller,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NowPlayingScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(Image), findsNothing);
    expect(find.byType(OceanEyeDemoBackground), findsOneWidget);
    final shuffleButton = find.byKey(const Key('now-playing-shuffle-button'));
    final queueButton = find.byKey(const Key('now-playing-queue-button'));
    expect(shuffleButton, findsOneWidget);
    expect(queueButton, findsOneWidget);

    await tester.ensureVisible(shuffleButton);
    await tester.tap(shuffleButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Playback mode'), findsOneWidget);
    await tester.tap(find.text('Uniform shuffle'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(controller.shuffleMode, ShuffleMode.uniform);

    await tester.ensureVisible(queueButton);
    await tester.tap(queueButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Queue'), findsOneWidget);
    Navigator.of(tester.element(find.byType(QueueScreen))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));

    final exceptionChip = find.byType(FilterChip).first;
    await tester.ensureVisible(exceptionChip);
    await tester.tap(exceptionChip);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.currentSong?.isLeastPlayedException, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets(
      'SPACE tuning sheet auto-updates sliders for slowedReverb and liveHall',
      (tester) async {
    const song = Song(
      id: 1,
      title: 'Space track',
      artist: 'Artist',
      album: 'Album',
      durationMs: 60000,
      path: '/music/space-track.mp3',
      playCount: 0,
      moodTags: [],
      addedDate: 0,
    );
    final repository = _PresetRepository(song)
      ..settings = const AppSettings(
        liveSpaceEnabled: true,
        liveSpacePreset: LiveSpaceRoomPreset.openStage,
        liveSpaceTone: LiveSpaceTonePreset.bassBoost,
        liveSpaceWidth: 0.80,
        liveSpaceDepth: 0.75,
        liveSpaceSpeed: 1.15,
        liveSpacePreservePitch: true,
      )
      ..state = const PlayerState(
        currentSongId: 1,
        positionMs: 0,
        queueSongIds: [1],
        shuffleMode: ShuffleMode.off,
        selectedMoods: {},
        isEightDEnabled: false,
        isLiveSpaceEnabled: true,
      );
    final controller = MusicController(repository: repository);
    addTearDown(controller.dispose);
    await controller.initialize();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: controller,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NowPlayingScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    final spaceLabel = find.text('SPACE');
    expect(spaceLabel, findsOneWidget);
    expect(
      tester
          .widget<OceanEyeDemoBackground>(find.byType(OceanEyeDemoBackground))
          .framesPerSecond,
      24,
    );
    await tester.ensureVisible(spaceLabel);
    await tester.longPress(spaceLabel);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester
          .widget<OceanEyeDemoBackground>(find.byType(OceanEyeDemoBackground))
          .animate,
      isFalse,
    );

    final slowedChip = find.widgetWithText(ChoiceChip, 'Slowed + Reverb');
    expect(slowedChip, findsOneWidget);
    await tester.ensureVisible(slowedChip);
    await tester.tap(slowedChip);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Stage width · 0.00x'), findsOneWidget);
    expect(find.text('Room depth · 0.00x'), findsOneWidget);
    expect(find.text('Speed & pitch · 0.90x'), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Balanced'))
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>))
          .selected,
      {false},
    );

    final liveHallChip = find.widgetWithText(ChoiceChip, 'Live hall');
    expect(liveHallChip, findsOneWidget);
    await tester.ensureVisible(liveHallChip);
    await tester.tap(liveHallChip);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Stage width · 0.51x'), findsOneWidget);
    expect(find.text('Room depth · 0.53x'), findsOneWidget);
    expect(find.text('Speed & pitch · 1.00x'), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Balanced'))
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>))
          .selected,
      {false},
    );

    final applyButton = find.text('Apply');
    await tester.ensureVisible(applyButton);
    await tester.tap(applyButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(repository.settings.liveSpacePreset, LiveSpaceRoomPreset.liveHall);
    expect(repository.settings.liveSpaceTone, LiveSpaceTonePreset.balanced);
    expect(repository.settings.liveSpaceWidth, 0.51);
    expect(repository.settings.liveSpaceDepth, 0.53);
    expect(repository.settings.liveSpaceSpeed, 1.0);
    expect(repository.settings.liveSpacePreservePitch, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });
}
