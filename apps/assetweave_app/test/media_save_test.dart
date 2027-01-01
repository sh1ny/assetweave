import 'dart:io';
import 'dart:typed_data';

import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/media/media_commands.dart';
import 'package:assetweave_app/src/media/media_save.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:win32/win32.dart';

/// Fails once for each of [reasons], then opens for real.
CreateFileFunction _failedOpens(List<WIN32_ERROR> reasons) =>
    (path, access, share, security, disposition, flags, template) =>
        reasons.isEmpty
        ? CreateFile(
            path,
            access,
            share,
            security,
            disposition,
            flags,
            template,
          )
        : Win32Result(value: INVALID_HANDLE_VALUE, error: reasons.removeAt(0));

void main() {
  late Directory root;
  late Directory output;
  late AssetWeave core;
  late LibraryRef ref;
  late ProjectRecord project;
  late AssetRecord asset;
  var operation = 0;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('assetweave save original ');
    ref = LibraryRef(root.uri.resolve('library').toFilePath());
    final now = DateTime.utc(2026, 12, 4);
    core = await AssetWeave.open(ref, channel: Channel.app, clock: () => now);
    project = core.createProject(CreateProjectInput(name: 'Harbor'));
    asset = core.createAsset(project.id, CreateCatalogInput(name: 'Gear'));
    output = Directory.fromUri(root.uri.resolve('output/'))..createSync();
    addTearDown(() {
      core.close();
      root.deleteSync(recursive: true);
    });
  });

  Future<ArtifactRecord> capture(List<String> labels, {int? length}) async {
    final i = ++operation;
    final files = [
      for (final (ordinal, label) in labels.indexed)
        FileSource(
          (File.fromUri(
            root.uri.resolve('source-$ordinal'),
          )..writeAsBytesSync([5, ordinal, 0, 7])).path,
          sourceName: label,
        ),
    ];
    if (length != null) {
      final handle = File(files.last.path).openSync(mode: FileMode.append);
      try {
        handle.truncateSync(length);
      } finally {
        handle.closeSync();
      }
    }
    final art = (await core.captureFiles(
      CaptureInput(
        operationId: '4da3438f-d9ce-4be6-b920-${'$i'.padLeft(12, '0')}',
        projectId: project.id,
        assetId: asset.id,
        kind: files.length == 1 ? 'opaque' : 'png-sequence',
        name: 'Artwork $i',
        sources: files,
      ),
    )).artifact!;
    for (final source in files) {
      File(source.path).deleteSync();
    }
    return art;
  }

  Future<int?> save(
    ArtifactRecord art,
    OriginalDestination? dest, {
    Future<Uint8List> Function(ContentMember)? read,
  }) => saveOriginalFiles(
    libraryPath: ref.path,
    artwork: art,
    choose: (_, _) async => dest,
    verify: () => core.verifyArtworkForSave(art.id),
    read: read ?? (member) => core.readArtworkMemberForSave(art.id, member),
  );

  File out(String leaf) => File.fromUri(output.uri.resolve(leaf));

  test(
    'Large files: Save at the limit',
    () async {
      const size = 128 << 20;
      final art = await capture(['opaque.bin'], length: size);
      final target = out('export.bin');
      final host = await IsolateCoreHost.open(ref: ref);
      addTearDown(host.close);
      var largest = 0;
      final result = await saveOriginalFiles(
        libraryPath: ref.path,
        artwork: art,
        choose: (_, _) async => OriginalDestination(target.path),
        verify: () => host.media(VerifyOriginals(art.id)),
        read: (member) async {
          final bytes = await host.media(ReadOriginalForSave(art.id, member));
          largest = bytes.length;
          return bytes;
        },
      );
      expect(result, 1);
      expect(target.lengthSync(), size);
      expect(
        (await sha256.bind(target.openRead()).single).toString(),
        art.members.single.sha256,
      );
      expect(
        largest,
        lessThanOrEqualTo(64 << 10),
        reason: 'Largest response delivered to the window',
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
    skip: !Platform.isWindows,
  );

  test('Large files: Fail after writing starts', () async {
    final art = await capture(['first.bin', 'last.bin'], length: (2 << 16) + 1);
    await expectLater(
      save(
        art,
        OriginalDestination(output.path),
        read: (member) async {
          if (member.ordinal == 1) {
            final stored = File.fromUri(
              Directory(ref.path).uri.resolve('artwork/${art.id}/0001.bin'),
            );
            final file = stored.openSync(mode: FileMode.append);
            try {
              file.setPositionSync(member.byteCount - 1);
              file.writeByteSync(9);
            } finally {
              file.closeSync();
            }
          }
          return core.readArtworkMemberForSave(art.id, member);
        },
      ),
      throwsA(
        isA<OriginalSaveError>()
            .having((e) => e.completed, 'saved', 1)
            .having((e) => e.damaged, 'damaged', true),
      ),
    );
    expect(out('first.bin').readAsBytesSync(), [5, 0, 0, 7]);
    expect(output.listSync().map((entry) => entry.path), [
      out('first.bin').path,
    ]);
  }, skip: !Platform.isWindows);

  test(
    'saves intact unpreviewable originals and ordered sequence names',
    () async {
      final opaque = await capture(['original.bin']);
      expect(
        await save(opaque, OriginalDestination(out('renamed.bin').path)),
        1,
      );
      expect(out('renamed.bin').readAsBytesSync(), [5, 0, 0, 7]);
      final sequence = await capture(['frame 2.png', 'frame 1.png']);
      expect(await save(sequence, OriginalDestination(output.path)), 2);
      expect(out('frame%202.png').readAsBytesSync(), [5, 0, 0, 7]);
      expect(out('frame%201.png').readAsBytesSync(), [5, 1, 0, 7]);
    },
    skip: !Platform.isWindows,
  );

  test(
    'refuses invalid colliding or occupied sequence targets before writing',
    () async {
      for (final labels in [
        ['safe.png', 'CON.png'],
        ['safe.png', 'name.'],
        ['Case.png', 'case.png'],
      ]) {
        final art = await capture(labels);
        await expectLater(
          save(art, OriginalDestination(output.path)),
          throwsA(isA<OriginalSaveError>()),
        );
        expect(output.listSync(), isEmpty);
      }
      final art = await capture(['safe.png', 'existing.png']);
      out('existing.png').writeAsStringSync('keep');
      await expectLater(
        save(art, OriginalDestination(output.path)),
        throwsA(isA<OriginalSaveError>()),
      );
      expect(out('safe.png').existsSync(), isFalse);
      expect(out('existing.png').readAsStringSync(), 'keep');
    },
    skip: !Platform.isWindows,
  );

  test(
    'replaces only a confirmed file and preserves it on pre-promotion failure',
    () async {
      final art = await capture(['source.bin']);
      final target = out('output.bin')..writeAsStringSync('keep');
      await expectLater(
        save(art, OriginalDestination(target.path)),
        throwsA(isA<OriginalSaveError>()),
      );
      final approved = OriginalDestination(
        target.path,
        overwrite: originalFileIdentity(target.path),
      );
      await expectLater(
        save(
          art,
          approved,
          read: (_) async => throw const AssetWeaveError(
            AssetWeaveErrorCode.contentUnavailable,
            'Damaged.',
          ),
        ),
        throwsA(isA<OriginalSaveError>()),
      );
      expect(target.readAsStringSync(), 'keep');
      final different = out('different.bin')..writeAsStringSync('new entry');
      final backup = out('backup.bin');
      await expectLater(
        save(
          art,
          approved,
          read: (member) async {
            target.renameSync(backup.path);
            different.renameSync(target.path);
            return core.readArtworkMemberForSave(art.id, member);
          },
        ),
        throwsA(isA<OriginalSaveError>()),
      );
      expect(target.readAsStringSync(), 'new entry');
      expect(backup.readAsStringSync(), 'keep');
      target.deleteSync();
      backup.renameSync(target.path);
      expect(await save(art, approved), 1);
      expect(target.readAsBytesSync(), [5, 0, 0, 7]);
    },
    skip: !Platform.isWindows,
  );

  test('looks up a destination again when the reason is lost', () {
    final missing = [ERROR_SUCCESS, ERROR_FILE_NOT_FOUND];
    expect(
      originalFileIdentity(
        out('new.bin').path,
        createFile: _failedOpens(missing),
      ),
      isNull,
    );
    expect(missing, isEmpty);
    final existing = out('existing.bin')..writeAsStringSync('keep');
    expect(
      originalFileIdentity(
        existing.path,
        createFile: _failedOpens([ERROR_SUCCESS]),
      ),
      allOf(isNotNull, originalFileIdentity(existing.path)),
    );
  }, skip: !Platform.isWindows);

  test('refuses a destination when the reason is lost twice', () {
    final existing = out('existing.bin')..writeAsStringSync('keep');
    for (final reasons in [
      [ERROR_SUCCESS, ERROR_SUCCESS],
      [ERROR_ACCESS_DENIED],
    ]) {
      expect(
        () => originalFileIdentity(
          existing.path,
          createFile: _failedOpens(reasons),
        ),
        throwsA(isA<OriginalSaveError>()),
      );
    }
  }, skip: !Platform.isWindows);

  test('refuses a destination inside the library including an alias', () async {
    final art = await capture(['source.bin']);
    final direct = File.fromUri(Directory(ref.path).uri.resolve('no.bin'));
    await expectLater(
      save(art, OriginalDestination(direct.path)),
      throwsA(isA<OriginalSaveError>()),
    );
    expect(direct.existsSync(), isFalse);
    final alias = Directory.fromUri(root.uri.resolve('alias/'));
    final made = Process.runSync('cmd.exe', [
      '/d',
      '/c',
      'mklink',
      '/J',
      alias.path,
      ref.path,
    ]);
    expect(made.exitCode, 0, reason: '${made.stderr}');
    try {
      final target = File.fromUri(alias.uri.resolve('no.bin'));
      await expectLater(
        save(art, OriginalDestination(target.path)),
        throwsA(isA<OriginalSaveError>()),
      );
      expect(direct.existsSync(), isFalse);
    } finally {
      Link(alias.path).deleteSync();
    }
  }, skip: !Platform.isWindows);

  test('keeps completed sequence files after a late collision', () async {
    final art = await capture(['one.png', 'two.png', 'three.png']);
    await expectLater(
      save(
        art,
        OriginalDestination(output.path),
        read: (member) async {
          if (member.ordinal == 2) {
            out('three.png').writeAsStringSync('new file');
          }
          return core.readArtworkMemberForSave(art.id, member);
        },
      ),
      throwsA(
        isA<OriginalSaveError>().having((e) => e.completed, 'completed', 2),
      ),
    );
    expect(out('one.png').readAsBytesSync(), [5, 0, 0, 7]);
    expect(out('two.png').readAsBytesSync(), [5, 1, 0, 7]);
    expect(out('three.png').readAsStringSync(), 'new file');
    expect(output.listSync(), hasLength(3));
  }, skip: !Platform.isWindows);

  test('writes nothing on cancellation or verified content loss', () async {
    final art = await capture(['source.bin']);
    expect(await save(art, null), isNull);
    File.fromUri(Directory(ref.path).uri.resolve('artwork/${art.id}/0000.bin'))
        .deleteSync();
    await expectLater(
      save(art, OriginalDestination(out('out.bin').path)),
      throwsA(
        isA<OriginalSaveError>().having((err) => err.damaged, 'damaged', true),
      ),
    );
    expect(output.listSync(), isEmpty);
  }, skip: !Platform.isWindows);
}
