import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'package:win32/win32.dart';

import '../windows_library_probe.dart';

const _maxBytes = 4 * 1024 * 1024;
const _stagingPrefix = '.assetweave-';
const _stagingSuffix = '.tmp';
const stagingIgnoreRule = '$_stagingPrefix*$_stagingSuffix';

abstract interface class ConfigDocument {
  Map<String, Object?>? get entry;
  String register(Map<String, Object?> entry);
  String repair(String command);
}

final class ConfigFailure implements Exception {
  const ConfigFailure(this.reason);

  final String reason;
}

const invalidConfig = ConfigFailure(
  'The agent config is invalid or ambiguous.',
);
const _unsafePath = ConfigFailure(
  'The config location is not a plain file or directory.',
);
const _changed = ConfigFailure('The file changed during the edit. Try again.');
const _oversize = ConfigFailure('The file exceeds the 4 MiB limit.');

enum ConfigPublishPhase { beforeRecheck, afterRecheck }

typedef ConfigPublishHook = Future<void> Function(String, ConfigPublishPhase);

bool absoluteConfigPath(String path) =>
    p.isAbsolute(path) && !p.isRootRelative(path) && !path.contains('\u0000');

bool sameLaunchPath(String a, String b) {
  if (!Platform.isWindows) return a == b;
  String spelling(String path) {
    final slash = path.replaceAll('/', r'\');
    var end = slash.length;
    final root = p.rootPrefix(slash).length;
    while (end > root && slash.codeUnitAt(end - 1) == 0x5c) {
      end--;
    }
    return end == slash.length ? slash : slash.substring(0, end);
  }

  return sameWindowsDirectory(spelling(a), spelling(b));
}

String lineEnding(String text) {
  final first = text.indexOf('\n');
  return first > 0 && text.codeUnitAt(first - 1) == 0x0d ? '\r\n' : '\n';
}

final class ConfigSnapshot {
  ConfigSnapshot(this.bytes) : text = bytes == null ? null : utf8.decode(bytes);

  final Uint8List? bytes;
  final String? text;

  bool get _hasBom {
    final source = bytes;
    return source != null &&
        source.length >= 3 &&
        source[0] == 0xef &&
        source[1] == 0xbb &&
        source[2] == 0xbf;
  }

  Uint8List encode(String value) {
    final result = utf8.encode(_hasBom ? '\uFEFF$value' : value);
    if (result.length > _maxBytes) throw _oversize;
    return result;
  }
}

final class ConfigFile {
  ConfigFile.project(String project, String relative)
    : root = p.normalize(project),
      path = p.join(p.normalize(project), p.joinAll(relative.split('/')));

  ConfigFile.user(String absolute)
    : path = _userPath(absolute),
      root = p.rootPrefix(p.normalize(absolute));

  final String root;
  final String path;

  static String _userPath(String value) {
    if (!absoluteConfigPath(value)) {
      throw const ConfigFailure('The user config path must be absolute.');
    }
    return p.normalize(value);
  }

  Future<ConfigSnapshot> read() async => ConfigSnapshot(await _readBytes());

  Future<Uint8List?> _readBytes() async {
    if (!await _checkParents(create: false) || !_checkFile()) return null;
    final input = await File(path).open();
    try {
      final length = await input.length();
      if (length > _maxBytes) throw _oversize;
      final bytes = await input.read(length);
      if (bytes.length != length || await input.readByte() != -1) {
        throw _changed;
      }
      return bytes;
    } finally {
      await input.close();
    }
  }

  bool _checkFile() => switch (_kind(path)) {
    FileSystemEntityType.file => true,
    FileSystemEntityType.notFound => false,
    _ => throw _unsafePath,
  };

  Future<bool> _checkParents({required bool create}) async {
    if (_kind(root) != FileSystemEntityType.directory) throw _unsafePath;
    final parent = p.dirname(path);
    if (parent == root) return true;
    if (!p.isWithin(root, parent)) throw _unsafePath;
    var step = root;
    for (final name in p.split(p.relative(parent, from: root))) {
      step = p.join(step, name);
      final kind = _kind(step);
      if (kind == FileSystemEntityType.notFound) {
        if (!create) return false;
        await Directory(step).create();
        if (_kind(step) != FileSystemEntityType.directory) throw _unsafePath;
      } else if (kind != FileSystemEntityType.directory) {
        throw _unsafePath;
      }
    }
    return true;
  }

  Future<void> publish(
    ConfigSnapshot before,
    Uint8List output,
    ConfigPublishHook? hook,
  ) async {
    await _checkParents(create: true);
    final staged = File(
      p.join(
        p.dirname(path),
        '$_stagingPrefix${const Uuid().v4()}$_stagingSuffix',
      ),
    );
    await staged.create(exclusive: true);
    var published = false;
    try {
      await staged.writeAsBytes(output, flush: true);
      if (hook != null) await hook(path, ConfigPublishPhase.beforeRecheck);
      if (!_sameBytes(before.bytes, await _readBytes())) throw _changed;
      if (hook != null) await hook(path, ConfigPublishPhase.afterRecheck);
      await _publish(staged, path, replace: before.bytes != null);
      published = true;
    } finally {
      if (!published) await staged.delete();
    }
  }
}

FileSystemEntityType _kind(String path) {
  if (!Platform.isWindows) {
    return FileSystemEntity.typeSync(path, followLinks: false);
  }
  final attributes = windowsEntryAttributes(_windowsPath(path));
  if (attributes == null) return FileSystemEntityType.notFound;
  if (attributes.has(FILE_ATTRIBUTE_REPARSE_POINT)) {
    return FileSystemEntityType.link;
  }
  if (attributes.has(FILE_ATTRIBUTE_DEVICE)) return FileSystemEntityType.pipe;
  return attributes.has(FILE_ATTRIBUTE_DIRECTORY)
      ? FileSystemEntityType.directory
      : FileSystemEntityType.file;
}

String _windowsPath(String path) =>
    path.startsWith(r'\\') ? r'UNC\' + path.substring(2) : path;

Future<void> _publish(
  File staged,
  String target, {
  required bool replace,
}) async {
  if (Platform.isWindows) {
    final result = using(
      (arena) => MoveFileEx(
        windowsNativePath(_windowsPath(staged.path), arena),
        windowsNativePath(_windowsPath(target), arena),
        replace ? MOVEFILE_REPLACE_EXISTING : const MOVE_FILE_FLAGS(0),
      ),
    );
    if (result.value) return;
    if (!replace &&
        (result.error == ERROR_FILE_EXISTS ||
            result.error == ERROR_ALREADY_EXISTS)) {
      throw _changed;
    }
    throw const ConfigFailure(
      'The file could not be published. Check that it is writable and not in use.',
    );
  }
  if (replace) {
    await staged.rename(target);
  } else {
    // POSIX rename would replace a destination created after the source check.
    final linked = using(
      (arena) => _link(
        staged.path.toNativeUtf8(allocator: arena),
        target.toNativeUtf8(allocator: arena),
      ),
    );
    if (linked != 0) {
      if (_kind(target) != FileSystemEntityType.notFound) throw _changed;
      throw const ConfigFailure('The file could not be published.');
    }
    await staged.delete();
  }
}

final _link = DynamicLibrary.process()
    .lookupFunction<
      Int Function(Pointer<Utf8>, Pointer<Utf8>),
      int Function(Pointer<Utf8>, Pointer<Utf8>)
    >('link');

bool _sameBytes(Uint8List? before, Uint8List? after) {
  if (before == null || after == null) return before == after;
  if (before.length != after.length) return false;
  for (var i = 0; i < before.length; i++) {
    if (before[i] != after[i]) return false;
  }
  return true;
}
