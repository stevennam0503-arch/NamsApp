import 'song.dart';

class UserPlaylist {
  const UserPlaylist({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.songs,
  });

  final int id;
  final String name;
  final int createdAt;
  final List<Song> songs;
}

List<Song> songsForPlaylistSelection(
  UserPlaylist playlist,
  List<Song> librarySongs,
  Set<int> selectedSongIds,
) {
  final retained = playlist.songs
      .where((song) => selectedSongIds.contains(song.id))
      .toList();
  final retainedIds = retained.map((song) => song.id).toSet();
  final additions = librarySongs.where((song) =>
      selectedSongIds.contains(song.id) && !retainedIds.contains(song.id));
  return [...retained, ...additions];
}
