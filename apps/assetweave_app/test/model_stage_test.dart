import 'dart:async';
import 'dart:math' as math;

import 'package:assetweave_app/src/media/model_camera.dart';
import 'package:assetweave_app/src/media/model_renderer.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Tooltip;

import 'media_workbench_test.dart' show MediaFixture;
import 'model_facts_workbench_test.dart' show stageFixture;
import 'model_open_test.dart' show Drawing, checkedModel, controller, dwell;

final class _Surface extends Fake implements ModelDrawing {
  @override
  int get failedTextures => 0;
  ModelShading mode = ModelShading.shaded;
  int frames = 0;
  late double yaw;
  late ModelCamera camera;
  late Color background;
  @override
  void configure(
    ModelCamera view,
    Color backdrop, {
    required bool grid,
    required bool figure,
  }) {
    yaw = view.yaw;
    camera = view;
    background = backdrop;
  }

  bool closed = false;
  @override
  void draw(Canvas canvas, Size size, double density) {
    frames++;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xff987654),
    );
  }

  @override
  void shade(ModelShading mode, Color backdrop) => this.mode = mode;
  @override
  void dispose() => closed = true;
}

void main() {
  late MediaFixture f;
  setUp(() async => f = await MediaFixture.open());
  late _Surface surface;
  Future<void> prepare(WidgetTester tester, List<Uint8List?> files) async {
    final models = <String, Uint8List>{};
    await tester.runAsync(() async {
      for (final bytes in files) {
        if (bytes == null) {
          await f.capture();
          continue;
        }
        final art = await f.capture(
          files: ['part${models.length}.glb'],
          model: bytes,
        );
        models[art.id] = bytes;
      }
    });
    f.probe.model = (id) => checkModelDisplay(models[id]!);
    f.session.modelStage.probe = () async {};
    f.session.modelStage.importModel = (_) async => surface = _Surface();
    await f.mount(tester, viewport: const Size(1024, 720));
    await tester.runAsync(f.media.openCandidate);
    await tester.pumpAndSettle();
    await tester.pump(dwell);
    await tester.pumpAndSettle();
  }

  Future<void> next(WidgetTester tester) async {
    await tester.runAsync(() => f.media.stepCandidate(1));
    await tester.pumpAndSettle();
    await tester.pump(dwell);
    await tester.pumpAndSettle();
  }

  test(
    'fits every corner in narrow and wide views and caps zoom in metres',
    () {
      for (final side in [.05, .6, 40.0]) {
        final view = ModelCamera(checkModelDisplay(stageFixture(side: side)));
        for (final size in [const Size(320, 640), const Size(1260, 480)]) {
          view.viewport = size;
          view.frame(figure: true);
          expect(view.head, side < .6 ? isNull : isNotNull);
          final h = view.half;
          for (var i = 0; i < 8; i++) {
            final point = h.clone();
            if (i.isOdd) point.x *= -1;
            if ((i & 2) != 0) point.y *= -1;
            if ((i & 4) != 0) point.z *= -1;
            point.sub(view.target);
            final span =
                (view.distance - view.eyeDirection.dot(point)) *
                ModelCamera.tangent;
            expect(
              view.right.dot(point).abs(),
              lessThan(span * size.aspectRatio),
            );
            expect(view.up.dot(point).abs(), lessThan(span));
          }
          view.frame(figure: true, force: true);
          expect(view.head, isNotNull);
          final both = view.distance;
          for (var i = 0; i < 100; i++) {
            view.zoom(true);
          }
          expect(view.distance, closeTo(.05 * side, 1e-6));
          for (var i = 0; i < 100; i++) {
            view.zoom(false);
          }
          expect(view.distance, greaterThanOrEqualTo(both));
          expect(view.distance, view.farLimit);
        }
      }
    },
  );

  testWidgets('fits counted placements and scale references', (tester) async {
    await prepare(tester, [
      stageFixture(side: 40),
      stageFixture(side: .6),
      stageFixture(side: .05),
    ]);
    expect(find.text('Frame'), findsOneWidget);
    expect(find.text('1.8 m'), findsNothing);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(find.text('1.8 m'), findsOneWidget);
    await next(tester);
    expect(find.text('1.8 m'), findsOneWidget);
    await next(tester);
    expect(find.text('1.8 m'), findsOneWidget);
    final frames = surface.frames;
    await tester.pump(const Duration(seconds: 2));
    expect(surface.frames, frames);
  });

  testWidgets('a late model read leaves an inspector correction focused', (
    tester,
  ) async {
    final bytes = stageFixture();
    f.probe.model = (_) => checkModelDisplay(bytes);
    f.session.modelStage.probe = () async {};
    f.session.modelStage.importModel = (_) async => surface = _Surface();
    late MediaDescription ready;
    await tester.runAsync(() async {
      final art = await f.capture(
        files: ['part.glb'],
        model: bytes,
        claims: [
          const ProvenanceClaim.known('model', ClaimSource('capture'), 'First'),
        ],
      );
      ready = await f.core.describeMedia(art.id);
    });
    await f.mount(tester);
    late Completer<MediaDescription> pending;
    late Future<void> opening;
    await tester.runAsync(() async {
      pending = Completer<MediaDescription>();
      f.probe.description = (_) => pending.future;
      opening = f.media.openCandidate();
      await f.media.readFacts();
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Facts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Correct'));
    await tester.pump();
    await tester.pump();
    final editor = tester
        .widget<EditableText>(find.byType(EditableText))
        .focusNode;
    expect(editor.hasPrimaryFocus, isTrue);
    await tester.runAsync(() async {
      pending.complete(ready);
      await opening;
    });
    await tester.pump();
    await tester.pump(dwell);
    await tester.pump();
    expect(editor.hasPrimaryFocus, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('arrow turns and shifted pans follow the picture directions', (
    tester,
  ) async {
    await prepare(tester, [stageFixture()]);
    for (final (key, x, y) in [
      (LogicalKeyboardKey.arrowLeft, 1, 0),
      (LogicalKeyboardKey.arrowRight, -1, 0),
      (LogicalKeyboardKey.arrowUp, 0, 1),
      (LogicalKeyboardKey.arrowDown, 0, -1),
    ]) {
      final c = surface.camera;
      final yaw = c.yaw, pitch = c.pitch;
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(c.yaw - yaw, closeTo(x * math.pi / 12, 1e-8));
      expect(c.pitch - pitch, closeTo(y * math.pi / 12, 1e-8));
      final start = c.target.clone();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      final delta = c.target - start;
      final px = c.viewport.height / c.height;
      expect(delta.dot(c.right) * px, closeTo(-32 * x, 1e-8));
      expect(delta.dot(c.up) * px, closeTo(32 * y, 1e-8));
    }
  });

  Future<void> resize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    await tester.pumpAndSettle();
  }

  Future<void> toggleFacts(WidgetTester tester) async {
    await tester.tap(find.text('Model facts'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'framed resize keeps a forced figure and refits at the turned angle',
    (tester) async {
      await prepare(tester, [stageFixture(side: .05)]);
      final c = surface.camera;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(c.head, isNotNull);
      final oldSize = c.viewport;
      await resize(tester, const Size(1152, 840));
      expect(c.viewport, isNot(oldSize));
      expect(c.head, isNotNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      final yaw = c.yaw;
      final before = c.target.clone();
      await toggleFacts(tester);
      expect(c.yaw, yaw);
      expect(c.head, isNotNull);
      expect((c.target - before).length, greaterThan(1e-6));
    },
  );

  testWidgets('panning survives the facts toggle until Frame', (tester) async {
    await prepare(tester, [stageFixture()]);
    final c = surface.camera;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    final target = c.target.clone(),
        distance = c.distance,
        yaw = c.yaw,
        width = c.viewport.width;
    await toggleFacts(tester);
    expect(c.viewport.width, isNot(width));
    expect(c.target, target);
    expect(c.distance, distance);
    expect(c.yaw, yaw);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    expect(c.target, isNot(target));
  });

  testWidgets('zoom survives resize until reset', (tester) async {
    await prepare(tester, [stageFixture()]);
    final c = surface.camera;
    final initial = c.distance;
    await tester.sendKeyEvent(LogicalKeyboardKey.equal);
    await tester.pumpAndSettle();
    final target = c.target.clone(), distance = c.distance, yaw = c.yaw;
    expect(distance, lessThan(initial));
    await resize(tester, const Size(1152, 840));
    expect(c.distance, distance);
    expect(c.target, target);
    expect(c.yaw, yaw);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    await resize(tester, const Size(1024, 720));
    expect(c.distance, closeTo(initial, 1e-8));
  });

  for (final full in [false, true]) {
    testWidgets(
      'model review announces Compare with ${full ? 4 : 0} other marks',
      (tester) async {
        await prepare(tester, [null, null, null, null, stageFixture()]);
        final selected = f.media.viewer!.candidateId!;
        final marks = [
          if (full)
            for (final row in f.media.items)
              if (row.candidate.id != selected) row.candidate.id,
        ];
        for (final id in marks) {
          await f.media.compare.toggle(id);
        }
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.pumpAndSettle();
        final message = full
            ? 'Compare shows up to 4 candidates. Remove one first.'
            : 'Mark one or more alternatives in the filmstrip with X, then compare.';
        expect(find.text(message), findsOneWidget);
        expect(
          find.ancestor(
            of: find.text(message),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          ),
          findsWidgets,
        );
        expect(f.media.compare.active, isFalse);
        expect(f.media.viewer!.candidateId, selected);
        expect(f.media.compare.ids, marks);
      },
    );
  }

  testWidgets('dispatches stage input and skips unsafe modes', (tester) async {
    await prepare(tester, [stageFixture(morph: true)]);
    expect(find.text('Wireframe'), findsOneWidget);
    final before = f.core.watermark;
    await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
    await tester.pumpAndSettle();
    expect(surface.mode, ModelShading.shaded);
    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    expect(find.text('Ground grid'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Ground grid'), findsNothing);
    expect(f.media.viewer, isNotNull);
    expect(f.core.watermark, before);
  });

  testWidgets(
    'restores preferred lines only when every drawn morph mesh is skinned at zero effective rest weights',
    (tester) async {
      await prepare(tester, [
        stageFixture(),
        stageFixture(morph: true),
        stageFixture(),
      ]);
      expect(find.text('Both'), findsOneWidget);
      await tester.tap(find.text('Both'));
      await tester.pumpAndSettle();
      expect(surface.mode, ModelShading.both);
      await next(tester);
      expect(surface.mode, ModelShading.shaded);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Tooltip &&
              w.message == "Lines can't be shown on a model with morph targets",
        ),
        findsNWidgets(2),
      );
      await next(tester);
      expect(surface.mode, ModelShading.both);
    },
  );

  testWidgets('shares backdrop only and resets the camera', (tester) async {
    await prepare(tester, [stageFixture(), null, stageFixture()]);
    expect(find.text('Shaded'), findsOneWidget);
    await tester.tap(find.text('Wireframe'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('White')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    final old = surface;
    await next(tester);
    expect(old.closed, isTrue);
    expect(old.background, const Color(0xffffffff));
    expect(find.text('Fit'), findsWidgets);
    expect(find.text('Shaded'), findsNothing);
    await next(tester);
    expect(surface.mode, ModelShading.wireframe);
    expect(surface.background, old.background);
    expect(surface.yaw, isNot(old.yaw));
    expect(find.text('1.8 m'), findsOneWidget);
  });

  testWidgets('reports failed textures and missing geometry separately', (
    tester,
  ) async {
    final good = await tester.runAsync(() => checkedModel(f));
    final empty = await tester.runAsync(() => checkedModel(f, placements: 0));
    final stage = controller(f);
    var imports = 0;
    final mesh = Drawing(2);
    stage.probe = () async {};
    stage.importModel = (ModelDisplay _) async {
      imports++;
      return mesh;
    };
    stage.enter(() async => good!);
    await tester.pump(dwell);
    await tester.pump();
    stage.painted(mesh, null);
    await tester.pump();
    expect(stage.phase.name, 'ready');
    expect(stage.drawing!.failedTextures, 2);
    stage.enter(() async => empty!);
    await tester.pump(dwell);
    expect(stage.phase.name, 'empty');
    expect(stage.drawing, isNull);
    expect(mesh.closes, 1);
    expect(imports, 1);
    stage.leave();
  });
  testWidgets('rejects zero extent and float overflow', (tester) async {
    final stage = controller(f);
    var starts = 0;
    stage.probe = () async {
      starts++;
    };
    for (final side in [0.0, 1e-40]) {
      final invalid = await tester.runAsync(() => checkedModel(f, side: side));
      stage.enter(() async => invalid!);
      await tester.pump(dwell);
      expect(stage.phase.name, 'unsupported');
      expect(stage.drawing, isNull);
    }
    expect(starts, 0);
    stage.leave();
  });
}
