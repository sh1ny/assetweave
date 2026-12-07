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
    void Function(String, CaptureFiles) drop,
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
          drop(region.id, CaptureFiles._decode(message));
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
