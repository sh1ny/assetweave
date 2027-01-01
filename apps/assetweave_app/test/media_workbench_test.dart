import 'dart:async';
import 'dart:io';

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/controls.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/decision_commands.dart';
import 'package:assetweave_app/src/media/media_commands.dart';
import 'package:assetweave_app/src/media/media_session.dart';
import 'package:assetweave_app/src/media/media_stage.dart';
import 'package:assetweave_app/src/media/media_thumbnails.dart';
import 'package:assetweave_app/src/workbench.dart';
import 'package:assetweave_app/src/workspace_commands.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/media/media_runtime.dart' show MediaRuntime;
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../packages/assetweave_core/test/fixtures/display_models.dart'
    show testPng;
import 'session_test.dart' show ManualTicks;

void main() {
  late MediaFixture f;
  setUp(() async => f = await MediaFixture.open());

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
    await tester.runAsync(() => tester.sendKeyEvent(LogicalKeyboardKey.keyX));
    await tester.pumpAndSettle();
    expect(f.media.compare.ids, [f.media.current!.candidate.id]);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final focusedAfterMarkedGrid = FocusManager.instance.primaryFocus!.context!;
    expect(
      find.ancestor(
        of: find.byWidget(focusedAfterMarkedGrid.widget),
        matching: find.byKey(const ValueKey('slot-grid')),
      ),
      findsNothing,
    );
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
    'pages the filmstrip and restores the filtered grid without deciding',
    (tester) async {
      await tester.runAsync(() => f.seed(21));
      await f.mount(tester, viewport: const Size(1024, 720));
      await tester.runAsync(() => f.media.setIncludeHidden(true));
      await tester.pump();
      final before = f.core.watermark;
      await tester.runAsync(f.media.openCandidate);
      await tester.pump();
      expect(find.byKey(const ValueKey('decision-filmstrip')), findsOneWidget);
      expect(f.media.inspector.name, 'decisions');
      final first = f.media.items.first.candidate.id;
      final second = f.media.items[1].candidate.id;
      await tester.tap(find.byKey(ValueKey('alternative-$first')));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.runAsync(
        () => tester.sendKeyEvent(LogicalKeyboardKey.enter),
      );
      await tester.pump();
      expect(f.media.viewer?.candidateId, second);
      await tester.runAsync(
        () => tester.sendKeyEvent(LogicalKeyboardKey.pageUp),
      );
      await tester.pump();
      expect(f.media.viewer?.candidateId, first);
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pump();
      await tester.runAsync(
        () => tester.tap(
          find.byKey(const ValueKey('decision-more-alternatives')),
        ),
      );
      await tester.pump();
      expect(f.media.items.length, 21);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(f.media.includeHidden, isTrue);
      expect(f.media.current?.candidate.id, first);
      expect(f.media.items.length, 21);
      expect(f.core.watermark, before);
    },
  );

  testWidgets(
    'keeps the stage but refuses decisions for a placement outside scope',
    (tester) async {
      final artwork = (await tester.runAsync(f.capture))!;
      await f.mount(tester);
      await tester.runAsync(f.media.openCandidate);
      await tester.pump();
      final id = artwork.candidateId!;
      f.core.setCandidateHidden(id, expectedRevision: 1, hidden: true);
      await tester.runAsync(f.media.refresh);
      await tester.pump();
      final watermark = f.core.watermark;
      expect(
        find.byKey(const ValueKey('decision-scope-mismatch')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('media-stage')), findsOneWidget);
      expect(find.text('Unhide'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.pump();
      expect(f.core.watermark, watermark);
      expect(f.media.viewer?.artworkId, artwork.id);
    },
  );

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
      await f.session.captureWorkbench.refresh();
      expect(
        f
            .session
            .captureWorkbench
            .assetOverview
            ?.slots[f.slot.id]
            ?.counts
            .shown,
        44,
      );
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
    final barrier = f.probe.holdGrid = GridBarrier();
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
    final barrier = f.probe.holdGrid = GridBarrier();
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

  testWidgets('small grid retains pending and GIF tags', (tester) async {
    final gif = (await tester.runAsync(
      () => f.capture(files: ['variable-disposal.gif']),
    ))!;
    final pending = Completer<ArtworkFrame>();
    f.probe.thumbnail = (_) => pending.future;
    await f.mount(tester);
    await tester.tap(find.text('S'));
    await tester.pumpAndSettle();
    await f.probe.ticks.firePending(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Loading…'), findsOneWidget);
    final description = (await tester.runAsync(
      () => f.core.describeMedia(gif.id),
    ))!;
    pending.complete(ArtworkFrame(description.members.single));
    await tester.pumpAndSettle();
    expect(find.text('GIF · 3 frames'), findsOneWidget);
    expect(find.text('Loading…'), findsNothing);
  });

  testWidgets('loads visible tiles with resized pixels and member counts', (
    tester,
  ) async {
    final (offscreen, gif, sequence) = (await tester.runAsync(() async {
      final offscreen = await f.capture();
      await f.seed(13);
      final gif = await f.capture(files: ['variable-disposal.gif']);
      final sequence = await f.capture(
        files: ['bounded-sequence-0.png', 'bounded-sequence-1.png'],
      );
      return (offscreen, gif, sequence);
    }))!;
    final pending = {
      for (final artwork in [gif, sequence])
        artwork.id: Completer<ArtworkFrame>(),
    };
    f.probe.thumbnail = (command) =>
        pending[command.id]?.future ?? const ArtworkFrame(null);
    await f.mount(tester);

    final requests = f.probe.thumbnails;
    expect(requests.map((request) => request.id), [sequence.id, gif.id]);
    expect(find.byKey(ValueKey(offscreen.candidateId!)), findsNothing);
    final initial = requests.toList();
    final frames = (await tester.runAsync(
      () => Future.wait(initial.map((command) => command.run(f.core))),
    ))!;
    for (final (index, request) in initial.indexed) {
      pending[request.id]!.complete(frames[index]);
    }
    await tester.pump();
    await tester.pump();

    Finder inTile(ArtifactRecord artwork, Finder child) => find.descendant(
      of: find.byKey(ValueKey(artwork.candidateId!)),
      matching: child,
    );
    final image = tester.widget<MediaImage>(
      inTile(sequence, find.byType(MediaImage)),
    );
    final box = initial.first.width;
    expect(box, inExclusiveRange(0, 2048));
    expect(initial.first.height, box);
    expect((image.pixels.width, image.pixels.height), (box, box));
    expect(image.pixels.rgba, hasLength(box * box * 4));
    expect(image.size.width.floor(), box);
    expect(image.filter, FilterQuality.medium);
    expect(inTile(sequence, find.text('2 files')), findsOneWidget);
    expect(inTile(gif, find.text('GIF · 3 frames')), findsOneWidget);
    final gifImage = tester.widget<MediaImage>(
      inTile(gif, find.byType(MediaImage)),
    );
    final gifScale = gifImage.size.width / frames[1].member!.width!;
    expect(gifScale, greaterThan(1));
    expect(gifScale, gifScale.floorToDouble());
    expect(gifImage.filter, FilterQuality.none);
    expect(inTile(sequence, find.text(sequence.name)), findsOneWidget);
    expect(requests.any((request) => request.id == offscreen.id), isFalse);

    final scroll = _slotScroll(tester);
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(ValueKey(offscreen.candidateId!)), findsOneWidget);
    expect(
      requests.where((request) => request.id == offscreen.id),
      hasLength(1),
    );
  });

  for (final recovers in [false, true]) {
    testWidgets('busy picture and model tiles retry once, success: $recovers', (
      tester,
    ) async {
      final (damaged, busy, model) = (await tester.runAsync(() async {
        await f.seed(14);
        return (
          await f.capture(),
          await f.capture(),
          await f.capture(
            files: ['slow.glb'],
            model: const [0x67, 0x6c, 0x54, 0x46],
          ),
        );
      }))!;
      final busyFrame = ArtworkFrame(
        MemberMedia(
          member: busy.members.single,
          reason: MediaReason.decodeLimit,
          detail: MediaLimit.busy,
        ),
      );
      final damagedFrame = ArtworkFrame(
        MemberMedia(
          member: damaged.members.single,
          reason: MediaReason.missingOrCorrupt,
        ),
      );
      final timedOut = ArtworkFrame(
        MemberMedia(
          member: model.members.single,
          reason: MediaReason.unsupported,
          model: const {'format': 'glb', 'status': 'timeout'},
        ),
      );
      f.probe.thumbnail = (command) => command.id == model.id
          ? timedOut
          : command.id == busy.id
          ? busyFrame
          : command.id == damaged.id
          ? damagedFrame
          : const ArtworkFrame(null);
      await f.mount(tester, viewport: const Size(1024, 700));
      await tester.pump();

      final requests = f.probe.thumbnails.where(
        (request) => request.id == busy.id,
      );
      expect(find.text('Preview timed out'), findsOneWidget);
      expect(find.text('Stored copy damaged'), findsOneWidget);
      expect(requests, hasLength(1));
      final scans = f.probe.thumbnails.where(
        (request) => request.id == model.id,
      );
      expect(scans, hasLength(1));
      expect(find.text('Reading timed out'), findsOneWidget);
      expect(find.text('Retries when shown again'), findsNWidgets(2));
      expect(find.text('Open to try again'), findsNothing);
      if (recovers) {
        final picture = (await tester.runAsync(
          () => requests.single.run(f.core),
        ))!;
        final measured = ArtworkFrame(
          MemberMedia(
            member: model.members.single,
            model: const {
              'format': 'glb',
              'status': 'ready',
              'facts': {'triangles': 12, 'vertices': 0, 'clips': 0},
            },
          ),
        );
        f.probe.thumbnail = (command) => command.id == busy.id
            ? picture
            : command.id == model.id
            ? measured
            : const ArtworkFrame(null);
      }
      final tile = find.byKey(ValueKey(busy.candidateId!));
      final scroll = _slotScroll(tester);
      for (var visit = 0; visit < 2; visit++) {
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(tile, findsNothing);
        scroll.jumpTo(0);
        await tester.pumpAndSettle();
        expect(tile, findsOneWidget);
        expect(find.text('Retries when shown again'), findsNothing);
        if (recovers) {
          expect(
            find.descendant(of: tile, matching: find.byType(MediaImage)),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(ValueKey(model.candidateId!)),
              matching: find.text('12 triangles'),
            ),
            findsOneWidget,
          );
          expect(find.text('Open to try again'), findsNothing);
          expect(find.text('Preview timed out'), findsNothing);
          expect(find.text('Reading timed out'), findsNothing);
          break;
        }
        expect(find.text('Open to try again'), findsNWidgets(2));
        expect(find.text('Preview timed out'), findsOneWidget);
        expect(
          requests,
          hasLength(2),
          reason: 'Return to the tile ${visit + 1}',
        );
        expect(scans, hasLength(2), reason: 'Return to model ${visit + 1}');
        expect(find.text('Reading timed out'), findsOneWidget);
      }
    });
  }

  test(
    'keeps original access when busy but refuses a damaged stored copy',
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

  testWidgets('enters Compare from grid and review without decisions', (
    tester,
  ) async {
    await tester.runAsync(() => f.seed(3));
    await f.mount(tester);
    final [first, second, third] = f.media.items
        .map((row) => row.candidate.id)
        .toList();
    final before = f.core.watermark;
    await _tap(tester, 'compare-mark-$first');
    await _tap(tester, 'compare-mark-$second');
    await _openCompare(tester, f.media);
    expect(_compareKey('compare-column-$first'), findsOneWidget);
    expect(f.media.viewer?.candidateId, first);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    f.media.selectCandidate(third);
    await tester.runAsync(f.media.openCandidate);
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.sendKeyEvent(LogicalKeyboardKey.keyC));
    await tester.pumpAndSettle();
    expect(_compareKey('compare-column-$third'), findsOneWidget);
    expect(f.media.viewer?.candidateId, third);
    expect(f.core.watermark, before);
  });

  testWidgets('refuses a fifth mark without replacing an earlier one', (
    tester,
  ) async {
    await tester.runAsync(() => f.seed(5));
    await f.mount(tester);
    final marks = f.media.items.take(4).map((row) => row.candidate.id).toList();
    final fifth = f.media.items[4].candidate.id;
    for (final id in marks) {
      await _tap(tester, 'compare-mark-$id');
    }
    await _tap(tester, 'compare-mark-$fifth');
    expect(
      find.text('Compare shows up to 4 candidates. Remove one first.'),
      findsOneWidget,
    );
    f.media.selectCandidate(fifth);
    await tester.runAsync(f.media.openCandidate);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pumpAndSettle();
    expect(_compareKey('compare-view'), findsNothing);
    expect(f.media.viewer?.candidateId, fifth);
    expect(f.media.compare.ids, marks);
  });

  testWidgets('explains compare entry with no alternatives marked', (
    tester,
  ) async {
    await tester.runAsync(() => f.seed(2));
    await f.mount(tester);
    await tester.runAsync(f.media.openCandidate);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Mark one or more alternatives in the filmstrip with X, then compare.',
      ),
      findsOneWidget,
    );
    expect(_compareKey('media-stage'), findsOneWidget);
  });

  testWidgets('removes columns and returns to the same grid', (tester) async {
    await tester.runAsync(() => f.seed(3));
    await f.mount(tester);
    final ids = f.media.items.map((row) => row.candidate.id).toList();
    for (final id in ids) {
      await _tap(tester, 'compare-mark-$id');
    }
    await _openCompare(tester, f.media);
    await _tap(tester, 'compare-remove-${ids.last}');
    expect(_compareKey('compare-view'), findsOneWidget);
    await tester.runAsync(
      () => tester.tap(_compareKey('compare-remove-${ids.first}')),
    );
    await tester.pumpAndSettle();
    expect(_compareKey('compare-view'), findsNothing);
    expect(f.media.viewer?.candidateId, ids[1]);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(f.media.current?.candidate.id, ids[1]);
    expect(_compareKey('slot-grid'), findsOneWidget);
  });

  testWidgets(
    'retains in-scope marks when an external hide or filter changes',
    (tester) async {
      await tester.runAsync(() => f.seed(3));
      await f.mount(tester);
      final [first, second, third] = f.media.items
          .map((row) => row.candidate)
          .toList();
      await _tap(tester, 'compare-mark-${first.id}');
      await _tap(tester, 'compare-mark-${second.id}');
      f.core.setCandidateHidden(
        second.id,
        expectedRevision: second.revision,
        hidden: true,
      );
      await tester.runAsync(f.media.refresh);
      await tester.pumpAndSettle();
      expect(f.media.compare.ids, [first.id]);
      await tester.runAsync(() => f.media.setIncludeHidden(true));
      await tester.pumpAndSettle();
      await _tap(tester, 'compare-mark-${second.id}');
      await _tap(tester, 'compare-mark-${third.id}');
      await tester.runAsync(() => f.media.setIncludeHidden(false));
      await tester.pumpAndSettle();
      expect(f.media.compare.ids, [first.id, third.id]);
    },
  );

  testWidgets('compares mixed sizes at one scale through resize and pan', (
    tester,
  ) async {
    final small = (await tester.runAsync(() => f.capture()))!;
    final large = (await tester.runAsync(
      () => f.capture(files: ['eight-cell-grid.png']),
    ))!;
    final refused = (await tester.runAsync(
      () => f.capture(files: ['too-large.png'], model: testPng(5121, 4096)),
    ))!;
    final fourth = (await tester.runAsync(
      () => f.capture(files: ['irregular-atlas.png']),
    ))!;
    await f.mount(tester);
    for (final row in [fourth, small, large, refused]) {
      await _tap(tester, 'compare-mark-${row.candidateId}');
    }
    await _openCompare(tester, f.media);
    Size size(ArtifactRecord art) => tester
        .widget<MediaImage>(
          find.descendant(
            of: _compareKey('compare-stage-${art.candidateId}'),
            matching: find.byType(MediaImage),
          ),
        )
        .size;
    expect(size(large).width, size(small).width * 4);
    expect(
      find.descendant(
        of: _compareKey('compare-stage-${refused.candidateId}'),
        matching: find.text('Too large to preview'),
      ),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(_compareKey('compare-column-${fourth.candidateId}')).dy,
      tester.getTopLeft(_compareKey('compare-column-${small.candidateId}')).dy,
    );
    tester.view.physicalSize = const Size(1024, 720);
    await tester.pumpAndSettle();
    expect(
      tester
          .getTopLeft(_compareKey('compare-column-${refused.candidateId}'))
          .dy,
      greaterThan(
        tester
            .getTopLeft(_compareKey('compare-column-${small.candidateId}'))
            .dy,
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pumpAndSettle();
    expect(size(large).width, 8);
    expect(size(small).width, 2);
  });

  testWidgets('retains a mismatched column but disables its decisions', (
    tester,
  ) async {
    await tester.runAsync(() => f.seed(2));
    await f.mount(tester);
    final [first, second] = f.media.items.map((row) => row.candidate).toList();
    await _tap(tester, 'compare-mark-${first.id}');
    await _tap(tester, 'compare-mark-${second.id}');
    await _openCompare(tester, f.media);
    f.core.setCandidateHidden(
      second.id,
      expectedRevision: second.revision,
      hidden: true,
    );
    await tester.runAsync(f.media.refresh);
    await tester.pumpAndSettle();
    expect(f.media.viewer?.candidateId, first.id);
    expect(_compareKey('compare-column-${second.id}'), findsOneWidget);
    expect(find.textContaining("isn't a candidate in"), findsOneWidget);
    for (final action in ['approve', 'select']) {
      expect(
        tester
            .widget<AwButton>(_compareKey('compare-$action-${first.id}'))
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<AwButton>(_compareKey('compare-$action-${second.id}'))
            .onPressed,
        isNull,
      );
    }
    await tester.runAsync(() => f.media.compare.activate(second.id));
    await tester.pumpAndSettle();
    expect(f.media.viewer?.candidateId, second.id);
    final watermark = f.core.watermark;
    await tester.runAsync(() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await f.media.review.pending;
    });
    await tester.pumpAndSettle();
    expect(f.core.watermark, watermark);
  });

  testWidgets('routes compare arrows and Shift pan without changing scale', (
    tester,
  ) async {
    await tester.runAsync(() => f.seed(2));
    await f.mount(tester);
    final [first, second] = f.media.items
        .map((row) => row.candidate.id)
        .toList();
    await _tap(tester, 'compare-mark-$first');
    await _tap(tester, 'compare-mark-$second');
    await _openCompare(tester, f.media);
    f.media.compare.setZoom(512);
    await tester.pumpAndSettle();
    await _tap(tester, 'compare-stage-$first');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    final pan = f.media.compare.pan;
    expect(pan.dx, -160);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(f.media.viewer?.candidateId, second);
    expect(f.media.compare.pan, pan);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    expect(f.media.compare.pan, Offset.zero);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      expect(f.media.viewer?.candidateId, first);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
    });
    await tester.pumpAndSettle();
    expect(f.media.compare.ids, [second]);
    expect(f.media.viewer?.candidateId, second);
    expect(f.media.compare.active, isFalse);
  });

  testWidgets('filmstrip activates marked rows and X changes the set', (
    tester,
  ) async {
    await tester.runAsync(() => f.seed(3));
    await f.mount(tester);
    final [first, second, third] = f.media.items
        .map((row) => row.candidate.id)
        .toList();
    await _tap(tester, 'compare-mark-$first');
    await _tap(tester, 'compare-mark-$second');
    await _openCompare(tester, f.media);
    await _tap(tester, 'alternative-$third');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(f.media.viewer?.candidateId, first);
    await tester.runAsync(() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await f.media.compare.loading;
    });
    await tester.pumpAndSettle();
    expect(_compareKey('compare-column-$third'), findsOneWidget);
    expect(f.media.viewer?.candidateId, first);
    await tester.runAsync(() => tester.tap(_compareKey('alternative-$second')));
    await tester.pumpAndSettle();
    expect(f.media.viewer?.candidateId, second);
  });

  testWidgets('restores comparison after examining a made-from input', (
    tester,
  ) async {
    final input = (await tester.runAsync(() => f.capture(owner: f.asset)))!;
    await tester.runAsync(
      () => f.capture(inputs: [ArtifactInput(input.id, role: 'base')]),
    );
    await tester.runAsync(() => f.capture());
    await f.mount(tester);
    final [first, second] = f.media.items
        .map((row) => row.candidate.id)
        .toList();
    await _tap(tester, 'compare-mark-$first');
    await _tap(tester, 'compare-mark-$second');
    await _openCompare(tester, f.media);
    await tester.runAsync(
      () => tester.sendKeyEvent(LogicalKeyboardKey.arrowRight),
    );
    f.media.compare.zoom = 6;
    f.media.compare.pan = const Offset(12, -9);
    await tester.runAsync(() => f.media.openArtwork(input.id));
    await tester.pumpAndSettle();
    expect(_compareKey('compare-view'), findsNothing);
    expect(_compareKey('decision-select'), findsNothing);
    await tester.runAsync(() => tester.sendKeyEvent(LogicalKeyboardKey.escape));
    await tester.pumpAndSettle();
    expect(f.media.compare.ids, [first, second]);
    expect(f.media.viewer?.candidateId, second);
    expect(f.media.compare.zoom, 6);
    expect(f.media.compare.pan, const Offset(12, -9));
  });
}

Finder _compareKey(String key) => find.byKey(ValueKey(key));

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(_compareKey(key));
  await tester.pumpAndSettle();
}

Future<void> _openCompare(WidgetTester tester, MediaSession media) async {
  await tester.runAsync(() async {
    await tester.tap(_compareKey('compare-open-grid'));
    await media.compare.loading;
  });
  await tester.pumpAndSettle();
}

final class GridBarrier {
  final entered = Completer<void>();
  final release = Completer<void>();
}

ScrollController _slotScroll(WidgetTester tester) => tester
    .widget<GridView>(find.byKey(const ValueKey('slot-grid')))
    .controller!;

final class MediaProbe {
  final grids = <ReadGrid>[];
  final describes = <String>[];
  final thumbnails = <ReadThumbnail>[];
  GridBarrier? holdGrid;
  bool failGrid = false;
  int writes = 0;
  (MediaReason, MediaLimit?)? describeLimit;
  bool widgetThumbnails = false;
  final ticks = ManualTicks();
  Future<MediaDescription> Function(String)? description;
  ModelDisplay Function(String)? model;
  FutureOr<ArtworkFrame> Function(ReadThumbnail)? thumbnail;
}

final class MediaFixture {
  MediaFixture._(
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
  final MediaProbe probe;
  final _Clock _clock;
  int _captures = 0;

  MediaSession get media => session.mediaWorkbench;

  static Future<MediaFixture> open({
    String projectName = 'Harbor',
    String assetName = 'Gear',
    String slotName = 'Icon',
    String otherName = 'Idle',
  }) async {
    final root = Directory.systemTemp.createTempSync('assetweave-media-view-');
    final ref = LibraryRef(root.uri.resolve('library').toFilePath());
    final clock = _Clock();
    final core = await AssetWeave.open(
      ref,
      channel: Channel.app,
      clock: clock.read,
      mediaRuntime: MediaRuntime(scheduleDecodeDeadline: (_) => () {}),
    );
    final agent = await AssetWeave.open(
      ref,
      channel: Channel.agent,
      clock: clock.read,
    );
    final project = core.createProject(CreateProjectInput(name: projectName));
    final asset = core.createAsset(
      project.id,
      CreateCatalogInput(name: assetName),
    );
    final slot = core.createSlot(asset.id, CreateCatalogInput(name: slotName));
    final other = core.createSlot(
      asset.id,
      CreateCatalogInput(name: otherName),
    );
    final probe = MediaProbe();
    final session = CatalogSession(
      connect: () async =>
          _ProbeHost(await LocalCoreHost.open(ref, clock: clock.read), probe),
      clock: clock.read,
      schedule: probe.ticks.schedule,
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
    final f = MediaFixture._(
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
    List<int>? model,
    DateTime? timestamp,
    SlotRecord? target,
    AssetRecord? owner,
    List<ArtifactInput> inputs = const [],
    List<ProvenanceClaim> claims = const [],
  }) async {
    final n = ++_captures;
    _clock.value = timestamp ?? _clock.value.add(const Duration(seconds: 1));
    final sources = [
      for (final (index, name) in files.indexed)
        FileSource(
          (File.fromUri(root.uri.resolve('media-$index'))..writeAsBytesSync(
                model ??
                    File(
                      '../../packages/assetweave_core/test/fixtures/media/$name',
                    ).readAsBytesSync(),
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
        slotId: owner == null ? (target ?? slot).id : null,
        inputs: inputs,
        claims: claims,
        kind: model != null
            ? 'opaque'
            : files.length == 1
            ? 'still'
            : 'png-sequence',
        name: model == null ? 'Capture $n' : files.single,
        sources: sources,
      ),
    )).artifact!;
  }

  Future<void> mount(
    WidgetTester tester, {
    Size viewport = const Size(1440, 900),
  }) async {
    probe.widgetThumbnails = true;
    tester.view.physicalSize = viewport;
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
  final MediaProbe probe;

  @override
  Future<List<String>> producerSuggestions(String assetId) =>
      host.producerSuggestions(assetId);

  @override
  Future<T> decision<T>(DecisionCommand<T> command) => host.decision(command);

  @override
  Future<T> workspace<T>(WorkspaceCommand<T> command) =>
      host.workspace(command);

  @override
  Future<T> media<T>(MediaCommand<T> command) async {
    if (probe.widgetThumbnails) {
      if (command case final ReadThumbnail thumbnail) {
        probe.thumbnails.add(thumbnail);
        // Other widget tests do not need native verification on the fake clock.
        return (await probe.thumbnail?.call(thumbnail) ??
                const ArtworkFrame(null))
            as T;
      }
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
    if (command case ReadModel(:final id) when probe.model != null) {
      return probe.model!(id) as T;
    }
    if (command case DescribeArtwork(:final id)) {
      probe.describes.add(id);
      if (probe.description case final read?) return await read(id) as T;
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
