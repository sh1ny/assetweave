import 'dart:async';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:material_ui/material_ui.dart';

import 'src/catalog_session.dart';
import 'src/core_host.dart';
import 'src/desktop_coordinator.dart';
import 'src/desktop_smoke.dart';
import 'src/windows_window.dart';
import 'src/workbench.dart';

Future<void> main(List<String> arguments) async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  if (arguments.length == 1 && arguments.single == '--smoke') {
    exit(await runWindowSmoke(binding));
  }
  binding.deferFirstFrame();
  final canShow = Completer<void>();
  final focus = DesktopFocus();
  final coordinator = await DesktopCoordinator.start(
    onFocus: focus.request,
    onFault: () => _diagnostic('AssetWeave could not read focus requests.'),
    onLost: () => _exitDesktop(1, 'AssetWeave lost desktop coordination.'),
  );
  final session = CatalogSession(
    connect: () async {
      try {
        final ref = await coordinator.claim();
        if (ref == null) _exitDesktop(0);
        if (!canShow.isCompleted) canShow.complete();
        return await IsolateCoreHost.open(ref: ref);
      } on FocusDeliveryFailure catch (error) {
        _exitDesktop(1, error.message);
      } finally {
        if (!canShow.isCompleted) canShow.complete();
      }
    },
  );
  unawaited(session.open());
  await canShow.future;
  final workbench = await WorkbenchWindow.configure(
    session,
    releaseOwnership: () async {
      try {
        await coordinator.close();
      } on AssetWeaveError catch (error) {
        _exitDesktop(1, error.message);
      }
    },
  );
  runApp(AssetWeaveApp(session: session, setTitle: workbench.setTitle));
  binding.allowFirstFrame();
  await focus.ready(workbench.focus);
}

void _diagnostic(String message) {
  try {
    stderr.writeln(message);
  } on IOException {
    // A GUI launch may have no standard error handle.
  }
}

Never _exitDesktop(int code, [String? message]) {
  try {
    if (message != null) _diagnostic(message);
  } finally {
    exit(code);
  }
}
