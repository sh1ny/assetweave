import 'package:assetweave_core/assetweave_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'catalog_session.dart';
import 'controls.dart';
import 'core_host.dart';
import 'theme.dart';

final class ProjectForm extends StatefulWidget {
  const ProjectForm({
    super.key,
    required this.session,
    required this.onSaved,
    required this.onCancel,
  });
  final CatalogSession session;
  final VoidCallback onSaved;
  final VoidCallback onCancel;

  @override
  ProjectFormState createState() => ProjectFormState();
}

final class ProjectFormState extends State<ProjectForm> {
  static final _number = NumberFormat.decimalPattern('en_US');
  final _name = TextEditingController();
  final _notes = TextEditingController();
  final _nameFocus = FocusNode(debugLabel: 'Project name');
  final _notesFocus = FocusNode(debugLabel: 'Project notes');
  final _issues = <String, String>{};
  bool _nameTouched = false;
  bool saving = false;
  (String, String, bool)? _saveError;

  @override
  void initState() {
    super.initState();
    _nameFocus.addListener(() {
      if (!_nameFocus.hasFocus) _nameTouched = true;
      setState(() {});
    });
    _notesFocus.addListener(() => setState(() {}));
  }

  void focusName() => _nameFocus.requestFocus();

  void cancel() {
    if (saving) return;
    _clear();
    widget.onCancel();
  }

  void _clear() {
    _name.clear();
    _notes.clear();
    _nameTouched = false;
    _saveError = null;
    _issues.clear();
  }

  int get _nameLength => _name.text.trim().length;
  int get _notesLength => _notes.text.length;
  String? get _nameError {
    if (_nameTouched && _nameLength == 0) return 'Enter a project name.';
    if (_nameLength > CreateProjectInput.maxNameLength) {
      return 'Use 200 characters or fewer. This name has ${_number.format(_nameLength)}.';
    }
    return _issues['name'];
  }

  String? get _notesError {
    if (_notesLength > CreateProjectInput.maxNotesLength) {
      return 'Notes can be up to 16,384 characters. These have ${_number.format(_notesLength)}.';
    }
    return _issues['notes'];
  }

  Future<void> submit() async {
    final session = widget.session;
    if (saving || session.working || !session.available) return;
    setState(() => _nameTouched = true);
    final invalid = _nameError != null
        ? _nameFocus
        : _notesError != null
        ? _notesFocus
        : null;
    if (invalid != null) {
      invalid.requestFocus();
      return;
    }
    setState(() {
      saving = true;
      _issues.clear();
      _saveError = null;
    });
    try {
      await session.create(
        CreateProjectInput(name: _name.text, notes: _notes.text),
      );
      if (!mounted) return;
      _clear();
      widget.onSaved();
    } on CoreBusy {
      _saveError = (
        "The project wasn't created.",
        'The library is busy; nothing was changed. Your text is still here.',
        true,
      );
    } on CoreHostLost {
      _saveError = (
        'Save outcome unknown',
        'The project may have been created. Check the list before saving again.',
        false,
      );
    } on AssetWeaveError catch (error) {
      for (final issue in error.issues ?? const <ValidationIssue>[]) {
        _issues[issue.path] = issue.message;
      }
      if (_nameError != null) {
        _nameFocus.requestFocus();
      } else if (_notesError != null) {
        _notesFocus.requestFocus();
      } else {
        _saveError = ("The project wasn't created.", error.message, true);
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    _nameFocus.dispose();
    _notesFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final palette = AwPalette.of(context);
    final session = widget.session;
    final canSave = !saving && !session.working && session.available;
    final trimmed = _name.text.trim();
    final duplicates = trimmed.isEmpty
        ? 0
        : session.projects.where((row) => row.name == trimmed).length;
    return SingleChildScrollView(
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text('New project', style: text.headlineSmall),
                ),
                const SizedBox(height: 4),
                Text(
                  'One project per game or art set. You can rename it later.',
                  style: TextStyle(color: palette[AwColor.muted]),
                ),
                const SizedBox(height: 24),
                if (_saveError case (
                  final title,
                  final message,
                  final retry,
                )) ...[
                  AwAlert(
                    title,
                    message,
                    action: retry
                        ? AwButton(
                            onPressed: canSave ? submit : null,
                            size: 28,
                            child: const Text('Try again'),
                          )
                        : null,
                  ),
                  const SizedBox(height: 16),
                ],
                _field(
                  context,
                  field: 'name',
                  label: 'Name',
                  controller: _name,
                  focus: _nameFocus,
                  error: _nameError,
                  help: duplicates == 0
                      ? ''
                      : duplicates == 1
                      ? 'Another project has this name. Both are kept; the list tells them apart by date.'
                      : '$duplicates projects have this name. The list tells them apart by date.',
                  counter: _nameLength > 160
                      ? '${_number.format(_nameLength)} / 200'
                      : null,
                ),
                const SizedBox(height: 16),
                _field(
                  context,
                  field: 'notes',
                  label: 'Notes',
                  controller: _notes,
                  focus: _notesFocus,
                  error: _notesError,
                  optional: true,
                  help: 'Style rules, sizes, anything an agent should know. Shown as plain text.',
                  counter: _notesLength > 15000
                      ? '${_number.format(_notesLength)} / 16,384'
                      : null,
                ),
                const SizedBox(height: 24),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AwButton(
                      onPressed: canSave ? submit : null,
                      primary: true,
                      child: const Text('Create project'),
                    ),
                    AwButton(
                      onPressed: saving ? null : cancel,
                      quiet: true,
                      child: const Text('Cancel'),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        'Ctrl+Enter to create, Esc to cancel',
                        style: awCaption.copyWith(
                          color: palette[AwColor.subtle],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    BuildContext context, {
    required String field,
    required String label,
    required TextEditingController controller,
    required FocusNode focus,
    required String? error,
    required String help,
    required String? counter,
    bool optional = false,
  }) {
    final palette = AwPalette.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: BorderSide(
        color: palette[error == null ? AwColor.controlLine : AwColor.errorEdge],
      ),
    );
    final hintStyle = awCaption.copyWith(
      color: palette[error == null ? AwColor.subtle : AwColor.errorInk],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(label, style: Theme.of(context).textTheme.labelLarge),
            const Spacer(),
            if (optional)
              Text(
                'Optional',
                style: TextStyle(color: palette[AwColor.subtle]),
              ),
          ],
        ),
        const SizedBox(height: 6),
        FocusRing(
          visible: focus.hasFocus,
          child: SizedBox(
            height: optional ? 120 : 36,
            child: Semantics(
              label: label,
              child: TextField(
                key: ValueKey('project-$field'),
                controller: controller,
                focusNode: focus,
                maxLines: optional ? null : 1,
                expands: optional,
                readOnly: saving,
                textAlignVertical: optional
                    ? TextAlignVertical.top
                    : TextAlignVertical.center,
                style: Theme.of(context).textTheme.bodyMedium,
                decoration: InputDecoration(
                  isDense: true,
                  border: border,
                  enabledBorder: border,
                  focusedBorder: border.copyWith(
                    borderSide: BorderSide(
                      color:
                          palette[error == null
                              ? AwColor.focus
                              : AwColor.errorEdge],
                    ),
                  ),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: optional ? 8 : 0,
                  ),
                ),
                onChanged: (_) => setState(() => _issues.remove(field)),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Semantics(
                liveRegion: error != null,
                child: Text(error ?? help, style: hintStyle),
              ),
            ),
            if (counter != null) ...[
              const SizedBox(width: 12),
              Text(counter, style: hintStyle),
            ],
          ],
        ),
      ],
    );
  }
}
