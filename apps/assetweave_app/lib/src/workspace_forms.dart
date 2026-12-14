import 'dart:async';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'theme.dart';

// The workbench keeps these drafts when the inspector is not mounted.
enum WorkspaceEdit { asset, slot, projectNotes, assetNotes }

final class WorkspaceDraft {
  WorkspaceDraft(
    this.kind,
    this.parentId,
    this.parentName, {
    this.notes = '',
    this.revision,
  });

  final WorkspaceEdit kind;
  final String parentId;
  final String parentName;
  String name = '';
  String notes;
  int? revision;
  String? nameIssue;
  String? notesIssue;
  String? failure;
  String? duplicateId;
  String? duplicateName;
  Map<String, Object?>? current;
  int? unknownAt;
  bool saving = false;

  bool get creating =>
      kind == WorkspaceEdit.asset || kind == WorkspaceEdit.slot;
  bool get hasNotes => kind != WorkspaceEdit.slot;
  String get title => switch (kind) {
    WorkspaceEdit.asset => 'New asset',
    WorkspaceEdit.slot => 'New slot',
    _ => 'Edit notes',
  };
  String get subject => switch (kind) {
    WorkspaceEdit.asset => 'asset',
    WorkspaceEdit.slot => 'slot',
    _ => 'notes',
  };
}

final class WorkspaceEditor extends StatefulWidget {
  const WorkspaceEditor({
    super.key,
    required this.draft,
    required this.enabled,
    required this.submit,
    required this.cancel,
    required this.openDuplicate,
    required this.keepLatest,
    required this.adoptLatest,
    this.targetHint,
    this.close,
  });

  final WorkspaceDraft draft;
  final bool enabled;
  final Future<void> Function() submit;
  final VoidCallback cancel;
  final VoidCallback openDuplicate;
  final VoidCallback keepLatest;
  final VoidCallback adoptLatest;
  final Future<DefaultExportTargetHint> Function(String)? targetHint;
  final VoidCallback? close;

  @override
  State<WorkspaceEditor> createState() => _WorkspaceEditorState();
}

final class _WorkspaceEditorState extends State<WorkspaceEditor> {
  late final _name = TextEditingController(text: widget.draft.name);
  late final _notes = TextEditingController(text: widget.draft.notes);
  late final _nameFocus = FocusNode(
    debugLabel: widget.draft.kind == WorkspaceEdit.asset
        ? 'Asset name'
        : 'Slot name',
  );
  final _notesFocus = FocusNode(debugLabel: 'Workspace notes');
  final _alertFocus = FocusNode(
    debugLabel: 'Workspace form alert',
    skipTraversal: true,
  );
  Object? _lastIssue;

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    _nameFocus.dispose();
    _notesFocus.dispose();
    _alertFocus.dispose();
    super.dispose();
  }

  DefaultExportTargetHint? _hint;
  int _hintRequest = 0;

  Future<void> _readHint(String value) async {
    final read = widget.targetHint;
    if (read == null) return;
    final request = ++_hintRequest;
    final name = value.trim();
    if (name.isEmpty) return;
    try {
      final hint = await read(name);
      if (mounted && request == _hintRequest) setState(() => _hint = hint);
    } on Exception {
      // The hint is informational. The save operation validates the name.
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    final palette = AwPalette.of(context);
    final issue =
        draft.nameIssue ?? draft.notesIssue ?? draft.failure ?? draft.current;
    if (issue != null && issue != _lastIssue) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        (draft.nameIssue != null
                ? _nameFocus
                : draft.notesIssue != null
                ? _notesFocus
                : _alertFocus)
            .requestFocus();
      });
    }
    _lastIssue = issue;
    final enabled = widget.enabled && !draft.saving && draft.current == null;
    final title = draft.creating ? 'Create ${draft.subject}' : 'Save notes';
    final latest = draft.current?['revision'];
    final existing = draft.duplicateName;
    return CallbackShortcuts(
      bindings: {
        if (enabled)
          const SingleActivator(LogicalKeyboardKey.enter, control: true): () =>
              unawaited(widget.submit()),
        if (!draft.saving)
          const SingleActivator(LogicalKeyboardKey.escape): widget.cancel,
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    draft.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
              if (widget.close != null)
                AwButton(
                  icon: true,
                  quiet: true,
                  label: 'Close inspector',
                  onPressed: widget.close,
                  child: const Icon(Icons.close),
                ),
            ],
          ),
          Text(
            draft.parentName,
            style: awCaption.copyWith(color: palette[AwColor.muted]),
          ),
          const SizedBox(height: 16),
          if (draft.failure case final failure?) ...[
            Focus(
              focusNode: _alertFocus,
              child: AwAlert(
                draft.unknownAt != null
                    ? 'Save outcome unknown'
                    : "Couldn't ${draft.creating ? 'create the ${draft.subject}' : 'save the notes'}.",
                failure,
                action: existing != null
                    ? AwButton(
                        key: const ValueKey('workspace-open-duplicate'),
                        onPressed: widget.openDuplicate,
                        child: Text('Open $existing'),
                      )
                    : enabled && draft.unknownAt == null
                    ? AwButton(
                        onPressed: widget.submit,
                        child: const Text('Try again'),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 12),
          ] else if (latest != null) ...[
            Focus(
              focusNode: _alertFocus,
              child: AwAlert(
                'The notes changed while you were editing.',
                'Latest revision: $latest. Your draft is still here.',
                action: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AwButton(
                      onPressed: widget.keepLatest,
                      child: const Text('Use latest revision'),
                    ),
                    AwButton(
                      onPressed: widget.adoptLatest,
                      child: Text(
                        'Adopt revision $latest as base, keep my draft',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (draft.creating) ...[
            TextField(
              key: const ValueKey('workspace-name'),
              controller: _name,
              autofocus: true,
              focusNode: _nameFocus,
              readOnly: draft.saving,
              decoration: InputDecoration(
                labelText: 'Name',
                errorText: draft.nameIssue,
              ),
              onChanged: (value) {
                setState(() {
                  draft.name = value;
                  draft.nameIssue = null;
                  _hint = null;
                  if (draft.duplicateId != null) {
                    draft.failure = null;
                    draft.duplicateId = null;
                    draft.duplicateName = null;
                  }
                });
                unawaited(_readHint(value));
              },
            ),
            if (draft.kind == WorkspaceEdit.slot)
              Text(switch (_hint) {
                final hint? when hint.needsSlotId =>
                  'Default export: ${hint.relativePath} ({id} is assigned when created).',
                final hint? => 'Default export: ${hint.relativePath}',
                null => 'The default export target is based on the asset and slot names.',
              }, style: awCaption),
            const SizedBox(height: 12),
          ],
          if (draft.hasNotes) ...[
            TextField(
              key: const ValueKey('workspace-notes'),
              controller: _notes,
              autofocus: !draft.creating,
              focusNode: _notesFocus,
              minLines: 3,
              maxLines: 8,
              readOnly: draft.saving,
              decoration: InputDecoration(
                labelText: draft.creating ? 'Notes (optional)' : 'Notes',
                errorText: draft.notesIssue,
              ),
              onChanged: (value) => setState(() {
                draft.notes = value;
                draft.notesIssue = null;
              }),
            ),
            const SizedBox(height: 12),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AwButton(
                key: const ValueKey('workspace-save'),
                primary: true,
                onPressed: enabled ? widget.submit : null,
                child: Text(title),
              ),
              AwButton(
                quiet: true,
                onPressed: draft.saving ? null : widget.cancel,
                child: const Text('Cancel'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Ctrl+Enter to save. Esc to cancel.',
            style: awCaption.copyWith(color: palette[AwColor.subtle]),
          ),
        ],
      ),
    );
  }
}
