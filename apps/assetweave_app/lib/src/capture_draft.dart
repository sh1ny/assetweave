import 'package:assetweave_core/assetweave_core.dart';

import 'capture_io.dart';
import 'disk_readout.dart';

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

enum CaptureAction { retry, asNew, remove, add, back, clear, check }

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
  final savedNames = <String>[];
  int get savedInBatch => savedNames.length;
  bool driveFull = false;
  String? checkedAt;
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
    driveFull = false;
    checkedAt = null;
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
    savedNames.clear();
    driveFull = false;
    checkedAt = null;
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
            '${formatCaptureBytes(size)}, over the ${formatCaptureBytes(memberLimit)} limit for one file. Remove it.';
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

extension CaptureSpace on CaptureDraft {
  int missing(DiskReadout disk) =>
      disk.free == null ? 0 : totalBytes - disk.free!;
  bool short(DiskReadout disk) => missing(disk) > 0;
  String get need =>
      '${members.any((item) => item.file.byteCount == null) ? 'at least ' : ''}${diskSize(totalBytes, DiskRounding.up)}';

  String spaceLine(DiskReadout disk) => short(disk)
      ? '${diskSize(missing(disk), DiskRounding.up)} more needed'
      : 'Needs $need · ${disk.remaining}';

  CaptureNotice? spaceNotice(DiskReadout disk) {
    if (members.isEmpty) return null;
    final n = members.length;
    final drive = disk.drive;
    final checked = checkedAt == null ? '' : ' Checked at $checkedAt.';
    if (driveFull) {
      final next = disk.free == null
          ? 'Free up space on the drive, then try again.'
          : short(disk)
          ? 'Free up ${diskSize(missing(disk), DiskRounding.up)} more, then try again.'
          : 'There is enough space now. Try again.';
      final count = savedInBatch;
      if (count == 0) {
        return CaptureNotice(
          'Drive $drive filled up, so nothing was captured',
          'Nothing was added to the library. Your files and details are still here. $next$checked',
          actions: const [CaptureAction.retry],
        );
      }
      final names = count == 1
          ? savedNames.first
          : count > 5
          ? '${savedNames.take(3).join(', ')} and ${count - 3} more'
          : '${savedNames.take(count - 1).join(', ')} and ${savedNames.last}';
      final rows = n == 1 ? 'The file below is' : 'The $n files below are';
      final retry = n == 1 ? 'this file' : 'these $n';
      return CaptureNotice(
        'Drive $drive filled up after $count of ${count + n} artworks',
        'Saved to ${destination.asset.name}: $names. $rows not saved, and your details are still here. $next It saves only $retry.$checked',
        actions: [CaptureAction.retry, if (count > 5) CaptureAction.back],
      );
    }
    if (short(disk)) {
      final subject = n == 1 ? 'This file needs' : 'These $n files need';
      final more = diskSize(missing(disk), DiskRounding.up);
      final end = n == 1
          ? '. Your file'
          : ', or remove files from the list. Your files';
      return CaptureNotice(
        "Drive $drive doesn't have enough space",
        '$subject $need, and ${diskSize(disk.free!, DiskRounding.down)} is free. Free up $more more$end and details are still here.$checked',
        actions: const [CaptureAction.check],
      );
    }
    if (disk.free == null) {
      return CaptureNotice(
        'The free space on drive $drive is unknown',
        'You can still capture. If the drive fills up, the artwork being saved is not added, and your files and details stay here.',
        kind: CaptureNoticeKind.neutral,
      );
    }
    return null;
  }
}

String formatCaptureBytes(int size) {
  if (size < 1024) return '$size B';
  if (size < 1024 * 1024) {
    return '${(size / 1024).toStringAsFixed(size % 1024 == 0 ? 0 : 1)} KiB';
  }
  return '${(size / (1024 * 1024)).toStringAsFixed(size % (1024 * 1024) == 0 ? 0 : 1)} MiB';
}
