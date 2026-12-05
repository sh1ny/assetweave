import 'package:unorm_dart/unorm_dart.dart' as unicode;

import 'lowercase_data.g.dart';

// ECMAScript WhiteSpace and LineTerminator, including BOM but not NEL.
const _whitespace =
    r'[\u0009-\u000d\u0020\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff]';
final _edgeWhitespace = RegExp('^$_whitespace+|$_whitespace+\$');
final _whitespaceRuns = RegExp('$_whitespace+');
final _cased = RegExp(r'\p{Cased}', unicode: true);
final _caseIgnorable = RegExp(r'\p{Case_Ignorable}', unicode: true);

String trimCatalogName(String name) => name.replaceAll(_edgeWhitespace, '');

/// The stored name key uses Unicode 18 NFKC, then Unicode 17 lowercase. New
/// scalars without a lowercase mapping stay unchanged after normalization.
/// Regenerate the lookup with the adjacent script and verify the identity and
/// sigma property vectors before upgrading Unicode data or the SDK. Existing
/// keys must not change without a migration.
String normalizeName(String name) {
  final value = trimCatalogName(unicode.nfkc(name))
      .replaceAll(_whitespaceRuns, ' ');
  final runes = RuneIterator(value);
  StringBuffer? result;
  while (runes.moveNext()) {
    final point = runes.current;
    final offset = runes.rawIndex;
    final expansion = lowercaseExpansions[point];
    if (expansion != null) {
      (result ??= StringBuffer(value.substring(0, offset))).write(expansion);
      continue;
    }
    final lower = point == 0x03a3 && _isFinalSigma(value, offset)
        ? 0x03c2
        : _lowerScalar(point);
    if (lower != point) result ??= StringBuffer(value.substring(0, offset));
    result?.writeCharCode(lower);
  }
  return result?.toString() ?? value;
}

int _lowerScalar(int point) {
  var first = 0;
  var last = lowercaseRanges.length;
  while (first < last) {
    final mid = (first + last) >> 1;
    final (start, end, step, delta) = lowercaseRanges[mid];
    if (point < start) {
      last = mid;
    } else if (point > end) {
      first = mid + 1;
    } else {
      return (point - start) % step == 0 ? point + delta : point;
    }
  }
  return point;
}

bool _isFinalSigma(String value, int offset) =>
    _casedNeighbor(RuneIterator.at(value, offset), before: true) &&
    !_casedNeighbor(RuneIterator.at(value, offset + 1), before: false);

bool _casedNeighbor(RuneIterator iterator, {required bool before}) {
  while (before ? iterator.movePrevious() : iterator.moveNext()) {
    final scalar = iterator.currentAsString;
    if (!_caseIgnorable.hasMatch(scalar)) return _cased.hasMatch(scalar);
  }
  return false;
}
