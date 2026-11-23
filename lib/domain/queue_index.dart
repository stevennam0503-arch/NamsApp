import 'song.dart';

int resolveQueueIndex(List<Song> queue, int songId, {int? expectedIndex}) {
  if (expectedIndex != null &&
      expectedIndex >= 0 &&
      expectedIndex < queue.length &&
      queue[expectedIndex].id == songId) {
    return expectedIndex;
  }
  return queue.lastIndexWhere((song) => song.id == songId);
}
