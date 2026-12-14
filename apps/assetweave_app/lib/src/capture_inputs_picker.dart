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
  final _projects = <String, ProjectRecord>{};
  final _assets = <String, AssetRecord>{};
  final _choices = <String, ArtifactSummary>{};
  late ProjectRecord _project;
  AssetRecord? _asset;
  String? _projectCursor, _assetCursor, _artworkCursor;
  bool _hidden = false;
  bool _busy = false;
  Future<void> Function()? _retry;

  @override
  void initState() {
    super.initState();
    _project = widget.capture.catalog.selected!;
    final asset = widget.draft.destination.asset;
    _projects[_project.id] = _project;
    _asset = _assets[asset.id] = asset;
    unawaited(_run(_initial));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _assetFocus.requestFocus();
    });
  }

  Future<void> _initial() async {
    await _loadProjects(first: true);
    if (!mounted) return;
    await _loadAssets(first: true);
    if (!mounted) return;
    await _loadArtworks();
  }

  Future<void> _run(Future<void> Function() load) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _retry = null;
    });
    try {
      await load();
    } on Exception {
      if (mounted) _retry = load;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadProjects({bool first = false}) async {
    final page = await widget.capture.inputProjects(
      first ? null : _projectCursor,
    );
    if (!mounted) return;
    for (final item in page.items) {
      _projects[item.id] = item;
    }
    _projectCursor = page.cursor;
  }

  Future<void> _loadAssets({bool first = false}) async {
    final page = await widget.capture.inputAssets(
      _project.id,
      first ? null : _assetCursor,
    );
    if (!mounted) return;
    for (final item in page.items) {
      _assets[item.id] = item;
    }
    _assetCursor = page.nextCursor;
  }

  Future<void> _loadArtworks() async {
    final asset = _asset;
    if (asset == null) return;
    final page = await widget.capture.inputArtworks(
      asset.id,
      hidden: _hidden,
      cursor: _artworkCursor,
    );
    if (!mounted) return;
    for (final item in page.items) {
      _choices[item.id] = item;
    }
    _artworkCursor = page.nextCursor;
  }

  void _resetArtwork() {
    _choices.clear();
    _artworkCursor = null;
  }

  void _chooseProject(ProjectRecord project) {
    _project = project;
    _asset = null;
    _assets.clear();
    _assetCursor = null;
    _resetArtwork();
    unawaited(_run(_loadAssets));
  }

  void _chooseAsset(AssetRecord asset) {
    _asset = asset;
    _resetArtwork();
    unawaited(_run(_loadArtworks));
  }

  void _move(int step) {
    if (_choices.isEmpty) return;
    final entries = _choices.keys.toList();
    final current = entries.indexWhere(
      (id) => _rowFocus[id]?.hasFocus ?? false,
    );
    final index = (current + step).clamp(0, entries.length - 1);
    _rowFocus[entries[index]]?.requestFocus();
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
            _scopeSelectors(),
            Row(
              children: [
                const Text('Include hidden', style: awCaption),
                Switch(
                  value: _hidden,
                  onChanged: widget.active && !_busy
                      ? (value) {
                          _hidden = value;
                          _resetArtwork();
                          unawaited(_run(_loadArtworks));
                        }
                      : null,
                ),
              ],
            ),
            if (_busy) const LinearProgressIndicator(minHeight: 3),
            if (_retry case final retry?)
              AwAlert(
                'Couldn’t load artwork.',
                'The library may be busy.',
                action: AwButton(
                  onPressed: widget.active
                      ? () => unawaited(_run(retry))
                      : null,
                  child: const Text('Try again'),
                ),
              ),
            if (!_busy && _retry == null && _asset != null && _choices.isEmpty)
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
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    children: [
                      for (final entry in _choices.values) _row(entry),
                    ],
                  ),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (_artworkCursor != null)
                  AwButton(
                    onPressed: !_busy && widget.active
                        ? () => unawaited(_run(_loadArtworks))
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

  Widget _scopeSelectors() {
    final enabled = widget.active && !_busy;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _scope(
                key: const ValueKey('made-from-project'),
                label: 'Project',
                value: _project.id,
                items: [
                  for (final row in _projects.values) _option(row.id, row.name),
                ],
                change: enabled ? (id) => _chooseProject(_projects[id]!) : null,
              ),
              if (_projectCursor != null)
                AwButton(
                  onPressed: enabled
                      ? () => unawaited(_run(_loadProjects))
                      : null,
                  child: const Text('Load more projects'),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _scope(
                key: const ValueKey('made-from-asset'),
                focus: _assetFocus,
                label: 'Asset',
                value: _asset?.id,
                items: [
                  for (final row in _assets.values) _option(row.id, row.name),
                ],
                change: enabled && _assets.isNotEmpty
                    ? (id) => _chooseAsset(_assets[id]!)
                    : null,
              ),
              if (_assetCursor != null)
                AwButton(
                  onPressed: enabled
                      ? () => unawaited(_run(_loadAssets))
                      : null,
                  child: const Text('Load more assets'),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _scope({
    required Key key,
    required String label,
    required String? value,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String>? change,
    FocusNode? focus,
  }) => InputDecorator(
    decoration: InputDecoration(labelText: label, isDense: true),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        key: key,
        focusNode: focus,
        value: value,
        isExpanded: true,
        isDense: true,
        hint: Text('Pick ${label == 'Asset' ? 'an asset' : 'a project'}'),
        onChanged: change == null ? null : (id) => change(id!),
        items: items,
      ),
    ),
  );

  DropdownMenuItem<String> _option(String id, String label) => DropdownMenuItem(
    value: id,
    child: Text(label, overflow: TextOverflow.ellipsis),
  );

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
              widget.capture.toggleInput(
                artifact: entry,
                asset: _asset!,
                project: _project,
              );
            }
          : null,
    );
  }
}
