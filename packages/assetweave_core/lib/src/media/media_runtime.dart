import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as image;

import '../content/content_manifest.dart';
import 'glb.dart';
import 'media_gif.dart';
import 'media_png.dart';
import 'media_types.dart';
import 'media_worker.dart';

typedef ImageBox = ({int width, int height});
typedef StartMediaDecode = MediaWorker<DecodedMedia> Function(DecodeRequest);

final class ImageHeader {
  const ImageHeader(this.format, [this.width, this.height]);

  final MediaFormat? format;
  final int? width;
  final int? height;

  int get pixels => (width ?? 0) * (height ?? 0);
}

final class DecodedMedia {
  const DecodedMedia(
    this.header, {
    this.frames,
    this.timed = false,
    this.reason,
    this.detail,
    this.pixels,
    this.model,
    this.display,
  });

  final ImageHeader header;
  final int? frames;
  final bool timed;
  final MediaReason? reason;
  final MediaLimit? detail;
  final MediaPixels? pixels;
  final Map<String, Object?>? model;
  final ModelDisplay? display;

  int get cost => header.pixels * frames!;

  DecodedMedia withoutPixels() => pixels == null
      ? this
      : DecodedMedia(header, frames: frames, timed: timed);

  MemberMedia member(ContentMember member) => MemberMedia(
    member: member,
    format: header.format,
    width: header.width,
    height: header.height,
    frameCount: frames,
    reason: reason,
    detail: detail,
    model: model,
  );
}

final class DecodeRequest {
  const DecodeRequest(
    this.bytes,
    this.header,
    this.pixelBudget,
    this.render,
    this.box, {
    this.display = false,
  });

  final TransferableTypedData bytes;
  final ImageHeader header;
  final int pixelBudget;
  final bool render;
  final bool display;
  final ImageBox? box;
}

/// Shared by the core handles on one process's catalog isolate. Tests can
/// supply event-driven admission without imposing deadlines on Windows I/O.
final class MediaRuntime {
  MediaRuntime({
    ScheduleMediaDeadline scheduleDecodeDeadline = scheduleDecodeDeadline,
    this.beforeVerify,
    this.startDecode = decodeInIsolate,
  }) : _decode = MediaWorkQueue(scheduleDeadline: scheduleDecodeDeadline);

  static final shared = MediaRuntime();
  static const _cacheLimit = 256;

  final Future<void> Function()? beforeVerify;
  final StartMediaDecode startDecode;
  final MediaWorkQueue<DecodedMedia> _decode;
  final _verify = MediaWorkQueue<Object>();
  final _known = <String, DecodedMedia>{};

  static MediaWorker<DecodedMedia> decodeInIsolate(DecodeRequest request) =>
      IsolateMediaWorker(request, _decodeImage);

  Future<T?> verify<T extends Object>(Future<T> Function() work) async =>
      await _verify.submit(() => AsyncMediaWorker(_verifyWork(work))) as T?;

  Future<T> _verifyWork<T extends Object>(Future<T> Function() work) async {
    if (beforeVerify case final hook?) await hook();
    return work();
  }

  DecodedMedia? cached(String digest) => _known[digest];

  Future<DecodedMedia> analyze(
    ContentMember member,
    Uint8List bytes,
    int budget, {
    bool render = false,
    bool display = false,
    ImageBox? box,
    String? modelFormat,
  }) async {
    final header = _probe(member, bytes);
    if (display && header.format != null) {
      return DecodedMedia(header, reason: MediaReason.unsupported);
    }
    if (header.format == null) {
      if (modelFormat != 'glb') {
        return DecodedMedia(
          header,
          reason: MediaReason.unsupported,
          model: modelFormat == null
              ? null
              : {'format': modelFormat, 'status': 'unsupported'},
        );
      }
    } else if (header.width == null ||
        header.height == null ||
        header.pixels == 0) {
      return DecodedMedia(header, reason: MediaReason.invalidImage);
    } else if (header.width! > mediaAxisLimit ||
        header.height! > mediaAxisLimit ||
        header.pixels >
            (header.format == MediaFormat.gif
                ? mediaGifFramePixels
                : mediaPngPixels)) {
      return DecodedMedia(
        header,
        reason: MediaReason.decodeLimit,
        detail: MediaLimit.size,
      );
    }
    final DecodedMedia? decoded;
    try {
      decoded = await _decode.submit(
        () => startDecode(
          DecodeRequest(
            TransferableTypedData.fromList([bytes]),
            header,
            budget,
            render,
            box,
            display: display,
          ),
        ),
      );
    } on RemoteError {
      return _busy(header);
    } on StateError {
      return _busy(header);
    }
    if (decoded == null) return _busy(header);
    if (decoded.reason == null && !_known.containsKey(member.sha256)) {
      if (_known.length == _cacheLimit) _known.remove(_known.keys.first);
      _known[member.sha256] = decoded.withoutPixels();
    }
    return decoded;
  }
}

DecodedMedia _busy(ImageHeader header) => header.format == null
    ? DecodedMedia(
        header,
        reason: MediaReason.unsupported,
        model: const {'format': 'glb', 'status': 'timeout'},
      )
    : DecodedMedia(
        header,
        reason: MediaReason.decodeLimit,
        detail: MediaLimit.busy,
      );

ImageHeader _probe(ContentMember member, Uint8List bytes) {
  if (_starts(bytes, pngSignature)) {
    if (bytes.length >= 24) {
      final header = ByteData.sublistView(bytes, 8, 24);
      if (header.getUint32(0) == 13 && header.getUint32(4) == 0x49484452) {
        return ImageHeader(
          MediaFormat.png,
          header.getUint32(8),
          header.getUint32(12),
        );
      }
    }
    return const ImageHeader(MediaFormat.png);
  }
  if (_starts(bytes, gif87) || _starts(bytes, gif89)) {
    if (bytes.length >= 10) {
      final header = ByteData.sublistView(bytes, 6, 10);
      return ImageHeader(
        MediaFormat.gif,
        header.getUint16(0, Endian.little),
        header.getUint16(2, Endian.little),
      );
    }
    return const ImageHeader(MediaFormat.gif);
  }
  final hint = member.mediaType?.toLowerCase();
  final name = member.sourceName.toLowerCase();
  return ImageHeader(switch (hint) {
    'image/png' => MediaFormat.png,
    'image/gif' => MediaFormat.gif,
    _ when name.endsWith('.png') => MediaFormat.png,
    _ when name.endsWith('.gif') => MediaFormat.gif,
    _ => null,
  });
}

bool _starts(Uint8List bytes, List<int> magic) {
  if (bytes.length < magic.length) return false;
  for (var i = 0; i < magic.length; i++) {
    if (bytes[i] != magic[i]) return false;
  }
  return true;
}

DecodedMedia _decodeImage(DecodeRequest request) {
  final header = request.header;
  final bytes = request.bytes.materialize().asUint8List();
  if (header.format == null) {
    return DecodedMedia(
      header,
      reason: MediaReason.unsupported,
      display: request.display ? checkModelDisplay(bytes) : null,
      model: request.display ? null : inspectGlb(bytes),
    );
  }
  final width = header.width!;
  final height = header.height!;
  try {
    final gif = header.format == MediaFormat.gif
        ? GifScan(bytes, width, height)
        : null;
    final frames = gif?.frames.length ?? 1;
    if (frames > mediaFrameCount) {
      return DecodedMedia(
        header,
        reason: MediaReason.decodeLimit,
        detail: MediaLimit.frames,
      );
    }
    final budget = gif == null
        ? request.pixelBudget
        : math.min(request.pixelBudget, mediaGifPixels);
    if (header.pixels * frames > budget) {
      return DecodedMedia(
        header,
        frames: frames,
        reason: MediaReason.decodeLimit,
        detail: MediaLimit.aggregate,
      );
    }
    final raster = gif == null
        ? validatePng(bytes, width, height, request.render)
        : gif.validate(bytes, request.render);
    return DecodedMedia(
      header,
      frames: frames,
      timed: gif?.timed ?? false,
      pixels: raster == null ? null : _pixels(raster, request.box),
    );
  } on FormatException {
    return DecodedMedia(header, reason: MediaReason.invalidImage);
  }
}

MediaPixels _pixels(image.Image source, ImageBox? box) {
  var raster = source;
  if (box != null && (source.width > box.width || source.height > box.height)) {
    final factor = math.min(
      box.width / source.width,
      box.height / source.height,
    );
    raster = image.copyResize(
      source,
      width: math.max(1, (source.width * factor).floor()),
      height: math.max(1, (source.height * factor).floor()),
      interpolation: image.Interpolation.average,
    );
  }
  final rgba = raster.format == image.Format.uint8
      ? raster
      : raster.convert(format: image.Format.uint8);
  return MediaPixels(
    raster.width,
    raster.height,
    rgba.getBytes(order: image.ChannelOrder.rgba),
  );
}
