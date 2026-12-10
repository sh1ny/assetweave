import 'package:assetweave_core/src/store/startup_wait.dart';

final class DecisionTime {
  DecisionTime(this._start);

  final DateTime _start;
  var _elapsed = Duration.zero;

  DateTime now() => _start.add(_elapsed);

  late final exportWait = StartupWait(
    elapsed: () => _elapsed,
    // These cases either acquire immediately or hold a real lease until the
    // reply. Advance to its deadline only after an unsuccessful lock attempt.
    pause: (_) async {
      _elapsed += const Duration(minutes: 1);
    },
  );
}
