@TestOn('windows')
library;

import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/game_project_paths.dart';
import 'package:assetweave_core/src/windows_library_probe.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:win32/win32.dart';

import 'fixtures/cloud_sources.dart';

final _invalid = isA<AssetWeaveError>().having(
  (error) => error.code,
  'code',
  AssetWeaveErrorCode.invalidRequest,
);

void main() {
  late Directory root;
  late Directory library;
  late GameProjectPaths paths;

  Directory dir(String name) =>
      Directory(p.join(root.path, name))..createSync(recursive: true);

  setUp(() {
    root = Directory.systemTemp.createTempSync('assetweave game paths ');
    addTearDown(() => root.deleteSync(recursive: true));
    library = dir('library');
    paths = GameProjectPaths(library.resolveSymbolicLinksSync());
  });

  void marker(Directory game, String text) =>
      File(p.join(game.path, 'project.godot')).writeAsStringSync(text);

  Directory junction(String name, Directory target) {
    final entry = Directory(p.join(root.path, name));
    final result = Process.runSync('cmd.exe', [
      '/d',
      '/c',
      'mklink',
      '/J',
      entry.path,
      target.path,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    addTearDown(entry.deleteSync);
    return entry;
  }

  test('Detect Godot 4 and name generic folders', () {
    final game = dir('Harbor');
    marker(
      game,
      'config_version=5\n[other]\nconfig/name="Wrong"\n[application]\n; config/name="Comment"\nconfig/name="Harbor \\"Night\\""\n',
    );
    final detected = paths.inspect(game.path);
    expect(detected.path, game.resolveSymbolicLinksSync());
    expect(detected.engine, GameEngine.godot);
    expect(detected.name, 'Harbor "Night"');
    marker(game, 'config_version=5\n[other]\nconfig/name="Wrong"\n');
    expect(paths.inspect(game.path).name, 'Harbor');
    marker(game, 'config_version=4\n[application]\nconfig/name="Old game"\n');
    expect(paths.inspect(game.path).engine, GameEngine.generic);
    final generic = paths.inspect(dir('Plain game').path);
    expect(generic.engine, GameEngine.generic);
    expect(generic.name, 'Plain game');
    expect(game.listSync().map((entry) => p.basename(entry.path)), [
      'project.godot',
    ]);
  });

  test('Keep Godot detection when its name is invalid', () {
    final game = dir('Fallback');
    for (final name in ['broken', '"bad\\nname"', '"${'😀' * 101}"']) {
      marker(game, 'config_version=5\n[application]\nconfig/name=$name\n');
      final detected = paths.inspect(game.path);
      expect(detected.engine, GameEngine.godot);
      expect(detected.name, 'Fallback');
    }
    marker(
      game,
      'config_version=5\n[application]\nconfig/name="${'😀' * 100}"\n',
    );
    expect(paths.inspect(game.path).name, '😀' * 100);
  });

  test('Refuse invalid game paths without writing', () {
    final file = File(p.join(root.path, 'file'))..createSync();
    for (final path in [
      'relative',
      '${root.path}\\${'x' * 32760}',
      p.join(root.path, 'missing'),
      file.path,
    ]) {
      expect(() => paths.inspect(path), throwsA(_invalid));
    }
    expect(Directory(p.join(root.path, 'missing')).existsSync(), isFalse);
    final unreadable = GameProjectPaths(
      library.path,
      probe: _VolumeProbe(failResolve: true),
    );
    expect(() => unreadable.inspect(dir('Existing').path), throwsA(_invalid));
  });

  test('Reject non-local paths before opening them', () {
    final game = dir('Game');
    for (final path in [
      r'\\invalid.example\share\game',
      r'\\?\C:\game',
      r'\\.\C:\game',
    ]) {
      expect(() => paths.inspect(path), throwsA(_invalid));
    }
    for (final probe in [
      _VolumeProbe(fixed: false),
      _VolumeProbe(resolved: r'\\invalid.example\share\game'),
      _VolumeProbe(nonFixedVolume: true),
    ]) {
      expect(
        () => GameProjectPaths(library.path, probe: probe).inspect(game.path),
        throwsA(_invalid),
      );
    }
  });

  test('does not probe a non-drive stored game path', () {
    final checked = GameProjectPaths(
      library.path,
      probe: _VolumeProbe(onFixed: (_) => fail('Unexpected drive probe.')),
    );
    expect(checked.connected(r'\\invalid.example\share\game'), isFalse);
    expect(checked.connected(r'\\?\C:\game'), isFalse);
    expect(checked.connected(r'\game'), isFalse);
  });

  test('Refuse unsafe and oversized project markers', () {
    final game = dir('Game');
    final markerPath = p.join(game.path, 'project.godot');
    Directory(markerPath).createSync();
    expect(() => paths.inspect(game.path), throwsA(_invalid));
    Directory(markerPath).deleteSync();
    final file = File(markerPath)..writeAsStringSync('config_version=5\n');
    final handle = file.openSync(mode: FileMode.append);
    try {
      handle.truncateSync(4 * 1024 * 1024 + 1);
    } finally {
      handle.closeSync();
    }
    expect(() => paths.inspect(game.path), throwsA(_invalid));
  });

  test('Report a marker in use', () {
    final game = dir('Game');
    marker(game, 'config_version=5\n');
    final file = File(p.join(game.path, 'project.godot'));
    final writer = file.openSync(mode: FileMode.append);
    try {
      expect(
        () => paths.inspect(game.path),
        throwsA(
          _invalid.having(
            (error) => error.issues!.single.message,
            'reason',
            'project.godot is in use. Try again when the file is closed.',
          ),
        ),
      );
    } finally {
      writer.closeSync();
    }
    expect(paths.inspect(game.path).engine, GameEngine.godot);
  });

  test('Retry a marker open when Win32 loses its last error', () {
    final game = dir('Game');
    marker(game, 'config_version=5\n');
    GameProjectPaths opening(List<WIN32_ERROR> errors) => GameProjectPaths(
      library.resolveSymbolicLinksSync(),
      openMarker: (_) => Win32Result(
        value: INVALID_HANDLE_VALUE,
        error: errors.isEmpty ? ERROR_SUCCESS : errors.removeAt(0),
      ),
    );
    Matcher refuses(String reason) => throwsA(
      _invalid.having(
        (error) => error.issues!.single.message,
        'reason',
        reason,
      ),
    );
    const unreadable =
        'AssetWeave could not read project.godot as a regular file.';
    expect(
      () =>
          opening([ERROR_SUCCESS, ERROR_SHARING_VIOLATION]).inspect(game.path),
      refuses('project.godot is in use. Try again when the file is closed.'),
    );
    expect(
      opening([ERROR_SUCCESS, ERROR_FILE_NOT_FOUND]).inspect(game.path).engine,
      GameEngine.generic,
    );
    // A known error is final, and an error that stays lost is not guessed.
    expect(
      () =>
          opening([ERROR_ACCESS_DENIED, ERROR_SHARING_VIOLATION])
              .inspect(game.path),
      refuses(unreadable),
    );
    expect(() => opening([]).inspect(game.path), refuses(unreadable));
  });

  test('Refuse cloud markers without reading their content', () {
    final cloud = CloudSources.open(root);
    addTearDown(cloud.close);
    for (final (source, name, local) in [
      (cloud.hydrated, 'Hydrated', CloudSources.bytes.length),
      (cloud.dehydrated, 'Dehydrated', 0),
    ]) {
      final game = Directory(p.join(cloud.directory.path, name))..createSync();
      final marker = File(source)
          .renameSync(p.join(game.path, 'project.godot'));
      expect(CloudSources.localBytes(marker.path), local);
      expect(() => paths.inspect(game.path), throwsA(_invalid));
      expect(CloudSources.localBytes(marker.path), local);
    }
  });

  test('Resolve a linked parent but reject a linked leaf', () {
    final parent = dir('Parent');
    final game = dir('Parent/Game');
    final alias = junction('alias', parent);
    expect(
      paths.inspect(p.join(alias.path, 'Game')).path,
      game.resolveSymbolicLinksSync(),
    );
    expect(
      () => paths.inspect(alias.path),
      throwsA(
        _invalid.having(
          (e) => e.issues!.single.message,
          'reason',
          contains('reparse point'),
        ),
      ),
    );
  });

  test('Refuse overlap in either direction', () {
    final nested = dir('library/inside');
    final alias = junction('alias', root);
    for (final candidate in [
      root.path,
      library.path,
      nested.path,
      p.join(alias.path, 'library', 'inside'),
    ]) {
      expect(
        () => paths.inspect(candidate),
        throwsA(
          _invalid.having(
            (e) => e.issues!.single.message,
            'reason',
            contains('library'),
          ),
        ),
      );
    }
    expect(paths.inspect(dir('library Other').path).name, 'library Other');
  });

  test('Refuse a real cloud placeholder before reading it', () {
    final cloud = CloudSources.open(Directory(root.resolveSymbolicLinksSync()));
    final plainChild = Directory(p.join(cloud.directory.path, 'Plain Game'))
      ..createSync();
    addTearDown(cloud.close);
    final placeholder = cloud.placeholderDirectory('Placeholder');
    expect(
      () => paths.inspect(placeholder.path),
      throwsA(
        _invalid.having(
          (e) => e.issues!.single.message,
          'reason',
          contains('reparse point'),
        ),
      ),
    );
    expect(paths.connected(placeholder.path), isFalse);
    cloud.placeholderDirectory(p.join('Plain Game', 'Placeholder Export'));
    expect(
      () => paths.inspectExportRoot(plainChild.path, 'Placeholder Export'),
      throwsA(
        _invalid.having((e) => e.issues!.single.path, 'field', 'exportRoot'),
      ),
    );
    final selected = paths.inspect(plainChild.path);
    expect(selected.name, 'Plain Game');
    expect(paths.connected(selected.path), isTrue);
  });

  test('Preview an existing or future export root', () {
    final game = dir('Game');
    dir('Game/sprites');
    expect(paths.inspectExportRoot(game.path, 'sprites').exists, isTrue);
    final pending = paths.inspectExportRoot(game.path, r'new\Sprites');
    expect(pending.relativePath, 'new/Sprites');
    expect(pending.exists, isFalse);
    expect(Directory(p.join(game.path, 'new')).existsSync(), isFalse);
  });

  test('Accept an absolute export pick through either spelling', () {
    final parent = dir('Parent');
    final game = dir('Parent/Game');
    final export = dir('Parent/Game/Sprite Art');
    final alias = junction('alias', parent);
    final requested = p.join(alias.path, 'Game');
    for (final candidate in [
      export.resolveSymbolicLinksSync(),
      p.join(requested, 'Sprite Art'),
    ]) {
      expect(
        paths.inspectExportRoot(requested, candidate).relativePath,
        'Sprite Art',
      );
    }
    expect(paths.inspectExportRoot(game.path, export.path).exists, isTrue);
  });

  test('Refuse unsafe export roots without creating folders', () {
    final game = dir('Game');
    final other = dir('Game other');
    File(p.join(game.path, 'file')).createSync();
    junction('Game/alias', other);
    for (final candidate in [
      game.path,
      other.path,
      'res://art',
      'new/${'x' * 32760}',
      'art/../escape',
      'NUL.txt',
      'art/LPT¹',
      'art:stream',
      'alias/child',
      'file/child',
      '.GODOT/new',
      'nested/.godot',
    ]) {
      expect(
        () => paths.inspectExportRoot(game.path, candidate),
        throwsA(_invalid),
        reason: candidate.length < 100 ? candidate : 'oversize',
      );
    }
    expect(
      game.listSync().map((entry) => p.basename(entry.path)),
      unorderedEquals(['file', 'alias']),
    );
  });
}

final class _VolumeProbe implements WindowsLocationProbe {
  _VolumeProbe({
    this.fixed = true,
    this.resolved,
    this.failResolve = false,
    this.nonFixedVolume = false,
    this.onFixed,
  });
  final bool fixed;
  final String? resolved;
  final bool failResolve;
  final bool nonFixedVolume;
  final void Function(String)? onFixed;
  int _checks = 0;
  static const _windows = Win32LocationProbe();

  @override
  bool isFixed(String root) {
    onFixed?.call(root);
    return fixed && (!nonFixedVolume || _checks++ == 0);
  }

  @override
  bool isReparsePoint(String path) => _windows.isReparsePoint(path);

  @override
  String? volumeRoot(String path) => _windows.volumeRoot(path);

  @override
  String? resolveDirectory(String path) {
    if (failResolve) throw FileSystemException('Access denied', path);
    return resolved ?? _windows.resolveDirectory(path);
  }

  @override
  bool visitSyncRoots(void Function(String root) visit) =>
      throw StateError('The registry must not scan sync roots');
}
