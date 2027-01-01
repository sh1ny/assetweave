import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:win32/win32.dart'
    show
        ERROR_FILE_NOT_FOUND,
        ERROR_PATH_NOT_FOUND,
        ERROR_DISK_FULL,
        ERROR_HANDLE_DISK_FULL,
        ERROR_DISK_QUOTA_EXCEEDED,
        ERROR_NOT_ENOUGH_QUOTA;

import '../errors.dart';
import '../windows_library_probe.dart';
import 'canonical_json.dart';
import 'content_manifest.dart';
import 'content_recovery.dart';
import 'member_transfer.dart';
import 'windows_content_fs.dart';

export 'content_manifest.dart' show ContentManifest, ContentMember;

final class _DestinationFailure implements Exception {
  const _DestinationFailure(this.error);
  final FileSystemException error;
}

const _manifestName = 'manifest.json';
const _markerName = 'operation.json';
const _markerLimit = 1024;
const _reservationPrefix = '.reserve-';

const _contentUnavailable = AssetWeaveError(
  AssetWeaveErrorCode.contentUnavailable,
  'Preserved content is unavailable.',
);
const _orphanScanUnavailable = AssetWeaveError.unavailable(
  'AssetWeave could not inspect published capture manifests. Try again when the files are accessible.',
);
const _invalidContent = FormatException('Invalid content');

typedef RegisteredContent = ({String operationId, String fingerprint});

final class ContentStage {
  ContentStage._(this._owner, this.artifactId, this.operationId);

  final ContentStore _owner;
  final String artifactId;
  final String operationId;
  final _created = <String, ContentFileId>{};
}

/// The caller that created the on-disk reservation can publish or release it.
final class ContentReservation {
  ContentReservation._(this._owner, this.artifactId);

  final ContentStore _owner;
  final String artifactId;
  bool _markerRemoved = false;
  bool _moved = false;
  bool _active = true;

  /// A moved reservation is evidence if flushing the artwork parent fails.
  bool get wasMoved => _moved;
}

/// Filesystem layer for an open Windows library, independent of registration.
final class ContentStore {
  ContentStore(
    this._library, {
    void Function(String)? flushArtwork,
    this.beforeFlush,
    this.move = moveContentDirectory,
  }) : _flushArtwork = flushArtwork ?? flushContentDirectory;

  final String _library;
  final void Function(String) _flushArtwork;
  final void Function(String)? beforeFlush;
  final void Function(String, String) move;

  ContentStage stage(String artifactId, String operationId) => _write(() {
    _requireId(artifactId);
    _requireId(operationId);
    final directory = p.join(_root('staging', create: true), artifactId);
    createContentDirectory(directory);
    final stage = ContentStage._(this, artifactId, operationId);
    try {
      writeNewContentFile(
        p.join(directory, _markerName),
        utf8.encode(jsonEncode({'operationId': operationId})),
        created: (id) => stage._created[_markerName] = id,
        beforeFlush: beforeFlush,
      );
    } on FileSystemException catch (error) {
      if (_isFull(error)) discardInterrupted(stage);
      rethrow;
    }
    return stage;
  });

  /// Called under the capture lease after all writes close. Check every
  /// remaining file before removing any, preserving the operation marker last.
  void discardInterrupted(ContentStage stage) {
    try {
      final directory = _stageDirectory(stage);
      final files = <String>[];
      String? marker, manifest;
      for (final entry in Directory(directory).listSync(followLinks: false)) {
        final name = p.basename(entry.path);
        final id = stage._created[name];
        if (id == null || entry is! File) return;
        requireOwnedFile(entry.path, id);
        if (name == _markerName) {
          marker = entry.path;
        } else if (name == _manifestName) {
          manifest = entry.path;
        } else {
          files.add(entry.path);
        }
      }
      for (final path in files) {
        deleteContentFile(path);
      }
      if (manifest != null) deleteContentFile(manifest);
      if (marker != null) deleteContentFile(marker);
      removeContentDirectory(directory);
    } on FileSystemException {
      // Preserve remaining evidence and the original full-drive failure.
    } on FormatException {
      // The stage or its parent is no longer safe to use.
    }
  }

  Future<ContentMember> writeMember(
    ContentStage stage,
    ContentMember expected,
    Stream<List<int>> source, {
    required int remainingBytes,
    ReadDeadline waitForRead = waitForCaptureRead,
    void Function(int count)? onBytes,
  }) async {
    try {
      final destination = p.join(_stageDirectory(stage), expected.storedName);
      return await writeNewContentStream(
        destination,
        (write) async {
          final copied = await hashMember(
            source,
            ordinal: expected.ordinal,
            maxBytes: math.min(
              remainingBytes,
              math.min(expected.byteCount, memberLimit),
            ),
            waitForRead: waitForRead,
            write: write,
            overrun:
                expected.byteCount <= remainingBytes &&
                    expected.byteCount <= memberLimit
                ? CaptureFailureReason.changed
                : CaptureFailureReason.tooLarge,
            empty: CaptureFailureReason.changed,
            onBytes: onBytes,
          );
          if (copied.byteCount != expected.byteCount ||
              copied.sha256 != expected.sha256) {
            throw AssetWeaveError.incompleteSource(
              expected.ordinal,
              CaptureFailureReason.changed,
            );
          }
          return expected;
        },
        beforeFlush: beforeFlush,
        created: (id) => stage._created[expected.storedName] = id,
      );
    } on FileSystemException catch (error) {
      throw _isFull(error) ? libraryDriveFull : incompleteCapture;
    } on FormatException {
      throw incompleteCapture;
    }
  }

  void writeManifest(
    ContentStage stage, {
    required Map<String, Object?> metadata,
    required List<ContentMember> members,
  }) => _write(() {
    writeNewContentFile(
      p.join(_stageDirectory(stage), _manifestName),
      ContentManifest.encode(
        artifactId: stage.artifactId,
        operationId: stage.operationId,
        metadata: metadata,
        members: members,
      ),
      created: (id) => stage._created[_manifestName] = id,
      beforeFlush: beforeFlush,
    );
  });

  ContentReservation reserve(String artifactId) => _write(() {
    _requireId(artifactId);
    final artwork = _root('artwork', create: true);
    if (windowsEntryAttributes(p.join(artwork, artifactId)) != null) {
      throw _invalidContent;
    }
    createContentDirectory(p.join(artwork, '$_reservationPrefix$artifactId'));
    return ContentReservation._(this, artifactId);
  });

  ContentManifest publish(ContentStage stage, ContentReservation reservation) =>
      _write(() {
        if (stage.artifactId != reservation.artifactId || reservation._moved) {
          throw _invalidContent;
        }
        final artwork = _root('artwork');
        final hold = _reservationDirectory(artwork, reservation);
        final directory = _stageDirectory(stage);
        final manifest = _manifestAt(directory, stage.artifactId);
        if (manifest.operationId != stage.operationId) throw _invalidContent;
        final marker = p.join(directory, _markerName);
        final hasMarker = windowsEntryAttributes(marker) != null;
        _checkStageEntries(directory, manifest, hasMarker: hasMarker);
        if (hasMarker) {
          if (_readMarker(marker) != stage.operationId) throw _invalidContent;
          deleteContentFile(marker);
          reservation._markerRemoved = true;
        } else if (!reservation._markerRemoved) {
          throw _invalidContent;
        }
        move(directory, p.join(artwork, stage.artifactId));
        reservation._moved = true;
        _flushArtwork(artwork);
        _release(reservation, hold);
        return manifest;
      });

  void release(ContentReservation reservation) => _write(() {
    final hold = _reservationDirectory(_root('artwork'), reservation);
    _release(reservation, hold);
  });

  void _release(ContentReservation reservation, String path) {
    removeContentDirectory(path);
    reservation._active = false;
  }

  ContentManifest readManifest(String artifactId) => _read(() {
    return _manifestAt(_publishedDirectory(artifactId), artifactId);
  });

  void verifyMember(String artifactId, int ordinal) => _read(() {
    final directory = _publishedDirectory(artifactId);
    _readMember(directory, _memberAt(directory, artifactId, ordinal));
  });

  /// Returns the bytes hashed on this read, never bytes from a second open.
  Uint8List readOriginal(String artifactId, int ordinal) => _read(() {
    final directory = _publishedDirectory(artifactId);
    final member = _memberAt(directory, artifactId, ordinal);
    return _readMember(directory, member, keepBytes: true)!;
  });

  /// Read and hash a member against the caller's validated registration,
  /// rather than reopening the descriptor and accepting a different digest.
  Uint8List readRegisteredMember(String artifactId, ContentMember member) =>
      _read(
        () => _readMember(
          _publishedDirectory(artifactId),
          member,
          keepBytes: true,
        )!,
      );

  /// Inspect a format signature. Publication still hashes the entire member
  /// against its authenticated registration before installing any bytes.
  Uint8List readRegisteredPrefix(
    String artifactId,
    ContentMember member,
    int count,
  ) => _read(
    () => readContentPrefix(
      p.join(_publishedDirectory(artifactId), member.storedName),
      member.byteCount,
      count,
    ),
  );

  /// Write no more than one verified member, one native read chunk at a time.
  void copyRegisteredMember(
    String artifactId,
    ContentMember member,
    void Function(Uint8List, int) write,
  ) {
    // Don't report a full destination as damaged source content.
    try {
      _read(
        () => _readMember(
          _publishedDirectory(artifactId),
          member,
          consume: (buffer, count) {
            try {
              write(buffer, count);
            } on FileSystemException catch (error) {
              throw _DestinationFailure(error);
            }
          },
        ),
      );
    } on _DestinationFailure catch (failure) {
      throw failure.error;
    }
  }

  /// Checks each member against one previously validated manifest. Keep only
  /// the requested member's bytes, and never return them on partial success.
  Uint8List? verifyPublished(
    ContentManifest manifest, {
    int? originalOrdinal,
    int originalByteLimit = memberLimit,
    void Function(Uint8List, int)? onChunk,
  }) => _read(() {
    final directory = _publishedDirectory(manifest.artifactId);
    if (originalOrdinal != null &&
        (originalOrdinal < 0 || originalOrdinal >= manifest.members.length)) {
      throw _invalidContent;
    }
    Uint8List? original;
    for (final member in manifest.members) {
      final bytes = _readMember(
        directory,
        member,
        keepBytes:
            member.ordinal == originalOrdinal &&
            member.byteCount <= originalByteLimit,
        consume: onChunk,
      );
      if (bytes != null) original = bytes;
    }
    return original;
  });

  void flushPublishedParent() => _write(() => _flushArtwork(_root('artwork')));

  /// Find at most two manifests. With two, the caller cannot choose which
  /// artifact owns the operation. An unreadable plausible manifest is not
  /// proof that the operation is absent.
  Future<List<(ContentManifest, T)>> findPublishedOperation<T extends Object>(
    String operationId, {
    required bool Function(String) isRegistered,
    required T? Function(ContentManifest) validate,
  }) async {
    try {
      _checkLibrary();
      final artwork = p.join(_library, 'artwork');
      if (!windowsContentDirectoryExists(artwork)) return const [];
      final matches = <(ContentManifest, T)>[];
      await for (final entry in Directory(artwork).list(followLinks: false)) {
        if (entry is! Directory) continue;
        final id = p.basename(entry.path);
        if (!isContentId(id) || isRegistered(id)) continue;
        try {
          final manifest = _manifestAt(_plainDirectory(entry.path), id);
          if (manifest.operationId != operationId) continue;
          final metadata = validate(manifest);
          if (metadata == null) continue;
          matches.add((manifest, metadata));
          if (matches.length == 2) break;
        } on FormatException {
          continue;
        } on FileSystemException catch (error) {
          final code = error.osError?.errorCode;
          if (code != null &&
              code != ERROR_FILE_NOT_FOUND &&
              code != ERROR_PATH_NOT_FOUND) {
            rethrow;
          }
        }
      }
      return matches;
    } on FileSystemException {
      throw _orphanScanUnavailable;
    } on FormatException {
      throw _orphanScanUnavailable;
    }
  }

  /// Report without repairing. Capture owns registration and must supply a
  /// catalog snapshot here only after publishing and flushing its members.
  /// Only tests supply [afterStagingScan]; the default scan does not pause.
  Future<ContentRecovery> reconcile({
    Map<String, RegisteredContent> registered = const {},
    Future<void> Function()? afterStagingScan,
  }) async {
    try {
      _checkLibrary();
      final staging = p.join(_library, 'staging');
      final artwork = p.join(_library, 'artwork');
      final incomplete = <ContentRecoveryEntry>[];
      final orphans = <ContentRecoveryEntry>[];
      final unavailable = <ContentRecoveryEntry>[];
      if (windowsContentDirectoryExists(staging)) {
        await for (final entry in Directory(staging).list(followLinks: false)) {
          if (entry is! Directory && entry is! Link) continue;
          final name = p.basename(entry.path);
          incomplete.add((
            name: name,
            operationId: isContentId(name)
                ? _inspect(() => _stagedOperation(entry.path, name))
                : null,
          ));
        }
      }
      if (afterStagingScan != null) await afterStagingScan();
      final hasArtwork = windowsContentDirectoryExists(artwork);
      if (hasArtwork) {
        await for (final entry in Directory(artwork).list(followLinks: false)) {
          final name = p.basename(entry.path);
          if (name.startsWith(_reservationPrefix) &&
              isContentId(name.substring(_reservationPrefix.length))) {
            incomplete.add((name: name, operationId: null));
          } else if ((entry is Directory || entry is Link) &&
              !registered.containsKey(name)) {
            orphans.add((
              name: name,
              operationId: isContentId(name)
                  ? _inspect(
                      () => _manifestAt(
                        _plainDirectory(entry.path),
                        name,
                      ).operationId,
                    )
                  : null,
            ));
          }
        }
      }
      for (final MapEntry(key: id, value: record) in registered.entries) {
        if (!hasArtwork ||
            _inspect(() => _checkRegistered(artwork, id, record)) != true) {
          unavailable.add((name: id, operationId: record.operationId));
        }
      }
      return ContentRecovery(
        incompleteStaging: incomplete,
        publishedOrphans: orphans,
        unavailableRegistered: unavailable,
      );
    } on FileSystemException {
      throw _contentUnavailable;
    } on FormatException {
      throw _contentUnavailable;
    }
  }

  String _stagedOperation(String directory, String id) {
    _plainDirectory(directory);
    final marker = p.join(directory, _markerName);
    return windowsEntryAttributes(marker) == null
        ? _manifestAt(directory, id).operationId
        : _readMarker(marker);
  }

  bool _checkRegistered(String artwork, String id, RegisteredContent record) {
    _requireId(id);
    final directory = _plainDirectory(p.join(artwork, id));
    final manifest = _manifestAt(directory, id);
    if (manifest.operationId != record.operationId ||
        manifest.fingerprint != record.fingerprint) {
      return false;
    }
    for (final member in manifest.members) {
      _checkMemberLength(
        p.join(directory, member.storedName),
        member.byteCount,
      );
    }
    return true;
  }

  ContentMember _memberAt(String directory, String id, int ordinal) {
    final manifest = _manifestAt(directory, id);
    if (ordinal < 0 || ordinal >= manifest.members.length) {
      throw _invalidContent;
    }
    return manifest.members[ordinal];
  }

  String _publishedDirectory(String artifactId) {
    _requireId(artifactId);
    return _plainDirectory(p.join(_root('artwork'), artifactId));
  }

  String _root(String name, {bool create = false}) {
    _checkLibrary();
    final path = p.join(_library, name);
    if (create) {
      createContentDirectory(path, exclusive: false);
      return path;
    }
    return _plainDirectory(path);
  }

  void _checkLibrary() {
    if (!Platform.isWindows) {
      throw const AssetWeaveError.unavailable(
        'The content store requires Windows.',
      );
    }
    if (localWindowsDirectory(_library) == null) throw _invalidContent;
  }

  String _stageDirectory(ContentStage stage) {
    if (!identical(stage._owner, this)) throw _invalidContent;
    return _plainDirectory(p.join(_root('staging'), stage.artifactId));
  }

  String _reservationDirectory(String artwork, ContentReservation reservation) {
    if (!identical(reservation._owner, this) || !reservation._active) {
      throw _invalidContent;
    }
    return _plainDirectory(
      p.join(artwork, '$_reservationPrefix${reservation.artifactId}'),
    );
  }
}

T? _inspect<T>(T Function() run) {
  try {
    return run();
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

void _requireId(String id) {
  if (!isContentId(id)) throw _invalidContent;
}

String _plainDirectory(String path) {
  if (!windowsContentDirectoryExists(path)) throw _invalidContent;
  return path;
}

ContentManifest _manifestAt(String directory, String id) =>
    ContentManifest.decode(
      _readSmall(p.join(directory, _manifestName), manifestLimit),
      id,
    );

String _readMarker(String path) {
  final marker = decodeContentJson(utf8.decode(_readSmall(path, _markerLimit)));
  if (marker case {'operationId': final String id}
      when marker is Map<String, Object?> &&
          marker.length == 1 &&
          isContentId(id)) {
    return id;
  }
  throw _invalidContent;
}

void _checkStageEntries(
  String directory,
  ContentManifest manifest, {
  required bool hasMarker,
}) {
  // The descriptor and marker are checked separately from numbered members.
  final expectedSizes = {
    _manifestName: -1,
    if (hasMarker) _markerName: -1,
    for (final member in manifest.members) member.storedName: member.byteCount,
  };
  for (final entry in Directory(directory).listSync(followLinks: false)) {
    final size = expectedSizes.remove(p.basename(entry.path));
    if (size == null) throw _invalidContent;
    if (size >= 0) _checkMemberLength(entry.path, size);
  }
  if (expectedSizes.isNotEmpty) throw _invalidContent;
}

void _checkMemberLength(String path, int expectedSize) {
  readContentFile(path, (length, _) {
    if (length != expectedSize) throw _invalidContent;
  });
}

Uint8List? _readMember(
  String directory,
  ContentMember member, {
  bool keepBytes = false,
  void Function(Uint8List, int)? consume,
}) {
  return readContentFile(p.join(directory, member.storedName), (length, read) {
    if (length != member.byteCount) throw _invalidContent;
    final bytes = keepBytes ? Uint8List(length) : null;
    final digest = DigestSink();
    final hashing = sha256.startChunkedConversion(digest);
    var offset = 0;
    read((buffer, count) {
      hashing.addSlice(buffer, 0, count, false);
      if (bytes != null) bytes.setRange(offset, offset + count, buffer);
      consume?.call(buffer, count);
      offset += count;
    });
    hashing.close();
    if (digest.value.toString() != member.sha256) throw _invalidContent;
    return bytes;
  });
}

Uint8List _readSmall(String path, int maxLength) =>
    readContentFile(path, (length, read) {
      if (length < 0 || length > maxLength) throw _invalidContent;
      final bytes = Uint8List(length);
      var offset = 0;
      read((buffer, count) {
        bytes.setRange(offset, offset + count, buffer);
        offset += count;
      });
      return bytes;
    });

T _read<T>(T Function() run) => _protect(run, _contentUnavailable);
T _write<T>(T Function() run) => _protect(run, incompleteCapture);

bool _isFull(FileSystemException error) => switch (error.osError?.errorCode) {
  ERROR_DISK_FULL ||
  ERROR_HANDLE_DISK_FULL ||
  ERROR_DISK_QUOTA_EXCEEDED ||
  ERROR_NOT_ENOUGH_QUOTA => true,
  _ => false,
};

T _protect<T>(T Function() run, AssetWeaveError error) {
  try {
    return run();
  } on FileSystemException catch (cause) {
    if (identical(error, incompleteCapture) && _isFull(cause)) {
      throw libraryDriveFull;
    }
    throw error;
  } on FormatException {
    throw error;
  }
}
