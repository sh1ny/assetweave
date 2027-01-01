import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import 'windows_library_probe.dart';

/// Count file lengths, including hidden files and unfinished work. A scan is
/// advisory, not a catalog snapshot. Never return a partial total.
Future<int?> countLibraryBytes(String path) => Isolate.run(() async {
  var total = 0;
  Future<bool> visit(String directory, int depth) async {
    if (depth > 64 || !windowsContentDirectoryExists(directory)) return false;
    await for (final entry in Directory(directory).list(followLinks: false)) {
      if (entry is Link) continue;
      final length = using((arena) {
        final data = arena<WIN32_FILE_ATTRIBUTE_DATA>();
        if (!GetFileAttributesEx(
          windowsNativePath(entry.path, arena),
          GetFileExInfoStandard,
          data,
        ).value) {
          return null;
        }
        final info = data.ref;
        if (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT != 0) return 0;
        if (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY != 0) return -1;
        return (info.nFileSizeHigh << 32) | info.nFileSizeLow;
      });
      if (length == null) return false;
      if (length == -1) {
        if (!await visit(entry.path, depth + 1)) return false;
      } else {
        total += length;
      }
    }
    return true;
  }

  try {
    return localWindowsDirectory(path) != null && await visit(path, 0)
        ? total
        : null;
  } on FileSystemException {
    return null;
  }
}, debugName: 'AssetWeave library size');

Future<int?> readLibrarySpace(String path) => Isolate.run(
  () => libraryFreeBytes(path),
  debugName: 'AssetWeave free space',
);
