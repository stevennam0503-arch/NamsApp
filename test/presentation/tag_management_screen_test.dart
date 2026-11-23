import 'package:eight_d_pulse_player/data/media_scanner.dart';
import 'package:eight_d_pulse_player/data/song_database.dart';
import 'package:eight_d_pulse_player/data/song_repository.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:eight_d_pulse_player/domain/tag_item.dart';
import 'package:eight_d_pulse_player/l10n/app_localizations.dart';
import 'package:eight_d_pulse_player/presentation/music_controller.dart';
import 'package:eight_d_pulse_player/presentation/tag_management_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _SearchTestController extends MusicController {
  _SearchTestController(SongRepository repository, this._songs)
      : super(repository: repository);

  final List<Song> _songs;

  @override
  List<Song> get songs => _songs;

  @override
  List<TagItem> get tags => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  testWidgets('bulk tag song picker matches Vietnamese without diacritics',
      (tester) async {
    final database = SongDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final repository = SongRepository(database, MediaScanner());
    final controller = _SearchTestController(repository, const [
      Song(
        id: 1,
        title: 'Buồn',
        artist: 'Sơn Tùng',
        album: 'Đường về nhà',
        durationMs: 60000,
        path: '/music/buon.mp3',
        playCount: 0,
        moodTags: [],
        addedDate: 0,
      ),
    ]);

    await tester.pumpWidget(
      ChangeNotifierProvider<MusicController>.value(
        value: controller,
        child: const MaterialApp(
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: TagManagementScreen(),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Add tags'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byType(TextField), 'buon');
    await tester.pump();

    expect(find.text('Buồn'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await database.close();
  });
}
