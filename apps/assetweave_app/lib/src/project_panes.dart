import 'dart:math' as math;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'preferences.dart';
import 'stage.dart';
import 'theme.dart';

final _day = DateFormat('d MMM yyyy', 'en_US');
final _clock = DateFormat('HH:mm', 'en_US');
String displayDay(String timestamp) =>
    _day.format(DateTime.parse(timestamp).toLocal());
String displayTime(DateTime time) => _clock.format(time.toLocal());
String _dateTime(String timestamp) =>
    '${displayDay(timestamp)}, ${displayTime(DateTime.parse(timestamp))}';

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

final class MilestoneTag extends StatelessWidget {
  const MilestoneTag(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette[AwColor.raised],
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            height: 14 / 11,
            color: palette[AwColor.muted],
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

final class ProjectDetail extends StatelessWidget {
  const ProjectDetail({
    super.key,
    required this.project,
    required this.backdrop,
    this.headingFocus,
  });
  final ProjectRecord project;
  final StageBackdrop backdrop;
  final FocusNode? headingFocus;

  @override
  Widget build(BuildContext context) {
    final p = project;
    final palette = AwPalette.of(context);
    final type = Theme.of(context).textTheme;
    return SingleChildScrollView(
      key: ValueKey(p.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Focus(
                  focusNode: headingFocus,
                  canRequestFocus: headingFocus != null,
                  skipTraversal: true,
                  child: Semantics(
                    header: true,
                    child: Text(p.name, style: type.headlineSmall),
                  ),
                ),
                const SizedBox(height: 4),
                DefaultTextStyle(
                  style: type.bodySmall!.copyWith(
                    color: palette[AwColor.subtle],
                  ),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Text('Created ${displayDay(p.createdAt)}'),
                      Text('Updated ${_dateTime(p.updatedAt)}'),
                      Text('Revision ${p.revision}'),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: p.notes.isEmpty
                      ? Text(
                          'No notes.',
                          style: TextStyle(
                            fontStyle: FontStyle.italic,
                            color: palette[AwColor.subtle],
                          ),
                        )
                      : SelectableText(
                          p.notes,
                          style: TextStyle(color: palette[AwColor.muted]),
                        ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: palette[AwColor.line]),
          _ViewerBar(),
          Divider(height: 1, color: palette[AwColor.line]),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                _FutureArea(
                  'Slot candidate grid',
                  'M3',
                  'Candidates for the chosen slot, with review and selection badges. Thumbnails sit on the stage backdrop so transparent pixels read correctly.',
                  icon: Icons.crop_square,
                  child: _CandidateSamples(backdrop),
                ),
                const SizedBox(height: 16),
                const _FutureArea(
                  'Review workspace and filmstrip',
                  'M4',
                  'Opens over this pane: viewer, side-by-side compare of 2–4 candidates, the game-size view, and Select, which exports the file into the Godot project.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

final class _ViewerBar extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    Widget segment(List<String> labels) => DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: palette[AwColor.placeholderLine]),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var index = 0; index < labels.length; index++) ...[
            if (index != 0)
              Container(
                width: 1,
                height: 28,
                color: palette[AwColor.placeholderLine],
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Text(
                labels[index],
                style: TextStyle(color: palette[AwColor.disabledInk]),
              ),
            ),
          ],
        ],
      ),
    );
    return ExcludeSemantics(
      child: SizedBox(
        height: 44,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              segment(['Fit', '1:1', 'Game size']),
              const SizedBox(width: 16),
              segment(['Compare']),
              const Spacer(),
              const MilestoneTag('Viewer controls · M3–M4'),
            ],
          ),
        ),
      ),
    );
  }
}

final class _FutureArea extends StatelessWidget {
  const _FutureArea(
    this.title,
    this.milestone,
    this.description, {
    this.icon,
    this.child,
  });
  final String title;
  final String milestone;
  final String description;
  final IconData? icon;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final type = Theme.of(context).textTheme;
    return DashedFrame(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (icon case final glyph?) ...[
                  Icon(glyph, color: palette[AwColor.muted], size: 16),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    title,
                    style: type.labelLarge!.copyWith(
                      color: palette[AwColor.muted],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                MilestoneTag(milestone),
              ],
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Text(
                  description,
                  style: type.bodySmall!.copyWith(
                    color: palette[AwColor.subtle],
                  ),
                ),
              ),
            ),
            if (child case final samples?) ...[
              const SizedBox(height: 16),
              samples,
            ],
          ],
        ),
      ),
    );
  }
}

final class _CandidateSamples extends StatelessWidget {
  const _CandidateSamples(this.backdrop);
  final StageBackdrop backdrop;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    const badges = [
      ('Unreviewed', AwColor.unreviewedFill, AwColor.unreviewedInk),
      ('Approved · Selected', AwColor.approvedFill, AwColor.approvedInk),
      ('Undecided', AwColor.undecidedFill, AwColor.undecidedInk),
      ('Rejected', AwColor.rejectedFill, AwColor.rejectedInk),
    ];
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = math.max(
            1,
            ((constraints.maxWidth + 12) / 144).floor(),
          );
          final size = (constraints.maxWidth - 12 * (columns - 1)) / columns;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (var index = 0; index < badges.length; index++)
                SizedBox.square(
                  dimension: size,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: StageSurface(
                      backdrop: backdrop,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Center(
                            child: StageSprite(
                              PreviewSprite.values[index],
                              size: size * .64,
                            ),
                          ),
                          Positioned(
                            left: 6,
                            bottom: 6,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: palette[badges[index].$2],
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                child: Text(
                                  badges[index].$1,
                                  style: TextStyle(
                                    fontSize: 11,
                                    height: 14 / 11,
                                    color: palette[badges[index].$3],
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

final class InspectorPane extends StatelessWidget {
  const InspectorPane({
    super.key,
    required this.project,
    required this.backdrop,
    required this.chooseBackdrop,
    this.close,
  });
  final ProjectRecord? project;
  final StageBackdrop backdrop;
  final ValueChanged<StageBackdrop> chooseBackdrop;
  final VoidCallback? close;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final p = project;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaneHead(
          'Inspector',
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
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (p != null) ...[
                  _InspectorTabs(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: _facts(context, p),
                  ),
                ] else
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
                    child: Text(
                      'Select a project to see its details.',
                      style: TextStyle(color: palette[AwColor.subtle]),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Stage backdrop',
                        style: Theme.of(context).textTheme.labelSmall!
                            .copyWith(color: palette[AwColor.muted]),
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
                              child: Container(
                                width: 32,
                                height: 32,
                                clipBehavior: Clip.antiAlias,
                                foregroundDecoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color:
                                        palette[choice == backdrop
                                            ? AwColor.accent
                                            : AwColor.controlLine],
                                    width: choice == backdrop ? 2 : 1,
                                  ),
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(6),
                                ),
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
                      if (p != null) ...[
                        const SizedBox(height: 16),
                        const _FutureArea(
                          'Notes, stage and export target',
                          'M3–M4',
                          'Editable project notes and slot details, with the Godot export path.',
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _facts(BuildContext context, ProjectRecord p) {
    final palette = AwPalette.of(context);
    final text = Theme.of(context).textTheme.bodySmall!;
    Widget fact(String label, Widget value) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 62,
            child: Text(
              label,
              style: text.copyWith(color: palette[AwColor.subtle]),
            ),
          ),
          Expanded(child: value),
        ],
      ),
    );
    return DefaultTextStyle(
      style: text,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Project',
            style: Theme.of(context).textTheme.labelSmall!
                .copyWith(color: palette[AwColor.muted]),
          ),
          fact('Name', Text(p.name)),
          fact(
            'ID',
            Row(
              children: [
                Text('${p.id.substring(0, 8)}…', style: awMono),
                const SizedBox(width: 4),
                AwButton(
                  icon: true,
                  size: 22,
                  label: 'Copy project ID',
                  onPressed: () => Clipboard.setData(ClipboardData(text: p.id)),
                  child: const Icon(Icons.copy_outlined),
                ),
              ],
            ),
          ),
          fact('Revision', Text('${p.revision}')),
          fact('Created', Text(_dateTime(p.createdAt))),
          fact('Updated', Text(_dateTime(p.updatedAt))),
        ],
      ),
    );
  }
}

final class _InspectorTabs extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: palette[AwColor.line])),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            children: [
              for (final label in const [
                'Project',
                'Facts',
                'Sources',
                'Decisions',
              ])
                Container(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 9),
                  decoration: label == 'Project'
                      ? BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              width: 2,
                              color: palette[AwColor.accent],
                            ),
                          ),
                        )
                      : null,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      color:
                          palette[label == 'Project'
                              ? AwColor.text
                              : AwColor.disabledInk],
                      fontWeight: label == 'Project'
                          ? FontWeight.w600
                          : FontWeight.normal,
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
