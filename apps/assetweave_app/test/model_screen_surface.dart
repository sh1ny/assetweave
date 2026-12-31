import 'dart:typed_data';
import 'dart:ui';

import 'package:assetweave_app/src/media/model_camera.dart';
import 'package:assetweave_app/src/media/model_renderer.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

import '../../../packages/assetweave_core/test/fixtures/glb.dart'
    show ModelFixture;

// A real checked GLB sets the screen bounds and eligibility. Widget tests
// have no Impeller context; only the extracted ZIP proves a GPU draw.
ModelDisplay screenGeometry(String state, bool guard) {
  final (x, y, z) = state.contains('coin')
      ? (.05, .05, .003)
      : state == 'large-wall'
      ? (40.0, 5.0, 2.2)
      : guard
      ? (.92, 1.86, .41)
      : (1.2, .95, .8);
  final model = ModelFixture();
  final points = model.accessor(
    Float32List.fromList([0, 0, 0, x, 0, z, 0, y, 0]),
    'VEC3',
    3,
    extra: {
      'min': [0, 0, 0],
      'max': [x, y, z],
    },
  );
  model.fields.addAll({
    'scenes': [
      {
        'nodes': [0, if (guard) 1],
      },
    ],
    'nodes': [
      {'mesh': 0, if (guard) 'skin': 0},
      if (guard) <String, Object?>{},
    ],
    if (guard)
      'skins': [
        {
          'joints': [1],
        },
      ],
    'meshes': [
      {
        'primitives': [
          {
            'attributes': {
              'POSITION': points,
              if (guard) ...{
                'JOINTS_0': model.accessor(
                  Uint8List(12),
                  'VEC4',
                  3,
                  component: 5121,
                ),
                'WEIGHTS_0': model.accessor(
                  Float32List.fromList([
                    for (var i = 0; i < 3; i++) ...[1, 0, 0, 0],
                  ]),
                  'VEC4',
                  3,
                ),
              },
            },
            if (guard)
              'targets': [
                {'POSITION': points},
              ],
          },
        ],
        if (guard) 'weights': [0],
      },
    ],
  });
  final result = checkModelDisplay(model.build());
  if (result.reason != null || result.unsafeMorph) {
    throw StateError('Unexpected screen geometry: ${result.reason}');
  }
  return result;
}

/// The mock surface projects the actual camera's bounds, scale and orientation.
/// It does not emulate lighting, occlusion, skinning, or edge quality.
final class ScreenSurface implements ModelDrawing {
  ScreenSurface(this.state);
  final String state;
  @override
  int get failedTextures => state == 'textures-missing' ? 2 : 0;
  late ModelCamera camera;
  late bool grid, figure;
  late ModelShading mode;
  late Color ink, background;
  @override
  void configure(
    ModelCamera view,
    Color backdrop, {
    required bool grid,
    required bool figure,
  }) {
    camera = view;
    this.grid = grid;
    this.figure = figure;
  }

  @override
  void shade(ModelShading mode, Color backdrop) {
    this.mode = mode;
    background = backdrop;
    ink = backdrop.computeLuminance() > .15
        ? const Color(0xff121315)
        : const Color(0xffe7e8eb);
  }

  @override
  void draw(Canvas canvas, Size size, double density) {
    final c = camera;
    final right = c.right, up = c.up, eye = c.eyeDirection;
    Offset project(Vector3 point) {
      final r = point - c.target;
      return size.center(Offset.zero) +
          Offset(right.dot(r), -up.dot(r)) *
              (size.height /
                  (2 * ModelCamera.tangent * (c.distance - eye.dot(r))));
    }

    final h = c.half;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (grid) {
      final paint = Paint();
      for (var i = -100; i <= 100; i++) {
        paint.color = ink.withValues(alpha: i % 10 == 0 ? .28 : .13);
        for (final across in [true, false]) {
          final axis = across ? Vector3(1, 0, 0) : Vector3(0, 0, 1);
          final mid = Vector3(
            across ? 0 : i * c.step,
            -h.y,
            across ? i * c.step : 0,
          );
          final limit =
              (c.distance * .97 - eye.dot(mid - c.target)) / eye.dot(axis);
          if (limit.abs() > 1000 * c.step) continue;
          final end = eye.dot(axis) > 0 ? limit : -limit;
          if (end < -100 * c.step) continue;
          final dir = axis * eye.dot(axis).sign;
          canvas.drawLine(
            project(mid - dir * (100 * c.step)),
            project(mid + dir * end),
            paint,
          );
        }
      }
    }
    final fill = Paint();
    if (figure && c.head != null) {
      final foot = project(c.feet),
          head = c.head!,
          height = (foot - head).distance;
      fill.color = const Color(0xffa6acb6);
      canvas.drawCircle(head + Offset(0, height * .065), height * .065, fill);
      fill.strokeCap = StrokeCap.round;
      for (final sign in [-1, 1]) {
        Offset limb(double x, double y) =>
            Offset.lerp(foot, head, y)! + Offset(sign * x * height, 0);
        canvas.drawLine(
          limb(.05, .04),
          limb(.04, .53),
          fill..strokeWidth = height * .085,
        );
        canvas.drawLine(
          limb(.14, .43),
          limb(.09, .77),
          fill..strokeWidth = height * .06,
        );
      }
      canvas.drawLine(
        Offset.lerp(foot, head, .55)!,
        Offset.lerp(foot, head, .77)!,
        fill..strokeWidth = height * .2,
      );
    }
    final corners = [
      for (var i = 0; i < 8; i++)
        project(
          Vector3(
            i.isOdd ? h.x : -h.x,
            (i & 2) == 0 ? -h.y : h.y,
            (i & 4) == 0 ? -h.z : h.z,
          ),
        ),
    ];
    for (final (face, color) in [
      ([0, 2, 6, 4], 0xff775436),
      ([4, 5, 7, 6], 0xff9f7243),
      ([2, 3, 7, 6], 0xffbc925f),
    ]) {
      final path = Path()..addPolygon([for (final i in face) corners[i]], true);
      fill.color = mode == ModelShading.wireframe
          ? background
          : failedTextures > 0
          ? const Color(0xffc7c7c7)
          : Color(color);
      canvas.drawPath(path, fill);
      if (mode != ModelShading.shaded) {
        final edge = Paint()
          ..style = PaintingStyle.stroke
          ..color = mode == ModelShading.both ? const Color(0xff6f9bff) : ink;
        canvas.drawPath(path, edge);
        canvas.drawLine(corners[face.first], corners[face[2]], edge);
      }
    }
    canvas.restore();
  }

  @override
  void dispose() {}
}
