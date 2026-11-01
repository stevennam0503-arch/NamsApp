class LyricLine {
  const LyricLine(this.at, this.text);

  final Duration at;
  final String text;
}

int activeLyricLineIndex(List<LyricLine> lines, Duration position) {
  if (lines.isEmpty) return -1;
  var low = 0;
  var high = lines.length;
  while (low < high) {
    final middle = low + (high - low) ~/ 2;
    if (lines[middle].at <= position) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  return low == 0 ? 0 : low - 1;
}

List<LyricLine> parseLrc(String content) {
  final pattern = RegExp(r'\[(\d+):(\d{2})(?:[.:](\d{1,3}))?\]');
  final lines = <LyricLine>[];
  for (final sourceLine in content.split(RegExp(r'\r?\n'))) {
    final matches = pattern.allMatches(sourceLine).toList(growable: false);
    final text =
        matches.isEmpty ? '' : sourceLine.substring(matches.last.end).trim();
    for (final match in matches) {
      final minutes = int.parse(match.group(1)!);
      final seconds = int.parse(match.group(2)!);
      if (seconds >= 60) continue;
      final fraction = match.group(3) ?? '0';
      final milliseconds = int.parse(fraction.padRight(3, '0').substring(0, 3));
      lines.add(
        LyricLine(
          Duration(
              minutes: minutes, seconds: seconds, milliseconds: milliseconds),
          text,
        ),
      );
    }
  }
  lines.sort((a, b) => a.at.compareTo(b.at));
  return List.unmodifiable(lines);
}
