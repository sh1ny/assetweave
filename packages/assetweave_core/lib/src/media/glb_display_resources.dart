part of 'glb.dart';

extension _DisplayResources on _Display {
  List<int> pictures() {
    final images = _array(root, 'images');
    final textures = _array(root, 'textures');
    final samplers = _array(root, 'samplers');
    final sizes = <(int, int)?>[];
    final lengths = <int>[];
    var encoded = 0;
    for (final value in images) {
      final image = _object(value);
      if (image.containsKey('uri')) {
        final uri = image['uri'];
        if (uri is! String ||
            uri.trimLeft().toLowerCase().startsWith('data:') ||
            image.containsKey('bufferView')) {
          throw _invalid;
        }
        sizes.add(null);
        lengths.add(0);
        continue;
      }
      final view = _object(doc.views[_ref(image['bufferView'], doc.views)]);
      final data = doc.data(view)!;
      // Charge each embedded image before walking its header, even if its
      // view overlaps another one or no material uses it.
      lengths.add(data.lengthInBytes);
      _check('encoded pictures', encoded += data.lengthInBytes, memberLimit);
      final dimensions = doc._dimensions(data);
      if (dimensions == null) {
        throw _invalid;
      }
      final (width, height) = dimensions;
      _check('picture axis', math.max(width, height), 4096);
      final signature = data.getUint32(0);
      if (signature == 0x89504e47) {
        if (image['mimeType'] != 'image/png') {
          throw _invalid;
        }
        // A broken payload may still use the renderer's white placeholder.
        // Do not hand a second header or animated canvas to the codec.
        for (var offset = 33; offset + 12 <= data.lengthInBytes;) {
          final tag = data.getUint32(offset + 4);
          if (tag == 0x49484452 || tag == 0x6163544c) {
            throw _invalid;
          }
          offset += 12 + data.getUint32(offset);
        }
      } else if (signature == 0x52494646) {
        if (image['mimeType'] != 'image/webp') {
          throw _invalid;
        }
        _webp(data, dimensions);
      } else {
        if (image['mimeType'] != 'image/jpeg') {
          throw _invalid;
        }
        _jpeg(data);
      }
      sizes.add(dimensions);
    }
    var pixels = 0;
    final sources = <int>[];
    final selectedImages = <int>{};
    for (final value in textures) {
      final texture = _object(value);
      if (texture.containsKey('sampler')) _ref(texture['sampler'], samplers);
      final ext = _extensions(texture);
      if (ext.containsKey('KHR_texture_basisu')) {
        throw _invalid;
      }
      if (texture.containsKey('source')) _ref(texture['source'], images);
      final selected = ext.containsKey('EXT_texture_webp')
          ? _object(ext['EXT_texture_webp'])
          : texture;
      final id = _ref(selected['source'], images);
      sources.add(id);
      if (sizes[id] case (final w, final h)) {
        if (!selectedImages.add(id)) {
          _check('encoded pictures', encoded += lengths[id], memberLimit);
        }
        _check('texture pixels', pixels += w * h, 160 << 20);
      }
    }
    void slots(Object? value) {
      if (value is! _Json) return;
      for (final entry in value.entries) {
        if (entry.key.endsWith('Texture')) {
          final slot = _object(entry.value);
          _ref(slot['index'], textures);
          if (slot.containsKey('texCoord')) _uint(slot['texCoord'], 1);
        } else {
          slots(entry.value);
        }
      }
    }

    for (final value in materials) {
      final material = _object(value);
      slots(material);
      if ((material['alphaMode'] ?? 'OPAQUE') != 'OPAQUE') opaque = false;
    }
    return sources;
  }

  void _webp(ByteData data, (int, int) size) {
    if (data.lengthInBytes < 20 ||
        data.getUint32(4, Endian.little) + 8 != data.lengthInBytes) {
      throw _invalid;
    }
    var found = false;
    for (var at = 12; at + 8 <= data.lengthInBytes;) {
      final tag = data.getUint32(at);
      final n = data.getUint32(at + 4, Endian.little);
      final start = at + 8;
      if (n > data.lengthInBytes - start ||
          tag == 0x414e494d ||
          tag == 0x414e4d46) {
        throw _invalid;
      }
      if (tag == 0x56503858 &&
          (at != 12 || n != 10 || data.getUint8(start) & 2 != 0)) {
        throw _invalid;
      }
      if (tag == 0x56503820 || tag == 0x5650384c) {
        if (found) {
          throw _invalid;
        }
        found = true;
        if (tag == 0x56503820) {
          if (n < 10 ||
              (
                    data.getUint16(start + 6, Endian.little) & 16383,
                    data.getUint16(start + 8, Endian.little) & 16383,
                  ) !=
                  size) {
            throw _invalid;
          }
        } else {
          if (n < 5) {
            throw _invalid;
          }
          final packed = data.getUint32(start + 1, Endian.little);
          if ((1 + (packed & 16383), 1 + ((packed >> 14) & 16383)) != size) {
            throw _invalid;
          }
        }
      }
      at = start + n + (n & 1);
    }
    if (!found) {
      throw _invalid;
    }
  }

  void _jpeg(ByteData data) {
    var seen = false;
    for (var i = 2; i + 4 <= data.lengthInBytes;) {
      if (data.getUint8(i) != 255) {
        throw _invalid;
      }
      final marker = data.getUint8(i + 1);
      if (marker == 255) {
        i++;
        continue;
      }
      if (marker == 0xda || marker == 0xd9) break;
      if (marker >= 0xc0 &&
          marker <= 0xcf &&
          marker != 0xc4 &&
          marker != 0xc8 &&
          marker != 0xcc) {
        if (seen) {
          throw _invalid;
        }
        seen = true;
      }
      final length = data.getUint16(i + 2);
      if (length < 2) {
        throw _invalid;
      }
      i += length + 2;
    }
    if (!seen) {
      throw _invalid;
    }
  }

  void animations(int poses) {
    for (final value in _array(root, 'animations')) {
      final clip = _object(value);
      final samplers = _array(clip, 'samplers');
      final inputs = <_Stream>[];
      final modes = <String>[];
      final outputs = <int>[];
      for (final value in samplers) {
        final sampler = _object(value);
        final mode = sampler['interpolation'] ?? 'LINEAR';
        if (mode != 'STEP' && mode != 'LINEAR' && mode != 'CUBICSPLINE') {
          throw _invalid;
        }
        modes.add(mode as String);
        inputs.add(stream(sampler['input'], 'SCALAR', const {5126}));
        outputs.add(_ref(sampler['output'], streams));
      }
      final times = <double>{};
      final steps = <double>{};
      final sampled = <(int, String)>{};
      final targets = <(int, String)>{};
      for (final value in _array(clip, 'channels')) {
        final channel = _object(value);
        final index = _ref(channel['sampler'], samplers);
        final target = _object(channel['target']);
        final node = _ref(target['node'], doc.nodes);
        final path = target['path'];
        final shape = switch (path) {
          'rotation' => 'VEC4',
          'scale' || 'translation' => 'VEC3',
          'weights' => 'SCALAR',
          _ => throw _invalid,
        };
        if (!targets.add((node, path as String))) {
          throw _invalid;
        }
        var factor = modes[index] == 'CUBICSPLINE' ? 3 : 1;
        if (path == 'weights') {
          final mesh = _object(
            doc.meshes[_ref(_object(doc.nodes[node])['mesh'], doc.meshes)],
          );
          factor *= _array(
            _object(_array(mesh, 'primitives').first),
            'targets',
          ).length;
        }
        final input = inputs[index];
        final output = stream(outputs[index], shape, const {
          5126,
        }, count: input.count * factor);
        allocate(
          input.count * 4 + output.count * components[outputs[index]] * 4,
        );
        if (poses == 0 ||
            path == 'weights' ||
            !sampled.add((index, modes[index]))) {
          continue;
        }
        double previous = -1;
        for (var i = 0; i < input.count; i++) {
          final time = input.read(i, 0);
          if (time <= previous) {
            throw _invalid;
          }
          if (times.add(time)) visit(poses);
          if (i > 0 && modes[index] == 'STEP' && steps.add(time)) {
            visit(poses);
          }
          if (i > 0 && modes[index] == 'CUBICSPLINE') {
            for (var k = 1; k < 8; k++) {
              if (times.add(previous + (time - previous) * k / 8)) {
                visit(poses);
              }
            }
          }
          previous = time;
        }
      }
    }
  }
}
