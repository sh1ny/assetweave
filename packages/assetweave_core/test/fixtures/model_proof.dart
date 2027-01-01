import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:assetweave_core/src/content/content_manifest.dart'
    show memberLimit;
import 'package:assetweave_core/src/media/media_types.dart' show mediaPngPixels;
import 'package:assetweave_core/src/media/glb.dart' show inspectGlb;

import 'display_models.dart';
import 'glb.dart';

// The release receives only a digest. The verifier regenerates these bytes
// outside the ZIP. Keep the two faces different to detect back-edge bleed.
Uint8List modelProofInputs() => utf8.encode(
  jsonEncode({
    for (final name in [
      'prop',
      'skin',
      'control',
      'coin',
      'morph',
      'zeroProp',
      'zeroSkin',
      'nested',
    ])
      name: base64Encode(_shape(name)),
  }),
);

// Seeded RGB noise followed by solid rows. Keep the filter byte on each row.
Uint8List _noise(int width, int height, int seed, {int? noisyRows}) {
  final stride = 1 + width * 3;
  final rgb = Uint8List(height * stride);
  var state = seed + 1;
  for (var y = 0; y < height; y++) {
    final start = y * stride + 1;
    final end = start + stride - 1;
    if (noisyRows != null && y >= noisyRows) {
      rgb.fillRange(start, end, 45 + seed * 20);
      continue;
    }
    for (var i = start; i < end; i++) {
      state = (1664525 * state + 1013904223) & 0xffffffff;
      rgb[i] = state >>> 24;
    }
  }
  return testPng(width, height, rgb: rgb);
}

// Ten adjacent textured panels. All ten pictures are in view, with independent
// UVs and material slots. The larger grid reaches both geometry limits.
Uint8List _panels(bool maximum) {
  final model = ModelFixture();
  final images = <Json>[], primitives = <Json>[];
  final columns = maximum ? 256 : 80;
  final rows = maximum ? 200 : 80;
  final n = columns * rows;
  final triangles = maximum ? 50000 : 8000;
  for (var panel = 0; panel < 10; panel++) {
    final small = !maximum && panel == 9;
    final picture = _noise(
      small ? 2048 : 4096,
      small ? 3712 : 4096,
      panel,
      // Leave room for the compressed solid rows and GLB headers too.
      noisyRows: maximum ? 875 : 840,
    );
    images.add({'bufferView': model.view(picture), 'mimeType': 'image/png'});
    final positions = Float32List(n * 3);
    final normals = Float32List(n * 3);
    final uv = Float32List(n * 2);
    for (var i = 0; i < n; i++) {
      final u = (i % columns) / (columns - 1);
      final v = (i ~/ columns) / (rows - 1);
      positions[i * 3] = (panel + u) / 10;
      positions[i * 3 + 1] = v;
      normals[i * 3 + 2] = 1;
      uv[i * 2] = u;
      uv[i * 2 + 1] = v;
    }
    final indices = Uint32List(triangles * 3);
    for (var i = 0; i < triangles; i++) {
      final cell =
          (i ~/ 2) * ((columns - 1) * (rows - 1) - 1) ~/ (triangles ~/ 2 - 1);
      final a = cell + cell ~/ (columns - 1);
      indices[i * 3] = i.isEven ? a : a + columns + 1;
      indices[i * 3 + 1] = i.isEven ? a + 1 : a + columns;
      indices[i * 3 + 2] = i.isEven ? a + columns : a + 1;
    }
    primitives.add({
      'material': panel,
      'attributes': {
        'POSITION': model.accessor(
          positions,
          'VEC3',
          n,
          extra: {
            'min': [panel / 10, 0, 0],
            'max': [(panel + 1) / 10, 1, 0],
          },
        ),
        'NORMAL': model.accessor(normals, 'VEC3', n),
        'TEXCOORD_0': model.accessor(uv, 'VEC2', n),
      },
      'indices': model.accessor(
        indices,
        'SCALAR',
        indices.length,
        component: 5125,
      ),
    });
  }
  model.fields.addAll({
    'scene': 0,
    'scenes': [
      {
        'nodes': [0],
      },
    ],
    'nodes': [
      {'mesh': 0},
    ],
    'meshes': [
      {'primitives': primitives},
    ],
    'images': images,
    'textures': [
      for (var i = 0; i < images.length; i++) {'source': i},
    ],
    'materials': [
      for (var i = 0; i < images.length; i++)
        {
          'pbrMetallicRoughness': {
            'baseColorTexture': {'index': i},
            'metallicFactor': 0,
          },
        },
    ],
  });
  return model.build(targetBytes: maximum ? memberLimit : 104953696);
}

final largeProofs = <String, Uint8List Function()>{
  'wide.png': () => _noise(5472, 3072, 22),
  'maximum.png': () => _noise(mediaPngPixels ~/ 4096, 4096, 23),
  'large.glb': () => _panels(false),
  'near-limit.glb': () => _panels(true),
};

Map<String, Uint8List> walkExamples() => {
  for (final name in ['coin', 'wall', 'skin', 'zeroSkin', 'zeroProp'])
    name: _shape(name),
};

Uint8List _shape(String name) {
  final model = ModelFixture();
  final points = <double>[];
  final joints = <int>[];
  final indices = <int>[];
  final skin = name == 'skin' || name == 'zeroSkin';
  final moved = name == 'morph';
  final morph = moved || name == 'zeroProp' || name == 'zeroSkin';
  final coin = name == 'coin' || name == 'control';
  final radius = coin ? .025 : .5;
  final depth = coin ? .0015 : .08;
  void vertex(double x, double y, double z, int joint) {
    points.addAll([x, y, z]);
    joints.addAll([joint, 0, 0, 0]);
  }

  if (skin) {
    // The last two joints move their triangles above the entire grid.
    // The unposed triangles all overlap at the origin.
    for (var i = 0; i < 512; i++) {
      final halfWidth = i < 510 ? .012 : .05;
      final halfHeight = i < 510 ? .018 : .045;
      vertex(-halfWidth, -halfHeight, 0, i);
      vertex(halfWidth, -halfHeight, 0, i);
      vertex(0, halfHeight, 0, i);
      indices.addAll([3 * i, 3 * i + 1, 3 * i + 2]);
    }
  } else {
    final sides = coin ? 32 : 4;
    for (var face = 0; face < 2; face++) {
      final z = face == 0 ? depth : -depth;
      for (var i = 0; i < sides; i++) {
        final angle = 2 * math.pi * i / sides;
        vertex(radius * math.cos(angle), radius * math.sin(angle), z, 0);
      }
      // Keep every vertex and the rim, removing only the rear fan.
      if (name == 'control' && face == 1) continue;
      // Opposite triangulations make hidden lines unambiguous.
      final base = face * sides;
      int v(int i) => base + (i + face * (sides ~/ 4)) % sides;
      for (var i = 1; i < sides - 1; i++) {
        indices.addAll(
          face == 0 ? [v(0), v(i), v(i + 1)] : [v(0), v(i + 1), v(i)],
        );
      }
    }
    for (var i = 0; i < sides; i++) {
      final next = (i + 1) % sides;
      indices.addAll([i, i + sides, next, next, i + sides, next + sides]);
    }
  }
  final count = points.length ~/ 3;
  final prop = name == 'prop';
  // The unposed prop is outside the camera. Its default morph brings it
  // back to the origin. No clip or clock is needed to see the rest pose.
  if (moved) {
    for (var i = 0; i < points.length; i += 3) {
      points[i] += 2;
    }
  }
  final positions = model.accessor(
    Float32List.fromList(points),
    'VEC3',
    count,
    extra: {
      for (final key in ['min', 'max'])
        key: [
          for (var axis = 0; axis < 3; axis++)
            List.generate(
              count,
              (i) => points[i * 3 + axis],
            ).reduce(key == 'min' ? math.min : math.max),
        ],
    },
  );
  final attributes = {
    'POSITION': positions,
    'TEXCOORD_0': model.accessor(Float32List(count * 2), 'VEC2', count),
    if (skin) ...{
      'JOINTS_0': model.accessor(
        Uint16List.fromList(joints),
        'VEC4',
        count,
        component: 5123,
      ),
      'WEIGHTS_0': model.accessor(
        Float32List.fromList([
          for (var i = 0; i < count; i++) ...[1.0, 0.0, 0.0, 0.0],
        ]),
        'VEC4',
        count,
      ),
    },
  };
  final index = model.accessor(
    Uint16List.fromList(indices),
    'SCALAR',
    indices.length,
    component: 5123,
  );
  final delta = morph
      ? model.accessor(
          Float32List.fromList([
            for (var i = 0; i < count; i++) ...[-2.0, 0.0, 0.0],
          ]),
          'VEC3',
          count,
          extra: {
            'min': [-2, 0, 0],
            'max': [-2, 0, 0],
          },
        )
      : null;
  model.fields.addAll({
    'scene': 0,
    'scenes': [
      {
        'nodes': [2, 0],
      },
    ],
    'nodes': [
      {
        'name': 'same',
        'translation': [2, 0, 0],
      },
      {'name': 'same', 'mesh': 0, if (skin) 'skin': 0},
      {
        'name': 'same',
        'children': [3, 1, if (skin) 4],
      },
      {
        'name': 'same',
        'translation': [3, 0, 0],
      },
      if (skin) ...[
        {'children': List.generate(512, (i) => 5 + i)},
        for (var i = 0; i < 510; i++)
          {
            'translation': [(i % 30 - 14.5) * .03, (i ~/ 30 - 8) * .046, 0],
          },
        for (final x in [-.22, .22])
          {
            'translation': [x, .48, 0],
          },
      ],
    ],
    if (skin)
      'skins': [
        {'joints': List.generate(512, (i) => 5 + i)},
      ],
    'meshes': [
      {
        if (morph) 'weights': [moved ? 1.0 : 0.0],
        'primitives': [
          {
            'attributes': attributes,
            'indices': index,
            'material': 0,
            if (morph)
              'targets': [
                {'POSITION': delta},
              ],
          },
        ],
      },
    ],
    'materials': [
      {
        'pbrMetallicRoughness': {
          'baseColorFactor': [.85, .32, .08, 1],
          'metallicFactor': 0,
          if (prop) 'baseColorTexture': {'index': 0},
          if (prop) 'metallicRoughnessTexture': {'index': 1},
        },
        if (prop) 'occlusionTexture': {'index': 1},
      },
    ],
    if (prop) ...{
      'images': [
        {'uri': 'missing.png'},
        // A 1 x 1 PNG header with no pixel payload.
        {
          'mimeType': 'image/png',
          'bufferView': model.view(
            base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJ'),
          ),
        },
      ],
      'textures': [
        {'source': 0},
        {'source': 1},
      ],
    },
  });
  if (name == 'wall') {
    model.fields['nodes'] = [
      {
        'mesh': 0,
        'scale': [40, 5, 13.75],
      },
    ];
    model.fields['scenes'] = [
      {
        'nodes': [0],
      },
    ];
  }
  if (name == 'nested') {
    model.fields['scenes'] = [
      {
        'nodes': [0],
      },
    ];
    model.fields['nodes'] = [
      {
        'name': 'UCX_Box',
        'mesh': 0,
        'children': [2, 1],
      },
      {
        'name': 'same',
        'mesh': 0,
        'translation': [2, 0, 0],
      },
      {
        'name': 'same',
        'mesh': 0,
        'translation': [-3, 0, 0],
      },
    ];
  }
  final bytes = model.build();
  final result = inspectGlb(bytes);
  if (result['status'] != 'ready') {
    throw StateError('$name proof failed GLB inspection: $result');
  }
  return bytes;
}
