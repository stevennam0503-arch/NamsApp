import 'dart:async';

import 'package:eight_d_pulse_player/data/media_scanner.dart';
import 'package:eight_d_pulse_player/data/song_database.dart';
import 'package:eight_d_pulse_player/data/song_repository.dart';
import 'package:eight_d_pulse_player/domain/app_settings.dart';
import 'package:eight_d_pulse_player/domain/least_played_rules.dart';
import 'package:eight_d_pulse_player/domain/player_state.dart';
import 'package:eight_d_pulse_player/domain/scan_result.dart';
import 'package:eight_d_pulse_player/domain/shuffle_mode.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:eight_d_pulse_player/domain/tag_item.dart';
import 'package:eight_d_pulse_player/l10n/app_localizations.dart';
import 'package:eight_d_pulse_player/presentation/least_played_screens.dart';
import 'package:eight_d_pulse_player/presentation/music_controller.dart';
import 'package:eight_d_pulse_player/presentation/queue_screen.dart';
import 'package:eight_d_pulse_player/presentation/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _EmptyScanner extends MediaScanner {
  @override
  Future<ScanResult> scan({
    List<String>? directories,
    List<String> excludedDirectories = const [],
    int minimumDurationMs = 30000,
    Map<String, List<int>> indexedFiles = const {},
    List<Song> cachedSongs = const [],
  }) async =>
      const ScanResult(songs: [], errors: []);
}

class _FakeUiMusicController extends MusicController {
  _FakeUiMusicController(
    SongRepository repository,
    this._songs, {
    List<TagItem> tags = const [],
    AppSettings settings = const AppSettings(),
  })  : _tags = tags,
        _currentSettings = settings,
        super(repository: repository);

  List<Song> _songs;
  final List<TagItem> _tags;
  AppSettings _currentSettings;
  Future<void> Function(AppSettings value)? onUpdateSettings;

  void setExternalSettings(AppSettings value) {
    _currentSettings = value;
    notifyListeners();
  }

  @override
  List<Song> get songs => List.unmodifiable(_songs);

  @override
  List<TagItem> get tags => List.unmodifiable(_tags);

  @override
  AppSettings get settings => _currentSettings;

  @override
  LeastPlayedRules get leastPlayedRules => LeastPlayedRules(
        _songs,
        maxGap: _currentSettings.leastPlayedMaxGap,
      );

  @override
  Future<void> updateSettings(AppSettings value) async {
    final handler = onUpdateSettings;
    if (handler != null) {
      await handler(value);
    }
    _currentSettings = value;
    notifyListeners();
  }

  @override
  Future<Map<int, int>> rescueLowestSongs(
    Set<int> songIds, {
    Set<String> moods = const {},
    Map<int, Set<String>>? moodsBySong,
  }) async {
    final previous = <int, int>{};
    final updated = <int, int>{};
    for (final id in songIds) {
      final scope = moodsBySong?[id] ?? moods;
      final rules = scope.isEmpty
          ? leastPlayedRules
          : LeastPlayedRules(
              _songs,
              moods: scope,
              maxGap: _currentSettings.leastPlayedMaxGap,
            );
      updated.addAll(rules.rescuePlayCounts({id}));
    }
    _songs = [
      for (final song in _songs)
        if (updated[song.id] case final nextCount?) ...[
          () {
            previous[song.id] = song.playCount;
            return song.copyWith(playCount: nextCount);
          }(),
        ] else
          song,
    ];
    notifyListeners();
    return previous;
  }

  @override
  Future<Map<int, int>> rescueImbalanceAndContinue(
    LeastPlayedImbalanceEvent event,
  ) =>
      rescueLowestSongs({event.song.id}, moods: event.moods);
}

Song _song(
  int id, {
  String title = '',
  int playCount = 0,
  List<String> moods = const [],
  Map<String, int> tagOffsets = const {},
}) =>
    Song(
      id: id,
      title: title.isEmpty ? 'Song $id' : title,
      artist: 'Artist $id',
      album: 'Album',
      durationMs: 60000,
      path: '/music/$id.mp3',
      playCount: playCount,
      moodTags: moods,
      tagOffsets: tagOffsets,
      addedDate: 0,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('scanAndSynchronize guards against empty scan wiping existing library',
      () async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await database.synchronize([_song(1, title: 'Keep Me')]);
    final original = (await database.getSongs()).single;
    await database.setPlayCounts({original.id: 19});

    final repository = SongRepository(database, _EmptyScanner());
    final result = await repository.scanAndSynchronize();

    expect(result.songs, hasLength(1));
    expect(result.songs.single.playCount, 19);
    expect(result.errors, isNotEmpty);
    expect((await database.getSongs()).single.playCount, 19);

    await database.close();
  });

  testWidgets('SettingsScreen exposes and updates leastPlayedMaxGap slider',
      (tester) async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final controller = _FakeUiMusicController(
      SongRepository(database, MediaScanner()),
      const [],
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<MusicController>.value(
        value: controller,
        child: const MaterialApp(
          locale: Locale('vi'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final sliderFinder =
        find.byKey(const ValueKey('least_played_max_gap_slider'));
    await tester.scrollUntilVisible(
      sliderFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(sliderFinder, findsOneWidget);
    expect(find.textContaining('min + 4'), findsOneWidget);

    final slider = tester.widget<Slider>(sliderFinder);
    expect(slider.value, 4.0);
    slider.onChanged?.call(9.0);
    slider.onChangeEnd?.call(9.0);
    await tester.pumpAndSettle();

    expect(controller.settings.leastPlayedMaxGap, 9);
    expect(find.textContaining('min + 9'), findsOneWidget);
  });

  testWidgets(
      'LowestLeastPlayedSongsScreen displays tag effective views and isolates section selection',
      (tester) async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final low = _song(1, title: 'Global Low', playCount: 1, moods: ['Chill']);
    final tagLow = _song(
      2,
      title: 'Tag Effective Low',
      playCount: 12,
      moods: ['Chill'],
      tagOffsets: const {'Chill': -11},
    );
    final controller = _FakeUiMusicController(
      SongRepository(database, MediaScanner()),
      [low, tagLow],
      tags: const [TagItem(id: 1, name: 'Chill', songCount: 2)],
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<MusicController>.value(
        value: controller,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: LowestLeastPlayedSongsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tag section must display tag-effective count (1 in tag (12 total)), not raw 12!
    expect(find.textContaining('1 in tag (12 total)'), findsOneWidget);

    // Enter selection mode by long-pressing Global Low in the "All songs" section
    final globalTile = find.byKey(ValueKey(':${low.id}'));
    final tagTile = find.byKey(ValueKey('chill:${low.id}'));
    expect(globalTile, findsOneWidget);
    expect(tagTile, findsOneWidget);

    await tester.longPress(globalTile);
    await tester.pumpAndSettle();

    final globalCheckbox = tester.widget<Checkbox>(
      find.descendant(of: globalTile, matching: find.byType(Checkbox)),
    );
    final tagCheckbox = tester.widget<Checkbox>(
      find.descendant(of: tagTile, matching: find.byType(Checkbox)),
    );
    expect(globalCheckbox.value, isTrue);
    expect(tagCheckbox.value, isFalse);
  });

  testWidgets(
      'showLeastPlayedImbalanceDialog rescues sole eligible song on confirm',
      (tester) async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final sole = _song(1, title: 'Sole Song', playCount: 0);
    final highA = _song(2, title: 'High Song A', playCount: 10);
    final highB = _song(3, title: 'High Song B', playCount: 11);
    final controller = _FakeUiMusicController(
      SongRepository(database, MediaScanner()),
      [sole, highA, highB],
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<MusicController>.value(
        value: controller,
        child: MaterialApp(
          locale: const Locale('vi'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showLeastPlayedImbalanceDialog(
                  context,
                  controller,
                  LeastPlayedImbalanceEvent(
                    song: sole,
                    moods: const {},
                    blockedCount: 2,
                    threshold: 4,
                  ),
                ),
                child: const Text('Trigger'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Trigger'));
    await tester.pumpAndSettle();

    expect(find.text('Mất cân bằng lượt nghe'), findsOneWidget);
    expect(find.textContaining('Sole Song'), findsOneWidget);
    expect(find.text('Cứu bài này'), findsOneWidget);

    await tester.tap(find.text('Cứu bài này'));
    await tester.pumpAndSettle();

    final rescued = controller.songs.singleWhere((s) => s.id == sole.id);
    expect(rescued.playCount, 7);
    expect(controller.leastPlayedRules.blockedSongs, isEmpty);
  });

  testWidgets(
      'QueueScreen shows only the single preloaded next song on the Dolphin and hides past history',
      (tester) async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final songA = _song(1, title: 'Track A');
    final songB = _song(2, title: 'Track B');
    final songC = _song(3, title: 'Track C');
    final controller = _FakeUiMusicController(
      SongRepository(database, MediaScanner()),
      [songA, songB, songC],
    );
    controller.player.onStateChanged = null;
    await controller.player.setCatalog([songA, songB, songC]);
    controller.player.restorePlayerState(
      const PlayerState(
        currentSongId: 2,
        positionMs: 0,
        queueSongIds: [1, 2, 3],
        queueIndex: 1,
        shuffleMode: ShuffleMode.leastPlayed,
        selectedMoods: {},
        isEightDEnabled: false,
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<MusicController>.value(
        value: controller,
        child: const MaterialApp(
          locale: Locale('vi'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: QueueScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Only the 1 preloaded upcoming track (Track C) is rendered on the Dolphin;
    // past history (Track A) is cleaned out of the queue UI.
    expect(find.byKey(const Key('dolphin-song-crest')), findsOneWidget);
    expect(find.text('Track C'), findsOneWidget);
    expect(find.text('Track A'), findsNothing);
    expect(find.textContaining('Track B'), findsOneWidget);
  });

  testWidgets(
      'SettingsScreen applies leastPlayedMaxGap as live delta, serializes rapid drags, and reverts slider on error',
      (tester) async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final controller = _FakeUiMusicController(
      SongRepository(database, MediaScanner()),
      const [],
      settings: const AppSettings(
        leastPlayedMaxGap: 4,
        liveSpaceEnabled: true,
        liveSpaceSpeed: 0.90,
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<MusicController>.value(
        value: controller,
        child: const MaterialApp(
          locale: Locale('vi'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Simulate track changing while SettingsScreen is open (e.g. leaving a NamsIdea track).
    controller.setExternalSettings(
      const AppSettings(
        leastPlayedMaxGap: 4,
        liveSpaceEnabled: false,
        liveSpaceSpeed: 1.00,
      ),
    );
    await tester.pumpAndSettle();

    final sliderFinder =
        find.byKey(const ValueKey('least_played_max_gap_slider'));
    await tester.scrollUntilVisible(
      sliderFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );

    // Rapid consecutive slider releases must serialize cleanly without snapping back.
    final firstWriteStarted = Completer<void>();
    final releaseFirstWrite = Completer<void>();
    final savedGaps = <int>[];
    controller.onUpdateSettings = (value) async {
      savedGaps.add(value.leastPlayedMaxGap);
      if (value.leastPlayedMaxGap == 9 && !firstWriteStarted.isCompleted) {
        firstWriteStarted.complete();
        await releaseFirstWrite.future;
      }
    };

    var slider = tester.widget<Slider>(sliderFinder);
    slider.onChanged?.call(9.0);
    slider.onChangeEnd?.call(9.0);
    await tester.pump();
    await firstWriteStarted.future;

    // User immediately drags to 15 while 9 is still saving.
    slider = tester.widget<Slider>(sliderFinder);
    slider.onChanged?.call(15.0);
    slider.onChangeEnd?.call(15.0);
    await tester.pump();
    expect(tester.widget<Slider>(sliderFinder).value, 15.0);

    releaseFirstWrite.complete();
    await tester.pumpAndSettle();

    expect(savedGaps, [9, 15]);
    expect(controller.settings.leastPlayedMaxGap, 15);
    // Must NOT have reverted liveSpace settings back to initState's stale 0.90x!
    expect(controller.settings.liveSpaceEnabled, isFalse);
    expect(controller.settings.liveSpaceSpeed, 1.00);
    expect(tester.widget<Slider>(sliderFinder).value, 15.0);

    // If saving throws, slider must revert visually back to 15 and show SnackBar.
    controller.onUpdateSettings = (_) async {
      throw StateError('write failed');
    };
    slider = tester.widget<Slider>(sliderFinder);
    slider.onChanged?.call(2.0);
    slider.onChangeEnd?.call(2.0);
    await tester.pumpAndSettle();

    expect(controller.settings.leastPlayedMaxGap, 15);
    expect(tester.widget<Slider>(sliderFinder).value, 15.0);
    expect(find.byType(SnackBar), findsOneWidget);
  });
}
