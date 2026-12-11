import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controls.dart';
import '../preferences.dart';
import '../stage.dart';
import '../theme.dart';
import '../export_workbench.dart';
import 'compare_view.dart';
import 'export_widgets.dart';
import 'media_commands.dart';
import 'media_session.dart';
import 'review_widgets.dart';
import 'media_stage.dart';
import 'media_thumbnails.dart';
import 'media_viewer.dart';

enum _TileSize {
  small(96, 8, 'S'),
  medium(144, 12, 'M'),
  large(208, 16, 'L');

  const _TileSize(this.minimum, this.padding, this.short);
  final double minimum;
  final double padding;
  final String short;
}

enum _Command { open, visibility, save }

final class MediaPane extends StatefulWidget {
  const MediaPane({
    super.key,
    required this.media,
    required this.backdrop,
    required this.onCapture,
    required this.captureFocus,
    required this.onSave,
    required this.active,
  });
  final MediaSession media;
  final StageBackdrop backdrop;
  final FocusNode captureFocus;
  final VoidCallback onCapture;
  final ValueChanged<String> onSave;
  final bool active;
  @override
  State<MediaPane> createState() => _MediaPaneState();
}

final class _MediaPaneState extends State<MediaPane> {
  final _gridFocus = FocusNode(debugLabel: 'Slot candidates');
  final _stageFocus = FocusNode(debugLabel: 'Artwork stage');
  final _scroll = ScrollController(keepScrollOffset: false);
  final _gridKey = GlobalKey();
  late final _thumbnails = ThumbnailQueue(
    (id, width, height) => media.request(ReadThumbnail(id, width, height)),
  );
  final _busy = <String, (int, ArtworkFrame)>{};
  var _tileSize = _TileSize.medium;
  int _columns = 1;
  double _stride = 1;
  double _savedOffset = 0;
  List<CandidateArtwork> _lastItems = const [];
  ViewerPosition? _lastView;
  bool _lastComparing = false;
  bool _lastGameSize = false;
  bool _overwriteOpen = false;

  MediaSession get media => widget.media;

  Future<void> _showOverwrite(ExportBlock block) async {
    if (_overwriteOpen) return;
    _overwriteOpen = true;
    try {
      await showModifiedExport(context, media, block, widget.backdrop);
    } finally {
      _overwriteOpen = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _savedOffset = _scroll.offset);
  }

  @override
  void dispose() {
    _thumbnails.dispose();
    _gridFocus.dispose();
    _stageFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _afterFrame(VoidCallback run) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) run();
      });

  void _moveTo(int index) {
    if (media.items.isEmpty) return;
    final target = index.clamp(0, media.items.length - 1);
    media.selectCandidate(media.items[target].candidate.id);
    _reveal(target);
  }

  void _reveal(int index) {
    if (!_scroll.hasClients || index < 0) return;
    final top = index ~/ _columns * _stride;
    final bottom = top + _stride;
    final position = _scroll.position;
    if (top < position.pixels) {
      _jump(top);
    } else if (bottom > position.pixels + position.viewportDimension) {
      _jump(bottom - position.viewportDimension);
    }
  }

  void _jump(double offset) {
    if (!_scroll.hasClients) return;
    _scroll.jumpTo(offset.clamp(0.0, _scroll.position.maxScrollExtent));
  }

  int get _currentIndex => media.items.indexWhere(
    (item) => item.candidate.id == media.current?.candidate.id,
  );

  void _open() => unawaited(media.openCandidate());

  Future<void> _menu([Offset? point]) async {
    final selected = media.current;
    final render = _gridKey.currentContext?.findRenderObject();
    if (selected == null || render is! RenderBox) return;
    final anchor =
        point ?? render.localToGlobal(render.size.center(Offset.zero));
    final selectedAction = await showMenu<_Command>(
      context: context,
      position: RelativeRect.fromSize(
        anchor & Size.zero,
        MediaQuery.sizeOf(context),
      ),
      items: [
        const PopupMenuItem(value: _Command.open, child: Text('Open')),
        PopupMenuItem(
          value: _Command.visibility,
          child: Text(selected.candidate.hidden ? 'Unhide' : 'Hide'),
        ),
        PopupMenuItem(
          value: _Command.save,
          enabled: media.canSave,
          child: const Text('Save original as…'),
        ),
      ],
    );
    if (!mounted || media.current?.candidate.id != selected.candidate.id) {
      return;
    }
    switch (selectedAction) {
      case _Command.open:
        _open();
      case _Command.visibility:
        await media.toggleHidden();
      case _Command.save:
        widget.onSave(selected.candidate.artifactId);
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return const SizedBox.expand();
    if (media.exports.takePrompt() case final block?) {
      _afterFrame(() => unawaited(_showOverwrite(block)));
    }
    final view = media.viewer;
    final inViewer = view != null;
    final comparing = media.compare.active;
    final compareChanged = _lastComparing != comparing;
    _lastComparing = comparing;
    final sizeChanged = _lastGameSize != media.gameSize.active;
    _lastGameSize = media.gameSize.active;
    if (!identical(_lastView, view) || compareChanged || sizeChanged) {
      final old = _lastView;
      _lastView = view;
      if (view != null &&
          (old == null ||
              compareChanged ||
              sizeChanged ||
              old.candidateId == null ||
              view.candidateId == null)) {
        _afterFrame(_stageFocus.requestFocus);
      } else if (!inViewer) {
        final offset = _savedOffset;
        _afterFrame(() {
          _jump(offset);
          _reveal(_currentIndex);
          _gridFocus.requestFocus();
        });
      }
    }
    return Column(
      children: [
        if (media.visibilityNotice case final notice?)
          _Notice(
            message: notice,
            warning: media.visibilityConflict,
            undo: media.canUndo
                ? () => unawaited(media.undoVisibility())
                : null,
            reload: media.visibilityConflict
                ? () {
                    media.clearVisibilityNotice();
                    unawaited(media.refresh());
                  }
                : null,
            dismiss: media.clearVisibilityNotice,
          ),
        if (media.saveNotice case final notice?)
          _Notice(
            message: notice,
            warning: media.saveWarning,
            undo: null,
            reload: null,
            dismiss: media.clearSaveNotice,
          ),
        if (!comparing) ..._decisionFeedback(context),
        Expanded(
          child: comparing
              ? CompareView(
                  key: const ValueKey('compare-view'),
                  media: media,
                  backdrop: widget.backdrop,
                  stageFocus: _stageFocus,
                  feedback: _decisionFeedback(context),
                )
              : inViewer
              ? MediaViewer(
                  media: media,
                  backdrop: widget.backdrop,
                  stageFocus: _stageFocus,
                  onBack: media.back,
                  onSave: widget.onSave,
                )
              : _slot(context),
        ),
      ],
    );
  }

  List<Widget> _decisionFeedback(BuildContext context) => [
    if (media.review.failure case final failure?)
      DecisionAlert(
        failure: failure,
        dismiss: media.review.dismiss,
        immediate: true,
        adopt: media.review.retry == null
            ? null
            : () {
                final retry = media.review.retry!;
                media.review.dismiss();
                if (retry.state case final state?) {
                  unawaited(
                    requestReview(
                      context,
                      media,
                      state,
                      initialReason: retry.reason,
                    ),
                  );
                } else {
                  unawaited(media.review.selectCurrent(clear: retry.clear));
                }
              },
      )
    else if (media.review.notice case final notice?)
      _Notice(
        message: notice,
        warning: false,
        undo: media.review.canUndo
            ? () => unawaited(media.review.undo())
            : null,
        undoKey: const ValueKey('decision-undo'),
        reload: null,
        dismiss: media.review.dismiss,
      ),
    if (media.viewer?.candidateId != null)
      if (media.slot case final slot?)
        ExportFeedback(
          media,
          slot,
          overwrite: (block) => unawaited(_showOverwrite(block)),
        ),
  ];

  Widget _slot(BuildContext context) {
    final palette = AwPalette.of(context);
    final title = media.slot?.name ?? 'Slot';
    final (shown: shown, hidden: hidden) = media.counts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 56,
          color: palette[AwColor.chrome],
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        media.asset?.name ?? '',
                        overflow: TextOverflow.ellipsis,
                        style: awCaption,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '$shown ${shown == 1 ? 'candidate' : 'candidates'}${hidden == 0 ? '' : ' · $hidden hidden'}',
                      style: awCaption,
                    ),
                  ],
                ),
              ),
              AwButton(
                onPressed: widget.onCapture,
                focusNode: widget.captureFocus,
                primary: true,
                child: const Text('Capture artwork…'),
              ),
            ],
          ),
        ),
        if (media.slot case final slot?)
          ExportFeedback(
            media,
            slot,
            overwrite: (block) => unawaited(_showOverwrite(block)),
          ),
        Container(
          height: 44,
          color: palette[AwColor.chrome],
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              const Text('Tile size', style: awCaption),
              const SizedBox(width: 6),
              for (final size in _TileSize.values)
                AwButton(
                  quiet: true,
                  label: '${size.name} tiles',
                  tooltip: '${size.name} tiles',
                  size: 31,
                  onPressed: () => setState(() => _tileSize = size),
                  toggled: size == _tileSize,
                  child: Text(size.short),
                ),
              const SizedBox(width: 12),
              MediaBackdropButtons(
                widget.backdrop,
                (value) => unawaited(media.catalog.chooseBackdrop(value)),
              ),
              const Spacer(),
              AwButton(
                quiet: true,
                toggled: media.includeHidden,
                onPressed: () =>
                    unawaited(media.setIncludeHidden(!media.includeHidden)),
                child: Text('Show hidden${hidden == 0 ? '' : ' ($hidden)'}'),
              ),
            ],
          ),
        ),
        if (media.compare.ids.isNotEmpty)
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            color: palette[AwColor.chrome],
            child: Row(
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    '${media.compare.ids.length} marked',
                    style: awCaption,
                  ),
                ),
                const SizedBox(width: 8),
                AwButton(
                  quiet: true,
                  onPressed: media.compare.clear,
                  child: const Text('Clear marks'),
                ),
                if (media.compare.ids.length >= 2)
                  AwButton(
                    key: const ValueKey('compare-open-grid'),
                    onPressed: () =>
                        unawaited(media.compare.open(fromReview: false)),
                    child: Text('Compare ${media.compare.ids.length}'),
                  ),
              ],
            ),
          ),
        if (media.compare.notice case final notice?)
          Semantics(liveRegion: true, child: Text(notice, style: awCaption)),
        if (media.gridError)
          Padding(
            padding: const EdgeInsets.all(16),
            child: AwAlert(
              "Couldn't load the candidates for $title.",
              'Nothing was changed. Try again in a moment.',
              action: AwButton(
                quiet: true,
                onPressed: () => unawaited(media.refresh()),
                child: const Text('Try again'),
              ),
            ),
          ),
        Expanded(
          child: media.items.isNotEmpty
              ? _grid(context)
              : media.loading || media.gridError
              ? const SizedBox.expand()
              : _empty(hidden),
        ),
        if (media.canLoadMore)
          Align(
            alignment: Alignment.center,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: AwButton(
                onPressed: () => unawaited(media.loadMore()),
                child: const Text('Load more'),
              ),
            ),
          ),
      ],
    );
  }

  Widget _empty(int hidden) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 430),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.image_outlined, size: 28),
            const SizedBox(height: 12),
            Text(
              hidden == 0
                  ? 'No candidates in ${media.slot?.name ?? 'this slot'} yet'
                  : hidden == 1
                  ? 'The only candidate here is hidden'
                  : 'All $hidden candidates here are hidden',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
            ),
            const SizedBox(height: 8),
            Text(
              hidden == 0
                  ? 'Artwork you or an agent capture to this slot shows up here. Capturing never reviews or selects it.'
                  : 'Hidden candidates stay in the record with their history. Show them to look at them again or unhide one.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            AwButton(
              onPressed: hidden == 0
                  ? widget.onCapture
                  : () => unawaited(media.setIncludeHidden(true)),
              child: Text(hidden == 0 ? 'Capture artwork…' : 'Show hidden'),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _grid(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = math.max(
          1,
          ((width + 16) / (_tileSize.minimum + 16)).floor(),
        );
        final tileWidth = math.max(1.0, (width - (columns - 1) * 16) / columns);
        final slot = media.slot;
        final hasExport =
            slot != null && exportLabel(media.exports, slot.id) != null;
        final height =
            tileWidth +
            (_tileSize == _TileSize.small ? 38 : 54) +
            (hasExport ? 16 : 0);
        final stride = height + 24;
        if (_scroll.hasClients &&
            _savedOffset > 0 &&
            _lastItems.isNotEmpty &&
            (!identical(_lastItems, media.items) ||
                _columns != columns ||
                _stride != stride)) {
          final row = _savedOffset ~/ _stride;
          final prior =
              _lastItems[(row * _columns).clamp(0, _lastItems.length - 1)];
          final index = media.items.indexWhere(
            (item) => item.candidate.id == prior.candidate.id,
          );
          if (index >= 0) {
            final nextOffset =
                index ~/ columns * stride + _savedOffset % _stride;
            _afterFrame(() => _jump(nextOffset));
          }
        }
        _lastItems = media.items;
        _columns = columns;
        _stride = stride;
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final pixels = math.max(
          1,
          ((tileWidth - 2 * _tileSize.padding) * dpr).floor(),
        );
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                _moveTo(_currentIndex - 1),
            const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                _moveTo(_currentIndex + 1),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                _moveTo(_currentIndex - columns),
            const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                _moveTo(_currentIndex + columns),
            const SingleActivator(LogicalKeyboardKey.home): () => _moveTo(0),
            const SingleActivator(LogicalKeyboardKey.end): () =>
                _moveTo(media.items.length - 1),
            const SingleActivator(LogicalKeyboardKey.enter): _open,
            const SingleActivator(LogicalKeyboardKey.keyX): () {
              if (media.current case final current?) {
                unawaited(media.compare.toggle(current.candidate.id));
              }
            },
            const SingleActivator(LogicalKeyboardKey.keyH): () =>
                unawaited(media.toggleHidden()),
            const SingleActivator(LogicalKeyboardKey.f10, shift: true): () =>
                unawaited(_menu()),
            const SingleActivator(LogicalKeyboardKey.contextMenu): () =>
                unawaited(_menu()),
          },
          child: Focus(
            focusNode: _gridFocus,
            child: Semantics(
              key: _gridKey,
              role: SemanticsRole.list,
              label:
                  'Candidates in ${media.slot?.name}, ${media.counts.shown} shown',
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (_) => _gridFocus.requestFocus(),
                child: GridView.builder(
                  key: const ValueKey('slot-grid'),
                  controller: _scroll,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 24,
                    mainAxisExtent: height,
                  ),
                  itemCount: media.items.length,
                  findChildIndexCallback: (key) {
                    final id = (key as ValueKey<String>).value;
                    final i = media.items.indexWhere(
                      (item) => item.candidate.id == id,
                    );
                    return i < 0 ? null : i;
                  },
                  itemBuilder: (_, index) {
                    final row = media.items[index];
                    void select() {
                      _gridFocus.requestFocus();
                      media.selectCandidate(row.candidate.id);
                    }

                    return _Tile(
                      key: ValueKey(row.candidate.id),
                      row: row,
                      index: index,
                      total:
                          media.counts.shown +
                          (media.includeHidden ? media.counts.hidden : 0),
                      media: media,
                      width: tileWidth,
                      size: _tileSize,
                      pixels: pixels,
                      backdrop: widget.backdrop,
                      queue: _thumbnails,
                      busy: _busy,
                      onSelect: select,
                      onOpen: () {
                        select();
                        _open();
                      },
                      onMenu: (point) {
                        select();
                        unawaited(_menu(point));
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

final class _Tile extends StatefulWidget {
  const _Tile({
    super.key,
    required this.row,
    required this.index,
    required this.total,
    required this.media,
    required this.width,
    required this.size,
    required this.pixels,
    required this.backdrop,
    required this.queue,
    required this.busy,
    required this.onSelect,
    required this.onOpen,
    required this.onMenu,
  });
  final CandidateArtwork row;
  final int index;
  final int total;
  final MediaSession media;
  final double width;
  final _TileSize size;
  final int pixels;
  final StageBackdrop backdrop;
  final ThumbnailQueue queue;
  final Map<String, (int, ArtworkFrame)> busy;
  final VoidCallback onSelect;
  final VoidCallback onOpen;
  final ValueChanged<Offset> onMenu;
  @override
  State<_Tile> createState() => _TileState();
}

final class _TileState extends State<_Tile> {
  ThumbnailTicket? _ticket;
  VoidCallback? _timer;
  ArtworkFrame? _frame;
  bool _loading = false;
  bool _error = false;
  bool _hovering = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_Tile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pixels != widget.pixels ||
        oldWidget.row.candidate.artifactId != widget.row.candidate.artifactId) {
      _load();
    }
  }

  void _load() {
    _ticket?.cancel();
    _ticket = null;
    _timer?.call();
    _frame = null;
    _loading = _error = false;
    final id = widget.row.candidate.artifactId;
    final busy = widget.busy[id];
    if (busy != null && busy.$1 >= 2) {
      _frame = busy.$2;
      return;
    }
    final ticket = _ticket = widget.queue.request(
      id,
      widget.pixels,
      widget.pixels,
    );
    _timer = widget.media.catalog.schedule(
      const Duration(seconds: 1),
      () async {
        if (mounted && identical(ticket, _ticket)) {
          setState(() => _loading = true);
        }
      },
    );
    unawaited(
      ticket.result.then<void>(
        (value) {
          if (!mounted || value == null || !identical(ticket, _ticket)) return;
          _timer?.call();
          if (value.member?.reason == MediaReason.missingOrCorrupt) {
            widget.media.noteDamagedThumbnail(id);
          }
          if (value.member?.detail == MediaLimit.busy) {
            widget.busy[id] = ((busy?.$1 ?? 0) + 1, value);
          } else {
            widget.busy.remove(id);
          }
          setState(() {
            _loading = false;
            _frame = value;
          });
        },
        onError: (Object _) {
          if (!mounted || !identical(ticket, _ticket)) return;
          _timer?.call();
          setState(() {
            _loading = false;
            _error = true;
          });
        },
      ),
    );
  }

  @override
  void dispose() {
    _ticket?.cancel();
    _timer?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.row;
    final hidden = value.candidate.hidden;
    final slot = widget.media.slot;
    final export = value.selected && slot != null
        ? exportLabel(widget.media.exports, slot.id)
        : null;
    final current = widget.media.current?.candidate.id == value.candidate.id;
    final pixels = _frame?.pixels;
    final member = _frame?.member;
    final frames = member?.frameCount ?? 0;
    final format = member?.format?.name.toUpperCase();
    final dims = member?.width == null
        ? null
        : '${member!.width} × ${member.height}';
    final palette = AwPalette.of(context);
    final damaged = member?.reason == MediaReason.missingOrCorrupt;
    final pad = widget.size.padding;
    final artSize = member?.width == null
        ? Size.zero
        : Size(member!.width!.toDouble(), member.height!.toDouble());
    final factor = fitMedia(
      artSize,
      Size.square(math.max(0, widget.width - 2 * pad)),
    );
    final label = [
      value.name,
      '${widget.index + 1} of ${widget.total}',
      reviewLabel(value.candidate.reviewState),
      if (value.selected) 'selected for this slot',
      ?export,
      ?format,
      if (dims != null) dims.replaceAll('×', 'by'),
      if (hidden) 'hidden',
      if (member?.reason != null) previewLabel(member!),
      _recorder(value.recordedBy),
      _time(value.capturedAt),
    ].join(', ');
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: Stack(
        children: [
          Semantics(
            selected: current,
            button: true,
            label: label,
            onTap: widget.onSelect,
            child: ExcludeSemantics(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onSelect,
                onDoubleTap: widget.onOpen,
                onSecondaryTapUp: (event) =>
                    widget.onMenu(event.globalPosition),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox.square(
                      dimension: widget.width,
                      child: DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: current
                                ? palette[AwColor.selectionEdge]
                                : palette[AwColor.line],
                            width: current ? 2 : 1,
                          ),
                        ),
                        child: StageSurface(
                          backdrop: widget.backdrop,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (pixels != null)
                                Center(
                                  child: MediaImage(
                                    pixels,
                                    size: artSize * factor,
                                    filter: mediaFilter(factor),
                                  ),
                                ),
                              if (member?.reason != null || _error)
                                ColoredBox(
                                  color: damaged
                                      ? mediaWarningFill(context)
                                      : palette[AwColor.raised],
                                  child: Center(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            _error
                                                ? 'Preview unavailable'
                                                : previewLabel(member!),
                                            maxLines: 2,
                                            textAlign: TextAlign.center,
                                            style: awCaption.copyWith(
                                              color: damaged
                                                  ? mediaWarningInk(context)
                                                  : palette[AwColor.text],
                                            ),
                                          ),
                                          if ((member == null
                                                  ? null
                                                  : previewDetail(member))
                                              case final detail?)
                                            Text(
                                              detail,
                                              maxLines: 2,
                                              textAlign: TextAlign.center,
                                              style: awCaption.copyWith(
                                                color: damaged
                                                    ? mediaWarningInk(context)
                                                    : palette[AwColor.muted],
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              if (hidden)
                                Positioned.fill(
                                  child: ColoredBox(
                                    color: palette[AwColor.surface].withValues(
                                      alpha: .65,
                                    ),
                                  ),
                                ),
                              if (hidden)
                                const Positioned(
                                  top: 35,
                                  left: 6,
                                  child: MediaOverlayTag('Hidden'),
                                ),
                              if (value.fileCount > 1 || frames > 1)
                                Positioned(
                                  top: 6,
                                  right: 6,
                                  child: MediaOverlayTag(
                                    value.fileCount > 1
                                        ? '${value.fileCount} files'
                                        : 'GIF · $frames frames',
                                  ),
                                ),
                              if (_loading)
                                const Positioned(
                                  bottom: 6,
                                  left: 6,
                                  child: MediaOverlayTag('Loading…'),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Container(
                      height: 18,
                      alignment: Alignment.centerLeft,
                      color: widget.media.tinted.contains(value.candidate.id)
                          ? palette[AwColor.arrivalFill]
                          : null,
                      child: Text(
                        value.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: awCaption.copyWith(
                          color: palette[hidden ? AwColor.muted : AwColor.text],
                        ),
                      ),
                    ),
                    if (widget.size != _TileSize.small)
                      SizedBox(
                        height: 16,
                        child: Text(
                          [
                            ?dims,
                            if (frames > 1) 'GIF $frames fr',
                            _recorder(value.recordedBy),
                            _time(value.capturedAt),
                          ].join(' · '),
                          style: awCaption.copyWith(
                            color: palette[AwColor.muted],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    SizedBox(
                      height: 20,
                      child: ClipRect(
                        child: MediaBadges(
                          value,
                          isNew: widget.media.arrivals.contains(
                            value.candidate.id,
                          ),
                        ),
                      ),
                    ),
                    if (export != null)
                      SizedBox(
                        height: 16,
                        child: Text(
                          export,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: awCaption,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (current || _hovering || widget.media.compare.ids.isNotEmpty)
            Positioned(
              top: 5,
              left: 5,
              child: ExcludeFocusTraversal(
                child: CompareMark(widget.media, value),
              ),
            ),
        ],
      ),
    );
  }
}

String _recorder(Channel channel) => channel == Channel.agent ? 'Agent' : 'You';
String _time(String stamp) =>
    stamp.length >= 16 ? stamp.substring(11, 16) : stamp;

final class _Notice extends StatelessWidget {
  const _Notice({
    required this.message,
    required this.warning,
    required this.undo,
    required this.reload,
    required this.dismiss,
    this.undoKey,
  });
  final String message;
  final bool warning;
  final VoidCallback? undo;
  final Key? undoKey;
  final VoidCallback? reload;
  final VoidCallback dismiss;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      color: warning
          ? mediaWarningFill(context)
          : AwPalette.of(context)[AwColor.raised],
      child: Row(
        children: [
          Expanded(child: Text(message, style: awCaption)),
          if (undo != null)
            AwButton(
              key: undoKey,
              quiet: true,
              onPressed: undo,
              child: const Text('Undo'),
            ),
          if (reload != null)
            AwButton(
              quiet: true,
              onPressed: reload,
              child: const Text('Reload'),
            ),
          AwButton(
            icon: true,
            label: 'Dismiss',
            onPressed: dismiss,
            child: const Icon(Icons.close, size: 14),
          ),
        ],
      ),
    ),
  );
}
