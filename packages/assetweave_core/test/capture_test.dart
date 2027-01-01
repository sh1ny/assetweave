@TestOn('windows')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/capture/capture_lineage.dart';
import 'package:assetweave_core/src/mutation/mutation.dart'
    show MutationChange, MutationEngine;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'fixtures/capture_fixture.dart';

void main() {
  late CaptureFixture f;
  setUp(() async => f = await CaptureFixture.open());

  final invalid = throwsA(captureError(AssetWeaveErrorCode.invalidRequest));
  final missing = throwsA(captureError(AssetWeaveErrorCode.notFound));

  test('Large files: Have just enough space', () async {
    final other = f.file('other.png', 'two');
    for (final (index, space) in <int?>[10, null].indexed) {
      final app = await AssetWeave.open(
        f.ref,
        channel: Channel.app,
        clock: () => captureTime,
        freeBytes: (_) => space,
      );
      addTearDown(app.close);
      final saved = await app.captureFiles(
        f.input(
          operation: index + 1,
          kind: 'png-sequence',
          sources: [FileSource(f.source.path), FileSource(other.path)],
        ),
      );
      expect(
        app.readArtifactOriginal(saved.artifactId!, 0),
        'artwork'.codeUnits,
      );
      expect(app.readArtifactOriginal(saved.artifactId!, 1), 'two'.codeUnits);
    }
  });

  test('Large files: Refuse before copying', () async {
    final before = f.core.watermark;
    for (final observe in [false, true]) {
      var reads = 0;
      final phases = <CapturePhase>[];
      final service = f.service(
        await f.connect(),
        freeBytes: (_) => 6,
        openSource: (_) {
          reads++;
          return Stream.value('artwork'.codeUnits);
        },
      );
      await expectLater(
        service.capture(
          f.input(),
          control: observe
              ? CaptureControl(
                  onProgress: (progress) => phases.add(progress.phase),
                )
              : null,
        ),
        throwsA(
          captureError(AssetWeaveErrorCode.incompleteCapture)
              .having((e) => e.toJson(), 'path-free shortage', {
                'code': 'INCOMPLETE_CAPTURE',
                'message': 'Not enough space on the library drive.',
              }),
        ),
      );
      expect(reads, 1);
      expect(phases, isNot(contains(CapturePhase.copying)));
      expect(f.hasStaging, isFalse);
      expect(f.core.watermark, before);
      expect(
        (await service.status(operationId(1))).status,
        CaptureStatus.absent,
      );
    }
  });

  test('preserves members in submission order', () async {
    final other = f.file('other.png', 'another member');
    final result = await f.core.captureFiles(
      f.input(
        kind: 'png-sequence',
        sources: [
          FileSource(
            other.path,
            sourceName: '  first.png  ',
            mediaType: ' image/png ',
          ),
          FileSource(f.source.path, sourceName: 'second.png'),
        ],
      ),
    );
    final members = result.artifact!.members;
    expect(
      members.map((m) => (m.ordinal, m.sourceName, m.byteCount, m.mediaType)),
      [(0, 'first.png', 14, 'image/png'), (1, 'second.png', 7, null)],
    );
    expect(
      f.core.readArtifactOriginal(result.artifactId!, 0),
      'another member'.codeUnits,
    );
    expect(
      f.core.readArtifactOriginal(result.artifactId!, 1),
      'artwork'.codeUnits,
    );
  });

  test('preserves bytes and labels but not the source path', () async {
    final saved = await f.core.captureFiles(
      f.input(kind: ' custom rendering '),
    );
    final id = saved.artifactId!;
    expect(saved.artifact!.kind, 'custom rendering');
    expect(saved.artifact!.members.single.sourceName, 'private source.png');
    expect(jsonEncode(saved.toJson()), isNot(contains(f.root.path)));
    expect(
      f.published(id, 'manifest.json').readAsStringSync(),
      isNot(contains(f.root.path)),
    );
    f.source.deleteSync();
    await f.reopen();
    expect(f.core.getArtifact(id).content, ArtifactContent.available);
    expect(f.core.readArtifactOriginal(id, 0), 'artwork'.codeUnits);
  });

  test('rejects malformed capture metadata before opening files', () async {
    final library = await f.connect();
    final service = f.service(
      library,
      openSource: (path) => throw StateError('opened a source'),
    );
    final before = f.core.watermark;
    final badClaims = [
      for (final field in ['model', ' model '])
        ProvenanceClaim.known(field, const ClaimSource('agent'), 'v1'),
    ];
    final cases = [
      f.input(assetId: 'bad'),
      f.input(name: '\ud800'),
      f.input(name: ' '),
      f.input(kind: 'png-sequence'),
      f.input(sources: []),
      f.input(sources: List.filled(129, FileSource(f.source.path))),
      f.input(claims: badClaims),
      f.input(
        claims: [
          ProvenanceClaim.known(
            'prompt',
            const ClaimSource('agent'),
            double.nan,
          ),
        ],
      ),
      f.input(
        claims: [
          ProvenanceClaim.known(
            'prompt',
            const ClaimSource('agent'),
            'x' * (256 * 1024),
          ),
        ],
      ),
      for (final label in [
        '',
        '.',
        'a/b',
        r'a\b',
        'c:abc',
        'a\u0001b',
        'a\u0085b',
        'x' * 201,
      ])
        f.input(sources: [FileSource(f.source.path, sourceName: label)]),
      f.input(sources: [FileSource(f.source.path, mediaType: 'not/a/type')]),
      f.input(
        sources: [
          FileSource(r'/\remote\share\file.png', sourceName: 'local.png'),
        ],
      ),
      f.input(
        sources: [
          FileSource('${f.source.path}:attachment', sourceName: 'local.png'),
        ],
      ),
      f.input(
        kind: 'png-sequence',
        sources: [FileSource(f.source.path), FileSource(f.source.path)],
      ),
    ];
    for (final request in cases) {
      await expectLater(service.capture(request), invalid);
    }
    expect(f.core.watermark, before);
    expect(f.hasStaging, isFalse);
    expect(f.hasArtwork, isFalse);
  });

  test('refuses oversized combined metadata without opening files', () async {
    final service = f.service(
      await f.connect(),
      openSource: (_) => throw StateError('opened a source'),
    );
    final before = f.core.watermark;
    final value = 'é' * (70 * 1024);
    await expectLater(
      service.capture(
        f.input(
          claims: [
            ProvenanceClaim.known('prompt', const ClaimSource('agent'), value),
            ProvenanceClaim.known('model', const ClaimSource('agent'), value),
          ],
        ),
      ),
      throwsA(
        captureError(AssetWeaveErrorCode.invalidRequest).having(
          (error) => error.issues?.single.path,
          'issue path',
          'metadata',
        ),
      ),
    );
    expect(f.core.watermark, before);
    expect(f.hasStaging, isFalse);
  });

  test('enforces the inclusive member and aggregate byte limits', () async {
    final library = await f.connect();
    final chunk = Uint8List(64 * 1024);
    const total = 128 << 20;
    var extra = false;
    final service = f.service(
      library,
      openSource: (name) async* {
        if (p.basename(name) == 'extra.bin') {
          yield [0];
          return;
        }
        final length = p.basename(name) == 'whole.bin' ? total : total ~/ 4;
        for (var sent = 0; sent < length; sent += chunk.length) {
          yield chunk;
        }
        if (extra) yield [0];
      },
    );
    final files = [
      for (var index = 0; index < 4; index++)
        FileSource(p.join(f.root.path, '$index.bin')),
    ];
    await expectLater(
      service.capture(
        f.input(
          kind: 'png-sequence',
          sources: [...files, FileSource(p.join(f.root.path, 'extra.bin'))],
        ),
      ),
      sourceFailure('too-large', 4),
    );
    expect(f.hasStaging, isFalse);
    final whole = FileSource(p.join(f.root.path, 'whole.bin'));
    extra = true;
    await expectLater(
      service.capture(f.input(sources: [whole])),
      sourceFailure('too-large', 0),
    );
    expect(f.hasStaging, isFalse);
    extra = false;
    final saved = await service.capture(
      f.input(kind: 'png-sequence', sources: files),
    );
    expect(
      saved.artifact!.members.map((m) => m.byteCount),
      List.filled(4, total ~/ 4),
    );
    for (var i = 0; i < 4; i++) {
      expect(
        f.published(saved.artifactId!, '000$i.bin').lengthSync(),
        total ~/ 4,
      );
    }
    final single = await service.capture(
      f.input(operation: 2, sources: [whole]),
    );
    expect(single.artifact!.members.single.byteCount, total);
    expect(f.published(single.artifactId!).lengthSync(), total);
  }, timeout: captureHangGuard);

  test(
    'reports source limits, unavailable files and deadline by ordinal',
    () async {
      for (final path in [
        p.join(f.root.path, 'missing.png'),
        f.file('empty.png', '').path,
        f.root.path,
      ]) {
        await expectLater(
          f.core.captureFiles(
            f.input(
              kind: 'png-sequence',
              sources: [
                FileSource(f.source.path),
                FileSource(path, sourceName: 'missing-member.png'),
              ],
            ),
          ),
          sourceFailure('unreadable', 1),
        );
      }
      final library = await f.connect();
      final chunks = StreamController<List<int>>();
      final readStarted = Completer<void>();
      final elapsed = Completer<bool>();
      final service = f.service(
        library,
        openSource: (_) => chunks.stream,
        waitForRead: (read) {
          readStarted.complete();
          return Future.any([read, elapsed.future]);
        },
      );
      final fails = expectLater(
        service.capture(f.input()),
        sourceFailure('stalled', 0),
      );
      await readStarted.future;
      elapsed.completeError(TimeoutException('injected read deadline'));
      await fails;
      chunks.add([42]);
      await chunks.close();
      expect(f.hasStaging, isFalse);
      expect(
        (await f.core.captureOperation(operationId(1))).status,
        CaptureStatus.absent,
      );
    },
    timeout: captureHangGuard,
  );

  test(
    'rejects a same-size edit or overrun between the two file passes',
    () async {
      final library = await f.connect();
      for (final (operation, next) in [
        (1, 'edited'),
        (2, 'longer than before'),
      ]) {
        var reads = 0;
        final service = f.service(
          library,
          openSource: (_) =>
              Stream.value((reads++ == 0 ? 'before' : next).codeUnits),
        );
        await expectLater(
          service.capture(f.input(operation: operation)),
          sourceFailure('changed', 0),
        );
        expect(f.hasStaging, isTrue);
        expect(f.hasArtwork, isFalse);
        expect(
          (await f.core.captureOperation(operationId(operation))).status,
          CaptureStatus.absent,
        );
      }
    },
  );

  test(
    'commits an ordered sequence with claims, inputs, and foreign placement',
    () async {
      final foreign = f.core.createAsset(
        f.core.createProject(CreateProjectInput(name: 'Source project')).id,
        CreateCatalogInput(name: 'Reference'),
      );
      final source = (await f.core.captureFiles(
        f.input(operation: 2, owner: foreign),
      )).artifact!;
      f.core.setArtifactHidden(source.id, expectedRevision: 1, hidden: true);
      final reference = (await f.core.captureFiles(f.input(operation: 3)))
          .artifact!;
      const members = [
        ('frame-2.png', 'second frame'),
        ('frame-1.png', 'first frame'),
        ('frame-3.png', 'last frame'),
      ];
      const claims = [
        ProvenanceClaim.known(
          'prompt',
          ClaimSource('app', detail: 'capture form'),
          'paint this',
        ),
        ProvenanceClaim.unknown('model', ClaimSource('agent')),
        ProvenanceClaim.absent('producer', ClaimSource('user')),
      ];
      final inputs = [
        ArtifactInput(source.id, role: 'base'),
        ArtifactInput(reference.id, role: 'reference'),
        ArtifactInput(source.id, role: 'mask'),
      ];
      final before = f.core.watermark;
      final result = await f.core.captureFiles(
        f.input(
          owner: foreign,
          slotId: f.slot.id,
          kind: 'png-sequence',
          sources: [
            for (final (name, bytes) in members)
              FileSource(f.file(name, bytes).path),
          ],
          claims: claims,
          inputs: inputs,
        ),
      );
      final artifact = result.artifact!;
      expect(artifact.projectId, foreign.projectId);
      expect(f.core.watermark, before + 1);
      await f.reopen();
      expect(f.core.watermark, before + 1);
      final saved = f.core.getArtifact(artifact.id);
      expect(saved.content, ArtifactContent.available);
      expect(saved.candidateId, artifact.candidateId);
      expect(saved.members.map((member) => member.sourceName), [
        for (final (name, _) in members) name,
      ]);
      for (final (ordinal, (_, bytes)) in members.indexed) {
        expect(f.core.readArtifactOriginal(saved.id, ordinal), bytes.codeUnits);
      }
      for (final claim in claims) {
        final savedClaim = f.core.readProvenanceField(
          saved.id,
          claim.field,
        ) as ProvenanceRecord;
        final json = savedClaim.toJson();
        expect(json['state'], claim.state.name);
        expect(json['source'], claim.source.toJson());
        expect(json.containsKey('value'), claim.state == ClaimState.known);
        expect(json['value'], claim.value);
        expect(savedClaim.revision, 1);
      }
      final candidate = f.core.getCandidate(artifact.candidateId!);
      expect(
        (candidate.slotId, candidate.reviewState, candidate.revision),
        (f.slot.id, CandidateReviewState.unreviewed, 1),
      );
      expect(f.core.getSlot(f.slot.id).toJson(), f.slot.toJson());
      final edges = f.core.readArtworkInputs(saved.id).map((fact) => fact.edge);
      expect(
        edges.map((edge) => (edge.inputArtifactId, edge.role)),
        inputs.map((input) => (input.artifactId, input.role)),
      );
      expect(edges.map((edge) => edge.id).toSet().length, inputs.length);
      expect(edges.map((edge) => edge.revision), everyElement(1));
      expect(edges.map((edge) => edge.actor), everyElement(Channel.app));
      expect(edges.map((edge) => edge.at), everyElement(saved.capturedAt));
      final summary = f.core.listArtifacts(foreign.id).items.single;
      expect(
        (summary.candidateId, summary.candidateCount, summary.content),
        (artifact.candidateId, 1, ArtifactContent.notChecked),
      );
      final db = (await f.connect()).database;
      for (final (table, count) in [
        ('artifact_revisions', 1),
        ('provenance_revisions', 3),
        ('input_edge_revisions', 3),
        ('candidate_revisions', 1),
      ]) {
        expect(
          db.select(
            'SELECT audit_event_id FROM $table WHERE audit_event_id = ?',
            [before + 1],
          ),
          hasLength(count),
        );
      }
    },
  );

  test('rejects bad catalog references without reading files', () async {
    final service = f.service(
      await f.connect(),
      openSource: (_) => throw StateError('opened a source'),
    );
    for (final request in [
      f.input(assetId: operationId(20)),
      f.input(slotId: operationId(21)),
      f.input(inputs: [ArtifactInput(operationId(22))]),
    ]) {
      await expectLater(service.capture(request), missing);
    }
    await expectLater(
      service.capture(f.input(projectId: operationId(23))),
      invalid,
    );
    expect(f.hasStaging, isFalse);
    expect(f.hasArtwork, isFalse);
    expect(
      (await f.core.captureOperation(operationId(1))).status,
      CaptureStatus.absent,
    );
  });

  test('equal bytes under distinct operations remain separate', () async {
    final a = await f.core.captureFiles(f.input());
    final b = await f.core.captureFiles(f.input(operation: 2));
    expect(a.artifactId, isNot(b.artifactId));
    expect(
      f.core.readArtifactOriginal(a.artifactId!, 0),
      f.core.readArtifactOriginal(b.artifactId!, 0),
    );
  });

  test('keeps catalog facts after manifest or member corruption', () async {
    final saved = (await f.core.captureFiles(f.input())).artifact!;
    f.published(saved.id).writeAsStringSync('damage!');
    expect(f.core.getArtifact(saved.id).content, ArtifactContent.unavailable);
    expect(
      f.core.getArtifact(saved.id).members.single.sha256,
      saved.members.single.sha256,
    );
    expect(
      () => f.core.readArtifactOriginal(saved.id, 0),
      throwsA(captureError(AssetWeaveErrorCode.contentUnavailable)),
    );
    f.published(saved.id, 'manifest.json').deleteSync();
    expect(f.core.getArtifact(saved.id).name, saved.name);
    expect(f.core.getArtifact(saved.id).content, ArtifactContent.unavailable);
  });

  test('refuses missing artifact and member IDs', () async {
    final saved = (await f.core.captureFiles(f.input())).artifact!;
    expect(() => f.core.readArtifactOriginal(operationId(2), 0), missing);
    expect(() => f.core.readArtifactOriginal(saved.id, 1), missing);
    expect(() => f.core.readArtifactOriginal(saved.id, -1), invalid);
  });

  test(
    'pages a timestamp tie by ID after reopen without reading bytes',
    () async {
      final ids = [
        for (var i = 1; i <= 3; i++)
          (await f.core.captureFiles(f.input(operation: i))).artifactId!,
      ]..sort();
      final first = f.core.listArtifacts(
        f.asset.id,
        input: PageInput(limit: 1),
      );
      expect(first.items.single.id, ids.first);
      for (final id in ids) {
        f.published(id).deleteSync();
      }
      await f.reopen();
      final second = f.core.listArtifacts(
        f.asset.id,
        input: PageInput(limit: 1, cursor: first.nextCursor),
      );
      expect(second.items.single.id, ids[1]);
      expect(second.items.single.content, ArtifactContent.notChecked);
    },
  );

  test('counts zero, one and two placements', () async {
    final ids = [
      for (var i = 1; i <= 3; i++)
        (await f.core.captureFiles(f.input(operation: i))).artifactId!,
    ];
    final first = f.core.placeCandidate(f.slot.id, ids[1]);
    final secondSlot = f.core.createSlot(
      f.asset.id,
      CreateCatalogInput(name: 'Another slot'),
    );
    f.core.placeCandidate(f.slot.id, ids[2]);
    f.core.placeCandidate(secondSlot.id, ids[2]);
    final summaries = {
      for (final item in f.core.listArtifacts(f.asset.id).items) item.id: item,
    };
    expect(
      ids.map(
        (id) => (summaries[id]!.candidateCount, summaries[id]!.candidateId),
      ),
      [(0, null), (1, first.id), (2, null)],
    );
  });

  test('binds artifact cursors to asset and visibility', () async {
    for (final i in [1, 2]) {
      await f.core.captureFiles(f.input(operation: i));
    }
    final page = f.core.listArtifacts(f.asset.id, input: PageInput(limit: 1));
    final cursor = PageInput(limit: 1, cursor: page.nextCursor);
    final other = f.core.createAsset(
      f.asset.projectId,
      CreateCatalogInput(name: 'Other asset'),
    );
    expect(() => f.core.listArtifacts(other.id, input: cursor), invalid);
    expect(
      () =>
          f.core.listArtifacts(f.asset.id, input: cursor, includeHidden: true),
      invalid,
    );
    expect(() => f.core.listArtifacts(operationId(42)), missing);
  });

  test(
    'audits every artifact visibility command without changing placement',
    () async {
      final art = (await f.core.captureFiles(f.input(slotId: f.slot.id)))
          .artifact!;
      final before = f.core.watermark;
      f.core.setArtifactHidden(art.id, expectedRevision: 1, hidden: true);
      f.core.setArtifactHidden(art.id, expectedRevision: 2, hidden: true);
      expect(f.core.listArtifacts(f.asset.id).items, isEmpty);
      expect(
        f.core.listArtifacts(f.asset.id, includeHidden: true).items.single.id,
        art.id,
      );
      expect(f.core.getArtifact(art.id).hidden, isTrue);
      expect(f.core.getCandidate(art.candidateId!).hidden, isFalse);
      expect(f.core.readArtifactOriginal(art.id, 0), 'artwork'.codeUnits);
      f.core.setArtifactHidden(art.id, expectedRevision: 3, hidden: false);
      expect(f.core.listArtifacts(f.asset.id).items.single.hidden, isFalse);
      expect(
        f.core
            .artifactHistory(art.id)
            .items
            .map((entry) => (entry.revision, entry.snapshot.hidden)),
        [(1, false), (2, true), (3, true), (4, false)],
      );
      expect(f.core.watermark, before + 3);
    },
  );

  test('stale or missing artifact revisions write nothing', () async {
    final art = (await f.core.captureFiles(f.input())).artifact!;
    final before = f.core.watermark;
    expect(
      () => f.core.setArtifactHidden(art.id, expectedRevision: 0, hidden: true),
      invalid,
    );
    for (final (id, current) in [(art.id, 1), (operationId(2), null)]) {
      expect(
        () => f.core.setArtifactHidden(id, expectedRevision: 2, hidden: true),
        throwsA(
          captureError(
            AssetWeaveErrorCode.conflict,
          ).having((e) => e.current?['revision'], 'current revision', current),
        ),
      );
    }
    expect(f.core.watermark, before);
    expect(f.core.artifactHistory(art.id).items, hasLength(1));
  });

  test(
    'rejects a self-edge and reverse edge inside the lineage mutation',
    () async {
      final a = (await f.core.captureFiles(f.input())).artifactId!;
      final b = (await f.core.captureFiles(
        f.input(operation: 2, inputs: [ArtifactInput(a)]),
      )).artifactId!;
      final library = await f.connect();
      final lineage = CaptureLineage(library);
      final mutation = MutationEngine(
        library.database,
        channel: Channel.app,
        clock: () => captureTime,
      );
      final before = f.core.watermark;
      for (final (input, failure) in [
        (a, invalid),
        (b, throwsA(captureError(AssetWeaveErrorCode.conflict))),
      ]) {
        expect(
          () => mutation.mutate<void, Never>(
            targetType: 'artifact',
            targetId: a,
            write: (context, _) {
              lineage.addInMutation(context, a, [ArtifactInput(input)]);
              return const MutationChange(after: {}, result: null);
            },
          ),
          failure,
        );
      }
      expect(f.core.listArtifactInputs(a).items, isEmpty);
      expect(f.core.watermark, before);
    },
  );
}
