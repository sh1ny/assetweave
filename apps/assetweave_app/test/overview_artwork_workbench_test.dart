import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/controls.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/decision_commands.dart';
import 'package:assetweave_app/src/media/media_commands.dart';
import 'package:assetweave_app/src/media/media_pane.dart';
import 'package:assetweave_app/src/media/media_save.dart';
import 'package:assetweave_app/src/media/media_session.dart';
import 'package:assetweave_app/src/media/media_stage.dart';
import 'package:assetweave_app/src/media/media_viewer.dart';
import 'package:assetweave_app/src/project_panes.dart';
import 'package:assetweave_app/src/theme.dart';
import 'package:assetweave_app/src/workbench.dart';
import 'package:assetweave_app/src/workspace_commands.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'session_test.dart' show ManualTicks;

const _notSelected = 'Showing newest, not selected';

void main() {
  if (!Platform.isWindows) return;
  late _Fixture f;
  setUp(() async => f = await _Fixture.open());

  testWidgets('opens a slotless model and restores its tile', (tester) async {
    final art = (await tester.runAsync(() async {
      await f.capture('row.fbx', kind: 'opaque', files: ['opaque-script.html']);
      return f.capture(
        'study.fbx',
        kind: 'opaque',
        loose: true,
        files: ['opaque-script.html'],
      );
    }))!;
    await f.mount(tester, project: true);
    final card = _Row(tester, f.asset.id);
    expect(card.frame, findsOneWidget);
    expect(f.host.thumbnails, isEmpty);
    await f.openAsset(tester);
    final row = _Row(tester, f.slot.id);
    expect(row.frame, findsOneWidget);
    expect(row._in(find.byKey(const ValueKey('model-cube'))), findsOneWidget);
    // The same artwork is also visible as a large artwork tile.
    expect(
      f.host.tiles.where((id) => id == row.picture.artworkId),
      hasLength(1),
    );
    expect(
      find.descendant(of: _tile(art), matching: find.text('No facts for FBX')),
      findsOneWidget,
    );
    final before = f.records;
    await f.view(tester, art);
    expect(
      find.textContaining('No 3D view or facts for FBX files'),
      findsOneWidget,
    );
    expect(find.text('This file has no 3D view.'), findsOneWidget);
    expect(find.byKey(const ValueKey('decision-filmstrip')), findsNothing);
    await f.escape(tester);
    expect(_ring(art), findsOneWidget);
    expect(f.records, before);
  });

  testWidgets('shows and marks the newest candidate on slot and asset rows', (
    tester,
  ) async {
    f.core.createSlot(f.asset.id, CreateCatalogInput(name: 'World'));
    await tester.runAsync(() => f.capture('plum_v1.png'));
    final newest = (await tester.runAsync(() => f.capture('plum_v2.png')))!;
    await f.mount(tester, project: true);

    final row = _Row(tester, f.asset.id);
    expect(row.picture.artworkId, newest.id);
    expect(row.image, findsOneWidget);
    expect(row.frame, findsOneWidget);
    expect(row.text('2 slots · 0 selected · $_notSelected'), findsOneWidget);
    row.expectWordsStandOut();
    expect(row.smallPictures, [null, null]);
    f.host.workspaceReads.clear();
    f.host.thumbnails.clear();
    await tester.runAsync(f.session.captureWorkbench.refresh);
    expect(
      f.host.workspaceReads.whereType<ReadProjectOverview>(),
      hasLength(1),
    );
    expect(f.host.workspaceReads, hasLength(1));
    expect(f.host.thumbnails, isEmpty);

    await f.openAsset(tester);
    final slot = _Row(tester, f.slot.id);
    expect(slot.picture.artworkId, newest.id);
    expect(slot.image, findsOneWidget);
    expect(slot.frame, findsOneWidget);
    expect(
      slot.text('2 candidates · $_notSelected: plum_v2.png'),
      findsOneWidget,
    );
    slot.expectWordsStandOut();
    f.host.workspaceReads.clear();
    await tester.runAsync(f.session.captureWorkbench.refresh);
    expect(f.host.workspaceReads.single, isA<ReadAssetOverview>());
  });

  testWidgets(
    'updates the row picture after a selection, a clear and a rejection',
    (tester) async {
      final older = (await tester.runAsync(() => f.capture('plum_v1.png')))!;
      final newer = (await tester.runAsync(() => f.capture('plum_v2.png')))!;
      await f.mount(tester);
      final row = _Row(tester, f.slot.id);
      expect(row.picture.artworkId, newer.id);

      await tester.runAsync(() => f.select(older));
      await f.refresh(tester);
      expect(row.picture.artworkId, older.id);
      expect(row.image, findsOneWidget);
      expect(row.frame, findsNothing);
      expect(row.text('2 candidates · Selected: plum_v1.png'), findsOneWidget);

      await tester.runAsync(() => f.select(null));
      await f.refresh(tester);
      expect(row.picture.artworkId, newer.id);
      expect(row.frame, findsOneWidget);

      await tester.runAsync(() => f.reject(newer));
      await f.refresh(tester);
      expect(row.picture.artworkId, older.id);
      expect(row.frame, findsOneWidget);
      expect(
        row.text('2 candidates · $_notSelected: plum_v1.png'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'shows an empty box without eligible candidates and keeps a hidden selection',
    (tester) async {
      final other = f.core.createSlot(
        f.asset.id,
        CreateCatalogInput(name: 'World'),
      );
      await tester.runAsync(() async {
        await f.reject(await f.capture('rejected.png'));
        f.hide(await f.capture('hidden.png'));
      });
      await f.mount(tester, project: true);
      final asset = _Row(tester, f.asset.id);
      expect(asset.picture.artworkId, isNull);
      expect(asset.frame, findsNothing);
      expect(asset.text('2 slots · 0 selected'), findsOneWidget);

      final chosen = await tester.runAsync(() async {
        final chosen = await f.capture('chosen.png', slot: other);
        await f.select(chosen, slot: other);
        f.hide(chosen);
        return chosen;
      });
      await f.openAsset(tester);
      final row = _Row(tester, f.slot.id);
      expect(row.picture.artworkId, isNull);
      expect(row.frame, findsNothing);
      expect(row.text('1 candidate · 1 hidden · No selection'), findsOneWidget);
      final kept = _Row(tester, other.id);
      expect(kept.picture.artworkId, chosen!.id);
      expect(kept.image, findsOneWidget);
      expect(kept.frame, findsNothing);
      expect(
        kept.text('0 candidates · 1 hidden · Selected: chosen.png'),
        findsOneWidget,
      );
      expect(find.textContaining(_notSelected), findsNothing);
    },
  );

  testWidgets('loads pictures only for artwork tiles in view', (tester) async {
    final (loose, gif, sequence, file, still) = (await tester.runAsync(
      () async {
        final loose = await f.studies(20);
        return (
          loose,
          await f.capture(
            'spin.gif',
            kind: 'gif',
            files: ['variable-disposal.gif'],
          ),
          await f.capture(
            'pour',
            kind: 'png-sequence',
            files: ['sequence-0.png', 'sequence-1.png'],
          ),
          await f.capture(
            'notes.kra',
            kind: 'opaque',
            files: ['opaque-script.html'],
          ),
          await f.capture('plum.png', loose: true),
        );
      },
    ))!;
    final hold = f.host.hold = Completer();
    await f.mount(tester);
    expect(f.host.active, 2);
    hold.complete();
    await f.settle(tester);
    expect(f.host.mostActive, 2);
    final image = find.descendant(
      of: _tile(still),
      matching: find.byType(MediaImage),
    );
    final picture = tester.widget<MediaImage>(image);
    expect(picture.size, const Size(92, 92));
    // Unfiltered art tears when it starts between two pixels.
    final inset = tester.getTopLeft(image) - tester.getTopLeft(_tile(still));
    expect(inset, Offset(inset.dx.roundToDouble(), inset.dy.roundToDouble()));
    expect(picture.filter, FilterQuality.none);
    expect(_on(gif, 'GIF · 3 frames'), findsOneWidget);
    expect(_on(sequence, 'Sequence'), findsOneWidget);
    expect(_on(file, 'FILE'), findsOneWidget);
    expect(f.host.tiles, containsAll([still.id, gif.id, sequence.id]));
    expect(f.host.tiles, isNot(contains(file.id)));
    expect(f.host.tiles, isNot(contains(loose.first.id)));

    for (var i = 0; i < 12; i++) {
      f.core.createSlot(f.asset.id, CreateCatalogInput(name: 'Slot $i'));
    }
    await f.openProject(tester);
    f.host.tiles.clear();
    await f.openAsset(tester);
    expect(find.text('Artwork'), findsNothing);
    expect(f.host.tiles, isEmpty);
    await f.scroll(tester, 700);
    expect(f.host.tiles, contains(still.id));
    expect(f.host.tiles, isNot(contains(loose.first.id)));
  });

  testWidgets(
    'gives loading, damaged, unsupported and busy tiles their own look',
    (tester) async {
      final all = (await tester.runAsync(() => f.studies(24)))!.reversed
          .toList();
      final [slow, damaged, foreign, busy, broken, ...] = all;
      f.host
        ..refuse(damaged, MediaReason.missingOrCorrupt)
        ..refuse(foreign, MediaReason.unsupported)
        ..refuse(busy, MediaReason.decodeLimit, MediaLimit.busy)
        ..broken = broken.id;
      final hold = f.host.holds[slow.id] = Completer();
      await f.mount(tester);
      expect(_on(slow, 'Loading…'), findsNothing);
      await f.ticks.fire(const Duration(seconds: 1));
      await tester.pump();
      expect(_on(slow, 'Loading…'), findsOneWidget);
      for (final (artwork, title, detail, warning) in [
        (damaged, 'Stored copy damaged', 'Kept in the record', true),
        (foreign, 'No preview', 'Not a PNG or GIF', false),
        (busy, 'Preview timed out', 'Retries when shown again', false),
      ]) {
        final context = tester.element(_tile(artwork));
        final ink = tester.widget<Text>(_on(artwork, title)).style!.color;
        expect(_on(artwork, detail), findsOneWidget);
        expect(
          ink,
          warning
              ? mediaWarningInk(context)
              : AwPalette.of(context)[AwColor.text],
        );
      }
      expect(_on(broken, 'Preview unavailable'), findsOneWidget);
      hold.complete();
      await f.settle(tester);
      expect(_on(slow, 'Loading…'), findsNothing);

      for (final asked in [2, 2]) {
        await f.scroll(tester, 900);
        expect(_tile(busy), findsNothing);
        await f.scroll(tester, -900);
        expect(_on(busy, 'Preview timed out'), findsOneWidget);
        expect(f.host.tiles.where((id) => id == busy.id), hasLength(asked));
      }
    },
  );

  testWidgets('keeps artwork tiles in place when an agent captures more', (
    tester,
  ) async {
    final all = (await tester.runAsync(() => f.studies(28)))!;
    await f.mount(tester);
    await f.scroll(tester, 700);
    final place = tester.getTopLeft(_tile(all[8]));
    final newest = await tester.runAsync(() async {
      for (var i = 0; i < 3; i++) {
        await f.capture('agent_$i.png', loose: true, agent: true);
      }
      return f.capture('agent_3.png', loose: true, agent: true);
    });
    await f.refresh(tester);
    expect(tester.getTopLeft(_tile(all[8])), place);
    await f.scroll(tester, -2000);
    final tile = _tile(newest!);
    expect(
      find.descendant(of: tile, matching: find.byType(MediaImage)),
      findsOneWidget,
    );
    expect(_on(newest, 'New'), findsOneWidget);
    final box = tester.widget<AnimatedContainer>(
      find.descendant(of: tile, matching: find.byType(AnimatedContainer)),
    );
    expect(
      (box.decoration! as BoxDecoration).color,
      AwPalette.of(tester.element(tile))[AwColor.arrivalFill],
    );
    expect(tester.getSize(tile).height, 168);
    expect(tester.getTopLeft(_tile(all[27])).dx, tester.getTopLeft(tile).dx);
  });

  testWidgets('keeps the rows in view when one artwork arrives', (
    tester,
  ) async {
    final all = (await tester.runAsync(() => f.studies(28)))!;
    await f.mount(tester);
    await f.scroll(tester, 700);
    final offset = f.offset(tester);
    final next = tester.getTopLeft(_tile(all[10]));
    await tester.runAsync(
      () => f.capture('agent.png', loose: true, agent: true),
    );
    await f.refresh(tester);
    expect(f.offset(tester), offset);
    expect(tester.getTopLeft(_tile(all[11])), next);
  });

  testWidgets(
    'opens artwork without a slot and returns to its tile without a write',
    (tester) async {
      final all = await tester.runAsync(() async {
        await f.select(await f.capture('chosen.png'));
        return f.studies(28);
      });
      await f.mount(tester);
      await f.scroll(tester, 700);
      final art = all![8];
      final place = tester.getTopLeft(_tile(art));
      final before = f.records;
      await f.view(tester, art);
      expect(f.media.viewer!.zoom, isNull);
      expect(f.media.facts!.artwork.name, art.name);
      expect(find.text(art.name), findsWidgets);
      expect(f.media.navigation.scope, MediaScope.artwork);
      expect(find.byKey(const ValueKey('decision-filmstrip')), findsNothing);
      await f.escape(tester);
      expect(tester.getTopLeft(_tile(art)), place);
      expect(_ring(art), findsOneWidget);
      expect(f.records, before);
    },
  );

  testWidgets('moves through the artwork grid by keyboard and opens a tile', (
    tester,
  ) async {
    final all = (await tester.runAsync(() => f.studies(28)))!.reversed.toList();
    await f.mount(tester);
    Focus.of(tester.element(find.text('Capture artwork…'))).requestFocus();
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await f.settle(tester);
    }

    await press(LogicalKeyboardKey.tab);
    expect(FocusManager.instance.primaryFocus!.debugLabel, 'Capture artwork');
    await press(LogicalKeyboardKey.tab);
    final grid = FocusManager.instance.primaryFocus;
    expect(_ring(all[0]), findsOneWidget);
    await press(LogicalKeyboardKey.tab);
    expect(FocusManager.instance.primaryFocus, isNot(grid));
    expect(_ring(all[0]), findsNothing);
    grid!.requestFocus();
    await f.settle(tester);
    for (final (key, index) in [
      (LogicalKeyboardKey.arrowRight, 1),
      (LogicalKeyboardKey.arrowDown, 5),
      (LogicalKeyboardKey.arrowLeft, 4),
      (LogicalKeyboardKey.arrowUp, 0),
      (LogicalKeyboardKey.end, 27),
      (LogicalKeyboardKey.home, 0),
      (LogicalKeyboardKey.end, 27),
    ]) {
      await press(key);
      expect(_ring(all[index]), findsOneWidget);
      expect(_ring(null), findsOneWidget);
      final box = tester.getRect(_tile(all[index]));
      final page = tester.getRect(f.page);
      expect(box.top >= page.top && box.bottom <= page.bottom, isTrue);
    }
    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      await f.view(tester, all[27], open: () => tester.sendKeyEvent(key));
      await f.escape(tester);
      expect(_ring(all[27]), findsOneWidget);
    }
  });

  testWidgets('closes the artwork viewer when another page opens', (
    tester,
  ) async {
    final art = (await tester.runAsync(() => f.studies(1)))!.single;
    final other = f.core.createAsset(
      f.project.id,
      CreateCatalogInput(name: 'Beehive'),
    );
    await f.mount(tester);
    final captures = f.session.captureWorkbench;
    for (final leave in [
      () => captures.select(other),
      () => captures.select(f.asset, f.slot),
      () async => captures.showProject(),
    ]) {
      final hold = f.host.holdStage = Completer();
      await f.view(tester, art, loaded: false);
      await tester.runAsync(leave);
      hold.complete();
      await f.refresh(tester);
      expect(f.media.viewer, isNull);
      expect(f.media.frame, isNull);
      expect(find.byType(MediaViewer), findsNothing);
      await tester.runAsync(() => captures.select(f.asset));
      await f.refresh(tester);
      expect(_tile(art), findsOneWidget);
    }
  });

  testWidgets('refreshes the open artwork and returns to its moved tile', (
    tester,
  ) async {
    final all = (await tester.runAsync(() => f.studies(28)))!;
    await f.mount(tester);
    final art = all[14];
    await f.scroll(tester, 300);
    await f.view(tester, art);
    await tester.runAsync(() async {
      for (var i = 0; i < 13; i++) {
        await f.capture('agent_$i.png', loose: true, agent: true);
      }
    });
    f
      ..hideArtwork(art, true)
      ..hideArtwork(art, false);
    await f.refresh(tester);
    expect(f.media.viewer!.artworkId, art.id);
    expect(f.media.facts!.artwork.revision, art.revision + 2);
    await f.escape(tester);
    expect(_ring(art), findsOneWidget);
    final box = tester.getRect(_tile(art));
    expect(box.bottom, lessThanOrEqualTo(tester.getRect(f.page).bottom));
  });

  testWidgets(
    'keeps the scroll position when the opened tile is no longer loaded',
    (tester) async {
      final all = (await tester.runAsync(() => f.studies(50)))!;
      await f.mount(tester);
      await f.scroll(tester, 5000);
      for (final (art, leave) in [
        (all[0], () => f.capture('agent.png', loose: true, agent: true)),
        (all[1], () async => f.hideArtwork(all[1], true)),
      ]) {
        await f.scroll(tester, 5000);
        final offset = f.offset(tester);
        await f.view(tester, art);
        await tester.runAsync(leave);
        await f.refresh(tester);
        f.host.artworkReads = 0;
        await f.escape(tester);
        expect(_tile(art), findsNothing);
        expect(f.offset(tester), offset);
        expect(f.host.artworkReads, 0);
        final ring = tester.getRect(_ring(null));
        final tiles = [
          for (final row in f.session.captureWorkbench.artworks)
            if (find.byKey(ValueKey(row.id)).evaluate().isNotEmpty)
              tester.getRect(find.byKey(ValueKey(row.id))),
        ];
        final top = tester.getRect(f.page).top;
        expect(ring, tiles.firstWhere((tile) => tile.top >= top));
      }
    },
  );

  testWidgets('focuses the grid when the only artwork left while open', (
    tester,
  ) async {
    final art = (await tester.runAsync(() => f.studies(1)))!.single;
    await f.mount(tester);
    await f.view(tester, art);
    await tester.runAsync(() async => f.hideArtwork(art, true));
    await f.refresh(tester);
    await f.escape(tester);
    expect(find.text('No artwork yet.'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus!.debugLabel, 'Artwork grid');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await f.settle(tester);
    expect(f.media.viewer, isNull);
    Focus.of(tester.element(find.text('Capture artwork…'))).requestFocus();
    await f.settle(tester);
    final start = FocusManager.instance.primaryFocus;
    var stops = 0;
    do {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await f.settle(tester);
      expect(
        FocusManager.instance.primaryFocus!.debugLabel,
        isNot('Artwork grid'),
      );
      expect(++stops, lessThan(50));
    } while (FocusManager.instance.primaryFocus != start);
    expect(stops, greaterThan(1));
  });

  testWidgets(
    'keeps the scroll position when the window becomes active again',
    (tester) async {
      final all = (await tester.runAsync(() => f.studies(28)))!;
      await f.mount(tester);
      await f.view(tester, all.last);
      await f.escape(tester);
      final grid = FocusManager.instance.primaryFocus!;
      expect(grid.debugLabel, 'Artwork grid');
      await f.scroll(tester, 900);
      final offset = f.offset(tester);
      expect(_tile(all.last), findsNothing);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
        await f.settle(tester);
        expect(grid.hasPrimaryFocus, state == AppLifecycleState.resumed);
        expect(f.offset(tester), offset);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('moves the focus to Load more without scrolling back', (
    tester,
  ) async {
    final all = (await tester.runAsync(() => f.studies(51)))!;
    await f.mount(tester);
    await f.view(tester, all.last);
    await f.escape(tester);
    final grid = FocusManager.instance.primaryFocus!;
    await f.scroll(tester, 5000);
    final offset = f.offset(tester);
    expect(_tile(all.last), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await f.settle(tester);
    expect(grid.hasFocus, isTrue);
    expect(grid.hasPrimaryFocus, isFalse);
    expect(f.offset(tester), offset);
    expect(find.text('Load more').hitTestable(), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await f.settle(tester);
    expect(grid.hasPrimaryFocus, isTrue);
    expect(_ring(all.last), findsOneWidget);
  });

  testWidgets('shows a save that finishes after the viewer has closed', (
    tester,
  ) async {
    final art = (await tester.runAsync(() => f.studies(1)))!.single;
    await f.mount(tester);
    for (final (reply, notice) in [
      (
        () => OriginalDestination('${f.root.path}/saved.png'),
        'Saved the original.',
      ),
      (() => throw const OriginalSaveError('No room.'), 'No room.'),
    ]) {
      final chosen = Completer<void>();
      await f.view(tester, art);
      await tester.runAsync(
        () async => f.media.saveOriginal(
          art.id,
          choose: (_, _) => chosen.future.then((_) => reply()),
        ),
      );
      await f.escape(tester);
      expect(find.byType(MediaNotice), findsNothing);
      await tester.runAsync(() {
        chosen.complete();
        return f.media.saving!;
      });
      await tester.pump();
      expect(find.text(notice), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(MediaNotice),
          matching: find.byType(AwButton),
        ),
      );
      await tester.pump();
      expect(find.byType(MediaNotice), findsNothing);
    }
  });
}

/// The focus ring on [artwork], or any ring in the Artwork grid.
Finder _ring(ArtifactRecord? artwork) => find.descendant(
  of: artwork == null ? find.byType(SliverGrid) : _tile(artwork),
  matching: find.byWidgetPredicate((item) => item is FocusRing && item.visible),
);
Finder _tile(ArtifactRecord artwork) => find.byKey(ValueKey(artwork.id));
Finder _on(ArtifactRecord artwork, String text) =>
    find.descendant(of: _tile(artwork), matching: find.text(text));

/// One overview row, read again on each use.
final class _Row {
  _Row(this.tester, String id) : row = find.byKey(ValueKey('overview-row-$id'));
  final WidgetTester tester;
  final Finder row;

  Finder _in(Finder finder) => find.descendant(of: row, matching: finder);
  Iterable<OverviewThumbnail> get _pictures =>
      tester.widgetList<OverviewThumbnail>(_in(find.byType(OverviewThumbnail)));
  OverviewThumbnail get picture => _pictures.first;
  List<String?> get smallPictures => [
    for (final picture in _pictures.skip(1)) picture.artworkId,
  ];
  Finder get image => _in(find.byType(MediaImage));
  Finder get frame => _in(find.byType(DashedFrame));
  Finder text(String value) => _in(find.text(value));

  void expectWordsStandOut() {
    final line = tester.widget<Text>(_in(find.textContaining(_notSelected)));
    final palette = AwPalette.of(tester.element(row));
    final words = (line.textSpan! as TextSpan).children!
        .whereType<TextSpan>()
        .singleWhere((span) => span.text == _notSelected);
    expect(words.style!.fontWeight, FontWeight.w600);
    expect(words.style!.color, palette[AwColor.text]);
    expect(line.style!.color, palette[AwColor.muted]);
  }
}

final class _Fixture {
  _Fixture(
    this.root,
    this.core,
    this.agent,
    this.session,
    this.host,
    this.ticks,
  );

  static Future<_Fixture> open() async {
    final root = Directory.systemTemp.createTempSync('assetweave-overview-');
    final ref = LibraryRef(root.uri.resolve('library').toFilePath());
    late final _Fixture f;
    DateTime clock() => f._now;
    Future<AssetWeave> connect(Channel channel) =>
        AssetWeave.open(ref, channel: channel, clock: clock);
    final core = await connect(Channel.app);
    final agent = await connect(Channel.agent);
    final host = _Host(await LocalCoreHost.open(ref, clock: clock));
    final ticks = ManualTicks();
    final session = CatalogSession(
      connect: () async => host,
      clock: clock,
      schedule: ticks.schedule,
      deferLibraryCheck: true,
    );
    f = _Fixture(root, core, agent, session, host, ticks);
    addTearDown(() async {
      await session.close();
      session.dispose();
      agent.close();
      core.close();
      await root.delete(recursive: true);
    });
    await session.open();
    return f;
  }

  final Directory root;
  final AssetWeave core;
  final AssetWeave agent;
  final CatalogSession session;
  final _Host host;
  final ManualTicks ticks;
  DateTime _now = DateTime.utc(2026, 12, 22, 9);

  late final project = core.createProject(CreateProjectInput(name: 'Orchard'));
  late final asset = core.createAsset(
    project.id,
    CreateCatalogInput(name: 'Watering can'),
  );
  late final slot = core.createSlot(asset.id, CreateCatalogInput(name: 'Icon'));

  Future<ArtifactRecord> capture(
    String name, {
    SlotRecord? slot,
    bool loose = false,
    bool agent = false,
    String kind = 'png',
    List<String> files = const ['sequence-0.png'],
  }) async {
    _now = _now.add(const Duration(minutes: 1));
    final receipt = await (agent ? this.agent : core).captureFiles(
      CaptureInput(
        operationId: CaptureInput.newOperationId(),
        projectId: project.id,
        assetId: asset.id,
        slotId: loose ? null : (slot ?? this.slot).id,
        kind: kind,
        name: name,
        sources: [
          for (final file in files)
            FileSource(
              File('../../packages/assetweave_core/test/fixtures/media/$file')
                  .absolute
                  .path,
              sourceName: name.endsWith('.fbx') ? name : file,
            ),
        ],
      ),
    );
    final artwork = receipt.artifact!;
    await host.prepare(artwork.id);
    return artwork;
  }

  /// Captures artwork without a slot, oldest first.
  Future<List<ArtifactRecord>> studies(int count) async => [
    for (var i = 0; i < count; i++) await capture('study_$i.png', loose: true),
  ];

  Future<void> reject(ArtifactRecord artwork) => core.reviewCandidate(
    artwork.candidateId!,
    ReviewCandidateInput(
      expectedCandidateRevision: core
          .getCandidate(artwork.candidateId!)
          .revision,
      nextState: CandidateReviewState.rejected,
    ),
  );

  void hide(ArtifactRecord artwork) => core.setCandidateHidden(
    artwork.candidateId!,
    expectedRevision: core.getCandidate(artwork.candidateId!).revision,
    hidden: true,
  );

  Future<void> select(ArtifactRecord? artwork, {SlotRecord? slot}) {
    final id = artwork?.candidateId;
    final target = (slot ?? this.slot).id;
    return core.selectCandidate(
      target,
      SelectCandidateInput(
        expectedSlotRevision: core.getSlot(target).revision,
        nextCandidateId: id,
        expectedCandidateRevision: id == null
            ? null
            : core.getCandidate(id).revision,
      ),
    );
  }

  Future<void> mount(WidgetTester tester, {bool project = false}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.runAsync(() async {
      session.select(this.project);
      if (!project) await session.captureWorkbench.select(asset);
      await session.captureWorkbench.refresh();
    });
    await tester.pumpWidget(AssetWeaveApp(session: session, setTitle: (_) {}));
    await tester.pumpAndSettle();
  }

  Future<void> openAsset(WidgetTester tester) async {
    await tester.tap(find.byKey(ValueKey('overview-row-${asset.id}')));
    await refresh(tester);
  }

  Future<void> openProject(WidgetTester tester) async {
    session.captureWorkbench.showProject();
    await refresh(tester);
  }

  /// The scrolling part of the asset page.
  Finder get page => find.ancestor(
    of: find.byType(SliverGrid, skipOffstage: false),
    matching: find.byType(CustomScrollView),
  );
  double offset(WidgetTester tester) =>
      tester.widget<CustomScrollView>(page).controller!.offset;

  MediaSession get media => session.mediaWorkbench;

  /// What viewing must leave alone.
  (int, String?, CandidateReviewState?) get records {
    final chosen = core.getSlot(slot.id).selectedCandidateId;
    return (
      core.watermark,
      chosen,
      chosen == null ? null : core.getCandidate(chosen).reviewState,
    );
  }

  void hideArtwork(ArtifactRecord artwork, bool hidden) =>
      agent.setArtifactHidden(
        artwork.id,
        expectedRevision: agent.getArtifact(artwork.id).snapshot.revision,
        hidden: hidden,
      );

  /// Opens [artwork] by a click, or by [open].
  Future<void> view(
    WidgetTester tester,
    ArtifactRecord artwork, {
    Future<void> Function()? open,
    bool loaded = true,
  }) async {
    await tester.runAsync(() async {
      await (open?.call() ?? tester.tap(_tile(artwork)));
      expect(media.viewer?.artworkId, artwork.id);
      final ready = Completer<void>();
      void check() {
        if (ready.isCompleted || media.facts == null) return;
        if (!loaded || media.frame != null) ready.complete();
      }

      media.addListener(check);
      check();
      await ready.future;
      media.removeListener(check);
    });
    await tester.pumpAndSettle();
    expect(find.byType(MediaViewer), findsOneWidget);
  }

  Future<void> escape(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(MediaViewer), findsNothing);
  }

  Future<void> scroll(WidgetTester tester, double by) async {
    await tester.drag(page, Offset(0, -by), warnIfMissed: false);
    await settle(tester);
  }

  /// Lets the loads that pumping started reply, two at a time.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  /// Polls for outside changes and waits for the reads they cause.
  Future<void> refresh(WidgetTester tester) async {
    await tester.runAsync(() async {
      await session.pollNow();
      await session.captureWorkbench.refresh();
    });
    await tester.pumpAndSettle();
  }
}

final class _Host extends Fake implements CoreHost {
  _Host(this.inner);
  final LocalCoreHost inner;
  final _pictures = <String, ArtworkFrame>{};
  final thumbnails = <String>[];

  /// The artwork of each preview that a tile asked for, and not a row.
  final tiles = <String>[];
  final holds = <String, Completer<void>>{};
  Completer<void>? hold;
  Completer<void>? holdStage;
  int artworkReads = 0;
  String? broken;
  int active = 0;
  int mostActive = 0;
  final workspaceReads = <WorkspaceCommand<Object?>>[];

  /// Decodes on the real clock, before the widget test asks for the picture.
  Future<void> prepare(String id) async => _pictures[id] = await inner.media(
    ReadThumbnail(id, 96, 96, inspectModels: true),
  );

  void refuse(ArtifactRecord artwork, MediaReason reason, [MediaLimit? limit]) {
    final member = _pictures[artwork.id]!.member!;
    _pictures[artwork.id] = ArtworkFrame(member.refuse(reason, limit));
  }

  @override
  Future<T> media<T>(MediaCommand<T> command) async {
    if (command case ReadThumbnail(:final id, :final width)) {
      thumbnails.add(id);
      if (width > 48) tiles.add(id);
      mostActive = math.max(mostActive, ++active);
      await (holds[id] ?? hold)?.future;
      active--;
      if (id == broken) throw const CoreBusy();
      return _pictures[id]! as T;
    }
    if (command is ReadArtworkFrame) await holdStage?.future;
    return inner.media(command);
  }

  @override
  Future<T> workspace<T>(WorkspaceCommand<T> command) {
    workspaceReads.add(command);
    return inner.workspace(command);
  }

  @override
  Future<T> decision<T>(DecisionCommand<T> command) => inner.decision(command);
  @override
  String get path => inner.path;
  @override
  Future<ProjectWindow> window(int depth, String? selectedId) =>
      inner.window(depth, selectedId);
  @override
  Future<Set<String>> projectsCreatedAfter(int watermark, List<String> ids) =>
      inner.projectsCreatedAfter(watermark, ids);
  @override
  Future<QueryPage<AssetRecord>> assets(String projectId, PageInput input) =>
      inner.assets(projectId, input);
  @override
  Future<QueryPage<SlotRecord>> slots(String assetId, PageInput input) =>
      inner.slots(assetId, input);
  @override
  Future<QueryPage<ArtifactSummary>> artworks(
    String assetId,
    PageInput input, {
    bool includeHidden = false,
  }) {
    artworkReads++;
    return inner.artworks(assetId, input, includeHidden: includeHidden);
  }

  @override
  Future<Set<String>> agentArtworksCreatedAfter(
    int watermark,
    List<String> ids,
  ) => inner.agentArtworksCreatedAfter(watermark, ids);
  @override
  Future<RecoveryCounts> reconcileContent() => inner.reconcileContent();
  @override
  Future<int?> poll() => inner.poll();
  @override
  Future<void> close() => inner.close();
}
