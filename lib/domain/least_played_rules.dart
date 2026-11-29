import 'dart:math';

import 'song.dart';

const int leastPlayedMaxGap = 4;
const int minLeastPlayedMaxGap = 1;
const int maxLeastPlayedMaxGap = 20;
const double leastPlayedWeightDecay = 0.5;
// T(45) = 1035 <= 1074 (min positive IEEE-754 double subnormal is 2^-1074),
// whereas T(46) = 1081 > 1074 underflows IEEE-754 double to 0.0.
const int maxLeastPlayedDecayGap = 45;

class LeastPlayedRules {
  factory LeastPlayedRules(
    List<Song> songs, {
    Set<String> moods = const {},
    int maxGap = leastPlayedMaxGap,
  }) {
    if (maxGap < minLeastPlayedMaxGap || maxGap > maxLeastPlayedMaxGap) {
      throw RangeError.range(
        maxGap,
        minLeastPlayedMaxGap,
        maxLeastPlayedMaxGap,
        'maxGap',
      );
    }
    final normalizedMoods = moods.map((mood) => mood.toLowerCase()).toSet();
    final scoped = moods.isEmpty
        ? songs
        : songs.where((song) => song.moodTags
            .any((mood) => normalizedMoods.contains(mood.toLowerCase())));
    final snapshot = List<Song>.unmodifiable(scoped);
    final sourceSnapshot =
        moods.isEmpty ? snapshot : List<Song>.unmodifiable(songs);
    final regularSongs =
        snapshot.where((song) => !song.isLeastPlayedException).toList();
    final (minViews, maxViews) = _viewBounds(regularSongs, normalizedMoods);
    final threshold = minViews + maxGap;
    final eligibleCount = regularSongs
        .where((song) => song.effectivePlayCount(normalizedMoods) <= threshold)
        .length;
    final lowestCount = regularSongs
        .where((song) => song.effectivePlayCount(normalizedMoods) == minViews)
        .length;
    final lowestRatio = eligibleCount == 0 ? 1.0 : lowestCount / eligibleCount;
    return LeastPlayedRules._(
      snapshot,
      sourceSnapshot,
      minViews,
      maxViews,
      maxGap,
      lowestRatio,
      Set.unmodifiable(normalizedMoods),
    );
  }

  LeastPlayedRules._(
    this.songs,
    this._sourceSongs,
    this.minViews,
    this.maxViews,
    this.maxGap,
    this.lowestRatio,
    this._moods,
  );

  final List<Song> songs;
  final List<Song> _sourceSongs;
  final int minViews;
  final int maxViews;
  final int maxGap;
  final double lowestRatio;
  final Set<String> _moods;

  int effectiveCountOf(Song song) => song.effectivePlayCount(_moods);

  int get threshold => minViews + maxGap;

  List<Song> get blockedSongs => List.unmodifiable(
        songs.where(isBlocked),
      );

  List<Song> get lowestSongs => List.unmodifiable(
        songs.where(isLowest),
      );

  List<Song> get exceptionSongs => List.unmodifiable(
        songs.where((song) => song.isLeastPlayedException),
      );

  Song? soleImbalanceSong() {
    Song? soleEligible;
    var hasBlocked = false;
    for (final song in songs) {
      if (isBlocked(song)) {
        hasBlocked = true;
        continue;
      }
      if (soleEligible != null) return null;
      soleEligible = song;
    }
    if (soleEligible == null || !hasBlocked) return null;
    if (soleEligible.isLeastPlayedException) return null;
    if (rescuePlayCounts({soleEligible.id}).isEmpty) return null;
    return soleEligible;
  }

  Map<int, int> releasePlayCounts(Set<int> songIds) => {
        for (final song in songs)
          if (songIds.contains(song.id) && isBlocked(song)) song.id: threshold,
      };

  Map<int, int> rescuePlayCounts(Set<int> songIds) {
    final selectedLowest = <Song>[];
    int? remainingMin;
    for (final song in songs) {
      if (song.isLeastPlayedException) continue;
      final count = effectiveCountOf(song);
      if (songIds.contains(song.id) && count == minViews) {
        selectedLowest.add(song);
      } else if (remainingMin == null || count < remainingMin) {
        remainingMin = count;
      }
    }
    if (selectedLowest.isEmpty || remainingMin == null) return const {};
    final rawTarget = maxViews - maxGap;
    if (rawTarget <= minViews) return const {};
    // Cap at remainingMin + maxGap so rescued songs never overshoot an
    // intermediate song, self-block, or trigger a cascading soleImbalanceSong.
    final rescuedViews =
        remainingMin <= rawTarget - maxGap ? remainingMin + maxGap : rawTarget;
    if (rescuedViews <= minViews) return const {};
    return {
      for (final song in selectedLowest) song.id: rescuedViews,
    };
  }

  /// Computes per-tag `lp_offset` updates to release a blocked [song] within
  /// this multi-tag (or single-tag) scope without newly blocking any
  /// previously-eligible song in any individual tag in [scopedTags].
  Map<String, int> scopedReleaseTagOffsets(
    Song song,
    Iterable<String> scopedTags,
  ) {
    final target = releasePlayCounts({song.id})[song.id];
    if (target == null) return const {};
    final evaluations = <({String tag, int currentEff, int safeFloor})>[];
    for (final tag in scopedTags) {
      final tagRules =
          LeastPlayedRules(_sourceSongs, moods: {tag}, maxGap: maxGap);
      final currentEff = tagRules.effectiveCountOf(song);
      int? otherEligibleMax;
      for (final other in tagRules.songs) {
        if (other.id == song.id ||
            other.isLeastPlayedException ||
            !tagRules.isEligible(other)) {
          continue;
        }
        final count = tagRules.effectiveCountOf(other);
        if (otherEligibleMax == null || count > otherEligibleMax) {
          otherEligibleMax = count;
        }
      }
      final safeFloor =
          otherEligibleMax == null ? 0 : max(0, otherEligibleMax - maxGap);
      evaluations.add((
        tag: tag,
        currentEff: currentEff,
        safeFloor: safeFloor,
      ));
    }
    if (evaluations.isEmpty) return const {};
    final hasSafeDirectTag =
        evaluations.any((entry) => entry.safeFloor <= target);
    final offsets = <String, int>{};
    if (hasSafeDirectTag) {
      for (final entry in evaluations) {
        if (entry.safeFloor <= target && entry.currentEff > target) {
          offsets[entry.tag] = target - song.playCount;
        }
      }
    } else {
      for (final entry in evaluations) {
        final safeTarget = max(target, entry.safeFloor);
        if (safeTarget < entry.currentEff) {
          offsets[entry.tag] = safeTarget - song.playCount;
        }
      }
    }
    return offsets;
  }

  /// Computes per-tag `lp_offset` updates to rescue a lowest [song] within
  /// this multi-tag (or single-tag) scope without lowering any tag whose
  /// effective count is already at or above the rescue target.
  Map<String, int> scopedRescueTagOffsets(
    Song song,
    Iterable<String> scopedTags, {
    Set<int>? batchSongIds,
  }) {
    final target = rescuePlayCounts(batchSongIds ?? {song.id})[song.id];
    if (target == null) return const {};
    final offsets = <String, int>{};
    for (final tag in scopedTags) {
      final currentEff = song.effectivePlayCount({tag});
      if (currentEff < target) {
        offsets[tag] = target - song.playCount;
      }
    }
    return offsets;
  }

  bool isBlocked(Song song) =>
      !song.isLeastPlayedException && effectiveCountOf(song) > threshold;

  bool isEligible(Song song) => !isBlocked(song);

  bool isLowest(Song song) =>
      !song.isLeastPlayedException && effectiveCountOf(song) == minViews;

  double weightOf(Song song) => leastPlayedWeight(
        song,
        minViews: minViews,
        lowestRatio: lowestRatio,
        effectivePlayCount: effectiveCountOf(song),
      );

  int initialViewsForNewSong() {
    return initialCountForJoin(
      playCount: 0,
      referenceEffectiveCounts: songs
          .where((song) => !song.isLeastPlayedException)
          .map(effectiveCountOf),
    );
  }

  double totalWeight({Set<String> moods = const {}, int? excludingId}) {
    final scope = moods.isEmpty
        ? _moods
        : moods.map((mood) => mood.toLowerCase()).toSet();
    if (!scope.containsAll(_moods) || !_moods.containsAll(scope)) {
      return LeastPlayedRules(_sourceSongs, moods: scope, maxGap: maxGap)
          .totalWeight(excludingId: excludingId);
    }
    var total = 0.0;
    for (final song in songs) {
      if (song.id == excludingId || !isEligible(song)) {
        continue;
      }
      total += weightOf(song);
    }
    return total;
  }

  static (int, int) _viewBounds(List<Song> songs, Set<String> moods) {
    if (songs.isEmpty) return (0, 0);
    var minViews = songs.first.effectivePlayCount(moods);
    var maxViews = minViews;
    for (final song in songs.skip(1)) {
      final count = song.effectivePlayCount(moods);
      if (count < minViews) minViews = count;
      if (count > maxViews) maxViews = count;
    }
    return (minViews, maxViews);
  }
}

int initialCountForJoin({
  required int playCount,
  required Iterable<int> referenceEffectiveCounts,
}) {
  var foundReference = false;
  var reference = 0;
  for (final count in referenceEffectiveCounts) {
    if (!foundReference || count < reference) {
      reference = count;
      foundReference = true;
    }
  }
  if (!foundReference) return playCount;
  final deltaJoin = (playCount - reference).clamp(0, 1).toInt();
  return reference + deltaJoin;
}

double leastPlayedWeight(
  Song song, {
  required int minViews,
  double lowestRatio = 1.0,
  int? effectivePlayCount,
}) {
  if (song.isLeastPlayedException) return 1.0;
  final count = effectivePlayCount ?? song.playCount;
  if (count <= minViews) return 1.0;
  final clampedRatio = lowestRatio.isNaN || lowestRatio <= 0.0
      ? 0.0
      : lowestRatio >= 1.0
          ? 1.0
          : lowestRatio;
  if (clampedRatio == 0.0) return 0.0;
  // Guard signed 64-bit subtraction/multiplication overflow and explicit
  // IEEE-754 float64 underflow (for gap >= 46, T(gap) >= 1081 > 1074).
  if (minViews < 0 && count > maxLeastPlayedDecayGap + minViews) {
    return 0.0;
  }
  final gap = count - minViews;
  if (gap > maxLeastPlayedDecayGap) return 0.0;
  final triangularExponent = (gap * (gap + 1)) ~/ 2;
  return pow(
        leastPlayedWeightDecay,
        triangularExponent,
      ).toDouble() *
      clampedRatio;
}
