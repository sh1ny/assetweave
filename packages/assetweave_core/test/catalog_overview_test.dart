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

  test('returns the newest candidate not hidden or rejected when nothing is selected', () async {
    final timed = await _Timed.open(f);
    final other = timed.slot('Alternate');
    final empty = timed.slot('Empty');
    final oldest = await timed.capture(1, f.slot, 'Oldest');
    final older = await timed.capture(2, f.slot, 'Older');
    final rejected = await timed.capture(3, f.slot, 'Rejected');
    final hidden = await timed.capture(4, f.slot, 'Hidden');
    await timed.reject(rejected);
    timed.hide(hidden);
    // Two placements share one time, so the greater candidate ID is newer.
    final pair = [
      await timed.capture(5, other, 'Twin one'),
      await timed.capture(5, other, 'Twin two'),
    ]..sort((a, b) => a.candidateId!.compareTo(b.candidateId!));
    final watermark = timed.core.watermark;

    final slots = timed.core.assetOverview(f.asset.id, [
      f.slot.id,
      other.id,
      empty.id,
    ]).slots;
    expect(slots[f.slot.id]!.selected, isNull);
    expect(slots[f.slot.id]!.counts, (shown: 3, hidden: 1));
    expect(slots[f.slot.id]!.newestUnselected, _named(older, 'Older'));
    expect(slots[other.id]!.newestUnselected, _named(pair.last));
    expect(slots[empty.id]!.newestUnselected, isNull);

    // The first preview is `Alternate`; `Icon` is outside the caller's window.
    timed.core.setCandidateHidden(
      pair.last.candidateId!,
      expectedRevision: 1,
      hidden: true,
    );
    await timed.reject(pair.first);
    final card = timed.asset(previews: 1);
    expect(card.previews, [(slotId: other.id, artworkId: null, model: false)]);
    expect(card.selectedCount, 0);
    expect(card.firstSelectedArtworkId, isNull);
    expect(card.newestUnselectedArtworkId, older.id);
    expect(older.id, isNot(oldest.id));
    // Hiding one candidate and rejecting another are the only writes.
    expect(timed.core.watermark, watermark + 2);
  });

  test('returns no unselected candidate beside a selection or without an eligible one', () async {
    final timed = await _Timed.open(f);
    final spare = timed.slot('Spare');
    final empty = timed.slot('Zero');
    final chosen = await timed.capture(1, f.slot, 'Chosen');
    await timed.capture(2, f.slot, 'Newer');
    final rejected = await timed.capture(3, spare, 'Rejected');
    final hidden = await timed.capture(4, spare, 'Hidden');
    await timed.reject(rejected);
    timed.hide(hidden);
    await timed.select(f.slot, chosen);
    final watermark = timed.core.watermark;

    final slots = timed.core.assetOverview(f.asset.id, [
      f.slot.id,
      spare.id,
      empty.id,
    ]).slots;
    expect(slots[f.slot.id]!.selected!.artworkId, chosen.id);
    for (final slot in slots.values) {
      expect(slot.newestUnselected, isNull);
    }

    final card = timed.asset(previews: 3);
    expect(card.firstSelectedArtworkId, chosen.id);
    expect(card.newestUnselectedArtworkId, isNull);
    expect(card.previews.map((row) => row.artworkId), [chosen.id, null, null]);
    expect(timed.core.watermark, watermark);
  });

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

OverviewSelection _named(ArtifactRecord artwork, [String? name]) => (
  candidateId: artwork.candidateId!,
  artworkId: artwork.id,
  name: name ?? artwork.name,
  model: false,
);

/// A second connection to the fixture library whose clock the test sets.
final class _Timed {
  _Timed._(this.f);

  static Future<_Timed> open(CaptureFixture f) async {
    final timed = _Timed._(f);
    timed.core = await AssetWeave.open(
      f.ref,
      channel: Channel.app,
      clock: () => timed._now,
    );
    addTearDown(timed.core.close);
    return timed;
  }

  final CaptureFixture f;
  late final AssetWeave core;
  var _now = captureTime;
  var _operation = 0;

  SlotRecord slot(String name) =>
      core.createSlot(f.asset.id, CreateCatalogInput(name: name));

  Future<ArtifactRecord> capture(int hour, SlotRecord slot, String name) async {
    _now = captureTime.add(Duration(hours: hour));
    final receipt = await core.captureFiles(
      f.input(operation: ++_operation, slotId: slot.id, name: name),
    );
    return receipt.artifact!;
  }

  Future<void> reject(ArtifactRecord artwork) => core.reviewCandidate(
    artwork.candidateId!,
    ReviewCandidateInput(
      expectedCandidateRevision: 1,
      nextState: CandidateReviewState.rejected,
    ),
  );

  void hide(ArtifactRecord artwork) => core.setCandidateHidden(
    artwork.candidateId!,
    expectedRevision: 1,
    hidden: true,
  );

  Future<void> select(SlotRecord slot, ArtifactRecord artwork) =>
      core.selectCandidate(
        slot.id,
        SelectCandidateInput(
          expectedSlotRevision: slot.revision,
          nextCandidateId: artwork.candidateId,
          expectedCandidateRevision: 1,
        ),
      );

  ProjectAssetOverview asset({required int previews}) => core.projectOverview(
    f.asset.projectId,
    [f.asset.id],
    previewLimit: previews,
  ).assets[f.asset.id]!;
}
