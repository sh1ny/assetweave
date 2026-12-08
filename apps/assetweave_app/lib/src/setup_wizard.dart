import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'setup_actions.dart';
import 'setup_draft.dart';
import 'setup_repair.dart';
import 'setup_startup.dart';
import 'theme.dart';

const _folders = MethodChannel('assetweave/capture');
Future<String?> chooseSetupFolder(String? start) =>
    _folders.invokeMethod<String>('chooseFolder', start);

final class SetupWizard extends StatefulWidget {
  const SetupWizard({
    super.key,
    required this.setup,
    required this.onQuit,
    required this.pickFolder,
    required this.setTitle,
  });
  final DesktopSetup setup;
  final VoidCallback onQuit;
  final Future<String?> Function(String? start) pickFolder;
  final ValueChanged<String> setTitle;

  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

final class _SetupWizardState extends State<SetupWizard> {
  DesktopSetup get _setup => widget.setup;
  late final SetupDraft _draft = _setup.draft!;
  final _rail = FocusNode(debugLabel: 'Setup steps');
  final _heading = FocusNode(debugLabel: 'Setup heading', skipTraversal: true);
  final _quit = FocusNode(debugLabel: 'Quit setup');
  final _picker = FocusNode(debugLabel: 'Choose folder');
  final _scroll = ScrollController();
  late final TextEditingController _name;
  late SetupStep _railStep;
  late bool _custom;
  String? _customLibrary;
  LibraryPreview? _library;
  final _projects = <ProjectRecord>[];
  String? _projectsCursor;
  bool _loadedProjects = false;
  bool? _exportExists;
  String? _gamePath;
  String? _exportPath;
  String? _gameError;
  String? _exportError;
  String? _error;
  bool _handleClose() {
    if (!identical(_setup.draft, _draft)) return false;
    _requestQuit();
    return true;
  }

  String? _hint;
  bool _running = false;
  bool _dialog = false;

  bool get _applied => _draft.finish != null;
  bool get _finished => _draft.finish?.stage == SetupFinishStage.done;
  bool get _busy => _running || _setup.busy;
  String? get _path =>
      _setup.libraryOverride ??
      (_custom ? _customLibrary : _setup.paths.defaultLibrary);
  bool get _currentLibrary =>
      _setup.catalog?.available == true &&
      _library?.location?.path == _setup.catalog?.libraryPath;
  bool get _missingOverride =>
      _setup.libraryOverride != null &&
      _library?.kind == LibraryPreviewKind.newLibrary &&
      !_library!.directoryExists;

  @override
  void initState() {
    super.initState();
    _setup.interceptClose = _handleClose;
    widget.setTitle(
      _draft.firstRun ? 'Set up AssetWeave' : 'Setup – AssetWeave',
    );
    final current = _setup.catalog?.libraryPath;
    _custom = current != null && current != _setup.paths.defaultLibrary;
    _customLibrary = _custom ? current : null;
    _name = TextEditingController(text: _draft.projectName);
    _railStep = _draft.step;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _heading.requestFocus();
      _run(() => _prepare(_draft.step));
    });
  }

  @override
  void dispose() {
    if (_setup.interceptClose == _handleClose) {
      _setup.interceptClose = null;
    }
    _rail.dispose();
    _heading.dispose();
    _quit.dispose();
    _picker.dispose();
    _scroll.dispose();
    _name.dispose();
    super.dispose();
  }

  void _run(Future<void> Function() action, {bool clear = true}) {
    if (_busy) return;
    setState(() {
      _running = true;
      if (clear) {
        _error = null;
        _hint = null;
      }
    });
    unawaited(_complete(action));
  }

  Future<void> _complete(Future<void> Function() action) async {
    try {
      await action();
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _error = error.message ?? 'Could not open the folder picker.',
        );
      }
    } on Exception catch (error) {
      if (mounted) setState(() => _error = setupError(error));
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _prepare(SetupStep step) async {
    switch (step) {
      case SetupStep.library:
        await _checkLibrary();
      case SetupStep.game:
        final restored = _draft.gameFolder;
        if (restored != null && _gamePath == null) {
          await _checkGame(restored, prefill: false);
        }
        if (mounted && !_loadedProjects) await _loadProjects();
      case SetupStep.export:
        if (_draft.gameFolder != null && _exportPath == null) {
          await _checkExport(_draft.exportRoot);
        }
      case SetupStep.welcome || SetupStep.agents || SetupStep.finish:
        break;
    }
  }

  void _focusStep() {
    if (!mounted || _setup.draft == null) return;
    setState(() => _railStep = _draft.step);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _heading.requestFocus();
  }

  Future<void> _go(SetupStep next) async {
    await _setup.advance(next);
    _focusStep();
    await _prepare(next);
  }

  Future<void> _checkLibrary() async {
    final path = _path;
    setState(() => _library = null);
    if (path == null) return;
    final result = await _setup.preview(path);
    if (mounted && _path == path) setState(() => _library = result);
  }

  Future<void> _checkGame(String path, {required bool prefill}) async {
    _gamePath = path;
    _gameError = null;
    final session = _setup.catalog!;
    try {
      final result = await session.setup(
        SetupAction.gameFolder(path, saved: !prefill),
      );
      if (!mounted) return;
      final changed = _draft.gameFolder != result.path;
      setState(() {
        _draft
          ..gameFolder = result.path
          ..gameName = result.name
          ..gameEngine = result.engine;
        if (changed) {
          if (prefill) _draft.furthest = SetupStep.game;
          _draft.exportRoot = 'art';
          _exportPath = _exportError = null;
          _exportExists = null;
        }
        if (prefill && _draft.createProject) {
          _draft.projectName = result.name;
          _name.text = result.name;
        }
      });
      if (prefill) await _setup.saveChoices();
    } on AssetWeaveError catch (error) {
      if (mounted) setState(() => _gameError = setupError(error));
    }
  }

  Future<void> _loadProjects() async {
    final page = await _setup.catalog!.setup(
      SetupAction.projects(_projectsCursor),
    );
    if (!mounted) return;
    setState(() {
      _projects.addAll(page.items);
      _projectsCursor = page.nextCursor;
      _loadedProjects = true;
    });
  }

  Future<void> _chooseProject(ProjectRecord project) async {
    final session = _setup.catalog!;
    final link = (await session.setup(SetupAction.link(project.id)))?.link;
    if (!mounted) return;
    if (link != null && project.id != session.selected?.id) {
      throw const AssetWeaveError.unavailable(
        'That project is already connected. Select it in the workbench to relink it.',
      );
    }
    final revisiting = project.id == _draft.projectId;
    setState(() {
      _draft
        ..createProject = false
        ..projectId = project.id
        ..projectName = project.name;
      if (!revisiting) _draft.expectedRevision = link?.revision;
      _name.text = project.name;
    });
    await _setup.saveChoices();
  }

  Future<void> _checkExport(String path) async {
    _exportPath = path;
    _exportError = null;
    try {
      final result = await _setup.catalog!.setup(
        SetupAction.exportRoot(_draft.gameFolder!, path),
      );
      if (!mounted) return;
      setState(() {
        _exportExists = result.exists;
        _draft.exportRoot = result.relativePath;
      });
      await _setup.saveChoices();
    } on AssetWeaveError catch (error) {
      if (mounted) setState(() => _exportError = setupError(error));
    }
  }

  void _pick() => _run(() async {
    final step = _draft.step;
    try {
      final start = step == SetupStep.export
          ? await _exportPickerStart()
          : null;
      if (!mounted) return;
      final path = await widget.pickFolder(start);
      if (!mounted || path == null) return;
      switch (step) {
        case SetupStep.library:
          _customLibrary = path;
          await _checkLibrary();
        case SetupStep.game:
          await _checkGame(path, prefill: true);
        case SetupStep.export:
          await _checkExport(path);
        default:
          break;
      }
    } finally {
      if (mounted) _picker.requestFocus();
    }
  });

  Future<String?> _exportPickerStart() async {
    final game = _draft.gameFolder;
    if (game == null) return null;
    try {
      return await _setup.catalog!.setup(SetupAction.savedGameFolder(game));
    } on AssetWeaveError catch (error) {
      if (error.code != AssetWeaveErrorCode.invalidRequest) rethrow;
      return null;
    }
  }

  void _edit(VoidCallback update) {
    setState(update);
    unawaited(_saveEdit());
  }

  Future<void> _saveEdit() async {
    try {
      await _setup.saveChoices();
    } on Exception catch (error) {
      if (mounted) setState(() => _error = setupError(error));
    }
  }

  String? get _block {
    if (_busy) return 'Wait for this step to finish.';
    return switch (_draft.step) {
      SetupStep.library when _missingOverride =>
        'Create the override folder first.',
      SetupStep.library when _library == null || !acceptsLibrary(_library!) =>
        'Choose a folder that passes the checks first.',
      SetupStep.game when _draft.gameFolder == null || _gameError != null =>
        'Choose a game folder that passes the checks first.',
      SetupStep.game
          when _draft.createProject && _draft.projectName.trim().isEmpty =>
        'Enter a name for the AssetWeave project.',
      SetupStep.game when !_draft.createProject && _draft.projectId == null =>
        'Choose an AssetWeave project.',
      SetupStep.export when _exportError != null || _exportExists == null =>
        'Choose an export folder inside the game folder.',
      _ => null,
    };
  }

  String get _primaryLabel => switch (_draft.step) {
    SetupStep.welcome => 'Start',
    SetupStep.library when _currentLibrary => 'Next',
    SetupStep.library when _setup.catalog?.available == true =>
      'Switch library',
    SetupStep.library
        when _library?.kind == LibraryPreviewKind.existing ||
            _library?.kind == LibraryPreviewKind.upgrade =>
      'Use this library',
    SetupStep.library => 'Create library',
    SetupStep.finish when _finished => 'Open AssetWeave',
    SetupStep.finish when _applied => 'Try again',
    SetupStep.finish => 'Finish setup',
    _ => 'Next',
  };

  void _primary() {
    if (_block case final reason?) {
      setState(() => _hint = reason);
      return;
    }
    _run(() async {
      switch (_draft.step) {
        case SetupStep.welcome:
          await _go(SetupStep.library);
        case SetupStep.library:
          try {
            await _setup.acceptLibrary(_path!, _library!);
          } on AssetWeaveError {
            if (mounted) await _checkLibrary();
            rethrow;
          }
          if (mounted && _setup.draft != null) {
            _focusStep();
            // A new library mounts its own wizard; a same-library Next reuses this one.
            if (_currentLibrary) await _prepare(_draft.step);
          }
        case SetupStep.game:
          await _go(SetupStep.export);
        case SetupStep.export:
          await _go(SetupStep.agents);
        case SetupStep.agents:
          await _go(SetupStep.finish);
        case SetupStep.finish:
          if (_finished) {
            await _setup.openWorkbench();
          } else {
            await _setup.finish();
            _focusStep();
          }
      }
    });
  }

  void _skip() => _run(() async {
    if (_draft.step == SetupStep.game) {
      _draft
        ..gameFolder = null
        ..gameEngine = null
        ..gameName = null;
      _gamePath = _gameError = _exportPath = _exportError = null;
      _exportExists = null;
      await _go(SetupStep.agents);
    } else {
      _draft.clients.clear();
      _draft.notes.clear();
      await _go(SetupStep.finish);
    }
  });

  void _startOver() => _run(_setup.startOver);

  void _requestQuit() {
    if (_setup.busy || _dialog) return;
    unawaited(_confirmQuit());
  }

  Future<void> _confirmQuit() async {
    _dialog = true;
    final discard = !_draft.firstRun && !_applied;
    final body = discard
        ? 'Unapplied choices will be discarded. Previously saved work stays in place.'
        : _setup.catalog?.available != true
        ? 'Nothing has been saved yet. Setup starts again next time you open AssetWeave.'
        : _applied
        ? 'AssetWeave keeps completed work and picks up from the saved Finish step next time.'
        : 'The library is ready and your choices so far are saved. Setup picks up from here next time you open AssetWeave.';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.pop(context),
        },
        child: AlertDialog(
          title: Text(discard ? 'Discard changes?' : 'Quit setup?'),
          content: Text(body),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context),
              child: const Text('Keep going'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(discard ? 'Discard changes' : 'Quit setup'),
            ),
          ],
        ),
      ),
    );
    _dialog = false;
    if (!mounted) return;
    if (confirmed != true) {
      _quit.requestFocus();
    } else if (discard) {
      _setup.discard();
    } else {
      widget.onQuit();
    }
  }

  static String _label(SetupStep step) => switch (step) {
    SetupStep.welcome => 'Welcome',
    SetupStep.library => 'Library',
    SetupStep.game => 'Game project',
    SetupStep.export => 'Export folder',
    SetupStep.agents => 'Agents',
    SetupStep.finish => 'Finish',
  };

  bool _canVisit(SetupStep step) =>
      !_busy &&
      !_applied &&
      step.index <= _draft.furthest.index &&
      (step != SetupStep.export || _draft.gameFolder != null);

  SetupStep? get _back {
    if (_applied || _draft.step == SetupStep.welcome) return null;
    if (_draft.step == SetupStep.agents && _draft.gameFolder == null) {
      return SetupStep.game;
    }
    return SetupStep.values[_draft.step.index - 1];
  }

  void _cycle(bool backwards) {
    if (_rail.hasFocus) {
      (backwards ? _quit : _heading).requestFocus();
    } else if (_quit.context
            ?.findAncestorWidgetOfExactType<FocusTraversalGroup>()
        case final footer?) {
      final inFooter =
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<FocusTraversalGroup>() ==
          footer;
      if (inFooter) {
        (backwards ? _heading : _rail).requestFocus();
      } else {
        (backwards ? _rail : _quit).requestFocus();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f6): () => _cycle(false),
        const SingleActivator(LogicalKeyboardKey.f6, shift: true): () =>
            _cycle(true),
        const SingleActivator(LogicalKeyboardKey.escape): _requestQuit,
      },
      child: Scaffold(
        body: FocusTraversalGroup(
          policy: ReadingOrderTraversalPolicy(),
          child: Row(
            children: [
              _stepRail(palette),
              Expanded(
                child: Material(
                  color: palette[AwColor.surface],
                  child: Column(
                    children: [
                      Expanded(
                        child: FocusTraversalGroup(child: _page(palette)),
                      ),
                      FocusTraversalGroup(child: _footer(palette)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stepRail(AwPalette palette) => Container(
    width: 248,
    decoration: BoxDecoration(
      color: palette[AwColor.chrome],
      border: Border(right: BorderSide(color: palette[AwColor.line])),
    ),
    padding: const EdgeInsets.fromLTRB(8, 24, 8, 16),
    child: Focus(
      focusNode: _rail,
      onFocusChange: (_) => setState(() => _railStep = _draft.step),
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown) {
          final delta = key == LogicalKeyboardKey.arrowUp ? -1 : 1;
          setState(
            () => _railStep =
                SetupStep.values[(_railStep.index + delta).clamp(
                  0,
                  SetupStep.values.length - 1,
                )],
          );
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.space) {
          if (_canVisit(_railStep)) _run(() => _go(_railStep));
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _draft.firstRun ? 'Set up AssetWeave' : 'Setup',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  _draft.firstRun
                      ? 'About two minutes.'
                      : 'Changes apply when you finish.',
                  style: awCaption.copyWith(color: palette[AwColor.subtle]),
                ),
              ],
            ),
          ),
          Semantics(
            label: 'Setup steps',
            explicitChildNodes: true,
            child: Column(
              children: [
                for (final step in SetupStep.values) _railRow(step, palette),
              ],
            ),
          ),
          const Spacer(),
          Divider(height: 1, color: palette[AwColor.line]),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Only the library is required. You can run setup again from Settings.',
              style: awCaption.copyWith(color: palette[AwColor.subtle]),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _railRow(SetupStep step, AwPalette palette) {
    final current = _draft.step == step;
    final reached = step.index <= _draft.furthest.index;
    final skipped =
        reached &&
        _draft.gameFolder == null &&
        (step == SetupStep.game || step == SetupStep.export);
    final label = _label(step);
    final status = current
        ? 'current step'
        : skipped
        ? (step == SetupStep.export ? 'not needed' : 'skipped')
        : reached
        ? 'done'
        : 'not started';
    final summary = reached
        ? switch (step) {
            SetupStep.library =>
              _setup.catalog?.available == true
                  ? _setup.catalog!.libraryPath
                  : null,
            SetupStep.game when !skipped => _draft.gameName,
            SetupStep.export when !skipped => _draft.displayExportRoot,
            SetupStep.agents when _draft.gameFolder != null =>
              _draft.clients.map(agentName).join(', '),
            _ => null,
          }
        : null;
    final icon = current
        ? Icons.radio_button_checked
        : skipped
        ? Icons.remove
        : reached
        ? Icons.check
        : Icons.circle_outlined;
    final visit = _canVisit(step);
    return Semantics(
      selected: current,
      label: '$label, $status${summary == null ? '' : ', $summary'}',
      enabled: visit,
      button: true,
      onTap: visit ? () => _run(() => _go(step)) : null,
      child: FocusRing(
        visible: _rail.hasFocus && _railStep == step,
        child: Material(
          color: current ? palette[AwColor.selectionFill] : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            canRequestFocus: false,
            excludeFromSemantics: true,
            onTap: visit ? () => _run(() => _go(step)) : null,
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 46),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 3,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        icon,
                        size: 16,
                        color: current
                            ? palette[AwColor.accent]
                            : reached && !skipped
                            ? palette[AwColor.setupPassInk]
                            : palette[AwColor.subtle],
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (summary != null || skipped)
                              Text(
                                summary ?? status,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: awCaption.copyWith(
                                  color: palette[AwColor.muted],
                                ),
                              ),
                          ],
                        ),
                      ),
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

  String get _headingText => switch (_draft.step) {
    SetupStep.welcome =>
      _draft.firstRun ? 'Set up AssetWeave' : 'Change your setup',
    SetupStep.library => 'Where should the library live?',
    SetupStep.game => 'Which game is this art for?',
    SetupStep.export => 'Where should exported art go?',
    SetupStep.agents =>
      _draft.gameFolder == null
          ? 'Coding agents'
          : 'Which coding agents should find AssetWeave?',
    SetupStep.finish when _finished => 'Setup finished',
    SetupStep.finish when _applied || _setup.busy =>
      _busy ? 'Finishing setup…' : 'Continue setup',
    SetupStep.finish => 'Ready to finish',
  };

  Widget _page(AwPalette palette) => Scrollbar(
    controller: _scroll,
    child: SingleChildScrollView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(56, 48, 56, 32),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_setup.resumed || (_applied && !_finished && !_busy))
                _resumeNotice(),
              Focus(
                focusNode: _heading,
                onKeyEvent: (_, event) {
                  if (event is KeyDownEvent &&
                      event.logicalKey == LogicalKeyboardKey.enter) {
                    _primary();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: Semantics(
                  header: true,
                  liveRegion: true,
                  label:
                      'Step ${_draft.step.index + 1} of 6: ${_label(_draft.step)}',
                  child: Text(
                    _headingText,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ...switch (_draft.step) {
                SetupStep.welcome => _welcome(),
                SetupStep.library => _libraryPage(),
                SetupStep.game => _gamePage(),
                SetupStep.export => _exportPage(),
                SetupStep.agents => _agentsPage(),
                SetupStep.finish => _finishPage(),
              },
              if (_error case final error?) ...[
                const SizedBox(height: 12),
                AwAlert('Could not continue setup', error),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  Widget _resumeNotice() => _SetupPanel(
    title: _setup.resumed
        ? 'Picking up where you left off'
        : 'Setup did not finish',
    detail: _applied
        ? 'AssetWeave keeps the work already completed. You can continue or start over without deleting the library or a created project.'
        : 'The library is ready${_draft.gameName == null ? '' : ' and ${_draft.gameName} is chosen'}. Nothing has been written to a game folder yet.',
    action: AwButton(
      onPressed: _busy ? null : _startOver,
      child: const Text('Start over'),
    ),
  );

  Widget _footer(AwPalette palette) => Container(
    height: 64,
    padding: const EdgeInsets.symmetric(horizontal: 24),
    decoration: BoxDecoration(
      color: palette[AwColor.chrome],
      border: Border(top: BorderSide(color: palette[AwColor.line])),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (_hint case final reason?)
          Semantics(
            liveRegion: true,
            child: Text(
              reason,
              key: const ValueKey('setup-blocked-reason'),
              style: awCaption.copyWith(color: palette[AwColor.muted]),
            ),
          ),
        Row(
          children: [
            AwButton(
              focusNode: _quit,
              quiet: true,
              blocked: _setup.busy,
              onPressed: _requestQuit,
              child: Text(
                _draft.firstRun || _applied ? 'Quit setup' : 'Cancel',
              ),
            ),
            const Spacer(),
            if (_back case final back?) ...[
              AwButton(
                onPressed: _busy ? null : () => _run(() => _go(back)),
                child: const Text('Back'),
              ),
              const SizedBox(width: 8),
            ],
            if (_draft.step == SetupStep.game ||
                (_draft.step == SetupStep.agents &&
                    _draft.gameFolder != null)) ...[
              AwButton(
                onPressed: _busy ? null : _skip,
                quiet: true,
                child: const Text('Skip for now'),
              ),
              const SizedBox(width: 8),
            ],
            AwButton(
              key: const ValueKey('setup-primary'),
              onPressed: _primary,
              primary: true,
              blocked: _block != null,
              child: Text(_primaryLabel),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _lede(String value) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Text(
      value,
      style: TextStyle(color: AwPalette.of(context)[AwColor.muted]),
    ),
  );

  Widget _subhead(String value) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
  );

  List<Widget> _welcome() => [
    _lede(
      _draft.firstRun
          ? 'AssetWeave keeps the art for your game in one library: every candidate image, where it came from, and which one you picked. When you select a candidate, its file goes into your game project. Coding agents can read and add to the same library.'
          : 'Change where the library lives, connect a game project, or pick which coding agents can reach AssetWeave. Your game and agent choices apply when you finish.',
    ),
    _subhead('Setup asks four things'),
    for (final (icon, label) in const [
      (Icons.storage_outlined, 'Where to keep the library. Required.'),
      (
        Icons.sports_esports_outlined,
        'Which game project the art is for. You can skip this.',
      ),
      (Icons.folder_outlined, 'Where exported art goes inside that project.'),
      (
        Icons.terminal,
        'Which coding agents should find AssetWeave. You can skip this.',
      ),
    ])
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            Icon(icon, size: 18),
            const SizedBox(width: 10),
            Expanded(child: Text(label)),
          ],
        ),
      ),
  ];

  List<Widget> _libraryPage() => [
    _lede(
      'The library holds the catalog and every image you keep. Choose a folder on a local drive outside any sync service. Syncing an open database can damage it.',
    ),
    if (_setup.libraryOverride case final override?)
      _SetupPanel(
        title: 'Folder from ASSETWEAVE_DATA_DIR',
        detail: '$override\n${DesktopSetup.overrideSwitchHint}',
      )
    else ...[
      if (_setup.catalog?.available == true)
        _SetupPanel(
          title: 'Library in use',
          detail: 'Choosing another folder switches AssetWeave to it. The current library stays where it is.',
        ),
      _Choice(
        title: 'Default folder',
        selected: !_custom,
        detail:
            '${_setup.paths.defaultLibrary ?? 'Default folder unavailable'}\nPrivate to your Windows account.',
        onTap: _busy || !_custom
            ? null
            : () => _run(() async {
                _custom = false;
                await _checkLibrary();
              }),
      ),
      _Choice(
        title: 'Another folder',
        selected: _custom,
        detail: 'A new or empty folder, or one that already holds an AssetWeave library.',
        onTap: _busy || _custom
            ? null
            : () => _run(() async {
                _custom = true;
                await _checkLibrary();
              }),
      ),
      if (_custom) _pathRow('Chosen folder', _customLibrary),
    ],
    if (_library case final result?)
      ..._libraryResult(result)
    else if (_running && _path != null)
      const _SetupPanel(title: 'Checking the folder…', icon: Icons.schedule),
  ];

  List<Widget> _libraryResult(LibraryPreview result) {
    final acceptable = acceptsLibrary(result) && !_missingOverride;
    final warning =
        acceptable &&
        result.checks[LibraryLocationRule.syncRoots] ==
            LibraryRuleState.incomplete;
    final projects = result.projectCount;
    final count = '$projects ${projects == 1 ? 'project' : 'projects'}';
    return [
      if (warning)
        _SetupPanel(
          title: 'AssetWeave could not check all synced folders',
          detail: _setup.libraryOverride == null
              ? 'Windows did not list every sync service. If one of them syncs this folder, choose another folder. If not, you can continue.'
              : 'Windows did not list every sync service. Continue only if this folder is not synced.',
          tone: _Tone.warning,
          icon: Icons.warning_amber_outlined,
        ),
      if (!acceptable)
        AwAlert(
          result.kind == LibraryPreviewKind.occupied
              ? 'This folder has other files in it'
              : 'This folder can’t hold the library',
          _missingOverride
              ? DesktopSetup.missingOverrideFolder
              : result.reason ?? 'Choose an empty folder, a new one, or a folder with an AssetWeave library.',
        )
      else if (result.kind == LibraryPreviewKind.upgrade)
        _SetupPanel(
          title: 'This library needs an upgrade',
          detail:
              'It has $count. AssetWeave upgrades the catalog when you continue.',
          tone: _Tone.pass,
          icon: Icons.check,
        )
      else if (result.kind == LibraryPreviewKind.existing)
        _SetupPanel(
          title: 'This folder already holds an AssetWeave library',
          detail: 'It has $count.',
          tone: _Tone.pass,
          icon: Icons.check,
        )
      else if (!warning)
        const _SetupPanel(
          title: 'This folder can hold the library',
          detail:
              'AssetWeave creates a new, empty library here when you continue.',
          tone: _Tone.pass,
          icon: Icons.check,
        ),
      if (result.kind != LibraryPreviewKind.occupied)
        ExpansionTile(
          key: ObjectKey(result),
          initiallyExpanded: warning || !acceptable,
          tilePadding: EdgeInsets.zero,
          title: const Text('What AssetWeave checks'),
          children: [
            Semantics(
              label: 'Location checks',
              explicitChildNodes: true,
              child: Column(
                children: [
                  for (final rule in LibraryLocationRule.values)
                    _checkRow(rule, result.checks[rule]),
                ],
              ),
            ),
          ],
        ),
      if (_custom && _setup.libraryOverride == null && acceptable)
        const _SetupPanel(
          title: 'Folder permissions',
          detail: 'AssetWeave doesn’t change permissions on a folder you choose. Anyone who can open this folder can read the library.',
        ),
    ];
  }

  Widget _checkRow(LibraryLocationRule rule, LibraryRuleState? state) {
    final palette = AwPalette.of(context);
    final label = switch (rule) {
      LibraryLocationRule.fixedDrive => 'On a fixed local drive',
      LibraryLocationRule.driveRoot => 'Not a whole drive',
      LibraryLocationRule.directory => 'A folder, not a file',
      LibraryLocationRule.parent => 'Parent folder exists',
      LibraryLocationRule.installDirectory =>
        'Outside the AssetWeave program folder',
      LibraryLocationRule.syncRoots =>
        'Not in OneDrive or another synced folder',
    };
    final (mark, labelState, ink) = switch (state) {
      LibraryRuleState.passed => (Icons.check, 'Passed', AwColor.setupPassInk),
      LibraryRuleState.failed => (
        Icons.error_outline,
        'Failed',
        AwColor.errorInk,
      ),
      LibraryRuleState.incomplete => (
        Icons.warning_amber_outlined,
        'Could not be fully checked',
        AwColor.setupWarningInk,
      ),
      null => (Icons.remove, 'Not checked', AwColor.subtle),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Icon(mark, size: 16, color: palette[ink]),
          const SizedBox(width: 8),
          Expanded(child: Text(label)),
          Text(labelState, style: awCaption.copyWith(color: palette[ink])),
        ],
      ),
    );
  }

  Widget _pathRow(String label, String? path) {
    final palette = AwPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              label: label,
              value: path ?? 'No folder chosen',
              child: ExcludeSemantics(
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    border: Border.all(color: palette[AwColor.controlLine]),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.folder_outlined,
                        size: 16,
                        color: palette[AwColor.muted],
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Tooltip(
                          message: path ?? '',
                          child: Text(
                            path ?? 'No folder chosen',
                            style: awMono,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          AwButton(
            focusNode: _picker,
            onPressed: _busy ? null : _pick,
            child: const Text('Choose folder…'),
          ),
        ],
      ),
    );
  }

  List<Widget> _gamePage() => [
    _lede(
      'Choose the folder where you work on the game, such as the folder that holds project.godot. You can also connect a plain folder.',
    ),
    _pathRow('Game folder', _gamePath ?? _draft.gameFolder),
    if (_gameError case final error?)
      AwAlert('This folder can’t be connected', error)
    else if (_draft.gameName case final name?)
      _SetupPanel(
        title: _draft.gameEngine == GameEngine.godot
            ? 'Godot project “$name”'
            : 'Folder “$name”',
        detail: _draft.gameEngine == GameEngine.godot
            ? 'Godot 4.x. Exports use res:// paths.'
            : 'AssetWeave treats this as a plain folder. Export paths are relative to it.',
        icon: _draft.gameEngine == GameEngine.godot
            ? Icons.sports_esports_outlined
            : Icons.folder_outlined,
      ),
    if (_draft.expectedRevision != null && !_draft.createProject)
      _SetupPanel(
        title: 'Relink ${_draft.projectName}',
        detail: 'Finish replaces this project’s saved game connection if you choose a different folder.',
      ),
    _subhead('AssetWeave project for this game'),
    _Choice(
      title: 'Create a new project',
      selected: _draft.createProject,
      onTap: _busy || _draft.createProject
          ? null
          : () => _edit(() {
              _draft
                ..createProject = true
                ..projectId = null
                ..expectedRevision = null
                ..projectName = _draft.gameName ?? '';
              _name.text = _draft.projectName;
            }),
    ),
    if (_draft.createProject)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Project name'),
          inputFormatters: [
            LengthLimitingTextInputFormatter(CreateProjectInput.maxNameLength),
          ],
          onChanged: (value) => _edit(() => _draft.projectName = value),
          onSubmitted: (_) => _primary(),
        ),
      ),
    _Choice(
      title: 'Use a project already in the library',
      selected: !_draft.createProject,
      detail: _loadedProjects && _projects.isEmpty
          ? 'This library has no projects yet.'
          : null,
      onTap: _busy || !_draft.createProject || _projects.isEmpty
          ? null
          : () => _edit(() {
              _draft
                ..createProject = false
                ..projectId = null
                ..expectedRevision = null;
            }),
    ),
    if (!_draft.createProject) ...[
      if (_draft.projectId != null) Text('Selected: ${_draft.projectName}'),
      for (final project in _projects)
        Align(
          alignment: Alignment.centerLeft,
          child: AwButton(
            quiet: true,
            toggled: _draft.projectId == project.id,
            onPressed: _busy ? null : () => _run(() => _chooseProject(project)),
            child: Text(project.name, overflow: TextOverflow.ellipsis),
          ),
        ),
      if (_projectsCursor != null)
        Align(
          alignment: Alignment.centerLeft,
          child: AwButton(
            onPressed: _busy ? null : () => _run(_loadProjects),
            child: const Text('Load more projects'),
          ),
        ),
    ],
    if (_draft.gameFolder == null)
      _lede('You can connect a game later from Settings › Run setup.'),
  ];

  List<Widget> _exportPage() => [
    _lede(
      'When you select a candidate for a slot, AssetWeave writes its file into this folder of ${_draft.gameName ?? 'the game'}. Each slot can use its own subfolder later.',
    ),
    _pathRow(
      'Export folder',
      _exportError == null ? _draft.displayExportRoot : _exportPath,
    ),
    if (_exportError case final error?)
      AwAlert('Exported art can’t go here', error)
    else if (_exportExists != null)
      _SetupPanel(
        title: 'Inside ${_draft.gameName ?? 'the game folder'}',
        detail: _exportExists!
            ? 'AssetWeave adds its files next to what is already here.'
            : 'This folder doesn’t exist yet. AssetWeave creates it with the first export.',
        tone: _Tone.pass,
        icon: Icons.check,
      ),
  ];

  List<Widget> _agentsPage() {
    final game = _draft.gameName;
    if (_draft.gameFolder == null) {
      return [
        _lede(
          'Agents find AssetWeave through a config file in the game folder, so this step needs a game project.',
        ),
        _SetupPanel(
          title: 'You skipped the game project',
          detail: 'Connect one now, or connect one later from Settings › Run setup.',
          action: AwButton(
            onPressed: _busy ? null : () => _run(() => _go(SetupStep.game)),
            child: const Text('Connect one now'),
          ),
        ),
      ];
    }
    return [
      _lede(
        'AssetWeave adds its entry to a config file in ${game ?? 'your game folder'} for each agent you pick. Other entries in those files stay as they are.',
      ),
      for (final client in AgentClient.values)
        _Choice(
          title: agentName(client),
          detail: 'Writes ${client.projectConfigPath}',
          checkbox: true,
          selected: _draft.clients.contains(client),
          onTap: _busy
              ? null
              : () => _edit(() {
                  if (!_draft.clients.remove(client)) {
                    _draft.clients.add(client);
                  }
                }),
        ),
      _subhead('These files hold paths on this PC'),
      _Choice(
        title: 'Keep them out of git',
        detail: 'Recommended. Adds them to .gitignore.',
        selected: _draft.ignoreConfigs,
        onTap: _busy ? null : () => _edit(() => _draft.ignoreConfigs = true),
      ),
      _Choice(
        title: 'Commit them',
        detail: 'Other machines get paths that don’t exist there.',
        selected: !_draft.ignoreConfigs,
        onTap: _busy ? null : () => _edit(() => _draft.ignoreConfigs = false),
      ),
      _subhead('Agent instructions'),
      for (final note in AgentNoteFile.values)
        _Choice(
          title: 'Add an AssetWeave section to ${note.fileName}',
          checkbox: true,
          selected: _draft.notes.contains(note),
          onTap: _busy
              ? null
              : () => _edit(() {
                  if (!_draft.notes.remove(note)) _draft.notes.add(note);
                }),
        ),
    ];
  }

  List<Widget> _finishPage() {
    final choice = _draft;
    final progress = choice.finish;
    if (_finished) {
      final successful = progress!.clientResults.entries.where(
        (entry) => setupFileSucceeded(entry.value),
      );
      return [
        _lede(
          choice.gameFolder == null
              ? 'Your library is ready. You can connect a game later.'
              : 'The game folder ${choice.gameName} is connected. Selected art goes to ${choice.displayExportRoot}.',
        ),
        if (progress.hasFileFailures) ...[
          for (final entry in progress.clientResults.entries.where(
            (entry) => !setupFileSucceeded(entry.value),
          ))
            AwAlert(
              '${entry.key.projectConfigPath} was left unchanged',
              entry.value.reason ?? 'Could not write this file.',
            ),
          for (final entry in progress.noteResults.entries.where(
            (entry) => !setupFileSucceeded(entry.value),
          ))
            AwAlert(
              '${entry.key.fileName} was left unchanged',
              entry.value.reason ?? 'Could not write this file.',
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: AwButton(
              onPressed: _busy ? null : () => _run(_setup.finish),
              child: const Text('Try again'),
            ),
          ),
        ],
        if (successful.isNotEmpty) _subhead('Before you start an agent'),
        for (final entry in successful)
          _SetupPanel(
            title: agentName(entry.key),
            detail: switch (entry.key) {
              AgentClient.claudeCode => 'Approve the AssetWeave server the first time Claude Code asks.',
              AgentClient.codex =>
                'Trust the project in Codex to load its project config.',
              AgentClient.omp => 'OMP loads project servers when project config is enabled. It is enabled by default.',
              AgentClient.antigravity => 'Open the game folder in Antigravity to load its project config.',
            },
          ),
      ];
    }
    if (progress != null || _setup.busy) {
      final stage = progress?.stage ?? SetupFinishStage.intent;
      return [
        _lede(
          'Each file is written in one step. If a file can’t be written, the rest of the setup can still finish.',
        ),
        Semantics(
          label: 'Setup tasks',
          explicitChildNodes: true,
          child: Column(
            children: [
              if (choice.gameFolder != null) ...[
                _task(
                  choice.createProject
                      ? 'Create ${choice.projectName}'
                      : 'Link ${choice.projectName}',
                  done: stage.index >= SetupFinishStage.projectSaved.index,
                  active: stage == SetupFinishStage.intent,
                ),
                _task(
                  'Connect ${choice.gameName} with export folder ${choice.displayExportRoot}',
                  done: stage.index >= SetupFinishStage.linkSaved.index,
                  active:
                      stage == SetupFinishStage.projectSaved ||
                      stage == SetupFinishStage.savingLink,
                ),
                for (final client in choice.clients)
                  _task(
                    'Write ${client.projectConfigPath}',
                    done: setupFileSucceeded(progress?.clientResults[client]),
                    active: stage == SetupFinishStage.linkSaved,
                  ),
                if (choice.ignoreConfigs && choice.clients.isNotEmpty)
                  _task(
                    'Add the config files to .gitignore',
                    done: stage.index >= SetupFinishStage.targetsSaved.index,
                    active: stage == SetupFinishStage.linkSaved,
                  ),
                for (final note in choice.notes)
                  _task(
                    'Add the AssetWeave section to ${note.fileName}',
                    done: setupFileSucceeded(progress?.noteResults[note]),
                    active: stage.index >= SetupFinishStage.linkSaved.index,
                  ),
              ],
              _task(
                'Save settings',
                done: false,
                active:
                    choice.gameFolder == null ||
                    stage == SetupFinishStage.targetsSaved,
              ),
            ],
          ),
        ),
      ];
    }
    return [
      _lede(
        choice.gameFolder == null ? 'Only the library is required.' : 'Setup has not written to the game folder yet. Go back to review a choice, or finish to apply it.',
      ),
      _SetupPanel(title: 'Library', detail: _setup.catalog?.libraryPath),
      _SetupPanel(title: 'Game project', detail: choice.gameName ?? 'Skipped'),
      _SetupPanel(
        title: 'Export folder',
        detail: choice.gameFolder == null
            ? 'Not needed'
            : choice.displayExportRoot,
      ),
      _SetupPanel(
        title: 'Agents',
        detail: choice.gameFolder == null || choice.clients.isEmpty
            ? 'None'
            : choice.clients.map(agentName).join(', '),
      ),
    ];
  }

  Widget _task(String label, {required bool done, required bool active}) =>
      ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          done
              ? Icons.check
              : active && _busy
              ? Icons.schedule
              : Icons.circle_outlined,
          size: 16,
        ),
        title: Text(label),
        trailing: Text(
          done
              ? 'Done'
              : active && _busy
              ? 'Running'
              : 'Waiting',
        ),
      );
}

final class _Choice extends StatelessWidget {
  const _Choice({
    required this.title,
    required this.selected,
    required this.onTap,
    this.detail,
    this.checkbox = false,
  });
  final String title;
  final String? detail;
  final bool selected;
  final bool checkbox;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final radius = BorderRadius.circular(8);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        checked: selected,
        inMutuallyExclusiveGroup: !checkbox,
        enabled: onTap != null || selected,
        onTap: onTap,
        child: Material(
          color: palette[AwColor.surface],
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: palette[selected ? AwColor.selectionEdge : AwColor.line],
            ),
          ),
          child: InkWell(
            borderRadius: radius,
            excludeFromSemantics: true,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    checkbox
                        ? (selected
                              ? Icons.check_box
                              : Icons.check_box_outline_blank)
                        : (selected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off),
                    size: 18,
                    color: palette[selected ? AwColor.accent : AwColor.muted],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (detail case final body?)
                          Text(
                            body,
                            style: awCaption.copyWith(
                              color: palette[AwColor.muted],
                            ),
                          ),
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
}

enum _Tone { info, warning, pass }

final class _SetupPanel extends StatelessWidget {
  const _SetupPanel({
    required this.title,
    this.detail,
    this.action,
    this.tone = _Tone.info,
    this.icon = Icons.info_outline,
  });
  final String title;
  final String? detail;
  final Widget? action;
  final _Tone tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final palette = AwPalette.of(context);
    final (fill, edge, ink) = switch (tone) {
      _Tone.info => (AwColor.raised, AwColor.line, AwColor.text),
      _Tone.pass => (AwColor.surface, AwColor.line, AwColor.setupPassInk),
      _Tone.warning => (
        AwColor.setupWarningFill,
        AwColor.setupWarningEdge,
        AwColor.setupWarningInk,
      ),
    };
    return Semantics(
      role: SemanticsRole.status,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: palette[fill],
          border: Border.all(color: palette[edge]),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: palette[ink]),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: palette[ink],
                    ),
                  ),
                  if (detail case final body?)
                    Text(
                      body,
                      style: TextStyle(
                        color:
                            palette[tone == _Tone.warning
                                ? ink
                                : AwColor.muted],
                      ),
                    ),
                ],
              ),
            ),
            if (action case final button?) ...[
              const SizedBox(width: 8),
              button,
            ],
          ],
        ),
      ),
    );
  }
}
