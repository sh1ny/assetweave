import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:win32/win32.dart';

import 'errors.dart';
import 'windows_library_probe.dart';

const coordinationUnavailable = AssetWeaveError.unavailable(
  'AssetWeave could not use the library coordination files.',
);
const migrationBlocked = AssetWeaveError.unavailable(
  'To upgrade this library, close the other AssetWeave app or MCP processes '
  'and try again.',
);

String gameLinkLockName(String linkId) => 'game-$linkId.lock';

/// Take the same byte lease as [CoordinationLock] without making a synchronous
/// registry operation wait. Closing the handle releases the lease.
T underCoordinationLock<T>(
  String library,
  String name,
  FileLock mode,
  T Function() action,
) {
  final directory = p.join(library, 'locks');
  final file = File(p.join(directory, name));
  late final RandomAccessFile handle;
  try {
    if (coordinationKind(directory) == CoordinationKind.missing) {
      Directory(directory).createSync();
    }
    if (coordinationKind(directory) != CoordinationKind.directory) {
      throw coordinationUnavailable;
    }
    if (coordinationKind(file.path) == CoordinationKind.missing) {
      try {
        file.createSync(exclusive: true);
      } on PathExistsException {
        // Another process published the empty lock file.
      }
    }
    if (coordinationKind(file.path) != CoordinationKind.file) {
      throw coordinationUnavailable;
    }
    handle = file.openSync(mode: FileMode.append);
  } on FileSystemException {
    throw coordinationUnavailable;
  }
  try {
    try {
      if (handle.lengthSync() != 0) throw coordinationUnavailable;
      handle.lockSync(mode, 0, 1);
    } on FileSystemException catch (error) {
      if (error.osError?.errorCode == ERROR_LOCK_VIOLATION) {
        throw busyStorageError;
      }
      throw coordinationUnavailable;
    }
    return action();
  } finally {
    try {
      handle.closeSync();
    } on FileSystemException {
      throw coordinationUnavailable;
    }
  }
}

enum CoordinationKind { missing, directory, file, other }

/// Inspect the entry itself. Missing and unreadable are not interchangeable.
CoordinationKind coordinationKind(String path) {
  try {
    if (localWindowsDirectory(p.dirname(path)) == null) {
      return CoordinationKind.missing;
    }
    return switch (localEntryType(path)) {
      FileSystemEntityType.file => CoordinationKind.file,
      FileSystemEntityType.directory => CoordinationKind.directory,
      FileSystemEntityType.notFound => CoordinationKind.missing,
      _ => CoordinationKind.other,
    };
  } on FileSystemException {
    throw coordinationUnavailable;
  }
}

Future<Directory?> coordinationDirectory(
  String path, {
  required bool create,
}) async {
  final directory = Directory(path);
  try {
    switch (coordinationKind(path)) {
      case CoordinationKind.directory:
        return directory;
      case CoordinationKind.missing:
        if (!create) return null;
        await directory.create();
        if (coordinationKind(path) == CoordinationKind.directory) {
          return directory;
        }
      case CoordinationKind.file || CoordinationKind.other:
        break;
    }
  } on FileSystemException {
    throw coordinationUnavailable;
  }
  throw coordinationUnavailable;
}

abstract interface class CoordinationLease {
  Future<bool> tryAcquire(FileLock mode);
  Future<void> unlock();
  Future<void> close();
}

/// An empty local file. The kernel's byte lock, not the file, confers ownership.
final class CoordinationLock implements CoordinationLease {
  CoordinationLock._(this._handle);

  static Future<CoordinationLock?> open(
    String library,
    String name, {
    required bool create,
  }) async {
    final directory = await coordinationDirectory(
      p.join(library, 'locks'),
      create: create,
    );
    if (directory == null) return null;
    final file = File(p.join(directory.path, name));
    try {
      switch (coordinationKind(file.path)) {
        case CoordinationKind.missing:
          if (!create) return null;
          try {
            await file.create(exclusive: true);
          } on PathExistsException {
            // Another process published the empty lock file.
          }
          if (coordinationKind(file.path) != CoordinationKind.file) {
            throw coordinationUnavailable;
          }
        case CoordinationKind.file:
          break;
        case CoordinationKind.directory || CoordinationKind.other:
          throw coordinationUnavailable;
      }
      final handle = await file.open(mode: FileMode.append);
      try {
        if (await handle.length() != 0) throw coordinationUnavailable;
        return CoordinationLock._(handle);
      } catch (_) {
        await handle.close();
        rethrow;
      }
    } on FileSystemException {
      throw coordinationUnavailable;
    }
  }

  final RandomAccessFile _handle;

  @override
  Future<bool> tryAcquire(FileLock mode) async {
    try {
      await _handle.lock(mode, 0, 1);
      return true;
    } on FileSystemException catch (error) {
      if (error.osError?.errorCode == ERROR_LOCK_VIOLATION) return false;
      throw coordinationUnavailable;
    }
  }

  @override
  Future<void> unlock() async {
    try {
      await _handle.unlock(0, 1);
    } on FileSystemException {
      throw coordinationUnavailable;
    }
  }

  @override
  Future<void> close() async {
    try {
      await _handle.close();
    } on FileSystemException {
      throw coordinationUnavailable;
    }
  }
}
