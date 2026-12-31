import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controls.dart';
import '../preferences.dart';
import '../theme.dart';
import 'media_session.dart';
import 'media_stage.dart';
import 'model_camera.dart';
import 'model_picture.dart';
import 'model_renderer.dart';
import 'model_sheet.dart';
import 'model_stage.dart';

const _neutral = Color(0xff4a4d52);
const _grey = Color(0xff808080);
const _modes = ['Shaded', 'Wireframe', 'Both'];

final class ModelPanel extends StatefulWidget {
  const ModelPanel({
    super.key,
    required this.media,
    required this.model,
    required this.focus,
    required this.backdrop,
  });
  final MediaSession media;
  final ModelView model;
  final FocusNode focus;
  final StageBackdrop backdrop;
  @override
  State<ModelPanel> createState() => _ModelPanelState();
}

final class _ModelPanelState extends State<ModelPanel>
    with SingleTickerProviderStateMixin {
  late final stage = widget.media.catalog.modelStage;
  late final position = widget.media.viewer!;
  final factsFocus = FocusNode(debugLabel: 'Model facts');
  final menuFocus = FocusNode(debugLabel: 'Model view options');
  late final motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  );
  VoidCallback? tick;
  ModelCamera? camera;
  bool expanded = false;
  Timer? _reading;
  bool _readingNotice = false;
  bool get openingNotice => _readingNotice || stage.notice;
  bool get candidate => position.candidateId != null;
  bool get live => stage.phase == ModelPhase.ready;
  bool get fullCard =>
      widget.media.frameError ||
      (widget.model.status != null && widget.model.facts == null);
  Color get backdrop => switch (widget.backdrop) {
    StageBackdrop.black => Colors.black,
    StageBackdrop.white => Colors.white,
    StageBackdrop.midGrey => _grey,
    _ => _neutral,
  };
  @override
  void initState() {
    super.initState();
    if (widget.model.facts != null) {
      // The description replaces the loading panel. Only restore focus
      // if the old stage still owned it, never from an inspector editor.
      final restoreStage = widget.focus.hasPrimaryFocus;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !identical(position, widget.media.viewer)) return;
        stage.enter(
          () => widget.media.readModel(position),
          elapsed: position.entered.elapsed,
        );
        if (restoreStage) widget.focus.requestFocus();
      });
    } else if (!fullCard) {
      _reading = Timer(
        ModelStage.dwell,
        () => setState(() => _readingNotice = true),
      );
    }
  }

  @override
  void dispose() {
    _reading?.cancel();
    motion.dispose();
    factsFocus.dispose();
    menuFocus.dispose();
    stage.leave();
    super.dispose();
  }

  void change(VoidCallback action) {
    motion.stop();
    setState(action);
    widget.focus.requestFocus();
  }

  void frame({bool force = false, bool reset = false}) {
    final view = camera!;
    final from = view.target.clone();
    final yaw = view.yaw, pitch = view.pitch, d = view.distance;
    change(() => view.frame(figure: stage.figure, force: force, reset: reset));
    if (MediaQuery.disableAnimationsOf(context)) return;
    if (tick != null) motion.removeListener(tick!);
    final to = view.target.clone(),
        endYaw = view.yaw,
        endPitch = view.pitch,
        endD = view.distance;
    void update() {
      final t = Curves.easeOut.transform(motion.value);
      setState(() {
        view.target = from + (to - from) * t;
        view.yaw = yaw + (endYaw - yaw) * t;
        view.pitch = pitch + (endPitch - pitch) * t;
        view.distance = d + (endD - d) * t;
      });
    }

    tick = update;
    motion.addListener(update);
    motion.forward(from: 0);
  }

  String? reason(ModelShading mode) => stage.display == null
      ? null
      : ModelStage.restriction(stage.display!, mode);
  ModelShading get mode =>
      reason(stage.preferred) == null ? stage.preferred : ModelShading.shaded;
  void cycle() {
    for (var i = 1; i < ModelShading.values.length; i++) {
      final next =
          ModelShading.values[(mode.index + i) % ModelShading.values.length];
      if (reason(next) == null) {
        change(() => stage.preferred = next);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: stage,
    builder: (context, _) {
      final p = AwPalette.of(context);
      final width = MediaQuery.sizeOf(context).width;
      final sheet = ModelSheet(
        widget.model,
        fullCard ? widget.focus : factsFocus,
        widget.media.tryAgain,
        failed: widget.media.frameError,
      );
      return Column(
        children: [
          _bar(p),
          if (widget.media.compare.notice case final notice?
              when position.candidateId != null)
            Semantics(liveRegion: true, child: Text(notice, style: awCaption)),
          Expanded(
            child: fullCard
                ? sheet
                : Row(
                    children: [
                      Expanded(child: _stage(p)),
                      if (stage.showFacts)
                        Container(
                          width: width < 1280
                              ? 304
                              : width >= 1680
                              ? 400
                              : 336,
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(color: p[AwColor.line]),
                            ),
                          ),
                          child: sheet,
                        ),
                    ],
                  ),
          ),
          Container(
            height: 36,
            width: double.infinity,
            color: p[AwColor.chrome],
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.centerRight,
            child: Text(
              '${live ? 'Arrows Turn   Shift+arrows Pan   + − Zoom   F Frame   Home Reset   W Shading   ' : ''}${candidate ? 'PgUp PgDn Previous, next   ' : ''}Esc Back',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: awCaption.copyWith(color: p[AwColor.muted]),
            ),
          ),
        ],
      );
    },
  );
  Widget _bar(AwPalette p) {
    final m = widget.model;
    final member = widget.media.displayMember;
    final edge = p[live ? AwColor.controlLine : AwColor.line];
    return Container(
      height: 44,
      color: p[AwColor.chrome],
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: LayoutBuilder(
        builder: (context, box) => FittedBox(
          fit: BoxFit.scaleDown,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: box.maxWidth),
            child: IntrinsicWidth(
              child: Row(
                children: [
                  if (fullCard)
                    Expanded(
                      child: Text(
                        m.status == 'timeout'
                            ? 'The 3D view opens after the facts are read.'
                            : 'This file has no 3D view.',
                        style: awCaption.copyWith(color: p[AwColor.muted]),
                      ),
                    )
                  else ...[
                    AwButton(
                      quiet: true,
                      size: 32,
                      tooltip: 'Frame the model (F)',
                      onPressed: live ? () => frame() : null,
                      child: const Text('Frame', style: awCaption),
                    ),
                    for (final closer in [false, true]) ...[
                      const SizedBox(width: 8),
                      AwButton(
                        icon: true,
                        label: closer ? 'Zoom in' : 'Zoom out',
                        onPressed: live
                            ? () => change(() => camera!.zoom(closer))
                            : null,
                        child: Icon(closer ? Icons.add : Icons.remove),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Semantics(
                      container: true,
                      label: 'Shading',
                      explicitChildNodes: true,
                      child: Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: edge),
                        ),
                        child: Row(
                          children: [
                            for (final option in ModelShading.values) ...[
                              if (option.index != 0)
                                Container(width: 1, height: 30, color: edge),
                              Semantics(
                                hint: reason(option),
                                child: AwButton(
                                  quiet: true,
                                  size: 30,
                                  horizontalPadding: 10,
                                  toggled: mode == option,
                                  pressedColors: live
                                      ? null
                                      : (
                                          AwColor.disabledFill,
                                          AwColor.disabledInk,
                                        ),
                                  tooltip:
                                      reason(option) ??
                                      (option == ModelShading.both
                                          ? 'Wireframe over shaded'
                                          : null),
                                  onPressed: live && reason(option) == null
                                      ? () => change(
                                          () => stage.preferred = option,
                                        )
                                      : null,
                                  child: Text(
                                    _modes[option.index],
                                    style: awCaption.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _menu(p),
                    const Spacer(),
                  ],
                  if (candidate)
                    AwButton(
                      key: const ValueKey('compare-open-review'),
                      quiet: true,
                      size: 32,
                      tooltip: 'Compare (C)',
                      onPressed: () => unawaited(
                        widget.media.compare.open(fromReview: true),
                      ),
                      child: const Text('Compare…', style: awCaption),
                    ),
                  if (!fullCard) ...[
                    const SizedBox(width: 8),
                    AwButton(
                      quiet: true,
                      size: 32,
                      toggled: stage.showFacts,
                      onPressed: () =>
                          change(() => stage.showFacts = !stage.showFacts),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Model facts', style: awCaption),
                          if (!stage.showFacts && m.warnings.isNotEmpty)
                            Container(
                              margin: const EdgeInsets.only(left: 4),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: p[AwColor.undecidedFill],
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: _warning(p, m.warningCount),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  Text(
                    [
                      m.label,
                      if (member != null)
                        '${(member.member.byteCount / 1048576).toStringAsFixed(1)} MiB',
                    ].join(' · '),
                    style: awCaption,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _warning(AwPalette p, String message) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        Icons.warning_amber_outlined,
        size: 12,
        color: p[AwColor.undecidedInk],
      ),
      const SizedBox(width: 4),
      Text(
        message,
        style: awCaption.copyWith(
          color: p[AwColor.undecidedInk],
          fontWeight: FontWeight.normal,
        ),
      ),
    ],
  );

  Widget _menu(AwPalette p) {
    final optionStyle = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: WidgetStatePropertyAll(Theme.of(context).textTheme.bodySmall),
    );
    return MenuAnchor(
      childFocusNode: menuFocus,
      alignmentOffset: const Offset(0, 10),
      onOpen: () => setState(() => expanded = true),
      onClose: () {
        if (mounted) {
          setState(() => expanded = false);
          widget.focus.requestFocus();
        }
      },
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(p[AwColor.surface]),
        minimumSize: const WidgetStatePropertyAll(Size(264, 0)),
        shadowColor: WidgetStatePropertyAll(p[AwColor.shadow]),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: p[AwColor.line]),
          ),
        ),
      ),
      menuChildren: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
          child: Text(
            'Backdrop',
            style: awCaption.copyWith(color: p[AwColor.muted]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (choice, color, title) in [
                (
                  Theme.of(context).brightness == Brightness.dark
                      ? StageBackdrop.darkChecker
                      : StageBackdrop.lightChecker,
                  _neutral,
                  'Neutral',
                ),
                (StageBackdrop.black, Colors.black, 'Black'),
                (StageBackdrop.midGrey, _grey, 'Grey'),
                (StageBackdrop.white, Colors.white, 'White'),
              ])
                SizedBox(
                  width: 59,
                  child: Builder(
                    builder: (context) => AwButton(
                      quiet: true,
                      size: 46,
                      horizontalPadding: 0,
                      toggled: color == backdrop,
                      onPressed: () {
                        MenuController.maybeOf(context)?.close();
                        unawaited(widget.media.catalog.chooseBackdrop(choice));
                      },
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              color: color,
                              border: Border.all(color: p[AwColor.controlLine]),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          const SizedBox(height: 4),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(title, style: awCaption),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        for (final (title, checked, action) in [
          ('Ground grid', stage.grid, () => stage.grid = !stage.grid),
          ('1.8 m figure', stage.figure, () => stage.figure = !stage.figure),
        ])
          Semantics(
            checked: checked,
            child: MenuItemButton(
              style: optionStyle,
              leadingIcon: Icon(
                checked ? Icons.check_box : Icons.check_box_outline_blank,
                color: p[checked ? AwColor.accent : AwColor.controlLine],
                size: 16,
              ),
              onPressed: () => change(action),
              child: Text(title),
            ),
          ),
        Divider(height: 12, color: p[AwColor.line]),
        MenuItemButton(
          style: optionStyle,
          onPressed: stage.figure ? () => frame(force: true) : null,
          trailingIcon: Text(
            'Shift F',
            style: awCaption.copyWith(
              color: p[stage.figure ? AwColor.muted : AwColor.disabledInk],
            ),
          ),
          child: const Text('Frame with the figure'),
        ),
        MenuItemButton(
          style: optionStyle,
          onPressed: () => frame(reset: true),
          trailingIcon: Text(
            'Home',
            style: awCaption.copyWith(color: p[AwColor.muted]),
          ),
          child: const Text('Reset the camera'),
        ),
      ],
      builder: (context, controller, _) => AwButton(
        quiet: true,
        size: 32,
        focusNode: menuFocus,
        expanded: expanded,
        onPressed: live
            ? () => controller.isOpen ? controller.close() : controller.open()
            : null,
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('View', style: awCaption),
            SizedBox(width: 6),
            Icon(Icons.expand_more, size: 14),
          ],
        ),
      ),
    );
  }

  bool panning = false;
  int? pointer;
  Widget _stage(AwPalette p) {
    final model = stage.display;
    if (model != null) camera ??= ModelCamera(model);
    final drawing = stage.drawing;
    final view = camera;
    final message = _message();
    final status =
        message?.$1 ??
        (live
            ? 'Model ready'
            : openingNotice
            ? 'Opening the model…'
            : '');
    return Semantics(
      liveRegion: true,
      label: status,
      explicitChildNodes: true,
      child: CallbackShortcuts(
        bindings: {
          if (live && view != null) ...{
            const SingleActivator(LogicalKeyboardKey.keyF): () => frame(),
            if (stage.figure)
              const SingleActivator(LogicalKeyboardKey.keyF, shift: true): () =>
                  frame(force: true),
            const SingleActivator(LogicalKeyboardKey.home): () =>
                frame(reset: true),
            const SingleActivator(LogicalKeyboardKey.keyW): cycle,
            for (final key in [
              LogicalKeyboardKey.equal,
              LogicalKeyboardKey.numpadAdd,
              LogicalKeyboardKey.minus,
              LogicalKeyboardKey.numpadSubtract,
            ])
              SingleActivator(key): () => change(
                () => view.zoom(
                  key == LogicalKeyboardKey.equal ||
                      key == LogicalKeyboardKey.numpadAdd,
                ),
              ),
            const SingleActivator(LogicalKeyboardKey.equal, shift: true): () =>
                change(() => view.zoom(true)),
            for (final (key, x, y) in [
              (LogicalKeyboardKey.arrowLeft, 1.0, 0.0),
              (LogicalKeyboardKey.arrowRight, -1.0, 0.0),
              (LogicalKeyboardKey.arrowUp, 0.0, 1.0),
              (LogicalKeyboardKey.arrowDown, 0.0, -1.0),
            ]) ...{
              SingleActivator(key): () =>
                  change(() => view.turn(x * math.pi / 12, y * math.pi / 12)),
              SingleActivator(key, shift: true): () =>
                  change(() => view.pan(Offset(x, y) * 32)),
            },
          },
        },
        child: Focus(
          focusNode: widget.focus,
          child: ColoredBox(
            color: message == null ? backdrop : p[AwColor.surface],
            child: LayoutBuilder(
              builder: (context, box) {
                final size = box.biggest;
                if (size.isEmpty) return const SizedBox.shrink();
                if (message != null) return _card(p, message);
                if (view != null && view.viewport != size) {
                  motion.stop();
                  view.resize(size, figure: stage.figure);
                }
                final head = stage.figure ? view?.head : null;
                final clips = widget.model.facts == null
                    ? 0
                    : widget.model.count('clips');
                final density = MediaQuery.devicePixelRatioOf(context);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (view != null && drawing != null)
                      RepaintBoundary(
                        child: Semantics(
                          image: true,
                          label:
                              '3D view of ${widget.media.artworkName}. Arrow keys turn it.',
                          child: Listener(
                            behavior: HitTestBehavior.opaque,
                            onPointerDown: (e) {
                              pointer = e.pointer;
                              panning =
                                  HardwareKeyboard.instance.isShiftPressed ||
                                  (e.buttons &
                                          (kSecondaryMouseButton |
                                              kMiddleMouseButton)) !=
                                      0;
                              widget.focus.requestFocus();
                            },
                            onPointerMove: (e) {
                              if (live && pointer == e.pointer) {
                                change(
                                  () => panning
                                      ? view.pan(e.delta)
                                      : view.turn(
                                          -e.delta.dx * .01,
                                          e.delta.dy * .01,
                                        ),
                                );
                              }
                            },
                            onPointerUp: (_) => pointer = null,
                            onPointerCancel: (_) => pointer = null,
                            onPointerSignal: (e) {
                              if (live && e is PointerScrollEvent) {
                                GestureBinding.instance.pointerSignalResolver
                                    .register(
                                      e,
                                      (_) => change(
                                        () => view.zoom(e.scrollDelta.dy < 0),
                                      ),
                                    );
                              }
                            },
                            child: CustomPaint(
                              painter: ModelPainter((canvas, size) {
                                drawing.configure(
                                  view,
                                  backdrop,
                                  grid: stage.grid,
                                  figure: stage.figure,
                                );
                                drawing.shade(mode, backdrop);
                                drawing.draw(canvas, size, density);
                              }, (error) => stage.painted(drawing, error)),
                            ),
                          ),
                        ),
                      ),
                    if (openingNotice)
                      Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xcc121315),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: const Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Opening the model…',
                                style: TextStyle(
                                  color: Color(0xffe7e8eb),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'You can leave this page while it opens.',
                                style: TextStyle(
                                  color: Color(0xffc6c9cf),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (live) ...[
                      if (head != null && size.width >= 48 && size.height >= 26)
                        Positioned(
                          left: head.dx.clamp(24.0, size.width - 24),
                          top: (head.dy - 8).clamp(26.0, size.height),
                          child: const FractionalTranslation(
                            translation: Offset(-.5, -1),
                            child: IgnorePointer(
                              child: MediaOverlayTag('1.8 m'),
                            ),
                          ),
                        ),
                      if (stage.grid)
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: IgnorePointer(
                            child: MediaOverlayTag(
                              'Grid squares ${view!.gridLabel}',
                            ),
                          ),
                        ),
                      if (clips > 0)
                        Positioned(
                          left: 8,
                          bottom: 8,
                          child: IgnorePointer(
                            child: MediaOverlayTag(
                              'Rest pose · $clips ${clips == 1 ? 'clip' : 'clips'} in the file',
                            ),
                          ),
                        ),
                      if (drawing != null && drawing.failedTextures > 0)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: IgnorePointer(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: p[AwColor.undecidedFill],
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: _warning(
                                p,
                                "${drawing.failedTextures} ${drawing.failedTextures == 1 ? 'texture' : 'textures'} couldn't be shown",
                              ),
                            ),
                          ),
                        ),
                      IgnorePointer(
                        child: ListenableBuilder(
                          listenable: widget.focus,
                          builder: (context, _) =>
                              widget.focus.hasFocus &&
                                  FocusManager.instance.highlightMode ==
                                      FocusHighlightMode.traditional
                              ? Container(
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      width: 2,
                                      color: p[AwColor.focus],
                                    ),
                                  ),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: backdrop.computeLuminance() > .15
                                            ? const Color(0xff121315)
                                            : const Color(0xffe7e8eb),
                                      ),
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  (String, String, bool)? _message() {
    const kept = 'The facts still work. The original is kept.';
    final m = widget.model;
    switch (stage.phase) {
      case ModelPhase.busy:
        return ('3D is still busy with another model.', '', false);
      case ModelPhase.unavailable:
        return (
          "3D view can't start on this PC",
          "AssetWeave couldn't start 3D drawing. The facts still work. Updating the graphics driver may help.",
          true,
        );
      case ModelPhase.failed:
        return (
          "The 3D view couldn't open this model",
          "The file passed AssetWeave's checks, but the 3D view stopped on it. The original is kept. Save it to check it in another program.",
          true,
        );
      case ModelPhase.limit:
        return ('This model is too large to show in 3D', kept, false);
      case ModelPhase.damaged:
        return ('The stored copy of this artwork is damaged', '', false);
      case ModelPhase.unsupported:
      case ModelPhase.unreadable:
        return ("This model can't be shown in 3D", kept, false);
      case ModelPhase.empty:
        final parts = [
          for (final (key, item) in [('bones', 'bone'), ('clips', 'clip')])
            if (m.count(key) > 0)
              '${m.count(key)} $item${m.count(key) == 1 ? '' : 's'}',
        ];
        return (
          'Nothing to show in 3D',
          'This file has no visible triangles.${parts.isEmpty ? '' : ' It holds ${parts.join(' and ')}.'}',
          false,
        );
      default:
        return null;
    }
  }

  Widget _card(AwPalette p, (String, String, bool) message) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 430),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: p[AwColor.raised],
          borderRadius: BorderRadius.circular(7),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message.$1,
              style: const TextStyle(
                fontSize: 13,
                height: 18 / 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (message.$2.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                message.$2,
                style: const TextStyle(fontSize: 13, height: 18 / 13),
              ),
            ],
            if (message.$3) ...[
              const SizedBox(height: 8),
              AwButton(
                onPressed: () {
                  camera = null;
                  stage.enter(
                    () => widget.media.readModel(position),
                    retry: true,
                  );
                },
                child: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
