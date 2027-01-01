import 'dart:ffi';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:win32/win32.dart';

import '../core_host.dart' show CoreHostLost;

const _channel = MethodChannel('assetweave/capture');
typedef OriginalFileIdentity = ({int volume, int high, int low});
typedef ChooseOriginal = Future<OriginalDestination?> Function(
  String name,
  bool sequence,
);

final class OriginalDestination {
  const OriginalDestination(this.path, {this.overwrite});
  final String path;
  final OriginalFileIdentity? overwrite;
}

final class OriginalSaveError implements Exception {
  const OriginalSaveError(
    this.message, {
    this.completed = 0,
    this.damaged = false,
  });
  final String message;
  final int completed;
  final bool damaged;
}

Future<OriginalDestination?> pickOriginalDestination(
  String name,
  bool sequence,
) async {
  final reply = await _channel.invokeMapMethod<String, Object?>(
    'saveOriginal',
    {'name': _usableName(name) ? name : 'Artwork', 'sequence': sequence},
  );
  if (reply == null) return null;
  return OriginalDestination(
    reply['path']! as String,
    overwrite: switch (reply) {
      {
        'volume': final int volume,
        'high': final int high,
        'low': final int low,
      } =>
        (volume: volume, high: high, low: low),
      _ => null,
    },
  );
}

Future<int?> saveOriginalFiles({
  required String libraryPath,
  required ArtifactRecord artwork,
  required ChooseOriginal choose,
  required Future<ArtifactRecord> Function() verify,
  required Future<void> Function(ContentMember, String) stage,
}) async {
  final sequence = artwork.members.length > 1;
  var completed = 0;
  try {
    final picked = await choose(artwork.members.first.sourceName, sequence);
    if (picked == null) return null;
    final rawParent = sequence
        ? picked.path
        : path.windows.dirname(picked.path);
    final names = sequence
        ? [for (final member in artwork.members) member.sourceName]
        : [path.windows.basename(picked.path)];
    for (final (index, name) in names.indexed) {
      if (!_usableName(name)) {
        throw const OriginalSaveError(
          "A captured name can’t be used as a Windows filename. No files were saved.",
        );
      }
      if (names.take(index).any((other) => _sameName(name, other))) {
        throw const OriginalSaveError(
          'Some captured names refer to the same Windows filename. No files were saved.',
        );
      }
    }
    final destination = _directoryHandle(rawParent);
    try {
      final library = _directoryHandle(libraryPath);
      try {
        if (_isWithin(
          _finalPath(library, VOLUME_NAME_GUID),
          _finalPath(destination, VOLUME_NAME_GUID),
        )) {
          throw const OriginalSaveError(
            'Choose a destination outside the AssetWeave library.',
          );
        }
      } finally {
        CloseHandle(library);
      }
      final parent = _finalPath(destination, VOLUME_NAME_DOS);
      final targets = [
        for (final name in names) path.windows.join(parent, name),
      ];
      for (final target in targets) {
        final entry = _lookup(target);
        if (!_approved(entry, sequence ? null : picked.overwrite)) {
          throw OriginalSaveError(
            sequence
                ? 'A file already uses one of these names. Choose another folder. No files were saved.'
                : 'The destination changed. Choose it again to confirm replacing it.',
          );
        }
      }
      final saved = await verify();
      for (final (index, member) in saved.members.indexed) {
        final target = targets[index];
        final folder = await Directory(parent)
            .createTemp('.assetweave-original-');
        HANDLE? pin;
        File? temporary;
        try {
          pin = _directoryHandle(folder.path, private: true);
          final directory = _finalPath(pin, VOLUME_NAME_DOS);
          if (!_sameName(path.windows.dirname(directory), parent)) {
            throw _destinationError;
          }
          await stage(member, directory);
          temporary = File(path.windows.join(directory, 'original'));
          final expected = sequence ? null : picked.overwrite;
          if (!_approved(_lookup(target), expected)) throw _destinationError;
          final promoted = using(
            (arena) => MoveFileEx(
              _native(temporary!.path, arena),
              _native(target, arena),
              expected == null
                  ? MOVEFILE_WRITE_THROUGH
                  : MOVEFILE_WRITE_THROUGH | MOVEFILE_REPLACE_EXISTING,
            ).value,
          );
          if (!promoted) throw _destinationError;
          temporary = null;
          completed++;
        } finally {
          try {
            try {
              await temporary?.delete();
            } finally {
              if (pin != null) CloseHandle(pin);
              await folder.delete();
            }
          } on FileSystemException {
            // Leave unexpected entries alone.
          }
        }
      }
      return completed;
    } finally {
      CloseHandle(destination);
    }
  } on OriginalSaveError catch (error) {
    if (completed != 0) {
      throw OriginalSaveError(
        'The save was interrupted.',
        damaged: error.damaged,
        completed: completed,
      );
    }
    rethrow;
  } on AssetWeaveError catch (error) {
    throw OriginalSaveError(
      error.code == AssetWeaveErrorCode.contentUnavailable
          ? 'The stored copy of this artwork is damaged.'
          : error.message,
      damaged: error.code == AssetWeaveErrorCode.contentUnavailable,
      completed: completed,
    );
  } on CoreHostLost {
    rethrow;
  } on Exception {
    throw OriginalSaveError(
      'Couldn’t save the original. Check the destination and try again.',
      completed: completed,
    );
  }
}

const _destinationError = OriginalSaveError(
  'Couldn’t use the destination. Check it and try again.',
);
final _invalid = RegExp(r'[<>:"/\\|?*\x00-\x1f]');
final _device = RegExp(
  r'^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|(?:COM|LPT)[1-9¹²³])$',
  caseSensitive: false,
);
bool _usableName(String name) =>
    name.isNotEmpty &&
    name.length <= 255 &&
    !name.endsWith('.') &&
    !name.endsWith(' ') &&
    !_invalid.hasMatch(name) &&
    !_device.hasMatch(name.split('.').first.trimRight());

final _shares = FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE;

PCWSTR _native(String name, Arena arena) {
  final value = name.replaceAll('/', r'\');
  final native = value.startsWith('\\\\?\\')
      ? value
      : value.startsWith('\\\\')
      ? '\\\\?\\UNC\\${value.substring(2)}'
      : '\\\\?\\$value';
  return PCWSTR(native.toNativeUtf16(allocator: arena));
}

HANDLE _directoryHandle(String name, {bool private = false}) => using((arena) {
  final handle = CreateFile(
    _native(name, arena),
    FILE_READ_ATTRIBUTES,
    FILE_SHARE_READ | FILE_SHARE_WRITE,
    null,
    OPEN_EXISTING,
    private
        ? FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT
        : FILE_FLAG_BACKUP_SEMANTICS,
    null,
  ).value;
  if (handle == INVALID_HANDLE_VALUE) throw _destinationError;
  final info = arena<BY_HANDLE_FILE_INFORMATION>();
  if (GetFileInformationByHandle(handle, info).value &&
      info.ref.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY != 0 &&
      (!private ||
          info.ref.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT == 0)) {
    return handle;
  }
  CloseHandle(handle);
  throw _destinationError;
});

String _finalPath(HANDLE handle, GETFINALPATHNAMEBYHANDLE_FLAGS mode) =>
    using((arena) {
      final needed = GetFinalPathNameByHandle(
        handle,
        PWSTR(nullptr),
        0,
        mode,
      ).value;
      if (needed <= 0) throw _destinationError;
      final native = arena<Uint16>(needed).cast<Utf16>();
      final size = GetFinalPathNameByHandle(
        handle,
        PWSTR(native),
        needed,
        mode,
      ).value;
      if (size <= 0 || size >= needed) throw _destinationError;
      return native.toDartString(length: size);
    });

bool _isWithin(String root, String candidate) =>
    candidate.length >= root.length &&
    (root.length == candidate.length ||
        root.endsWith(r'\') ||
        candidate.codeUnitAt(root.length) == 0x5c) &&
    _sameName(root, candidate.substring(0, root.length));

bool _sameName(String a, String b) =>
    a.length == b.length &&
    (a == b ||
        using(
          (arena) =>
              _compare(
                a.toNativeUtf16(allocator: arena),
                a.length,
                b.toNativeUtf16(allocator: arena),
                b.length,
                1,
              ) ==
              2,
        ));

final _compare = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<
      Int32 Function(Pointer<Utf16>, Int32, Pointer<Utf16>, Int32, Int32),
      int Function(Pointer<Utf16>, int, Pointer<Utf16>, int, int)
    >('CompareStringOrdinal', isLeaf: true);

bool _approved(
  (bool, OriginalFileIdentity?) entry,
  OriginalFileIdentity? expected,
) => expected == null ? !entry.$1 : entry.$2 == expected;

OriginalFileIdentity? originalFileIdentity(
  String target, {
  CreateFileFunction createFile = CreateFile,
}) => _lookup(target, createFile: createFile).$2;

(bool, OriginalFileIdentity?) _lookup(
  String target, {
  CreateFileFunction createFile = CreateFile,
}) => using((arena) {
  final found = openWithReason(
    () => createFile(
      _native(target, arena),
      FILE_READ_ATTRIBUTES,
      _shares,
      null,
      OPEN_EXISTING,
      FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT,
      null,
    ),
  );
  final handle = found.value;
  if (handle == INVALID_HANDLE_VALUE) {
    if (found.error == ERROR_FILE_NOT_FOUND ||
        found.error == ERROR_PATH_NOT_FOUND) {
      return (false, null);
    }
    throw _destinationError;
  }
  try {
    final native = arena<BY_HANDLE_FILE_INFORMATION>();
    if (!GetFileInformationByHandle(handle, native).value) {
      throw _destinationError;
    }
    final info = native.ref;
    if (info.dwFileAttributes &
                (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT) !=
            0 ||
        GetFileType(handle).value != FILE_TYPE_DISK) {
      return (true, null);
    }
    return (
      true,
      (
        volume: info.dwVolumeSerialNumber,
        high: info.nFileIndexHigh,
        low: info.nFileIndexLow,
      ),
    );
  } finally {
    CloseHandle(handle);
  }
});
