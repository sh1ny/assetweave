import 'dart:convert';
import 'dart:typed_data';

// A broken header or chunk must reach the loader, not fail this guard.
void guardCount(Uint8List bytes) {
  if (bytes.length < 20) return;
  final length = ByteData.sublistView(bytes).getUint32(12, Endian.little);
  if (length > bytes.length - 20) return;
  Object? json;
  try {
    json = jsonDecode(
      utf8.decode(Uint8List.sublistView(bytes, 20, 20 + length)),
    );
  } on FormatException {
    return;
  }
  if (json case {'accessors': final List<Object?> items}) {
    for (final item in items) {
      if (item case {'count': int count} when count >= 0x7fffffff) {
        throw const FormatException('Unsafe accessor count');
      }
    }
  }
}

class RasterLog {
  final pending = <int>{};
  final completed = <int>[];
  void painted(int frame, int before, int after) {
    if (before == after) pending.add(frame);
  }

  void rasterized(int frame, int finish) {
    if (pending.remove(frame)) completed.add(finish);
  }
}
