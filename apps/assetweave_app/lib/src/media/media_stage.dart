import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controls.dart';
import '../preferences.dart';
import '../theme.dart';

const mediaMargin = 24.0;
const mediaZoomSteps = [1, 2, 3, 4, 6, 8, 12, 16, 24, 32];

double fitMedia(Size image, Size available) {
  if (image.isEmpty || available.isEmpty) return 0;
  final ratio = math.min(
    available.width / image.width,
    available.height / image.height,
  );
  return ratio < 1 ? ratio : ratio.floorToDouble();
}

double? nextMediaScale(double current, double fit, {required bool increase}) {
  if (increase) {
    for (final step in mediaZoomSteps) {
      if (step > current) return step.toDouble();
    }
    return null;
  }
  for (final step in mediaZoomSteps.reversed) {
    if (step < current) {
      return fit < current && fit > step ? fit : step.toDouble();
    }
  }
  return fit < current ? fit : null;
}

FilterQuality mediaFilter(double scale) =>
    scale < 1 ? FilterQuality.medium : FilterQuality.none;

Offset clampMediaPan(Offset value, Size image, Size stage) {
  double limit(double content, double viewport) =>
      content <= viewport ? 0 : (content + 2 * mediaMargin - viewport) / 2;
  final x = limit(image.width, stage.width);
  final y = limit(image.height, stage.height);
  return Offset(value.dx.clamp(-x, x), value.dy.clamp(-y, y));
}

/// Centres a picture on whole pixels. Unfiltered art tears between two pixels.
final class MediaCenter extends StatelessWidget {
  const MediaCenter({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      CustomSingleChildLayout(delegate: const _WholePixels(), child: child);
}

final class _WholePixels extends SingleChildLayoutDelegate {
  const _WholePixels();

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    ((size.width - child.width) / 2).roundToDouble(),
    ((size.height - child.height) / 2).roundToDouble(),
  );

  @override
  bool shouldRelayout(_WholePixels oldDelegate) => false;
}

final class MediaImage extends StatefulWidget {
  const MediaImage(
    this.pixels, {
    super.key,
    required this.size,
    required this.filter,
  });
  final MediaPixels pixels;
  final Size size;
  final FilterQuality filter;
  @override
  State<MediaImage> createState() => _MediaImageState();
}

final class _MediaImageState extends State<MediaImage> {
  ui.Image? _image;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(MediaImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.pixels, widget.pixels)) _open();
  }

  void _open() {
    final revision = ++_revision;
    final pixels = widget.pixels;
    _image?.dispose();
    _image = null;
    ui.decodeImageFromPixels(
      pixels.rgba,
      pixels.width,
      pixels.height,
      ui.PixelFormat.rgba8888,
      (image) {
        if (!mounted || revision != _revision) {
          image.dispose();
        } else {
          setState(() => _image = image);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) => RawImage(
    image: _image,
    width: widget.size.width,
    height: widget.size.height,
    fit: BoxFit.fill,
    filterQuality: widget.filter,
  );

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }
}

String previewLabel(MemberMedia member) => switch (member.reason) {
  MediaReason.unsupported => 'No preview',
  MediaReason.invalidImage => "Can't show",
  MediaReason.missingOrCorrupt => 'Stored copy damaged',
  MediaReason.decodeLimit when member.detail == MediaLimit.busy =>
    'Preview timed out',
  MediaReason.decodeLimit when member.detail == MediaLimit.aggregate =>
    'Over pixel budget',
  MediaReason.decodeLimit || MediaReason.tooLarge => 'Too large to preview',
  null => 'Available',
};

String? previewDetail(MemberMedia member, String retryHint) =>
    switch (member.reason) {
      MediaReason.unsupported => 'Not a PNG or GIF',
      MediaReason.invalidImage => 'Image data is damaged',
      MediaReason.missingOrCorrupt => 'Kept in the record',
      MediaReason.decodeLimit when member.detail == MediaLimit.busy =>
        retryHint,
      _ => null,
    };

Color mediaWarningFill(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xff3b3221)
    : const Color(0xfff4eacf);
Color mediaWarningInk(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xffedd69d)
    : const Color(0xff694b10);

final class MediaOverlayTag extends StatelessWidget {
  const MediaOverlayTag(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xcc121315),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Text(
        label,
        style: awCaption.copyWith(color: const Color(0xffe7e8eb)),
      ),
    ),
  );
}

final class MediaBackdropButtons extends StatelessWidget {
  const MediaBackdropButtons(this.value, this.onChange, {super.key});
  final StageBackdrop value;
  final ValueChanged<StageBackdrop> onChange;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final checker =
        value == StageBackdrop.darkChecker ||
        value == StageBackdrop.lightChecker;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AwButton(
          icon: true,
          size: 32,
          label: 'Checker',
          tooltip: 'Checker',
          toggled: checker,
          onPressed: () => onChange(
            dark ? StageBackdrop.darkChecker : StageBackdrop.lightChecker,
          ),
          child: const Icon(Icons.grid_on, size: 14),
        ),
        for (final (choice, color, label) in [
          (StageBackdrop.black, Colors.black, 'Black'),
          (StageBackdrop.midGrey, Colors.grey, 'Grey'),
          (StageBackdrop.white, Colors.white, 'White'),
        ])
          AwButton(
            icon: true,
            size: 32,
            label: label,
            tooltip: label,
            toggled: value == choice,
            onPressed: () => onChange(choice),
            child: Container(
              width: 13,
              height: 13,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(3),
                border: Border.all(
                  color: AwPalette.of(context)[AwColor.controlLine],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

String reviewLabel(CandidateReviewState state) => switch (state) {
  CandidateReviewState.unreviewed => 'Unreviewed',
  CandidateReviewState.approved => 'Approved',
  CandidateReviewState.rejected => 'Rejected',
  CandidateReviewState.reviewedUndecided => 'Undecided',
};

(AwColor, AwColor) reviewColors(CandidateReviewState state) => switch (state) {
  CandidateReviewState.approved => (AwColor.approvedFill, AwColor.approvedInk),
  CandidateReviewState.rejected => (AwColor.rejectedFill, AwColor.rejectedInk),
  CandidateReviewState.reviewedUndecided => (
    AwColor.undecidedFill,
    AwColor.undecidedInk,
  ),
  CandidateReviewState.unreviewed => (
    AwColor.unreviewedFill,
    AwColor.unreviewedInk,
  ),
};

final class MediaBadges extends StatelessWidget {
  const MediaBadges(
    this.row, {
    super.key,
    this.unreviewed = false,
    this.isNew = false,
    this.hidden = false,
    this.showSelected = true,
  });
  final CandidateArtwork? row;
  final bool unreviewed;
  final bool isNew;
  final bool hidden;
  final bool showSelected;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    Widget badge(String text, AwColor bg, AwColor fg) => DecoratedBox(
      decoration: BoxDecoration(
        color: palette[bg],
        borderRadius: BorderRadius.circular(99),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        child: Text(
          text,
          style: awCaption.copyWith(color: palette[fg], height: 1.15),
        ),
      ),
    );
    final state = row?.candidate.reviewState;
    final (bg, fg) = reviewColors(state ?? CandidateReviewState.unreviewed);
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        if (showSelected && row?.selected == true)
          badge('✓ Selected', AwColor.accent, AwColor.onAccent),
        if (state != null &&
            (unreviewed || state != CandidateReviewState.unreviewed))
          badge(reviewLabel(state), bg, fg),
        if (hidden) badge('Hidden', AwColor.raised, AwColor.muted),
        if (isNew) badge('New', AwColor.accentFill, AwColor.accentInk),
      ],
    );
  }
}
