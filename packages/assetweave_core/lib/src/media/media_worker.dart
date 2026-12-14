import 'dart:async';
import 'dart:collection';
import 'dart:isolate';

typedef ScheduleMediaDeadline = void Function() Function(void Function());

void Function() scheduleDecodeDeadline(void Function() expire) =>
    Timer(const Duration(seconds: 8), expire).cancel;

abstract interface class MediaWorker<T extends Object> {
  Future<T> get output;
  Future<void> get exited;
  void stop();
}

/// Both the timeout and queue refusal return null. An active worker owns its
/// admission until its exit, even if its caller already has an answer.
final class MediaWorkQueue<T extends Object> {
  MediaWorkQueue({this.scheduleDeadline});

  final ScheduleMediaDeadline? scheduleDeadline;
  final _queue = Queue<_Work<T>>();
  int _running = 0;

  Future<T?> submit(MediaWorker<T> Function() start) {
    if (_queue.length == 16) return Future.value();
    final job = _Work(start);
    job.cancelDeadline = scheduleDeadline?.call(() {
      if (job.result.isCompleted) return;
      job.result.complete(null);
      if (!_queue.remove(job)) job.worker?.stop();
    });
    if (_running == 2) {
      _queue.addLast(job);
    } else {
      _start(job);
    }
    return job.result.future;
  }

  void _start(_Work<T> job) {
    _running++;
    late final MediaWorker<T> worker;
    try {
      worker = job.worker = job.start();
    } catch (error, stack) {
      job.cancelDeadline?.call();
      job.result.completeError(error, stack);
      _release();
      return;
    }
    unawaited(
      worker.output.then<void>(
        (value) {
          if (job.result.isCompleted) return;
          job.cancelDeadline?.call();
          job.result.complete(value);
        },
        onError: (Object error, StackTrace stack) {
          if (job.result.isCompleted) return;
          job.cancelDeadline?.call();
          job.result.completeError(error, stack);
        },
      ),
    );
    unawaited(worker.exited.then((_) => _release()));
  }

  void _release() {
    _running--;
    if (_queue.isNotEmpty) _start(_queue.removeFirst());
  }
}

final class _Work<T extends Object> {
  _Work(this.start);

  final MediaWorker<T> Function() start;
  final result = Completer<T?>();
  MediaWorker<T>? worker;
  void Function()? cancelDeadline;
}

/// A short-lived isolate transfers its last result on exit. Stop works if the
/// timeout beats isolate creation, too; the exit port stays open in either case.
final class IsolateMediaWorker<I extends Object, T extends Object>
    implements MediaWorker<T> {
  IsolateMediaWorker(I input, T Function(I) run) {
    _events.handler = (Object? event) {
      if (event case _Result<T>(:final value)) {
        _result.complete(value);
      } else if (event case [final String error, final String stack]) {
        _result.completeError(RemoteError(error, stack));
      } else if (event == null) {
        _finish();
      }
    };
    unawaited(
      Isolate.spawn(
        _isolate<I, T>,
        (_events.sendPort, input, run),
        onExit: _events.sendPort,
        onError: _events.sendPort,
        debugName: 'AssetWeave image decode',
      ).then<void>((isolate) {
        _isolateHandle = isolate;
        if (_stopped) isolate.kill(priority: Isolate.immediate);
      }, onError: (Object error, StackTrace stack) => _finish(error, stack)),
    );
  }

  final _events = RawReceivePort();
  final _result = Completer<T>();
  final _exited = Completer<void>();
  Isolate? _isolateHandle;
  bool _stopped = false;

  @override
  Future<T> get output => _result.future;

  @override
  Future<void> get exited => _exited.future;

  @override
  void stop() {
    _stopped = true;
    _isolateHandle?.kill(priority: Isolate.immediate);
  }

  void _finish([Object? error, StackTrace? stack]) {
    _events.close();
    if (!_result.isCompleted) {
      _result.completeError(error ?? StateError('Image decoder exited'), stack);
    }
    _exited.complete();
  }
}

final class _Result<T extends Object> {
  const _Result(this.value);
  final T value;
}

void _isolate<I extends Object, T extends Object>(
  (SendPort, I, T Function(I)) args,
) => Isolate.exit(args.$1, _Result(args.$3(args.$2)));

/// Verification is not killable. Its future includes disposal of the handles.
final class AsyncMediaWorker<T extends Object> implements MediaWorker<T> {
  AsyncMediaWorker(this.output);

  @override
  final Future<T> output;

  @override
  Future<void> get exited => output.then((_) {}, onError: (Object _) {});

  @override
  void stop() {}
}
