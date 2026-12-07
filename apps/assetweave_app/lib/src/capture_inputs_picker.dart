import 'dart:async';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'capture_workbench.dart';
import 'controls.dart';
import 'theme.dart';

final class CaptureInputsPicker extends StatefulWidget {
  const CaptureInputsPicker({
    super.key,
    required this.capture,
    required this.draft,
    required this.active,
    required this.onDone,
  });
  final CaptureWorkbench capture;
  final CaptureDraft draft;
  final bool active;
  final VoidCallback onDone;

  @override
  State<CaptureInputsPicker> createState() => _CaptureInputsPickerState();
}

final class _CaptureInputsPickerState extends State<CaptureInputsPicker> {
  final _assetFocus = FocusNode(debugLabel: 'Made-from asset');
  final _rowFocus = <String, FocusNode>{};
  var _targets = <InputTarget>[];
  InputTarget? _target;
  List<ArtifactSummary> _choices = const [];
  String? _cursor;
  int _loadId = 0;
  bool _hidden = false;
  bool _busy = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _assetFocus.requestFocus();
    });
    unawaited(_listTargets());
  }

  Future<void> _listTargets() async {
    try {
      final targets = await widget.capture.inputTargets();
      if (!mounted) return;
      setState(() {
        _targets = targets;
        _target = targets.firstOrNull;
      });
      await _load();
    } on Exception {
      _showError();
    }
  }

  void _showError() {
    if (!mounted) return;
    setState(() {
      _failed = true;
      _busy = false;
    });
  }

  Future<void> _load({bool append = false}) async {
    final target = _target;
    final load = ++_loadId;
    if (target == null) {
      setState(() => _busy = false);
      return;
    }
    final cursor = append ? _cursor : null;
    setState(() {
      _busy = true;
      _failed = false;
      if (!append) {
        _choices = const [];
        _cursor = null;
      }
    });
    try {
      final page = await widget.capture.inputArtworks(
        target,
        hidden: _hidden,
        cursor: cursor,
      );
      if (!mounted || load != _loadId) return;
      final seen = {for (final item in _choices) item.id};
      setState(() {
        _choices = [
          ..._choices,
          for (final item in page.items)
            if (seen.add(item.id)) item,
        ];
        _cursor = page.nextCursor;
        _busy = false;
      });
    } on Exception {
      if (load == _loadId) _showError();
    }
  }

  void _move(int step) {
    if (_choices.isEmpty) return;
    final current = _choices.indexWhere(
      (item) => _rowFocus[item.id]?.hasFocus ?? false,
    );
    final index = (current + step).clamp(0, _choices.length - 1);
    _rowFocus[_choices[index].id]?.requestFocus();
  }

  @override
  void dispose() {
    _assetFocus.dispose();
    for (final node in _rowFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    return Semantics(
      container: true,
      label: 'Pick made-from artwork',
      child: Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: palette[AwColor.chrome],
          border: Border.all(color: palette[AwColor.line]),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Asset',
                      isDense: true,
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        focusNode: _assetFocus,
                        value: _target?.asset.id,
                        isExpanded: true,
                        isDense: true,
                        hint: const Text('Pick an asset'),
                        onChanged: !widget.active || _targets.isEmpty
                            ? null
                            : (id) {
                                setState(
                                  () => _target = _targets.firstWhere(
                                    (target) => target.asset.id == id,
                                  ),
                                );
                                unawaited(_load());
                              },
                        items: [
                          for (final target in _targets)
                            DropdownMenuItem(
                              value: target.asset.id,
                              child: Text(
                                '${target.project.name} › ${target.asset.name}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Text('Include hidden', style: awCaption),
                Switch(
                  value: _hidden,
                  onChanged: widget.active
                      ? (value) {
                          setState(() => _hidden = value);
                          unawaited(_load());
                        }
                      : null,
                ),
              ],
            ),
            if (_busy) const LinearProgressIndicator(minHeight: 3),
            if (_failed)
              AwAlert(
                'Couldn’t load artwork.',
                'The library may be busy.',
                action: AwButton(
                  onPressed: () =>
                      unawaited(_targets.isEmpty ? _listTargets() : _load()),
                  child: const Text('Try again'),
                ),
              ),
            if (!_busy && !_failed && _choices.isEmpty)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('No artwork to add.'),
              ),
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                    _move(-1),
                const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                    _move(1),
              },
              child: Semantics(
                container: true,
                label: 'Artwork on this asset, newest first',
                child: Column(
                  children: [for (final entry in _choices) _row(entry)],
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (_cursor != null)
                  AwButton(
                    onPressed: !_busy && widget.active
                        ? () => unawaited(_load(append: true))
                        : null,
                    child: const Text('Load more'),
                  ),
                const SizedBox(width: 8),
                AwButton(
                  onPressed: widget.active ? widget.onDone : null,
                  child: const Text('Done'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(ArtifactSummary entry) {
    final selected = widget.draft.inputs.any(
      (item) => item.artifact.id == entry.id,
    );
    return CheckboxListTile(
      key: ValueKey(entry.id),
      focusNode: _rowFocus.putIfAbsent(entry.id, FocusNode.new),
      dense: true,
      value: selected,
      selected: selected,
      title: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: entry.hidden ? const Text('Hidden') : null,
      onChanged: widget.active
          ? (_) {
              final target = _target!;
              widget.capture.toggleInput(
                artifact: entry,
                asset: target.asset,
                project: target.project,
              );
            }
          : null,
    );
  }
}
