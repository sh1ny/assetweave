import 'dart:ui' show SemanticsRole;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

final class FocusRing extends StatelessWidget {
  const FocusRing({
    super.key,
    required this.visible,
    required this.child,
    this.radius = 6,
  });
  final bool visible;
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      child,
      if (visible)
        Positioned.fill(
          left: -4,
          top: -4,
          right: -4,
          bottom: -4,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius + 4),
                border: Border.all(
                  color: AwPalette.of(context)[AwColor.focus],
                  width: 2,
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

final class AwButton extends StatefulWidget {
  const AwButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.label,
    this.tooltip,
    this.focusNode,
    this.toggled,
    this.expanded,
    this.icon = false,
    this.primary = false,
    this.blocked = false,
    this.quiet = false,
    this.horizontalPadding = 12,
    this.size,
    this.pressedColors,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final String? label;
  final String? tooltip;
  final FocusNode? focusNode;
  final bool? toggled;
  final bool? expanded;
  final bool icon;
  final bool blocked;
  final bool primary;
  final bool quiet;
  final double horizontalPadding;
  final double? size;
  final (AwColor fill, AwColor ink)? pressedColors;

  @override
  State<AwButton> createState() => _AwButtonState();
}

final class _AwButtonState extends State<AwButton> {
  bool focused = false;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final enabled = widget.onPressed != null && !widget.blocked;
    final active = widget.toggled == true || widget.expanded == true;
    final chromeless = widget.icon || widget.quiet;
    final bg = !enabled && !chromeless
        ? palette[AwColor.disabledFill]
        : widget.primary
        ? palette[AwColor.accent]
        : active
        ? palette[widget.pressedColors?.$1 ?? AwColor.accentFill]
        : Colors.transparent;
    final fg = !enabled
        ? palette[AwColor.disabledInk]
        : widget.primary
        ? palette[AwColor.onAccent]
        : active
        ? palette[widget.pressedColors?.$2 ?? AwColor.accentInk]
        : widget.icon
        ? palette[AwColor.muted]
        : palette[AwColor.text];
    final size = widget.size ?? (widget.icon ? 32 : 34);
    final button = Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      toggled: widget.toggled,
      expanded: widget.expanded,
      onTap: widget.onPressed,
      child: FocusRing(
        visible: focused,
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: chromeless || !enabled
                ? BorderSide.none
                : BorderSide(
                    color:
                        palette[widget.primary
                            ? AwColor.accent
                            : AwColor.controlLine],
                  ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            focusNode: widget.focusNode,
            excludeFromSemantics: true,
            onTap: widget.onPressed,
            onFocusChange: (value) => setState(() => focused = value),
            hoverColor: palette[AwColor.raised].withValues(alpha: .36),
            child: SizedBox(
              height: size,
              width: widget.icon ? size : null,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.icon ? 0 : widget.horizontalPadding,
                ),
                child: Center(
                  widthFactor: 1,
                  child: IconTheme.merge(
                    data: IconThemeData(size: 16, color: fg),
                    child: DefaultTextStyle(
                      style: Theme.of(context).textTheme.labelLarge!
                          .copyWith(color: fg),
                      child: widget.label == null
                          ? widget.child
                          : ExcludeSemantics(child: widget.child),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final tooltip = widget.tooltip ?? widget.label;
    return tooltip == null
        ? button
        : Tooltip(message: tooltip, excludeFromSemantics: true, child: button);
  }
}

final class AwAlert extends StatelessWidget {
  const AwAlert(this.title, this.message, {super.key, this.action});
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    return Semantics(
      role: SemanticsRole.alert,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette[AwColor.errorFill],
          border: Border.all(color: palette[AwColor.errorEdge]),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.error_outline,
                size: 16,
                color: palette[AwColor.errorInk],
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DefaultTextStyle(
                  style: Theme.of(context).textTheme.bodySmall!
                      .copyWith(color: palette[AwColor.errorInk]),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(message),
                      if (action case final button?) ...[
                        const SizedBox(height: 6),
                        button,
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class DashedFrame extends StatelessWidget {
  const DashedFrame({
    super.key,
    required this.child,
    this.radius = 8,
    this.color,
    this.strokeWidth = 1,
    this.dash = 3,
    this.gap = 3,
  });
  final Widget child;
  final double radius;
  final Color? color;
  final double strokeWidth;
  final double dash;
  final double gap;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: _DashedBorder(
      color ?? AwPalette.of(context)[AwColor.placeholderLine],
      radius,
      strokeWidth,
      dash,
      gap,
    ),
    child: child,
  );
}

final class _DashedBorder extends CustomPainter {
  const _DashedBorder(
    this.color,
    this.radius,
    this.strokeWidth,
    this.dash,
    this.gap,
  );
  final Color color;
  final double radius;
  final double strokeWidth;
  final double dash;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final box = (Offset.zero & size).deflate(strokeWidth / 2);
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(box, Radius.circular(radius)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    for (final metric in path.computeMetrics()) {
      for (var start = 0.0; start < metric.length; start += dash + gap) {
        canvas.drawPath(metric.extractPath(start, start + dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.radius != radius ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.dash != dash ||
      oldDelegate.gap != gap;
}
