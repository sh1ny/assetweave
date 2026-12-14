@TestOn('windows')
library;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:test/test.dart';

import 'fixtures/capture_fixture.dart';

void main() {
  late CaptureFixture f;
  setUp(() async => f = await CaptureFixture.open());

  test(
    'counts beyond the loaded page and includes hidden selections',
    () async {
      final core = f.core;
      final second = core.createAsset(
        f.asset.projectId,
        CreateCatalogInput(name: 'Portraits'),
      );
      final empty = core.createSlot(
        f.asset.id,
        CreateCatalogInput(name: 'Empty'),
      );
      final last = core.createSlot(
        f.asset.id,
        CreateCatalogInput(name: 'Zoom'),
      );
      final receipt = (await core.captureFiles(f.input(slotId: f.slot.id)))
          .artifact!;
      final candidate = core.setCandidateHidden(
        receipt.candidateId!,
        expectedRevision: 1,
        hidden: true,
      );
      await core.selectCandidate(
        f.slot.id,
        SelectCandidateInput(
          expectedSlotRevision: f.slot.revision,
          nextCandidateId: candidate.id,
          expectedCandidateRevision: candidate.revision,
        ),
      );
      final lastReceipt = (await core.captureFiles(
        f.input(operation: 2, slotId: last.id, name: 'Different artwork'),
      )).artifact!;
      await core.selectCandidate(
        last.id,
        SelectCandidateInput(
          expectedSlotRevision: last.revision,
          nextCandidateId: lastReceipt.candidateId,
          expectedCandidateRevision: 1,
        ),
      );
      final watermark = core.watermark;
      f.published(receipt.id).writeAsStringSync('damaged');

      final project = core.projectOverview(f.asset.projectId, [
        f.asset.id,
      ], previewLimit: 2);
      final card = project.assets[f.asset.id]!;
      expect(project.assetCount, 2);
      expect(project.assets.keys, [f.asset.id]);
      expect(card.slotCount, 3);
      expect(card.selectedCount, 2);
      expect(card.firstSelectedArtworkId, receipt.id);
      expect(card.previews.map((row) => row.slotId), [empty.id, f.slot.id]);
      expect(card.previews.map((row) => row.artworkId), [null, receipt.id]);
      expect(
        core
            .projectOverview(second.projectId, [second.id])
            .assets[second.id]!
            .slotCount,
        0,
      );

      final asset = core.assetOverview(f.asset.id, [empty.id, f.slot.id]);
      expect(asset.slotCount, 3);
      expect(asset.slots[empty.id]!.counts, (shown: 0, hidden: 0));
      expect(asset.slots[empty.id]!.selected, isNull);
      expect(asset.slots[f.slot.id]!.counts, (shown: 0, hidden: 1));
      expect(asset.slots[f.slot.id]!.selected!.candidateId, candidate.id);
      expect(asset.slots[f.slot.id]!.selected!.artworkId, receipt.id);
      expect(core.watermark, watermark);
    },
  );

  test('refuses out-of-scope and oversized overview windows', () {
    final core = f.core;
    final otherProject = core.createProject(
      CreateProjectInput(name: 'Elsewhere'),
    );
    final otherAsset = core.createAsset(
      otherProject.id,
      CreateCatalogInput(name: 'Other'),
    );
    final otherSlot = core.createSlot(
      otherAsset.id,
      CreateCatalogInput(name: 'Other'),
    );
    final watermark = core.watermark;
    final invalid = throwsA(captureError(AssetWeaveErrorCode.invalidRequest));
    final missing = throwsA(captureError(AssetWeaveErrorCode.notFound));

    expect(
      () =>
          core.projectOverview(otherProject.id, List.filled(51, otherAsset.id)),
      invalid,
    );
    expect(
      () => core.projectOverview(otherProject.id, [
        otherAsset.id,
      ], previewLimit: 25),
      invalid,
    );
    expect(
      () => core.projectOverview(otherProject.id, [otherAsset.id, f.asset.id]),
      missing,
    );
    expect(
      () => core.assetOverview(otherAsset.id, List.filled(51, otherSlot.id)),
      invalid,
    );
    expect(
      () => core.assetOverview(otherAsset.id, [otherSlot.id, f.slot.id]),
      missing,
    );
    expect(core.projectOverview(otherProject.id, []).assetCount, 1);
    expect(core.assetOverview(otherAsset.id, []).slotCount, 1);
    expect(core.watermark, watermark);
  });
}
