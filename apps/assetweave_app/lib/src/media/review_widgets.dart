import 'dart:async';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../capture_draft.dart';
import '../capture_panels.dart';
import '../controls.dart';
import '../preferences.dart';
import '../stage.dart';
import '../theme.dart';
import 'compare_view.dart' show CompareMark;
import 'decision_history_widgets.dart';
import 'export_widgets.dart';
import 'media_commands.dart';
import 'media_session.dart';
import 'media_stage.dart';
import 'media_thumbnails.dart';

Future<void> requestReview(
  BuildContext context,
  MediaSession media,
  CandidateReviewState state, {
  ReviewDraft? form,
  String? initialReason,
}) async {
  final review = media.review;
  final row = review.placed;
  final slot = review.selection?.slot;
  if (!review.canDecide || row == null || slot == null) return;
  RejectionChoice? rejection;
  if (state == CandidateReviewState.rejected &&
      review.isSelected &&
      (form == null ||
          (form.candidateRevision == row.candidate.revision &&
              form.slotRevision == slot.revision))) {
    final focus = FocusManager.instance.primaryFocus;
    rejection = await showDialog<RejectionChoice>(
      context: context,
      builder: (context) => _RejectionDialog(
        media: media,
        slot: slot,
        row: row,
        reason: form?.reason ?? initialReason ?? '',
      ),
    );
    if (!context.mounted) return;
    if (focus?.context != null) focus?.requestFocus();
    if (rejection == null) return;
  }
  await review.saveReview(
    row,
    slot,
    state,
    form: form,
    rejection: rejection,
    initialReason: initialReason,
  );
}

final class ReviewCells extends StatelessWidget {
  const ReviewCells({
    super.key,
    required this.media,
    required this.ids,
    required this.toggleIds,
  });
  final MediaSession media;
  final bool ids;
  final VoidCallback toggleIds;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final row = media.current;
    final slot = media.slot;
    final review = media.review;
    final reviewEntry = review.candidateHistory?.latest;
    final selectionEntry = review.selectionHistory?.latest;
    final member = media.displayMember;
    final export = slot == null ? null : exportLabel(media.exports, slot.id);
    final dims = member?.width == null
        ? null
        : '${member!.width} × ${member.height}';
    final file = [
      member?.format?.name.toUpperCase(),
      dims,
      if (row != null) 'revision ${row.candidate.revision}',
    ].nonNulls.join(' · ');
    Widget cell(
      String label,
      Widget value, {
      String? detail,
      DecisionRecord? entry,
    }) => Expanded(
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        height: export == null ? 66 : 82,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: review.decisionTints.contains(entry?.auditEventId)
              ? palette[AwColor.accentFill]
              : null,
          border: Border(right: BorderSide(color: palette[AwColor.line])),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: awCaption.copyWith(color: palette[AwColor.muted]),
              overflow: TextOverflow.ellipsis,
            ),
            value,
            if (detail != null)
              Text(detail, style: awCaption, overflow: TextOverflow.ellipsis),
            if (entry != null) DecisionByline(entry, compact: true),
          ],
        ),
      ),
    );
    return ColoredBox(
      color: palette[AwColor.chrome],
      child: Column(
        children: [
          Row(
            children: [
              cell(
                'Viewing',
                Text(
                  media.artworkName ?? 'Artwork',
                  overflow: TextOverflow.ellipsis,
                ),
                detail: file,
              ),
              cell(
                'Review in ${slot?.name ?? 'slot'}',
                MediaBadges(
                  media.review.placed,
                  unreviewed: true,
                  showSelected: false,
                ),
                entry: reviewEntry,
              ),
              cell(
                '${slot?.name ?? 'Slot'} selection',
                Text(
                  media.review.selectionLabel,
                  overflow: TextOverflow.ellipsis,
                ),
                detail: export,
                entry: selectionEntry,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: AwButton(
                  quiet: true,
                  expanded: ids,
                  onPressed: toggleIds,
                  child: const Text('IDs'),
                ),
              ),
            ],
          ),
          if (ids)
            SizedBox(
              height: 32,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SelectableText(
                    'Candidate ${media.viewer!.candidateId}   Artwork ${media.viewer!.artworkId}   Slot ${slot?.id ?? '—'}',
                    style: awCaption.copyWith(fontFamily: 'monospace'),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

final class ReviewBar extends StatelessWidget {
  const ReviewBar({super.key, required this.media, required this.compact});
  final MediaSession media;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final review = media.review;
    final current = review.placed?.candidate.reviewState;
    final slot = media.slot?.name ?? 'slot';
    final palette = AwPalette.of(context);
    return Container(
      height: compact ? 90 : 56,
      alignment: compact ? Alignment.centerLeft : Alignment.center,
      color: palette[AwColor.chrome],
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              const Text('Review', style: awCaption),
              const SizedBox(width: 8),
              for (final (label, key, state) in reviewActions) ...[
                AwButton(
                  key: ValueKey('decision-${label.toLowerCase()}'),
                  toggled: current == state,
                  pressedColors: reviewColors(state),
                  onPressed: review.canDecide
                      ? () => unawaited(requestReview(context, media, state))
                      : null,
                  tooltip: '$label ($key)',
                  child: Text('$label  $key', style: awCaption),
                ),
              ],
            ],
          ),
          if (review.isSelected)
            DecoratedBox(
              decoration: BoxDecoration(
                color: palette[AwColor.accent],
                borderRadius: BorderRadius.circular(5),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Text(
                  '✓ Selected for $slot',
                  style: awCaption.copyWith(color: palette[AwColor.onAccent]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
          else
            AwButton(
              key: const ValueKey('decision-select'),
              primary: true,
              size: 40,
              onPressed: review.canDecide
                  ? () => unawaited(review.selectCurrent())
                  : null,
              tooltip: 'Select for $slot (S)',
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 200),
                child: Text(
                  'Select for $slot  S',
                  style: awCaption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

const reviewActions = [
  ('Approve', 'A', CandidateReviewState.approved),
  ('Undecided', 'U', CandidateReviewState.reviewedUndecided),
  ('Reject', 'R', CandidateReviewState.rejected),
];

final class ReviewMismatch extends StatelessWidget {
  const ReviewMismatch({super.key, required this.media, required this.back});
  final MediaSession media;
  final VoidCallback back;
  @override
  Widget build(BuildContext context) {
    final slot = media.slot?.name ?? 'this slot';
    final name = media.artworkName ?? 'This artwork';
    return CapturePanel(
      key: const ValueKey('decision-scope-mismatch'),
      title: "$name isn't a candidate in $slot any more.",
      message: 'Review and Select are off here. Pick another alternative, or go back to the grid.',
      actions: [AwButton(onPressed: back, child: Text('Back to $slot'))],
      kind: CaptureNoticeKind.warning,
    );
  }
}

final class ReviewFilmstrip extends StatefulWidget {
  const ReviewFilmstrip({
    super.key,
    required this.media,
    required this.backdrop,
    required this.compact,
  });
  final MediaSession media;
  final StageBackdrop backdrop;
  final bool compact;
  @override
  State<ReviewFilmstrip> createState() => _ReviewFilmstripState();
}

final class _ReviewFilmstripState extends State<ReviewFilmstrip> {
  final _focus = FocusNode(debugLabel: 'Alternatives');
  final _scroll = ScrollController();
  late final _queue = ThumbnailQueue(
    (id, width, height) =>
        widget.media.request(ReadThumbnail(id, width, height)),
  );
  int? _cursor;
  String? _viewed;
  double get _extent => widget.compact ? 96 : 136;

  @override
  void dispose() {
    _focus.dispose();
    _scroll.dispose();
    _queue.dispose();
    super.dispose();
  }

  void _reveal(int index) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final first = index * _extent;
    final last = (index + 1) * _extent - position.viewportDimension;
    final offset = position.pixels > first
        ? first
        : position.pixels < last
        ? last
        : position.pixels;
    final target = offset.clamp(0.0, position.maxScrollExtent);
    if (target != position.pixels) _scroll.jumpTo(target);
  }

  void _mark(int index) {
    final media = widget.media;
    final count = media.items.length + (media.hasMoreCandidates ? 1 : 0);
    if (count == 0) return;
    final current = index.clamp(0, count - 1);
    setState(() => _cursor = current);
    _reveal(current);
  }

  void _open(int index) {
    final media = widget.media;
    if (index >= 0 && index < media.items.length) {
      unawaited(media.viewAlternative(media.items[index]));
    } else if (index == media.items.length) {
      unawaited(media.loadMore());
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = widget.media;
    final palette = AwPalette.of(context);
    final index = media.viewerIndex;
    if (_viewed != media.viewer?.candidateId &&
        (!media.compare.active || _cursor == null)) {
      _viewed = media.viewer?.candidateId;
      _cursor = index < 0 ? 0 : index;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reveal(_cursor!);
      });
    }
    final count = media.items.length;
    final total =
        media.counts.shown + (media.includeHidden ? media.counts.hidden : 0);
    return Container(
      height: widget.compact ? 152 : 178,
      color: palette[AwColor.chrome],
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Alternatives in ${media.slot?.name ?? 'this slot'} · $count of $total loaded · newest first',
            style: awCaption,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 5),
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                    _mark((_cursor ?? 0) - 1),
                const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                    _mark((_cursor ?? 0) + 1),
                const SingleActivator(LogicalKeyboardKey.home): () => _mark(0),
                const SingleActivator(LogicalKeyboardKey.end): () =>
                    _mark(count - (media.hasMoreCandidates ? 0 : 1)),
                const SingleActivator(LogicalKeyboardKey.enter): () =>
                    _open(_cursor ?? 0),
                const SingleActivator(LogicalKeyboardKey.keyX): () {
                  final position = _cursor;
                  if (position != null && position < media.items.length) {
                    unawaited(
                      media.compare.toggle(media.items[position].candidate.id),
                    );
                  }
                },
              },
              child: Focus(
                focusNode: _focus,
                onFocusChange: (_) => setState(() {}),
                child: ExcludeFocusTraversal(
                  child: ListView.builder(
                    key: const ValueKey('decision-filmstrip'),
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    itemExtent: _extent,
                    itemCount: count + (media.hasMoreCandidates ? 1 : 0),
                    itemBuilder: (context, position) {
                      if (position == count) {
                        return Center(
                          child: AwButton(
                            key: const ValueKey('decision-more-alternatives'),
                            onPressed: media.canLoadMore
                                ? () => _open(position)
                                : null,
                            child: const Text('Load more'),
                          ),
                        );
                      }
                      final row = media.items[position];
                      final viewed = position == index;
                      final focused = _focus.hasFocus && _cursor == position;
                      final badges =
                          '${row.selected ? '● Selected · ' : ''}${reviewLabel(row.candidate.reviewState)}';
                      return Stack(
                        children: [
                          Positioned.fill(
                            child: Semantics(
                              selected: viewed,
                              button: true,
                              label:
                                  '${media.compare.contains(row.candidate.id) ? 'Marked for comparison, ' : ''}'
                                  '${row.name}, $badges, ${position + 1} of $total',
                              onTap: () => _open(position),
                              child: ExcludeSemantics(
                                child: GestureDetector(
                                  key: ValueKey(
                                    'alternative-${row.candidate.id}',
                                  ),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () {
                                    _mark(position);
                                    _focus.requestFocus();
                                    _open(position);
                                  },
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      border: Border(
                                        top: BorderSide(
                                          color: viewed
                                              ? palette[AwColor.accent]
                                              : Colors.transparent,
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                    child: AnimatedContainer(
                                      duration:
                                          MediaQuery.disableAnimationsOf(
                                            context,
                                          )
                                          ? Duration.zero
                                          : const Duration(milliseconds: 180),
                                      margin: const EdgeInsets.fromLTRB(
                                        4,
                                        5,
                                        4,
                                        2,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            media.review.candidateTints
                                                .contains(row.candidate.id)
                                            ? palette[AwColor.accentFill]
                                            : null,
                                        border: Border.all(
                                          color: focused
                                              ? palette[AwColor.focus]
                                              : viewed
                                              ? palette[AwColor.selectionEdge]
                                              : Colors.transparent,
                                        ),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Center(
                                            child: _ReviewThumbnail(
                                              queue: _queue,
                                              row: row,
                                              size: widget.compact ? 72 : 96,
                                              backdrop: widget.backdrop,
                                            ),
                                          ),
                                          Text(
                                            row.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          Text(
                                            badges,
                                            style: awCaption,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 4,
                            top: 6,
                            child: CompareMark(media, row),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

final class _ReviewThumbnail extends StatefulWidget {
  const _ReviewThumbnail({
    required this.queue,
    required this.row,
    required this.size,
    required this.backdrop,
  });
  final ThumbnailQueue queue;
  final CandidateArtwork row;
  final int size;
  final StageBackdrop backdrop;
  @override
  State<_ReviewThumbnail> createState() => _ReviewThumbnailState();
}

final class _ReviewThumbnailState extends State<_ReviewThumbnail> {
  ThumbnailTicket? _ticket;
  void _request() {
    _ticket?.cancel();
    _ticket = widget.queue.request(
      widget.row.candidate.artifactId,
      widget.size,
      widget.size,
    );
  }

  @override
  void initState() {
    super.initState();
    _request();
  }

  @override
  void didUpdateWidget(_ReviewThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.row.candidate.artifactId != widget.row.candidate.artifactId ||
        oldWidget.size != widget.size) {
      _request();
    }
  }

  @override
  void dispose() {
    _ticket?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.size.toDouble(),
    child: StageSurface(
      backdrop: widget.backdrop,
      child: FutureBuilder(
        future: _ticket!.result,
        builder: (context, snapshot) {
          final frame = snapshot.data;
          final pixels = frame?.pixels;
          if (pixels != null) {
            final size = Size(
              pixels.width.toDouble(),
              pixels.height.toDouble(),
            );
            final scale = fitMedia(size, Size.square(widget.size.toDouble()));
            return Center(
              child: MediaImage(
                pixels,
                size: size * scale,
                filter: mediaFilter(scale),
              ),
            );
          }
          if (snapshot.hasError || frame != null) {
            return Center(
              child: Text(
                frame?.member == null
                    ? 'Preview unavailable'
                    : previewLabel(frame!.member!),
                style: awCaption,
                textAlign: TextAlign.center,
                maxLines: 2,
              ),
            );
          }
          return const SizedBox.shrink();
        },
      ),
    ),
  );
}

final class _RejectionDialog extends StatefulWidget {
  const _RejectionDialog({
    required this.media,
    required this.slot,
    required this.row,
    required this.reason,
  });
  final MediaSession media;
  final SlotRecord slot;
  final CandidateArtwork row;
  final String reason;
  @override
  State<_RejectionDialog> createState() => _RejectionDialogState();
}

final class _RejectionDialogState extends State<_RejectionDialog> {
  final _keep = FocusNode(debugLabel: 'Keep it selected');
  late final _reason = TextEditingController(text: widget.reason);
  late final _queue = ThumbnailQueue(
    (id, width, height) =>
        widget.media.request(ReadThumbnail(id, width, height)),
  );
  final _alternatives = <CandidateArtwork>[];
  String? _cursor;
  SelectionDisposition _choice = SelectionDisposition.keep;
  CandidateRecord? _replacement;
  bool _expanded = false;
  bool _working = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _keep.requestFocus();
    });
    unawaited(_readAlternatives());
  }

  @override
  void dispose() {
    _keep.dispose();
    _reason.dispose();
    _queue.dispose();
    super.dispose();
  }

  void _choose(SelectionDisposition choice) {
    setState(() {
      _choice = choice;
      if (choice == SelectionDisposition.replace) {
        _replacement ??=
            _alternatives
                .take(4)
                .map((row) => row.candidate)
                .where(
                  (candidate) =>
                      candidate.reviewState == CandidateReviewState.approved,
                )
                .firstOrNull ??
            _alternatives.firstOrNull?.candidate;
      }
    });
  }

  Future<void> _readAlternatives() async {
    if (_working) return;
    setState(() {
      _working = true;
      _failed = false;
    });
    try {
      final page = await widget.media.request(
        ReadGrid(widget.slot.id, false, cursor: _cursor),
      );
      if (!mounted) return;
      final seen = _alternatives.map((item) => item.candidate.id).toSet();
      _cursor = page.cursor;
      _alternatives.addAll(
        page.items.where(
          (item) =>
              item.candidate.id != widget.row.candidate.id &&
              seen.add(item.candidate.id),
        ),
      );
    } on Exception {
      _failed = true;
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _more() {
    if (!_expanded) {
      setState(() => _expanded = true);
    } else {
      unawaited(_readAlternatives());
    }
  }

  @override
  Widget build(BuildContext context) {
    final replace = _choice == SelectionDisposition.replace;
    final replacementName = _alternatives
        .where((row) => row.candidate.id == _replacement?.id)
        .firstOrNull
        ?.name;
    final palette = AwPalette.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.pop(context),
      },
      child: AlertDialog(
        key: const ValueKey('decision-rejection'),
        constraints: const BoxConstraints(maxWidth: 520),
        backgroundColor: palette[AwColor.raised],
        title: Text('Reject ${widget.row.name}?'),
        scrollable: true,
        content: SizedBox(
          width: 472,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                "It's the selected candidate for ${widget.slot.name}. Choose what happens to the selection.",
              ),
              const SizedBox(height: 8),
              for (final (value, label, detail) in [
                (
                  SelectionDisposition.keep,
                  'Keep it selected',
                  'The review changes to Rejected. The selection stays as it is.',
                ),
                (
                  SelectionDisposition.clear,
                  'Clear the selection',
                  '${widget.slot.name} will have no selection.',
                ),
                (
                  SelectionDisposition.replace,
                  'Select another candidate instead',
                  _working && _alternatives.isEmpty
                      ? 'Loading alternatives…'
                      : _alternatives.isEmpty
                      ? (_failed
                            ? 'Could not load other candidates.'
                            : 'No other candidate is available.')
                      : 'The chosen candidate becomes the selection.',
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Semantics(
                    selected: _choice == value,
                    child: AwButton(
                      key: ValueKey('reject-${value.name}'),
                      size: 60,
                      label: '$label. $detail',
                      focusNode: value == SelectionDisposition.keep
                          ? _keep
                          : null,
                      toggled: _choice == value,
                      onPressed:
                          value == SelectionDisposition.replace &&
                              _alternatives.isEmpty
                          ? null
                          : () => _choose(value),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: awCaption.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            detail,
                            style: awCaption,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (!replace && _failed)
                AwButton(
                  quiet: true,
                  onPressed: () => unawaited(_readAlternatives()),
                  child: const Text('Try again'),
                ),
              if (replace) ...[
                for (final row
                    in _expanded ? _alternatives : _alternatives.take(4))
                  AwButton(
                    key: ValueKey('reject-replacement-${row.candidate.id}'),
                    size: 44,
                    toggled: _replacement?.id == row.candidate.id,
                    quiet: true,
                    onPressed: () =>
                        setState(() => _replacement = row.candidate),
                    child: Row(
                      children: [
                        _ReviewThumbnail(
                          queue: _queue,
                          row: row,
                          size: 32,
                          backdrop: StageBackdrop.darkChecker,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                row.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                reviewLabel(row.candidate.reviewState),
                                style: awCaption,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if ((!_expanded &&
                        (_alternatives.length > 4 || _cursor != null)) ||
                    (_expanded && (_cursor != null || _failed)))
                  AwButton(
                    quiet: true,
                    onPressed: _working ? null : _more,
                    child: Text(
                      _failed
                          ? 'Try again'
                          : _expanded
                          ? 'Load more'
                          : 'Show all alternatives',
                    ),
                  ),
              ],
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('reject-reason'),
                controller: _reason,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Reason (optional)',
                  hintText: 'Kept in the history',
                ),
              ),
            ],
          ),
        ),
        actions: [
          AwButton(
            key: const ValueKey('reject-cancel'),
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          AwButton(
            key: const ValueKey('reject-confirm'),
            primary: true,
            onPressed: replace && _replacement == null
                ? null
                : () => Navigator.pop(
                    context,
                    RejectionChoice(
                      _choice,
                      _reason.text,
                      replace ? _replacement : null,
                    ),
                  ),
            child: Text(switch (_choice) {
              SelectionDisposition.keep => 'Reject and keep selected',
              SelectionDisposition.clear => 'Reject and clear selection',
              SelectionDisposition.replace =>
                'Reject and select ${replacementName ?? 'another candidate'}',
            }),
          ),
        ],
      ),
    );
  }
}

final class DecisionEditor extends StatefulWidget {
  const DecisionEditor({super.key, required this.media});
  final MediaSession media;
  @override
  State<DecisionEditor> createState() => _DecisionEditorState();
}

final class _DecisionEditorState extends State<DecisionEditor> {
  final _reason = TextEditingController();
  bool _slotHistory = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _clear(ReviewDraft form) async {
    final review = widget.media.review;
    final selection = review.selection;
    if (selection == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.pop(context),
        },
        child: AlertDialog(
          title: Text('Clear selection for ${selection.slot.name}?'),
          content: const Text(
            'The candidate and its review stay in the record.',
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            AwButton(
              primary: true,
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Clear selection'),
            ),
          ],
        ),
      ),
    );
    if (mounted && confirmed == true) {
      await review.selectCurrent(form: form, clear: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = widget.media;
    final review = media.review;
    final draft = review.draft;
    final row = review.placed;
    if (draft == null || row == null) {
      return Padding(
        padding: const EdgeInsets.all(14),
        child: Text(
          row == null
              ? 'Review and Select are unavailable for this view.'
              : 'Loading decisions…',
        ),
      );
    }
    if (_reason.text != draft.reason) _reason.text = draft.reason;
    final history = _slotHistory
        ? review.selectionHistory
        : review.candidateHistory;
    final canEdit = review.canDecide && draft.failure?.current == null;
    final canSave =
        canEdit &&
        (draft.state != row.candidate.reviewState ||
            draft.reason.trim().isNotEmpty);
    void save() =>
        unawaited(requestReview(context, media, draft.state, form: draft));
    return CallbackShortcuts(
      bindings: {
        if (canSave)
          const SingleActivator(LogicalKeyboardKey.enter, control: true): save,
      },
      child: CustomScrollView(
        key: const ValueKey('decision-inspector-scroll'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(14),
            sliver: SliverList.list(
              children: [
                Text(
                  'Status',
                  style: awCaption.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  '${reviewLabel(row.candidate.reviewState)} · revision ${row.candidate.revision}',
                ),
                if (review.candidateHistory?.latest case final latest?)
                  DecisionByline(latest),
                Text(review.selectionLabel, style: awCaption),
                if (media.slot case final slot?)
                  if (exportLabel(media.exports, slot.id) case final label?)
                    Text(label, style: awCaption),
                if (media.asset?.stage case final stage?)
                  Text('Stage: $stage', style: awCaption),
                const Divider(height: 24),
                const Text('Review with a reason'),
                const Text(
                  'The buttons under the image save at once. Use this to add a reason.',
                  style: awCaption,
                ),
                const SizedBox(height: 8),
                if (draft.failure case final failure?)
                  DecisionAlert(
                    failure: failure,
                    dismiss: failure.current == null
                        ? null
                        : () => review.resolveDraft(keep: false),
                    adopt: failure.current == null
                        ? null
                        : () => review.resolveDraft(keep: true),
                  ),
                Wrap(
                  runSpacing: 4,
                  spacing: 4,
                  children: [
                    for (final state in CandidateReviewState.values)
                      AwButton(
                        key: ValueKey('decision-state-${state.wireName}'),
                        quiet: true,
                        toggled: draft.state == state,
                        pressedColors: reviewColors(state),
                        onPressed: canEdit
                            ? () => review.updateDraft(state: state)
                            : null,
                        child: Text(reviewLabel(state), style: awCaption),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('decision-reason'),
                  controller: _reason,
                  enabled: !review.writing,
                  maxLines: 2,
                  maxLength: 16384,
                  maxLengthEnforcement: MaxLengthEnforcement.none,
                  onChanged: (value) => review.updateDraft(reason: value),
                  decoration: const InputDecoration(
                    labelText: 'Reason (optional)',
                    hintText: 'Why, in a sentence. Kept in the history.',
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    AwButton(
                      key: const ValueKey('decision-save-review'),
                      primary: true,
                      onPressed: canSave ? save : null,
                      child: const Text('Save review'),
                    ),
                    if (review.isSelected)
                      AwButton(
                        key: const ValueKey('decision-clear'),
                        onPressed: canEdit
                            ? () => unawaited(_clear(draft))
                            : null,
                        child: const Text('Clear selection…'),
                      )
                    else
                      AwButton(
                        key: const ValueKey('decision-select-reason'),
                        onPressed: canEdit
                            ? () => unawaited(review.selectCurrent(form: draft))
                            : null,
                        child: const Text('Select with this reason'),
                      ),
                  ],
                ),
                const Divider(height: 24),
                const Text('History', style: awCaption),
                Wrap(
                  spacing: 4,
                  children: [
                    AwButton(
                      quiet: true,
                      toggled: !_slotHistory,
                      onPressed: () => setState(() => _slotHistory = false),
                      child: const Text('This candidate', style: awCaption),
                    ),
                    AwButton(
                      quiet: true,
                      toggled: _slotHistory,
                      onPressed: () => setState(() => _slotHistory = true),
                      child: Text(
                        '${media.slot?.name ?? 'Slot'} selections',
                        style: awCaption,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (history != null)
            for (final section in decisionHistorySlivers(
              history: history,
              tinted: review.decisionTints,
              target: (target) =>
                  review.candidateName(target.candidateId) ??
                  target.candidateId,
            ))
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                sliver: section,
              ),
        ],
      ),
    );
  }
}

final class DecisionAlert extends StatefulWidget {
  const DecisionAlert({
    super.key,
    required this.failure,
    this.dismiss,
    this.adopt,
    this.immediate = false,
  });
  final DecisionFailure failure;
  final VoidCallback? dismiss;
  final VoidCallback? adopt;
  final bool immediate;
  @override
  State<DecisionAlert> createState() => _DecisionAlertState();
}

final class _DecisionAlertState extends State<DecisionAlert> {
  final _focus = FocusNode(debugLabel: 'Decision alert');

  void _announce() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _focus.requestFocus();
  });

  @override
  void initState() {
    super.initState();
    _announce();
  }

  @override
  void didUpdateWidget(DecisionAlert oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.failure, widget.failure)) _announce();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final alert = widget.failure;
    final current = alert.current;
    final revision = current?['revision'];
    final latest = alert.latest;
    final value = latest == null
        ? (current?['reviewState'] ??
              current?['stage'] ??
              current?['selectedCandidateId'])
        : decisionTitle(latest);
    return Focus(
      focusNode: _focus,
      child: CapturePanel(
        title: current == null ? 'Decision not saved' : 'This record changed',
        message: alert.message,
        kind: CaptureNoticeKind.error,
        details: revision == null
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Latest revision $revision${value == null ? '' : ' · $value'}',
                    style: awCaption,
                  ),
                  if (latest != null) DecisionByline(latest),
                  if (latest?.actor == Channel.agent)
                    Text(latest!.authority.instruction, style: awCaption),
                  if (latest?.rationale case final reason?)
                    Text('Reason: $reason', style: awCaption),
                ],
              ),
        actions: [
          if (widget.dismiss != null)
            AwButton(
              quiet: true,
              onPressed: widget.dismiss,
              child: Text(current == null ? 'Dismiss' : 'Use latest revision'),
            ),
          if (widget.adopt != null)
            AwButton(
              key: const ValueKey('decision-adopt'),
              size: 44,
              onPressed: widget.adopt,
              child: Text(
                widget.immediate
                    ? 'Adopt revision $revision and retry'
                    : 'Adopt revision $revision as base, keep my draft',
                style: awCaption,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }
}
