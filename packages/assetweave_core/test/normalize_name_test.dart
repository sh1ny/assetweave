import 'dart:convert';

import 'package:test/test.dart';

import 'unicode_fixtures.dart';

void main() {
  test(
    'matches the generated Unicode sigma properties for every scalar',
    () async {
      final fixture = jsonDecode(
        await unicodeFixture('sigma_properties.json'),
      ) as Map<String, Object?>;
      final properties = [
        (RegExp(r'\p{Cased}', unicode: true), _ranges(fixture['cased'])),
        (
          RegExp(r'\p{Case_Ignorable}', unicode: true),
          _ranges(fixture['caseIgnorable']),
        ),
      ];
      for (final (property, ranges) in properties) {
        var range = 0;
        for (var point = 0; point <= 0x10ffff; point++) {
          if (point >= 0xd800 && point <= 0xdfff) continue;
          if (range < ranges.length && point > ranges[range][1]) range++;
          final expected = range < ranges.length && point >= ranges[range][0];
          final actual = property.hasMatch(String.fromCharCode(point));
          if (actual != expected) {
            fail(
              '${property.pattern} differs at U+${point.toRadixString(16)}: '
              'Dart $actual, pinned Node $expected.',
            );
          }
        }
      }
    },
  );
}

List<List<int>> _ranges(Object? value) => (value! as List<Object?>)
    .map((range) => (range! as List<Object?>).cast<int>())
    .toList(growable: false);
