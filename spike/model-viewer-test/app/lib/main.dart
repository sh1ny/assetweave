import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_scene/scene.dart' as fs;
import 'package:vector_math/vector_math.dart' show Vector3;

import 'checks.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  fs.FlutterScene.ensureInitialized();
  runApp(const Viewer());
}

typedef Json = Map<String, dynamic>;
final binding = WidgetsBinding.instance;

void reply(Json value) {
  File('reply.tmp').writeAsStringSync(jsonEncode(value));
  File('reply.tmp').renameSync('reply.json');
}

class Viewer extends StatefulWidget {
  const Viewer({super.key});
  @override
  State<Viewer> createState() => ViewerState();
}

class ViewerState extends State<Viewer> {
  final boundary = GlobalKey();
  late final fs.EnvironmentMap light;
  fs.Scene? scene;
  fs.AnimationClip? clip;
  double duration = 0;
  final heads = <fs.Node>[];
  final camera = fs.PerspectiveCamera();
  late List<num> framing;
  double yaw = 0, pitch = 0, weight = 0;
  String message = 'Starting Flutter GPU';
  RasterLog? orbit;
  Object? paintError;
  bool repeated = false, manual = false, ticking = false;

  @override
  void initState() {
    super.initState();
    start();
  }

  Future<void> start() async {
    try {
      await fs.Scene.initializeStaticResources();
    } catch (e) {
      fail('GPU: $e');
      return;
    }
    try {
      light = await fs.EnvironmentMap.fromEquirectImageAsset(
        assetPath: 'studio.exr',
      );
    } catch (e) {
      fail('SETUP light: $e');
      return;
    }
    binding.addTimingsCallback((batch) {
      for (final t in batch) {
        orbit?.rasterized(
          t.frameNumber,
          t.timestampInMicroseconds(ui.FramePhase.rasterFinish),
        );
      }
    });
    reply({'started': true});
    final file = File('request.json');
    while (mounted) {
      if (!file.existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        continue;
      }
      try {
        final q = jsonDecode(file.readAsStringSync()) as Json;
        file.deleteSync();
        reply(await command(q));
      } catch (e, st) {
        stderr.writeln('$e\n$st');
        fail('$e');
      }
    }
  }

  void fail(String error) {
    close();
    setState(() => message = error);
    reply({'error': error});
  }

  void close() {
    manual = false;
    clip = null;
    heads.clear();
    scene?.dispose();
    scene = null;
    weight = duration = 0;
    setState(() => message = 'Closed');
  }

  void pose(List<num> frame, double angle, [double tilt = 0]) {
    yaw = angle;
    pitch = tilt;
    final d = frame[3].toDouble();
    camera.target.setValues(
      frame[0].toDouble(),
      frame[1].toDouble(),
      frame[2].toDouble(),
    );
    camera.position.setValues(
      d * sin(angle) * cos(tilt),
      d * sin(tilt),
      d * cos(angle) * cos(tilt),
    );
    camera.position.add(camera.target);
    camera.fovNear = d / 100;
    camera.fovFar = d * 10;
  }

  void collect(fs.Node node) {
    if (node.morphTargetNames.contains('Angry')) heads.add(node);
    for (final n in node.children) {
      collect(n);
    }
  }

  Future<Json> open(Json q) async {
    close();
    final bytes = await File(File('selected.txt').readAsStringSync())
        .readAsBytes();
    guardCount(bytes);
    final warnings = <String>[];
    final model = await fs.Node.fromGlbBytes(
      bytes,
      resolveUri: (uri) async => throw FormatException('External URI: $uri'),
      onWarning: (w) => warnings.add(w.message),
    );
    if (warnings.isNotEmpty) {
      stderr.writeln(warnings);
    }
    if (warnings.any(
      (w) =>
          RegExp('imag|texture|missing|uri', caseSensitive: false).hasMatch(w),
    )) {
      throw FormatException(warnings.join('; '));
    }
    final world = fs.Scene()
      ..environment = light
      ..add(model);
    scene = world;
    final walk = model.findAnimationByName('Walk');
    if (walk != null) {
      clip = model.createAnimationClip(walk)..loop = true;
      duration = walk.endTime;
    }
    collect(model);
    world.update(0);
    if (q['frame'] != null) {
      framing = (q['frame'] as List<Object?>).cast<num>();
    } else {
      final box = model.combinedWorldBounds;
      final c = box?.center ?? Vector3.zero();
      framing = [
        c.x,
        c.y,
        c.z,
        box == null ? 5 : max(.001, (box.max - box.min).length * 1.5),
      ];
    }
    pose(framing, 0);
    final timer = Stopwatch()..start();
    final views = [fs.RenderView(camera: camera)];
    await world.deferredResourcesSettled(views);
    await world.warmUp(views);
    timer.stop();
    message = '';
    await draw();
    return {
      'loaded': true,
      'compileMs': timer.elapsedMilliseconds,
      'duration': duration,
      'heads': heads.length,
    };
  }

  Future<void> draw() async {
    do {
      paintError = null;
      repeated = false;
      setState(() {});
      await binding.endOfFrame;
      if (paintError != null) throw StateError('$paintError');
    } while (repeated && orbit == null);
  }

  Future<String> picture() async {
    final box =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await box.toImage(pixelRatio: 1280 / box.size.width);
    try {
      return base64Encode(
        (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
            .asUint8List(),
      );
    } finally {
      image.dispose();
    }
  }

  Future<List<int>> turn() async {
    final log = orbit = RasterLog();
    final timer = Stopwatch()..start();
    try {
      while (timer.elapsedMicroseconds < 10000000) {
        pose(framing, 2 * pi * timer.elapsedMicroseconds / 10000000);
        await draw();
      }
      // The engine delivers timings in batches. Flush the last frames.
      final end = timer.elapsedMilliseconds;
      while (log.pending.isNotEmpty && timer.elapsedMilliseconds - end < 2500) {
        await binding.endOfFrame;
      }
      if (log.pending.isNotEmpty) throw StateError('Missing raster timings');
      return log.completed;
    } finally {
      orbit = null;
    }
  }

  void morph(double value) {
    if (heads.isEmpty) throw StateError('Angry morph missing');
    weight = value;
    for (final head in heads) {
      final values = List<double>.filled(head.morphTargetCount, 0);
      values[head.morphTargetNames.indexOf('Angry')] = value;
      head.setMorphWeights(values);
    }
  }

  Future<void> play([bool stride = false]) async {
    if (ticking || clip == null) return;
    ticking = true;
    final watch = Stopwatch()..start();
    var last = 0;
    clip!.play();
    try {
      while (clip?.playing == true) {
        final now = watch.elapsedMicroseconds;
        scene!.update((now - last) / 1e6);
        last = now;
        await draw();
        if (stride && last >= duration * 1e6) clip?.pause();
      }
    } finally {
      ticking = false;
    }
  }

  Future<Json> command(Json q) async {
    manual = false;
    switch (q['op']) {
      case 'open':
        return open(q);
      case 'close':
        close();
        await draw();
        return {'closed': true};
      case 'manual':
        manual = true;
        return {'manual': true};
      case 'orbit':
        return {'frames': await turn()};
      case 'stride':
        if (clip == null) throw StateError('Walk missing');
        await play(true);
      case 'shot':
        final frame = (q['frame'] as List<Object?>?)?.cast<num>() ?? framing;
        pose(frame, (q['angle'] as num).toDouble());
        if (q['seek'] != null) {
          clip!
            ..pause()
            ..seek(duration * (q['seek'] as num));
        }
        if (q['weight'] != null) morph((q['weight'] as num).toDouble());
      default:
        throw ArgumentError(q['op']);
    }
    scene!.update(0);
    await draw();
    return {'clock': clip?.playbackTime, 'png': await picture()};
  }

  void key(KeyEvent e) {
    if (e is! KeyDownEvent) return;
    if (e.logicalKey == LogicalKeyboardKey.escape) exit(0);
    if (!manual || scene == null) return;
    switch (e.logicalKey.keyLabel.toLowerCase()) {
      case 'r':
        pose(framing, 0);
      case 'p':
        play();
      case 's':
        clip?.pause();
      case '1':
        clip
          ?..pause()
          ..seek(duration * .25);
      case '3':
        clip
          ?..pause()
          ..seek(duration * .75);
      case 'm':
        if (heads.isNotEmpty) morph(1 - weight);
    }
    scene?.update(0);
    setState(() {});
  }

  void paint(Canvas canvas, Size size) {
    final world = scene;
    if (world == null) return;
    final before = world.pacedFrameCount;
    try {
      world.render(
        camera,
        canvas,
        viewport: Offset.zero & size,
        pixelRatio: 1280 / size.width,
      );
      repeated = before != world.pacedFrameCount;
      orbit?.painted(
        ui.PlatformDispatcher.instance.frameData.frameNumber,
        before,
        world.pacedFrameCount,
      );
    } catch (e) {
      paintError = e;
    }
  }

  final focus = FocusNode();
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: KeyboardListener(
      focusNode: focus,
      autofocus: true,
      onKeyEvent: key,
      child: GestureDetector(
        onPanUpdate: (e) {
          if (manual) {
            pose(
              framing,
              yaw - e.delta.dx * .01,
              (pitch + e.delta.dy * .01).clamp(-1.5, 1.5),
            );
            setState(() {});
          }
        },
        child: RepaintBoundary(
          key: boundary,
          child: ColoredBox(
            color: const Color(0xff555555),
            child: message.isEmpty
                ? CustomPaint(painter: Viewport(paint), size: Size.infinite)
                : Center(
                    child: Text(
                      message,
                      style: const TextStyle(
                        color: Color(0xffffffff),
                        fontSize: 18,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
}

class Viewport extends CustomPainter {
  Viewport(this.render);
  final void Function(Canvas, Size) render;
  @override
  void paint(Canvas canvas, Size size) => render(canvas, size);
  @override
  bool shouldRepaint(Viewport oldDelegate) => true;
}
