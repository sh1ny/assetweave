@TestOn('windows')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/content/content_store.dart';
import 'package:assetweave_core/src/content/windows_content_fs.dart'
    show readContentFile, writeNewOriginal;
import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:win32/win32.dart';

const _a = '10000000-0000-4000-8000-000000000001';
const _b = '10000000-0000-4000-8000-000000000002';
const _operation = '20000000-0000-4000-8000-000000000001';
const _digest =
    'e31ab643c44f7a0ec824b59d1194d60dac334200d845e61d2d289daa0f087ea4';

final _unavailable = throwsA(
  isA<AssetWeaveError>().having(
    (error) => error.code,
    'code',
    AssetWeaveErrorCode.contentUnavailable,
  ),
);
final _incomplete = throwsA(
  isA<AssetWeaveError>().having(
    (error) => error.code,
    'code',
    AssetWeaveErrorCode.incompleteCapture,
  ),
);

void main() {
  late Directory root;
  late String library;
  late ContentStore store;
  late File source;

  File staged(String id, String name) =>
      File(p.join(library, 'staging', id, name));
  File published(String id, String name) =>
      File(p.join(library, 'artwork', id, name));
  Directory reserved(String id) =>
      Directory(p.join(library, 'artwork', '.reserve-$id'));

  setUp(() async {
    root = Directory.systemTemp.createTempSync('assetweave-content-');
    addTearDown(() => root.deleteSync(recursive: true));
    final core = await AssetWeave.open(
      LibraryRef(p.join(root.path, 'library')),
      channel: Channel.app,
    );
    library = core.location.path;
    core.close();
    store = ContentStore(library);
    source = File(p.join(root.path, 'source.png'))..writeAsStringSync('member');
  });

  Future<ContentMember> member(ContentStage stage, [int ordinal = 0]) {
    final bytes = source.readAsBytesSync();
    return store.writeMember(
      stage,
      ContentMember(
        ordinal: ordinal,
        sourceName: 'source.png',
        byteCount: bytes.length,
        sha256: sha256.convert(bytes).toString(),
        mediaType: 'image/png',
      ),
      source.openRead(),
      remainingBytes: bytes.length,
    );
  }

  Future<ContentStage> prepare(
    String id, {
    Map<String, Object?> metadata = const {},
  }) async {
    final stage = store.stage(id, _operation);
    store.writeManifest(
      stage,
      metadata: metadata,
      members: [await member(stage)],
    );
    return stage;
  }

  Future<ContentManifest> publish(
    String id, {
    Map<String, Object?> metadata = const {},
  }) async {
    final stage = await prepare(id, metadata: metadata);
    store.publish(stage, store.reserve(id));
    return store.readManifest(id);
  }

  test('Large files: discard only the current unpublished stage', () async {
    final earlier = await prepare(_a);
    final old = staged(_a, 'manifest.json').readAsBytesSync();
    final live = store.stage(
      '10000000-0000-4000-8000-000000000003',
      '20000000-0000-4000-8000-000000000002',
    );
    await member(live);
    await publish('10000000-0000-4000-8000-000000000004');
    store = ContentStore(
      library,
      beforeFlush: (path) {
        if (p.basename(path) == 'operation.json') {
          throw FileSystemException(
            'Marker flush failed',
            path,
            const OSError('disk full', ERROR_DISK_FULL),
          );
        }
      },
    );
    expect(() => store.stage(_b, _operation), _incomplete);
    expect(staged(_b, 'operation.json').parent.existsSync(), isFalse);
    expect(staged(earlier.artifactId, 'manifest.json').readAsBytesSync(), old);
    expect(staged(live.artifactId, '0000.bin').readAsStringSync(), 'member');
    expect(
      published(
        '10000000-0000-4000-8000-000000000004',
        '0000.bin',
      ).readAsStringSync(),
      'member',
    );
    expect(source.readAsStringSync(), 'member');
  });

  test('stages equal bytes separately and records ordered digests', () async {
    final first = store.stage(_a, _operation);
    final second = store.stage(_b, '20000000-0000-4000-8000-000000000002');
    final start = await member(first);
    final end = await member(first, 1);
    final other = await member(second);
    expect((start.storedName, end.storedName), ('0000.bin', '0001.bin'));
    expect(
      [start, end, other].map((item) => (item.byteCount, item.sha256)),
      everyElement((6, _digest)),
    );
    expect(staged(_a, '0001.bin').readAsStringSync(), 'member');
    expect(staged(_b, '0000.bin').readAsStringSync(), 'member');
    expect(
      staged(_b, 'operation.json').readAsStringSync(),
      contains('20000000-0000-4000-8000-000000000002'),
    );
  });

  test('refuses a copy chunk past each byte budget', () async {
    const expected = ContentMember(
      ordinal: 0,
      sourceName: 'source.png',
      byteCount: 6,
      sha256: _digest,
    );
    for (final (id, budget, last) in [(_a, 5, 'mber'), (_b, 10, 'mber!')]) {
      final stage = store.stage(id, _operation);
      await expectLater(
        store.writeMember(
          stage,
          expected,
          Stream.fromIterable(['me'.codeUnits, last.codeUnits]),
          remainingBytes: budget,
        ),
        _incomplete,
      );
      expect(staged(id, '0000.bin').readAsStringSync(), 'me');
      expect(published(id, '0000.bin').existsSync(), isFalse);
    }
  });

  test('stops a staged copy at the injected deadline', () async {
    const expected = ContentMember(
      ordinal: 0,
      sourceName: 'source.png',
      byteCount: 6,
      sha256: _digest,
    );
    final stage = store.stage(_a, _operation);
    final chunks = StreamController<List<int>>();
    final waiting = Completer<void>();
    final expired = Completer<bool>();
    final copy = store.writeMember(
      stage,
      expected,
      chunks.stream,
      remainingBytes: 6,
      waitForRead: (read) {
        waiting.complete();
        return Future.any([read, expired.future]);
      },
    );
    final failure = expectLater(copy, _incomplete);
    await waiting.future;
    expired.completeError(TimeoutException('injected read deadline'));
    await failure;
    chunks.add('member'.codeUnits);
    await chunks.close();
    expect(staged(_a, '0000.bin').lengthSync(), 0);
    expect(published(_a, '0000.bin').existsSync(), isFalse);
  });

  test('refuses to overwrite an existing stage, member or manifest', () async {
    final stage = store.stage(_a, _operation);
    final first = await member(stage);
    store.writeManifest(stage, metadata: {'title': 'first'}, members: [first]);
    final before = staged(_a, 'manifest.json').readAsBytesSync();
    source.writeAsStringSync('different');
    expect(() => store.stage(_a, _operation), _incomplete);
    await expectLater(member(stage), _incomplete);
    expect(
      () => store.writeManifest(
        stage,
        metadata: {'title': 'second'},
        members: [first],
      ),
      _incomplete,
    );
    expect(staged(_a, '0000.bin').readAsStringSync(), 'member');
    expect(staged(_a, 'manifest.json').readAsBytesSync(), before);
    expect(staged(_a, 'operation.json').existsSync(), isTrue);
  });

  test(
    'publishes and reads exact bytes after reopening without the source',
    () async {
      final bytes = List<int>.generate(160000, (i) => i % 251);
      source.writeAsBytesSync(bytes);
      final manifest = await publish(_a);
      expect(manifest.operationId, _operation);
      expect(published(_a, 'operation.json').existsSync(), isFalse);
      expect(reserved(_a).existsSync(), isFalse);
      expect(Directory(p.join(library, 'staging', _a)).existsSync(), isFalse);
      source.deleteSync();
      final reopened = await AssetWeave.open(
        LibraryRef(library),
        channel: Channel.agent,
      );
      addTearDown(reopened.close);
      final contents = ContentStore(reopened.location.path);
      expect(contents.readOriginal(_a, 0), bytes);
      expect(contents.readOriginal(_a, 0), bytes);
    },
  );

  test(
    'one contender reserves and no contender replaces a destination',
    () async {
      final stage = await prepare(_a);
      final winner = store.reserve(_a);
      final contender = ContentStore(library);
      expect(() => contender.reserve(_a), _incomplete);
      final existing = published(_a, 'keep')..parent.createSync();
      existing.writeAsStringSync('first publication');
      expect(() => store.publish(stage, winner), _incomplete);
      expect(existing.readAsStringSync(), 'first publication');
      expect(staged(_a, '0000.bin').readAsStringSync(), 'member');
      store.release(winner);
      expect(reserved(_a).existsSync(), isFalse);
      expect(existing.readAsStringSync(), 'first publication');
      expect(staged(_a, 'manifest.json').existsSync(), isTrue);
    },
  );

  for (final fault in ['absent', 'wrong size', 'hard link', 'wrong name']) {
    test(
      'refuses unpublishable stages before removing the marker: $fault',
      () async {
        final stage = await prepare(_a);
        final bin = staged(_a, '0000.bin');
        final manifest = staged(_a, 'manifest.json');
        switch (fault) {
          case 'absent':
            bin.deleteSync();
          case 'wrong size':
            bin.writeAsStringSync('short');
          case 'hard link':
            bin.deleteSync();
            await _link('/H', bin.path, source.path);
          case 'wrong name':
            manifest.writeAsStringSync(
              manifest.readAsStringSync().replaceFirst('0000.bin', '0001.bin'),
            );
        }
        final reservation = store.reserve(_a);
        expect(() => store.publish(stage, reservation), _incomplete);
        expect(staged(_a, 'operation.json').existsSync(), isTrue);
        expect(published(_a, 'manifest.json').existsSync(), isFalse);
        expect(source.readAsStringSync(), 'member');
      },
    );
  }

  for (final extra in ['omitted member', 'stray file', 'junction']) {
    test(
      'refuses surplus staged members and unrelated entries: $extra',
      () async {
        final stage = await prepare(_a);
        final path = switch (extra) {
          'omitted member' => staged(_a, '0001.bin').path,
          'stray file' => staged(_a, 'unlisted.txt').path,
          _ => staged(_a, 'unlisted').path,
        };
        switch (extra) {
          case 'omitted member':
            await member(stage, 1);
          case 'stray file':
            File(path).writeAsStringSync('keep');
          case 'junction':
            await _link('/J', path, root.path);
            addTearDown(() {
              for (final entry in [path, published(_a, 'unlisted').path]) {
                if (FileSystemEntity.typeSync(entry, followLinks: false) !=
                    FileSystemEntityType.notFound) {
                  Directory(entry).deleteSync();
                }
              }
            });
        }
        final reservation = store.reserve(_a);
        expect(() => store.publish(stage, reservation), _incomplete);
        expect(staged(_a, 'operation.json').existsSync(), isTrue);
        expect(
          FileSystemEntity.typeSync(path, followLinks: false),
          isNot(FileSystemEntityType.notFound),
        );
        expect(published(_a, 'manifest.json').existsSync(), isFalse);
      },
    );
  }

  test('revalidates the markerless stage on explicit retry', () async {
    final stage = await prepare(_a);
    final reservation = store.reserve(_a);
    _whileDirectoryCannotMove(staged(_a, 'manifest.json').parent.path, () {
      expect(() => store.publish(stage, reservation), _incomplete);
      expect(reserved(_a).existsSync(), isTrue);
      expect(staged(_a, 'operation.json').existsSync(), isFalse);
    });
    expect(staged(_a, '0000.bin').readAsStringSync(), 'member');
    staged(_a, '0000.bin').writeAsStringSync('truncated');
    expect(() => store.publish(stage, reservation), _incomplete);
    expect(staged(_a, '0000.bin').readAsStringSync(), 'truncated');
    expect(published(_a, 'manifest.json').existsSync(), isFalse);
    staged(_a, '0000.bin').writeAsStringSync('member');
    store.publish(stage, reservation);
    expect(utf8.decode(store.readOriginal(_a, 0)), 'member');
  });

  test(
    'retains moved content and reservation on parent flush failure',
    () async {
      store = ContentStore(
        library,
        flushArtwork: (_) {
          throw const FileSystemException('Injected directory flush failure');
        },
      );
      final stage = await prepare(_a);
      final reservation = store.reserve(_a);
      expect(() => store.publish(stage, reservation), _incomplete);
      expect(reserved(_a).existsSync(), isTrue);
      expect(staged(_a, 'manifest.json').existsSync(), isFalse);
      expect(published(_a, 'operation.json').existsSync(), isFalse);
      expect(utf8.decode(store.readOriginal(_a, 0)), 'member');
    },
  );

  test('accepts equivalent manifests with a JCS fixture fingerprint', () async {
    const expected =
        '09ce7c12cbf6a73e9054ef3ba6e6c0f5a0be2dae1106c6c5a3fb0b64441f443c';
    final manifest = await publish(
      _a,
      metadata: {
        'z': [
          {'b': 1e-7, 'a': -0.0},
          4.50,
        ],
        '\uE000': 'private',
        '😀': 'astral',
        '10': 'ten',
        '2': 'two',
      },
    );
    expect(manifest.fingerprint, expected);
    final raw = jsonDecode(
      published(_a, 'manifest.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final reordered = {
      for (final key in raw.keys.toList().reversed) key: raw[key],
      'artifactId': _b,
    };
    final alternative = published(_b, 'manifest.json')..parent.createSync();
    alternative.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(reordered),
    );
    expect(store.readManifest(_b).fingerprint, expected);
    expect(store.readManifest(_b).members.single.storedName, '0000.bin');
  });

  test('canonicalizes large metadata numbers as binary64', () async {
    const expected =
        '25e24b5bb32280b366a301d8ccfa30fc418deb51076c797120231549a17419b5';
    expect(
      (await publish(_a, metadata: {'large': 9007199254740993})).fingerprint,
      expected,
    );
    final file = published(_a, 'manifest.json');
    file.writeAsStringSync(
      file.readAsStringSync().replaceFirst(
        '9007199254740992',
        '9007199254740993',
      ),
    );
    expect(store.readManifest(_a).fingerprint, expected);
  });

  test('refuses oversized, malformed or changed manifests', () async {
    await publish(_a);
    final file = published(_a, 'manifest.json');
    final good = file.readAsStringSync();
    for (final tampered in [
      '${' ' * (384 * 1024)}$good',
      '{',
      good.replaceFirst('"schema":1', '"schema":2'),
      good.replaceFirst(_a, _b),
      good.replaceFirst('0000.bin', '0001.bin'),
      good.replaceFirst('"ordinal":0', '"ordinal":1'),
      good.replaceFirst('"metadata":{}', '"metadata":{"note":"changed"}'),
      good.replaceFirst('"schema":1', r'"schema":2,"sch\u0065ma":1'),
      good.replaceFirst('"metadata":{}', r'"metadata":{"note":"\ud800"}'),
      good.replaceFirst('"metadata":{}', '"metadata":{"count":1e999}'),
    ]) {
      file.writeAsStringSync(tampered);
      expect(() => store.readManifest(_a), _unavailable);
    }
  });

  test('keeps the not-found reason of a missing manifest', () {
    final reasons = [ERROR_SUCCESS, ERROR_FILE_NOT_FOUND];
    expect(
      () => readContentFile(
        published(_a, 'manifest.json').path,
        (length, _) => length,
        createFile: (_, _, _, _, _, _, _) => Win32Result(
          value: INVALID_HANDLE_VALUE,
          error: reasons.removeAt(0),
        ),
      ),
      throwsA(
        isA<FileSystemException>().having(
          (error) => error.osError?.errorCode,
          'reason',
          ERROR_FILE_NOT_FOUND,
        ),
      ),
    );
    expect(reasons, isEmpty);
  });

  test(
    'writes one bounded original chunk at a time and cleans failed output',
    () async {
      final handle = source.openSync(mode: FileMode.append);
      try {
        handle.truncateSync(128 << 20);
      } finally {
        handle.closeSync();
      }
      final member = (await publish(_a)).members.single;
      final path = '${source.path}.copy';
      var active = 0, peak = 0, largest = 0, total = 0;
      void copy({required bool fail}) => writeNewOriginal(path, (write) {
        store.copyRegisteredMember(_a, member, (buffer, count) {
          active++;
          if (active > peak) peak = active;
          if (buffer.length > largest) largest = buffer.length;
          write(buffer, count);
          total += count;
          active--;
          if (fail) throw const FileSystemException('Disk full');
        });
      });
      expect(() => copy(fail: true), throwsA(isA<FileSystemException>()));
      expect(File(path).existsSync(), isFalse);
      expect(total, 64 << 10);
      total = 0;
      copy(fail: false);
      expect((total, largest, peak), (128 << 20, 64 << 10, 1));
      expect(
        (await sha256.bind(File(path).openRead()).single).toString(),
        member.sha256,
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'verifies every chunk above the inline cap without retaining a member',
    () async {
      const cap = 32 << 20;
      final file = source.openSync(mode: FileMode.append);
      try {
        file.truncateSync(cap + 1);
      } finally {
        file.closeSync();
      }
      final manifest = await publish(_a);
      var total = 0, chunks = 0, largest = 0;
      final original = store.verifyPublished(
        manifest,
        originalOrdinal: 0,
        originalByteLimit: cap,
        onChunk: (buffer, count) {
          chunks++;
          total += count;
          if (buffer.length > largest) {
            largest = buffer.length;
          }
        },
      );
      expect(original, isNull);
      expect(total, cap + 1);
      expect(chunks, greaterThan(1));
      expect(largest, lessThanOrEqualTo(64 << 10));
      final changed = published(
        _a,
        '0000.bin',
      ).openSync(mode: FileMode.writeOnlyAppend);
      try {
        changed.setPositionSync(cap);
        changed.writeByteSync(9);
      } finally {
        changed.closeSync();
      }
      expect(
        () => store.verifyPublished(
          manifest,
          originalOrdinal: 0,
          originalByteLimit: cap,
        ),
        _unavailable,
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test('refuses linked, absent and corrupted originals', () async {
    await publish(_a);
    final bin = published(_a, '0000.bin');
    bin.writeAsStringSync('change');
    expect(() => store.readOriginal(_a, 0), _unavailable);
    expect(() => store.verifyMember(_a, 0), _unavailable);
    bin.writeAsStringSync('size');
    expect(() => store.readOriginal(_a, 0), _unavailable);
    bin.deleteSync();
    expect(() => store.readOriginal(_a, 0), _unavailable);
    Directory(bin.path).createSync();
    expect(() => store.readOriginal(_a, 0), _unavailable);
    Directory(bin.path).deleteSync();
    await _link('/H', bin.path, source.path);
    expect(() => store.readOriginal(_a, 0), _unavailable);
    bin.deleteSync();
    await _link('/J', bin.path, root.path);
    addTearDown(() => Directory(bin.path).deleteSync());
    expect(() => store.readOriginal(_a, 0), _unavailable);
  });

  test('reads the operation ID of an interrupted markerless stage', () async {
    final stage = await prepare(_a);
    final reservation = store.reserve(_a);
    _whileDirectoryCannotMove(staged(_a, 'manifest.json').parent.path, () {
      expect(() => store.publish(stage, reservation), _incomplete);
    });
    final report = await ContentStore(library).reconcile();
    expect(
      report.incompleteStaging,
      unorderedEquals([
        (name: _a, operationId: _operation),
        (name: '.reserve-$_a', operationId: null),
      ]),
    );
    expect(report.publishedOrphans, isEmpty);
    expect(staged(_a, 'manifest.json').existsSync(), isTrue);
    expect(staged(_a, 'operation.json').existsSync(), isFalse);
  });

  test('reconciles the supplied registration set without writing', () async {
    const orphan = '10000000-0000-4000-8000-000000000003';
    const stagedId = '10000000-0000-4000-8000-000000000004';
    const missing = '10000000-0000-4000-8000-000000000005';
    const wrongIdentity = '10000000-0000-4000-8000-000000000006';
    const differentOperation = '20000000-0000-4000-8000-000000000006';
    final first = await publish(_a);
    final second = await publish(_b);
    await publish(orphan);
    final wrong = await publish(wrongIdentity);
    published(_b, '0000.bin').deleteSync();
    store.stage(stagedId, _operation);
    store.reserve(stagedId);

    Map<String, String?> snapshot() => {
      for (final entity in Directory(
        library,
      ).listSync(recursive: true, followLinks: false))
        p.relative(entity.path, from: library): entity is File
            ? base64Encode(entity.readAsBytesSync())
            : null,
    };
    final before = snapshot();
    final report = await store.reconcile(
      registered: {
        _a: (operationId: _operation, fingerprint: first.fingerprint),
        _b: (operationId: _operation, fingerprint: second.fingerprint),
        missing: (operationId: _operation, fingerprint: _digest),
        wrongIdentity: (
          operationId: differentOperation,
          fingerprint: wrong.fingerprint,
        ),
      },
    );
    expect(
      report.incompleteStaging,
      unorderedEquals([
        (name: stagedId, operationId: _operation),
        (name: '.reserve-$stagedId', operationId: null),
      ]),
    );
    expect(report.publishedOrphans, [(name: orphan, operationId: _operation)]);
    expect(
      report.unavailableRegistered,
      unorderedEquals([
        (name: _b, operationId: _operation),
        (name: missing, operationId: _operation),
        (name: wrongIdentity, operationId: differentOperation),
      ]),
    );
    expect(snapshot(), before);
  });

  test(
    'refuses registered content under a different valid fingerprint',
    () async {
      await publish(_a, metadata: {'title': 'preserved manifest'});
      final report = await store.reconcile(
        registered: {_a: (operationId: _operation, fingerprint: _digest)},
      );
      expect(report.publishedOrphans, isEmpty);
      expect(report.unavailableRegistered, [
        (name: _a, operationId: _operation),
      ]);
    },
  );

  test('reports a moved orphan and its leftover reservation in separate categories', () async {
    store = ContentStore(
      library,
      flushArtwork: (_) {
        throw const FileSystemException('Injected directory flush failure');
      },
    );
    final stage = await prepare(_a);
    final reservation = store.reserve(_a);
    expect(() => store.publish(stage, reservation), _incomplete);
    final report = await store.reconcile();
    expect(report.incompleteStaging, [
      (name: '.reserve-$_a', operationId: null),
    ]);
    expect(report.publishedOrphans, [(name: _a, operationId: _operation)]);
  });

  test(
    'keeps unknown artwork names without trusting links or stray markers',
    () async {
      const corrupt = '10000000-0000-4000-8000-000000000003';
      const strayOperation = '20000000-0000-4000-8000-000000000008';
      await publish(_a);
      published(
        _a,
        'operation.json',
      ).writeAsStringSync('{"operationId":"$strayOperation"}');
      final linked = published(_b, 'manifest.json').parent;
      await _link(
        '/J',
        linked.path,
        published(_a, 'manifest.json').parent.path,
      );
      addTearDown(linked.deleteSync);
      final invalid = published(corrupt, 'manifest.json')..parent.createSync();
      invalid.writeAsStringSync('{');
      published(
        corrupt,
        'operation.json',
      ).writeAsStringSync('{"operationId":"$strayOperation"}');
      published('unidentified', 'manifest.json').parent.createSync();
      final report = await store.reconcile();
      expect(
        report.publishedOrphans,
        unorderedEquals([
          (name: _a, operationId: _operation),
          (name: _b, operationId: null),
          (name: corrupt, operationId: null),
          (name: 'unidentified', operationId: null),
        ]),
      );
      expect(invalid.readAsStringSync(), '{');
    },
  );

  test(
    'leaves same-size edits to explicit verification and original reads',
    () async {
      final manifest = await publish(_a);
      published(_a, '0000.bin').writeAsStringSync('change');
      final report = await store.reconcile(
        registered: {
          _a: (operationId: _operation, fingerprint: manifest.fingerprint),
        },
      );
      expect(report.publishedOrphans, isEmpty);
      expect(report.unavailableRegistered, isEmpty);
      expect(() => store.verifyMember(_a, 0), _unavailable);
      expect(() => store.readOriginal(_a, 0), _unavailable);
    },
  );
}

Future<void> _link(String flag, String path, String target) async {
  final result = await Process.run('cmd.exe', [
    '/d',
    '/c',
    'mklink',
    flag,
    path,
    target,
  ]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
}

void _whileDirectoryCannotMove(String path, void Function() run) =>
    using((arena) {
      final lock = CreateFile(
        PCWSTR(path.toNativeUtf16(allocator: arena)),
        GENERIC_READ,
        FILE_SHARE_READ | FILE_SHARE_WRITE,
        null,
        OPEN_EXISTING,
        FILE_FLAG_BACKUP_SEMANTICS,
        null,
      );
      expect(
        lock.value,
        isNot(INVALID_HANDLE_VALUE),
        reason: 'Win32 error ${lock.error}',
      );
      try {
        run();
      } finally {
        CloseHandle(lock.value);
      }
    });
