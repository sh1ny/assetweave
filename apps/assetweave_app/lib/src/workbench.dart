import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport, RenderBox;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'capture_form.dart';
import 'capture_io.dart';
import 'capture_panels.dart';
import 'capture_workbench.dart';
import 'catalog_session.dart';
import 'controls.dart';
import 'core_host.dart';
import 'decision_commands.dart';
import 'media/export_widgets.dart';
import 'media/media_inspector.dart';
import 'media/media_pane.dart';
import 'media/media_session.dart';
import 'preferences.dart';
import 'project_form.dart';
import 'project_panes.dart';
import 'setup_draft.dart';
import 'setup_repair.dart';
import 'setup_startup.dart';
import 'setup_wizard.dart';
import 'theme.dart';
import 'workspace_commands.dart';
import 'workspace_forms.dart';

final class AssetWeaveApp extends StatelessWidget {
  const AssetWeaveApp({
    super.key,
    required CatalogSession this._session,
    required this.setTitle,
  }) : setup = null,
       onQuit = null,
       pickFolder = chooseSetupFolder;

  const AssetWeaveApp.desktop({
    super.key,
    required DesktopSetup this.setup,
    required this.setTitle,
    required VoidCallback this.onQuit,
    this.pickFolder = chooseSetupFolder,
  }) : _session = null;

  final CatalogSession? _session;
  final DesktopSetup? setup;
  final ValueChanged<String> setTitle;
  final VoidCallback? onQuit;
  final Future<String?> Function(String?) pickFolder;
  static final _light = workbenchTheme(Brightness.light);
  static final _dark = workbenchTheme(Brightness.dark);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: setup ?? _session!,
    builder: (context, _) {
      final session = setup?.catalog ?? _session;
      return ListenableBuilder(
        listenable: session ?? setup!,
        builder: (context, _) {
          final draft = setup?.draft;
          return MaterialApp(
            title: assetWeaveName,
            debugShowCheckedModeBanner: false,
            theme: _light,
            darkTheme: _dark,
            themeAnimationDuration: Duration.zero,
            themeMode: switch (session?.theme ?? ThemeChoice.system) {
              ThemeChoice.system => ThemeMode.system,
              ThemeChoice.light => ThemeMode.light,
              ThemeChoice.dark => ThemeMode.dark,
            },
            home: Stack(
              fit: StackFit.expand,
              children: [
                if (session != null)
                  Visibility(
                    visible: draft == null,
                    maintainState: true,
                    child: _Workbench(
                      key: ObjectKey(session),
                      session: session,
                      setTitle: setTitle,
                      setup: setup,
                      active: draft == null,
                      handoff: setup?.handoff ?? 0,
                    ),
                  ),
                Builder(
                  builder: (context) => AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 160),
                    transitionBuilder: (child, animation) => AnimatedBuilder(
                      animation: animation,
                      child: child,
                      builder: (context, child) {
                        final retiring =
                            animation.status == AnimationStatus.reverse;
                        return IgnorePointer(
                          ignoring: retiring,
                          child: ExcludeFocus(
                            excluding: retiring,
                            child: FadeTransition(
                              opacity: animation,
                              child: child,
                            ),
                          ),
                        );
                      },
                    ),
                    layoutBuilder: (current, previous) => Stack(
                      fit: StackFit.expand,
                      children: [...previous, ?current],
                    ),
                    child: draft == null
                        ? null
                        : SetupWizard(
                            key: ObjectKey(draft),
                            setup: setup!,
                            onQuit: onQuit!,
                            pickFolder: pickFolder,
                            setTitle: setTitle,
                          ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

final class _Workbench extends StatefulWidget {
  const _Workbench({
    super.key,
    required this.session,
    required this.setTitle,
    required this.setup,
    required this.active,
    required this.handoff,
  });
  final CatalogSession session;
  final ValueChanged<String> setTitle;
  final DesktopSetup? setup;
  final bool active;
  final int handoff;

  @override
  State<_Workbench> createState() => _WorkbenchState();
}

final class _WorkbenchState extends State<_Workbench> {
  static const _rowHeight = 48.0;
  static const _treeRowHeight = 36.0;
  final _new = FocusNode(debugLabel: 'New project');
  final _inspector = FocusNode(debugLabel: 'Inspector toggle');
  final _list = FocusNode(debugLabel: 'Project list');
  final _navScope = FocusScopeNode(
    debugLabel: 'Projects pane',
    skipTraversal: true,
  );
  final _contentScope = FocusScopeNode(
    debugLabel: 'Content pane',
    skipTraversal: true,
  );
  final _inspectorScope = FocusScopeNode(
    debugLabel: 'Inspector pane',
    skipTraversal: true,
  );
  final _scroll = ScrollController();
  final _form = GlobalKey<ProjectFormState>();
  var _captureForm = GlobalKey<ArtworkCaptureFormState>();
  (String, String?)? _shownDraft;
  final _workspaceDrafts = <(WorkspaceEdit, String), WorkspaceDraft>{};
  WorkspaceDraft? _shownEditor;
  ((String, String?), FocusNode)? _treeFocus;
  (String, String)? _createdSlotNotice;
  final _captureButton = FocusNode(debugLabel: 'Capture artwork');
  final _projectHeading = FocusNode(
    debugLabel: 'Project heading',
    skipTraversal: true,
  );
  final _io = WindowsCaptureIo();
  final _regions = <String, (GlobalKey, CaptureDropRefusal?)>{};
  CaptureHover? _hover;
  CaptureDestination? _focusedTarget;
  bool _publishingRegions = false;
  bool _clipInspector = false;
  bool _pickOpen = false;
  bool _checkDismissed = false;
  bool _checkExpanded = false;
  double _previousTreeHeight = _treeRowHeight;
  List<ProjectRecord> _previousRows = const [];
  String? _previousSelected;
  bool _compactInspector = false;
  bool _dockedInspector = true;
  bool _formVisible = false;
  String? _lastTitle;
  int _arrivalVersion = 0;
  List<String> _above = const [];

  CatalogSession get _session => widget.session;
  CaptureWorkbench get _captures => _session.captureWorkbench;
  MediaSession get _media => _session.mediaWorkbench;

  double get _treeHeight =>
      _treeRowHeight *
      (_captures.assets.length +
          _captures.slots.length +
          1 +
          (_captures.destination == null ? 0 : 1) +
          (_captures.hasMoreAssets ? 1 : 0) +
          (_captures.hasMoreSlots ? 1 : 0));

  @override
  void initState() {
    super.initState();
    _previousRows = _session.projects;
    _previousSelected = _session.selected?.id;
    _session.addListener(_changed);
    _captures.addListener(_captureChanged);
    _media.addListener(_mediaChanged);
    _scroll.addListener(_scheduleRegions);
    _afterFrame(
      () => _io.listen((hover) {
        if (mounted && widget.active) setState(() => _hover = hover);
      }, _drop),
    );
    _updateTitle();
  }

  @override
  void didUpdateWidget(_Workbench oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      _hover = null;
      if (widget.active) {
        _lastTitle = null;
        _updateTitle();
      }
      _scheduleRegions();
    }
    if (widget.handoff != oldWidget.handoff) _focusSetupProject();
  }

  void _focusSetupProject() => _afterFrame(() {
    if (!widget.active || _session.selected == null) return;
    _formVisible = false;
    _captures.showProject();
    _afterFrame(_projectHeading.requestFocus);
  });

  void _updateTitle() {
    if (!widget.active) return;
    final current = _session.selected;
    final title = current == null || _formVisible
        ? assetWeaveName
        : '${current.name} – $assetWeaveName';
    if (_lastTitle == title) return;
    _lastTitle = title;
    widget.setTitle(title);
  }

  void _changed() {
    final rows = _session.projects;
    final selected = _session.selected?.id;
    if (_arrivalVersion != _session.arrivalVersion) {
      _arrivalVersion = _session.arrivalVersion;
      if (_scroll.hasClients && _scroll.offset > 0) {
        final offset = _scroll.offset;
        final oldSelected = _previousRows.indexWhere(
          (row) => row.id == _previousSelected,
        );
        var anchorIndex = (offset ~/ _rowHeight).clamp(
          0,
          _previousRows.length - 1,
        );
        if (oldSelected >= 0 && anchorIndex > oldSelected) {
          anchorIndex = ((offset - _previousTreeHeight) ~/ _rowHeight).clamp(
            oldSelected,
            _previousRows.length - 1,
          );
        }
        final anchor = _previousRows[anchorIndex].id;
        final current = rows.indexWhere((row) => row.id == anchor);
        if (current != -1) {
          final intraRowOffset =
              offset -
              _top(anchorIndex, oldSelected, treeHeight: _previousTreeHeight);
          final selectedIndex = rows.indexWhere((row) => row.id == selected);
          _above = [
            for (var index = 0; index < current; index++)
              if (_session.arrivals.contains(rows[index].id)) rows[index].id,
          ];
          _afterFrame(
            () => _jump(_top(current, selectedIndex) + intraRowOffset),
          );
        }
      }
    }
    if (_session.arrivals.isEmpty) _above = const [];
    _previousRows = rows;
    _previousSelected = selected;
    _previousTreeHeight = _treeHeight;
    _updateTitle();
    setState(() {});
  }

  double _top(int index, int selectedIndex, {double? treeHeight}) =>
      index * _rowHeight +
      (selectedIndex >= 0 && index > selectedIndex
          ? treeHeight ?? _treeHeight
          : 0);

  void _captureChanged() {
    if (!mounted) return;
    final draft = _captures.draft?.destination.key;
    if (draft != _shownDraft) {
      _shownDraft = draft;
      _captureForm = GlobalKey<ArtworkCaptureFormState>();
    }
    _previousTreeHeight = _treeHeight;
    _scheduleRegions();
    setState(() {});
  }

  void _mediaChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _pick([CaptureDestination? target]) async {
    final destination =
        target ?? _captures.draft?.destination ?? _captures.destination;
    if (destination == null ||
        _captures.running ||
        !_session.available ||
        _pickOpen) {
      return;
    }
    _pickOpen = true;
    try {
      final filter = _captures.draft?.destination.key == destination.key
          ? _captures.draft!.kind.filter
          : CaptureFilter.detect;
      final files = await _io.pick(filter);
      if (!mounted || files == null) return;
      await _openFiles(destination, files);
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('AssetWeave could not open the file picker.'),
        ),
      );
    } finally {
      _pickOpen = false;
    }
  }

  Future<void> _openFiles(
    CaptureDestination target,
    CaptureFiles selection,
  ) async {
    if (!_session.available || _captures.running || _captures.closing) return;
    final files = await selection.inspect();
    if (!mounted ||
        !_session.available ||
        _captures.running ||
        _captures.closing ||
        _session.selected?.id != target.asset.projectId) {
      return;
    }
    if (_formVisible) setState(() => _formVisible = false);
    _captures.addFiles(target, files);
    _afterFrame(() => _captureForm.currentState?.focusFiles());
  }

  void _backToAsset() {
    _captures.showAsset();
    _afterFrame(_captureButton.requestFocus);
  }

  void _cancelCapture() {
    _captures.cancelDraft();
    _afterFrame(_captureButton.requestFocus);
  }

  Future<void> _drop(String region, CaptureFiles files) async {
    if (!widget.active) return;
    if (region == 'content') {
      if (_captures.draft?.destination ?? _captures.destination
          case final target?) {
        await _openFiles(target, files);
      }
      return;
    }
    for (final asset in _captures.assets) {
      final target = CaptureDestination(asset);
      if (target.region == region) {
        await _openFiles(target, files);
        return;
      }
    }
    if (_captures.destination?.asset case final asset?) {
      for (final slot in _captures.slots) {
        final target = CaptureDestination(asset, slot);
        if (target.region == region) {
          await _openFiles(target, files);
          return;
        }
      }
    }
  }

  Widget _dropBox(String region, Widget child, {CaptureDropRefusal? refusal}) {
    if (!_session.available || _formVisible) return child;
    final key = _regions[region]?.$1 ?? GlobalKey();
    _regions[region] = (key, refusal);
    return KeyedSubtree(key: key, child: child);
  }

  void _scheduleRegions() {
    if (_publishingRegions || !mounted) return;
    _publishingRegions = true;
    _afterFrame(() {
      _publishingRegions = false;
      _regions.removeWhere((_, region) => region.$1.currentContext == null);
      final zones = <CaptureDropRegion>[];
      if (widget.active && _session.available && !_formVisible) {
        for (final MapEntry(key: id, value: (key, refusal))
            in _regions.entries) {
          final object = key.currentContext?.findRenderObject();
          if (object is! RenderBox || !object.hasSize) continue;
          var bounds = object.localToGlobal(Offset.zero) & object.size;
          if (RenderAbstractViewport.maybeOf(object)
              case final RenderBox viewport) {
            bounds = bounds.intersect(
              viewport.localToGlobal(Offset.zero) & viewport.size,
            );
          }
          if (id == 'content' && _clipInspector) {
            bounds = Rect.fromLTRB(
              bounds.left,
              bounds.top,
              bounds.right - 320,
              bounds.bottom,
            );
          }
          if (!bounds.isEmpty) {
            zones.add(CaptureDropRegion(id, bounds, refusal: refusal));
          }
        }
      }
      unawaited(_setDropRegions(zones));
    });
  }

  Future<void> _setDropRegions(List<CaptureDropRegion> zones) async {
    try {
      await _io.setRegions(
        zones,
        blocked: !widget.active || _captures.running || _captures.closing,
      );
    } on MissingPluginException {
      // The widget test runner has no Windows shell.
    }
  }

  void _jump(double pixels) {
    if (!_scroll.hasClients) return;
    _scroll.jumpTo(
      pixels.clamp(0, _scroll.position.maxScrollExtent).toDouble(),
    );
  }

  void _afterFrame(VoidCallback action) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) action();
    });
  }

  void _showAbove() {
    final rows = _session.projects;
    final id = _above.first;
    final index = rows.indexWhere((row) => row.id == id);
    setState(() => _above = const []);
    if (index >= 0) {
      _afterFrame(
        () => _jump(
          _top(
            index,
            rows.indexWhere((row) => row.id == _session.selected?.id),
          ),
        ),
      );
    }
  }

  void _showForm() {
    if (_session.state == CatalogState.opening ||
        !_session.available ||
        _captures.running ||
        _captures.closing) {
      return;
    }
    setState(() => _formVisible = true);
    _updateTitle();
    _afterFrame(() => _form.currentState?.focusName());
  }

  void _hideForm() {
    setState(() => _formVisible = false);
    _updateTitle();
    _new.requestFocus();
  }

  WorkspaceDraft? get _editor {
    final draft = _shownEditor;
    if (_formVisible || draft == null) return null;
    final target = _captures.destination;
    final parent = switch (draft.kind) {
      WorkspaceEdit.asset || WorkspaceEdit.projectNotes =>
        target == null ? _session.selected?.id : null,
      WorkspaceEdit.slot || WorkspaceEdit.assetNotes => target?.asset.id,
    };
    return parent == draft.parentId ? draft : null;
  }

  void _editWorkspace(WorkspaceEdit kind) {
    final p = _session.selected;
    if (p == null ||
        !_session.available ||
        _captures.running ||
        _captures.closing) {
      return;
    }
    final a = _captures.destination?.asset;
    final (id, name, revision, notes) = switch (kind) {
      WorkspaceEdit.asset => (p.id, p.name, null, ''),
      WorkspaceEdit.projectNotes => (p.id, p.name, p.revision, p.notes),
      WorkspaceEdit.slot when a != null => (a.id, a.name, null, ''),
      WorkspaceEdit.assetNotes when a != null => (
        a.id,
        a.name,
        a.revision,
        a.notes,
      ),
      _ => (null, '', null, ''),
    };
    if (id == null) return;
    if (kind == WorkspaceEdit.asset && a != null) _captures.showProject();
    setState(() {
      _formVisible = false;
      _dockedInspector = _compactInspector = true;
      _shownEditor = _workspaceDrafts.putIfAbsent(
        (kind, id),
        () => WorkspaceDraft(kind, id, name, revision: revision, notes: notes),
      );
    });
  }

  bool _canSubmitWorkspace(WorkspaceDraft draft) =>
      _session.available &&
      !_captures.running &&
      !_captures.closing &&
      !draft.saving &&
      (draft.unknownAt == null ||
          (!_captures.viewLoading &&
              _captures.loadError == null &&
              _captures.catalogReadVersion > draft.unknownAt!));

  void _dismissWorkspace(WorkspaceDraft draft) {
    _workspaceDrafts.remove((draft.kind, draft.parentId));
    if (identical(_shownEditor, draft)) _shownEditor = null;
  }

  Future<void> _submitWorkspace(WorkspaceDraft draft) async {
    if (!_canSubmitWorkspace(draft) || draft.current != null) return;
    final length = draft.name.trim().length;
    setState(() {
      draft.nameIssue = !draft.creating
          ? null
          : length == 0
          ? 'Enter a name for the ${draft.subject}.'
          : length > 200
          ? 'Use 200 characters or fewer. This has $length.'
          : null;
      draft.notesIssue = draft.notes.length > 16384
          ? 'Use 16,384 characters or fewer.'
          : null;
      draft.failure = null;
      draft.duplicateId = draft.duplicateName = null;
    });
    if (draft.nameIssue != null || draft.notesIssue != null) return;
    final asset = _captures.destination?.asset;
    setState(() => draft.saving = true);
    try {
      final result = switch (draft.kind) {
        WorkspaceEdit.asset => await _captures.workspace(
          CreateWorkspaceAsset(
            draft.parentId,
            CreateCatalogInput(name: draft.name, notes: draft.notes),
          ),
        ),
        WorkspaceEdit.slot => await _captures.workspace(
          CreateWorkspaceSlot(
            draft.parentId,
            CreateCatalogInput(name: draft.name),
          ),
        ),
        WorkspaceEdit.projectNotes => await _captures.workspace(
          EditWorkspaceProjectNotes(
            draft.parentId,
            UpdateProjectInput(
              expectedRevision: draft.revision!,
              notes: draft.notes,
            ),
          ),
        ),
        WorkspaceEdit.assetNotes => await _captures.workspace(
          EditWorkspaceAssetNotes(
            draft.parentId,
            UpdateCatalogInput(
              expectedRevision: draft.revision!,
              notes: draft.notes,
            ),
          ),
        ),
      };
      if (!mounted) return;
      final stillHere = identical(_editor, draft);
      setState(() => _dismissWorkspace(draft));
      if (!stillHere) return;
      switch (result) {
        case AssetRecord() when draft.kind == WorkspaceEdit.asset:
          final refresh = _captures.openCreatedAsset(result);
          _focusTree(CaptureDestination(result));
          await refresh;
        case SlotRecord():
          final refresh = _captures.openCreatedSlot(asset!, result);
          setState(
            () => _createdSlotNotice = (
              result.id,
              'Created ${result.name} in ${asset.name}. Capture artwork into it, or ask an agent to.',
            ),
          );
          _focusTree(CaptureDestination(asset, result));
          await refresh;
        case ProjectRecord():
          _session.selectFromSetup(result, created: false);
          _afterFrame(_projectHeading.requestFocus);
        case AssetRecord():
          await _captures.refresh();
      }
    } on CoreBusy {
      draft.unknownAt = null;
      draft.failure = 'The library is busy right now. Your draft is still here. Try again in a moment.';
    } on CoreHostLost {
      draft.unknownAt = _captures.catalogReadVersion;
      draft.failure = draft.creating
          ? 'The ${draft.subject} may have been created. Check the refreshed list before saving again.'
          : 'The notes may have been saved. Check the refreshed record before saving again.';
    } on AssetWeaveError catch (error) {
      draft.unknownAt = null;
      final current = error.current;
      if (error.code == AssetWeaveErrorCode.conflict && current != null) {
        if (draft.kind == WorkspaceEdit.slot) {
          final otherId = current['id'] as String;
          final otherName = current['name'] as String;
          draft.duplicateId = otherId;
          draft.duplicateName = otherName;
          draft.failure =
              '${draft.parentName} already has a slot called $otherName. Slot names count as the same when they differ only in case or spacing. Nothing was created.';
        } else {
          draft.current = current;
        }
      } else {
        for (final issue in error.issues ?? const <ValidationIssue>[]) {
          if (issue.path == 'name') draft.nameIssue = issue.message;
          if (issue.path == 'notes') draft.notesIssue = issue.message;
        }
        if (draft.nameIssue == null && draft.notesIssue == null) {
          draft.failure = error.message;
        }
      }
    } finally {
      if (mounted) setState(() => draft.saving = false);
    }
  }

  Future<void> _openDuplicate(WorkspaceDraft draft) async {
    final id = draft.duplicateId;
    final asset = _captures.destination?.asset;
    if (id == null || asset == null) return;
    try {
      final slot = await _captures.workspace(ReadWorkspaceSlot(id));
      if (!mounted || !identical(_editor, draft)) return;
      setState(() => _dismissWorkspace(draft));
      final refresh = _captures.openCreatedSlot(asset, slot);
      _focusTree(CaptureDestination(asset, slot));
      await refresh;
    } on Exception {
      if (mounted) {
        setState(() => draft.failure = "Couldn't open that slot. Try again.");
      }
    }
  }

  void _focusTree(CaptureDestination target) {
    final label = target.slot == null ? 'Asset' : 'Slot';
    final node = FocusNode(debugLabel: '$label ${target.label}');
    final previous = _treeFocus?.$2;
    setState(() => _treeFocus = (target.key, node));
    _afterFrame(() {
      previous?.dispose();
      void request() {
        if (node.context case final context?) {
          node.requestFocus();
          unawaited(
            Scrollable.ensureVisible(
              context,
              alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
            ),
          );
        }
      }

      if (node.context == null && _scroll.hasClients) {
        final index = _session.projects.indexWhere(
          (row) => row.id == target.asset.projectId,
        );
        if (index >= 0) {
          _jump(_top(index, index));
          _afterFrame(request);
        }
      } else {
        request();
      }
    });
  }

  void _select(ProjectRecord row, {bool scroll = false}) {
    if ((_form.currentState?.saving ?? false) || _captures.running) return;
    setState(() => _formVisible = false);
    _captures.showProject();
    _session.select(row);
    _updateTitle();
    _list.requestFocus();
    if (!scroll) return;
    _afterFrame(() {
      if (!_scroll.hasClients) return;
      final index = _session.projects.indexWhere((item) => item.id == row.id);
      if (index < 0) return;
      final top = _top(index, index);
      final bottom = top + _rowHeight;
      final offset = _scroll.offset;
      final viewport = _scroll.position.viewportDimension;
      if (top < offset) {
        _jump(top);
      } else if (bottom > offset + viewport) {
        _jump(bottom - viewport);
      }
    });
  }

  void _moveSelection(int? step, {bool last = false}) {
    final rows = _session.projects;
    if (rows.isEmpty) return;
    final current = rows.indexWhere((row) => row.id == _session.selected?.id);
    final index = step == null
        ? (last ? rows.length - 1 : 0)
        : (current + step).clamp(0, rows.length - 1);
    _select(rows[index], scroll: true);
  }

  void _toggleInspector(bool compact) {
    setState(() {
      if (compact) {
        _compactInspector = !_compactInspector;
      } else {
        _dockedInspector = !_dockedInspector;
      }
    });
    if (compact && _compactInspector) {
      _afterFrame(_inspectorScope.requestFocus);
    } else if (compact || !_dockedInspector) {
      _inspector.requestFocus();
    }
  }

  void _cyclePanes(int direction, bool inspectorVisible) {
    final scopes = [
      _navScope,
      _contentScope,
      if (inspectorVisible) _inspectorScope,
    ];
    final current = scopes.indexWhere((scope) => scope.hasFocus);
    final next = current == -1
        ? (direction > 0 ? 0 : scopes.length - 1)
        : (current + direction) % scopes.length;
    if (next == 0) {
      (_session.projects.isEmpty ? _new : _list).requestFocus();
    } else if (next == 1 && _formVisible) {
      _form.currentState?.focusName();
    } else {
      scopes[next].requestFocus();
    }
  }

  @override
  void dispose() {
    _captures.removeListener(_captureChanged);
    _media.removeListener(_mediaChanged);
    _io.dispose();
    _captureButton.dispose();
    _projectHeading.dispose();
    _treeFocus?.$2.dispose();
    _session.removeListener(_changed);
    _new.dispose();
    _inspector.dispose();
    _list.dispose();
    _navScope.dispose();
    _contentScope.dispose();
    _inspectorScope.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final (
        navWidth,
        inspectorWidth,
        compact,
      ) = switch (constraints.maxWidth) {
        >= 1680 => (272.0, 360.0, false),
        >= 1280 => (256.0, 304.0, false),
        _ => (240.0, 320.0, true),
      };
      final inspectorVisible = compact ? _compactInspector : _dockedInspector;
      _clipInspector = compact && inspectorVisible;
      _scheduleRegions();
      final palette = AwPalette.of(context);
      final backdrop =
          _session.backdrop ??
          (Theme.of(context).brightness == Brightness.dark
              ? StageBackdrop.darkChecker
              : StageBackdrop.lightChecker);
      final details = _formVisible ? null : _session.selected;
      final editor = _editor;
      final asset = _captures.destination?.asset;
      final inspector = inspectorVisible
          ? SizedBox(
              key: const ValueKey('inspector'),
              width: inspectorWidth,
              child: FocusScope(
                node: _inspectorScope,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette[AwColor.chrome],
                    border: Border(
                      left: BorderSide(color: palette[AwColor.line]),
                    ),
                    boxShadow: compact
                        ? [
                            BoxShadow(
                              color: palette[AwColor.shadow],
                              blurRadius: 24,
                              offset: const Offset(-8, 0),
                            ),
                          ]
                        : null,
                  ),
                  child: editor != null
                      ? WorkspaceEditor(
                          key: ObjectKey(editor),
                          draft: editor,
                          enabled: _canSubmitWorkspace(editor),
                          submit: () => _submitWorkspace(editor),
                          cancel: () =>
                              setState(() => _dismissWorkspace(editor)),
                          openDuplicate: () =>
                              unawaited(_openDuplicate(editor)),
                          keepLatest: () {
                            setState(() => _dismissWorkspace(editor));
                            unawaited(_session.pollNow());
                            unawaited(_captures.refresh());
                          },
                          adoptLatest: () => setState(() {
                            editor.revision =
                                editor.current!['revision'] as int;
                            editor.current = null;
                          }),
                          targetHint: editor.kind == WorkspaceEdit.slot
                              ? (name) => _captures.exports.read(
                                  ReadDefaultExportTargetHint(
                                    editor.parentId,
                                    slotName: name,
                                    format: ExportTargetFormat.png,
                                  ),
                                )
                              : null,
                          close: compact ? () => _toggleInspector(true) : null,
                        )
                      : !_formVisible && _captures.draft != null
                      ? CaptureInspector(
                          draft: _captures.draft!,
                          slots: _captures.slots,
                          onClose: compact
                              ? () => _toggleInspector(true)
                              : null,
                        )
                      : !_formVisible &&
                            (_media.slot != null || _media.viewer != null)
                      ? MediaInspector(
                          media: _media,
                          backdrop: backdrop,
                          close: compact ? () => _toggleInspector(true) : null,
                        )
                      : InspectorPane(
                          project: details,
                          asset: _formVisible ? null : asset,
                          stage: !_formVisible && asset != null
                              ? _media.review.stage
                              : null,
                          count: asset != null
                              ? _captures.assetOverview?.slotCount
                              : _captures.projectOverview?.assetCount,
                          add: details == null
                              ? null
                              : () => _editWorkspace(
                                  asset == null
                                      ? WorkspaceEdit.asset
                                      : WorkspaceEdit.slot,
                                ),
                          editNotes: details == null
                              ? null
                              : () => _editWorkspace(
                                  asset == null
                                      ? WorkspaceEdit.projectNotes
                                      : WorkspaceEdit.assetNotes,
                                ),
                          backdrop: backdrop,
                          close: compact ? () => _toggleInspector(true) : null,
                          chooseBackdrop: (value) =>
                              unawaited(_session.chooseBackdrop(value)),
                        ),
                ),
              ),
            )
          : null;
      return CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.keyN, control: true):
              _showForm,
          const SingleActivator(LogicalKeyboardKey.keyI, control: true): () =>
              _toggleInspector(compact),
          if (!_formVisible &&
              (_captures.destination != null || _captures.assets.isNotEmpty))
            const SingleActivator(LogicalKeyboardKey.keyO, control: true): () =>
                unawaited(_pick(_focusedTarget)),
          const SingleActivator(LogicalKeyboardKey.f6): () =>
              _cyclePanes(1, inspectorVisible),
          const SingleActivator(LogicalKeyboardKey.f6, shift: true): () =>
              _cyclePanes(-1, inspectorVisible),
          if (_formVisible)
            const SingleActivator(
              LogicalKeyboardKey.enter,
              control: true,
            ): () =>
                unawaited(_form.currentState!.submit()),
          if (!_formVisible && _captures.draft != null)
            const SingleActivator(
              LogicalKeyboardKey.enter,
              control: true,
            ): () =>
                unawaited(_captureForm.currentState!.submit()),
          if (_formVisible ||
              _captures.draft != null ||
              _media.viewer != null ||
              (compact && inspectorVisible))
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (!_formVisible &&
                  _captures.draft == null &&
                  ((inspectorVisible && _media.cancelCorrection()) ||
                      _media.back())) {
                return;
              }
              if (compact &&
                  inspectorVisible &&
                  (_inspectorScope.hasFocus ||
                      (!_formVisible && _captures.draft == null))) {
                _toggleInspector(true);
              } else if (_formVisible) {
                _form.currentState?.cancel();
              } else {
                _captureForm.currentState?.escape();
              }
            },
        },
        child: Focus(
          autofocus: true,
          skipTraversal: true,
          child: Scaffold(
            body: Stack(
              children: [
                Column(
                  children: [
                    _toolbar(context, inspectorVisible, compact),
                    if (_session.settingsError case final error?)
                      AwAlert('Library settings', error),
                    if (widget.setup?.workbenchError case final error?)
                      AwAlert('AssetWeave setup', error),
                    if (widget.setup?.setupNotice case final message?)
                      _WorkbenchNotice(
                        'Setup finished',
                        message,
                        onDismiss: widget.setup!.dismissSetupNotice,
                      ),
                    if (widget.setup?.agentRepair case final repair?)
                      _RegistrationNotice(repair: repair),
                    if (!_checkDismissed &&
                        (_session.libraryCheck == LibraryCheck.findings ||
                            _session.libraryCheck == LibraryCheck.failed))
                      StartupLibraryNotice(
                        state: _session.libraryCheck,
                        counts: _session.recoveryCounts,
                        expanded: _checkExpanded,
                        onDetails: () =>
                            setState(() => _checkExpanded = !_checkExpanded),
                        onDismiss: () => setState(() {
                          _checkDismissed = true;
                          _checkExpanded = false;
                        }),
                      ),
                    Expanded(
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  key: const ValueKey('navigation'),
                                  width: navWidth,
                                  child: _navigation(context),
                                ),
                                Expanded(
                                  child: FocusScope(
                                    node: _contentScope,
                                    child: IndexedStack(
                                      index: _formVisible ? 1 : 0,
                                      sizing: StackFit.expand,
                                      children: [
                                        ExcludeFocus(
                                          excluding: _formVisible,
                                          child: _captureContent(
                                            context,
                                            details,
                                            backdrop,
                                          ),
                                        ),
                                        ExcludeFocus(
                                          excluding: !_formVisible,
                                          child: ProjectForm(
                                            key: _form,
                                            session: _session,
                                            onSaved: _hideForm,
                                            onCancel: _hideForm,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (!compact && inspector != null) inspector,
                              ],
                            ),
                          ),
                          if (compact && inspector != null)
                            Positioned(
                              top: 0,
                              right: 0,
                              bottom: 0,
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(begin: 0, end: 1),
                                duration:
                                    MediaQuery.disableAnimationsOf(context)
                                    ? Duration.zero
                                    : const Duration(milliseconds: 240),
                                curve: const Cubic(.2, 0, 0, 1),
                                child: inspector,
                                builder: (context, progress, child) =>
                                    Transform.translate(
                                      offset: Offset(24 * (1 - progress), 0),
                                      child: Opacity(
                                        opacity: progress,
                                        child: child,
                                      ),
                                    ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    _statusBar(context),
                  ],
                ),
                if (_session.announcement case final message?)
                  Positioned(
                    left: 0,
                    bottom: 0,
                    child: Semantics(
                      key: ValueKey(_session.announcementVersion),
                      container: true,
                      liveRegion: true,
                      label: message,
                      child: const SizedBox.square(dimension: 1),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _toolbar(BuildContext context, bool inspectorVisible, bool compact) {
    final palette = AwPalette.of(context);
    final crumb = _formVisible
        ? 'New project'
        : [
            ?((_media.viewer != null ? _media.facts?.project.name : null) ??
                _session.selected?.name),
            ?((_media.viewer != null ? _media.facts?.asset.name : null) ??
                _captures.destination?.asset.name),
            if (_captures.draft != null)
              'Capture artwork'
            else ...[
              if (_media.viewer == null || _media.viewer?.candidateId != null)
                ?_media.slot?.name,
              if (_media.viewer != null) ?_media.artworkName,
            ],
          ].join(' › ');
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: palette[AwColor.chrome],
        border: Border(bottom: BorderSide(color: palette[AwColor.line])),
      ),
      child: Row(
        children: [
          const SizedBox(width: 8),
          Text('Projects', style: TextStyle(color: palette[AwColor.muted])),
          if (crumb.isNotEmpty) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, size: 16, color: palette[AwColor.muted]),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text(
              crumb,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          if (widget.setup case final setup?) _GameChip(setup: setup),
          const SizedBox(width: 8),
          _ThemeMenu(session: _session),
          if (widget.setup case final setup?) ...[
            const SizedBox(width: 8),
            MenuAnchor(
              menuChildren: [
                MenuItemButton(
                  onPressed: () => unawaited(setup.openWizard()),
                  child: const Text('Run setup'),
                ),
              ],
              builder: (context, controller, _) => AwButton(
                label: 'Settings',
                icon: true,
                onPressed: () =>
                    controller.isOpen ? controller.close() : controller.open(),
                child: const Icon(Icons.settings_outlined),
              ),
            ),
          ],
          const SizedBox(width: 8),
          AwButton(
            label: 'Inspector',
            tooltip: 'Inspector (Ctrl+I)',
            toggled: inspectorVisible,
            icon: true,
            focusNode: _inspector,
            onPressed: () => _toggleInspector(compact),
            child: const Icon(Icons.vertical_split_outlined),
          ),
        ],
      ),
    );
  }

  Widget _navigation(BuildContext context) {
    final palette = AwPalette.of(context);
    final rows = _session.projects;
    final loading = _session.state == CatalogState.opening;
    final unavailable = _session.state == CatalogState.unavailable;
    final counts = <String, int>{};
    for (final row in rows) {
      counts.update(row.name, (count) => count + 1, ifAbsent: () => 1);
    }
    return FocusScope(
      node: _navScope,
      child: Container(
        decoration: BoxDecoration(
          color: palette[AwColor.chrome],
          border: Border(right: BorderSide(color: palette[AwColor.line])),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PaneHead(
              'Projects',
              count: loading || unavailable ? null : rows.length,
              action: AwButton(
                label: 'New project',
                tooltip: 'New project (Ctrl+N)',
                icon: true,
                onPressed: loading || unavailable ? null : _showForm,
                focusNode: _new,
                child: const Icon(Icons.add),
              ),
            ),
            if (loading)
              Semantics(
                label: 'Opening project list',
                child: Column(
                  children: [
                    for (final width in const [1.0, .6, 1.0])
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: width,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 17,
                            ),
                            child: Container(
                              height: 14,
                              decoration: BoxDecoration(
                                color: palette[AwColor.raised],
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              )
            else if (rows.isEmpty && !unavailable)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 12, 0),
                child: Text(
                  'No projects yet.',
                  style: TextStyle(color: palette[AwColor.subtle]),
                ),
              ),
            if (rows.isNotEmpty)
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CallbackShortcuts(
                        bindings: {
                          const SingleActivator(
                            LogicalKeyboardKey.arrowDown,
                          ): () =>
                              _moveSelection(1),
                          const SingleActivator(
                            LogicalKeyboardKey.arrowUp,
                          ): () =>
                              _moveSelection(-1),
                          const SingleActivator(LogicalKeyboardKey.home): () =>
                              _moveSelection(null),
                          const SingleActivator(LogicalKeyboardKey.end): () =>
                              _moveSelection(null, last: true),
                          const SingleActivator(LogicalKeyboardKey.enter): () =>
                              _moveSelection(0),
                        },
                        child: Focus(
                          onFocusChange: (_) => setState(() {}),
                          focusNode: _list,
                          child: Semantics(
                            label: 'Projects, ${rows.length} items',
                            child: ListView.builder(
                              key: const ValueKey('project-scroll'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              controller: _scroll,
                              itemCount:
                                  rows.length +
                                  (_session.hasMore ||
                                          _session.pageError != null
                                      ? 1
                                      : 0),
                              itemBuilder: (context, index) {
                                if (index == rows.length) {
                                  return Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        if (_session.pageError
                                            case final error?)
                                          AwAlert(
                                            "Couldn't load more projects.",
                                            error,
                                          ),
                                        if (_session.hasMore)
                                          AwButton(
                                            onPressed:
                                                _session.working || unavailable
                                                ? null
                                                : () => unawaited(
                                                    _session.loadMore(),
                                                  ),
                                            child: const Text('Load more'),
                                          ),
                                      ],
                                    ),
                                  );
                                }
                                final row = rows[index];
                                final selected =
                                    _session.selected?.id == row.id;
                                final focused =
                                    _list.hasFocus &&
                                    (selected ||
                                        (_session.selected == null &&
                                            index == 0));
                                final isNew = _session.arrivals.contains(
                                  row.id,
                                );
                                final meta = counts[row.name]! > 1
                                    ? 'Created ${displayDay(row.createdAt)} · ${row.id.substring(0, 8)}'
                                    : 'Updated ${displayDay(row.updatedAt)}';
                                return Column(
                                  key: ValueKey(row.id),
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _dropBox(
                                      'project:${row.id}',
                                      _ProjectRow(
                                        record: row,
                                        meta: meta,
                                        selected: selected,
                                        focused: focused,
                                        isNew: isNew,
                                        tinted: _session.tinted.contains(
                                          row.id,
                                        ),
                                        arrivalVersion: _arrivalVersion,
                                        onTap: () => _select(row),
                                        dropRefusal: _hoverFor(
                                          'project:${row.id}',
                                        )?.refusal,
                                      ),
                                      refusal: CaptureDropRefusal.noDestination,
                                    ),
                                    if (selected) ..._assetTree(context),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_above.isNotEmpty)
                      Positioned(
                        top: 2,
                        left: 0,
                        right: 0,
                        child: Align(
                          child: AwButton(
                            size: 26,
                            primary: true,
                            onPressed: _showAbove,
                            child: Text(
                              _above.length == 1
                                  ? '1 new project above'
                                  : '${_above.length} new projects above',
                              style: awCaption,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _libraryUnavailable(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final setup = widget.setup;
    final opened = _session.lastOpened?.toLocal();
    final localizations = MaterialLocalizations.of(context);
    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Semantics(
              role: SemanticsRole.alert,
              container: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'The library isn’t available',
                    style: theme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _session.loadError ??
                        'AssetWeave could not open this library.',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    setup?.libraryOverride == null
                        ? 'No replacement library was created. Check this library again or choose a library in setup.'
                        : DesktopSetup.overrideSwitchHint,
                  ),
                  if (_session.libraryPath case final path?) ...[
                    const SizedBox(height: 12),
                    Text('Library folder: $path', style: awMono),
                  ],
                  if (opened != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Last opened: ${localizations.formatMediumDate(opened)} at ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(opened))}',
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      AwButton(
                        primary: true,
                        onPressed: _session.working || setup?.busy == true
                            ? null
                            : () => unawaited(
                                setup?.checkAgain() ?? _session.open(),
                              ),
                        child: const Text('Check again'),
                      ),
                      if (setup != null)
                        AwButton(
                          onPressed: () => unawaited(
                            setup.openWizard(step: SetupStep.library),
                          ),
                          child: const Text('Run setup'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _emptyContent(BuildContext context) {
    final state = _session.state;
    if (state == CatalogState.opening) return const SizedBox.shrink();
    final empty = _session.projects.isEmpty;
    final palette = AwPalette.of(context);
    final type = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    empty ? 'No projects yet' : 'Pick a project',
                    style: type.headlineSmall,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  empty
                      ? 'A project holds the art for one game: its assets, slots and the candidates you review.'
                      : "Choose a project on the left to see its details. New projects appear in the list as soon as they're saved.",
                  style: TextStyle(color: palette[AwColor.muted]),
                ),
                const SizedBox(height: 16),
                AwButton(
                  primary: empty,
                  onPressed: _showForm,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add),
                      SizedBox(width: 8),
                      Text('New project'),
                    ],
                  ),
                ),
                if (empty) ...[
                  const SizedBox(height: 24),
                  Divider(height: 1, color: palette[AwColor.line]),
                  const SizedBox(height: 16),
                  Text(
                    'Working with an agent?',
                    style: type.labelLarge!.copyWith(
                      color: palette[AwColor.muted],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(
                          text: 'Ask it to create a project with ',
                        ),
                        TextSpan(
                          text: 'catalog_create_project',
                          style: awMono.copyWith(color: palette[AwColor.text]),
                        ),
                        const TextSpan(
                          text: '. It shows up in this list by itself.',
                        ),
                      ],
                    ),
                    style: type.bodySmall!.copyWith(
                      color: palette[AwColor.subtle],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusBar(BuildContext context) {
    final palette = AwPalette.of(context);
    final time = _session.lastChange;
    final (label, color) = switch (_session.state) {
      CatalogState.opening => ('Opening library…', AwColor.undecidedInk),
      CatalogState.unavailable => ('Library unavailable', AwColor.errorEdge),
      CatalogState.busy => ('Library busy · checking again', AwColor.errorEdge),
      CatalogState.refreshing => ('Change detected…', AwColor.undecidedInk),
      CatalogState.ready => (
        time == null
            ? 'Up to date'
            : 'Up to date · changed ${displayTime(time)}',
        AwColor.approvedInk,
      ),
    };
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: palette[AwColor.chrome],
        border: Border(top: BorderSide(color: palette[AwColor.line])),
      ),
      child: Row(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, bounds) => Row(
                children: [
                  Flexible(
                    child: Text(
                      _session.libraryPath ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: awMono.copyWith(color: palette[AwColor.subtle]),
                    ),
                  ),
                  if (_session.available &&
                      _session.state != CatalogState.opening &&
                      _session.disk != null) ...[
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: bounds.maxWidth),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 16),
                        child: Tooltip(
                          message: _session.disk!.tooltip,
                          preferBelow: false,
                          verticalOffset: 12,
                          constraints: const BoxConstraints(maxWidth: 360),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          textStyle: Theme.of(context).textTheme.bodySmall!
                              .merge(awCaption)
                              .copyWith(color: palette[AwColor.text]),
                          decoration: BoxDecoration(
                            color: palette[AwColor.raised],
                            border: Border.all(
                              color: palette[AwColor.placeholderLine],
                            ),
                            borderRadius: BorderRadius.circular(4),
                            boxShadow: [
                              BoxShadow(
                                color: palette[AwColor.shadow],
                                offset: const Offset(0, 6),
                                blurRadius: 16,
                              ),
                            ],
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _session.disk!.label,
                              maxLines: 1,
                              style: awCaption.copyWith(
                                color: palette[AwColor.subtle],
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 16),
          if (_session.libraryCheck == LibraryCheck.checking)
            const Padding(
              padding: EdgeInsets.only(right: 12),
              child: Text('Checking library…', style: awCaption),
            ),
          if (_session.libraryCheck == LibraryCheck.findings ||
              _session.libraryCheck == LibraryCheck.failed)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: AwButton(
                quiet: true,
                size: 24,
                label: _session.recoveryCounts == null
                    ? 'Library check could not finish. Show details.'
                    : 'Library check found ${_session.recoveryCounts!.total} items. Show details.',
                onPressed: () => setState(() {
                  _checkDismissed = false;
                  _checkExpanded = true;
                }),
                child: Text(
                  _session.recoveryCounts == null
                      ? 'Library check'
                      : 'Library check: ${_session.recoveryCounts!.total} found',
                  style: awCaption,
                ),
              ),
            ),
          if (_captures.announcement case final announcement?)
            Semantics(
              liveRegion: true,
              label: announcement,
              child: const SizedBox(width: 1, height: 1),
            ),
          if (_media.announcement case final announcement?)
            Semantics(
              liveRegion: true,
              label: announcement,
              child: const SizedBox(width: 1, height: 1),
            ),
          if (_media.review.announcement case final announcement?)
            Semantics(
              key: ValueKey(announcement),
              liveRegion: true,
              label: announcement,
              child: const SizedBox(width: 1, height: 1),
            ),
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette[color],
                    shape: BoxShape.circle,
                  ),
                  child: const SizedBox.square(dimension: 6),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: awCaption.copyWith(color: palette[AwColor.subtle]),
                ),
              ],
            ),
          ),
          if (_captures.exports.attention case final count?)
            Padding(
              padding: const EdgeInsets.only(left: 14),
              child: Text(
                count == 0
                    ? 'Exports up to date'
                    : '$count ${count == 1 ? 'export needs' : 'exports need'} attention',
                style: awCaption.copyWith(
                  color:
                      palette[count == 0
                          ? AwColor.muted
                          : AwColor.undecidedInk],
                ),
                semanticsLabel: count == 0
                    ? 'Exports up to date'
                    : '$count exports need attention',
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _assetTree(BuildContext context) => [
    for (final asset in _captures.assets) ...[
      _treeRow(CaptureDestination(asset)),
      if (_captures.destination?.asset.id == asset.id) ...[
        for (final slot in _captures.slots)
          _treeRow(CaptureDestination(asset, slot)),
        if (_captures.hasMoreSlots)
          SizedBox(
            height: _treeRowHeight,
            child: AwButton(
              quiet: true,
              onPressed: () => unawaited(_captures.loadMoreSlots()),
              child: const Text('Load more slots'),
            ),
          ),
        _treeAdd('New slot', WorkspaceEdit.slot, indent: 26),
      ],
    ],
    if (_captures.hasMoreAssets)
      SizedBox(
        height: _treeRowHeight,
        child: AwButton(
          quiet: true,
          onPressed: () => unawaited(_captures.loadMoreAssets()),
          child: const Text('Load more assets'),
        ),
      ),
    _treeAdd('New asset', WorkspaceEdit.asset, indent: 14),
  ];

  Widget _treeAdd(String label, WorkspaceEdit kind, {required double indent}) =>
      SizedBox(
        height: _treeRowHeight,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: EdgeInsets.only(left: indent),
            child: AwButton(
              quiet: true,
              onPressed: _session.available && !_captures.running
                  ? () => _editWorkspace(kind)
                  : null,
              child: Text('+ $label'),
            ),
          ),
        ),
      );

  Widget _treeRow(CaptureDestination target) => _dropBox(
    target.region,
    CaptureTreeRow(
      key: ValueKey(target.key),
      target: target,
      selected: _captures.destination?.key == target.key,
      arrivals: target.slot == null ? _captures.newOn(target.asset.id) : 0,
      candidateCount:
          _captures.assetOverview?.slots[target.slot?.id]?.counts.shown,
      exportAttention: target.slot == null
          ? (_captures.exports.asset(target.asset.id)?.attentionCount ?? 0) > 0
          : exportNeedsAttention(
              _captures.exports.status(target.slot!.id)?.state,
            ),
      focusNode: _treeFocus?.$1 == target.key ? _treeFocus?.$2 : null,
      hover: _hoverFor(target.region),
      enabled: _session.available && !_captures.running && !_captures.closing,
      onSelected: () {
        if (_formVisible) setState(() => _formVisible = false);
        unawaited(_captures.select(target.asset, target.slot));
      },
      onPick: () => unawaited(_pick(target)),
      onFocused: (value) {
        if (value) {
          _focusedTarget = target;
        } else if (_focusedTarget?.key == target.key) {
          _focusedTarget = null;
        }
      },
    ),
  );

  Widget _captureContent(
    BuildContext context,
    ProjectRecord? details,
    StageBackdrop backdrop,
  ) {
    if (_session.state == CatalogState.unavailable) {
      return _libraryUnavailable(context);
    }
    final target = _captures.destination;
    final hover = _hoverFor('content');
    final content = switch ((target, _captures.draft)) {
      (_, final draft?) => KeyedSubtree(
        key: ValueKey(draft.destination.key),
        child: ArtworkCaptureForm(
          key: _captureForm,
          draft: draft,
          capture: _captures,
          onPick: () => unawaited(_pick()),
          onBack: _backToAsset,
          onCancel: _cancelCapture,
        ),
      ),
      (final destination?, _) when destination.slot != null => Column(
        children: [
          if (_createdSlotNotice case (final id, final text)
              when id == destination.slot!.id)
            CapturePanel(
              title: 'Slot created',
              message: text,
              kind: CaptureNoticeKind.success,
            ),
          Expanded(
            child: MediaPane(
              key: ValueKey(destination.slot!.id),
              media: _media,
              backdrop: backdrop,
              captureFocus: _captureButton,
              onCapture: () => unawaited(_pick()),
              onSave: _media.saveOriginal,
              active: !_formVisible,
            ),
          ),
        ],
      ),
      (final destination?, _) => ArtworkPane(
        key: ValueKey(destination.asset.id),
        capture: _captures,
        media: _media,
        active: !_formVisible,
        onPick: () => unawaited(_pick()),
        pickFocus: _captureButton,
        backdrop: backdrop,
        newSlot: () => _editWorkspace(WorkspaceEdit.slot),
        openSlot: (slot) =>
            unawaited(_captures.select(destination.asset, slot)),
      ),
      _ =>
        details == null
            ? _emptyContent(context)
            : ProjectDetail(
                project: details,
                capture: _captures,
                newAsset: () => _editWorkspace(WorkspaceEdit.asset),
                openAsset: (asset) => unawaited(_captures.select(asset)),
                backdrop: backdrop,
                headingFocus: _projectHeading,
              ),
    };
    return _dropBox(
      'content',
      Stack(
        fit: StackFit.expand,
        children: [
          content,
          if (hover != null)
            Positioned.fill(child: _dropOverlay(context, hover, target)),
        ],
      ),
      refusal: target == null ? CaptureDropRefusal.noDestination : null,
    );
  }

  CaptureHover? _hoverFor(String region) {
    final hover = _hover;
    if (hover == null || hover.region != region || !_session.available) {
      return null;
    }
    return _captures.running
        ? (region: region, refusal: CaptureDropRefusal.busy)
        : hover;
  }

  Widget _dropOverlay(
    BuildContext context,
    CaptureHover hover,
    CaptureDestination? target,
  ) {
    final palette = AwPalette.of(context);
    final refused = hover.refusal != null;
    final (title, body) = switch (hover.refusal) {
      CaptureDropRefusal.busy => (
        'Wait for this capture to finish',
        'Then drop the files again.',
      ),
      CaptureDropRefusal.noDestination => (
        'Pick an asset first',
        'Drop the files on an asset or a slot in the list on the left.',
      ),
      null when target != null => (
        'Drop to capture to ${target.label}',
        'The files open in the form first. Nothing is saved yet.',
      ),
      null => (
        'Pick an asset first',
        'Drop the files on an asset or a slot in the list on the left.',
      ),
    };
    final edge = palette[refused ? AwColor.errorEdge : AwColor.selectionEdge];
    return IgnorePointer(
      child: ExcludeSemantics(
        child: ColoredBox(
          color: palette[refused ? AwColor.errorFill : AwColor.accentFill]
              .withValues(alpha: .92),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: DashedFrame(
              color: edge,
              strokeWidth: 2,
              child: Center(
                child: DefaultTextStyle(
                  style: TextStyle(
                    color:
                        palette[refused ? AwColor.errorInk : AwColor.accentInk],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        refused
                            ? Icons.block_outlined
                            : Icons.file_download_outlined,
                        color: edge,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(body),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class _ProjectRow extends StatelessWidget {
  const _ProjectRow({
    required this.record,
    required this.meta,
    required this.selected,
    required this.focused,
    required this.isNew,
    required this.tinted,
    required this.arrivalVersion,
    required this.onTap,
    this.dropRefusal,
  });
  final ProjectRecord record;
  final String meta;
  final bool selected;
  final bool focused;
  final bool isNew;
  final bool tinted;
  final int arrivalVersion;
  final VoidCallback onTap;
  final CaptureDropRefusal? dropRefusal;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final type = Theme.of(context).textTheme;
    final background = dropRefusal != null
        ? palette[AwColor.errorFill]
        : selected
        ? palette[AwColor.selectionFill]
        : Colors.transparent;
    final body = InkWell(
      canRequestFocus: false,
      excludeFromSemantics: true,
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      hoverColor: palette[AwColor.raised].withValues(alpha: .36),
      child: SizedBox(
        height: 48,
        child: Stack(
          children: [
            if (selected)
              Positioned(
                top: 10,
                bottom: 10,
                left: 0,
                width: 1,
                child: ColoredBox(color: palette[AwColor.selectionEdge]),
              ),
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            record.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.labelLarge!.copyWith(
                              color:
                                  palette[selected
                                      ? AwColor.selectionInk
                                      : AwColor.text],
                            ),
                          ),
                        ),
                        if (isNew) ...[
                          const SizedBox(width: 6),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: palette[AwColor.accentFill],
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              child: Text(
                                'New',
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 14 / 11,
                                  color: palette[AwColor.accentInk],
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      switch (dropRefusal) {
                        CaptureDropRefusal.busy =>
                          'Wait for this capture to finish',
                        CaptureDropRefusal.noDestination =>
                          'Drop on an asset or a slot',
                        null => meta,
                      },
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: awCaption.copyWith(
                        color:
                            palette[selected ? AwColor.muted : AwColor.subtle],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    Widget fill(Color color, Widget child) => Material(
      color: color,
      borderRadius: BorderRadius.circular(6),
      child: child,
    );
    return Semantics(
      label: '${record.name}, $meta${isNew ? ', new' : ''}',
      selected: selected,
      button: true,
      onTap: onTap,
      child: ExcludeSemantics(
        child: FocusRing(
          visible: focused,
          child: !tinted
              ? fill(background, body)
              : MediaQuery.disableAnimationsOf(context)
              ? fill(palette[AwColor.arrivalFill], body)
              : TweenAnimationBuilder<double>(
                  key: ValueKey(arrivalVersion),
                  tween: Tween(begin: 0, end: 1),
                  duration: CatalogSession.arrivalDuration,
                  child: body,
                  builder: (context, progress, child) {
                    final fade = ((progress - .55) / .45).clamp(0.0, 1.0);
                    final color = Color.lerp(
                      palette[AwColor.arrivalFill],
                      background,
                      const Cubic(.4, 0, .2, 1).transform(fade),
                    )!;
                    return fill(color, child!);
                  },
                ),
        ),
      ),
    );
  }
}

final class _GameChip extends StatelessWidget {
  const _GameChip({required this.setup});
  final DesktopSetup setup;

  @override
  Widget build(BuildContext context) {
    final status = setup.connection;
    final palette = AwPalette.of(context);
    final String label;
    if (status == null) {
      label = 'Connect a game project';
    } else {
      final type = status.link.engine == GameEngine.godot ? 'Godot' : 'Folder';
      label =
          '$type · ${status.link.name} · ${status.connected ? 'connected' : 'disconnected'}';
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: AwButton(
        label: label,
        tooltip: status == null ? label : '$label. Relink game project.',
        onPressed: setup.catalog?.available != true || setup.busy
            ? null
            : () => unawaited(setup.openWizard(step: SetupStep.game)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              status == null
                  ? Icons.link_outlined
                  : status.connected
                  ? Icons.check_circle_outline
                  : Icons.link_off,
              color: status == null
                  ? palette[AwColor.muted]
                  : palette[status.connected
                        ? AwColor.setupPassInk
                        : AwColor.setupWarningInk],
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: awCaption,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class _WorkbenchNotice extends StatelessWidget {
  const _WorkbenchNotice(
    this.title,
    this.message, {
    required this.onDismiss,
    this.action,
  });
  final String title;
  final String message;
  final VoidCallback? onDismiss;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        decoration: BoxDecoration(
          color: palette[AwColor.raised],
          border: Border(bottom: BorderSide(color: palette[AwColor.line])),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.info_outline, size: 16),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(message),
                ],
              ),
            ),
            if (action case final button?) ...[
              const SizedBox(width: 10),
              button,
            ],
            const SizedBox(width: 8),
            AwButton(
              onPressed: onDismiss,
              quiet: true,
              child: const Text('Dismiss'),
            ),
          ],
        ),
      ),
    );
  }
}

final class _RegistrationNotice extends StatelessWidget {
  const _RegistrationNotice({required this.repair});
  final AgentRepair repair;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: repair,
    builder: (context, _) {
      if (!repair.visible) return const SizedBox.shrink();
      final count = repair.offers.length;
      final fixed = repair.repaired;
      return _WorkbenchNotice(
        count == 0 ? 'Agent registrations' : 'Agent registrations need repair',
        [
          ?repair.problem,
          if (count != 0)
            '$count saved ${count == 1 ? 'registration points' : 'registrations point'} to an older install. Repair changes only the executable path.',
          if (fixed != null && fixed != 0)
            'Updated $fixed ${fixed == 1 ? 'registration' : 'registrations'}.',
          for (final failure in repair.failures)
            '${failure.location} · ${failure.file}: ${failure.reason}',
        ].join('\n'),
        onDismiss: repair.running ? null : repair.dismiss,
        action: count == 0
            ? null
            : AwButton(
                onPressed: repair.running
                    ? null
                    : () => unawaited(repair.repair()),
                child: Text(repair.running ? 'Repairing…' : 'Repair'),
              ),
      );
    },
  );
}

final class _ThemeMenu extends StatefulWidget {
  const _ThemeMenu({required this.session});
  final CatalogSession session;

  @override
  State<_ThemeMenu> createState() => _ThemeMenuState();
}

final class _ThemeMenuState extends State<_ThemeMenu> {
  final _focus = FocusNode(debugLabel: 'Theme menu');
  bool _expanded = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    return MenuAnchor(
      childFocusNode: _focus,
      alignmentOffset: const Offset(-140, 4),
      onOpen: () => setState(() => _expanded = true),
      onClose: () {
        if (!mounted) return;
        setState(() => _expanded = false);
        _focus.requestFocus();
      },
      style: MenuStyle(
        minimumSize: const WidgetStatePropertyAll(Size(200, 0)),
        backgroundColor: WidgetStatePropertyAll(palette[AwColor.surface]),
        shadowColor: WidgetStatePropertyAll(palette[AwColor.shadow]),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      menuChildren: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Text(
            'Theme',
            style: Theme.of(context).textTheme.labelSmall!
                .copyWith(color: palette[AwColor.subtle]),
          ),
        ),
        for (final (choice, label) in const [
          (ThemeChoice.system, 'Follow Windows'),
          (ThemeChoice.light, 'Light'),
          (ThemeChoice.dark, 'Dark'),
        ])
          MenuItemButton(
            autofocus: widget.session.theme == choice,
            leadingIcon: SizedBox(
              width: 16,
              child: widget.session.theme == choice
                  ? const Icon(Icons.check, size: 16)
                  : null,
            ),
            onPressed: () => unawaited(widget.session.chooseTheme(choice)),
            child: Text(label),
          ),
      ],
      builder: (context, controller, child) => AwButton(
        key: const ValueKey('theme-menu'),
        icon: true,
        label: 'Theme',
        expanded: _expanded,
        focusNode: _focus,
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        child: const Icon(Icons.brightness_6_outlined),
      ),
    );
  }
}
