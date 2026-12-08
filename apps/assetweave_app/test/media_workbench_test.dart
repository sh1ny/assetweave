import 'dart:async';
import 'dart:io';

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/media/media_commands.dart';
import 'package:assetweave_app/src/media/media_session.dart';
import 'package:assetweave_app/src/media/media_stage.dart';
import 'package:assetweave_app/src/media/media_thumbnails.dart';
import 'package:assetweave_app/src/workbench.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'session_test.dart' show ManualTicks;

void main() {
  late _Fixture f;
  setUp(() async => f = await _Fixture.open());

  testWidgets('opens the slot grid and pages it with one focus stop', (
    tester,
  ) async {
    await tester.runAsync(() => f.seed(21));
    await f.mount(tester);
    expect(find.text('21 candidates'), findsOneWidget);
    expect(find.text('Unreviewed'), findsOneWidget); // Inspector, not tiles.
    final before = f.core.watermark;
    await tester.tap(find.byKey(const ValueKey('slot-grid')));
    await tester.pump(kDoubleTapTimeout);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    expect(f.media.current?.name, 'Capture 21');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(f.media.current?.name, 'Capture 20');
    await tester.runAsync(f.media.loadMore);
    await tester.pump();
    expect(f.media.items.last.name, 'Capture 1');
    await tester.runAsync(f.media.openCandidate);
    await tester.pump();
    expect(find.byKey(const ValueKey('media-stage')), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Artwork stage');
    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    expect(f.media.viewer?.zoom, 32);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    expect(f.media.viewer?.zoom, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Slot candidates');
    expect(f.media.current?.name, 'Capture 20');
    expect(f.core.watermark, before);
  });

  testWidgets(
    'distinguishes an empty slot all hidden candidates and failed loads',
    (tester) async {
      await f.mount(tester);
      expect(find.text('No candidates in Icon yet'), findsOneWidget);
      final row = await tester.runAsync(() => f.capture());
      f.core.setCandidateHidden(
        row!.candidateId!,
        expectedRevision: 1,
        hidden: true,
      );
      await tester.runAsync(f.media.refresh);
      await tester.pump();
      expect(find.text('The only candidate here is hidden'), findsOneWidget);
      await tester.runAsync(() => f.media.setIncludeHidden(true));
      await tester.pump();
      expect(f.media.items.single.candidate.hidden, isTrue);
      f.probe.failGrid = true;
      await tester.runAsync(() => f.select(f.other));
      await tester.pump();
      expect(
        find.text("Couldn't load the candidates for Idle."),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('No candidates in Idle yet'), findsNothing);
    },
  );

  test(
    'retains the loaded key extent and scroll anchor after an agent capture',
    () async {
      await f.seed(43);
      await f.media.refresh();
      await f.media.loadMore();
      final old = f.media.items.map((row) => row.candidate.id).toList();
      final anchor = old[6];
      f.media.selectCandidate(anchor);
      final artwork = await f.capture(agent: true);
      await f.session.pollNow();
      await f.media.refresh();
      expect(f.media.items.map((row) => row.candidate.id), [
        artwork.candidateId,
        ...old,
      ]);
      expect(f.media.current?.candidate.id, anchor);
      expect(f.media.arrivals, {artwork.candidateId});
      expect(f.media.counts.shown, 44);
      expect(f.media.treeCounts[f.slot.id]?.shown, 44);
      await f.media.loadMore();
      expect(
        f.media.items.map((row) => row.candidate.id).toSet(),
        hasLength(44),
      );
    },
  );

  test('queues one follow-up during a held refresh', () async {
    await f.seed(21);
    await f.media.refresh();
    await f.media.loadMore();
    final barrier = f.probe.holdGrid = _Barrier();
    final before = f.probe.grids.length;
    final first = f.media.refresh();
    await barrier.entered.future;
    unawaited(f.media.refresh());
    unawaited(f.media.refresh());
    barrier.release.complete();
    await first;
    expect(f.probe.grids.length, before + 2);
    expect(f.media.items.last.name, 'Capture 1');
  });

  test('ignores pages from a previous slot filter and library', () async {
    await f.seed(1);
    await f.media.refresh();
    final barrier = f.probe.holdGrid = _Barrier();
    final old = f.media.refresh();
    await barrier.entered.future;
    await f.select(f.other);
    await f.media.setIncludeHidden(true);
    barrier.release.complete();
    await old;
    expect(f.media.slot?.id, f.other.id);
    expect(f.media.items, isEmpty);
    expect(f.media.includeHidden, isTrue);
  });

  test('fences offscreen thumbnail work and late results', () async {
    final waiting = <String, Completer<ArtworkFrame>>{};
    final loader = ThumbnailQueue(
      (id, _, _) => (waiting[id] = Completer()).future,
    );
    final a = loader.request('a', 50, 50);
    final b = loader.request('b', 50, 50);
    final offscreen = loader.request('offscreen', 50, 50);
    final visible = loader.request('visible', 50, 50);
    a.cancel();
    offscreen.cancel();
    expect(waiting.keys, ['a', 'b']);
    waiting['a']!.complete(const ArtworkFrame(null));
    expect(await a.result, isNull);
    expect(await offscreen.result, isNull);
    await Future<void>.value();
    expect(waiting.keys, ['a', 'b', 'visible']);
    waiting['b']!.complete(const ArtworkFrame(null));
    waiting['visible']!.complete(const ArtworkFrame(null));
    expect(await b.result, isNotNull);
    expect(await visible.result, isNotNull);
    loader.dispose();
  });

  test('shows only visible thumbnails and scales artwork to the tile', () {
    expect(fitMedia(const Size(32, 32), const Size(120, 120)), 3);
    expect(fitMedia(const Size(200, 400), const Size(100, 100)), 0.25);
  });

  test(
    'separates busy and damaged states and retries a busy tile once',
    () async {
      await f.capture();
      await f.media.refresh();
      final current = f.media.current!;
      f.probe.describeLimit = const (MediaReason.decodeLimit, MediaLimit.busy);
      await f.media.openCandidate();
      expect(f.media.displayMember?.detail, MediaLimit.busy);
      expect(f.media.canSave, isTrue);
      f.probe.describeLimit = const (MediaReason.missingOrCorrupt, null);
      await f.media.tryAgain();
      expect(f.media.displayMember?.reason, MediaReason.missingOrCorrupt);
      expect(f.media.canSave, isFalse);
      expect(f.media.current?.candidate.id, current.candidate.id);
    },
  );

  test(
    'restores grid candidate focus and scroll after viewer navigation',
    () async {
      await f.seed(3);
      await f.media.refresh();
      f.media.selectCandidate(f.media.items.first.candidate.id);
      final before = f.core.watermark;
      await f.media.openCandidate();
      await f.media.stepCandidate(1);
      final viewed = f.media.viewer!.candidateId;
      expect(viewed, f.media.items[1].candidate.id);
      expect(f.media.back(), isTrue);
      expect(f.media.viewer, isNull);
      expect(f.media.current?.candidate.id, viewed);
      expect(f.core.watermark, before);
    },
  );

  test(
    'round-trips valid media navigation and discards invalid keys',
    () async {
      await f.capture();
      await f.media.refresh();
      final state = f.media.navigation;
      expect(MediaNavigation.fromJson(state.toJson()).toJson(), state.toJson());
      final invalid = MediaNavigation.fromJson({
        ...state.toJson(),
        'slotId': '../escape',
        'candidateId': 'x',
        'scope': 'clips',
        'inspector': 'requests',
      });
      expect(invalid.slotId, isNull);
      expect(invalid.candidateId, isNull);
      expect(invalid.scope, isNull);
      expect(invalid.inspector, MediaInspectorTab.facts);
    },
  );

  test('keeps whole-pixel zoom and clamps pointer and keyboard pan', () {
    final stage = const Size(400, 400);
    final image = const Size(64, 64);
    expect(fitMedia(image, const Size(352, 352)), 5);
    expect(
      clampMediaPan(const Offset(1000, -1000), image * 8, stage),
      const Offset(80, -80),
    );
    expect(clampMediaPan(const Offset(100, 100), image, stage), Offset.zero);
  });

  test('smooths fractional Fit and restores exact one-to-one scale', () {
    expect(fitMedia(const Size(2048, 1024), const Size(512, 512)), 0.25);
    expect(mediaFilter(0.25), FilterQuality.medium);
    expect(mediaFilter(1), FilterQuality.none);
    expect(mediaFilter(2), FilterQuality.none);
  });

  test(
    'shows a GIF still and steps through sequence members without playback',
    () async {
      await f.capture(files: ['variable-disposal.gif']);
      final sequence = await f.capture(
        files: ['sequence-0.png', 'sequence-1.png'],
      );
      await f.media.refresh();
      await f.media.openCandidate();
      expect(f.media.viewer?.artworkId, sequence.id);
      expect(f.media.displayMember?.member.ordinal, 0);
      await f.media.stepFile(1);
      expect(f.media.displayMember?.member.ordinal, 1);
      await f.media.stepCandidate(1);
      expect(f.media.displayMember?.frameCount, 3);
      await f.media.stepFile(1);
      expect(f.media.displayMember?.member.ordinal, 0);
    },
  );

  test(
    're-verifies media only for the open artwork and explicit retry',
    () async {
      await f.seed(2);
      await f.media.refresh();
      await f.media.openCandidate();
      final original = f.media.viewer!.artworkId;
      expect(f.probe.describes, [original]);
      await f.capture(agent: true);
      await f.session.pollNow();
      await f.media.refresh();
      expect(f.probe.describes, [original]);
      f.core.setArtifactHidden(original, expectedRevision: 1, hidden: true);
      await f.session.pollNow();
      await f.media.refresh();
      expect(f.probe.describes, [original, original]);
      await f.media.tryAgain();
      expect(f.probe.describes, [original, original, original]);
    },
  );

  test(
    'hides from the grid or viewer and undoes by the saved revision',
    () async {
      await f.seed(2);
      await f.media.refresh();
      final first = f.media.current!.candidate;
      await f.media.toggleHidden();
      expect(f.media.current?.candidate.id, isNot(first.id));
      await f.media.undoVisibility();
      expect(f.core.getCandidate(first.id).revision, 3);
      f.media.selectCandidate(first.id);
      await f.media.openCandidate();
      await f.media.toggleHidden();
      expect(f.media.viewer?.candidateId, first.id);
      expect(f.media.current?.candidate.hidden, isTrue);
      expect(f.core.getCandidate(first.id).reviewState, first.reviewState);
    },
  );

  test('does not retry hide or undo after a revision conflict', () async {
    await f.seed(1);
    await f.media.refresh();
    final candidate = f.media.current!.candidate;
    f.core.setCandidateHidden(candidate.id, expectedRevision: 1, hidden: true);
    final before = f.core.watermark;
    await f.media.toggleHidden();
    expect(f.media.visibilityConflict, isTrue);
    expect(f.core.watermark, before);
    expect(f.probe.writes, 1);
  });

  test(
    'follows a hidden cross-project input and restores its origin',
    () async {
      final otherProject = f.core.createProject(
        CreateProjectInput(name: 'Elsewhere'),
      );
      final owner = f.core.createAsset(
        otherProject.id,
        CreateCatalogInput(name: 'Base'),
      );
      final input = await f.capture(owner: owner);
      f.core.setArtifactHidden(input.id, expectedRevision: 1, hidden: true);
      final output = await f.capture(
        inputs: [ArtifactInput(input.id, role: 'base')],
      );
      await f.media.refresh();
      await f.media.openCandidate();
      f.media.setZoom(6);
      expect(f.media.facts?.inputs.single.name, input.name);
      expect(f.media.facts?.inputs.single.hidden, isTrue);
      await f.media.openArtwork(input.id);
      expect(f.media.viewer?.candidateId, isNull);
      expect(f.media.facts?.project.name, 'Elsewhere');
      expect(f.media.canStepCandidate(1), isFalse);
      final restored = Completer<void>();
      void changed() {
        if (f.media.facts?.artwork.id == output.id && !restored.isCompleted) {
          restored.complete();
        }
      }

      f.media.addListener(changed);
      try {
        expect(f.media.back(), isTrue);
        await restored.future;
        expect(f.media.viewer?.zoom, 6);
      } finally {
        f.media.removeListener(changed);
      }
    },
  );

  test(
    'keeps ordered provenance files and placement visible after damage',
    () async {
      const source = ClaimSource('fixture');
      final input = await f.capture();
      final art = await f.capture(
        inputs: [
          ArtifactInput(input.id, role: 'one'),
          ArtifactInput(input.id, role: 'two'),
        ],
        claims: [
          const ProvenanceClaim.known('prompt', source, 'Draw this'),
          const ProvenanceClaim.unknown('model', source),
          const ProvenanceClaim.absent('producer', source),
        ],
      );
      File.fromUri(
        Directory(f.ref.path).uri.resolve('artwork/${art.id}/0000.bin'),
      ).deleteSync();
      await f.media.refresh();
      await f.media.openCandidate();
      expect(f.media.damaged, isTrue);
      final facts = f.media.facts!;
      expect(facts.claims.map((claim) => claim.toJson()['state']), [
        'known',
        'unknown',
        'absent',
        'not-recorded',
      ]);
      expect(facts.inputs.map((input) => input.edge.role), ['one', 'two']);
      expect(facts.artwork.members.single.sha256, art.members.single.sha256);
      expect(f.media.current?.placedBy, Channel.app);
      expect(f.media.current?.selected, isFalse);
    },
  );

  test(
    'keeps a correction draft across views and appends its revision',
    () async {
      final art = await f.capture(
        claims: [
          const ProvenanceClaim.known('model', ClaimSource('capture'), 'First'),
        ],
      );
      await f.media.refresh();
      final claim = f.core.listProvenance(art.id).items.single;
      final draft = f.media.beginCorrection(claim)..text = 'Corrected';
      f.media.chooseInspector(MediaInspectorTab.placement);
      await f.media.openCandidate();
      f.media.chooseInspector(MediaInspectorTab.facts);
      expect(f.media.correctionDraft(claim.id), same(draft));
      await f.media.saveCorrection(draft);
      final revisions = f.core.provenanceHistory(claim.id).items;
      expect(revisions.map((r) => (r.revision, r.value)), [
        (1, 'First'),
        (2, 'Corrected'),
      ]);
      expect(revisions.last.source.kind, 'app');
      expect(f.media.correctionDraft(claim.id), isNull);
    },
  );

  testWidgets(
    'saves an inline correction from the inspector and restores focus',
    (tester) async {
      final art = await tester.runAsync(
        () => f.capture(
          claims: [
            const ProvenanceClaim.known(
              'model',
              ClaimSource('capture'),
              'First',
            ),
          ],
        ),
      );
      await f.mount(tester);
      await tester.tap(find.text('Correct'));
      await tester.pump();
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Corrected value');
      await tester.enterText(find.byType(EditableText), 'Corrected in place');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump();
      expect(find.text('Corrected in place'), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Correct fact');
      expect(f.core.listProvenance(art!.id).items.single.revision, 2);
    },
  );

  test(
    'rejects blank oversized and over-budget corrections without writing',
    () async {
      final art = await f.capture(
        claims: [
          const ProvenanceClaim.known('model', ClaimSource('capture'), 'First'),
          const ProvenanceClaim.known(
            'prompt',
            ClaimSource('capture'),
            'Original',
          ),
        ],
      );
      await f.media.refresh();
      final claims = f.core.listProvenance(art.id).items;
      final before = f.core.watermark;
      for (final (field, text) in [
        ('model', '  '),
        ('model', 'x' * 201),
        ('prompt', 'x' * (256 * 1024)),
      ]) {
        final record = claims.singleWhere((claim) => claim.field == field);
        final draft = f.media.beginCorrection(record)..text = text;
        await f.media.saveCorrection(draft);
        expect(f.media.correctionDraft(record.id)?.text, text);
        expect(draft.error, isNotNull);
      }
      expect(f.core.watermark, before);
    },
  );

  test('preserves a revision conflict draft until discard or adopt', () async {
    final art = await f.capture(
      claims: [
        const ProvenanceClaim.known('model', ClaimSource('capture'), 'First'),
      ],
    );
    await f.media.refresh();
    final claim = f.core.listProvenance(art.id).items.single;
    final draft = f.media.beginCorrection(claim)..text = 'Mine';
    const edited = ProvenanceClaim.known(
      'model',
      ClaimSource('agent'),
      'Theirs',
    );
    f.agent.correctProvenance(claim.id, expectedRevision: 1, claim: edited);
    await f.media.saveCorrection(draft);
    expect(draft.conflict?.value, 'Theirs');
    expect(draft.text, 'Mine');
    f.media.resolveCorrection(draft, adopt: true);
    expect(draft.revision, 2);
    expect(f.core.getProvenanceClaim(claim.id).value, 'Theirs');
    await f.media.saveCorrection(draft);
    expect(f.core.getProvenanceClaim(claim.id).value, 'Mine');
  });
}

final class _Barrier {
  final entered = Completer<void>();
  final release = Completer<void>();
}

final class _Probe {
  final grids = <ReadGrid>[];
  final describes = <String>[];
  _Barrier? holdGrid;
  bool failGrid = false;
  int writes = 0;
  (MediaReason, MediaLimit?)? describeLimit;
  bool widgetThumbnails = false;
}

final class _Fixture {
  _Fixture(
    this.root,
    this.ref,
    this.core,
    this.agent,
    this.session,
    this.asset,
    this.slot,
    this.other,
    this.probe,
    this._clock,
  );

  final Directory root;
  final LibraryRef ref;
  final AssetWeave core;
  final AssetWeave agent;
  final CatalogSession session;
  final AssetRecord asset;
  final SlotRecord slot;
  final SlotRecord other;
  final _Probe probe;
  final _Clock _clock;
  int _captures = 0;

  MediaSession get media => session.mediaWorkbench;

  static Future<_Fixture> open() async {
    final root = Directory.systemTemp.createTempSync('assetweave-media-view-');
    final ref = LibraryRef(root.uri.resolve('library').toFilePath());
    final clock = _Clock();
    final core = await AssetWeave.open(
      ref,
      channel: Channel.app,
      clock: clock.read,
    );
    final agent = await AssetWeave.open(
      ref,
      channel: Channel.agent,
      clock: clock.read,
    );
    final project = core.createProject(CreateProjectInput(name: 'Harbor'));
    final asset = core.createAsset(
      project.id,
      CreateCatalogInput(name: 'Gear'),
    );
    final slot = core.createSlot(asset.id, CreateCatalogInput(name: 'Icon'));
    final other = core.createSlot(asset.id, CreateCatalogInput(name: 'Idle'));
    final probe = _Probe();
    final session = CatalogSession(
      connect: () async =>
          _ProbeHost(await LocalCoreHost.open(ref, clock: clock.read), probe),
      clock: clock.read,
      schedule: ManualTicks().schedule,
    );
    addTearDown(() async {
      await session.close();
      session.dispose();
      agent.close();
      core.close();
      root.deleteSync(recursive: true);
    });
    await session.open();
    session.select(project);
    final f = _Fixture(
      root,
      ref,
      core,
      agent,
      session,
      asset,
      slot,
      other,
      probe,
      clock,
    );
    await f.select(slot);
    return f;
  }

  Future<void> select(SlotRecord slot) async {
    await session.captureWorkbench.select(asset, slot);
    await media.refresh();
  }

  Future<void> seed(int n) async {
    for (var i = 0; i < n; i++) {
      await capture();
    }
  }

  Future<ArtifactRecord> capture({
    bool agent = false,
    List<String> files = const ['sequence-0.png'],
    AssetRecord? owner,
    List<ArtifactInput> inputs = const [],
    List<ProvenanceClaim> claims = const [],
  }) async {
    final n = ++_captures;
    _clock.value = _clock.value.add(const Duration(seconds: 1));
    final sources = [
      for (final (index, name) in files.indexed)
        FileSource(
          (File.fromUri(root.uri.resolve('media-$index'))..writeAsBytesSync(
                File('../../packages/assetweave_core/test/fixtures/media/$name')
                    .readAsBytesSync(),
              ))
              .path,
          sourceName: name,
        ),
    ];
    return (await (agent ? this.agent : core).captureFiles(
      CaptureInput(
        operationId: 'aa5ac953-16b4-40f3-be53-${'$n'.padLeft(12, '0')}',
        projectId: (owner ?? asset).projectId,
        assetId: (owner ?? asset).id,
        slotId: owner == null ? slot.id : null,
        inputs: inputs,
        claims: claims,
        kind: files.length == 1 ? 'still' : 'png-sequence',
        name: 'Capture $n',
        sources: sources,
      ),
    )).artifact!;
  }

  Future<void> mount(WidgetTester tester) async {
    probe.widgetThumbnails = true;
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(media.refresh);
    await tester.pumpWidget(AssetWeaveApp(session: session, setTitle: (_) {}));
    await tester.pump();
  }
}

final class _Clock {
  DateTime value = DateTime.utc(2026, 12, 4, 9);
  DateTime read() => value;
}

final class _ProbeHost extends Fake implements CoreHost {
  _ProbeHost(this.host, this.probe);
  final LocalCoreHost host;
  final _Probe probe;

  @override
  Future<T> media<T>(MediaCommand<T> command) async {
    if (probe.widgetThumbnails && command is ReadThumbnail) {
      // These widget cases exercise selection and empty states. Native
      // verification isolates must not outlive the tester's fake clock.
      return const ArtworkFrame(null) as T;
    }
    if (command case final ReadGrid grid) {
      probe.grids.add(grid);
      if (probe.failGrid) throw const CoreBusy();
      if (probe.holdGrid case final barrier?) {
        probe.holdGrid = null;
        barrier.entered.complete();
        await barrier.release.future;
      }
    }
    if (command case DescribeArtwork(:final id)) {
      probe.describes.add(id);
      if (probe.describeLimit case (final reason, final detail)) {
        final result = await host.media(ReadArtwork(id));
        return MediaDescription(
          result.snapshot,
          reason == MediaReason.missingOrCorrupt
              ? MediaIntegrity.unavailable
              : MediaIntegrity.unchecked,
          MediaPlayback.unconfigured,
          [
            for (final member in result.members)
              MemberMedia(member: member, reason: reason, detail: detail),
          ],
        ) as T;
      }
    }
    if (command is ChangeVisibility) probe.writes++;
    return host.media(command);
  }

  @override
  String get path => host.path;
  @override
  Future<ProjectWindow> window(int depth, String? selectedId) =>
      host.window(depth, selectedId);
  @override
  Future<Set<String>> projectsCreatedAfter(int watermark, List<String> ids) =>
      host.projectsCreatedAfter(watermark, ids);
  @override
  Future<QueryPage<AssetRecord>> assets(String projectId, PageInput input) =>
      host.assets(projectId, input);
  @override
  Future<QueryPage<SlotRecord>> slots(String assetId, PageInput input) =>
      host.slots(assetId, input);
  @override
  Future<QueryPage<ArtifactSummary>> artworks(
    String assetId,
    PageInput input, {
    bool includeHidden = false,
  }) => host.artworks(assetId, input, includeHidden: includeHidden);
  @override
  Future<Set<String>> agentArtworksCreatedAfter(
    int watermark,
    List<String> ids,
  ) => host.agentArtworksCreatedAfter(watermark, ids);
  @override
  Future<RecoveryCounts> reconcileContent() => host.reconcileContent();
  @override
  Future<int?> poll() => host.poll();
  @override
  Future<void> close() => host.close();
}
