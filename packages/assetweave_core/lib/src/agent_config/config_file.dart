import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'package:win32/win32.dart';

import '../windows_library_probe.dart';

part 'windows_config_file.dart';

const _maxBytes = 4 * 1024 * 1024;
const _stagingPrefix = '.assetweave-';
const _stagingSuffix = '.tmp';
const stagingIgnoreRule = '$_stagingPrefix*$_stagingSuffix';
final _driveRoot = RegExp(r'^[A-Za-z]:[\\/]$');

abstract interface class ConfigDocument {
  Map<String, Object?>? get entry;

  /// Values update or insert launcher fields; null removes a transport field.
  String register(Map<String, Object?> patch);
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
  'Use a plain file and directory. A symbolic link or junction cannot be used.',
);
const _changed = ConfigFailure('The file changed during the edit. Try again.');
const _oversize = ConfigFailure('The file exceeds the 4 MiB limit.');

enum ConfigPublishPhase { beforeRecheck, afterRecheck }

typedef ConfigPublishHook = Future<void> Function(String, ConfigPublishPhase);

bool absoluteConfigPath(String path) =>
    p.isAbsolute(path) && !p.isRootRelative(path) && !path.contains('\u0000');

bool isFixedLocalConfigPath(String path) {
  final root = p.rootPrefix(path);
  return _driveRoot.hasMatch(root) &&
      const Win32LocationProbe().isFixed(p.normalize(root));
}

bool sameLaunchPath(String a, String b) {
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
  ConfigSnapshot._(this.bytes, this._security)
    : text = bytes == null ? null : utf8.decode(bytes);

  final Uint8List? bytes;
  final _FileSecurity? _security;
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

  Future<ConfigSnapshot> read({bool forEdit = false}) async {
    final bytes = await _readBytes();
    return ConfigSnapshot._(
      bytes,
      bytes != null && forEdit ? _securityDescriptor(path) : null,
    );
  }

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
    final security = before._security;
    if (security != null && security.links != 1) throw _hardLinked;
    final staged = p.join(
      p.dirname(path),
      '$_stagingPrefix${const Uuid().v4()}$_stagingSuffix',
    );
    final handle = _createStage(staged, preserveSecurity: security != null);
    var published = false;
    try {
      if (security != null) _protectStage(handle, security);
      _writeStage(handle, output);
      if (hook != null) await hook(path, ConfigPublishPhase.beforeRecheck);
      if (!_sameBytes(before.bytes, await _readBytes())) throw _changed;
      if (hook != null) await hook(path, ConfigPublishPhase.afterRecheck);
      if (security != null &&
          (!security.matches(_securityDescriptor(path)) ||
              !security.matches(
                using((arena) => _readSecurity(handle, arena)),
              ))) {
        throw _changed;
      }
      _publish(handle, path, replace: before.bytes != null);
      published = true;
    } finally {
      try {
        if (!published) _discardStage(handle);
      } finally {
        CloseHandle(handle);
      }
    }
  }
}

FileSystemEntityType _kind(String path) {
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

bool _sameBytes(Uint8List? before, Uint8List? after) {
  if (before == null || after == null) return before == after;
  if (before.length != after.length) return false;
  for (var i = 0; i < before.length; i++) {
    if (before[i] != after[i]) return false;
  }
  return true;
}

typedef ConfigEdit = ({int start, int end, String text});

String spliceConfig(String source, List<ConfigEdit> edits) {
  edits.sort((a, b) {
    final byStart = a.start.compareTo(b.start);
    return byStart == 0 ? a.end.compareTo(b.end) : byStart;
  });
  final output = StringBuffer();
  var offset = 0;
  for (final edit in edits) {
    output.write(source.substring(offset, edit.start));
    output.write(edit.text);
    offset = edit.end;
  }
  output.write(source.substring(offset));
  return output.toString();
}
