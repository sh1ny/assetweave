@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/desktop_foreground.dart';
import 'package:ffi/ffi.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';
import 'package:win32/win32.dart';

final _clock = DateTime.utc(2026, 12, 5);
DateTime _now() => _clock;

void main() {
  late Directory root;
  late LibraryRef ref;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('desktop coordination ');
    ref = LibraryRef(root.uri.resolve('library').toFilePath());
    addTearDown(() => root.delete(recursive: true));
  });

  File libraryFile(String name) =>
      File.fromUri(Directory(ref.path).uri.resolve(name));

  Future<DesktopOwnership> own() async {
    final owner = (await DesktopOwnership.claim(ref, clock: _now))!;
    addTearDown(owner.close);
    return owner;
  }

  test('Stale foreground metadata cannot authorize a grant', () async {
    final owner = await own();
    final grants = <int>[];
    final foreground = WindowsDesktopForeground(grant: grants.add);
    final identity = foreground.current()!;
    final marker = libraryFile('run/app.json');
    await marker.writeAsString(
      jsonEncode({
        'v': 1,
        'pid': identity.process,
        'created': identity.created - 1,
      }),
    );
    expect(
      await DesktopOwnership.claim(ref, foreground: foreground, clock: _now),
      isNull,
    );
    expect(grants, isEmpty);
    expect(await owner.takeFocusRequests(), isTrue);
    await marker.writeAsString(
      '{"v":1,"pid":${identity.process},"created":${identity.created},"unrecognized":true}',
    );
    expect(
      await DesktopOwnership.claim(ref, foreground: foreground, clock: _now),
      isNull,
    );
    expect(grants, isEmpty);
    expect(await owner.takeFocusRequests(), isTrue);
    await marker.writeAsString(
      jsonEncode({
        'v': 1,
        'pid': identity.process,
        'created': identity.created,
      }),
    );
    expect(
      await DesktopOwnership.claim(ref, foreground: foreground, clock: _now),
      isNull,
    );
    expect(grants, [pid]);
    expect(await owner.takeFocusRequests(), isTrue);
  });

  test('The current owner is found before the schema probe', () async {
    final owner = await own();
    final db = sqlite3.open(libraryFile('catalog.sqlite').path);
    try {
      db.userVersion = 31;
    } finally {
      db.close();
    }
    expect(await DesktopOwnership.claim(ref, clock: _now), isNull);
    expect(await owner.takeFocusRequests(), isTrue);
    final read = sqlite3.open(
      libraryFile('catalog.sqlite').path,
      mode: OpenMode.readOnly,
    );
    try {
      expect(read.userVersion, 31);
    } finally {
      read.close();
    }
  });

  test('Distinct libraries have independent app ownership', () async {
    final first = await own();
    final other = LibraryRef(root.uri.resolve('another library').toFilePath());
    final second = (await DesktopOwnership.claim(other, clock: _now))!;
    addTearDown(second.close);
    expect(second.ref.path, isNot(first.ref.path));
    expect(await DesktopOwnership.claim(other, clock: _now), isNull);
    expect(await second.takeFocusRequests(), isTrue);
    expect(await first.takeFocusRequests(), isFalse);
  });

  test('Invalid app locks fail before catalog attachment', () async {
    final catalog = await libraryFile('catalog.sqlite').create(recursive: true);
    final lock = await libraryFile('locks/app.lock').create(recursive: true);
    await lock.writeAsString('not an empty app lock');
    await expectLater(
      DesktopOwnership.claim(ref, clock: _now),
      throwsA(
        isA<AssetWeaveError>().having(
          (e) => e.message,
          'message',
          isNot(contains(root.path)),
        ),
      ),
    );
    expect(await catalog.length(), 0);
    expect(await lock.readAsString(), 'not an empty app lock');
    expect(await Directory(libraryFile('run').path).exists(), isFalse);
  });

  test('Only a complete supported request can focus', () async {
    final owner = await own();
    final requests = Directory(libraryFile('run/requests').path);
    final malformed = [
      'not JSON',
      '{"action":"open"}',
      'a' * 257,
      '{"action":"focus","uri":"x"}',
      '{"action":"open","action":"focus"}',
    ];
    for (final (index, content) in malformed.indexed) {
      final file = File.fromUri(
        requests.uri.resolve('00000000-0000-4000-8000-00000000000$index.json'),
      );
      await file.writeAsString(content);
    }
    final temp = File.fromUri(
      requests.uri.resolve('00000000-0000-4000-8000-000000000009.tmp'),
    );
    await temp.writeAsString('{"action":"focus"}');
    expect(await owner.takeFocusRequests(), isFalse);
    expect(await requests.list().map((entry) => entry.path).toList(), [
      temp.path,
    ]);
    expect(await DesktopOwnership.claim(ref, clock: _now), isNull);
    expect(await owner.takeFocusRequests(), isTrue);
    expect(await owner.takeFocusRequests(), isFalse);
  });

  test('A failed delete cannot refocus the app', () async {
    final owner = await own();
    final request = libraryFile(
      'run/requests/00000000-0000-4000-8000-000000000001.json',
    );
    await request.writeAsString('{"action":"focus"}');
    bool attribute(FILE_FLAGS_AND_ATTRIBUTES flags) => using((arena) {
      return SetFileAttributes(
        PCWSTR(request.path.toNativeUtf16(allocator: arena)),
        flags,
      ).value;
    });
    expect(attribute(FILE_ATTRIBUTE_READONLY), isTrue);
    addTearDown(() async {
      if (await request.exists()) attribute(FILE_ATTRIBUTE_NORMAL);
    });
    expect(await owner.takeFocusRequests(), isFalse);
    expect(await request.exists(), isTrue);
    expect(attribute(FILE_ATTRIBUTE_NORMAL), isTrue);
    expect(await owner.takeFocusRequests(), isTrue);
    expect(await owner.takeFocusRequests(), isFalse);
  });
}
