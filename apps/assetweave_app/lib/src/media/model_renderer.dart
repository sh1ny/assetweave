import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:assetweave_core/assetweave_core.dart' show ModelDisplay;
import 'package:flutter/widgets.dart' show CustomPainter, WidgetsBinding;
import 'package:flutter_scene/scene.dart' as fs;
import 'package:vector_math/vector_math.dart' show Vector3, Vector4;

import 'model_camera.dart';

enum ModelShading { shaded, wireframe, both }

abstract interface class ModelDrawing {
  int get failedTextures;
  void configure(
    ModelCamera view,
    Color backdrop, {
    required bool grid,
    required bool figure,
  });
  void shade(ModelShading mode, Color backdrop);
  void draw(Canvas canvas, Size size, double density);
  void dispose();
}

/// The renderer never receives a file name or a resource resolver.
final class ModelRenderer implements ModelDrawing {
  ModelRenderer._(this._scene, this._root, this.failedTextures);

  final fs.Scene _scene;
  final fs.Node _root;
  @override
  final int failedTextures;
  final _saved = <fs.MeshPrimitive, fs.Material>{};
  final camera = fs.PerspectiveCamera(position: Vector3(0, 0, 16));

  static Future<void> initialize() async {
    fs.FlutterScene.ensureInitialized();
    await fs.Scene.initializeStaticResources();
  }

  static Future<void> probe() async {
    await initialize();
    final world = fs.Scene();
    try {
      final material = fs.UnlitMaterial()
        ..vertexColorWeight = 0
        ..baseColorFactor = Vector4(1, 0, 0, 1);
      world.add(
        fs.Node(mesh: fs.Mesh(fs.CuboidGeometry(Vector3.all(2)), material)),
      );
      world.update(0);
      final recorder = PictureRecorder();
      world.render(
        fs.PerspectiveCamera(),
        Canvas(recorder),
        viewport: const Rect.fromLTWH(0, 0, 32, 32),
        pixelRatio: 1,
      );
      final picture = recorder.endRecording();
      try {
        final image = await picture.toImage(32, 32);
        try {
          final data = await image.toByteData(format: ImageByteFormat.rawRgba);
          const center = (16 * 32 + 16) * 4;
          if (data == null ||
              data.getUint8(center) <= data.getUint8(center + 1)) {
            throw StateError('The graphics device returned no probe geometry.');
          }
        } finally {
          image.dispose();
        }
      } finally {
        picture.dispose();
      }
    } finally {
      world.dispose();
    }
  }

  static Future<ModelRenderer> fromDisplay(ModelDisplay model) {
    final extent = Vector3.array(model.high) - Vector3.array(model.low);
    final longest = math.max(extent.x, math.max(extent.y, extent.z));
    return open(
      model.bytes!.materialize().asUint8List(),
      longestSide: longest,
      textureImages: model.textureImages,
      model: model,
    );
  }

  static Future<ModelRenderer> open(
    Uint8List checked, {
    required double longestSide,
    required List<int> textureImages,
    ModelDisplay? model,
  }) async {
    final failed = <int>{};
    final imageWarning = RegExp(
      r'^(?:Failed to decode )?glTF image (\d+)(?: references external URI|:)',
    );
    final root = await fs.Node.fromGlbBytes(
      checked,
      onWarning: (warning) {
        final match = imageWarning.firstMatch(warning.message);
        if (match == null) {
          throw const FormatException('Unsupported model feature');
        }
        failed.add(int.parse(match[1]!));
      },
    );
    final world = fs.Scene();
    try {
      model?.applyPlacements<fs.Node>(
        root.children,
        childrenOf: (node) => node.children,
        primitivesOf: (node) => node.mesh?.primitives.length ?? 0,
        clearMesh: (node) => node.mesh = null,
      );
      // The base bounds can lie entirely outside the view even when the
      // default morph moves every vertex into it.
      for (final node in root.meshNodes) {
        if (node.morphWeights != null) node.frustumCulled = false;
      }
      world.environment = fs.EnvironmentMap.studio();
      final scale = 10 / longestSide;
      root.scale = Vector3.all(scale);
      if (model != null) {
        root.position =
            (Vector3.array(model.high) + Vector3.array(model.low)) *
            (-0.5 * scale);
      }
      world.add(root);
      world.update(0);
      return ModelRenderer._(
        world,
        root,
        textureImages.where(failed.contains).length,
      );
    } catch (_) {
      world.dispose();
      rethrow;
    }
  }

  // Value snapshots let the release probe check duplicate-name placements
  // without exposing scene objects to the app.
  List<(double, bool)> childPlacements(List<int> path) {
    var node = _root;
    for (final index in path) {
      node = node.children[index];
    }
    return [
      for (final child in node.children) (child.position.x, child.mesh != null),
    ];
  }

  fs.Node? _figure, _grid;
  final _thin = fs.UnlitMaterial()
    ..alphaMode = fs.AlphaMode.blend
    ..vertexColorWeight = 0;
  final _major = fs.UnlitMaterial()
    ..alphaMode = fs.AlphaMode.blend
    ..vertexColorWeight = 0;
  Color? _gridColor;
  (ModelShading, Color)? _shading;

  fs.Node _makeFigure() {
    final body = fs.Node()..debugView = fs.DebugView.none;
    final grey = fs.PhysicallyBasedMaterial()
      ..baseColorFactor = fs.ColorToLinear(const Color(0xffa6acb6))
          .toLinearRgba()
      ..metallicFactor = 0;
    void piece(fs.Geometry geometry, double x, double y, [double z = 0]) {
      body.add(
        fs.Node(mesh: fs.Mesh(geometry, grey))..position = Vector3(x, y, z),
      );
    }

    piece(fs.CapsuleGeometry(radius: .105, height: .04), 0, 1.675);
    piece(fs.CapsuleGeometry(radius: .155, height: .34), 0, 1.19);
    for (final sign in [-1.0, 1.0]) {
      piece(fs.CapsuleGeometry(radius: .052, height: .58), sign * .216, 1.08);
      piece(fs.CapsuleGeometry(radius: .075, height: .76), sign * .096, .52);
      piece(fs.CuboidGeometry(Vector3(.15, .1, .26)), sign * .096, .05, .05);
    }
    _scene.add(body);
    return body;
  }

  fs.Node _makeGrid() {
    final grid = fs.Node()..debugView = fs.DebugView.none;
    for (final across in [true, false]) {
      final end = across ? Vector3(100, 0, 0) : Vector3(0, 0, 100);
      final geometry = fs.PolylineGeometry([-end, end], width: 1);
      final minor = fs.Mesh(geometry, _thin), major = fs.Mesh(geometry, _major);
      for (var i = -100; i <= 100; i++) {
        grid.add(
          fs.Node(mesh: i % 10 == 0 ? major : minor)
            ..position = across
                ? Vector3(0, 0, i.toDouble())
                : Vector3(i.toDouble(), 0, 0),
        );
      }
    }
    _scene.add(grid);
    return grid;
  }

  @override
  void configure(
    ModelCamera view,
    Color backdrop, {
    required bool grid,
    required bool figure,
  }) {
    final scale = 10 / view.longest;
    final d = view.distance * scale;
    final center = view.target * scale;
    final eye = center + view.eyeDirection * d;
    camera
      ..fovRadiansY = ModelCamera.fov
      ..position = Vector3.array(eye.storage)
      ..target = Vector3.array(center.storage)
      ..fovNear = math.max(.0001, d * .0005)
      ..fovFar = d + center.length + math.max(100, 4 * scale);
    if (figure) {
      final body = _figure ??= _makeFigure();
      body
        ..visible = true
        ..position = Vector3.array((view.feet * scale).storage)
        ..scale = Vector3.all(scale);
    } else {
      _figure?.visible = false;
    }
    if (grid) {
      final lines = _grid ??= _makeGrid();
      final step = view.step;
      double origin(double x) =>
          (x / (10 * step)).roundToDouble() * 10 * step * scale;
      lines
        ..visible = true
        ..scale = Vector3.all(step * scale)
        ..position = Vector3(
          origin(view.target.x),
          -view.half.y * scale,
          origin(view.target.z),
        );
      if (_gridColor != backdrop) {
        _gridColor = backdrop;
        final (ink, minor, major) = switch (backdrop.toARGB32()) {
          0xff000000 => (1.0, .17, .34),
          0xff808080 => (0.0, .16, .34),
          0xffffffff => (0.0, .13, .30),
          _ => (1.0, .13, .28),
        };
        _thin.baseColorFactor = Vector4(ink, ink, ink, minor);
        _major.baseColorFactor = Vector4(ink, ink, ink, major);
      }
    } else {
      _grid?.visible = false;
    }
  }

  @override
  void shade(ModelShading mode, Color backdrop) {
    if (_shading == (mode, backdrop)) return;
    _shading = (mode, backdrop);
    final flat = mode == ModelShading.wireframe;
    final debug = _scene.debug;
    if (mode == ModelShading.shaded) {
      debug.overlays.remove(fs.DebugOverlay.wireframe);
    } else {
      debug.overlays.add(fs.DebugOverlay.wireframe);
      debug.wireframeColor = flat
          ? (backdrop.computeLuminance() > .15
                ? Vector4(.071, .075, .082, 1)
                : Vector4(.906, .91, .922, 1))
          : Vector4(.435, .608, 1, 1);
    }
    _scene.toneMapping = flat
        ? fs.ToneMappingMode.linear
        : fs.ToneMappingMode.pbrNeutral;
    if (flat) {
      final fill = fs.UnlitMaterial()
        ..vertexColorWeight = 0
        ..baseColorFactor = fs.ColorToLinear(backdrop).toLinearRgba();
      for (final node in _root.meshNodes) {
        for (final part in node.mesh!.primitives) {
          _saved.putIfAbsent(part, () => part.material);
          part.material = fill;
        }
      }
    } else {
      for (final entry in _saved.entries) {
        entry.key.material = entry.value;
      }
      _saved.clear();
    }
  }

  @override
  void draw(Canvas canvas, Size size, double density) {
    final ratio = math.min(
      density,
      math.min(3840 / size.width, 2160 / size.height),
    );
    _scene.update(0);
    _scene.render(
      camera,
      canvas,
      viewport: Offset.zero & size,
      pixelRatio: ratio,
    );
  }

  @override
  void dispose() {
    _saved.clear();
    _grid?.debugView = null;
    _figure?.debugView = null;
    _scene.dispose();
  }
}

/// A paint callback cannot synchronously change the page's state.
final class ModelPainter extends CustomPainter {
  ModelPainter(this.draw, this.report);
  final void Function(Canvas, Size) draw;
  final void Function(Object?) report;

  @override
  void paint(Canvas canvas, Size size) {
    Object? failure;
    try {
      draw(canvas, size);
    } catch (error) {
      failure = error;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => report(failure));
  }

  @override
  bool shouldRepaint(ModelPainter oldDelegate) => oldDelegate.draw != draw;
}
