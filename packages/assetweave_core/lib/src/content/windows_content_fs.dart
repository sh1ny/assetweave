import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import '../windows_library_probe.dart';

const _chunkSize = 64 * 1024;

void createContentDirectory(String path, {bool exclusive = true}) =>
    using((arena) {
      final result = CreateDirectory(windowsNativePath(path, arena), null);
      if (result.value) return;
      if (!exclusive &&
          result.error == ERROR_ALREADY_EXISTS &&
          windowsContentDirectoryExists(path)) {
        return;
      }
      _fail('CreateDirectory', path, result.error);
    });

void removeContentDirectory(String path) => using((arena) {
  _require(
    RemoveDirectory(windowsNativePath(path, arena)),
    'RemoveDirectory',
    path,
  );
});

void deleteContentFile(String path) => using((arena) {
  _require(DeleteFile(windowsNativePath(path, arena)), 'DeleteFile', path);
});

void moveContentDirectory(String from, String to) => using((arena) {
  _require(
    MoveFileEx(
      windowsNativePath(from, arena),
      windowsNativePath(to, arena),
      const MOVE_FILE_FLAGS(0),
    ),
    'MoveFileEx',
    from,
  );
});

void flushContentDirectory(String path) => using((arena) {
  final opened = CreateFile(
    windowsNativePath(path, arena),
    GENERIC_WRITE,
    FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
    null,
    OPEN_EXISTING,
    FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT,
    null,
  );
  final handle = _handle(opened, path);
  try {
    final info = _information(handle, arena, path);
    final attributes = FILE_FLAGS_AND_ATTRIBUTES(info.dwFileAttributes);
    if (!attributes.has(FILE_ATTRIBUTE_DIRECTORY) ||
        attributes.has(FILE_ATTRIBUTE_REPARSE_POINT)) {
      throw FileSystemException('Not a plain directory', path);
    }
    _require(FlushFileBuffers(handle), 'FlushFileBuffers', path);
  } finally {
    CloseHandle(handle);
  }
});

T readContentFile<T>(
  String path,
  T Function(int length, void Function(void Function(Uint8List, int)) read) use,
) => using((arena) {
  final handle = _handle(
    CreateFile(
      windowsNativePath(path, arena),
      GENERIC_READ,
      FILE_SHARE_READ,
      null,
      OPEN_EXISTING,
      FILE_FLAG_OPEN_REPARSE_POINT,
      null,
    ),
    path,
  );
  try {
    final info = _information(handle, arena, path);
    if (info.dwFileAttributes &
                (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT) !=
            0 ||
        info.nNumberOfLinks != 1 ||
        GetFileType(handle).value != FILE_TYPE_DISK) {
      throw FileSystemException('Not a regular single-link file', path);
    }
    final length = (info.nFileSizeHigh << 32) | info.nFileSizeLow;
    return use(length, (consume) {
      final capacity = math.min(length + 1, _chunkSize);
      final native = arena<Uint8>(capacity);
      final buffer = native.asTypedList(capacity);
      final count = arena<Uint32>();
      var remaining = length;
      while (remaining > 0) {
        _require(
          ReadFile(handle, native, math.min(remaining, capacity), count, null),
          'ReadFile',
          path,
        );
        if (count.value == 0) {
          throw FileSystemException('Content became shorter', path);
        }
        consume(buffer, count.value);
        remaining -= count.value;
      }
      _require(ReadFile(handle, native, 1, count, null), 'ReadFile', path);
      if (count.value != 0) {
        throw FileSystemException('Content became longer', path);
      }
    });
  } finally {
    CloseHandle(handle);
  }
});

T writeNewContentFile<T>(
  String path,
  T Function(Uint8List buffer, void Function(int count) write) fill,
) => using((arena) {
  final handle = _handle(
    CreateFile(
      windowsNativePath(path, arena),
      GENERIC_WRITE,
      const FILE_SHARE_MODE(0),
      null,
      CREATE_NEW,
      FILE_FLAG_OPEN_REPARSE_POINT,
      null,
    ),
    path,
  );
  try {
    final native = arena<Uint8>(_chunkSize);
    final written = arena<Uint32>();
    final result = fill(native.asTypedList(_chunkSize), (count) {
      var offset = 0;
      while (offset < count) {
        _require(
          WriteFile(handle, native + offset, count - offset, written, null),
          'WriteFile',
          path,
        );
        if (written.value == 0) {
          throw FileSystemException('Incomplete write', path);
        }
        offset += written.value;
      }
    });
    _require(FlushFileBuffers(handle), 'FlushFileBuffers', path);
    return result;
  } finally {
    CloseHandle(handle);
  }
});

BY_HANDLE_FILE_INFORMATION _information(
  HANDLE handle,
  Arena arena,
  String path,
) {
  final info = arena<BY_HANDLE_FILE_INFORMATION>();
  _require(
    GetFileInformationByHandle(handle, info),
    'GetFileInformationByHandle',
    path,
  );
  return info.ref;
}

HANDLE _handle(Win32Result<HANDLE> result, String path) {
  if (result.value == INVALID_HANDLE_VALUE) {
    _fail('CreateFile', path, result.error);
  }
  return result.value;
}

void _require(Win32Result<bool> result, String action, String path) {
  if (!result.value) _fail(action, path, result.error);
}

Never _fail(String action, String path, WIN32_ERROR code) =>
    throw FileSystemException('$action failed', path, OSError(action, code));
