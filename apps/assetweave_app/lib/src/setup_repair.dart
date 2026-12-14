import 'dart:async';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'setup_actions.dart';
import 'setup_draft.dart';

String agentName(AgentClient client) => switch (client) {
  AgentClient.claudeCode => 'Claude Code',
  AgentClient.omp => 'OMP',
  AgentClient.codex => 'Codex',
  AgentClient.antigravity => 'Antigravity',
};

String agentTargetFile(GameProjectAgentTarget target) =>
    target.userConfigPath ?? target.client.projectConfigPath;

typedef AgentRepairFailure = ({String file, String location, String reason});

/// One offer per library session. Inspection does not authorize file edits.
final class AgentRepair extends ChangeNotifier {
  AgentRepair({required this.run, required this.executablePath});

  final RunSetupAction run;
  final String executablePath;
  final _offers = <GameProjectAgentTarget>[];
  final _failures = <AgentRepairFailure>[];
  Future<void>? _scanning;
  Future<void>? _applying;
  bool _closed = false;
  bool _dismissed = false;
  bool _checked = false;

  Iterable<GameProjectAgentTarget> get offers => _offers;
  Iterable<AgentRepairFailure> get failures => _failures;
  bool get running => _applying != null;
  bool get visible =>
      !_dismissed &&
      (_offers.isNotEmpty ||
          _failures.isNotEmpty ||
          problem != null ||
          repaired != null);
  String? problem;
  int? repaired;

  Future<void> scan() {
    if (_closed || _dismissed || _checked) return Future<void>.value();
    return _scanning ??= _scan().whenComplete(() {
      _checked = true;
      _scanning = null;
      _signal();
    });
  }

  Future<void> _scan() async {
    try {
      String? cursor;
      var usable = false;
      do {
        final page = await run(SetupAction.targets(cursor));
        if (_closed || _dismissed) return;
        if (page.items.isEmpty) return;
        if (!usable) {
          usable = await usableMcpExecutable(executablePath);
          if (!usable) {
            problem = missingMcpExecutable;
            return;
          }
        }
        for (final target in page.items) {
          if (_closed || _dismissed) return;
          final result = await run(
            SetupAction.inspectTarget(target, executablePath),
          );
          if (_closed || _dismissed) return;
          switch (result?.status) {
            case AgentRegistrationStatus.stale:
              _offers.add(target);
            case AgentRegistrationStatus.failed:
              _recordFailure(target, result?.reason);
            case AgentRegistrationStatus.current ||
                AgentRegistrationStatus.missing ||
                null:
              break;
          }
        }
        cursor = page.nextCursor;
      } while (cursor != null);
    } on AssetWeaveError catch (error) {
      problem = error.message;
    } on Exception {
      problem = 'AssetWeave could not check saved agent registrations.';
    }
  }

  Future<void> repair() {
    if (_closed || _dismissed || _offers.isEmpty || !_checked) {
      return Future<void>.value();
    }
    return _applying ??= _repair().whenComplete(() {
      _applying = null;
      _signal();
    });
  }

  Future<void> _repair() async {
    // Defer the start until _applying identifies this user action as active.
    await Future<void>.value();
    _signal();
    if (!await usableMcpExecutable(executablePath)) {
      _offers.clear();
      problem = missingMcpExecutable;
      return;
    }
    try {
      final results = await run(
        SetupAction.repairTargets(_offers, executablePath),
      );
      var successes = 0;
      for (var index = 0; index < results.length; index++) {
        if (setupFileSucceeded(results[index])) {
          successes++;
        } else {
          final why = results[index].reason;
          if (why == missingMcpExecutable) {
            problem = why;
          } else {
            _recordFailure(_offers[index], why);
          }
        }
      }
      repaired = successes;
      _offers.clear();
    } on AssetWeaveError catch (error) {
      problem = error.message;
    } on Exception {
      problem = 'AssetWeave could not repair the saved registrations.';
    }
  }

  void _recordFailure(GameProjectAgentTarget target, String? reason) =>
      _failures.add((
        file: agentTargetFile(target),
        location: p.windows.basename(target.gameFolder),
        reason:
            reason ?? 'AssetWeave could not read or update this registration.',
      ));

  void dismiss() {
    if (running) return;
    _dismissed = true;
    _offers.clear();
    _failures.clear();
    _signal();
  }

  Future<void> close() async {
    _closed = true;
    await _scanning;
    await _applying;
  }

  void _signal() {
    if (!_closed) notifyListeners();
  }
}
