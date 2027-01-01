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
      if (!exclusive && windowsContentDirectoryExists(path)) {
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

typedef ContentFileId = (int, int, int);
ContentFileId _id(BY_HANDLE_FILE_INFORMATION info) =>
    (info.dwVolumeSerialNumber, info.nFileIndexHigh, info.nFileIndexLow);

void requireOwnedFile(String path, ContentFileId expected) =>
    _readContent<void>(path, (_, _) {}, expected: expected);

T readContentFile<T>(
  String path,
  T Function(int length, void Function(void Function(Uint8List, int)) read)
  use, {
  CreateFileFunction createFile = CreateFile,
}) => _readContent(path, use, createFile: createFile);

Uint8List readContentPrefix(String path, int expectedLength, int count) =>
    _readContent(path, (length, read) {
      if (length != expectedLength) {
        throw FileSystemException('Content size changed', path);
      }
      final prefix = Uint8List(math.min(length, count));
      var offset = 0;
      read((bytes, size) {
        prefix.setRange(offset, offset + size, bytes);
        offset += size;
      });
      return prefix;
    }, prefixLength: count);

T _readContent<T>(
  String path,
  T Function(int length, void Function(void Function(Uint8List, int)) read)
  use, {
  int? prefixLength,
  ContentFileId? expected,
  CreateFileFunction createFile = CreateFile,
}) => using((arena) {
  final handle = _handle(
    openWithReason(
      () => createFile(
        windowsNativePath(path, arena),
        GENERIC_READ,
        FILE_SHARE_READ,
        null,
        OPEN_EXISTING,
        FILE_FLAG_OPEN_REPARSE_POINT,
        null,
      ),
    ),
    path,
  );
  try {
    final info = _information(handle, arena, path);
    if (info.dwFileAttributes &
                (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT) !=
            0 ||
        info.nNumberOfLinks != 1 ||
        (expected != null &&
            (_id(info) != expected ||
                (expected.$2 == 0 && expected.$3 == 0))) ||
        GetFileType(handle).value != FILE_TYPE_DISK) {
      throw FileSystemException('Not a regular single-link file', path);
    }
    final length = (info.nFileSizeHigh << 32) | info.nFileSizeLow;
    return use(length, (consume) {
      final toRead = prefixLength == null
          ? length
          : math.min(prefixLength, length);
      final capacity = math.min(toRead + 1, _chunkSize);
      final native = arena<Uint8>(capacity);
      final buffer = native.asTypedList(capacity);
      final count = arena<Uint32>();
      var remaining = toRead;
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
      if (prefixLength != null) return;
      _require(ReadFile(handle, native, 1, count, null), 'ReadFile', path);
      if (count.value != 0) {
        throw FileSystemException('Content became longer', path);
      }
    });
  } finally {
    CloseHandle(handle);
  }
});

void writeNewContentFile(
  String path,
  Uint8List bytes, {
  required void Function(ContentFileId) created,
  void Function(String)? beforeFlush,
}) => using((arena) {
  final file = _NewContentFile(path, arena);
  try {
    created(_id(_information(file._file, arena, path)));
    file.write(bytes);
    beforeFlush?.call(path);
    file.flush();
  } finally {
    file.close();
  }
});

/// The caller pins the private directory through publication. Never remove an
/// existing entry if exclusive creation failed.
void writeNewOriginal(
  String path,
  void Function(void Function(Uint8List, int)) fill,
) => using((arena) {
  final file = _NewContentFile(path, arena);
  var ready = false;
  try {
    fill(file.write);
    file.flush();
    ready = true;
  } finally {
    file.close();
    if (!ready) {
      DeleteFile(windowsNativePath(path, arena));
    }
  }
});

// ffi 2.2.0's using retains the arena until the returned Future completes,
// after the copy and the handle close have both finished.
Future<T> writeNewContentStream<T>(
  String path,
  Future<T> Function(void Function(List<int>)) fill, {
  required void Function(ContentFileId) created,
  void Function(String)? beforeFlush,
}) => using((arena) async {
  final file = _NewContentFile(path, arena);
  try {
    created(_id(_information(file._file, arena, path)));
    final result = await fill(file.write);
    beforeFlush?.call(path);
    file.flush();
    return result;
  } finally {
    file.close();
  }
});

final class _NewContentFile {
  _NewContentFile(this.path, Arena arena)
    : _native = arena<Uint8>(_chunkSize),
      _written = arena<Uint32>(),
      _file = _handle(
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

  final String path;
  final Pointer<Uint8> _native;
  final Pointer<Uint32> _written;
  final HANDLE _file;
  late final Uint8List _buffer = _native.asTypedList(_chunkSize);

  void write(List<int> bytes, [int? length]) {
    final end = length ?? bytes.length;
    for (var start = 0; start < end;) {
      final count = math.min(end - start, _buffer.length);
      _buffer.setRange(0, count, bytes, start);
      var offset = 0;
      while (offset < count) {
        _require(
          WriteFile(_file, _native + offset, count - offset, _written, null),
          'WriteFile',
          path,
        );
        if (_written.value == 0) {
          throw FileSystemException('Incomplete write', path);
        }
        offset += _written.value;
      }
      start += count;
    }
  }

  void flush() => _require(FlushFileBuffers(_file), 'FlushFileBuffers', path);

  void close() => CloseHandle(_file);
}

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
