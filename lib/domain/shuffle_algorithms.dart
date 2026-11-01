import 'dart:math';

import 'song.dart';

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

Song? weightedLeastPlayedChoice(
  List<Song> songs,
  Random random, {
  int? excludingId,
}) {
  final candidates = songs.where((song) => song.id != excludingId).toList();
  if (candidates.isEmpty) {
    if (songs.isEmpty) return null;
    return songs[random.nextInt(songs.length)];
  }

  final weights = candidates.map(leastPlayedWeight).toList();
  final totalWeight = weights.fold<double>(0, (sum, weight) => sum + weight);
  var choice = random.nextDouble() * totalWeight;
  for (var i = 0; i < candidates.length; i++) {
    choice -= weights[i];
    if (choice <= 0) return candidates[i];
  }
  return candidates.last;
}

double leastPlayedSelectionProbability(Song song, List<Song> songs) {
  if (!songs.any((candidate) => candidate.id == song.id)) return 0;
  final totalWeight = songs.fold<double>(
      0, (sum, candidate) => sum + leastPlayedWeight(candidate));
  return leastPlayedSelectionProbabilityWithTotal(song, totalWeight);
}

double leastPlayedSelectionProbabilityWithTotal(Song song, double totalWeight) {
  if (totalWeight <= 0) return 0;
  return leastPlayedWeight(song) / totalWeight;
}

double leastPlayedWeight(Song song) =>
    song.isLeastPlayedException ? 1 : 1 / (song.playCount + 1);

List<Song> songsForMoodShuffle(
  List<Song> songs,
  Set<String> moods,
  Random random, {
  Song? currentSong,
}) {
  final matching = songs
      .where(
        (song) =>
            song.moodTags.any(moods.contains) && song.id != currentSong?.id,
      )
      .toList();
  final shuffled = fisherYatesShuffle(matching, random);
  return currentSong == null ? shuffled : [currentSong, ...shuffled];
}
