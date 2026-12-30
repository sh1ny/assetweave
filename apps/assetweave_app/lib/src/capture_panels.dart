import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/rendering.dart' show RenderSliver, ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'capture_io.dart';
import 'capture_workbench.dart';
import 'catalog_session.dart';
import 'controls.dart';
import 'core_host.dart';
import 'media/export_widgets.dart' show exportLabel;
import 'media/media_pane.dart';
import 'media/media_session.dart';
import 'media/media_thumbnails.dart';
import 'media/media_tile_preview.dart';
import 'preferences.dart';
import 'project_panes.dart';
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
    this.exportAttention = false,
    this.focusNode,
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
  final bool exportAttention;
  final FocusNode? focusNode;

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
              focusNode: widget.focusNode,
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
                      if (widget.exportAttention)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Icon(
                            Icons.warning_amber,
                            key: ValueKey(
                              'export-attention-${widget.target.slot?.id ?? widget.target.asset.id}',
                            ),
                            size: 14,
                            color: palette[AwColor.undecidedInk],
                            semanticLabel: 'Export needs attention',
                          ),
                        ),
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

final class ArtworkPane extends StatefulWidget {
  const ArtworkPane({
    super.key,
    required this.capture,
    required this.media,
    required this.active,
    required this.onPick,
    required this.pickFocus,
    required this.backdrop,
    required this.newSlot,
    required this.openSlot,
  });
  final CaptureWorkbench capture;
  final VoidCallback onPick;
  final FocusNode pickFocus;
  final StageBackdrop backdrop;
  final MediaSession media;
  final bool active;
  final VoidCallback newSlot;
  final ValueChanged<SlotRecord> openSlot;

  @override
  State<ArtworkPane> createState() => _ArtworkPaneState();
}

final class _ArtworkPaneState extends State<ArtworkPane> {
  late final _previews = overviewThumbnails(widget.capture);
  final _busy = <String, (int, ArtworkFrame)>{};
  final _place = _GridPlace();

  @override
  void dispose() {
    _previews.dispose();
    _place.focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final capture = widget.capture;
    final media = widget.media;
    if (media.viewer case final view?) {
      _place
        ..returning = true
        ..tile ??= view.artworkId;
      return MediaPane(
        media: media,
        backdrop: widget.backdrop,
        captureFocus: widget.pickFocus,
        onCapture: widget.onPick,
        onSave: media.saveOriginal,
        active: widget.active,
      );
    }
    final asset = capture.destination!.asset;
    final slots = capture.slots;
    final overview = capture.assetOverview;
    final empty =
        slots.isEmpty && !capture.viewLoading && capture.loadError == null;
    final add = AwButton(
      key: const ValueKey('overview-new-slot'),
      primary: empty,
      onPressed: widget.newSlot,
      child: const Text('+ New slot'),
    );
    final grid = _ArtworkGrid(
      key: ValueKey(asset.id),
      capture: capture,
      media: media,
      place: _place,
      items: capture.artworks,
      backdrop: widget.backdrop,
      previews: _previews,
      busy: _busy,
      before: [
        SliverToBoxAdapter(
          child: OverviewHead(
            asset.name,
            'Stage: ${asset.stage ?? 'Not set'} · Revision ${asset.revision}',
            asset.notes,
            action: empty ? null : add,
          ),
        ),
        if (capture.loadError case final error?)
          SliverToBoxAdapter(
            child: OverviewFailure(
              "Couldn't load the slots in ${asset.name}.",
              error,
              capture.refresh,
            ),
          )
        else if (capture.viewLoading && slots.isEmpty)
          const SliverToBoxAdapter(child: OverviewLoading())
        else if (empty)
          SliverToBoxAdapter(
            child: OverviewEmpty(
              'No slots in ${asset.name} yet',
              'A slot is one place the asset is used in the game, such as Held 48 or Icon 32. Each slot holds candidates and at most one selection, which AssetWeave exports to the game.',
              add,
            ),
          ),
        if (slots.isNotEmpty) ...[
          const SliverToBoxAdapter(child: OverviewSection('Slots')),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            sliver: SliverList.builder(
              itemCount: slots.length,
              itemBuilder: (context, index) {
                final slot = slots[index];
                final summary = overview?.slots[slot.id];
                final selected = summary?.selected;
                final newest = summary?.newestUnselected;
                return OverviewRow(
                  key: ValueKey('overview-row-${slot.id}'),
                  name: slot.name,
                  details: summary == null
                      ? (capture.overviewFailed
                            ? 'Summary unavailable'
                            : 'Loading summary…')
                      : '${summary.counts.shown} ${summary.counts.shown == 1 ? 'candidate' : 'candidates'}'
                            '${summary.counts.hidden == 0 ? '' : ' · ${summary.counts.hidden} hidden'}'
                            '${selected != null
                                ? ' · Selected: ${selected.name}'
                                : newest == null
                                ? ' · No selection'
                                : ''}',
                  newestName: newest?.name,
                  export: exportLabel(capture.exports, slot.id),
                  preview: OverviewThumbnail(
                    (selected ?? newest)?.artworkId,
                    _previews,
                    widget.backdrop,
                    selected: newest == null,
                    model: (selected ?? newest)?.model ?? false,
                  ),
                  onOpen: () => widget.openSlot(slot),
                );
              },
            ),
          ),
          if (capture.overviewFailed)
            SliverToBoxAdapter(
              child: OverviewFailure(
                'Summary unavailable',
                'The slots are still available.',
                capture.refresh,
              ),
            ),
          if (capture.hasMoreSlots)
            SliverToBoxAdapter(
              child: Center(
                child: AwButton(
                  onPressed: capture.loadMoreSlots,
                  child: const Text('Load more slots'),
                ),
              ),
            ),
        ],
        SliverToBoxAdapter(
          child: OverviewSection(
            'Artwork',
            action: AwButton(
              onPressed: capture.catalog.available && !capture.running
                  ? widget.onPick
                  : null,
              focusNode: widget.pickFocus,
              tooltip: 'Capture artwork (Ctrl+O)',
              child: const Text('Capture artwork…'),
            ),
          ),
        ),
        if (capture.locallySaved != null &&
            capture.artworks.any((item) => item.id == capture.locallySaved))
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: CapturePanel(
                title: 'Artwork captured',
                message: 'It’s unreviewed; capturing never reviews or selects anything.',
                kind: CaptureNoticeKind.success,
              ),
            ),
          ),
        if (capture.artworks.isEmpty &&
            capture.loadError == null &&
            !capture.viewLoading)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text('No artwork yet.')),
            ),
          ),
      ],
    );
    return Column(
      children: [
        if (media.saveNotice case final notice?)
          MediaNotice(
            message: notice,
            warning: media.saveWarning,
            undo: null,
            reload: null,
            dismiss: media.clearSaveNotice,
          ),
        Expanded(child: grid),
      ],
    );
  }
}

/// Where the user is in the Artwork grid. It outlives the grid, which leaves
/// the page while the viewer is open.
final class _GridPlace {
  final focus = FocusNode(debugLabel: 'Artwork grid');

  /// The scroll offset of the last frame drawn.
  double offset = 0;

  /// The artwork of the focused tile.
  String? tile;

  /// Whether the viewer was open since the grid was last on the page.
  bool returning = false;
}

final class _ArtworkGrid extends StatefulWidget {
  const _ArtworkGrid({
    super.key,
    required this.capture,
    required this.media,
    required this.place,
    required this.items,
    required this.backdrop,
    required this.previews,
    required this.busy,
    required this.before,
  });
  final CaptureWorkbench capture;
  final MediaSession media;
  final _GridPlace place;
  final List<ArtifactSummary> items;
  final StageBackdrop backdrop;
  final ThumbnailQueue previews;
  final Map<String, (int, ArtworkFrame)> busy;
  final List<Widget> before;

  @override
  State<_ArtworkGrid> createState() => _ArtworkGridState();
}

final class _ArtworkGridState extends State<_ArtworkGrid> {
  static const _stride = 176.0;
  static final _focusKeys = {
    LogicalKeyboardKey.tab,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
  };
  late final _scroll = ScrollController(
    initialScrollOffset: _place.offset,
    keepScrollOffset: false,
  );
  final _gridKey = GlobalKey();
  int _columns = 1;

  _GridPlace get _place => widget.place;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(
      () => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _place.offset = _scroll.offset;
      }),
    );
    if (!_place.returning) return;
    _place.returning = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _place.focus.requestFocus();
      if (_indexOf(_place.tile) case final index when index >= 0) {
        _reveal(index);
      } else {
        setState(() => _place.tile = _firstInView);
      }
    });
  }

  int _indexOf(String? id) => widget.items.indexWhere((item) => item.id == id);

  /// The scroll offset at which the first row of tiles starts.
  double get _gridTop => switch (_gridKey.currentContext?.findRenderObject()) {
    final RenderSliver grid => grid.constraints.precedingScrollExtent,
    _ => 0,
  };

  String? get _firstInView {
    if (widget.items.isEmpty) return null;
    final row = math.max(0, ((_scroll.offset - _gridTop) / _stride).ceil());
    return widget.items[math.min(row * _columns, widget.items.length - 1)].id;
  }

  /// Scrolls the least needed to show a tile and its focus ring.
  void _reveal(int index) {
    if (!_scroll.hasClients) return;
    final top = _gridTop + index ~/ _columns * _stride;
    final position = _scroll.position;
    if (top >= position.pixels &&
        top + _stride - 8 <= position.pixels + position.viewportDimension) {
      return;
    }
    final offset = position.pixels.clamp(
      math.min(top + _stride - position.viewportDimension, top - 8),
      top - 8,
    );
    _scroll.jumpTo(offset.clamp(0, position.maxScrollExtent).toDouble());
  }

  void _moveTo(int index) {
    if (widget.items.isEmpty) return;
    final target = index.clamp(0, widget.items.length - 1);
    setState(() => _place.tile = widget.items[target].id);
    _reveal(target);
  }

  void _open(String id) {
    _place.tile = id;
    unawaited(widget.media.openArtwork(id));
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
    // The focused tile can leave the list while the grid has the focus.
    if (_indexOf(_place.tile) < 0) _place.tile = _firstInView;
    final index = _indexOf(_place.tile);
    void open() {
      if (index >= 0) _open(widget.items[index].id);
    }

    for (final (key, run) in [
      (LogicalKeyboardKey.arrowLeft, () => _moveTo(index - 1)),
      (LogicalKeyboardKey.arrowRight, () => _moveTo(index + 1)),
      (LogicalKeyboardKey.arrowUp, () => _moveTo(index - _columns)),
      (LogicalKeyboardKey.arrowDown, () => _moveTo(index + _columns)),
      (LogicalKeyboardKey.home, () => _moveTo(0)),
      (LogicalKeyboardKey.end, () => _moveTo(widget.items.length - 1)),
      (LogicalKeyboardKey.enter, open),
      (LogicalKeyboardKey.space, open),
    ]) {
      if (SingleActivator(key).accepts(event, HardwareKeyboard.instance)) {
        run();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  /// A key that moves the focus to the grid also scrolls to the grid's end, so
  /// this scrolls back to the tile the user left. The focus also changes when it
  /// moves on to "Load more" or returns with the window. The page then stays
  /// where it is.
  void _focused(bool _) => setState(() {
    if (!_place.focus.hasPrimaryFocus) return;
    final moved = HardwareKeyboard.instance.logicalKeysPressed.any(
      _focusKeys.contains,
    );
    if (moved) _scroll.jumpTo(_place.offset);
    if (_indexOf(_place.tile) < 0) _place.tile = _firstInView;
    if (_indexOf(_place.tile) case final index when moved && index >= 0) {
      _reveal(index);
    }
  });

  @override
  void didUpdateWidget(_ArtworkGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    final grid = _gridKey.currentContext?.findRenderObject();
    if (!_scroll.hasClients ||
        grid is! RenderSliver ||
        oldWidget.items.isEmpty ||
        identical(widget.items, oldWidget.items)) {
      return;
    }
    final offset = _scroll.offset;
    final gridOffset = offset - grid.constraints.precedingScrollExtent;
    if (gridOffset < 0) return;
    final oldIndex = ((gridOffset ~/ _stride) * _columns).clamp(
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
      final shown = _grid(box.maxWidth, inView: true);
      final below = _grid(box.maxWidth, inView: false);
      return CustomScrollView(
        controller: _scroll,
        scrollCacheExtent: const ScrollCacheExtent.pixels(0),
        slivers: [
          ...widget.before,
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
            // Each grid is one widget, so scrolling does not rebuild the tiles.
            sliver: Focus(
              focusNode: _place.focus,
              includeSemantics: false,
              skipTraversal: widget.items.isEmpty,
              onFocusChange: _focused,
              onKeyEvent: _key,
              child: SliverLayoutBuilder(
                builder: (context, constraints) =>
                    constraints.remainingPaintExtent > 0 ? shown : below,
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _grid(double width, {required bool inView}) {
    final capture = widget.capture;
    final tileWidth = (width - 48 - (_columns - 1) * 8) / _columns;
    return SliverGrid.builder(
      key: _gridKey,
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
          focused: _place.focus.hasPrimaryFocus && row.id == _place.tile,
          onOpen: () => _open(row.id),
          picture: row.kind == 'opaque' && row.modelFormat == null
              ? null
              : _picture(row, tileWidth, inView: inView),
        );
      },
    );
  }

  Widget _picture(
    ArtifactSummary row,
    double tileWidth, {
    required bool inView,
  }) {
    // Tile edge and padding, then the picture's own margin.
    final limit = Size(math.max(1, tileWidth - 18 - 16), 109 - 16);
    final pixels = limit * MediaQuery.devicePixelRatioOf(context);
    return TilePreview(
      artworkId: row.id,
      width: pixels.width.floor(),
      height: pixels.height.floor(),
      queue: widget.previews,
      busy: widget.busy,
      schedule: widget.capture.catalog.schedule,
      inView: inView,
      onDamaged: widget.media.noteDamagedThumbnail,
      builder: (context, content) => TilePicture(
        content,
        backdrop: widget.backdrop,
        limit: limit,
        modelHint: row.modelFormat,
        godot: row.godot,
        artwork: true,
        filesTag: row.kind == 'png-sequence' ? 'Sequence' : null,
      ),
    );
  }
}

final class _ArtworkTile extends StatefulWidget {
  const _ArtworkTile({
    super.key,
    required this.row,
    required this.local,
    required this.isNew,
    required this.tinted,
    required this.focused,
    required this.onOpen,
    required this.picture,
  });
  final ArtifactSummary row;

  /// Null for artwork the app cannot draw.
  final Widget? picture;
  final bool local;
  final bool isNew;
  final bool tinted;
  final bool focused;
  final VoidCallback onOpen;

  @override
  State<_ArtworkTile> createState() => _ArtworkTileState();
}

final class _ArtworkTileState extends State<_ArtworkTile> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      focusable: true,
      focused: widget.focused,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onOpen,
          child: FocusRing(visible: widget.focused, child: _tile(context)),
        ),
      ),
    ),
  );

  Widget _tile(BuildContext context) {
    final _ArtworkTile(:row, :local, :isNew, :tinted, :picture) = widget;
    final palette = AwPalette.of(context);
    final fill = palette[tinted ? AwColor.arrivalFill : AwColor.chrome];
    final time = DateTime.tryParse(row.capturedAt)?.toLocal();
    final meta = [
      if (row.actor == Channel.agent) 'Agent',
      if (time != null) DateFormat.Hm().format(time),
      ?row.capturedSlotName,
    ].join(' · ');
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        color: _hovering
            ? Color.alphaBlend(
                palette[AwColor.raised].withValues(alpha: .36),
                fill,
              )
            : fill,
        border: Border.all(
          color:
              palette[local
                  ? AwColor.successEdge
                  : _hovering
                  ? AwColor.controlLine
                  : AwColor.line],
          width: local ? 2 : 1,
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child:
                  picture ??
                  ColoredBox(
                    color: palette[AwColor.raised],
                    child: Center(
                      child: Text(
                        'FILE',
                        style: awMono.copyWith(color: palette[AwColor.subtle]),
                      ),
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
