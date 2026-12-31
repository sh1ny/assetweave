import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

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

// Same geometry as the budget test, with reserved BIN space to exercise
// verification and transfer near the member limit, not just the draw caps.
Uint8List nearLimitProof() {
  final model = propModel(vertices: 512000, triangles: 500000);
  model.view(Uint8List(11 * 1000000));
  return model.build();
}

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
