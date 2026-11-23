import 'dart:math';

import 'song.dart';

const int leastPlayedMaxGap = 4;
const int minLeastPlayedMaxGap = 1;
const int maxLeastPlayedMaxGap = 20;
const double leastPlayedWeightDecay = 0.5;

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
      minViews,
      maxViews,
      maxGap,
      lowestRatio,
      Set.unmodifiable(normalizedMoods),
    );
  }

  LeastPlayedRules._(
    this.songs,
    this.minViews,
    this.maxViews,
    this.maxGap,
    this.lowestRatio,
    this._moods,
  );

  final List<Song> songs;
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
    final rescuedViews = maxViews - maxGap;
    return {
      for (final song in songs)
        if (songIds.contains(song.id) &&
            isLowest(song) &&
            rescuedViews > effectiveCountOf(song))
          song.id: rescuedViews,
    };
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
      return LeastPlayedRules(songs, moods: scope, maxGap: maxGap)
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
  final gap = max(0, count - minViews);
  if (gap == 0) return 1.0;
  final triangularExponent = (gap * (gap + 1)) ~/ 2;
  final clampedRatio = lowestRatio.clamp(0.0, 1.0);
  return pow(
        leastPlayedWeightDecay,
        triangularExponent,
      ).toDouble() *
      clampedRatio;
}
