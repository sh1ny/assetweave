import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:vector_math/vector_math_64.dart'
    show Matrix4, Quaternion, Vector3;

import '../content/canonical_json.dart';
import '../content/content_manifest.dart';

part 'glb_attributes.dart';
part 'glb_display.dart';
part 'glb_display_resources.dart';
part 'glb_scene.dart';
part 'glb_resources.dart';
part 'glb_warnings.dart';

typedef _Json = Map<String, Object?>;
const _invalid = FormatException('Invalid model');

// Feed this expression the artwork ID, never a display name or export path.
String modelSourceSql(String id) =>
    '''
  (SELECT m.source_name FROM content_members m
   WHERE m.artifact_id = $id AND m.ordinal = 0
     AND lower(coalesce(m.media_type, '')) NOT IN ('image/png','image/gif')
     AND NOT EXISTS (SELECT 1 FROM content_members next
                     WHERE next.artifact_id = $id AND next.ordinal = 1))
''';

String? modelHint(Object? source) =>
    source is String ? modelFormat(source) : null;

String? modelFormat(String sourceName) =>
    switch (path.extension(sourceName).toLowerCase()) {
      '.glb' => 'glb',
      '.gltf' => 'gltf',
      '.fbx' => 'fbx',
      '.blend' => 'blend',
      _ => null,
    };

Map<String, Object?> inspectGlb(Uint8List bytes) {
  try {
    final doc = _Document.read(bytes);
    return doc.inspect(_Scene(doc));
  } on _Limit catch (limit) {
    return {
      'format': 'glb',
      'status': 'limit',
      'limit': {
        'metric': limit.metric,
        'observed': limit.observed,
        'maximum': limit.maximum,
      },
    };
  } on FormatException {
    return const {'format': 'glb', 'status': 'unreadable'};
  }
}

final class _Limit implements Exception {
  const _Limit(this.metric, this.observed, this.maximum);
  final String metric;
  final int observed;
  final int maximum;
}

void _check(String metric, int value, int max) {
  if (value > max) throw _Limit(metric, value, max);
}

// Count containers, scalar tokens and keys before the decoder allocates them.
// Syntax and duplicate keys are checked by decodeContentJson afterwards.
_Json _json(Uint8List bytes) {
  _check('JSON bytes', bytes.length, 4 << 20);
  var depth = 0;
  var count = 0;
  var scalar = false;
  for (var i = 0; i < bytes.length; i++) {
    final c = bytes[i];
    if (c <= 32 || c == 44 || c == 58) {
      scalar = false;
      continue;
    }
    if (c == 93 || c == 125) {
      if (--depth < 0) throw _invalid;
      scalar = false;
      continue;
    }
    if (c == 91 || c == 123) {
      _check('depth', ++depth, 64);
      scalar = false;
    } else if (c == 34) {
      while (++i < bytes.length && bytes[i] != 34) {
        if (bytes[i] == 92) i++;
      }
      scalar = false;
    } else {
      if (scalar) continue;
      scalar = true;
    }
    _check('values and keys', ++count, 524288);
  }
  final root = _object(decodeContentJson(utf8.decode(bytes)));
  final asset = _object(root['asset']);
  if (asset['version'] != '2.0' ||
      (asset.containsKey('minVersion') && asset['minVersion'] != '2.0')) {
    throw _invalid;
  }
  for (final entry in root.entries) {
    if (entry.key == 'extras' || entry.value is! List<Object?>) continue;
    final limit = switch (entry.key) {
      'nodes' => 16384,
      'bufferViews' || 'accessors' => 32768,
      _ => 4096,
    };
    _check(entry.key, (entry.value! as List<Object?>).length, limit);
  }
  return root;
}

_Json _object(Object? value) => value is _Json ? value : throw _invalid;
List<Object?> _array(_Json map, String key) {
  if (!map.containsKey(key)) return const [];
  final value = map[key];
  return value is List<Object?> ? value : throw _invalid;
}

int _uint(Object? value, [int max = 0xffffffff]) =>
    value is int && value >= 0 && value <= max ? value : throw _invalid;
int _ref(Object? value, List<Object?> items) => _uint(value, items.length - 1);
int _offset(_Json map) =>
    map.containsKey('byteOffset') ? _uint(map['byteOffset']) : 0;
String _name(_Json item, String fallback) {
  if (!item.containsKey('name')) return fallback;
  final name = item['name'];
  if (name is! String) throw _invalid;
  requireContentUnicode(name);
  return name.isEmpty ? fallback : name;
}

final class _Document {
  _Document(this.root, this.bin);
  final _Json root;
  final Uint8List? bin;
  late final nodes = _array(root, 'nodes');
  late final meshes = _array(root, 'meshes');
  late final accessors = _array(root, 'accessors');
  late final buffers = _array(root, 'buffers');
  late final views = _array(root, 'bufferViews');
  late final parents = List.filled(nodes.length, -1);
  final order = <int>[];
  final placements = <(int, int)>[];
  final warnings = _Warnings();
  var visits = 0;
  var textBytes = 0;

  factory _Document.read(Uint8List bytes) {
    _check('member bytes', bytes.length, memberLimit);
    final data = ByteData.sublistView(bytes);
    int word(int offset) => data.getUint32(offset, Endian.little);
    if (bytes.length < 20 ||
        word(0) != 0x46546c67 ||
        word(4) != 2 ||
        word(8) != bytes.length) {
      throw _invalid;
    }
    Uint8List? json;
    Uint8List? bin;
    var chunk = 0;
    for (var at = 12; at < bytes.length; chunk++) {
      if (bytes.length - at < 8) throw _invalid;
      final length = word(at);
      final type = word(at + 4);
      at += 8;
      if (length % 4 != 0 || length > bytes.length - at) throw _invalid;
      if (chunk == 0) {
        if (type != 0x4e4f534a || length == 0) throw _invalid;
        json = Uint8List.sublistView(bytes, at, at + length);
      } else if (type == 0x004e4942) {
        if (chunk != 1) throw _invalid;
        bin = Uint8List.sublistView(bytes, at, at + length);
      } else if (type == 0x4e4f534a) {
        throw _invalid;
      }
      at += length;
    }
    return _Document(_json(json!), bin);
  }

  void charge(int count) {
    visits += count;
    _check('element visits', visits, 8388608);
  }

  String text(String value) {
    for (final c in value.runes) {
      textBytes += switch (c) {
        8 || 9 || 10 || 12 || 13 || 34 || 92 => 2,
        < 32 => 6,
        < 128 => 1,
        < 2048 => 2,
        < 65536 => 3,
        _ => 4,
      };
      _check('output bytes', textBytes, 256 << 10);
    }
    return value;
  }

  void _ranges() {
    for (final (index, entry) in buffers.indexed) {
      final buffer = _object(entry);
      final length = _uint(buffer['byteLength']);
      if (length == 0) throw _invalid;
      if (!buffer.containsKey('uri')) {
        // A secondary buffer can describe unavailable data, e.g. a
        // meshopt fallback. Only buffer zero can address the BIN chunk.
        if (index != 0) continue;
        if (bin == null || length > bin!.length || bin!.length - length > 3) {
          throw _invalid;
        }
      } else if (buffer['uri'] is! String) {
        throw _invalid;
      }
    }
    for (final entry in views) {
      final view = _object(entry);
      final buffer = _object(buffers[_ref(view['buffer'], buffers)]);
      final length = _uint(view['byteLength']);
      if (length == 0 || length > _uint(buffer['byteLength']) - _offset(view)) {
        throw _invalid;
      }
      if (view.containsKey('byteStride')) {
        final stride = _uint(view['byteStride'], 252);
        if (stride < 4 || stride % 4 != 0) throw _invalid;
      }
    }
  }

  void _graph() {
    for (final (i, value) in nodes.indexed) {
      final node = _object(value);
      if (node.containsKey('mesh')) _ref(node['mesh'], meshes);
      for (final child in _array(node, 'children')) {
        final id = _ref(child, nodes);
        if (parents[id] != -1) throw _invalid;
        parents[id] = i;
      }
    }
    final roots = [
      for (final (i, p) in parents.indexed)
        if (p == -1) i,
    ];
    final scenes = _array(root, 'scenes');
    final selected = root.containsKey('scene')
        ? _ref(root['scene'], scenes)
        : 0;
    final active = List.filled(nodes.length, scenes.isEmpty);
    for (final (i, scene) in scenes.indexed) {
      final seen = <int>{};
      for (final entry in _array(_object(scene), 'nodes')) {
        final id = _ref(entry, nodes);
        if (parents[id] != -1 || !seen.add(id)) throw _invalid;
        if (i == selected) active[id] = true;
      }
    }
    order.addAll(roots);
    for (var i = 0; i < order.length; i++) {
      final id = order[i];
      final node = _object(nodes[id]);
      for (final child in _array(node, 'children')) {
        active[child! as int] = active[id];
        order.add(child as int);
      }
      if (active[id] && node.containsKey('mesh')) {
        _check('mesh placements', placements.length + 1, 4096);
        placements.add((node['mesh']! as int, id));
      }
    }
    if (order.length != nodes.length) throw _invalid;
    placements.sort(
      (a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1),
    );
  }

  _Json inspect(_Scene scene) {
    final facts = _facts(scene);
    final result = <String, Object?>{
      'format': 'glb',
      'status': 'ready',
      'facts': facts,
      'warnings': warnings.finish(facts),
    };
    _check('output bytes', utf8.encode(jsonEncode(result)).length, 256 << 10);
    return result;
  }

  _Json _facts(_Scene scene) {
    _ranges();
    _graph();
    final materials = _array(root, 'materials');
    final names = [
      for (final (i, item) in materials.indexed)
        text(_name(_object(item), 'Material ${i + 1}')),
    ];
    return {
      ...scene.measure(),
      'materials': names,
      'textures': textures(materials),
      'clips': clips(),
      'extensions': declarations(),
    };
  }
}
