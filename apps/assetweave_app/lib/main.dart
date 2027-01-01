import 'dart:async';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:material_ui/material_ui.dart';

import 'src/desktop_coordinator.dart';
import 'src/desktop_smoke.dart';
import 'src/media/model_smoke.dart' show startFrameProof;
import 'src/setup_actions.dart';
import 'src/setup_startup.dart';
import 'src/windows_window.dart';
import 'src/workbench.dart';

Future<void> main(List<String> arguments) async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  if (arguments.length == 1 && arguments.single == '--smoke') {
    exit(await runWindowSmoke(binding));
  }
  binding.deferFirstFrame();
  final focus = DesktopFocus();
  final environment = Platform.environment;
  final setup = DesktopSetup(
    paths: PlatformPaths.current(environment),
    environment: environment,
    executablePath: bundledMcpExecutable(),
    onFocus: focus.request,
    onCoordinationFault: () =>
        _diagnostic('AssetWeave could not read focus requests.'),
    onCoordinationLost: () =>
        _exitDesktop(1, 'AssetWeave lost desktop coordination.'),
  );
  try {
    if (!await setup.start()) _exitDesktop(0);
  } on FocusDeliveryFailure catch (error) {
    _exitDesktop(1, error.message);
  }
  final workbench = await WorkbenchWindow.configure(
    setMinimized: setup.setMinimized,
    closeSession: setup.closeSession,
    onFocus: () {
      unawaited(setup.refreshConnection());
      unawaited(setup.catalog?.disk?.check());
    },
    interceptClose: () => setup.interceptClose?.call() ?? false,
    releaseOwnership: () async {
      try {
        await setup.release();
      } on AssetWeaveError catch (error) {
        _exitDesktop(1, error.message);
      }
    },
  );
  runApp(
    AssetWeaveApp.desktop(
      setup: setup,
      setTitle: workbench.setTitle,
      onQuit: workbench.close,
    ),
  );
  binding.allowFirstFrame();
  startFrameProof(binding, environment['ASSETWEAVE_FRAME_PROOF']);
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
