import 'dart:async';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:material_ui/material_ui.dart';

import '../catalog_session.dart';
import '../preferences.dart';
import '../stage.dart';
import '../theme.dart';
import 'media_stage.dart';
import 'media_thumbnails.dart';
import 'model_picture.dart';

/// What a tile knows about its preview so far.
typedef TileContent = ({
  ArtworkFrame? frame,
  bool loading,
  bool failed,
  String retryHint,
});

/// Loads one tile's preview and passes the result to [builder].
///
/// A sliver grid builds its first tile to measure it, even while no part of
/// the grid is in view. Building a tile must therefore not start a load by
/// itself: nothing is requested until [inView] is true.
final class TilePreview extends StatefulWidget {
  const TilePreview({
    super.key,
    required this.artworkId,
    required this.width,
    required this.height,
    required this.queue,
    required this.busy,
    required this.schedule,
    required this.inView,
    required this.builder,
    this.onDamaged,
    this.onSummary,
  });
  final String artworkId;

  /// The largest preview to ask for, in physical pixels.
  final int width;
  final int height;
  final ThumbnailQueue queue;

  /// Previews that timed out, with the number of attempts. The grid owns it,
  /// so that a tile asks once more when it is shown again and then stops.
  final Map<String, (int, ArtworkFrame)> busy;
  final Schedule schedule;
  final bool inView;
  final Widget Function(BuildContext context, TileContent content) builder;
  final ValueChanged<String>? onDamaged;
  final void Function(String, MemberMedia?)? onSummary;
  @override
  State<TilePreview> createState() => _TilePreviewState();
}

final class _TilePreviewState extends State<TilePreview> {
  static const _attemptLimit = 2;
  ThumbnailTicket? _ticket;
  VoidCallback? _timer;
  ArtworkFrame? _frame;
  bool _loading = false;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(TilePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artworkId != widget.artworkId) {
      oldWidget.onSummary?.call(oldWidget.artworkId, null);
    }
    if (oldWidget.artworkId != widget.artworkId ||
        oldWidget.width != widget.width ||
        oldWidget.height != widget.height ||
        (oldWidget.inView != widget.inView && _frame?.pixels == null)) {
      _load();
    }
  }

  void _load() {
    _ticket?.cancel();
    _ticket = null;
    _timer?.call();
    widget.onSummary?.call(widget.artworkId, null);
    _frame = null;
    _loading = _error = false;
    if (!widget.inView) return;
    final id = widget.artworkId;
    final busy = widget.busy[id];
    if (busy != null && busy.$1 >= _attemptLimit) {
      _frame = busy.$2;
      return;
    }
    final ticket = _ticket = widget.queue.request(
      id,
      widget.width,
      widget.height,
    );
    _timer = widget.schedule(const Duration(seconds: 1), () async {
      if (mounted && identical(ticket, _ticket)) {
        setState(() => _loading = true);
      }
    });
    unawaited(
      ticket.result.then<void>(
        (value) {
          if (!mounted || value == null || !identical(ticket, _ticket)) return;
          _timer?.call();
          if (value.member?.reason == MediaReason.missingOrCorrupt) {
            widget.onDamaged?.call(id);
          }
          if (value.member?.detail == MediaLimit.busy ||
              value.member?.model?['status'] == 'timeout') {
            widget.busy[id] = ((busy?.$1 ?? 0) + 1, value);
          } else {
            widget.busy.remove(id);
          }
          widget.onSummary?.call(id, value.member);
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
    widget.onSummary?.call(widget.artworkId, null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, (
    frame: _frame,
    loading: _loading,
    failed: _error,
    retryHint: (widget.busy[widget.artworkId]?.$1 ?? 0) >= _attemptLimit
        ? 'Open to try again'
        : 'Retries when shown again',
  ));
}

/// Draws a tile's picture on the backdrop, or the reason it cannot be shown.
final class TilePicture extends StatelessWidget {
  const TilePicture(
    this.content, {
    super.key,
    required this.backdrop,
    required this.limit,
    this.filesTag,
    this.modelHint,
    this.godot = false,
    this.artwork = false,
    this.small = false,
    this.over = const [],
  });
  final TileContent content;
  final StageBackdrop backdrop;

  /// The room for the picture, in logical pixels.
  final Size limit;

  /// Labels artwork made of several files.
  final String? filesTag;
  final String? modelHint;
  final bool godot, artwork, small;

  /// Drawn over the picture and under the tags.
  final List<Widget> over;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final pixels = content.frame?.pixels;
    final member = content.frame?.member;
    final damaged = member?.reason == MediaReason.missingOrCorrupt;
    final model = ModelView.of(member, modelHint, godot: godot);
    if (pixels == null && model != null && !content.failed) {
      return Stack(
        fit: StackFit.expand,
        children: [
          ModelPicture(
            model,
            small: small,
            artwork: artwork,
            loading: content.loading,
            retryHint: content.retryHint,
          ),
          ...over,
        ],
      );
    }
    final frames = member?.frameCount ?? 0;
    final size = member?.width == null
        ? Size.zero
        : Size(member!.width!.toDouble(), member.height!.toDouble());
    final factor = fitMedia(size, limit);
    final tag =
        filesTag ??
        (damaged
            ? modelHint?.toUpperCase()
            : frames > 1
            ? 'GIF · $frames frames'
            : null);
    return StageSurface(
      backdrop: backdrop,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (pixels != null)
            MediaCenter(
              child: MediaImage(
                pixels,
                size: size * factor,
                filter: mediaFilter(factor),
              ),
            ),
          if (member?.reason != null || content.failed)
            ColoredBox(
              color: damaged
                  ? mediaWarningFill(context)
                  : palette[AwColor.raised],
              child: Center(
                child: Padding(
                  padding: EdgeInsets.only(
                    left: small ? 0 : 6,
                    right: small ? 0 : 6,
                    top: small && limit.height >= 72 ? 24 : 0,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        content.failed
                            ? 'Preview unavailable'
                            : previewLabel(member!),
                        maxLines: small && limit.height >= 72 ? 3 : 2,
                        textAlign: TextAlign.center,
                        style: awCaption.copyWith(
                          color: damaged
                              ? mediaWarningInk(context)
                              : palette[AwColor.text],
                        ),
                      ),
                      if ((!small && member != null
                              ? previewDetail(member, content.retryHint)
                              : null)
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
          ...over,
          if (tag != null && (!small || filesTag != null))
            Positioned(top: 6, right: 6, child: MediaOverlayTag(tag)),
          if (!small && content.loading)
            const Positioned(
              bottom: 6,
              left: 6,
              child: MediaOverlayTag('Loading…'),
            ),
        ],
      ),
    );
  }
}
