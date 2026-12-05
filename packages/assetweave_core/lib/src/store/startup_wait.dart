/// Monotonic delays keep lock contention from blocking the MCP protocol loop.
/// Tests can advance the same clock when a real lock attempt reports contention.
final class StartupWait {
  const StartupWait({required this.elapsed, required this.pause});

  factory StartupWait.real() {
    final stopwatch = Stopwatch()..start();
    return StartupWait(
      elapsed: () => stopwatch.elapsed,
      pause: Future<void>.delayed,
    );
  }

  final Duration Function() elapsed;
  final Future<void> Function(Duration) pause;

  StartupDeadline deadline(Duration budget) =>
      StartupDeadline._(this, elapsed() + budget);
}

final class StartupDeadline {
  const StartupDeadline._(this._wait, this._end);

  final StartupWait _wait;
  final Duration _end;

  Future<bool> retry() async {
    const cadence = Duration(milliseconds: 25);
    final remaining = _end - _wait.elapsed();
    if (remaining <= Duration.zero) return false;
    await _wait.pause(remaining < cadence ? remaining : cadence);
    return _wait.elapsed() < _end;
  }
}
