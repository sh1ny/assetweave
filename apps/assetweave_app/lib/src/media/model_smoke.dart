import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary, RenderImage;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart';
import 'package:flutter_scene/gpu.dart' as gpu;

import 'media_stage.dart';
import 'model_camera.dart';
import 'model_renderer.dart';
import 'model_stage.dart';

const _size = Size.square(256);
const _black = Color(0xff000000);

Future<Uint8List> _read(GlobalKey key, {String? capture}) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage();
  try {
    if (capture != null) {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('Cannot encode $capture.');
      await File('$capture.png').writeAsBytes(Uint8List.sublistView(png));
    }
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) throw StateError('No pixels returned by Flutter.');
    return Uint8List.sublistView(data);
  } finally {
    image.dispose();
  }
}

Future<bool> _picture(WidgetsBinding binding) async {
  final key = GlobalKey();
  final image = GlobalKey();
  final pixels = Uint8List.fromList([
    255,
    0,
    0,
    255,
    0,
    255,
    0,
    255,
    0,
    0,
    255,
    255,
    255,
    255,
    255,
    255,
  ]);
  runApp(
    Center(
      child: RepaintBoundary(
        key: key,
        child: MediaImage(
          MediaPixels(2, 2, pixels),
          key: image,
          size: const Size(2, 2),
          filter: mediaFilter(1),
        ),
      ),
    ),
  );
  // The verifier owns the outer hang guard. Wait for the async pixel decode.
  do {
    await binding.endOfFrame;
  } while (image.currentContext == null ||
      (image.currentContext!.findRenderObject()! as RenderImage).image == null);
  return listEquals(pixels, await _read(key));
}

Future<Object?> _paint(GlobalKey key, void Function(Canvas, Size) draw) {
  final done = Completer<Object?>();
  runApp(
    Center(
      child: RepaintBoundary(
        key: key,
        child: ColoredBox(
          color: _black,
          child: CustomPaint(
            size: _size,
            painter: ModelPainter(draw, (error) {
              if (!done.isCompleted) done.complete(error);
            }),
          ),
        ),
      ),
    ),
  );
  return done.future;
}

Future<Uint8List> _frame(
  ModelRenderer renderer,
  ModelShading mode, {
  String? capture,
}) async {
  renderer.shade(mode, _black);
  final key = GlobalKey();
  final error = await _paint(
    key,
    (canvas, size) => renderer.draw(canvas, size, 1),
  );
  if (error != null) throw error;
  return _read(key, capture: capture);
}

Future<bool> _lines(
  ModelRenderer renderer,
  String name,
  Map<String, Object?> result, {
  Uint8List? control,
}) async {
  final coin = name == 'coin';
  final shaded = await _frame(
    renderer,
    ModelShading.shaded,
    capture: coin ? 'shaded' : null,
  );
  final wire = await _frame(
    renderer,
    ModelShading.wireframe,
    capture: coin ? 'wireframe' : null,
  );
  final both = await _frame(
    renderer,
    ModelShading.both,
    capture: coin ? 'both' : null,
  );
  final restored = await _frame(renderer, ModelShading.shaded);
  var shadedCount = 0,
      flatCount = 0,
      white = 0,
      blue = 0,
      shared = 0,
      rearOnly = 0,
      controlOnly = 0,
      changed = 0;
  final quadrants = <int>{};
  final skin = name == 'skin' || name == 'zeroSkin';
  final lastWire = [0, 0], lastBoth = [0, 0];
  bool lit(Uint8List pixels, int i) =>
      pixels[i] > 60 && pixels[i + 1] > 60 && pixels[i + 2] > 60;
  for (var i = 0; i < wire.length; i += 4) {
    final x = (i ~/ 4) % 256;
    final y = i ~/ 1024;
    if (shaded[i] > shaded[i + 2] + 12) {
      shadedCount++;
      if (wire[i] < 6 && wire[i + 1] < 6 && wire[i + 2] < 6) flatCount++;
    }
    if ((shaded[i] - restored[i]).abs() > 4) changed++;
    final overlay =
        both[i + 2] > both[i] + 20 && both[i + 2] > shaded[i + 2] + 15;
    if (overlay) blue++;
    final bright = lit(wire, i);
    // At 45 degrees and distance 16, +/-2.2, 4.8 projects to
    // (85,35) and (170,35). The grid ends at least 17 px below.
    if (skin && (y - 35).abs() <= 12) {
      final side = x < 128 ? 0 : 1;
      if ((x - (side == 0 ? 85 : 170)).abs() <= 13) {
        if (bright) lastWire[side]++;
        if (overlay) lastBoth[side]++;
      }
    }
    if (bright) {
      white++;
      quadrants.add((x < 128 ? 0 : 1) + (y < 128 ? 0 : 2));
    }
    if (coin && x >= 127 && x <= 128 && y >= 70 && y < 186) {
      final front = lit(control!, i);
      if (bright && front) shared++;
      if (bright && !front) rearOnly++;
      if (!bright && front) controlOnly++;
    }
  }
  result['${name}Pixels'] = {
    'shaded': shadedCount,
    'flat': flatCount,
    'wire': white,
    'both': blue,
    'quadrants': quadrants.length,
    if (skin) 'lastWire': lastWire,
    if (skin) 'lastBoth': lastBoth,
    if (coin)
      'strip': {
        'shared': shared,
        'rearOnly': rearOnly,
        'controlOnly': controlOnly,
      },
    'restoredDifference': changed,
  };
  return shadedCount > 200 &&
      flatCount > 100 &&
      white > 100 &&
      blue > 100 &&
      quadrants.length == 4 &&
      (!skin ||
          (lastWire.every((n) => n > 3) && lastBoth.every((n) => n > 3))) &&
      (!coin || (shared > 0 && rearOnly == 0 && controlOnly == 0)) &&
      changed < shadedCount ~/ 20;
}

Future<ModelDisplay> _readNearLimit() async {
  const expected = String.fromEnvironment('ASSETWEAVE_NEAR_SHA');
  final file = await File('near-limit.glb').open();
  try {
    final bytes = await file.read((32 << 20) + 1);
    if (bytes.length > 32 << 20 ||
        sha256.convert(bytes).toString() != expected) {
      throw StateError('Unexpected near-limit input.');
    }
    return checkModelDisplay(bytes);
  } finally {
    await file.close();
  }
}

// Smoke mode only. A queued input surrogate measures page event-loop
// responsiveness, not OS delivery or physical pointer-to-screen latency.
Future<List<Map<String, int>>> _measure(WidgetsBinding binding) async {
  final samples = <Map<String, int>>[];
  var opened = 0, failed = 0, closed = 0;
  for (var i = 0; i < 4; i++) {
    final clock = Stopwatch()..start();
    var last = 0, gap = 0, frames = 0, events = 0, delay = 0;
    late int request;
    void tick(Duration _) {
      final now = clock.elapsedMicroseconds;
      if (frames > 0) gap = math.max(gap, now - last);
      last = now;
      frames++;
      Timer.run(() {
        delay = math.max(delay, clock.elapsedMicroseconds - now);
        events++;
      });
      request = binding.scheduleFrameCallback(tick);
    }

    request = binding.scheduleFrameCallback(tick);
    try {
      await binding.endOfFrame;
      final before = ProcessInfo.currentRss;
      final start = clock.elapsedMicroseconds;
      final model = await Isolate.run(_readNearLimit);
      if (model.reason != null) {
        throw StateError('Near-limit refused: ${model.reason}');
      }
      final read = clock.elapsedMicroseconds;
      await binding.endOfFrame;
      final begin = clock.elapsedMicroseconds;
      final renderer = await ModelRenderer.fromDisplay(model);
      opened++;
      final imported = clock.elapsedMicroseconds;
      late int painted, openRss;
      try {
        final view = ModelCamera(model)
          ..viewport = _size
          ..frame(figure: true);
        renderer.configure(view, _black, grid: true, figure: true);
        renderer.shade(ModelShading.shaded, _black);
        final key = GlobalKey();
        final fault = StateError('Controlled paint failure');
        final error = await _paint(key, (canvas, size) {
          renderer.draw(canvas, size, 1);
          if (i.isOdd) throw fault;
        });
        if (i.isOdd && identical(error, fault)) {
          failed++;
        } else if (error != null || i.isOdd) {
          throw error ?? StateError('Paint failure was not reported.');
        } else {
          await _read(key);
        }
        painted = clock.elapsedMicroseconds;
        openRss = ProcessInfo.currentRss;
      } finally {
        runApp(const SizedBox.shrink());
        await binding.endOfFrame;
        renderer.dispose();
        closed++;
      }
      final end = clock.elapsedMicroseconds;
      await binding.endOfFrame;
      samples.add({
        'opened': opened,
        'failed': failed,
        'closed': closed,
        'frames': frames,
        'events': events,
        'frameGapUs': gap,
        'eventDelayUs': delay,
        'readUs': read - start,
        'importUs': imported - begin,
        'paintUs': painted - imported,
        'closeUs': end - painted,
        'beforeRss': before,
        'openRss': openRss,
        'closedRss': ProcessInfo.currentRss,
        'peakRss': ProcessInfo.maxRss,
      });
    } finally {
      binding.cancelFrameCallbackWithId(request);
    }
  }
  return samples;
}

Future<void> runModelSmoke(WidgetsBinding binding, File report) async {
  // Only test inputs generated and inspected by this exact release build
  // may enter the probe. Never open an arbitrary model in smoke mode.
  const expected = String.fromEnvironment('ASSETWEAVE_PROOF_SHA');
  final source = await File('inputs.json').open();
  final Uint8List bytes;
  try {
    bytes = await source.read(1024 * 1024);
  } finally {
    await source.close();
  }
  if (sha256.convert(bytes).toString() != expected) {
    throw StateError('Unexpected proof inputs.');
  }
  final inputs = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  final result = <String, Object?>{};
  await report.create(exclusive: true);
  try {
    result['picture1to1'] = await _picture(binding);
    result['backend'] = await const MethodChannel('assetweave/smoke')
        .invokeMethod<String>('adapter');
    final fault = StateError('deliberate paint failure');
    result['paintError'] = identical(
      await _paint(GlobalKey(), (_, _) => throw fault),
      fault,
    );
    await ModelRenderer.probe();
    final entries = (jsonDecode(
      await File('variants.json').readAsString(),
    ) as List<Object?>).cast<String>();
    if (entries.isNotEmpty) {
      final library = await gpu.loadShaderLibraryAsync(
        await gpu.resolveShaderBundleKey('variants'),
      );
      for (final entry in entries) {
        if (library?[entry] == null) {
          throw StateError('Linked shader entry not available: $entry');
        }
      }
    }
    result['variants'] = entries;
    Uint8List? control;
    for (final name in [
      'prop',
      'skin',
      'control',
      'coin',
      'morph',
      'zeroProp',
      'zeroSkin',
    ]) {
      final input = base64Decode(inputs[name] as String);
      if (name == 'zeroProp' || name == 'zeroSkin') {
        final checked = checkModelDisplay(input);
        if (checked.reason != null) {
          throw StateError('$name refused: ${checked.reason}');
        }
        final wire = ModelStage.restriction(checked, ModelShading.wireframe);
        final both = ModelStage.restriction(checked, ModelShading.both);
        if (name == 'zeroProp') {
          result['zeroPropDisabled'] =
              wire != null &&
              both != null &&
              ModelStage.restriction(checked, ModelShading.shaded) == null;
          continue;
        }
        if (wire != null || both != null) {
          throw StateError('Resting skinned morph cannot select lines.');
        }
      }
      final renderer = await ModelRenderer.open(
        input,
        longestSide: name == 'coin' || name == 'control' ? 0.05 : 1,
        textureImages: name == 'prop' ? [0, 1] : const [],
      );
      try {
        if (name == 'prop') {
          result['placementOrder'] =
              listEquals(renderer.childPlacements([]), [
                (0.0, false),
                (2.0, false),
              ]) &&
              listEquals(renderer.childPlacements([0]), [
                (3.0, false),
                (0.0, true),
              ]);
          result['pictureFailures'] = renderer.failedTextures == 2;
        }
        if (name == 'morph') {
          final shaded = await _frame(renderer, ModelShading.shaded);
          var visible = 0;
          for (var i = 0; i < shaded.length; i += 4) {
            if (shaded[i] > shaded[i + 2] + 12) visible++;
          }
          result['morphPixels'] = visible;
          result['morphShaded'] = visible > 200;
        } else if (name == 'control') {
          control = await _frame(
            renderer,
            ModelShading.wireframe,
            capture: 'control',
          );
        } else {
          result['${name}Lines'] = await _lines(
            renderer,
            name,
            result,
            control: control,
          );
        }
      } finally {
        runApp(const SizedBox.shrink());
        await binding.endOfFrame;
        renderer.dispose();
      }
    }
    result['studioLight'] = result['propLines'] == true;
    final nested = checkModelDisplay(base64Decode(inputs['nested'] as String));
    if (nested.reason != null) {
      throw StateError('Nested proof refused: ${nested.reason}');
    }
    final masked = await ModelRenderer.fromDisplay(nested);
    try {
      result['maskedChildren'] =
          listEquals(masked.childPlacements([]), [(0.0, false)]) &&
          listEquals(masked.childPlacements([0]), [(-3.0, true), (2.0, true)]);
    } finally {
      masked.dispose();
    }
    result['nearLimit'] = await _measure(binding);
  } catch (error, stack) {
    result['failure'] = '$error\n$stack';
  } finally {
    await report.writeAsString(jsonEncode(result));
  }
}
