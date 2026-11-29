import 'dart:math';

import 'least_played_rules.dart';
import 'song.dart';

export 'least_played_rules.dart' show leastPlayedWeight;

List<Song> fisherYatesShuffle(List<Song> songs, Random random) {
  final result = List<Song>.of(songs);
  for (var i = result.length - 1; i > 0; i--) {
    final j = random.nextInt(i + 1);
    final temporary = result[i];
    result[i] = result[j];
    result[j] = temporary;
  }
  return result;
}

List<Song> shuffleAvoidingFirst(
  List<Song> songs,
  Random random, {
  Set<int> avoidFirstIds = const {},
}) {
  final result = fisherYatesShuffle(songs, random);
  if (result.length < 2 ||
      avoidFirstIds.isEmpty ||
      !avoidFirstIds.contains(result.first.id)) {
    return result;
  }
  final preferredIndices = [
    for (var i = 1; i < result.length; i++)
      if (!avoidFirstIds.contains(result[i].id)) i,
  ];
  if (preferredIndices.isEmpty) return result;
  final swapIndex = preferredIndices[random.nextInt(preferredIndices.length)];
  final temporary = result[0];
  result[0] = result[swapIndex];
  result[swapIndex] = temporary;
  return result;
}

Song? weightedLeastPlayedChoice(
  List<Song> songs,
  Random random, {
  int? excludingId,
  Set<String> moods = const {},
  int maxGap = leastPlayedMaxGap,
  LeastPlayedRules? precomputedRules,
}) {
  final rules =
      precomputedRules ?? LeastPlayedRules(songs, moods: moods, maxGap: maxGap);
  final candidates = rules.songs
      .where(
        (song) => song.id != excludingId && rules.isEligible(song),
      )
      .toList();
  if (candidates.isEmpty) {
    if (rules.blockedSongs.isEmpty) {
      for (final song in rules.songs) {
        if (song.id == excludingId && rules.isEligible(song)) {
          return song;
        }
      }
    }
    return null;
  }

  final weights = candidates.map(rules.weightOf).toList();
  final totalWeight = weights.fold<double>(0, (sum, weight) => sum + weight);
  var choice = random.nextDouble() * totalWeight;
  for (var i = 0; i < candidates.length; i++) {
    choice -= weights[i];
    if (choice <= 0) return candidates[i];
  }
  return candidates.last;
}

double leastPlayedSelectionProbability(
  Song song,
  List<Song> songs, {
  Set<String> moods = const {},
  int maxGap = leastPlayedMaxGap,
  int? excludingId,
}) {
  final rules = LeastPlayedRules(songs, moods: moods, maxGap: maxGap);
  Song? matched;
  for (final candidate in rules.songs) {
    if (candidate.id == song.id) {
      matched = candidate;
      break;
    }
  }
  if (matched == null || !rules.isEligible(matched)) return 0;
  final totalWeight = rules.totalWeight(excludingId: excludingId);
  if (excludingId != null && matched.id == excludingId) {
    return totalWeight <= 0 && rules.blockedSongs.isEmpty ? 1.0 : 0.0;
  }
  return leastPlayedSelectionProbabilityWithTotal(
    rules.weightOf(matched),
    totalWeight,
  );
}

double leastPlayedSelectionProbabilityWithTotal(
  double weight,
  double totalWeight, {
  bool eligible = true,
}) {
  if (!eligible) return 0;
  if (totalWeight <= 0) return 0;
  return weight / totalWeight;
}

List<Song> songsForMoodShuffle(
  List<Song> songs,
  Set<String> moods,
  Random random, {
  Song? currentSong,
}) {
  final normalizedMoods = moods.map((mood) => mood.toLowerCase()).toSet();
  final matching = songs
      .where(
        (song) =>
            song.moodTags.any(
              (mood) => normalizedMoods.contains(mood.toLowerCase()),
            ) &&
            song.id != currentSong?.id,
      )
      .toList();
  final shuffled = fisherYatesShuffle(matching, random);
  return currentSong == null ? shuffled : [currentSong, ...shuffled];
}
