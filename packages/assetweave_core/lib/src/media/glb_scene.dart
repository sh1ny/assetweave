part of 'glb.dart';

final _lod = RegExp(r'^LOD([0-9]+)_(.+)$');
const _collision = ['UCX_', 'UBX_', 'USP_', 'UCP_', 'MCDCX_'];

Matrix4 _local(_Json node) {
  List<double> values(String key, List<double> fallback) {
    if (!node.containsKey(key)) return fallback;
    final input = _array(node, key);
    if (input.length != fallback.length) throw _invalid;
    return input.map(_finite).toList(growable: false);
  }

  if (node.containsKey('matrix')) {
    if (['rotation', 'scale', 'translation'].any(node.containsKey)) {
      throw _invalid;
    }
    final m = _array(node, 'matrix');
    if (m.length != 16 || m[3] != 0 || m[7] != 0 || m[11] != 0 || m[15] != 1) {
      throw _invalid;
    }
    return Matrix4.fromList(m.map(_finite).toList(growable: false));
  }
  final q = values('rotation', const [0, 0, 0, 1]);
  final rotation = Quaternion(q[0], q[1], q[2], q[3]);
  if ((rotation.length - 1).abs() > 0.0001) throw _invalid;
  return Matrix4.compose(
    Vector3.array(values('translation', const [0, 0, 0])),
    rotation,
    Vector3.array(values('scale', const [1, 1, 1])),
  );
}

final class _Scene {
  _Scene(this.doc, [this.includedNodes]);
  final _Document doc;
  late final world = List<Matrix4?>.filled(doc.nodes.length, null);
  late final skins = _array(doc.root, 'skins');
  late final quantized = _array(
    doc.root,
    'extensionsUsed',
  ).contains('KHR_mesh_quantization');
  final bones = <int>{};
  final usedSkins = <int>{};
  final List<int>? includedNodes;
  final unknownVisibility = <int>{};
  final meshes = <int>{};
  final rows = <_Json>[];
  final collision = <String>[], sockets = <String>[], lods = <String>[];
  final levels = <(int, String), Set<String>>{};
  final low = Vector3.all(double.infinity),
      high = Vector3.all(double.negativeInfinity);
  var vertices = 0, triangles = 0, morphTargets = 0, maximum = 0, overFour = 0;
  bool unsafeMorph = false;
  var knownSize = true, knownInfluences = true, knownGeometry = true;

  _Json measure() {
    for (final id in doc.order) {
      final node = _object(doc.nodes[id]);
      final local = _local(node);
      final parent = doc.parents[id];
      if (parent >= 0) local.leftMultiply(world[parent]!);
      if (local.storage.any((v) => !v.isFinite)) throw _invalid;
      world[id] = local;
      if (_extensions(node).containsKey('KHR_node_visibility') ||
          unknownVisibility.contains(parent)) {
        unknownVisibility.add(id);
      }
    }
    for (final value in doc.nodes) {
      final node = _object(value);
      if (node.containsKey('mesh')) continue;
      final name = _name(node, '');
      if (name.startsWith('SOCKET_')) sockets.add(doc.text(name));
      doc.warnings.checkName(name);
    }
    for (final (mesh, node) in doc.placements) {
      doc.charge(1);
      _place(mesh, node);
    }
    return {
      'triangles': knownGeometry ? triangles : null,
      'vertices': knownGeometry ? vertices : null,
      'sizeMetres': knownGeometry && knownSize && low.x.isFinite
          ? {
              'width': _finite(high.x - low.x),
              'depth': _finite(high.z - low.z),
              'height': _finite(high.y - low.y),
            }
          : null,
      'restPose': usedSkins.isNotEmpty,
      'bones': bones.length,
      'skins': usedSkins.length,
      'morphTargets': morphTargets,
      'maxInfluences': knownInfluences ? maximum : null,
      'verticesOverFour': knownInfluences ? overFour : null,
      'meshes': rows,
      'names': {
        'collision': collision,
        'sockets': sockets,
        'lods': lods,
        'lodGroups': [
          for (final group in levels.entries)
            if (group.value.length > 1)
              {'base': doc.text(group.key.$2), 'levels': group.value.length},
        ],
      },
    };
  }

  void _place(int meshId, int nodeId) {
    final node = _object(doc.nodes[nodeId]);
    final mesh = _object(doc.meshes[meshId]);
    final name = doc.text(_name(node, _name(mesh, 'Mesh ${meshId + 1}')));
    doc.warnings.checkName(name);
    if (name.startsWith('SOCKET_')) sockets.add(doc.text(name));
    final priorOverFour = overFour;
    final match = _lod.firstMatch(name);
    final level = match?[1];
    final isCollision = _collision.any(name.startsWith);
    if (isCollision) collision.add(doc.text(name));
    if (level != null) {
      lods.add(doc.text(name));
      final group = (doc.parents[nodeId], match![2]!);
      (levels[group] ??= {}).add(level.replaceFirst(RegExp('^0+'), ''));
    }
    final included =
        !isCollision && (level == null || !level.contains(RegExp('[1-9]')));
    if (included &&
        (unknownVisibility.contains(nodeId) ||
            _extensions(node).containsKey('EXT_mesh_gpu_instancing'))) {
      knownGeometry = false;
    }
    final primitives = _array(mesh, 'primitives');
    if (primitives.isEmpty) throw _invalid;
    doc.charge(primitives.length);
    final targets = _array(_object(primitives.first), 'targets').length;
    final weights = _array(
      node.containsKey('weights') ? node : mesh,
      'weights',
    );
    if (weights.isNotEmpty && weights.length != targets) throw _invalid;
    if (included && meshes.add(meshId)) morphTargets += targets;
    final skin = included && node.containsKey('skin')
        ? _skin(_ref(node['skin'], skins))
        : null;
    if (included && targets > 0 && skin == null) unsafeMorph = true;
    var v = 0, t = 0;
    for (final entry in primitives) {
      final primitive = _object(entry);
      final attributes = _object(primitive['attributes']);
      final positions = _position(attributes['POSITION']);
      final indices = primitive.containsKey('indices')
          ? doc.stream(primitive['indices'], 'SCALAR', const {5121, 5123, 5125})
          : null;
      if (indices?.normalized == true) throw _invalid;
      final n = indices?.count ?? positions.count;
      final mode = primitive.containsKey('mode')
          ? _uint(primitive['mode'], 6)
          : 4;
      v += positions.count;
      t += switch (mode) {
        0 => 0,
        1 when n.isEven => 0,
        2 || 3 when n >= 2 => 0,
        4 when n % 3 == 0 => n ~/ 3,
        5 || 6 when n >= 3 => n - 2,
        _ => throw _invalid,
      };
      if (_array(primitive, 'targets').length != targets) throw _invalid;
      if (indices?.bytes != null) {
        doc.charge(n);
        for (var i = 0; i < n; i++) {
          if (indices!.read(i, 0) >= positions.count) throw _invalid;
        }
      }
      if (!included) continue;
      final draco = _extensions(primitive)
          .containsKey('KHR_draco_mesh_compression');
      final deltas = <(_Stream, double)>[];
      doc.charge(targets);
      for (final (i, value) in _array(primitive, 'targets').indexed) {
        final weight = weights.isEmpty ? 0.0 : _finite(weights[i]);
        if (weight != 0) unsafeMorph = true;
        final target = _object(value);
        if (weight == 0 || !target.containsKey('POSITION')) continue;
        final delta = _position(target['POSITION'], count: positions.count);
        if (delta.bytes == null) knownSize = false;
        deltas.add((delta, weight));
      }
      final sets = <(_Stream, _Stream)>[];
      if (skin != null) {
        doc.charge(attributes.length);
        var next = 0;
        while (attributes.containsKey('JOINTS_$next') ||
            attributes.containsKey('WEIGHTS_$next')) {
          final joints = doc.stream(
            attributes['JOINTS_$next'],
            'VEC4',
            const {5121, 5123},
            count: positions.count,
            vertex: true,
          );
          final weights = doc.stream(
            attributes['WEIGHTS_$next'],
            'VEC4',
            const {5121, 5123, 5126},
            count: positions.count,
            vertex: true,
          );
          if (joints.normalized ||
              (weights.component != 5126 && !weights.normalized)) {
            throw _invalid;
          }
          if (joints.bytes == null || weights.bytes == null) {
            knownInfluences = false;
          }
          sets.add((joints, weights));
          next++;
        }
        if (attributes.keys
                .where(
                  (k) => k.startsWith('JOINTS_') || k.startsWith('WEIGHTS_'),
                )
                .length !=
            2 * next) {
          throw _invalid;
        }
        if (sets.isEmpty) {
          if (!draco) throw _invalid;
          knownInfluences = false;
        }
        if (!knownInfluences) knownSize = false;
      }
      if (positions.bytes == null ||
          (indices != null && indices.bytes == null)) {
        knownSize = false;
      }
      _scan(positions, indices, world[nodeId]!, deltas, skin, sets);
    }
    if (included) {
      includedNodes?.add(nodeId);
      if (overFour > priorOverFour) doc.warnings.add('influences', name);
      vertices += v;
      triangles += t;
    }
    rows.add({
      'name': name,
      'role': isCollision
          ? 'Collision'
          : level != null
          ? 'LOD $level'
          : '',
      'triangles': t,
      'vertices': v,
      'morphTargets': targets,
    });
  }

  _Stream _position(Object? id, {int? count}) => doc.stream(
    id,
    'VEC3',
    quantized ? const {5120, 5121, 5122, 5123, 5126} : const {5126},
    count: count,
    vertex: true,
  );

  List<Matrix4> _skin(int id) {
    usedSkins.add(id);
    final skin = _object(skins[id]);
    final joints = _array(skin, 'joints');
    if (joints.isEmpty || joints.length > doc.nodes.length) throw _invalid;
    doc.charge(joints.length);
    final binds = skin.containsKey('inverseBindMatrices')
        ? doc.stream(skin['inverseBindMatrices'], 'MAT4', const {5126})
        : null;
    if (binds != null && binds.count < joints.length) throw _invalid;
    if (binds != null && binds.bytes == null) knownSize = false;
    final ids = <int>{};
    return List.generate(joints.length, (i) {
      final joint = _ref(joints[i], doc.nodes);
      if (!ids.add(joint)) throw _invalid;
      bones.add(joint);
      final matrix = world[joint]!;
      if (binds == null || binds.bytes == null) return matrix;
      final bind = Matrix4.zero();
      for (var c = 0; c < 16; c++) {
        bind.storage[c] = binds.read(i, c);
      }
      return matrix.multiplied(bind);
    });
  }

  void _scan(
    _Stream positions,
    _Stream? indices,
    Matrix4 matrix,
    List<(_Stream, double)> deltas,
    List<Matrix4>? skin,
    List<(_Stream, _Stream)> sets,
  ) {
    final distinct = <int>{};
    if (skin != null && knownInfluences) {
      doc.charge(positions.count * sets.length * 2);
      for (var i = 0; i < positions.count; i++) {
        distinct.clear();
        for (final (joints, weights) in sets) {
          for (var c = 0; c < 4; c++) {
            final joint = joints.read(i, c).toInt();
            final weight = weights.read(i, c);
            if (joint >= skin.length || weight < 0) throw _invalid;
            if (weight > 0) distinct.add(joint);
          }
        }
        if (distinct.isEmpty) knownSize = false;
        maximum = math.max(maximum, distinct.length);
        if (distinct.length > 4) overFour++;
      }
    }
    if (!knownSize) return;
    final n = indices?.count ?? positions.count;
    doc.charge(
      n * (1 + deltas.length + 2 * sets.length + (indices == null ? 0 : 1)),
    );
    final p = Vector3.zero(), temp = Vector3.zero(), sum = Vector3.zero();
    for (var k = 0; k < n; k++) {
      final i = indices?.read(k, 0).toInt() ?? k;
      for (var c = 0; c < 3; c++) {
        var value = positions.read(i, c);
        for (final (delta, weight) in deltas) {
          value += delta.read(i, c) * weight;
        }
        p[c] = _finite(value);
      }
      if (skin == null) {
        matrix.transform3(p);
      } else {
        sum.setZero();
        var total = 0.0;
        for (final (joints, weights) in sets) {
          for (var c = 0; c < 4; c++) {
            final weight = weights.read(i, c);
            if (weight == 0) continue;
            temp.setFrom(p);
            skin[joints.read(i, c).toInt()].transform3(temp);
            sum.addScaled(temp, weight);
            total += weight;
          }
        }
        p.setFrom(sum);
        p.scale(1 / _finite(total));
      }
      for (var c = 0; c < 3; c++) {
        final value = _finite(p[c]);
        low[c] = math.min(low[c], value);
        high[c] = math.max(high[c], value);
      }
    }
  }
}
