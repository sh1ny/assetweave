@TestOn('windows')
library;

import 'dart:isolate';
import 'dart:typed_data';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/media/media_runtime.dart';
import 'package:test/test.dart';

import 'fixtures/capture_fixture.dart';
import 'fixtures/display_models.dart';
import 'fixtures/glb.dart';

void main() {
  late CaptureFixture f;
  var operation = 0;
  var expire = false;
  setUp(() async {
    expire = false;
    f = await CaptureFixture.open(
      mediaRuntime: MediaRuntime(
        scheduleDecodeDeadline: (fire) {
          if (expire) Future.microtask(fire);
          return () {};
        },
      ),
    );
  });
  Future<String> capture(Uint8List bytes) async {
    final source = f.file('source.glb')..writeAsBytesSync(bytes);
    final result = await f.core.captureFiles(
      f.input(operation: ++operation, sources: [FileSource(source.path)]),
    );
    return result.artifact!.id;
  }

  Future<ModelDisplay> read(String id) => f.core.readModelForViewer(id);

  Future<void> refuse(Uint8List bytes, String reason) async {
    final id = await capture(bytes);
    final result = await read(id);
    expect(result.reason?.name, reason);
    expect(result.bytes, isNull);
    expect((await f.core.readMediaOriginal(id, 0)).bytes, bytes);
  }

  test('refuses animated, conflicting and mislabelled embedded pictures', () {
    ModelRefusal? check(String type, List<int> bytes) {
      final model = propModel();
      final images = model.fields['images']! as List;
      images[0] = {
        'mimeType': 'image/$type',
        'bufferView': model.view(Uint8List.fromList(bytes)),
      };
      return checkModelDisplay(model.build()).reason;
    }

    final png = squarePng(1).take(33).toList();
    expect(check('png', png), isNull);
    for (final tag in ['acTL', 'IHDR']) {
      expect(
        check('png', [...png, 0, 0, 0, 0, ...tag.codeUnits, 0, 0, 0, 0]),
        ModelRefusal.unsupported,
        reason: tag,
      );
    }
    expect(check('jpeg', png), ModelRefusal.unsupported);

    const sof = [255, 192, 0, 11, 8, 0, 1, 0, 1, 1, 1, 17, 0];
    expect(check('jpeg', [255, 216, ...sof]), isNull);
    expect(check('jpeg', [255, 216, ...sof, ...sof]), ModelRefusal.unsupported);

    List<int> webp({int flags = 0, int widthMinusOne = 0}) => [
      ...'RIFF'.codeUnits,
      36,
      0,
      0,
      0,
      ...'WEBPVP8X'.codeUnits,
      10,
      0,
      0,
      0,
      flags,
      0,
      0,
      0,
      widthMinusOne,
      0,
      0,
      0,
      0,
      0,
      ...'VP8L'.codeUnits,
      5,
      0,
      0,
      0,
      47,
      0,
      0,
      0,
      0,
      0,
    ];
    expect(check('webp', webp()), isNull);
    expect(check('webp', webp(flags: 2)), ModelRefusal.unsupported);
    expect(check('webp', webp(widthMinusOne: 1)), ModelRefusal.unsupported);
  });

  test('checks effective morph weights on every included placement', () {
    bool blocked({
      int meshWeight = 0,
      int? override,
      String? second,
      bool plain = false,
    }) {
      final model = ModelFixture();
      final pos = model.accessor(
        Float32List.fromList([0, 0, 0, 1, 0, 0, 0, 1, 0]),
        'VEC3',
        3,
        extra: {
          'min': [0, 0, 0],
          'max': [1, 1, 0],
        },
      );
      final joints = model.accessor(Uint8List(12), 'VEC4', 3, component: 5121);
      final weights = model.accessor(
        Float32List.fromList([1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0]),
        'VEC4',
        3,
      );
      model.fields.addAll({
        'scenes': [
          {
            'nodes': [0, 1, if (second != null) 2],
          },
        ],
        'nodes': [
          {
            'mesh': 0,
            'skin': 0,
            if (override != null) 'weights': [override],
          },
          <String, Object?>{},
          if (second != null) {'name': second, 'mesh': plain ? 1 : 0},
        ],
        'skins': [
          {
            'joints': [1],
          },
        ],
        'meshes': [
          {
            'weights': [meshWeight],
            'primitives': [
              {
                'attributes': {
                  'POSITION': pos,
                  'JOINTS_0': joints,
                  'WEIGHTS_0': weights,
                },
                'targets': [
                  {'POSITION': pos},
                ],
              },
            ],
          },
          if (plain)
            {
              'primitives': [
                {
                  'attributes': {'POSITION': pos},
                },
              ],
            },
        ],
      });
      final checked = checkModelDisplay(model.build());
      expect(checked.reason, isNull);
      return checked.unsafeMorph;
    }

    expect(blocked(meshWeight: 1, override: 0), isFalse);
    expect(blocked(override: 1), isTrue);
    expect(blocked(meshWeight: 1), isTrue);
    expect(blocked(second: 'shared'), isTrue);
    expect(blocked(second: 'LOD1_head'), isFalse);
    expect(blocked(second: 'UCX_head'), isFalse);
    expect(blocked(second: 'tool', plain: true), isFalse);
  });

  test('sends the checked buffer without changing description', () async {
    final bytes = propModel().build();
    final id = await capture(bytes);
    final before = (await f.core.describeMedia(id)).members.single.toJson();
    final result = await read(id);
    expect(result.reason, isNull);
    expect(result.bytes!.materialize().asUint8List(), bytes);
    expect(result.textureImages, [0, 1, 2, 3]);
    expect(result.included, [0]);
    expect((await f.core.describeMedia(id)).members.single.toJson(), before);
    final facts = (before['model']! as Json)['facts']! as Json;
    expect(facts['sizeMetres'], {'width': 1, 'height': 1, 'depth': 0});
    expect(facts['extensions'], hasLength(2));
    expect((await f.core.readMediaPreview(id, 0)).bytes, isNull);
  });
  test('refuses replacement before read and never reopens a path', () async {
    final bytes = propModel().build();
    final id = await capture(bytes);
    expect(
      (await f.core.describeMedia(id)).members.single.model!['status'],
      'ready',
    );
    final held = await read(id);
    final other = Uint8List.fromList(bytes)..last ^= 1;
    f.published(id).writeAsBytesSync(other);
    final damaged = await read(id);
    expect(damaged.reason, ModelRefusal.damaged);
    expect(damaged.bytes, isNull);
    expect(held.bytes!.materialize().asUint8List(), bytes);
  });
  test('rejects bad chunks and expanded work before import', () async {
    final valid = propModel().build();
    final lateChunk = Uint8List(valid.length + 8)..setAll(0, valid);
    ByteData.sublistView(lateChunk)
      ..setUint32(8, lateChunk.length, Endian.little)
      ..setUint32(valid.length, 4, Endian.little);
    await refuse(lateChunk, 'unreadable');
    await refuse(propModel(flat: true).build(), 'unsupported');
    final unused = propModel();
    unused.fields['meshes'] = [
      ...(unused.fields['meshes']! as List<Object?>),
      {
        'primitives': [
          {
            'attributes': {'POSITION': 999999},
          },
        ],
      },
    ];
    await refuse(unused.build(), 'unsupported');
    final excessive = propModel();
    addPictures(excessive, [...List.filled(10, 4096), 8]);
    await refuse(excessive.build(), 'limit');
    expire = true;
    await refuse(valid, 'timeout');
  });
  test('accepts shared textures and overlapping clip samples', () async {
    final model = guardModel();
    final result = await read(await capture(model.build()));
    expect(result.reason, isNull);
    expect(result.bytes, isA<TransferableTypedData>());
    expect(result.included, [64, 65, 66, 67]);
    expect(result.textureImages, hasLength(20));
    final textures = model.fields['textures']! as List<Object?>;
    textures.addAll(List<Map<String, int>>.filled(7, {'source': 0}));
    await refuse(model.build(), 'limit');
    textures.removeRange(20, textures.length);
    final first = (model.fields['meshes']! as List<Object?>).first! as Json;
    final primitive = (first['primitives']! as List<Object?>).single! as Json;
    final attributes = primitive['attributes']! as Json;
    attributes['JOINTS_1'] = attributes['JOINTS_0']!;
    attributes['WEIGHTS_1'] = attributes['WEIGHTS_0']!;
    await refuse(model.build(), 'unsupported');
    attributes
      ..remove('JOINTS_1')
      ..remove('WEIGHTS_1');
    model.accessors[2]['count'] = 2;
    await refuse(model.build(), 'unsupported');
  });
  test(
    'rejects URI buffers, data images, compressed and superseding sources',
    () async {
      final uri = propModel();
      uri.fields['buffers'] = [
        {'byteLength': 16, 'uri': 'file:///unavailable.bin'},
      ];
      await refuse(uri.build(), 'unreadable');
      final data = propModel();
      data.fields['images'] = [
        for (var i = 0; i < 4; i++) {'uri': 'data:image/png;base64,AAAA'},
      ];
      await refuse(data.build(), 'unsupported');
      for (final extension in ['KHR_texture_basisu', 'EXT_texture_webp']) {
        final model = propModel();
        model.fields['textures'] = [
          <String, Object?>{
            'source': 0,
            'extensions': {
              extension: {'source': 9999},
            },
          },
          for (var i = 1; i < 4; i++) {'source': i},
        ];
        await refuse(model.build(), 'unsupported');
      }
      final compressed = propModel();
      compressed.views.first['extensions'] = {
        'EXT_meshopt_compression': {'count': 0xffffffff},
      };
      await refuse(compressed.build(), 'unsupported');
      final external = propModel();
      external.fields['images'] = [
        for (var i = 0; i < 4; i++) {'uri': 'https://example.invalid/$i.png'},
      ];
      expect((await read(await capture(external.build()))).reason, isNull);
    },
  );
  test(
    'counts depth, vertices, indices and pixels at the cap and beyond',
    () async {
      ModelFixture chain(int depth) {
        final model = propModel();
        model.fields['nodes'] = [
          for (var i = 1; i < depth; i++)
            {
              'children': [i],
            },
          {'mesh': 0},
        ];
        return model;
      }

      expect((await read(await capture(chain(64).build()))).reason, isNull);
      await refuse(chain(65).build(), 'limit');
      final max = propModel(vertices: 512000, triangles: 500000);
      addPictures(max, List.filled(10, 4096));
      expect((await read(await capture(max.build()))).reason, isNull);
      await refuse(propModel(vertices: 512001).build(), 'limit');
      await refuse(propModel(triangles: 500001).build(), 'limit');
      final big = propModel();
      addPictures(big, [4097, 8, 8, 8]);
      await refuse(big.build(), 'limit');
    },
    timeout: captureHangGuard,
  );
  test(
    'refuses embedded light sources and dangling variant materials',
    () async {
      final lit = propModel();
      lit.fields['extensions'] = {
        'EXT_lights_image_based': {
          'lights': [<String, Object?>{}],
        },
      };
      lit.fields['scenes'] = [
        {
          'nodes': [0],
          'extensions': {
            'EXT_lights_image_based': {'light': 0},
          },
        },
      ];
      await refuse(lit.build(), 'unsupported');
      final bad = propModel();
      final mesh = (bad.fields['meshes']! as List<Object?>).single! as Json;
      final primitive = (mesh['primitives']! as List<Object?>).single! as Json;
      primitive['extensions'] = {
        'KHR_materials_variants': {
          'mappings': [
            {
              'material': 99,
              'variants': [0],
            },
          ],
        },
      };
      await refuse(bad.build(), 'unsupported');
    },
  );
  test(
    'uses child order and node indices, not mesh names or filtered parents',
    () async {
      final model = propModel();
      model.fields['nodes'] = [
        {
          'name': 'UCX_Box',
          'mesh': 0,
          'children': [2, 1],
        },
        {'name': 'same', 'mesh': 0},
        {'name': 'same', 'mesh': 0},
      ];
      final result = await read(await capture(model.build()));
      expect(result.included, [1, 2]);
      expect(result.children, [
        [2, 1],
        <int>[],
        <int>[],
      ]);
      expect(result.roots, [0]);
      final cleared = <int>[];
      void apply(List<int> roots) => result.applyPlacements<int>(
        roots,
        childrenOf: (id) => id == 0 ? [2, 1] : const [],
        primitivesOf: (_) => 1,
        clearMesh: cleared.add,
      );
      apply([0]);
      expect(cleared, [0]);
      expect(() => apply([1]), throwsFormatException);
      expect(() => apply([0, 2]), throwsFormatException);
      model.fields['nodes'] = [
        {
          'mesh': 0,
          'extensions': {'EXT_mesh_gpu_instancing': <String, Object?>{}},
        },
      ];
      await refuse(model.build(), 'unsupported');
      for (final mode in [5, 6]) {
        final strip = propModel();
        final mesh = (strip.fields['meshes']! as List<Object?>).first! as Json;
        ((mesh['primitives']! as List<Object?>).single! as Json)['mode'] = mode;
        await refuse(strip.build(), 'unsupported');
      }
    },
  );
}
