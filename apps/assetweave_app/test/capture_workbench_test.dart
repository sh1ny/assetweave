import 'dart:async';
import 'dart:io';

import 'package:assetweave_app/src/capture_io.dart';
import 'package:assetweave_app/src/capture_panels.dart';
import 'package:assetweave_app/src/capture_workbench.dart';
import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/controls.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/decision_commands.dart';
import 'package:assetweave_app/src/disk_readout.dart';
import 'package:assetweave_app/src/media/media_commands.dart';
import 'package:assetweave_app/src/workbench.dart';
import 'package:assetweave_app/src/workspace_commands.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'session_test.dart' show ManualTicks;

void main() {
  late Directory root;
  late AssetWeave core;
  late CatalogSession session;
  late CaptureWorkbench captures;
  late ProjectRecord project;
  late AssetRecord asset;
  late SlotRecord icon;
  late SlotRecord held;
  late CaptureFile first;
  late CaptureFile second;
  late ManualTicks ticks;
  late _CaptureGate gate;
  late _HostProbe probe;
  late DateTime time;

  setUp(() async {
    time = DateTime.utc(2026, 12, 4, 9);
    root = Directory.systemTemp.createTempSync('assetweave-capture-view-');
    final ref = LibraryRef(root.uri.resolve('library').toFilePath());
    core = await AssetWeave.open(ref, channel: Channel.app, clock: () => time);
    project = core.createProject(CreateProjectInput(name: 'Harbor'));
    asset = core.createAsset(project.id, CreateCatalogInput(name: 'Gear'));
    icon = core.createSlot(asset.id, CreateCatalogInput(name: 'Icon 32'));
    held = core.createSlot(asset.id, CreateCatalogInput(name: 'Held 48'));
    CaptureFile file(String name, List<int> bytes) {
      final file = File.fromUri(root.uri.resolve(name))
        ..writeAsBytesSync(bytes);
      return (path: file.path, name: name, byteCount: bytes.length);
    }

    first = file('first.png', [4, 1]);
    second = file('second.png', [1, 2, 0]);
    ticks = ManualTicks();
    gate = _CaptureGate();
    probe = _HostProbe();
    session = CatalogSession(
      countBytes: (_) => probe.count(),
      freeBytes: (_) => probe.space(),
      connect: () async => _ProbeHost(
        await LocalCoreHost.open(
          ref,
          clock: () => time,
          captureReaders: CaptureReaderPool(
            limit: 1,
            open: () => _GatedSource(gate),
            waitForRead: (read) => Future.any([read, gate.deadline.future]),
          ),
        ),
        probe,
      ),
      clock: () => time,
      schedule: ticks.schedule,
    );
    captures = session.captureWorkbench;
    addTearDown(() async {
      gate.release();
      await session.close();
      session.dispose();
      core.close();
      root.deleteSync(recursive: true);
    });
    await session.open();
    session.select(project);
    await captures.refresh();
    await captures.select(asset, icon);
  });

  void add(List<CaptureFile> files) => captures.addFiles(
    CaptureDestination(asset, icon),
    CaptureFiles(files, const []),
  );

  test('Large files: stop the desktop host one byte short', () async {
    int? free = 1;
    final host = await LocalCoreHost.open(
      LibraryRef(session.libraryPath!),
      clock: () => time,
      freeBytes: (_) => free,
    );
    addTearDown(host.close);
    final request = CaptureInput(
      operationId: '4ea78aea-c512-476d-a34a-bca9d4cec3e9',
      projectId: project.id,
      assetId: asset.id,
      kind: 'opaque',
      name: 'Image',
      sources: [FileSource(first.path)],
    );
    final phases = <CapturePhase>[];
    await expectLater(
      host.capture(request, onProgress: (p) => phases.add(p.phase)),
      throwsA(
        isA<AssetWeaveError>().having(
          (e) => e.message,
          'shortage',
          'Not enough space on the library drive.',
        ),
      ),
    );
    expect(phases, isNot(contains(CapturePhase.copying)));
    free = null;
    final saved = await host.capture(request);
    expect(core.readArtifactOriginal(saved.artifactId!, 0), [4, 1]);
  });

  Future<void> showForm(WidgetTester tester, List<CaptureFile> files) async {
    tester.view.physicalSize = const Size(960, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    if (files.isNotEmpty) {
      await tester.runAsync(() async {
        add(files);
        await captures.refresh();
      });
    }
    await tester.pumpWidget(AssetWeaveApp(session: session, setTitle: (_) {}));
    await tester.pumpAndSettle();
  }

  bool enabled(WidgetTester tester, String label) =>
      tester
          .widget<AwButton>(find.widgetWithText(AwButton, label).last)
          .onPressed !=
      null;

  for (final (phase, label, total, fraction, value) in [
    (CapturePhase.reading, 'Read', 100, 0.23, '23'),
    (CapturePhase.copying, 'Copy', 100, 0.76, '76'),
    (CapturePhase.reading, 'Read', null, 0.0, ''),
  ]) {
    testWidgets('Capture progress: $label with total $total', (tester) async {
      await tester.runAsync(() async {
        add([first]);
        await captures.refresh();
      });
      captures.running = captures.showProgress = true;
      addTearDown(() => captures.running = false);
      captures.fraction = fraction;
      captures.progress = (
        phase: phase,
        bytes: 0,
        totalBytes: total,
        memberOrdinal: 0,
        memberBytes: 0,
        memberTotal: total,
      );
      await showForm(tester, []);
      final node = tester.getSemantics(
        find.bySemanticsLabel('Capture progress, $label'),
      );
      expect(node.label, 'Capture progress, $label');
      expect(node.value, value);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Large files: Check a batch', (tester) async {
    probe.free = 200 << 20;
    await showForm(tester, [
      for (final item in [first, second])
        (path: item.path, name: item.name, byteCount: 100 << 20),
    ]);
    expect(find.text('Needs 200.0 MiB · 200.0 MiB free'), findsOneWidget);
    expect(enabled(tester, 'Capture'), isTrue);
    probe.failAfter = 1;
    await tester.runAsync(() => captures.submit(separate: true));
    await tester.pumpAndSettle();
    expect(find.textContaining('Needs 100.0 MiB'), findsOneWidget);
    expect(captures.draft!.members.single.label, second.name);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Large files: block only known shortages', (tester) async {
    probe.free = 4;
    await showForm(tester, [first, second]);
    captures.setKind(ArtworkKind.png);
    await captures.submit();
    await tester.pumpAndSettle();
    expect(find.text('1.0 B more needed'), findsOneWidget);
    expect(enabled(tester, 'Capture'), isFalse);
    expect(enabled(tester, 'Capture 2 separately'), isFalse);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      isNot('Check again'),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Check again');
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Checked at '), findsOneWidget);
    probe.free = 5;
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(find.text('Check again'), findsNothing);
    expect(enabled(tester, 'Capture 2 separately'), isTrue);
    expect(enabled(tester, 'Capture'), isTrue);
    expect(probe.requests, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Large files: notice without disabling save', (tester) async {
    probe.free = null;
    await showForm(tester, [
      first,
      (path: second.path, name: second.name, byteCount: null),
    ]);
    captures.setKind(ArtworkKind.png);
    await captures.submit();
    await tester.pumpAndSettle();
    expect(
      find.text('Needs at least 2.0 B · Free space unknown'),
      findsOneWidget,
    );
    expect(find.textContaining('You can still capture.'), findsOneWidget);
    expect(enabled(tester, 'Capture'), isTrue);
    expect(enabled(tester, 'Capture 2 separately'), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Large files: count after app and agent captures', (
    tester,
  ) async {
    await showForm(tester, [first]);
    expect(find.textContaining('Library 1.0 MiB ·'), findsOneWidget);
    probe.used = 2 << 20;
    await tester.runAsync(() => captures.submit());
    await tester.pumpAndSettle();
    expect(find.textContaining('Library 2.0 MiB ·'), findsOneWidget);
    final slow = probe.scan = Completer<int?>();
    await tester.runAsync(() async {
      final agent = await AssetWeave.open(
        LibraryRef(session.libraryPath!),
        channel: Channel.agent,
        clock: () => time,
      );
      try {
        await agent.captureFiles(
          CaptureInput(
            operationId: CaptureInput.newOperationId(),
            projectId: project.id,
            assetId: asset.id,
            kind: 'opaque',
            name: 'Other',
            sources: [FileSource(second.path)],
          ),
        );
      } finally {
        agent.close();
      }
      await session.pollNow();
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('Counting again…'), findsNothing);
    await ticks.firePending(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.textContaining('Counting again…'), findsOneWidget);
    slow.complete(null);
    await tester.pumpAndSettle();
    expect(find.textContaining('Library 2.0 MiB at '), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Large files: Retry after the drive fills', (tester) async {
    probe.failAfter = 1;
    await showForm(tester, [first, second]);
    await tester.runAsync(() => captures.submit(separate: true));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('filled up after 1 of 2 artworks'),
      findsOneWidget,
    );
    expect(find.textContaining('Saved to Gear: first.'), findsOneWidget);
    expect(find.textContaining('Not saved'), findsOneWidget);
    final failed = captures.draft!.retryId;
    probe.free = 0;
    await tester.runAsync(() => captures.submit());
    await tester.pumpAndSettle();
    expect(probe.requests, hasLength(2));
    expect(find.textContaining('Checked at '), findsOneWidget);
    probe.free = null;
    await tester.runAsync(() => captures.submit());
    expect(probe.requests.last, failed);
    expect(
      core.listArtifacts(asset.id).items.map((item) => item.name),
      unorderedEquals(['first', 'second']),
    );
    await tester.pumpWidget(const SizedBox());
  });

  test(
    'Large files: count hidden, staged and orphaned bytes but not links',
    () async {
      final folder = Directory.fromUri(root.uri.resolve('count/'))
        ..createSync();
      for (final name in [
        'catalog.db',
        'catalog.db-wal',
        'artwork/orphan/file',
        'staging/job/tmp',
        'hidden',
      ]) {
        File.fromUri(folder.uri.resolve(name))
          ..createSync(recursive: true)
          ..writeAsBytesSync([1, 2, 3]);
      }
      expect(
        (await Process.run('attrib', [
          '+h',
          File.fromUri(folder.uri.resolve('hidden')).path,
        ])).exitCode,
        0,
      );
      final link = Link.fromUri(folder.uri.resolve('outside'));
      await link.create(root.path);
      try {
        expect(await countLibraryBytes(folder.path), 15);
        expect(await countLibraryBytes(link.path), isNull);
      } finally {
        await link.delete();
      }
    },
  );

  test(
    'Large files: incomplete counts, stale space reads and earlier dates',
    () async {
      final old = Completer<int?>();
      var reads = 0;
      final disk = DiskReadout(
        session.libraryPath!,
        () => time,
        ticks.schedule,
        () {},
        count: (_) => probe.count(),
        probe: (_) => ++reads == 1 ? old.future : Future.value(1025),
      );
      addTearDown(disk.close);
      expect(disk.label, 'Counting library size… · Free space unknown');
      probe.used = null;
      await disk.recount();
      expect(disk.label, 'Library size unknown · Free space unknown');
      final pending = disk.check();
      await disk.check();
      old.complete(0);
      await pending;
      expect(disk.label, 'Library size unknown · 1.0 KiB free');
      expect(diskSize(1025, DiskRounding.up), '1.1 KiB');
      expect(diskSize(1 << 40), '1.0 TiB');
      probe.used = 1 << 30;
      await disk.recount();
      time = time.add(const Duration(days: 1));
      probe.used = null;
      await disk.recount();
      expect(disk.label, 'Library 1.0 GiB at 4 Dec · 1.0 KiB free');
    },
  );

  test(
    'Large files: recover a committed save even if the rest no longer fits',
    () async {
      add([first, second]);
      probe.loseReply = true;
      await captures.submit(separate: true);
      final operation = captures.draft!.retryId;
      expect(core.listArtifacts(asset.id).items.single.name, 'first');
      probe.free = 0;
      await session.open();
      await captures.submit();
      expect(probe.requests, [operation, operation]);
      expect(captures.draft!.members.single.label, second.name);
      expect(
        captures.draft!.spaceNotice(session.disk!)!.title,
        contains('after 1 of 2 artworks'),
      );
      expect(core.listArtifacts(asset.id).items.single.name, 'first');
    },
  );

  test('editing placement does not change the draft row', () async {
    add([first]);
    final draft = captures.draft!;
    captures.details(CaptureField.model, 'model one');
    captures.setSlot(held.id);
    await captures.select(asset, held);
    captures.addFiles(
      CaptureDestination(asset, held),
      CaptureFiles([second], const []),
    );
    expect(captures.draft!.slotId, held.id);
    expect(captures.draft!.model, isEmpty);
    await captures.select(asset, icon);
    add([second]);
    expect(captures.draft, same(draft));
    expect(draft.slotId, held.id);
    expect(draft.model, 'model one');
    expect(draft.members.map((member) => member.label), [
      'first.png',
      'second.png',
    ]);
    expect(core.listArtifacts(asset.id).items, isEmpty);
  });

  test('a new session has no previous draft or retry', () async {
    add([first]);
    final was = captures.draft;
    final fresh = CatalogSession(
      connect: session.connect,
      clock: () => time,
      schedule: (_, _) => () {},
    );
    addTearDown(() async {
      await fresh.close();
      fresh.dispose();
    });
    await fresh.open();
    fresh.select(project);
    final next = fresh.captureWorkbench;
    await next.select(asset, icon);
    expect(next.draft, isNull);
    expect(was!.members.single.label, first.name);
    expect(core.listArtifacts(asset.id).items, isEmpty);
  });

  test(
    'keeps ordered bytes and sourced details, then resets transient fields',
    () async {
      final otherProject = core.createProject(
        CreateProjectInput(name: 'Other'),
      );
      final otherAsset = core.createAsset(
        otherProject.id,
        CreateCatalogInput(name: 'References'),
      );
      final parent = (await core.captureFiles(
        CaptureInput(
          operationId: CaptureInput.newOperationId(),
          projectId: otherProject.id,
          assetId: otherAsset.id,
          kind: 'opaque',
          name: 'Source sheet',
          sources: [FileSource(first.path)],
        ),
      )).artifact!;
      add([first, second]);
      captures.move(1, -1);
      captures.details(CaptureField.name, 'Run cycle');
      captures.details(CaptureField.notes, 'my notes');
      captures.details(CaptureField.prompt, 'my prompt');
      captures.details(CaptureField.model, 'my model');
      captures.details(CaptureField.producer, 'artist');
      captures.toggleInput(
        artifact: core.listArtifacts(otherAsset.id).items.single,
        asset: otherAsset,
        project: otherProject,
      );
      captures.setRole(parent.id, 'reference');
      await captures.submit();
      final artifact = core.listArtifacts(asset.id).items.single;
      expect(artifact.name, 'Run cycle');
      expect(core.readArtifactOriginal(artifact.id, 0), [1, 2, 0]);
      expect(core.readArtifactOriginal(artifact.id, 1), [4, 1]);
      final candidate = core.listCandidates(icon.id).items.single;
      expect(candidate.artifactId, artifact.id);
      expect(core.getSlot(icon.id).selectedCandidateId, isNull);
      expect(
        core.listArtifactInputs(artifact.id).items.single.inputArtifactId,
        parent.id,
      );
      final facts = core
          .listProvenance(artifact.id)
          .items
          .map((item) => item.claim.toJson());
      expect(
        facts,
        containsAll([
          containsPair('value', 'my prompt'),
          containsPair('value', 'my model'),
          allOf(
            containsPair('value', 'artist'),
            containsPair('source', {'kind': 'app'}),
          ),
        ]),
      );
      final draft = captures.draft!;
      expect(draft.members, isEmpty);
      expect(draft.name, isEmpty);
      expect(draft.notes, isEmpty);
      expect(draft.prompt, isEmpty);
      expect(draft.model, 'my model');
      expect(draft.producer, 'artist');
      expect(draft.inputs.single.artifact.id, parent.id);
      expect(draft.slotId, icon.id);
    },
  );

  test('does not send an invalid draft or start an invalid batch', () async {
    add([first, second]);
    captures.setKind(ArtworkKind.png);
    captures.rename(1, '.');
    final before = core.watermark;
    await captures.submit(separate: true);
    expect(core.watermark, before);
    expect(captures.draft!.memberIssue(1), isNotNull);
    captures.rename(1, first.name);
    await captures.submit();
    expect(core.watermark, before);
    expect(captures.draft!.members, hasLength(2));
    expect(captures.draft!.memberIssue(1), isNotNull);
  });

  test(
    'resumes a separate batch without repeating its committed prefix',
    () async {
      final parent = (await core.captureFiles(
        CaptureInput(
          operationId: CaptureInput.newOperationId(),
          projectId: project.id,
          assetId: asset.id,
          kind: 'opaque',
          name: 'Reference',
          sources: [FileSource(first.path)],
        ),
      )).artifact!;
      add([first, second]);
      captures.toggleInput(
        artifact: core.listArtifacts(asset.id).items.single,
        asset: asset,
        project: project,
      );
      captures.setRole(parent.id, 'reference');
      captures.setKind(ArtworkKind.png);
      File(second.path).deleteSync();
      await captures.submit(separate: true);
      final firstReceipt = core
          .listArtifacts(asset.id)
          .items
          .singleWhere((item) => item.id != parent.id);
      expect(firstReceipt.name, 'first');
      final draft = captures.draft!;
      expect(draft.members.single.label, 'second.png');
      expect(draft.savedInBatch, 1);
      expect(draft.notice!.reason, CaptureFailureReason.unreadable);
      final failedId = draft.retryId;
      expect(failedId, isNotNull);
      File(second.path).writeAsBytesSync([1, 2, 0]);
      await captures.submit();
      final artworks = core
          .listArtifacts(asset.id)
          .items
          .where((item) => item.id != parent.id);
      expect(
        artworks.map((item) => item.name),
        unorderedEquals(['first', 'second']),
      );
      expect(
        artworks.singleWhere((item) => item.name == 'second').operationId,
        failedId,
      );
      expect(
        artworks.singleWhere((item) => item.name == 'first').id,
        firstReceipt.id,
      );
      expect(probe.requests.toSet(), hasLength(2));
      for (final item in artworks) {
        final input = core.listArtifactInputs(item.id).items.single;
        expect(input.inputArtifactId, parent.id);
        expect(input.role, 'reference');
      }
    },
  );

  test('shows committed agent arrivals without replacing a draft', () async {
    add([first]);
    final draft = captures.draft;
    final agent = await AssetWeave.open(
      LibraryRef(session.libraryPath!),
      channel: Channel.agent,
      clock: () => time,
    );
    addTearDown(agent.close);
    final result = await agent.captureFiles(
      CaptureInput(
        operationId: CaptureInput.newOperationId(),
        projectId: project.id,
        assetId: asset.id,
        kind: 'png',
        name: 'Agent capture',
        sources: [FileSource(second.path)],
      ),
    );
    await session.pollNow();
    await captures.refresh();
    expect(captures.draft, same(draft));
    expect(captures.newOn(asset.id), 1);
    expect(captures.artworks.single.id, result.artifactId);
    expect(captures.artworks.single.actor, Channel.agent);
    await captures.submit();
    await session.pollNow();
    await captures.refresh();
    expect(captures.newOn(asset.id), 1);
    await ticks.fire(const Duration(seconds: 2));
    expect(captures.announcement, 'An agent captured Agent capture to Gear.');
  });

  test(
    'refresh failure preserves the open draft and retries without a write',
    () async {
      add([first]);
      final draft = captures.draft!;
      final watermark = core.watermark;
      probe.failArtworkList = true;
      await captures.refresh();
      expect(captures.loadError, isNotNull);
      expect(captures.draft, same(draft));
      expect(draft.members.single.file.path, first.path);
      probe.failArtworkList = false;
      await session.pollNow();
      await captures.refresh();
      expect(captures.loadError, isNull);
      expect(captures.draft, same(draft));
      expect(core.watermark, watermark);
    },
  );

  test('progress is delayed and monotonic through copy and a stall', () async {
    add([first]);
    gate.hold = (path, copy) => copy;
    final pending = captures.submit();
    await gate.entered.future;
    expect(captures.progress!.phase, CapturePhase.copying);
    expect(captures.showProgress, isFalse);
    expect(captures.canStop, isFalse);
    final afterRead = probe.progress
        .where((item) => item.$1 == CapturePhase.reading)
        .last
        .$2;
    expect(captures.fraction, greaterThanOrEqualTo(afterRead));
    await ticks.fire(const Duration(milliseconds: 400));
    expect(captures.showProgress, isTrue);
    await ticks.fire(const Duration(seconds: 5));
    expect(captures.waiting, isTrue);
    gate.deadline.completeError(TimeoutException('injected read deadline'));
    await pending;
    expect(captures.draft!.notice!.reason, CaptureFailureReason.stalled);
    expect(captures.draft!.memberIssue(0), isNotNull);
    expect(core.listArtifacts(asset.id).items, isEmpty);
  });

  test('close stops while reading and does not register artwork', () async {
    add([first]);
    gate.hold = (path, copy) => !copy;
    final pending = captures.submit();
    await gate.entered.future;
    expect(captures.canStop, isTrue);
    final id = captures.draft!.retryId;
    await session.close();
    await pending;
    expect((await core.captureOperation(id!)).status, CaptureStatus.absent);
    expect(core.listArtifacts(asset.id).items, isEmpty);
  });

  test(
    'close during member four waits for copy and stops the later members',
    () async {
      final files = [
        for (var index = 1; index <= 9; index++)
          (
            path: (File.fromUri(
              root.uri.resolve('frame-$index.png'),
            )..writeAsBytesSync([index])).path,
            name: 'frame-$index.png',
            byteCount: 1,
          ),
      ];
      add(files);
      captures.setKind(ArtworkKind.png);
      gate.hold = (path, copy) => copy && path == files[3].path;
      final pending = captures.submit(separate: true);
      await gate.entered.future;
      expect(
        core.listArtifacts(asset.id).items.map((item) => item.name),
        unorderedEquals(['frame-1', 'frame-2', 'frame-3']),
      );
      final closing = session.close();
      expect(captures.closing, isTrue);
      expect(captures.running, isTrue);
      expect(captures.canStop, isFalse);
      gate.release();
      await closing;
      await pending;
      expect(
        core.listArtifacts(asset.id).items.map((item) => item.name),
        unorderedEquals(['frame-1', 'frame-2', 'frame-3', 'frame-4']),
      );
      expect(probe.requests, hasLength(4));
    },
  );

  test('retries a lost reply using the committed operation ID', () async {
    add([first]);
    probe.loseReply = true;
    await captures.submit();
    final captured = core.listArtifacts(asset.id).items.single;
    final savedId = captures.draft!.retryId;
    expect(captures.draft!.notice!.title, 'The capture outcome is unknown.');
    expect(session.available, isFalse);
    await session.open();
    await captures.submit();
    expect(core.listArtifacts(asset.id).items.single.id, captured.id);
    expect(probe.requests, [savedId, savedId]);
    expect(captures.draft!.notice!.kind, CaptureNoticeKind.success);
  });

  test('edits and Capture as new allocate different operation IDs', () async {
    add([first]);
    probe.loseReply = true;
    await captures.submit();
    final initial = captures.draft!.retryId;
    File(first.path).writeAsBytesSync([1, 3]);
    await session.open();
    await captures.submit();
    expect(captures.draft!.notice!.actions, contains(CaptureAction.asNew));
    await captures.submit(asNew: true);
    expect(probe.requests, [initial, initial, isNot(initial)]);
    add([second]);
    probe.loseReply = true;
    await captures.submit();
    final lost = captures.draft!.retryId;
    captures.details(CaptureField.name, 'New artwork');
    await session.open();
    await captures.submit();
    expect(probe.requests.last, isNot(lost));
    expect(
      core.listArtifacts(asset.id).items.map((item) => item.name),
      contains('New artwork'),
    );
  });

  testWidgets(
    'opens a slot with the picker and returns to the same draft on drop',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('assetweave/capture');
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'pick') return null;
        return {
          'files': [
            {
              'path': second.path,
              'name': second.name,
              'size': second.byteCount,
            },
            {'path': first.path, 'name': first.name, 'size': first.byteCount},
          ],
          'skipped': ['shortcut.lnk'],
        };
      });
      final folder = Directory.fromUri(root.uri.resolve('assets'))
        ..createSync();
      Future<void> drop(String zone) async {
        await tester.runAsync(
          () => messenger.handlePlatformMessage(
            channel.name,
            const StandardMethodCodec().encodeMethodCall(
              MethodCall('drop', {
                'zone': zone,
                'files': [
                  {'path': folder.path, 'name': 'assets'},
                  {
                    'path': first.path,
                    'name': 'third.png',
                    'size': first.byteCount,
                  },
                ],
                'skipped': <String>[],
              }),
            ),
            null,
          ),
        );
        await tester.pumpAndSettle();
      }

      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        AssetWeaveApp(session: session, setTitle: (_) {}),
      );
      await tester.pumpAndSettle();
      await drop('project:${project.id}');
      expect(captures.draft, isNull);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('second.png'), findsOneWidget);
      expect(find.text('first.png'), findsOneWidget);
      final draft = captures.draft!;
      expect(draft.destination.slot?.id, icon.id);
      captures.details(CaptureField.model, 'local model');
      captures.showAsset();
      await tester.pumpAndSettle();
      await drop('destination:${icon.id}');
      expect(captures.draft, same(draft));
      expect(draft.model, 'local model');
      expect(draft.members.map((entry) => entry.label), [
        'second.png',
        'first.png',
        'third.png',
      ]);
      expect(find.textContaining('assets (folder)'), findsOneWidget);
      expect(core.listArtifacts(asset.id).items, isEmpty);
      captures.setKind(ArtworkKind.sequence);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('capture-name')), '');
      await tester.tap(find.text('Capture').last);
      await tester.pumpAndSettle();
      expect(find.text('Enter a name for this artwork.'), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'name');
      expect(probe.requests, isEmpty);
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      await drop('destination:${icon.id}');
      expect(captures.draft!.members.single.label, 'third.png');
      expect(captures.draft!.model, isEmpty);
      captures.details(CaptureField.model, 'will be discarded by Escape');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await drop('destination:${icon.id}');
      expect(captures.draft!.members.single.label, 'third.png');
      expect(captures.draft!.model, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('pages made-from projects and assets before listing artwork', (
    tester,
  ) async {
    for (var index = 0; index < 49; index++) {
      core.createProject(CreateProjectInput(name: 'Rack $index'));
    }
    final other = core.createProject(CreateProjectInput(name: 'Yard'));
    late AssetRecord sourceAsset;
    for (var index = 0; index < 51; index++) {
      sourceAsset = core.createAsset(
        other.id,
        CreateCatalogInput(
          name: 'Reference ${index.toString().padLeft(2, '0')}',
        ),
      );
    }
    final reference = (await tester.runAsync(
      () => core.captureFiles(
        CaptureInput(
          operationId: CaptureInput.newOperationId(),
          projectId: other.id,
          assetId: sourceAsset.id,
          kind: 'opaque',
          name: 'Source from the last asset',
          sources: [FileSource(first.path)],
        ),
      ),
    ))!.artifact!;
    add([second]);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(AssetWeaveApp(session: session, setTitle: (_) {}));
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Add artwork…'));
    expect(probe.pagesRequested, 0);
    expect(probe.assetQueries, isNot(contains(other.id)));
    await tap(find.text('Load more projects'));
    await tap(find.byKey(const ValueKey('made-from-project')));
    final projectChoice = find.text('Yard').hitTestable();
    await tester.scrollUntilVisible(
      projectChoice,
      220,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(projectChoice);
    await tester.pumpAndSettle();
    expect(probe.assetQueries.where((id) => id == other.id), hasLength(1));
    await tap(find.text('Load more assets'));
    await tap(find.byKey(const ValueKey('made-from-asset')));
    final assetChoice = find.text('Reference 50').hitTestable();
    await tester.scrollUntilVisible(
      assetChoice,
      220,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(assetChoice);
    await tester.pumpAndSettle();
    await tap(find.text('Source from the last asset'));
    expect(captures.draft!.inputs.single.artifact.id, reference.id);
    await tester.pumpWidget(const SizedBox());
  });

  test(
    'producer suggestions use only recent artwork from the destination asset',
    () async {
      final other = core.createAsset(
        project.id,
        CreateCatalogInput(name: 'Elsewhere'),
      );
      Future<void> preserve(AssetRecord target, String producer) async {
        await core.captureFiles(
          CaptureInput.fromJson({
            'operationId': CaptureInput.newOperationId(),
            'projectId': project.id,
            'assetId': target.id,
            'kind': 'opaque',
            'name': 'Reference',
            'files': [
              {'path': first.path},
            ],
            'claims': [
              {
                'field': 'producer',
                'state': 'known',
                'value': producer,
                'source': {'kind': 'app'},
              },
            ],
          }),
        );
        time = time.add(const Duration(seconds: 1));
      }

      await preserve(asset, 'Old producer');
      for (var index = 0; index < 50; index++) {
        await preserve(asset, 'Recent producer');
      }
      await preserve(other, 'Other asset producer');
      expect(core.producerSuggestions(asset.id), ['Recent producer']);
    },
  );

  for (final damaged in [null, -1, 0, 1]) {
    final title = switch (damaged) {
      null => 'can capture during a pending check and shows no clean notice',
      -1 => 'can capture during a pending check and shows neutral failure',
      _ => 'reopens counts-only startup findings with $damaged damaged',
    };
    testWidgets(title, (tester) async {
      final counts = RecoveryCounts(
        damaged: damaged == null || damaged < 0 ? 0 : damaged,
        incomplete: 2,
        orphaned: 1,
      );
      final check = Completer<RecoveryCounts>();
      final aSession = CatalogSession(
        clock: () => time,
        schedule: ticks.schedule,
        connect: () async => _ProbeHost(
          await LocalCoreHost.open(
            LibraryRef(session.libraryPath!),
            clock: () => time,
          ),
          _HostProbe()..check = check.future,
        ),
      );
      addTearDown(aSession.close);
      await tester.runAsync(aSession.open);
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        AssetWeaveApp(session: aSession, setTitle: (_) {}),
      );
      expect(find.text('Checking library…'), findsOneWidget);
      expect(find.byType(StartupLibraryNotice), findsNothing);
      if (damaged == null || damaged < 0) {
        await tester.runAsync(() async {
          final view = aSession.captureWorkbench;
          aSession.select(project);
          await view.select(asset, icon);
          view.addFiles(
            CaptureDestination(asset, icon),
            CaptureFiles([first], const []),
          );
          await view.submit();
          expect(view.draft?.notice?.kind, CaptureNoticeKind.success);
        });
        expect(core.listArtifacts(asset.id).items.single.name, 'first');
        expect(aSession.libraryCheck, LibraryCheck.checking);
        if (damaged == null) {
          check.complete(const RecoveryCounts());
        } else {
          check.completeError(const CoreBusy());
        }
        await tester.pumpAndSettle();
        expect(find.text('Checking library…'), findsNothing);
        final notice = find.byType(StartupLibraryNotice);
        if (damaged == null) {
          expect(notice, findsNothing);
        } else {
          final panel = find.descendant(
            of: notice,
            matching: find.byType(CapturePanel),
          );
          expect(
            tester.widget<CapturePanel>(panel).kind,
            CaptureNoticeKind.neutral,
          );
          expect(
            find.textContaining('startup library check couldn’t finish'),
            findsOneWidget,
          );
        }
        await tester.pumpWidget(const SizedBox());
        return;
      }
      check.complete(counts);
      await tester.pumpAndSettle();
      final notice = find.byType(StartupLibraryNotice);
      final bar = find.descendant(
        of: notice,
        matching: find.byType(CapturePanel),
      );
      expect(
        tester.widget<CapturePanel>(bar).kind,
        damaged == 0 ? CaptureNoticeKind.neutral : CaptureNoticeKind.warning,
      );
      expect(find.textContaining('3 leftover copies'), findsOneWidget);
      expect(find.textContaining('Unfinished copies:'), findsNothing);
      await tester.tap(
        find.descendant(of: notice, matching: find.text('Details')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Unfinished copies: 2'), findsOneWidget);
      expect(find.textContaining('Stored but not recorded: 1'), findsOneWidget);
      expect(
        find.descendant(of: notice, matching: find.textContaining(root.path)),
        findsNothing,
      );
      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();
      expect(notice, findsNothing);
      await tester.tap(find.text('Library check: ${3 + damaged} found'));
      await tester.pumpAndSettle();
      expect(notice, findsOneWidget);
      expect(find.textContaining('Unfinished copies: 2'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }
}

final class _CaptureGate {
  bool Function(String, bool)? hold;
  final entered = Completer<void>();
  final released = Completer<void>();
  final deadline = Completer<bool>();
  void release() {
    if (!released.isCompleted) released.complete();
  }
}

final class _GatedSource implements CaptureSourceReader {
  _GatedSource(this.gate);
  final _CaptureGate gate;
  final WindowsCaptureReader _reader = WindowsCaptureReader();
  bool _closing = false;

  @override
  Stream<List<int>> read(
    String path, {
    SourceFacts? expected,
    void Function(SourceFacts)? onOpen,
  }) async* {
    if (gate.hold?.call(path, expected != null) ?? false) {
      if (!gate.entered.isCompleted) gate.entered.complete();
      await gate.released.future;
    }
    if (!_closing) {
      yield* _reader.read(path, expected: expected, onOpen: onOpen);
    }
  }

  @override
  Future<void> get closed => _reader.closed;
  @override
  void close() {
    _closing = true;
    _reader.close();
  }

  @override
  void detach() => _reader.detach();
}

final class _HostProbe {
  int? free = 1 << 30;
  int? used = 1 << 20;
  int? failAfter;
  Completer<int?>? scan;
  Future<int?> count() => scan?.future ?? Future.value(used);
  Future<int?> space() async => free;
  bool loseReply = false;
  int pagesRequested = 0;
  final assetQueries = <String>[];
  bool failArtworkList = false;
  Future<RecoveryCounts>? check;
  final requests = <String>[];
  final progress = <(CapturePhase, double)>[];
}

final class _ProbeHost extends Fake implements CoreHost {
  _ProbeHost(this.host, this.probe);
  final LocalCoreHost host;
  final _HostProbe probe;

  @override
  Future<T> media<T>(MediaCommand<T> command) => host.media(command);

  @override
  Future<T> decision<T>(DecisionCommand<T> command) => host.decision(command);

  @override
  Future<T> workspace<T>(WorkspaceCommand<T> command) =>
      host.workspace(command);

  @override
  String get path => host.path;
  @override
  Future<ProjectWindow> window(int depth, String? selectedId) =>
      host.window(depth, selectedId);
  @override
  Future<ProjectWindow> page(String cursor) {
    probe.pagesRequested++;
    return host.page(cursor);
  }

  @override
  Future<Set<String>> projectsCreatedAfter(int watermark, List<String> ids) =>
      host.projectsCreatedAfter(watermark, ids);
  @override
  Future<QueryPage<AssetRecord>> assets(String projectId, PageInput input) {
    probe.assetQueries.add(projectId);
    return host.assets(projectId, input);
  }

  @override
  Future<QueryPage<SlotRecord>> slots(String assetId, PageInput input) =>
      host.slots(assetId, input);
  @override
  Future<QueryPage<ArtifactSummary>> artworks(
    String assetId,
    PageInput input, {
    bool includeHidden = false,
  }) async {
    if (probe.failArtworkList) throw const CoreBusy();
    return host.artworks(assetId, input, includeHidden: includeHidden);
  }

  @override
  Future<Set<String>> agentArtworksCreatedAfter(
    int watermark,
    List<String> ids,
  ) => host.agentArtworksCreatedAfter(watermark, ids);
  @override
  Future<List<String>> producerSuggestions(String assetId) =>
      host.producerSuggestions(assetId);
  @override
  Future<RecoveryCounts> reconcileContent() =>
      probe.check ?? host.reconcileContent();
  @override
  Future<int?> poll() => host.poll();
  @override
  Future<void> close() => host.close();
  @override
  void stopCapture() => host.stopCapture();
  @override
  Future<CaptureReceipt> capture(
    CaptureInput input, {
    void Function(CaptureProgress)? onProgress,
  }) async {
    probe.requests.add(input.operationId);
    if (probe.failAfter == probe.requests.length - 1) {
      throw const AssetWeaveError(
        AssetWeaveErrorCode.incompleteCapture,
        'Drive full.',
        spaceFailure: CaptureSpaceFailure.full,
      );
    }
    final result = await host.capture(
      input,
      onProgress: (progress) {
        if (progress.memberTotal case final total? when total > 0) {
          probe.progress.add((
            progress.phase,
            progress.memberBytes / total * .5,
          ));
        }
        onProgress?.call(progress);
      },
    );
    if (probe.loseReply) {
      probe.loseReply = false;
      throw const CoreHostLost();
    }
    return result;
  }
}
