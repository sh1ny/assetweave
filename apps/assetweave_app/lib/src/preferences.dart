import 'dart:convert';
import 'dart:io';

import 'setup_draft.dart';

enum ThemeChoice { system, light, dark }

enum StageBackdrop {
  darkChecker('Dark checker'),
  lightChecker('Light checker'),
  black('Black'),
  midGrey('Mid grey'),
  white('White');

  const StageBackdrop(this.label);
  final String label;
}

final class LibraryPreferences {
  LibraryPreferences._(this._file, this._values);

  static Future<LibraryPreferences> read(String library) async {
    final file = File.fromUri(
      Directory(library).absolute.uri.resolve('settings.json'),
    );
    Map<String, Object?> values = {};
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, Object?>) {
        throw const FormatException('Library settings must be an object.');
      }
      if (decoded.containsKey('setup')) SetupDraft.decode(decoded['setup']);
      values = decoded;
    } on FileSystemException catch (error) {
      if (error.osError?.errorCode != 2 ||
          await FileSystemEntity.type(file.path, followLinks: false) !=
              FileSystemEntityType.notFound) {
        rethrow;
      }
    }
    return LibraryPreferences._(file, values);
  }

  final File _file;
  final Map<String, Object?> _values;
  Future<void> _pending = Future<void>.value();
  Future<void> get saved => _pending;

  SetupDraft? get setup =>
      _values.containsKey('setup') ? SetupDraft.decode(_values['setup']) : null;

  Future<void> saveSetup(SetupDraft draft) =>
      _update({'setup': draft.toJson()});

  Future<void> completeSetup() => _update({
    'setup': {'v': 1, 'complete': true},
  });

  ThemeChoice get theme =>
      _choice(_values['theme'], ThemeChoice.values) ?? ThemeChoice.system;
  StageBackdrop? get backdrop =>
      _choice(_values['stageBackdrop'], StageBackdrop.values);

  static T? _choice<T extends Enum>(Object? value, List<T> choices) {
    for (final choice in choices) {
      if (choice.name == value) return choice;
    }
    return null;
  }

  Future<void> save(ThemeChoice? theme, StageBackdrop? backdrop) => _update({
    if (theme != null) 'theme': theme.name,
    if (backdrop != null) 'stageBackdrop': backdrop.name,
  });

  Future<void> _update(Map<String, Object?> changes) {
    final writing = _pending.then((_) => _replace(changes));
    _pending = writing.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return writing;
  }

  Future<void> _replace(Map<String, Object?> changes) async {
    if (changes.entries.every((entry) => _values[entry.key] == entry.value)) {
      return;
    }
    final next = {..._values, ...changes};
    final temporary = await _file.parent.createTemp('.settings-');
    try {
      final file = File.fromUri(temporary.uri.resolve('settings.json'));
      await file.writeAsString(jsonEncode(next), flush: true);
      await file.rename(_file.path);
      _values.addAll(next);
    } finally {
      await temporary.delete(recursive: true);
    }
  }
}
