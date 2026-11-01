import 'package:eight_d_pulse_player/domain/song.dart';
import 'package:eight_d_pulse_player/domain/user_playlist.dart';
import 'package:flutter_test/flutter_test.dart';

Song _song(int id) => Song(
      id: id,
      title: 'Song $id',
      artist: 'Artist',
      album: 'Album',
      durationMs: 60000,
      path: '$id.mp3',
      playCount: 0,
      isFavorite: false,
      moodTags: const [],
      addedDate: 0,
    );

void main() {
  test('retains playlist order and appends selected library songs', () {
    final first = _song(1);
    final second = _song(2);
    final third = _song(3);
    final playlist = UserPlaylist(
      id: 1,
      name: 'Playlist',
      createdAt: 0,
      songs: [second, first],
    );

    final selected = songsForPlaylistSelection(
      playlist,
      [third, first, second],
      {1, 2, 3},
    );

    expect(selected.map((song) => song.id), [2, 1, 3]);
  });

  test('removes unchecked existing songs from the result', () {
    final first = _song(1);
    final second = _song(2);
    final playlist = UserPlaylist(
      id: 1,
      name: 'Playlist',
      createdAt: 0,
      songs: [first, second],
    );

    final selected = songsForPlaylistSelection(playlist, [second, first], {2});

    expect(selected.map((song) => song.id), [2]);
  });
}
