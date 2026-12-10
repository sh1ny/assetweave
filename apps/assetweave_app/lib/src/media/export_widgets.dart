import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:material_ui/material_ui.dart';

import '../controls.dart';
import '../export_workbench.dart';
import '../preferences.dart';
import '../project_panes.dart' show displayTime;
import '../stage.dart';
import '../theme.dart';
import 'media_commands.dart';
import 'media_session.dart';
import 'media_stage.dart';

bool exportNeedsAttention(ExportState? state) =>
    state == ExportState.failed || state == ExportState.blockedModified;

String? exportLabel(ExportWorkbench exports, String id) {
  final status = exports.status(id);
  if (exports.active(id)) {
    final path = status?.path;
    return path == null ? 'Exporting…' : 'Exporting to $path…';
  }
  if (status == null) {
    return exports.summaryFailed ? 'Export summary unavailable' : null;
  }
  final path = status.path;
  final recorded = status.latestAttempt?.recordedAt;
  final time = recorded == null ? null : DateTime.tryParse(recorded);
  return switch (status.state) {
    ExportState.notConnected => 'Not exported: no game project is connected',
    ExportState.pending => 'Export pending${path == null ? '' : ' · $path'}',
    ExportState.inSync =>
      'Exported to $path${time == null ? '' : ' · ${displayTime(time)}'}',
    ExportState.staleCleared => switch (status.latestAttempt?.status) {
      ExportAttemptStatus.removed => 'Exported files removed',
      ExportAttemptStatus.kept => 'Selection cleared · stale files kept',
      _ =>
        status.retainedPaths.isEmpty
            ? 'Nothing selected, nothing exported'
            : 'Selection cleared · stale files kept',
    },
    ExportState.failed =>
      'Not exported${path == null ? '' : ' to $path'}; the selection is saved.',
    ExportState.blockedModified =>
      'Not exported: $path was edited outside AssetWeave',
  };
}

final class ExportFeedback extends StatelessWidget {
  const ExportFeedback(
    this.media,
    this.slot, {
    required this.overwrite,
    super.key,
  });
  final MediaSession media;
  final SlotRecord slot;
  final ValueChanged<ExportBlock> overwrite;

  @override
  Widget build(BuildContext context) {
    final exports = media.exports;
    final id = slot.id;
    final status = exports.status(id);
    final label = exportLabel(exports, id);
    if (label == null) return const SizedBox.shrink();
    final block = exports.active(id) ? null : exports.blocked(id);
    final failed = !exports.active(id) && status?.state == ExportState.failed;
    final error = exports.error(id);
    final canAct =
        media.catalog.available &&
        !media.review.writing &&
        exports.pending == null;
    if (failed || block != null || error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: AwAlert(
          'Export needs attention',
          error ?? label,
          action: block != null
              ? AwButton(
                  key: const ValueKey('export-overwrite'),
                  onPressed: canAct ? () => overwrite(block) : null,
                  child: const Text('Overwrite…'),
                )
              : failed
              ? AwButton(
                  key: const ValueKey('export-retry'),
                  onPressed: canAct ? () => unawaited(exports.retry(id)) : null,
                  child: const Text('Try again'),
                )
              : null,
        ),
      );
    }
    if (media.viewer != null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Text('${media.review.selectionLabel} · $label', style: awCaption),
    );
  }
}

final class SlotExportDetails extends StatelessWidget {
  const SlotExportDetails(this.media, this.slot, {super.key});
  final MediaSession media;
  final SlotRecord slot;

  @override
  Widget build(BuildContext context) {
    final exports = media.exports;
    final id = slot.id;
    final status = exports.status(id);
    final target = status?.target;
    final draft = exports.draft(id);
    final disabled =
        !media.catalog.available ||
        exports.pending != null ||
        exports.active(id) ||
        media.review.writing;
    final path = status?.path;
    final relative = target?.relativePath;
    final prefix = path != null && relative != null && path.endsWith(relative)
        ? path.substring(0, path.length - relative.length)
        : null;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text('Name · ${slot.name}'),
        Text('Asset · ${media.asset?.name ?? '—'}'),
        Text('Candidates · ${media.counts.shown}'),
        Text('Selection · ${media.review.selectionLabel}'),
        const Divider(),
        const Text('Export target', style: awCaption),
        if (target == null)
          Text(
            exports.summaryFailed
                ? 'Export summary unavailable'
                : 'Checking export target…',
            style: awCaption,
          )
        else if (draft == null) ...[
          SelectableText(status?.path ?? target.relativePath, style: awMono),
          Text(
            target.mode == ExportTargetMode.defaultTarget
                ? 'Default for this slot'
                : 'Custom target',
            style: awCaption,
          ),
          Wrap(
            spacing: 8,
            children: [
              AwButton(
                key: const ValueKey('export-target-change'),
                onPressed: disabled ? null : () => exports.editTarget(id),
                child: const Text('Change…'),
              ),
              if (target.mode == ExportTargetMode.custom)
                AwButton(
                  key: const ValueKey('export-target-default'),
                  quiet: true,
                  onPressed: disabled
                      ? null
                      : () =>
                            unawaited(exports.saveTarget(id, useDefault: true)),
                  child: const Text('Use default'),
                ),
            ],
          ),
        ] else ...[
          TextFormField(
            key: const ValueKey('export-target-path'),
            initialValue: draft.path,
            autofocus: true,
            readOnly: disabled || draft.latestRevision != null,
            onChanged: (value) => draft.path = value,
            decoration: InputDecoration(
              labelText: 'Path relative to export root',
              prefixText: prefix,
              errorText: draft.latestRevision == null ? draft.issue : null,
              errorMaxLines: 5,
            ),
          ),
          if (draft.latestRevision case final revision?)
            AwAlert(
              'The target changed while you were editing.',
              'Latest revision $revision${draft.latestPath == null ? '' : ': ${draft.latestPath}'}. Your path is still here.',
              action: Wrap(
                spacing: 8,
                children: [
                  AwButton(
                    onPressed: () => exports.closeEditor(id),
                    child: const Text('Use latest'),
                  ),
                  AwButton(
                    onPressed: () => exports.closeEditor(id, adopt: true),
                    child: const Text('Keep my draft'),
                  ),
                ],
              ),
            )
          else
            Wrap(
              spacing: 8,
              children: [
                AwButton(
                  key: const ValueKey('export-target-save'),
                  primary: true,
                  onPressed: disabled
                      ? null
                      : () => unawaited(exports.saveTarget(id)),
                  child: Text(draft.saving ? 'Saving…' : 'Save target'),
                ),
                AwButton(
                  onPressed: disabled ? null : () => exports.closeEditor(id),
                  child: const Text('Cancel'),
                ),
                AwButton(
                  key: const ValueKey('export-target-default'),
                  quiet: true,
                  onPressed: disabled
                      ? null
                      : () =>
                            unawaited(exports.saveTarget(id, useDefault: true)),
                  child: const Text('Use default'),
                ),
              ],
            ),
        ],
        if (exportLabel(exports, id) case final label?) ...[
          const SizedBox(height: 8),
          Text(label, style: awCaption),
        ],
      ],
    );
  }
}

Future<void> showModifiedExport(
  BuildContext context,
  MediaSession media,
  ExportBlock block,
  StageBackdrop backdrop,
) async {
  final selection = media.review.selection?.selected;
  final slot = media.slot;
  if (selection == null ||
      slot?.id != block.slot ||
      !media.exports.isCurrent(block)) {
    return;
  }
  final viewed = media.viewer;
  bool current() =>
      media.exports.isCurrent(block) &&
      identical(viewed, media.viewer) &&
      media.review.selection?.selected?.candidate.id == selection.candidate.id;
  final consent = await showDialog<String>(
    context: context,
    builder: (_) => _ModifiedExport(
      media,
      block,
      selection.candidate,
      slot!.name,
      backdrop,
      current,
    ),
  );
  if (consent != null && current()) {
    await media.exports.retry(block.slot, block: block, confirmation: consent);
  }
}

final class _ModifiedExport extends StatefulWidget {
  const _ModifiedExport(
    this.media,
    this.block,
    this.selection,
    this.slot,
    this.backdrop,
    this.current,
  );
  final MediaSession media;
  final ExportBlock block;
  final CandidateRecord selection;
  final String slot;
  final StageBackdrop backdrop;
  final bool Function() current;
  @override
  State<_ModifiedExport> createState() => _ModifiedExportState();
}

final class _ModifiedExportState extends State<_ModifiedExport> {
  final _keep = FocusNode(debugLabel: 'Keep the game file');
  ui.Image? _game;
  String? _consent;
  String? _metadata;
  String? _previewPath;
  MediaPixels? _artwork;
  bool _checkingGame = true;
  bool _checkingArtwork = true;
  bool _obsolete = false;

  @override
  void initState() {
    super.initState();
    widget.media.addListener(_changed);
    widget.media.exports.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _keep.requestFocus();
    });
    unawaited(_loadGame());
    unawaited(_loadArtwork());
  }

  void _changed() {
    if (_obsolete || widget.current()) return;
    _obsolete = true;
    _consent = null;
    _game?.dispose();
    _game = null;
    setState(() {});
  }

  Future<void> _loadGame() async {
    final preview = await widget.media.exports.preview(widget.block);
    if (!mounted || _obsolete) return;
    ui.Image? image;
    if (preview != null) image = await _decodeGame(preview.bytes);
    if (!mounted || _obsolete || !widget.current()) {
      image?.dispose();
      return;
    }
    setState(() {
      _checkingGame = false;
      _game = image;
      if (preview != null) {
        _consent = image == null ? null : preview.confirmation;
        _previewPath = preview.path;
        _metadata =
            'Changed ${displayTime(preview.modifiedAt)} · ${preview.byteCount} bytes';
      }
    });
  }

  Future<void> _loadArtwork() async {
    MediaPixels? pixels;
    try {
      final frame = await widget.media.request(
        ReadThumbnail(widget.selection.artifactId, 200, 200),
      );
      pixels = frame.pixels;
    } on Exception {
      // A damaged or unavailable library preview must not grant consent.
    }
    if (!mounted || _obsolete) return;
    setState(() {
      _artwork = pixels;
      _checkingArtwork = false;
    });
  }

  static Future<ui.Image?> _decodeGame(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        if (descriptor.width * descriptor.height > 16 * 1024 * 1024) {
          return null;
        }
        final scale = math.min(
          1.0,
          200 / math.max(descriptor.width, descriptor.height),
        );
        final codec = await descriptor.instantiateCodec(
          targetWidth: math.max(1, (descriptor.width * scale).round()),
          targetHeight: math.max(1, (descriptor.height * scale).round()),
        );
        try {
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } on Exception {
      return null;
    } finally {
      buffer.dispose();
    }
  }

  @override
  void dispose() {
    widget.media.removeListener(_changed);
    widget.media.exports.removeListener(_changed);
    _keep.dispose();
    _game?.dispose();
    super.dispose();
  }

  Widget _preview(
    String key,
    String title,
    String? metadata,
    Widget? image,
    bool checking,
  ) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: StageSurface(
            key: ValueKey(key),
            backdrop: widget.backdrop,
            child: image == null
                ? Center(
                    child: Text(
                      checking ? 'Loading preview…' : 'Preview unavailable',
                      style: awCaption,
                    ),
                  )
                : Padding(padding: const EdgeInsets.all(24), child: image),
          ),
        ),
        const SizedBox(height: 6),
        Text(title),
        if (metadata != null) Text(metadata, style: awCaption),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final selection =
        widget.media.review.candidateName(widget.selection.id) ??
        'Selected artwork';
    final path = _previewPath ?? widget.block.path;
    final filename = path?.split('/').last ?? 'Game file';
    final artwork = _artwork;
    return AlertDialog(
      key: const ValueKey('modified-export-dialog'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: AwPalette.of(context)[AwColor.line]),
      ),
      title: Text('$filename was changed outside AssetWeave'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'You selected $selection for ${widget.slot}, and the selection is saved. The file at $path no longer matches the export, so it was not overwritten.',
              ),
              const SizedBox(height: 12),
              if (_obsolete)
                const Text(
                  'The export changed. Close this dialog and check the current warning.',
                )
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _preview(
                      'export-game-preview',
                      'In the game now',
                      _metadata,
                      _game == null
                          ? null
                          : RawImage(
                              image: _game,
                              fit: BoxFit.contain,
                              filterQuality: FilterQuality.none,
                            ),
                      _checkingGame,
                    ),
                    const SizedBox(width: 16),
                    _preview(
                      'export-selection-preview',
                      selection,
                      'Your selection',
                      artwork == null
                          ? null
                          : FittedBox(
                              child: MediaImage(
                                artwork,
                                size: Size(
                                  artwork.width.toDouble(),
                                  artwork.height.toDouble(),
                                ),
                                filter: FilterQuality.none,
                              ),
                            ),
                      _checkingArtwork,
                    ),
                  ],
                ),
              const SizedBox(height: 12),
              const Text(
                'Keep the file to leave the existing game artwork unchanged.',
                style: awCaption,
              ),
            ],
          ),
        ),
      ),
      actions: [
        AwButton(
          key: const ValueKey('export-keep-file'),
          focusNode: _keep,
          onPressed: () => Navigator.pop(context),
          child: const Text('Keep the game file'),
        ),
        AwButton(
          key: const ValueKey('export-confirm-overwrite'),
          primary: true,
          onPressed: _consent == null || artwork == null || _obsolete
              ? null
              : () {
                  if (widget.current()) Navigator.pop(context, _consent);
                },
          child: Text('Overwrite with $selection'),
        ),
      ],
    );
  }
}
