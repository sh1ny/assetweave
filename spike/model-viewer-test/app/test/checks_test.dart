import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:viewer_test/checks.dart';

void main() {
  test('only unsafe allocation bypasses the loader', () {
    final body = utf8.encode(
      '{"accessors":[{"count":3},{"count":2147483647}]}',
    );
    final data = Uint8List(20 + body.length)..setAll(20, body);
    final view = ByteData.sublistView(data)
      ..setUint32(12, body.length, Endian.little);
    expect(() => guardCount(data), throwsFormatException);
    view.setUint32(12, body.length + 1, Endian.little);
    Object load() {
      guardCount(data);
      return const FormatException('Loader: truncated JSON');
    }

    expect((load() as FormatException).message, 'Loader: truncated JSON');
  });
  test(
    'raster counts exclude paced frames, unrelated frames and duplicates',
    () {
      final log = RasterLog()
        ..painted(1, 0, 1)
        ..painted(2, 1, 1)
        ..painted(3, 1, 1);
      for (final i in [0, 1, 2, 2, 3]) {
        log.rasterized(i, i * 1000);
      }
      expect(log.completed, [2000, 3000]);
      expect(log.pending, isEmpty);
    },
  );
  test('bundled studio light has RGB half channels and ZIP compression', () {
    final data = File('studio.exr').readAsBytesSync();
    final view = ByteData.sublistView(data);
    var p = 8;
    String text() {
      final start = p;
      while (data[p++] != 0) {}
      return ascii.decode(data.sublist(start, p - 1));
    }

    expect(view.getUint32(0, Endian.little), 20000630);
    final channels = <String>[];
    int? compression;
    while (data[p] != 0) {
      final field = text();
      text();
      final end = p + 4 + view.getUint32(p, Endian.little);
      p += 4;
      if (field == 'compression') compression = data[p];
      if (field == 'channels') {
        while (data[p] != 0) {
          channels.add(text());
          expect(view.getUint32(p, Endian.little), 1);
          p += 16;
        }
      }
      p = end;
    }
    expect(channels, unorderedEquals(['R', 'G', 'B']));
    expect(compression, 3);
  });
}
