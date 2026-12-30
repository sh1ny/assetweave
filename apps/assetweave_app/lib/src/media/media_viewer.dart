import 'dart:async';
import 'dart:math' as math;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controls.dart';
import '../preferences.dart';
import '../stage.dart';
import '../theme.dart';
import 'game_size_view.dart';
import 'media_session.dart';
import 'media_stage.dart';
import 'model_sheet.dart';
import 'review_widgets.dart';

final class MediaViewer extends StatefulWidget {
  const MediaViewer({
    super.key,
    required this.media,
    required this.backdrop,
    required this.stageFocus,
    required this.onBack,
    required this.onSave,
  });
  final MediaSession media;
  final StageBackdrop backdrop;
  final FocusNode stageFocus;
  final VoidCallback onBack;
  final ValueChanged<String> onSave;

  @override
  State<MediaViewer> createState() => _MediaViewerState();
}

final class _MediaViewerState extends State<MediaViewer> {
  bool _ids = false;
  MediaSession get media => widget.media;
  StageBackdrop get backdrop => widget.backdrop;
  FocusNode get stageFocus => widget.stageFocus;
  VoidCallback get onBack => widget.onBack;
  ValueChanged<String> get onSave => widget.onSave;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final palette = AwPalette.of(context);
      final view = media.viewer!;
      final candidate = view.candidateId != null;
      final compact = MediaQuery.sizeOf(context).width < 1280;
      final wrapBar = constraints.maxWidth < 650;
      final mismatch = candidate && media.review.placed == null;
      final reviewHeight = candidate
          ? 66 +
                (_ids ? 32 : 0) +
                (wrapBar ? 90 : 56) +
                (compact ? 152 : 178) +
                (mismatch ? 84 : 0)
          : 0;
      final member = media.displayMember;
      final model = media.modelView;
      final pixels = media.frame?.pixels;
      final stage = Size(
        constraints.maxWidth,
        math.max(0, constraints.maxHeight - 136 - reviewHeight),
      );
      final actualSize = pixels == null
          ? Size.zero
          : Size(pixels.width.toDouble(), pixels.height.toDouble());
      final fit = fitMedia(
        actualSize,
        Size(
          math.max(0, stage.width - 2 * mediaMargin),
          math.max(0, stage.height - 2 * mediaMargin),
        ),
      );
      final scale = view.zoom?.toDouble() ?? fit;
      final scaled = actualSize * scale;
      final pan = clampMediaPan(view.pan, scaled, stage);
      final index = media.viewerIndex;
      final files =
          media.description?.members.length ??
          media.facts?.artwork.members.length ??
          1;
      final name = media.artworkName ?? 'Artwork';
      final zoomText = scale < 1
          ? '${(scale * 100).round()}%'
          : '${scale.round()}×';

      final zoomIn = pixels == null
          ? null
          : nextMediaScale(scale, fit, increase: true);
      final zoomOut = pixels == null
          ? null
          : nextMediaScale(scale, fit, increase: false);
      void zoom(bool more) {
        final next = more ? zoomIn : zoomOut;
        if (next != null) media.setZoom(next == fit ? null : next.toInt());
      }

      void move(Offset delta) {
        if (pixels != null) {
          media.pan(clampMediaPan(pan + delta, scaled, stage));
        }
      }

      final game = media.gameSize;
      void chooseScale(int? zoom) {
        game.leave();
        media.setZoom(zoom);
        stageFocus.requestFocus();
      }

      return CallbackShortcuts(
        bindings: {
          if (model == null) ...{
            const SingleActivator(LogicalKeyboardKey.keyF): () =>
                chooseScale(null),
            const SingleActivator(LogicalKeyboardKey.digit1): () =>
                chooseScale(1),
            if (!game.active) ...{
              const SingleActivator(LogicalKeyboardKey.equal): () => zoom(true),
              const SingleActivator(
                LogicalKeyboardKey.equal,
                shift: true,
              ): () =>
                  zoom(true),
              const SingleActivator(LogicalKeyboardKey.numpadAdd): () =>
                  zoom(true),
              const SingleActivator(LogicalKeyboardKey.minus): () =>
                  zoom(false),
              const SingleActivator(LogicalKeyboardKey.numpadSubtract): () =>
                  zoom(false),
            },
            if (game.canEnter)
              const SingleActivator(LogicalKeyboardKey.keyG): () =>
                  unawaited(game.enter()),
          },
          if (view.candidateId != null) ...{
            const SingleActivator(LogicalKeyboardKey.keyC): () =>
                unawaited(media.compare.open(fromReview: true)),
            const SingleActivator(LogicalKeyboardKey.pageUp): () =>
                unawaited(media.stepCandidate(-1)),
            const SingleActivator(LogicalKeyboardKey.pageDown): () =>
                unawaited(media.stepCandidate(1)),
            const SingleActivator(LogicalKeyboardKey.keyH): () =>
                unawaited(media.toggleHidden()),
          },
          if (candidate && media.review.canDecide) ...{
            for (final (_, key, state) in reviewActions)
              SingleActivator(switch (key) {
                'A' => LogicalKeyboardKey.keyA,
                'U' => LogicalKeyboardKey.keyU,
                _ => LogicalKeyboardKey.keyR,
              }): () =>
                  unawaited(requestReview(context, media, state)),
            const SingleActivator(LogicalKeyboardKey.keyS): () =>
                unawaited(media.review.selectCurrent()),
          },
          if (files > 1) ...{
            const SingleActivator(LogicalKeyboardKey.comma): () =>
                unawaited(media.stepFile(-1)),
            const SingleActivator(LogicalKeyboardKey.period): () =>
                unawaited(media.stepFile(1)),
          },
        },
        child: Column(
          children: [
            Container(
              height: 56,
              color: palette[AwColor.chrome],
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  AwButton(
                    quiet: true,
                    onPressed: onBack,
                    tooltip: 'Back (Esc)',
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.arrow_back, size: 15),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 140),
                          child: Text(
                            view.candidateId == null
                                ? 'Back'
                                : media.slot?.name ?? 'Back',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: awCaption,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  MediaBadges(
                    media.current,
                    unreviewed: candidate,
                    hidden:
                        media.current?.candidate.hidden == true ||
                        (view.candidateId == null &&
                            media.facts?.artwork.hidden == true),
                  ),
                  const SizedBox(width: 8),
                  if (media.current case final row?) ...[
                    AwButton(
                      onPressed: () => unawaited(media.toggleHidden()),
                      tooltip:
                          '${row.candidate.hidden ? 'Unhide' : 'Hide'} (H)',
                      child: Text(
                        row.candidate.hidden ? 'Unhide' : 'Hide',
                        style: awCaption,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  AwButton(
                    onPressed: media.canSave
                        ? () => onSave(view.artworkId)
                        : null,
                    tooltip: media.damaged
                        ? "The stored copy is damaged, so it can't be saved."
                        : null,
                    child: const Text('Save original as…', style: awCaption),
                  ),
                  if (view.candidateId != null) ...[
                    const SizedBox(width: 8),
                    _arrow(
                      Icons.chevron_left,
                      'Previous candidate (Page Up)',
                      media.canStepCandidate(-1),
                      () => unawaited(media.stepCandidate(-1)),
                    ),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        index < 0
                            ? 'Hidden'
                            : '${index + 1} of ${media.counts.shown + (media.includeHidden ? media.counts.hidden : 0)}',
                        style: awCaption,
                      ),
                    ),
                    _arrow(
                      Icons.chevron_right,
                      'Next candidate (Page Down)',
                      media.canStepCandidate(1),
                      () => unawaited(media.stepCandidate(1)),
                    ),
                  ],
                ],
              ),
            ),
            if (candidate)
              ReviewCells(
                media: media,
                ids: _ids,
                toggleIds: () => setState(() => _ids = !_ids),
              ),
            if (mismatch) ReviewMismatch(media: media, back: onBack),
            if (model != null)
              Container(
                height: 44,
                color: palette[AwColor.chrome],
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        model.facts == null
                            ? "AssetWeave doesn't draw 3D models."
                            : "AssetWeave doesn't draw 3D models. These facts are read from the file.",
                        style: awCaption.copyWith(
                          color: palette[AwColor.muted],
                        ),
                      ),
                    ),
                    if (candidate)
                      AwButton(
                        key: const ValueKey('compare-open-review'),
                        quiet: true,
                        tooltip: 'Compare (C)',
                        onPressed: () =>
                            unawaited(media.compare.open(fromReview: true)),
                        child: const Text('Compare…', style: awCaption),
                      ),
                    const SizedBox(width: 12),
                    Text(
                      [
                        model.label,
                        if (member != null)
                          '${(member.member.byteCount / 1048576).toStringAsFixed(1)} MiB',
                      ].join(' · '),
                      style: awCaption,
                    ),
                  ],
                ),
              )
            else
              Container(
                height: 44,
                color: palette[AwColor.chrome],
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.centerLeft,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      AwButton(
                        toggled: !game.active && view.zoom == null,
                        onPressed: pixels == null && !game.active
                            ? null
                            : () => chooseScale(null),
                        child: const Text('Fit'),
                      ),
                      AwButton(
                        toggled: !game.active && view.zoom == 1,
                        onPressed: pixels == null && !game.active
                            ? null
                            : () => chooseScale(1),
                        child: const Text('1:1'),
                      ),
                      if (candidate) GameSizeModeButton(media, stageFocus),
                      if (!game.active) ...[
                        _arrow(
                          Icons.remove,
                          'Zoom out (−)',
                          zoomOut != null,
                          () => zoom(false),
                        ),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            pixels == null
                                ? 'Fit'
                                : '${view.zoom == null ? 'Fit · ' : ''}$zoomText',
                            style: awCaption,
                          ),
                        ),
                        _arrow(
                          Icons.add,
                          'Zoom in (+)',
                          zoomIn != null,
                          () => zoom(true),
                        ),
                      ],
                      if (candidate) ...[
                        const SizedBox(width: 6),
                        AwButton(
                          key: const ValueKey('compare-open-review'),
                          quiet: true,
                          tooltip: 'Compare (C)',
                          onPressed: () =>
                              unawaited(media.compare.open(fromReview: true)),
                          child: const Text('Compare…', style: awCaption),
                        ),
                      ],
                      if (files > 1) ...[
                        const SizedBox(width: 8),
                        _arrow(
                          Icons.chevron_left,
                          'Previous file (,)',
                          view.file > 0,
                          () => unawaited(media.stepFile(-1)),
                        ),
                        Text(
                          'File ${view.file + 1} of $files',
                          style: awCaption,
                        ),
                        _arrow(
                          Icons.chevron_right,
                          'Next file (.)',
                          view.file + 1 < files,
                          () => unawaited(media.stepFile(1)),
                        ),
                      ],
                      if (!game.active) ...[
                        const SizedBox(width: 8),
                        MediaBackdropButtons(
                          backdrop,
                          (value) =>
                              unawaited(media.catalog.chooseBackdrop(value)),
                        ),
                      ],
                      if (member?.width case final width?) ...[
                        const SizedBox(width: 10),
                        Text(
                          '$width × ${member!.height} px · ${member.format?.name.toUpperCase() ?? ''}',
                          style: awCaption,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            if (media.compare.notice case final notice? when candidate)
              Semantics(
                liveRegion: true,
                child: Text(notice, style: awCaption),
              ),
            if (game.active) GameSizeTools(media),
            Expanded(
              child: model != null && media.frameError
                  ? Center(
                      child: _Failure(
                        member: member,
                        error: true,
                        retry: () => unawaited(media.tryAgain()),
                      ),
                    )
                  : model != null
                  ? ModelSheet(
                      model,
                      stageFocus,
                      media.tryAgain,
                      key: ValueKey(view.artworkId),
                    )
                  : game.active
                  ? GameSizeStage(media, stageFocus)
                  : CallbackShortcuts(
                      bindings: {
                        const SingleActivator(LogicalKeyboardKey.home): () =>
                            media.pan(Offset.zero),
                        for (final (key, direction) in [
                          (LogicalKeyboardKey.arrowLeft, const Offset(1, 0)),
                          (LogicalKeyboardKey.arrowRight, const Offset(-1, 0)),
                          (LogicalKeyboardKey.arrowUp, const Offset(0, 1)),
                          (LogicalKeyboardKey.arrowDown, const Offset(0, -1)),
                        ]) ...{
                          SingleActivator(key): () => move(direction * 32),
                          SingleActivator(key, shift: true): () =>
                              move(direction * 160),
                        },
                      },
                      child: Focus(
                        focusNode: stageFocus,
                        child: ListenableBuilder(
                          listenable: stageFocus,
                          builder: (context, _) => DecoratedBox(
                            position: DecorationPosition.foreground,
                            decoration: BoxDecoration(
                              border: stageFocus.hasFocus
                                  ? Border.all(
                                      color: palette[AwColor.focus],
                                      width: 2,
                                    )
                                  : null,
                            ),
                            child: Listener(
                              onPointerSignal: (event) {
                                if (event is! PointerScrollEvent ||
                                    pixels == null) {
                                  return;
                                }
                                GestureBinding.instance.pointerSignalResolver
                                    .register(event, (_) {
                                      if (HardwareKeyboard
                                          .instance
                                          .isControlPressed) {
                                        zoom(event.scrollDelta.dy < 0);
                                      } else if (HardwareKeyboard
                                          .instance
                                          .isShiftPressed) {
                                        move(Offset(-event.scrollDelta.dy, 0));
                                      } else {
                                        move(-event.scrollDelta);
                                      }
                                    });
                              },
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: stageFocus.requestFocus,
                                onPanUpdate: pixels == null
                                    ? null
                                    : (event) => move(event.delta),
                                child: Semantics(
                                  key: const ValueKey('media-stage'),
                                  container: true,
                                  label: pixels == null
                                      ? '$name, no preview'
                                      : '$name, ${pixels.width} by ${pixels.height} pixels, ${view.zoom == null ? 'fitted' : 'at ${view.zoom} times'}',
                                  child: StageSurface(
                                    backdrop: backdrop,
                                    child: ClipRect(
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if (pixels != null && scale > 0)
                                            Positioned(
                                              left:
                                                  (stage.width - scaled.width) /
                                                      2 +
                                                  pan.dx,
                                              top:
                                                  (stage.height -
                                                          scaled.height) /
                                                      2 +
                                                  pan.dy,
                                              child: MediaImage(
                                                pixels,
                                                size: scaled,
                                                filter: mediaFilter(scale),
                                              ),
                                            )
                                          else if (media.frameError ||
                                              member?.reason != null)
                                            Center(
                                              child: _Failure(
                                                member: member,
                                                error: media.frameError,
                                                retry: () =>
                                                    unawaited(media.tryAgain()),
                                              ),
                                            ),
                                          if (media.showLoadingFrame)
                                            const Positioned(
                                              bottom: 12,
                                              left: 12,
                                              child: MediaOverlayTag(
                                                'Loading preview…',
                                              ),
                                            ),
                                          if (pixels != null &&
                                              scaled.width > stage.width)
                                            Positioned(
                                              left: 0,
                                              right: 3,
                                              bottom: 0,
                                              child: _PanTrack(
                                                vertical: false,
                                                extent: stage.width,
                                                image: scaled.width,
                                                pan: pan.dx,
                                              ),
                                            ),
                                          if (pixels != null &&
                                              scaled.height > stage.height)
                                            Positioned(
                                              top: 0,
                                              bottom: 3,
                                              right: 0,
                                              child: _PanTrack(
                                                vertical: true,
                                                extent: stage.height,
                                                image: scaled.height,
                                                pan: pan.dy,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
            if (!game.active)
              Container(
                height: 36,
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                color: palette[AwColor.chrome],
                alignment: Alignment.centerRight,
                child: Text(
                  switch ((member?.format, member?.frameCount)) {
                    (MediaFormat.gif, final int frames) when frames > 1 =>
                      'Animated GIF, $frames frames. AssetWeave shows the first frame; it doesn’t play GIFs yet.',
                    _ when model != null && candidate =>
                      'PgUp PgDn Previous, next   Esc Back',
                    _ when pixels == null => 'Esc Back',
                    _ when view.zoom == null && scale < 1 =>
                      'Fit shrinks this image to $zoomText, so it’s smoothed. 1:1 and above show every pixel.',
                    _ =>
                      'F Fit   1 1:1   + − Zoom   Arrows Pan   ${view.candidateId == null ? '' : 'PgUp PgDn Previous, next   '}Esc Back',
                  },
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: awCaption.copyWith(color: palette[AwColor.muted]),
                ),
              ),
            if (candidate) ReviewBar(media: media, compact: wrapBar),
            if (candidate)
              ReviewFilmstrip(
                media: media,
                backdrop: backdrop,
                compact: compact,
              ),
          ],
        ),
      );
    },
  );
}

Widget _arrow(IconData icon, String label, bool enabled, VoidCallback action) =>
    AwButton(
      icon: true,
      size: 30,
      label: label,
      tooltip: label,
      onPressed: enabled ? action : null,
      child: Icon(icon, size: 16),
    );

final class _PanTrack extends StatelessWidget {
  const _PanTrack({
    required this.vertical,
    required this.extent,
    required this.image,
    required this.pan,
  });
  final bool vertical;
  final double extent;
  final double image;
  final double pan;

  @override
  Widget build(BuildContext context) {
    final ratio = extent / (image + 2 * mediaMargin);
    final position = ((1 - ratio) / 2 - pan / (image + 2 * mediaMargin)).clamp(
      0.0,
      1 - ratio,
    );
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: vertical ? 3 : extent,
      height: vertical ? extent : 3,
      child: ColoredBox(
        color: dark ? const Color(0x66000000) : const Color(0x80ffffff),
        child: Stack(
          children: [
            Positioned(
              left: vertical ? 0 : extent * position,
              top: vertical ? extent * position : 0,
              width: vertical ? 3 : extent * ratio,
              height: vertical ? extent * ratio : 3,
              child: ColoredBox(
                color: dark ? const Color(0x99e7e8eb) : const Color(0x991a1b1f),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class _Failure extends StatelessWidget {
  const _Failure({
    required this.member,
    required this.error,
    required this.retry,
  });
  final MemberMedia? member;
  final bool error;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final damaged = member?.reason == MediaReason.missingOrCorrupt;
    final busy = member?.detail == MediaLimit.busy || error;
    final (title, body) = switch (member?.reason) {
      MediaReason.unsupported => (
        "AssetWeave can't show this file",
        "It isn't a PNG or GIF. The original is kept byte for byte. Save it to open it in another program.",
      ),
      MediaReason.invalidImage => (
        "This image can't be shown",
        "Part of its data is damaged or doesn't follow the ${member?.format?.name.toUpperCase() ?? 'image'} format. The original is kept exactly as captured.",
      ),
      MediaReason.missingOrCorrupt => (
        'The stored copy of this artwork is damaged',
        'Its files in the library no longer match what was captured. AssetWeave won’t show or save them. The record and its facts are kept.',
      ),
      _ when busy => (
        'The preview took too long',
        'Too many previews were waiting, or decoding stopped after eight seconds. Try again.',
      ),
      _ when member?.detail == MediaLimit.aggregate => (
        'File ${(member?.member.ordinal ?? 0) + 1} is over the pixel budget for this artwork',
        'AssetWeave decodes up to 16,777,216 pixels for one artwork. Its original is kept.',
      ),
      _ => (
        'This image is too large to preview',
        '${member?.width == null ? '' : 'It’s ${member!.width} × ${member!.height} pixels. '}AssetWeave previews images up to 8,192 pixels a side and 4,194,304 pixels a frame, and GIFs up to 64 frames. The original is kept.',
      ),
    };
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 430),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: damaged ? mediaWarningFill(context) : palette[AwColor.raised],
          borderRadius: BorderRadius.circular(7),
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(
            color: damaged ? mediaWarningInk(context) : palette[AwColor.text],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(body),
              if (busy)
                AwButton(onPressed: retry, child: const Text('Try again')),
            ],
          ),
        ),
      ),
    );
  }
}
