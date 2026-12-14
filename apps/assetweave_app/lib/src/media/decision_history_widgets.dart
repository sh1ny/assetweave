import 'dart:async';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../controls.dart';
import '../theme.dart';
import 'decision_timeline.dart';
import 'media_stage.dart';

String decisionTime(String value) =>
    DateFormat.Hm().format(DateTime.parse(value).toLocal());

String decisionTitle(
  DecisionRecord value, [
  String Function(SelectionTarget)? target,
]) => switch (value) {
  CandidateReviewDecision(:final nextState) => reviewLabel(nextState),
  SlotSelectionDecision(:final next) =>
    next == null
        ? 'Cleared the selection'
        : 'Selected ${target?.call(next) ?? next.candidateId}',
  AssetStageDecision(:final nextStage) => nextStage ?? 'Cleared the stage',
};

final class DecisionByline extends StatelessWidget {
  const DecisionByline(this.entry, {super.key, this.compact = false});
  final DecisionRecord entry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final reported = entry.actor == Channel.agent;
    final who = reported
        ? (compact ? 'Agent' : 'Agent relayed your instruction')
        : (compact ? 'You' : 'You in the app');
    final ink = AwPalette.of(context)[AwColor.muted];
    return Row(
      children: [
        Icon(
          reported ? Icons.smart_toy_outlined : Icons.person_outline,
          size: 12,
          color: ink,
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            '$who · ${decisionTime(entry.at)}',
            style: awCaption.copyWith(color: ink),
            maxLines: compact ? 1 : 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// The caller owns the scroll view. Keep the entries lazy within its slivers.
List<Widget> decisionHistorySlivers({
  required DecisionTimeline<DecisionRecord> history,
  required Set<int> tinted,
  String Function(SelectionTarget)? target,
}) => [
  if (history.rows.isNotEmpty)
    SliverList.builder(
      itemCount: history.rows.length,
      findChildIndexCallback: (key) {
        if (key is! ValueKey<String>) return null;
        final index = history.rows.indexWhere((row) => row.id == key.value);
        return index < 0 ? null : index;
      },
      itemBuilder: (context, index) {
        final entry = history.rows[index];
        return _HistoryEntry(
          key: ValueKey(entry.id),
          entry: entry,
          title: decisionTitle(entry, target),
          tinted: tinted.contains(entry.auditEventId),
        );
      },
    ),
  SliverToBoxAdapter(
    child: Align(
      alignment: Alignment.centerLeft,
      child: switch ((
        history.failed,
        history.reading,
        history.ready,
        history.rows.isEmpty,
        history.hasMore,
      )) {
        (true, _, _, _, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("Couldn't load decision history.", style: awCaption),
            AwButton(
              key: const ValueKey('history-retry'),
              onPressed: history.reading
                  ? null
                  : () => unawaited(history.retry()),
              child: const Text('Try again'),
            ),
          ],
        ),
        (_, true, false, _, _) => const Text(
          'Loading history…',
          style: awCaption,
        ),
        (_, _, true, true, _) => const Text(
          'No decisions recorded yet.',
          style: awCaption,
        ),
        (_, _, _, _, true) => AwButton(
          key: const ValueKey('history-load-more'),
          onPressed: history.reading
              ? null
              : () => unawaited(history.loadMore()),
          child: const Text('Load more'),
        ),
        _ => const SizedBox.shrink(),
      },
    ),
  ),
];

final class _HistoryEntry extends StatefulWidget {
  const _HistoryEntry({
    super.key,
    required this.entry,
    required this.title,
    required this.tinted,
  });
  final DecisionRecord entry;
  final String title;
  final bool tinted;
  @override
  State<_HistoryEntry> createState() => _HistoryEntryState();
}

final class _HistoryEntryState extends State<_HistoryEntry> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final value = widget.entry;
    final reported = value.actor == Channel.agent;
    final statusColor = value is CandidateReviewDecision
        ? reviewColors(value.nextState)
        : null;
    final title = Text(
      widget.title,
      style: awCaption.copyWith(
        fontWeight: FontWeight.w600,
        color: statusColor == null
            ? palette[AwColor.text]
            : palette[statusColor.$2],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          color: widget.tinted
              ? palette[AwColor.accentFill]
              : Colors.transparent,
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                switch (value) {
                  CandidateReviewDecision() => Icons.check_circle_outline,
                  SlotSelectionDecision() => Icons.radio_button_checked,
                  AssetStageDecision() => Icons.bar_chart,
                },
                size: 15,
                color: palette[AwColor.muted],
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (statusColor == null)
                          title
                        else
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: palette[statusColor.$1],
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              child: title,
                            ),
                          ),
                        Text(
                          'revision ${value.revision}',
                          style: awCaption.copyWith(
                            color: palette[AwColor.muted],
                          ),
                        ),
                      ],
                    ),
                    DecisionByline(value),
                    if (reported)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: palette[AwColor.raised],
                            border: Border(
                              left: BorderSide(
                                color: palette[AwColor.controlLine],
                                width: 2,
                              ),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Your instruction, as the agent reported it',
                                  style: awCaption,
                                ),
                                Text(value.authority.instruction),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (value.rationale case final reason?)
                      Text('Reason: $reason', style: awCaption),
                    AwButton(
                      key: ValueKey('history-audit-${value.auditEventId}'),
                      quiet: true,
                      expanded: _open,
                      onPressed: () => setState(() => _open = !_open),
                      child: const Text('Audit record', style: awCaption),
                    ),
                    if (_open) _Audit(value),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

final class _Audit extends StatelessWidget {
  const _Audit(this.value);
  final DecisionRecord value;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Channel: ${value.authority.channel}', style: awCaption),
      Text('Recorded by: ${value.authority.recordedBy.name}', style: awCaption),
      Text(
        '${value.actor == Channel.agent ? 'Instruction' : 'Action text'}: ${value.authority.instruction}',
        style: awCaption.copyWith(fontFamily: 'monospace'),
      ),
      Text('Recorded: ${value.at}', style: awCaption),
      Text('Revision: ${value.revision}', style: awCaption),
      if (value case CandidateReviewDecision(:final selectionDisposition?))
        Text('Disposition: ${selectionDisposition.name}', style: awCaption),
      if (value.rationale case final reason?)
        Text('Rationale: $reason', style: awCaption),
      Text('Audit event ID: ${value.auditEventId}', style: awCaption),
    ],
  );
}
