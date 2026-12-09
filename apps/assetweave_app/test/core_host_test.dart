import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/decision_commands.dart';
import 'package:assetweave_app/src/workspace_commands.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reports a forbidden location as unavailable', () async {
    final drive = Directory.systemTemp.absolute.path.substring(0, 3);
    final session = CatalogSession(
      connect: () => IsolateCoreHost.open(ref: LibraryRef(drive)),
      schedule: (_, _) => () {},
    );
    addTearDown(() async {
      await session.close();
      session.dispose();
    });

    await session.open();

    expect(session.state, CatalogState.unavailable);
    expect(session.available, isFalse);
    expect(
      session.loadError,
      'A drive root cannot be used as the library folder.',
    );
  }, skip: !Platform.isWindows);

  test('opens the desktop catalog at the canonical location', () async {
    final root = await Directory.systemTemp.createTemp('assetweave-host-path-');
    addTearDown(() => root.delete(recursive: true));
    final ref = LibraryRef('${root.path}\\.\\library');
    final session = CatalogSession(
      connect: () => IsolateCoreHost.open(ref: ref),
      schedule: (_, _) => () {},
    );
    addTearDown(() async {
      await session.close();
      session.dispose();
    });

    await session.open();

    final actual = '${root.resolveSymbolicLinksSync()}\\library';
    expect(session.state, CatalogState.ready);
    expect(session.libraryPath, actual);
    expect(File('$actual\\catalog.sqlite').existsSync(), isTrue);
  }, skip: !Platform.isWindows);

  test(
    'the isolate observes a committed catalog write on explicit poll',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'assetweave-host-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final ref = LibraryRef(directory.uri.resolve('library').toFilePath());
      final time = DateTime.utc(2026, 12, 4, 9);
      final host = await IsolateCoreHost.open(ref: ref, fixedTime: time);
      try {
        final before = await host.create(CreateProjectInput(name: 'Zulu'));
        expect(await host.poll(), 1);
        final writer = await AssetWeave.open(
          ref,
          channel: Channel.agent,
          clock: () => time,
        );
        addTearDown(writer.close);
        final added = writer.createProject(CreateProjectInput(name: 'alpha'));
        expect(await host.poll(), 2);
        expect(await host.poll(), isNull);
        final after = await host.window(1, before.id);
        expect(after.items.map((row) => row.id), [added.id, before.id]);
        expect(after.selected?.id, before.id);
        expect(await host.projectsCreatedAfter(1, [added.id, before.id]), {
          added.id,
        });
      } finally {
        await host.close();
      }
      await expectLater(host.poll(), throwsA(isA<CoreHostLost>()));
    },
  );

  test(
    'relays typed overview, creation and guarded notes through the isolate',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'assetweave-host-workspace-',
      );
      final ref = LibraryRef(root.uri.resolve('library').toFilePath());
      final now = DateTime.utc(2026, 12, 9);
      final writer = await AssetWeave.open(
        ref,
        channel: Channel.app,
        clock: () => now,
      );
      addTearDown(() async {
        writer.close();
        await root.delete(recursive: true);
      });
      final project = writer.createProject(CreateProjectInput(name: 'Harbor'));
      final host = await IsolateCoreHost.open(ref: ref, fixedTime: now);
      addTearDown(host.close);
      final asset = await host.workspace(
        CreateWorkspaceAsset(project.id, CreateCatalogInput(name: 'Gear')),
      );
      final slot = await host.workspace(
        CreateWorkspaceSlot(asset.id, CreateCatalogInput(name: 'Held')),
      );
      final assetOverview = await host.workspace(
        ReadAssetOverview(asset.id, [slot.id]),
      );
      expect(assetOverview.slots[slot.id]?.counts.shown, 0);
      final projectOverview = await host.workspace(
        ReadProjectOverview(project.id, [asset.id], 0),
      );
      expect(projectOverview.assetCount, 1);
      expect(projectOverview.assets.keys, [asset.id]);
      final changed = await host.workspace(
        EditWorkspaceAssetNotes(
          asset.id,
          UpdateCatalogInput(
            expectedRevision: asset.revision,
            notes: 'Keep silhouette.',
          ),
        ),
      );
      expect(changed.revision, asset.revision + 1);
      expect(writer.getAsset(asset.id).notes, 'Keep silhouette.');
      expect(writer.getProject(project.id).revision, project.revision);
    },
    skip: !Platform.isWindows,
  );

  test(
    'relays decision state history and conflicts through the isolate',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'assetweave-decisions-host-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final ref = LibraryRef(directory.uri.resolve('library').toFilePath());
      final now = DateTime.utc(2026, 12, 9);
      final writer = await AssetWeave.open(
        ref,
        channel: Channel.agent,
        clock: () => now,
      );
      addTearDown(writer.close);
      final project = writer.createProject(CreateProjectInput(name: 'Harbor'));
      final asset = writer.createAsset(
        project.id,
        CreateCatalogInput(name: 'Gate'),
      );
      final slot = writer.createSlot(
        asset.id,
        CreateCatalogInput(name: 'Icon'),
      );
      final source = File.fromUri(directory.uri.resolve('art.png'))
        ..writeAsBytesSync([5, 0, 3]);
      Future<CandidateRecord> capture(int index) async {
        final result = await writer.captureFiles(
          CaptureInput(
            operationId: 'aa5bd1a2-c48c-4121-be50-73566661949$index',
            projectId: project.id,
            assetId: asset.id,
            slotId: slot.id,
            kind: 'opaque',
            name: 'Draft $index',
            sources: [FileSource(source.path)],
          ),
        );
        return writer.getCandidate(result.artifact!.candidateId!);
      }

      final first = await capture(1);
      final second = await capture(2);
      final host = await IsolateCoreHost.open(ref: ref, fixedTime: now);
      addTearDown(host.close);
      expect((await host.decision(ReadSlotDecision(slot.id))).selected, isNull);
      final before = writer.watermark;
      final approved = await host.decision(
        ReviewCandidate(
          first.id,
          ReviewCandidateInput(
            expectedCandidateRevision: first.revision,
            nextState: CandidateReviewState.approved,
          ),
        ),
      );
      expect(approved.selectionDecision, isNull);
      expect(approved.decision.authority.recordedBy, Channel.app);
      final selected = await host.decision(
        SelectCandidate(
          slot.id,
          SelectCandidateInput(
            expectedSlotRevision: slot.revision,
            nextCandidateId: first.id,
            expectedCandidateRevision: approved.candidate.revision,
          ),
        ),
      );
      expect(
        selected.selection.selected!.candidate.toJson(),
        approved.candidate.toJson(),
      );
      expect(selected.decision.auditEventId, before + 2);
      final replaced = await host.decision(
        ReviewCandidate(
          first.id,
          ReviewCandidateInput(
            expectedCandidateRevision: approved.candidate.revision,
            nextState: CandidateReviewState.rejected,
            expectedSlotRevision: selected.selection.slot.revision,
            disposition: SelectionDisposition.replace,
            replacementCandidateId: second.id,
            expectedReplacementCandidateRevision: second.revision,
          ),
        ),
      );
      expect(replaced.selection!.selected!.candidate.toJson(), second.toJson());
      expect(
        replaced.selectionDecision!.auditEventId,
        replaced.decision.auditEventId,
      );
      final kept = await host.decision(
        ReviewCandidate(
          second.id,
          ReviewCandidateInput(
            expectedCandidateRevision: second.revision,
            nextState: CandidateReviewState.rejected,
            expectedSlotRevision: replaced.selection!.slot.revision,
            disposition: SelectionDisposition.keep,
          ),
        ),
      );
      expect(kept.selectionDecision, isNull);
      expect(
        (await host.decision(ReadSlotDecision(slot.id))).toJson(),
        kept.selection!.toJson(),
      );
      final stage = await host.decision(
        SetAssetStage(
          asset.id,
          SetAssetStageInput(
            expectedAssetRevision: asset.revision,
            stage: '  Exploring  ',
            rationale: 'Compare the gate drafts.',
          ),
        ),
      );
      expect(writer.getAsset(asset.id).stage, 'Exploring');
      expect(stage.decision.at, now.toIso8601String());
      expect(
        (await host.decision(ReadAssetStageHistory(asset.id))).items.single
            .toJson(),
        stage.decision.toJson(),
      );
      expect(
        (await host.decision(ReadCandidateReviewHistory(first.id))).items
            .map((entry) => entry.auditEventId),
        [approved.decision.auditEventId, replaced.decision.auditEventId],
      );
      expect(
        (await host.decision(ReadSlotSelectionHistory(slot.id))).items.last
            .toJson(),
        replaced.selectionDecision!.toJson(),
      );
      await expectLater(
        host.decision(
          SelectCandidate(
            slot.id,
            SelectCandidateInput(
              expectedSlotRevision: slot.revision,
              nextCandidateId: null,
            ),
          ),
        ),
        throwsA(
          isA<AssetWeaveError>()
              .having(
                (error) => error.code,
                'code',
                AssetWeaveErrorCode.conflict,
              )
              .having(
                (error) => error.current,
                'current',
                kept.selection!.slot.toJson(),
              ),
        ),
      );
      expect(writer.watermark, stage.decision.auditEventId);
    },
    skip: !Platform.isWindows,
  );

  test(
    'an exited host releases the operation lease for same-ID retry',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'assetweave-lease-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final ref = LibraryRef(directory.uri.resolve('library').toFilePath());
      final now = DateTime.utc(2026, 12, 4);
      final app = await AssetWeave.open(
        ref,
        channel: Channel.app,
        clock: () => now,
      );
      addTearDown(app.close);
      final project = app.createProject(CreateProjectInput(name: 'Harbor'));
      final asset = app.createAsset(
        project.id,
        CreateCatalogInput(name: 'Gate'),
      );
      final member = File.fromUri(directory.uri.resolve('gate.png'))
        ..writeAsBytesSync([5, 0, 3]);
      final input = CaptureInput(
        operationId: 'aa5bd1a2-c48c-4121-be50-735566619490',
        projectId: project.id,
        assetId: asset.id,
        kind: 'png',
        name: 'Gate',
        sources: [FileSource(member.path)],
      );
      final entered = ReceivePort();
      addTearDown(entered.close);
      final first = await IsolateCoreHost.open(
        ref: ref,
        fixedTime: now,
        captureReaders: _pauseReads(entered.sendPort),
      );
      addTearDown(first.close);
      final lost = expectLater(
        first.capture(input),
        throwsA(isA<CoreHostLost>()),
      );
      await entered.first;
      expect(
        (await app.captureOperation(input.operationId)).status,
        CaptureStatus.inProgress,
      );
      first.worker.kill(priority: Isolate.immediate);
      await lost;
      expect(
        (await app.captureOperation(input.operationId)).status,
        CaptureStatus.absent,
      );
      final second = await IsolateCoreHost.open(ref: ref, fixedTime: now);
      addTearDown(second.close);
      final success = await second.capture(input);
      expect(success.status, CaptureStatus.committed);
      expect(app.readArtifactOriginal(success.artifactId!, 0), [5, 0, 3]);
      expect(
        app.listArtifacts(asset.id).items.single.operationId,
        input.operationId,
      );
    },
    skip: !Platform.isWindows,
  );
}

CaptureReaderPool _pauseReads(SendPort entered) => CaptureReaderPool(
  limit: 1,
  waitForRead: (read) {
    read.ignore();
    entered.send(null);
    return Completer<bool>().future;
  },
);
