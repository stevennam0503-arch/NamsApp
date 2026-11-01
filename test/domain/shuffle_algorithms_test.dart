import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:eight_d_pulse_player/domain/shuffle_algorithms.dart';
import 'package:eight_d_pulse_player/domain/song.dart';

Song _song(int id, int playCount) => Song(
      id: id,
      title: 'Song $id',
      artist: 'Artist',
      album: 'Album',
      durationMs: 60000,
      path: '/music/$id.mp3',
      playCount: playCount,
      isFavorite: false,
      moodTags: const [],
      addedDate: 0,
    );

void main() {
  group('shuffle algorithms', () {
    test('Fisher-Yates keeps every song exactly once', () {
      final songs = [_song(1, 0), _song(2, 0), _song(3, 0), _song(4, 0)];

      final shuffled = fisherYatesShuffle(songs, Random(42));

      expect(shuffled.map((song) => song.id).toSet(), {1, 2, 3, 4});
      expect(shuffled, hasLength(songs.length));
      expect(songs.map((song) => song.id), [1, 2, 3, 4]);
    });

    test('weighted choice selects the only non-excluded song', () {
      final songs = [_song(1, 0), _song(2, 20)];

      final selected = weightedLeastPlayedChoice(
        songs,
        Random(42),
        excludingId: 2,
      );

      expect(selected?.id, 1);
    });

    test('weighted choice returns null for an empty library', () {
      expect(weightedLeastPlayedChoice([], Random(42)), isNull);
    });

    test('weighted choice favors songs with fewer plays', () {
      final songs = [_song(1, 0), _song(2, 100)];
      var leastPlayed = 0;
      var mostPlayed = 0;

      for (var seed = 0; seed < 100; seed++) {
        final selected = weightedLeastPlayedChoice(songs, Random(seed));
        if (selected?.id == 1) {
          leastPlayed++;
        } else {
          mostPlayed++;
        }
      }

      expect(leastPlayed, greaterThan(mostPlayed * 10));
    });

    test('exception weight is independent of play count', () {
      final lowPlayException =
          _song(1, 0).copyWith(isLeastPlayedException: true);
      final highPlayException =
          _song(1, 100).copyWith(isLeastPlayedException: true);
      final otherSong = _song(2, 10);

      expect(
        leastPlayedSelectionProbability(
          lowPlayException,
          [lowPlayException, otherSong],
        ),
        leastPlayedSelectionProbability(
          highPlayException,
          [highPlayException, otherSong],
        ),
      );
    });

    test('mood shuffle filters by selected moods and keeps current first', () {
      final current = _song(1, 0).copyWith(moodTags: ['Chill']);
      final songs = [
        current,
        _song(2, 2).copyWith(moodTags: ['Chill']),
        _song(3, 4).copyWith(moodTags: ['Workout']),
        _song(4, 1).copyWith(moodTags: ['Chill', 'Workout']),
      ];

      final queue = songsForMoodShuffle(
        songs,
        {'Chill'},
        Random(42),
        currentSong: current,
      );

      expect(queue.first.id, current.id);
      expect(queue.map((song) => song.id).toSet(), {1, 2, 4});
      expect(queue, hasLength(3));
    });
  });
}
