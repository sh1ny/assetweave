import 'dart:async';

import 'package:assetweave_app/src/media/model_renderer.dart';
import 'package:assetweave_app/src/media/model_stage.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'media_workbench_test.dart' show MediaFixture;
import 'model_facts_workbench_test.dart' show stageFixture;

const dwell = Duration(milliseconds: 300);

final class Drawing extends Fake implements ModelDrawing {
  Drawing([this.failedTextures = 0]);
  @override
  final int failedTextures;
  int closes = 0;
  @override
  void dispose() {
    closes++;
  }
}

Future<ModelDisplay> checkedModel(
  MediaFixture f, {
  double side = 1,
  int placements = 1,
}) async {
  final art = await f.capture(
    files: ['stage.glb'],
    model: stageFixture(side: side, placements: placements),
  );
  return f.core.readModelForViewer(art.id);
}

ModelStage controller(MediaFixture f) => f.session.modelStage;

void main() {
  late MediaFixture f;
  late ModelDisplay model;
  setUp(() async {
    f = await MediaFixture.open();
    model = await checkedModel(f);
    expect(model.reason, isNull);
  });
  testWidgets('dwells before entry and disposes stale scenes', (tester) async {
    final stage = controller(f);
    final held = Completer<ModelDrawing>();
    var reads = 0;
    Future<ModelDisplay> read() async {
      reads++;
      return model;
    }

    stage.probe = () async {};
    stage.importModel = (ModelDisplay _) => held.future;
    stage.enter(read);
    await tester.pump(const Duration(milliseconds: 299));
    stage.leave();
    await tester.pump(dwell);
    expect(reads, 0);
    stage.enter(read);
    await tester.pump(dwell);
    expect(reads, 1);
    expect(stage.phase.name, 'opening');
    await tester.pump(const Duration(milliseconds: 299));
    expect(stage.notice, false);
    await tester.pump(const Duration(milliseconds: 1));
    expect(stage.notice, true);
    stage.leave();
    final stale = Drawing();
    held.complete(stale);
    await tester.pump();
    expect(stale.closes, 1);
    expect(stage.drawing, isNull);
    expect(stage.phase.name, 'idle');
  });
  testWidgets('waits without timing out the replacement', (tester) async {
    final stage = controller(f);
    final held = Completer<ModelDrawing>();
    final old = Drawing(), next = Drawing();
    var imports = 0;
    int? closesAtReplacement;
    stage.probe = () async {};
    stage.importModel = (ModelDisplay _) async {
      if (++imports == 1) return held.future;
      closesAtReplacement = old.closes;
      return next;
    };
    stage.enter(() async => model);
    await tester.pump(dwell);
    await tester.pump();
    await tester.pump(const Duration(seconds: 30));
    expect(stage.phase.name, 'failed');
    stage.leave();
    stage.enter(() async => model);
    await tester.pump(const Duration(seconds: 45));
    expect(stage.phase.name, 'busy');
    expect(imports, 1);
    held.complete(old);
    await tester.pump();
    await tester.pump();
    expect(imports, 2);
    expect(closesAtReplacement, 1);
    expect(stage.drawing, same(next));
    expect(stage.phase.name, 'opening');
    stage.painted(old, StateError('stale'));
    stage.painted(next, null);
    await tester.pump();
    expect(stage.phase.name, 'ready');
    stage.leave();
    expect(next.closes, 1);
  });
  testWidgets('admits before reporting a sticky graphics error', (
    tester,
  ) async {
    final stage = controller(f);
    stage.probe = () async => throw StateError('device');
    stage.enter(() async => model);
    await tester.pump(dwell);
    await tester.pump();
    expect(stage.phase, ModelPhase.unavailable);
    stage.enter(() async => const ModelDisplay.refused(ModelRefusal.empty));
    await tester.pump(dwell);
    expect(stage.phase, ModelPhase.empty);
    stage.leave();
  });

  testWidgets('recovers the device even if the retried file fails', (
    tester,
  ) async {
    final stage = controller(f);
    stage.probe = () async => throw StateError('device');
    stage.enter(() async => model);
    await tester.pump(dwell);
    await tester.pump();
    expect(stage.phase, ModelPhase.unavailable);
    stage.probe = () async {};
    stage.importModel = (_) async => throw const FormatException('file');
    stage.enter(() async => model, retry: true);
    await tester.pump(Duration.zero);
    await tester.pump();
    expect(stage.phase, ModelPhase.failed);
    final next = Drawing();
    stage.importModel = (_) async => next;
    stage.enter(() async => model);
    await tester.pump(dwell);
    await tester.pump();
    expect(stage.drawing, same(next));
    stage.leave();
  });

  testWidgets('bounds a live draw diagnosis and ignores late results', (
    tester,
  ) async {
    final stage = controller(f);
    final live = Drawing();
    stage.probe = () async {};
    stage.importModel = (_) async => live;
    stage.enter(() async => model);
    await tester.pump(dwell);
    await tester.pump();
    stage.painted(live, null);
    expect(stage.phase, ModelPhase.ready);
    final held = Completer<void>();
    stage.probe = () => held.future;
    stage.painted(live, StateError('frame'));
    await tester.pump(dwell);
    expect(stage.notice, isTrue);
    await tester.pump(const Duration(seconds: 30));
    expect(stage.phase, ModelPhase.failed);
    held.completeError(StateError('late'));
    await tester.pump();
    expect(stage.phase, ModelPhase.failed);
    expect(live.closes, 1);
    stage.leave();
  });

  testWidgets('separates sticky GPU and per-file retries', (tester) async {
    final stage = controller(f);
    var probes = 0;
    var fail = true;
    stage.probe = () async {
      probes++;
      if (fail) throw StateError('device');
    };
    final live = Drawing();
    stage.importModel = (ModelDisplay _) async => live;
    Future<void> start({bool retry = false}) async {
      stage.enter(() async => model, retry: retry);
      await tester.pump(dwell);
      await tester.pump();
    }

    await start();
    expect(stage.phase.name, 'unavailable');
    await start();
    expect(probes, 1);
    fail = false;
    await start(retry: true);
    stage.painted(live, null);
    await tester.pump();
    expect(stage.phase.name, 'ready');
    stage.painted(live, StateError('bad frame'));
    await tester.pump();
    expect(live.closes, 1);
    expect(stage.phase.name, 'failed');
    stage.importModel = (ModelDisplay _) async =>
        throw const FormatException('bad model');
    await start();
    expect(stage.phase.name, 'failed');
    final lost = Drawing();
    stage.importModel = (ModelDisplay _) async => lost;
    await start();
    fail = true;
    stage.painted(lost, StateError('lost device'));
    await tester.pump();
    expect(lost.closes, 1);
    expect(stage.phase.name, 'unavailable');
    stage.leave();
  });
}
