@TestOn('windows')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'fixtures/capture_fixture.dart';
import 'fixtures/cloud_sources.dart';

void main() {
  late CaptureFixture f;
  setUp(() async => f = await CaptureFixture.open());

  test('preserves stable sources without leaking handle facts', () async {
    final other = f.file('other.png', 'another member');
    final service = f.service(await f.connect());
    final result = await service.capture(
      f.input(
        kind: 'png-sequence',
        sources: [FileSource(other.path), FileSource(f.source.path)],
      ),
    );
    final artifact = result.artifact!;
    expect(artifact.members.map((member) => member.sourceName), [
      'other.png',
      'private source.png',
    ]);
    expect(
      f.core.readArtifactOriginal(artifact.id, 0),
      'another member'.codeUnits,
    );
    expect(f.core.readArtifactOriginal(artifact.id, 1), 'artwork'.codeUnits);
    for (final serialized in [
      jsonEncode(result),
      f.published(artifact.id, 'manifest.json').readAsStringSync(),
    ]) {
      expect(serialized, isNot(contains(f.root.path)));
      expect(serialized, isNot(contains('fileId')));
      expect(serialized, isNot(contains('lastWriteTime')));
    }
  });

  test('rejects same-byte replacement and metadata changes', () async {
    for (final (operation, duringRead) in [(1, false), (2, true)]) {
      final source = f.file('stable-$operation.png')
        ..setLastModifiedSync(captureTime);
      final replacement = f.file('replacement-$operation.png')
        ..setLastModifiedSync(source.lastModifiedSync());
      var changed = false;
      final service = f.service(
        await f.connect(),
        waitForRead: (read) async {
          final hasBytes = await read;
          if (!changed && hasBytes == duringRead) {
            changed = true;
            if (duringRead) {
              source.setLastModifiedSync(
                captureTime.add(const Duration(seconds: 10)),
              );
            } else {
              source.renameSync(p.join(f.root.path, 'original-$operation.png'));
              replacement.renameSync(source.path);
            }
          }
          return hasBytes;
        },
      );
      await expectLater(
        service.capture(
          f.input(operation: operation, sources: [FileSource(source.path)]),
        ),
        sourceFailure('changed', 0),
      );
      expect(f.core.listArtifacts(f.asset.id).items, isEmpty);
      expect(
        (await f.core.captureOperation(operationId(operation))).status,
        CaptureStatus.absent,
      );
    }
  });

  test('preserves a hydrated placeholder from a temporary sync root', () async {
    final cloud = CloudSources.open(f.root);
    addTearDown(cloud.close);
    expect(CloudSources.localBytes(cloud.hydrated), CloudSources.bytes.length);
    final result = await f.core.captureFiles(
      f.input(sources: [FileSource(cloud.hydrated)]),
    );
    expect(
      f.core.readArtifactOriginal(result.artifactId!, 0),
      CloudSources.bytes,
    );
  });

  test('rejects links and unavailable or partial placeholders', () async {
    final cloud = CloudSources.open(f.root);
    addTearDown(cloud.close);
    final link = Link(p.join(f.root.path, 'link.png'))
      ..createSync(f.source.path);
    expect(
      CloudSources.localBytes(cloud.partial),
      CloudSources.bytes.length ~/ 2,
    );
    expect(CloudSources.localBytes(cloud.dehydrated), 0);
    for (final path in [cloud.partial, cloud.dehydrated]) {
      expect(captureSourceAttributes(path), (
        directory: false,
        size: CloudSources.bytes.length,
      ));
    }
    for (final path in [link.path, cloud.partial, cloud.dehydrated]) {
      await expectLater(
        f.core.captureFiles(f.input(sources: [FileSource(path)])),
        sourceFailure('unreadable', 0),
      );
    }
    expect(
      CloudSources.localBytes(cloud.partial),
      CloudSources.bytes.length ~/ 2,
    );
    expect(CloudSources.localBytes(cloud.dehydrated), 0);
    expect(f.hasStaging, isFalse);
    expect(f.core.listArtifacts(f.asset.id).items, isEmpty);
  });

  test('stage-side failure is not a source failure', () async {
    var passes = 0;
    final service = f.service(
      await f.connect(),
      openSource: (_) {
        if (++passes == 2) {
          final stage = Directory(p.join(f.ref.path, 'staging'))
              .listSync()
              .whereType<Directory>()
              .single;
          Directory(p.join(stage.path, '0000.bin')).createSync();
        }
        return Stream.value([1]);
      },
    );
    await expectLater(
      service.capture(f.input()),
      throwsA(
        captureError(AssetWeaveErrorCode.incompleteCapture).having(
          (error) => error.toJson().keys,
          'error fields',
          isNot(anyOf(contains('reason'), contains('memberOrdinal'))),
        ),
      ),
    );
    expect(f.hasStaging, isTrue);
    expect(f.hasArtwork, isFalse);
    expect(f.core.listArtifacts(f.asset.id).items, isEmpty);
  });

  test('stops pre-hash and immediately releases the operation lock', () async {
    final chunks = StreamController<List<int>>();
    final pendingRead = Completer<void>();
    final service = f.service(
      await f.connect(),
      openSource: (_) => chunks.stream,
      waitForRead: (read) {
        pendingRead.complete();
        return read;
      },
    );
    final control = CaptureControl();
    final stopped = expectLater(
      service.capture(f.input(), control: control),
      throwsA(isA<CaptureStopped>()),
    );
    await pendingRead.future;
    control.stop();
    await stopped;
    final status = await f.core.captureOperation(operationId(1));
    expect(status.status, CaptureStatus.absent);
    expect(f.hasStaging, isFalse);
    chunks.add([42]);
    await chunks.close();
    expect(
      (await f.core.captureFiles(f.input())).status,
      CaptureStatus.committed,
    );
  }, timeout: captureHangGuard);

  test('does not stop once copying starts', () async {
    final copying = Completer<void>();
    final resume = Completer<void>();
    var pass = 0;
    final service = f.service(
      await f.connect(),
      openSource: (_) async* {
        if (++pass == 2) {
          copying.complete();
          await resume.future;
        }
        yield 'artwork'.codeUnits;
      },
    );
    final control = CaptureControl();
    final result = service.capture(f.input(), control: control);
    await copying.future;
    control.stop();
    resume.complete();
    final committed = await result;
    expect(committed.status, CaptureStatus.committed);
    expect(
      f.core.readArtifactOriginal(committed.artifactId!, 0),
      'artwork'.codeUnits,
    );
  }, timeout: captureHangGuard);
}
