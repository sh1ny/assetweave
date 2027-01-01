import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:win32/win32.dart';

import '../content/content_manifest.dart' show memberLimit;
import '../content/member_transfer.dart' show DigestSink;
import '../windows_library_probe.dart';
import 'export_plan.dart' show validateExportRelative;

const modifiedPreviewByteLimit = 32 << 20;
const _chunkSize = 64 * 1024;
const _pathCapacity = 32768;
const _unsafe = UnsafeExportEntry();
final _metadataShare = FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE;

final class UnsafeExportEntry extends FileSystemException {
  const UnsafeExportEntry()
    : super('The game path is not a plain local entry.');
}

/// The two native publication calls are separate so a test can put another
/// process at the boundary without adding faults to production code.
class WindowsExportFs {
  const WindowsExportFs();

  bool supportsReplacement(PinnedExportFile file) => using((arena) {
    if (_replaceFile == null || !file.stableIdentity) return false;
    final name = arena<Uint16>(32).cast<Utf16>();
    final volume = GetVolumeInformationByHandle(
      file._handle,
      null,
      0,
      null,
      null,
      null,
      PWSTR(name),
      32,
    );
    return volume.value &&
        (switch (name.toDartString()) {
          'NTFS' || 'ReFS' => true,
          _ => false,
        });
  });

  void stageMember(
    void Function(void Function(Uint8List, int)) copy,
    void Function(Uint8List, int) write,
  ) => copy(write);

  Future<void> install(String target, String staged) async => using((arena) {
    final result = MoveFileEx(
      windowsNativePath(staged, arena),
      windowsNativePath(target, arena),
      MOVEFILE_WRITE_THROUGH,
    );
    _require(result, 'Install export');
  });

  Future<void> replace(
    String target,
    String staged,
    String backup,
  ) async => using((arena) {
    final replace = _replaceFile;
    if (replace == null) {
      throw const FileSystemException('Replacement unavailable');
    }
    GetLastError(); // Resolve the binding before the operation sets last error.
    final succeeded = replace(
      windowsNativePath(target, arena),
      windowsNativePath(staged, arena),
      windowsNativePath(backup, arena),
      0,
      nullptr,
      nullptr,
    );
    if (succeeded == 0) _fail('Replace export', GetLastError());
  });
}

/// One pinned directory chain per active attempt. Pin the saved folder and
/// all its ancestors before using any descendant path. Directory handles do
/// not share DELETE, even while the catalog records an intent/checkpoint.
final class ExportPathScope {
  ExportPathScope(String root) : root = _path(root) {
    try {
      final canonical = _pinDirectory(this.root, create: false);
      if (canonical == null || !sameWindowsDirectory(this.root, canonical)) {
        throw _unsafe;
      }
    } catch (_) {
      close();
      rethrow;
    }
  }

  static String _path(String root) => fixedLocalWindowsPath(root);
  final String root;
  final _directories = <String, _PinnedEntry>{};

  String absolute(String relative) => p.windows.joinAll([
    root,
    ...validateExportRelative(relative, internal: true).split('/'),
  ]);

  String relative(String absolute) {
    if (absolute.length <= root.length ||
        !windowsDirectoryContains(root, absolute)) {
      throw _unsafe;
    }
    return absolute
        .substring(root.length + (root.endsWith(r'\') ? 0 : 1))
        .replaceAll(r'\', '/');
  }

  /// Resolve any existing short-name components without opening file contents.
  /// Missing suffixes remain lexical, below the last pinned canonical parent.
  String resolve(String gameRelative, {bool? directory}) {
    final target = absolute(gameRelative);
    final canonicalParent = _pinDirectory(
      p.windows.dirname(target),
      create: false,
    );
    if (canonicalParent == null) {
      final ancestor = _nearestParent(target);
      return relative(p.windows.join(ancestor.$1, ancestor.$2));
    }
    final name = p.windows.join(canonicalParent, p.windows.basename(target));
    final leaf = _open(
      name,
      FILE_READ_ATTRIBUTES,
      directory == true ? FILE_SHARE_READ | FILE_SHARE_WRITE : _metadataShare,
      directory: directory,
    );
    if (leaf == null) return relative(name);
    try {
      _belowParent(canonicalParent, leaf.path);
      return relative(leaf.path);
    } finally {
      leaf.close();
    }
  }

  (String, String) _nearestParent(String target) {
    var path = p.windows.dirname(target);
    while (true) {
      final found = _pinDirectory(path, create: false);
      if (found != null) return (found, p.windows.relative(target, from: path));
      path = p.windows.dirname(path);
    }
  }

  String? _pinDirectory(String path, {required bool create}) {
    final drive = p.windows.rootPrefix(path);
    var canonical = drive;
    if (path == drive) return drive;
    for (final component in p.windows.split(path.substring(drive.length))) {
      final child = p.windows.join(canonical, component);
      var pinned = _directories[child];
      if (pinned == null) {
        final share = FILE_SHARE_READ | FILE_SHARE_WRITE;
        pinned = _open(child, FILE_READ_ATTRIBUTES, share, directory: true);
        if (pinned == null) {
          if (!create) return null;
          createExportDirectory(child, exclusive: false);
          pinned = _open(child, FILE_READ_ATTRIBUTES, share, directory: true);
          if (pinned == null) throw _unsafe;
        }
        try {
          _belowParent(canonical, pinned.path);
        } catch (_) {
          pinned.close();
          rethrow;
        }
        _directories[child] = pinned;
      }
      canonical = pinned.path;
    }
    return canonical;
  }

  PinnedExportFile? openFile(String gameRelative, {bool guard = true}) {
    final target = absolute(gameRelative);
    final parent = _pinDirectory(p.windows.dirname(target), create: false);
    if (parent == null) return null;
    final name = p.windows.join(parent, p.windows.basename(target));
    final entry = _open(
      name,
      guard ? FILE_GENERIC_READ | DELETE : FILE_GENERIC_READ,
      FILE_SHARE_READ | FILE_SHARE_DELETE,
      directory: false,
    );
    if (entry == null) return null;
    try {
      _belowParent(parent, entry.path);
      return PinnedExportFile._(entry);
    } catch (_) {
      entry.close();
      rethrow;
    }
  }

  String? fileIdentity(String gameRelative) =>
      _identityAt(gameRelative, directory: false);
  String? directoryIdentity(String gameRelative) =>
      _identityAt(gameRelative, directory: true);

  String? _identityAt(String gameRelative, {required bool directory}) {
    final target = absolute(gameRelative);
    final parent = _pinDirectory(p.windows.dirname(target), create: false);
    if (parent == null) return null;
    final name = p.windows.join(parent, p.windows.basename(target));
    final entry = _open(
      name,
      FILE_READ_ATTRIBUTES,
      _metadataShare,
      directory: directory,
    );
    if (entry == null) return null;
    try {
      _belowParent(parent, entry.path);
      return entry.identity;
    } finally {
      entry.close();
    }
  }

  /// The exclusive directory is checked again by handle before backup names
  /// inside it are passed to ReplaceFileW.
  String createBackupDirectory(String gameRelative) {
    final path = absolute(gameRelative);
    final parent = _pinDirectory(p.windows.dirname(path), create: false);
    if (parent == null) throw _unsafe;
    final name = p.windows.join(parent, p.windows.basename(path));
    createExportDirectory(name, exclusive: true);
    final canonical = _pinDirectory(name, create: false);
    if (canonical == null || !sameWindowsDirectory(name, canonical)) {
      throw _unsafe;
    }
    return directoryIdentity(gameRelative) ?? (throw _unsafe);
  }

  void removeBackupDirectory(
    String gameRelative,
    String id, {
    SetFileInformationFunction setInformation = SetFileInformationByHandle,
  }) {
    final path = absolute(gameRelative);
    final parent = _pinDirectory(p.windows.dirname(path), create: false);
    if (parent == null) return;
    final name = p.windows.join(parent, p.windows.basename(path));
    _directories.remove(name)?.close();
    final entry = _open(
      name,
      FILE_READ_ATTRIBUTES | DELETE,
      FILE_SHARE_READ | FILE_SHARE_WRITE,
      directory: true,
    );
    if (entry == null) return;
    try {
      if (entry.identity != id || !sameWindowsDirectory(name, entry.path)) {
        throw _unsafe;
      }
      entry.delete(ignoreNotEmpty: true, setInformation: setInformation);
    } finally {
      entry.close();
    }
  }

  /// Create the file exclusively under an already checked or newly pinned
  /// parent. Verify and flush inside [fill] before closing the staging handle.
  String stage(
    String gameRelative,
    void Function(void Function(Uint8List, int)) fill,
  ) {
    final path = absolute(gameRelative);
    final parent = _pinDirectory(p.windows.dirname(path), create: true)!;
    final name = p.windows.join(parent, p.windows.basename(path));
    final entry = _open(
      name,
      FILE_GENERIC_WRITE | DELETE | FILE_READ_ATTRIBUTES,
      FILE_SHARE_READ,
      directory: false,
      create: true,
    )!;
    try {
      _belowParent(parent, entry.path);
      using((arena) {
        final native = arena<Uint8>(_chunkSize);
        final buffer = native.asTypedList(_chunkSize);
        final written = arena<Uint32>();
        fill((bytes, count) {
          buffer.setRange(0, count, bytes);
          _require(
            WriteFile(entry.handle, native, count, written, null),
            'Write export staging file',
          );
          if (written.value != count) {
            throw const FileSystemException('Short export write');
          }
        });
      });
      _require(FlushFileBuffers(entry.handle), 'Flush export staging file');
      return entry.identity;
    } catch (_) {
      entry.delete();
      rethrow;
    } finally {
      entry.close();
    }
  }

  void close() {
    for (final entry in _directories.values) {
      entry.close();
    }
    _directories.clear();
  }
}

final class PinnedExportFile {
  const PinnedExportFile._(this._entry);
  final _PinnedEntry _entry;
  HANDLE get _handle => _entry.handle;
  String get identity => _entry.identity;
  bool get stableIdentity => _entry.stableIdentity;
  int get byteCount => _entry.length;
  DateTime get modifiedAt =>
      DateTime.fromMicrosecondsSinceEpoch(_entry.modifiedMicros, isUtc: true);

  String? sha256OfFile() {
    if (byteCount > memberLimit) return null;
    final sink = DigestSink();
    final hash = sha256.startChunkedConversion(sink);
    stream((bytes, count) => hash.addSlice(bytes, 0, count, false));
    hash.close();
    return sink.value.toString();
  }

  Uint8List? bytes() {
    if (byteCount > modifiedPreviewByteLimit) return null;
    final bytes = Uint8List(byteCount);
    var offset = 0;
    stream((chunk, count) {
      bytes.setRange(offset, offset + count, chunk);
      offset += count;
    });
    return bytes;
  }

  void stream(void Function(Uint8List, int) consume) => using((arena) {
    _require(
      SetFilePointerEx(_handle, 0, null, FILE_BEGIN),
      'Rewind export file',
    );
    final data = arena<Uint8>(_chunkSize);
    final bytes = data.asTypedList(_chunkSize);
    final read = arena<Uint32>();
    var left = byteCount;
    while (left > 0) {
      final count = math.min(left, _chunkSize);
      _require(ReadFile(_handle, data, count, read, null), 'Read export file');
      if (read.value == 0) throw const FileSystemException('Short export read');
      consume(bytes, read.value);
      left -= read.value;
    }
  });

  void delete({
    SetFileInformationFunction setInformation = SetFileInformationByHandle,
  }) => _entry.delete(setInformation: setInformation);
  void close() => _entry.close();
}

final class _PinnedEntry {
  const _PinnedEntry(
    this.handle,
    this.path,
    this.identity,
    this.stableIdentity,
    this.length,
    this.modifiedMicros,
  );
  final HANDLE handle;
  final String path;
  final String identity;
  final bool stableIdentity;
  final int length;
  final int modifiedMicros;

  /// With [ignoreNotEmpty], a folder that holds something stays. Only then is
  /// a delete without a reason repeated, once. That is for the backup folder:
  /// its handle is already checked and does not share delete access. Never
  /// open the folder again by name, and never list it to guess the reason,
  /// which would hide other failures.
  void delete({
    bool ignoreNotEmpty = false,
    SetFileInformationFunction setInformation = SetFileInformationByHandle,
  }) => using((arena) {
    final disposition = arena<Uint8>()..value = 1;
    Win32Result<bool> mark() => setInformation(
      handle,
      FileDispositionInfo,
      disposition,
      sizeOf<Uint8>(),
    );
    var result = mark();
    if (ignoreNotEmpty && !result.value && result.error == ERROR_SUCCESS) {
      result = mark();
    }
    if (ignoreNotEmpty && result.error == ERROR_DIR_NOT_EMPTY) return;
    _require(result, 'Delete checked export entry');
  });

  void close() => handle.close();
}

final class _FileId extends Struct {
  @Uint64()
  external int volume;
  @Array(16)
  external Array<Uint8> id;
}

_PinnedEntry? _open(
  String path,
  FILE_ACCESS_RIGHTS access,
  FILE_SHARE_MODE share, {
  required bool? directory,
  bool create = false,
}) => using((arena) {
  final opened = CreateFile(
    windowsNativePath(path, arena),
    access,
    share,
    null,
    create ? CREATE_NEW : OPEN_EXISTING,
    FILE_FLAG_OPEN_REPARSE_POINT |
        FILE_FLAG_OPEN_NO_RECALL |
        FILE_FLAG_BACKUP_SEMANTICS,
    null,
  );
  final handle = opened.value;
  if (!handle.isValid) {
    if (!create) {
      final error = opened.error;
      if (error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND) {
        return null;
      }
      // The Win32 binding can lose last-error at a Dart safepoint. Confirm
      // absence without following links; do not treat an unknown failure as
      // permission to create or replace a file.
      if (error == ERROR_SUCCESS && windowsEntryAttributes(path) == null) {
        return null;
      }
    }
    _fail('Open export entry', opened.error);
  }
  try {
    if (GetFileType(handle).value != FILE_TYPE_DISK) throw _unsafe;
    final info = arena<BY_HANDLE_FILE_INFORMATION>();
    _require(
      GetFileInformationByHandle(handle, info),
      'Read export attributes',
    );
    final attrs = FILE_FLAGS_AND_ATTRIBUTES(info.ref.dwFileAttributes);
    if ((directory != null &&
            attrs.has(FILE_ATTRIBUTE_DIRECTORY) != directory) ||
        attrs.has(FILE_ATTRIBUTE_REPARSE_POINT) ||
        attrs.has(FILE_ATTRIBUTE_OFFLINE) ||
        attrs.has(FILE_ATTRIBUTE_RECALL_ON_OPEN) ||
        attrs.has(FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS) ||
        windowsIsCloudPlaceholder(handle, arena)) {
      throw _unsafe;
    }
    final name = arena<Uint16>(_pathCapacity).cast<Utf16>();
    final named = GetFinalPathNameByHandle(
      handle,
      PWSTR(name),
      _pathCapacity,
      FILE_NAME_NORMALIZED,
    );
    if (named.value == 0 || named.value >= _pathCapacity) throw _unsafe;
    final finalPath = name.toDartString(length: named.value);
    if (!finalPath.startsWith(r'\\?\') ||
        finalPath.length < 7 ||
        finalPath[5] != ':') {
      throw _unsafe;
    }
    final id = arena<_FileId>();
    final stable =
        _fileInfo(handle, FileIdInfo, id.cast(), sizeOf<_FileId>()) != 0;
    final identity = stable
        ? '${id.ref.volume}:${[for (var index = 0; index < 16; index++) id.ref.id[index].toRadixString(16).padLeft(2, '0')].join()}'
        : '${info.ref.dwVolumeSerialNumber}:${info.ref.nFileIndexHigh}:${info.ref.nFileIndexLow}';
    final at = info.ref.ftLastWriteTime;
    final micros =
        (((at.dwHighDateTime << 32) | at.dwLowDateTime) - 116444736000000000) ~/
        10;
    return _PinnedEntry(
      handle,
      finalPath.substring(4),
      identity,
      stable,
      (info.ref.nFileSizeHigh << 32) | info.ref.nFileSizeLow,
      micros,
    );
  } catch (_) {
    handle.close();
    rethrow;
  }
});

void _belowParent(String parent, String entry) {
  if (!sameWindowsDirectory(parent, p.windows.dirname(entry))) throw _unsafe;
}

/// An [exclusive] create fails on every failure. A shared one accepts an entry
/// that is already there, but only when Windows says so or gives no reason. The
/// caller must open and check that entry before using it.
void createExportDirectory(
  String name, {
  required bool exclusive,
  Win32Result<bool> Function(PCWSTR, Pointer<SECURITY_ATTRIBUTES>?)
      createDirectory =
      CreateDirectory,
}) => using((arena) {
  final result = createDirectory(windowsNativePath(name, arena), null);
  if (!exclusive && !result.value) {
    if (result.error == ERROR_ALREADY_EXISTS) return;
    if (result.error == ERROR_SUCCESS && windowsEntryAttributes(name) != null) {
      return;
    }
  }
  _require(result, 'Create export folder');
});

void _require(Win32Result<bool> result, String method) {
  if (!result.value) _fail(method, result.error);
}

Never _fail(String method, WIN32_ERROR code) =>
    throw FileSystemException(method, null, OSError(method, code));

final _kernel = DynamicLibrary.open('kernel32.dll');
final _fileInfo = _kernel
    .lookupFunction<
      Int32 Function(Pointer, Int32, Pointer<Void>, Uint32),
      int Function(HANDLE, int, Pointer<Void>, int)
    >('GetFileInformationByHandleEx');

typedef _ReplaceNative = Int32 Function(
  Pointer<Utf16>,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Uint32,
  Pointer<Void>,
  Pointer<Void>,
);
typedef _ReplaceDart = int Function(
  PCWSTR,
  PCWSTR,
  PCWSTR,
  int,
  Pointer<Void>,
  Pointer<Void>,
);
final _ReplaceDart? _replaceFile = _kernel.providesSymbol('ReplaceFileW')
    ? _kernel.lookupFunction<_ReplaceNative, _ReplaceDart>('ReplaceFileW')
    : null;
