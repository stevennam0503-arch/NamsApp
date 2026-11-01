import 'package:eight_d_pulse_player/domain/lyric_line.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseLrc', () {
    test('parses timestamps, fractions, and sorts lines by time', () {
      final lines = parseLrc('[00:02.5]Late\n[01:03:025]Early\n[00:01]First');

      expect(lines.map((line) => line.text), ['First', 'Late', 'Early']);
      expect(lines[0].at, const Duration(seconds: 1));
      expect(lines[1].at, const Duration(seconds: 2, milliseconds: 500));
      expect(lines[2].at,
          const Duration(minutes: 1, seconds: 3, milliseconds: 25));
    });

    test('supports multiple timestamps and ignores malformed metadata', () {
      final lines =
          parseLrc('[ar:Artist]\n[00:01.20][00:02]Chorus\n[00:60]Bad');

      expect(lines.map((line) => line.text), ['Chorus', 'Chorus']);
      expect(lines.map((line) => line.at), [
        const Duration(seconds: 1, milliseconds: 200),
        const Duration(seconds: 2),
      ]);
    });
  });

  group('activeLyricLineIndex', () {
    final lines = parseLrc('[00:01]First\n[00:03]Middle\n[00:08]Last');

    test('uses binary search semantics at and between timestamps', () {
      expect(activeLyricLineIndex(lines, Duration.zero), 0);
      expect(activeLyricLineIndex(lines, const Duration(seconds: 3)), 1);
      expect(activeLyricLineIndex(lines, const Duration(seconds: 6)), 1);
      expect(activeLyricLineIndex(lines, const Duration(seconds: 9)), 2);
    });

    test('returns no active line for an empty lyric list', () {
      expect(activeLyricLineIndex([], Duration.zero), -1);
    });
  });
}
