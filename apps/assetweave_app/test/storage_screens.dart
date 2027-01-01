import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:assetweave_app/src/capture_io.dart';
import 'package:assetweave_app/src/capture_workbench.dart';
import 'package:assetweave_app/src/disk_readout.dart';
import 'package:assetweave_app/src/preferences.dart';
import 'package:assetweave_app/src/workbench.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'media_workbench_test.dart' show MediaFixture;
import 'model_screens.dart' show loadScreenFonts;

const _m = 1 << 20;
const _g = 1 << 30;
const _path = r'F:\Art\AssetWeave';
const _parts = [
  ('crane_tower.glb', 96.4),
  ('crane_arm.glb', 88.2),
  ('crane_cab.glb', 100.1),
  ('crane_hook.glb', 41.5),
  ('crane_base.glb', 86.4),
];
const _turn = [
  ('crane_turn_01.png', 22.8),
  ('crane_turn_02.png', 23.1),
  ('crane_turn_03.png', 25.0),
  ('crane_turn_04.png', 25.5),
];

Future<void> _viewer(MediaFixture f, String state) async {
  final gif = state == 'viewer-gif';
  final large = state == 'viewer-too-large';
  final art = await f.capture(
    files: [gif ? 'gear.gif' : 'gear_hires.png'],
    model: [1],
  );
  f.probe.widgetThumbnails = true;
  f.probe.description = (_) async => MediaDescription(
    art.snapshot,
    MediaIntegrity.verified,
    MediaPlayback.unconfigured,
    [
      MemberMedia(
        member: art.members.single,
        format: gif ? MediaFormat.gif : MediaFormat.png,
        width: large ? 9000 : 2048,
        height: large ? 9000 : 2048,
        frameCount: gif ? 5 : 1,
        reason: MediaReason.decodeLimit,
        detail: large ? MediaLimit.size : MediaLimit.aggregate,
      ),
    ],
  );
  await f.session.captureWorkbench.refresh();
  await f.media.refresh();
  f.media.selectCandidate(f.media.items.single.candidate.id);
  await f.media.readFacts();
  await f.media.openCandidate();
}

Future<void> _seed(MediaFixture f, String state) async {
  final session = f.session;
  final capture = session.captureWorkbench;
  final many = state.endsWith('-many');
  final saving = state == 'saving-separate';
  final partial = state.startsWith('disk-full-separate') || saving;
  final failed = state.startsWith('disk-full');
  final checked = state == 'short-checked-again';
  final hold = Completer<int?>();
  addTearDown(() => hold.complete(null));
  final free = switch (state) {
    'library-both-unknown' ||
    'library-free-unknown' ||
    'free-unknown-a' => null,
    'short-one-file' => 12 * _m,
    'short' => (96.2 * _m).ceil(),
    'short-checked-again' => (180.6 * _m).ceil(),
    'disk-full-together' => (53.6 * _m).ceil(),
    'saving-separate' => (148.3 * _m).ceil(),
    _ when partial => 40 * _m,
    _ => (212.4 * _g).ceil(),
  };
  var first = true;
  session.disk?.close();
  session.libraryPath = _path;
  final disk = session.disk = DiskReadout(
    _path,
    () => DateTime(2026, 12, 30, 13, 31),
    session.schedule,
    () {},
    probe: (_) async => free,
    count: (_) async {
      if (state == 'library-first-count' ||
          (!first && state == 'library-counting-again')) {
        return hold.future;
      }
      if (!first ||
          state == 'library-not-counted' ||
          state == 'library-both-unknown') {
        return null;
      }
      return ((many
                  ? 19.2
                  : partial
                  ? 18.6
                  : 18.4) *
              _g)
          .round();
    },
  );
  await disk.check();
  if (state == 'library-first-count') {
    unawaited(disk.recount());
  } else {
    await disk.recount();
  }
  first = false;
  if (state == 'library-counting-again') {
    unawaited(disk.recount());
    await f.probe.ticks.firePending(const Duration(milliseconds: 400));
  }
  if (state == 'library-recount-failed') await disk.recount();
  if (state.startsWith('viewer-')) return _viewer(f, state);
  await capture.select(f.asset);
  if (state.startsWith('library-')) return;
  final files = switch (state) {
    'form-empty' => <(String, double)>[],
    'short-one-file' || 'fits-one-file' => [('crane_concept.png', 28.4)],
    'fits-together' || 'free-unknown-a' || 'disk-full-together' => _turn,
    'validation' => [
      ('prop_01.png', 0.4),
      ('prop_02.png', 141.2),
      ('prop_01.png', 0.5),
    ],
    'validation-split' => [for (var i = 1; i <= 9; i++) ('prop_0$i.png', 0.3)],
    _ when many => [
      for (final (i, size) in [50.2, 44.6, 47.0, 39.9, 46.3].indexed)
        ('crane_part_${20 + i}.glb', size),
    ],
    _ when partial => _parts.sublist(2),
    _ => _parts,
  };
  capture.addFiles(
    CaptureDestination(f.asset),
    CaptureFiles([
      for (final (name, mb) in files)
        (path: '$_path\\$name', name: name, byteCount: (mb * _m).floor()),
    ], const []),
  );
  await capture.refresh();
  final draft = capture.draft!;
  if (!state.startsWith('validation')) {
    draft.slotId = f.other.id;
    draft.notes = 'For the harbour scene.';
    draft.prompt = 'Tall dock crane, painted steel, one hook.';
  }
  if (state.startsWith('validation')) {
    capture.setKind(ArtworkKind.png);
    await capture.submit();
  }
  if (checked) draft.checkedAt = '14:07';
  draft.driveFull = failed;
  if (partial) {
    draft.separate = true;
    draft.savedNames.addAll(
      many
          ? [
              for (var i = 1; i <= 19; i++)
                'crane_part_${i.toString().padLeft(2, '0')}',
            ]
          : ['crane_tower', 'crane_arm'],
    );
    draft.name = draft.savedNames.first;
  }
  if (saving) {
    capture.running = capture.showProgress = true;
    capture.batchCount = 5;
    capture.batchPosition = 3;
    capture.fraction = 0.56;
    capture.progress = (
      phase: CapturePhase.copying,
      bytes: 61 * _m,
      totalBytes: draft.members.first.file.byteCount,
      memberOrdinal: 0,
      memberBytes: 61 * _m,
      memberTotal: draft.members.first.file.byteCount,
    );
    addTearDown(() => capture.running = false);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadScreenFonts);
  final states = [
    for (final file in Directory(
      '../../docs/design/bigger-files/screenshots',
    ).listSync())
      if (file.path.endsWith('.png') &&
          file.path.contains('dark-') &&
          !file.path.contains('free-unknown-b') &&
          !file.path.contains('all-lines'))
        file.uri.pathSegments.last.split('.').first,
    'dark-validation',
    'dark-validation-split',
    'dark-viewer-budget',
    'dark-viewer-too-large',
    'dark-viewer-gif',
  ];
  for (final name in states) {
    final state = name.split('dark-').last;
    testWidgets(name, (tester) async {
      final viewer = state.startsWith('viewer-');
      final f = (await tester.runAsync(() async {
        final fixture = await MediaFixture.open(
          projectName: viewer ? 'Darksail' : 'Harbour',
          assetName: viewer ? 'Gear' : 'Dock crane',
          slotName: 'Icon 64',
          otherName: 'World',
        );
        await _seed(fixture, state);
        return fixture;
      }))!;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = name.startsWith('compact')
          ? const Size(1024, 720)
          : name.startsWith('wide')
          ? const Size(1920, 1080)
          : const Size(1440, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final boundary = GlobalKey();
      for (final theme in [ThemeChoice.dark, ThemeChoice.light]) {
        f.session.theme = theme;
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: AssetWeaveApp(session: f.session, setTitle: (_) {}),
          ),
        );
        await tester.pumpAndSettle();
        TestGesture? mouse;
        if (state.endsWith('tooltip') ||
            state.endsWith('failed') ||
            state.endsWith('not-counted')) {
          mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
          await mouse.addPointer();
          await mouse.moveTo(
            tester.getCenter(find.text(f.session.disk!.label)),
          );
          await tester.pump(const Duration(seconds: 1));
          await tester.pumpAndSettle();
        }
        if (viewer) {
          expect(
            find.textContaining(
              'AssetWeave ${state.endsWith('large') ? 'previews' : 'decodes'}',
            ),
            findsOneWidget,
          );
        }
        await tester.runAsync(() async {
          final box =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await box.toImage(pixelRatio: 1);
          try {
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final out = Directory(Platform.environment['STORAGE_SCREENS']!)
              ..createSync(recursive: true);
            await File(
              '${out.path}/${name.replaceFirst('dark-', '${theme.name}-')}.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
        await mouse?.removePointer();
        await tester.pumpAndSettle();
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
