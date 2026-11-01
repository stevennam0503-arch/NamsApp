import 'dart:typed_data';
import 'dart:async';

import 'package:eight_d_pulse_player/data/artwork_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keeps recently used thumbnails within the memory limit', () {
    final cache = ArtworkThumbnailCache(maximumBytes: 5);
    final first = Uint8List.fromList([1, 2]);
    final second = Uint8List.fromList([3, 4]);
    final third = Uint8List.fromList([5, 6, 7]);

    cache.put('first', first);
    cache.put('second', second);
    expect(cache.get('first'), same(first));
    cache.put('third', third);

    expect(cache.cachedBytes, 5);
    expect(cache.get('first'), same(first));
    expect(cache.get('second'), isNull);
    expect(cache.get('third'), same(third));
  });

  test('does not retain a thumbnail larger than the memory budget', () {
    final cache = ArtworkThumbnailCache(maximumBytes: 2);

    cache.put('large', Uint8List.fromList([1, 2, 3]));

    expect(cache.get('large'), isNull);
    expect(cache.cachedBytes, 0);
  });

  test('limits concurrent artwork decodes', () async {
    final limiter = ArtworkDecodeLimiter(maximumConcurrent: 2);
    final completers = <Completer<void>>[];
    var active = 0;
    var maximumActive = 0;
    Future<void> decode() async {
      active++;
      if (active > maximumActive) maximumActive = active;
      final completer = Completer<void>();
      completers.add(completer);
      await completer.future;
      active--;
    }

    final first = limiter.withPermit(decode);
    final second = limiter.withPermit(decode);
    final third = limiter.withPermit(decode);
    await Future<void>.delayed(Duration.zero);
    expect(completers, hasLength(2));
    expect(maximumActive, 2);

    completers[0].complete();
    await Future<void>.delayed(Duration.zero);
    expect(completers, hasLength(3));
    completers[1].complete();
    completers[2].complete();
    await Future.wait([first, second, third]);
    expect(active, 0);
    expect(maximumActive, 2);
  });
}
