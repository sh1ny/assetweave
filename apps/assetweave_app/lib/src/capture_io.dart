import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';

enum CaptureFilter { detect, png, gif, all }

enum CaptureDropRefusal { noDestination, busy }

typedef CaptureHover = ({String region, CaptureDropRefusal? refusal});

typedef CaptureFile = ({String path, String name, int? byteCount});

final class CaptureFiles {
  const CaptureFiles(this.files, this.skipped);

  factory CaptureFiles._decode(Map<Object?, Object?> data) => CaptureFiles([
    for (final entry
        in (data['files']! as List<Object?>).cast<Map<Object?, Object?>>())
      (
        path: entry['path']! as String,
        name: entry['name']! as String,
        byteCount: entry['size'] as int?,
      ),
  ], (data['skipped']! as List<Object?>).cast<String>());

  final List<CaptureFile> files;
  final List<String> skipped;

  /// Metadata is advisory and may block on a slow share. Don't stat in the UI
  /// isolate or OLE callback, and don't follow or recall Windows reparse points.
  Future<CaptureFiles> inspect() {
    if (files.every((file) => file.byteCount != null)) {
      return Future.value(this);
    }
    return Isolate.run(_inspect);
  }

  CaptureFiles _inspect() {
    final ordinary = <CaptureFile>[];
    final ignored = [...skipped];
    for (final file in files) {
      if (file.byteCount != null) {
        ordinary.add(file);
        continue;
      }
      final metadata = Platform.isWindows
          ? captureSourceAttributes(file.path)
          : _portableAttributes(file.path);
      if (metadata?.directory == true) {
        ignored.add('${file.name} (folder)');
      } else {
        ordinary.add((
          path: file.path,
          name: file.name,
          byteCount: metadata?.size,
        ));
      }
    }
    return CaptureFiles(ordinary, ignored);
  }
}

({bool directory, int size})? _portableAttributes(String path) {
  final info = FileStat.statSync(path);
  return info.type == FileSystemEntityType.notFound
      ? null
      : (
          directory: info.type == FileSystemEntityType.directory,
          size: info.size,
        );
}

final class CaptureDropRegion {
  const CaptureDropRegion(this.id, this.bounds, {this.refusal});

  final String id;
  final Rect bounds;
  final CaptureDropRefusal? refusal;

  Map<String, Object> _message() => {
    'id': id,
    'left': bounds.left,
    'top': bounds.top,
    'right': bounds.right,
    'bottom': bounds.bottom,
    'accept': refusal == null,
  };
}

/// The runner replies to Explorer synchronously from these logical regions.
/// The Dart side also checks the latest policy when accepting a drop event.
final class WindowsCaptureIo {
  static const _channel = MethodChannel('assetweave/capture');

  Map<String, CaptureDropRegion> _regions = const {};
  bool _blocked = false;

  void listen(
    void Function(CaptureHover?) hover,
    FutureOr<void> Function(String, CaptureFiles) drop,
  ) => _channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'hover':
        final region = _regions[call.arguments as String?];
        hover(
          region == null
              ? null
              : (
                  region: region.id,
                  refusal: _blocked ? CaptureDropRefusal.busy : region.refusal,
                ),
        );
      case 'drop':
        hover(null);
        final message = call.arguments as Map<Object?, Object?>;
        final region = _regions[message['zone']];
        if (!_blocked && region != null && region.refusal == null) {
          await drop(region.id, CaptureFiles._decode(message));
        }
      default:
        throw MissingPluginException('Unknown capture event.');
    }
  });

  Future<CaptureFiles?> pick(CaptureFilter filter) async {
    final chosen = await _channel.invokeMapMethod<Object?, Object?>(
      'pick',
      filter.name,
    );
    return chosen == null ? null : CaptureFiles._decode(chosen);
  }

  Future<void> setRegions(
    List<CaptureDropRegion> regions, {
    bool blocked = false,
  }) async {
    if (blocked == _blocked &&
        _regions.length == regions.length &&
        regions.every((r) {
          final old = _regions[r.id];
          return old?.bounds == r.bounds && old?.refusal == r.refusal;
        })) {
      return;
    }
    _regions = {for (final region in regions) region.id: region};
    _blocked = blocked;
    await _channel.invokeMethod<void>('regions', {
      'blocked': blocked,
      'regions': [for (final region in regions) region._message()],
    });
  }

  void dispose() => _channel.setMethodCallHandler(null);
}
