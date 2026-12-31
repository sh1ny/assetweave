import 'dart:math' as math;
import 'dart:ui';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

/// Metres relative to the centre of the counted rest bounds. Only the
/// renderer converts to the normalised coordinates used for line drawing.
final class ModelCamera {
  ModelCamera(ModelDisplay model)
    : half = (Vector3.array(model.high) - Vector3.array(model.low)) * .5;
  final Vector3 half;
  late final double longest = 2 * math.max(half.x, math.max(half.y, half.z));
  late final Vector3 feet = Vector3(-half.x - .54, -half.y, -half.z - .3);
  static const fov = 35 * math.pi / 180;
  static final tangent = math.tan(fov / 2);
  double yaw = -math.pi / 6, pitch = math.pi / 10, distance = 1;
  Vector3 target = Vector3.zero();
  Size viewport = Size.zero;
  Vector3 get eyeDirection => Vector3(
    math.sin(yaw) * math.cos(pitch),
    math.sin(pitch),
    math.cos(yaw) * math.cos(pitch),
  );
  Vector3 get right => Vector3(math.cos(yaw), 0, -math.sin(yaw));
  Vector3 get up => eyeDirection.cross(right);
  double get height => 2 * distance * tangent;
  double get step => math
      .pow(10, (math.log(height / 6) / math.ln10).floor().clamp(-3, 1))
      .toDouble();
  String get gridLabel => step >= 1
      ? '${step.round()} m'
      : step >= .01
      ? '${(step * 100).round()} cm'
      : '1 mm';
  double get farLimit =>
      math.max(50 * longest, 10 / math.min(1.0, viewport.aspectRatio));
  bool _framed = true;
  bool _forceFigure = false;

  void resize(Size size, {required bool figure}) {
    viewport = size;
    if (_framed) frame(figure: figure, force: _forceFigure);
  }

  void frame({required bool figure, bool force = false, bool reset = false}) {
    _framed = true;
    _forceFigure = force;
    if (reset) {
      yaw = -math.pi / 6;
      pitch = math.pi / 10;
    }
    final low = -half, high = half.clone();
    if (figure && (force || longest >= .6)) {
      low.x = feet.x - .29;
      low.z = feet.z - .12;
      high.y = math.max(high.y, feet.y + 1.8);
    }
    target = (low + high) * .5;
    final xAxis = right, yAxis = up, zAxis = eyeDirection;
    // Each corner bounds the camera centre from both sides of the
    // frustum. Fit the tightest pair of planes on each axis, rather
    // than wasting space in front of an oblique or very long model.
    final sy = tangent * .86, sx = sy * viewport.aspectRatio;
    var left = double.infinity, bottom = double.infinity;
    var rightmost = double.negativeInfinity, top = double.negativeInfinity;
    for (var i = 0; i < 8; i++) {
      final corner = Vector3(
        i.isOdd ? high.x : low.x,
        (i & 2) == 0 ? low.y : high.y,
        (i & 4) == 0 ? low.z : high.z,
      )..sub(target);
      final x = xAxis.dot(corner), y = yAxis.dot(corner), z = zAxis.dot(corner);
      left = math.min(left, x - sx * z);
      rightmost = math.max(rightmost, x + sx * z);
      bottom = math.min(bottom, y - sy * z);
      top = math.max(top, y + sy * z);
    }
    target.addScaled(xAxis, (left + rightmost) / 2);
    target.addScaled(yAxis, (bottom + top) / 2);
    distance = math.max(
      (rightmost - left) / (2 * sx),
      (top - bottom) / (2 * sy),
    );
  }

  void turn(double horizontal, double vertical) {
    yaw += horizontal;
    pitch = (pitch + vertical).clamp(-1.55, 1.55);
  }

  void pan(Offset delta) {
    _framed = false;
    final metres = height / viewport.height;
    target.addScaled(right, -delta.dx * metres);
    target.addScaled(up, delta.dy * metres);
  }

  void zoom(bool closer) {
    _framed = false;
    distance = (distance * (closer ? .8 : 1.25)).clamp(.05 * longest, farLimit);
  }

  Offset? get head {
    final relative = feet - target
      ..y += 1.8;
    final depth = distance - relative.dot(eyeDirection);
    if (depth <= 0) return null;
    final factor = viewport.height / (2 * tangent * depth);
    final point =
        viewport.center(Offset.zero) +
        Offset(relative.dot(right), -relative.dot(up)) * factor;
    return viewport.contains(point) ? point : null;
  }
}
