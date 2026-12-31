import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:assetweave_app/src/media/model_picture.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'media_workbench_test.dart' show MediaFixture;

Uint8List stageFixture({
  double side = 1,
  int placements = 1,
  bool morph = false,
}) => _model(side: side, placements: placements, scene: true, morph: morph);

Uint8List _model({
  String extension = 'EXT_example',
  bool required = false,
  int placements = 10,
  bool scene = false,
  bool morph = false,
  double side = 1,
}) {
  final json = utf8.encode(
    jsonEncode({
      'asset': {'version': '2.0'},
      if (scene)
        'scenes': [
          {'nodes': List.generate(placements, (i) => i)},
        ],
      'extensionsUsed': [extension],
      if (required) 'extensionsRequired': [extension],
      'nodes': [
        for (var i = 1; i <= placements; i++) {'name': 'Part $i', 'mesh': 0},
      ],
      'meshes': [
        {
          'primitives': [
            {
              'attributes': {'POSITION': 0},
              if (morph)
                'targets': [
                  {'POSITION': 0},
                ],
            },
          ],
        },
      ],
      'accessors': [
        {
          'bufferView': 0,
          'componentType': 5126,
          'count': 3,
          'type': 'VEC3',
          'min': [0, 0, 0],
          'max': [1, 1, 1],
        },
      ],
      'buffers': [
        {'byteLength': 36},
      ],
      'bufferViews': [
        {'buffer': 0, 'byteLength': 36},
      ],
    }),
  );
  final padded = (json.length + 3) & ~3;
  final bytes = Uint8List(28 + padded + 36);
  final data = ByteData.sublistView(bytes);
  void word(int at, int value) => data.setUint32(at, value, Endian.little);
  word(0, 0x46546c67);
  word(4, 2);
  word(8, bytes.length);
  word(12, padded);
  word(16, 0x4e4f534a);
  bytes.setRange(20, 20 + json.length, json);
  bytes.fillRange(20 + json.length, 20 + padded, 32);
  word(20 + padded, 36);
  word(24 + padded, 0x004e4942);
  bytes.setRange(
    28 + padded,
    bytes.length,
    Float32List.fromList([0, 0, 0, side, 0, 0, 0, side, side]).buffer
        .asUint8List(),
  );
  return bytes;
}

void main() {
  late MediaFixture f;
  setUp(() async {
    f = await MediaFixture.open();
    // Model reads on the widget clock cannot await the host's real isolate.
    // These facts-only fixtures have no scene; exercise that refusal here.
    final checked = checkModelDisplay(_model());
    f.probe.model = (_) => checked;
  });
  Future<ArtifactRecord> capture([String name = 'lamp.glb']) =>
      f.capture(files: [name], model: _model());
  Future<void> prepare(WidgetTester tester) async {
    await tester.runAsync(() async {
      final art = await capture();
      final description = await f.core.describeMedia(art.id);
      f.probe.thumbnail = (_) => ArtworkFrame(description.members.single);
    });
    await f.mount(tester);
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester, String label) async {
    await Scrollable.ensureVisible(
      tester.element(find.text(label, skipOffstage: false)),
      alignment: 0.75,
    );
    await tester.pumpAndSettle();
  }

  for (final required in [false, true]) {
    testWidgets('anisotropy in tiles and Extensions, required: $required', (
      tester,
    ) async {
      const extension = 'KHR_materials_anisotropy';
      await tester.runAsync(() async {
        final art = await f.capture(
          files: ['lamp.glb'],
          model: _model(extension: extension, required: required),
        );
        final member = (await f.core.describeMedia(art.id)).members.single;
        f.probe.thumbnail = (_) => ArtworkFrame(member);
      });
      await f.mount(tester);
      await tester.pumpAndSettle();
      expect(find.text('1 warning'), required ? findsWidgets : findsNothing);
      await tester.runAsync(f.media.openCandidate);
      await tester.pumpAndSettle();
      expect(
        find.text('1 warning for Unreal'),
        required ? findsOneWidget : findsNothing,
      );
      await reveal(tester, 'Extensions');
      expect(
        find.text('Read by Unreal 5.9'),
        required ? findsNothing : findsOneWidget,
      );
      expect(
        find.text('Unreal 5.9 may refuse it'),
        required ? findsOneWidget : findsNothing,
      );
      await tester.runAsync(() async {
        final folder = Directory('${f.root.path}/Game')..createSync();
        File('${folder.path}/project.godot').writeAsStringSync(
          'config_version=5\n[application]\nconfig/name="Game"\n',
        );
        f.core.saveGameProject(f.asset.projectId, gameFolder: folder.path);
        await f.media.refresh();
      });
      await tester.pumpAndSettle();
      await reveal(tester, 'Extensions');
      expect(find.text(extension), findsOneWidget);
      expect(find.textContaining('Unreal'), findsNothing);
    });
  }

  testWidgets('GLB: Show the same model at different sizes', (tester) async {
    await prepare(tester);
    expect(find.text('10 triangles'), findsWidgets);
    expect(find.text('1 warning'), findsWidgets);
    expect(
      find.bySemanticsLabel(
        RegExp('lamp.glb.*3D model.*10 triangles.*1 warning.*Unreviewed'),
      ),
      findsOneWidget,
    );
    expect(find.text('See all facts'), findsOneWidget);
    await tester.runAsync(f.media.openCandidate);
    await tester.pumpAndSettle();
    final strip = find.byKey(const ValueKey('decision-filmstrip'));
    expect(
      find.descendant(of: strip, matching: find.text('triangles')),
      findsOneWidget,
    );
    expect(find.text('See all facts'), findsNothing);
  });
  testWidgets(
    'shows centimetres on both grids, inspector and sheet but not filmstrip',
    (tester) async {
      const size = '5.0 × 5.0 × 5.0 cm';
      await tester.runAsync(() async {
        final art = await f.capture(
          files: ['medal.glb'],
          model: _model(side: .05, extension: 'KHR_materials_anisotropy'),
        );
        final member = (await f.core.describeMedia(art.id)).members.single;
        f.probe.thumbnail = (_) => ArtworkFrame(member);
      });
      await f.mount(tester);
      await tester.pumpAndSettle();
      expect(find.text(size), findsNWidgets(2));
      await tester.runAsync(f.media.openCandidate);
      await tester.pumpAndSettle();
      expect(find.text(size), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('decision-filmstrip')),
          matching: find.text(size),
        ),
        findsNothing,
      );
      await tester.runAsync(() async {
        f.media.back();
        await f.session.captureWorkbench.select(f.asset);
        await f.session.captureWorkbench.refresh();
      });
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(ModelPicture),
          matching: find.text(size),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('GLB: Do not start a hidden read', (tester) async {
    final pending = Completer<ArtworkFrame>();
    final art = (await tester.runAsync(() async {
      await f.seed(17);
      await capture('waiting.glb');
      await capture('second.glb');
      return capture();
    }))!;
    f.probe.thumbnail = (request) => pending.future;
    await f.mount(tester, viewport: const Size(1024, 720));
    expect(f.probe.thumbnails, hasLength(2));
    expect(find.text('Reading…'), findsNothing);
    await f.probe.ticks.fire(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Reading…'), findsOneWidget);
    final scroll = tester
        .widget<GridView>(find.byKey(const ValueKey('slot-grid')))
        .controller!;
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    f.probe.thumbnail = (_) => const ArtworkFrame(null);
    pending.complete(
      ArtworkFrame(
        (await tester.runAsync(() => f.core.describeMedia(art.id)))!
            .members
            .single,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      f.probe.thumbnails.map((r) => r.id),
      isNot(contains(f.media.items[2].candidate.artifactId)),
    );
    expect(find.text('10 triangles'), findsNothing);
  });
  Future<void> tapAndWait(WidgetTester tester, String action) async {
    await tester.runAsync(() async {
      final ready = Completer<void>();
      final old = f.media.frame;
      void check() {
        if (!ready.isCompleted &&
            f.media.facts != null &&
            f.media.frame != null &&
            !identical(f.media.frame, old)) {
          ready.complete();
        }
      }

      f.media.addListener(check);
      try {
        await tester.tap(find.text(action));
        await ready.future;
      } finally {
        f.media.removeListener(check);
      }
    });
    await tester.pumpAndSettle();
  }

  testWidgets('renders a long warning with no underscore', (tester) async {
    final name = 'a' * 20000;
    await tester.runAsync(
      () => f.capture(
        files: ['long.glb'],
        model: _model(extension: name),
      ),
    );
    await f.mount(tester);
    await tester.runAsync(f.media.openCandidate);
    await tester.pumpAndSettle();
    expect(find.text('Uses $name'), findsOneWidget);
    expect(find.text('1 warning for Unreal'), findsOneWidget);
  });

  testWidgets('builds expanded mesh rows on demand', (tester) async {
    await tester.runAsync(
      () => f.capture(files: ['parts.glb'], model: _model(placements: 1500)),
    );
    await f.mount(tester);
    await tester.runAsync(f.media.openCandidate);
    await tester.pumpAndSettle();
    await reveal(tester, 'Show all 1500 meshes');
    await tester.tap(find.text('Show all 1500 meshes'));
    await tester.pumpAndSettle();
    expect(find.text('Part 9'), findsOneWidget);
    expect(find.text('Part 1500', skipOffstage: false), findsNothing);
    await reveal(tester, 'Show fewer');
    expect(find.text('Part 1500'), findsOneWidget);
    expect(find.text('Part 9', skipOffstage: false), findsNothing);
    expect(find.text('Show fewer'), findsOneWidget);
  });
  testWidgets('opens hidden facts and expands lists independently', (
    tester,
  ) async {
    await prepare(tester);
    await tapAndWait(tester, 'See all facts');
    expect(find.text('1 warning for Unreal'), findsOneWidget);
    await tester.tap(find.text('Model facts'));
    await tester.pumpAndSettle();
    expect(find.text('1 warning for Unreal'), findsNothing);
    expect(find.textContaining('1 warning'), findsWidgets);
    await tester.tap(find.textContaining('Model facts'));
    await tester.pumpAndSettle();
    await reveal(tester, 'Show all 10 meshes');
    expect(find.text('Part 8'), findsOneWidget);
    expect(find.text('Part 9'), findsNothing);
    await tester.tap(find.text('Show all 10 meshes'));
    await tester.pumpAndSettle();
    await reveal(tester, 'Show fewer');
    expect(find.text('Part 10'), findsOneWidget);
    await tester.tap(find.text('Show fewer'));
    await tester.pumpAndSettle();
    expect(find.text('Part 10'), findsNothing);
    final reads = f.probe.describes.length;
    await tester.runAsync(() async {
      final folder = Directory('${f.root.path}/Game')..createSync();
      File('${folder.path}/project.godot').writeAsStringSync(
        'config_version=5\n[application]\nconfig/name="Game"\n',
      );
      f.core.saveGameProject(f.asset.projectId, gameFolder: folder.path);
      await f.media.refresh();
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('for Unreal'), findsNothing);
    await reveal(tester, 'Extensions');
    expect(find.text('EXT_example'), findsOneWidget);
    expect(f.probe.describes, hasLength(reads));
  });
  testWidgets('arrows scroll focused facts instead of turning', (tester) async {
    await tester.runAsync(() async {
      await f.capture();
      await capture();
    });
    await f.mount(tester, viewport: const Size(1024, 720));
    final before = f.core.watermark;
    await tester.runAsync(f.media.openCandidate);
    await tester.pumpAndSettle();
    expect(find.text('Compare…'), findsWidgets);
    expect(find.text('Fit'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    expect(f.media.viewer!.zoom, isNull);
    expect(find.text('Frame'), findsOneWidget);
    await tester.tap(find.text('Size').last);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    final bottom = find.text('EXT_example').hitTestable();
    expect(bottom, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(bottom, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(bottom, findsNothing);
    expect(find.text('Triangles').hitTestable(), findsOneWidget);
    await reveal(tester, '1 warning for Unreal');
    expect(find.text('1 warning for Unreal').hitTestable(), findsOneWidget);
    await tester.runAsync(
      () => tester.sendKeyEvent(LogicalKeyboardKey.pageDown),
    );
    await tester.pumpAndSettle();
    expect(find.text('Fit'), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Slot candidates');
    expect(f.core.watermark, before);
  });
  testWidgets(
    'a failed model request offers a retry instead of a pending sheet',
    (tester) async {
      await prepare(tester);
      f.probe.description = (_) async => throw const FileSystemException();
      await tester.runAsync(f.media.openCandidate);
      await tester.pumpAndSettle();
      expect(find.text('Reading the model…'), findsNothing);
      expect(find.text('Try again'), findsOneWidget);
      f.probe.description = null;
      await tapAndWait(tester, 'Try again');
      expect(find.text('Triangles').hitTestable(), findsOneWidget);
      await reveal(tester, 'Meshes');
      expect(find.text('Meshes').hitTestable(), findsOneWidget);
    },
  );
  testWidgets('Page Down still navigates after a pending model read fails', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await capture('other.fbx');
      await capture();
    });
    await f.mount(tester);
    late Completer<MediaDescription> pending;
    late Future<void> opening;
    await tester.runAsync(() async {
      pending = Completer<MediaDescription>();
      f.probe.description = (_) => pending.future;
      opening = f.media.openCandidate();
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      pending.completeError(const FileSystemException());
      await opening;
    });
    await tester.pumpAndSettle();
    expect(find.text('Try again'), findsOneWidget);
    f.probe.description = null;
    await tester.runAsync(
      () => tester.sendKeyEvent(LogicalKeyboardKey.pageDown),
    );
    await tester.pumpAndSettle();
    expect(f.media.viewerIndex, 1);
  });
  test('chooses units before rounding on every surface', () {
    String size(double width) => ModelView('glb', {
      'facts': {
        'sizeMetres': {'width': width, 'depth': .5, 'height': .5},
      },
    }, godot: false).size;
    expect(size(.9996), '100.0 × 50.0 × 50.0 cm');
    expect(size(1), '1.00 × 0.50 × 0.50 m');
  });
  test('distinguishes flat thin absent and unknown', () {
    String size(num width, num depth, num height) => ModelView('glb', {
      'facts': {
        'sizeMetres': {'width': width, 'depth': depth, 'height': height},
      },
    }, godot: false).size;
    expect(size(.05, 0, .00049), '5.0 × 0.0 × <0.1 cm');
    expect(size(.05, .0005, .05), '5.0 × 0.1 × 5.0 cm');
    expect(size(1, .0004, 0), '1.00 × 0.00 × 0.00 m');
    expect(
      ModelView('glb', {
        'facts': {'vertices': 0},
      }, godot: false).size,
      'None',
    );
    expect(
      ModelView('glb', {
        'facts': {'vertices': 3},
      }, godot: false).size,
      'Not checked',
    );
  });
  testWidgets('keeps verified facts on display failure only', (tester) async {
    await tester.runAsync(() => capture('lamp.fbx'));
    await f.mount(tester);
    f.probe.describeLimit = (MediaReason.decodeLimit, MediaLimit.busy);
    await tester.runAsync(f.media.openCandidate);
    await tester.pumpAndSettle();
    expect(find.text('Reading took too long'), findsOneWidget);
    expect(f.media.canSave, isTrue);
    f.probe.describeLimit = null;
    await tapAndWait(tester, 'Try again');
    expect(
      find.textContaining('No 3D view or facts for FBX files'),
      findsOneWidget,
    );
    f.probe.describeLimit = (MediaReason.missingOrCorrupt, null);
    await tester.runAsync(f.media.tryAgain);
    await tester.pumpAndSettle();
    expect(
      find.text('The stored copy of this artwork is damaged'),
      findsOneWidget,
    );
    expect(f.media.canSave, isFalse);
  });
}
