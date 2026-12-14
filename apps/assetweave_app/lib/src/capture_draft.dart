import 'package:assetweave_core/assetweave_core.dart';

import 'capture_io.dart';

const _artworkNameLimit = 200;

enum ArtworkKind {
  detect('Detect from files', null, CaptureFilter.detect),
  png('PNG', 'png', CaptureFilter.png),
  gif('GIF', 'gif', CaptureFilter.gif),
  sequence('PNG sequence', 'png-sequence', CaptureFilter.png),
  other('Other file', 'opaque', CaptureFilter.all);

  const ArtworkKind(this.label, this.wireName, this.filter);
  final String label;
  final String? wireName;
  final CaptureFilter filter;

  static ArtworkKind infer(Iterable<CaptureMember> members) {
    if (members.isEmpty) return ArtworkKind.other;
    if (members.every(
      (member) => member.file.name.toLowerCase().endsWith('.png'),
    )) {
      return members.length == 1 ? ArtworkKind.png : ArtworkKind.sequence;
    }
    if (members.length == 1 &&
        members.single.file.name.toLowerCase().endsWith('.gif')) {
      return ArtworkKind.gif;
    }
    return ArtworkKind.other;
  }
}

enum CaptureField { name, notes, prompt, model, producer }

enum CaptureNoticeKind { neutral, error, warning, success }

enum CaptureAction { retry, asNew, remove, add, back, clear }

final class CaptureNotice {
  const CaptureNotice(
    this.title,
    this.body, {
    this.kind = CaptureNoticeKind.error,
    this.reason,
    this.memberOrdinal,
    this.actions = const [],
  });

  final String title;
  final String body;
  final CaptureNoticeKind kind;
  final CaptureFailureReason? reason;
  final int? memberOrdinal;
  final List<CaptureAction> actions;
}

final class CaptureDestination {
  const CaptureDestination(this.asset, [this.slot]);

  final AssetRecord asset;
  final SlotRecord? slot;

  String get label => slot?.name ?? asset.name;
  (String, String?) get key => (asset.id, slot?.id);
  String get region => 'destination:${slot?.id ?? asset.id}';
}

final class CaptureMember {
  CaptureMember(this.file) : label = file.name;
  final CaptureFile file;
  String label;

  String get stem {
    final dot = label.lastIndexOf('.');
    return dot < 0 ? label : label.substring(0, dot);
  }

  FileSource get source => FileSource(file.path, sourceName: label);
}

final class MadeFrom {
  MadeFrom(this.artifact, this.asset, this.project);

  final ArtifactSummary artifact;
  final AssetRecord asset;
  final ProjectRecord project;
  String role = '';

  ArtifactInput get input =>
      ArtifactInput(artifact.id, role: role.trim().isEmpty ? null : role);
}

final class CaptureDraft {
  CaptureDraft(this.destination) : slotId = destination.slot?.id;

  final CaptureDestination destination;
  final members = <CaptureMember>[];
  final inputs = <MadeFrom>[];
  final issues = <String, String>{};
  List<String> skipped = const [];
  ArtworkKind kind = ArtworkKind.detect;
  String? slotId;
  String name = '';
  String notes = '';
  String prompt = '';
  String model = '';
  String producer = '';
  String? retryId;
  bool separate = false;
  int savedInBatch = 0;
  CaptureNotice? notice;
  bool _nameEdited = false;

  ArtworkKind get resolvedKind =>
      kind == ArtworkKind.detect ? ArtworkKind.infer(members) : kind;
  bool get canChooseSequence =>
      members.length > 1 && resolvedKind != ArtworkKind.sequence;
  int get totalBytes =>
      members.fold(0, (size, member) => size + (member.file.byteCount ?? 0));

  String? memberIssue(int index) {
    if (issues['members.$index'] case final issue?) return issue;
    for (final entry in issues.entries) {
      if (entry.key.startsWith('members.$index.')) return entry.value;
    }
    return null;
  }

  void edited() {
    retryId = null;
    notice = null;
    issues.clear();
  }

  void append(CaptureFiles selection) {
    skipped = selection.skipped;
    if (selection.files.isEmpty) return;
    edited();
    members.addAll(selection.files.map(CaptureMember.new));
    if (!_nameEdited && name.isEmpty) name = members.first.stem;
  }

  void setField(CaptureField field, String value) {
    edited();
    switch (field) {
      case CaptureField.name:
        _nameEdited = true;
        name = value;
      case CaptureField.notes:
        notes = value;
      case CaptureField.prompt:
        prompt = value;
      case CaptureField.model:
        model = value;
      case CaptureField.producer:
        producer = value;
    }
  }

  void clearedAfterSave() {
    members.clear();
    issues.clear();
    skipped = const [];
    retryId = null;
    separate = false;
    savedInBatch = 0;
    _nameEdited = false;
    name = notes = prompt = '';
  }

  void clearRetained() {
    edited();
    slotId = null;
    kind = ArtworkKind.detect;
    model = producer = '';
    inputs.clear();
  }

  CaptureInput command(String id, {CaptureMember? single}) => CaptureInput(
    operationId: id,
    projectId: destination.asset.projectId,
    assetId: destination.asset.id,
    kind: single != null && kind == ArtworkKind.detect
        ? ArtworkKind.infer([single]).wireName!
        : (single != null && kind == ArtworkKind.sequence
                  ? ArtworkKind.png
                  : resolvedKind)
              .wireName!,
    name: (single?.stem ?? name).trim(),
    slotId: slotId,
    notes: notes,
    sources: single == null
        ? [for (final member in members) member.source]
        : [single.source],
    claims: [
      if (prompt.trim().isNotEmpty)
        ProvenanceClaim.known('prompt', const ClaimSource('app'), prompt),
      if (model.trim().isNotEmpty)
        ProvenanceClaim.known('model', const ClaimSource('app'), model),
      if (producer.trim().isNotEmpty)
        ProvenanceClaim.known('producer', const ClaimSource('app'), producer),
    ],
    inputs: [for (final item in inputs) item.input],
  );

  bool validate(String operationId, {required bool batch}) {
    issues.clear();
    if (members.isEmpty) {
      issues['members'] = 'Add at least one file.';
    } else if (members.length > memberCountLimit) {
      issues['members'] =
          'A capture can hold up to $memberCountLimit files. This one has ${members.length}.';
    } else if (!batch && totalBytes > captureByteLimit) {
      issues['members'] =
          'These files add up to ${formatCaptureBytes(totalBytes)}. A capture can hold up to 128 MiB.';
    }
    final labels = <String>{};
    for (final (index, member) in members.indexed) {
      final size = member.file.byteCount;
      final label = member.label.trim();
      if (size != null && size > memberLimit) {
        issues['members.$index'] =
            '${formatCaptureBytes(size)}, over the 32 MiB limit for one file. Remove it.';
      } else if (size == 0) {
        issues['members.$index'] = '${member.label} is empty. Remove it.';
      } else if (!batch && !labels.add(label)) {
        issues['members.$index'] =
            'Another file has this name. Rename one of them.';
      } else if (_nameIssue(member.stem) case final problem? when batch) {
        issues['members.$index'] = problem;
      }
    }
    if (!batch) {
      if (_nameIssue(name) case final problem?) issues['name'] = problem;
      if (members.length == 1 && resolvedKind == ArtworkKind.sequence) {
        issues['members'] = 'A PNG sequence needs at least two files.';
      } else if (canChooseSequence) {
        issues.putIfAbsent(
          'members',
          () =>
              '${members.length} files can only be captured together as a PNG sequence.',
        );
      }
    }
    if (issues.isNotEmpty) return false;
    if (!batch) {
      _validateCommand(command(operationId));
    } else {
      for (final (index, member) in members.indexed) {
        _validateCommand(command(operationId, single: member), ordinal: index);
      }
    }
    return issues.isEmpty;
  }

  void _validateCommand(CaptureInput input, {int? ordinal}) {
    try {
      input.validate();
    } on AssetWeaveError catch (error) {
      for (final issue in error.issues ?? const <ValidationIssue>[]) {
        final field =
            ordinal != null &&
                (issue.path == 'name' || issue.path.startsWith('members.'))
            ? 'members.$ordinal'
            : issue.path;
        issues.putIfAbsent(field, () => issue.message);
      }
    }
  }
}

String? _nameIssue(String name) {
  final value = name.trim();
  if (value.isEmpty) return 'Enter a name for this artwork.';
  if (value.length > _artworkNameLimit) {
    return 'Use $_artworkNameLimit characters or fewer. This name has ${value.length}.';
  }
  return null;
}

String formatCaptureBytes(int size) {
  if (size < 1024) return '$size B';
  if (size < 1024 * 1024) {
    return '${(size / 1024).toStringAsFixed(size % 1024 == 0 ? 0 : 1)} KiB';
  }
  return '${(size / (1024 * 1024)).toStringAsFixed(size % (1024 * 1024) == 0 ? 0 : 1)} MiB';
}
