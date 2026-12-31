part of 'glb.dart';

enum ModelRefusal { damaged, timeout, unreadable, unsupported, limit, empty }

/// Desktop-only, single-use result. It never enters the description cache.
final class ModelDisplay {
  const ModelDisplay.refused(ModelRefusal refusal)
    : reason = refusal,
      bytes = null,
      roots = const [],
      children = const [],
      primitiveCounts = const [],
      included = const [],
      textureImages = const [],
      low = const [],
      high = const [],
      opaque = false,
      unsafeMorph = false;
  ModelDisplay._(
    Uint8List source,
    this.roots,
    this.children,
    this.primitiveCounts,
    this.included,
    this.textureImages,
    this.low,
    this.high,
    this.opaque,
    this.unsafeMorph,
  ) : reason = null,
      bytes = TransferableTypedData.fromList([source]);
  final ModelRefusal? reason;
  final TransferableTypedData? bytes;
  final List<int> roots, included, textureImages, primitiveCounts;
  final List<List<int>> children;
  final List<double> low, high;
  final bool opaque;
  final bool unsafeMorph;

  /// Walk the checked scene and the imported tree in lockstep. Names may
  /// repeat. A skipped primitive or reordered branch invalidates the mask.
  void applyPlacements<T>(
    List<T> imported, {
    required List<T> Function(T) childrenOf,
    required int Function(T) primitivesOf,
    required void Function(T) clearMesh,
  }) {
    final keep = included.toSet();
    void visit(List<int> ids, List<T> actual) {
      if (ids.length != actual.length) {
        throw const FormatException('Imported child count differs from GLB.');
      }
      for (var i = 0; i < ids.length; i++) {
        final id = ids[i];
        final node = actual[i];
        if (primitiveCounts[id] != primitivesOf(node)) {
          throw const FormatException('Imported mesh differs from GLB.');
        }
        if (primitiveCounts[id] != 0 && !keep.contains(id)) {
          clearMesh(node);
        }
        visit(children[id], childrenOf(node));
      }
    }

    visit(roots, imported);
  }
}

ModelDisplay checkModelDisplay(Uint8List bytes) {
  final included = <int>[];
  try {
    final doc = _Document.read(bytes);
    final scene = _Scene(doc, included);
    doc.inspect(scene);
    try {
      return _Display(doc).admit(bytes, scene, included);
    } on FormatException {
      return const ModelDisplay.refused(ModelRefusal.unsupported);
    }
  } on _Limit {
    return const ModelDisplay.refused(ModelRefusal.limit);
  } on FormatException {
    return const ModelDisplay.refused(ModelRefusal.unreadable);
  }
}

void _float(double value) {
  if (!value.isFinite || value.abs() > 3.4028234663852886e38) {
    throw _invalid;
  }
}

void _checkValues(Object? value) {
  if (value is num) {
    _float(value.toDouble());
  } else if (value is List<Object?>) {
    for (final item in value) {
      _checkValues(item);
    }
  } else if (value is _Json) {
    for (final item in value.values) {
      _checkValues(item);
    }
  }
}

final class _Display {
  _Display(this.doc);
  final _Document doc;
  late final root = doc.root;
  late final skins = _array(root, 'skins');
  late final materials = _array(root, 'materials');
  final streams = <_Stream>[];
  final components = <int>[];
  var expanded = 0, visits = 0, vertices = 0, indices = 0, draws = 0;
  var opaque = true;
  void allocate(int bytes) =>
      _check('expanded bytes', expanded += bytes, 128 << 20);
  void visit(int count) => _check('display visits', visits += count, 8388608);

  ModelDisplay admit(Uint8List bytes, _Scene scene, List<int> included) {
    _checkValues(root);
    if (scene.knownGeometry && scene.triangles == 0 && doc.meshes.isEmpty) {
      return const ModelDisplay.refused(ModelRefusal.empty);
    }
    if (_array(root, 'extensionsRequired').isNotEmpty ||
        _extensions(root).containsKey('KHR_lights_punctual') ||
        _extensions(root).containsKey('EXT_lights_image_based') ||
        _array(root, 'scenes').any(
          (s) => _extensions(_object(s)).containsKey('EXT_lights_image_based'),
        ) ||
        doc.buffers.length != 1 ||
        _object(doc.buffers.single).containsKey('uri')) {
      throw _invalid;
    }
    for (final value in doc.views) {
      if (doc.data(_object(value)) == null) {
        throw _invalid;
      }
    }
    _accessors();
    final textures = pictures();
    final children = <List<int>>[];
    final primitiveCounts = <int>[];
    final depth = List.filled(doc.nodes.length, 1);
    for (final i in doc.order) {
      final parent = doc.parents[i];
      if (parent >= 0) depth[i] = depth[parent] + 1;
      _check('depth', depth[i], 64);
      for (final v in scene.world[i]!.storage) {
        _float(v);
      }
    }
    for (final value in doc.nodes) {
      final node = _object(value);
      final extensions = _extensions(node);
      primitiveCounts.add(
        node.containsKey('mesh')
            ? _array(
                _object(doc.meshes[_ref(node['mesh'], doc.meshes)]),
                'primitives',
              ).length
            : 0,
      );
      if (extensions.containsKey('EXT_mesh_gpu_instancing') ||
          extensions.containsKey('KHR_lights_punctual')) {
        throw _invalid;
      }
      if (node.containsKey('camera')) {
        _ref(node['camera'], _array(root, 'cameras'));
      }
      children.add(
        _array(node, 'children').cast<int>().toList(growable: false),
      );
    }
    final poses = _geometry();
    animations(poses);
    final scenes = _array(root, 'scenes');
    if (!scene.knownGeometry || !scene.knownSize || !scene.knownInfluences) {
      throw _invalid;
    }
    if (scene.triangles == 0) {
      return const ModelDisplay.refused(ModelRefusal.empty);
    }
    if (scenes.isEmpty) {
      throw _invalid;
    }
    final selected = _object(scenes[_ref(root['scene'] ?? 0, scenes)]);
    final roots = _array(selected, 'nodes').cast<int>().toList(growable: false);
    final low = scene.low.storage.toList(), high = scene.high.storage.toList();
    var longest = 0.0;
    for (var i = 0; i < 3; i++) {
      _float(low[i]);
      _float(high[i]);
      longest = math.max(longest, high[i] - low[i]);
    }
    if (longest <= 0) {
      throw _invalid;
    }
    _float(longest);
    final scale = 10 / longest;
    _float(scale);
    _float(scale * 100);
    for (var i = 0; i < 3; i++) {
      _float(low[i] * scale);
      _float(high[i] * scale);
    }
    for (final matrix in scene.world) {
      for (final v in matrix!.storage) {
        _float(v * scale);
      }
    }
    return ModelDisplay._(
      bytes,
      roots,
      children,
      primitiveCounts,
      included,
      textures,
      low,
      high,
      opaque,
      scene.unsafeMorph,
    );
  }

  void _accessors() {
    for (final (id, value) in doc.accessors.indexed) {
      final a = _object(value);
      final shape = a['type'];
      final width = switch (shape) {
        'SCALAR' => 1,
        'VEC2' => 2,
        'VEC3' => 3,
        'VEC4' => 4,
        'MAT4' => 16,
        _ => throw _invalid,
      };
      if (a.containsKey('sparse') || !a.containsKey('bufferView')) {
        throw _invalid;
      }
      final stream = doc.stream(
        id,
        shape as String,
        const {5120, 5121, 5122, 5123, 5125, 5126},
        vertex: true,
        aligned: false,
      );
      if (stream.bytes == null ||
          (stream.normalized && stream.component >= 5125)) {
        throw _invalid;
      }
      visit(stream.count);
      for (final key in ['min', 'max']) {
        if (!a.containsKey(key)) continue;
        final values = _array(a, key);
        if (values.length != width || values.any((v) => v is! num)) {
          throw _invalid;
        }
      }
      if (stream.component == 5126) {
        for (var i = 0; i < stream.count; i++) {
          for (var c = 0; c < width; c++) {
            stream.read(i, c);
          }
        }
      }
      streams.add(stream);
      components.add(width);
    }
  }

  _Stream stream(
    Object? id,
    String shape,
    Set<int> allowed, {
    int? count,
    bool vertex = false,
  }) {
    final result = doc.stream(id, shape, allowed, count: count, vertex: vertex);
    if (result.bytes == null) {
      throw _invalid;
    }
    return result;
  }

  // Count every packed layout, including meshes that the active scene omits.
  int _geometry() {
    final joints = <int>[];
    final poseCosts = <int>[];
    for (final value in skins) {
      final skin = _object(value);
      final ids = _array(skin, 'joints');
      _check('joints', ids.length, 512);
      if (ids.isEmpty) {
        throw _invalid;
      }
      if (skin.containsKey('skeleton')) _ref(skin['skeleton'], doc.nodes);
      if (skin.containsKey('inverseBindMatrices')) {
        stream(skin['inverseBindMatrices'], 'MAT4', const {
          5126,
        }, count: ids.length);
      }
      final affected = <int>{};
      final unique = <int>{};
      for (final joint in ids) {
        var node = _ref(joint, doc.nodes);
        if (!unique.add(node)) {
          throw _invalid;
        }
        while (node >= 0 && affected.add(node)) {
          node = doc.parents[node];
        }
      }
      joints.add(ids.length);
      poseCosts.add(affected.length);
    }
    final uses = List.filled(doc.meshes.length, 0);
    final plain = List.filled(doc.meshes.length, false);
    final jointCaps = List<int?>.filled(doc.meshes.length, null);
    var poses = 0;
    for (final value in doc.nodes) {
      final node = _object(value);
      if (!node.containsKey('mesh')) {
        if (node.containsKey('skin') || node.containsKey('weights')) {
          throw _invalid;
        }
        continue;
      }
      final id = _ref(node['mesh'], doc.meshes);
      final primitives = _array(_object(doc.meshes[id]), 'primitives');
      uses[id]++;
      if (node.containsKey('skin')) {
        final skin = _ref(node['skin'], skins);
        jointCaps[id] = math.min(jointCaps[id] ?? 512, joints[skin]);
        poses += poseCosts[skin] * primitives.length;
        _check('pose visits', poses, 8388608);
      } else {
        plain[id] = true;
      }
      if (node.containsKey('weights') &&
          (primitives.isEmpty ||
              _array(node, 'weights').length !=
                  _array(_object(primitives.first), 'targets').length)) {
        throw _invalid;
      }
    }
    visit(poses);
    for (final (id, value) in doc.meshes.indexed) {
      final mesh = _object(value);
      final primitives = _array(mesh, 'primitives');
      if (primitives.isEmpty) {
        throw _invalid;
      }
      final targets = _array(_object(primitives.first), 'targets').length;
      if (mesh.containsKey('weights') &&
          _array(mesh, 'weights').length != targets) {
        throw _invalid;
      }
      _check('draws', draws += math.max(1, uses[id]) * primitives.length, 4096);
      for (final value in primitives) {
        _primitive(_object(value), targets, jointCaps[id], plain[id]);
      }
    }
    return poses;
  }

  void _primitive(_Json p, int targets, int? joints, bool plain) {
    if ((p['mode'] ?? 4) != 4 ||
        _extensions(p).containsKey('KHR_draco_mesh_compression')) {
      throw _invalid;
    }
    if (p.containsKey('material')) _ref(p['material'], materials);
    final variants = _extensions(p)['KHR_materials_variants'];
    if (variants != null) {
      final names = _array(
        _object(_extensions(root)['KHR_materials_variants']),
        'variants',
      );
      for (final entry in _array(_object(variants), 'mappings')) {
        final mapping = _object(entry);
        _ref(mapping['material'], materials);
        for (final index in _array(mapping, 'variants')) {
          _ref(index, names);
        }
      }
    }
    final attrs = _object(p['attributes']);
    final position = stream(attrs['POSITION'], 'VEC3', const {
      5126,
    }, vertex: true);
    final n = position.count;
    final hasSkin = attrs.containsKey('JOINTS_0');
    if (hasSkin != attrs.containsKey('WEIGHTS_0') ||
        (joints != null && !hasSkin)) {
      throw _invalid;
    }
    for (final entry in attrs.entries) {
      final key = entry.key;
      final shape = switch (key) {
        'POSITION' || 'NORMAL' => 'VEC3',
        'TANGENT' || 'JOINTS_0' || 'WEIGHTS_0' => 'VEC4',
        'TEXCOORD_0' || 'TEXCOORD_1' => 'VEC2',
        'COLOR_0' =>
          components[_ref(entry.value, streams)] == 3 ? 'VEC3' : 'VEC4',
        _ => throw _invalid,
      };
      final allowed = switch (key) {
        'JOINTS_0' => const {5121, 5123},
        'POSITION' || 'NORMAL' || 'TANGENT' => const {5126},
        _ => const {5121, 5123, 5126},
      };
      final s = stream(entry.value, shape, allowed, count: n, vertex: true);
      if (key == 'JOINTS_0') {
        if (s.normalized) {
          throw _invalid;
        }
        visit(n);
        for (var i = 0; i < n; i++) {
          for (var c = 0; c < 4; c++) {
            if (s.read(i, c) >= (joints ?? 512)) {
              throw _invalid;
            }
          }
        }
      } else if (s.component != 5126 && !s.normalized) {
        throw _invalid;
      }
    }
    var count = n;
    if (p.containsKey('indices')) {
      final index = stream(p['indices'], 'SCALAR', const {5121, 5123, 5125});
      if (index.normalized) {
        throw _invalid;
      }
      count = index.count;
      visit(count);
      for (var i = 0; i < count; i++) {
        if (index.read(i, 0) >= n) {
          throw _invalid;
        }
      }
    }
    if (count % 3 != 0) {
      throw _invalid;
    }
    final packed = attrs.containsKey('NORMAL') ? n : count;
    final layouts = joints != null && plain ? 2 : 1;
    _check('vertices', vertices += packed * layouts, 512000);
    _check('indices', indices += count * layouts, 1500000);
    allocate(
      packed *
              (joints == null
                  ? 72
                  : plain
                  ? 176
                  : 104) +
          count * 12 * layouts,
    );
    final deltas = _array(p, 'targets');
    if (deltas.length != targets) {
      throw _invalid;
    }
    for (final delta in deltas) {
      final fields = _object(delta);
      if (fields.isEmpty) {
        throw _invalid;
      }
      for (final entry in fields.entries) {
        if (!const {'POSITION', 'NORMAL', 'TANGENT'}.contains(entry.key)) {
          throw _invalid;
        }
        stream(entry.value, 'VEC3', const {5126}, count: n, vertex: true);
      }
      allocate(packed * 12 * fields.length * layouts);
    }
  }
}
