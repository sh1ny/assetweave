import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:unorm_dart/unorm_dart.dart' as unicode;

import '../content/content_manifest.dart';
import '../errors.dart';
import '../media/media_png.dart' show pngSignature;

const unsafeExportTarget =
    'Choose a plain relative path inside the export root.';
final _unsafeComponent = RegExp(
  r'[<>:"|?*\x00-\x1f\x7f-\x9f]|[ .]$|^(?:CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³]) *(?:\.|$)',
  caseSensitive: false,
);
final _notAsciiSlug = RegExp('[^a-z0-9]+');
final _trimSlug = RegExp(r'^_|_$');
const _opaqueExtensions = {
  'bmp',
  'jpeg',
  'jpg',
  'tga',
  'webp',
  'glb',
  'gltf',
  'fbx',
  'blend',
  'obj',
  'dae',
  'stl',
  'ply',
};

String validateExportRelative(String raw, {bool internal = false}) {
  final path = raw.replaceAll(r'\', '/');
  final parts = path.split('/');
  if (path.length > 32760 ||
      parts.any((part) {
        if (part.isEmpty ||
            part == '.' ||
            part == '..' ||
            _unsafeComponent.hasMatch(part)) {
          return true;
        }
        if (internal) return false;
        final lower = part.toLowerCase();
        return lower == '.godot' ||
            lower.endsWith('.aw-bak') ||
            lower.endsWith('.aw-tmp') ||
            lower.endsWith('.import');
      })) {
    throw AssetWeaveError.invalidField('relativePath', unsafeExportTarget);
  }
  return path;
}

String exportSlug(String name, String fallback) {
  final slug = unicode
      .nfkc(name)
      .toLowerCase()
      .replaceAll(_notAsciiSlug, '_')
      .replaceAll(_trimSlug, '');
  if (slug.isEmpty) return fallback;
  return _unsafeComponent.hasMatch(slug) ? '_$slug' : slug;
}

String memberExtension(ContentMember member, List<int> prefix) {
  bool starts(List<int> signature) {
    if (prefix.length < signature.length) return false;
    for (var index = 0; index < signature.length; index++) {
      if (prefix[index] != signature[index]) return false;
    }
    return true;
  }

  if (starts(pngSignature)) return 'png';
  if (starts(const [71, 73, 70, 56, 55, 97]) ||
      starts(const [71, 73, 70, 56, 57, 97])) {
    return 'gif';
  }
  final ext = p.extension(member.sourceName).toLowerCase();
  return ext.length > 1 && _opaqueExtensions.contains(ext.substring(1))
      ? ext.substring(1)
      : 'bin';
}

String sequencePath(String relativeTarget) =>
    p.posix.withoutExtension(relativeTarget);
String targetPath(String stem, String extension, {required bool sequence}) =>
    sequence ? stem : '$stem.$extension';

final class ExportFile {
  const ExportFile(this.path, this.sha256, this.byteCount);
  final String path;
  final String sha256;
  final int byteCount;

  factory ExportFile.fromJson(Object? value) {
    final document = value as Map<String, Object?>;
    return ExportFile(
      document['path']! as String,
      document['sha256']! as String,
      document['byteCount']! as int,
    );
  }

  Map<String, Object?> toJson() => {
    'path': path,
    'sha256': sha256,
    'byteCount': byteCount,
  };
}

typedef ExportTargetShape = ({String extension, bool sequence});

final class ExportPlan {
  const ExportPlan({
    required this.target,
    required this.extension,
    required this.sequence,
    required this.files,
    required this.defaultNames,
    this.targetClaim,
    this.requestedTarget,
  });

  /// Effective path relative to the game folder, absent when cleared.
  final String? target;
  final String? requestedTarget;
  final String extension;
  final bool sequence;
  ExportTargetShape get shape => (extension: extension, sequence: sequence);
  final List<ExportFile> files;

  /// Used to compare a failure before a default is resolved and saved.
  final (String, String)? defaultNames;

  /// For sequences, keep the target and its derived folder reserved.
  final String? targetClaim;
  String get key => jsonEncode([
    target,
    extension,
    sequence ? 1 : 0,
    defaultNames?.$1,
    defaultNames?.$2,
    requestedTarget,
  ]);
}

String exportTemp(String path, String intent) => '$path.$intent.aw-tmp';
String exportBackupFolder(String path, String intent) => '$path.$intent.aw-bak';
String displacedBackup(String folder) => '$folder/displaced.aw-bak';
String restoreBackup(String folder) => '$folder/restore.aw-bak';

typedef ObservedFile = ({String identity, String? sha256, int byteCount});

bool matchesStamp(ObservedFile? stamp, ExportFile file) =>
    stamp != null &&
    stamp.byteCount == file.byteCount &&
    stamp.sha256 == file.sha256;
