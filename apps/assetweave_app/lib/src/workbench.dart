import 'dart:async';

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
import 'media/media_inspector.dart';
import 'media/media_pane.dart';
import 'media/media_session.dart';
import 'preferences.dart';
import 'project_form.dart';
import 'project_panes.dart';
import 'theme.dart';

final class AssetWeaveApp extends StatelessWidget {
  const AssetWeaveApp({
    super.key,
    required this.session,
    required this.setTitle,
  });
  final CatalogSession session;
  final ValueChanged<String> setTitle;
  static final _light = workbenchTheme(Brightness.light);
  static final _dark = workbenchTheme(Brightness.dark);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    child: _Workbench(session: session, setTitle: setTitle),
    builder: (context, child) => MaterialApp(
      title: assetWeaveName,
      debugShowCheckedModeBanner: false,
      theme: _light,
      darkTheme: _dark,
      themeAnimationDuration: Duration.zero,
      themeMode: switch (session.theme) {
        ThemeChoice.system => ThemeMode.system,
        ThemeChoice.light => ThemeMode.light,
        ThemeChoice.dark => ThemeMode.dark,
      },
      home: child,
    ),
  );
}

final class _Workbench extends StatefulWidget {
  const _Workbench({required this.session, required this.setTitle});
  final CatalogSession session;
  final ValueChanged<String> setTitle;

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
  final _captureButton = FocusNode(debugLabel: 'Capture artwork');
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

  double get _treeHeight => _captures.assets.isEmpty
      ? _treeRowHeight
      : _treeRowHeight *
            (_captures.assets.length +
                _captures.slots.length +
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
    _io.listen((hover) {
      if (mounted) setState(() => _hover = hover);
    }, _drop);
    _updateTitle();
  }

  void _updateTitle() {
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
      if (_session.available && !_formVisible) {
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
        blocked: _captures.running || _captures.closing,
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
                  child: !_formVisible && _captures.draft != null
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
          DashedFrame(
            radius: 999,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.work_outline,
                    size: 14,
                    color: palette[AwColor.subtle],
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Game project',
                    style: awCaption.copyWith(color: palette[AwColor.subtle]),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'M2',
                    style: awCaption.copyWith(
                      color: palette[AwColor.subtle],
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          _ThemeMenu(session: _session),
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
            if (unavailable)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: AwAlert(
                  "Couldn't load projects.",
                  _session.loadError ?? 'The library is unavailable.',
                  action: AwButton(
                    onPressed: _session.working
                        ? null
                        : () => unawaited(_session.open()),
                    size: 28,
                    child: const Text('Try again'),
                  ),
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

  Widget _emptyContent(BuildContext context) {
    final state = _session.state;
    if (state == CatalogState.opening) return const SizedBox.shrink();
    final unavailable = state == CatalogState.unavailable;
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
                    unavailable
                        ? "Projects aren't available"
                        : empty
                        ? 'No projects yet'
                        : 'Pick a project',
                    style: type.headlineSmall,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  unavailable
                      ? "AssetWeave couldn't read the library. Try again to reopen it."
                      : empty
                      ? 'A project holds the art for one game: its assets, slots and the candidates you review.'
                      : "Choose a project on the left to see its details. New projects appear in the list as soon as they're saved.",
                  style: TextStyle(color: palette[AwColor.muted]),
                ),
                if (!unavailable) ...[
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
                            style: awMono.copyWith(
                              color: palette[AwColor.text],
                            ),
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
            child: Text(
              _session.libraryPath ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: awMono.copyWith(color: palette[AwColor.subtle]),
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
        ],
      ),
    );
  }

  List<Widget> _assetTree(BuildContext context) => [
    if (_captures.assets.isEmpty)
      const SizedBox(
        height: _treeRowHeight,
        child: Padding(
          padding: EdgeInsets.only(left: 20),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('No assets yet.', style: awCaption),
          ),
        ),
      ),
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
  ];

  Widget _treeRow(CaptureDestination target) => _dropBox(
    target.region,
    CaptureTreeRow(
      key: ValueKey(target.key),
      target: target,
      selected: _captures.destination?.key == target.key,
      arrivals: target.slot == null ? _captures.newOn(target.asset.id) : 0,
      candidateCount: _media.treeCounts[target.slot?.id]?.shown,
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
      (final destination?, _) when destination.slot != null => MediaPane(
        key: ValueKey(destination.slot!.id),
        media: _media,
        backdrop: backdrop,
        captureFocus: _captureButton,
        onCapture: () => unawaited(_pick()),
        onSave: _media.saveOriginal,
        active: !_formVisible,
      ),
      (final destination?, _) => ArtworkPane(
        key: ValueKey(destination.asset.id),
        capture: _captures,
        onPick: () => unawaited(_pick()),
        pickFocus: _captureButton,
      ),
      _ =>
        details == null
            ? _emptyContent(context)
            : ProjectDetail(project: details, backdrop: backdrop),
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
