import 'song.dart';

class ScanResult {
  const ScanResult({required this.songs, required this.errors});

  final List<Song> songs;
  final List<String> errors;
}
