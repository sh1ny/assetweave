import 'dart:async';

import 'package:assetweave_core/assetweave_core.dart';

sealed class MediaCommand<T> {
  const MediaCommand();
  FutureOr<T> run(AssetWeave core);
}

const candidatePageSize = 20;

typedef GridResult = ({
  List<CandidateArtwork> items,
  String? cursor,
  int watermark,
  SlotCandidateCounts counts,
});

int comparePlacement(CandidateRecord first, CandidateRecord second) {
  final time = second.placedAt.compareTo(first.placedAt);
  return time == 0 ? second.id.compareTo(first.id) : time;
}

final class ReadGrid extends MediaCommand<GridResult> {
  const ReadGrid(this.slotId, this.includeHidden, {this.cursor, this.through});
  final String slotId;
  final bool includeHidden;
  final String? cursor;
  final CandidateRecord? through;

  @override
  GridResult run(AssetWeave core) {
    QueryPage<CandidateArtwork> page(String? cursor) =>
        core.browseSlotCandidates(
          slotId,
          includeHidden: includeHidden,
          input: PageInput(limit: candidatePageSize, cursor: cursor),
        );
    final first = page(cursor);
    final counts = core.slotCandidateCounts(slotId);
    final tail = through;
    if (tail == null) {
      return (
        items: first.items,
        cursor: first.nextCursor,
        watermark: first.watermark,
        counts: counts,
      );
    }
    final retained = <CandidateArtwork>[];
    var current = first;
    while (true) {
      for (final item in current.items) {
        if (comparePlacement(item.candidate, tail) > 0) {
          if (retained.isEmpty) {
            // Every previously displayed row left the filter. Show the next
            // eligible page rather than an empty grid beside a nonzero count.
            return (
              items: first.items,
              cursor: first.nextCursor,
              watermark: first.watermark,
              counts: counts,
            );
          }
          return (
            items: retained,
            watermark: first.watermark,
            counts: counts,
            cursor: core.slotCandidateCursorAfter(
              retained.last.candidate,
              includeHidden: includeHidden,
              limit: candidatePageSize,
            ),
          );
        }
        retained.add(item);
      }
      if (current.nextCursor == null) {
        return (
          items: retained,
          cursor: null,
          watermark: first.watermark,
          counts: counts,
        );
      }
      current = page(current.nextCursor);
    }
  }
}

final class ReadGameSize extends MediaCommand<GameSizeSnapshot?> {
  const ReadGameSize(this.projectId, this.slotId);
  final String projectId;
  final String slotId;

  @override
  GameSizeSnapshot? run(AssetWeave core) =>
      core.readGameSize(projectId, slotId);
}

final class SaveGameSize extends MediaCommand<GameSizeSettings> {
  const SaveGameSize(
    this.gameLinkId,
    this.revision,
    this.tileSize,
    this.referenceSlotId,
  );
  final String gameLinkId;
  final int revision;
  final int tileSize;
  final String? referenceSlotId;

  @override
  GameSizeSettings run(AssetWeave core) => core.saveGameSize(
    gameLinkId,
    expectedRevision: revision,
    tileSize: tileSize,
    referenceSlotId: referenceSlotId,
  );
}

final class SaveSlotFootprint extends MediaCommand<SlotFootprint> {
  const SaveSlotFootprint(this.slotId, this.revision, this.width, this.height);
  final String slotId;
  final int revision;
  final int width;
  final int height;

  @override
  SlotFootprint run(AssetWeave core) => core.saveSlotFootprint(
    slotId,
    expectedRevision: revision,
    width: width,
    height: height,
  );
}

final class ListGameReferenceSlots
    extends MediaCommand<QueryPage<GameReferenceSlot>> {
  const ListGameReferenceSlots(this.gameLinkId, this.search, this.input);
  final String gameLinkId;
  final String search;
  final PageInput input;

  @override
  QueryPage<GameReferenceSlot> run(AssetWeave core) =>
      core.listGameReferenceSlots(gameLinkId, search: search, input: input);
}

final class ReadCandidate extends MediaCommand<CandidateArtwork> {
  const ReadCandidate(this.id);
  final String id;
  @override
  CandidateArtwork run(AssetWeave core) => core.readCandidateArtwork(id);
}

final class ReadArtwork extends MediaCommand<ArtifactRecord> {
  const ReadArtwork(this.id);
  final String id;
  @override
  ArtifactRecord run(AssetWeave core) => core.readRecordedArtwork(id);
}

final class DescribeArtwork extends MediaCommand<MediaDescription> {
  const DescribeArtwork(this.id, {this.inspectModels = true});
  final bool inspectModels;
  final String id;
  @override
  Future<MediaDescription> run(AssetWeave core) =>
      core.describeForViewer(id, inspectModels: inspectModels);
}

final class ReadThumbnail extends MediaCommand<ArtworkFrame> {
  const ReadThumbnail(
    this.id,
    this.width,
    this.height, {
    this.inspectModels = false,
  });
  final bool inspectModels;
  final String id;
  final int width;
  final int height;
  @override
  Future<ArtworkFrame> run(AssetWeave core) async {
    final frame = await core.readMediaThumbnail(
      id,
      maxWidth: width,
      maxHeight: height,
      inspectModels: inspectModels,
    );
    final member = frame.member;
    final model = member?.model;
    if (member == null || model == null || model['status'] != 'ready') {
      return frame;
    }
    final facts = model['facts']! as Map<String, Object?>;
    final textures = facts['textures']! as List;
    int? largest;
    if (textures.isNotEmpty && textures.last['width'] != null) {
      final w = textures.first['width'] as int;
      final h = textures.first['height'] as int;
      largest = w > h ? w : h;
    }
    return ArtworkFrame(
      MemberMedia(
        member: member.member,
        reason: member.reason,
        model: {
          'status': 'ready',
          'format': model['format'],
          'warnings': [
            for (final row in model['warnings']! as List)
              <String, Object?>{'title': row['title']},
          ],
          'facts': <String, Object?>{
            for (final key in [
              'triangles',
              'vertices',
              'sizeMetres',
              'restPose',
              'bones',
            ])
              key: facts[key],
            for (final key in ['textures', 'materials', 'clips'])
              key: (facts[key]! as List).length,
            'largest': largest,
          },
        },
      ),
    );
  }
}

final class ReadModel extends MediaCommand<ModelDisplay> {
  const ReadModel(this.id);
  final String id;

  @override
  Future<ModelDisplay> run(AssetWeave core) => core.readModelForViewer(id);
}

final class ReadArtworkFrame extends MediaCommand<ArtworkFrame> {
  const ReadArtworkFrame(this.id, this.member);
  final String id;
  final MemberMedia member;
  @override
  Future<ArtworkFrame> run(AssetWeave core) => core.readMediaFrame(id, member);
}

final class ChangeVisibility extends MediaCommand<CandidateRecord> {
  const ChangeVisibility(this.id, this.revision, this.hidden);
  final String id;
  final int revision;
  final bool hidden;
  @override
  CandidateRecord run(AssetWeave core) =>
      core.setCandidateHidden(id, expectedRevision: revision, hidden: hidden);
}

const artworkFactFields = ['prompt', 'model', 'producer', 'productionTime'];

typedef ArtworkFacts = ({
  ArtifactRecord artwork,
  GameEngine? engine,
  ProjectRecord project,
  AssetRecord asset,
  List<ProvenanceField> claims,
  List<ArtworkInputFact> inputs,
});

final class ReadArtworkFacts extends MediaCommand<ArtworkFacts> {
  const ReadArtworkFacts(this.id);
  final String id;
  @override
  ArtworkFacts run(AssetWeave core) {
    final artwork = core.readRecordedArtwork(id);
    return (
      artwork: artwork,
      engine: core.artworkEngine(artwork.projectId),
      project: core.getProject(artwork.projectId),
      asset: core.getAsset(artwork.assetId),
      claims: [
        for (final field in artworkFactFields)
          core.readProvenanceField(id, field),
      ],
      inputs: core.readArtworkInputs(id),
    );
  }
}

final class CorrectArtworkFact extends MediaCommand<ProvenanceRecord> {
  const CorrectArtworkFact(this.id, this.revision, this.claim);
  final String id;
  final int revision;
  final ProvenanceClaim claim;
  @override
  ProvenanceRecord run(AssetWeave core) =>
      core.correctProvenance(id, expectedRevision: revision, claim: claim);
}

final class ReadAssertion extends MediaCommand<ProvenanceRecord> {
  const ReadAssertion(this.id);
  final String id;
  @override
  ProvenanceRecord run(AssetWeave core) => core.getProvenanceClaim(id);
}

final class ReadCaptureStatus extends MediaCommand<CaptureStatus> {
  const ReadCaptureStatus(this.operation);
  final String operation;
  @override
  Future<CaptureStatus> run(AssetWeave core) async =>
      (await core.captureOperation(operation)).status;
}

final class VerifyOriginals extends MediaCommand<ArtifactRecord> {
  const VerifyOriginals(this.id);
  final String id;
  @override
  Future<ArtifactRecord> run(AssetWeave core) => core.verifyArtworkForSave(id);
}

final class StageOriginal extends MediaCommand<void> {
  const StageOriginal(this.id, this.member, this.directory);
  final String id;
  final ContentMember member;
  final String directory;
  @override
  Future<void> run(AssetWeave core) =>
      core.stageArtworkMemberForSave(id, member, directory);
}
