import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'preferences.dart';

final class StageSurface extends StatelessWidget {
  const StageSurface({super.key, required this.backdrop, this.child});
  final StageBackdrop backdrop;
  final Widget? child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _BackdropPainter(backdrop),
    child: child ?? const SizedBox.expand(),
  );
}

final class _BackdropPainter extends CustomPainter {
  const _BackdropPainter(this.backdrop);
  final StageBackdrop backdrop;

  @override
  void paint(Canvas canvas, Size size) {
    final (base, checker) = switch (backdrop) {
      StageBackdrop.darkChecker => (
        const Color(0xff2a2a2a),
        const Color(0xff353535),
      ),
      StageBackdrop.lightChecker => (
        const Color(0xffd6d6d6),
        const Color(0xfff0f0f0),
      ),
      StageBackdrop.black => (Colors.black, null),
      StageBackdrop.midGrey => (const Color(0xff808080), null),
      StageBackdrop.white => (Colors.white, null),
    };
    final paint = Paint()..color = base;
    canvas.drawRect(Offset.zero & size, paint);
    if (checker == null) return;
    paint.color = checker;
    const cell = 8.0;
    for (var y = 0, odd = false; y < size.height;) {
      for (var x = odd ? 8 : 0; x < size.width; x += 16) {
        canvas.drawRect(
          Rect.fromLTWH(x.toDouble(), y.toDouble(), cell, cell),
          paint,
        );
      }
      y += 8;
      odd = !odd;
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter oldDelegate) =>
      oldDelegate.backdrop != backdrop;
}

enum PreviewSprite { crate, gear, drop, character }

final class StageSprite extends StatelessWidget {
  const StageSprite(this.sprite, {super.key, required this.size});
  final PreviewSprite sprite;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _SpritePainter(sprite));
}

final class _SpritePainter extends CustomPainter {
  const _SpritePainter(this.type);
  final PreviewSprite type;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 80, size.height / 80);
    final paint = Paint();
    void rect(
      double x,
      double y,
      double w,
      double h,
      int color, [
      double radius = 0,
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, w, h),
          Radius.circular(radius),
        ),
        paint..color = Color(color),
      );
    }

    void circle(double x, double y, double r, int color) {
      canvas.drawCircle(Offset(x, y), r, paint..color = Color(color));
    }

    switch (type) {
      case PreviewSprite.crate:
        rect(12, 21, 56, 48, 0xff875732, 3);
        rect(12, 21, 56, 10, 0xffad7648);
        rect(17, 34, 46, 4, 0xff694023);
        rect(17, 50, 46, 4, 0xff694023);
        rect(35, 21, 10, 48, 0xff694023);
      case PreviewSprite.gear:
        canvas.save();
        canvas.translate(40, 40);
        for (var i = 0; i < 8; i++) {
          rect(-6, -34, 12, 21, 0xff9aa7b0, 2);
          canvas.rotate(math.pi / 4);
        }
        canvas.restore();
        circle(40, 40, 24, 0xff9aa7b0);
        circle(40, 40, 9, 0xff48535e);
      case PreviewSprite.drop:
        final drop = Path()
          ..moveTo(40, 11)
          ..cubicTo(32, 22, 21, 34, 21, 47)
          ..cubicTo(21, 74, 59, 74, 59, 47)
          ..cubicTo(59, 34, 48, 22, 40, 11);
        canvas.drawPath(drop, paint..color = const Color(0xff38aa9e));
        final shine = Path()
          ..moveTo(33, 42)
          ..quadraticBezierTo(28, 54, 40, 57);
        canvas.drawPath(
          shine,
          paint
            ..color = const Color(0xffd5fff2)
            ..strokeWidth = 3.5
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke,
        );
      case PreviewSprite.character:
        circle(40, 27, 12, 0xffefc79c);
        rect(30, 55, 7, 16, 0xff313246, 1);
        rect(43, 55, 7, 16, 0xff313246, 1);
        rect(26, 39, 28, 28, 0xff5969b6, 8);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SpritePainter oldDelegate) => oldDelegate.type != type;
}
