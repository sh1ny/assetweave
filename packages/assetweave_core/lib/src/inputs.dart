import 'errors.dart';

final class OperationInput {
  const OperationInput(this.properties, {this.required = const []});

  final Map<String, Map<String, Object?>> properties;
  final List<String> required;

  Map<String, Object?> toJsonSchema() => {
    'type': 'object',
    'properties': properties,
    if (required.isNotEmpty) 'required': required,
    'additionalProperties': false,
  };
}

void rejectUnknownFields(Map<String, Object?> input, Iterable<String> allowed) {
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
