import 'dart:async';
import 'dart:io';

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/windows_window.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;
  late _Host host;
  late CatalogSession session;
  late ManualTicks ticks;
  final time = DateTime.utc(2026, 12, 4, 9);
  final alpha = project('Alpha', 1);
  final beta = project('Beta', 2);
  final arrival = project('Aardvark', 3);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('assetweave-session-');
    host = _Host(directory.path, ProjectWindow([alpha], 'next', 1, null));
    ticks = ManualTicks();
    session = CatalogSession(
      connect: () async => host,
      clock: () => time,
      schedule: ticks.schedule,
    );
    addTearDown(() async {
      await session.close();
      await directory.delete(recursive: true);
    });
    await session.open();
  });

  test('drops a rejected continuation and reloads the first page', () async {
    session.select(alpha);
    host.pageFailure = const AssetWeaveError(
      AssetWeaveErrorCode.invalidRequest,
      'Invalid continuation cursor.',
    );
    host.snapshot = ProjectWindow([arrival, alpha], null, 3, alpha);
    await session.loadMore();
    expect(session.projects.map((p) => p.id), [arrival.id, alpha.id]);
    expect(session.selected?.id, alpha.id);
    expect(session.hasMore, isFalse);
    expect(host.depths, [1, 1]);
  });

  test('announces a between-page commit once on refresh', () async {
    host.next = ProjectWindow([beta], null, 2, null);
    await session.loadMore();
    session.select(beta);
    host.changed = 2;
    host.snapshot = ProjectWindow([alpha, beta], null, 2, beta);
    await ticks.fire(const Duration(milliseconds: 500));
    expect(session.arrivals, isEmpty);
    // Created after the first page's snapshot; the next poll brings it in.
    host.changed = 3;
    host.created[3] = arrival.id;
    host.snapshot = ProjectWindow([arrival, alpha, beta], null, 3, beta);
    await ticks.fire(const Duration(milliseconds: 500));
    expect(session.arrivals, {arrival.id});
    expect(session.announcement, 'Project Aardvark was added.');
    expect(session.selected?.id, beta.id);
    expect(host.depths, [1, 2, 2]);
    host.changed = 4;
    final announcement = session.announcementVersion;
    await ticks.fire(const Duration(milliseconds: 500));
    expect(session.announcementVersion, announcement);
  });

  test('does not announce a local save as an external arrival', () async {
    host.createdProject = arrival;
    await session.create(CreateProjectInput(name: arrival.name));
    expect(session.announcement, 'Project Aardvark created.');
    expect(session.selected?.id, arrival.id);
    expect(session.projects.first.id, arrival.id);
    host.changed = 3;
    host.created[3] = arrival.id;
    host.snapshot = ProjectWindow([arrival, alpha], null, 3, arrival);
    await ticks.fire(const Duration(milliseconds: 500));
    expect(session.arrivals, isEmpty);
    expect(session.announcement, 'Project Aardvark created.');
  });

  test('retries a failed refresh without requiring another write', () async {
    session.select(alpha);
    host.changed = 3;
    host.snapshot = ProjectWindow([arrival, alpha], null, 3, alpha);
    host.created[3] = arrival.id;
    host.windowFailure = const AssetWeaveError.unavailable('Read failed.');
    await ticks.fire(const Duration(milliseconds: 500));
    expect(session.state, CatalogState.busy);
    expect(session.projects.single.id, alpha.id);
    expect(session.selected?.id, alpha.id);
    host.windowFailure = null;
    await ticks.fire(const Duration(milliseconds: 500));
    expect(session.state, CatalogState.ready);
    expect(session.projects.first.id, arrival.id);
    expect(session.selected?.id, alpha.id);
    expect(session.arrivals, {arrival.id});
  });

  test(
    'resumes active polling when a minimized window returns maximized',
    () async {
      final window = WorkbenchWindow(
        setMinimized: session.setMinimized,
        closeSession: session.close,
      );
      window.onWindowMinimize();
      await ticks.fire(const Duration(seconds: 5));

      window.onWindowMaximize();
      host.changed = 2;
      host.created[2] = arrival.id;
      host.snapshot = ProjectWindow([arrival, alpha], null, 2, null);
      await ticks.fire(const Duration(milliseconds: 500));

      expect(session.arrivals, {arrival.id});
    },
  );

  test('startup reconciliation does not block browse and runs once across reconnect', () async {
    final scan = Completer<RecoveryCounts>();
    final checking =
        _Host(directory.path, ProjectWindow([alpha], null, 1, null))
          ..scan = scan.future
          ..createdProject = beta;
    final reconnected = _Host(
      directory.path,
      ProjectWindow([alpha, beta], null, 2, beta),
    );
    var connects = 0;
    final current = CatalogSession(
      connect: () async => connects++ == 0 ? checking : reconnected,
      clock: () => time,
      schedule: ticks.schedule,
    );
    addTearDown(current.close);
    await current.open();
    expect(current.state, CatalogState.ready);
    expect(current.libraryCheck, LibraryCheck.checking);
    current.select(alpha);
    expect(await current.create(CreateProjectInput(name: beta.name)), beta);
    expect(current.selected, beta);
    final finished = Completer<void>();
    current.addListener(() {
      if (current.libraryCheck == LibraryCheck.findings &&
          !finished.isCompleted) {
        finished.complete();
      }
    });
    const counts = RecoveryCounts(incomplete: 2, orphaned: 1, damaged: 1);
    scan.complete(counts);
    await finished.future;
    expect(current.recoveryCounts, counts);
    checking.lost = true;
    await current.pollNow();
    expect(current.available, isFalse);
    await current.open();
    expect(current.available, isTrue);
    expect(current.recoveryCounts, counts);
    expect(checking.checks, 1);
    expect(reconnected.checks, 0);
  });
}

ProjectRecord project(String name, int number) => ProjectRecord(
  id: '00000000-0000-4000-8000-${number.toString().padLeft(12, '0')}',
  name: name,
  notes: '',
  revision: 1,
  createdAt: '2026-12-04T09:00:00.000Z',
  updatedAt: '2026-12-04T09:00:00.000Z',
);

final class ManualTicks {
  final _pending = <Duration, List<Future<void> Function()>>{};

  void Function() schedule(Duration delay, Future<void> Function() callback) {
    final pending = _pending.putIfAbsent(delay, () => []);
    pending.add(callback);
    return () => pending.remove(callback);
  }

  Future<void> fire(Duration delay) => _pending[delay]!.removeAt(0)();

  Future<void> firePending(Duration delay) async {
    final pending = _pending.remove(delay);
    if (pending == null) return;
    for (final callback in pending) {
      await callback();
    }
  }
}

final class _Host extends Fake implements CoreHost {
  _Host(this.path, this.snapshot);

  @override
  final String path;
  ProjectWindow snapshot;
  ProjectWindow? next;
  int? changed;
  final created = <int, String>{};
  final depths = <int>[];
  ProjectRecord? createdProject;
  AssetWeaveError? pageFailure;
  AssetWeaveError? windowFailure;
  Future<RecoveryCounts>? scan;
  int checks = 0;
  bool lost = false;

  @override
  Future<RecoveryCounts> reconcileContent() async {
    checks++;
    return await scan ?? const RecoveryCounts();
  }

  @override
  Future<ProjectWindow> window(int depth, String? selectedId) async {
    depths.add(depth);
    if (windowFailure case final error?) throw error;
    return snapshot;
  }

  @override
  Future<ProjectWindow> page(String cursor) async {
    if (pageFailure case final error?) throw error;
    return next!;
  }

  @override
  Future<int?> poll() async {
    if (lost) throw const CoreHostLost();
    final result = changed;
    changed = null;
    return result;
  }

  @override
  Future<Set<String>> projectsCreatedAfter(
    int watermark,
    List<String> ids,
  ) async => {
    for (final entry in created.entries)
      if (entry.key > watermark && ids.contains(entry.value)) entry.value,
  };

  @override
  Future<ProjectRecord> create(CreateProjectInput input) async =>
      createdProject!;

  @override
  Future<void> close() async {}
}
