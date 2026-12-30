part of 'glb.dart';

// ImporterSupportedExtensions, Unreal 5.9.0 CL 61469031. See design-note.md
// for the source locations and the distinction between listing and use.
const unrealModelExtensions = {
  'KHR_lights',
  'KHR_lights_punctual',
  'EXT_lights_ies',
  'KHR_mesh_quantization',
  'KHR_draco_mesh_compression',
  'KHR_texture_transform',
  'MSFT_packing_occlusionRoughnessMetallic',
  'MSFT_packing_normalRoughnessMetallic',
  'KHR_materials_variants',
  'KHR_materials_unlit',
  'KHR_materials_ior',
  'KHR_materials_clearcoat',
  'KHR_materials_transmission',
  'KHR_materials_sheen',
  'KHR_materials_specular',
  'KHR_materials_pbrSpecularGlossiness',
  'KHR_materials_emissive_strength',
  'KHR_materials_iridescence',
  'KHR_materials_volume',
};

// Unreal 5.9.0 reads optional anisotropy outside its required-extension list:
// ExtensionsHandler.cpp:468-477 and InterchangeGLTFMaterial.cpp:661-683.
bool isOptionalAnisotropy(Map<String, Object?> declaration) =>
    declaration['name'] == 'KHR_materials_anisotropy' &&
    declaration['required'] == false;

final _suffixLod = RegExp(r'^(.+)_LOD([0-9]+)$');

final class _Warnings {
  final _groups = <String, List<String>>{};
  void add(String kind, String name) => (_groups[kind] ??= []).add(name);

  void checkName(String name) {
    if (name.startsWith('UXC_') && name.length > 4) add('collision', name);
    if (name.startsWith('SOCKT_') && name.length > 6) add('socket', name);
    if (_suffixLod.hasMatch(name)) add('lod', name);
  }

  List<_Json> finish(_Json facts) {
    for (final item in facts['extensions']! as List<_Json>) {
      final name = item['name']! as String;
      if (!unrealModelExtensions.contains(name) &&
          !isOptionalAnisotropy(item)) {
        add(item['required'] == true ? 'required' : 'used', name);
      }
    }
    if (facts['maxInfluences'] == null) _groups.remove('influences');
    return [
      if (_groups.containsKey('required')) _row('required', facts),
      for (final kind in _groups.keys)
        if (kind != 'required') _row(kind, facts),
    ];
  }

  _Json _row(String kind, _Json facts) {
    final items = _groups[kind]!;
    final examples = items.take(3).toList();
    final remaining = items.length - examples.length;
    final name = examples.first;
    final names = remaining > 0
        ? '${examples.join(', ')} and $remaining more'
        : examples.length == 1
        ? name
        : '${examples.take(examples.length - 1).join(', ')} and ${examples.last}';
    final count = facts['verticesOverFour'];
    final (title, message) = switch (kind) {
      'required' => (
        'Requires $names',
        items.length == 1 && name == 'EXT_texture_webp'
            ? 'Unreal 5.9 may refuse this file because it requires EXT_texture_webp. Export the textures as PNG or JPEG.'
            : 'Unreal 5.9 may refuse this file. Export without the required extension.',
      ),
      'used' => (
        'Uses $names',
        items.every((item) => item.startsWith('KHR_materials_'))
            ? 'Unreal 5.9 may ignore this extension, so the material can look different there.'
            : 'Unreal 5.9 may ignore this extension. Check the result after import.',
      ),
      'influences' => (
        '${count == 1 ? '1 vertex uses' : '$count vertices use'} more than 4 bones',
        'Up to ${facts['maxInfluences']} bones move one vertex in $names. Unreal 5.9 may read only the first 4 influences.',
      ),
      'collision' => (
        'Collision name looks misspelt',
        '$names may import as a visible mesh. Did you mean UCX_${name.substring(4)}?',
      ),
      'socket' => (
        'Socket name looks misspelt',
        '$names may not become a socket. Did you mean SOCKET_${name.substring(6)}?',
      ),
      'lod' => (
        'LOD name looks misspelt',
        _lodText(names, _suffixLod.firstMatch(name)!),
      ),
      _ => throw _invalid,
    };
    return {
      'kind': kind,
      'title': title,
      'text': message,
      'examples': examples,
      'remaining': remaining,
    };
  }

  String _lodText(String names, RegExpMatch match) =>
      '$names may import as a separate mesh. Try LOD${match[2]}_${match[1]} with another level under the same parent.';
}
