import 'dart:collection';
import 'dart:convert';

/// The default decoder checks JSON syntax, but silently keeps the last value
/// of each duplicate key. Check keys in the original text before using it.
Object? decodeContentJson(String text) {
  final Object? document = jsonDecode(text);
  final objectKeys = <Set<String>>[];
  for (var index = 0; index < text.length; index++) {
    switch (text.codeUnitAt(index)) {
      case 0x7b: // {
        objectKeys.add({});
      case 0x7d: // }
        objectKeys.removeLast();
      case 0x22: // "
        final start = index++;
        var escaped = false;
        while (text.codeUnitAt(index) != 0x22) {
          if (text.codeUnitAt(index) == 0x5c) {
            escaped = true;
            index++;
          }
          index++;
        }
        var next = index + 1;
        while (next < text.length && text.codeUnitAt(next) <= 0x20) {
          next++;
        }
        if (next < text.length && text.codeUnitAt(next) == 0x3a) {
          final key = escaped
              ? jsonDecode(text.substring(start, index + 1)) as String
              : text.substring(start + 1, index);
          if (!objectKeys.last.add(key)) {
            throw const FormatException('Duplicate JSON object key');
          }
        }
    }
  }
  return document;
}

/// RFC 8785: UTF-16 key order, unchanged Unicode strings, ECMAScript numbers.
/// Use a work stack so nesting in a bounded manifest does not consume the VM
/// call stack. Only active ancestors count as cycles.
String canonicalContentJson(Object? value, {int? maxDepth}) {
  final output = StringBuffer();
  final pending = <Object?>[value];
  final ancestors = HashSet<Object>.identity();
  while (pending.isNotEmpty) {
    switch (pending.removeLast()) {
      case null:
        output.write('null');
      case final bool boolean:
        output.write(boolean);
      case final num number:
        final binary64 = number.toDouble();
        if (!binary64.isFinite) {
          throw const FormatException('Non-finite number');
        }
        output.write(
          binary64 == 0
              ? '0'
              : binary64.toString().replaceFirst(_fractionalZero, ''),
        );
      case final String text:
        requireContentUnicode(text);
        output.write(jsonEncode(text));
      case final Map<String, Object?> object:
        if (maxDepth != null && ancestors.length >= maxDepth) {
          throw const FormatException('JSON is nested too deeply');
        }
        if (!ancestors.add(object)) throw const FormatException('Cyclic JSON');
        output.write('{');
        pending.add(_End(object, 0x7d));
        final keys = object.keys.toList()..sort();
        for (var i = keys.length - 1; i >= 0; i--) {
          pending.add(object[keys[i]]);
          pending.add(_Separator.colon);
          pending.add(keys[i]);
          if (i > 0) pending.add(_Separator.comma);
        }
      case final List<Object?> array:
        if (maxDepth != null && ancestors.length >= maxDepth) {
          throw const FormatException('JSON is nested too deeply');
        }
        if (!ancestors.add(array)) throw const FormatException('Cyclic JSON');
        output.write('[');
        pending.add(_End(array, 0x5d));
        for (var i = array.length - 1; i >= 0; i--) {
          pending.add(array[i]);
          if (i > 0) pending.add(_Separator.comma);
        }
      case _End(:final container, :final codeUnit):
        output.writeCharCode(codeUnit);
        ancestors.remove(container);
      case _Separator(:final codeUnit):
        output.writeCharCode(codeUnit);
      default:
        throw const FormatException('Value is not JSON');
    }
  }
  return output.toString();
}

final _fractionalZero = RegExp(r'\.0(?=e|$)');

enum _Separator {
  comma(0x2c),
  colon(0x3a);

  const _Separator(this.codeUnit);
  final int codeUnit;
}

final class _End {
  const _End(this.container, this.codeUnit);
  final Object container;
  final int codeUnit;
}

void requireContentUnicode(String text) {
  for (var i = 0; i < text.length; i++) {
    final code = text.codeUnitAt(i);
    if (code < 0xd800 || code > 0xdfff) continue;
    if (code < 0xdc00 && ++i < text.length) {
      final low = text.codeUnitAt(i);
      if (low >= 0xdc00 && low <= 0xdfff) continue;
    }
    throw const FormatException('Unpaired Unicode surrogate');
  }
}
