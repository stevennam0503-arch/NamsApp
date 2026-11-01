import 'dart:convert';
import 'dart:typed_data';

import 'lyric_line.dart';

List<LyricLine> parseId3SynchronizedLyrics(Uint8List bytes) {
  if (bytes.length < 10 ||
      bytes[0] != 0x49 ||
      bytes[1] != 0x44 ||
      bytes[2] != 0x33) {
    return const [];
  }
  final version = bytes[3];
  if (version < 2 || version > 4) return const [];
  var offset = 10;
  final tagEnd = 10 + _synchsafe(bytes, 6);
  final lines = <LyricLine>[];
  while (offset < tagEnd && offset < bytes.length) {
    final headerLength = version == 2 ? 6 : 10;
    if (offset + headerLength > tagEnd) break;
    final idLength = version == 2 ? 3 : 4;
    final frameId = ascii.decode(bytes.sublist(offset, offset + idLength));
    if (frameId.trim().isEmpty) break;
    final frameSize = version == 2
        ? _uint24(bytes, offset + 3)
        : version == 4
            ? _synchsafe(bytes, offset + 4)
            : _uint32(bytes, offset + 4);
    final payloadStart = offset + headerLength;
    final payloadEnd = payloadStart + frameSize;
    if (payloadEnd > tagEnd || payloadEnd > bytes.length) break;
    if (frameId == 'SYLT' || frameId == 'SLT') {
      lines.addAll(_parseSynchronizedFrame(
        bytes.sublist(payloadStart, payloadEnd),
      ));
    }
    offset = payloadEnd;
  }
  lines.sort((a, b) => a.at.compareTo(b.at));
  return List.unmodifiable(lines);
}

List<LyricLine> _parseSynchronizedFrame(Uint8List frame) {
  if (frame.length < 6) return const [];
  final encoding = frame[0];
  final timestampFormat = frame[4];
  if (timestampFormat != 1) return const [];
  final width = encoding == 1 || encoding == 2 ? 2 : 1;
  final terminator = _findTerminator(frame, 6, width);
  if (terminator < 0) return const [];
  var cursor = terminator + width;
  final lines = <LyricLine>[];
  while (cursor < frame.length) {
    final textEnd = _findTerminator(frame, cursor, width);
    if (textEnd < 0 || textEnd + width + 4 > frame.length) break;
    final text = _decode(frame.sublist(cursor, textEnd), encoding).trim();
    cursor = textEnd + width;
    final milliseconds = _uint32(frame, cursor);
    cursor += 4;
    if (text.isNotEmpty) {
      lines.add(LyricLine(Duration(milliseconds: milliseconds), text));
    }
  }
  return lines;
}

int _findTerminator(Uint8List bytes, int start, int width) {
  for (var index = start; index + width <= bytes.length; index += width) {
    if (bytes[index] == 0 && (width == 1 || (bytes[index + 1] == 0))) {
      return index;
    }
  }
  return -1;
}

String _decode(List<int> bytes, int encoding) {
  switch (encoding) {
    case 0:
      return latin1.decode(bytes);
    case 1:
      final hasBom = bytes.length >= 2 &&
          ((bytes[0] == 0xff && bytes[1] == 0xfe) ||
              (bytes[0] == 0xfe && bytes[1] == 0xff));
      return _decodeUtf16(
        hasBom ? bytes.sublist(2) : bytes,
        bytes.length >= 2 && bytes[0] == 0xfe ? Endian.big : Endian.little,
      );
    case 2:
      return _decodeUtf16(bytes, Endian.big);
    case 3:
      return utf8.decode(bytes, allowMalformed: true);
    default:
      return '';
  }
}

String _decodeUtf16(List<int> bytes, Endian endian) {
  final units = <int>[];
  for (var index = 0; index + 1 < bytes.length; index += 2) {
    units.add(endian == Endian.big
        ? (bytes[index] << 8) | bytes[index + 1]
        : bytes[index] | (bytes[index + 1] << 8));
  }
  return String.fromCharCodes(units);
}

int _synchsafe(List<int> bytes, int offset) =>
    (bytes[offset] << 21) |
    (bytes[offset + 1] << 14) |
    (bytes[offset + 2] << 7) |
    bytes[offset + 3];

int _uint24(List<int> bytes, int offset) =>
    (bytes[offset] << 16) | (bytes[offset + 1] << 8) | bytes[offset + 2];

int _uint32(List<int> bytes, int offset) =>
    (bytes[offset] << 24) |
    (bytes[offset + 1] << 16) |
    (bytes[offset + 2] << 8) |
    bytes[offset + 3];
