import 'dart:convert';
import 'dart:io';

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
    if (await file.exists()) {
      try {
        if (jsonDecode(await file.readAsString())
            case final Map<String, Object?> data) {
          values = data;
        }
      } on FormatException {
        // A malformed file has no preferences to restore.
      }
    }
    return LibraryPreferences._(file, values);
  }

  final File _file;
  final Map<String, Object?> _values;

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

  Future<void> save(ThemeChoice? theme, StageBackdrop? backdrop) async {
    final next = {
      ..._values,
      if (theme != null) 'theme': theme.name,
      if (backdrop != null) 'stageBackdrop': backdrop.name,
    };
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
