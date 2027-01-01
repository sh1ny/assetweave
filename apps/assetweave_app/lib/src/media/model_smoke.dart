import 'dart:async';
import 'dart:convert';
import 'dart:io';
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

import '../core_host.dart';
import '../workspace_commands.dart';
import 'media_commands.dart';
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

const _channel = MethodChannel('assetweave/smoke');
const _inputs = {
  'wide.png': String.fromEnvironment('ASSETWEAVE_SHA_wide.png'),
  'maximum.png': String.fromEnvironment('ASSETWEAVE_SHA_maximum.png'),
  'large.glb': String.fromEnvironment('ASSETWEAVE_SHA_large.glb'),
  'near-limit.glb': String.fromEnvironment('ASSETWEAVE_SHA_near-limit.glb'),
};

Future<Map<String, int>> _memory() async =>
    await _channel.invokeMapMethod<String, int>('memory') ?? {};

Future<void> _showPixels(
  WidgetsBinding binding,
  MediaPixels pixels, {
  bool actual = false,
}) async {
  final key = GlobalKey(), image = GlobalKey();
  final width = pixels.width.toDouble(), height = pixels.height.toDouble();
  final scale = actual ? 1.0 : math.min(1.0, 256 / math.max(width, height));
  final size = Size(width * scale, height * scale);
  runApp(
    Center(
      child: RepaintBoundary(
        key: key,
        child: SizedBox.fromSize(
          size: actual ? _size : size,
          child: ClipRect(
            child: OverflowBox(
              minWidth: size.width,
              maxWidth: size.width,
              minHeight: size.height,
              maxHeight: size.height,
              child: MediaImage(
                pixels,
                key: image,
                size: size,
                filter: mediaFilter(scale),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  do {
    await binding.endOfFrame;
  } while (image.currentContext == null ||
      (image.currentContext!.findRenderObject()! as RenderImage).image == null);
  final painted = await _read(key);
  if (!painted.any((v) => v != 0)) throw StateError('Blank picture');
  if (actual) {
    final origin =
        ((pixels.height ~/ 2 - 128) * pixels.width + pixels.width ~/ 2 - 128) *
        4;
    for (var y = 0; y < 256; y++) {
      final source = origin + y * pixels.width * 4;
      if (!listEquals(
        Uint8List.sublistView(painted, y * 1024, (y + 1) * 1024),
        Uint8List.sublistView(pixels.rgba, source, source + 1024),
      )) {
        throw StateError('1:1 crop differs at row $y');
      }
    }
  }
}

Future<void> _pictureCycle(
  WidgetsBinding binding,
  CoreHost host,
  String id,
  MemberMedia member,
  Stopwatch clock,
  Map<String, Object?> sample,
) async {
  final start = clock.elapsedMicroseconds;
  final thumb = await host.media(ReadThumbnail(id, 200, 200));
  final decoded = clock.elapsedMicroseconds;
  sample['thumbnailUs'] = decoded - start;
  if (thumb.member?.detail == MediaLimit.busy) {
    sample['deadline'] = 'thumbnail';
  } else {
    await _showPixels(binding, thumb.pixels!);
    sample['thumbnailPaintUs'] = clock.elapsedMicroseconds - decoded;
  }
  final begin = clock.elapsedMicroseconds;
  final frame = await host.media(ReadArtworkFrame(id, member));
  final read = clock.elapsedMicroseconds;
  sample['frameUs'] = read - begin;
  if (frame.member?.detail == MediaLimit.busy) {
    sample['deadline'] = 'frame';
    return;
  }
  final pixels = frame.pixels!;
  if (pixels.width != member.width || pixels.height != member.height) {
    throw StateError('Full frame was resized');
  }
  await _showPixels(binding, pixels);
  final fit = clock.elapsedMicroseconds;
  sample['paintUs'] = fit - read;
  await _showPixels(binding, pixels, actual: true);
  sample['oneToOneUs'] = clock.elapsedMicroseconds - fit;
  sample['painted'] = true;
}

Future<void> _modelCycle(
  CoreHost host,
  String id,
  Stopwatch clock,
  Map<String, Object?> sample,
  ModelStage stage,
  bool fault,
) async {
  final start = clock.elapsedMicroseconds;
  final ready = Completer<void>();
  stage.addListener(() {
    if (!ready.isCompleted &&
        (stage.drawing != null ||
            (stage.phase != ModelPhase.waiting &&
                stage.phase != ModelPhase.opening))) {
      ready.complete();
    }
  });
  stage.importModel = (model) async {
    final begin = clock.elapsedMicroseconds;
    final renderer = await ModelRenderer.fromDisplay(model);
    sample['importUs'] = clock.elapsedMicroseconds - begin;
    return renderer;
  };
  stage.enter(() async {
    final begin = clock.elapsedMicroseconds;
    final display = await host.media(ReadModel(id));
    sample['readUs'] = clock.elapsedMicroseconds - begin;
    if (display.reason != null) sample['refusal'] = display.reason!.name;
    return display;
  });
  await ready.future;
  final drawing = stage.drawing;
  if (drawing == null) {
    if (stage.phase == ModelPhase.failed &&
        (sample['refusal'] == 'timeout' ||
            clock.elapsedMicroseconds - start >=
                ModelStage.deadline.inMicroseconds)) {
      sample['deadline'] = 'model open';
      return;
    }
    throw StateError('Model open: ${stage.phase}, $sample');
  }
  final imported = clock.elapsedMicroseconds;
  if (drawing.failedTextures != 0) throw StateError('Texture decode failed');
  final view = ModelCamera(stage.display!)
    ..viewport = _size
    ..frame(figure: false);
  drawing.configure(view, _black, grid: false, figure: false);
  drawing.shade(ModelShading.shaded, _black);
  final key = GlobalKey();
  final error = await _paint(
    key,
    (canvas, size) => drawing.draw(canvas, size, 1),
  );
  stage.painted(drawing, error);
  if (error != null) throw error;
  if (stage.phase != ModelPhase.ready) {
    sample['deadline'] = 'first paint';
    return;
  }
  final painted = clock.elapsedMicroseconds;
  sample['paintUs'] = painted - imported;
  sample['openUs'] = painted - start;
  final pixels = await _read(key);
  var visible = 0;
  for (var i = 0; i < pixels.length; i += 4) {
    if (pixels[i] > 8 || pixels[i + 1] > 8 || pixels[i + 2] > 8) visible++;
  }
  if (visible < 200) throw StateError('No shaded geometry');
  sample['visiblePixels'] = visible;
  sample['painted'] = true;
  if (fault) {
    final failure = StateError('Controlled paint failure');
    final reported = await _paint(GlobalKey(), (canvas, size) {
      drawing.draw(canvas, size, 1);
      throw failure;
    });
    if (!identical(reported, failure)) throw StateError('Paint failure lost');
    sample['controlledFailure'] = true;
  }
}

// The queued event measures page responsiveness, not OS input delivery.
Future<void> _measure(
  WidgetsBinding binding,
  CoreHost host,
  Map<String, Object?> result,
  File report,
) async {
  final project = await host.create(CreateProjectInput(name: 'Generated'));
  final asset = await host.workspace(
    CreateWorkspaceAsset(project.id, CreateCatalogInput(name: 'Release')),
  );
  for (final entry in _inputs.entries) {
    final name = entry.key;
    final model = name.endsWith('.glb');
    final file = File(name).absolute;
    if (await file.length() > memberLimit) {
      throw StateError('Unexpected $name size');
    }
    final receipt = await host.capture(
      CaptureInput(
        operationId: CaptureInput.newOperationId(),
        projectId: project.id,
        assetId: asset.id,
        kind: model ? 'opaque' : 'still',
        name: name,
        sources: [FileSource(file.path)],
      ),
    );
    final art = receipt.artifact!;
    if (art.members.single.sha256 != entry.value) {
      throw StateError('Unexpected $name digest');
    }
    final samples = <Map<String, Object?>>[];
    result[name] = samples;
    for (var i = 0; i < (model ? 4 : 2); i++) {
      final sample = <String, Object?>{
        'cycle': i + 1,
        'bytes': art.members.single.byteCount,
      };
      samples.add(sample);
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

      final stage = ModelStage();
      var previousEvent = clock.elapsedMicroseconds;
      const interval = Duration(milliseconds: 16);
      final heartbeat = Timer.periodic(interval, (_) {
        final now = clock.elapsedMicroseconds;
        delay = math.max(delay, now - previousEvent - interval.inMicroseconds);
        previousEvent = now;
      });
      request = binding.scheduleFrameCallback(tick);
      try {
        await binding.endOfFrame;
        sample['before'] = await _memory();
        final start = clock.elapsedMicroseconds;
        final member = (await host.media(DescribeArtwork(art.id)))
            .members
            .single;
        sample['describeUs'] = clock.elapsedMicroseconds - start;
        if (member.detail == MediaLimit.busy ||
            member.model?['status'] == 'timeout') {
          sample['deadline'] = 'description';
        } else if (model) {
          if (member.model?['status'] != 'ready') {
            throw StateError('Missing model facts');
          }
          await _modelCycle(host, art.id, clock, sample, stage, i.isOdd);
        } else {
          await _pictureCycle(binding, host, art.id, member, clock, sample);
        }
        sample['open'] = await _memory();
        sample['openRss'] = ProcessInfo.currentRss;
      } finally {
        final closing = clock.elapsedMicroseconds;
        runApp(const SizedBox.shrink());
        await binding.endOfFrame;
        stage.dispose();
        await binding.endOfFrame;
        sample['closeUs'] = clock.elapsedMicroseconds - closing;
        binding.cancelFrameCallbackWithId(request);
        heartbeat.cancel();
        sample.addAll({
          'frames': frames,
          'events': events,
          'frameGapUs': gap,
          'eventDelayUs': delay,
          'closedRss': ProcessInfo.currentRss,
          'peakRss': ProcessInfo.maxRss,
          'closed': await _memory(),
        });
        await report.writeAsString(jsonEncode(result));
      }
    }
  }
}

Future<void> runModelSmoke(
  WidgetsBinding binding,
  File report,
  CoreHost host,
) async {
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
    await _measure(binding, host, result, report);
  } catch (error, stack) {
    result['failure'] = '$error\n$stack';
  } finally {
    await report.writeAsString(jsonEncode(result));
  }
}
