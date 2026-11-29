import 'dart:math';

import 'package:eight_d_pulse_player/domain/least_played_rules.dart';
import 'package:eight_d_pulse_player/domain/shuffle_algorithms.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:flutter_test/flutter_test.dart';

const _moodUniverse = <String>['Chill', 'Hype', 'Sad', 'Focus'];

Song _mkSong(
  int id,
  int playCount, {
  bool exception = false,
  List<String> moodTags = const [],
  Map<String, int> tagOffsets = const {},
}) =>
    Song(
      id: id,
      title: 'Song $id',
      artist: 'Artist',
      album: 'Album',
      durationMs: 180000,
      path: '/music/$id.mp3',
      playCount: playCount,
      moodTags: moodTags,
      addedDate: id,
      isLeastPlayedException: exception,
      tagOffsets: tagOffsets,
    );

List<Song> _randomLibrary(Random rng, {int? fixedSize}) {
  final int size;
  if (fixedSize != null) {
    size = fixedSize;
  } else {
    // Heavily sample 0, 1, 2, 3 edge cases plus varied libraries up to 32 songs.
    final bucket = rng.nextInt(20);
    if (bucket == 0) {
      size = 0;
    } else if (bucket == 1) {
      size = 1;
    } else if (bucket == 2) {
      size = 2;
    } else if (bucket <= 5) {
      size = 3 + rng.nextInt(4);
    } else {
      size = 1 + rng.nextInt(32);
    }
  }

  // Pick a playCount regime: normal, clustered, huge gap, or negative-offset stress.
  final regime = rng.nextInt(5);
  return List<Song>.generate(size, (id) {
    final playCount = switch (regime) {
      0 => rng.nextInt(8),
      1 => rng.nextInt(40),
      2 => rng.nextInt(200),
      3 => rng.nextInt(4) == 0 ? 0 : 15 + rng.nextInt(30),
      _ => rng.nextInt(15) - 2,
    };
    final exception = rng.nextInt(6) == 0;
    final tags = <String>[];
    final offsets = <String, int>{};
    for (final tag in _moodUniverse) {
      if (rng.nextInt(3) == 0) {
        final cased = rng.nextBool() ? tag : tag.toLowerCase();
        tags.add(cased);
        if (rng.nextInt(2) == 0) {
          offsets[cased] = rng.nextInt(31) - 15;
        }
      }
    }
    return _mkSong(
      id,
      playCount,
      exception: exception,
      moodTags: tags,
      tagOffsets: offsets,
    );
  });
}

Set<String> _randomMoods(Random rng) {
  if (rng.nextInt(3) != 0) return const {};
  final chosen = <String>{};
  for (final tag in _moodUniverse) {
    if (rng.nextInt(3) == 0) {
      chosen.add(rng.nextBool() ? tag : tag.toUpperCase());
    }
  }
  return chosen;
}

void main() {
  group('Formal Verification Property Fuzzing (Post-Fix >= 12,000 libraries)',
      () {
    test(
      'I1a, I2a, I2b, I3a, I3b, I3c, I4a, I4b, I5, I6a, I6b hold across 12,000 randomized libraries',
      () {
        const iterations = 12000;
        final rng = Random(20261128);
        var zeroScopeCount = 0;
        var oneSongFallbackCount = 0;
        var soleImbalanceHitCount = 0;
        var multiCandidateCount = 0;

        for (var iter = 0; iter < iterations; iter++) {
          final songs = _randomLibrary(rng);
          final moods = _randomMoods(rng);
          final maxGap = minLeastPlayedMaxGap +
              rng.nextInt(maxLeastPlayedMaxGap - minLeastPlayedMaxGap + 1);
          final excludingId = switch (rng.nextInt(4)) {
            0 => null,
            1 => songs.isEmpty ? 0 : songs[rng.nextInt(songs.length)].id,
            2 => 999999,
            _ => songs.isEmpty ? null : songs.first.id,
          };

          final rules = LeastPlayedRules(songs, moods: moods, maxGap: maxGap);
          final scopedIds = {for (final s in rules.songs) s.id};

          // I6a: On any non-empty mood scope, at least 1 song is ALWAYS eligible.
          if (rules.songs.isEmpty) {
            zeroScopeCount++;
          } else {
            final eligibleCount = rules.songs.where(rules.isEligible).length;
            expect(
              eligibleCount,
              greaterThanOrEqualTo(1),
              reason: 'I6a violated at iter=$iter',
            );
          }

          // I1a & I4a: Every eligible song has strictly positive finite weight in (0, 1];
          // every exception song has exact weight 1.0 and is never blocked.
          final eligibleRegular = <Song>[];
          for (final song in rules.songs) {
            if (song.isLeastPlayedException) {
              expect(rules.isBlocked(song), isFalse);
              expect(rules.weightOf(song), equals(1.0));
            }
            if (rules.isEligible(song)) {
              final w = rules.weightOf(song);
              expect(
                w.isFinite && !w.isNaN && w > 0.0 && w <= 1.0,
                isTrue,
                reason: 'I1a violated at iter=$iter song=${song.id} w=$w',
              );
              if (!song.isLeastPlayedException) {
                eligibleRegular.add(song);
              }
            } else {
              // I1b via weightOf(blockedSong): always finite, non-NaN, in [0, 1].
              final w = rules.weightOf(song);
              expect(w.isFinite && !w.isNaN && w >= 0.0 && w <= 1.0, isTrue);
            }
          }

          // I4b: Strict monotonicity among eligible regular songs.
          for (var i = 0; i < eligibleRegular.length; i++) {
            final a = eligibleRegular[i];
            final ca = rules.effectiveCountOf(a);
            final wa = rules.weightOf(a);
            for (var j = i + 1; j < eligibleRegular.length; j++) {
              final b = eligibleRegular[j];
              final cb = rules.effectiveCountOf(b);
              final wb = rules.weightOf(b);
              if (ca < cb) {
                expect(wa, greaterThan(wb));
              } else if (ca > cb) {
                expect(wa, lessThan(wb));
              } else {
                expect(wa, equals(wb));
              }
            }
          }

          // I2b: Rescoping rules.totalWeight(moods: otherMoods) matches direct construction.
          if (iter % 10 == 0) {
            final otherMoods = _randomMoods(rng);
            if (otherMoods.isNotEmpty) {
              final direct = LeastPlayedRules(
                songs,
                moods: otherMoods,
                maxGap: maxGap,
              ).totalWeight(excludingId: excludingId);
              final rescoped = rules.totalWeight(
                moods: otherMoods,
                excludingId: excludingId,
              );
              expect(rescoped, closeTo(direct, 1e-12));
            }
          }

          final candidates = rules.songs
              .where((s) => s.id != excludingId && rules.isEligible(s))
              .toList(growable: false);
          final isFallback = candidates.isEmpty &&
              rules.blockedSongs.isEmpty &&
              rules.songs.any(
                (s) => s.id == excludingId && rules.isEligible(s),
              );

          final totalW = rules.totalWeight(excludingId: excludingId);
          var probSum = 0.0;
          for (final song in songs) {
            final p = leastPlayedSelectionProbability(
              song,
              songs,
              moods: moods,
              maxGap: maxGap,
              excludingId: excludingId,
            );
            expect(p.isFinite && !p.isNaN && p >= 0.0 && p <= 1.0, isTrue);
            final inScope = scopedIds.contains(song.id);
            final blocked = inScope && rules.isBlocked(song);
            if (!inScope || blocked) {
              expect(p, equals(0.0), reason: 'I5 violated at iter=$iter');
            }
            if (isFallback && inScope && song.id == excludingId) {
              // I3c: fallback song reports exact probability 1.0!
              expect(p, equals(1.0), reason: 'I3c violated at iter=$iter');
            } else if (!isFallback && song.id == excludingId) {
              expect(p, equals(0.0));
            }
            probSum += p;
          }

          if (candidates.isNotEmpty) {
            multiCandidateCount++;
            expect(totalW.isFinite && !totalW.isNaN && totalW > 0.0, isTrue);
            expect(probSum, closeTo(1.0, 1e-11));
          } else if (isFallback) {
            oneSongFallbackCount++;
            expect(totalW, equals(0.0));
            // I3a & I3c: complete probability sum equals 1.0 on 1-song fallback!
            expect(probSum, equals(1.0));
          } else {
            expect(totalW, equals(0.0));
            expect(probSum, equals(0.0));
          }

          final picked = weightedLeastPlayedChoice(
            songs,
            rng,
            excludingId: excludingId,
            moods: moods,
            maxGap: maxGap,
            precomputedRules: rules,
          );

          final sole = rules.soleImbalanceSong();
          if (rules.songs.isEmpty) {
            expect(picked, isNull);
          } else {
            final expectedNull = sole != null && excludingId == sole.id;
            if (expectedNull) {
              soleImbalanceHitCount++;
              expect(picked, isNull);
              expect(probSum, equals(0.0));
            } else {
              expect(picked, isNotNull);
              expect(probSum, closeTo(1.0, 1e-11));
              expect(scopedIds.contains(picked!.id), isTrue);
              expect(rules.isEligible(picked), isTrue);
              expect(rules.isBlocked(picked), isFalse);
              if (isFallback) {
                expect(picked.id, equals(excludingId));
              } else {
                expect(picked.id, isNot(equals(excludingId)));
              }
            }
          }
        }

        expect(zeroScopeCount, greaterThan(100));
        expect(oneSongFallbackCount, greaterThan(50));
        expect(soleImbalanceHitCount, greaterThan(10));
        expect(multiCandidateCount, greaterThan(8000));
      },
    );

    test(
      'I7 (rescuePlayCounts), I8 (releasePlayCounts), & I9 (initialCountForJoin) hold across 10,000 randomized libraries',
      () {
        const iterations = 10000;
        final rng = Random(20261129);
        var rescueAppliedCount = 0;
        var soleRescuedCount = 0;

        for (var iter = 0; iter < iterations; iter++) {
          final songs = _randomLibrary(rng);
          final maxGap = minLeastPlayedMaxGap +
              rng.nextInt(maxLeastPlayedMaxGap - minLeastPlayedMaxGap + 1);
          final rules = LeastPlayedRules(songs, maxGap: maxGap);

          // I7a: Rescuing soleImbalanceSong (if present) MUST resolve imbalance & never self-block!
          final sole = rules.soleImbalanceSong();
          if (sole != null) {
            soleRescuedCount++;
            final soleRescueMap = rules.rescuePlayCounts({sole.id});
            expect(soleRescueMap.containsKey(sole.id), isTrue);
            expect(soleRescueMap[sole.id]!,
                greaterThan(rules.effectiveCountOf(sole)));
            final afterSoleSongs = [
              for (final s in songs)
                soleRescueMap.containsKey(s.id)
                    ? s.copyWith(playCount: soleRescueMap[s.id])
                    : s,
            ];
            final afterSole = LeastPlayedRules(afterSoleSongs, maxGap: maxGap);
            final rescuedSong =
                afterSoleSongs.singleWhere((s) => s.id == sole.id);
            expect(afterSole.isBlocked(rescuedSong), isFalse);
            expect(afterSole.soleImbalanceSong(), isNull);
          }

          // I7b: Rescuing ANY random subset of songs NEVER self-blocks, NEVER lowers counts,
          // NEVER blocks eligible songs, and NEVER creates a soleImbalanceSong!
          final rescueIds = <int>{
            for (final s in songs)
              if (rng.nextBool()) s.id,
          };
          final rescueMap = rules.rescuePlayCounts(rescueIds);
          if (rescueMap.isNotEmpty) {
            rescueAppliedCount++;
            final afterRescueSongs = [
              for (final s in songs)
                rescueMap.containsKey(s.id)
                    ? s.copyWith(playCount: rescueMap[s.id])
                    : s,
            ];
            final afterRescue =
                LeastPlayedRules(afterRescueSongs, maxGap: maxGap);
            for (var i = 0; i < songs.length; i++) {
              final before = songs[i];
              final after = afterRescueSongs[i];
              expect(
                afterRescue.effectiveCountOf(after),
                greaterThanOrEqualTo(rules.effectiveCountOf(before)),
              );
              if (rescueMap.containsKey(before.id) ||
                  rules.isEligible(before)) {
                expect(
                  afterRescue.isBlocked(after),
                  isFalse,
                  reason: 'I7 violated at iter=$iter song=${before.id}',
                );
              }
            }
            expect(
              afterRescue.soleImbalanceSong(),
              isNull,
              reason: 'I7 created soleImbalanceSong at iter=$iter',
            );
          }

          // I8: Release a random subset of songs in single scope.
          final releaseIds = <int>{
            for (final s in songs)
              if (rng.nextBool()) s.id,
          };
          final releaseMap = rules.releasePlayCounts(releaseIds);
          final afterReleaseSongs = [
            for (final s in songs)
              releaseMap.containsKey(s.id)
                  ? s.copyWith(playCount: releaseMap[s.id])
                  : s,
          ];
          final afterRelease =
              LeastPlayedRules(afterReleaseSongs, maxGap: maxGap);

          expect(afterRelease.minViews, equals(rules.minViews));
          expect(afterRelease.threshold, equals(rules.threshold));
          for (var i = 0; i < songs.length; i++) {
            final before = songs[i];
            final after = afterReleaseSongs[i];
            if (releaseIds.contains(before.id) && rules.isBlocked(before)) {
              expect(afterRelease.isEligible(after), isTrue);
            }
            if (rules.isEligible(before)) {
              expect(afterRelease.isEligible(after), isTrue);
            }
          }

          // I9: Join a new regular song when at least 1 regular song exists.
          final regularBefore =
              rules.songs.where((s) => !s.isLeastPlayedException).toList();
          if (regularBefore.isNotEmpty) {
            final rawPlayCount = rng.nextInt(250);
            final joinedCount = initialCountForJoin(
              playCount: rawPlayCount,
              referenceEffectiveCounts:
                  regularBefore.map(rules.effectiveCountOf),
            );
            final joinedSong = _mkSong(100000 + iter, joinedCount);
            final afterJoin = LeastPlayedRules(
              [...songs, joinedSong],
              maxGap: maxGap,
            );

            expect(afterJoin.minViews, equals(rules.minViews));
            expect(joinedCount, greaterThanOrEqualTo(rules.minViews));
            expect(joinedCount, lessThanOrEqualTo(rules.minViews + 1));
            expect(afterJoin.isEligible(joinedSong), isTrue);
            expect(afterJoin.soleImbalanceSong(), isNull);
            for (final s in songs) {
              if (rules.isEligible(s)) {
                expect(afterJoin.isEligible(s), isTrue);
              }
            }
          }
        }

        expect(rescueAppliedCount, greaterThan(1000));
        expect(soleRescuedCount, greaterThan(50));
      },
    );

    test(
      'I10a, I10b, I10c, I10d (multi-mood release/rescue isolation), & I11b across 10,000 trials',
      () {
        const iterations = 10000;
        final rng = Random(20261130);
        var multiReleaseChecked = 0;
        var multiRescueChecked = 0;

        for (var iter = 0; iter < iterations; iter++) {
          // I10a: Tag join via lp_offset = initialCountForJoin(p, [ref]) - p
          final p = rng.nextInt(500);
          final ref = rng.nextInt(500);
          final otherOffset = rng.nextInt(100) - 50;
          final target = initialCountForJoin(
            playCount: p,
            referenceEffectiveCounts: [ref],
          );
          final joinOffset = target - p;
          final beforeSong = _mkSong(
            1,
            p,
            moodTags: const ['Other'],
            tagOffsets: {'Other': otherOffset},
          );
          final afterSong = beforeSong.copyWith(
            moodTags: const ['Other', 'Joined'],
            tagOffsets: {'Other': otherOffset, 'Joined': joinOffset},
          );
          final effJoined = afterSong.effectivePlayCount(const {'Joined'});
          expect(effJoined, equals(target));
          expect(effJoined, greaterThanOrEqualTo(ref));
          expect(effJoined, lessThanOrEqualTo(ref + 1));
          expect(
            afterSong.effectivePlayCount(const {'Other'}),
            equals(beforeSong.effectivePlayCount(const {'Other'})),
          );
          expect(
            afterSong.effectivePlayCount(),
            equals(beforeSong.effectivePlayCount()),
          );

          // I10b (preserveTagEffectiveCounts: true)
          final newP = rng.nextInt(500);
          final delta = p - newP;
          final preservedSong = afterSong.copyWith(
            playCount: newP,
            tagOffsets: {
              for (final e in afterSong.tagOffsets.entries)
                e.key: e.value + delta,
            },
          );
          expect(
            preservedSong.effectivePlayCount(const {'Joined'}),
            equals(afterSong.effectivePlayCount(const {'Joined'})),
          );
          expect(
            preservedSong.effectivePlayCount(const {'Other'}),
            equals(afterSong.effectivePlayCount(const {'Other'})),
          );

          // I10d: Multi-mood {A, B} release & rescue cross-tag isolation fuzzing
          final maxGap = minLeastPlayedMaxGap +
              rng.nextInt(maxLeastPlayedMaxGap - minLeastPlayedMaxGap + 1);
          final a0 = _mkSong(
            0,
            rng.nextInt(60),
            moodTags: const ['A'],
            tagOffsets: {'A': rng.nextInt(21) - 10},
          );
          final sharedP = rng.nextInt(80);
          final shared = _mkSong(
            1,
            sharedP,
            moodTags: const ['A', 'B'],
            tagOffsets: {
              'A': rng.nextInt(60) - sharedP,
              'B': rng.nextInt(80) - sharedP,
            },
          );
          final b1 = _mkSong(
            2,
            rng.nextInt(80),
            moodTags: const ['B'],
            tagOffsets: {'B': rng.nextInt(21) - 10},
          );
          final multiSongs = [a0, shared, b1];
          final beforeA =
              LeastPlayedRules(multiSongs, moods: const {'A'}, maxGap: maxGap);
          final beforeB =
              LeastPlayedRules(multiSongs, moods: const {'B'}, maxGap: maxGap);
          final beforeAB = LeastPlayedRules(
            multiSongs,
            moods: const {'A', 'B'},
            maxGap: maxGap,
          );

          if (beforeAB.isBlocked(shared)) {
            multiReleaseChecked++;
            final updatedOffsets =
                beforeAB.scopedReleaseTagOffsets(shared, const ['A', 'B']);
            expect(updatedOffsets, isNotEmpty);
            final afterShared = shared.copyWith(
              tagOffsets: {...shared.tagOffsets, ...updatedOffsets},
            );
            final afterSongs = [a0, afterShared, b1];
            final afterA = LeastPlayedRules(afterSongs,
                moods: const {'A'}, maxGap: maxGap);
            final afterB = LeastPlayedRules(afterSongs,
                moods: const {'B'}, maxGap: maxGap);
            final afterAB = LeastPlayedRules(
              afterSongs,
              moods: const {'A', 'B'},
              maxGap: maxGap,
            );

            // s (in A ∩ B) MUST be unblocked in {A, B}, and ZERO eligible songs in A or B newly blocked!
            expect(afterAB.isBlocked(afterShared), isFalse);
            if (beforeA.isEligible(a0)) expect(afterA.isEligible(a0), isTrue);
            if (beforeB.isEligible(b1)) expect(afterB.isEligible(b1), isTrue);
          }

          if (beforeAB.soleImbalanceSong()?.id == shared.id) {
            multiRescueChecked++;
            final updatedOffsets =
                beforeAB.scopedRescueTagOffsets(shared, const ['A', 'B']);
            expect(updatedOffsets, isNotEmpty);
            final afterShared = shared.copyWith(
              tagOffsets: {...shared.tagOffsets, ...updatedOffsets},
            );
            final afterSongs = [a0, afterShared, b1];
            final afterA = LeastPlayedRules(afterSongs,
                moods: const {'A'}, maxGap: maxGap);
            final afterB = LeastPlayedRules(afterSongs,
                moods: const {'B'}, maxGap: maxGap);
            final afterAB = LeastPlayedRules(
              afterSongs,
              moods: const {'A', 'B'},
              maxGap: maxGap,
            );

            // Never lowers any tag; modified or previously-eligible tags keep s eligible;
            // no other eligible song in A or B becomes blocked; imbalance in {A,B} resolved!
            expect(
              afterShared.effectivePlayCount(const {'A'}),
              greaterThanOrEqualTo(shared.effectivePlayCount(const {'A'})),
            );
            expect(
              afterShared.effectivePlayCount(const {'B'}),
              greaterThanOrEqualTo(shared.effectivePlayCount(const {'B'})),
            );
            if (updatedOffsets.containsKey('A') || beforeA.isEligible(shared)) {
              expect(afterA.isBlocked(afterShared), isFalse);
            }
            if (updatedOffsets.containsKey('B') || beforeB.isEligible(shared)) {
              expect(afterB.isBlocked(afterShared), isFalse);
            }
            if (beforeA.isEligible(a0)) expect(afterA.isEligible(a0), isTrue);
            if (beforeB.isEligible(b1)) expect(afterB.isEligible(b1), isTrue);
            expect(afterAB.isBlocked(afterShared), isFalse);
            expect(afterAB.soleImbalanceSong(), isNull);
          }

          // I11b: shuffleAvoidingFirst permutation & anti-repeat
          final n = rng.nextInt(12);
          final list = List<Song>.generate(n, (i) => _mkSong(i, i));
          final avoid = <int>{
            for (var i = 0; i < n; i++)
              if (rng.nextInt(3) == 0) i,
          };
          final shuffled =
              shuffleAvoidingFirst(list, rng, avoidFirstIds: avoid);
          expect(shuffled.length, equals(n));
          expect(
            shuffled.map((s) => s.id).toSet(),
            equals(list.map((s) => s.id).toSet()),
          );
          final hasPreferred = list.any((s) => !avoid.contains(s.id));
          if (n >= 2 && hasPreferred) {
            expect(avoid.contains(shuffled.first.id), isFalse);
          }
        }

        expect(multiReleaseChecked, greaterThan(500));
        expect(multiRescueChecked, greaterThan(500));
      },
    );
  });

  group('Hard Regression Unit Tests for All 4 Formal Counterexamples', () {
    test(
      'REG-1 (CE-I7): rescuePlayCounts on [0, 5, 14] (maxGap=4) and [0, 2, 5] (maxGap=1) never self-blocks or cascades soleImbalanceSong',
      () {
        for (final (maxGap, counts, expectedTarget) in [
          (4, [0, 5, 14], 9),
          (1, [0, 2, 5], 3),
        ]) {
          final beforeSongs = [
            for (var i = 0; i < counts.length; i++) _mkSong(i, counts[i]),
          ];
          final beforeRules = LeastPlayedRules(beforeSongs, maxGap: maxGap);
          final sole = beforeRules.soleImbalanceSong();
          expect(sole?.id, equals(0));

          final rescueMap = beforeRules.rescuePlayCounts({sole!.id});
          expect(rescueMap, equals({0: expectedTarget}));

          final afterSongs = [
            for (final s in beforeSongs)
              rescueMap.containsKey(s.id)
                  ? s.copyWith(playCount: rescueMap[s.id])
                  : s,
          ];
          final afterRules = LeastPlayedRules(afterSongs, maxGap: maxGap);

          // Rescued song MUST stay eligible and soleImbalanceSong MUST be null!
          expect(afterRules.isBlocked(afterSongs[0]), isFalse);
          expect(afterRules.isBlocked(afterSongs[1]), isFalse);
          expect(afterRules.soleImbalanceSong(), isNull);
        }

        // Also check partial rescue of 1 out of 2 tied lowest songs: [0, 0, 14], maxGap=4
        final tiedSongs = [_mkSong(0, 0), _mkSong(1, 0), _mkSong(2, 14)];
        final tiedRules = LeastPlayedRules(tiedSongs, maxGap: 4);
        expect(tiedRules.rescuePlayCounts({0}), equals({0: 4}));
        final afterPartial = [
          tiedSongs[0].copyWith(playCount: 4),
          tiedSongs[1],
          tiedSongs[2],
        ];
        final afterPartialRules = LeastPlayedRules(afterPartial, maxGap: 4);
        expect(afterPartialRules.isBlocked(afterPartial[0]), isFalse);
        expect(afterPartialRules.soleImbalanceSong(), isNull);
        // Rescuing BOTH lowest songs still lifts both to 10 (all 3 eligible!).
        expect(tiedRules.rescuePlayCounts({0, 1}), equals({0: 10, 1: 10}));
      },
    );

    test(
      'REG-2 (CE-I10d): multi-mood scopedReleaseTagOffsets & scopedRescueTagOffsets never break healthy individual tag B [50, 50]',
      () {
        // 1) Release in {A, B}: a0(A=0), s(A=10, B=50), b1(B=50) with maxGap=4
        final a0 =
            _mkSong(0, 0, moodTags: const ['A'], tagOffsets: const {'A': 0});
        final s = _mkSong(
          1,
          50,
          moodTags: const ['A', 'B'],
          tagOffsets: const {'A': -40, 'B': 0}, // effA=10, effB=50
        );
        final b1 =
            _mkSong(2, 50, moodTags: const ['B'], tagOffsets: const {'B': 0});
        final songsRel = [a0, s, b1];

        final abRulesRel = LeastPlayedRules(songsRel, moods: const {'A', 'B'});
        expect(abRulesRel.isBlocked(s), isTrue);
        final relOffsets =
            abRulesRel.scopedReleaseTagOffsets(s, const ['A', 'B']);
        // Must ONLY adjust Tag A (to target 4), leaving healthy Tag B [50, 50] 100% untouched!
        expect(relOffsets, equals({'A': 4 - 50}));
        expect(relOffsets.containsKey('B'), isFalse);

        final sAfterRel =
            s.copyWith(tagOffsets: {...s.tagOffsets, ...relOffsets});
        final afterRelSongs = [a0, sAfterRel, b1];
        expect(
          LeastPlayedRules(afterRelSongs, moods: const {'A', 'B'})
              .isBlocked(sAfterRel),
          isFalse,
        );
        expect(
          LeastPlayedRules(afterRelSongs, moods: const {'A'}).blockedSongs,
          isEmpty,
        );
        expect(
          LeastPlayedRules(afterRelSongs, moods: const {'B'}).blockedSongs,
          isEmpty,
        );
        expect(sAfterRel.effectivePlayCount(const {'B'}), equals(50));

        // 2) Rescue in {A, B}: s(A=0, B=100), a1(A=20), b2(B=100) with maxGap=4
        final sRes = _mkSong(
          10,
          100,
          moodTags: const ['A', 'B'],
          tagOffsets: const {'A': -100, 'B': 0}, // effA=0, effB=100
        );
        final a1 =
            _mkSong(11, 20, moodTags: const ['A'], tagOffsets: const {'A': 0});
        final b2 =
            _mkSong(12, 100, moodTags: const ['B'], tagOffsets: const {'B': 0});
        final songsRes = [sRes, a1, b2];

        final abRulesRes = LeastPlayedRules(songsRes, moods: const {'A', 'B'});
        expect(abRulesRes.soleImbalanceSong()?.id, equals(sRes.id));
        final resOffsets =
            abRulesRes.scopedRescueTagOffsets(sRes, const ['A', 'B']);
        // Rescue target capped at remainingMin(20) + 4 = 24; ONLY Tag A rises (0 -> 24),
        // Tag B stays untouched at 100 (never lowered!).
        expect(resOffsets, equals({'A': 24 - 100}));
        expect(resOffsets.containsKey('B'), isFalse);

        final sAfterRes =
            sRes.copyWith(tagOffsets: {...sRes.tagOffsets, ...resOffsets});
        final afterResSongs = [sAfterRes, a1, b2];
        expect(
          LeastPlayedRules(afterResSongs, moods: const {'A'}).blockedSongs,
          isEmpty,
        );
        expect(
          LeastPlayedRules(afterResSongs, moods: const {'B'}).blockedSongs,
          isEmpty,
        );
        expect(sAfterRes.effectivePlayCount(const {'B'}), equals(100));
        expect(
          LeastPlayedRules(afterResSongs, moods: const {'A', 'B'})
              .soleImbalanceSong(),
          isNull,
        );
      },
    );

    test(
      'REG-3 (CE-I3c): leastPlayedSelectionProbability matches weightedLeastPlayedChoice 100% on 1-song fallback & sole-imbalance',
      () {
        // 1-song unblocked library with excludingId == s0.id:
        // weightedLeastPlayedChoice returns s0 with P = 1.0; reported P MUST also be 1.0!
        final s0 = _mkSong(0, 5);
        expect(weightedLeastPlayedChoice([s0], Random(1), excludingId: 0)?.id,
            equals(0));
        expect(leastPlayedSelectionProbability(s0, [s0], excludingId: 0),
            equals(1.0));

        // 1-song in mood scope (other song outside mood) with excludingId == s0.id:
        final moodOnly = _mkSong(1, 6, moodTags: const ['Chill']);
        final outside = _mkSong(2, 0, moodTags: const ['Hype']);
        expect(
          weightedLeastPlayedChoice(
            [moodOnly, outside],
            Random(1),
            moods: const {'Chill'},
            excludingId: moodOnly.id,
          )?.id,
          equals(moodOnly.id),
        );
        expect(
          leastPlayedSelectionProbability(
            moodOnly,
            [moodOnly, outside],
            moods: const {'Chill'},
            excludingId: moodOnly.id,
          ),
          equals(1.0),
        );

        // Sole-imbalance with excludingId == sole.id: choice is null -> reported P MUST stay 0.0!
        final imb = [_mkSong(0, 0), _mkSong(1, 10)];
        expect(
            weightedLeastPlayedChoice(imb, Random(1), excludingId: 0), isNull);
        expect(leastPlayedSelectionProbability(imb[0], imb, excludingId: 0),
            equals(0.0));
        expect(leastPlayedSelectionProbability(imb[1], imb, excludingId: 0),
            equals(0.0));

        // Empty library: choice is null -> reported P is 0.0.
        expect(weightedLeastPlayedChoice(const [], Random(1)), isNull);
        expect(leastPlayedSelectionProbability(s0, const []), equals(0.0));
      },
    );

    test(
      'REG-4 (CE-I1b & CE-I2b): leastPlayedWeight prevents int64 overflow/NaN/Infinity & explicit gap>=46 underflow; totalWeight rescopes over full catalog',
      () {
        // Explicit underflow boundary at gap = 45 (positive subnormal) vs gap = 46 (explicit 0.0)
        expect(
          leastPlayedWeight(_mkSong(1, 45), minViews: 0, lowestRatio: 1.0),
          greaterThan(0.0),
        );
        expect(
          leastPlayedWeight(_mkSong(2, 46), minViews: 0, lowestRatio: 1.0),
          equals(0.0),
        );

        // Int64 overflow witnesses (3037000500 and maxInt64 = 9223372036854775807)
        const maxInt64 = 0x7fffffffffffffff;
        const minInt64 = -0x8000000000000000;
        for (final gap in [3037000500, maxInt64]) {
          final hugeSong = _mkSong(3, gap);
          for (final ratio in [
            1.0,
            0.5,
            0.0,
            double.nan,
            double.infinity,
            double.negativeInfinity
          ]) {
            final w =
                leastPlayedWeight(hugeSong, minViews: 0, lowestRatio: ratio);
            expect(w.isFinite && !w.isNaN, isTrue,
                reason: 'gap=$gap ratio=$ratio w=$w');
            expect(w, equals(0.0));
          }
        }
        // Subtraction overflow witness: count > 0, minViews = minInt64
        final subOverflowW = leastPlayedWeight(
          _mkSong(4, 10),
          minViews: minInt64,
          lowestRatio: 1.0,
        );
        expect(
            subOverflowW.isFinite && !subOverflowW.isNaN && subOverflowW == 0.0,
            isTrue);

        // NaN / +/-Infinity lowestRatio on small gaps
        expect(
            leastPlayedWeight(_mkSong(5, 1),
                minViews: 0, lowestRatio: double.nan),
            equals(0.0));
        expect(
          leastPlayedWeight(_mkSong(5, 1),
              minViews: 0, lowestRatio: double.negativeInfinity),
          equals(0.0),
        );
        expect(
          leastPlayedWeight(_mkSong(5, 1),
              minViews: 0, lowestRatio: double.infinity),
          equals(0.5),
        );

        // CE-I2b: LeastPlayedRules(all, moods: {'A'}).totalWeight(moods: {'B'})
        // MUST equal LeastPlayedRules(all, moods: {'B'}).totalWeight()!
        final songs = [
          _mkSong(0, 0, moodTags: const ['A']),
          _mkSong(1, 0, moodTags: const ['B']),
          _mkSong(2, 1, moodTags: const ['B']),
        ];
        final rulesA = LeastPlayedRules(songs, moods: const {'A'});
        final rulesB = LeastPlayedRules(songs, moods: const {'B'});
        expect(rulesA.totalWeight(moods: const {'B'}),
            closeTo(rulesB.totalWeight(), 1e-12));
        expect(
          rulesA.totalWeight(moods: const {'B'}, excludingId: 1),
          closeTo(rulesB.totalWeight(excludingId: 1), 1e-12),
        );
        // Empty moods argument still defaults to rulesA's own scope {'A'}.
        expect(rulesA.totalWeight(), equals(1.0));
      },
    );
  });
}
