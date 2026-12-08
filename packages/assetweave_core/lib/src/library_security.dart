import 'dart:io';

import 'package:path/path.dart' as p;

import 'errors.dart';
import 'windows_library_probe.dart';

/// The directory that passed the location check and any advisory diagnostic.
final class LibraryLocation {
  const LibraryLocation._(this.path, [this.warning]);

  final String path;
  final String? warning;
}

enum LibraryLocationRule {
  fixedDrive,
  driveRoot,
  directory,
  parent,
  installDirectory,
  syncRoots,
}

enum LibraryRuleState { passed, incomplete, failed }

typedef LibraryLocationAssessment = ({
  LibraryLocation? location,
  AssetWeaveError? error,
  Map<LibraryLocationRule, LibraryRuleState> checks,
});

final class _LocationChecks {
  final states = <LibraryLocationRule, LibraryRuleState>{};
  LibraryLocationRule active = LibraryLocationRule.fixedDrive;

  void pass() => states[active] = LibraryRuleState.passed;
}

abstract final class LibrarySecurity {
  static LibraryLocation check(String path) => Platform.isWindows
      ? checkWindows(
          path,
          probe: const Win32LocationProbe(),
          executable: Platform.resolvedExecutable,
          environment: Platform.environment,
        )
      : LibraryLocation._(path);

  static LibraryLocation checkWindows(
    String path, {
    required WindowsLocationProbe probe,
    required String executable,
    required Map<String, String> environment,
  }) => _checkWindows(
    path,
    probe: probe,
    executable: executable,
    environment: environment,
  );

  static LibraryLocationAssessment inspectWindows(
    String path, {
    required WindowsLocationProbe probe,
    required String executable,
    required Map<String, String> environment,
  }) {
    final checks = _LocationChecks();
    try {
      final location = _checkWindows(
        path,
        probe: probe,
        executable: executable,
        environment: environment,
        checks: checks,
      );
      return (
        location: location,
        error: null,
        checks: Map.unmodifiable(checks.states),
      );
    } on AssetWeaveError catch (error) {
      checks.states[checks.active] = LibraryRuleState.failed;
      return (
        location: null,
        error: error,
        checks: Map.unmodifiable(checks.states),
      );
    }
  }

  static LibraryLocation _checkWindows(
    String path, {
    required WindowsLocationProbe probe,
    required String executable,
    required Map<String, String> environment,
    _LocationChecks? checks,
  }) {
    // Reject other namespaces before normalizing or asking Windows about them.
    if (!_driveAbsolute.hasMatch(path)) throw _fixedDrive;
    final requested = p.windows.normalize(path);
    checks?.active = LibraryLocationRule.directory;
    if (_invalidComponents.hasMatch(requested.substring(3))) {
      throw const AssetWeaveError.unavailable(
        'The library folder path is invalid.',
      );
    }
    checks?.active = LibraryLocationRule.driveRoot;
    if (requested.length == 3) throw _driveRoot;
    final requestedDrive = p.windows.rootPrefix(requested);
    checks?.active = LibraryLocationRule.fixedDrive;
    if (!probe.isFixed(requestedDrive)) throw _fixedDrive;

    // ADR-010: resolving the requested leaf first would hide a junction.
    checks?.active = LibraryLocationRule.directory;
    try {
      if (probe.isReparsePoint(requested)) throw _reparseRoot;
    } on FileSystemException {
      throw _unresolved;
    }

    checks?.active = LibraryLocationRule.parent;
    final String? parent;
    try {
      parent = probe.resolveDirectory(p.windows.dirname(requested));
    } on FileSystemException {
      throw _unavailableParent;
    }
    if (parent == null) throw _unavailableParent;
    final canonicalParent = _localPath(parent);
    checks?.pass();
    checks?.active = LibraryLocationRule.fixedDrive;
    final canonicalDrive = p.windows.rootPrefix(canonicalParent);
    if (!p.windows.equals(requestedDrive, canonicalDrive) &&
        !probe.isFixed(canonicalDrive)) {
      throw _fixedDrive;
    }
    final withCanonicalParent = p.windows.join(
      canonicalParent,
      p.windows.basename(requested),
    );
    checks?.active = LibraryLocationRule.directory;
    final String? existing;
    try {
      existing = probe.resolveDirectory(withCanonicalParent);
    } on LocationIsFile {
      throw _fileTarget;
    } on FileSystemException {
      throw _unresolved;
    }
    final canonical = existing == null
        ? withCanonicalParent
        : _localPath(existing);
    checks?.pass();
    checks?.active = LibraryLocationRule.fixedDrive;
    final volume = probe.volumeRoot(
      existing == null ? canonicalParent : canonical,
    );
    if (volume == null) throw _unresolved;
    if (_isUnc(volume) || !probe.isFixed(volume)) throw _fixedDrive;
    checks?.pass();
    checks?.active = LibraryLocationRule.driveRoot;
    if (sameWindowsDirectory(_localPath(volume), canonical)) throw _driveRoot;
    checks?.pass();
    checks?.active = LibraryLocationRule.installDirectory;

    bool containsLibrary(String root) =>
        windowsDirectoryContains(root, requested) ||
        (canonical != requested && windowsDirectoryContains(root, canonical));

    // Only the two shipped executables define an install location; the Dart
    // SDK and Flutter test runner do not.
    final name = p.windows.basename(executable).toLowerCase();
    if (name == 'assetweave.exe' || name == 'assetweave-mcp.exe') {
      var install = p.windows.dirname(executable);
      if (name == 'assetweave-mcp.exe' &&
          p.windows.basename(install).toLowerCase() == 'bin' &&
          p.windows.basename(p.windows.dirname(install)).toLowerCase() ==
              'mcp') {
        install = p.windows.dirname(p.windows.dirname(install));
      }
      install = p.windows.normalize(_stripDrivePrefix(install));
      if (containsLibrary(install)) throw _installFolder;
      if (_isFixedRoot(install, probe)) {
        final String? resolved;
        try {
          resolved = probe.resolveDirectory(install);
        } on FileSystemException {
          throw _unresolved;
        }
        if (resolved != null &&
            !_isUnc(resolved) &&
            containsLibrary(_localPath(resolved))) {
          throw _installFolder;
        }
      }
    }
    checks?.pass();
    checks?.active = LibraryLocationRule.syncRoots;

    var complete = true;
    void checkSyncRoot(String value) {
      final path = _stripDrivePrefix(value);
      if (!_driveAbsolute.hasMatch(path) && !_isUnc(path)) {
        complete = false;
        return;
      }
      final root = p.windows.normalize(path);
      if (containsLibrary(root)) throw _syncedFolder;
      if (!_isFixedRoot(root, probe)) return;
      final String? resolved;
      try {
        resolved = probe.resolveDirectory(root);
      } on FileSystemException {
        complete = false;
        return;
      }
      if (resolved == null || _isUnc(resolved)) return;
      final local = _stripDrivePrefix(resolved);
      if (!_driveAbsolute.hasMatch(local)) {
        complete = false;
      } else if (containsLibrary(p.windows.normalize(local))) {
        throw _syncedFolder;
      }
    }

    for (final variable in _oneDriveVariables) {
      final root = environment[variable];
      if (root != null && root.isNotEmpty) checkSyncRoot(root);
    }
    final registryComplete = probe.visitSyncRoots(checkSyncRoot);
    final syncCheckComplete = complete && registryComplete;
    checks?.states[LibraryLocationRule.syncRoots] = syncCheckComplete
        ? LibraryRuleState.passed
        : LibraryRuleState.incomplete;
    return LibraryLocation._(
      canonical,
      syncCheckComplete ? null : _syncWarning,
    );
  }

  static void checkContentRoots(String path) {
    if (!Platform.isWindows) return;
    try {
      if (!windowsContentDirectoryExists(path)) return;
      for (final root in ['staging', 'artwork']) {
        windowsContentDirectoryExists(p.join(path, root));
      }
    } on FileSystemException {
      throw const AssetWeaveError.unavailable(
        'A library content folder is unsafe or unreadable.',
      );
    }
  }
}

final _driveAbsolute = RegExp(r'^[A-Za-z]:[\\/]');
final _invalidComponents = RegExp(
  r'[<>:"|?*\x00-\x1f]|[ .](?:\\|$)|'
  r'(?:^|\\)(?:CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³]) *(?:[.\\]|$)',
  caseSensitive: false,
);

bool _isUnc(String path) =>
    _extendedUnc.hasMatch(path) ||
    (path.startsWith(r'\\') &&
        !path.startsWith(r'\\?\') &&
        !path.startsWith(r'\\.\'));

final _extendedUnc = RegExp(r'^\\\\\?\\UNC\\', caseSensitive: false);

String _stripDrivePrefix(String path) =>
    path.startsWith(r'\\?\') && _driveAbsolute.hasMatch(path.substring(4))
    ? path.substring(4)
    : path;

String _localPath(String resolved) {
  final path = _stripDrivePrefix(resolved);
  if (!_driveAbsolute.hasMatch(path)) {
    if (_isUnc(resolved)) throw _fixedDrive;
    throw _unresolved;
  }
  return p.windows.normalize(path);
}

bool _isFixedRoot(String root, WindowsLocationProbe probe) =>
    _driveAbsolute.hasMatch(root) && probe.isFixed(p.windows.rootPrefix(root));

const _oneDriveVariables = [
  'OneDrive',
  'OneDriveConsumer',
  'OneDriveCommercial',
];
const _syncWarning = 'AssetWeave could not check all synced folders.';
const _driveRoot = AssetWeaveError.unavailable(
  'A drive root cannot be used as the library folder.',
);
const _reparseRoot = AssetWeaveError.unavailable(
  'The library folder must not be a reparse point.',
);
const _fixedDrive = AssetWeaveError.unavailable(
  'Choose a library folder on a fixed local drive.',
);
const _unavailableParent = AssetWeaveError.unavailable(
  'The library folder must have an existing, readable parent.',
);
const _fileTarget = AssetWeaveError.unavailable(
  'The library folder path points to a file.',
);
const _unresolved = AssetWeaveError.unavailable(
  'The library folder could not be resolved to a local drive path.',
);
const _installFolder = AssetWeaveError.unavailable(
  'Choose a library folder outside the AssetWeave install folder.',
);
const _syncedFolder = AssetWeaveError.unavailable(
  'Choose a library folder outside OneDrive and other synced folders.',
);
