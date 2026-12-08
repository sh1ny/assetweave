import 'dart:typed_data';

import 'package:image/image.dart' as image;

import 'media_types.dart';

const gif87 = [71, 73, 70, 56, 55, 97];
const gif89 = [71, 73, 70, 56, 57, 97];
const _invalid = FormatException('Invalid GIF');

typedef _GifFrame = ({
  int data,
  int length,
  int palette,
  int pixels,
  int x,
  int y,
  int width,
  int height,
  int left,
  int end,
  int? control,
});

final class GifScan {
  GifScan(Uint8List bytes, this.width, this.height) {
    final input = _Reader(bytes, 10);
    final flags = input.u8();
    final background = input.u8();
    input.u8(); // Pixel aspect ratio is not a geometry or timing override.
    final global = flags & 128 == 0 ? 0 : 2 << (flags & 7);
    if (global != 0 && background >= global) throw _invalid;
    input.skip(global * 3);
    _header = input.at;
    int? control;
    int? transparent;
    var delay = 0;
    while (true) {
      final left = input.at;
      switch (input.u8()) {
        case 0x3b:
          if (frames.isEmpty || input.at != bytes.length || control != null) {
            throw _invalid;
          }
          return;
        case 0x21:
          switch (input.u8()) {
            case 0xf9:
              if (control != null || input.u8() != 4) throw _invalid;
              final options = input.u8();
              if (options & 224 != 0 || (options >> 2) & 7 > 3) throw _invalid;
              control = left;
              delay = input.u16();
              final index = input.u8();
              transparent = options & 1 == 0 ? null : index;
              if (input.u8() != 0) throw _invalid;
            case 0x01:
              if (input.u8() != 12) throw _invalid;
              input.skip(12);
              input.skipBlocks();
              // Plain text is a graphic rendering block in GIF grammar. It
              // consumes its control extension, but is not an image frame.
              control = null;
              transparent = null;
              delay = 0;
            case 0xff:
              if (input.u8() != 11) throw _invalid;
              input.skip(11);
              input.skipBlocks();
            default:
              input.skipBlocks();
          }
        case 0x2c:
          final x = input.u16();
          final y = input.u16();
          final w = input.u16();
          final h = input.u16();
          final flags = input.u8();
          if (w == 0 ||
              h == 0 ||
              x + w > width ||
              y + h > height ||
              flags & 24 != 0) {
            throw _invalid;
          }
          final local = flags & 128 == 0 ? 0 : 2 << (flags & 7);
          final palette = local == 0 ? global : local;
          if (palette == 0 || (transparent != null && transparent >= palette)) {
            throw _invalid;
          }
          input.skip(local * 3);
          final length = input.u8();
          if (length < 2 || length > 8) throw _invalid;
          final start = input.at;
          input.skipBlocks();
          frames.add((
            data: start,
            length: length,
            palette: palette,
            pixels: w * h,
            x: x,
            y: y,
            width: w,
            height: h,
            left: left,
            end: input.at,
            control: control,
          ));
          if (frames.length > mediaFrameCount) return;
          if (delay == 0) timed = false;
          control = null;
          transparent = null;
          delay = 0;
        default:
          throw _invalid;
      }
    }
  }

  final int width;
  final int height;
  final frames = <_GifFrame>[];
  late final int _header;
  bool timed = true;

  image.Image? validate(Uint8List bytes, bool render) {
    // Code strings are validated using their lengths. Only rendering frame 0
    // needs to expand the dictionary into individual pixels.
    final lengths = Uint16List(4096);
    for (final frame in frames) {
      _validateLzw(bytes, frame, lengths);
    }
    if (!render) return null;
    final frame = frames.first;
    final control = frame.control;
    final first = Uint8List(
      _header + (control == null ? 0 : 8) + frame.end - frame.left + 1,
    );
    first.setRange(0, _header, bytes);
    var cursor = _header;
    if (control != null) {
      first.setRange(cursor, cursor + 8, bytes, control);
      cursor += 8;
    }
    first.setRange(cursor, first.length - 1, bytes, frame.left);
    first.last = 0x3b;
    final rectangle = image.GifDecoder().decode(first, frame: 0);
    if (rectangle == null ||
        rectangle.width != frame.width ||
        rectangle.height != frame.height) {
      throw _invalid;
    }
    final canvas = image.Image(width: width, height: height, numChannels: 4);
    for (final pixel in rectangle) {
      if (pixel.a != 0) {
        canvas.setPixelRgba(
          frame.x + pixel.x,
          frame.y + pixel.y,
          pixel.r,
          pixel.g,
          pixel.b,
          pixel.a,
        );
      }
    }
    return canvas;
  }
}

void _validateLzw(Uint8List bytes, _GifFrame frame, Uint16List lengths) {
  final clear = 1 << frame.length;
  final end = clear + 1;
  var bits = frame.length + 1;
  var next = end + 1;
  var prior = 0;
  var count = 0;
  final reader = _Bits(bytes, frame.data);
  if (reader.take(bits) != clear) throw _invalid;
  while (true) {
    final code = reader.take(bits);
    if (code == clear) {
      bits = frame.length + 1;
      next = end + 1;
      prior = 0;
      continue;
    }
    if (code == end) {
      if (count != frame.pixels) throw _invalid;
      return;
    }
    final length = switch (code) {
      < 0 => 0,
      _ when code < clear => code < frame.palette ? 1 : 0,
      _ when code < next => lengths[code],
      _ when code == next && next < 4096 && prior != 0 => prior + 1,
      _ => 0,
    };
    count += length;
    if (length == 0 || count > frame.pixels) throw _invalid;
    if (prior != 0 && next < 4096) {
      lengths[next++] = prior + 1;
      if (next == 1 << bits && bits < 12) bits++;
    }
    prior = length;
  }
}

final class _Reader {
  _Reader(this.bytes, this.at);
  final Uint8List bytes;
  int at;

  int u8() {
    if (at >= bytes.length) throw _invalid;
    return bytes[at++];
  }

  int u16() => u8() | (u8() << 8);

  void skip(int count) {
    at += count;
    if (at > bytes.length) throw _invalid;
  }

  void skipBlocks() {
    for (var length = u8(); length != 0; length = u8()) {
      skip(length);
    }
  }
}

final class _Bits {
  _Bits(Uint8List bytes, int start) : _input = _Reader(bytes, start);
  final _Reader _input;
  int _remaining = 0;
  int _available = 0;
  int _bits = 0;

  int take(int count) {
    while (_available < count) {
      if (_remaining == 0) {
        _remaining = _input.u8();
        if (_remaining == 0) return -1;
      }
      _bits |= _input.u8() << _available;
      _available += 8;
      _remaining--;
    }
    final result = _bits & ((1 << count) - 1);
    _bits >>= count;
    _available -= count;
    return result;
  }
}
