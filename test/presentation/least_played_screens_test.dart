import 'package:eight_d_pulse_player/data/media_scanner.dart';
import 'package:eight_d_pulse_player/data/song_database.dart';
import 'package:eight_d_pulse_player/data/song_repository.dart';
import 'package:eight_d_pulse_player/domain/least_played_rules.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:eight_d_pulse_player/domain/tag_item.dart';
import 'package:eight_d_pulse_player/l10n/app_localizations.dart';
import 'package:eight_d_pulse_player/presentation/least_played_screens.dart';
import 'package:eight_d_pulse_player/presentation/music_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Song _song(int id, int playCount, {List<String> moods = const []}) => Song(
      id: id,
      title: id == 1 ? 'Other' : 'Tag song $id',
      artist: 'Artist',
      album: 'Album',
      durationMs: 60000,
      path: '/music/$id.mp3',
      playCount: playCount,
      moodTags: moods,
      addedDate: 0,
    );

class _TestMusicController extends MusicController {
  _TestMusicController(SongRepository repository, this._songs)
      : super(repository: repository);

  List<Song> _songs;
  Map<int, Set<String>>? lastRescueScopes;

  @override
  List<Song> get songs => List.unmodifiable(_songs);

  @override
  List<TagItem> get tags => const [
        TagItem(id: 1, name: 'Chill', songCount: 2),
        TagItem(id: 2, name: 'Workout', songCount: 2),
      ];

  @override
  LeastPlayedRules get leastPlayedRules => LeastPlayedRules(_songs);

  int playCountFor(int id) =>
      _songs.singleWhere((song) => song.id == id).playCount;

  @override
  Future<Map<int, int>> rescueLowestSongs(
    Set<int> songIds, {
    Set<String> moods = const {},
    Map<int, Set<String>>? moodsBySong,
  }) async {
    lastRescueScopes = moodsBySong;
    final nextCounts = <int, int>{};
    for (final id in songIds) {
      final scope = moodsBySong?[id] ?? moods;
      final rules = scope.isEmpty
          ? leastPlayedRules
          : LeastPlayedRules(_songs, moods: scope);
      nextCounts.addAll(rules.rescuePlayCounts({id}));
    }
    final previousCounts = <int, int>{};
    for (final entry in nextCounts.entries) {
      final song = _songs.singleWhere((candidate) => candidate.id == entry.key);
      previousCounts[entry.key] = song.playCount;
    }
    _songs = [
      for (final song in _songs)
        if (nextCounts[song.id] case final count?)
          song.copyWith(playCount: count)
        else
          song,
    ];
    notifyListeners();
    return previousCounts;
  }

  @override
  Future<void> restorePlayCounts(Map<int, int> playCounts) async {
    _songs = [
      for (final song in _songs)
        if (playCounts[song.id] case final count?)
          song.copyWith(playCount: count)
        else
          song,
    ];
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('shows global and tag groups and supports scoped rescue undo',
      (tester) async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = SongRepository(database, MediaScanner());
    final controller = _TestMusicController(
      repository,
      [
        _song(1, 0),
        _song(2, 20, moods: ['Chill']),
        _song(3, 30, moods: ['Chill']),
      ],
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<MusicController>.value(
        value: controller,
        child: const MaterialApp(
          locale: Locale('vi'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: LowestLeastPlayedSongsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bài ít nghe nhất'), findsOneWidget);
    expect(find.text('2 bài hát'), findsOneWidget);
    expect(find.text('Tất cả (1)'), findsOneWidget);
    expect(find.text('Chill (1)'), findsOneWidget);
    expect(find.text('Other'), findsOneWidget);
    expect(find.text('Tag song 2'), findsOneWidget);

    final tagRow = find.ancestor(
      of: find.text('Tag song 2'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(of: tagRow, matching: find.byType(TextButton)),
    );
    await tester.pumpAndSettle();

    expect(controller.playCountFor(2), 26);
    expect(controller.lastRescueScopes, {
      2: {'Chill'}
    });
    expect(find.text('Hoàn tác'), findsOneWidget);

    await tester.tap(find.text('Hoàn tác'));
    await tester.pumpAndSettle();

    expect(controller.playCountFor(2), 20);
  });

  testWidgets('select all merges tag scopes for songs in multiple sections',
      (tester) async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = SongRepository(database, MediaScanner());
    final controller = _TestMusicController(
      repository,
      [
        _song(1, 0),
        _song(2, 20, moods: ['Chill', 'Workout']),
        _song(3, 30, moods: ['Chill', 'Workout']),
      ],
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<MusicController>.value(
        value: controller,
        child: const MaterialApp(
          locale: Locale('vi'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: LowestLeastPlayedSongsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.checklist));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.select_all));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.volunteer_activism));
    await tester.pumpAndSettle();

    expect(controller.lastRescueScopes?[2], {'Chill', 'Workout'});
  });

  testWidgets(
      'BlockedLeastPlayedSongsScreen displays unique screen count and section counts',
      (tester) async {
    sqfliteFfiInit();
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = SongRepository(database, MediaScanner());
    final controller = _TestMusicController(
      repository,
      [
        _song(1, 0),
        _song(2, 10, moods: ['Chill']),
        _song(3, 20, moods: ['Chill']),
      ],
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<MusicController>.value(
        value: controller,
        child: const MaterialApp(
          locale: Locale('vi'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BlockedLeastPlayedSongsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Songs 2 and 3 are blocked globally (threshold = 4), and song 3 is also blocked in Chill (threshold = 14).
    // Unique songs displayed across the screen = 2 (songs 2 and 3).
    expect(find.text('Bài vượt ngưỡng lượt nghe'), findsOneWidget);
    expect(find.text('2 bài hát'), findsOneWidget);
    expect(find.text('Tất cả (2)'), findsOneWidget);
    expect(find.text('Chill (1)'), findsOneWidget);
  });
}
