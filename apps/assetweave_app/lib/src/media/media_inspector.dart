import 'dart:async';
import 'dart:math' as math;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../controls.dart';
import '../preferences.dart';
import '../stage.dart';
import '../theme.dart';
import 'export_widgets.dart';
import 'media_commands.dart';
import 'media_session.dart';
import 'media_stage.dart';
import 'model_picture.dart';
import 'model_sheet.dart';
import 'media_thumbnails.dart';
import 'review_widgets.dart';

final class MediaInspector extends StatefulWidget {
  const MediaInspector({
    super.key,
    required this.media,
    required this.backdrop,
    this.close,
  });
  final MediaSession media;
  final StageBackdrop backdrop;
  final VoidCallback? close;
  @override
  State<MediaInspector> createState() => _MediaInspectorState();
}

final class _MediaInspectorState extends State<MediaInspector> {
  bool _showSlotDetails = false;
  (String?, bool)? _scope;

  @override
  void didUpdateWidget(MediaInspector oldWidget) {
    super.didUpdateWidget(oldWidget);
    final key = (widget.media.slot?.id, widget.media.viewer != null);
    if (_scope != key) {
      _scope = key;
      _showSlotDetails = false;
    }
  }

  late final _queue = ThumbnailQueue(
    (id, width, height) =>
        widget.media.request(ReadThumbnail(id, width, height)),
  );

  @override
  void dispose() {
    _queue.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = widget.media;
    final row = media.current;
    final facts = media.facts;
    final artwork = facts?.artwork;
    final shown = media.inspector == MediaInspectorTab.placement;
    final gridSlot = media.viewer == null ? media.slot : null;
    final slotDetails = _showSlotDetails || row == null ? gridSlot : null;
    final title = slotDetails == null
        ? media.artworkName ?? 'Inspector'
        : 'Slot details';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (widget.close != null)
                AwButton(
                  icon: true,
                  quiet: true,
                  label: 'Close inspector',
                  onPressed: widget.close,
                  child: const Icon(Icons.close, size: 16),
                ),
              if (gridSlot != null && row != null)
                AwButton(
                  quiet: true,
                  onPressed: () =>
                      setState(() => _showSlotDetails = !_showSlotDetails),
                  child: Text(
                    _showSlotDetails ? 'Inspect candidate' : 'Slot details',
                    style: awCaption,
                  ),
                ),
            ],
          ),
        ),
        if (slotDetails == null && (row != null || artwork?.hidden == true))
          Padding(
            padding: const EdgeInsets.only(left: 14, right: 14, bottom: 8),
            child: MediaBadges(
              row,
              unreviewed: true,
              hidden:
                  row?.candidate.hidden == true ||
                  (row == null && artwork?.hidden == true),
            ),
          ),
        if (slotDetails != null)
          Expanded(
            child: SlotExportDetails(
              media,
              slotDetails,
              key: ValueKey(slotDetails.id),
            ),
          )
        else if (media.inspectedId == null)
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Field('Asset', media.asset?.name ?? '—'),
                _Field(
                  'Candidates',
                  '${media.counts.shown} shown · ${media.counts.hidden} hidden',
                ),
                const Text(
                  'Choose a candidate to inspect its artwork and placement.',
                  style: awCaption,
                ),
              ],
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Wrap(
              children: [
                AwButton(
                  quiet: true,
                  toggled: media.inspector == MediaInspectorTab.facts,
                  onPressed: () =>
                      media.chooseInspector(MediaInspectorTab.facts),
                  child: const Text('Facts', style: awCaption),
                ),
                if (row != null)
                  AwButton(
                    quiet: true,
                    toggled: shown,
                    onPressed: () =>
                        media.chooseInspector(MediaInspectorTab.placement),
                    child: const Text('Placement', style: awCaption),
                  ),
                if (media.viewer?.candidateId != null)
                  AwButton(
                    quiet: true,
                    toggled: media.inspector == MediaInspectorTab.decisions,
                    onPressed: () =>
                        media.chooseInspector(MediaInspectorTab.decisions),
                    child: const Text('Decisions', style: awCaption),
                  ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: media.inspector == MediaInspectorTab.decisions
                ? DecisionEditor(
                    key: ValueKey(media.viewer?.candidateId),
                    media: media,
                  )
                : shown && row != null
                ? _Placement(media, row)
                : facts == null
                ? const SizedBox.shrink()
                : _facts(context, facts),
          ),
        ],
      ],
    );
  }

  Widget _facts(BuildContext context, ArtworkFacts facts) {
    final media = widget.media;
    final art = facts.artwork;
    final first = media.description?.members.firstOrNull;
    final count = first?.frameCount ?? 0;
    final inputs = facts.inputs;
    final members = art.members;
    final items = <Widget Function()>[
      if (media.modelView case final model?
          when media.viewer == null && model.facts != null) ...[
        () => const _Section('3D model'),
        () => ModelInspector(model, () {
          media.catalog.modelStage.showFacts = true;
          return media.openCandidate();
        }),
      ],
      () => const _Section('Provenance'),
      for (final field in facts.claims)
        () => _ClaimRow(
          key: ValueKey('${art.id}/${field.field}'),
          media: media,
          field: field,
        ),
      () => const _Section('Made from'),
      if (inputs.isEmpty)
        () => const _Field(
          'Not recorded',
          'No made-from artwork was recorded at capture.',
        ),
      for (final input in inputs)
        () => _InputRow(
          key: ValueKey(input.edge.id),
          input: input,
          backdrop: widget.backdrop,
          queue: _queue,
          restoredFocus: media.restoredInput == input.edge.id,
          go: () => unawaited(
            media.openArtwork(
              input.edge.inputArtifactId,
              fromInput: input.edge.id,
            ),
          ),
        ),
      if (inputs.isNotEmpty)
        () => const _Hint(
          'Recorded at capture. Changing made-from links comes in a later version.',
        ),
      () => const _Section('Artwork'),
      () => _Field(
        'Captured by',
        art.actor == Channel.agent ? 'An agent' : 'You, in the app',
      ),
      () => _Field('Captured', _stamp(art.capturedAt)),
      () => _Field('Owner', '${facts.project.name} › ${facts.asset.name}'),
      () => _Field(
        'Kind',
        media.modelView != null
            ? modelKind(media.modelView!.format)
            : art.kind == 'png-sequence'
            ? 'PNG sequence'
            : art.kind,
      ),
      () => _Field(
        'Playback',
        count > 1 && first?.format == MediaFormat.gif
            ? 'Still. The GIF has $count frames; AssetWeave doesn’t play them yet.'
            : 'Still',
      ),
      () => _Field('Notes', art.notes.isEmpty ? 'No notes' : art.notes),
      () => const _Section('Files'),
      if (media.damaged)
        () => const _Hint(
          'The stored copy is damaged. Its facts and file records are kept.',
        ),
      for (final member in members)
        () => _FileRow(
          member,
          state: media.damaged
              ? 'Stored copy damaged'
              : switch (media.description?.members[member.ordinal]) {
                  final item? => previewLabel(item),
                  null => 'Not checked',
                },
        ),
      () => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: AwButton(
            onPressed: media.canSave ? () => media.saveOriginal(art.id) : null,
            tooltip: media.damaged
                ? "The stored copy is damaged, so it can't be saved."
                : null,
            child: const Text('Save original as…'),
          ),
        ),
      ),
    ];
    return ListView.builder(
      key: PageStorageKey(art.id),
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
      scrollCacheExtent: const ScrollCacheExtent.pixels(0),
      itemCount: items.length,
      itemBuilder: (_, index) => items[index](),
    );
  }
}

final class _Placement extends StatelessWidget {
  const _Placement(this.media, this.row);
  final MediaSession media;
  final CandidateArtwork row;
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
    children: [
      const _Section('Placement'),
      _Field('Slot', '${media.asset?.name} › ${media.slot?.name}'),
      const _Field('What', 'The whole artwork'),
      _Field(
        'Placed',
        '${_stamp(row.candidate.placedAt)} · ${row.placedBy == Channel.agent ? 'by an agent' : 'by you${row.captureWatermark != null ? ' when it was captured' : ''}'}',
      ),
      _Field(
        'Visibility',
        row.candidate.hidden ? 'Hidden from the grid' : 'Shown in the grid',
        action: AwButton(
          quiet: true,
          size: 26,
          onPressed: () => unawaited(media.toggleHidden()),
          child: Text(row.candidate.hidden ? 'Unhide' : 'Hide'),
        ),
      ),
      _Field('Revision', '${row.candidate.revision}'),
      const _Hint('Placement does not select or approve artwork.'),
      const _Section('Review and selection'),
      _Field('Review', reviewLabel(row.candidate.reviewState)),
      _Field(
        'Selection',
        row.selected ? 'Selected for this slot' : 'Not selected for this slot',
      ),
    ],
  );
}

String _stamp(String raw) {
  final date = DateTime.tryParse(raw);
  return date == null
      ? raw
      : DateFormat.yMMMd().add_Hm().format(date.toLocal());
}

String _value(ProvenanceRecord record) => switch (record.state) {
  ClaimState.known =>
    record.field == 'productionTime'
        ? _stamp(record.value.toString())
        : record.value.toString(),
  ClaimState.unknown => 'Unknown. Recorded as not known.',
  ClaimState.absent => 'None. Recorded as not used.',
};

String _actor(Channel channel) => channel == Channel.app ? 'you' : 'an agent';
String _evidence(ProvenanceRecord record) {
  final time = DateTime.tryParse(record.at);
  final timestamp = time == null
      ? record.at
      : DateFormat.Hm().format(time.toLocal());
  return 'From ${_actor(record.actor)} · ${record.revision == 1 ? 'recorded' : 'corrected'} $timestamp · revision ${record.revision}';
}

final class _ClaimRow extends StatefulWidget {
  const _ClaimRow({super.key, required this.media, required this.field});
  final MediaSession media;
  final ProvenanceField field;
  @override
  State<_ClaimRow> createState() => _ClaimRowState();
}

final class _ClaimRowState extends State<_ClaimRow> {
  final _button = FocusNode(debugLabel: 'Correct fact');
  bool _expanded = false;
  bool _wasEditing = false;

  @override
  void dispose() {
    _button.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = widget.media;
    final field = widget.field;
    final label = claimLabel(field.field);
    if (field is! ProvenanceRecord) {
      return _Field(
        label,
        'Not recorded',
        hint: 'Nothing was recorded at capture.',
      );
    }
    final editing = media.editingCorrection(field.id);
    if (_wasEditing && !editing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _button.context != null) _button.requestFocus();
      });
    }
    _wasEditing = editing;
    if (editing) {
      return _CorrectionForm(
        key: ValueKey(field.id),
        media: media,
        draft: media.correctionDraft(field.id)!,
        label: label,
      );
    }
    final palette = AwPalette.of(context);
    final value = _value(field);
    final prompt = field.field == 'prompt' && field.state == ClaimState.known;
    final lengthy =
        prompt && (value.length > 120 || '\n'.allMatches(value).length > 2);
    return ColoredBox(
      color: media.recentlyCorrected(field.id)
          ? palette[AwColor.arrivalFill]
          : Colors.transparent,
      child: _Field(
        label,
        value,
        maxLines: prompt && !_expanded ? 3 : null,
        hint: _evidence(field),
        details: [
          if (field.source.kind != 'app' || field.source.detail != null)
            _Hint([field.source.kind, ?field.source.detail].join(' · ')),
          if (lengthy)
            AwButton(
              quiet: true,
              onPressed: () => setState(() => _expanded = !_expanded),
              child: Text(_expanded ? 'Show less' : 'Show all'),
            ),
        ],
        action: field.field == 'productionTime'
            ? null
            : AwButton(
                quiet: true,
                size: 26,
                focusNode: _button,
                label: 'Correct $label',
                onPressed: () => media.beginCorrection(field),
                child: const Text('Correct'),
              ),
      ),
    );
  }
}

final class _CorrectionForm extends StatefulWidget {
  const _CorrectionForm({
    super.key,
    required this.media,
    required this.draft,
    required this.label,
  });
  final MediaSession media;
  final CorrectionDraft draft;
  final String label;
  @override
  State<_CorrectionForm> createState() => _CorrectionFormState();
}

final class _CorrectionFormState extends State<_CorrectionForm> {
  late final _text = TextEditingController(text: widget.draft.text);
  final _valueFocus = FocusNode(debugLabel: 'Corrected value');
  final _stateFocus = FocusNode(debugLabel: 'Correction value type');
  final _warningFocus = FocusNode(debugLabel: 'Correction conflict');
  bool _conflict = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusValue();
    });
  }

  void _focusValue() =>
      (widget.draft.state == ClaimState.known ? _valueFocus : _stateFocus)
          .requestFocus();

  @override
  void dispose() {
    _text.dispose();
    _valueFocus.dispose();
    _stateFocus.dispose();
    _warningFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final latest = d.conflict;
    if (latest != null && !_conflict) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _warningFocus.requestFocus();
      });
    }
    _conflict = latest != null;
    final palette = AwPalette.of(context);
    final label = widget.label;
    final canSubmit = latest == null && !d.saving;
    void save() {
      if (canSubmit) unawaited(widget.media.saveCorrection(d));
    }

    void cancel() => widget.media.cancelCorrection();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): save,
        const SingleActivator(LogicalKeyboardKey.escape): cancel,
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: palette[AwColor.surface],
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: palette[AwColor.controlLine]),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Correct $label',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            DropdownButton<ClaimState>(
              value: d.state,
              focusNode: _stateFocus,
              isExpanded: true,
              onChanged: d.saving
                  ? null
                  : (next) {
                      if (next == null) return;
                      setState(() {
                        d.state = next;
                        d.error = null;
                      });
                      if (next == ClaimState.known) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) _focusValue();
                        });
                      }
                    },
              items: const [
                DropdownMenuItem(
                  value: ClaimState.known,
                  child: Text('A value'),
                ),
                DropdownMenuItem(
                  value: ClaimState.unknown,
                  child: Text('Unknown'),
                ),
                DropdownMenuItem(value: ClaimState.absent, child: Text('None')),
              ],
            ),
            if (d.state == ClaimState.known)
              TextField(
                controller: _text,
                focusNode: _valueFocus,
                enabled: !d.saving,
                minLines: d.field == 'prompt' ? 3 : 1,
                maxLines: d.field == 'prompt' ? 6 : 1,
                decoration: InputDecoration(
                  labelText: label,
                  errorText: d.error,
                  errorMaxLines: 3,
                ),
                onChanged: (value) => d.text = value,
              )
            else
              _Hint(
                d.state == ClaimState.unknown
                    ? 'Nobody knows what it was.'
                    : 'It wasn’t used, for example no prompt.',
              ),
            const _Hint(
              'Saved as a new revision from you. Revision 1 stays in the history.',
            ),
            if (latest != null)
              Focus(
                focusNode: _warningFocus,
                child: Semantics(
                  liveRegion: true,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    color: mediaWarningFill(context),
                    child: DefaultTextStyle.merge(
                      style: TextStyle(color: mediaWarningInk(context)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'The ${label.toLowerCase()} changed while you were editing.',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${latest.actor == Channel.agent ? 'An agent' : 'You'} saved revision ${latest.revision}: ${_value(latest)}. Your draft is still here.',
                          ),
                          AwButton(
                            quiet: true,
                            onPressed: () =>
                                widget.media.resolveCorrection(d, adopt: false),
                            child: const Text('Use latest revision'),
                          ),
                          AwButton(
                            quiet: true,
                            onPressed: () {
                              widget.media.resolveCorrection(d, adopt: true);
                              _focusValue();
                            },
                            child: Text(
                              'Adopt revision ${latest.revision} as base, keep my draft',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                AwButton(
                  primary: true,
                  onPressed: canSubmit ? save : null,
                  child: const Text('Save correction'),
                ),
                AwButton(
                  quiet: true,
                  onPressed: d.saving ? null : cancel,
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

final class _InputRow extends StatefulWidget {
  const _InputRow({
    super.key,
    required this.input,
    required this.backdrop,
    required this.queue,
    required this.go,
    required this.restoredFocus,
  });
  final ArtworkInputFact input;
  final StageBackdrop backdrop;
  final ThumbnailQueue queue;
  final VoidCallback go;
  final bool restoredFocus;
  @override
  State<_InputRow> createState() => _InputRowState();
}

final class _InputRowState extends State<_InputRow> {
  final _focus = FocusNode(debugLabel: 'Made-from artwork');
  bool _requestedFocus = false;
  ThumbnailTicket? _ticket;
  ArtworkFrame? _frame;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final extent = (36 * MediaQuery.devicePixelRatioOf(context)).ceil();
    if (_ticket?.width == extent) return;
    _ticket?.cancel();
    final ticket = _ticket = widget.queue.request(
      widget.input.edge.inputArtifactId,
      extent,
      extent,
    );
    unawaited(
      ticket.result.then<void>((frame) {
        if (mounted && identical(ticket, _ticket)) {
          setState(() => _frame = frame);
        }
      }, onError: (Object _) {}),
    );
  }

  @override
  void dispose() {
    _ticket?.cancel();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.restoredFocus && !_requestedFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.restoredFocus) _focus.requestFocus();
      });
    }
    _requestedFocus = widget.restoredFocus;
    final input = widget.input;
    final owner = [input.projectName, input.assetName].join(' › ');
    final palette = AwPalette.of(context);
    final pixels = _frame?.pixels;
    final ratio = pixels == null
        ? 0.0
        : math.min(36 / pixels.width, 36 / pixels.height);
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: AwButton(
        quiet: true,
        size: math.max(44.0, MediaQuery.textScalerOf(context).scale(34) + 10),
        onPressed: widget.go,
        focusNode: _focus,
        label:
            'Open ${input.name}, $owner${input.edge.role == null ? '' : ', role ${input.edge.role}'}${input.hidden ? ', hidden' : ''}',
        child: Row(
          children: [
            SizedBox.square(
              dimension: 36,
              child: StageSurface(
                backdrop: widget.backdrop,
                child: Center(
                  child: pixels == null
                      ? Icon(
                          Icons.image_outlined,
                          size: 13,
                          color: palette[AwColor.muted],
                        )
                      : MediaImage(
                          pixels,
                          size: Size(
                            pixels.width * ratio,
                            pixels.height * ratio,
                          ),
                          filter: mediaFilter(ratio),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    input.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    [owner, ?input.edge.role].join(' · '),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: awCaption,
                  ),
                ],
              ),
            ),
            if (input.hidden) const Text('Hidden', style: awCaption),
            const Icon(Icons.chevron_right, size: 16),
          ],
        ),
      ),
    );
  }
}

final class _FileRow extends StatelessWidget {
  const _FileRow(this.member, {required this.state});
  final ContentMember member;
  final String state;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${member.ordinal + 1}. ${member.sourceName}'),
        Row(
          children: [
            Expanded(
              child: Text(
                'SHA-256 ${member.sha256.substring(0, 12)}…',
                style: awMono,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            AwButton(
              quiet: true,
              size: 26,
              label: 'Copy SHA-256 for file ${member.ordinal + 1}',
              onPressed: () => unawaited(
                Clipboard.setData(ClipboardData(text: member.sha256)),
              ),
              child: const Text('Copy'),
            ),
          ],
        ),
        _Hint(
          '$state · ${NumberFormat.decimalPattern().format(member.byteCount)} bytes',
        ),
      ],
    ),
  );
}

final class _Field extends StatelessWidget {
  const _Field(
    this.label,
    this.value, {
    this.hint,
    this.action,
    this.maxLines,
    this.details = const [],
  });
  final String label;
  final String value;
  final String? hint;
  final Widget? action;
  final int? maxLines;
  final List<Widget> details;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            ?action,
          ],
        ),
        Text(
          value,
          maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis,
        ),
        if (hint case final text?) _Hint(text),
        ...details,
      ],
    ),
  );
}

final class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: awCaption.copyWith(color: AwPalette.of(context)[AwColor.muted]),
  );
}

final class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 4),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: awCaption.copyWith(
          color: AwPalette.of(context)[AwColor.muted],
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}
