import 'dart:async';
import 'dart:math';

import 'package:eight_d_pulse_player/data/media3_audio_engine_adapter.dart';
import 'package:eight_d_pulse_player/data/media_scanner.dart';
import 'package:eight_d_pulse_player/data/player_manager.dart';
import 'package:eight_d_pulse_player/data/song_database.dart';
import 'package:eight_d_pulse_player/data/song_repository.dart';
import 'package:eight_d_pulse_player/domain/least_played_rules.dart';
import 'package:eight_d_pulse_player/domain/player_state.dart';
import 'package:eight_d_pulse_player/domain/scan_result.dart';
import 'package:eight_d_pulse_player/domain/shuffle_mode.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:eight_d_pulse_player/presentation/music_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _RecordedChannelCmd {
  const _RecordedChannelCmd({
    required this.method,
    required this.songId,
    required this.path,
  });

  final String method;
  final int? songId;
  final String? path;

  @override
  String toString() => '$method(songId=$songId, path=$path)';
}

/// Fake Android Media3 MethodChannel + EventChannel recording every
/// `playTrack`, `setNextTrack`, `startCrossfade`, and `cancelCrossfade` call.
class _FakeMedia3Channel {
  final List<_RecordedChannelCmd> commands = [];
  final Set<String> missingPaths = {};
  int? activeSongId;
  int? preloadedNextSongId;
  int? crossfadeIncomingSongId;
  bool isPlaying = false;
  int positionMs = 0;
  int durationMs = 120000;
  double playbackSpeed = 1.0;
  int _stateVersion = 0;
  MockStreamHandlerEventSink? _eventSink;

  List<_RecordedChannelCmd> get playTrackCalls =>
      commands.where((c) => c.method == 'playTrack').toList(growable: false);

  List<_RecordedChannelCmd> get setNextTrackCalls =>
      commands.where((c) => c.method == 'setNextTrack').toList(growable: false);

  List<_RecordedChannelCmd> get startCrossfadeCalls => commands
      .where((c) => c.method == 'startCrossfade')
      .toList(growable: false);

  List<_RecordedChannelCmd> get cancelCrossfadeCalls => commands
      .where((c) => c.method == 'cancelCrossfade')
      .toList(growable: false);

  void attach() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel(media3MethodChannelName),
      _handleMethodCall,
    );
    messenger.setMockStreamHandler(
      const EventChannel(media3EventChannelName),
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          _eventSink = events;
        },
        onCancel: (arguments) {
          _eventSink = null;
        },
      ),
    );
  }

  void detach() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel(media3MethodChannelName),
      null,
    );
    messenger.setMockStreamHandler(
      const EventChannel(media3EventChannelName),
      null,
    );
    _eventSink = null;
  }

  void emitGaplessTransition(int songId, {int durationMs = 120000}) {
    activeSongId = songId;
    preloadedNextSongId = null;
    positionMs = 0;
    this.durationMs = durationMs;
    isPlaying = true;
    _eventSink?.success({
      'type': 'gaplessTransition',
      'stateVersion': ++_stateVersion,
      'songId': songId,
      'positionMs': 0,
      'durationMs': durationMs,
      'isPlaying': true,
      'playWhenReady': true,
      'playbackState': 3,
      'hasMediaItem': true,
      'playbackSpeed': playbackSpeed,
    });
  }

  void emitCrossfadeCompleted(int songId, {int durationMs = 120000}) {
    activeSongId = songId;
    crossfadeIncomingSongId = null;
    preloadedNextSongId = null;
    positionMs = 0;
    this.durationMs = durationMs;
    isPlaying = true;
    _eventSink?.success({
      'type': 'crossfadeCompleted',
      'stateVersion': ++_stateVersion,
      'songId': songId,
      'positionMs': 0,
      'durationMs': durationMs,
      'isPlaying': true,
      'playWhenReady': true,
      'playbackState': 3,
      'hasMediaItem': true,
      'playbackSpeed': playbackSpeed,
    });
  }

  void emitTrackEnded(int songId) {
    isPlaying = false;
    _eventSink?.success({
      'type': 'trackEnded',
      'songId': songId,
    });
  }

  void emitPlaybackError(
    int songId, {
    String code = 'ERROR_CODE_IO_FILE_NOT_FOUND',
    bool fileMissing = true,
  }) {
    if (crossfadeIncomingSongId == songId) {
      crossfadeIncomingSongId = null;
    } else {
      isPlaying = false;
    }
    _eventSink?.success({
      'type': 'playbackError',
      'songId': songId,
      'code': code,
      'message': 'Simulated error for song $songId',
      'fileMissing': fileMissing,
    });
  }

  void emitPositionSync(int positionMs) {
    this.positionMs = positionMs;
    _eventSink?.success({
      'type': 'positionSync',
      'stateVersion': ++_stateVersion,
      'songId': activeSongId,
      'positionMs': positionMs,
      'durationMs': durationMs,
      'isPlaying': isPlaying,
      'playWhenReady': isPlaying,
      'playbackState': 3,
      'hasMediaItem': activeSongId != null,
      'playbackSpeed': playbackSpeed,
    });
  }

  Future<Object?> _handleMethodCall(MethodCall call) async {
    final args = (call.arguments as Map?)?.cast<Object?, Object?>();
    switch (call.method) {
      case 'initialize':
      case 'setVolume':
      case 'setLooping':
      case 'setUiActive':
      case 'setOffloadPolicy':
      case 'releaseResources':
      case 'dispose':
        return null;
      case 'cancelCrossfade':
        crossfadeIncomingSongId = null;
        commands.add(
          const _RecordedChannelCmd(
            method: 'cancelCrossfade',
            songId: null,
            path: null,
          ),
        );
        return null;
      case 'setNextTrack':
        final track = (args?['track'] as Map?)?.cast<Object?, Object?>();
        final id = (track?['songId'] as num?)?.toInt();
        final path = track?['path'] as String?;
        // Mirror NativeAudioEngine.kt:967 (missing files clear next slot).
        if (path != null && missingPaths.contains(path)) {
          preloadedNextSongId = null;
        } else {
          preloadedNextSongId = id;
        }
        commands.add(
          _RecordedChannelCmd(method: 'setNextTrack', songId: id, path: path),
        );
        return null;
      case 'startCrossfade':
        final track = (args?['track'] as Map).cast<Object?, Object?>();
        final id = (track['songId'] as num).toInt();
        final path = track['path'] as String;
        commands.add(
          _RecordedChannelCmd(
            method: 'startCrossfade',
            songId: id,
            path: path,
          ),
        );
        if (missingPaths.contains(path)) {
          throw PlatformException(
            code: 'file_not_found',
            message: 'Missing $path',
          );
        }
        preloadedNextSongId = null;
        crossfadeIncomingSongId = id;
        return null;
      case 'playTrack':
        final track = (args?['track'] as Map).cast<Object?, Object?>();
        final id = (track['songId'] as num).toInt();
        final path = track['path'] as String;
        commands.add(
          _RecordedChannelCmd(method: 'playTrack', songId: id, path: path),
        );
        if (missingPaths.contains(path)) {
          throw PlatformException(
            code: 'file_not_found',
            message: 'Missing $path',
          );
        }
        activeSongId = id;
        preloadedNextSongId = null;
        crossfadeIncomingSongId = null;
        positionMs = (args?['initialPositionMs'] as num?)?.toInt() ?? 0;
        durationMs = (track['durationMs'] as num?)?.toInt() ?? 120000;
        isPlaying = !(args?['paused'] as bool? ?? false);
        return {
          'stateVersion': ++_stateVersion,
          'positionMs': positionMs,
          'durationMs': durationMs,
          'isPlaying': isPlaying,
          'playWhenReady': isPlaying,
          'playbackState': 3,
          'hasMediaItem': true,
          'playbackSpeed': playbackSpeed,
        };
      case 'pause':
        isPlaying = false;
        return {
          'stateVersion': ++_stateVersion,
          'positionMs': positionMs,
          'durationMs': durationMs,
          'isPlaying': false,
          'playWhenReady': false,
          'playbackState': 3,
          'hasMediaItem': activeSongId != null,
          'playbackSpeed': playbackSpeed,
        };
      case 'resume':
        isPlaying = activeSongId != null;
        return {
          'stateVersion': ++_stateVersion,
          'positionMs': positionMs,
          'durationMs': durationMs,
          'isPlaying': isPlaying,
          'playWhenReady': isPlaying,
          'playbackState': activeSongId != null ? 3 : 1,
          'hasMediaItem': activeSongId != null,
          'playbackSpeed': playbackSpeed,
        };
      case 'stop':
        isPlaying = false;
        activeSongId = null;
        preloadedNextSongId = null;
        crossfadeIncomingSongId = null;
        positionMs = 0;
        return null;
      case 'seek':
        positionMs = (args?['positionMs'] as num?)?.toInt() ?? 0;
        return {
          'stateVersion': ++_stateVersion,
          'positionMs': positionMs,
          'durationMs': durationMs,
          'isPlaying': isPlaying,
          'playWhenReady': isPlaying,
          'playbackState': 3,
          'hasMediaItem': activeSongId != null,
          'playbackSpeed': playbackSpeed,
        };
      case 'getPosition':
        return {
          'stateVersion': ++_stateVersion,
          'positionMs': positionMs,
          'durationMs': durationMs,
          'isPlaying': isPlaying,
          'playWhenReady': isPlaying,
          'playbackState': 3,
          'hasMediaItem': activeSongId != null,
          'playbackSpeed': playbackSpeed,
        };
      case 'applySpatialConfig':
        final config = (args?['config'] as Map).cast<Object?, Object?>();
        playbackSpeed = (config['playbackSpeed'] as num?)?.toDouble() ?? 1.0;
        return {
          'stateVersion': ++_stateVersion,
          'positionMs': positionMs,
          'durationMs': durationMs,
          'isPlaying': isPlaying,
          'playWhenReady': isPlaying,
          'playbackState': 3,
          'hasMediaItem': activeSongId != null,
          'playbackSpeed': playbackSpeed,
        };
      default:
        throw MissingPluginException(call.method);
    }
  }
}

class _StubScanner extends MediaScanner {
  _StubScanner(this.scannedSongs);
  List<Song> scannedSongs;

  @override
  Future<ScanResult> scan({
    List<String>? directories,
    List<String> excludedDirectories = const [],
    int minimumDurationMs = 30000,
    Map<String, List<int>> indexedFiles = const {},
    List<Song> cachedSongs = const [],
  }) async =>
      ScanResult(songs: List.of(scannedSongs), errors: const []);
}

class _TestRepository extends SongRepository {
  _TestRepository(super.database, super.scanner);

  @override
  Future<bool> hasAudioPermission() async => true;
}

Song _mkSong(
  int id, {
  int playCount = 0,
  List<String> moods = const [],
  bool exception = false,
  Map<String, int> tagOffsets = const {},
}) =>
    Song(
      id: id,
      title: 'Track $id',
      artist: 'Artist',
      album: '',
      durationMs: 120000,
      path: '/fake/shuffle_audit/$id.mp3',
      playCount: playCount,
      moodTags: moods,
      addedDate: id,
      isLeastPlayedException: exception,
      tagOffsets: tagOffsets,
    );

Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

/// Triggers `PlayerManager._updatePosition()` deterministically after emitting
/// a native `positionSync` near track end (mirrors live UI position tick).
Future<void> _triggerCrossfadeCheck(
  _FakeMedia3Channel channel,
  PlayerManager manager,
  int positionMs,
) async {
  channel.emitPositionSync(positionMs);
  await _flush();
  manager.addLivePositionObserver();
  manager.removeLivePositionObserver();
  await _flush();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('Media3 (nam_lab) Shuffle Enforcement — Core Mixed Operations (>= 220 ops)',
      () {
    test(
      '220+ mixed operations (mode/mood/tag/exception/maxGap toggles, playSong, next, gapless, trackEnded, restart+sync) enforce Least-Played Shuffle 100%',
      () async {
        final channel = _FakeMedia3Channel()..attach();
        addTearDown(channel.detach);

        final db = SongDatabase(
          factory: databaseFactoryFfi,
          databasePath: inMemoryDatabasePath,
        );
        PlayerManager? activeManager;
        addTearDown(() async {
          await activeManager?.dispose();
          await db.close();
        });

        final initialTemplates = [for (var i = 1; i <= 54; i++) _mkSong(i)];
        final scanner = _StubScanner(initialTemplates);
        final repo = _TestRepository(db, scanner);
        await db.synchronize(initialTemplates);

        // Assign fresh unique SQLite tags and skewed playCounts (songs 0..17 low=0,
        // 18..35 mid=2, 36..53 high=12 -> strictly BLOCKED at default maxGap=4).
        var catalog = await db.getSongs();
        final chillId = await db.createTag('AuditChill');
        final hypeId = await db.createTag('AuditHype');
        final counts = <int, int>{};
        for (var idx = 0; idx < catalog.length; idx++) {
          counts[catalog[idx].id] = idx < 18
              ? 0
              : idx < 36
                  ? 2
                  : 12;
        }
        await db.setPlayCounts(counts);
        await db.addTagsToSongs(
          {for (var i = 0; i < 24; i++) catalog[i].id},
          {chillId},
        );
        await db.addTagsToSongs(
          {for (var i = 18; i < 54; i++) catalog[i].id},
          {hypeId},
        );
        // Seed explicit offsets so each individual tag also has clear blocked high-tier tracks.
        await db.setSongTagOffsets({
          for (var i = 0; i < 18; i++) catalog[i].id: {'AuditChill': 0},
          for (var i = 18; i < 24; i++)
            catalog[i].id: {'AuditChill': 10, 'AuditHype': 0},
          for (var i = 24; i < 36; i++) catalog[i].id: {'AuditHype': 0},
          for (var i = 36; i < 54; i++) catalog[i].id: {'AuditHype': 0},
        });
        catalog = await db.getSongs();

        var adapter = Media3AudioEngineAdapter();
        var manager = PlayerManager(
          repo,
          audioEngine: adapter,
          random: Random(20261128),
        );
        activeManager = manager;
        await manager.setCatalog(catalog);

        void assertPreloadObeysLeastPlayed(String context) {
          final mode = manager.shuffleMode;
          if (mode != ShuffleMode.leastPlayed &&
              mode != ShuffleMode.leastPlayedMood) {
            return;
          }
          final moods = mode == ShuffleMode.leastPlayedMood
              ? manager.selectedMoods
              : const <String>{};
          final rules = LeastPlayedRules(
            catalog,
            moods: moods,
            maxGap: manager.leastPlayedMaxGapValue,
          );
          final preloadedId = channel.preloadedNextSongId;
          if (preloadedId == null) return;
          final preloadedSong =
              catalog.singleWhere((s) => s.id == preloadedId);
          expect(
            rules.songs.any((s) => s.id == preloadedId),
            isTrue,
            reason:
                '[$context] setNextTrack($preloadedId) is outside mood scope $moods!',
          );
          expect(
            rules.isEligible(preloadedSong),
            isTrue,
            reason:
                '[$context] setNextTrack($preloadedId) is BLOCKED in $mode/$moods!',
          );
        }

        // Start in ShuffleMode.off, then switch MID-SONG to LeastPlayed!
        await manager.playSong(catalog.first);
        await _flush();
        expect(channel.preloadedNextSongId, equals(catalog[1].id));

        final nextCountBeforeToggle = channel.setNextTrackCalls.length;
        await manager.setShuffleMode(ShuffleMode.leastPlayed);
        await _flush();
        expect(
          channel.setNextTrackCalls.length,
          greaterThan(nextCountBeforeToggle),
        );
        assertPreloadObeysLeastPlayed('mid-song toggle off->leastPlayed');

        final opRng = Random(991122);
        var opCount = 0;
        var gaplessCount = 0;
        var trackEndedCount = 0;
        var nextBtnCount = 0;
        var manualPlayCount = 0;
        var moodSwitchCount = 0;
        var exceptionToggleCount = 0;
        var restartSyncCount = 0;
        final autoPlayedIds = <int>[];

        // Fire 220 mixed operations!
        for (var step = 0; step < 220; step++) {
          opCount++;
          final roll = opRng.nextInt(100);

          if (roll < 30) {
            nextBtnCount++;
            final mode = manager.shuffleMode;
            final moods = mode == ShuffleMode.leastPlayedMood
                ? manager.selectedMoods
                : const <String>{};
            final preRules = LeastPlayedRules(
              catalog,
              moods: moods,
              maxGap: manager.leastPlayedMaxGapValue,
            );
            final prevId = manager.currentSong?.id;
            await manager.next();
            await _flush();
            final nowSong = manager.currentSong!;
            autoPlayedIds.add(nowSong.id);
            expect(preRules.songs.any((s) => s.id == nowSong.id), isTrue);
            expect(preRules.isEligible(nowSong), isTrue);
            if (prevId != null &&
                preRules.songs.where(preRules.isEligible).length > 1) {
              expect(nowSong.id, isNot(equals(prevId)));
            }
            assertPreloadObeysLeastPlayed('step=$step after next()');
          } else if (roll < 55 && channel.preloadedNextSongId != null) {
            gaplessCount++;
            final mode = manager.shuffleMode;
            final moods = mode == ShuffleMode.leastPlayedMood
                ? manager.selectedMoods
                : const <String>{};
            final preRules = LeastPlayedRules(
              catalog,
              moods: moods,
              maxGap: manager.leastPlayedMaxGapValue,
            );
            final targetId = channel.preloadedNextSongId!;
            final prevSetNextLen = channel.setNextTrackCalls.length;
            channel.emitGaplessTransition(targetId);
            await _flush();
            expect(manager.currentSong?.id, equals(targetId));
            autoPlayedIds.add(targetId);
            final targetSong = catalog.singleWhere((s) => s.id == targetId);
            expect(preRules.isEligible(targetSong), isTrue);
            expect(
              channel.setNextTrackCalls.length,
              greaterThan(prevSetNextLen),
            );
            assertPreloadObeysLeastPlayed('step=$step after gaplessTransition');
          } else if (roll < 70) {
            trackEndedCount++;
            final curId = manager.currentSong!.id;
            final mode = manager.shuffleMode;
            final moods = mode == ShuffleMode.leastPlayedMood
                ? manager.selectedMoods
                : const <String>{};
            final preRules = LeastPlayedRules(
              catalog,
              moods: moods,
              maxGap: manager.leastPlayedMaxGapValue,
            );
            channel.emitTrackEnded(curId);
            await _flush();
            final nowSong = manager.currentSong!;
            autoPlayedIds.add(nowSong.id);
            expect(preRules.isEligible(nowSong), isTrue);
            assertPreloadObeysLeastPlayed('step=$step after trackEnded');
          } else if (roll < 80) {
            moodSwitchCount++;
            final nextCallsBefore = channel.setNextTrackCalls.length;
            final pick = step % 3;
            if (pick == 0) {
              await manager.setShuffleMode(ShuffleMode.leastPlayed);
            } else if (pick == 1) {
              await manager.setShuffleMode(
                ShuffleMode.leastPlayedMood,
                selectedMoods: const {'AuditChill'},
              );
            } else {
              await manager.setShuffleMode(
                ShuffleMode.leastPlayedMood,
                selectedMoods: const {'AuditHype'},
              );
            }
            await _flush();
            expect(
              channel.setNextTrackCalls.length,
              greaterThan(nextCallsBefore),
            );
            assertPreloadObeysLeastPlayed('step=$step after mood switch');
          } else if (roll < 88) {
            manualPlayCount++;
            final chosen = catalog[opRng.nextInt(catalog.length)];
            await manager.playSong(chosen, playlist: catalog);
            await _flush();
            expect(manager.currentSong?.id, equals(chosen.id));
            assertPreloadObeysLeastPlayed('step=$step after manual playSong');
          } else if (roll < 94) {
            exceptionToggleCount++;
            final preId = channel.preloadedNextSongId;
            if (preId != null) {
              final target = catalog.singleWhere((s) => s.id == preId);
              final bumped = target.copyWith(
                playCount: target.playCount + 25,
                isLeastPlayedException: false,
              );
              catalog = [
                for (final s in catalog) s.id == bumped.id ? bumped : s,
              ];
              final callsBefore = channel.setNextTrackCalls.length;
              manager.updateSong(bumped);
              await _flush();
              final mode = manager.shuffleMode;
              final moods = mode == ShuffleMode.leastPlayedMood
                  ? manager.selectedMoods
                  : const <String>{};
              final postRules = LeastPlayedRules(
                catalog,
                moods: moods,
                maxGap: manager.leastPlayedMaxGapValue,
              );
              if (postRules.isBlocked(bumped)) {
                expect(
                  channel.setNextTrackCalls.length,
                  greaterThan(callsBefore),
                );
                expect(channel.preloadedNextSongId, isNot(equals(bumped.id)));
              }
              assertPreloadObeysLeastPlayed('step=$step after song update');
            }
          } else {
            restartSyncCount++;
            final savedState = manager.playerState;
            final savedMode = savedState.shuffleMode;
            final savedMoods = Set<String>.of(savedState.selectedMoods);
            await db.savePlayerState(savedState);
            await manager.dispose();

            adapter = Media3AudioEngineAdapter();
            manager = PlayerManager(
              repo,
              audioEngine: adapter,
              random: Random(20261128 + step),
            );
            activeManager = manager;
            await db.synchronize(initialTemplates);
            catalog = await db.getSongs();
            await manager.setCatalog(catalog);
            final loadedState = await db.getPlayerState();
            manager.restorePlayerState(
              loadedState,
              availableMoods: const {'AuditChill', 'AuditHype'},
            );
            await _flush();
            expect(manager.shuffleMode, equals(savedMode));
            expect(manager.selectedMoods, equals(savedMoods));

            await manager.play();
            await _flush();
            assertPreloadObeysLeastPlayed('step=$step after restart+sync+play');
          }
        }

        expect(opCount, greaterThanOrEqualTo(220));
        expect(nextBtnCount, greaterThan(30));
        expect(gaplessCount, greaterThan(20));
        expect(trackEndedCount, greaterThan(10));
        expect(moodSwitchCount, greaterThan(5));
        expect(manualPlayCount, greaterThan(5));
        expect(exceptionToggleCount, greaterThan(3));
        expect(restartSyncCount, greaterThan(3));
        expect(autoPlayedIds.length, greaterThan(80));

        // Anti-sequential assertion across 54-song skewed catalog.
        var maxLinearRun = 0;
        var currentRun = 0;
        for (var i = 1; i < autoPlayedIds.length; i++) {
          if (autoPlayedIds[i] == autoPlayedIds[i - 1] + 1) {
            currentRun++;
            if (currentRun > maxLinearRun) maxLinearRun = currentRun;
          } else {
            currentRun = 0;
          }
        }
        expect(maxLinearRun, lessThan(4));
      },
    );

    test(
      'Multi-cycle 60-song skewed library with live playCount increments & native crossfadeCompleted never runs linearly and never plays blocked songs',
      () async {
        final channel = _FakeMedia3Channel()..attach();
        addTearDown(channel.detach);

        final db = SongDatabase(
          factory: databaseFactoryFfi,
          databasePath: inMemoryDatabasePath,
        );
        final templates = [for (var i = 1; i <= 60; i++) _mkSong(i)];
        final repo = _TestRepository(db, _StubScanner(templates));
        await db.synchronize(templates);
        var catalog = await db.getSongs();
        // Skewed play counts: 0..19 -> 0 plays, 20..39 -> 3 plays, 40..59 -> 8 plays (BLOCKED).
        await db.setPlayCounts({
          for (var i = 0; i < 20; i++) catalog[i].id: 0,
          for (var i = 20; i < 40; i++) catalog[i].id: 3,
          for (var i = 40; i < 60; i++) catalog[i].id: 8,
        });
        catalog = await db.getSongs();

        final adapter = Media3AudioEngineAdapter();
        final manager = PlayerManager(
          repo,
          audioEngine: adapter,
          random: Random(777),
        );
        addTearDown(() async {
          await manager.dispose();
          await db.close();
        });
        await manager.setCatalog(catalog);
        await manager.setCrossfadeDuration(const Duration(seconds: 4));
        await manager.setShuffleMode(ShuffleMode.leastPlayed);
        await manager.playSong(catalog.first);
        await _flush();

        final playedOrder = <int>[];
        var crossfadeCompletions = 0;

        for (var turn = 0; turn < 120; turn++) {
          final current = manager.currentSong!;
          final updated = current.copyWith(playCount: current.playCount + 1);
          catalog = [for (final s in catalog) s.id == updated.id ? updated : s];
          manager.updateSong(updated);

          final rules = LeastPlayedRules(catalog);
          if (turn % 2 == 0) {
            await _triggerCrossfadeCheck(channel, manager, 118000);
            if (channel.crossfadeIncomingSongId != null) {
              final incomingId = channel.crossfadeIncomingSongId!;
              final incomingSong =
                  catalog.singleWhere((s) => s.id == incomingId);
              expect(
                rules.isEligible(incomingSong),
                isTrue,
                reason:
                    'turn=$turn startCrossfade targeted BLOCKED song $incomingId',
              );
              channel.emitCrossfadeCompleted(incomingId);
              await _flush();
              crossfadeCompletions++;
              playedOrder.add(incomingId);
              continue;
            }
          }
          await manager.next();
          await _flush();
          final picked = manager.currentSong!;
          expect(
            rules.isEligible(picked),
            isTrue,
            reason: 'turn=$turn next() picked BLOCKED song ${picked.id}',
          );
          playedOrder.add(picked.id);
        }

        expect(crossfadeCompletions, greaterThan(40));
        expect(channel.startCrossfadeCalls.length, greaterThan(40));
        final highIds = {for (var i = 40; i < 60; i++) catalog[i].id};
        for (var i = 0; i < 20; i++) {
          expect(highIds.contains(playedOrder[i]), isFalse);
        }
        var consecutiveAscending = 0;
        for (var i = 1; i < playedOrder.length; i++) {
          if (playedOrder[i] == playedOrder[i - 1] + 1) consecutiveAscending++;
        }
        expect(consecutiveAscending, lessThan(15));
      },
    );
  });

  group('Forensic Loophole Probes — Exposing Real Remaining Gaps in lib/ (NO lib/ edits)',
      () {
    test(
      'LOOPHOLE-L1: missing-file recovery (_handleUnavailableSong) in LeastPlayed must pick eligible shuffled song instead of replaying blocked previous track',
      () async {
        final channel = _FakeMedia3Channel()..attach();
        addTearDown(channel.detach);

        final db = SongDatabase(
          factory: databaseFactoryFfi,
          databasePath: inMemoryDatabasePath,
        );
        final templates = [_mkSong(1), _mkSong(2), _mkSong(3)];
        final repo = _TestRepository(db, _StubScanner(templates));
        await db.synchronize(templates);
        var catalog = await db.getSongs();
        // Song 1 is BLOCKED (playCount=20), Songs 2 & 3 are eligible (playCount=0).
        await db.setPlayCounts({
          catalog[0].id: 20,
          catalog[1].id: 0,
          catalog[2].id: 0,
        });
        catalog = await db.getSongs();

        final adapter = Media3AudioEngineAdapter();
        final manager = PlayerManager(
          repo,
          audioEngine: adapter,
          random: Random(1),
        );
        addTearDown(() async {
          await manager.dispose();
          await db.close();
        });
        await manager.setCatalog(catalog);
        await manager.setShuffleMode(ShuffleMode.leastPlayed);
        await manager.playSong(catalog[0]);
        await _flush();

        final preloadedId = channel.preloadedNextSongId!;
        final missingSong = catalog.singleWhere((s) => s.id == preloadedId);
        channel.missingPaths.add(missingSong.path);
        final otherEligibleId =
            preloadedId == catalog[1].id ? catalog[2].id : catalog[1].id;

        await manager.next();
        await _flush();

        expect(
          manager.currentSong?.id,
          equals(otherEligibleId),
          reason:
              'LOOPHOLE L1: _handleUnavailableSong clamped _queueIndex back onto '
              'BLOCKED Song 1 (${manager.currentSong?.id}) instead of calling weightedLeastPlayedChoice!',
        );
      },
    );

    test(
      'LOOPHOLE-L2: setShuffleMode mid-crossfade MUST cancel active Media3 crossfade so off-mood incoming track cannot take over',
      () async {
        final channel = _FakeMedia3Channel()..attach();
        addTearDown(channel.detach);

        final db = SongDatabase(
          factory: databaseFactoryFfi,
          databasePath: inMemoryDatabasePath,
        );
        final templates = [_mkSong(1), _mkSong(2), _mkSong(3)];
        final repo = _TestRepository(db, _StubScanner(templates));
        await db.synchronize(templates);
        var catalog = await db.getSongs();
        final chillId = await db.createTag('AuditChill2');
        final hypeId = await db.createTag('AuditHype2');
        await db.setSongTags(catalog[0].id, {chillId, hypeId});
        await db.setSongTags(catalog[1].id, {hypeId}); // Hype ONLY!
        await db.setSongTags(catalog[2].id, {chillId}); // Chill ONLY!
        catalog = await db.getSongs();

        final adapter = Media3AudioEngineAdapter();
        final manager = PlayerManager(
          repo,
          audioEngine: adapter,
          random: Random(1),
        );
        addTearDown(() async {
          await manager.dispose();
          await db.close();
        });
        await manager.setCatalog(catalog);
        await manager.setCrossfadeDuration(const Duration(seconds: 5));
        await manager.setShuffleMode(
          ShuffleMode.leastPlayedMood,
          selectedMoods: const {'AuditHype2'},
        );
        await manager.playSong(catalog[0]);
        await _flush();

        // Trigger crossfade toward Song 2 (AuditHype2 ONLY).
        await _triggerCrossfadeCheck(channel, manager, 117000);
        expect(channel.crossfadeIncomingSongId, equals(catalog[1].id));

        // MID-CROSSFADE: switch to LeastPlayedMood({'AuditChill2'})!
        final cancelsBefore = channel.cancelCrossfadeCalls.length;
        await manager.setShuffleMode(
          ShuffleMode.leastPlayedMood,
          selectedMoods: const {'AuditChill2'},
        );
        await _flush();

        expect(
          channel.cancelCrossfadeCalls.length,
          greaterThan(cancelsBefore),
          reason:
              'LOOPHOLE L2: setShuffleMode did not call _cancelCrossfade() while crossfade '
              'into off-mood AuditHype2 Song 2 was actively ramping!',
        );
      },
    );

    test(
      'LOOPHOLE-L3: MusicController.toggleSongTag removing active mood tag from preloaded song in ShuffleMode.mood MUST immediately overwrite Media3 setNextTrack',
      () async {
        final channel = _FakeMedia3Channel()..attach();
        addTearDown(channel.detach);

        final db = SongDatabase(
          factory: databaseFactoryFfi,
          databasePath: inMemoryDatabasePath,
        );
        final templates = [_mkSong(1), _mkSong(2), _mkSong(3)];
        final repo = _TestRepository(db, _StubScanner(templates));
        await db.synchronize(templates);
        final stored = await db.getSongs();
        final chillId = await db.createTag('AuditMood3');
        await db.addTagsToSongs(
          {stored[0].id, stored[1].id, stored[2].id},
          {chillId},
        );

        final adapter = Media3AudioEngineAdapter();
        final controller = MusicController(
          repository: repo,
          audioEngine: adapter,
        );
        addTearDown(() async {
          controller.dispose();
          await db.close();
        });
        await controller.initialize();
        await controller.setShuffle(
          ShuffleMode.mood,
          moods: const {'AuditMood3'},
        );
        await controller.play(controller.songs.first);
        await _flush();

        final preloadedId = channel.preloadedNextSongId!;
        final preloadedSong =
            controller.songs.singleWhere((s) => s.id == preloadedId);
        final moodTag = controller.tags.singleWhere((t) => t.id == chillId);

        await controller.toggleSongTag(preloadedSong, moodTag);
        await _flush();

        expect(
          channel.preloadedNextSongId,
          isNot(equals(preloadedId)),
          reason:
              'LOOPHOLE L3: toggleSongTag/setSongTags/saveMoods did not reconcile ShuffleMode.mood '
              'queue or overwrite Media3 setNextTrack($preloadedId)!',
        );
      },
    );

    test(
      'LOOPHOLE-L4: synchronize/setCatalog expanding 1-song fallback [A] into imbalanced [A(0), B(10), C(12)] MUST clear setNextTrack(A) instead of self-replaying soleImbalanceSong',
      () async {
        final channel = _FakeMedia3Channel()..attach();
        addTearDown(channel.detach);

        final db = SongDatabase(
          factory: databaseFactoryFfi,
          databasePath: inMemoryDatabasePath,
        );
        final repo = _TestRepository(db, _StubScanner([_mkSong(1)]));
        await db.synchronize([_mkSong(1)]);
        final initial = await db.getSongs();

        final adapter = Media3AudioEngineAdapter();
        final manager = PlayerManager(
          repo,
          audioEngine: adapter,
          random: Random(1),
        );
        addTearDown(() async {
          await manager.dispose();
          await db.close();
        });
        await manager.setCatalog(initial);
        await manager.setShuffleMode(ShuffleMode.leastPlayed);
        await manager.playSong(initial.single);
        await _flush();
        expect(channel.preloadedNextSongId, equals(initial.single.id));

        final expanded = [
          initial.single,
          _mkSong(2, playCount: 10),
          _mkSong(3, playCount: 12),
        ];
        await manager.setCatalog(expanded);
        await _flush();

        expect(
          channel.preloadedNextSongId,
          isNull,
          reason:
              'LOOPHOLE L4: _refreshLeastPlayedNextCandidate kept self-looping Song 1 '
              '(id=${channel.preloadedNextSongId}) in setNextTrack even though blockedSongs is now non-empty!',
        );
      },
    );

    test(
      'LOOPHOLE-L5: restorePlayerState with stale multi-item queue in LeastPlayed MUST NOT allow gaplessTransition to preload a BLOCKED track past index+1',
      () async {
        final channel = _FakeMedia3Channel()..attach();
        addTearDown(channel.detach);

        final db = SongDatabase(
          factory: databaseFactoryFfi,
          databasePath: inMemoryDatabasePath,
        );
        final templates = [_mkSong(1), _mkSong(2), _mkSong(3), _mkSong(4)];
        final repo = _TestRepository(db, _StubScanner(templates));
        await db.synchronize(templates);
        var catalog = await db.getSongs();
        await db.setPlayCounts({
          catalog[0].id: 0,
          catalog[1].id: 0,
          catalog[2].id: 20, // BLOCKED!
          catalog[3].id: 0,
        });
        catalog = await db.getSongs();

        final adapter = Media3AudioEngineAdapter();
        final manager = PlayerManager(
          repo,
          audioEngine: adapter,
          random: Random(1),
        );
        addTearDown(() async {
          await manager.dispose();
          await db.close();
        });
        await manager.setCatalog(catalog);

        final restoredState = PlayerState(
          currentSongId: catalog[0].id,
          positionMs: 0,
          queueSongIds: [
            catalog[0].id,
            catalog[1].id,
            catalog[2].id, // BLOCKED!
            catalog[3].id,
          ],
          queueIndex: 0,
          shuffleMode: ShuffleMode.leastPlayed,
          selectedMoods: const {},
          isEightDEnabled: false,
        );
        manager.restorePlayerState(restoredState);
        await manager.play();
        await _flush();

        channel.emitGaplessTransition(catalog[1].id);
        await _flush();

        final rules = LeastPlayedRules(catalog);
        final preloadedId = channel.preloadedNextSongId;
        expect(preloadedId, isNotNull);
        final preloadedSong = catalog.singleWhere((s) => s.id == preloadedId);
        expect(
          rules.isEligible(preloadedSong),
          isTrue,
          reason:
              'LOOPHOLE L5: after gaplessTransition onto Song 2, _refreshLeastPlayedNextCandidate '
              'hit `else return` and preloaded stale BLOCKED Song 3 ($preloadedId) into Media3!',
        );
      },
    );

    test(
      'LOOPHOLE-L6: missing-file recovery emptying queue in LeastPlayed MUST immediately preload a shuffled successor into Media3 setNextTrack (not leave null)',
      () async {
        final channel = _FakeMedia3Channel()..attach();
        addTearDown(channel.detach);

        final db = SongDatabase(
          factory: databaseFactoryFfi,
          databasePath: inMemoryDatabasePath,
        );
        final templates = [_mkSong(1), _mkSong(2), _mkSong(3)];
        final repo = _TestRepository(db, _StubScanner(templates));
        await db.synchronize(templates);
        final catalog = await db.getSongs();

        // Mark Song 1 AND its first candidate missing so _handleUnavailableSong
        // empties _queue and falls back to [eligibleSong] (length 1).
        channel.missingPaths.add(catalog[0].path);

        final adapter = Media3AudioEngineAdapter();
        final manager = PlayerManager(
          repo,
          audioEngine: adapter,
          random: Random(1),
        );
        addTearDown(() async {
          await manager.dispose();
          await db.close();
        });
        await manager.setCatalog(catalog);
        await manager.setShuffleMode(ShuffleMode.leastPlayed);
        // Play missing Song 1 directly: _queue was [1, cand]; removing 1 leaves [cand] (len 1),
        // then _startSong plays cand WITHOUT calling _refreshLeastPlayedNextCandidate()!
        await manager.playSong(catalog[0]);
        await _flush();

        expect(manager.currentSong, isNotNull);
        expect(
          channel.preloadedNextSongId,
          isNotNull,
          reason:
              'LOOPHOLE L6: after _handleUnavailableSong recovered to Song ${manager.currentSong?.id}, '
              '_startSong synced setNextTrack(null) without calling _refreshLeastPlayedNextCandidate()!',
        );
      },
    );

    test(
      'LOOPHOLE-L7: incoming crossfade playbackError on Media3 MUST replace broken candidate instead of leaving the same broken track at _queue[_queueIndex + 1]',
      () async {
        final channel = _FakeMedia3Channel()..attach();
        addTearDown(channel.detach);

        final db = SongDatabase(
          factory: databaseFactoryFfi,
          databasePath: inMemoryDatabasePath,
        );
        final templates = [_mkSong(1), _mkSong(2), _mkSong(3)];
        final repo = _TestRepository(db, _StubScanner(templates));
        await db.synchronize(templates);
        final catalog = await db.getSongs();

        final adapter = Media3AudioEngineAdapter();
        final manager = PlayerManager(
          repo,
          audioEngine: adapter,
          random: Random(1),
        );
        addTearDown(() async {
          await manager.dispose();
          await db.close();
        });
        await manager.setCatalog(catalog);
        await manager.setCrossfadeDuration(const Duration(seconds: 4));
        await manager.setShuffleMode(ShuffleMode.leastPlayed);
        await manager.playSong(catalog[0]);
        await _flush();

        await _triggerCrossfadeCheck(channel, manager, 118000);
        final brokenId = channel.crossfadeIncomingSongId!;
        channel.emitPlaybackError(
          brokenId,
          code: 'ERROR_CODE_DECODING_FAILED',
          fileMissing: false,
        );
        await _flush();

        final nextQueuedId = manager.queueIndex + 1 < manager.queue.length
            ? manager.queue[manager.queueIndex + 1].id
            : null;
        expect(
          nextQueuedId,
          isNot(equals(brokenId)),
          reason:
              'LOOPHOLE L7: AudioPlaybackErrorEvent for failed incoming crossfade song $brokenId '
              'left the same broken song queued at _queue[_queueIndex + 1]!',
        );
      },
    );
  });
}
