import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/decision_commands.dart';
import 'package:assetweave_app/src/media/media_commands.dart';
import 'package:assetweave_app/src/media/media_session.dart';
import 'package:assetweave_app/src/media/media_stage.dart';
import 'package:assetweave_app/src/workbench.dart';
import 'package:assetweave_app/src/workspace_commands.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../packages/assetweave_core/test/fixtures/display_models.dart'
    show testPng;
import 'session_test.dart' show ManualTicks;

void main() {
  late _Fixture f;
  setUp(() async => f = await _Fixture.open());

  testWidgets('draws true-size mixed media and labels comparison candidates', (
    tester,
  ) async {
    f.link();
    final [sprite, small, concept] = (await tester.runAsync(
      () async => [
        await f.capture('Sprite', files: [await f.png(48, 48)]),
        await f.capture('Small sprite', files: [await f.png(32, 32)]),
        await f.capture('Painted concept', files: [await f.png(1280, 960)]),
      ],
    ))!;
    await f.mount(tester, sprite);
    await f.compare(tester, [sprite, small, concept]);
    await f.enter(tester);
    final image = drawn(tester, 'game-art-$sprite');
    expect(image.size, const Size(48, 48));
    expect(image.filter, ui.FilterQuality.none);
    expect(drawn(tester, 'game-art-$small').size, const Size(48, 48));
    expect(drawn(tester, 'game-art-$small').filter, ui.FilterQuality.none);
    expect(drawn(tester, 'game-art-$concept').size, const Size(48, 36));
    expect(drawn(tester, 'game-art-$concept').filter, ui.FilterQuality.medium);
    for (final (index, id) in [sprite, small, concept].indexed) {
      expect(
        find.descendant(
          of: key('game-badge-$id'),
          matching: find.text('${index + 1}'),
        ),
        findsOneWidget,
      );
    }
    expect(
      find.text(
        '1 tile = 48 px, as on a 1920 × 1080 screen · nearest-neighbour',
      ),
      findsOneWidget,
    );
  });

  testWidgets('paging from Game size to a model hides footprint editing', (
    tester,
  ) async {
    f.link();
    final (lamp, sprite) = (await tester.runAsync(() async {
      final file = await File('${f.game.path}/lamp.fbx')
          .writeAsString('opaque');
      return (
        await f.capture('Lamp', files: [file], kind: 'opaque'),
        await f.capture('Sprite'),
      );
    }))!;
    await f.mount(tester, sprite);
    await f.enter(tester);
    expect(f.media.gameSize.active, isTrue);
    final model = f.media.items.singleWhere((row) => row.candidate.id == lamp);
    await tester.runAsync(() => f.media.viewAlternative(model));
    await tester.pumpAndSettle();
    expect(find.text('No 3D view or facts for FBX files'), findsOneWidget);
    expect(f.media.gameSize.active, isFalse);
    expect(find.byKey(const ValueKey('game-size-mode')), findsNothing);
  });

  testWidgets('contains a square exactly in a rectangular footprint', (
    tester,
  ) async {
    f.link();
    f.core.saveSlotFootprint(
      f.slot.id,
      expectedRevision: 0,
      width: 1,
      height: 2,
    );
    final id = (await tester.runAsync(() => f.capture('Sprite')))!;
    await f.mount(tester, id);
    await f.enter(tester);
    expect(drawn(tester, 'game-art-$id').size, const Size(48, 48));
  });

  testWidgets(
    'uses saved scale disconnected and gates Game size without a link',
    (tester) async {
      final id = (await tester.runAsync(() => f.capture('Sprite')))!;
      await f.mount(tester, id);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
      await tester.pumpAndSettle();
      expect(key('game-size-stage'), findsNothing);
      final link = f.link();
      f.core.saveGameSize(
        link.id,
        expectedRevision: 0,
        tileSize: 64,
        referenceSlotId: null,
      );
      Directory.fromUri(f.root.uri.resolve('game'))
          .renameSync(f.root.uri.resolve('game-offline').toFilePath());
      await f.refresh(tester);
      await f.enter(tester);
      expect(drawn(tester, 'game-art-$id').size, const Size(64, 64));
    },
  );

  testWidgets(
    'keeps the single still and uses first stills with an active compare inset',
    (tester) async {
      f.link();
      final [sequence, gif] = (await tester.runAsync(
        () async => [
          await f.capture(
            'Sequence',
            files: [fixture('sequence-0.png'), fixture('sequence-1.png')],
          ),
          await f.capture('GIF', files: [fixture('variable-disposal.gif')]),
        ],
      ))!;
      await f.mount(tester, sequence);
      await tester.runAsync(() => f.media.stepFile(1));
      await f.enter(tester);
      expect(f.media.viewer?.file, 1);
      expect(drawn(tester, 'game-inset-$sequence').pixels.width, 2);
      await f.compare(tester, [sequence, gif]);
      expect(f.media.viewer?.file, 0);
      expect(
        f.media.compare.columns.map((column) => column.member?.member.ordinal),
        [0, 0],
      );
      await tester.runAsync(
        () => tester.sendKeyEvent(LogicalKeyboardKey.arrowRight),
      );
      await tester.pumpAndSettle();
      expect(key('game-inset-$sequence'), findsNothing);
      expect(drawn(tester, 'game-inset-$gif').pixels.width, 3);
    },
  );

  testWidgets(
    'follows the pinned slot selection and distinguishes empty or absent references',
    (tester) async {
      final link = f.link();
      final ref = f.addReference();
      final id = (await tester.runAsync(() => f.capture('Sprite')))!;
      final first = (await tester.runAsync(
        () => f.capture('Selected first', destination: ref),
      ))!;
      final second = (await tester.runAsync(
        () async => f.capture(
          'Selected second',
          destination: ref,
          files: [await f.png(32, 48)],
        ),
      ))!;
      await f.mount(tester, id);
      await f.enter(tester);
      expect(key('game-reference'), findsNothing);
      f.core.saveSlotFootprint(
        ref.id,
        expectedRevision: 0,
        width: 1,
        height: 2,
      );
      final saved = f.core.saveGameSize(
        link.id,
        expectedRevision: 0,
        tileSize: 48,
        referenceSlotId: ref.id,
      );
      await f.refresh(tester);
      expect(key('game-reference'), findsOneWidget);
      expect(find.text('nothing selected'), findsOneWidget);
      await tester.runAsync(() => f.select(ref, first));
      await f.refresh(tester);
      expect(drawn(tester, 'game-reference').size, const Size(48, 48));
      await tester.runAsync(() => f.select(ref, second));
      await f.refresh(tester);
      expect(drawn(tester, 'game-reference').size, const Size(48, 72));
      expect(find.text('Base body › Front 64'), findsOneWidget);
      final referenceCaption = find.text('Base body › Front 64');
      final spriteCaption = find.descendant(
        of: key('game-size-stage'),
        matching: find.text('Sprite'),
      );
      expect(
        tester.getRect(referenceCaption).right,
        lessThan(tester.getRect(spriteCaption).left),
      );
      final minimum = f.core.saveGameSize(
        link.id,
        expectedRevision: saved.revision,
        tileSize: 8,
        referenceSlotId: ref.id,
      );
      await f.refresh(tester);
      expect(drawn(tester, 'game-reference').size, const Size(8, 12));
      expect(drawn(tester, 'game-art-$id').size.width, 8);
      expect(tester.getSize(referenceCaption).width, greaterThan(60));
      expect(
        tester.getRect(referenceCaption).right,
        lessThan(tester.getRect(spriteCaption).left),
      );
      expect(
        f.core.readGameSize(f.project.id, f.slot.id)!.settings.revision,
        minimum.revision,
      );
    },
  );

  testWidgets('names the refused first still in the reference outline', (
    tester,
  ) async {
    final link = f.link();
    final ref = f.addReference();
    final id = (await tester.runAsync(() => f.capture('Sprite')))!;
    final refused = (await tester.runAsync(
      () => f.capture(
        'Oversize',
        destination: ref,
        files: [
          File.fromUri(f.root.uri.resolve('too-large.png'))
            ..writeAsBytesSync(testPng(5121, 4096)),
        ],
      ),
    ))!;
    await tester.runAsync(() => f.select(ref, refused));
    f.core.saveGameSize(
      link.id,
      expectedRevision: 0,
      tileSize: 48,
      referenceSlotId: ref.id,
    );
    await f.mount(tester, id);
    await f.enter(tester);
    expect(key('game-reference'), findsOneWidget);
    expect(find.text('Too large to preview'), findsOneWidget);
    expect(find.text('nothing selected'), findsNothing);
  });

  testWidgets('offers retry without painting a default scale on read failure', (
    tester,
  ) async {
    f.link();
    final id = (await tester.runAsync(() => f.capture('Sprite')))!;
    await f.mount(tester, id);
    f.host.failSettings = true;
    await f.enter(tester);
    expect(key('game-size-retry'), findsOneWidget);
    expect(key('game-art-$id'), findsNothing);
    expect(key('footprint-width'), findsNothing);
    f.host.failSettings = false;
    await f.tap(tester, 'game-size-retry');
    expect(drawn(tester, 'game-art-$id').size.width, 48);
  });

  testWidgets('pans an oversized game-size row to its edge at true scale', (
    tester,
  ) async {
    f.link();
    f.core.saveSlotFootprint(
      f.slot.id,
      expectedRevision: 0,
      width: 64,
      height: 64,
    );
    final [first, second] = (await tester.runAsync(
      () async => [await f.capture('First'), await f.capture('Second')],
    ))!;
    await f.mount(tester, first, size: const Size(1024, 720));
    await f.compare(tester, [first, second]);
    await f.enter(tester);
    final stage = tester.getRect(key('game-size-stage'));
    final before = tester.getTopLeft(key('game-art-$first'));
    await tester.drag(key('game-size-stage'), const Offset(6000, 0));
    await tester.pumpAndSettle();
    final after = tester.getTopLeft(key('game-art-$first'));
    expect(after.dx, greaterThan(before.dx));
    expect(after.dx, closeTo(stage.left, 1));
    expect(drawn(tester, 'game-art-$first').size.width, 3072);
    expect(f.media.viewer?.candidateId, first);
  });

  testWidgets(
    'saves both footprint fields and adopts stale edits without replay',
    (tester) async {
      f.link();
      final id = (await tester.runAsync(() => f.capture('Sprite')))!;
      await f.mount(tester, id);
      await f.enter(tester);
      await tester.enterText(key('footprint-width'), '2');
      await tester.enterText(key('footprint-height'), '3');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      expect(f.footprint.revision, 0);
      await f.submitFootprint(tester, 'footprint-height');
      expect((f.footprint.width, f.footprint.height), (2, 3));
      await tester.enterText(key('footprint-width'), '5');
      f.core.saveSlotFootprint(
        f.slot.id,
        expectedRevision: 1,
        width: 3,
        height: 4,
      );
      await f.refresh(tester);
      await f.submitFootprint(tester, 'footprint-width');
      expect(
        find.text('Adopt revision 2 as base, keep my draft'),
        findsOneWidget,
      );
      await f.tap(tester, 'footprint-adopt');
      expect((f.footprint.width, f.footprint.height), (3, 4));
      await f.submitFootprint(tester, 'footprint-width', control: true);
      expect(
        (f.footprint.width, f.footprint.height, f.footprint.revision),
        (5, 3, 3),
      );
      await tester.enterText(key('footprint-height'), '9');
      f.core.saveSlotFootprint(
        f.slot.id,
        expectedRevision: 3,
        width: 4,
        height: 5,
      );
      await f.refresh(tester);
      await f.submitFootprint(tester, 'footprint-height');
      await f.tap(tester, 'footprint-use-latest');
      expect(field(tester, 'footprint-height'), '5');
      expect(f.footprint.revision, 4);
    },
  );

  testWidgets('ignores stage shortcuts while editing the footprint', (
    tester,
  ) async {
    f.link();
    final [id, other] = (await tester.runAsync(
      () async => [await f.capture('Sprite'), await f.capture('Alternative')],
    ))!;
    await f.mount(tester, id);
    await f.compare(tester, [id, other]);
    await f.enter(tester);
    final before = f.core.watermark;
    await tester.enterText(key('footprint-width'), '12');
    final field = tester.widget<EditableText>(editable('footprint-width'));
    field.controller.selection = const TextSelection.collapsed(offset: 1);
    for (final (key, offset) in const [
      (LogicalKeyboardKey.arrowRight, 2),
      (LogicalKeyboardKey.arrowLeft, 1),
      (LogicalKeyboardKey.home, 0),
      (LogicalKeyboardKey.end, 2),
    ]) {
      await f.press(tester, key);
      expect(f.media.viewer?.candidateId, id);
      expect(field.focusNode.hasFocus, isTrue);
      final selection = field.controller.selection;
      expect((selection.baseOffset, selection.extentOffset), (offset, offset));
    }
    await f.press(tester, LogicalKeyboardKey.keyA, control: true);
    final selected = field.controller.selection;
    expect((selected.start, selected.end), (0, 2));
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      return null;
    });
    try {
      await f.press(tester, LogicalKeyboardKey.keyC, control: true);
      expect(copied, '12');
      expect(field.controller.text, '12');
      await f.press(tester, LogicalKeyboardKey.keyX, control: true);
      expect(field.controller.text, isEmpty);
      expect(f.media.viewer?.candidateId, id);
    } finally {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    }
    for (final shortcut in [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.equal,
      LogicalKeyboardKey.minus,
      LogicalKeyboardKey.keyG,
      LogicalKeyboardKey.keyX,
      LogicalKeyboardKey.keyS,
    ]) {
      await tester.sendKeyEvent(shortcut);
    }
    await tester.pumpAndSettle();
    expect(f.core.watermark, before);
    expect(f.media.compare.ids, [id, other]);
    expect(key('game-size-stage'), findsOneWidget);
  });

  testWidgets(
    'keeps the footprint draft through refresh and discards it on Escape',
    (tester) async {
      f.link();
      final [id, other] = (await tester.runAsync(
        () async => [await f.capture('Sprite'), await f.capture('Alternative')],
      ))!;
      await f.mount(tester, id);
      await f.compare(tester, [id, other]);
      await f.enter(tester);
      await tester.enterText(key('footprint-width'), '8');
      f.core.saveSlotFootprint(
        f.slot.id,
        expectedRevision: 0,
        width: 2,
        height: 2,
      );
      await f.refresh(tester);
      expect(field(tester, 'footprint-width'), '8');
      await f.tap(tester, 'game-badge-$other');
      expect(f.media.viewer?.candidateId, other);
      expect(field(tester, 'footprint-width'), '8');
      await tester.tap(key('footprint-width'));
      await tester.pump();
      expect(drawn(tester, 'game-art-$id').size.width, 96);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(field(tester, 'footprint-width'), '2');
      expect(key('game-size-stage'), findsOneWidget);
      expect(f.footprint.revision, 1);
    },
  );

  testWidgets('searches and chooses a reference without saving until submit', (
    tester,
  ) async {
    final link = f.link();
    final body = f.core.createAsset(
      f.project.id,
      CreateCatalogInput(name: 'Báse body'),
    );
    final front = f.core.createSlot(
      body.id,
      CreateCatalogInput(name: 'Front 64'),
    );
    final back = f.core.createSlot(
      body.id,
      CreateCatalogInput(name: 'Back 64'),
    );
    f.core.saveSlotFootprint(back.id, expectedRevision: 0, width: 1, height: 2);
    final id = (await tester.runAsync(() => f.capture('Sprite')))!;
    await f.mount(tester, id);
    await f.enter(tester);
    await f.tap(tester, 'game-size-change');
    expect(
      tester
          .widget<EditableText>(editable('game-tile-size'))
          .focusNode
          .hasFocus,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<EditableText>(editable('reference-search'))
          .focusNode
          .hasFocus,
      isTrue,
    );
    await tester.enterText(key('reference-search'), 'BÁSE');
    await tester.pumpAndSettle();
    expect(key('reference-${back.id}'), findsOneWidget);
    expect(key('reference-${front.id}'), findsOneWidget);
    expect(
      tester.getSemantics(key('reference-${front.id}')).label,
      endsWith('nothing selected, 1 by 1 tile'),
    );
    expect(
      tester.getSemantics(key('reference-${back.id}')).label,
      endsWith('nothing selected, 1 by 2 tiles'),
    );
    await tester.enterText(key('reference-search'), 'front');
    await tester.pumpAndSettle();
    expect(key('reference-none'), findsOneWidget);
    expect(key('reference-${back.id}'), findsNothing);
    await f.press(tester, LogicalKeyboardKey.arrowDown);
    await f.press(tester, LogicalKeyboardKey.enter);
    expect(key('reference-search'), findsNothing);
    expect(key('game-reference'), findsNothing);
    expect(
      f.core.readGameSize(f.project.id, f.slot.id)!.settings.referenceSlotId,
      isNull,
    );
    await tester.enterText(key('game-tile-size'), '56');
    await f.press(tester, LogicalKeyboardKey.enter, control: true);
    expect(key('game-size-popover'), findsNothing);
    expect(key('game-reference'), findsOneWidget);
    expect(
      f.core.readGameSize(f.project.id, f.slot.id)!.settings.referenceSlotId,
      front.id,
    );
    expect(drawn(tester, 'game-art-$id').size.width, 56);
    expect(
      tester.getSemantics(key('game-size-stage')).label,
      contains('1 by 1 tile, next to the empty footprint'),
    );
    expect(
      find.text('Game size saved. Showing next to Báse body › Front 64.'),
      findsOneWidget,
    );
    expect(f.core.listGameReferenceSlots(link.id).items.length, 3);

    await f.tap(tester, 'game-size-change');
    await f.tap(tester, 'reference-field');
    await f.press(tester, LogicalKeyboardKey.home);
    await f.press(tester, LogicalKeyboardKey.enter);
    await f.tap(tester, 'game-size-save');
    expect(key('game-reference'), findsNothing);
    expect(find.text('Game size saved. No reference shows.'), findsOneWidget);
  });

  testWidgets(
    "distinguishes the reference picker's empty and unavailable states",
    (tester) async {
      final link = f.link();
      final id = (await tester.runAsync(() => f.capture('Sprite')))!;
      final library = (await tester.runAsync(
        () => Library.open(f.ref.path, existingOnly: true),
      ))!;
      try {
        library.database.execute(
          'INSERT INTO game_size_settings VALUES (?, 48, ?, ?, 1)',
          [
            link.id,
            'a62b135e-2133-41cb-a1bf-959aad65706f',
            'Base body › Missing',
          ],
        );
      } finally {
        library.close();
      }
      await f.mount(tester, id, size: const Size(1024, 720));
      await f.enter(tester);
      expect(key('game-reference'), findsNothing);
      await f.tap(tester, 'game-size-change');
      expect(
        find.text(
          'Base body › Missing is no longer in Darksail, so no reference shows. Pick another slot or keep None.',
        ),
        findsOneWidget,
      );
      await f.tap(tester, 'reference-field');
      expect(
        find.textContaining('Held 48 is the only slot in Darksail so far.'),
        findsOneWidget,
      );
      expect(find.textContaining('This slot'), findsOneWidget);
      await tester.enterText(key('reference-search'), 'mast');
      await tester.pumpAndSettle();
      expect(find.text('No slots match "mast"'), findsOneWidget);
      expect(key('reference-none'), findsOneWidget);
      await f.press(tester, LogicalKeyboardKey.escape);
      expect(key('game-size-popover'), findsOneWidget);
      expect(key('reference-search'), findsNothing);
      await f.press(tester, LogicalKeyboardKey.escape);
      expect(key('game-size-popover'), findsNothing);
      expect(
        f.core.readGameSize(f.project.id, f.slot.id)!.settings.referenceSlotId,
        isNotNull,
      );
      await f.tap(tester, 'game-size-change');
      await f.tap(tester, 'game-size-save');
      expect(
        f.core.readGameSize(f.project.id, f.slot.id)!.settings.referenceSlotId,
        isNull,
      );
    },
  );

  testWidgets(
    'refuses invalid scale and footprint and discards cancelled settings',
    (tester) async {
      f.link();
      final id = (await tester.runAsync(() => f.capture('Sprite')))!;
      final reference = f.addReference();
      await f.mount(tester, id);
      await f.enter(tester);
      await tester.enterText(key('footprint-width'), '2.5');
      await f.submitFootprint(tester, 'footprint-width');
      expect(
        find.text('Use 1 to 64 tiles for each dimension.'),
        findsOneWidget,
      );
      expect(drawn(tester, 'game-art-$id').size.width, 48);
      await f.tap(tester, 'game-size-change');
      await tester.enterText(key('game-tile-size'), '257');
      await f.tap(tester, 'game-size-save');
      expect(find.text('Use a tile size from 8 to 256 px.'), findsOneWidget);
      await tester.enterText(key('game-tile-size'), '64');
      await f.tap(tester, 'reference-field');
      await f.tap(tester, 'reference-${reference.id}');
      await f.tap(tester, 'game-size-cancel');
      expect(key('game-reference'), findsNothing);
      expect(drawn(tester, 'game-art-$id').size.width, 48);
      expect(
        f.core.readGameSize(f.project.id, f.slot.id)!.settings.revision,
        0,
      );
      expect(f.footprint.revision, 0);
    },
  );

  testWidgets(
    'keeps the searched picker anchor and active row when its data refreshes',
    (tester) async {
      f.link();
      final body = f.core.createAsset(
        f.project.id,
        CreateCatalogInput(name: 'Body'),
      );
      final slots = [
        for (var index = 1; index <= 55; index++)
          f.core.createSlot(
            body.id,
            CreateCatalogInput(name: 'Front ${'$index'.padLeft(3, '0')}'),
          ),
      ];
      final id = (await tester.runAsync(() => f.capture('Sprite')))!;
      await f.mount(tester, id);
      await f.enter(tester);
      await f.tap(tester, 'game-size-change');
      await f.tap(tester, 'reference-field');
      await tester.enterText(key('reference-search'), 'front ');
      await tester.pumpAndSettle();
      await f.tap(tester, 'reference-more');
      await f.press(tester, LogicalKeyboardKey.end);
      final last = key('reference-${slots.last.id}');
      final offset = tester.getTopLeft(last).dy;
      f.core.createSlot(body.id, CreateCatalogInput(name: 'Front 000'));
      await tester.runAsync(() async {
        await f.session.pollNow();
        await f.media.refresh();
      });
      await tester.pumpAndSettle();
      expect(field(tester, 'reference-search'), 'front ');
      expect(tester.getTopLeft(last).dy, closeTo(offset, 1));
      await f.press(tester, LogicalKeyboardKey.enter);
      expect(find.textContaining('Body › Front 055'), findsOneWidget);
    },
  );

  testWidgets('retries a failed picker page without presenting no matches', (
    tester,
  ) async {
    f.link();
    final reference = f.addReference();
    final id = (await tester.runAsync(() => f.capture('Sprite')))!;
    await f.mount(tester, id);
    await f.enter(tester);
    await f.tap(tester, 'game-size-change');
    f.host.failReferences = true;
    await f.tap(tester, 'reference-field');
    await tester.enterText(key('reference-search'), 'front');
    await tester.pumpAndSettle();
    expect(key('reference-retry'), findsOneWidget);
    expect(find.textContaining('No slots match'), findsNothing);
    f.host.failReferences = false;
    await f.tap(tester, 'reference-retry');
    expect(key('reference-${reference.id}'), findsOneWidget);
  });

  testWidgets('ignores a late reply after the reference search changes', (
    tester,
  ) async {
    final link = f.link();
    final reference = f.addReference();
    final id = (await tester.runAsync(() => f.capture('Sprite')))!;
    await f.mount(tester, id);
    await f.enter(tester);
    await f.tap(tester, 'game-size-change');
    await f.tap(tester, 'reference-field');
    final held = Completer<QueryPage<GameReferenceSlot>>();
    f.host.holdReferences = held;
    await tester.enterText(key('reference-search'), 'front');
    await tester.pump();
    expect(f.host.holdReferences, isNull);
    await tester.enterText(key('reference-search'), 'held');
    await tester.pumpAndSettle();
    held.complete(f.core.listGameReferenceSlots(link.id, search: 'front'));
    await tester.pumpAndSettle();
    expect(key('reference-${reference.id}'), findsNothing);
    expect(key('reference-${f.slot.id}'), findsOneWidget);
    await f.press(tester, LogicalKeyboardKey.tab);
    expect(key('reference-search'), findsNothing);
    await f.press(tester, LogicalKeyboardKey.enter);
    expect(key('game-size-popover'), findsNothing);
  });

  testWidgets('keeps a stale settings draft until explicit resubmission', (
    tester,
  ) async {
    final link = f.link();
    final reference = f.addReference();
    final id = (await tester.runAsync(() => f.capture('Sprite')))!;
    await f.mount(tester, id);
    await f.enter(tester);
    await f.tap(tester, 'game-size-change');
    await tester.enterText(key('game-tile-size'), '72');
    await f.tap(tester, 'reference-field');
    await f.tap(tester, 'reference-${reference.id}');
    f.core.saveGameSize(
      link.id,
      expectedRevision: 0,
      tileSize: 64,
      referenceSlotId: null,
    );
    await f.tap(tester, 'game-size-save');
    expect(field(tester, 'game-tile-size'), '72');
    expect(drawn(tester, 'game-art-$id').size.width, 64);
    expect(key('game-reference'), findsNothing);
    await f.tap(tester, 'game-size-adopt');
    expect(f.core.readGameSize(f.project.id, f.slot.id)!.settings.revision, 1);
    await f.tap(tester, 'game-size-save');
    expect(drawn(tester, 'game-art-$id').size.width, 72);
    expect(key('game-reference'), findsOneWidget);
  });
}

Finder key(String name) => find.byKey(ValueKey(name));

Finder editable(String name) =>
    find.descendant(of: key(name), matching: find.byType(EditableText));

String field(WidgetTester tester, String name) => tester
    .widget<EditableText>(
      find.descendant(of: key(name), matching: find.byType(EditableText)),
    )
    .controller
    .text;

MediaImage drawn(WidgetTester tester, String name) => tester.widget<MediaImage>(
  find.descendant(of: key(name), matching: find.byType(MediaImage)),
);

File fixture(String name) =>
    File('../../packages/assetweave_core/test/fixtures/media/$name').absolute;

final class _Fixture {
  _Fixture(
    this.root,
    this.ref,
    this.game,
    this.core,
    this.project,
    this.asset,
    this.slot,
    this.host,
    this.session,
  );

  final Directory root;
  final LibraryRef ref;
  final Directory game;
  final AssetWeave core;
  final ProjectRecord project;
  final AssetRecord asset;
  final SlotRecord slot;
  final _Host host;
  final CatalogSession session;
  var images = 0;

  MediaSession get media => session.mediaWorkbench;
  SlotFootprint get footprint =>
      core.readGameSize(project.id, slot.id)!.footprint;

  static Future<_Fixture> open() async {
    final root = await Directory.systemTemp.createTemp(
      'assetweave-game-size-ui-',
    );
    final ref = LibraryRef(root.uri.resolve('library').toFilePath());
    final game = Directory.fromUri(root.uri.resolve('game/'))..createSync();
    File.fromUri(game.uri.resolve('project.godot')).writeAsStringSync(
      'config_version=5\n[application]\nconfig/name="Darksail"\n',
    );
    final now = DateTime.utc(2026, 12, 10);
    final core = await AssetWeave.open(
      ref,
      channel: Channel.app,
      clock: () => now,
    );
    final project = core.createProject(CreateProjectInput(name: 'Harbor'));
    final asset = core.createAsset(
      project.id,
      CreateCatalogInput(name: 'Gear'),
    );
    final slot = core.createSlot(asset.id, CreateCatalogInput(name: 'Held 48'));
    final host = _Host(await LocalCoreHost.open(ref, clock: () => now));
    final session = CatalogSession(
      connect: () async => host,
      clock: () => now,
      schedule: ManualTicks().schedule,
      deferLibraryCheck: true,
    );
    addTearDown(() async {
      await session.close();
      session.dispose();
      core.close();
      await root.delete(recursive: true);
    });
    await session.open();
    return _Fixture(root, ref, game, core, project, asset, slot, host, session);
  }

  GameProjectRecord link() =>
      core.saveGameProject(project.id, gameFolder: game.path);

  SlotRecord addReference() {
    final body = core.createAsset(
      project.id,
      CreateCatalogInput(name: 'Base body'),
    );
    return core.createSlot(body.id, CreateCatalogInput(name: 'Front 64'));
  }

  Future<File> png(int width, int height) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()..color = const Color(0xffa254e2),
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(width, height);
    try {
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      return File.fromUri(root.uri.resolve('sprite-${++images}.png'))
        ..writeAsBytesSync(
          png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
        );
    } finally {
      image.dispose();
      picture.dispose();
    }
  }

  Future<String> capture(
    String name, {
    SlotRecord? destination,
    List<File>? files,
    String? kind,
  }) async {
    final target = destination ?? slot;
    final sources = files ?? [fixture('sequence-0.png')];
    final art = (await core.captureFiles(
      CaptureInput(
        operationId: CaptureInput.newOperationId(),
        projectId: project.id,
        assetId: target.assetId,
        slotId: target.id,
        name: name,
        kind: kind ?? (sources.length == 1 ? 'still' : 'png-sequence'),
        sources: [for (final file in sources) FileSource(file.path)],
      ),
    )).artifact!;
    host.thumbnails[art.id] = await host.inner.media(
      ReadThumbnail(art.id, 96, 96),
    );
    return art.candidateId!;
  }

  Future<void> select(SlotRecord target, String candidate) async {
    final current = core.getSlot(target.id);
    await core.selectCandidate(
      target.id,
      SelectCandidateInput(
        expectedSlotRevision: current.revision,
        nextCandidateId: candidate,
        expectedCandidateRevision: core.getCandidate(candidate).revision,
      ),
    );
  }

  Future<void> mount(
    WidgetTester tester,
    String id, {
    Size size = const Size(1440, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.runAsync(() async {
      session.select(project);
      await session.captureWorkbench.select(asset, slot);
      await media.refresh();
      media.selectCandidate(id);
      await media.openCandidate();
    });
    await tester.pumpWidget(AssetWeaveApp(session: session, setTitle: (_) {}));
    await tester.pumpAndSettle();
  }

  Future<void> compare(WidgetTester tester, List<String> ids) async {
    await tester.runAsync(() async {
      for (final id in ids) {
        await media.compare.toggle(id);
      }
      await media.compare.open(fromReview: true);
    });
    await tester.pumpAndSettle();
  }

  Future<void> refresh(WidgetTester tester) async {
    await tester.runAsync(media.refresh);
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester) => tap(tester, 'game-size-mode');

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      await tester.tap(key(name));
      await media.gameSize.pending;
    });
    await tester.pumpAndSettle();
  }

  Future<void> submitFootprint(
    WidgetTester tester,
    String name, {
    bool control = false,
  }) async {
    await tester.tap(key(name));
    await tester.pump();
    await tester.runAsync(() async {
      if (control) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await media.gameSize.pending;
    });
    await tester.pumpAndSettle();
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey keyboard, {
    bool control = false,
  }) async {
    await tester.runAsync(() async {
      if (control) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      }
      await tester.sendKeyEvent(keyboard);
      if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await media.gameSize.pending;
    });
    await tester.pumpAndSettle();
  }
}

final class _Host extends Fake implements CoreHost {
  _Host(this.inner);
  final LocalCoreHost inner;
  final thumbnails = <String, ArtworkFrame>{};
  bool failSettings = false;
  bool failReferences = false;
  Completer<QueryPage<GameReferenceSlot>>? holdReferences;

  @override
  Future<T> media<T>(MediaCommand<T> command) async {
    if (command is ReadGameSize && failSettings) throw const CoreBusy();
    if (command is ListGameReferenceSlots) {
      if (failReferences) throw const CoreBusy();
      if (holdReferences case final held?) {
        holdReferences = null;
        return (await held.future) as T;
      }
    }
    if (command case ReadThumbnail(:final id)) return thumbnails[id]! as T;
    return inner.media(command);
  }

  @override
  Future<T> decision<T>(DecisionCommand<T> command) => inner.decision(command);
  @override
  Future<T> workspace<T>(WorkspaceCommand<T> command) =>
      inner.workspace(command);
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
  }) => inner.artworks(assetId, input, includeHidden: includeHidden);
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
