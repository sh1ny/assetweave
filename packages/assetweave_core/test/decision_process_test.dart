@TestOn('windows')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:test/test.dart';

import 'fixtures/capture_fixture.dart';

typedef _Json = Map<String, Object?>;

void main() {
  test('mixed-channel processes commit one review and one authority', () async {
    final f = await CaptureFixture.open();
    final receipt = await f.core.captureFiles(f.input(slotId: f.slot.id));
    final candidate = f.core.getCandidate(receipt.artifact!.candidateId!);
    final before = f.core.watermark;
    final workers = await Future.wait([
      for (final actor in Channel.values)
        _Writer.start(f.ref, candidate.id, actor),
    ]);
    final ready = await Future.wait(workers.map((writer) => writer.read()));
    expect(ready.map((message) => message['ready']), [
      candidate.revision,
      candidate.revision,
    ]);
    await Future.wait(workers.map((writer) => writer.release()));
    final outcomes = await Future.wait(workers.map((writer) => writer.read()));
    for (final writer in workers) {
      expect(await writer.exitCode, 0, reason: await writer.errors);
    }

    final won =
        outcomes.singleWhere(
              (message) => message.containsKey('result'),
            )['result']!
            as _Json;
    final lost =
        outcomes.singleWhere(
              (message) => message.containsKey('error'),
            )['error']!
            as _Json;
    final recorded = f.core.candidateReviewHistory(candidate.id).items.single;
    final current = f.core.getCandidate(candidate.id);
    expect(won['candidate'], current.toJson());
    expect(won['decision'], recorded.toJson());
    expect(
      lost,
      allOf(
        containsPair('code', 'CONFLICT'),
        containsPair('expectedRevision', candidate.revision),
        containsPair('current', current.toJson()),
      ),
    );
    expect(current.revision, candidate.revision + 1);
    expect(f.core.getSlotDecision(f.slot.id).toJson(), {
      'slot': f.slot.toJson(),
      'selected': null,
    });
    expect(recorded.auditEventId, before + 1);
    expect(f.core.watermark, before + 1);
    expect(recorded.at, captureTime.toIso8601String());
    expect(recorded.authority.recordedBy, recorded.actor);
    expect(
      (
        recorded.authority.channel,
        recorded.authority.instruction,
        recorded.nextState,
      ),
      recorded.actor == Channel.app
          ? (
              'app',
              'App action: review candidate ${candidate.id} as approved',
              CandidateReviewState.approved,
            )
          : (
              'reported',
              'Reject the first draft.',
              CandidateReviewState.rejected,
            ),
    );
    final db = (await f.connect()).database;
    expect(
      db.select('SELECT id FROM authorities').single['id'],
      recorded.authority.id,
    );
    final audit = db.select(
      'SELECT id, authority_id FROM audit_events WHERE id > ?',
      [before],
    ).single;
    expect(audit, {
      'id': recorded.auditEventId,
      'authority_id': recorded.authority.id,
    });
  }, timeout: captureHangGuard);
}

final class _Writer {
  _Writer(this._child, this._out, this.errors);

  static Future<_Writer> start(
    LibraryRef ref,
    String candidateId,
    Channel channel,
  ) async {
    final cwd = Directory.current.absolute;
    final script = cwd.uri
        .resolve('test/fixtures/decision_process.dart')
        .toFilePath();
    final child = await Process.start(Platform.resolvedExecutable, [
      'run',
      '--verbosity=error',
      script,
      ref.path,
      candidateId,
      channel.name,
      captureTime.toIso8601String(),
    ], workingDirectory: cwd.path);
    final errors = child.stderr.transform(utf8.decoder).join();
    final out = StreamIterator(
      child.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    addTearDown(() async {
      child.kill(ProcessSignal.sigkill);
      await child.exitCode;
      await out.cancel();
    });
    return _Writer(child, out, errors);
  }

  final Process _child;
  final StreamIterator<String> _out;
  final Future<String> errors;

  Future<int> get exitCode => _child.exitCode;

  Future<void> release() {
    _child.stdin.writeln('go');
    return _child.stdin.close();
  }

  Future<_Json> read() async {
    if (!await _out.moveNext()) fail(await errors);
    return jsonDecode(_out.current) as _Json;
  }
}
