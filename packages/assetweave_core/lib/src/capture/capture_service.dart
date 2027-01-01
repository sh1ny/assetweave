import 'dart:async';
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
import '../windows_library_probe.dart' show libraryFreeBytes;
import 'artifact_catalog.dart';
import 'capture_input.dart';
import 'capture_lineage.dart';
import 'provenance_catalog.dart';
import 'windows_capture_reader.dart';

const _operationChanged = AssetWeaveError(
  AssetWeaveErrorCode.conflict,
  'The operation already identifies different bytes or context.',
);
const _ambiguousOperation = AssetWeaveError(
  AssetWeaveErrorCode.conflict,
  'More than one published artifact identifies this operation.',
  ambiguousCapture: true,
);
const _captureBusy = AssetWeaveError.unavailable(
  'AssetWeave could not acquire the capture lock. Try the operation again.',
);
const _lockAttempts = 8;

enum CapturePhase { checking, reading, copying, saving }

typedef CaptureProgress = ({
  CapturePhase phase,
  int bytes,
  int? totalBytes,
  int? memberOrdinal,
  int memberBytes,
  int? memberTotal,
});

/// One attempt's observation and pre-copy stop signal. The core seals it at
/// the first write or preserved-content verification, whichever comes first.
final class CaptureControl {
  CaptureControl({this.onProgress});

  final void Function(CaptureProgress)? onProgress;
  bool _sealed = false;
  bool _stopped = false;
  void Function()? _interrupt;

  void stop() {
    if (_sealed || _stopped) return;
    _stopped = true;
    _interrupt?.call();
  }

  void _check() {
    if (_stopped) throw const CaptureStopped();
  }

  void _seal() {
    _check();
    _sealed = true;
  }

  Future<bool> _wait(Future<bool> read, ReadDeadline deadline) async {
    if (_sealed) return deadline(read);
    if (_stopped) {
      read.ignore();
      throw const CaptureStopped();
    }
    final pending = Completer<bool>();
    _interrupt = () {
      if (!pending.isCompleted) pending.completeError(const CaptureStopped());
    };
    unawaited(
      read.then<void>(
        (value) {
          if (!pending.isCompleted) pending.complete(value);
        },
        onError: (Object error, StackTrace stack) {
          if (!pending.isCompleted) pending.completeError(error, stack);
        },
      ),
    );
    try {
      return await deadline(pending.future);
    } finally {
      _interrupt = null;
    }
  }
}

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
  Map<String, Object?> toJson({bool includeArtifact = true}) => {
    'status': status.wireName,
    'operationId': operationId,
    'artifactId': ?artifactId,
    'fingerprint': ?fingerprint,
    if (includeArtifact) 'artifact': ?artifact?.toJson(),
  };
}

typedef _Orphan = (ContentManifest, CaptureMetadata);

typedef OpenCaptureLease = Future<CoordinationLease?> Function(
  String library,
  String operationId, {
  required bool create,
});

Future<CoordinationLease?> openCaptureLease(
  String library,
  String operationId, {
  required bool create,
}) {
  validateOperationId(operationId);
  return CoordinationLock.open(
    library,
    'capture-$operationId.lock',
    create: create,
  );
}

final class CaptureService {
  CaptureService(
    this._library,
    this._mutation, {
    ContentStore? store,
    this._openSource,
    this.readerPool,
    this.openLease = openCaptureLease,
    int? Function(String)? freeBytes,
    this.waitForRead = waitForCaptureRead,
    Future<void> Function()? yieldProbe,
    this.afterPublish,
  }) : _store = store ?? ContentStore(_library.location.path),
       _freeBytes = freeBytes ?? libraryFreeBytes,
       _yieldProbe = yieldProbe ?? _yieldEvent;

  final Library _library;
  final MutationEngine _mutation;
  final int? Function(String) _freeBytes;
  int? get availableBytes => _freeBytes(_library.location.path);
  final ContentStore _store;
  final Stream<List<int>> Function(String)? _openSource;
  final CaptureReaderPool? readerPool;
  final OpenCaptureLease openLease;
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

  Future<CaptureReceipt> capture(
    CaptureInput input, {
    CaptureControl? control,
  }) async {
    control?._check();
    final operationId = input.operationId;
    validateOperationId(operationId);
    final metadata = CaptureMetadata.fromInput(input);
    final sources = prepareSources(metadata.kind, input.sources);
    final descriptor = metadata.toJson();
    final reads = _CaptureReads(
      _openSource,
      control,
      waitForRead,
      sources.length,
      readerPool,
    );
    reads.progress(CapturePhase.checking);
    var abandonRead = false;
    try {
      return await _capture(operationId, metadata, sources, descriptor, reads);
    } on CaptureStopped {
      abandonRead = true;
      rethrow;
    } on AssetWeaveError catch (error) {
      abandonRead =
          error.captureFailure?.reason == CaptureFailureReason.stalled;
      rethrow;
    } finally {
      await reads.close(wait: !abandonRead);
    }
  }

  Future<CaptureReceipt> _capture(
    String operationId,
    CaptureMetadata metadata,
    List<PreparedSource> sources,
    Map<String, Object?> descriptor,
    _CaptureReads reads,
  ) async {
    final receipt = artifacts.receipt(operationId);
    if (receipt != null) return _replay(receipt, sources, descriptor, reads);

    final lock = (await _openLock(operationId, create: true))!;
    try {
      for (var attempt = 0; attempt < _lockAttempts; attempt++) {
        final exclusive = await lock.tryAcquire(FileLock.exclusive);
        final receipt = artifacts.receipt(operationId);
        if (receipt != null) {
          return await _replay(receipt, sources, descriptor, reads);
        }
        if (exclusive) {
          return await _captureUnderLock(
            operationId,
            metadata,
            sources,
            descriptor,
            reads,
          );
        }
        final shared = await lock.tryAcquire(FileLock.shared);
        final concurrent = artifacts.receipt(operationId);
        if (shared) await lock.unlock();
        if (concurrent != null) {
          return await _replay(concurrent, sources, descriptor, reads);
        }
        if (!shared) {
          return CaptureReceipt._(CaptureStatus.inProgress, operationId);
        }
        if (attempt + 1 < _lockAttempts) await _yieldProbe();
      }
      final concurrent = artifacts.receipt(operationId);
      if (concurrent != null) {
        return await _replay(concurrent, sources, descriptor, reads);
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

  Future<CoordinationLease?> _openLock(
    String operationId, {
    required bool create,
  }) => openLease(_library.location.path, operationId, create: create);

  Future<CaptureReceipt> _captureUnderLock(
    String operationId,
    CaptureMetadata metadata,
    List<PreparedSource> sources,
    Map<String, Object?> descriptor,
    _CaptureReads reads,
  ) async {
    final orphan = _singleOrphan(await _findOrphans(operationId));
    if (orphan == null) artifacts.checkReferences(metadata);
    final members = await _hashSources(sources, reads);
    reads.control?._seal();
    final total = members.fold<int>(0, (sum, member) => sum + member.byteCount);

    if (orphan != null) {
      final (manifest, preserved) = orphan;
      _matchFingerprint(operationId, descriptor, members, manifest.fingerprint);
      reads.progress(CapturePhase.saving, bytes: total, totalBytes: total);
      _store.verifyPublished(manifest);
      _store.flushPublishedParent();
      return _register(manifest, preserved);
    }

    final available = availableBytes;
    if (available != null && total > available) throw insufficientSpace;
    reads.progress(CapturePhase.copying, totalBytes: total);
    final stage = _store.stage(const Uuid().v4(), operationId);
    ContentReservation? reservation;
    final ContentManifest manifest;
    try {
      await _copy(stage, sources, members, reads, total);
      _store.writeManifest(stage, metadata: descriptor, members: members);
      reservation = _store.reserve(stage.artifactId);
      manifest = _store.publish(stage, reservation);
    } on AssetWeaveError catch (error) {
      if (reservation?.wasMoved != true) {
        if (reservation != null) {
          try {
            _store.release(reservation);
          } on AssetWeaveError {
            // Reconciliation reports the hold; keep the original failure.
          }
        }
        if (error.spaceFailure == CaptureSpaceFailure.full) {
          _store.discardInterrupted(stage);
        }
      }
      rethrow;
    }
    final checkpoint = afterPublish;
    if (checkpoint != null) await checkpoint(manifest);
    return _register(manifest, metadata);
  }

  Future<void> _copy(
    ContentStage stage,
    List<PreparedSource> sources,
    List<ContentMember> members,
    _CaptureReads reads,
    int total,
  ) async {
    var remaining = captureByteLimit;
    var copied = 0;
    for (final (index, member) in members.indexed) {
      reads.progress(
        CapturePhase.copying,
        bytes: copied,
        totalBytes: total,
        ordinal: index,
        memberTotal: member.byteCount,
      );
      await _store.writeMember(
        stage,
        member,
        reads.open(sources[index], index, copying: true),
        remainingBytes: remaining,
        waitForRead: reads.wait,
        onBytes: reads.observing
            ? (count) => reads.progress(
                CapturePhase.copying,
                bytes: copied + count,
                totalBytes: total,
                ordinal: index,
                memberBytes: count,
                memberTotal: member.byteCount,
              )
            : null,
      );
      remaining -= member.byteCount;
      copied += member.byteCount;
    }
    reads.progress(CapturePhase.saving, bytes: copied, totalBytes: total);
  }

  Future<CaptureReceipt> _replay(
    StoredReceipt receipt,
    List<PreparedSource> sources,
    Map<String, Object?> descriptor,
    _CaptureReads reads,
  ) async {
    final members = await _hashSources(sources, reads);
    reads.control?._seal();
    _matchFingerprint(
      receipt.operationId,
      descriptor,
      members,
      receipt.fingerprint,
    );
    reads.progress(CapturePhase.saving);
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

  Future<List<ContentMember>> _hashSources(
    List<PreparedSource> sources,
    _CaptureReads reads,
  ) async {
    final members = <ContentMember>[];
    var remaining = captureByteLimit;
    for (final (ordinal, source) in sources.indexed) {
      reads.control?._check();
      final offset = captureByteLimit - remaining;
      final limit = math.min(memberLimit, remaining);
      reads.progress(CapturePhase.reading, bytes: offset, ordinal: ordinal);
      final digest = await hashMember(
        reads.open(source, ordinal, maxBytes: limit),
        ordinal: ordinal,
        maxBytes: limit,
        waitForRead: reads.wait,
        onBytes: reads.observing
            ? (count) => reads.progress(
                CapturePhase.reading,
                bytes: offset + count,
                ordinal: ordinal,
                memberBytes: count,
                memberTotal: reads.size(ordinal),
              )
            : null,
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
      onFull: libraryDriveFull,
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

final class _CaptureReads {
  _CaptureReads(
    this._injected,
    this.control,
    this._deadline,
    this._count,
    this._pool,
  );

  final Stream<List<int>> Function(String)? _injected;
  final CaptureControl? control;
  final ReadDeadline _deadline;
  final int _count;
  final CaptureReaderPool? _pool;
  CaptureSourceReader? _native;
  List<SourceFacts?>? _facts;

  bool get observing => control?.onProgress != null;

  int? size(int ordinal) => _facts?[ordinal]?.size;

  Stream<List<int>> open(
    PreparedSource source,
    int ordinal, {
    bool copying = false,
    int? maxBytes,
  }) {
    if (_injected case final injected?) return injected(source.path);
    if (!Platform.isWindows) return _regularFile(source.path);
    final reader = _native ??= _pool?.acquire() ?? WindowsCaptureReader();
    final facts = _facts ??= List<SourceFacts?>.filled(_count, null);
    return reader.read(
      source.path,
      expected: copying ? facts[ordinal] : null,
      onOpen: copying
          ? null
          : (info) {
              if (info.size > maxBytes!) {
                throw const SourceReadFailure(CaptureFailureReason.tooLarge);
              }
              facts[ordinal] = info;
            },
    );
  }

  Future<bool> wait(Future<bool> read) {
    final deadline = _pool?.waitForRead ?? _deadline;
    return control?._wait(read, deadline) ?? deadline(read);
  }

  void progress(
    CapturePhase phase, {
    int bytes = 0,
    int? totalBytes,
    int? ordinal,
    int memberBytes = 0,
    int? memberTotal,
  }) => control?.onProgress?.call((
    phase: phase,
    bytes: bytes,
    totalBytes: totalBytes,
    memberOrdinal: ordinal,
    memberBytes: memberBytes,
    memberTotal: memberTotal,
  ));

  Future<void> close({required bool wait}) async {
    if (_native case final reader?) {
      reader.close();
      if (wait) await reader.closed;
    }
  }
}

Stream<List<int>> _regularFile(String path) async* {
  if (await FileSystemEntity.type(path, followLinks: false) !=
      FileSystemEntityType.file) {
    throw const SourceReadFailure(CaptureFailureReason.unreadable);
  }
  yield* File(path).openRead();
}
