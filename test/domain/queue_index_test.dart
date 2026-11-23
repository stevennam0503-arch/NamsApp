import 'package:eight_d_pulse_player/domain/queue_index.dart';
import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:flutter_test/flutter_test.dart';

Song _song(int id) => Song(
      id: id,
      title: 'Song $id',
      artist: 'Artist',
      album: 'Album',
      durationMs: 90000,
      path: '/music/$id.mp3',
      playCount: 0,
      moodTags: const [],
      addedDate: 0,
    );

void main() {
  final queue = [_song(1), _song(2), _song(1)];

  test('uses the expected index when it matches', () {
    expect(resolveQueueIndex(queue, 1, expectedIndex: 0), 0);
    expect(resolveQueueIndex(queue, 1, expectedIndex: 2), 2);
  });

  test('falls back to the last match when expected index is stale', () {
    expect(resolveQueueIndex(queue, 1, expectedIndex: 1), 2);
    expect(resolveQueueIndex(queue, 1, expectedIndex: 3), 2);
  });

  test('returns the last duplicate when no expected index is supplied', () {
    expect(resolveQueueIndex(queue, 1), 2);
  });

  test('returns -1 when the song is not in the queue', () {
    expect(resolveQueueIndex(queue, 4), -1);
  });
}
