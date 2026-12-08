import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'capture_io.dart';
import 'capture_workbench.dart';
import 'catalog_session.dart';
import 'controls.dart';
import 'core_host.dart';
import 'theme.dart';

final class CapturePanel extends StatelessWidget {
  const CapturePanel({
    super.key,
    required this.title,
    required this.message,
    this.kind = CaptureNoticeKind.neutral,
    this.actions = const [],
    this.details,
    this.region,
  });

  final String title;
  final String message;
  final CaptureNoticeKind kind;
  final List<Widget> actions;
  final Widget? details;
  final String? region;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final (fill, ink, edge, icon) = switch (kind) {
      CaptureNoticeKind.neutral => (
        AwColor.raised,
        AwColor.text,
        AwColor.placeholderLine,
        Icons.info_outline,
      ),
      CaptureNoticeKind.error => (
        AwColor.errorFill,
        AwColor.errorInk,
        AwColor.errorEdge,
        Icons.error_outline,
      ),
      CaptureNoticeKind.warning => (
        AwColor.undecidedFill,
        AwColor.undecidedInk,
        AwColor.warningEdge,
        Icons.warning_amber,
      ),
      CaptureNoticeKind.success => (
        AwColor.approvedFill,
        AwColor.approvedInk,
        AwColor.successEdge,
        Icons.check_circle_outline,
      ),
    };
    return Semantics(
      container: true,
      label: region,
      liveRegion: kind != CaptureNoticeKind.error,
      role: kind == CaptureNoticeKind.error ? SemanticsRole.alert : null,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette[fill],
          border: Border.all(color: palette[edge]),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 17, color: palette[ink]),
              const SizedBox(width: 8),
              Expanded(
                child: DefaultTextStyle(
                  style: Theme.of(context).textTheme.bodySmall!
                      .copyWith(color: palette[ink]),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (message.isNotEmpty) Text(message),
                      if (details != null) ...[
                        const SizedBox(height: 8),
                        details!,
                      ],
                      if (actions.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Wrap(spacing: 8, runSpacing: 4, children: actions),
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

final class StartupLibraryNotice extends StatelessWidget {
  const StartupLibraryNotice({
    super.key,
    required this.state,
    required this.counts,
    required this.expanded,
    required this.onDetails,
    required this.onDismiss,
  });

  final LibraryCheck state;
  final RecoveryCounts? counts;
  final bool expanded;
  final VoidCallback onDetails;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    child: state == LibraryCheck.failed
        ? CapturePanel(
            title: 'The startup library check couldn’t finish.',
            message: 'Capturing and browsing still work; the check runs again next time AssetWeave starts.',
            region: 'Library check',
            actions: [
              AwButton(
                onPressed: onDismiss,
                size: 28,
                child: const Text('Dismiss'),
              ),
            ],
          )
        : _findings(counts!),
  );

  Widget _findings(RecoveryCounts counts) {
    final damaged = counts.damaged;
    final leftover = counts.incomplete + counts.orphaned;
    final findings = [
      if (damaged > 0)
        '$damaged damaged ${damaged == 1 ? 'artwork' : 'artworks'}',
      if (leftover > 0)
        '$leftover leftover ${leftover == 1 ? 'copy' : 'copies'}',
    ];
    return CapturePanel(
      title:
          'The startup check found ${findings.join(' and ')}. Nothing was changed.',
      message: '',
      region: 'Library check',
      kind: damaged > 0 ? CaptureNoticeKind.warning : CaptureNoticeKind.neutral,
      actions: [
        AwButton(
          onPressed: onDetails,
          expanded: expanded,
          size: 28,
          child: Text(expanded ? 'Hide details' : 'Details'),
        ),
        AwButton(onPressed: onDismiss, size: 28, child: const Text('Dismiss')),
      ],
      details: expanded
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (damaged > 0)
                  Text(
                    'Damaged artwork: $damaged. Its record and history stay in the catalog, but its stored files are missing or changed. It can’t be shown or exported.',
                  ),
                if (counts.incomplete > 0)
                  Text(
                    'Unfinished copies: ${counts.incomplete}. They’re kept as evidence, take up disk space, and appear nowhere else.',
                  ),
                if (counts.orphaned > 0)
                  Text(
                    'Stored but not recorded: ${counts.orphaned}. Files were stored but not added to the catalog. An agent can retry the same capture to finish it.',
                  ),
                const Text(
                  'AssetWeave never repairs or deletes these by itself. Agents get the same report from capture_recovery.',
                ),
              ],
            )
          : null,
    );
  }
}

final class CaptureTreeRow extends StatefulWidget {
  const CaptureTreeRow({
    super.key,
    required this.target,
    required this.selected,
    required this.arrivals,
    required this.hover,
    required this.onSelected,
    required this.onPick,
    required this.onFocused,
    required this.enabled,
    this.candidateCount,
  });

  final CaptureDestination target;
  final bool selected;
  final int arrivals;
  final CaptureHover? hover;
  final VoidCallback onSelected;
  final VoidCallback onPick;
  final ValueChanged<bool> onFocused;
  final bool enabled;
  final int? candidateCount;

  @override
  State<CaptureTreeRow> createState() => _CaptureTreeRowState();
}

final class _CaptureTreeRowState extends State<CaptureTreeRow> {
  bool focused = false;

  Future<void> _menu() async {
    final box = context.findRenderObject()! as RenderBox;
    final offset = box.localToGlobal(Offset.zero);
    final bounds = RelativeRect.fromSize(
      offset & box.size,
      MediaQuery.sizeOf(context),
    );
    final command = await showMenu<bool>(
      context: context,
      position: bounds,
      items: [
        PopupMenuItem(
          value: true,
          child: Text('Capture files to ${widget.target.label}…'),
        ),
      ],
    );
    if (mounted && command == true) widget.onPick();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final slot = widget.target.slot != null;
    final hover = widget.hover;
    final refuse = hover?.refusal != null;
    final brush = hover == null
        ? (widget.selected
              ? palette[AwColor.selectionFill]
              : Colors.transparent)
        : palette[refuse ? AwColor.errorFill : AwColor.accentFill];
    final title = widget.target.label;
    return CallbackShortcuts(
      bindings: {
        if (widget.enabled) ...{
          const SingleActivator(LogicalKeyboardKey.f10, shift: true): () =>
              unawaited(_menu()),
          const SingleActivator(LogicalKeyboardKey.contextMenu): () =>
              unawaited(_menu()),
        },
      },
      child: Semantics(
        selected: widget.selected,
        button: true,
        label: '${slot ? 'Slot' : 'Asset'} $title',
        child: FocusRing(
          visible: focused,
          child: Material(
            color: brush,
            borderRadius: BorderRadius.circular(5),
            child: InkWell(
              onFocusChange: (value) {
                setState(() => focused = value);
                widget.onFocused(value);
              },
              onTap: widget.enabled ? widget.onSelected : null,
              onSecondaryTap: widget.enabled ? () => unawaited(_menu()) : null,
              child: SizedBox(
                height: 36,
                child: Padding(
                  padding: EdgeInsets.only(left: slot ? 35 : 22, right: 6),
                  child: Row(
                    children: [
                      Icon(
                        slot
                            ? Icons.push_pin_outlined
                            : Icons.inventory_2_outlined,
                        size: 15,
                        color: palette[AwColor.muted],
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                            if (hover != null)
                              ExcludeSemantics(
                                child: Text(
                                  refuse
                                      ? 'Wait for this capture to finish'
                                      : 'Drop to capture to $title',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: awCaption.copyWith(
                                    color:
                                        palette[refuse
                                            ? AwColor.errorInk
                                            : AwColor.accentInk],
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (widget.arrivals > 0)
                        Text(
                          '${widget.arrivals} new',
                          style: awCaption.copyWith(
                            color: palette[AwColor.accentInk],
                          ),
                        ),
                      if (widget.candidateCount case final count?)
                        Semantics(
                          label:
                              '$count ${count == 1 ? 'candidate' : 'candidates'}',
                          excludeSemantics: true,
                          child: Text(
                            '$count',
                            style: awCaption.copyWith(
                              color: palette[AwColor.muted],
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
      ),
    );
  }
}

final class ArtworkPane extends StatelessWidget {
  const ArtworkPane({
    super.key,
    required this.capture,
    required this.onPick,
    required this.pickFocus,
  });

  final CaptureWorkbench capture;
  final VoidCallback onPick;
  final FocusNode pickFocus;

  @override
  Widget build(BuildContext context) {
    final destination = capture.destination!;
    final palette = AwPalette.of(context);
    return ColoredBox(
      color: palette[AwColor.surface],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        destination.asset.name,
                        style: Theme.of(context).textTheme.titleLarge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (destination.slot case final slot?)
                        Text(
                          slot.name,
                          style: awCaption.copyWith(
                            color: palette[AwColor.muted],
                          ),
                        ),
                    ],
                  ),
                ),
                AwButton(
                  onPressed: capture.catalog.available && !capture.running
                      ? onPick
                      : null,
                  focusNode: pickFocus,
                  primary: true,
                  tooltip: 'Capture artwork (Ctrl+O)',
                  child: const Text('Capture artwork…'),
                ),
              ],
            ),
          ),
          if (capture.loadError case final error?)
            CapturePanel(
              title: 'Couldn’t load artwork',
              message: error,
              actions: [
                AwButton(
                  onPressed: () => unawaited(capture.refresh()),
                  child: const Text('Try again'),
                ),
              ],
            ),
          if (capture.locallySaved != null &&
              capture.artworks.any((item) => item.id == capture.locallySaved))
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: CapturePanel(
                title: 'Artwork captured',
                message: 'It’s unreviewed; capturing never reviews or selects anything.',
                kind: CaptureNoticeKind.success,
              ),
            ),
          Container(
            decoration: BoxDecoration(
              color: palette[AwColor.chrome],
              border: Border.symmetric(
                horizontal: BorderSide(color: palette[AwColor.line]),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: Text(
              'Artwork',
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
          Expanded(
            child: capture.artworks.isEmpty
                ? Center(
                    child: Text(
                      'No artwork yet.',
                      style: TextStyle(color: palette[AwColor.muted]),
                    ),
                  )
                : _ArtworkGrid(
                    key: ValueKey(destination.asset.id),
                    capture: capture,
                    items: capture.artworks,
                  ),
          ),
        ],
      ),
    );
  }
}

final class _ArtworkGrid extends StatefulWidget {
  const _ArtworkGrid({super.key, required this.capture, required this.items});
  final CaptureWorkbench capture;
  final List<ArtifactSummary> items;

  @override
  State<_ArtworkGrid> createState() => _ArtworkGridState();
}

final class _ArtworkGridState extends State<_ArtworkGrid> {
  static const _stride = 136.0;
  final _scroll = ScrollController();
  int _columns = 1;

  @override
  void didUpdateWidget(_ArtworkGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_scroll.hasClients ||
        _scroll.offset <= 0 ||
        identical(widget.items, oldWidget.items)) {
      return;
    }
    final offset = _scroll.offset;
    final oldIndex = ((offset ~/ _stride) * _columns).clamp(
      0,
      oldWidget.items.length - 1,
    );
    final id = oldWidget.items[oldIndex].id;
    final current = widget.items.indexWhere((item) => item.id == id);
    if (current < 0 || current ~/ _columns == oldIndex ~/ _columns) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final anchored =
          offset + (current ~/ _columns - oldIndex ~/ _columns) * _stride;
      _scroll.jumpTo(
        anchored.clamp(0, _scroll.position.maxScrollExtent).toDouble(),
      );
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _columns = ((box.maxWidth - 24) / 188).floor().clamp(1, 5);
      final capture = widget.capture;
      return GridView.builder(
        controller: _scroll,
        padding: const EdgeInsets.all(12),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: _columns,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          mainAxisExtent: _stride - 8,
        ),
        itemCount: widget.items.length + (capture.hasMoreArtwork ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == widget.items.length) {
            return Center(
              child: AwButton(
                onPressed: () => unawaited(capture.loadMoreArtwork()),
                child: const Text('Load more'),
              ),
            );
          }
          final row = widget.items[index];
          return _ArtworkTile(
            key: ValueKey(row.id),
            row: row,
            local: row.id == capture.locallySaved,
            isNew: capture.newArtwork.contains(row.id),
            tinted: capture.tintedArtwork.contains(row.id),
          );
        },
      );
    },
  );
}

final class _ArtworkTile extends StatelessWidget {
  const _ArtworkTile({
    super.key,
    required this.row,
    required this.local,
    required this.isNew,
    required this.tinted,
  });
  final ArtifactSummary row;
  final bool local;
  final bool isNew;
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final time = DateTime.tryParse(row.capturedAt)?.toLocal();
    final meta = [
      if (row.actor == Channel.agent) 'Agent',
      if (time != null) DateFormat.Hm().format(time),
      ?row.capturedSlotName,
    ].join(' · ');
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        color: palette[tinted ? AwColor.arrivalFill : AwColor.chrome],
        border: Border.all(
          color: palette[local ? AwColor.successEdge : AwColor.line],
          width: local ? 2 : 1,
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette[AwColor.raised],
                borderRadius: BorderRadius.circular(4),
              ),
              child: Center(
                child: Text(
                  row.kind == 'opaque' ? 'FILE' : row.kind.toUpperCase(),
                  style: awMono.copyWith(color: palette[AwColor.subtle]),
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: Text(
                  row.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (local || isNew)
                Text(
                  'New',
                  style: awCaption.copyWith(
                    color:
                        palette[local
                            ? AwColor.approvedInk
                            : AwColor.accentInk],
                  ),
                ),
            ],
          ),
          Text(
            meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: awCaption.copyWith(color: palette[AwColor.muted]),
          ),
        ],
      ),
    );
  }
}

final class CaptureInspector extends StatelessWidget {
  const CaptureInspector({
    super.key,
    required this.draft,
    required this.slots,
    this.onClose,
  });
  final CaptureDraft draft;
  final List<SlotRecord> slots;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final slot = slots
        .where((slot) => slot.id == draft.slotId)
        .firstOrNull
        ?.name;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'This capture',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (onClose != null)
              AwButton(
                label: 'Close inspector',
                icon: true,
                onPressed: onClose,
                child: const Icon(Icons.close),
              ),
          ],
        ),
        const SizedBox(height: 12),
        for (final (label, value) in [
          ('Asset', draft.destination.asset.name),
          ('Slot', slot ?? 'No slot'),
          ('Kind', draft.resolvedKind.label),
          (
            'Files',
            '${draft.members.length} · ${formatCaptureBytes(draft.totalBytes)}',
          ),
          (
            'Prompt',
            draft.prompt.trim().isNotEmpty ? 'Will record' : 'Not recorded',
          ),
          (
            'Model',
            draft.model.trim().isNotEmpty ? 'Will record' : 'Not recorded',
          ),
          (
            'Producer',
            draft.producer.trim().isNotEmpty ? 'Will record' : 'Not recorded',
          ),
          ('Made from', '${draft.inputs.length}'),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 88,
                  child: Text(
                    label,
                    style: awCaption.copyWith(color: palette[AwColor.muted]),
                  ),
                ),
                Expanded(child: Text(value, style: awCaption)),
              ],
            ),
          ),
        const Divider(),
        const Text(
          'Capturing stores an exact copy, never reviews or selects, and leaves the original files where they are.',
          style: awCaption,
        ),
      ],
    );
  }
}
