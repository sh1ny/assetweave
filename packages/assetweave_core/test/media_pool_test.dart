@TestOn('windows')
library;

import 'dart:async';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/media/media_runtime.dart';
import 'package:assetweave_core/src/media/media_worker.dart';
import 'package:test/test.dart';

import 'fixtures/capture_fixture.dart';
import 'media_test.dart' show mediaFixture;

void main() {
  test('cancels expired work and keeps the permit until exit', () async {
    final clock = _Deadlines();
    final pool = MediaWorkQueue<int>(scheduleDeadline: clock.schedule);
    final started = <int>[];
    final workers = {
      for (var index = 0; index < 19; index++) index: _Worker<int>(),
    };
    final futures = [
      for (var index = 0; index < 19; index++)
        pool.submit(() {
          started.add(index);
          return workers[index]!;
        }),
    ];
    expect(await futures.last, isNull);
    expect(started, [0, 1]);
    clock.expire(0);
    clock.expire(2);
    expect(await futures[0], isNull);
    expect(await futures[2], isNull);
    expect(workers[0]!.cancelled, isTrue);
    expect(started, [0, 1]);
    workers[0]!.exit.complete();
    await Future<void>.value();
    expect(started, [0, 1, 3]);
    expect(workers[2]!.cancelled, isFalse);
    for (final (id, future) in futures.indexed.skip(1).take(17)) {
      if (id == 2) continue;
      workers[id]!.result.complete(id);
      workers[id]!.exit.complete();
      expect(await future, id);
    }
  });

  test('a failed decoder keeps its permit until exit', () async {
    final queue = MediaWorkQueue<int>();
    final first = _Worker<int>();
    final second = _Worker<int>();
    final third = _Worker<int>();
    final started = Completer<void>();
    final failed = queue.submit(() => first);
    final held = queue.submit(() => second);
    final next = queue.submit(() {
      started.complete();
      return third;
    });
    first.result.completeError(StateError('decoder failed'));
    await expectLater(failed, throwsStateError);
    expect(started.isCompleted, isFalse);
    first.exit.complete();
    await started.future;
    second.result.complete(2);
    third.result.complete(3);
    second.exit.complete();
    third.exit.complete();
    expect(await Future.wait([held, next]), [2, 3]);
  });

  test('refuses verification saturation without opening artwork', () async {
    final entered = <Completer<void>>[];
    final active = Completer<void>();
    final runtime = MediaRuntime(
      beforeVerify: () {
        final proceed = Completer<void>();
        entered.add(proceed);
        if (entered.length == 2) active.complete();
        return proceed.future;
      },
    );
    final (f, core, id) = await _open(runtime, count: 2);
    final held = List.generate(18, (_) => core.describeMedia(id));
    await active.future;
    f.published(id, 'manifest.json').deleteSync();
    final busy = await core.describeMedia(id);
    expect(busy.integrity, MediaIntegrity.unchecked);
    expect(
      busy.members.map((m) => (m.reason, m.detail)),
      List.filled(2, (MediaReason.decodeLimit, MediaLimit.busy)),
    );
    final thumb = await core.readMediaThumbnail(id, maxWidth: 8, maxHeight: 8);
    final preview = await core.readMediaPreview(id, 1);
    expect(
      (thumb.member?.reason, thumb.member?.detail, thumb.pixels),
      (MediaReason.decodeLimit, MediaLimit.busy, null),
    );
    expect(
      (preview.member.reason, preview.member.detail, preview.bytes),
      (MediaReason.decodeLimit, MediaLimit.busy, null),
    );
    expect(entered, hasLength(2));
    for (final (index, future) in held.indexed) {
      entered[index].complete();
      expect((await future).integrity, MediaIntegrity.unavailable);
    }
  });

  test(
    'keeps later eligibility busy after an unresolved predecessor',
    () async {
      final clock = _Deadlines();
      final entered = Completer<void>();
      final held = _Worker<DecodedMedia>();
      var calls = 0;
      final runtime = MediaRuntime(
        scheduleDecodeDeadline: clock.schedule,
        startDecode: (request) {
          if (++calls != 2) return MediaRuntime.decodeInIsolate(request);
          entered.complete();
          return held;
        },
      );
      final (_, core, id) = await _open(runtime, count: 6, bounded: true);
      final first = core.describeMedia(id);
      await entered.future;
      clock.expire(1);
      final out = await first;
      expect(out.members.first.reason, isNull);
      expect(
        out.members.skip(1).map((m) => m.detail),
        List.filled(5, MediaLimit.busy),
      );
      held.exit.complete();
      expect(
        (await core.describeMedia(id)).members.last.detail,
        MediaLimit.aggregate,
      );
    },
    timeout: captureHangGuard,
  );

  test('thumbnail stops on a busy earlier member', () async {
    final clock = _Deadlines();
    final entered = Completer<void>();
    final held = _Worker<DecodedMedia>();
    var inspected = 0;
    final runtime = MediaRuntime(
      scheduleDecodeDeadline: clock.schedule,
      startDecode: (request) {
        inspected++;
        if (inspected != 1) return MediaRuntime.decodeInIsolate(request);
        entered.complete();
        return held;
      },
    );
    final (_, core, id) = await _open(runtime, count: 2);
    final preview = core.readMediaThumbnail(id, maxWidth: 8, maxHeight: 8);
    await entered.future;
    clock.expire(0);
    final result = await preview;
    expect(
      (result.member?.member.ordinal, result.member?.detail),
      (0, MediaLimit.busy),
    );
    expect(result.pixels, isNull);
    expect(inspected, 1);
    held.exit.complete();
  });
}

Future<(CaptureFixture, AssetWeave, String)> _open(
  MediaRuntime runtime, {
  required int count,
  bool bounded = false,
}) async {
  final fixture = await CaptureFixture.open();
  final sources = [
    for (var index = 0; index < count; index++)
      FileSource(fixture.file('source-$index.png').path),
  ];
  for (final (index, source) in sources.indexed) {
    File(source.path).writeAsBytesSync(
      mediaFixture(
        bounded ? 'bounded-sequence-$index.png' : 'sequence-$index.png',
      ),
    );
  }
  final id = (await fixture.core.captureFiles(
    fixture.input(sources: sources, kind: 'png-sequence'),
  )).artifact!.id;
  final core = await AssetWeave.open(
    fixture.ref,
    channel: Channel.app,
    clock: () => captureTime,
    mediaRuntime: runtime,
  );
  addTearDown(core.close);
  return (fixture, core, id);
}

final class _Deadlines {
  final _cancelled = <int>{};
  final _scheduled = <void Function()>[];

  void Function() schedule(void Function() expire) {
    final index = _scheduled.length;
    _scheduled.add(expire);
    return () => _cancelled.add(index);
  }

  void expire(int index) {
    if (!_cancelled.contains(index)) _scheduled[index]();
  }
}

final class _Worker<T extends Object> implements MediaWorker<T> {
  final result = Completer<T>();
  final exit = Completer<void>();
  bool cancelled = false;

  @override
  Future<T> get output => result.future;

  @override
  Future<void> get exited => exit.future;

  @override
  void stop() => cancelled = true;
}
