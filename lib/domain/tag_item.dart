class TagItem {
  const TagItem({
    required this.id,
    required this.name,
    required this.songCount,
  });

  final int id;
  final String name;
  final int songCount;
}

enum TagError { empty, tooLong, duplicate, missing }

class TagException implements Exception {
  const TagException(this.error);

  final TagError error;
}
