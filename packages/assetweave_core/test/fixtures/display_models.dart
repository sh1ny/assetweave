import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;

import 'glb.dart';

// One-bit greyscale keeps a real 4K PNG small even before compression.
Uint8List squarePng(int side) => testPng(side, side);

Uint8List testPng(
  int width,
  int height, {
  int padding = 0,
  int? split,
  Uint8List? rgb,
}) {
  final bytes = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void word(int value) =>
      bytes.add((ByteData(4)..setUint32(0, value)).buffer.asUint8List());
  void chunk(String tag, List<int> data) {
    word(data.length);
    bytes
      ..add(tag.codeUnits)
      ..add(data);
    word(getCrc32(data, getCrc32(tag.codeUnits)));
  }

  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, rgb == null ? 1 : 8)
    ..setUint8(9, rgb == null ? 0 : 2);
  chunk('IHDR', header.buffer.asUint8List());
  if (padding > 0) chunk('paDd', Uint8List(padding));
  final data = rgb == null
      ? zlib.encode(Uint8List(height * (1 + ((width + 7) ~/ 8))))
      : ZLibCodec(level: 1).encode(rgb);
  final step = split ?? data.length;
  for (var i = 0; i < data.length; i += step) {
    chunk('IDAT', data.sublist(i, (i + step).clamp(0, data.length)));
  }
  chunk('IEND', const []);
  return bytes.takeBytes();
}

void addPictures(ModelFixture model, List<int> sizes) {
  final views = <int, int>{};
  model.fields['images'] = [
    for (final side in sizes)
      {
        'mimeType': 'image/png',
        'bufferView': views.putIfAbsent(
          side,
          () => model.view(squarePng(side)),
        ),
      },
  ];
  model.fields['textures'] = [
    for (var i = 0; i < sizes.length; i++) {'source': i},
  ];
}

Json _surface(int start) => {
  'pbrMetallicRoughness': {
    'baseColorTexture': {'index': start},
    'metallicRoughnessTexture': {'index': start + 2},
  },
  'normalTexture': {'index': start + 1},
  'occlusionTexture': {'index': start + 2},
  'emissiveTexture': {'index': start + 3},
};

// Match the design's counts with a tiled surface, not a game asset.
Json _primitive(
  ModelFixture model,
  int vertices,
  int triangles, {
  bool skin = false,
  bool flat = false,
}) {
  final positions = Float32List(vertices * 3);
  final normals = Float32List(vertices * 3);
  final columns = vertices >= 512000 ? 800 : 32;
  final rows = vertices ~/ columns;
  for (var i = 0; i < vertices; i++) {
    if (!flat) {
      positions[3 * i] = (i % columns) / (columns - 1);
      positions[3 * i + 1] = (i ~/ columns).clamp(0, rows - 1) / (rows - 1);
    }
    normals[3 * i + 2] = 1;
  }
  final indices = Uint32List(triangles * 3);
  for (var i = 0; i < triangles; i++) {
    // Include both extremes even when there are fewer faces than cells.
    final cells = (columns - 1) * (rows - 1);
    final cell = i == triangles - 1 ? cells - 1 : (i ~/ 2) % cells;
    final corner = cell + cell ~/ (columns - 1);
    indices[3 * i] = i.isEven ? corner : corner + columns + 1;
    indices[3 * i + 1] = i.isEven ? corner + 1 : corner + columns;
    indices[3 * i + 2] = i.isEven ? corner + columns : corner + 1;
  }
  final attributes = <String, int>{
    'POSITION': model.accessor(
      positions,
      'VEC3',
      vertices,
      extra: {
        'min': [0, 0, 0],
        'max': flat ? [0, 0, 0] : [1, 1, 0],
      },
    ),
    'NORMAL': model.accessor(normals, 'VEC3', vertices),
    'TEXCOORD_0': model.accessor(Float32List(vertices * 2), 'VEC2', vertices),
  };
  if (skin) {
    final weights = Float32List(vertices * 4);
    final joints = Uint8List(vertices * 4);
    for (var i = 0; i < vertices; i++) {
      weights[i * 4] = 1;
      joints[i * 4] = i % 64;
    }
    attributes['JOINTS_0'] = model.accessor(
      joints,
      'VEC4',
      vertices,
      component: 5121,
    );
    attributes['WEIGHTS_0'] = model.accessor(weights, 'VEC4', vertices);
  }
  return {
    'attributes': attributes,
    'indices': model.accessor(
      indices,
      'SCALAR',
      indices.length,
      component: 5125,
    ),
  };
}

ModelFixture guardModel() {
  final model = ModelFixture();
  addPictures(model, [
    for (final side in [4096, 2048, 2048, 1024, 512]) ...[
      side,
      side,
      side ~/ 2,
      side ~/ 4,
    ],
  ]);
  final times = model.accessor(
    Float32List.fromList([0, 1]),
    'SCALAR',
    2,
    extra: {
      'min': [0],
      'max': [1],
    },
  );
  final output = model.accessor(Float32List(6), 'VEC3', 2);
  final curve = model.accessor(Float32List(18), 'VEC3', 6);
  final meshes = <Json>[];
  for (final (v, t) in [
    (13902, 21840),
    (6204, 9612),
    (2710, 3918),
    (2090, 2844),
  ]) {
    final primitive = _primitive(model, v, t, skin: true)
      ..['material'] = meshes.length;
    if (meshes.isEmpty) {
      final delta = model.accessor(
        Float32List(v * 3),
        'VEC3',
        v,
        extra: {
          'min': [0, 0, 0],
          'max': [0, 0, 0],
        },
      );
      primitive['targets'] = [
        for (var i = 0; i < 12; i++) {'POSITION': delta},
      ];
    }
    meshes.add({
      'primitives': [primitive],
    });
  }
  model.fields.addAll({
    'materials': [for (var i = 0; i < 5; i++) _surface(i * 4)],
    'nodes': [
      for (var i = 0; i < 64; i++)
        <String, Object?>{
          if (i < 63) 'children': [i + 1],
        },
      for (var i = 0; i < 4; i++) {'mesh': i, 'skin': 0},
    ],
    'scenes': [
      {
        'nodes': [0, 64, 65, 66, 67],
      },
    ],
    'meshes': meshes,
    'skins': [
      {'joints': List.generate(64, (i) => i)},
    ],
    'animations': [
      for (var i = 0; i < 42; i++)
        {
          'samplers': [
            {'input': times, 'output': output, 'interpolation': 'STEP'},
            {'input': times, 'output': curve, 'interpolation': 'CUBICSPLINE'},
          ],
          'channels': [
            for (var j = 0; j < 64; j++)
              {
                'sampler': j % 2,
                'target': {'node': j, 'path': 'translation'},
              },
          ],
        },
    ],
  });
  return model;
}

ModelFixture propModel({
  int vertices = 2142,
  int triangles = 3276,
  bool flat = false,
}) {
  final model = ModelFixture();
  addPictures(model, [2048, 2048, 2048, 512]);
  model.fields.addAll({
    'materials': [
      _surface(0)..remove('emissiveTexture'),
      {
        'pbrMetallicRoughness': {
          'baseColorTexture': {'index': 3},
        },
        'extensions': {
          'KHR_materials_dispersion': {'dispersion': 0.1},
          'KHR_materials_transmission': {'transmissionFactor': 0.5},
        },
      },
    ],
    'extensionsUsed': [
      'KHR_materials_dispersion',
      'KHR_materials_transmission',
    ],
    'nodes': [
      {'mesh': 0},
    ],
    'scenes': [
      {
        'nodes': [0],
      },
    ],
    'meshes': [
      {
        'primitives': [
          _primitive(model, vertices, triangles, flat: flat)..['material'] = 0,
        ],
      },
    ],
  });
  return model;
}
