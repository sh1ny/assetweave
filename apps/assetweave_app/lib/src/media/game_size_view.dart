import 'dart:async';
import 'dart:math' as math;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controls.dart';
import '../core_host.dart';
import '../stage.dart';
import '../theme.dart';
import 'game_size_settings.dart';
import 'media_session.dart';
import 'media_stage.dart';

final class GameSizeModeButton extends StatelessWidget {
  const GameSizeModeButton(this.media, this.stageFocus, {super.key});
  final MediaSession media;
  final FocusNode stageFocus;

  @override
  Widget build(BuildContext context) => AwButton(
    key: const ValueKey('game-size-mode'),
    toggled: media.gameSize.active,
    tooltip: media.gameSize.canEnter
        ? 'Game size (G)'
        : 'Link a game project to use Game size.',
    onPressed: media.gameSize.canEnter
        ? () {
            stageFocus.requestFocus();
            unawaited(media.gameSize.enter());
          }
        : null,
    child: const Text('Game size'),
  );
}

final class GameSizeTools extends StatelessWidget {
  const GameSizeTools(this.media, {super.key});
  final MediaSession media;

  @override
  Widget build(BuildContext context) {
    final snapshot = media.gameSize.snapshot;
    if (snapshot == null || media.gameSize.failed) {
      return const SizedBox.shrink();
    }
    return _FootprintBar(
      media,
      snapshot.footprint,
      key: ValueKey(snapshot.footprint.slotId),
    );
  }
}

final class _FootprintBar extends StatefulWidget {
  const _FootprintBar(this.media, this.committed, {required super.key});
  final MediaSession media;
  final SlotFootprint committed;

  @override
  State<_FootprintBar> createState() => _FootprintBarState();
}

final class _FootprintBarState extends State<_FootprintBar> {
  late final _width = TextEditingController(text: '${widget.committed.width}');
  late final _height = TextEditingController(
    text: '${widget.committed.height}',
  );
  SlotFootprint? _base;
  String? _error;
  bool _conflicted = false;
  bool _saving = false;

  @override
  void didUpdateWidget(_FootprintBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_base == null &&
        widget.committed.revision != oldWidget.committed.revision) {
      _restore();
    }
  }

  void _restore() {
    _width.text = '${widget.committed.width}';
    _height.text = '${widget.committed.height}';
    _base = null;
    _error = null;
    _conflicted = false;
  }

  void _edit(String _) {
    _base ??= widget.committed;
    if (!_conflicted && _error != null) setState(() => _error = null);
  }

  Future<void> _submit() async {
    if (_saving || _conflicted || _base == null) return;
    final width = int.tryParse(_width.text.trim(), radix: 10);
    final height = int.tryParse(_height.text.trim(), radix: 10);
    bool allowed(int? value) =>
        value != null && value >= 1 && value <= SlotFootprint.maxDimension;
    if (!allowed(width) || !allowed(height)) {
      setState(() => _error = 'Use 1 to 64 tiles for each dimension.');
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.media.gameSize.saveFootprint(_base!, width!, height!);
      if (mounted) {
        _base = null;
        _error = null;
      }
    } on AssetWeaveError catch (error) {
      if (mounted) {
        _conflicted = error.code == AssetWeaveErrorCode.conflict;
        _error = _conflicted
            ? 'The footprint changed. Nothing was saved.'
            : error.message;
      }
    } on CoreBusy {
      if (mounted) _error = 'The library is busy; nothing was saved.';
    } on CoreHostLost {
      if (mounted) _error = 'Check the latest footprint before saving again.';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _width.dispose();
    _height.dispose();
    super.dispose();
  }

  static final _stageKeys = {
    LogicalKeyboardKey.keyG,
    LogicalKeyboardKey.keyF,
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.equal,
    LogicalKeyboardKey.minus,
    LogicalKeyboardKey.numpadAdd,
    LogicalKeyboardKey.numpadSubtract,
    LogicalKeyboardKey.keyC,
    LogicalKeyboardKey.keyX,
    LogicalKeyboardKey.keyA,
    LogicalKeyboardKey.keyU,
    LogicalKeyboardKey.keyR,
    LogicalKeyboardKey.keyS,
    LogicalKeyboardKey.keyH,
    LogicalKeyboardKey.pageUp,
    LogicalKeyboardKey.pageDown,
    LogicalKeyboardKey.comma,
    LogicalKeyboardKey.period,
  };

  Widget _field(String axis, TextEditingController controller) => SizedBox(
    width: 52,
    height: 34,
    // Let caret keys edit here before the surrounding Compare shortcuts.
    child: DefaultTextEditingShortcuts(
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          final key = event.logicalKey;
          if (event is KeyDownEvent) {
            if (key == LogicalKeyboardKey.escape) {
              if (!_saving) setState(_restore);
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.numpadEnter) {
              unawaited(_submit());
              return KeyEventResult.handled;
            }
          }
          final keyboard = HardwareKeyboard.instance;
          return _stageKeys.contains(key) &&
                  !keyboard.isControlPressed &&
                  !keyboard.isMetaPressed
              ? KeyEventResult.skipRemainingHandlers
              : KeyEventResult.ignored;
        },
        child: Semantics(
          label: 'Footprint $axis in tiles',
          child: TextField(
            key: ValueKey('footprint-$axis'),
            controller: controller,
            readOnly: _saving,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(vertical: 7),
              border: OutlineInputBorder(),
            ),
            onChanged: _edit,
            onEditingComplete: () => unawaited(_submit()),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final game = widget.media.gameSize;
    return ColoredBox(
      color: palette[AwColor.chrome],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 43,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  const Text('Footprint', style: awCaption),
                  const SizedBox(width: 6),
                  _field('width', _width),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Text('×'),
                  ),
                  _field('height', _height),
                  const SizedBox(width: 6),
                  const Text('tiles', style: awCaption),
                  const SizedBox(width: 14),
                  Text(
                    'Tile size ${game.snapshot!.settings.tileSize} px',
                    style: awCaption,
                  ),
                  const SizedBox(width: 4),
                  GameSizeChangeButton(widget.media),
                  const SizedBox(width: 10),
                  MediaBackdropButtons(game.backdrop, game.setBackdrop),
                ],
              ),
            ),
          ),
          if (game.savedNotice case final notice?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              child: Semantics(
                liveRegion: true,
                child: Text(notice, style: awCaption),
              ),
            ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 5),
              child: Semantics(
                liveRegion: true,
                child: Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      error,
                      style: awCaption.copyWith(color: palette[AwColor.muted]),
                    ),
                    if (_conflicted) ...[
                      AwButton(
                        key: const ValueKey('footprint-use-latest'),
                        quiet: true,
                        onPressed: () => setState(_restore),
                        child: const Text('Use latest revision'),
                      ),
                      AwButton(
                        key: const ValueKey('footprint-adopt'),
                        onPressed: () => setState(() {
                          _base = widget.committed;
                          _conflicted = false;
                          _error = null;
                        }),
                        child: Text(
                          'Adopt revision ${widget.committed.revision} as base, keep my draft',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One logical-pixel grid. Only its origin moves; sprite dimensions and the
/// tile step do not depend on window size, viewport overflow or monitor DPR.
final class GameSizeStage extends StatelessWidget {
  const GameSizeStage(this.media, this.stageFocus, {super.key});
  final MediaSession media;
  final FocusNode stageFocus;

  @override
  Widget build(BuildContext context) {
    final game = media.gameSize;
    final snapshot = game.snapshot;
    if (game.failed) {
      return Center(
        child: AwAlert(
          "Couldn't load Game size.",
          'Try reading the game size and footprint again.',
          action: AwButton(
            key: const ValueKey('game-size-retry'),
            onPressed: () => unawaited(game.refresh()),
            child: const Text('Try again'),
          ),
        ),
      );
    }
    if (snapshot == null) {
      return const Center(child: Text('Loading game size…'));
    }
    final tiles = snapshot.settings.tileSize.toDouble();
    final reference = snapshot.reference;
    final view = media.viewer!;
    final columns = media.compare.active
        ? media.compare.columns.toList(growable: false)
        : const <CompareColumn>[];
    final compared = columns.isNotEmpty;
    final sprites = [
      if (reference != null)
        _Sprite(
          'game-reference',
          reference.label,
          reference.footprint,
          tiles,
          game.referenceFrame?.pixels,
          failure: switch (game.referenceFrame?.member) {
            _ when reference.artworkId == null => 'nothing selected',
            final member? when member.reason != null => previewLabel(member),
            _ when game.referenceFailed => 'Preview unavailable',
            _ => null,
          },
        ),
      if (compared)
        for (final (index, column) in columns.indexed)
          _Sprite(
            'game-art-${column.id}',
            '${index + 1}',
            snapshot.footprint,
            tiles,
            column.frame?.pixels,
            failure: switch (column.member) {
              final member? when member.reason != null => previewLabel(member),
              _ when column.failed => 'Preview unavailable',
              _ => null,
            },
            activate: () => unawaited(media.compare.activate(column.id)),
          )
      else
        _Sprite(
          'game-art-${view.candidateId}',
          media.artworkName ?? 'Artwork',
          snapshot.footprint,
          tiles,
          media.frame?.pixels,
          failure: switch (media.displayMember) {
            final member? when member.reason != null => previewLabel(member),
            _ when media.frameError => 'Preview unavailable',
            _ => null,
          },
        ),
    ];
    final active = view.candidateId;
    final inspection = media.frame?.pixels;
    final candidate = sprites.firstWhere(
      (sprite) => sprite.id == 'game-art-$active',
    );
    final footprint = snapshot.footprint;
    final unit = footprint.width == 1 && footprint.height == 1
        ? 'tile'
        : 'tiles';
    final label =
        '${media.artworkName ?? 'Artwork'} at game size, ${candidate.size.width.round()} pixels, ${footprint.width} by ${footprint.height} $unit'
        '${reference == null ? '' : ', next to ${reference.artworkId == null ? 'the empty footprint of ' : ''}${reference.label}'}';

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewport = constraints.biggest;
        final rowHeight = sprites.fold(
          0.0,
          (a, sprite) => math.max(a, sprite.size.height),
        );
        const namedCaptionWidth = 128.0;
        const numberedCaptionWidth = 24.0;
        final captionSpace = 12 + MediaQuery.textScalerOf(context).scale(30);
        double captionWidth(int index) =>
            compared && (reference == null || index > 0)
            ? numberedCaptionWidth
            : namedCaptionWidth;
        double cellWidth(int index, _Sprite sprite) =>
            math.max(sprite.size.width, captionWidth(index));
        final refGap = reference?.artworkId == null ? tiles * 1.5 : tiles / 2;
        double gap(int index) => index == sprites.length - 1
            ? 0
            : (index == 0 && reference != null ? refGap : tiles);
        final width = sprites.indexed.fold(
          0.0,
          (a, entry) => a + cellWidth(entry.$1, entry.$2) + gap(entry.$1),
        );
        final xLimit = math.max(0.0, (width - viewport.width) / 2);
        final ground = rowHeight + captionSpace > viewport.height
            ? (viewport.height + rowHeight - captionSpace) / 2
            : (viewport.height * .62).clamp(
                rowHeight,
                math.max(rowHeight, viewport.height - captionSpace),
              );
        final yLimit = math.max(
          0.0,
          (rowHeight + captionSpace - viewport.height) / 2,
        );
        Offset clamp(Offset pan) => Offset(
          pan.dx.clamp(-xLimit, xLimit),
          pan.dy.clamp(-yLimit, yLimit),
        );
        final pan = clamp(game.pan);
        void move(Offset delta) => game.setPan(clamp(clamp(game.pan) + delta));
        var left = (viewport.width - width) / 2 + pan.dx;
        final line = ground + pan.dy;
        final art = <Widget>[];
        for (final (index, sprite) in sprites.indexed) {
          final display = sprite.size;
          final cell = cellWidth(index, sprite);
          final center = left + cell / 2;
          final pixels = sprite.pixels;
          art.add(
            Positioned(
              left: center - display.width / 2,
              top: line - display.height,
              width: display.width,
              height: display.height,
              child: Semantics(
                key: ValueKey(sprite.id),
                label: sprite.label,
                child: GestureDetector(
                  onTap: sprite.activate,
                  behavior: HitTestBehavior.opaque,
                  child: pixels != null
                      ? MediaImage(
                          pixels,
                          size: display,
                          filter: mediaFilter(sprite.scale),
                        )
                      : CustomPaint(
                          painter: const _Outline(),
                          child: Center(
                            child: MediaOverlayTag(
                              sprite.failure ?? 'Loading preview…',
                            ),
                          ),
                        ),
                ),
              ),
            ),
          );
          final labelWidth = captionWidth(index);
          art.add(
            Positioned(
              left: center - labelWidth / 2,
              top: line + 3,
              width: labelWidth,
              child: Center(
                child: DefaultTextStyle.merge(
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  child: MediaOverlayTag(sprite.label),
                ),
              ),
            ),
          );
          left += cell + gap(index);
        }
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.home): () =>
                game.setPan(Offset.zero),
            for (final (key, direction) in const [
              (LogicalKeyboardKey.arrowLeft, Offset(1, 0)),
              (LogicalKeyboardKey.arrowRight, Offset(-1, 0)),
              (LogicalKeyboardKey.arrowUp, Offset(0, 1)),
              (LogicalKeyboardKey.arrowDown, Offset(0, -1)),
            ]) ...{
              if (!compared || direction.dx == 0)
                SingleActivator(key): () => move(direction * 32),
              SingleActivator(key, shift: true): () => move(direction * 160),
            },
          },
          child: Focus(
            focusNode: stageFocus,
            child: Listener(
              onPointerDown: (_) => stageFocus.requestFocus(),
              onPointerSignal: (event) {
                if (event is! PointerScrollEvent) return;
                GestureBinding.instance.pointerSignalResolver.register(event, (
                  _,
                ) {
                  move(
                    HardwareKeyboard.instance.isShiftPressed
                        ? Offset(-event.scrollDelta.dy, 0)
                        : -event.scrollDelta,
                  );
                });
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (event) => move(event.delta),
                child: Semantics(
                  key: const ValueKey('game-size-stage'),
                  image: true,
                  label: label,
                  child: StageSurface(
                    backdrop: game.backdrop,
                    child: CustomPaint(
                      painter: _TileGrid(
                        tiles,
                        line,
                        (viewport.width - width) / 2 + pan.dx,
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        clipBehavior: Clip.hardEdge,
                        children: [
                          ...art,
                          if (inspection case final frame?)
                            Positioned(
                              left: 12,
                              top: 12,
                              child: _Inset(active!, frame),
                            ),
                          Positioned(
                            right: 12,
                            bottom: 12,
                            child: MediaOverlayTag(
                              '1 tile = ${tiles.round()} px, as on a 1920 × 1080 screen · nearest-neighbour',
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
      },
    );
  }
}

final class GameCompareLegend extends StatelessWidget {
  const GameCompareLegend(this.media, {super.key});
  final MediaSession media;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final columns = media.compare.columns.toList(growable: false);
    final slot = media.slot!.name;
    final mismatched = columns.where((column) => !column.eligible);
    return ColoredBox(
      color: palette[AwColor.chrome],
      child: Column(
        children: [
          if (mismatched.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  mismatched.length == 1
                      ? "${mismatched.first.row.name} isn't a candidate in $slot any more. Review and Select are off here."
                      : 'Some columns are no longer candidates in $slot. Review and Select are off for those columns.',
                  style: awCaption,
                ),
              ),
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                for (final (index, column) in columns.indexed)
                  AwButton(
                    key: ValueKey('game-badge-${column.id}'),
                    toggled: column.id == media.viewer?.candidateId,
                    quiet: true,
                    onPressed: () =>
                        unawaited(media.compare.activate(column.id)),
                    tooltip: column.eligible
                        ? column.row.name
                        : "${column.row.name} isn't a candidate in $slot any more. Review and Select are off here.",
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${index + 1}', style: awCaption),
                        const SizedBox(width: 6),
                        Text(column.row.name, style: awCaption),
                        const SizedBox(width: 6),
                        MediaBadges(
                          column.row,
                          unreviewed: true,
                          hidden:
                              !column.eligible || column.row.candidate.hidden,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

final class _Sprite {
  _Sprite(
    this.id,
    this.label,
    SlotFootprint footprint,
    double tile,
    this.pixels, {
    this.failure,
    this.activate,
  }) : bounds = Size(footprint.width * tile, footprint.height * tile);
  final String id;
  final String label;
  final Size bounds;
  final MediaPixels? pixels;
  final String? failure;
  final VoidCallback? activate;

  double get scale {
    final frame = pixels;
    return frame == null
        ? 1
        : math.min(bounds.width / frame.width, bounds.height / frame.height);
  }

  Size get size {
    final frame = pixels;
    if (frame == null) return bounds;
    final factor = scale;
    return Size(frame.width * factor, frame.height * factor);
  }
}

final class _TileGrid extends CustomPainter {
  const _TileGrid(this.tile, this.ground, this.left);
  final double tile;
  final double ground;
  final double left;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = const Color(0x24ffffff)
      ..strokeWidth = 1;
    for (var x = left % tile; x < size.width; x += tile) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    for (var y = ground % tile; y < size.height; y += tile) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
    if (ground >= 0 && ground < size.height) {
      line.color = const Color(0x4dffffff);
      canvas.drawLine(Offset(0, ground), Offset(size.width, ground), line);
    }
  }

  @override
  bool shouldRepaint(_TileGrid old) =>
      tile != old.tile || ground != old.ground || left != old.left;
}

final class _Outline extends CustomPainter {
  const _Outline();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0x14ffffff),
    );
    final edge = Paint()
      ..color = const Color(0xb3ffffff)
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 8) {
      final end = math.min(size.width, x + 5);
      canvas.drawLine(Offset(x, .5), Offset(end, .5), edge);
      canvas.drawLine(
        Offset(x, size.height - .5),
        Offset(end, size.height - .5),
        edge,
      );
    }
    for (var y = 0.0; y < size.height; y += 8) {
      final end = math.min(size.height, y + 5);
      canvas.drawLine(Offset(.5, y), Offset(.5, end), edge);
      canvas.drawLine(
        Offset(size.width - .5, y),
        Offset(size.width - .5, end),
        edge,
      );
    }
  }

  @override
  bool shouldRepaint(_Outline old) => false;
}

final class _Inset extends StatelessWidget {
  const _Inset(this.id, this.pixels);
  final String id;
  final MediaPixels pixels;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    key: ValueKey('game-inset-$id'),
    decoration: BoxDecoration(
      color: const Color(0xcc121315),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const MediaOverlayTag('Detail at 3×'),
          SizedBox(
            width: math.min(144, pixels.width * 3.0),
            height: math.min(108, pixels.height * 3.0),
            child: ClipRect(
              child: OverflowBox(
                maxWidth: double.infinity,
                maxHeight: double.infinity,
                child: MediaImage(
                  pixels,
                  size: Size(pixels.width * 3.0, pixels.height * 3.0),
                  filter: FilterQuality.none,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
