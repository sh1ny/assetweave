import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:win32/win32.dart';

import 'errors.dart';

const coordinationUnavailable = AssetWeaveError.unavailable(
  'AssetWeave could not use the library coordination files.',
);
const migrationBlocked = AssetWeaveError.unavailable(
  'To upgrade this library, close the other AssetWeave app or MCP processes '
  'and try again.',
);

enum CoordinationKind { missing, directory, file, other }

/// Inspect the entry itself. Missing and unreadable are not interchangeable.
CoordinationKind coordinationKind(String path) => using((arena) {
  final name = (r'\\?\' + path).toNativeUtf16(allocator: arena);
  var flags = GetFileAttributes(PCWSTR(name)).value;
  if (flags == 0xffffffff) {
    // The FFI wrapper can lose GetLastError across Dart runtime transitions.
    // Dart I/O captures it in the native call. Only a genuine missing entry
    // can authorize creation; a dangling link or unreadable entry cannot.
    try {
      Directory(path).resolveSymbolicLinksSync();
    } on FileSystemException catch (error) {
      final code = error.osError?.errorCode;
      if (code != ERROR_FILE_NOT_FOUND && code != ERROR_PATH_NOT_FOUND) {
        throw coordinationUnavailable;
      }
      if (FileSystemEntity.typeSync(path, followLinks: false) ==
          FileSystemEntityType.notFound) {
        return CoordinationKind.missing;
      }
    }
    // Another opener may have created the entry since the first query.
    // Classify the entry itself, not the target of a link.
    flags = GetFileAttributes(PCWSTR(name)).value;
    if (flags == 0xffffffff) throw coordinationUnavailable;
  }
  if (flags & FILE_ATTRIBUTE_REPARSE_POINT != 0) {
    return CoordinationKind.other;
  }
  return flags & FILE_ATTRIBUTE_DIRECTORY != 0
      ? CoordinationKind.directory
      : CoordinationKind.file;
});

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
