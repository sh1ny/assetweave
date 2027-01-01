import 'dart:convert';
import 'dart:typed_data';

typedef Json = Map<String, Object?>;

Uint8List glb(Json fields, {Uint8List? bin, String? raw}) {
  final json = utf8.encode(
    raw ??
        jsonEncode({
          'asset': {'version': '2.0'},
          ...fields,
        }),
  );
  final length = (json.length + 3) & ~3;
  final binary = ((bin?.length ?? 0) + 3) & ~3;
  final bytes = Uint8List(20 + length + (bin == null ? 0 : 8 + binary));
  final data = ByteData.sublistView(bytes);
  void word(int at, int value) => data.setUint32(at, value, Endian.little);
  word(0, 0x46546c67);
  word(4, 2);
  word(8, bytes.length);
  word(12, length);
  word(16, 0x4e4f534a);
  bytes.setRange(20, 20 + json.length, json);
  bytes.fillRange(20 + json.length, 20 + length, 32);
  if (bin != null) {
    word(20 + length, binary);
    word(24 + length, 0x004e4942);
    bytes.setRange(28 + length, 28 + length + bin.length, bin);
  }
  return bytes;
}

class ModelFixture {
  final _bin = BytesBuilder(copy: false);
  final views = <Json>[];
  final accessors = <Json>[];
  final fields = <String, Object?>{};

  int view(TypedData data) {
    final offset = _bin.length;
    final padding = (-offset) & 3;
    if (padding != 0) _bin.add(Uint8List(padding));
    views.add({
      'buffer': 0,
      'byteOffset': _bin.length,
      'byteLength': data.lengthInBytes,
    });
    _bin.add(Uint8List.sublistView(data));
    return views.length - 1;
  }

  int accessor(
    TypedData data,
    String type,
    int count, {
    int component = 5126,
    Json extra = const {},
  }) {
    accessors.add({
      'bufferView': view(data),
      'componentType': component,
      'type': type,
      'count': count,
      ...extra,
    });
    return accessors.length - 1;
  }

  Uint8List build({int? targetBytes}) {
    final buffer = {'byteLength': targetBytes ?? _bin.length};
    final root = {
      'buffers': [buffer],
      'bufferViews': views,
      'accessors': accessors,
      ...fields,
    };
    if (targetBytes != null) {
      // The buffer length itself is part of the JSON chunk.
      final overhead = glb(root, bin: Uint8List(0)).length;
      final length = targetBytes - overhead;
      if (_bin.length > length) {
        throw StateError(
          'GLB needs ${_bin.length + overhead} bytes, target $targetBytes.',
        );
      }
      buffer['byteLength'] = length;
      _bin.add(Uint8List(length - _bin.length));
    }
    final result = glb(root, bin: _bin.toBytes());
    if (targetBytes != null && result.length != targetBytes) {
      throw StateError('Generated GLB is not $targetBytes bytes.');
    }
    return result;
  }
}

Uint8List animatedCharacter() {
  final model = ModelFixture();
  final position = model.accessor(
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
  final times = model.accessor(
    Float32List.fromList([0, 1]),
    'SCALAR',
    2,
    extra: {
      'min': [0],
      'max': [1],
    },
  );
  final animations = <Json>[];
  for (var clip = 0; clip < 42; clip++) {
    final samplers = <Json>[];
    final channels = <Json>[];
    for (var joint = 0; joint < 64; joint++) {
      for (final path in ['translation', 'rotation', 'scale']) {
        final values = switch (path) {
          'rotation' => [0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0],
          'scale' => List.filled(6, 1.0),
          _ => List.filled(6, 0.0),
        };
        final output = model.accessor(
          Float32List.fromList(values),
          path == 'rotation' ? 'VEC4' : 'VEC3',
          2,
        );
        channels.add({
          'sampler': samplers.length,
          'target': {'node': joint, 'path': path},
        });
        samplers.add({'input': times, 'output': output});
      }
    }
    animations.add({'channels': channels, 'samplers': samplers});
  }
  model.fields.addAll({
    'nodes': [
      for (var i = 0; i < 64; i++)
        <String, Object?>{
          if (i < 63) 'children': [i + 1],
        },
      {'mesh': 0, 'skin': 0},
    ],
    'scenes': [
      {
        'nodes': [0, 64],
      },
    ],
    'skins': [
      {'joints': List.generate(64, (i) => i)},
    ],
    'meshes': [
      {
        'primitives': [
          {
            'attributes': {
              'POSITION': position,
              'JOINTS_0': joints,
              'WEIGHTS_0': weights,
            },
          },
        ],
      },
    ],
    'animations': animations,
  });
  return model.build();
}
