import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:win32/win32.dart';

/// The caller's quota can be smaller than the space left on the volume.
int? libraryFreeBytes(String path) => using((arena) {
  final available = arena<Uint64>();
  final result = GetDiskFreeSpaceEx(
    windowsNativePath(path, arena),
    available,
    null,
    null,
  );
  return result.value ? available.value : null;
});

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

/// Reads Windows location facts. The probe defaults to the real GetDriveType.
final class Win32LocationProbe implements WindowsLocationProbe {
  const Win32LocationProbe({this._getDriveType = GetDriveType});

  final int Function(PCWSTR) _getDriveType;

  @override
  bool isFixed(String root) => using((arena) {
    return _getDriveType(PCWSTR(root.toNativeUtf16(allocator: arena))) ==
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
    final checked = localWindowsDirectory(path, resolveLinks: true);
    return checked == null
        ? null
        : Directory(checked).resolveSymbolicLinksSync();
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

final _drivePath = RegExp(r'^[A-Za-z]:[\\/]');
final _invalidComponent = RegExp(
  r'[<>:"|?*\x00-\x1f]|[ .](?:[\\/]|$)|'
  r'(?:^|[\\/])(?:CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³]) *(?:[.\\/]|$)',
  caseSensitive: false,
);
const _nonLocal = FileSystemException(
  'Use a regular path on a fixed local drive.',
);
const _notDirectory = FileSystemException('Use a regular local directory.');

String fixedLocalWindowsPath(String value) {
  if (!_drivePath.hasMatch(value) ||
      value.length > 32760 ||
      _invalidComponent.hasMatch(value.substring(3))) {
    throw _nonLocal;
  }
  final path = p.windows.normalize(value);
  if (!const Win32LocationProbe().isFixed(p.windows.rootPrefix(path))) {
    throw _nonLocal;
  }
  return path;
}

/// Checks a local directory chain before probing anything inside it. Only a
/// freshly selected directory may use an alias whose target can be checked.
String? localWindowsDirectory(
  String path, {
  bool resolveLinks = false,
  bool allowCloudParents = false,
}) {
  var remainingLinks = 32;
  String? walk(String path) {
    final drive = p.windows.rootPrefix(path);
    if (path.length == drive.length) return drive;
    var directory = drive;
    for (final name in p.windows.split(path.substring(drive.length))) {
      directory = p.windows.join(directory, name);
      final attrs = windowsEntryAttributes(directory);
      if (attrs == null) return null;
      if (!attrs.has(FILE_ATTRIBUTE_DIRECTORY)) throw LocationIsFile(directory);
      if (!attrs.has(FILE_ATTRIBUTE_REPARSE_POINT)) continue;
      final tag = windowsDirectoryTag(directory);
      if (tag != null &&
          tag & 0x20000000 == 0 &&
          (resolveLinks || allowCloudParents)) {
        continue;
      }
      if (!resolveLinks || remainingLinks-- == 0 || tag == null) {
        throw _notDirectory;
      }
      // Reading the link entry does not open its destination. Check the
      // namespace and drive before probing any of the destination's parents.
      var target = Link(directory).targetSync();
      if (target.startsWith(r'\\?\') || target.startsWith(r'\??\')) {
        target = target.substring(4);
        if (!_drivePath.hasMatch(target)) throw _nonLocal;
      }
      if (!p.windows.isAbsolute(target)) {
        target = p.windows.join(p.windows.dirname(directory), target);
      }
      final resolved = walk(fixedLocalWindowsPath(p.windows.normalize(target)));
      if (resolved == null) throw _notDirectory;
      directory = resolved;
    }
    return directory;
  }

  return walk(fixedLocalWindowsPath(path));
}

final class NotRegularLocalFile extends FileSystemException {
  const NotRegularLocalFile() : super('Expected a regular local file.');
}

/// Returns false only for an absent file or parent. Unsafe entries throw before
/// any read, write, or replacement. The caller must pass an absolute path.
bool regularLocalFileExists(String path) {
  if (Platform.isWindows) {
    path = fixedLocalWindowsPath(path);
    if (localWindowsDirectory(p.windows.dirname(path)) == null) return false;
  }
  return regularFileExistsAtCheckedParent(path);
}

bool regularFileExistsAtCheckedParent(String path) =>
    switch (localEntryType(path)) {
      FileSystemEntityType.file => true,
      FileSystemEntityType.notFound => false,
      _ => throw const NotRegularLocalFile(),
    };

/// Classifies a leaf without following it. The caller has checked its parents.
FileSystemEntityType localEntryType(String path) {
  if (!Platform.isWindows) {
    return FileSystemEntity.typeSync(path, followLinks: false);
  }
  final attrs = windowsEntryAttributes(path);
  if (attrs == null) return FileSystemEntityType.notFound;
  if (attrs.has(FILE_ATTRIBUTE_REPARSE_POINT)) return FileSystemEntityType.link;
  if (attrs.has(FILE_ATTRIBUTE_DEVICE)) return FileSystemEntityType.pipe;
  if (attrs.has(FILE_ATTRIBUTE_DIRECTORY)) {
    return FileSystemEntityType.directory;
  }
  if (attrs.has(FILE_ATTRIBUTE_OFFLINE) ||
      attrs.has(FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS) ||
      attrs.has(FILE_ATTRIBUTE_RECALL_ON_OPEN)) {
    return FileSystemEntityType.link;
  }
  return FileSystemEntityType.file;
}

/// Checks the leaf via a metadata-only handle without following it.
int? windowsDirectoryTag(String path) => using((arena) {
  final handle = CreateFile(
    windowsNativePath(path, arena),
    FILE_READ_ATTRIBUTES,
    FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
    null,
    OPEN_EXISTING,
    FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT,
    null,
  ).value;
  if (!handle.isValid) return null;
  try {
    final info = arena<_AttributeTag>();
    if (_fileInformation(
          handle,
          FileAttributeTagInfo,
          info.cast(),
          sizeOf<_AttributeTag>(),
        ) ==
        0) {
      return null;
    }
    final attrs = info.ref.attributes;
    if (attrs & FILE_ATTRIBUTE_DIRECTORY == 0) return null;
    if (attrs & FILE_ATTRIBUTE_REPARSE_POINT != 0) return info.ref.tag;
    // The Cloud Files filter can hide a directory placeholder from the
    // ordinary attribute query. Ask it using the same metadata-only handle.
    return windowsIsCloudPlaceholder(handle, arena) ? 0x9000001a : 0;
  } finally {
    handle.close();
  }
});

final class _AttributeTag extends Struct {
  @Uint32()
  external int attributes;

  @Uint32()
  external int tag;
}

final _fileInformation = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<
      Int32 Function(Pointer, Int32, Pointer<Void>, Uint32),
      int Function(HANDLE, int, Pointer<Void>, int)
    >('GetFileInformationByHandleEx');

bool windowsIsCloudPlaceholder(HANDLE handle, Arena arena) {
  const basicInfo = 0;
  const basicHeaderSize = 32;
  final info = arena<Uint64>(basicHeaderSize ~/ sizeOf<Uint64>());
  final status = _cloudInfo(
    handle,
    basicInfo,
    info.cast(),
    basicHeaderSize,
    nullptr,
  );
  const moreData = 0x80070000 | ERROR_MORE_DATA;
  return status == 0 || (status & 0xffffffff) == moreData;
}

final _cloudInfo = DynamicLibrary.open('CldApi.dll')
    .lookupFunction<
      Int32 Function(Pointer, Int32, Pointer<Void>, Uint32, Pointer<Uint32>),
      int Function(HANDLE, int, Pointer<Void>, int, Pointer<Uint32>)
    >('CfGetPlaceholderInfo');

/// Rechecks the destination before replacing it with a sibling staged in a
/// temporary directory. Missing destinations are permitted.
Future<void> replaceRegularLocalFile(
  String path,
  String text, {
  required String stagePrefix,
  bool createParent = false,
}) async {
  regularLocalFileExists(path);
  final parent = Directory(p.dirname(path));
  if (createParent) {
    await parent.create(recursive: true);
    regularLocalFileExists(path);
  }
  final directory = await parent.createTemp(stagePrefix);
  try {
    final stage = File(p.join(directory.path, p.basename(path)));
    if (regularLocalFileExists(stage.path)) {
      throw const FileSystemException('The staging file already exists.');
    }
    await stage.writeAsString(text, flush: true);
    if (!regularLocalFileExists(stage.path)) throw const NotRegularLocalFile();
    regularLocalFileExists(path);
    await stage.rename(path);
  } finally {
    if (!Platform.isWindows || localWindowsDirectory(directory.path) != null) {
      await directory.delete(recursive: true);
    }
  }
}

/// The signature of [CreateFile], so a test can pass in a failed open.
typedef CreateFileFunction = Win32Result<HANDLE> Function(
  PCWSTR,
  int,
  FILE_SHARE_MODE,
  Pointer<SECURITY_ATTRIBUTES>?,
  FILE_CREATION_DISPOSITION,
  FILE_FLAGS_AND_ATTRIBUTES,
  HANDLE?,
);

/// The signature of [SetFileInformationByHandle], for the same use.
typedef SetFileInformationFunction = Win32Result<bool> Function(
  HANDLE,
  FILE_INFO_BY_HANDLE_CLASS,
  Pointer,
  int,
);

/// Opens once more when a failed open has no reason. The Win32 binding can lose
/// the thread's last error at a Dart safepoint.
///
/// Only for opens that change nothing on disk, because [open] can run twice.
Win32Result<HANDLE> openWithReason(Win32Result<HANDLE> Function() open) {
  final opened = open();
  final lost = !opened.value.isValid && opened.error == ERROR_SUCCESS;
  return lost ? open() : opened;
}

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
