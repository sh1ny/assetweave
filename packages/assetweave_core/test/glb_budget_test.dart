import 'dart:io';

import 'package:assetweave_core/src/media/glb.dart';
import 'package:test/test.dart';

import 'fixtures/display_models.dart';
import 'fixtures/glb.dart';

// Independent estimates for these authored-normal fixtures, before any
// renderer is linked. The display reader must also check unselected data.
({int pixels, int visits, int expanded, int vertices, int indices, num side})
measure(String name, ModelFixture model) {
  final bytes = model.build();
  final result = inspectGlb(bytes);
  expect(result['status'], 'ready', reason: '$name: $result');
  final facts = result['facts']! as Json;
  final textures = (facts['textures']! as List<Object?>).cast<Json>();
  final pixels = textures.fold<int>(
    0,
    (n, t) => n + (t['width']! as int) * (t['height']! as int),
  );
  final vertices = facts['vertices']! as int;
  final indices = (facts['triangles']! as int) * 3;
  final clips = (facts['clips']! as List<Object?>).length;
  final bones = facts['bones']! as int;
  final meshes = (facts['meshes']! as List<Object?>).cast<Json>();
  final size = (facts['sizeMetres']! as Json).values.cast<num>();
  final side = size.reduce((a, b) => a > b ? a : b);
  // All channels overlap: two keys, seven cubic interiors and one step
  // discontinuity per clip, plus the single initial pose.
  final visits =
      model.accessors.fold<int>(0, (n, a) => n + (a['count']! as int)) +
      (1 + clips * 10) * bones * meshes.length;
  final morph = meshes.fold<int>(
    0,
    (n, m) => n + (m['vertices']! as int) * (m['morphTargets']! as int) * 12,
  );
  // Four bytes per index, two more indices per edge. Charge both vertex
  // layouts for the skin and each channel's time and translation values.
  final copies = bones == 0 ? 1 : 2;
  final expanded =
      vertices * (bones == 0 ? 72 : 176) +
      copies * (indices * 12 + morph) +
      clips * 32 * (4 * 4 + 8 * 12);
  stdout.writeln(
    'GLB budget $name: file=${bytes.length} vertices=$vertices indices=$indices draws=${meshes.length} bones=$bones clips=$clips visits=$visits numericBytes=$expanded decodes=${textures.length} pixels=$pixels baseRGBA=${4 * pixels} longest=$side',
  );
  return (
    pixels: pixels,
    visits: visits,
    expanded: expanded,
    vertices: vertices,
    indices: indices,
    side: side,
  );
}

void main() {
  test('Large files: Admit ten 4K textures', () {
    final model = propModel();
    addPictures(model, List.filled(10, 4096));
    final display = checkModelDisplay(model.build());
    expect(display.reason, isNull);
    expect(display.textureImages, List.generate(10, (i) => i));
  });

  test('Large files: Refuse before graphics allocation', () {
    for (final sizes in [
      [...List.filled(10, 4096), 1],
      [4097, 1, 1, 1],
    ]) {
      final model = propModel();
      addPictures(model, sizes);
      final bytes = model.build();
      expect(inspectGlb(bytes)['status'], 'ready');
      expect(checkModelDisplay(bytes).reason, ModelRefusal.limit);
    }
  });

  test('Large files: Refuse repeated encoded pictures', () {
    final model = propModel();
    final index = model.view(testPng(1, 1, padding: 1 << 20));
    model.fields['images'] = [
      {'bufferView': index, 'mimeType': 'image/png'},
    ];
    final textures = List.generate(127, (_) => {'source': 0});
    model.fields['textures'] = textures;
    expect(checkModelDisplay(model.build()).reason, isNull);
    textures.add({'source': 0});
    final bytes = model.build();
    expect(inspectGlb(bytes)['status'], 'ready');
    expect(checkModelDisplay(bytes).reason, ModelRefusal.limit);
    textures.removeLast();
    model.fields['images'] = [
      for (var i = 0; i < 2; i++)
        {'bufferView': index, 'mimeType': 'image/png'},
    ];
    expect(checkModelDisplay(model.build()).reason, ModelRefusal.limit);
  });

  test('guard_v5 fits with four skinned draws and shared ORM slots', () {
    final guard = guardModel();
    final counts = measure('guard_v5', guard);
    expect(counts.pixels, 3737 * 16384);
    expect(counts.pixels, lessThanOrEqualTo(64 << 20));
    expect(counts.vertices, 24906);
    expect(counts.indices, 38214 * 3);
    expect(counts.visits, lessThanOrEqualTo(8388608));
    expect(counts.expanded, lessThanOrEqualTo(128 << 20));
    (guard.fields['textures']! as List<Object?>).add({'source': 0});
    expect(
      measure('repeat decode', guard).pixels,
      counts.pixels + (4096 * 4096),
    );
    expect(counts.pixels + (4096 * 4096), greaterThan(64 << 20));
  });
  test('crate_v4, zero extent and near-limit geometry have distinct costs', () {
    final prop = measure('crate_v4', propModel());
    expect(prop.pixels, 3 * 2048 * 2048 + 512 * 512);
    expect(prop.side, 1);
    expect(measure('zero extent', propModel(flat: true)).side, 0);
    final dense = measure(
      'near limit',
      propModel(vertices: 512000, triangles: 500000),
    );
    expect(dense.vertices, 512000);
    expect(dense.indices, 1500000);
    expect(dense.visits, lessThanOrEqualTo(8388608));
    expect(dense.expanded, lessThanOrEqualTo(128 << 20));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
