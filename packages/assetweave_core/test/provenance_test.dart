@TestOn('windows')
library;

import 'dart:convert';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:test/test.dart';

import 'fixtures/capture_fixture.dart';

void main() {
  late CaptureFixture f;
  setUp(() async => f = await CaptureFixture.open());

  const agent = ClaimSource('agent');
  final missing = throwsA(captureError(AssetWeaveErrorCode.notFound));
  final invalid = throwsA(captureError(AssetWeaveErrorCode.invalidRequest));

  Future<ArtifactRecord> capture(
    List<ProvenanceClaim> claims, {
    int operation = 1,
    bool place = false,
  }) async => (await f.core.captureFiles(
    f.input(
      operation: operation,
      claims: claims,
      slotId: place ? f.slot.id : null,
    ),
  )).artifact!;

  test('reads the initial claim with its source and capture actor', () async {
    final artifact = await capture([
      const ProvenanceClaim.known(
        ' prompt ',
        ClaimSource(' automation ', detail: 'evidence'),
        {'positive': 'paint this'},
      ),
      const ProvenanceClaim.known('producer', agent, 'generator'),
    ]);
    final prompt =
        f.core.readProvenanceField(artifact.id, ' prompt ') as ProvenanceRecord;
    expect(
      (
        prompt.artifactId,
        prompt.field,
        prompt.state,
        prompt.actor,
        prompt.at,
        prompt.revision,
      ),
      (
        artifact.id,
        'prompt',
        ClaimState.known,
        Channel.app,
        artifact.capturedAt,
        1,
      ),
    );
    expect(prompt.source.toJson(), {
      'kind': 'automation',
      'detail': 'evidence',
    });
    expect(prompt.value, {'positive': 'paint this'});
    expect(f.core.getProvenanceClaim(prompt.id).toJson(), prompt.toJson());
    final producer =
        f.core.readProvenanceField(artifact.id, 'producer') as ProvenanceRecord;
    expect(producer.source.toJson(), {'kind': 'agent'});
  });

  test('distinguishes four claim states without adding a row', () async {
    final artifact = await capture([
      const ProvenanceClaim.known('model', agent, null),
      const ProvenanceClaim.unknown('prompt', agent),
      const ProvenanceClaim.absent('producer', agent),
    ]);
    final before = f.core.watermark;
    for (final (field, state, hasValue) in [
      ('model', 'known', true),
      ('prompt', 'unknown', false),
      ('producer', 'absent', false),
      ('license', 'not-recorded', false),
    ]) {
      final value = f.core.readProvenanceField(artifact.id, field).toJson();
      expect(value['state'], state);
      expect(value.containsKey('value'), hasValue);
      if (hasValue) expect(value['value'], isNull);
      if (state == 'not-recorded') {
        expect(value, {
          'artifactId': artifact.id,
          'field': field,
          'state': state,
        });
      }
    }
    expect(
      f.core.listProvenance(artifact.id).items.map((claim) => claim.field),
      ['model', 'producer', 'prompt'],
    );
    expect(f.core.watermark, before);
  });

  test(
    'reads repeated input facts in capture order after reopen and damage',
    () async {
      final first = await capture([], operation: 1);
      final second = await capture([], operation: 2);
      f.core.setArtifactHidden(first.id, expectedRevision: 1, hidden: true);
      final result = await f.core.captureFiles(
        f.input(
          operation: 3,
          inputs: [
            ArtifactInput(first.id, role: 'sheet'),
            ArtifactInput(second.id, role: 'lighting'),
            ArtifactInput(first.id, role: 'outline'),
          ],
        ),
      );
      final id = result.artifact!.id;
      f.published(id).deleteSync();
      await f.reopen();

      final facts = f.core.readArtworkInputs(id);
      expect(facts.map((fact) => fact.edge.role), [
        'sheet',
        'lighting',
        'outline',
      ]);
      expect(facts.map((fact) => fact.edge.inputArtifactId), [
        first.id,
        second.id,
        first.id,
      ]);
      expect(facts.map((fact) => fact.hidden), [true, false, true]);
      expect(facts.first.projectName, 'Game');
      expect(facts.first.assetName, 'Gear');
      expect(facts.first.edge.id, isNot(facts.last.edge.id));
    },
  );

  test('reads claims, pages and revisions without artwork bytes', () async {
    final artifact = await capture([
      const ProvenanceClaim.known('engine', agent, 'Godot'),
      const ProvenanceClaim.known('maker', agent, 'someone'),
    ]);
    final other = await capture([], operation: 2);
    final initial = f.core.listProvenance(
      artifact.id,
      input: PageInput(limit: 1),
    );
    final claim = initial.items.single;
    final updated = f.core.correctProvenance(
      claim.id,
      expectedRevision: 1,
      claim: const ProvenanceClaim.known(
        'engine',
        ClaimSource('app'),
        'Godot 4',
      ),
    );
    f.published(artifact.id).deleteSync();
    await f.reopen();
    final pageInput = PageInput(limit: 1, cursor: initial.nextCursor);
    expect(
      f.core.listProvenance(artifact.id, input: pageInput).items.single.field,
      'maker',
    );
    expect(() => f.core.listProvenance(other.id, input: pageInput), invalid);
    expect(f.core.getProvenanceClaim(claim.id).toJson(), updated.toJson());
    final history = f.core.provenanceHistory(claim.id, PageInput(limit: 1));
    expect(history.items.single.toJson(), claim.toJson());
    expect(
      f.core
          .provenanceHistory(
            claim.id,
            PageInput(limit: 1, cursor: history.nextCursor),
          )
          .items
          .single
          .toJson(),
      updated.toJson(),
    );
  });

  test('refuses unknown artifact and assertion reads', () {
    final id = operationId(1);
    expect(() => f.core.readProvenanceField(id, 'license'), missing);
    expect(() => f.core.listProvenance(id), missing);
    expect(() => f.core.getProvenanceClaim(id), missing);
    expect(() => f.core.provenanceHistory(id), missing);
  });

  test('corrects claims without rewriting their history or artifact', () async {
    final artifact = await capture([
      const ProvenanceClaim.known('model', agent, 'original'),
    ], place: true);
    final candidate = f.core.getCandidate(artifact.candidateId!).toJson();
    final initial = f.core.listProvenance(artifact.id).items.single;
    final before = f.core.watermark;
    await f.reopen();
    final unknown = f.core.correctProvenance(
      initial.id,
      expectedRevision: 1,
      claim: const ProvenanceClaim.unknown(
        ' model ',
        ClaimSource(' review ', detail: 'uncertain'),
      ),
    );
    final corrected = f.core.correctProvenance(
      initial.id,
      expectedRevision: 2,
      claim: const ProvenanceClaim.known('model', ClaimSource('review'), {
        'name': 'corrected',
      }),
    );
    expect(
      (
        unknown.id,
        unknown.field,
        unknown.revision,
        unknown.state,
        unknown.actor,
        unknown.at,
      ),
      (
        initial.id,
        'model',
        2,
        ClaimState.unknown,
        Channel.agent,
        artifact.capturedAt,
      ),
    );
    expect(unknown.source.toJson(), {'kind': 'review', 'detail': 'uncertain'});
    expect(corrected.value, {'name': 'corrected'});
    expect(f.core.getProvenanceClaim(initial.id).toJson(), corrected.toJson());
    expect(
      f.core
          .provenanceHistory(initial.id)
          .items
          .map((revision) => revision.toJson()),
      [initial.toJson(), unknown.toJson(), corrected.toJson()],
    );
    expect({
      initial.revisionId,
      unknown.revisionId,
      corrected.revisionId,
    }, hasLength(3));
    expect(f.core.getArtifact(artifact.id).toJson(), artifact.toJson());
    expect(f.core.getCandidate(artifact.candidateId!).toJson(), candidate);
    expect(f.core.watermark, before + 2);
  });

  test(
    'uses binary64 numbers for replay, claim history and correction audit',
    () async {
      final artifact = await capture([
        const ProvenanceClaim.known('value', agent, [9007199254740993, 1.0]),
      ]);
      final claim = f.core.listProvenance(artifact.id).items.single;
      expect(claim.value, [9007199254740992, 1]);
      final before = f.core.watermark;
      final replay = await capture([
        const ProvenanceClaim.known('value', agent, [9007199254740992, 1]),
      ]);
      expect(replay.id, artifact.id);
      expect(f.core.watermark, before);
      f.core.correctProvenance(
        claim.id,
        expectedRevision: 1,
        claim: const ProvenanceClaim.known('value', agent, 9007199254740993),
      );
      final history = f.core.provenanceHistory(claim.id).items;
      expect(history.map((revision) => revision.value), [
        [9007199254740992, 1],
        9007199254740992,
      ]);
      final db = (await f.connect()).database;
      final json =
          db.select('SELECT after_json FROM audit_events WHERE id = ?', [
                before + 1,
              ]).single['after_json']
              as String;
      expect(jsonDecode(json), containsPair('value', 9007199254740992));
    },
  );

  test('rejects stale, missing, renamed and malformed corrections', () async {
    final artifact = await capture([
      const ProvenanceClaim.known('model', agent, 'original'),
    ]);
    final initial = f.core.listProvenance(artifact.id).items.single;
    final before = f.core.watermark;
    const valid = ProvenanceClaim.known('model', agent, 'changed');
    for (final (id, current) in [
      (initial.id, initial.toJson()),
      (operationId(2), null),
    ]) {
      expect(
        () => f.core.correctProvenance(id, expectedRevision: 2, claim: valid),
        throwsA(
          captureError(AssetWeaveErrorCode.conflict)
              .having(
                (error) => error.toJson()['current'],
                'current claim',
                current,
              )
              .having(
                (error) => error.expectedRevision,
                'expected revision',
                2,
              ),
        ),
      );
    }
    expect(
      () => f.core.correctProvenance(
        initial.id,
        expectedRevision: 1,
        claim: const ProvenanceClaim.unknown('producer', agent),
      ),
      invalid,
    );
    Object? nesting;
    for (var level = 0; level < 65; level++) {
      nesting = [nesting];
    }
    final badClaims = [
      const ProvenanceClaim.known('model', agent, double.infinity),
      const ProvenanceClaim.known('model', agent, '\ud800'),
      ProvenanceClaim.known('model', agent, nesting),
      ProvenanceClaim.known('model', agent, 'é' * (128 * 1024)),
      const ProvenanceClaim.unknown('model', ClaimSource(' ')),
    ];
    for (final claim in badClaims) {
      expect(
        () => f.core.correctProvenance(
          initial.id,
          expectedRevision: 2,
          claim: claim,
        ),
        invalid,
      );
    }
    expect(f.core.watermark, before);
    expect(
      f.core.provenanceHistory(initial.id).items.single.toJson(),
      initial.toJson(),
    );
  });

  test('accepts 64 JSON levels and exactly 256 KiB for a correction', () async {
    final artifact = await capture([
      const ProvenanceClaim.known('model', agent, 'original'),
    ]);
    final initial = f.core.listProvenance(artifact.id).items.single;
    Object? depth;
    for (var level = 0; level < 64; level++) {
      depth = [depth];
    }
    final deep = f.core.correctProvenance(
      initial.id,
      expectedRevision: 1,
      claim: ProvenanceClaim.known('model', agent, depth),
    );
    expect(f.core.getProvenanceClaim(initial.id).value, deep.value);
    const empty = ProvenanceClaim.known('model', agent, '');
    final remaining =
        256 * 1024 - utf8.encode(jsonEncode(empty.toJson())).length;
    final value = 'é' * (remaining ~/ 2) + 'a' * (remaining % 2);
    f.core.correctProvenance(
      initial.id,
      expectedRevision: 2,
      claim: ProvenanceClaim.known('model', agent, value),
    );
    final saved = f.core.getProvenanceClaim(initial.id);
    expect(saved.value, value);
    expect(saved.revision, 3);
  });
}
