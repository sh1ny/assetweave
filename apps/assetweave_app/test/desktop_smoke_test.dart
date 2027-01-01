import 'dart:async';
import 'dart:io';

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/desktop_smoke.dart';
import 'package:assetweave_app/src/media/model_smoke.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Clock extends Fake implements Stopwatch {
  @override
  int elapsedMicroseconds = 0;
}

void main() {
  testWidgets('Frame proof is off unless explicitly enabled', (tester) async {
    final lines = <String>[];
    final binding = tester.binding;
    final callbacks = binding.transientCallbackCount;
    for (final flag in [null, '', '0', 'true', '01']) {
      startFrameProof(binding, flag, write: lines.add);
    }
    await tester.pump(const Duration(seconds: 2));
    expect(binding.transientCallbackCount, callbacks);
    expect(lines, isEmpty);
  });

  testWidgets('Frame proof reports the worst gap per interval and stops', (
    tester,
  ) async {
    final clock = _Clock();
    final lines = <String>[];
    final binding = tester.binding;
    final callbacks = binding.transientCallbackCount;
    startFrameProof(binding, '1', write: lines.add, clock: clock);
    for (final value in [10000, 300000, 1040000, 900000000]) {
      clock.elapsedMicroseconds = value;
      await tester.pump();
    }
    expect(lines, ['1040000,3,740000', '900000000,1,898960000']);
    expect(binding.transientCallbackCount, callbacks);
  });

  testWidgets('A closed diagnostic pipe stops recording, not the app', (
    tester,
  ) async {
    final clock = _Clock();
    final callbacks = tester.binding.transientCallbackCount;
    startFrameProof(
      tester.binding,
      '1',
      clock: clock,
      write: (_) {
        throw const FileSystemException('Pipe closed');
      },
    );
    clock.elapsedMicroseconds = 1100000;
    await tester.pump();
    expect(tester.binding.transientCallbackCount, callbacks);
  });
  late Directory scratch;
  setUp(() async {
    scratch = await Directory.systemTemp.createTemp('desktop smoke test ');
    addTearDown(() => scratch.delete(recursive: true));
  });

  test(
    'waits for render and close, then deletes the temporary library',
    () async {
      final opened = Completer<String>();
      final rendered = Completer<CatalogState>();
      final allowRender = Completer<void>();
      final closing = Completer<void>();
      final allowClose = Completer<void>();
      final result = runDesktopSmoke(
        tempRoot: scratch,
        connect: (ref) async {
          final file = File.fromUri(Directory(ref.path).uri.resolve('open'));
          await file.writeAsString('temporary catalog');
          opened.complete(ref.path);
          return _Host(ref.path, () async {
            closing.complete();
            await allowClose.future;
          });
        },
        render: (session) async {
          rendered.complete(session.state);
          await allowRender.future;
        },
      );
      final library = Directory(await opened.future);
      expect(await rendered.future, CatalogState.ready);
      expect(closing.isCompleted, isFalse);
      allowRender.complete();
      await closing.future;
      expect(await library.exists(), isTrue);
      allowClose.complete();
      expect(await result, 0);
      expect(await scratch.list().isEmpty, isTrue);
    },
  );

  test('open, render, and close failures return distinct statuses', () async {
    var opens = 0;
    expect(
      await runDesktopSmoke(
        tempRoot: scratch,
        connect: (_) async {
          opens++;
          throw const CoreBusy();
        },
        render: (_) async => fail('A busy library must never render'),
      ),
      10,
    );
    expect(opens, 1);
    expect(await scratch.list().isEmpty, isTrue);

    var closed = false;
    expect(
      await runDesktopSmoke(
        tempRoot: scratch,
        connect: (ref) async => _Host(ref.path, () async => closed = true),
        render: (_) async => throw StateError('render report'),
      ),
      11,
    );
    expect(closed, isTrue);
    expect(await scratch.list().isEmpty, isTrue);

    expect(
      await runDesktopSmoke(
        tempRoot: scratch,
        connect: (ref) async =>
            _Host(ref.path, () async => throw StateError('close report')),
        render: (_) async {},
      ),
      12,
    );
    expect(await scratch.list().single, isA<Directory>());
  });
}

final class _Host extends Fake implements CoreHost {
  _Host(this.path, this._close);

  @override
  final String path;
  final Future<void> Function() _close;

  @override
  Future<ProjectWindow> window(int depth, String? selectedId) async =>
      const ProjectWindow([], null, 0, null);

  @override
  Future<RecoveryCounts> reconcileContent() async => const RecoveryCounts();

  @override
  Future<void> close() => _close();
}
