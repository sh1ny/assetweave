import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:win32/win32.dart';

import 'errors.dart';
import 'projects.dart' show CreateProjectInput;
import 'windows_library_probe.dart';

enum GameEngine { godot, generic }

typedef GameFolderPreview = ({String path, GameEngine engine, String name});
typedef GameExportRootPreview = ({String relativePath, bool exists});

const defaultGameExportRoot = 'art';
const _maxPath = 32760;
const _maxMarkerBytes = 4 * 1024 * 1024;
const _maxName = CreateProjectInput.maxNameLength;
const _folder = 'gameFolder';
const _export = 'exportRoot';
final _drivePath = RegExp(r'^[A-Za-z]:[\\/]');
final _badComponent = RegExp(
  r'[<>:"|?*\x00-\x1f]|[ .]$|^(?:CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³]) *(?:\.|$)',
  caseSensitive: false,
);
final _control = RegExp(r'[\x00-\x1f\x7f-\x9f]');
final _version = RegExp(r'^config_version\s*=\s*5\s*(?:;.*)?$');
final _nameKey = RegExp(r'^config/name\s*=\s*');
final _quotedName = RegExp(r'^"(?:[^"\\]|\\.)*"');

AssetWeaveError _invalidFolder(String why) =>
    AssetWeaveError.invalidField(_folder, why);
AssetWeaveError _invalidExport(String why) =>
    AssetWeaveError.invalidField(_export, why);
final _unreadableFolder = _invalidFolder(
  'Choose an existing, readable game folder.',
);
final _nonLocal = _invalidFolder(
  'Choose a game folder on a fixed local drive.',
);
final _linkedFolder = _invalidFolder(
  'The selected game folder is a reparse point. Choose a regular folder.',
);
final _unreadableMarker = _invalidFolder(
  'AssetWeave could not read project.godot as a regular file.',
);
final _badExport = _invalidExport(
  'Choose an export folder inside the game folder.',
);
final _unsafeExport = _invalidExport(
  'Choose an export folder without files or reparse points in its path.',
);
final _godotCache = _invalidExport(
  'Choose an export folder outside .godot. Godot can rebuild that folder.',
);

final class GameProjectPaths {
  const GameProjectPaths(
    this._library, {
    this._probe = const Win32LocationProbe(),
  });

  final String _library;
  final WindowsLocationProbe _probe;

  GameFolderPreview inspect(String path) =>
      _inspect(_resolveFolder(path).canonical);

  GameExportRootPreview inspectExportRoot(String path, String exportRoot) =>
      _previewExport(_resolveFolder(path), exportRoot);

  ({GameFolderPreview folder, String exportRoot}) inspectLink(
    String path,
    String exportRoot,
  ) {
    final resolved = _resolveFolder(path);
    return (
      folder: _inspect(resolved.canonical),
      exportRoot: _previewExport(resolved, exportRoot).relativePath,
    );
  }

  String checkSavedGameFolder(String path) {
    final requested = _absolute(path, _folder);
    if (!connected(requested)) {
      throw _invalidFolder(
        'The saved game folder is disconnected or no longer a regular folder.',
      );
    }
    return requested;
  }

  bool connected(String storedPath) {
    if (!_drivePath.hasMatch(storedPath)) return false;
    try {
      final drive = p.windows.rootPrefix(storedPath);
      if (!_probe.isFixed(drive)) return false;
      if (drive == storedPath) return _plainLeaf(storedPath);
      var part = drive;
      for (final name in p.windows.split(storedPath.substring(drive.length))) {
        part = p.windows.join(part, name);
        if (part == storedPath) return _plainLeaf(part);
        final attrs = windowsEntryAttributes(part);
        if (attrs == null || !attrs.has(FILE_ATTRIBUTE_DIRECTORY)) return false;
        if (attrs.has(FILE_ATTRIBUTE_REPARSE_POINT)) {
          final tag = _directoryTag(part);
          // Name-surrogate tags include junctions, mounts, and symlinks.
          // A non-surrogate cloud parent does not redirect an ordinary child.
          if (tag == null || tag & 0x20000000 != 0) return false;
        }
      }
      return false;
    } on FileSystemException {
      return false;
    }
  }

  ({String requested, String canonical}) _resolveFolder(String path) {
    final requested = _absolute(path, _folder);
    final drive = p.windows.rootPrefix(requested);
    if (!_probe.isFixed(drive)) throw _nonLocal;
    try {
      final attributes = windowsEntryAttributes(requested);
      if (attributes?.has(FILE_ATTRIBUTE_REPARSE_POINT) ?? false) {
        throw _linkedFolder;
      }
      final tag = _directoryTag(requested);
      if (tag == null) throw _unreadableFolder;
      if (tag != 0) throw _linkedFolder;
      final resolved = _probe.resolveDirectory(requested);
      if (resolved == null) throw _unreadableFolder;
      final canonical = _absolute(_stripExtendedDrive(resolved), _folder);
      final volume = _probe.volumeRoot(canonical);
      if (volume == null) throw _unreadableFolder;
      if (!_drivePath.hasMatch(_stripExtendedDrive(volume)) ||
          !_probe.isFixed(volume)) {
        throw _nonLocal;
      }
      if (windowsDirectoryContains(_library, canonical) ||
          windowsDirectoryContains(canonical, _library)) {
        throw _invalidFolder(
          'Choose a game folder that does not contain or sit inside the AssetWeave library.',
        );
      }
      return (requested: requested, canonical: canonical);
    } on FileSystemException {
      throw _unreadableFolder;
    }
  }

  GameExportRootPreview _previewExport(
    ({String requested, String canonical}) folder,
    String input,
  ) {
    final absolute = p.windows.isAbsolute(input);
    final String relative;
    if (absolute) {
      final selected = _absolute(input, _export);
      relative =
          _below(folder.canonical, selected) ??
          _below(folder.requested, selected) ??
          (throw _badExport);
    } else {
      if (input.isEmpty || input.length > _maxPath) throw _badExport;
      relative = input;
    }
    final names = _components(relative, _export);
    if (names.isEmpty ||
        p.windows.joinAll([folder.canonical, ...names]).length > _maxPath) {
      throw _badExport;
    }
    if (names.any((name) => name.toLowerCase() == '.godot')) throw _godotCache;
    var existing = folder.canonical;
    var count = 0;
    try {
      for (final name in names) {
        final step = p.windows.join(existing, name);
        if (!windowsContentDirectoryExists(step)) break;
        if (_directoryTag(step) != 0) throw _unsafeExport;
        existing = step;
        count++;
      }
      if (count != 0) {
        final resolved = _probe.resolveDirectory(existing);
        if (resolved == null) throw _unsafeExport;
        final canonical = _absolute(_stripExtendedDrive(resolved), _export);
        final within = _below(folder.canonical, canonical);
        if (within == null) throw _badExport;
        if (p.windows
            .split(within)
            .any((name) => name.toLowerCase() == '.godot')) {
          throw _godotCache;
        }
      }
      return (relativePath: names.join('/'), exists: count == names.length);
    } on FileSystemException {
      throw _unsafeExport;
    }
  }
}

String _absolute(String value, String field) {
  if (!_drivePath.hasMatch(value) || value.length > _maxPath) {
    if (field == _folder) throw _nonLocal;
    throw _badExport;
  }
  _components(value.substring(3), field);
  return p.windows.normalize(value);
}

List<String> _components(String value, String field) {
  final names = p.windows.split(value);
  for (final name in names) {
    if (_badComponent.hasMatch(name) ||
        name.contains(r'\') ||
        name.contains('/')) {
      throw AssetWeaveError.invalidField(
        field,
        'Use folder names without traversal or reserved Windows characters.',
      );
    }
  }
  return names;
}

String _stripExtendedDrive(String value) =>
    value.startsWith(r'\\?\') ? value.substring(4) : value;

String? _below(String root, String path) =>
    path.length > root.length && windowsDirectoryContains(root, path)
    ? path.substring(root.length + (root.endsWith(r'\') ? 0 : 1))
    : null;

bool _plainLeaf(String path) {
  final attrs = windowsEntryAttributes(path);
  return attrs != null &&
      attrs.has(FILE_ATTRIBUTE_DIRECTORY) &&
      !attrs.has(FILE_ATTRIBUTE_REPARSE_POINT) &&
      _directoryTag(path) == 0;
}

/// Query the named entry without requesting its contents or following a link.
int? _directoryTag(String path) => using((arena) {
  final result = CreateFile(
    windowsNativePath(path, arena),
    FILE_READ_ATTRIBUTES,
    FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
    null,
    OPEN_EXISTING,
    FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT,
    null,
  );
  final handle = result.value;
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
    return _isCloudPlaceholder(handle, arena) ? 0x9000001a : 0;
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

bool _isCloudPlaceholder(HANDLE handle, Arena arena) {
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

GameFolderPreview _inspect(String folder) {
  final fallback = _folderName(folder);
  final marker = _readMarker(p.windows.join(folder, 'project.godot'));
  if (marker == null) {
    return (path: folder, engine: GameEngine.generic, name: fallback);
  }
  var header = true;
  var application = false;
  var godot4 = false;
  for (final source in LineSplitter.split(marker)) {
    final line = source.trim();
    if (line.startsWith('[')) {
      header = false;
      application = line == '[application]';
    } else if (header && _version.hasMatch(line)) {
      godot4 = true;
    } else if (godot4 && application) {
      if (_nameKey.matchAsPrefix(line) case final match?) {
        return (
          path: folder,
          engine: GameEngine.godot,
          name: _godotName(line.substring(match.end)) ?? fallback,
        );
      }
    }
  }
  return (
    path: folder,
    engine: godot4 ? GameEngine.godot : GameEngine.generic,
    name: fallback,
  );
}

String? _readMarker(String path) => using((arena) {
  final opened = CreateFile(
    windowsNativePath(path, arena),
    GENERIC_READ,
    FILE_SHARE_READ,
    null,
    OPEN_EXISTING,
    FILE_FLAG_OPEN_REPARSE_POINT,
    null,
  );
  final handle = opened.value;
  if (!handle.isValid) {
    if (opened.error == ERROR_FILE_NOT_FOUND) return null;
    if (opened.error == ERROR_SHARING_VIOLATION) {
      throw _invalidFolder(
        'project.godot is in use. Try again when the file is closed.',
      );
    }
    throw _unreadableMarker;
  }
  try {
    final info = arena<BY_HANDLE_FILE_INFORMATION>();
    if (GetFileType(handle).value != FILE_TYPE_DISK ||
        !GetFileInformationByHandle(handle, info).value ||
        info.ref.dwFileAttributes &
                (FILE_ATTRIBUTE_DIRECTORY |
                    FILE_ATTRIBUTE_REPARSE_POINT |
                    FILE_ATTRIBUTE_OFFLINE |
                    FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS |
                    FILE_ATTRIBUTE_RECALL_ON_OPEN) !=
            0 ||
        _isCloudPlaceholder(handle, arena)) {
      throw _unreadableMarker;
    }
    final size = (info.ref.nFileSizeHigh << 32) | info.ref.nFileSizeLow;
    if (size > _maxMarkerBytes) {
      throw _invalidFolder('project.godot is larger than 4 MiB.');
    }
    if (size == 0) return '';
    final bytes = arena<Uint8>(size);
    final count = arena<Uint32>();
    if (!ReadFile(handle, bytes, size, count, null).value ||
        count.value != size) {
      throw _unreadableMarker;
    }
    try {
      return utf8.decode(bytes.asTypedList(size));
    } on FormatException {
      throw _unreadableMarker;
    }
  } finally {
    handle.close();
  }
});

String? _godotName(String raw) {
  // An escaped UTF-16 code unit needs at most six JSON characters.
  const maxLiteral = 6 * _maxName + 2;
  final prefix = raw.length <= maxLiteral ? raw : raw.substring(0, maxLiteral);
  final match = _quotedName.matchAsPrefix(prefix);
  if (match == null) return null;
  final rest = raw.substring(match.end).trimLeft();
  if (rest.isNotEmpty && !rest.startsWith(';')) return null;
  try {
    final name = jsonDecode(match[0]!) as String;
    final trimmed = name.trim();
    return !_control.hasMatch(name) &&
            trimmed.isNotEmpty &&
            trimmed.length <= _maxName
        ? trimmed
        : null;
  } on FormatException {
    return null;
  }
}

String _folderName(String path) {
  final name = p.windows.basename(path).replaceAll(_control, '').trim();
  if (name.isEmpty) return 'Game folder';
  if (name.length <= _maxName) return name;
  final last = name.codeUnitAt(_maxName - 1);
  return name.substring(
    0,
    last >= 0xd800 && last <= 0xdbff ? _maxName - 1 : _maxName,
  );
}
