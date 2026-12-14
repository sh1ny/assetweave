import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controls.dart';
import '../theme.dart';
import 'media_session.dart';
import 'review_widgets.dart' show DecisionAlert;

final class AssetStageControls extends StatelessWidget {
  const AssetStageControls(this.stage, {super.key});
  final AssetStageSession stage;

  @override
  Widget build(BuildContext context) => stage.draft == null
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Stage', style: awCaption),
            const SizedBox(height: 4),
            Text(stage.asset?.stage ?? 'Not set'),
            const SizedBox(height: 6),
            AwButton(
              key: const ValueKey('stage-change'),
              onPressed: stage.writing ? null : () => unawaited(stage.start()),
              child: Text(
                stage.asset?.stage == null ? 'Set stage…' : 'Change stage…',
              ),
            ),
          ],
        )
      : _StageForm(key: ValueKey(stage.asset?.id), stage: stage);
}

final class _StageForm extends StatefulWidget {
  const _StageForm({super.key, required this.stage});
  final AssetStageSession stage;
  @override
  State<_StageForm> createState() => _StageFormState();
}

final class _StageFormState extends State<_StageForm> {
  late final _name = TextEditingController(text: widget.stage.draft?.name);
  late final _reason = TextEditingController(text: widget.stage.draft?.reason);
  final _focus = FocusNode(debugLabel: 'Stage name');

  @override
  void dispose() {
    _focus.dispose();
    _name.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stage = widget.stage;
    final draft = stage.draft!;
    final canEdit = !stage.writing && draft.failure?.current == null;
    final canSave = canEdit && draft.name.trim().isNotEmpty;
    void cancel() => stage.resolve(keep: false);
    void save() => unawaited(stage.save());
    if (_name.text != draft.name) {
      _name.value = TextEditingValue(
        text: draft.name,
        selection: TextSelection.collapsed(offset: draft.name.length),
      );
    }
    return CallbackShortcuts(
      bindings: {
        if (canSave)
          const SingleActivator(LogicalKeyboardKey.enter, control: true): save,
        if (!stage.writing)
          const SingleActivator(LogicalKeyboardKey.escape): cancel,
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (draft.failure case final alert?)
            DecisionAlert(
              failure: alert,
              dismiss: alert.current == null ? null : cancel,
              adopt: alert.current == null
                  ? null
                  : () => stage.resolve(keep: true),
            ),
          TextField(
            key: const ValueKey('stage-name'),
            controller: _name,
            focusNode: _focus,
            autofocus: true,
            enabled: !stage.writing,
            decoration: const InputDecoration(labelText: 'Stage'),
            onChanged: (value) => stage.update(name: value),
          ),
          if (stage.suggestions.isNotEmpty)
            Wrap(
              spacing: 4,
              children: [
                for (final suggestion in stage.suggestions)
                  AwButton(
                    key: ValueKey('stage-suggestion-$suggestion'),
                    quiet: true,
                    onPressed: canEdit
                        ? () {
                            stage.update(name: suggestion);
                            _focus.requestFocus();
                          }
                        : null,
                    child: Text(
                      suggestion,
                      style: awCaption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          if (stage.suggestionsFailed)
            AwButton(
              quiet: true,
              onPressed: () => unawaited(stage.readSuggestions()),
              child: const Text('Retry stage suggestions', style: awCaption),
            ),
          const SizedBox(height: 4),
          TextField(
            key: const ValueKey('stage-reason'),
            controller: _reason,
            enabled: !stage.writing,
            maxLines: 2,
            maxLength: 16384,
            maxLengthEnforcement: MaxLengthEnforcement.none,
            decoration: const InputDecoration(labelText: 'Reason (optional)'),
            onChanged: (value) => stage.update(reason: value),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              AwButton(
                key: const ValueKey('stage-save'),
                primary: true,
                onPressed: canSave ? save : null,
                child: const Text('Save stage', style: awCaption),
              ),
              AwButton(
                quiet: true,
                onPressed: stage.writing ? null : cancel,
                child: const Text('Cancel', style: awCaption),
              ),
              if (stage.asset?.stage != null)
                AwButton(
                  key: const ValueKey('stage-clear'),
                  quiet: true,
                  onPressed: canEdit
                      ? () => unawaited(stage.save(clear: true))
                      : null,
                  child: const Text('Clear stage', style: awCaption),
                ),
            ],
          ),
          Text(
            'Up to 200 characters. Recorded as your decision in the app, revision ${draft.revision + 1}.',
            style: awCaption,
          ),
        ],
      ),
    );
  }
}
