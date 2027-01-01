import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' as archive;
import 'package:image/image.dart' as image;

import 'media_types.dart';

const pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];
const _ihdr = 0x49484452;
const _plte = 0x504c5445;
const _trns = 0x74524e53;
const _idat = 0x49444154;
const _iend = 0x49454e44;
const _invalid = FormatException('Invalid PNG');

/// Absolute start of a DEFLATE copy within already written output.
int pngCopyStart(int written, int distance, int windowLimit) {
  if (distance > written || distance > windowLimit) throw _invalid;
  return written - distance;
}

/// Validates the still image without inflating ancillary metadata. Raster
/// decoding only sees the chunks that describe the still's pixel data.
image.Image? validatePng(Uint8List bytes, int width, int height, bool render) {
  final view = ByteData.sublistView(bytes);
  if (bytes.length < 45 ||
      view.getUint32(8) != 13 ||
      view.getUint32(12) != _ihdr ||
      width == 0 ||
      height == 0) {
    throw _invalid;
  }
  final depth = bytes[24];
  final color = bytes[25];
  final channels = switch (color) {
    0 || 3 => 1,
    2 => 3,
    4 => 2,
    6 => 4,
    _ => 0,
  };
  final validDepth = switch (color) {
    0 => const [1, 2, 4, 8, 16].contains(depth),
    3 => const [1, 2, 4, 8].contains(depth),
    _ => depth == 8 || depth == 16,
  };
  final interlace = bytes[28];
  if (channels == 0 ||
      !validDepth ||
      bytes[26] != 0 ||
      bytes[27] != 0 ||
      interlace > 1) {
    throw _invalid;
  }
  var offset = 8;
  var palette = 0;
  var transparent = false;
  var imageEnded = false;
  var omitted = 0;
  var firstIdat = 0;
  var encodedLength = 0;
  var idats = 0;
  while (offset + 12 <= bytes.length) {
    final count = view.getUint32(offset);
    final kind = view.getUint32(offset + 4);
    final start = offset + 8;
    final end = start + count;
    if (count > 0x7fffffff ||
        end + 4 > bytes.length ||
        !_chunkType(bytes, offset + 4) ||
        _crc(bytes, offset + 4, end) != view.getUint32(end)) {
      throw _invalid;
    }
    if (kind != _idat && firstIdat != 0) imageEnded = true;
    switch (kind) {
      case _ihdr:
        if (offset != 8) throw _invalid;
      case _plte:
        if (palette != 0 ||
            firstIdat != 0 ||
            transparent ||
            color == 0 ||
            color == 4 ||
            count == 0 ||
            count > 768 ||
            count % 3 != 0) {
          throw _invalid;
        }
        palette = count ~/ 3;
        if (color == 3 && palette > 1 << depth) throw _invalid;
      case _trns:
        final valid = switch (color) {
          0 => count == 2 && view.getUint16(start) < 1 << depth,
          2 =>
            count == 6 &&
                view.getUint16(start) < 1 << depth &&
                view.getUint16(start + 2) < 1 << depth &&
                view.getUint16(start + 4) < 1 << depth,
          3 => palette != 0 && count > 0 && count <= palette,
          _ => false,
        };
        if (transparent || firstIdat != 0 || !valid) throw _invalid;
        transparent = true;
      case _idat:
        if (imageEnded || (color == 3 && palette == 0)) throw _invalid;
        if (firstIdat == 0) firstIdat = offset;
        encodedLength += count;
        idats++;
      case _iend:
        if (count != 0 || end + 4 != bytes.length || firstIdat == 0) {
          throw _invalid;
        }
        final encoded = _joinData(bytes, view, firstIdat, encodedLength);
        _inflate(
          encoded,
          _Scanlines(
            width,
            height,
            depth * channels,
            interlace,
            color == 3 ? palette : 0,
          ),
        );
        if (!render) return null;
        final safe = omitted == 0 && idats == 1
            ? bytes
            : _pixelChunks(
                bytes,
                view,
                firstIdat,
                encoded,
                bytes.length - omitted - 12 * (idats - 1),
              );
        final raster = image.PngDecoder(maxPixels: mediaPngPixels)
            .decode(safe, frame: 0);
        if (raster == null) throw _invalid;
        return raster;
      default:
        if (bytes[offset + 4] & 32 == 0) {
          throw _invalid; // Unknown critical chunk.
        }
        omitted += count + 12;
    }
    offset = end + 4;
  }
  throw _invalid;
}

Uint8List _joinData(Uint8List bytes, ByteData view, int offset, int length) {
  final firstLength = view.getUint32(offset);
  if (firstLength == length) {
    return Uint8List.sublistView(bytes, offset + 8, offset + 8 + length);
  }
  final result = Uint8List(length);
  for (var target = 0; target < length;) {
    final count = view.getUint32(offset);
    result.setRange(target, target + count, bytes, offset + 8);
    target += count;
    offset += count + 12;
  }
  return result;
}

void _inflate(Uint8List encoded, _Scanlines scan) {
  if (encoded.length < 6) throw _invalid;
  final cmf = encoded[0];
  final flags = encoded[1];
  if (cmf & 15 != 8 ||
      cmf >> 4 > 7 ||
      flags & 32 != 0 ||
      ((cmf << 8) | flags) % 31 != 0) {
    throw _invalid;
  }
  final end = encoded.length - 4;
  final input = archive.InputMemoryStream(
    Uint8List.sublistView(encoded, 2, end),
  );
  final output = _DeflateWindow(scan, 256 << (cmf >> 4));
  final inflate = archive.Inflate.lazy(input, output: output);
  try {
    while (inflate.inflateBlock()) {}
  } on archive.ArchiveException {
    throw _invalid;
  }
  output.flush();
  scan.close();
  if (!input.isEOS ||
      output.adler != ByteData.sublistView(encoded).getUint32(end)) {
    throw _invalid;
  }
}

/// Keep only history DEFLATE can actually refer to. The row verifier sees each
/// expanded byte once, and can reject overflowing output without allocating
/// space for it. Inspect the DEFLATE end as well as Adler-32: dart:io accepts
/// both truncated zlib trailers and extra data after the stream.
final class _DeflateWindow extends archive.OutputStream {
  _DeflateWindow(this._scan, this._maxDistance)
    : super(byteOrder: archive.ByteOrder.bigEndian);

  static const _size = 32768;
  static const _mask = _size - 1;
  final _window = Uint8List(_size);
  final _Scanlines _scan;
  final int _maxDistance;
  int _length = 0;
  int _emitted = 0;
  int adler = 1;

  @override
  int get length => _length;

  @override
  void writeByte(int value) {
    _window[_length++ & _mask] = value;
    if (_length & _mask == 0) flush();
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final end = length ?? bytes.length;
    for (var offset = 0; offset < end;) {
      final start = _length & _mask;
      final count = (_size - start).clamp(0, end - offset);
      _window.setRange(start, start + count, bytes, offset);
      _length += count;
      offset += count;
      if (_length & _mask == 0) flush();
    }
  }

  @override
  void writeStream(archive.InputStream stream) =>
      writeBytes(stream.toUint8List());

  @override
  void writeBackReference(int distance, int count) {
    var match = pngCopyStart(_length, distance, _maxDistance);
    while (count-- > 0) {
      writeByte(_window[match++ & _mask]);
    }
  }

  @override
  void flush() {
    if (_emitted == _length) return;
    final start = _emitted & _mask;
    final end = start + _length - _emitted;
    final bytes = Uint8List.sublistView(_window, start, end);
    _scan.add(bytes);
    adler = archive.getAdler32(bytes, adler);
    _emitted = _length;
  }

  @override
  void clear() => throw UnsupportedError('PNG inflate output is append-only.');

  @override
  Uint8List subset(int start, [int? end]) =>
      throw UnsupportedError('Use bounded DEFLATE back references.');
}

// Hand the raster decoder only the required picture chunks and one IDAT.
// The grammar pass already checked the order and CRC of every source chunk.
Uint8List _pixelChunks(
  Uint8List bytes,
  ByteData view,
  int firstIdat,
  Uint8List encoded,
  int length,
) {
  final result = Uint8List(length)..setRange(0, 8, bytes);
  var dest = 8;
  for (var start = 8; start < firstIdat;) {
    final end = start + 12 + view.getUint32(start);
    switch (view.getUint32(start + 4)) {
      case _ihdr || _plte || _trns:
        result.setRange(dest, dest + end - start, bytes, start);
        dest += end - start;
    }
    start = end;
  }
  final output = ByteData.sublistView(result)
    ..setUint32(dest, encoded.length)
    ..setUint32(dest + 4, _idat);
  final end = dest + 8 + encoded.length;
  result.setRange(dest + 8, end, encoded);
  output.setUint32(end, _crc(result, dest + 4, end));
  result.setRange(end + 4, length, bytes, bytes.length - 12);
  return result;
}

bool _chunkType(Uint8List bytes, int start) {
  for (var i = 0; i < 4; i++) {
    final code = bytes[start + i];
    if (code >= 65 && code <= 90) continue;
    if (i == 2 || code < 97 || code > 122) return false;
  }
  return true;
}

final _crcTable = Uint32List.fromList(
  List.generate(256, (initial) {
    var value = initial;
    for (var bit = 0; bit < 8; bit++) {
      value = (value >>> 1) ^ ((value & 1) == 1 ? 0xedb88320 : 0);
    }
    return value;
  }),
);

int _crc(Uint8List bytes, int start, int end) {
  var crc = 0xffffffff;
  for (var i = start; i < end; i++) {
    crc = (crc >>> 8) ^ _crcTable[(crc ^ bytes[i]) & 255];
  }
  return crc ^ 0xffffffff;
}

const _adam7 = [
  (0, 0, 8, 8),
  (4, 0, 8, 8),
  (0, 4, 4, 8),
  (2, 0, 4, 4),
  (0, 2, 2, 4),
  (1, 0, 2, 2),
  (0, 1, 1, 2),
];

/// Streaming ceiling: exactly the expected filtered rows. All byte values
/// decode for a non-indexed colour type; indexed rows must also use real
/// palette entries, so reconstruct only those rows here.
final class _Scanlines extends ByteConversionSink {
  _Scanlines(
    this._width,
    this._height,
    this._bits,
    int interlace,
    this._palette,
  ) : _passes = interlace == 0 ? const [(0, 0, 1, 1)] : _adam7,
      _prior = Uint8List(_palette == 0 ? 0 : (_width * _bits + 7) ~/ 8),
      _current = Uint8List(_palette == 0 ? 0 : (_width * _bits + 7) ~/ 8) {
    _nextPass();
  }

  final int _width;
  final int _height;
  final int _bits;
  final int _palette;
  final List<(int, int, int, int)> _passes;
  Uint8List _prior;
  Uint8List _current;
  int _pass = 0;
  int _columns = 0;
  int _rows = 0;
  int _rowBytes = 0;
  int _column = -1;
  int _filter = 0;
  bool _closed = false;

  void _nextPass() {
    while (_pass < _passes.length) {
      final (x, y, dx, dy) = _passes[_pass++];
      if (_width <= x || _height <= y) continue;
      _columns = (_width - x + dx - 1) ~/ dx;
      _rows = (_height - y + dy - 1) ~/ dy;
      _rowBytes = (_columns * _bits + 7) ~/ 8;
      if (_palette != 0) _prior.fillRange(0, _rowBytes, 0);
      return;
    }
  }

  @override
  void add(List<int> chunk) => addSlice(chunk, 0, chunk.length, false);

  @override
  void addSlice(List<int> chunk, int start, int end, bool isLast) {
    for (var i = start; i < end;) {
      if (_rows == 0) throw _invalid;
      if (_column == -1) {
        _filter = chunk[i++];
        if (_filter > 4) throw _invalid;
        _column = 0;
      }
      final count = (_rowBytes - _column).clamp(0, end - i);
      if (_palette != 0) {
        for (var at = 0; at < count; at++) {
          final index = _column + at;
          final left = index == 0 ? 0 : _current[index - 1];
          final above = _prior[index];
          final upper = index == 0 ? 0 : _prior[index - 1];
          final predicted = switch (_filter) {
            0 => 0,
            1 => left,
            2 => above,
            3 => (left + above) ~/ 2,
            _ => _paeth(left, above, upper),
          };
          _current[index] = (chunk[i + at] + predicted) & 255;
        }
      }
      i += count;
      _column += count;
      if (_column == _rowBytes) {
        if (_palette != 0) {
          final mask = (1 << _bits) - 1;
          for (var col = 0; col < _columns; col++) {
            final bit = col * _bits;
            if ((_current[bit ~/ 8] >> (8 - _bits - bit % 8)) & mask >=
                _palette) {
              throw _invalid;
            }
          }
          final previous = _prior;
          _prior = _current;
          _current = previous;
        }
        _column = -1;
        if (--_rows == 0) _nextPass();
      }
    }
    if (isLast) close();
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    if (_rows != 0 || _column != -1) throw _invalid;
  }
}

int _paeth(int left, int above, int upper) {
  final l = (above - upper).abs();
  final a = (left - upper).abs();
  final u = (left + above - 2 * upper).abs();
  if (l <= a && l <= u) return left;
  return a <= u ? above : upper;
}
