import 'dart:async';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'capture_inputs_picker.dart';
import 'capture_panels.dart';
import 'capture_workbench.dart';
import 'controls.dart';
import 'theme.dart';

final class ArtworkCaptureForm extends StatefulWidget {
  const ArtworkCaptureForm({
    super.key,
    required this.capture,
    required this.draft,
    required this.onPick,
    required this.onBack,
    required this.onCancel,
  });
  final CaptureWorkbench capture;
  final CaptureDraft draft;
  final VoidCallback onPick;
  final VoidCallback onBack;
  final VoidCallback onCancel;

  @override
  State<ArtworkCaptureForm> createState() => ArtworkCaptureFormState();
}

final class ArtworkCaptureFormState extends State<ArtworkCaptureForm> {
  final _add = FocusNode(debugLabel: 'Add files');
  final _alert = FocusNode(debugLabel: 'Capture alert');
  final _kind = FocusNode(debugLabel: 'Artwork kind');
  final _slot = FocusNode(debugLabel: 'Capture slot');
  final _made = FocusNode(debugLabel: 'Add made-from artwork');
  final _fields = <CaptureField, TextEditingController>{};
  final _fieldFocus = <CaptureField, FocusNode>{};
  final _memberKeys = <CaptureMember, GlobalKey<_MemberRowState>>{};
  bool _picker = false;
  int _activeMember = 0;

  CaptureWorkbench get _capture => widget.capture;
  CaptureDraft get _draft => widget.draft;
  bool get _enabled => !_capture.running && !_capture.closing;
  final _check = FocusNode(debugLabel: 'Check again');
  bool get _short =>
      _capture.catalog.disk != null && _draft.short(_capture.catalog.disk!);
  CaptureNotice? get _space {
    final disk = _capture.catalog.disk;
    return disk == null || _capture.running ? null : _draft.spaceNotice(disk);
  }

  @override
  void initState() {
    super.initState();
    for (final field in CaptureField.values) {
      _fields[field] = TextEditingController(text: _fieldText(field));
      _fieldFocus[field] = FocusNode(debugLabel: field.name);
    }
  }

  String _fieldText(CaptureField field) => switch (field) {
    CaptureField.name => _draft.name,
    CaptureField.notes => _draft.notes,
    CaptureField.prompt => _draft.prompt,
    CaptureField.model => _draft.model,
    CaptureField.producer => _draft.producer,
  };

  @override
  void didUpdateWidget(ArtworkCaptureForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    for (final field in CaptureField.values) {
      final controller = _fields[field]!;
      final next = _fieldText(field);
      if (next != controller.text) {
        controller.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: next.length),
        );
      }
    }
    _memberKeys.removeWhere((member, _) => !_draft.members.contains(member));
  }

  void focusFiles() => _add.requestFocus();

  Future<void> submit({
    bool separately = false,
    bool asNew = false,
    bool retry = false,
  }) async {
    if (!_enabled) return;
    if (_short && !retry) {
      _check.requestFocus();
      return;
    }
    if (!_capture.catalog.available && _draft.retryId != null) {
      await _capture.catalog.open();
    }
    await _capture.submit(separate: separately, asNew: asNew);
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_enabled) return;
      if (_draft.notice?.kind == CaptureNoticeKind.success) {
        _add.requestFocus();
      } else {
        _focusProblem();
      }
    });
  }

  void _focusProblem() {
    if (_draft.issues.containsKey('members')) {
      _add.requestFocus();
      return;
    }
    for (var index = 0; index < _draft.members.length; index++) {
      if (_draft.memberIssue(index) != null) {
        _focusMember(index);
        return;
      }
    }
    for (final field in CaptureField.values) {
      if (_draft.issues.containsKey(field.name)) {
        _fieldFocus[field]!.requestFocus();
        return;
      }
    }
    if (_draft.issues.containsKey('slotId')) {
      _slot.requestFocus();
    } else if (_draft.issues.containsKey('metadata')) {
      _fieldFocus[CaptureField.prompt]!.requestFocus();
    } else {
      _alert.requestFocus();
    }
  }

  void _focusMember(int index) {
    if (_draft.members.isEmpty) return;
    final next = index.clamp(0, _draft.members.length - 1);
    setState(() => _activeMember = next);
    _memberKeys[_draft.members[next]]?.currentState?.focus();
  }

  void escape() {
    if (!_enabled) return;
    if (_picker) {
      setState(() => _picker = false);
      _made.requestFocus();
    } else {
      widget.onCancel();
    }
  }

  @override
  void dispose() {
    for (final focus in [
      _add,
      _alert,
      _check,
      _kind,
      _slot,
      _made,
      ..._fieldFocus.values,
    ]) {
      focus.dispose();
    }
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AwPalette.of(context)[AwColor.surface],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Capture artwork',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    if (_capture.loadError case final error?) ...[
                      CapturePanel(
                        title: 'Couldn’t refresh artwork',
                        message: error,
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_space case final space?) ...[
                      Focus(
                        focusNode: _draft.notice == null ? _alert : null,
                        child: _notice(space),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_draft.notice case final notice?) ...[
                      Focus(focusNode: _alert, child: _notice(notice)),
                      const SizedBox(height: 12),
                    ],
                    if (_draft.skipped.isNotEmpty) ...[
                      CapturePanel(
                        title: 'Skipped ${_draft.skipped.join(', ')}.',
                        message: 'Folders and shortcuts can’t be captured. Open a folder and drop the files inside it.',
                      ),
                      const SizedBox(height: 12),
                    ],
                    _section(
                      'Files',
                      '${_draft.members.length} ${_draft.members.length == 1 ? 'file' : 'files'} · ${formatCaptureBytes(_draft.totalBytes)} of 128 MiB',
                    ),
                    const SizedBox(height: 5),
                    _files(),
                    const SizedBox(height: 18),
                    _section('Details'),
                    _field(CaptureField.name, 'Name'),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _kindField()),
                        const SizedBox(width: 8),
                        Expanded(child: _slotField()),
                      ],
                    ),
                    _field(CaptureField.notes, 'Notes', lines: 2),
                    const SizedBox(height: 18),
                    _section('How it was made'),
                    const Text(
                      'Saved as facts from you. You can correct them later.',
                      style: awCaption,
                    ),
                    _field(CaptureField.prompt, 'Prompt', lines: 3),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _field(CaptureField.model, 'Model')),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _field(
                            CaptureField.producer,
                            'Producer',
                            suffix: _producerMenu(),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _section('Made from'),
                    for (final (index, input) in _draft.inputs.indexed)
                      _InputRow(
                        key: ValueKey(input.artifact.id),
                        input: input,
                        capture: _capture,
                        active: _enabled,
                        issue: _draft.issues['inputs.$index.role'],
                      ),
                    if (_draft.issues['inputs'] case final issue?)
                      _issue(context, issue),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: AwButton(
                        focusNode: _made,
                        onPressed: _enabled
                            ? () => setState(() => _picker = true)
                            : null,
                        child: const Text('Add artwork…'),
                      ),
                    ),
                    if (_picker)
                      CaptureInputsPicker(
                        capture: _capture,
                        draft: _draft,
                        active: _enabled,
                        onDone: () {
                          setState(() => _picker = false);
                          _made.requestFocus();
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        _actions(context),
      ],
    ),
  );

  Widget _section(String name, [String? summary]) => Row(
    children: [
      Expanded(
        child: Text(name, style: Theme.of(context).textTheme.titleMedium),
      ),
      if (summary != null) Text(summary, style: awCaption),
    ],
  );

  Widget _field(
    CaptureField field,
    String label, {
    int lines = 1,
    Widget? suffix,
  }) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: TextField(
      key: ValueKey('capture-${field.name}'),
      controller: _fields[field],
      focusNode: _fieldFocus[field],
      readOnly: !_enabled,
      minLines: lines,
      maxLines: lines + (lines > 1 ? 2 : 0),
      onChanged: _enabled ? (value) => _capture.details(field, value) : null,
      decoration: InputDecoration(
        labelText: label,
        errorText: _draft.issues[field.name],
        suffixIcon: suffix,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    ),
  );

  Widget? _producerMenu() => _capture.producers.isEmpty
      ? null
      : PopupMenuButton<String>(
          tooltip: 'Earlier producers',
          enabled: _enabled,
          onSelected: (label) => _capture.details(CaptureField.producer, label),
          itemBuilder: (context) => [
            for (final label in _capture.producers)
              PopupMenuItem(value: label, child: Text(label)),
          ],
        );

  Widget _kindField() => InputDecorator(
    decoration: const InputDecoration(
      labelText: 'Kind',
      border: OutlineInputBorder(),
      isDense: true,
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<ArtworkKind>(
        focusNode: _kind,
        value: _draft.kind,
        isDense: true,
        isExpanded: true,
        onChanged: _enabled ? (value) => _capture.setKind(value!) : null,
        items: [
          for (final kind in ArtworkKind.values)
            DropdownMenuItem(
              value: kind,
              child: Text(
                kind == ArtworkKind.detect && _draft.members.isNotEmpty
                    ? 'Detect from files: ${_draft.resolvedKind.label}'
                    : kind.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    ),
  );

  Widget _slotField() {
    final slots = _capture.slots;
    final current = _draft.slotId ?? '';
    final fallback =
        current.isNotEmpty && !slots.any((slot) => slot.id == current);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InputDecorator(
          decoration: InputDecoration(
            labelText: 'Slot',
            errorText: _draft.issues['slotId'],
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              focusNode: _slot,
              value: current,
              isDense: true,
              isExpanded: true,
              onChanged: _enabled
                  ? (value) => _capture.setSlot(value == '' ? null : value)
                  : null,
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('No slot (keep on the asset)'),
                ),
                for (final slot in slots)
                  DropdownMenuItem(
                    value: slot.id,
                    child: Text(slot.name, overflow: TextOverflow.ellipsis),
                  ),
                if (fallback)
                  DropdownMenuItem(
                    value: current,
                    child: Text(
                      _draft.destination.slot?.name ?? 'Current slot',
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_draft.slotId != null)
          const Text('Place as an unreviewed candidate.', style: awCaption),
      ],
    );
  }

  Widget _files() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_draft.issues['members'] case final issue?) _issue(context, issue),
      if (_draft.members.length > 1 &&
          !_draft.separate &&
          (_draft.canChooseSequence || _draft.totalBytes > captureByteLimit) &&
          !_capture.running) ...[
        const Text(
          'Use PNG sequence for frames of one animation, or capture each file as its own artwork with the same details.',
          style: awCaption,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            AwButton(
              onPressed: () => _capture.setKind(ArtworkKind.sequence),
              child: const Text('Use PNG sequence'),
            ),
            AwButton(
              onPressed: _short
                  ? null
                  : () => unawaited(submit(separately: true)),
              child: Text('Capture ${_draft.members.length} separately'),
            ),
          ],
        ),
      ],
      if (_draft.members.isNotEmpty)
        Semantics(
          container: true,
          label: 'Files, in capture order, ${_draft.members.length} items',
          child: Column(
            children: [
              for (final (index, member) in _draft.members.indexed)
                _MemberRow(
                  key: _memberKeys.putIfAbsent(
                    member,
                    GlobalKey<_MemberRowState>.new,
                  ),
                  member: member,
                  index: index,
                  count: _draft.members.length,
                  active: index == _activeMember,
                  status: _memberStatus(index),
                  issue: _draft.memberIssue(index),
                  enabled: _enabled,
                  onFocus: () {
                    if (_activeMember != index) {
                      setState(() => _activeMember = index);
                    }
                  },
                  onNext: _focusMember,
                  onMove: (shift) {
                    _capture.move(index, shift);
                    setState(() => _activeMember = index + shift);
                  },
                  onRemove: () {
                    _capture.remove(index);
                    _focusMember(index);
                  },
                  onRename: (label) => _capture.rename(index, label),
                ),
            ],
          ),
        ),
      const SizedBox(height: 6),
      DashedFrame(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Drop more files here, or add them from a folder',
                  style: awCaption,
                ),
              ),
              AwButton(
                onPressed: _enabled && _capture.catalog.available
                    ? widget.onPick
                    : null,
                focusNode: _add,
                child: const Text('Add files…'),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 5),
      const Text(
        'Up to 128 files, 128 MiB each, 128 MiB in total.',
        style: awCaption,
      ),
      if (_draft.members.length > 1)
        const Text('The order here is the frame order.', style: awCaption),
    ],
  );

  String? _memberStatus(int index) {
    if (_draft.driveFull && !_capture.running) return 'Not saved';
    if (!_capture.showProgress) return null;
    final value = _capture.progress;
    final ordinal = value?.memberOrdinal;
    if (_draft.separate && index > 0) return 'Queued';
    if (ordinal == null) {
      return value?.phase == CapturePhase.saving ? 'Copied' : 'Queued';
    }
    if (index > ordinal) return 'Queued';
    if (index < ordinal) {
      return value?.phase == CapturePhase.copying ? 'Copied' : 'Read';
    }
    if (_capture.waiting) return 'Waiting';
    return value?.phase == CapturePhase.copying ? 'Copying' : 'Reading';
  }

  Widget _notice(CaptureNotice notice) => CapturePanel(
    title: notice.title,
    message: _draft.savedInBatch == 0 || notice != _draft.notice
        ? notice.body
        : '${_draft.savedInBatch} saved. ${notice.body}',
    kind: notice.kind,
    actions: [
      for (final action in notice.actions)
        AwButton(
          size: 28,
          focusNode:
              action == CaptureAction.check ||
                  (action == CaptureAction.retry && _short && _draft.driveFull)
              ? _check
              : null,
          onPressed: !_enabled
              ? null
              : switch (action) {
                  CaptureAction.check => () => unawaited(_capture.checkSpace()),
                  CaptureAction.retry => () => unawaited(submit(retry: true)),
                  CaptureAction.asNew => () => unawaited(submit(asNew: true)),
                  CaptureAction.remove => () => _capture.remove(
                    notice.memberOrdinal!,
                  ),
                  CaptureAction.add => widget.onPick,
                  CaptureAction.back => widget.onBack,
                  CaptureAction.clear => _capture.clearRetained,
                },
          child: Text(switch (action) {
            CaptureAction.check => 'Check again',
            CaptureAction.retry =>
              notice.reason == CaptureFailureReason.changed
                  ? 'Capture again'
                  : 'Try again',
            CaptureAction.asNew => 'Capture as new',
            CaptureAction.remove => 'Remove it',
            CaptureAction.add => 'Add files…',
            CaptureAction.back => 'Back to ${_draft.destination.asset.name}',
            CaptureAction.clear => 'Clear them',
          }),
        ),
    ],
  );

  Widget _actions(BuildContext context) {
    final palette = AwPalette.of(context);
    final showing =
        _capture.showProgress || (_capture.closing && _capture.running);
    return Container(
      decoration: BoxDecoration(
        color: palette[AwColor.chrome],
        border: Border(top: BorderSide(color: palette[AwColor.line])),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      child: showing
          ? _progress(context)
          : Row(
              children: [
                AwButton(
                  primary: true,
                  onPressed: _enabled && _capture.catalog.available && !_short
                      ? () => unawaited(submit())
                      : null,
                  child: const Text('Capture'),
                ),
                const SizedBox(width: 8),
                AwButton(
                  onPressed: _enabled ? widget.onCancel : null,
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: ExcludeSemantics(
                    child: Row(
                      children: [
                        if (_draft.members.isNotEmpty &&
                            _capture.catalog.disk != null) ...[
                          if (_short) ...[
                            Icon(
                              Icons.error_outline,
                              size: 16,
                              color: palette[AwColor.errorInk],
                            ),
                            const SizedBox(width: 6),
                          ],
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _draft.spaceLine(_capture.catalog.disk!),
                                maxLines: 1,
                                style: awCaption.copyWith(
                                  color:
                                      palette[_short
                                          ? AwColor.errorInk
                                          : AwColor.muted],
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Text(
                  'Ctrl+Enter  ·  Esc',
                  style: awMono.copyWith(color: palette[AwColor.muted]),
                ),
              ],
            ),
    );
  }

  Widget _progress(BuildContext context) {
    final palette = AwPalette.of(context);
    final progress = _capture.progress;
    final phase = progress?.phase ?? CapturePhase.checking;
    final ordinal = progress?.memberOrdinal;
    final label = ordinal != null && ordinal < _draft.members.length
        ? _draft.members[ordinal].label
        : null;
    final headline =
        _capture.closing && phase.index >= CapturePhase.copying.index
        ? 'Finishing capture'
        : switch (phase) {
            CapturePhase.checking => 'Check files',
            CapturePhase.reading =>
              label == null ? 'Reading files' : 'Reading $label',
            CapturePhase.copying =>
              label == null ? 'Copying into the library' : 'Copying $label',
            CapturePhase.saving => 'Saving artwork',
          };
    final progressLabel = 'Capture progress, ${_phaseName(phase)}';
    final known = (progress?.totalBytes ?? 0) > 0;
    final bar = LinearProgressIndicator(
      minHeight: 4,
      value: _capture.fraction,
      semanticsLabel: progressLabel,
      semanticsValue: known ? '${(_capture.fraction * 100).round()}' : null,
      color: palette[AwColor.accent],
      backgroundColor: palette[AwColor.unreviewedFill],
    );
    final waiting = _capture.waiting && label != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(headline, overflow: TextOverflow.ellipsis),
              ),
            ),
            if (_capture.batchCount > 1)
              Text(
                'Artwork ${_capture.batchPosition} of ${_capture.batchCount}',
                style: awCaption,
              ),
            if (progress?.memberTotal case final total?)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  '${formatCaptureBytes(progress!.memberBytes)} of ${formatCaptureBytes(total)}',
                  style: awCaption,
                ),
              ),
            if (_capture.canStop && !_capture.closing)
              AwButton(onPressed: _capture.stop, child: const Text('Stop')),
          ],
        ),
        const SizedBox(height: 5),
        // Without a total the indicator would announce its visual fallback as 0%.
        if (known)
          bar
        else
          Semantics(
            container: true,
            excludeSemantics: true,
            label: progressLabel,
            child: bar,
          ),
        const SizedBox(height: 5),
        Wrap(
          spacing: 12,
          runSpacing: 3,
          children: [
            for (final step in CapturePhase.values)
              Text(
                '${_phaseName(step)}${step.index < phase.index ? ' ✓' : ''}',
                style: awCaption,
                semanticsLabel:
                    '${_phaseName(step)}${step.index < phase.index ? ', done' : ''}',
              ),
            if (phase.index >= CapturePhase.copying.index && !_capture.closing)
              const Text('Copying can’t be stopped', style: awCaption),
          ],
        ),
        if (waiting)
          Text(
            '$label isn’t responding · Waiting · stops after 2 minutes without data',
            style: awCaption.copyWith(color: palette[AwColor.undecidedInk]),
          ),
      ],
    );
  }
}

String _phaseName(CapturePhase phase) => switch (phase) {
  CapturePhase.checking => 'Check files',
  CapturePhase.reading => 'Read',
  CapturePhase.copying => 'Copy',
  CapturePhase.saving => 'Save',
};

Widget _issue(BuildContext context, String text) => Text(
  text,
  style: awCaption.copyWith(color: AwPalette.of(context)[AwColor.errorInk]),
);

final class _MemberRow extends StatefulWidget {
  const _MemberRow({
    super.key,
    required this.member,
    required this.index,
    required this.count,
    required this.active,
    required this.status,
    required this.issue,
    required this.enabled,
    required this.onFocus,
    required this.onNext,
    required this.onMove,
    required this.onRemove,
    required this.onRename,
  });

  final CaptureMember member;
  final int index;
  final int count;
  final bool active;
  final String? status;
  final String? issue;
  final bool enabled;
  final VoidCallback onFocus;
  final ValueChanged<int> onNext;
  final ValueChanged<int> onMove;
  final VoidCallback onRemove;
  final ValueChanged<String> onRename;

  @override
  State<_MemberRow> createState() => _MemberRowState();
}

final class _MemberRowState extends State<_MemberRow> {
  final _focus = FocusNode(debugLabel: 'Capture file');
  final _renameFocus = FocusNode(debugLabel: 'File label');
  final _label = TextEditingController();
  bool _renaming = false;

  void focus() => _focus.requestFocus();

  void _startRename() {
    _label.value = TextEditingValue(
      text: widget.member.label,
      selection: TextSelection(
        baseOffset: 0,
        extentOffset: widget.member.label.length,
      ),
    );
    setState(() => _renaming = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _renameFocus.requestFocus();
    });
  }

  void _finishRename({required bool save}) {
    if (save && _label.text != widget.member.label) {
      widget.onRename(_label.text);
    }
    setState(() => _renaming = false);
    focus();
  }

  @override
  void dispose() {
    _focus.dispose();
    _renameFocus.dispose();
    _label.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AwPalette.of(context);
    final name = widget.member.label;
    final pos = widget.index;
    final extension = widget.member.file.name.split('.').last.toUpperCase();
    final type = extension == 'PNG' || extension == 'GIF' ? extension : 'FILE';
    final size = widget.member.file.byteCount;
    final issue = widget.issue;
    return CallbackShortcuts(
      bindings: {
        if (!_renaming && widget.enabled) ...{
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              widget.onNext(pos - 1),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              widget.onNext(pos + 1),
          if (pos > 0)
            const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () =>
                widget.onMove(-1),
          if (pos + 1 < widget.count)
            const SingleActivator(
              LogicalKeyboardKey.arrowDown,
              alt: true,
            ): () =>
                widget.onMove(1),
          const SingleActivator(LogicalKeyboardKey.delete): widget.onRemove,
          const SingleActivator(LogicalKeyboardKey.f2): _startRename,
        },
        if (_renaming)
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              _finishRename(save: false),
      },
      child: Focus(
        focusNode: _focus,
        skipTraversal: !widget.active,
        onFocusChange: (value) {
          if (value) widget.onFocus();
          setState(() {});
        },
        child: Semantics(
          container: true,
          label:
              'File ${pos + 1} of ${widget.count}, $name, $type${size == null ? '' : ', ${formatCaptureBytes(size)}'}${issue == null ? '' : ', $issue'}',
          child: FocusRing(
            visible: _focus.hasPrimaryFocus,
            child: Container(
              decoration: BoxDecoration(
                color:
                    colors[issue == null ? AwColor.chrome : AwColor.errorFill],
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color:
                      colors[issue == null ? AwColor.line : AwColor.errorEdge],
                ),
              ),
              constraints: const BoxConstraints(minHeight: 56),
              margin: const EdgeInsets.symmetric(vertical: 2),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Row(
                children: [
                  SizedBox(width: 24, child: Text('${pos + 1}', style: awMono)),
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    color: colors[AwColor.raised],
                    child: Text(type, style: awMono),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: _renaming
                        ? TextField(
                            controller: _label,
                            focusNode: _renameFocus,
                            readOnly: !widget.enabled,
                            onSubmitted: (_) => _finishRename(save: true),
                            decoration: const InputDecoration(
                              labelText: 'File label',
                              isDense: true,
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                [
                                  type,
                                  if (size != null) formatCaptureBytes(size),
                                  ?widget.status,
                                ].join(' · '),
                                style: awCaption,
                              ),
                              if (issue != null) _issue(context, issue),
                            ],
                          ),
                  ),
                  if (!_renaming)
                    ExcludeFocus(
                      excluding: !widget.active,
                      child: Row(
                        children: [
                          _icon(
                            'Move $name up',
                            Icons.keyboard_arrow_up,
                            pos > 0 ? () => widget.onMove(-1) : null,
                          ),
                          _icon(
                            'Move $name down',
                            Icons.keyboard_arrow_down,
                            pos + 1 < widget.count
                                ? () => widget.onMove(1)
                                : null,
                          ),
                          _icon(
                            'Rename $name',
                            Icons.edit_outlined,
                            _startRename,
                          ),
                          _icon('Remove $name', Icons.close, widget.onRemove),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _icon(String label, IconData icon, VoidCallback? action) => AwButton(
    icon: true,
    label: label,
    onPressed: widget.enabled ? action : null,
    size: 27,
    child: Icon(icon),
  );
}

final class _InputRow extends StatelessWidget {
  const _InputRow({
    super.key,
    required this.input,
    required this.capture,
    required this.active,
    this.issue,
  });
  final MadeFrom input;
  final CaptureWorkbench capture;
  final bool active;
  final String? issue;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        const Icon(Icons.insert_drive_file_outlined, size: 18),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                input.artifact.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                '${input.project.name} › ${input.asset.name}',
                style: awCaption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TextFormField(
            initialValue: input.role,
            readOnly: !active,
            decoration: InputDecoration(
              labelText: 'Role',
              isDense: true,
              errorText: issue,
            ),
            onChanged: (role) => capture.setRole(input.artifact.id, role),
          ),
        ),
        AwButton(
          icon: true,
          label: 'Remove ${input.artifact.name}',
          onPressed: active
              ? () => capture.toggleInput(
                  artifact: input.artifact,
                  asset: input.asset,
                  project: input.project,
                )
              : null,
          child: const Icon(Icons.close),
        ),
      ],
    ),
  );
}
