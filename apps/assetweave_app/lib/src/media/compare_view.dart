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
import 'review_widgets.dart';

final class CompareMark extends StatelessWidget {
  const CompareMark(this.media, this.row, {super.key});
  final MediaSession media;
  final CandidateArtwork row;

  @override
  Widget build(BuildContext context) {
    final id = row.candidate.id;
    final checked = media.compare.contains(id);
    final action = '${checked ? 'Unmark' : 'Mark'} ${row.name} for comparison';
    final palette = AwPalette.of(context);
    return ColoredBox(
      color: palette[AwColor.raised],
      child: AwButton(
        key: ValueKey('compare-mark-$id'),
        label: action,
        tooltip: '$action (X)',
        onPressed: () => unawaited(media.compare.toggle(id)),
        quiet: true,
        icon: true,
        toggled: checked,
        size: 24,
        child: Icon(
          checked ? Icons.check_box : Icons.check_box_outline_blank,
          size: 15,
        ),
      ),
    );
  }
}

final class CompareView extends StatelessWidget {
  const CompareView({
    super.key,
    required this.media,
    required this.backdrop,
    required this.stageFocus,
    required this.feedback,
  });

  final MediaSession media;
  final StageBackdrop backdrop;
  final FocusNode stageFocus;
  final List<Widget> feedback;

  @override
  Widget build(BuildContext context) {
    final compare = media.compare;
    final columns = compare.columns.toList(growable: false);
    final palette = AwPalette.of(context);
    final compact = MediaQuery.sizeOf(context).width < 1280;
    final slot = media.slot?.name ?? 'this slot';
    final activeId = media.viewer!.candidateId;
    final across = compact && columns.length == 4 ? 2 : columns.length;
    final down = columns.length ~/ across;
    const headingHeight = 62.0;
    const actionsHeight = 69.0;
    const transformsHeight = 42.0;
    const footerHeight = 24.0;
    final game = media.gameSize;
    void chooseScale(int? zoom) {
      game.leave();
      compare.setZoom(zoom);
      stageFocus.requestFocus();
    }

    Iterable<Widget> modes() => [
      AwButton(
        onPressed: () => chooseScale(null),
        toggled: !game.active && compare.zoom == null,
        child: const Text('Fit'),
      ),
      AwButton(
        onPressed: () => chooseScale(1),
        toggled: !game.active && compare.zoom == 1,
        child: const Text('1:1'),
      ),
      GameSizeModeButton(media, stageFocus),
    ];
    void activateNext(int delta) {
      stageFocus.requestFocus();
      unawaited(compare.step(delta));
    }

    return PrimaryScrollController.none(
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              activateNext(-1),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              activateNext(1),
          if (game.canEnter)
            const SingleActivator(LogicalKeyboardKey.keyG): () =>
                unawaited(game.enter()),
          const SingleActivator(LogicalKeyboardKey.keyF): () =>
              chooseScale(null),
          const SingleActivator(LogicalKeyboardKey.digit1): () =>
              chooseScale(1),
          const SingleActivator(LogicalKeyboardKey.keyX): () {
            if (media.viewer?.candidateId case final id?) {
              unawaited(compare.remove(id));
            }
          },
          ...decisionBindings(context),
        },
        child: Column(
          children: [
            Container(
              color: palette[AwColor.chrome],
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  AwButton(
                    quiet: true,
                    tooltip: 'Back (Esc)',
                    onPressed: media.back,
                    child: Text('← $slot', style: awCaption),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Compare ${columns.length}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const Text(
                    '← → Active   Shift + arrows Pan',
                    style: awCaption,
                  ),
                ],
              ),
            ),
            if (game.active) ...[
              Container(
                height: transformsHeight,
                color: palette[AwColor.chrome],
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: modes().toList(growable: false)),
              ),
              GameSizeTools(media),
              Expanded(child: GameSizeStage(media, stageFocus)),
              GameCompareLegend(media),
            ] else
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final cell = Size(
                      constraints.maxWidth / across,
                      math.max(
                        0,
                        (constraints.maxHeight -
                                    transformsHeight -
                                    footerHeight) /
                                down -
                            headingHeight -
                            actionsHeight,
                      ),
                    );
                    final margin = Size(
                      math.max(0, cell.width - 2 * mediaMargin),
                      math.max(0, cell.height - 2 * mediaMargin),
                    );
                    double fit = double.infinity;
                    var largest = Size.zero;
                    for (final column in columns) {
                      final size = _size(column.member);
                      if (size.isEmpty) continue;
                      fit = math.min(fit, fitMedia(size, margin));
                      largest = Size(
                        math.max(largest.width, size.width),
                        math.max(largest.height, size.height),
                      );
                    }
                    if (!fit.isFinite) fit = 0;
                    final scale = compare.zoom?.toDouble() ?? fit;
                    final pan = clampMediaPan(
                      compare.pan,
                      largest * scale,
                      cell,
                    );
                    void move(Offset delta) => compare.setPan(
                      clampMediaPan(compare.pan + delta, largest * scale, cell),
                    );
                    final bigger = largest.isEmpty
                        ? null
                        : nextMediaScale(scale, fit, increase: true);
                    final smaller = largest.isEmpty
                        ? null
                        : nextMediaScale(scale, fit, increase: false);
                    void zoom(double? next) {
                      if (next != null) {
                        compare.setZoom(
                          next == fit && next != 1 ? null : next.toInt(),
                        );
                      }
                    }

                    final scaleLabel = scale < 1
                        ? '${(scale * 100).round()}%'
                        : '${scale.round()}×';
                    final maxDimension = largest.longestSide.round();
                    final bindings = <ShortcutActivator, VoidCallback>{
                      const SingleActivator(LogicalKeyboardKey.equal): () =>
                          zoom(bigger),
                      const SingleActivator(
                        LogicalKeyboardKey.equal,
                        shift: true,
                      ): () =>
                          zoom(bigger),
                      const SingleActivator(LogicalKeyboardKey.numpadAdd): () =>
                          zoom(bigger),
                      const SingleActivator(LogicalKeyboardKey.minus): () =>
                          zoom(smaller),
                      const SingleActivator(
                        LogicalKeyboardKey.numpadSubtract,
                      ): () =>
                          zoom(smaller),
                      const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                          move(const Offset(0, 32)),
                      const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                          move(const Offset(0, -32)),
                      const SingleActivator(LogicalKeyboardKey.home): () =>
                          compare.setPan(Offset.zero),
                      for (final (key, direction) in const [
                        (LogicalKeyboardKey.arrowLeft, Offset(160, 0)),
                        (LogicalKeyboardKey.arrowRight, Offset(-160, 0)),
                        (LogicalKeyboardKey.arrowUp, Offset(0, 160)),
                        (LogicalKeyboardKey.arrowDown, Offset(0, -160)),
                      ])
                        SingleActivator(key, shift: true): () =>
                            move(direction),
                    };
                    return CallbackShortcuts(
                      bindings: bindings,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            height: transformsHeight,
                            color: palette[AwColor.chrome],
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  ...modes(),
                                  const SizedBox(width: 8),
                                  AwButton(
                                    label: 'Zoom out',
                                    tooltip: 'Zoom out (−)',
                                    quiet: true,
                                    icon: true,
                                    onPressed: smaller == null
                                        ? null
                                        : () => zoom(smaller),
                                    child: const Icon(Icons.remove, size: 16),
                                  ),
                                  Text(scaleLabel, style: awCaption),
                                  AwButton(
                                    label: 'Zoom in',
                                    tooltip: 'Zoom in (+)',
                                    quiet: true,
                                    icon: true,
                                    onPressed: bigger == null
                                        ? null
                                        : () => zoom(bigger),
                                    child: const Icon(Icons.add, size: 16),
                                  ),
                                  const SizedBox(width: 8),
                                  MediaBackdropButtons(
                                    backdrop,
                                    (value) => unawaited(
                                      media.catalog.chooseBackdrop(value),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Expanded(
                            child: Focus(
                              focusNode: stageFocus,
                              child: Listener(
                                behavior: HitTestBehavior.translucent,
                                onPointerDown: (_) => stageFocus.requestFocus(),
                                onPointerSignal: (event) {
                                  if (event is! PointerScrollEvent) return;
                                  GestureBinding.instance.pointerSignalResolver
                                      .register(event, (_) {
                                        final keyboard =
                                            HardwareKeyboard.instance;
                                        if (keyboard.isControlPressed) {
                                          zoom(
                                            event.scrollDelta.dy < 0
                                                ? bigger
                                                : smaller,
                                          );
                                        } else {
                                          move(
                                            keyboard.isShiftPressed
                                                ? Offset(
                                                    -event.scrollDelta.dy,
                                                    0,
                                                  )
                                                : -event.scrollDelta,
                                          );
                                        }
                                      });
                                },
                                child: ClipRect(
                                  child: LayoutBuilder(
                                    builder: (context, viewport) => SingleChildScrollView(
                                      physics:
                                          viewport.maxHeight >=
                                              down *
                                                  (headingHeight +
                                                      actionsHeight)
                                          ? const NeverScrollableScrollPhysics()
                                          : null,
                                      child: Column(
                                        children: [
                                          for (var y = 0; y < down; y++)
                                            Row(
                                              children: [
                                                for (var x = 0; x < across; x++)
                                                  Expanded(
                                                    child: _Column(
                                                      key: ValueKey(
                                                        'compare-column-${columns[y * across + x].id}',
                                                      ),
                                                      media: media,
                                                      column:
                                                          columns[y * across +
                                                              x],
                                                      order: y * across + x + 1,
                                                      active:
                                                          activeId ==
                                                          columns[y * across +
                                                                  x]
                                                              .id,
                                                      backdrop: backdrop,
                                                      stageHeight: cell.height,
                                                      titleHeight:
                                                          headingHeight,
                                                      actionsHeight:
                                                          actionsHeight,
                                                      scale: scale,
                                                      pan: pan,
                                                      move: move,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            height: footerHeight,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: Text(
                                maxDimension == 0
                                    ? 'Every column uses the same scale.'
                                    : 'Every column uses the same scale ($scaleLabel), set by the largest candidate ($maxDimension px), so sizes compare truthfully.',
                                style: awCaption.copyWith(
                                  color: palette[AwColor.muted],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ...feedback,
            if (compare.notice case final notice?)
              Semantics(
                liveRegion: true,
                child: Text(notice, style: awCaption),
              ),
            ReviewFilmstrip(media: media, backdrop: backdrop, compact: compact),
          ],
        ),
      ),
    );
  }

  Map<ShortcutActivator, VoidCallback> decisionBindings(BuildContext context) =>
      {
        if (media.review.canDecide) ...{
          for (final (_, key, state) in reviewActions)
            SingleActivator(_decisionKey(key)): () =>
                unawaited(requestReview(context, media, state)),
          const SingleActivator(LogicalKeyboardKey.keyS): () =>
              unawaited(media.review.selectCurrent()),
        },
      };
}

LogicalKeyboardKey _decisionKey(String key) => switch (key) {
  'A' => LogicalKeyboardKey.keyA,
  'U' => LogicalKeyboardKey.keyU,
  _ => LogicalKeyboardKey.keyR,
};

Size _size(MemberMedia? member) =>
    member == null || member.reason != null || member.width == null
    ? Size.zero
    : Size(member.width!.toDouble(), member.height!.toDouble());

final class _Column extends StatelessWidget {
  const _Column({
    super.key,
    required this.media,
    required this.column,
    required this.order,
    required this.active,
    required this.backdrop,
    required this.stageHeight,
    required this.titleHeight,
    required this.actionsHeight,
    required this.scale,
    required this.pan,
    required this.move,
  });

  final MediaSession media;
  final CompareColumn column;
  final int order;
  final bool active;
  final StageBackdrop backdrop;
  final double stageHeight;
  final double titleHeight;
  final double actionsHeight;
  final double scale;
  final Offset pan;
  final ValueChanged<Offset> move;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final row = column.row;
    final member = column.member;
    final pixels = column.frame?.pixels;
    final size = _size(member);
    final id = column.id;
    final slot = media.slot?.name ?? 'this slot';
    final canDecide =
        column.eligible &&
        !media.compare.locked &&
        media.review.selection != null &&
        (!active || media.review.failure?.current == null);
    bool activate() {
      unawaited(media.compare.activate(id));
      return media.viewer?.candidateId == id;
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: activate,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border.all(
            color: palette[active ? AwColor.selectionEdge : AwColor.line],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: titleHeight,
              color: palette[active ? AwColor.accentFill : AwColor.chrome],
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      MediaOverlayTag('$order'),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          row.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      AwButton(
                        key: ValueKey('compare-remove-$id'),
                        label: 'Remove ${row.name} from Compare',
                        tooltip: 'Remove from Compare',
                        size: 25,
                        quiet: true,
                        icon: true,
                        onPressed: () => unawaited(media.compare.remove(id)),
                        child: const Icon(Icons.close, size: 14),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          MediaBadges(
                            row,
                            unreviewed: true,
                            hidden: row.candidate.hidden,
                          ),
                          const SizedBox(width: 6),
                          if (member?.width case final width?)
                            Text(
                              '$width × ${member!.height} · ',
                              style: awCaption,
                            ),
                          Text(
                            row.capturedAt.substring(11, 16),
                            style: awCaption,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: stageHeight,
              child: Semantics(
                key: ValueKey('compare-stage-$id'),
                container: true,
                button: true,
                selected: active,
                label:
                    '$order, ${row.name}${size.isEmpty ? '' : ', ${size.width.round()} by ${size.height.round()} pixels'}',
                onTap: activate,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) => activate(),
                  onPanUpdate: (event) => move(event.delta),
                  child: StageSurface(
                    backdrop: backdrop,
                    child: ClipRect(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (pixels != null && scale > 0)
                            Center(
                              child: OverflowBox(
                                maxWidth: double.infinity,
                                maxHeight: double.infinity,
                                child: Transform.translate(
                                  offset: pan,
                                  child: MediaImage(
                                    pixels,
                                    size: size * scale,
                                    filter: mediaFilter(scale),
                                  ),
                                ),
                              ),
                            )
                          else if (member?.reason != null)
                            Center(
                              child: MediaOverlayTag(previewLabel(member!)),
                            )
                          else if (column.failed)
                            Center(
                              child: AwButton(
                                onPressed: () =>
                                    unawaited(media.compare.retry(column)),
                                child: const Text('Try preview again'),
                              ),
                            ),
                          if (!column.eligible)
                            Align(
                              alignment: Alignment.bottomCenter,
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: Text(
                                  "${row.name} isn't a candidate in $slot any more. Review and Select are off here.",
                                  style: awCaption,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: actionsHeight,
              child: ColoredBox(
                color: palette[AwColor.chrome],
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = constraints.maxWidth < 245;
                    return Column(
                      children: [
                        Row(
                          children: [
                            for (final (label, key, state) in reviewActions)
                              Expanded(
                                child: AwButton(
                                  key: ValueKey(switch (key) {
                                    'A' => 'compare-approve-$id',
                                    'U' => 'compare-undecided-$id',
                                    _ => 'compare-reject-$id',
                                  }),
                                  label: '$label ${row.name}',
                                  tooltip: '$label ($key)',
                                  size: 30,
                                  toggled: row.candidate.reviewState == state,
                                  onPressed: canDecide
                                      ? () {
                                          if (activate()) {
                                            unawaited(
                                              requestReview(
                                                context,
                                                media,
                                                state,
                                              ),
                                            );
                                          }
                                        }
                                      : null,
                                  child: Text(
                                    compact ? key : label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: awCaption,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (row.selected)
                          MediaBadges(row)
                        else
                          AwButton(
                            key: ValueKey('compare-select-$id'),
                            label: 'Select ${row.name} for $slot',
                            tooltip: 'Select for $slot (S)',
                            primary: true,
                            size: 30,
                            onPressed: canDecide
                                ? () {
                                    if (activate()) {
                                      unawaited(media.review.selectCurrent());
                                    }
                                  }
                                : null,
                            child: Text(
                              'Select for $slot',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: awCaption,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
