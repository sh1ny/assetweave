@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/media/media_runtime.dart';
import 'package:test/test.dart';

import 'fixtures/capture_fixture.dart';
import 'fixtures/export_fixture.dart' show ExportFixture;
import 'fixtures/glb.dart';
import 'media_test.dart' show mediaFixture;

int _items(Object? value) => switch (value) {
  Json map => 1 + map.length + map.values.fold<int>(0, (n, v) => n + _items(v)),
  List<Object?> list => 1 + list.fold<int>(0, (n, v) => n + _items(v)),
  _ => 1,
};

void main() {
  final character = animatedCharacter();
  test('GLB fixture fits the character budgets', () {
    final length = ByteData.sublistView(character).getUint32(12, Endian.little);
    final document = jsonDecode(
      utf8.decode(Uint8List.sublistView(character, 20, 20 + length)),
    ) as Json;
    final clips = document['animations']! as List<Object?>;
    expect(clips, hasLength(42));
    final outputs = <Object?>{};
    for (final clip in clips.cast<Json>()) {
      expect(clip['channels'], hasLength(192));
      for (final sampler in (clip['samplers']! as List<Object?>).cast<Json>()) {
        expect(sampler['input'], 3);
        outputs.add(sampler['output']);
      }
    }
    expect(outputs, hasLength(8064));
    expect(document['accessors'], hasLength(8068));
    expect(document['bufferViews'], hasLength(8068));
    expect(document['nodes'], hasLength(65));
    expect(character.length, lessThanOrEqualTo(32 << 20));
    expect(length, lessThanOrEqualTo(4 << 20));
    final count = _items(document);
    expect(count, lessThanOrEqualTo(524288));
    printOnFailure(
      'JSON: $length bytes, $count keys and values, ${character.length} bytes captured',
    );
  });

  late CaptureFixture f;
  var operation = 0;
  var expire = false;
  var starts = 0;
  setUp(() async {
    starts = 0;
    expire = false;
    f = await CaptureFixture.open(
      mediaRuntime: MediaRuntime(
        scheduleDecodeDeadline: (fire) {
          if (expire) Future.microtask(fire);
          return () {};
        },
        startDecode: (request) {
          starts++;
          return MediaRuntime.decodeInIsolate(request);
        },
      ),
    );
  });
  Future<String> capture(
    Uint8List bytes, {
    String name = 'body.GLB',
    String? type,
    bool sequence = false,
  }) async {
    final source = f.file('source')..writeAsBytesSync(bytes);
    final result = await f.core.captureFiles(
      f.input(
        operation: ++operation,
        kind: sequence ? 'png-sequence' : 'opaque',
        sources: [
          FileSource(source.path, sourceName: name, mediaType: type),
          if (sequence)
            FileSource(
              (f.file('second')..writeAsBytesSync(bytes)).path,
              sourceName: 'second.png',
            ),
        ],
      ),
    );
    return result.artifact!.id;
  }

  Future<Json> inspect(Uint8List bytes, {String name = 'body.glb'}) async {
    final id = await capture(bytes, name: name);
    final member = (await f.core.describeMedia(id)).members.single;
    expect(member.reason, MediaReason.unsupported);
    final data = member.toJson();
    expect(data, contains('model'), reason: name);
    return data['model']! as Json;
  }

  test('export writes a model without starting a scan', () async {
    final export = await ExportFixture.open();
    final candidate = await export.artwork(['body.glb'], raw: glb({}));
    final core = await AssetWeave.open(
      export.ref,
      channel: Channel.app,
      clock: () => captureTime,
      mediaRuntime: MediaRuntime(
        startDecode: (request) {
          starts++;
          return MediaRuntime.decodeInIsolate(request);
        },
      ),
    );
    addTearDown(core.close);
    expect(
      (await export.select(candidate, on: core)).export!.status.wireName,
      'written',
    );
    expect(starts, 0);
  });

  Future<Json> facts(Uint8List bytes) async {
    final result = await inspect(bytes);
    expect(result['status'], 'ready');
    return result['facts']! as Json;
  }

  test('GLB: Count instances, not index entries or unused meshes', () async {
    final m = ModelFixture();
    final p = m.accessor(
      Float32List.fromList([0, 0, 0, 0, 0, 1, 0, 0, 0, 1, 1, 1, 0, 0, 1, 1]),
      'VEC3',
      4,
      extra: {'byteOffset': 4},
    );
    m.views[p]['byteStride'] = 16;
    final indices = Uint16List.fromList([0, 1, 2, 2, 3, 0]);
    final index = m.accessor(indices, 'SCALAR', 6, component: 5123);
    final primitive = <String, Object?>{
      'attributes': {'POSITION': p},
      'indices': index,
    };
    m.fields.addAll({
      'extensionsUsed': ['KHR_node_visibility'],
      'scene': 1,
      'scenes': [
        {
          'nodes': [6],
        },
        {
          'nodes': [0, 3, 4, 5],
        },
      ],
      'nodes': <Json>[
        {
          'scale': [2, 3, 4],
          'children': [1, 2],
        },
        {'mesh': 0, 'name': 'LOD0_Box'},
        {
          'mesh': 0,
          'translation': [2, 0, 0],
        },
        {'mesh': 0},
        {
          'mesh': 0,
          'name': 'UCX_Box_01',
          'translation': [100, 0, 0],
        },
        {'mesh': 0, 'name': 'LOD1_Box'},
        {
          'mesh': 1,
          'extensions': {
            'KHR_node_visibility': {'visible': false},
          },
        },
      ],
      'meshes': [
        {
          'primitives': [primitive],
        },
        {
          'primitives': [primitive],
        },
      ],
    });
    final result = await facts(m.build());
    expect(result['triangles'], 6);
    expect(result['vertices'], 12);
    expect(result['sizeMetres'], {'width': 6, 'depth': 4, 'height': 3});
    expect(result['meshes'], hasLength(5));
    final nodes = m.fields['nodes']! as List<Json>;
    expect(result['names'], containsPair('lodGroups', isEmpty));
    nodes[0]['extensions'] = nodes[6]['extensions'];
    final hidden = await facts(m.build());
    expect(hidden['triangles'], isNull);
    expect(hidden['vertices'], isNull);
    expect(hidden['sizeMetres'], isNull);
    nodes[0].remove('extensions');
    nodes[3] = {'mesh': 0, 'name': 'LOD0_Box'};
    expect(
      (await facts(m.build()))['names'],
      containsPair('lodGroups', [
        {'base': 'Box', 'levels': 2},
      ]),
    );
    indices[2] = 4;
    expect((await inspect(m.build()))['status'], 'unreadable');
    indices[2] = 2;
    primitive.remove('indices');
    for (final mode in [0, 1, 2, 3, 5, 6]) {
      primitive['mode'] = mode;
      final data = await facts(m.build());
      expect(data['triangles'], mode >= 5 ? 6 : 0);
      expect(data['vertices'], 12);
    }
    m.views[p]['byteLength'] = 63;
    expect((await inspect(m.build()))['status'], 'unreadable');
  });

  test('GLB: Check rest pose and weights', () async {
    final m = ModelFixture();
    final weights = Uint8List.fromList([
      1,
      1,
      1,
      1,
      255,
      0,
      0,
      0,
      255,
      0,
      0,
      0,
    ]);
    final attributes = {
      'POSITION': m.accessor(
        Float32List.fromList([0, 0, 0, 1, 0, 0, 0, 1, 0]),
        'VEC3',
        3,
      ),
      'JOINTS_0': m.accessor(
        Uint8List.fromList([0, 1, 2, 3, 0, 0, 0, 0, 0, 0, 0, 0]),
        'VEC4',
        3,
        component: 5121,
      ),
      'WEIGHTS_0': m.accessor(
        weights,
        'VEC4',
        3,
        component: 5121,
        extra: {'normalized': true},
      ),
      'JOINTS_1': m.accessor(
        Uint8List.fromList([4, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        'VEC4',
        3,
        component: 5121,
      ),
      'WEIGHTS_1': m.accessor(
        Uint8List.fromList([1, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]),
        'VEC4',
        3,
        component: 5121,
        extra: {'normalized': true},
      ),
    };
    final binds = m.accessor(
      Float32List.fromList([
        for (var i = 0; i < 6; i++) ...[
          1.0,
          0.0,
          0.0,
          0.0,
          0.0,
          1.0,
          0.0,
          0.0,
          0.0,
          0.0,
          1.0,
          0.0,
          i == 5 ? 6.0 : 0.0,
          0.0,
          0.0,
          1.0,
        ],
      ]),
      'MAT4',
      6,
    );
    m.fields.addAll({
      'nodes': [
        {
          'mesh': 0,
          'skin': 0,
          'scale': [9, 9, 9],
        },
        for (var i = 0; i < 6; i++)
          {
            'translation': [i == 5 ? 6 : 0, 0, 0],
          },
      ],
      'skins': [
        {
          'joints': [1, 2, 3, 4, 5, 6],
          'inverseBindMatrices': binds,
        },
      ],
      'meshes': [
        {
          'primitives': [
            {'attributes': attributes},
          ],
        },
      ],
    });
    final result = await facts(m.build());
    expect(result['maxInfluences'], 6);
    expect(result['verticesOverFour'], 1);
    final warnings = (await inspect(m.build()))['warnings']! as List<Object?>;
    expect(warnings.single, containsPair('kind', 'influences'));
    expect(result['sizeMetres'], {'width': 2, 'depth': 0, 'height': 1});
    weights[8] = 0;
    final zero = await facts(m.build());
    expect(zero['sizeMetres'], isNull);
    expect(zero['maxInfluences'], 6);
  });

  test('GLB: Size WebP textures without decoding them', () async {
    final m = ModelFixture();
    final view = m.view(
      Uint8List.fromList([
        ...ascii.encode('RIFF'),
        22,
        0,
        0,
        0,
        ...ascii.encode('WEBPVP8X'),
        10,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        255,
        1,
        0,
        255,
        0,
        0,
      ]),
    );
    m.fields.addAll({
      'extensionsUsed': ['EXT_texture_webp'],
      'extensionsRequired': ['EXT_texture_webp'],
      'images': [
        {'bufferView': view, 'mimeType': 'image/webp'},
      ],
      'textures': [
        {
          'extensions': {
            'EXT_texture_webp': {'source': 0},
          },
        },
      ],
      'materials': [
        {
          'normalTexture': {'index': 0},
          'occlusionTexture': {'index': 0},
        },
      ],
    });
    final result = await facts(m.build());
    expect(result['textures'], [
      {
        'name': 'Texture 1',
        'slots': ['Normal', 'AO'],
        'width': 512,
        'height': 256,
      },
    ]);
  });

  test('GLB: Measure quantized positions', () async {
    for (final quantized in [false, true]) {
      final m = ModelFixture();
      final p = quantized
          ? m.accessor(
              Int16List.fromList([
                0,
                0,
                0,
                0,
                32767,
                0,
                0,
                0,
                0,
                32767,
                32767,
                0,
              ]),
              'VEC3',
              3,
              component: 5122,
              extra: {'normalized': true},
            )
          : m.accessor(
              Float32List.fromList([0, 0, 0, 2, 0, 0, 0, 3, 4]),
              'VEC3',
              3,
            );
      if (quantized) m.views[p]['byteStride'] = 8;
      m.fields.addAll({
        if (quantized) 'extensionsUsed': ['KHR_mesh_quantization'],
        'nodes': [
          {
            'mesh': 0,
            if (quantized) 'scale': [2, 3, 4],
          },
        ],
        'meshes': [
          {
            'primitives': [
              {
                'attributes': {'POSITION': p},
              },
            ],
          },
        ],
      });
      expect((await facts(m.build()))['sizeMetres'], {
        'width': 2,
        'depth': 4,
        'height': 3,
      });
    }
  });

  test('GLB: Never substitute a guess for missing data', () async {
    final m = ModelFixture();
    final position = m.accessor(
      Float32List.fromList([0, 0, 0, 2, 0, 0, 0, 3, 4]),
      'VEC3',
      3,
    );
    final input = m.accessor(
      Float32List.fromList([1, 3.5]),
      'SCALAR',
      2,
      extra: {
        'max': [80],
      },
    );
    final output = m.accessor(Float32List(6), 'VEC3', 2);
    final sparse = m.accessors.length;
    m.accessors.add({
      'type': 'VEC3',
      'count': 3,
      'componentType': 5126,
      'sparse': {
        'count': 1,
        'indices': {'bufferView': m.view(Uint8List(1)), 'componentType': 5121},
        'values': {'bufferView': m.view(Float32List(3))},
      },
    });
    final weights = [0];
    m.fields.addAll({
      'nodes': [
        {'mesh': 0, 'weights': weights},
      ],
      'meshes': [
        {
          'primitives': [
            {
              'attributes': {'POSITION': position},
              'targets': [
                {'POSITION': sparse},
              ],
            },
          ],
        },
      ],
      'images': [
        {'uri': 'https://example.invalid/private.png'},
      ],
      'textures': [
        {'source': 0},
      ],
      'animations': [
        {
          'channels': [
            {
              'sampler': 0,
              'target': {'node': 0, 'path': 'translation'},
            },
          ],
          'samplers': [
            {'input': input, 'output': output},
          ],
        },
      ],
    });
    final result = await facts(m.build());
    expect(result['clips'], [
      {'name': 'Clip 1', 'seconds': 3.5},
    ]);
    expect(result['sizeMetres'], {'width': 2, 'depth': 4, 'height': 3});
    expect(result['textures'], [
      {'name': 'Texture 1', 'slots': <String>[], 'width': null, 'height': null},
    ]);
    weights[0] = 1;
    final unavailable = await facts(m.build());
    expect(unavailable['sizeMetres'], isNull);
    expect(unavailable['triangles'], 1);
    expect(jsonEncode(unavailable), isNot(contains('private.png')));
  });

  test(
    'meshopt placeholder keeps counts without exposing compressed bounds',
    () async {
      final m = ModelFixture();
      final p = m.accessor(Float32List(9), 'VEC3', 3);
      const ext = 'EXT_meshopt_compression';
      m.views.single.addAll({
        'buffer': 1,
        'extensions': {
          ext: {
            'buffer': 0,
            'byteLength': 36,
            'byteStride': 12,
            'count': 3,
            'mode': 'ATTRIBUTES',
          },
        },
      });
      m.fields.addAll({
        'extensionsUsed': [ext],
        'extensionsRequired': [ext],
        'buffers': [
          {'byteLength': 36},
          {
            'byteLength': 36,
            'extensions': {
              ext: {'fallback': true},
            },
          },
        ],
        'nodes': [
          {'mesh': 0},
        ],
        'meshes': [
          {
            'primitives': [
              {
                'attributes': {'POSITION': p},
              },
            ],
          },
        ],
      });
      final result = await facts(m.build());
      expect(result['sizeMetres'], isNull);
      expect(result['triangles'], 1);
      expect(result['vertices'], 3);
    },
  );

  test('GLB: Group names without changing totals', () async {
    final m = ModelFixture();
    final p = m.accessor(Float32List(9), 'VEC3', 3);
    m.fields.addAll({
      'extensionsUsed': ['KHR_materials_dispersion', 'EXT_texture_webp'],
      'extensionsRequired': ['EXT_texture_webp'],
      'meshes': [
        {
          'primitives': [
            {
              'attributes': {'POSITION': p},
            },
          ],
        },
      ],
      'nodes': [
        for (var i = 1; i <= 4; i++) {'mesh': 0, 'name': 'UXC_Box_$i'},
      ],
    });
    final result = await inspect(m.build());
    final warnings = (result['warnings']! as List<Object?>).cast<Json>();
    expect(warnings.map((w) => w['kind']), ['required', 'collision', 'used']);
    expect(
      warnings.first['text'],
      'Unreal 5.9 may refuse this file because it requires EXT_texture_webp. Export the textures as PNG or JPEG.',
    );
    expect(warnings[1]['examples'], ['UXC_Box_1', 'UXC_Box_2', 'UXC_Box_3']);
    expect(warnings[1]['remaining'], 1);
    expect((result['facts']! as Json)['triangles'], 4);
    m.fields['nodes'] = [
      for (final name in [
        'SOCKT_Grip',
        'Box_LOD2',
        'SOCKT_',
        '_LOD2',
        'UXC_',
        'uxc_Box',
        'Box_LOD2_extra',
      ])
        {'name': name, 'mesh': 0},
    ];
    final other = ((await inspect(m.build()))['warnings']! as List<Object?>)
        .cast<Json>();
    expect(other.map((w) => w['kind']), ['required', 'socket', 'lod', 'used']);
    expect(
      other[1]['text'],
      'SOCKT_Grip may not become a socket. Did you mean SOCKET_Grip?',
    );
    expect(
      other[2]['text'],
      'Box_LOD2 may import as a separate mesh. Try LOD2_Box with another level under the same parent.',
    );
  });

  test('only optional anisotropy is excluded from grouped examples', () async {
    final result = await inspect(
      glb({
        'extensionsUsed': [
          'KHR_materials_anisotropy',
          'KHR_materials_dispersion',
          'KHR_materials_Anisotropy',
        ],
      }),
    );
    final warning = (result['warnings']! as List).single as Json;
    expect(warning['examples'], [
      'KHR_materials_dispersion',
      'KHR_materials_Anisotropy',
    ]);
    expect(warning['remaining'], 0);
  });
  test('matches the 19 Unreal 5.9 extension names exactly', () async {
    const listed = [
      'EXT_lights_ies',
      'KHR_draco_mesh_compression',
      'KHR_lights',
      'KHR_lights_punctual',
      'KHR_materials_clearcoat',
      'KHR_materials_emissive_strength',
      'KHR_materials_ior',
      'KHR_materials_iridescence',
      'KHR_materials_pbrSpecularGlossiness',
      'KHR_materials_sheen',
      'KHR_materials_specular',
      'KHR_materials_transmission',
      'KHR_materials_unlit',
      'KHR_materials_variants',
      'KHR_materials_volume',
      'KHR_mesh_quantization',
      'KHR_texture_transform',
      'MSFT_packing_normalRoughnessMetallic',
      'MSFT_packing_occlusionRoughnessMetallic',
    ];
    final result = await inspect(
      glb({
        'extensionsUsed': [...listed, 'KHR_LIGHTS', 'EXT_unknown'],
        'extensionsRequired': [...listed, 'EXT_unknown'],
      }),
    );
    final rows = (result['warnings']! as List<Object?>).cast<Json>();
    expect(rows.map((r) => r['examples']), [
      ['EXT_unknown'],
      ['KHR_LIGHTS'],
    ]);
  });

  test('GLB: Follow the artwork owner', () async {
    final bytes = glb({
      'extensionsUsed': ['EXT_texture_webp'],
      'extensionsRequired': ['EXT_texture_webp'],
    });
    final id = await capture(bytes);
    final project = f.core.createProject(CreateProjectInput(name: 'Other'));
    final asset = f.core.createAsset(
      project.id,
      CreateCatalogInput(name: 'Other'),
    );
    final other = (await f.core.captureFiles(
      f.input(
        operation: ++operation,
        owner: asset,
        sources: [
          FileSource(
            (f.file('copy')..writeAsBytesSync(bytes)).path,
            sourceName: 'copy.glb',
          ),
        ],
      ),
    )).artifact!.id;
    final folder = Directory('${f.root.path}/Godot')..createSync();
    File('${folder.path}/project.godot').writeAsStringSync(
      'config_version=5\n[application]\nconfig/name="Game"\n',
    );
    f.core.saveGameProject(f.asset.projectId, gameFolder: folder.path);
    final godot =
        (await f.core.describeMedia(id)).members.single.toJson()['model']!
            as Json;
    final unlinked =
        (await f.core.describeMedia(other)).members.single.toJson()['model']!
            as Json;
    expect(godot['facts'], unlinked['facts']);
    expect(godot['warnings'], isEmpty);
    expect(unlinked['warnings'], hasLength(1));
    final held = await f.core.describeMedia(other);
    final scans = starts;
    final otherGame = Directory('${f.root.path}/OtherGodot')..createSync();
    File('${folder.path}/project.godot')
        .copySync('${otherGame.path}/project.godot');
    f.core.saveGameProject(project.id, gameFolder: otherGame.path);
    final projected = held.forEngine(f.core.artworkEngine(project.id));
    expect(projected.members.single.model!['warnings'], isEmpty);
    expect(held.members.single.model!['warnings'], hasLength(1));
    expect(starts, scans);
  });

  test('GLB: Describe an old opaque capture', () async {
    final bytes = glb({});
    final id = await capture(bytes);
    final original = await f.core.readMediaOriginal(id, 0);
    expect((await f.core.readMediaPreview(id, 0)).bytes, isNull);
    expect(starts, 0);
    final result = await f.core.describeMedia(id);
    expect(result.integrity, MediaIntegrity.verified);
    expect(result.members.single.member.sha256, original.member.sha256);
    expect(result.members.single.reason, MediaReason.unsupported);
    expect(
      result.members.single.toJson()['model'],
      containsPair('status', 'ready'),
    );
    expect((await f.core.readMediaOriginal(id, 0)).bytes, bytes);
    expect(starts, 1);
  });
  test('GLB: Keep existing image and non-model behaviour', () async {
    final png = mediaFixture('eight-cell-grid.png');
    for (final sequence in [false, true]) {
      final id = await capture(png, sequence: sequence);
      final description = await f.core.describeMedia(id);
      for (final m in description.members) {
        expect(m.format, MediaFormat.png);
        expect(m.toJson(), isNot(contains('model')));
      }
    }
    final hinted = await capture(glb({}), type: 'image/png');
    final member = (await f.core.describeMedia(hinted)).members.single;
    expect(member.reason, MediaReason.invalidImage);
    expect(member.toJson(), isNot(contains('model')));
    for (final name in ['body.bin', '.glb', 'body.glb.bak']) {
      final id = await capture(glb({}), name: name);
      expect(
        (await f.core.describeMedia(id)).members.single.toJson(),
        isNot(contains('model')),
      );
    }
    for (final format in ['fbx', 'blend', 'gltf']) {
      expect(await inspect(glb({}), name: 'body.$format'), {
        'format': format,
        'status': 'unsupported',
      });
    }
  });
  test('GLB: Distinguish invalid data from lost content', () async {
    for (final bytes in [
      glb({})..[12] = 255,
      glb({}, raw: r'{"asset":{"version":"2.0","versi\u006fn":"2.0"}}'),
      glb({
        'nodes': [
          {
            'children': [1],
          },
          {
            'children': [0],
          },
        ],
      }),
      glb({
        'nodes': [
          {'mesh': 1},
        ],
      }),
      glb({
        'buffers': [
          {'byteLength': 4},
        ],
        'bufferViews': [
          {'buffer': 0, 'byteLength': 8},
        ],
      }, bin: Uint8List(4)),
    ]) {
      final id = await capture(bytes);
      final result = await f.core.describeMedia(id);
      expect(result.members.single.toJson()['model'], {
        'format': 'glb',
        'status': 'unreadable',
      });
      expect((await f.core.readMediaOriginal(id, 0)).bytes, bytes);
    }
    final id = await capture(glb({}));
    expect(
      (await f.core.describeMedia(id)).members.single.toJson()['model'],
      containsPair('status', 'ready'),
    );
    f.published(id).writeAsBytesSync([0]);
    final damaged = (await f.core.describeMedia(id)).members.single;
    expect(damaged.reason, MediaReason.missingOrCorrupt);
    expect(damaged.toJson(), isNot(contains('model')));
  });
  test('GLB: Read a fully animated character', () async {
    final model = await inspect(character);
    expect(model['status'], 'ready');
    final facts = model['facts']! as Json;
    expect(facts['bones'], 64);
    expect(facts['clips'], hasLength(42));
  }, timeout: captureHangGuard);
  test('GLB: Accept the boundary and explain excess', () async {
    for (final (key, max, entry) in <(String, int, Json)>[
      ('nodes', 16384, {}),
      ('materials', 4096, {}),
      ('bufferViews', 32768, {'buffer': 0, 'byteLength': 4}),
      (
        'accessors',
        32768,
        {'componentType': 5126, 'count': 1, 'type': 'SCALAR'},
      ),
    ]) {
      Uint8List fixture(int n) => glb({
        key: List.filled(n, entry),
        if (key == 'bufferViews')
          'buffers': [
            {'byteLength': 4},
          ],
      }, bin: key == 'bufferViews' ? Uint8List(4) : null);
      expect((await inspect(fixture(max)))['status'], 'ready');
      final result = await inspect(fixture(max + 1));
      expect(result['status'], 'limit');
      expect(result['limit'], {
        'metric': key,
        'observed': max + 1,
        'maximum': max,
      });
      expect(result, isNot(contains('facts')));
    }
    const empty = '{"asset":{"version":"2.0"},"extras":""}';
    final exact = empty.replaceFirst(
      '""',
      '"${'x' * ((4 << 20) - empty.length)}"',
    );
    for (final bytes in [
      glb({}, raw: exact),
      glb({'extras': List.filled(524288 - 7, 0)}),
      glb({'extras': jsonDecode('${'[' * 63}0${']' * 63}')}),
    ]) {
      expect((await inspect(bytes))['status'], 'ready');
    }
    for (final (fields, max) in <(Json, int)>[
      ({'extras': 'x' * (4 << 20)}, 4 << 20),
      ({'extras': List.filled(524288, 0)}, 524288),
      ({'extras': jsonDecode('${'[' * 64}0${']' * 64}')}, 64),
      (
        {
          'materials': [
            {'name': 'x' * (256 << 10)},
          ],
        },
        256 << 10,
      ),
    ]) {
      expect(
        (await inspect(glb(fields)))['limit'],
        containsPair('maximum', max),
      );
    }
  }, timeout: captureHangGuard);
  test('GLB: Stop repeated work', () async {
    final fixture = ModelFixture();
    final position = fixture.accessor(Float32List(3 * 3000), 'VEC3', 3000);
    fixture.fields['meshes'] = [
      {
        'primitives': [
          {
            'attributes': {'POSITION': position},
          },
        ],
      },
    ];
    fixture.fields['nodes'] = List.filled(4096, {'mesh': 0});
    expect(
      (await inspect(fixture.build()))['limit'],
      containsPair('maximum', 8388608),
    );
    fixture.fields['nodes'] = List.filled(4097, {'mesh': 0});
    expect(
      (await inspect(fixture.build()))['limit'],
      containsPair('maximum', 4096),
    );
    expire = true;
    expect(await inspect(glb({})), {'format': 'glb', 'status': 'timeout'});
    expire = false;
    expect((await inspect(glb({})))['status'], 'ready');
  });
}
