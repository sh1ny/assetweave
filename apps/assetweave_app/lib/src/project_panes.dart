import 'package:assetweave_core/assetweave_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'capture_workbench.dart';
import 'controls.dart';
import 'media/decision_history_widgets.dart';
import 'media/media_commands.dart';
import 'media/media_session.dart';
import 'media/media_stage.dart';
import 'media/media_thumbnails.dart';
import 'media/model_picture.dart';
import 'media/stage_widgets.dart';
import 'preferences.dart';
import 'stage.dart';
import 'theme.dart';

final _day = DateFormat('d MMM yyyy', 'en_US');
final _clock = DateFormat('HH:mm', 'en_US');
String displayDay(String timestamp) =>
    _day.format(DateTime.parse(timestamp).toLocal());
String displayTime(DateTime time) => _clock.format(time.toLocal());

final class PaneHead extends StatelessWidget {
  const PaneHead(this.title, {super.key, this.count, this.action});
  final String title;
  final int? count;
  final Widget? action;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: Padding(
      padding: const EdgeInsets.only(left: 16, right: 8),
      child: Row(
        children: [
          Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleSmall),
          ),
          if (count case final value?) ...[
            const SizedBox(width: 6),
            Text(
              '$value',
              style: awCaption.copyWith(
                color: AwPalette.of(context)[AwColor.subtle],
              ),
            ),
          ],
          const Spacer(),
          ?action,
        ],
      ),
    ),
  );
}

final class ProjectDetail extends StatefulWidget {
  const ProjectDetail({
    super.key,
    required this.project,
    required this.capture,
    required this.backdrop,
    required this.newAsset,
    required this.openAsset,
    this.headingFocus,
  });
  final ProjectRecord project;
  final CaptureWorkbench capture;
  final StageBackdrop backdrop;
  final VoidCallback newAsset;
  final ValueChanged<AssetRecord> openAsset;
  final FocusNode? headingFocus;

  @override
  State<ProjectDetail> createState() => _ProjectDetailState();
}

final class _ProjectDetailState extends State<ProjectDetail> {
  late final _previews = overviewThumbnails(widget.capture);
  int _previewLimit = -1;

  @override
  void dispose() {
    _previews.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final previews = ((box.maxWidth - 420) / 46).floor().clamp(0, 24);
      if (previews != _previewLimit) {
        _previewLimit = previews;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _previewLimit == previews) {
            widget.capture.previewLimit(previews);
          }
        });
      }
      final p = widget.project;
      final capture = widget.capture;
      final rows = capture.assets;
      final overview = capture.projectOverview;
      final empty =
          rows.isEmpty && !capture.viewLoading && capture.loadError == null;
      final add = AwButton(
        key: const ValueKey('overview-new-asset'),
        primary: empty,
        onPressed: widget.newAsset,
        child: const Text('+ New asset'),
      );
      return CustomScrollView(
        key: ValueKey('project-content-${p.id}'),
        scrollCacheExtent: const ScrollCacheExtent.pixels(0),
        slivers: [
          SliverToBoxAdapter(
            child: OverviewHead(
              p.name,
              'Created ${displayDay(p.createdAt)} · Revision ${p.revision}'
              '${overview == null ? '' : ' · ${overview.assetCount} ${overview.assetCount == 1 ? 'asset' : 'assets'}'}',
              p.notes,
              action: empty ? null : add,
              headingFocus: widget.headingFocus,
            ),
          ),
          if (capture.loadError case final error?)
            SliverToBoxAdapter(
              child: OverviewFailure(
                "Couldn't load the assets in ${p.name}.",
                error,
                capture.refresh,
              ),
            )
          else if (capture.viewLoading && rows.isEmpty)
            const SliverToBoxAdapter(child: OverviewLoading())
          else if (empty)
            SliverToBoxAdapter(
              child: OverviewEmpty(
                'No assets in ${p.name} yet',
                'An asset is one thing in your game, such as a character, a prop or an icon. Give it a slot for each place it is used, then capture candidates into the slots and pick one. Agents connected to this library can create assets too.',
                add,
              ),
            ),
          if (rows.isNotEmpty) ...[
            const SliverToBoxAdapter(child: OverviewSection('Assets')),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              sliver: SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final asset = rows[index];
                  final summary = overview?.assets[asset.id];
                  return OverviewRow(
                    key: ValueKey('overview-row-${asset.id}'),
                    name: asset.name,
                    stage: asset.stage,
                    details: summary == null
                        ? (capture.overviewFailed
                              ? 'Summary unavailable'
                              : 'Loading summary…')
                        : summary.slotCount == 0
                        ? 'No slots yet'
                        : '${summary.slotCount} ${summary.slotCount == 1 ? 'slot' : 'slots'} · ${summary.selectedCount} selected',
                    export: switch (capture.exports.asset(asset.id)) {
                      final result? =>
                        '${result.exportedCount} exported'
                            '${result.attentionCount == 0 ? '' : ' · ${result.attentionCount} need attention'}',
                      null =>
                        capture.exports.summaryFailed
                            ? 'Export summary unavailable'
                            : null,
                    },
                    preview: OverviewThumbnail(
                      summary?.firstSelectedArtworkId ??
                          summary?.newestUnselectedArtworkId,
                      _previews,
                      widget.backdrop,
                      selected: summary?.newestUnselectedArtworkId == null,
                      model: summary?.model ?? false,
                    ),
                    trailing: summary == null || previews == 0
                        ? null
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final item in summary.previews.take(
                                previews,
                              ))
                                Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: OverviewThumbnail(
                                    item.artworkId,
                                    _previews,
                                    widget.backdrop,
                                    size: 40,
                                    model: item.model,
                                  ),
                                ),
                            ],
                          ),
                    onOpen: () => widget.openAsset(asset),
                  );
                },
              ),
            ),
            if (capture.overviewFailed)
              SliverToBoxAdapter(
                child: OverviewFailure(
                  'Summary unavailable',
                  'The assets are still available.',
                  capture.refresh,
                ),
              ),
            if (capture.hasMoreAssets)
              SliverToBoxAdapter(
                child: Center(
                  child: AwButton(
                    onPressed: capture.loadMoreAssets,
                    child: const Text('Load more assets'),
                  ),
                ),
              ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      );
    },
  );
}

final class OverviewHead extends StatelessWidget {
  const OverviewHead(
    this.name,
    this.details,
    this.notes, {
    super.key,
    this.action,
    this.headingFocus,
  });
  final String name;
  final String details;
  final String notes;
  final Widget? action;
  final FocusNode? headingFocus;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    final palette = AwPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Focus(
                      focusNode: headingFocus,
                      canRequestFocus: headingFocus != null,
                      skipTraversal: true,
                      child: Semantics(
                        header: true,
                        child: Text(name, style: type.headlineSmall),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      details,
                      style: awCaption.copyWith(color: palette[AwColor.muted]),
                    ),
                  ],
                ),
              ),
              if (action case final button?) ...[
                const SizedBox(width: 8),
                button,
              ],
            ],
          ),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            SelectableText(
              notes,
              style: type.bodyMedium!.copyWith(color: palette[AwColor.muted]),
            ),
          ],
        ],
      ),
    );
  }
}

final class OverviewSection extends StatelessWidget {
  const OverviewSection(this.label, {super.key, this.action});
  final String label;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(label, style: Theme.of(context).textTheme.titleSmall),
          ),
        ),
        ?action,
      ],
    ),
  );
}

final class OverviewFailure extends StatelessWidget {
  const OverviewFailure(this.title, this.message, this.retry, {super.key});
  final String title;
  final String message;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('catalog-load-failure'),
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
    child: AwAlert(
      title,
      message,
      action: AwButton(onPressed: retry, child: const Text('Try again')),
    ),
  );
}

final class OverviewLoading extends StatelessWidget {
  const OverviewLoading({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    key: const ValueKey('catalog-loading'),
    label: 'Loading',
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          for (var index = 0; index < 3; index++)
            Container(
              height: 68,
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: AwPalette.of(context)[AwColor.raised],
                borderRadius: BorderRadius.circular(8),
              ),
            ),
        ],
      ),
    ),
  );
}

final class OverviewEmpty extends StatelessWidget {
  const OverviewEmpty(this.title, this.message, this.action, {super.key});
  final String title;
  final String message;
  final Widget action;
  @override
  Widget build(BuildContext context) => Align(
    key: const ValueKey('catalog-empty'),
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
        child: Column(
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: AwPalette.of(context)[AwColor.muted]),
            ),
            const SizedBox(height: 16),
            action,
          ],
        ),
      ),
    ),
  );
}

/// One asset or slot of an overview. A [preview] of artwork nobody selected
/// always comes with the words that say so.
final class OverviewRow extends StatelessWidget {
  const OverviewRow({
    super.key,
    required this.name,
    required this.details,
    required this.preview,
    required this.onOpen,
    this.stage,
    this.trailing,
    this.export,
    this.newestName,
  });
  final String name;
  final String details;
  final OverviewThumbnail preview;
  final VoidCallback onOpen;
  final String? stage;
  final Widget? trailing;
  final String? export;

  /// Names the artwork in a [preview] that is not selected.
  final String? newestName;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: palette[AwColor.surface],
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: palette[AwColor.line]),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                preview,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            name,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          if (stage case final value?)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: palette[AwColor.controlLine],
                                ),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                child: Text(value, style: awCaption),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text.rich(
                        TextSpan(
                          text: details,
                          children: [
                            if (!preview.selected) ...[
                              const TextSpan(text: ' · '),
                              TextSpan(
                                text: 'Showing newest, not selected',
                                style: TextStyle(
                                  color: palette[AwColor.text],
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (newestName case final value?)
                                TextSpan(text: ': $value'),
                            ],
                          ],
                        ),
                        style: awCaption.copyWith(
                          color: palette[AwColor.muted],
                        ),
                      ),
                      if (export case final value?)
                        Text(
                          value,
                          style: awCaption.copyWith(
                            color: palette[AwColor.muted],
                          ),
                        ),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

ThumbnailQueue overviewThumbnails(CaptureWorkbench capture) => ThumbnailQueue(
  (id, w, h) => capture.catalog.withHost(
    (host) => host.media(ReadThumbnail(id, w, h, inspectModels: true)),
  ),
);

final class OverviewThumbnail extends StatefulWidget {
  const OverviewThumbnail(
    this.artworkId,
    this.queue,
    this.backdrop, {
    super.key,
    this.size = 56,
    this.model = false,
    this.selected = true,
  });
  final String? artworkId;
  final bool model;
  final ThumbnailQueue queue;
  final StageBackdrop backdrop;
  final double size;
  final bool selected;
  @override
  State<OverviewThumbnail> createState() => _OverviewThumbnailState();
}

final class _OverviewThumbnailState extends State<OverviewThumbnail> {
  ThumbnailTicket? _ticket;
  @override
  void initState() {
    super.initState();
    _request();
  }

  @override
  void didUpdateWidget(OverviewThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artworkId != widget.artworkId ||
        oldWidget.size != widget.size) {
      _request();
    }
  }

  void _request() {
    _ticket?.cancel();
    final id = widget.artworkId;
    final edge = widget.size.toInt() - 8;
    _ticket = id == null || widget.model
        ? null
        : widget.queue.request(id, edge, edge);
  }

  @override
  void dispose() {
    _ticket?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: widget.size,
      child: widget.artworkId == null
          ? DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: AwPalette.of(context)[AwColor.controlLine],
                ),
              ),
              child: Icon(
                Icons.image_outlined,
                size: 14,
                color: AwPalette.of(context)[AwColor.muted],
              ),
            )
          : widget.selected
          ? _picture(6)
          : DashedFrame(
              radius: 6,
              color: AwPalette.of(context)[AwColor.controlLine],
              strokeWidth: 1.5,
              dash: 4,
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: _picture(3),
              ),
            ),
    ),
  );

  Widget _picture(double radius) => widget.model
      ? ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: const ModelPicture.row(),
        )
      : FutureBuilder<ArtworkFrame?>(
          key: ValueKey(widget.artworkId),
          future: _ticket?.result,
          builder: (context, data) {
            final pixels = data.data?.pixels;
            if (pixels == null) {
              return data.connectionState == ConnectionState.done
                  ? const Center(
                      child: Icon(Icons.image_not_supported_outlined, size: 14),
                    )
                  : const SizedBox.shrink();
            }
            final image = Size(
              pixels.width.toDouble(),
              pixels.height.toDouble(),
            );
            final scale = fitMedia(image, Size.square(widget.size - 8));
            return ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: StageSurface(
                backdrop: widget.backdrop,
                child: MediaCenter(
                  child: MediaImage(
                    pixels,
                    size: image * scale,
                    filter: mediaFilter(scale),
                  ),
                ),
              ),
            );
          },
        );
}

final class InspectorPane extends StatelessWidget {
  const InspectorPane({
    super.key,
    required this.project,
    required this.backdrop,
    required this.chooseBackdrop,
    this.asset,
    this.count,
    this.close,
    this.add,
    this.editNotes,
    this.stage,
  });
  final ProjectRecord? project;
  final AssetRecord? asset;
  final int? count;
  final StageBackdrop backdrop;
  final ValueChanged<StageBackdrop> chooseBackdrop;
  final VoidCallback? close;
  final VoidCallback? add;
  final VoidCallback? editNotes;
  final AssetStageSession? stage;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final p = project;
    final a = asset;
    final noun = a == null ? 'asset' : 'slot';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaneHead(
          a != null
              ? 'Asset'
              : p != null
              ? 'Project'
              : 'Inspector',
          action: close == null
              ? null
              : AwButton(
                  label: 'Close inspector',
                  icon: true,
                  onPressed: close,
                  child: const Icon(Icons.close),
                ),
        ),
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverList.list(
                  children: [
                    if (p != null) ...[
                      Text(
                        a?.name ?? p.name,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        'Revision ${a?.revision ?? p.revision}',
                        style: awCaption,
                      ),
                      if (a != null && stage?.asset?.id == a.id) ...[
                        const Divider(height: 24),
                        AssetStageControls(stage!),
                      ],
                      if (count case final value?)
                        Text(
                          '$value $noun${value == 1 ? '' : 's'}',
                          style: awCaption,
                        ),
                      if (add != null) ...[
                        const Divider(height: 24),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: AwButton(
                            onPressed: add,
                            child: Text('New $noun…'),
                          ),
                        ),
                      ],
                      const Divider(height: 24),
                      Text(
                        'Notes',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        (a?.notes ?? p.notes).isEmpty
                            ? 'No notes.'
                            : a?.notes ?? p.notes,
                      ),
                      if (editNotes != null) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: AwButton(
                            onPressed: editNotes,
                            child: const Text('Edit notes'),
                          ),
                        ),
                      ],
                      if (stage?.history != null) ...[
                        const Divider(height: 24),
                        const Text('Stage history', style: awCaption),
                      ],
                    ] else ...[
                      Text(
                        'Select a project to see its details.',
                        style: TextStyle(color: palette[AwColor.subtle]),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Stage backdrop',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final choice in StageBackdrop.values)
                            AwButton(
                              label: choice.label,
                              toggled: choice == backdrop,
                              icon: true,
                              onPressed: () => chooseBackdrop(choice),
                              child: SizedBox.square(
                                dimension: 32,
                                child: StageSurface(backdrop: choice),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ExcludeSemantics(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: SizedBox(
                            height: 112,
                            child: StageSurface(
                              key: const ValueKey('inspector-stage'),
                              backdrop: backdrop,
                              child: const Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  StageSprite(PreviewSprite.crate, size: 80),
                                  StageSprite(PreviewSprite.gear, size: 80),
                                  StageSprite(PreviewSprite.drop, size: 80),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (stage?.history case final history?)
                for (final section in decisionHistorySlivers(
                  history: history,
                  tinted: const {},
                ))
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: section,
                  ),
            ],
          ),
        ),
      ],
    );
  }
}
