import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:assetweave_app/src/media/media_commands.dart';
import 'package:assetweave_app/src/media/media_session.dart';
import 'package:assetweave_app/src/media/model_renderer.dart';
import 'package:assetweave_app/src/media/model_sheet.dart';
import 'package:assetweave_app/src/preferences.dart';
import 'package:assetweave_app/src/workbench.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'media_workbench_test.dart' show MediaFixture;
import 'model_screen_surface.dart';

typedef _Row = Map<String, Object?>;
const _guard = [
  'guard_v5.glb',
  'guard_v5.fbx',
  'guard_v4.glb',
  'guard_v3.glb',
  'guard_scan.glb',
  'guard_v2.glb',
  'guard_v1.glb',
  'guard_v0.glb',
  'guard_clips.glb',
  'guard.blend',
  'guard_concept.png',
];
const _crate = [
  'crate_v4.glb',
  'crate_v3.glb',
  'crate_v2.glb',
  'crate_v1.glb',
  'crate_concept.png',
];
const _states = {
  'grid': 0,
  'grid-states': 0,
  'asset': 0,
  'project': 0,
  'compact-1024-grid-states': 0,
  'ready-prop': 1,
  'ready-prop-both': 1,
  'ready-prop-wireframe': 1,
  'ready-prop-warnings': 0,
  'facts-hidden': 0,
  'view-menu': 1,
  'ready-character': 0,
  'loading': 0,
  'facts-reading': 5,
  'no-3d-on-this-pc': 0,
  'viewer-failed': 2,
  'textures-missing': 1,
  'no-geometry': 8,
  'unreadable': 3,
  'too-large': 4,
  'timeout': 6,
  'fbx': 1,
  'blend': 9,
  'artwork-character': 0,
  'picture': 4,
  'large-wall': 0,
  'small-coin': 0,
  'small-coin-with-figure': 0,
  'facts-scrolled': 1,
  'focus-on-model': 1,
  'backdrop-grey': 1,
  'backdrop-black': 1,
  'backdrop-white': 1,
  'compact-1024-ready-prop': 1,
  'compact-1024-ready-character': 0,
  'compact-1024-view-menu': 1,
  'compact-1024-facts-hidden': 0,
  'compact-1024-no-3d-on-this-pc': 0,
  'wide-1920-ready-character': 0,
  'wide-1920-ready-prop-both': 1,
  'display-limit': 0,
  'unsupported': 2,
  'busy': 0,
  'no-bone-count': 8,
};
bool _cratePage(String state) =>
    state == 'grid' ||
    state.contains('prop') ||
    state.contains('view-menu') ||
    state.contains('facts-hidden') ||
    state.startsWith('backdrop-') ||
    const {
      'picture',
      'facts-scrolled',
      'focus-on-model',
      'textures-missing',
    }.contains(state);
bool _overview(String state) =>
    state.contains('grid') || state == 'asset' || state == 'project';
const _clips =
    'Idle 4.00|Idle_LookAround 6.17|Idle_Tired 5.33|Walk_Fwd 1.07|Walk_Back 1.13|Walk_Left 1.07|Walk_Right 1.07|Jog_Fwd 0.80|Jog_Back 0.83|Jog_Left 0.80|Jog_Right 0.80|Sprint 0.60|Turn_90_L 0.93|Turn_90_R 0.93|Turn_180 1.20|Crouch_Idle 3.33|Crouch_Walk 1.27|Crouch_Enter 0.50|Crouch_Exit 0.53|Jump_Start 0.40|Jump_Loop 0.67|Jump_Land 0.57|Attack_Light_1 0.90|Attack_Light_2 0.97|Attack_Heavy 1.43|Attack_Shove 1.10|Block_Enter 0.33|Block_Loop 2.00|Block_Hit 0.50|Hit_Front 0.60|Hit_Back 0.63|Stagger 1.37|Death_Front 2.10|Death_Back 2.23|Draw_Weapon 0.83|Sheathe_Weapon 0.90|Salute 1.80|Talk_1 3.67|Talk_2 4.13|Sit_Down 1.50|Sit_Loop 4.00|Stand_Up 1.40';

_Row _warning(String kind, String title, String text, String example) => {
  'kind': kind,
  'title': title,
  'text': text,
  'examples': [example],
  'remaining': 0,
};
_Row _model(bool crate, int i) {
  final warn = crate ? i == 0 : i == 2;
  final materials = crate
      ? ['crate_wood', warn ? 'crate_glass' : 'crate_metal']
      : [
          'guard_body',
          'guard_head',
          'guard_gear',
          if (!warn) ...['guard_gloves', 'guard_eyes'],
        ];
  final parts = crate
      ? [
          ('LOD0_Crate', 'LOD 0', warn ? 2204 : 2148, warn ? 1430 : 1396),
          if (warn) ...[
            ('Crate_LOD1', '', 1060, 704),
            ('UXC_Crate_01', '', 12, 8),
          ] else ...[
            ('LOD1_Crate', 'LOD 1', 1032, 688),
            ('LOD2_Crate', 'LOD 2', 418, 301),
            ('UCX_Crate_01', 'Collision', 12, 8),
            ('UCX_Crate_02', 'Collision', 12, 8),
          ],
        ]
      : [
          ('Guard_Body', '', warn ? 23104 : 21840, warn ? 14870 : 13902),
          ('Guard_Head', '', 9612, 6204),
          ('Guard_Gloves', '', warn ? 5080 : 3918, warn ? 3436 : 2710),
          ('Guard_Gear', '', 2844, 2090),
          if (warn) ('Guard_Gear_LOD1', '', 1230, 718),
        ];
  final textures = <_Row>[];
  for (final (j, material) in materials.indexed) {
    final edge = crate
        ? (j == 0
              ? 2048
              : warn
              ? 512
              : 1024)
        : [4096, 2048, 2048, 1024, 512][j];
    for (final (suffix, slot, px) in [
      ('basecolor', 'Base colour', edge),
      ('normal', 'Normal', edge),
      ('orm', 'Metal, rough, AO', crate ? edge : edge ~/ 2),
      if (!crate) ('emissive', 'Emissive', edge ~/ 4),
    ]) {
      textures.add({
        'name': '${material}_$suffix',
        'slots': [slot],
        'width': px,
        'height': px,
      });
      if (material == 'crate_glass') break;
    }
  }
  textures.sort((a, b) => (b['width']! as int).compareTo(a['width']! as int));
  final extensions = crate
      ? (warn
            ? ['KHR_materials_dispersion', 'KHR_materials_transmission']
            : <String>[])
      : [
          warn ? 'EXT_texture_webp' : 'KHR_materials_ior',
          'KHR_materials_specular',
        ];
  return {
    'format': 'glb',
    'status': 'ready',
    'facts': <String, Object?>{
      'triangles': crate
          ? [3276, 2148, 1964, 18420][i]
          : warn
          ? 41870
          : 38214,
      'vertices': crate
          ? [2142, 1396, 1288, 9800][i]
          : warn
          ? 27318
          : 24906,
      'restPose': !crate,
      'sizeMetres': crate
          ? {'width': 1.20, 'depth': .80, 'height': .95}
          : {'width': .92, 'depth': .41, 'height': 1.86},
      'bones': crate ? 0 : 64,
      'skins': crate ? 0 : 1,
      'morphTargets': crate ? 0 : 12,
      'maxInfluences': warn ? 6 : 4,
      'verticesOverFour': warn ? 312 : 0,
      'meshes': [
        for (final (name, role, t, v) in parts)
          <String, Object?>{
            'name': name,
            'role': role,
            'triangles': t,
            'vertices': v,
            'morphTargets': name == 'Guard_Head' ? 12 : 0,
          },
      ],
      'clips': [
        if (!crate)
          for (final c in _clips.split('|').take(warn ? 6 : 42))
            <String, Object?>{
              'name': c.split(' ').first,
              'seconds': double.parse(c.split(' ').last),
            },
      ],
      'materials': materials,
      'textures': textures,
      'names': <String, Object?>{
        'collision': [
          if (crate && !warn) ...['UCX_Crate_01', 'UCX_Crate_02'],
        ],
        'sockets': [
          if (crate)
            'SOCKET_Lid'
          else if (!warn) ...[
            'SOCKET_WeaponR',
            'SOCKET_Back',
          ],
        ],
        'lods': [
          if (crate) 'LOD0_Crate',
          if (crate && !warn) ...['LOD1_Crate', 'LOD2_Crate'],
        ],
      },
      'extensions': [
        for (final ext in extensions)
          <String, Object?>{'name': ext, 'required': ext == 'EXT_texture_webp'},
      ],
    },
    'warnings': [
      if (warn && crate) ...[
        _warning(
          'collision',
          'Collision name looks misspelt',
          'UXC_Crate_01 may import as a visible mesh. Did you mean UCX_Crate_01?',
          'UXC_Crate_01',
        ),
        _warning(
          'lod',
          'LOD name looks misspelt',
          'Crate_LOD1 may import as a separate mesh. Try LOD1_Crate with another level under the same parent.',
          'Crate_LOD1',
        ),
        _warning(
          'used',
          'Uses KHR_materials_dispersion',
          'Unreal 5.9 may ignore this extension, so the material can look different there.',
          'KHR_materials_dispersion',
        ),
      ] else if (warn) ...[
        _warning(
          'required',
          'Requires EXT_texture_webp',
          'Unreal 5.9 may refuse this file because it requires EXT_texture_webp. Export the textures as PNG or JPEG.',
          'EXT_texture_webp',
        ),
        _warning(
          'influences',
          '312 vertices use more than 4 bones',
          'Up to 6 bones move one vertex in Guard_Body and Guard_Gloves. Unreal 5.9 may read only the first 4 influences.',
          'Guard_Body',
        ),
        _warning(
          'socket',
          'Socket name looks misspelt',
          'SOCKT_WeaponR may not become a socket. Did you mean SOCKET_WeaponR?',
          'SOCKT_WeaponR',
        ),
        _warning(
          'lod',
          'LOD name looks misspelt',
          'Guard_Gear_LOD1 may import as a separate mesh. Try LOD1_Guard_Gear with another level under the same parent.',
          'Guard_Gear_LOD1',
        ),
      ],
    ],
  };
}

Future<void> loadScreenFonts() async {
  for (final family in [
    'Segoe UI Variable Text',
    'Segoe UI Variable Display',
    'Segoe UI',
    'Cascadia Mono',
  ]) {
    final loader = FontLoader(family);
    for (final name
        in family == 'Cascadia Mono'
            ? ['consola', 'consolab']
            : family == 'Segoe UI'
            ? ['seguisym']
            : ['segoeui', 'seguisb', 'segoeuib']) {
      loader.addFont(
        File('C:/Windows/Fonts/$name.ttf')
            .readAsBytes()
            .then((bytes) => ByteData.sublistView(bytes)),
      );
    }
    await loader.load();
  }
  await (FontLoader(
    'MaterialIcons',
  )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
}

Future<void> _seed(MediaFixture f, String state, int index) async {
  final crate = _cratePage(state);
  final coin = state.contains('coin'), wall = state == 'large-wall';
  final names = coin
      ? ['coin_v2.glb']
      : wall
      ? ['wall_v1.glb']
      : crate
      ? _crate
      : _guard;
  Future<void> choose(SlotRecord slot, ArtifactRecord art) async {
    final candidate = art.candidateId!;
    await f.core.reviewCandidate(
      candidate,
      ReviewCandidateInput(
        expectedCandidateRevision: f.core.getCandidate(candidate).revision,
        nextState: CandidateReviewState.approved,
      ),
    );
    await f.core.selectCandidate(
      slot.id,
      SelectCandidateInput(
        expectedSlotRevision: f.core.getSlot(slot.id).revision,
        nextCandidateId: candidate,
        expectedCandidateRevision: f.core.getCandidate(candidate).revision,
      ),
    );
  }

  final early = DateTime.utc(2026, 12, 30, 9);
  if (!crate) {
    for (final assetName in ['Supply crate', 'Lantern', 'Brazier']) {
      final extra = f.core.createAsset(
        f.asset.projectId,
        CreateCatalogInput(name: assetName),
      );
      final target = f.core.createSlot(
        extra.id,
        CreateCatalogInput(name: 'World prop'),
      );
      if (assetName == 'Brazier') continue;
      for (var n = 1; n <= (assetName == 'Lantern' ? 1 : 5); n++) {
        final art = await f.capture(
          files: ['prop_$n.glb'],
          model: [n],
          target: target,
          timestamp: early.add(Duration(minutes: n)),
        );
        if (assetName == 'Supply crate' && n == 3) await choose(target, art);
      }
    }
    for (var n = 1; n <= 2; n++) {
      final art = await f.capture(
        files: ['guard_pistol_v$n.glb'],
        model: [n],
        target: f.other,
        timestamp: early.add(Duration(minutes: n)),
      );
      if (n == 2) await choose(f.other, art);
    }
  }

  final data = <String, MediaDescription>{};
  final ids = <String>[];
  final waiting = Completer<ArtworkFrame>();
  addTearDown(() {
    waiting.complete(const ArtworkFrame(null));
  });
  for (final (i, name) in names.indexed) {
    final time = coin
        ? 1620
        : wall
        ? 1631
        : (crate
              ? [1548, 1512, 1430, 1102, 1020]
              : [
                  1602,
                  1601,
                  1520,
                  1441,
                  1405,
                  1337,
                  1258,
                  1210,
                  1158,
                  1144,
                  1030,
                ])[i];
    final art = await f.capture(
      files: [name],
      model: [i],
      agent: crate ? i < 3 : i < 7 && i != 4,
      timestamp: DateTime.utc(2026, 12, 30, time ~/ 100, time % 100),
    );
    ids.add(art.id);
    if (crate && i == 1) await choose(f.slot, art);
    if (crate && i == 2) {
      await f.core.reviewCandidate(
        art.candidateId!,
        ReviewCandidateInput(
          expectedCandidateRevision: 1,
          nextState: CandidateReviewState.rejected,
        ),
      );
    }
    final bytes = coin
        ? 2.1
        : wall
        ? 14.2
        : crate
        ? [6.6, 6.4, 6.1, 5.9, 1.0][i]
        : [28.7, 31.0, 19.2, 11.8, 31.6, 27.9, 30.1, 8.2, 1.9, 30.4, 1.0][i];
    final member = ContentMember(
      ordinal: 0,
      sourceName: name,
      sha256: art.members.single.sha256,
      byteCount: (bytes * 1048576).round(),
    );
    final damaged = !crate && i == 7;
    final model = switch (name) {
      'guard_v5.fbx' || 'guard.blend' => <String, Object?>{
        'format': name.split('.').last,
        'status': 'unsupported',
      },
      'guard_v3.glb' => <String, Object?>{
        'format': 'glb',
        'status': 'unreadable',
      },
      'guard_scan.glb' => <String, Object?>{
        'format': 'glb',
        'status': 'limit',
        'limit': <String, Object?>{
          'metric': 'nodes',
          'observed': 412000,
          'maximum': 16384,
        },
      },
      'guard_v1.glb' => <String, Object?>{'format': 'glb', 'status': 'timeout'},
      'guard_v2.glb' ||
      'guard_v0.glb' ||
      'guard_concept.png' ||
      'crate_concept.png' => null,
      _ => _model(crate, i),
    };
    if (coin || wall || name == 'guard_clips.glb') {
      final facts = model!['facts']! as _Row;
      final empty = !coin && !wall;
      facts.addAll({
        'sizeMetres': empty
            ? null
            : coin
            ? {'width': .05, 'height': .05, 'depth': .003}
            : {'width': 40, 'height': 5, 'depth': 2.2},
        'vertices': empty
            ? 0
            : coin
            ? 812
            : 5376,
        'triangles': empty
            ? 0
            : coin
            ? 1354
            : 2688,
        'restPose': false,
        'bones': empty && state != 'no-bone-count' ? 64 : 0,
        'morphTargets': 0,
        'skins': 0,
        if (!empty) 'clips': <_Row>[],
        'materials': <String>[
          if (coin) 'coin_gold',
          if (wall) ...['wall_stone', 'wall_cap'],
        ],
        'textures': <_Row>[
          if (!empty)
            for (final slot in [
              'Base colour',
              'Normal',
              'Metal, rough, AO',
              'Emissive',
            ])
              {
                'name': '${coin ? 'coin_gold' : 'wall_stone'}_$slot',
                'width': coin ? 1024 : 4096,
                'height': coin ? 1024 : 4096,
                'slots': [slot],
              },
        ],
        'meshes': <_Row>[
          for (final (part, t, v) in [
            if (coin) ('Coin', 1354, 812),
            if (wall) ...[
              ('Wall_Blocks', 2280, 4560),
              ('Wall_Towers', 408, 816),
            ],
          ])
            {
              'name': part,
              'role': '',
              'triangles': t,
              'vertices': v,
              'morphTargets': 0,
            },
        ],
        'extensions': <_Row>[],
        'names': <String, Object?>{
          'sockets': [if (empty) 'SOCKET_WeaponR'],
          'collision': [],
          'lods': [],
        },
      });
    }
    data[art.id] = MediaDescription(
      art.snapshot,
      damaged ? MediaIntegrity.unavailable : MediaIntegrity.verified,
      MediaPlayback.unconfigured,
      [
        MemberMedia(
          member: member,
          reason: damaged
              ? MediaReason.missingOrCorrupt
              : MediaReason.unsupported,
          model: model,
        ),
      ],
    );
  }
  f.probe.widgetThumbnails = true;
  f.probe.description = (id) async => data[id]!;
  f.probe.thumbnail = (request) {
    final item = data[request.id]?.members.single;
    if (item?.member.sourceName == 'guard_v2.glb') {
      return waiting.future;
    }
    if (item?.member.sourceName.endsWith('.png') == true) {
      final rgba = Uint8List(80 * 80 * 4);
      for (var y = 0; y < 80; y++) {
        for (var x = 0; x < 80; x++) {
          final color = crate
              ? (x < 12 || x >= 68 || y < 21 || y >= 69
                    ? 0
                    : y < 31
                    ? 0xad7648
                    : x >= 35 && x < 45
                    ? 0x694023
                    : 0x875732)
              : ((x - 40) * (x - 40) + (y - 20) * (y - 20) < 121
                    ? 0xd9ad86
                    : x >= 24 && x < 56 && y >= 34 && y < 60
                    ? 0x4f6b7a
                    : y >= 60 &&
                          y < 76 &&
                          (x >= 28 && x < 37 || x >= 43 && x < 52)
                    ? 0x33434d
                    : 0);
          if (color == 0) continue;
          final p = 4 * (80 * y + x);
          rgba[p] = color >> 16;
          rgba[p + 1] = color >> 8;
          rgba[p + 2] = color;
          rgba[p + 3] = 255;
        }
      }
      return ArtworkFrame(
        MemberMedia(
          member: item!.member,
          format: MediaFormat.png,
          width: 80,
          height: 80,
        ),
        MediaPixels(80, 80, rgba),
      );
    }
    return ArtworkFrame(item);
  };
  if (state == 'project' ||
      state == 'asset' ||
      state.contains('artwork-character')) {
    if (state == 'project') {
      f.session.captureWorkbench.showProject();
    } else {
      await f.session.captureWorkbench.select(f.asset);
    }
    await f.session.captureWorkbench.refresh();
    if (state.contains('artwork-character')) {
      await f.media.openArtwork(ids.first);
    }
  } else {
    await f.session.captureWorkbench.refresh();
    await f.media.refresh();
    f.media.selectCandidate(
      f.media.items
          .singleWhere((r) => r.candidate.artifactId == ids[index])
          .candidate
          .id,
    );
    await f.media.readFacts();
    if (!_overview(state)) {
      await f.media.openCandidate();
      if (state == 'picture') {
        f.media.frame = await f.probe.thumbnail!(
          ReadThumbnail(ids[index], 80, 80),
        );
      }
      f.media.chooseInspector(MediaInspectorTab.facts);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadScreenFonts);
  for (final state in _states.keys) {
    final crate = _cratePage(state);
    final coin = state.contains('coin'), wall = state == 'large-wall';
    testWidgets('capture $state', (tester) async {
      final f = (await tester.runAsync(
        () => MediaFixture.open(
          projectName: 'Quarry',
          assetName: coin
              ? 'Coin'
              : wall
              ? 'Outer wall'
              : crate
              ? 'Supply crate'
              : 'Guard',
          slotName: coin
              ? 'Loot prop'
              : crate || wall
              ? 'World prop'
              : 'Body',
          otherName: crate ? 'Detail' : 'Sidearm',
        ),
      ))!;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = state.startsWith('wide')
          ? const Size(1920, 1080)
          : state.startsWith('compact')
          ? const Size(1024, 720)
          : const Size(1440, 900);
      await tester.runAsync(() => _seed(f, state, _states[state]!));
      final stage = f.session.modelStage;
      stage.showFacts = !state.contains('facts-hidden');
      stage.preferred = state.endsWith('both')
          ? ModelShading.both
          : state.endsWith('wireframe') || state.startsWith('backdrop-')
          ? ModelShading.wireframe
          : ModelShading.shaded;
      f.session.backdrop = switch (state) {
        'backdrop-black' => StageBackdrop.black,
        'backdrop-white' => StageBackdrop.white,
        'backdrop-grey' => StageBackdrop.midGrey,
        _ => null,
      };
      f.probe.model = (_) => switch (state) {
        'display-limit' => const ModelDisplay.refused(ModelRefusal.limit),
        'unsupported' => const ModelDisplay.refused(ModelRefusal.unsupported),
        'no-geometry' ||
        'no-bone-count' => const ModelDisplay.refused(ModelRefusal.empty),
        _ => screenGeometry(state, !crate && !coin && !wall),
      };
      final hold = Completer<ModelDisplay>();
      final loading = Completer<ModelDrawing>();
      if (state == 'busy') {
        stage.enter(() => hold.future, retry: true);
        await tester.pump(Duration.zero);
        stage.leave();
      }
      stage.probe = () async {
        if (state.endsWith('no-3d-on-this-pc')) {
          throw StateError('Test device unavailable');
        }
      };
      stage.importModel = (_) async {
        if (state == 'viewer-failed') {
          throw StateError('Injected import failure');
        }
        if (state == 'loading') return loading.future;
        return ScreenSurface(state);
      };
      final manager = FocusManager.instance;
      final oldStrategy = manager.highlightStrategy;
      addTearDown(() => manager.highlightStrategy = oldStrategy);
      manager.highlightStrategy = state == 'focus-on-model'
          ? FocusHighlightStrategy.alwaysTraditional
          : FocusHighlightStrategy.alwaysTouch;
      final boundary = GlobalKey();
      for (final theme in [ThemeChoice.dark, ThemeChoice.light]) {
        if (theme == ThemeChoice.dark && state == 'focus-on-model' ||
            theme == ThemeChoice.light && state.startsWith('backdrop-')) {
          continue;
        }
        f.session.theme = theme;
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: AssetWeaveApp(session: f.session, setTitle: (_) {}),
          ),
        );
        await tester.pumpAndSettle();
        await f.probe.ticks.firePending(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 301));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 301));
        await tester.pumpAndSettle();
        if (theme == ThemeChoice.dark) {
          if (state.endsWith('view-menu')) await tester.tap(find.text('View'));
          if (state == 'small-coin-with-figure') {
            await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
            await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          }
          if (state == 'facts-scrolled') {
            final sheet = find
                .descendant(
                  of: find.byType(ModelSheet),
                  matching: find.byType(Scrollable),
                )
                .first;
            tester.state<ScrollableState>(sheet).position.jumpTo(330);
          }
          await tester.pumpAndSettle();
        }
        // decodeImageFromPixels completes outside the fake widget clock.
        bool decoding() => tester
            .widgetList<RawImage>(find.byType(RawImage))
            .any((image) => image.image == null);
        for (var frame = 0; frame < 30 && decoding(); frame++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 16)),
          );
          await tester.pumpAndSettle();
        }
        expect(
          decoding(),
          isFalse,
          reason: 'Concept thumbnail has not painted',
        );
        await tester.runAsync(() async {
          final box =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await box.toImage(pixelRatio: 1);
          try {
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final out = Directory(Platform.environment['MODEL_SCREENS']!)
              ..createSync(recursive: true);
            final suffix = state.replaceFirst(
              RegExp(r'^(compact-1024-|wide-1920-)'),
              '',
            );
            final name = _overview(state)
                ? '${theme.name}-$state'
                : state.replaceFirst(suffix, '${theme.name}-$suffix');
            await File('${out.path}/$name.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }
      await tester.pumpWidget(const SizedBox.shrink());
      hold.complete(const ModelDisplay.refused(ModelRefusal.empty));
      loading.complete(ScreenSurface(state));
      await tester.pump();
    });
  }
}
