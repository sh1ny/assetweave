import 'dart:math' as math;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'media_stage.dart';

typedef ModelData = Map<String, Object?>;
final _decimal = NumberFormat.decimalPattern('en_US');
String number(Object? value) =>
    value == null ? 'Not checked' : _decimal.format(value);
String quantity(Object? n, String unit) =>
    n == null ? 'Not checked' : '${number(n)} $unit';
String modelKind(String format) => switch (format) {
  'gltf' => '3D model (glTF)',
  'blend' => 'Blender file',
  _ => '3D model (${formatLabel(format)})',
};
String formatLabel(String format) => switch (format) {
  'blend' => '.blend',
  'gltf' => '.gltf',
  _ => format.toUpperCase(),
};

/// The grid receives counts in place of the viewer's lists.
final class ModelView {
  ModelView(this.format, this.data, {required this.godot});
  final String format;
  final ModelData? data;
  final bool godot;
  String get label => format == 'blend' ? 'BLEND' : formatLabel(format);
  ModelData? get facts => data?['facts'] as ModelData?;
  String? get status => data?['status'] as String?;
  List<ModelData> get warnings => godot
      ? const []
      : (data?['warnings'] as List?)?.cast<ModelData>() ?? const [];
  String get warningCount =>
      '${warnings.length} warning${warnings.length == 1 ? '' : 's'}';
  String get triangles => quantity(facts?['triangles'], 'triangles');
  String get size {
    final box = facts?['sizeMetres'] as ModelData?;
    if (box == null) return facts?['vertices'] == 0 ? 'None' : 'Not checked';
    final sides = [
      for (final key in ['width', 'depth', 'height']) box[key]! as num,
    ];
    final cm = sides.every((side) => side < 1);
    String format(num side) {
      if (!cm) return side.toStringAsFixed(2);
      if (side > 0 && side < .0005) return '<0.1';
      return (side * 100).toStringAsFixed(1);
    }

    return '${sides.map(format).join(' × ')} ${cm ? 'cm' : 'm'}';
  }

  List<ModelData> rows(String key) => (facts![key]! as List).cast<ModelData>();
  int count(String key) => switch (facts![key]) {
    final List<Object?> list => list.length,
    final int n => n,
    _ => 0,
  };
  String total(String key) => count(key) == 0 ? 'None' : number(count(key));
  String get largest {
    int? px = facts?['largest'] as int?;
    if (facts?['textures'] is List) {
      if (rows('textures').isNotEmpty &&
          rows('textures').last['width'] == null) {
        return 'Not checked';
      }
      for (final row in rows('textures')) {
        for (final key in ['width', 'height']) {
          if (row[key] case final int value) px = math.max(px ?? 0, value);
        }
      }
    }
    return px == null ? 'Not checked' : 'largest $px px';
  }

  String get title => switch (status) {
    'unreadable' => "Can't read",
    'limit' => 'Too large to read',
    'timeout' => 'Reading timed out',
    'unsupported' => 'No facts for ${formatLabel(format)}',
    'ready' => triangles,
    _ => 'Reading the model…',
  };
  static ModelView? of(
    MemberMedia? member,
    String? hint, {
    required bool godot,
  }) {
    if (member?.format != null ||
        member?.reason == MediaReason.missingOrCorrupt) {
      return null;
    }
    final model = member?.model;
    final format = model?['format'] as String? ?? hint;
    if (format == null) return null;
    return ModelView(
      format,
      member?.detail == MediaLimit.busy ? const {'status': 'timeout'} : model,
      godot: godot,
    );
  }
}

class ModelPicture extends StatelessWidget {
  const ModelPicture(
    this.model, {
    super.key,
    this.small = false,
    this.artwork = false,
    this.loading = false,
    required this.retryHint,
  });
  const ModelPicture.row({super.key})
    : model = null,
      small = true,
      artwork = false,
      loading = false,
      retryHint = null;
  final String? retryHint;
  final ModelView? model;
  final bool small, artwork, loading;
  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final m = model;
    final ready = m?.facts != null;
    final clips = ready ? m!.count('clips') : 0;
    final warn = m != null && m.warnings.isNotEmpty;
    final detail = switch (m?.status) {
      'unreadable' => 'Model data is damaged',
      'timeout' => retryHint,
      'ready' => m!.size,
      _ => null,
    };
    final warning = warn
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: palette[AwColor.undecidedFill],

              borderRadius: BorderRadius.circular(4),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.warning_amber_outlined,
                  size: 12,
                  color: palette[AwColor.undecidedInk],
                ),
                const SizedBox(width: 4),
                Text(
                  m.warningCount,
                  style: awCaption.copyWith(
                    color: palette[AwColor.undecidedInk],
                  ),
                ),
              ],
            ),
          )
        : null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette[AwColor.raised],
        border: Border.all(color: palette[AwColor.line]),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CustomPaint(
                    key: const ValueKey('model-cube'),
                    size: Size.square(small ? 20 : 24),
                    painter: _Cube(palette[AwColor.subtle]),
                  ),
                  if (m != null && m.status != null) ...[
                    SizedBox(
                      height: artwork
                          ? 4
                          : small
                          ? 2
                          : 8,
                    ),
                    Text(
                      small && ready ? number(m.facts!['triangles']) : m.title,
                      style: awCaption.copyWith(
                        fontWeight: ready ? FontWeight.w600 : FontWeight.normal,
                      ),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (artwork && warning != null)
                      warning
                    else if (small ? ready : detail != null)
                      Text(
                        small ? 'triangles' : detail!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: awCaption.copyWith(
                          color: palette[AwColor.muted],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          if (!small && m != null)
            Positioned(
              top: 6,
              right: 6,
              child: MediaOverlayTag(
                artwork || clips == 0
                    ? m.label
                    : '${m.label} · $clips clip${clips == 1 ? '' : 's'}',
              ),
            ),
          if (!small && !artwork && warning != null)
            Positioned(left: 6, bottom: 6, child: warning),
          if (loading)
            const Positioned(
              bottom: 6,
              left: 6,
              child: MediaOverlayTag('Reading…'),
            ),
        ],
      ),
    );
  }
}

class _Cube extends CustomPainter {
  const _Cube(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final outline = Path()
      ..moveTo(12, 3)
      ..lineTo(20, 7.5)
      ..lineTo(20, 16.5)
      ..lineTo(12, 21)
      ..lineTo(4, 16.5)
      ..lineTo(4, 7.5)
      ..close()
      ..moveTo(4, 7.5)
      ..lineTo(12, 12)
      ..lineTo(20, 7.5)
      ..moveTo(12, 12)
      ..lineTo(12, 21);
    canvas.drawPath(
      outline,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_Cube oldDelegate) => oldDelegate.color != color;
}
