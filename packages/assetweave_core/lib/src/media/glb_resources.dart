part of 'glb.dart';

extension _Resources on _Document {
  List<_Json> declarations() {
    Set<String> names(String key) {
      final names = <String>{};
      for (final entry in _array(root, key)) {
        if (entry is! String || entry.isEmpty || !names.add(entry)) {
          throw _invalid;
        }
        requireContentUnicode(entry);
      }
      return names;
    }

    final used = names('extensionsUsed');
    final required = names('extensionsRequired');
    return [
      for (final name in {...used, ...required})
        {'name': text(name), 'required': required.contains(name)},
    ];
  }

  List<_Json> clips() {
    final result = <_Json>[];
    for (final (index, value) in _array(root, 'animations').indexed) {
      final clip = _object(value);
      final samplers = _array(clip, 'samplers');
      final channels = _array(clip, 'channels');
      if (channels.isEmpty) throw _invalid;
      final seen = <int>{};
      var known = true;
      var seconds = 0.0;
      for (final value in channels) {
        final channel = _object(value);
        final target = _object(channel['target']);
        if (target.containsKey('node')) _ref(target['node'], nodes);
        final id = _ref(channel['sampler'], samplers);
        if (!seen.add(id)) continue;
        final sampler = _object(samplers[id]);
        _ref(sampler['output'], accessors);
        final times = stream(sampler['input'], 'SCALAR', const {5126});
        if (times.bytes == null) {
          known = false;
          continue;
        }
        charge(times.count);
        var last = -1.0;
        for (var i = 0; i < times.count; i++) {
          final time = times.read(i, 0);
          if (time < 0 || time <= last) throw _invalid;
          last = time;
        }
        seconds = math.max(last, seconds);
      }
      result.add({
        'name': text(_name(clip, 'Clip ${index + 1}')),
        'seconds': known ? seconds : null,
      });
    }
    return result;
  }

  List<_Json> textures(List<Object?> materials) {
    final textures = _array(root, 'textures');
    final images = _array(root, 'images');
    final slots = List.generate(textures.length, (_) => <String>{});
    void attach(_Json item, String key, List<String> labels) {
      if (!item.containsKey(key)) return;
      final index = _ref(_object(item[key])['index'], textures);
      slots[index].addAll(labels);
    }

    for (final value in materials) {
      final material = _object(value);
      if (material.containsKey('pbrMetallicRoughness')) {
        final pbr = _object(material['pbrMetallicRoughness']);
        attach(pbr, 'baseColorTexture', const ['Base colour']);
        attach(pbr, 'metallicRoughnessTexture', const ['Metal', 'rough']);
      }
      attach(material, 'normalTexture', const ['Normal']);
      attach(material, 'occlusionTexture', const ['AO']);
      attach(material, 'emissiveTexture', const ['Emissive']);
    }
    final rows = <(int, int, _Json)>[];
    for (final (i, value) in textures.indexed) {
      final texture = _object(value);
      final extensions = _extensions(texture);
      final source = texture.containsKey('source')
          ? texture
          : extensions.containsKey('EXT_texture_webp')
          ? _object(extensions['EXT_texture_webp'])
          : null;
      (int, int)? size;
      var name = 'Texture ${i + 1}';
      if (source != null) {
        final image = _object(images[_ref(source['source'], images)]);
        name = _name(image, name);
        if (image.containsKey('bufferView')) {
          final view = _object(views[_ref(image['bufferView'], views)]);
          final bytes = data(view);
          if (bytes != null) size = _dimensions(bytes);
        } else if (image['uri'] is! String) {
          throw _invalid;
        }
      }
      final longest = size == null ? 0 : math.max(size.$1, size.$2);
      rows.add((
        longest,
        i,
        {
          'name': text(_name(texture, name)),
          'slots': slots[i].toList(),
          'width': size?.$1,
          'height': size?.$2,
        },
      ));
    }
    rows.sort(
      (a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : b.$1.compareTo(a.$1),
    );
    return [for (final row in rows) row.$3];
  }

  // Read only dimension fields. A decoder may allocate a full canvas even
  // when its caller requests metadata alone.
  (int, int)? _dimensions(ByteData b) {
    final length = b.lengthInBytes;
    charge(math.min(30, length));
    (int, int)? valid(int w, int h) => w > 0 && h > 0 ? (w, h) : null;
    if (length >= 24 &&
        b.getUint32(0) == 0x89504e47 &&
        b.getUint32(4) == 0x0d0a1a0a &&
        b.getUint32(8) == 13 &&
        b.getUint32(12) == 0x49484452) {
      return valid(b.getUint32(16), b.getUint32(20));
    }
    if (length >= 25 &&
        b.getUint32(0) == 0x52494646 &&
        b.getUint32(8) == 0x57454250) {
      int u24(int p) =>
          b.getUint16(p, Endian.little) + (b.getUint8(p + 2) << 16);
      switch (b.getUint32(12)) {
        case 0x56503858 when length >= 30:
          return (1 + u24(24), 1 + u24(27));
        case 0x5650384c when b.getUint8(20) == 47:
          final bits = b.getUint32(21, Endian.little);
          return (1 + (bits & 16383), 1 + ((bits >> 14) & 16383));
        case 0x56503820 when length >= 30 && u24(23) == 0x2a019d:
          return valid(
            b.getUint16(26, Endian.little) & 16383,
            b.getUint16(28, Endian.little) & 16383,
          );
      }
    }
    if (length < 4 || b.getUint16(0) != 0xffd8) return null;
    var at = 2;
    while (at + 4 <= length && b.getUint8(at) == 255) {
      charge(4);
      final code = b.getUint8(at + 1);
      if (code == 255) {
        at++;
        continue;
      }
      if (code == 0xda || code == 0xd9) break;
      final size = b.getUint16(at + 2);
      if (size < 2 || size > length - at - 2) break;
      if (code >= 0xc0 &&
          code <= 0xcf &&
          code != 0xc4 &&
          code != 0xc8 &&
          code != 0xcc &&
          size >= 7) {
        charge(4);
        return valid(b.getUint16(at + 7), b.getUint16(at + 5));
      }
      at += 2 + size;
    }
    return null;
  }
}
