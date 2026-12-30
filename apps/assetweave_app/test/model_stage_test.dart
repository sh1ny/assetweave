import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'media_workbench_test.dart' show MediaFixture;
import 'model_open_test.dart' show Drawing, checkedModel, controller, dwell;

void main() {
  late MediaFixture f;
  setUp(() async => f = await MediaFixture.open());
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
