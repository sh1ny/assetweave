@TestOn('windows')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/media/media_runtime.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'fixtures/capture_fixture.dart';
import 'fixtures/display_models.dart';

Uint8List mediaFixture(String name) => switch (name) {
  'bounded-sequence-5.png' => testPng(2048, 2048, padding: 17),
  'too-large.png' => testPng(5121, 4096),
  _ => File(p.join('test', 'fixtures', 'media', name)).readAsBytesSync(),
};

const _bounded = [
  'bounded-sequence-0.png',
  'bounded-sequence-1.png',
  'bounded-sequence-2.png',
  'bounded-sequence-3.png',
  'bounded-sequence-4.png',
  'bounded-sequence-5.png',
];

void main() {
  late CaptureFixture f;
  var operation = 0;
  setUp(
    () async => f = await CaptureFixture.open(
      mediaRuntime: MediaRuntime(scheduleDecodeDeadline: (_) => () {}),
    ),
  );

  Future<String> capture(
    List<String> files, {
    List<Uint8List>? data,
    List<String?>? types,
  }) async {
    final sources = [
      for (final (ordinal, name) in files.indexed)
        FileSource(
          f.file('source-$ordinal').path,
          sourceName: name,
          mediaType: types?[ordinal],
        ),
    ];
    for (final (ordinal, source) in sources.indexed) {
      File(source.path)
          .writeAsBytesSync(data?[ordinal] ?? mediaFixture(files[ordinal]));
    }
    return (await f.core.captureFiles(
      f.input(
        operation: ++operation,
        sources: sources,
        kind: files.length == 1 ? 'still' : 'png-sequence',
      ),
    )).artifact!.id;
  }

  test('media magic overrides recorded hints', () async {
    final id = await capture(
      ['by-extension.gif', 'by-type.png', 'irregular-atlas.png'],
      data: [
        mediaFixture('eight-cell-grid.png'),
        mediaFixture('variable-disposal.gif'),
        mediaFixture('irregular-atlas.png'),
      ],
      types: [null, 'image/png', null],
    );
    final description = await f.core.describeMedia(id);
    expect(
      description.members.map(
        (media) => (media.format, media.width, media.height),
      ),
      [
        (MediaFormat.png, 8, 4),
        (MediaFormat.gif, 3, 3),
        (MediaFormat.png, 7, 5),
      ],
    );
    expect(description.members.map((media) => media.reason), [
      null,
      null,
      null,
    ]);
  });

  test('later GIF LZW corruption prevents every preview', () async {
    const name = 'corrupt-later-frame.gif';
    final id = await capture([name]);
    expect(
      (await f.core.describeMedia(id)).members.single.reason,
      MediaReason.invalidImage,
    );
    expect((await f.core.readMediaPreview(id, 0)).bytes, isNull);
    expect(
      (await f.core.readMediaThumbnail(id, maxWidth: 50, maxHeight: 50)).pixels,
      isNull,
    );
    expect((await f.core.readMediaOriginal(id, 0)).bytes, mediaFixture(name));
  });

  test('malformed image data is distinct from opaque content', () async {
    final badCrc = mediaFixture('eight-cell-grid.png');
    badCrc[badCrc.length - 1] ^= 1;
    final png = mediaFixture('eight-cell-grid.png');
    final badZlib = _changeIdat(png, (data) => data..[0] = 0);
    final truncated = _changeIdat(
      png,
      (data) => data.sublist(0, data.length - 1),
    );
    final trailing = _changeIdat(
      png,
      (data) => [...data, 0, ...data.sublist(data.length - 4)],
    );
    final opaque = mediaFixture('opaque-script.html');
    final id = await capture(
      [
        'corrupt.png',
        'crc.png',
        'zlib.png',
        'truncated.png',
        'trailing.png',
        'opaque-script.html',
        'inferred.gif',
      ],
      data: [
        mediaFixture('corrupt.png'),
        badCrc,
        badZlib,
        truncated,
        trailing,
        opaque,
        opaque,
      ],
    );
    expect((await f.core.describeMedia(id)).members.map((m) => m.reason), [
      MediaReason.invalidImage,
      MediaReason.invalidImage,
      MediaReason.invalidImage,
      MediaReason.invalidImage,
      MediaReason.invalidImage,
      MediaReason.unsupported,
      MediaReason.invalidImage,
    ]);
  });

  test('enforces the inclusive axis and frame pixel caps', () async {
    final capped = await capture([_bounded.first]);
    final desc = (await f.core.describeMedia(capped)).members.single;
    expect((desc.width, desc.height, desc.reason), (2048, 2048, null));
    final thumb = await f.core.readMediaThumbnail(
      capped,
      maxWidth: 31,
      maxHeight: 40,
    );
    expect((thumb.pixels?.width, thumb.pixels?.height), (31, 31));
    expect(thumb.pixels?.rgba.length, 31 * 31 * 4);
  });

  test('exposes each structural limit and known dimensions', () async {
    final oldBoundary = await capture(
      ['formerly-large.png'],
      data: [squarePng(2049)],
    );
    expect(
      (await f.core.describeMedia(oldBoundary)).members.single.reason,
      isNull,
    );
    final oversized = await capture(['too-large.png']);
    final thumb = await f.core.readMediaThumbnail(
      oversized,
      maxWidth: 30,
      maxHeight: 30,
    );
    expect(_limit(thumb.member!), (
      MediaReason.decodeLimit,
      MediaLimit.size,
      5121,
      4096,
    ));
    expect(thumb.pixels, isNull);
    const name = 'excess-frames.gif';
    final frames = await capture([name]);
    final gif = (await f.core.describeMedia(frames)).members.single;
    expect(
      (gif.reason, gif.detail),
      (MediaReason.decodeLimit, MediaLimit.frames),
    );
    expect(gif.width, isPositive);
    expect(gif.height, isPositive);
    expect((await f.core.readMediaPreview(frames, 0)).bytes, isNull);
    expect(
      (await f.core.readMediaOriginal(frames, 0)).bytes,
      mediaFixture(name),
    );
  });

  test(
    'Large files: Display a full-size still and bound the next member',
    () async {
      final id = await capture(
        ['first.png', 'second.png'],
        data: [testPng(5472, 3072), testPng(5472, 3072, padding: 1)],
      );
      final members = (await f.core.describeMedia(id)).members;
      expect(members.first.reason, isNull);
      expect(members.last.detail, MediaLimit.aggregate);
      final thumb = await f.core.readMediaThumbnail(
        id,
        maxWidth: 200,
        maxHeight: 200,
      );
      expect(thumb.pixels?.width, 200);
      final frame = await f.core.readMediaFrame(id, members.first);
      expect((frame.pixels?.width, frame.pixels?.height), (5472, 3072));
      final limit = await capture(
        ['limit.png'],
        data: [testPng(5120, 4096, split: 1)],
      );
      expect((await f.core.describeMedia(limit)).members.single.reason, isNull);
      final splitThumb = await f.core.readMediaThumbnail(
        limit,
        maxWidth: 100,
        maxHeight: 100,
      );
      expect((splitThumb.pixels?.width, splitThumb.pixels?.height), (100, 80));
      final over = await capture(['too-large.png']);
      expect(
        (await f.core.describeMedia(over)).members.single.detail,
        MediaLimit.size,
      );
    },
    timeout: captureHangGuard,
  );

  test('charges every GIF frame at logical screen size', () async {
    final id = await capture(
      ['large.gif'],
      data: [_gif(width: 2048, height: 2048, frames: 5)],
    );
    expect(_limit((await f.core.describeMedia(id)).members.single), (
      MediaReason.decodeLimit,
      MediaLimit.aggregate,
      2048,
      2048,
    ));
  });

  test('describes a bounded sequence in capture order', () async {
    final id = await capture(_bounded);
    final result = await f.core.describeMedia(id);
    expect(result.integrity, MediaIntegrity.verified);
    expect(result.members.map((m) => m.member.sourceName), _bounded);
    expect(
      result.members.take(5).map((m) => m.reason),
      List<MediaReason?>.filled(5, null),
    );
    expect(_limit(result.members.last), (
      MediaReason.decodeLimit,
      MediaLimit.aggregate,
      2048,
      2048,
    ));
    expect(result.playback, MediaPlayback.unconfigured);
  });

  test(
    'stored damage overrides cached decode and refuses all described previews',
    () async {
      final id = await capture(['sequence-0.png', 'sequence-1.png']);
      expect((await f.core.describeMedia(id)).members.map((m) => m.reason), [
        null,
        null,
      ]);
      f.published(id, '0001.bin').writeAsStringSync('changed');
      final damaged = await f.core.describeMedia(id);
      expect(damaged.integrity, MediaIntegrity.unavailable);
      expect(
        damaged.members.map((m) => m.reason),
        List.filled(2, MediaReason.missingOrCorrupt),
      );
    },
  );

  test(
    'reports timing availability only for eligible GIF ordinal zero',
    () async {
      for (final (files, timing) in [
        (['variable-disposal.gif'], MediaPlayback.encoded),
        (['zero-delay.gif'], MediaPlayback.unconfigured),
        (['missing-delay.gif'], MediaPlayback.unconfigured),
        (
          ['sequence-0.png', 'variable-disposal.gif'],
          MediaPlayback.unconfigured,
        ),
      ]) {
        final result = await f.core.describeMedia(await capture(files));
        expect(result.playback, timing, reason: '$files');
        final last = result.members.last;
        expect(last.frameCount, 3, reason: '$files');
        expect(
          last.toJson().keys,
          isNot(contains(anyOf('durationsMs', 'fps'))),
        );
      }
    },
  );

  test('thumbnail advances past a permanent refusal', () async {
    final id = await capture(['opaque-script.html', 'sequence-2.png']);
    final thumb = await f.core.readMediaThumbnail(
      id,
      maxWidth: 20,
      maxHeight: 20,
    );
    expect(thumb.member?.member.ordinal, 1);
    expect(thumb.member?.reason, isNull);
    expect((thumb.pixels?.width, thumb.pixels?.height), (2, 2));
  });

  test(
    'thumbnail has no pixels after the sole eligible member is corrupted',
    () async {
      final id = await capture([
        'opaque-script.html',
        'sequence-0.png',
        'sequence-1.png',
      ]);
      f.published(id, '0002.bin').writeAsStringSync('corrupt');
      Future<ArtworkFrame> thumbnail() =>
          f.core.readMediaThumbnail(id, maxWidth: 20, maxHeight: 20);
      final eligible = await thumbnail();
      expect(eligible.member?.member.ordinal, 1);
      expect(eligible.pixels, isNotNull);

      final member = f.published(id, '0001.bin');
      final bytes = member.readAsBytesSync();
      bytes[0] ^= 1;
      member.writeAsBytesSync(bytes);
      expect((await thumbnail()).pixels, isNull);
    },
  );

  test(
    'thumbnail verifies only the descriptor and attempted members',
    () async {
      final id = await capture(_bounded);
      for (var ordinal = 0; ordinal < 4; ordinal++) {
        f.published(id, '000$ordinal.bin').deleteSync();
      }
      final thumb = await f.core.readMediaThumbnail(
        id,
        maxWidth: 20,
        maxHeight: 20,
      );
      expect(thumb.member?.member.ordinal, 4);
      expect(thumb.pixels, isNotNull);
      expect(
        (await f.core.readMediaPreview(id, 4)).member.reason,
        MediaReason.missingOrCorrupt,
      );
      f.published(id, 'manifest.json').writeAsStringSync('{}');
      final changed = await f.core.readMediaThumbnail(
        id,
        maxWidth: 20,
        maxHeight: 20,
      );
      expect(changed.member?.reason, MediaReason.missingOrCorrupt);
      expect(changed.pixels, isNull);
    },
  );

  test('serves the exact eligible PNG and GIF bytes', () async {
    for (final (name, type) in [
      ('sequence-0.png', 'image/png'),
      ('variable-disposal.gif', 'image/gif'),
    ]) {
      final id = await capture([name]);
      final preview = await f.core.readMediaPreview(id, 0);
      final original = await f.core.readMediaOriginal(id, 0);
      expect(preview.member.format?.mediaType, type);
      expect(preview.bytes, mediaFixture(name));
      expect(preview.bytes, original.bytes);
      expect(original.member.sha256, preview.member.member.sha256);
    }
  });

  test(
    'renders GIF frame zero at its offset on a transparent logical screen',
    () async {
      final id = await capture(['offset.gif'], data: [_gif(frames: 2)]);
      final description = await f.core.describeMedia(id);
      final still = await f.core.readMediaFrame(id, description.members.single);
      expect(still.member?.frameCount, 2);
      expect((still.pixels?.width, still.pixels?.height), (4, 3));
      final pixels = still.pixels!.rgba;
      List<int> at(int x, int y) =>
          pixels.sublist(4 * (y * 4 + x), 4 * (y * 4 + x + 1));
      expect(at(0, 0), [0, 0, 0, 0]);
      expect(at(1, 1), [255, 0, 0, 255]);
      expect(at(2, 1), [0, 0, 0, 0]);
      expect(at(3, 2), [0, 0, 0, 0]);
    },
  );

  test('keeps opaque invalid and oversized originals exact', () async {
    for (final (name, reason) in [
      ('opaque-script.html', MediaReason.unsupported),
      ('corrupt.png', MediaReason.invalidImage),
      ('too-large.png', MediaReason.decodeLimit),
    ]) {
      final id = await capture([name]);
      final preview = await f.core.readMediaPreview(id, 0);
      expect(preview.member.reason, reason);
      expect(preview.bytes, isNull);
      expect((await f.core.readMediaOriginal(id, 0)).bytes, mediaFixture(name));
    }
  });

  test('invalid predecessors cost no pixels but damaged stored bytes refuse MCP preview', () async {
    final id = await capture(['corrupt.png', ..._bounded]);
    final eligible = await f.core.readMediaPreview(id, 4);
    expect(eligible.bytes, mediaFixture(_bounded[3]));
    f.published(id, '0003.bin').deleteSync();
    final refused = await f.core.readMediaPreview(id, 1);
    expect(refused.bytes, isNull);
    expect(refused.member.reason, MediaReason.missingOrCorrupt);
    await expectLater(
      f.core.readMediaOriginal(id, 1),
      throwsA(captureError(AssetWeaveErrorCode.contentUnavailable)),
    );
    await expectLater(
      f.core.readMediaPreview(id, 127),
      throwsA(captureError(AssetWeaveErrorCode.notFound)),
    );
  });

  test('verifies the exact member bytes again before display', () async {
    final id = await capture(['sequence-0.png', 'sequence-1.png']);
    final description = await f.core.describeMedia(id);
    f
        .published(id, '0000.bin')
        .writeAsBytesSync(mediaFixture('sequence-1.png'));
    final current = await f.core.readMediaFrame(id, description.members.first);
    expect(current.member?.reason, MediaReason.missingOrCorrupt);
    expect(current.pixels, isNull);
    expect(
      (await f.core.readMediaFrame(id, description.members.last)).pixels,
      isNotNull,
    );
  });
}

(MediaReason?, MediaLimit?, int?, int?) _limit(MemberMedia media) =>
    (media.reason, media.detail, media.width, media.height);

// A GIF with red and transparent pixels in an offset 2×1 rectangle, a green
// global background, and different colours in later frames. Emit a clear
// code before each pixel to keep every LZW code three bits wide.
Uint8List _gif({int width = 4, int height = 3, required int frames}) {
  return Uint8List.fromList([
    ...'GIF89a'.codeUnits,
    width & 255,
    width >> 8,
    height & 255,
    height >> 8,
    0x80,
    1,
    0,
    255,
    0,
    0,
    0,
    255,
    0,
    for (var frame = 0; frame < frames; frame++) ...[
      0x21,
      0xf9,
      4,
      frame == 0 ? 1 : 0,
      1,
      0,
      1,
      0,
      0x2c,
      1,
      0,
      1,
      0,
      2,
      0,
      1,
      0,
      0,
      2,
      2,
      frame == 0 ? 4 : 12,
      0x53,
      0,
    ],
    0x3b,
  ]);
}

Uint8List _changeIdat(Uint8List png, List<int> Function(Uint8List) change) {
  final view = ByteData.sublistView(png);
  for (var offset = 8; offset < png.length;) {
    final length = view.getUint32(offset);
    final end = offset + 8 + length;
    if (view.getUint32(offset + 4) == 0x49444154) {
      final data = change(png.sublist(offset + 8, end));
      final changedEnd = offset + 8 + data.length;
      final result = Uint8List(png.length + data.length - length)
        ..setRange(0, offset + 8, png)
        ..setRange(offset + 8, changedEnd, data)
        ..setRange(
          changedEnd + 4,
          png.length + data.length - length,
          png,
          end + 4,
        );
      var crc = 0xffffffff;
      for (var i = offset + 4; i < changedEnd; i++) {
        crc ^= result[i];
        for (var bit = 0; bit < 8; bit++) {
          crc = (crc >> 1) ^ ((crc & 1) == 1 ? 0xedb88320 : 0);
        }
      }
      ByteData.sublistView(result)
        ..setUint32(offset, data.length)
        ..setUint32(changedEnd, crc ^ 0xffffffff);
      return result;
    }
    offset = end + 4;
  }
  throw StateError('PNG fixture has no IDAT');
}
