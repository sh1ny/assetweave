import 'dart:io';
import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../candidates.dart';
import '../content/canonical_json.dart';
import '../content/content_manifest.dart';
import '../content/content_store.dart';
import '../content/member_transfer.dart';
import '../coordination_lock.dart';
import '../errors.dart';
import '../library.dart';
import '../mutation/mutation.dart';
import '../pagination.dart';
import '../projects.dart' show isProjectId;
import 'artifact_catalog.dart';
import 'capture_input.dart';
import 'capture_lineage.dart';
import 'provenance_catalog.dart';

const _operationChanged = AssetWeaveError(
  AssetWeaveErrorCode.conflict,
  'The operation already identifies different bytes or context.',
);
const _ambiguousOperation = AssetWeaveError(
  AssetWeaveErrorCode.conflict,
  'More than one published artifact identifies this operation.',
);
const _captureBusy = AssetWeaveError.unavailable(
  'AssetWeave could not acquire the capture lock. Try the operation again.',
);
const _lockAttempts = 8;

enum CaptureStatus {
  absent('absent'),
  inProgress('in-progress'),
  orphan('orphan'),
  unavailable('unavailable'),
  committed('committed');

  const CaptureStatus(this.wireName);
  final String wireName;
}

final class CaptureReceipt implements JsonRecord {
  const CaptureReceipt._(
    this.status,
    this.operationId, {
    this.artifactId,
    this.fingerprint,
    this.artifact,
  });

  final CaptureStatus status;
  final String operationId;
  final String? artifactId;
  final String? fingerprint;
  final ArtifactRecord? artifact;

  @override
  Map<String, Object?> toJson() => {
    'status': status.wireName,
    'operationId': operationId,
    'artifactId': ?artifactId,
    'fingerprint': ?fingerprint,
    'artifact': ?artifact?.toJson(),
  };
}

typedef _Orphan = (ContentManifest, CaptureMetadata);

final class CaptureService {
  CaptureService(
    this._library,
    this._mutation, {
    ContentStore? store,
    Stream<List<int>> Function(String)? openSource,
    this.waitForRead = waitForCaptureRead,
    Future<void> Function()? yieldProbe,
    this.afterPublish,
  }) : _store = store ?? ContentStore(_library.location.path),
       _openSource = openSource ?? _regularFile,
       _yieldProbe = yieldProbe ?? _yieldEvent;

  final Library _library;
  final MutationEngine _mutation;
  final ContentStore _store;
  final Stream<List<int>> Function(String) _openSource;
  final Future<void> Function() _yieldProbe;
  final ReadDeadline waitForRead;
  final Future<void> Function(ContentManifest)? afterPublish;
  late final ArtifactCatalog artifacts = ArtifactCatalog(
    _library,
    _mutation,
    _store,
  );
  late final CaptureLineage lineage = CaptureLineage(_library);
  late final ProvenanceCatalog provenance = ProvenanceCatalog(
    _library,
    _mutation,
  );
  late final CandidateCatalog _candidates = CandidateCatalog(
    _library,
    _mutation,
  );

  Future<CaptureReceipt> capture(CaptureInput input) async {
    final operationId = input.operationId;
    validateOperationId(operationId);
    final metadata = CaptureMetadata.fromInput(input);
    final sources = prepareSources(metadata.kind, input.sources);
    final descriptor = metadata.toJson();
    final receipt = artifacts.receipt(operationId);
    if (receipt != null) return _replay(receipt, sources, descriptor);

    final lock = (await _openLock(operationId, create: true))!;
    try {
      for (var attempt = 0; attempt < _lockAttempts; attempt++) {
        final exclusive = await lock.tryAcquire(FileLock.exclusive);
        final receipt = artifacts.receipt(operationId);
        if (receipt != null) return await _replay(receipt, sources, descriptor);
        if (exclusive) {
          return await _captureUnderLock(
            operationId,
            metadata,
            sources,
            descriptor,
          );
        }
        final shared = await lock.tryAcquire(FileLock.shared);
        final concurrent = artifacts.receipt(operationId);
        if (shared) await lock.unlock();
        if (concurrent != null) {
          return await _replay(concurrent, sources, descriptor);
        }
        if (!shared) {
          return CaptureReceipt._(CaptureStatus.inProgress, operationId);
        }
        if (attempt + 1 < _lockAttempts) await _yieldProbe();
      }
      final concurrent = artifacts.receipt(operationId);
      if (concurrent != null) {
        return await _replay(concurrent, sources, descriptor);
      }
      throw _captureBusy;
    } finally {
      await lock.close();
    }
  }

  Future<CaptureReceipt> status(String operationId) async {
    validateOperationId(operationId);
    final before = await _observeWriter(operationId);
    if (before != null) return before;

    final List<_Orphan> matches;
    try {
      matches = await _findOrphans(operationId);
    } on AssetWeaveError {
      final concurrent = await _observeWriter(operationId);
      if (concurrent != null) return concurrent;
      rethrow;
    }
    final after = await _observeWriter(operationId);
    if (after != null) return after;
    final orphan = _singleOrphan(matches);
    if (orphan == null) {
      return CaptureReceipt._(CaptureStatus.absent, operationId);
    }
    final (manifest, _) = orphan;
    try {
      _store.verifyPublished(manifest);
      return CaptureReceipt._(
        CaptureStatus.orphan,
        operationId,
        artifactId: manifest.artifactId,
        fingerprint: manifest.fingerprint,
      );
    } on AssetWeaveError catch (error) {
      if (error.code != AssetWeaveErrorCode.contentUnavailable) rethrow;
      return CaptureReceipt._(
        CaptureStatus.unavailable,
        operationId,
        artifactId: manifest.artifactId,
      );
    }
  }

  Future<CaptureReceipt?> _observeWriter(String operationId) async {
    final initial = artifacts.receipt(operationId);
    if (initial != null) return _registeredResult(initial);
    final lock = await _openLock(operationId, create: false);
    var writer = false;
    if (lock != null) {
      try {
        writer = !await lock.tryAcquire(FileLock.shared);
      } finally {
        await lock.close();
      }
    }
    final current = artifacts.receipt(operationId);
    if (current != null) return _registeredResult(current);
    return writer
        ? CaptureReceipt._(CaptureStatus.inProgress, operationId)
        : null;
  }

  Future<CoordinationLock?> _openLock(
    String operationId, {
    required bool create,
  }) => CoordinationLock.open(
    _library.location.path,
    'capture-$operationId.lock',
    create: create,
  );

  Future<CaptureReceipt> _captureUnderLock(
    String operationId,
    CaptureMetadata metadata,
    List<PreparedSource> sources,
    Map<String, Object?> descriptor,
  ) async {
    final orphan = _singleOrphan(await _findOrphans(operationId));
    if (orphan == null) artifacts.checkReferences(metadata);
    final members = await _hashSources(sources);

    if (orphan != null) {
      final (manifest, preserved) = orphan;
      _matchFingerprint(operationId, descriptor, members, manifest.fingerprint);
      _store.verifyPublished(manifest);
      _store.flushPublishedParent();
      return _register(manifest, preserved);
    }

    final stage = _store.stage(const Uuid().v4(), operationId);
    var remaining = captureByteLimit;
    for (final (index, member) in members.indexed) {
      await _store.writeMember(
        stage,
        member,
        _openSource(sources[index].path),
        remainingBytes: remaining,
        waitForRead: waitForRead,
      );
      remaining -= member.byteCount;
    }
    _store.writeManifest(stage, metadata: descriptor, members: members);
    final reservation = _store.reserve(stage.artifactId);
    final ContentManifest manifest;
    try {
      manifest = _store.publish(stage, reservation);
    } on AssetWeaveError {
      if (!reservation.wasMoved) _store.release(reservation);
      rethrow;
    }
    final checkpoint = afterPublish;
    if (checkpoint != null) await checkpoint(manifest);
    return _register(manifest, metadata);
  }

  Future<CaptureReceipt> _replay(
    StoredReceipt receipt,
    List<PreparedSource> sources,
    Map<String, Object?> descriptor,
  ) async {
    final members = await _hashSources(sources);
    _matchFingerprint(
      receipt.operationId,
      descriptor,
      members,
      receipt.fingerprint,
    );
    final result = _registeredResult(receipt);
    if (result.status == CaptureStatus.unavailable) throw unavailableArtwork;
    return result;
  }

  CaptureReceipt _registeredResult(StoredReceipt receipt) {
    final artifact = artifacts.get(receipt.artifactId);
    if (artifact.content == ArtifactContent.unavailable) {
      return CaptureReceipt._(
        CaptureStatus.unavailable,
        receipt.operationId,
        artifactId: receipt.artifactId,
      );
    }
    return CaptureReceipt._(
      CaptureStatus.committed,
      receipt.operationId,
      artifactId: receipt.artifactId,
      fingerprint: receipt.fingerprint,
      artifact: artifact,
    );
  }

  Future<List<_Orphan>> _findOrphans(String operationId) =>
      _store.findPublishedOperation(
        operationId,
        isRegistered: artifacts.isRegistered,
        validate: (manifest) {
          if (!isProjectId(manifest.artifactId)) return null;
          try {
            final metadata = CaptureMetadata.fromJson(manifest.metadata);
            validatePreservedMembers(metadata.kind, manifest.members);
            // Metadata in a genuine capture was normalized before publication.
            if (canonicalContentJson(metadata.toJson()) !=
                canonicalContentJson(manifest.metadata)) {
              return null;
            }
            return metadata;
          } on AssetWeaveError catch (error) {
            if (error.code != AssetWeaveErrorCode.invalidRequest) rethrow;
            return null;
          }
        },
      );
  _Orphan? _singleOrphan(List<_Orphan> matches) => switch (matches.length) {
    0 => null,
    1 => matches.single,
    _ => throw _ambiguousOperation,
  };

  Future<List<ContentMember>> _hashSources(List<PreparedSource> sources) async {
    final members = <ContentMember>[];
    var remaining = captureByteLimit;
    for (final (ordinal, source) in sources.indexed) {
      final digest = await hashMember(
        _openSource(source.path),
        maxBytes: math.min(memberLimit, remaining),
        waitForRead: waitForRead,
      );
      members.add(
        ContentMember(
          ordinal: ordinal,
          sourceName: source.sourceName,
          byteCount: digest.byteCount,
          sha256: digest.sha256,
          mediaType: source.mediaType,
        ),
      );
      remaining -= digest.byteCount;
    }
    return members;
  }

  CaptureReceipt _register(ContentManifest manifest, CaptureMetadata metadata) {
    final artifactId = manifest.artifactId;
    final operationId = manifest.operationId;
    return _mutation.mutate<CaptureReceipt, Never>(
      targetType: 'artifact',
      targetId: artifactId,
      write: (context, _) {
        artifacts.checkReferences(metadata);
        artifacts.insert(context, manifest, metadata);
        provenance.insertInitial(context, artifactId, metadata.claims);
        lineage.addInMutation(context, artifactId, metadata.inputs);
        final slotId = metadata.slotId;
        final candidateId = slotId == null
            ? null
            : _candidates
                  .placeInMutation(
                    context,
                    id: const Uuid().v4(),
                    slotId: slotId,
                    artifactId: artifactId,
                  )
                  .id;
        artifacts.insertReceipt(context, manifest, candidateId);
        final snapshot = ArtifactSnapshot(
          id: artifactId,
          operationId: operationId,
          projectId: metadata.projectId,
          assetId: metadata.assetId,
          kind: metadata.kind,
          name: metadata.name,
          notes: metadata.notes,
          capturedAt: context.at,
          actor: _mutation.channel,
          hidden: false,
          revision: 1,
        );
        final result = CaptureReceipt._(
          CaptureStatus.committed,
          operationId,
          artifactId: artifactId,
          fingerprint: manifest.fingerprint,
          artifact: ArtifactRecord(
            snapshot,
            ArtifactContent.available,
            candidateId,
            manifest.members,
          ),
        );
        return MutationChange(
          after: {
            'id': artifactId,
            'operationId': operationId,
            'fingerprint': manifest.fingerprint,
          },
          result: result,
        );
      },
    );
  }
}

void _matchFingerprint(
  String operationId,
  Map<String, Object?> descriptor,
  List<ContentMember> members,
  String expected,
) {
  if (ContentManifest.fingerprintOf(
        operationId: operationId,
        metadata: descriptor,
        members: members,
      ) !=
      expected) {
    throw _operationChanged;
  }
}

Future<void> _yieldEvent() => Future<void>.delayed(Duration.zero);

Stream<List<int>> _regularFile(String path) async* {
  if (await FileSystemEntity.type(path, followLinks: false) !=
      FileSystemEntityType.file) {
    throw incompleteCapture;
  }
  yield* File(path).openRead();
}
