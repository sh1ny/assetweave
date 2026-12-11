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
import 'media_commands.dart';
import 'media_session.dart';
import 'media_stage.dart';
import 'media_thumbnails.dart';

final class GameReferencePicker extends StatefulWidget {
  const GameReferencePicker({
    super.key,
    required this.media,
    required this.snapshot,
    required this.choice,
    required this.queue,
    required this.maxHeight,
    required this.pick,
    required this.dismiss,
  });

  final MediaSession media;
  final GameSizeSnapshot snapshot;
  final GameReferenceSlot? choice;
  final ThumbnailQueue queue;
  final double maxHeight;
  final ValueChanged<GameReferenceSlot?> pick;
  final ValueChanged<bool> dismiss;

  @override
  State<GameReferencePicker> createState() => _GameReferencePickerState();
}

final class _GameReferencePickerState extends State<GameReferencePicker> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'Search reference slots');
  final _scroll = ScrollController();
  final _rows = <GameReferenceSlot>[];
  List<_Entry> _entries = const [];
  final _slotOffsets = <String, double>{};
  late int _catalogVersion;
  int _request = 0;
  int _pages = 0;
  String? _cursor;
  String? _active;
  String? _announcement;
  VoidCallback? _cancelAnnouncement;
  bool _loading = false;
  bool _failed = false;
  bool _retryMore = false;
  double _listHeight = 0;

  String get _game => widget.snapshot.gameName;
  String get _linkId => widget.snapshot.settings.gameLinkId;
  String get _slotId => widget.snapshot.footprint.slotId;

  @override
  void initState() {
    super.initState();
    _catalogVersion = widget.media.catalog.contentVersion;
    widget.media.catalog.addListener(_catalogChanged);
    _active = widget.choice?.slotId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
    unawaited(_read());
  }

  @override
  void dispose() {
    widget.media.catalog.removeListener(_catalogChanged);
    _cancelAnnouncement?.call();
    _searchFocus.dispose();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _catalogChanged() {
    final version = widget.media.catalog.contentVersion;
    if (version == _catalogVersion) return;
    _catalogVersion = version;
    unawaited(_read(keepAnchor: true));
  }

  void _filter(String _) {
    _active = null;
    _pages = 0;
    _cursor = null;
    _rows.clear();
    _layoutRows();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_read());
  }

  Future<void> _read({bool append = false, bool keepAnchor = false}) async {
    if (append && (_cursor == null || _loading)) return;
    final token = ++_request;
    final term = _search.text;
    final anchor = keepAnchor ? _anchor() : null;
    final depth = keepAnchor ? math.max(1, _pages) : 1;
    String? cursor = append ? _cursor : null;
    final rows = <GameReferenceSlot>[];
    var pages = 0;
    _cancelAnnouncement?.call();
    setState(() {
      _loading = true;
      _failed = false;
      _announcement = null;
    });
    try {
      do {
        final page = await widget.media.request(
          ListGameReferenceSlots(
            _linkId,
            term,
            PageInput(limit: 50, cursor: cursor),
          ),
        );
        if (!mounted || token != _request) return;
        rows.addAll(page.items);
        cursor = page.nextCursor;
        pages++;
      } while (cursor != null && pages < depth);
    } on Exception {
      if (!mounted || token != _request) return;
      setState(() {
        _loading = false;
        _failed = true;
        _retryMore = append;
      });
      return;
    }
    if (!mounted || token != _request) return;
    setState(() {
      if (!append) _rows.clear();
      _rows.addAll(rows);
      _pages = append ? _pages + pages : pages;
      _cursor = cursor;
      _loading = false;
      _layoutRows();
      if (!_slotOffsets.containsKey(_active)) _active = null;
    });
    if (anchor case (final id, final delta)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_slotOffsets[id] case final offset?
            when mounted && token == _request) {
          _jump(offset + delta);
        }
      });
    }
    final count = _rows.length;
    _cancelAnnouncement = widget.media.catalog.schedule(
      const Duration(milliseconds: 500),
      () async {
        if (!mounted || token != _request) return;
        setState(() {
          _announcement = switch (count) {
            0 => 'No slots match',
            1 when cursor == null => '1 slot matches',
            _ when cursor != null => '$count slots loaded; more match',
            _ => '$count slots match',
          };
        });
      },
    );
  }

  void _layoutRows() {
    final entries = <_Entry>[];
    _slotOffsets.clear();
    String? asset;
    var offset = 0.0;
    for (final row in _rows) {
      if (row.assetId != asset) {
        asset = row.assetId;
        final entry = _Entry(row.assetName, null);
        entries.add(entry);
        offset += entry.height;
      }
      final entry = _Entry(null, row);
      _slotOffsets[row.slotId] = offset;
      entries.add(entry);
      offset += entry.height;
    }
    _entries = entries;
    _listHeight = offset;
  }

  (String, double)? _anchor() {
    if (!_scroll.hasClients) return null;
    final offset = _scroll.offset;
    for (final MapEntry(key: id, value: top) in _slotOffsets.entries) {
      if (top + _Entry.rowHeight > offset) return (id, offset - top);
    }
    return null;
  }

  void _jump(double pixels) {
    if (!_scroll.hasClients) return;
    final visible = _scroll.position.viewportDimension;
    _scroll.jumpTo(pixels.clamp(0, math.max(0, _listHeight - visible)));
  }

  GameReferenceSlot? get _activeRow {
    for (final row in _rows) {
      if (row.slotId == _active) return row;
    }
    return null;
  }

  void _move(int index) {
    final target = index.clamp(-1, _rows.length - 1);
    final next = target < 0 ? null : _rows[target];
    setState(() => _active = next?.slotId);
    if (next == null) {
      _jump(0);
      return;
    }
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final y = _slotOffsets[next.slotId]!;
    if (y < position.pixels) {
      _jump(y);
    } else if (y + _Entry.rowHeight >
        position.pixels + position.viewportDimension) {
      _jump(y + _Entry.rowHeight - position.viewportDimension);
    }
  }

  Future<void> _step(int delta) async {
    final index = _rows.indexWhere((row) => row.slotId == _active);
    if (delta > 0 &&
        index == _rows.length - 1 &&
        _cursor != null &&
        !_loading) {
      final term = _search.text;
      await _read(append: true);
      if (!mounted || _search.text != term) return;
    }
    _move(index + delta);
  }

  KeyEventResult _onSearchKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      unawaited(_step(1));
    } else if (key == LogicalKeyboardKey.arrowUp) {
      unawaited(_step(-1));
    } else if (key == LogicalKeyboardKey.home) {
      _move(-1);
    } else if (key == LogicalKeyboardKey.end) {
      _move(_rows.length - 1);
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      widget.pick(_activeRow);
    } else if (key == LogicalKeyboardKey.escape) {
      widget.dismiss(false);
    } else if (key == LogicalKeyboardKey.tab) {
      widget.dismiss(true);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final term = _search.text.trim();
    final none = !_loading && !_failed && _rows.isEmpty;
    final onlySelf =
        !_loading &&
        !_failed &&
        term.isEmpty &&
        _rows.length == 1 &&
        _rows.single.slotId == _slotId &&
        _cursor == null;
    final footer = _failed || _cursor != null;
    const messageHeight = 84.0;
    final inner =
        (_loading && _rows.isEmpty || none || onlySelf ? messageHeight : 0) +
        _listHeight;
    final height = math.min(widget.maxHeight, 112 + inner + (footer ? 38 : 0));
    return Material(
      key: const ValueKey('reference-list'),
      color: palette[AwColor.raised],
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(7),
        side: BorderSide(color: palette[AwColor.line]),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 288,
        height: height,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: _onSearchKey,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(7),
                child: Semantics(
                  expanded: true,
                  label: 'Search slots in $_game',
                  hint: _activeRow?.label ?? 'None, show no reference',
                  controlsNodes: const {'game-reference-options'},
                  child: TextField(
                    key: const ValueKey('reference-search'),
                    autofocus: true,
                    focusNode: _searchFocus,
                    controller: _search,
                    onChanged: _filter,
                    decoration: const InputDecoration(
                      hintText: 'Search assets and slots',
                      isDense: true,
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.all(8),
                    ),
                  ),
                ),
              ),
              _option(context, null),
              if (_announcement case final announcement?)
                Semantics(
                  liveRegion: true,
                  label: announcement,
                  child: const SizedBox.shrink(),
                ),
              Expanded(
                child: Semantics(
                  role: SemanticsRole.list,
                  identifier: 'game-reference-options',
                  label: 'Slots in $_game',
                  child: ListView.builder(
                    primary: false,
                    controller: _scroll,
                    itemCount:
                        _entries.length +
                        (none || onlySelf || _loading && _rows.isEmpty ? 1 : 0),
                    itemExtentBuilder: (index, _) => index < _entries.length
                        ? _entries[index].height
                        : messageHeight,
                    itemBuilder: (context, index) {
                      if (index == _entries.length) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          child: none
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'No slots match "$term"',
                                      style: awCaption,
                                    ),
                                    Text(
                                      'Search looks at asset and slot names in $_game.',
                                      style: awCaption,
                                    ),
                                  ],
                                )
                              : Text(
                                  onlySelf
                                      ? '${_rows.single.slotName} is the only slot in $_game so far. Slots you add to any asset in $_game show up here.'
                                      : 'Loading slots…',
                                  style: awCaption,
                                ),
                        );
                      }
                      final entry = _entries[index];
                      if (entry.heading case final heading?) {
                        return Semantics(
                          header: true,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                            child: Text(
                              heading,
                              style: awCaption,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        );
                      }
                      return _option(context, entry.row);
                    },
                  ),
                ),
              ),
              if (_failed)
                Row(
                  children: [
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text("Couldn't load slots.", style: awCaption),
                    ),
                    AwButton(
                      key: const ValueKey('reference-retry'),
                      size: 33,
                      onPressed: () {
                        _searchFocus.requestFocus();
                        unawaited(
                          _read(append: _retryMore, keepAnchor: !_retryMore),
                        );
                      },
                      child: const Text('Try again'),
                    ),
                  ],
                )
              else if (_cursor != null)
                AwButton(
                  key: const ValueKey('reference-more'),
                  size: 33,
                  onPressed: _loading
                      ? null
                      : () {
                          _searchFocus.requestFocus();
                          unawaited(_read(append: true));
                        },
                  child: const Text('Load more'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _option(BuildContext context, GameReferenceSlot? row) {
    final palette = AwPalette.of(context);
    final id = row?.slotId;
    final picked = id == widget.choice?.slotId;
    final active = id == _active;
    final name = row?.slotName ?? 'None';
    final footprint = row?.footprint;
    final unit = switch (footprint) {
      SlotFootprint(width: 1, height: 1) => 'tile',
      _ => 'tiles',
    };
    final selection = row?.selectionName ?? 'Nothing selected';
    final thisSlot = id == _slotId;
    final detail = footprint == null
        ? 'Show no reference'
        : '${thisSlot ? 'This slot · ' : ''}$selection · ${footprint.width} × ${footprint.height} $unit';
    return Semantics(
      key: ValueKey('reference-${id ?? 'none'}'),
      container: true,
      button: true,
      selected: picked,
      label: row == null
          ? 'None, show no reference'
          : '${row.label}, ${thisSlot ? 'this slot, ' : ''}${row.selectionName == null ? 'nothing selected' : 'selection $selection'}, ${footprint!.width} by ${footprint.height} $unit',
      onTap: () => widget.pick(row),
      child: ExcludeSemantics(
        child: InkWell(
          canRequestFocus: false,
          onTap: () => widget.pick(row),
          child: Container(
            height: _Entry.rowHeight,
            color: active ? palette[AwColor.accentFill] : null,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                ReferenceThumbnail(row, widget.queue, size: 36),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: awCaption.copyWith(
                          color: palette[AwColor.muted],
                        ),
                      ),
                    ],
                  ),
                ),
                if (picked)
                  Icon(
                    Icons.check,
                    size: 16,
                    color: palette[AwColor.accentInk],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final class _Entry {
  const _Entry(this.heading, this.row);
  static const rowHeight = 44.0;
  final String? heading;
  final GameReferenceSlot? row;
  double get height => heading == null ? rowHeight : 23;
}

final class ReferenceThumbnail extends StatefulWidget {
  const ReferenceThumbnail(
    this.slot,
    this.queue, {
    super.key,
    required this.size,
  });
  final GameReferenceSlot? slot;
  final ThumbnailQueue queue;
  final double size;

  @override
  State<ReferenceThumbnail> createState() => _ReferenceThumbnailState();
}

final class _ReferenceThumbnailState extends State<ReferenceThumbnail> {
  ThumbnailTicket? _ticket;
  MediaPixels? _pixels;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void didUpdateWidget(ReferenceThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slot?.artworkId != widget.slot?.artworkId ||
        oldWidget.size != widget.size) {
      _load();
    }
  }

  void _load() {
    final id = widget.slot?.artworkId;
    final pixels = (widget.size * MediaQuery.devicePixelRatioOf(context))
        .round();
    if (id == _ticket?.id && pixels == _ticket?.width) return;
    _ticket?.cancel();
    _ticket = null;
    _pixels = null;
    if (id == null) return;
    final ticket = _ticket = widget.queue.request(id, pixels, pixels);
    unawaited(
      ticket.result.then<void>(
        (frame) {
          if (mounted && identical(ticket, _ticket)) {
            setState(() => _pixels = frame?.pixels);
          }
        },
        onError: (Object _) {
          if (mounted && identical(ticket, _ticket)) {
            setState(() => _pixels = null);
          }
        },
      ),
    );
  }

  @override
  void dispose() {
    _ticket?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final frame = _pixels;
    final size = frame == null
        ? Size.zero
        : Size(frame.width.toDouble(), frame.height.toDouble());
    return SizedBox.square(
      dimension: widget.size,
      child: frame == null
          ? CustomPaint(
              painter: _SlotOutline(
                palette[AwColor.muted],
                none: widget.slot == null,
              ),
            )
          : StageSurface(
              backdrop: StageBackdrop.darkChecker,
              child: Center(
                child: MediaImage(
                  frame,
                  size: size * fitMedia(size, Size.square(widget.size)),
                  filter: FilterQuality.none,
                ),
              ),
            ),
    );
  }
}

final class _SlotOutline extends CustomPainter {
  const _SlotOutline(this.color, {required this.none});
  final Color color;
  final bool none;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    final rect = (Offset.zero & size).deflate(5);
    if (none) {
      canvas.drawRect(rect, paint);
      canvas.drawLine(rect.bottomLeft, rect.topRight, paint);
      return;
    }
    for (var step = 0.0; step < rect.width; step += 6) {
      final end = math.min(step + 3, rect.width);
      canvas.drawLine(
        rect.topLeft + Offset(step, 0),
        rect.topLeft + Offset(end, 0),
        paint,
      );
      canvas.drawLine(
        rect.bottomLeft + Offset(step, 0),
        rect.bottomLeft + Offset(end, 0),
        paint,
      );
      canvas.drawLine(
        rect.topLeft + Offset(0, step),
        rect.topLeft + Offset(0, end),
        paint,
      );
      canvas.drawLine(
        rect.topRight + Offset(0, step),
        rect.topRight + Offset(0, end),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SlotOutline old) =>
      color != old.color || none != old.none;
}
