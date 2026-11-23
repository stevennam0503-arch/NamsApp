import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:eight_d_pulse_player/domain/least_played_rules.dart';
import 'package:eight_d_pulse_player/domain/shuffle_algorithms.dart';
import 'package:eight_d_pulse_player/domain/song.dart';

Song _song(
  int id,
  int playCount, {
  bool exception = false,
  List<String> moods = const [],
}) =>
    Song(
      id: id,
      title: 'Song $id',
      artist: 'Artist',
      album: 'Album',
      durationMs: 60000,
      path: '/music/$id.mp3',
      playCount: playCount,
      moodTags: moods,
      addedDate: 0,
      isLeastPlayedException: exception,
    );

void main() {
  group('least played rules', () {
    test('blocks songs more than four views above the library minimum', () {
      final songs = [
        for (var id = 0; id < 998; id++) _song(id, id == 0 ? 1 : 2),
        _song(998, 5),
        _song(999, 6),
      ];

      final rules = LeastPlayedRules(songs);

      expect(rules.minViews, 1);
      expect(rules.maxViews, 6);
      expect(rules.threshold, 5);
      expect(rules.isBlocked(songs.last), isTrue);
      expect(rules.isBlocked(songs[songs.length - 2]), isFalse);

      final movedMinimum = LeastPlayedRules([
        for (final song in songs)
          song.id == 0 ? song.copyWith(playCount: 2) : song,
      ]);
      expect(movedMinimum.minViews, 2);
      expect(movedMinimum.threshold, 6);
      expect(movedMinimum.isBlocked(songs.last), isFalse);
    });

    test('exceptions do not affect view bounds or eligibility', () {
      final regular = _song(1, 1);
      final highException = _song(2, 1000, exception: true);
      final rules = LeastPlayedRules([regular, highException]);

      expect(rules.minViews, 1);
      expect(rules.maxViews, 1);
      expect(rules.isEligible(highException), isTrue);
      expect(
          weightedLeastPlayedChoice(
            [regular, highException],
            Random(42),
            excludingId: regular.id,
          )?.id,
          highException.id);
      expect(
        LeastPlayedRules([
          regular,
          highException.copyWith(isLeastPlayedException: false),
        ]).isBlocked(highException.copyWith(isLeastPlayedException: false)),
        isTrue,
      );
    });

    test('new songs join the minimum effective-count group', () {
      expect(LeastPlayedRules([_song(1, 7)]).initialViewsForNewSong(), 7);
      expect(LeastPlayedRules([_song(1, 3)]).initialViewsForNewSong(), 3);
      expect(LeastPlayedRules([]).initialViewsForNewSong(), 0);
      expect(
        LeastPlayedRules([_song(1, 1000, exception: true)])
            .initialViewsForNewSong(),
        0,
      );
    });

    test('initialCountForJoin joins at the reference minimum or one above', () {
      expect(
        initialCountForJoin(
          playCount: 0,
          referenceEffectiveCounts: const [],
        ),
        0,
      );
      expect(
        initialCountForJoin(
          playCount: 0,
          referenceEffectiveCounts: [12, 13],
        ),
        12,
      );
      expect(
        initialCountForJoin(
          playCount: 15,
          referenceEffectiveCounts: [12, 13],
        ),
        13,
      );
      expect(
        initialCountForJoin(
          playCount: 2,
          referenceEffectiveCounts: [12, 13],
        ),
        12,
      );
    });

    test('release and rescue batches use a stable snapshot', () {
      final songs = [
        _song(1, 1),
        _song(2, 1),
        _song(3, 7),
        _song(4, 8),
      ];
      final selectedIds = {3, 4};

      expect(
        LeastPlayedRules(songs).releasePlayCounts(selectedIds),
        {3: 5, 4: 5},
      );
      expect(
        LeastPlayedRules(songs.reversed.toList())
            .releasePlayCounts(selectedIds),
        {3: 5, 4: 5},
      );
      expect(LeastPlayedRules(songs).rescuePlayCounts({1, 2}), {1: 4, 2: 4});
      expect(
        LeastPlayedRules(songs.reversed.toList()).rescuePlayCounts({1, 2}),
        {1: 4, 2: 4},
      );
    });

    test('rescue never reduces a song play count', () {
      expect(
        LeastPlayedRules([_song(1, 8), _song(2, 10)]).rescuePlayCounts({1}),
        isEmpty,
      );
    });

    test('tag-constrained choice uses tag-scoped view bounds', () {
      final songs = [
        _song(1, 1, moods: ['Chill']),
        _song(2, 4, moods: ['Chill', 'Workout']),
        _song(3, 7, moods: ['Chill']),
        _song(4, 2, moods: ['Workout']),
      ];

      for (var seed = 0; seed < 30; seed++) {
        final selected = weightedLeastPlayedChoice(
          songs,
          Random(seed),
          moods: {'Chill'},
        );
        expect(selected?.id, anyOf(1, 2));
      }
    });

    test('tag scopes and unions use effective counts', () {
      final chillAndWorkout = _song(1, 15, moods: ['Chill', 'Workout'])
          .copyWith(tagOffsets: const {'Chill': -3, 'Workout': 10});
      final chillOnly = _song(2, 20, moods: ['Chill'])
          .copyWith(tagOffsets: const {'Chill': -8});
      final workoutOnly = _song(3, 10, moods: ['Workout'])
          .copyWith(tagOffsets: const {'Workout': 5});
      final songs = [chillAndWorkout, chillOnly, workoutOnly];

      final chillRules = LeastPlayedRules(songs, moods: {'Chill'});
      expect(chillRules.minViews, 12);
      expect(chillRules.maxViews, 12);
      expect(chillRules.effectiveCountOf(chillOnly), 12);

      final unionRules = LeastPlayedRules(songs, moods: {'Chill', 'Workout'});
      expect(unionRules.effectiveCountOf(chillAndWorkout), 12);
      expect(unionRules.effectiveCountOf(chillOnly), 12);
      expect(unionRules.effectiveCountOf(workoutOnly), 15);
      expect(unionRules.minViews, 12);
      expect(unionRules.maxViews, 15);
    });

    test('probability excludes blocked and non-matching tagged songs', () {
      final songs = [
        _song(1, 1, moods: ['Chill']),
        _song(2, 2, moods: ['Workout']),
        _song(3, 7, moods: ['Chill']),
      ];
      final rules = LeastPlayedRules(songs);

      expect(rules.totalWeight(moods: {'Chill'}), 1.0);
      expect(
        leastPlayedSelectionProbability(
          songs.last,
          songs,
          moods: {'Chill'},
        ),
        0,
      );
      expect(
        leastPlayedSelectionProbability(
          songs[1],
          songs,
          moods: {'Chill'},
        ),
        0,
      );
    });

    test('high-view tag songs remain eligible within their tag scope', () {
      final songs = [
        _song(1, 0, moods: ['Other']),
        _song(2, 20, moods: ['Chill']),
        _song(3, 22, moods: ['Chill']),
      ];
      final rules = LeastPlayedRules(songs, moods: {'Chill'});

      expect(rules.songs.map((song) => song.id), [2, 3]);
      expect(rules.minViews, 20);
      expect(rules.maxViews, 22);
      expect(rules.threshold, 24);
      expect(rules.songs.every(rules.isEligible), isTrue);
      expect(rules.totalWeight(), closeTo(1.0625, 1e-12));

      for (var seed = 0; seed < 30; seed++) {
        expect(
          weightedLeastPlayedChoice(
            songs,
            Random(seed),
            moods: {'Chill'},
          )?.id,
          anyOf(2, 3),
        );
      }
      expect(
        leastPlayedSelectionProbability(
          songs[1],
          songs,
          moods: {'Chill'},
        ),
        closeTo(16 / 17, 1e-12),
      );
      expect(
        leastPlayedSelectionProbability(
          songs[2],
          songs,
          moods: {'Chill'},
        ),
        closeTo(1 / 17, 1e-12),
      );
    });

    test('triangular decay scales with the lowest-group ratio', () {
      for (final ratio in [1.0, 0.75, 0.25, 0.01]) {
        for (var gap = 0; gap <= 4; gap++) {
          final expected = gap == 0
              ? 1.0
              : ratio * pow(leastPlayedWeightDecay, (gap * (gap + 1)) ~/ 2);
          expect(
            leastPlayedWeight(
              _song(1, gap),
              minViews: 0,
              lowestRatio: ratio,
            ),
            closeTo(expected, 1e-12),
            reason: 'ratio=$ratio gap=$gap',
          );
        }
      }
    });

    test('minimum-count songs receive at least 65 percent of group weight', () {
      final scenarios = [
        (99, 1, 0, 0),
        (1500, 420, 70, 10),
        (500, 1350, 150, 0),
        (20, 1700, 280, 0),
      ];
      for (final (minimum, plusOne, plusTwo, plusThree) in scenarios) {
        var id = 0;
        final songs = [
          for (var i = 0; i < minimum; i++) _song(id++, 0),
          for (var i = 0; i < plusOne; i++) _song(id++, 1),
          for (var i = 0; i < plusTwo; i++) _song(id++, 2),
          for (var i = 0; i < plusThree; i++) _song(id++, 3),
        ];
        final rules = LeastPlayedRules(songs);
        final lowestWeight = songs
            .where(rules.isLowest)
            .fold<double>(0, (sum, song) => sum + rules.weightOf(song));
        expect(lowestWeight / rules.totalWeight(), greaterThanOrEqualTo(0.65));
      }
    });

    test('exceptions do not affect lowest ratio or bounds and weigh one', () {
      final songs = [
        _song(1, 0),
        _song(2, 0),
        _song(3, 1),
        _song(4, 1000, exception: true),
        _song(5, -1000, exception: true),
      ];
      final rules = LeastPlayedRules(songs);

      expect(rules.minViews, 0);
      expect(rules.maxViews, 1);
      expect(rules.lowestRatio, closeTo(2 / 3, 1e-12));
      expect(rules.weightOf(songs[3]), 1);
      expect(rules.weightOf(songs[4]), 1);
    });

    test('weighted simulation only selects eligible regular songs', () {
      var songs = [for (var id = 0; id < 200; id++) _song(id, 0)];
      final random = Random(42);
      for (var play = 0; play < 20000; play++) {
        final selected = weightedLeastPlayedChoice(songs, random)!;
        final rules = LeastPlayedRules(songs);
        expect(rules.isEligible(selected), isTrue);
        songs = [
          for (final song in songs)
            if (song.id == selected.id)
              song.copyWith(playCount: song.playCount + 1)
            else
              song,
        ];
      }
    });

    test('bulk new songs join a large library without streaks or fallback', () {
      const oldSongCount = 1500;
      const newSongCount = 500;
      final referenceCounts = [
        for (var id = 0; id < 1000; id++) 12,
        for (var id = 1000; id < oldSongCount; id++) 13,
      ];
      var songs = [
        for (var id = 0; id < 1000; id++) _song(id, 12),
        for (var id = 1000; id < oldSongCount; id++) _song(id, 13),
        for (var id = oldSongCount; id < oldSongCount + newSongCount; id++)
          _song(
            id,
            initialCountForJoin(
              playCount: 0,
              referenceEffectiveCounts: referenceCounts,
            ),
          ),
      ];
      final random = Random(42);
      var previousWasNew = false;
      var currentNewStreak = 0;
      var longestNewStreak = 0;
      var oldSongPlayedInFirstTen = false;

      for (var play = 0; play < 2500; play++) {
        final rules = LeastPlayedRules(songs);
        final selected = weightedLeastPlayedChoice(songs, random)!;
        expect(rules.isEligible(selected), isTrue);
        final isNew = selected.id >= oldSongCount;
        if (play < 10 && !isNew) oldSongPlayedInFirstTen = true;
        if (isNew) {
          currentNewStreak = previousWasNew ? currentNewStreak + 1 : 1;
          if (currentNewStreak > longestNewStreak) {
            longestNewStreak = currentNewStreak;
          }
        } else {
          currentNewStreak = 0;
        }
        previousWasNew = isNew;
        songs = [
          for (final song in songs)
            if (song.id == selected.id)
              song.copyWith(playCount: song.playCount + 1)
            else
              song,
        ];
      }

      expect(oldSongPlayedInFirstTen, isTrue);
      expect(longestNewStreak, lessThanOrEqualTo(15));
    });

    test('returns null when no eligible song matches and never spins', () {
      final songs = [
        _song(1, 1, moods: ['Chill']),
        _song(2, 7, moods: ['Chill']),
      ];

      expect(
        weightedLeastPlayedChoice(
          songs,
          Random(42),
          moods: {'Unavailable'},
        ),
        isNull,
      );
    });

    test('replays the current song only when it remains eligible', () {
      final current = _song(1, 6, moods: ['Chill']);
      final other = _song(2, 1, moods: ['Workout']);

      expect(
        weightedLeastPlayedChoice(
          [current, other],
          Random(42),
          excludingId: current.id,
          moods: {'Chill'},
        )?.id,
        current.id,
      );
    });

    test(
        'does not fall back to blocked songs and reports single-eligible imbalance',
        () {
      final songs = [
        _song(1, 0),
        _song(2, 10),
        _song(3, 11),
      ];

      final rules = LeastPlayedRules(songs);
      expect(rules.soleImbalanceSong()?.id, 1);

      for (var seed = 0; seed < 30; seed++) {
        final selected = weightedLeastPlayedChoice(
          songs,
          Random(seed),
          excludingId: 1,
        );
        expect(selected, isNull);
      }
    });

    test('supports custom maxGap threshold and rescue math', () {
      final songs = [
        _song(1, 1),
        _song(2, 8),
        _song(3, 12),
      ];

      final defaultRules = LeastPlayedRules(songs);
      expect(defaultRules.threshold, 5);
      expect(defaultRules.isBlocked(songs[1]), isTrue);

      final widerRules = LeastPlayedRules(songs, maxGap: 8);
      expect(widerRules.threshold, 9);
      expect(widerRules.isBlocked(songs[1]), isFalse);
      expect(widerRules.isBlocked(songs[2]), isTrue);
      expect(widerRules.rescuePlayCounts({1}), {1: 4});
      expect(widerRules.releasePlayCounts({3}), {3: 9});
    });

    test('clamps negative tag effectivePlayCount at zero', () {
      final song = _song(1, 4, moods: ['Chill'])
          .copyWith(tagOffsets: const {'Chill': -10});
      expect(song.effectivePlayCount(const {'Chill'}), 0);
      final rules = LeastPlayedRules([
        song,
        _song(2, 2, moods: ['Chill'])
      ], moods: const {
        'Chill'
      });
      expect(rules.minViews, 0);
      expect(rules.isBlocked(_song(2, 2, moods: ['Chill'])), isFalse);
    });
  });
}
