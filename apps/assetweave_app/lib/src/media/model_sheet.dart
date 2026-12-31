import 'dart:async';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controls.dart';
import '../theme.dart';
import 'model_picture.dart';

const _body = TextStyle(
  fontSize: 13,
  height: 18 / 13,
  fontFeatures: [FontFeature.tabularFigures()],
);
const _bold = TextStyle(fontWeight: FontWeight.w600);
const _heading = TextStyle(
  fontWeight: FontWeight.w600,
  fontSize: 16,
  height: 22 / 16,
);

// Consume a whole token before checking for an underscore. A required
// suffix would make long, unmatched names rescan every remaining prefix.
final _warningToken = RegExp(r'\w+(?:[.-]\w+)*');
final _nameStyle = awMono.copyWith(fontWeight: FontWeight.w700);

Widget _warningText(String text, {TextStyle? style}) {
  final spans = <InlineSpan>[];
  var end = 0;
  for (final match in _warningToken.allMatches(text)) {
    if (!match[0]!.contains('_')) continue;
    spans.add(TextSpan(text: text.substring(end, match.start)));
    spans.add(TextSpan(text: match[0], style: _nameStyle));
    end = match.end;
  }
  if (end == 0) return Text(text, style: style);
  spans.add(TextSpan(text: text.substring(end)));
  return Text.rich(TextSpan(children: spans), style: style);
}

final class ModelWarnings extends StatelessWidget {
  const ModelWarnings(this.model, {super.key, this.titlesOnly = false});
  final ModelView model;
  final bool titlesOnly;
  @override
  Widget build(BuildContext context) {
    final p = AwPalette.of(context);
    final ink = p[AwColor.undecidedInk];
    return Container(
      margin: EdgeInsets.only(
        bottom: titlesOnly ? 4 : 16,
        top: titlesOnly ? 8 : 0,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: p[AwColor.warningEdge]),
        color: p[AwColor.undecidedFill],
        borderRadius: BorderRadius.circular(6),
      ),
      child: DefaultTextStyle.merge(
        style: _body.copyWith(color: ink),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber_outlined, size: 17, color: ink),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    liveRegion: !titlesOnly,
                    child: Text(
                      '${model.warningCount} for Unreal',
                      style: _bold,
                    ),
                  ),
                  for (final row in model.warnings) ...[
                    SizedBox(height: titlesOnly ? 4 : 8),
                    _warningText(
                      row['title']! as String,
                      style: titlesOnly ? null : _bold,
                    ),
                    if (!titlesOnly) _warningText(row['text']! as String),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ModelInspector extends StatelessWidget {
  const ModelInspector(this.model, this.open, {super.key});
  final ModelView model;
  final Future<void> Function() open;
  @override
  Widget build(BuildContext context) {
    final m = model;
    final f = m.facts!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (label, value) in [
          ('Triangles', number(f['triangles'])),
          ('Vertices', number(f['vertices'])),
          ('Size', m.size),
          ('Materials', m.total('materials')),
          (
            'Textures',
            m.count('textures') == 0
                ? 'None'
                : '${m.total('textures')}, ${m.largest}',
          ),
          ('Bones', m.total('bones')),
          ('Clips', m.total('clips')),
        ])
          _Pair(
            label,
            value,
            width: 86,
            restPose: label == 'Size' && f['restPose'] == true,
          ),
        if (m.warnings.isNotEmpty) ModelWarnings(m, titlesOnly: true),
        AwButton(
          quiet: true,
          horizontalPadding: 0,
          onPressed: () => unawaited(open()),
          child: const Text('See all facts', style: awCaption),
        ),
      ],
    );
  }
}

class ModelSheet extends StatefulWidget {
  const ModelSheet(
    this.model,
    this.focus,
    this.retry, {
    super.key,
    required this.failed,
  });
  final bool failed;
  final ModelView model;
  final FocusNode focus;
  final Future<void> Function() retry;
  @override
  State<ModelSheet> createState() => _ModelSheetState();
}

class _ModelSheetState extends State<ModelSheet> {
  final scroll = ScrollController(keepScrollOffset: false);
  final expanded = <String>{};
  ModelView get m => widget.model;
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void move(double delta) {
    if (!scroll.hasClients) return;
    scroll.jumpTo(
      (scroll.offset + delta)
          .clamp(0, scroll.position.maxScrollExtent)
          .toDouble(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AwPalette.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.home): () =>
            move(double.negativeInfinity),
        const SingleActivator(LogicalKeyboardKey.end): () =>
            move(double.infinity),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => move(48),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => move(-48),
      },
      child: Focus(
        focusNode: widget.focus,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => widget.focus.requestFocus(),
          child: Container(
            decoration: BoxDecoration(
              color: p[AwColor.surface],
              border: Border.symmetric(
                horizontal: BorderSide(color: p[AwColor.line]),
              ),
            ),
            child: DefaultTextStyle.merge(
              style: _body,
              child: widget.failed || (m.status != null && m.facts == null)
                  ? Center(
                      child: SingleChildScrollView(
                        controller: scroll,
                        padding: const EdgeInsets.all(24),
                        child: _failure(),
                      ),
                    )
                  : CustomScrollView(
                      controller: scroll,
                      primary: false,
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                          sliver: SliverMainAxisGroup(
                            slivers: [
                              SliverToBoxAdapter(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _Glance(m),
                                    const SizedBox(height: 16),
                                    if (m.status == null)
                                      Text(
                                        m.title,
                                        style: TextStyle(
                                          color: p[AwColor.muted],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (m.facts != null) ..._sections(),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _failure() {
    final cap = m.data?['limit'] as ModelData?;
    final (title, detail) = switch (m.status) {
      _ when widget.failed => (
        'Could not read the model',
        'Try again to read the model from the library.',
      ),
      'timeout' => (
        'Reading took too long',
        'Too many files were waiting, or reading stopped after eight seconds. Try again.',
      ),
      'limit' => (
        'This model is too large to open',
        const {
              'element visits',
              'output bytes',
              'depth',
              'values and keys',
            }.contains(cap!['metric'])
            ? 'Reading would exceed the limit of ${number(cap['maximum'])} ${cap['metric']}. The original is kept.'
            : 'It lists ${number(cap["observed"])} ${cap["metric"]}. AssetWeave opens models with up to ${number(cap["maximum"])}. The original is kept.',
      ),
      'unsupported' => (
        'No 3D view or facts for ${m.format == 'blend' ? 'Blender' : m.label} files',
        'AssetWeave opens GLB models only. The original is kept byte for byte. Save it to open it in another program.',
      ),
      _ => (
        "This model can't be read",
        "Part of its data is damaged or doesn't follow the GLB format, so AssetWeave doesn't open it in 3D. The original is kept exactly as captured.",
      ),
    };
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 430),
        decoration: BoxDecoration(
          color: AwPalette.of(context)[AwColor.raised],
          borderRadius: BorderRadius.circular(7),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(liveRegion: true, child: Text(title, style: _bold)),
            const SizedBox(height: 6),
            Text(detail),
            if (widget.failed || m.status == 'timeout') ...[
              const SizedBox(height: 8),
              AwButton(
                onPressed: () => unawaited(widget.retry()),
                child: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _sections() {
    final f = m.facts!;
    final names = f['names']! as ModelData;
    final extensions = m.rows('extensions');
    final groups = (names['lodGroups'] as List?) ?? const [];
    final meshes = m.rows('meshes');
    final typos = {
      for (final row in m.warnings)
        if (row['kind'] == 'collision' || row['kind'] == 'lod')
          ...(row['examples']! as List),
    };
    final missed = meshes.map((r) => r['name']).where(typos.contains).toSet();
    final morphs = [
      for (final row in meshes)
        if ((row['morphTargets']! as int) > 0) row['name'],
    ];
    return [
      if (m.warnings.isNotEmpty) SliverToBoxAdapter(child: ModelWarnings(m)),
      if (meshes.isNotEmpty)
        _section(
          'Meshes',
          [
            if (!m.godot &&
                (names['collision']! as List).isNotEmpty &&
                (names['lods']! as List).isNotEmpty)
              _note(
                'The total and the 3D view use LOD 0 and leave out collision.',
              ),
            if (!m.godot && missed.isNotEmpty)
              _note(
                "The total includes ${missed.join(' and ')} because their names don't match the LOD or collision patterns.",
              ),
          ],
          '${meshes.length}',
          _list(
            'meshes',
            (row) => _twoLines(
              row['name'],
              quantity(row['triangles'], 'triangles'),
              row['role'] ?? '',
              quantity(row['vertices'], 'vertices'),
            ),
          ),
        ),
      if (m.count('bones') > 0 || m.count('morphTargets') > 0)
        _section('Rig', [
          _pairs([
            _Pair('Bones', m.total('bones')),
            _Pair(
              'Bone influences',
              m.count('skins') == 0
                  ? 'None'
                  : f['maxInfluences'] == null
                  ? 'Not checked'
                  : 'Up to ${f['maxInfluences']} per vertex${f['verticesOverFour'] == 0 ? '' : ', ${number(f['verticesOverFour'])} vertices over 4'}',
            ),
            _Pair('Skins', number(f['skins'])),
            _Pair(
              'Morph targets',
              '${m.total('morphTargets')}${morphs.isEmpty ? '' : ', on ${morphs.join(', ')}'}',
            ),
          ]),
          if (f['restPose'] == true)
            _note(
              'The size above describes the rest pose. A clip can move the model outside it.',
            ),
        ]),
      if (m.count('clips') > 0)
        _section(
          'Clips',
          const [],
          '${m.count('clips')}',
          _list(
            'clips',
            (row) => Row(
              children: [
                Expanded(child: _cell(row['name'])),
                _right(
                  row['seconds'] == null
                      ? 'Not checked'
                      : '${(row['seconds']! as num).toStringAsFixed(2)} s',
                  96,
                ),
              ],
            ),
          ),
        ),
      _section(
        'Textures',
        const [],
        '${m.count('textures')}, largest first',
        _list(
          'textures',
          (row) => _twoLines(
            row['name'],
            row['width'] == null
                ? 'Not checked'
                : '${row['width']} × ${row['height']}',
            (row['slots']! as List).join(', '),
            '',
          ),
        ),
      ),
      _section('Materials', [
        Text(
          m.count('materials') == 0
              ? 'None'
              : (f['materials']! as List).join(', '),
        ),
      ], '${m.count('materials')}'),
      _section(m.godot ? 'Names' : 'Names Unreal reads', [
        _pairs([
          for (final (key, label) in [
            ('collision', 'Collision'),
            ('sockets', 'Sockets'),
            ('lods', 'LODs'),
          ])
            _Pair(
              label,
              key == 'lods' && !m.godot && groups.isNotEmpty
                  ? groups
                        .map((g) => '${g['base']}: ${g['levels']} levels')
                        .join(', ')
                  : (names[key]! as List).isEmpty
                  ? 'None'
                  : (names[key]! as List).join(', '),
              named: true,
            ),
        ]),
      ]),
      _section('Extensions', [
        if (extensions.isEmpty) _note('None used, none required'),
        for (final ext in extensions)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(ext['name']! as String, style: awMono),
                    ),
                    _cell(
                      ext['required'] == true ? 'Required' : 'Used',
                      muted: true,
                    ),
                  ],
                ),
                if (!m.godot)
                  DefaultTextStyle.merge(
                    style: awCaption,
                    child: unrealModelExtensions.contains(ext['name'])
                        ? _cell('Listed by Unreal 5.9', muted: true)
                        : isOptionalAnisotropy(ext)
                        ? _cell('Read by Unreal 5.9', muted: true)
                        : Text(
                            ext['required'] == true
                                ? 'Unreal 5.9 may refuse it'
                                : 'Unreal 5.9 may ignore it',
                            style: TextStyle(
                              color: AwPalette.of(
                                context,
                              )[AwColor.undecidedInk],
                            ),
                          ),
                  ),
              ],
            ),
          ),
      ], extensions.isEmpty ? '' : '${extensions.length}'),
    ];
  }

  Widget _twoLines(Object? name, String value, Object detail, String second) =>
      Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Expanded(child: _cell(name)),
              const SizedBox(width: 12),
              _cell(value),
            ],
          ),
          DefaultTextStyle.merge(
            style: awCaption.copyWith(
              color: AwPalette.of(context)[AwColor.muted],
            ),
            child: Row(
              children: [
                Expanded(child: _cell(detail)),
                _cell(second),
              ],
            ),
          ),
        ],
      );

  Widget _cell(Object? value, {bool muted = false}) => Text(
    '$value',
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: muted
        ? TextStyle(color: AwPalette.of(context)[AwColor.muted])
        : null,
  );
  Widget _right(String value, double width) => SizedBox(
    width: width,
    child: Align(alignment: Alignment.centerRight, child: _cell(value)),
  );
  Widget _note(String text) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      text,
      style: awCaption.copyWith(color: AwPalette.of(context)[AwColor.muted]),
    ),
  );
  Widget _pairs(List<Widget> pairs) => Column(children: pairs);

  Widget _section(
    String name,
    List<Widget> children, [
    String count = '',
    List<Widget> rows = const [],
  ]) => SliverMainAxisGroup(
    slivers: [
      SliverToBoxAdapter(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.only(top: 12),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: AwPalette.of(context)[AwColor.line]),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(flex: 2, child: Text(name, style: _heading)),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      count,
                      style: awCaption.copyWith(
                        color: AwPalette.of(context)[AwColor.muted],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
            ],
          ),
        ),
      ),
      ...rows,
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          ),
        ),
      ),
    ],
  );
  List<Widget> _list(String key, Widget Function(ModelData) row) {
    final items = m.rows(key);
    if (items.isEmpty) {
      return [const SliverToBoxAdapter(child: Text('None'))];
    }
    final open = expanded.contains(key);
    final visible = open || items.length <= 8 ? items.length : 8;
    return [
      SliverFixedExtentList.builder(
        itemExtent: key == 'clips' ? 24 : 42,
        itemCount: visible,
        itemBuilder: (context, index) => row(items[index]),
      ),
      if (items.length > 8)
        SliverToBoxAdapter(
          child: Align(
            alignment: Alignment.centerLeft,
            child: AwButton(
              quiet: true,
              horizontalPadding: 0,
              onPressed: () => setState(() {
                if (open) {
                  expanded.remove(key);
                } else {
                  expanded.add(key);
                }
              }),
              child: Text(
                open ? 'Show fewer' : 'Show all ${items.length} $key',
                style: awCaption,
              ),
            ),
          ),
        ),
    ];
  }
}

class _Pair extends StatelessWidget {
  const _Pair(
    this.label,
    this.value, {
    this.width = 132,
    this.named = false,
    this.restPose = false,
  });
  final bool named, restPose;
  final String label, value;
  final double width;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: width,
          child: Text(
            label,
            style: _body.copyWith(color: AwPalette.of(context)[AwColor.muted]),
          ),
        ),
        Expanded(
          child: restPose
              ? Text.rich(
                  TextSpan(
                    text: value,
                    children: [
                      TextSpan(
                        text: '\nIn the rest pose',
                        style: awCaption.copyWith(
                          color: AwPalette.of(context)[AwColor.muted],
                        ),
                      ),
                    ],
                  ),
                  style: _body,
                )
              : Text(
                  value,
                  style: named && value != 'None' ? _nameStyle : _body,
                ),
        ),
      ],
    ),
  );
}

class _Glance extends StatelessWidget {
  const _Glance(this.m);
  final ModelView m;
  @override
  Widget build(BuildContext context) {
    final p = AwPalette.of(context);
    final f = m.facts;
    final durations = f == null
        ? const <num>[]
        : m.rows('clips').map((r) => r['seconds']).whereType<num>();
    final longest = durations.isEmpty || durations.length != m.count('clips')
        ? null
        : durations.reduce((a, b) => a > b ? a : b);
    final caption = awCaption.copyWith(color: p[AwColor.muted]);
    final heading = _heading.copyWith(fontSize: 15, height: 20 / 15);
    Widget fact(String label, String? value, [String? detail, int flex = 10]) =>
        Expanded(
          flex: flex,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: caption),
              Text(
                value ?? '–',
                style: value == 'None'
                    ? heading.copyWith(
                        fontWeight: FontWeight.normal,
                        color: p[AwColor.subtle],
                      )
                    : value == null
                    ? heading.copyWith(color: p[AwColor.disabledInk])
                    : heading,
              ),
              if (detail != null || f == null)
                Text(detail ?? '', style: caption),
            ],
          ),
        );
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            fact(
              'Triangles',
              f == null ? null : number(f['triangles']),
              f == null ? null : quantity(f['vertices'], 'vertices'),
            ),
            const SizedBox(width: 16),
            fact(
              f?['restPose'] == true ? 'Size in the rest pose' : 'Size',
              f == null ? null : m.size,
              f == null || f['sizeMetres'] == null
                  ? null
                  : 'width × depth × height',
              14,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            fact('Materials', f == null ? null : m.total('materials')),
            const SizedBox(width: 16),
            fact(
              'Textures',
              f == null ? null : m.total('textures'),
              f == null || m.count('textures') == 0 ? null : m.largest,
              14,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            fact(
              'Bones',
              f == null ? null : m.total('bones'),
              f == null || m.count('bones') == 0
                  ? null
                  : m.count('morphTargets') == 0
                  ? 'No morph targets'
                  : quantity(f['morphTargets'], 'morph targets'),
            ),
            const SizedBox(width: 16),
            fact(
              'Clips',
              f == null ? null : m.total('clips'),
              longest == null
                  ? null
                  : 'longest ${longest.toStringAsFixed(2)} s',
              14,
            ),
          ],
        ),
      ],
    );
  }
}
