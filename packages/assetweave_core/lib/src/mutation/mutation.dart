import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import '../errors.dart';
import '../store/transaction.dart';

/// The actor belongs to the core instance, never to request data.
enum Channel { app, agent }

typedef Clock = DateTime Function();

final class MutationContext {
  const MutationContext({
    required this.eventId,
    required this.at,
    this.authorityId,
  });

  final int eventId;
  final String at;
  final String? authorityId;
}

final class MutationChange<T> {
  const MutationChange({
    this.before,
    required this.after,
    required this.result,
  });

  final Map<String, Object?>? before;
  final Map<String, Object?>? after;
  final T result;
}

/// M1 writes no project search documents. When search lands, backfill every
/// existing project revision and mark the latest revision current.
typedef ProjectMutationProjection<T> = void Function(
  MutationContext context,
  MutationChange<T> change,
);

final class MutationEngine {
  const MutationEngine(this._db, {required this.channel, required this.clock});

  final Database _db;
  final Channel channel;
  final Clock clock;

  /// Run revision checks inside the write lock and pass their observations to
  /// the domain write. The domain revision may reference the audit ID before
  /// the audit row exists because the foreign key is deferred until commit.
  /// An unchanged result skips the clock and audit after the same checks.
  T mutate<T, R>({
    required String targetType,
    required String targetId,
    R Function()? checkRevisions,
    T? Function(R? observed)? unchanged,
    String? authorityInstruction,
    bool requiresAuthority = false,
    String? rationale,
    required MutationChange<T> Function(MutationContext context, R? observed)
    write,
    ProjectMutationProjection<T>? project,
    AssetWeaveError? onFull,
  }) {
    final instruction = authorityInstruction?.trim();
    if (requiresAuthority && (instruction == null || instruction.isEmpty)) {
      throw const AssetWeaveError(
        AssetWeaveErrorCode.missingAuthority,
        'A human instruction is required.',
      );
    }
    if (instruction != null &&
        (instruction.isEmpty || instruction.length > 16384)) {
      throw AssetWeaveError.invalidField(
        'instruction',
        'Use 1 to 16384 characters.',
      );
    }
    return protectStorage(
      () => inTransaction(_db, 'BEGIN IMMEDIATE', () {
        final observed = checkRevisions?.call();
        final same = unchanged?.call(observed);
        if (same != null) return same;
        final eventId =
            _db.select('''
        UPDATE mutation_clock SET watermark = watermark + 1 WHERE id = 1
        RETURNING watermark
      ''').single['watermark']
                as int;
        final at = _nowIso(clock());
        String? authorityId;
        if (instruction != null) {
          authorityId = const Uuid().v4();
          _db.execute(
            '''
          INSERT INTO authorities (id, channel, instruction, recorded_by, recorded_at)
          VALUES (?, ?, ?, ?, ?)
        ''',
            [
              authorityId,
              channel == Channel.app ? 'app' : 'reported',
              instruction,
              channel.name,
              at,
            ],
          );
        }
        final context = MutationContext(
          eventId: eventId,
          at: at,
          authorityId: authorityId,
        );
        final change = write(context, observed);
        _db.execute(
          '''
        INSERT INTO audit_events (id, actor, recorded_at, target_type, target_id,
                                  before_json, after_json, authority_id, rationale)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
          [
            eventId,
            channel.name,
            at,
            targetType,
            targetId,
            jsonEncode(change.before),
            jsonEncode(change.after),
            authorityId,
            rationale,
          ],
        );
        project?.call(context, change);
        return change.result;
      }),
      onFull: onFull,
    );
  }
}

String _nowIso(DateTime instant) {
  final utc = instant.toUtc();
  String pad(int number, int width) => number.toString().padLeft(width, '0');
  return '${pad(utc.year, 4)}-${pad(utc.month, 2)}-${pad(utc.day, 2)}'
      'T${pad(utc.hour, 2)}:${pad(utc.minute, 2)}:${pad(utc.second, 2)}'
      '.${pad(utc.millisecond, 3)}Z';
}
