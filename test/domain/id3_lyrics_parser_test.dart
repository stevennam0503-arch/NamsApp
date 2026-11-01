import 'dart:typed_data';

import 'package:eight_d_pulse_player/domain/id3_lyrics_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses ID3 SYLT text with millisecond timestamps', () {
    final payload = <int>[
      0,
      0x65,
      0x6e,
      0x67,
      1,
      1,
      0,
      ...'Hello'.codeUnits,
      0,
      0,
      0,
      3,
      0xe8,
    ];
    final frame = <int>[
      ...'SYLT'.codeUnits,
      0,
      0,
      0,
      payload.length,
      0,
      0,
      ...payload,
    ];
    final tagSize = frame.length;
    final bytes = Uint8List.fromList([
      ...'ID3'.codeUnits,
      3,
      0,
      0,
      (tagSize >> 21) & 0x7f,
      (tagSize >> 14) & 0x7f,
      (tagSize >> 7) & 0x7f,
      tagSize & 0x7f,
      ...frame,
    ]);

    final lines = parseId3SynchronizedLyrics(bytes);

    expect(lines, hasLength(1));
    expect(lines.single.text, 'Hello');
    expect(lines.single.at, const Duration(milliseconds: 1000));
  });

  test('ignores data without an ID3 header', () {
    expect(parseId3SynchronizedLyrics(Uint8List.fromList([1, 2, 3])), isEmpty);
  });
}
