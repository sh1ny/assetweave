import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

abstract interface class WindowsLocationProbe {
  bool isFixed(String root);
  bool isReparsePoint(String path);
  String? volumeRoot(String path);

  /// Returns null for a missing directory. Other failures throw.
  String? resolveDirectory(String path);

  /// Calls [visit] for each readable root and returns whether enumeration
  /// was complete. A caller that finds a match can stop by throwing.
  bool visitSyncRoots(void Function(String root) visit);
}

final class LocationIsFile extends FileSystemException {
  const LocationIsFile(String path) : super('Not a directory', path);
}

final class Win32LocationProbe implements WindowsLocationProbe {
  const Win32LocationProbe();

  @override
  bool isFixed(String root) => using((arena) {
    return GetDriveType(PCWSTR(root.toNativeUtf16(allocator: arena))) ==
        DRIVE_FIXED;
  });

  @override
  bool isReparsePoint(String path) =>
      windowsEntryAttributes(path)?.has(FILE_ATTRIBUTE_REPARSE_POINT) ?? false;

  @override
  String? volumeRoot(String path) => using((arena) {
    final input = windowsNativePath(path, arena);
    // The volume prefix is no longer than the canonical path plus a slash.
    final capacity = path.length + 6;
    final output = arena<Uint16>(capacity).cast<Utf16>();
    final result = GetVolumePathName(input, PWSTR(output), capacity);
    return result.value ? output.toDartString() : null;
  });

  @override
  String? resolveDirectory(String path) {
    // Dart captures the Windows error inside the native call. typeSync alone
    // cannot tell an absent path from an inaccessible one.
    final String canonical;
    try {
      canonical = Directory(path).resolveSymbolicLinksSync();
    } on FileSystemException catch (error) {
      final code = error.osError?.errorCode;
      if ((code == ERROR_FILE_NOT_FOUND || code == ERROR_PATH_NOT_FOUND) &&
          FileSystemEntity.typeSync(path, followLinks: false) ==
              FileSystemEntityType.notFound) {
        return null;
      }
      rethrow;
    }

    switch (FileSystemEntity.typeSync(canonical, followLinks: false)) {
      case FileSystemEntityType.directory:
        return canonical;
      case FileSystemEntityType.file:
        throw LocationIsFile(path);
      default:
        throw FileSystemException('Could not inspect directory', path);
    }
  }

  @override
  bool visitSyncRoots(void Function(String root) visit) => using((arena) {
    final slot = arena<Pointer<NativeType>>();
    final status = RegOpenKeyEx(
      HKEY_LOCAL_MACHINE,
      PCWSTR(_syncRootManager.toNativeUtf16(allocator: arena)),
      null,
      KEY_ENUMERATE_SUB_KEYS,
      slot,
    );
    if (status != ERROR_SUCCESS) return _missing(status);
    final manager = HKEY(slot.value);
    final name = arena<Uint16>(256).cast<Utf16>();
    final length = arena<Uint32>();
    var complete = true;
    try {
      for (var index = 0; ; index++) {
        length.value = 256;
        final status = RegEnumKeyEx(
          manager,
          index,
          PWSTR(name),
          length,
          null,
          null,
          null,
        );
        if (status == ERROR_NO_MORE_ITEMS) return complete;
        if (status != ERROR_SUCCESS) return false;
        final provider = name.toDartString(length: length.value);
        if (!_visitProvider(manager, provider, visit)) complete = false;
      }
    } finally {
      RegCloseKey(manager);
    }
  });
}

const _syncRootManager =
    r'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\SyncRootManager';

bool _visitProvider(
  HKEY manager,
  String provider,
  void Function(String) visit,
) => using((arena) {
  final slot = arena<Pointer<NativeType>>();
  final status = RegOpenKeyEx(
    manager,
    PCWSTR('$provider\\UserSyncRoots'.toNativeUtf16(allocator: arena)),
    null,
    KEY_QUERY_VALUE,
    slot,
  );
  if (status != ERROR_SUCCESS) return _missing(status);
  final key = HKEY(slot.value);
  try {
    return _visitValues(key, arena, visit);
  } finally {
    RegCloseKey(key);
  }
});

bool _visitValues(HKEY key, Arena arena, void Function(String) visit) {
  final count = arena<Uint32>();
  final nameSize = arena<Uint32>();
  final dataSize = arena<Uint32>();
  if (RegQueryInfoKey(
        key,
        null,
        null,
        null,
        null,
        null,
        count,
        nameSize,
        dataSize,
        null,
        null,
      ) !=
      ERROR_SUCCESS) {
    return false;
  }
  if (count.value == 0) return true;
  final nameCapacity = nameSize.value + 1;
  // An absolute Windows path is at most 32,767 UTF-16 code units.
  final dataCapacity = math.min(dataSize.value, 32768 * sizeOf<Uint16>());
  final name = PWSTR(arena<Uint16>(nameCapacity).cast<Utf16>());
  final data = arena<Uint8>(math.max(dataCapacity, 1));
  final type = arena<Uint32>();
  var complete = true;
  for (var index = 0; index < count.value; index++) {
    nameSize.value = nameCapacity;
    dataSize.value = dataCapacity;
    final status = RegEnumValue(
      key,
      index,
      name,
      nameSize,
      type,
      data,
      dataSize,
    );
    if (status != ERROR_SUCCESS ||
        type.value != REG_SZ ||
        dataSize.value.isOdd) {
      complete = false;
      continue;
    }
    final units = data.cast<Uint16>().asTypedList(dataSize.value ~/ 2);
    final end = units.indexOf(0);
    final length = end < 0 ? units.length : end;
    if (length == 0 || (end >= 0 && end != units.length - 1)) {
      complete = false;
      continue;
    }
    visit(data.cast<Utf16>().toDartString(length: length));
  }
  return complete;
}

PCWSTR windowsNativePath(String path, Arena arena) =>
    PCWSTR((r'\\?\' + path).toNativeUtf16(allocator: arena));

/// Attributes of the final entry itself, not the target of a reparse point.
FILE_FLAGS_AND_ATTRIBUTES? windowsEntryAttributes(
  String path, {
  Win32Result<int> Function(PCWSTR) getAttributes = GetFileAttributes,
}) => using((arena) {
  final result = getAttributes(windowsNativePath(path, arena));
  if (result.value != 0xffffffff) {
    return FILE_FLAGS_AND_ATTRIBUTES(result.value);
  }
  if (_missing(result.error)) return null;
  if (result.error == ERROR_SUCCESS) {
    // The FFI call can lose the thread's last error at a VM safepoint.
    // Dart's native link query checks the same entry without following
    // it, and captures the OS error before returning to Dart.
    try {
      Link(path).targetSync();
    } on FileSystemException catch (error) {
      if (_missing(WIN32_ERROR(error.osError?.errorCode ?? 0))) {
        return null;
      }
      rethrow;
    }
  }
  throw FileSystemException(
    'Could not inspect Windows path',
    path,
    OSError('GetFileAttributes', result.error),
  );
});

/// Returns false only if absent. An existing unsafe entry is not absent.
bool windowsContentDirectoryExists(String path) {
  final attributes = windowsEntryAttributes(path);
  if (attributes == null) return false;
  if (!attributes.has(FILE_ATTRIBUTE_DIRECTORY) ||
      attributes.has(FILE_ATTRIBUTE_REPARSE_POINT)) {
    throw FileSystemException('Not a plain directory', path);
  }
  return true;
}

bool _missing(WIN32_ERROR error) =>
    error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND;

bool sameWindowsDirectory(String first, String second) =>
    first.length == second.length && windowsDirectoryContains(first, second);

bool windowsDirectoryContains(String root, String path) {
  if (root.length > path.length ||
      (root.length != path.length &&
          !root.endsWith(r'\') &&
          path.codeUnitAt(root.length) != 0x5c)) {
    return false;
  }
  if (path.startsWith(root)) return true;
  return using((arena) {
    final a = root.toNativeUtf16(allocator: arena);
    final b = path.toNativeUtf16(allocator: arena);
    return _compareStringOrdinal(a, root.length, b, root.length, 1) == 2;
  });
}

// CompareStringOrdinal uses the Windows uppercase table without linguistic
// equivalences. The win32 package does not expose this entry point.
final _compareStringOrdinal = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<
      Int32 Function(Pointer<Utf16>, Int32, Pointer<Utf16>, Int32, Int32),
      int Function(Pointer<Utf16>, int, Pointer<Utf16>, int, int)
    >('CompareStringOrdinal', isLeaf: true);
