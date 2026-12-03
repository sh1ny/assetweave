import 'errors.dart';

void rejectUnknownFields(Map<String, Object?> input, Set<String> allowed) {
  for (final field in input.keys) {
    if (!allowed.contains(field)) {
      throw AssetWeaveError.invalidField(field, 'Unknown field.');
    }
  }
}

T readField<T>(Map<String, Object?> input, String field, String description) {
  final value = input[field];
  if (value is T) return value;
  throw AssetWeaveError.invalidField(field, description);
}

T? readOptionalField<T>(
  Map<String, Object?> input,
  String field,
  String description,
) => input.containsKey(field) ? readField<T>(input, field, description) : null;
