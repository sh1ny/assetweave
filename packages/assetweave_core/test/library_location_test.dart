@TestOn('windows')
library;

import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/library_security.dart';
import 'package:assetweave_core/src/windows_library_probe.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:win32/win32.dart'
    show
        DRIVE_CDROM,
        DRIVE_FIXED,
        DRIVE_NO_ROOT_DIR,
        DRIVE_RAMDISK,
        DRIVE_REMOTE,
        DRIVE_REMOVABLE,
        DRIVE_UNKNOWN,
        ERROR_SUCCESS,
        PCWSTR,
        Win32Result;

const _path = r'C:\local\library';
const _runner = r'C:\flutter\flutter_tester.exe';

Matcher _refusal(String reason) => isA<AssetWeaveError>()
    .having(
      (error) => error.code,
      'code',
      AssetWeaveErrorCode.serviceUnavailable,
    )
    .having((error) => error.message, 'message', reason);

const _fixedDrive = 'Choose a library folder on a fixed local drive.';
const _root = 'A drive root cannot be used as the library folder.';
const _parent = 'The library folder must have an existing, readable parent.';
const _synced =
    'Choose a library folder outside OneDrive and other synced folders.';
const _install =
    'Choose a library folder outside the AssetWeave install folder.';
const _unresolved =
    'The library folder could not be resolved to a local drive path.';

LibraryLocation _check(
  String path,
  WindowsLocationProbe probe, {
  String executable = _runner,
  Map<String, String> environment = const {},
}) => LibrarySecurity.checkWindows(
  path,
  probe: probe,
  executable: executable,
  environment: environment,
);

void main() {
  test('Windows drive probe accepts only fixed drives', () {
    for (final (kind, accepted) in [
      (DRIVE_FIXED, true),
      (DRIVE_REMOVABLE, false),
      (DRIVE_REMOTE, false),
      (DRIVE_CDROM, false),
      (DRIVE_RAMDISK, false),
      (DRIVE_NO_ROOT_DIR, false),
      (DRIVE_UNKNOWN, false),
    ]) {
      final probe = Win32LocationProbe(getDriveType: (_) => kind);
      expect(probe.isFixed(r'C:\'), accepted, reason: 'drive type $kind');
    }
  });

  test('refuses unsafe volume paths', () {
    final probe = _Probe();
    for (final (path, reason) in [
      (r'C:\', _root),
      (r'C:\local\..', _root),
      (r'\\host\share\secret', _fixedDrive),
      (r'\\?\UNC\host\share', _fixedDrive),
      (r'\\.\C:\local\secret', _fixedDrive),
      (r'D:\local\secret', _fixedDrive),
      (r'N:\local\secret', _fixedDrive),
    ]) {
      expect(
        () => _check(path, probe),
        throwsA(_refusal(reason)),
        reason: path,
      );
    }
    expect(probe.opened, isEmpty);
    probe.resolved[r'C:\local\mounted'] = r'C:\local\mounted';
    probe.volumes[r'C:\local\mounted'] = 'C:\\local\\mounted\\';
    probe.fixed.add('C:\\local\\mounted\\');
    expect(() => _check(r'C:\local\mounted', probe), throwsA(_refusal(_root)));
    probe.resolved[_path] = _path;
    probe.volumes[_path] = 'D:\\';
    expect(() => _check(_path, probe), throwsA(_refusal(_fixedDrive)));
  });

  test('refuses an unreadable parent', () {
    final probe = _Probe()..unreadable.add(r'C:\local');
    expect(() => _check(_path, probe), throwsA(_refusal(_parent)));
  });

  test('refuses a parent that redirects onto a non-fixed drive', () {
    final probe = _Probe()..resolved[r'C:\local'] = r'N:\local';
    expect(() => _check(_path, probe), throwsA(_refusal(_fixedDrive)));
    expect(probe.opened, [r'C:\local']);
  });

  test('protects the extracted root from both executables', () {
    final probe = _Probe()
      ..resolved[r'C:\local\AssetWeave'] = r'C:\local\AssetWeave';
    for (final executable in [
      r'C:\local\AssetWeave\AssetWeave.exe',
      r'C:\local\AssetWeave\MCP\BIN\assetweave-mcp.exe',
    ]) {
      expect(
        () => _check(r'c:\LOCAL\ASSETWEAVE', probe, executable: executable),
        throwsA(_refusal(_install)),
      );
      expect(
        () => _check(
          r'C:\local\AssetWeave\library',
          probe,
          executable: executable,
        ),
        throwsA(_refusal(_install)),
      );
      final sibling = _check(
        r'C:\local\AssetWeave backup',
        probe,
        executable: executable,
      );
      expect(sibling.path, r'C:\local\AssetWeave backup');
    }
    probe.resolved[r'C:\local\bin'] = r'C:\local\bin';
    expect(
      _check(_path, probe, executable: r'C:\local\bin\assetweave-mcp.exe').path,
      _path,
    );
  });

  test(
    'refuses a library reached through a junction into the install root',
    () async {
      final root = await Directory.systemTemp.createTemp('assetweave-install-');
      addTearDown(() => root.delete(recursive: true));
      final install = await Directory(p.join(root.path, 'install')).create();
      final alias = await _junction(root, install, name: 'install-alias');
      final otherAlias = await _junction(root, install, name: 'library-alias');
      final library = p.join(otherAlias.path, 'library');
      expect(
        () => _check(
          library,
          const Win32LocationProbe(),
          executable: p.join(alias.path, 'AssetWeave.exe'),
        ),
        throwsA(_refusal(_install)),
      );
      expect(Directory(library).existsSync(), isFalse);
    },
  );

  test('opens with missing or ordinary content roots', () async {
    final root = await Directory.systemTemp.createTemp('assetweave-roots-');
    addTearDown(() => root.delete(recursive: true));
    final path = p.join(root.path, 'library');
    final ref = LibraryRef(path);
    final first = await AssetWeave.open(ref, channel: Channel.app);
    first.close();
    for (final name in ['staging', 'artwork']) {
      final directory = Directory(p.join(path, name));
      expect(directory.existsSync(), isFalse);
      directory.createSync();
    }
    final reopened = await AssetWeave.open(ref, channel: Channel.agent);
    addTearDown(reopened.close);
    expect(reopened.watermark, 0);
  });

  test(
    'refuses the requested library junction before initializing its target',
    () async {
      final root = await Directory.systemTemp.createTemp('assetweave-root-');
      addTearDown(() => root.delete(recursive: true));
      final target = Directory(p.join(root.path, 'target'))..createSync();
      final requested = await _junction(root, target);
      await expectLater(
        _openAndClose(requested.path),
        throwsA(_refusal('The library folder must not be a reparse point.')),
      );
      expect(target.listSync(), isEmpty);
      final nested = p.join(requested.path, 'ordinary library');
      final core = await AssetWeave.open(
        LibraryRef(nested),
        channel: Channel.app,
      );
      addTearDown(core.close);
      final physicalTarget = Directory(p.join(target.path, 'ordinary library'));
      expect(core.location.path, physicalTarget.resolveSymbolicLinksSync());
    },
  );

  test(
    'distinguishes a missing entry when Win32 loses its last error',
    () async {
      final root = await Directory.systemTemp.createTemp('assetweave-stat-');
      addTearDown(() => root.delete(recursive: true));
      final target = Directory(p.join(root.path, 'target'))..createSync();
      final alias = await _junction(root, target);
      final absent = p.join(root.path, 'absent');
      Win32Result<int> lostError(PCWSTR _) =>
          const Win32Result(value: 0xffffffff, error: ERROR_SUCCESS);
      expect(windowsEntryAttributes(absent, getAttributes: lostError), isNull);
      for (final present in [target.path, alias.path]) {
        expect(
          () => windowsEntryAttributes(present, getAttributes: lostError),
          throwsA(isA<FileSystemException>()),
        );
      }
    },
  );

  test(
    'refuses linked or non-directory content roots without writing',
    () async {
      final root = await Directory.systemTemp.createTemp('assetweave-store-');
      addTearDown(() => root.delete(recursive: true));
      final target = Directory(p.join(root.path, 'target'))..createSync();
      final sentinel = File(p.join(target.path, 'keep'))
        ..writeAsStringSync('keep');
      final library = Directory(p.join(root.path, 'library'));
      await _openAndClose(library.path);
      final catalog = File(p.join(library.path, 'catalog.sqlite'));
      final before = catalog.readAsBytesSync();
      final artwork = await _junction(library, target, name: 'artwork');
      await expectLater(
        _openAndClose(library.path),
        throwsA(_refusal('A library content folder is unsafe or unreadable.')),
      );
      expect(catalog.readAsBytesSync(), before);
      expect(sentinel.readAsStringSync(), 'keep');
      // Test a file at the other root without removing the junction under test.
      final second = p.join(root.path, 'second library');
      await _openAndClose(second);
      final staging = File(p.join(second, 'staging'))
        ..writeAsStringSync('keep');
      await expectLater(
        _openAndClose(second),
        throwsA(_refusal('A library content folder is unsafe or unreadable.')),
      );
      expect(staging.readAsStringSync(), 'keep');
      expect(artwork.existsSync(), isTrue);
    },
  );

  test('refuses a junction into a synced directory', () async {
    final root = await Directory.systemTemp.createTemp('assetweave-junction-');
    addTearDown(() => root.delete(recursive: true));
    final target = await Directory(p.join(root.path, 'synced')).create();
    final junction = await _junction(root, target);
    expect(
      () => _check(
        p.join(junction.path, 'library'),
        const Win32LocationProbe(),
        environment: {'OneDrive': target.path},
      ),
      throwsA(_refusal(_synced)),
    );
    expect(Directory(p.join(target.path, 'library')).existsSync(), isFalse);
  });

  test('distinguishes a missing sync root from a dangling junction', () async {
    final root = await Directory.systemTemp.createTemp('assetweave-synced-');
    addTearDown(() => root.delete(recursive: true));
    final target = await Directory(p.join(root.path, 'synced')).create();
    final junction = await _junction(root, target);
    final offline = await target.rename(p.join(root.path, 'offline'));
    addTearDown(() => offline.rename(target.path));

    final library = p.join(root.path, 'library');
    String? warningFor(String synced) => _check(
      library,
      const Win32LocationProbe(),
      environment: {'OneDrive': synced},
    ).warning;
    expect(warningFor(target.path), isNull);
    expect(warningFor(junction.path), isNotNull);
    expect(Directory(library).existsSync(), isFalse);
  });

  test('refuses a forbidden directory after normalizing dot segments', () {
    final probe = _Probe()..resolved[r'C:\local\synced'] = r'C:\local\synced';
    expect(
      () => _check(
        r'C:\local\other\..\synced\library',
        probe,
        environment: const {'OneDrive': r'C:\local\synced'},
      ),
      throwsA(_refusal(_synced)),
    );
  });

  test('refuses a location without a canonical drive letter', () {
    final probe = _Probe()..resolved[r'C:\local'] = r'\\?\Volume{volume}\local';
    expect(() => _check(_path, probe), throwsA(_refusal(_unresolved)));
  });

  test('refuses known sync roots even after a partial read', () {
    for (final variable in [
      'OneDrive',
      'OneDriveConsumer',
      'OneDriveCommercial',
    ]) {
      final probe = _Probe()..registryComplete = false;
      expect(
        () =>
            _check(_path, probe, environment: {variable: r'c:\LOCAL\LIBRARY'}),
        throwsA(_refusal(_synced)),
      );
    }
    final probe = _Probe()
      ..registryComplete = false
      ..roots.add(r'C:\LOCAL\LIBRARY');
    expect(() => _check(_path, probe), throwsA(_refusal(_synced)));
    expect(
      _check(r'C:\local\library-copy', probe).path,
      r'C:\local\library-copy',
    );
    probe.roots.add(r'C:\local\SÝNC');
    probe.resolved[r'C:\local\sýnc'] = r'C:\local\sýnc';
    expect(
      () => _check(r'C:\local\sýnc\library', probe),
      throwsA(_refusal(_synced)),
    );
  });

  test('warns when discovery is incomplete', () {
    final location = _check(_path, _Probe()..registryComplete = false);
    expect(location.path, _path);
    expect(location.warning, 'AssetWeave could not check all synced folders.');
  });

  test('identifies a complete or incomplete sync check without guessing', () {
    for (final complete in [true, false]) {
      final preview = LibrarySecurity.inspectWindows(
        _path,
        probe: _Probe()..registryComplete = complete,
        executable: _runner,
        environment: const {},
      );
      expect(preview.location?.path, _path);
      expect(preview.error, isNull);
      expect(
        preview.checks[LibraryLocationRule.fixedDrive],
        LibraryRuleState.passed,
      );
      expect(
        preview.checks[LibraryLocationRule.syncRoots],
        complete ? LibraryRuleState.passed : LibraryRuleState.incomplete,
      );
    }
  });

  test('identifies a failed rule without asserting unchecked outcomes', () {
    final refused = LibrarySecurity.inspectWindows(
      r'\\host\share\library',
      probe: _Probe(),
      executable: _runner,
      environment: const {},
    );
    expect(refused.error, _refusal(_fixedDrive));
    expect(
      refused.checks[LibraryLocationRule.fixedDrive],
      LibraryRuleState.failed,
    );
    expect(refused.checks[LibraryLocationRule.parent], isNull);
    expect(refused.checks[LibraryLocationRule.syncRoots], isNull);

    final known = LibrarySecurity.inspectWindows(
      _path,
      probe: _Probe()..registryComplete = false,
      executable: _runner,
      environment: const {'OneDrive': _path},
    );
    expect(known.error, _refusal(_synced));
    expect(
      known.checks[LibraryLocationRule.syncRoots],
      LibraryRuleState.failed,
    );
    expect(
      known.checks[LibraryLocationRule.fixedDrive],
      LibraryRuleState.passed,
    );
  });

  test(
    'does not resolve remote roots and warns for unreadable local roots',
    () {
      final probe = _Probe()
        ..roots.addAll([r'N:\synced', r'\\host\share\synced']);
      expect(_check(_path, probe).warning, isNull);
      expect(probe.opened, everyElement(startsWith(r'C:\')));
      const root = r'C:\synced';
      probe.roots.add(root);
      probe.unreadable.add(root);
      expect(_check(_path, probe).warning, isNotNull);
      expect(() => _check(root, probe), throwsA(isA<AssetWeaveError>()));
    },
  );

  test('allows a valid folder after empty registry discovery', () {
    final location = _check(_path, _Probe());
    expect(location.path, _path);
    expect(location.warning, isNull);
  });
}

Future<void> _openAndClose(String path) async {
  final core = await AssetWeave.open(LibraryRef(path), channel: Channel.app);
  core.close();
}

Future<Directory> _junction(
  Directory root,
  Directory target, {
  String name = 'alias',
}) async {
  final junction = Directory(p.join(root.path, name));
  final created = await Process.run('cmd.exe', [
    '/d',
    '/c',
    'mklink',
    '/J',
    junction.path,
    target.path,
  ]);
  expect(created.exitCode, 0, reason: '${created.stderr}');
  addTearDown(junction.delete);
  return junction;
}

final class _Probe implements WindowsLocationProbe {
  final fixed = {'C:\\'};
  final resolved = <String, String>{'C:\\': 'C:\\', r'C:\local': r'C:\local'};
  final volumes = <String, String>{};
  final unreadable = <String>{};
  final opened = <String>[];
  final roots = <String>[];
  bool registryComplete = true;

  @override
  bool isReparsePoint(String path) => false;

  @override
  bool isFixed(String root) =>
      fixed.contains(root.toUpperCase()) || fixed.contains(root);

  @override
  String? volumeRoot(String path) =>
      volumes[path] ?? p.windows.rootPrefix(path);

  @override
  String? resolveDirectory(String path) {
    opened.add(path);
    if (unreadable.contains(path)) {
      throw FileSystemException('Access denied', path);
    }
    for (final entry in resolved.entries) {
      if (entry.key.toLowerCase() == path.toLowerCase()) return entry.value;
    }
    return null;
  }

  @override
  bool visitSyncRoots(void Function(String root) visit) {
    for (final root in roots) {
      visit(root);
    }
    return registryComplete;
  }
}
