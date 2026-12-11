import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controls.dart';
import '../core_host.dart';
import '../theme.dart';
import 'game_reference_picker.dart';
import 'media_commands.dart';
import 'media_session.dart';
import 'media_stage.dart' show mediaWarningInk;
import 'media_thumbnails.dart';

final class GameSizeChangeButton extends StatefulWidget {
  const GameSizeChangeButton(this.media, {super.key});
  final MediaSession media;

  @override
  State<GameSizeChangeButton> createState() => _GameSizeChangeButtonState();
}

final class _GameSizeChangeButtonState extends State<GameSizeChangeButton> {
  final _focus = FocusNode(debugLabel: 'Change game size');
  bool _open = false;

  Future<void> _show() async {
    final snapshot = widget.media.gameSize.snapshot;
    final render = context.findRenderObject();
    if (_open ||
        snapshot == null ||
        widget.media.gameSize.failed ||
        render is! RenderBox) {
      return;
    }
    final anchor = render.localToGlobal(Offset.zero) & render.size;
    _open = true;
    try {
      await showGeneralDialog<void>(
        context: context,
        barrierColor: Colors.transparent,
        transitionDuration: Duration.zero,
        pageBuilder: (context, _, _) =>
            _GameSizePopover(widget.media, snapshot, anchor),
      );
    } finally {
      _open = false;
      if (mounted) _focus.requestFocus();
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AwButton(
    key: const ValueKey('game-size-change'),
    focusNode: _focus,
    quiet: true,
    onPressed: () => unawaited(_show()),
    child: const Text('Change…'),
  );
}

final class _GameSizePopover extends StatefulWidget {
  const _GameSizePopover(this.media, this.opened, this.anchor);
  final MediaSession media;
  final GameSizeSnapshot opened;
  final Rect anchor;

  @override
  State<_GameSizePopover> createState() => _GameSizePopoverState();
}

final class _GameSizePopoverState extends State<_GameSizePopover> {
  final _tileFocus = FocusNode(debugLabel: 'Tile size');
  final _referenceFocus = FocusNode(debugLabel: 'Show next to');
  final _saveFocus = FocusNode(debugLabel: 'Save game size');
  final _referenceKey = GlobalKey();
  final _layer = LayerLink();
  late final _tile = TextEditingController(
    text: '${widget.opened.settings.tileSize}',
  );
  late final _thumbs = ThumbnailQueue(
    (id, width, height) =>
        widget.media.request(ReadThumbnail(id, width, height)),
  );
  late GameSizeSettings _base = widget.opened.settings;
  late GameReferenceSlot? _choice = widget.opened.reference;
  late String? _unavailable = widget.opened.unavailableReferenceLabel;
  late GameSizeSnapshot _latest = widget.opened;
  String? _error;
  bool _conflict = false;
  bool _saving = false;
  bool _list = false;
  bool _above = false;
  double _listHeight = 372;

  String get _game => _latest.gameName;

  @override
  void initState() {
    super.initState();
    widget.media.addListener(_scopeChanged);
  }

  @override
  void dispose() {
    widget.media.removeListener(_scopeChanged);
    _tile.dispose();
    _tileFocus.dispose();
    _referenceFocus.dispose();
    _saveFocus.dispose();
    _thumbs.dispose();
    super.dispose();
  }

  void _scopeChanged() {
    final live = widget.media.gameSize.snapshot;
    if (widget.media.gameSize.active &&
        live?.settings.gameLinkId == _base.gameLinkId &&
        live?.footprint.slotId == widget.opened.footprint.slotId) {
      if (!identical(live, _latest)) setState(() => _latest = live!);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      });
    }
  }

  void _openList() {
    if (_list || _saving) return;
    final field = _referenceKey.currentContext?.findRenderObject();
    if (field is! RenderBox) return;
    final where = field.localToGlobal(Offset.zero);
    final below =
        MediaQuery.sizeOf(context).height - where.dy - field.size.height - 8;
    final above = where.dy - 8;
    setState(() {
      _list = true;
      _above = below < 372 && above > below;
      _listHeight = math.min(372.0, _above ? above : below);
    });
  }

  void _closeList(bool toSave) {
    setState(() => _list = false);
    (toSave ? _saveFocus : _referenceFocus).requestFocus();
  }

  void _pick(GameReferenceSlot? choice) {
    _choice = choice;
    _unavailable = null;
    _closeList(false);
  }

  void _cancel() {
    if (_list) {
      _closeList(false);
    } else if (!_saving) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _save() async {
    if (_conflict || _saving || widget.media.gameSize.failed) return;
    final size = int.tryParse(_tile.text.trim(), radix: 10);
    if (size == null ||
        size < GameSizeSettings.minTileSize ||
        size > GameSizeSettings.maxTileSize) {
      setState(() => _error = 'Use a tile size from 8 to 256 px.');
      _tileFocus.requestFocus();
      return;
    }
    if (_list) _closeList(true);
    setState(() => _saving = true);
    try {
      await widget.media.gameSize.saveSettings(_base, size, _choice);
      if (mounted) Navigator.of(context).pop();
    } on AssetWeaveError catch (error) {
      if (mounted) {
        _conflict = error.code == AssetWeaveErrorCode.conflict;
        _error = _conflict
            ? 'The game size settings changed. Nothing was saved.'
            : error.message;
      }
    } on CoreBusy {
      _error = 'The library is busy; nothing was saved.';
    } on CoreHostLost {
      _error = 'Check the latest game size settings before saving again.';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _resolve({required bool keepDraft}) {
    setState(() {
      _base = _latest.settings;
      if (!keepDraft) {
        _tile.text = '${_base.tileSize}';
        _choice = _latest.reference;
        _unavailable = _latest.unavailableReferenceLabel;
      }
      _conflict = false;
      _error = null;
    });
    _tileFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final view = MediaQuery.sizeOf(context);
    final left = (widget.anchor.right - 320)
        .clamp(8.0, math.max(8.0, view.width - 328))
        .toDouble();
    final top = math.min(
      widget.anchor.bottom + 5.0,
      math.max(8.0, view.height - 348),
    );
    final label = _choice?.label ?? 'None';
    final hint = switch (_choice) {
      _ when _unavailable != null =>
        '$_unavailable is no longer in $_game, so no reference shows. Pick another slot or keep None.',
      final choice? when choice.artworkId == null =>
        'Nothing is selected in ${choice.slotName} yet, so only its footprint shows.',
      _ => 'Its selected sprite stands beside each candidate.',
    };
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _cancel,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () =>
            unawaited(_save()),
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _cancel,
            ),
          ),
          Positioned(
            left: left,
            top: top,
            width: 320,
            child: Semantics(
              key: const ValueKey('game-size-popover'),
              role: SemanticsRole.form,
              label: 'Game size for $_game',
              child: Material(
                color: palette[AwColor.raised],
                elevation: 8,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(7),
                  side: BorderSide(color: palette[AwColor.line]),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: view.height - top - 8),
                  child: SingleChildScrollView(
                    primary: false,
                    padding: const EdgeInsets.all(16),
                    child: FocusTraversalGroup(
                      policy: WidgetOrderTraversalPolicy(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Game size for $_game',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Tile size on a 1920 × 1080 screen',
                                  style: awCaption,
                                ),
                              ),
                              SizedBox(
                                width: 50,
                                height: 35,
                                child: Semantics(
                                  label: 'Tile size on a 1920 by 1080 screen, pixels',
                                  child: TextField(
                                    key: const ValueKey('game-tile-size'),
                                    autofocus: true,
                                    focusNode: _tileFocus,
                                    controller: _tile,
                                    keyboardType: TextInputType.number,
                                    readOnly: _saving,
                                    textAlign: TextAlign.center,
                                    onChanged: (_) {
                                      if (!_conflict && _error != null) {
                                        setState(() => _error = null);
                                      }
                                    },
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      border: OutlineInputBorder(),
                                      contentPadding: EdgeInsets.symmetric(
                                        vertical: 7,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              const Text('px', style: awCaption),
                            ],
                          ),
                          Text(
                            _game == 'Darksail'
                                ? "Darksail's tiles are about 37–57 px at 1080p."
                                : "Use the game's tile size at 1080p.",
                            style: awCaption.copyWith(
                              color: palette[AwColor.muted],
                            ),
                          ),
                          Divider(height: 18, color: palette[AwColor.line]),
                          const Text('Show next to', style: awCaption),
                          const SizedBox(height: 4),
                          CompositedTransformTarget(
                            key: _referenceKey,
                            link: _layer,
                            child: CallbackShortcuts(
                              bindings: {
                                const SingleActivator(
                                  LogicalKeyboardKey.arrowDown,
                                  alt: true,
                                ): _openList,
                              },
                              child: Semantics(
                                expanded: _list,
                                hint: hint,
                                child: AwButton(
                                  key: const ValueKey('reference-field'),
                                  label: 'Show next to: $label',
                                  focusNode: _referenceFocus,
                                  size: 36,
                                  onPressed: _saving ? null : _openList,
                                  child: Row(
                                    children: [
                                      ReferenceThumbnail(
                                        _choice,
                                        _thumbs,
                                        size: 26,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: awCaption.copyWith(
                                            color:
                                                palette[_choice == null
                                                    ? AwColor.muted
                                                    : AwColor.text],
                                          ),
                                        ),
                                      ),
                                      const Icon(Icons.expand_more, size: 16),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Semantics(
                              liveRegion: _unavailable != null,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (_unavailable != null) ...[
                                    Icon(
                                      Icons.warning_amber_outlined,
                                      size: 15,
                                      color: mediaWarningInk(context),
                                    ),
                                    const SizedBox(width: 5),
                                  ],
                                  Expanded(
                                    child: Text(
                                      hint,
                                      style: awCaption.copyWith(
                                        color: _unavailable == null
                                            ? palette[AwColor.muted]
                                            : mediaWarningInk(context),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_error case final error?) ...[
                            const SizedBox(height: 6),
                            Semantics(
                              liveRegion: true,
                              child: Text(error, style: awCaption),
                            ),
                            if (_conflict) ...[
                              AwButton(
                                key: const ValueKey('game-size-use-latest'),
                                quiet: true,
                                onPressed: () => _resolve(keepDraft: false),
                                child: const Text('Use latest revision'),
                              ),
                              AwButton(
                                key: const ValueKey('game-size-adopt'),
                                onPressed: () => _resolve(keepDraft: true),
                                child: Text(
                                  'Adopt revision ${_latest.settings.revision} as base, keep my draft',
                                  style: awCaption,
                                ),
                              ),
                            ],
                          ],
                          Divider(height: 18, color: palette[AwColor.line]),
                          Text(
                            'Saved for $_game, so every asset uses these.',
                            style: awCaption.copyWith(
                              color: palette[AwColor.muted],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              AwButton(
                                key: const ValueKey('game-size-save'),
                                focusNode: _saveFocus,
                                primary: true,
                                onPressed: _saving || _conflict
                                    ? null
                                    : () => unawaited(_save()),
                                child: const Text('Save'),
                              ),
                              const SizedBox(width: 8),
                              AwButton(
                                key: const ValueKey('game-size-cancel'),
                                onPressed: _saving ? null : _cancel,
                                child: const Text('Cancel'),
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
          if (_list) ...[
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _closeList(true),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              child: CompositedTransformFollower(
                link: _layer,
                showWhenUnlinked: false,
                targetAnchor: _above ? Alignment.topLeft : Alignment.bottomLeft,
                followerAnchor: _above
                    ? Alignment.bottomLeft
                    : Alignment.topLeft,
                offset: Offset(0, _above ? -4 : 4),
                child: GameReferencePicker(
                  media: widget.media,
                  snapshot: _latest,
                  choice: _choice,
                  queue: _thumbs,
                  maxHeight: _listHeight,
                  pick: _pick,
                  dismiss: _closeList,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
