part of 'stdio_test.dart';

void _decisionAndExportTools(Directory Function() temp, Timeout hangGuard) {
  group(
    'M4 decision/export tools',
    () {
      test('records authorized decisions with app-visible results', () async {
        final f = await _DecisionFixture.open(temp());
        final app = f.app;
        final source = f.file('draft.png')
          ..writeAsBytesSync(_mediaFixture('sequence-0.png'));
        final capture = await f.data('capture_files', {
          ..._captureArgs(f.asset, source.path),
          'kind': 'still',
          'slotId': f.slot.id,
        });
        final candidate = app.getCandidate(
          (capture['artifact']! as Json)['candidateId']! as String,
        );
        expect(candidate.reviewState, CandidateReviewState.unreviewed);
        expect(app.candidateReviewHistory(candidate.id).items, isEmpty);
        expect(app.assetStageHistory(f.asset.id).items, isEmpty);
        expect(app.slotSelectionHistory(f.slot.id).items, isEmpty);
        expect(app.getSlotDecision(f.slot.id).selected, isNull);
        expect(app.getAsset(f.asset.id).stage, isNull);

        final selected = await f.selectInApp(candidate);
        final beforeRead = app.watermark;
        expect(
          await f.data('decisions_slot', f.slotArgs),
          selected.selection.toJson(),
        );
        expect(app.watermark, beforeRead);

        const rationale = '  Keep the original in the game.  ';
        final kept = await f.data('decisions_review', {
          ..._reviewArgs(candidate),
          'nextState': 'rejected',
          'expectedSlotRevision': selected.selection.slot.revision,
          'disposition': 'keep',
          'rationale': rationale,
        });
        final keptDecision = app
            .candidateReviewHistory(candidate.id)
            .items
            .single;
        expect(kept, {
          'candidate': app.getCandidate(candidate.id).toJson(),
          'decision': keptDecision.toJson(),
          'selection': app.getSlotDecision(f.slot.id).toJson(),
          'selectionDecision': null,
          'export': null,
        });
        expect(keptDecision.rationale, rationale);
        expect(keptDecision.authority.instruction, 'Review this draft.');
        expect(keptDecision.authority.channel, 'reported');
        expect(keptDecision.authority.recordedBy, Channel.agent);
        expect(keptDecision.at, _catalogTime.toIso8601String());
        expect(
          app.getSlot(f.slot.id).revision,
          selected.selection.slot.revision,
        );

        final replacement = await f.artwork(2);
        final replaced = await f.data('decisions_review', {
          ..._reviewArgs(app.getCandidate(candidate.id)),
          'nextState': 'rejected',
          'expectedSlotRevision': app.getSlot(f.slot.id).revision,
          'disposition': 'replace',
          'replacementCandidateId': replacement.id,
          'expectedReplacementCandidateRevision': replacement.revision,
        });
        final replacementReview = app
            .candidateReviewHistory(candidate.id)
            .items
            .last;
        final replacementSelection = app
            .slotSelectionHistory(f.slot.id)
            .items
            .last;
        expect(replaced, {
          'candidate': app.getCandidate(candidate.id).toJson(),
          'decision': replacementReview.toJson(),
          'selection': app.getSlotDecision(f.slot.id).toJson(),
          'selectionDecision': replacementSelection.toJson(),
          'export': null,
        });
        expect(
          replacementSelection.auditEventId,
          replacementReview.auditEventId,
        );
        expect(replacementSelection.next!.candidateId, replacement.id);
        expect(
          app.getCandidate(replacement.id).reviewState,
          CandidateReviewState.unreviewed,
        );

        final cleared = await f.data('decisions_select', f.selectionArgs(null));
        expect(cleared, {
          'selection': app.getSlotDecision(f.slot.id).toJson(),
          'decision': app.slotSelectionHistory(f.slot.id).items.last.toJson(),
          'export': null,
        });
        expect((cleared['selection']! as Json)['selected'], isNull);
        for (final (input, value) in [
          ('  Ready for export  ', 'Ready for export'),
          (null, null),
        ]) {
          final stage = await f.data('decisions_set_stage', f.stageArgs(input));
          expect(stage, {
            'asset': app.getAsset(f.asset.id).toJson(),
            'decision': app.assetStageHistory(f.asset.id).items.last.toJson(),
          });
          expect((stage['asset']! as Json)['stage'], value);
        }
        expect(await f.client.finish(), isEmpty);
      });

      test(
        'rejects malformed or unauthorized decisions without a write',
        () async {
          final f = await _DecisionFixture.open(temp());
          final candidate = await f.artwork(1);
          await f.selectInApp(candidate);
          final review = _reviewArgs(candidate);
          final missingAuthority = {...review, 'expectedCandidateRevision': 99}
            ..remove('instruction');
          final before = f.app.watermark;
          final counts = f.authorityAndAuditCount();
          for (final (name, args, code, field) in [
            (
              'decisions_review',
              {...missingAuthority, 'nextState': 7},
              'INVALID_REQUEST',
              'nextState',
            ),
            (
              'decisions_review',
              {...missingAuthority, 'expectedCandidateRevision': 0},
              'INVALID_REQUEST',
              'expectedCandidateRevision',
            ),
            (
              'decisions_review',
              {...review, 'candidateId': 'broken'},
              'INVALID_REQUEST',
              'candidateId',
            ),
            ('decisions_review', missingAuthority, 'MISSING_AUTHORITY', null),
            (
              'decisions_review',
              {...missingAuthority, 'instruction': ' \t '},
              'MISSING_AUTHORITY',
              null,
            ),
            (
              'decisions_review',
              {...missingAuthority, 'instruction': 'x' * 16385},
              'INVALID_REQUEST',
              'instruction',
            ),
            (
              'decisions_review',
              {...review, 'recordedBy': 'app'},
              'INVALID_REQUEST',
              'recordedBy',
            ),
            (
              'decisions_select',
              {
                ...f.selectionArgs(null),
                'observedPlaybackRevisionId': _unknownId,
              },
              'INVALID_REQUEST',
              'observedPlaybackRevisionId',
            ),
            (
              'decisions_set_stage',
              {...f.stageArgs(null), 'actor': 'app'},
              'INVALID_REQUEST',
              'actor',
            ),
            (
              'export_set_target',
              {...f.targetArgs(null), 'clearPolicy': 'keep'},
              'INVALID_REQUEST',
              'clearPolicy',
            ),
            (
              'export_retry',
              {...f.slotArgs, 'confirmation': 'app-only'},
              'INVALID_REQUEST',
              'confirmation',
            ),
            (
              'decisions_select',
              {...f.selectionArgs(candidate), 'nextCandidateId': _unknownId},
              'NOT_FOUND',
              null,
            ),
            (
              'decisions_review',
              {
                ...review,
                'nextState': 'rejected',
                'expectedSlotRevision': f.app.getSlot(f.slot.id).revision,
                'disposition': 'replace',
                'replacementCandidateId': _unknownId,
                'expectedReplacementCandidateRevision': 1,
              },
              'NOT_FOUND',
              null,
            ),
          ]) {
            final error = await f.error(name, args);
            _expectToolError(error, code, field);
          }
          for (final (name, args, idKey, revisionKey) in [
            (
              'decisions_review',
              review,
              'candidateId',
              'expectedCandidateRevision',
            ),
            (
              'decisions_select',
              f.selectionArgs(null),
              'slotId',
              'expectedSlotRevision',
            ),
            (
              'decisions_set_stage',
              f.stageArgs(null),
              'assetId',
              'expectedAssetRevision',
            ),
          ]) {
            final error = await f.error(name, {...args, idKey: _unknownId});
            expect(
              error,
              allOf(
                containsPair('code', 'CONFLICT'),
                containsPair('expectedRevision', args[revisionKey]),
                containsPair('current', null),
              ),
            );
          }
          expect(
            await f.error('decisions_slot', {'slotId': _unknownId}),
            containsPair('code', 'NOT_FOUND'),
          );
          expect(f.app.watermark, before);
          expect(f.authorityAndAuditCount(), counts);
          expect(f.app.candidateReviewHistory(candidate.id).items, isEmpty);
          expect(f.app.assetStageHistory(f.asset.id).items, isEmpty);
          expect(
            f.app
                .slotSelectionHistory(f.slot.id)
                .items
                .single
                .next!
                .candidateId,
            candidate.id,
          );
          expect(await f.client.finish(), isEmpty);
        },
      );

      test(
        'returns the winning review after a stale cross-process write',
        () async {
          final f = await _DecisionFixture.open(temp());
          final candidate = await f.artwork(1);
          final onAgent = await f.data('catalog_candidate', {
            'candidateId': candidate.id,
          });
          expect(onAgent, candidate.toJson());
          final args = _reviewArgs(candidate);
          final before = f.app.watermark;
          final (authorities, audits) = f.authorityAndAuditCount();
          final winner = await f.app.reviewCandidate(
            candidate.id,
            ReviewCandidateInput(
              expectedCandidateRevision: candidate.revision,
              nextState: CandidateReviewState.rejected,
            ),
          );
          final conflict = await f.error('decisions_review', args);
          expect(
            conflict,
            allOf(
              containsPair('code', 'CONFLICT'),
              containsPair(
                'expectedRevision',
                args['expectedCandidateRevision'],
              ),
              containsPair('current', winner.candidate.toJson()),
            ),
          );
          expect(
            f.app.candidateReviewHistory(candidate.id).items.single.toJson(),
            winner.decision.toJson(),
          );
          expect(f.app.watermark, before + 1);
          expect(f.authorityAndAuditCount(), (authorities + 1, audits + 1));
          expect(await f.client.finish(), isEmpty);
        },
      );

      test(
        'rejects omitted clear fields without changing the catalog or game',
        () async {
          final f = await _DecisionFixture.open(temp(), linked: true);
          final candidate = await f.artwork(1);
          final selection = await f.selectInApp(candidate);
          final stage = f.app.setAssetStage(
            f.asset.id,
            SetAssetStageInput(
              expectedAssetRevision: f.asset.revision,
              stage: 'Final',
            ),
          );
          final target = f.app.getSlotExportTarget(f.slot.id);
          final before = f.app.watermark;
          final exported = f.gameFile(selection.export!.path!);
          final bytes = exported.readAsBytesSync();
          for (final (name, args, field) in [
            ('decisions_select', f.selectionArgs(null), 'nextCandidateId'),
            ('decisions_set_stage', f.stageArgs(null), 'stage'),
            ('export_set_target', f.targetArgs(null), 'relativePath'),
          ]) {
            args.remove(field);
            _expectToolError(
              await f.error(name, args),
              'INVALID_REQUEST',
              field,
            );
          }
          expect(
            f.app.getSlotDecision(f.slot.id).toJson(),
            selection.selection.toJson(),
          );
          expect(f.app.getAsset(f.asset.id).toJson(), stage.asset.toJson());
          expect(
            f.app.getSlotExportTarget(f.slot.id).toJson(),
            target.toJson(),
          );
          expect(f.app.watermark, before);
          expect(exported.readAsBytesSync(), bytes);
          expect(await f.client.finish(), isEmpty);
        },
      );

      test('reads, moves and retries a linked slot export', () async {
        final f = await _DecisionFixture.open(temp(), linked: true);
        const custom = 'moved/draft.png';
        final first = await f.artwork(1);
        final second = await f.artwork(2);
        final original = _mediaFixture('sequence-0.png');
        final replacement = _mediaFixture('sequence-1.png');
        final targetAtZero = f.app.getSlotExportTarget(f.slot.id);
        expect(targetAtZero.revision, 0);
        final initial = await f.data(
          'decisions_select',
          f.selectionArgs(first),
        );
        final initialExport = initial['export']! as Json;
        final originalPath = f.gameFile(initialExport['path']! as String);
        expect(initialExport['status'], 'written');
        expect(originalPath.readAsBytesSync(), original);
        expect(
          initialExport['selectionAuditEventId'],
          (initial['decision']! as Json)['auditEventId'],
        );
        final beforeMove = f.app.getSlotExportStatus(f.slot.id);
        expect(await f.data('export_status', f.slotArgs), beforeMove.toJson());
        expect(initialExport['path'], startsWith('res://art/'));
        expect(beforeMove.path, initialExport['path']);

        final saved = await f.data('export_set_target', f.targetArgs(custom));
        expect(saved, f.app.getSlotExportTarget(f.slot.id).toJson());
        expect(saved['relativePath'], custom);
        final moved = f.gameFile('art/$custom');
        expect(moved.existsSync(), false);
        expect(originalPath.readAsBytesSync(), original);
        final retry = await f.data('export_retry', f.slotArgs);
        expect(retry['status'], 'written');
        expect(moved.readAsBytesSync(), original);
        expect(originalPath.existsSync(), false);
        final status = f.app.getSlotExportStatus(f.slot.id);
        expect(await f.data('export_status', f.slotArgs), status.toJson());
        expect(retry, status.latestAttempt!.toJson());
        expect(
          retry['selectionAuditEventId'],
          initialExport['selectionAuditEventId'],
        );

        const edits = 'Hand-edited game file';
        moved.writeAsStringSync(edits);
        final blocked = await f.data(
          'decisions_select',
          f.selectionArgs(second),
        );
        expect((blocked['export']! as Json)['status'], 'blocked-modified');
        expect(f.app.getSlot(f.slot.id).selectedCandidateId, second.id);
        expect(
          await f.data('decisions_slot', f.slotArgs),
          blocked['selection'],
        );
        expect(
          await f.data('export_retry', f.slotArgs),
          containsPair('status', 'blocked-modified'),
        );
        final force = {...f.slotArgs, 'overwriteModified': true};
        for (final args in [
          force,
          {...force, 'instruction': ' \t '},
        ]) {
          _expectToolError(
            await f.error('export_retry', args),
            'MISSING_AUTHORITY',
            null,
          );
        }
        _expectToolError(
          await f.error('export_retry', {...force, 'instruction': 'x' * 16385}),
          'INVALID_REQUEST',
          'instruction',
        );
        expect(moved.readAsStringSync(), edits);
        final written = await f.data('export_retry', {
          ...force,
          'instruction': 'Replace the manual edit with the chosen draft.',
        });
        expect(written['status'], 'written');
        expect(
          written['selectionAuditEventId'],
          (blocked['decision']! as Json)['auditEventId'],
        );
        expect(moved.readAsBytesSync(), replacement);

        final cleared = await f.data('decisions_review', {
          ..._reviewArgs(second),
          'nextState': 'rejected',
          'expectedSlotRevision': f.app.getSlot(f.slot.id).revision,
          'disposition': 'clear',
        });
        expect((cleared['export']! as Json)['status'], 'kept');
        expect((cleared['selection']! as Json)['selected'], isNull);
        expect(
          (cleared['selectionDecision']! as Json)['auditEventId'],
          (cleared['decision']! as Json)['auditEventId'],
        );
        expect(moved.readAsBytesSync(), replacement);
        final reset = await f.data('export_set_target', f.targetArgs(null));
        expect(reset, f.app.getSlotExportTarget(f.slot.id).toJson());
        expect(reset['mode'], 'default');
        expect(moved.readAsBytesSync(), replacement);
        expect(await f.client.finish(), isEmpty);
      });

      test('preserves target and retry error order', () async {
        final f = await _DecisionFixture.open(temp());
        final unsafe = f.targetArgs('../outside.png');
        expect(
          await f.error('export_set_target', {
            ...unsafe,
            'expectedRevision': 42,
          }),
          containsPair('code', 'NOT_FOUND'),
        );
        f.linkGame();
        final saved = await f.data(
          'export_set_target',
          f.targetArgs('safe/draft.png'),
        );
        expect(saved['revision'], 1);
        final before = f.app.watermark;
        final conflict = await f.error('export_set_target', unsafe);
        expect(
          conflict,
          allOf(
            containsPair('code', 'CONFLICT'),
            containsPair('current', saved),
          ),
        );
        _expectToolError(
          await f.error('export_set_target', f.targetArgs('../outside.png')),
          'INVALID_REQUEST',
          'relativePath',
        );
        await f.game.rename(f.file('Disconnected').path);
        _expectToolError(
          await f.error('export_set_target', f.targetArgs('other.png')),
          'SERVICE_UNAVAILABLE',
          null,
        );
        for (final (id, code, path) in [
          ('broken', 'INVALID_REQUEST', 'slotId'),
          (_unknownId, 'NOT_FOUND', null),
        ]) {
          final request = {'slotId': id, 'overwriteModified': true};
          _expectToolError(
            await f.error('export_retry', request),
            'MISSING_AUTHORITY',
            null,
          );
          _expectToolError(
            await f.error('export_retry', {
              ...request,
              'instruction': 'Overwrite the game file.',
            }),
            code,
            path,
          );
        }
        _expectToolError(
          await f.error('export_retry', {
            ...f.slotArgs,
            'instruction': 'No automatic overwrite.',
          }),
          'INVALID_REQUEST',
          'instruction',
        );
        expect(f.app.watermark, before);
        expect(f.app.getSlotExportTarget(f.slot.id).toJson(), saved);
        expect(Directory(f.file('Disconnected/art').path).existsSync(), false);
        expect(await f.client.finish(), isEmpty);
      });

      test(
        'preserves an unresolved backup even on an authorized retry',
        () async {
          final f = await _DecisionFixture.open(
            temp(),
            linked: true,
            exportFiles: const _PartialReplacement(),
          );
          final first = await f.artwork(1);
          final second = await f.artwork(2);
          final published = await f.selectInApp(first);
          final failed = await f.selectInApp(second);
          final backupPaths = failed.export!.recoveryPaths;
          expect(backupPaths, hasLength(1));
          final backup = f.gameFile(backupPaths.single);
          final finalFile = f.gameFile(published.export!.path!);
          final original = _mediaFixture('sequence-0.png');
          expect(backup.readAsBytesSync(), original);
          expect(finalFile.existsSync(), false);
          final failedStatus = f.app.getSlotExportStatus(f.slot.id);
          expect(
            await f.data('export_status', f.slotArgs),
            failedStatus.toJson(),
          );
          expect(failedStatus.state, ExportState.failed);
          final retry = await f.data('export_retry', {
            ...f.slotArgs,
            'overwriteModified': true,
            'instruction':
                'Restore the chosen artwork even if the target has changed.',
          });
          final changed = await f.data(
            'decisions_select',
            f.selectionArgs(first),
          );
          for (final attempt in [retry, changed['export']! as Json]) {
            expect(attempt['status'], 'failed');
            expect(attempt['recoveryPaths'], backupPaths);
            expect(jsonEncode(attempt), isNot(contains(f.game.path)));
          }
          expect(f.app.getSlot(f.slot.id).selectedCandidateId, first.id);
          expect(backup.readAsBytesSync(), original);
          expect(finalFile.existsSync(), false);
          expect(await f.client.finish(), isEmpty);
        },
      );

      test(
        'returns a durable selection while a held lease leaves export pending',
        () async {
          final f = await _DecisionFixture.open(temp(), linked: true);
          final candidate = await f.artwork(1);
          final lock = (await CoordinationLock.open(
            f.library,
            'export-${f.slot.id}.lock',
            create: true,
          ))!;
          try {
            expect(await lock.tryAcquire(FileLock.exclusive), true);
            final response = await f.data(
              'decisions_select',
              f.selectionArgs(candidate),
            );
            expect(response['export'], containsPair('status', 'pending'));
            expect(
              response['selection'],
              f.app.getSlotDecision(f.slot.id).toJson(),
            );
            expect(f.app.getSlot(f.slot.id).selectedCandidateId, candidate.id);
            final status = await f.data('export_status', f.slotArgs);
            expect(status['state'], 'pending');
            expect(status['latestAttempt'], isNull);
            expect(Directory(childPath(f.game, 'art')).existsSync(), false);
          } finally {
            await lock.close();
          }
          expect(await f.client.finish(), isEmpty);
        },
      );
    },
    skip: !Platform.isWindows,
    timeout: hangGuard,
  );
}

Json _reviewArgs(CandidateRecord candidate) => {
  'candidateId': candidate.id,
  'expectedCandidateRevision': candidate.revision,
  'nextState': 'approved',
  'instruction': '  Review this draft.  ',
};

void _expectToolError(Json error, String code, String? field) {
  expect(error['code'], code, reason: '$error');
  if (field != null) {
    expect(error['issues'], contains(containsPair('path', field)));
  }
}

final class _DecisionFixture {
  _DecisionFixture(
    this.root,
    this.game,
    this.library,
    this.app,
    this.asset,
    this.slot,
    this.client,
  );

  final Directory root;
  final Directory game;
  final String library;
  final AssetWeave app;
  final AssetRecord asset;
  final SlotRecord slot;
  final StdioSession client;

  static Future<_DecisionFixture> open(
    Directory root, {
    bool linked = false,
    WindowsExportFs exportFiles = const WindowsExportFs(),
  }) async {
    final library = childPath(root, 'decision library');
    final game = Directory(childPath(root, 'game'))..createSync();
    File(childPath(game, 'project.godot')).writeAsStringSync(
      'config_version=5\n[application]\nconfig/name="Drafts"\n',
    );
    final time = DecisionTime(_catalogTime);
    final app = await AssetWeave.open(
      LibraryRef(library),
      channel: Channel.app,
      clock: time.now,
      exportWait: time.exportWait,
      exportFileSystem: exportFiles,
    );
    addTearDown(app.close);
    final (asset, slot) = _captureTarget(app);
    final client = StdioSession(
      await Process.start(Platform.resolvedExecutable, [
        'run',
        '--verbosity=error',
        'test/fixtures/decision_console.dart',
        library,
        _catalogTime.toIso8601String(),
      ], environment: testEnvironment(root)),
    );
    addTearDown(client.dispose);
    final fixture = _DecisionFixture(
      root,
      game,
      library,
      app,
      asset,
      slot,
      client,
    );
    if (linked) fixture.linkGame();
    await client.initialize();
    // Wait for the agent catalog open before beginning app-side writes.
    expect(
      _data(await client.tool('catalog_slot', fixture.slotArgs)),
      slot.toJson(),
    );
    return fixture;
  }

  void linkGame() =>
      app.saveGameProject(asset.projectId, gameFolder: game.path);
  File file(String path) => File(childPath(root, path));
  File gameFile(String path) => File(
    childPath(game, path.startsWith('res://') ? path.substring(6) : path),
  );
  Json get slotArgs => {'slotId': slot.id};
  Future<Json> data(String name, Json args) async =>
      _data(await client.tool(name, args));
  Future<Json> error(String name, Json args) async =>
      _error(await client.tool(name, args));

  Json selectionArgs(CandidateRecord? candidate) => {
    ...slotArgs,
    'expectedSlotRevision': app.getSlot(slot.id).revision,
    'nextCandidateId': candidate?.id,
    if (candidate != null) 'expectedCandidateRevision': candidate.revision,
    'instruction': 'Use this slot selection.',
  };

  Json stageArgs(String? stage) => {
    'assetId': asset.id,
    'expectedAssetRevision': app.getAsset(asset.id).revision,
    'stage': stage,
    'instruction': 'Record this stage for the artwork.',
  };

  Json targetArgs(String? path) => {
    ...slotArgs,
    'expectedRevision': app.getSlotExportTarget(slot.id).revision,
    'relativePath': path,
  };

  Future<CandidateRecord> artwork(int operation) async {
    final artifact = await _mediaCapture(
      app,
      root,
      asset,
      [('draft.png', _mediaFixture('sequence-${operation - 1}.png'))],
      operation: operation,
      slot: slot,
    );
    return app.getCandidate(artifact.candidateId!);
  }

  Future<SelectionResult> selectInApp(CandidateRecord candidate) =>
      app.selectCandidate(
        slot.id,
        SelectCandidateInput(
          expectedSlotRevision: app.getSlot(slot.id).revision,
          nextCandidateId: candidate.id,
          expectedCandidateRevision: candidate.revision,
        ),
      );

  (int, int) authorityAndAuditCount() {
    final db = sqlite3.open(
      childPath(Directory(library), 'catalog.sqlite'),
      mode: OpenMode.readOnly,
    );
    try {
      final counts = db
          .select(
            'SELECT (SELECT COUNT(*) FROM authorities) a, (SELECT COUNT(*) FROM audit_events) e',
          )
          .single;
      return (counts['a'] as int, counts['e'] as int);
    } finally {
      db.close();
    }
  }
}

final class _PartialReplacement extends WindowsExportFs {
  const _PartialReplacement();

  @override
  Future<void> replace(String target, String staged, String backup) async {
    File(target).renameSync(backup);
    throw const FileSystemException('Native replacement was incomplete.');
  }
}
