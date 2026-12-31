part of 'glb.dart';

double _finite(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : throw _invalid;
_Json _extensions(_Json item) =>
    item.containsKey('extensions') ? _object(item['extensions']) : const {};

extension _Streams on _Document {
  ByteData? data(_Json view) {
    final index = _ref(view['buffer'], buffers);
    if (index != 0 || _object(buffers[index]).containsKey('uri')) return null;
    final extensions = _extensions(view);
    if (extensions.containsKey('EXT_meshopt_compression') ||
        extensions.containsKey('KHR_meshopt_compression')) {
      return null;
    }
    final start = _offset(view);
    return ByteData.sublistView(bin!, start, start + _uint(view['byteLength']));
  }

  _Stream stream(
    Object? index,
    String shape,
    Set<int> allowed, {
    int? count,
    bool vertex = false,
    bool aligned = true,
  }) {
    final a = _object(accessors[_ref(index, accessors)]);
    final component = _uint(a['componentType']);
    final n = _uint(a['count']);
    if (n == 0 ||
        (count != null && n != count) ||
        a['type'] != shape ||
        !allowed.contains(component)) {
      throw _invalid;
    }
    final normalized = a.containsKey('normalized') ? a['normalized'] : false;
    if (normalized is! bool ||
        (normalized && (component == 5126 || component == 5125))) {
      throw _invalid;
    }
    final size = switch (component) {
      5120 || 5121 => 1,
      5122 || 5123 => 2,
      _ => 4,
    };
    final width =
        size *
        switch (shape) {
          'SCALAR' => 1,
          'VEC2' => 2,
          'VEC3' => 3,
          'VEC4' => 4,
          'MAT4' => 16,
          _ => throw _invalid,
        };
    final offset = _offset(a);
    var stride = width;
    ByteData? bytes;
    if (a.containsKey('bufferView')) {
      final view = _object(views[_ref(a['bufferView'], views)]);
      if (view.containsKey('byteStride')) {
        if (!vertex) throw _invalid;
        stride = _uint(view['byteStride']);
      }
      final remaining = _uint(view['byteLength']) - offset;
      if (stride < width ||
          stride % size != 0 ||
          offset % size != 0 ||
          (_offset(view) + offset) % size != 0 ||
          (vertex && aligned && (offset % 4 != 0 || stride % 4 != 0)) ||
          remaining < width ||
          n - 1 > (remaining - width) ~/ stride) {
        throw _invalid;
      }
      if (!a.containsKey('sparse')) bytes = data(view);
    } else if (offset != 0) {
      throw _invalid;
    }
    return _Stream(bytes, n, offset, stride, size, component, normalized);
  }
}

final class _Stream {
  const _Stream(
    this.bytes,
    this.count,
    this.offset,
    this.stride,
    this.size,
    this.component,
    this.normalized,
  );
  final ByteData? bytes;
  final int count, offset, stride, size, component;
  final bool normalized;

  double read(int index, int channel) {
    final p = offset + index * stride + channel * size;
    final b = bytes!;
    if (component == 5126) return _finite(b.getFloat32(p, Endian.little));
    final value = switch (component) {
      5120 => b.getInt8(p),
      5121 => b.getUint8(p),
      5122 => b.getInt16(p, Endian.little),
      5123 => b.getUint16(p, Endian.little),
      5125 => b.getUint32(p, Endian.little),
      _ => throw _invalid,
    };
    if (!normalized) return value.toDouble();
    return switch (component) {
      5120 => math.max(-1.0, value / 127),
      5121 => value / 255,
      5122 => math.max(-1.0, value / 32767),
      5123 => value / 65535,
      _ => throw _invalid,
    };
  }
}
