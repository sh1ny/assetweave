part of 'catalog_operations.dart';

final _decisionOperations = [
  const CatalogOperation._(
    'decisions_slot',
    'Get current slot selection.',
    true,
    _getSlotInput,
    _readSlotDecision,
  ),
  CatalogOperation._(
    'decisions_review',
    'Record a per-slot review ONLY after a specific reported human instruction; '
        'send instruction, revisions, and reject-selected disposition explicitly. '
        'Opening/playing is not review.',
    false,
    _reviewInput,
    _reviewCandidate,
  ),
  const CatalogOperation._(
    'decisions_select',
    'Select or clear a slot choice ONLY after a specific reported human '
        'instruction. Approval is independent; stale revisions fail without mutation.',
    false,
    _selectInput,
    _selectCandidate,
  ),
  const CatalogOperation._(
    'decisions_set_stage',
    'Set or clear a human stage label ONLY after a specific reported human '
        'instruction; never infer progress.',
    false,
    _stageInput,
    _setStage,
  ),
  const CatalogOperation._(
    'export_status',
    'Read the slot export state, target and latest export attempt.',
    true,
    _getSlotInput,
    _exportStatus,
    evidence: false,
  ),
  const CatalogOperation._(
    'export_set_target',
    'Set a slot target relative to the export root, or send null to restore '
        'the default. Requires the current target revision. Does not publish files.',
    false,
    _setTargetInput,
    _setExportTarget,
    evidence: false,
  ),
  const CatalogOperation._(
    'export_retry',
    'Retry export for the current slot selection. Send overwriteModified: true '
        'only with a fresh reported human instruction authorizing replacement.',
    false,
    _retryInput,
    _retryExport,
    evidence: false,
  ),
];

const _expectedCandidateRevision = 'expectedCandidateRevision';
const _expectedSlotRevision = 'expectedSlotRevision';
const _expectedAssetRevision = 'expectedAssetRevision';
const _expectedReplacementCandidateRevision =
    'expectedReplacementCandidateRevision';
const _nextState = 'nextState';
const _disposition = 'disposition';
const _replacementCandidateId = 'replacementCandidateId';
const _nextCandidateId = 'nextCandidateId';
const _stage = 'stage';
const _instruction = 'instruction';
const _rationale = 'rationale';
const _relativePath = 'relativePath';
const _overwriteModified = 'overwriteModified';

const _jsonString = {'type': 'string'};
const _jsonNull = {'type': 'null'};
const _instructionSchema = {
  'type': 'string',
  'description':
      'The reported human instruction. Use 1 to 16384 UTF-16 code '
      'units after trimming.',
};
const _decisionTextFields = {
  _instruction: _instructionSchema,
  _rationale: {
    'type': 'string',
    'description': 'Use at most 16384 UTF-16 code units, including whitespace.',
  },
};
final _reviewStates = {
  for (final state in CandidateReviewState.values) state.wireName: state,
};
final _dispositions = SelectionDisposition.values.asNameMap();
final _reviewInput = OperationInput(
  {
    _candidateId: _uuid,
    _expectedCandidateRevision: expectedRevisionField,
    _nextState: {
      'type': 'string',
      'enum': _reviewStates.keys.toList(growable: false),
    },
    _expectedSlotRevision: expectedRevisionField,
    _disposition: {
      'type': 'string',
      'enum': _dispositions.keys.toList(growable: false),
    },
    _replacementCandidateId: _uuid,
    _expectedReplacementCandidateRevision: expectedRevisionField,
    ..._decisionTextFields,
  },
  required: const [_candidateId, _expectedCandidateRevision, _nextState],
);
const _selectInput = OperationInput(
  {
    _slotId: _uuid,
    _expectedSlotRevision: expectedRevisionField,
    _nextCandidateId: {
      'anyOf': [_uuid, _jsonNull],
      'description': 'Pass null to clear the selection.',
    },
    _expectedCandidateRevision: expectedRevisionField,
    ..._decisionTextFields,
  },
  required: [_slotId, _expectedSlotRevision, _nextCandidateId],
);
const _stageInput = OperationInput(
  {
    _assetId: _uuid,
    _expectedAssetRevision: expectedRevisionField,
    _stage: {
      'anyOf': [_jsonString, _jsonNull],
      'description':
          'Use 1 to 200 UTF-16 code units after trimming, or null to clear.',
    },
    ..._decisionTextFields,
  },
  required: [_assetId, _expectedAssetRevision, _stage],
);
const _setTargetInput = OperationInput(
  {
    _slotId: _uuid,
    _expectedRevision: {'type': 'integer', 'minimum': 0},
    _relativePath: {
      'anyOf': [_jsonString, _jsonNull],
      'description':
          'Path under the export root, or null to restore the default.',
    },
  },
  required: [_slotId, _expectedRevision, _relativePath],
);
const _retryInput = OperationInput(
  {
    _slotId: _uuid,
    _overwriteModified: {'type': 'boolean', 'default': false},
    _instruction: _instructionSchema,
  },
  required: [_slotId],
);

Map<String, Object?> _readSlotDecision(
  AssetWeave core,
  Map<String, Object?> input,
) => core.getSlotDecision(_onlyId(input, _slotId)).toJson();

Future<Map<String, Object?>> _reviewCandidate(
  AssetWeave core,
  Map<String, Object?> input,
) async {
  rejectUnknownFields(input, _reviewInput.properties.keys);
  final nextState =
      _reviewStates[input[_nextState]] ??
      (throw AssetWeaveError.invalidField(
        _nextState,
        'Expected a review state.',
      ));
  final disposition = input.containsKey(_disposition)
      ? _dispositions[input[_disposition]] ??
            (throw AssetWeaveError.invalidField(
              _disposition,
              'Expected keep, clear, or replace.',
            ))
      : null;
  final result = await core.reviewCandidate(
    readField<String>(input, _candidateId, catalogIdMessage),
    ReviewCandidateInput(
      expectedCandidateRevision: _decisionRevision(
        input,
        _expectedCandidateRevision,
      ),
      nextState: nextState,
      expectedSlotRevision: _optionalDecisionRevision(
        input,
        _expectedSlotRevision,
      ),
      disposition: disposition,
      replacementCandidateId: readOptionalField<String>(
        input,
        _replacementCandidateId,
        catalogIdMessage,
      ),
      expectedReplacementCandidateRevision: _optionalDecisionRevision(
        input,
        _expectedReplacementCandidateRevision,
      ),
      instruction: _optionalText(input, _instruction),
      rationale: _optionalText(input, _rationale),
    ),
  );
  return result.toJson();
}

Future<Map<String, Object?>> _selectCandidate(
  AssetWeave core,
  Map<String, Object?> input,
) async {
  rejectUnknownFields(input, _selectInput.properties.keys);
  final result = await core.selectCandidate(
    readField<String>(input, _slotId, catalogIdMessage),
    SelectCandidateInput(
      expectedSlotRevision: _decisionRevision(input, _expectedSlotRevision),
      nextCandidateId: _requiredNullableText(
        input,
        _nextCandidateId,
        'Expected a candidate UUID or null.',
      ),
      expectedCandidateRevision: _optionalDecisionRevision(
        input,
        _expectedCandidateRevision,
      ),
      instruction: _optionalText(input, _instruction),
      rationale: _optionalText(input, _rationale),
    ),
  );
  return result.toJson();
}

Map<String, Object?> _setStage(AssetWeave core, Map<String, Object?> input) {
  rejectUnknownFields(input, _stageInput.properties.keys);
  return core
      .setAssetStage(
        readField<String>(input, _assetId, catalogIdMessage),
        SetAssetStageInput(
          expectedAssetRevision: _decisionRevision(
            input,
            _expectedAssetRevision,
          ),
          stage: _requiredNullableText(
            input,
            _stage,
            'Expected a stage label or null.',
          ),
          instruction: _optionalText(input, _instruction),
          rationale: _optionalText(input, _rationale),
        ),
      )
      .toJson();
}

Map<String, Object?> _exportStatus(
  AssetWeave core,
  Map<String, Object?> input,
) => core.getSlotExportStatus(_onlyId(input, _slotId)).toJson();

Map<String, Object?> _setExportTarget(
  AssetWeave core,
  Map<String, Object?> input,
) {
  rejectUnknownFields(input, _setTargetInput.properties.keys);
  return core
      .setSlotExportTarget(
        readField<String>(input, _slotId, catalogIdMessage),
        relativePath: _requiredNullableText(
          input,
          _relativePath,
          'Expected a relative path or null.',
        ),
        expectedRevision: readField<int>(
          input,
          _expectedRevision,
          'Use a nonnegative target revision.',
        ),
      )
      .toJson();
}

Future<Map<String, Object?>> _retryExport(
  AssetWeave core,
  Map<String, Object?> input,
) async {
  rejectUnknownFields(input, _retryInput.properties.keys);
  final result = await core.retryExport(
    readField<String>(input, _slotId, catalogIdMessage),
    overwriteModified:
        readOptionalField<bool>(
          input,
          _overwriteModified,
          'Expected a boolean.',
        ) ??
        false,
    instruction: _optionalText(input, _instruction),
  );
  return result.toJson();
}

int _decisionRevision(Map<String, Object?> input, String field) =>
    readField<int>(input, field, expectedRevisionMessage);

int? _optionalDecisionRevision(Map<String, Object?> input, String field) =>
    readOptionalField<int>(input, field, expectedRevisionMessage);

String? _optionalText(Map<String, Object?> input, String field) =>
    readOptionalField<String>(input, field, 'Expected text.');

String? _requiredNullableText(
  Map<String, Object?> input,
  String field,
  String description,
) {
  if (!input.containsKey(field)) {
    throw AssetWeaveError.invalidField(field, description);
  }
  return readField<String?>(input, field, description);
}
