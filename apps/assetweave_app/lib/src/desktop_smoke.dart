import 'dart:async';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:material_ui/material_ui.dart';

import 'catalog_session.dart';
import 'core_host.dart';
import 'media/model_smoke.dart';
import 'windows_window.dart';
import 'workbench.dart';

const _openFailed = 10;
const _renderFailed = 11;
const _cleanupFailed = 12;

Future<CoreHost> _open(LibraryRef ref) => IsolateCoreHost.open(ref: ref);

Future<int> runDesktopSmoke({
  required Future<void> Function(CatalogSession) render,
  Future<CoreHost> Function(LibraryRef) connect = _open,
  Directory? tempRoot,
}) async {
  Directory? library;
  CatalogSession? session;
  var status = _openFailed;
  try {
    final temporary = library = await (tempRoot ?? Directory.systemTemp)
        .createTemp('assetweave-smoke-');
    final catalog = session = CatalogSession(
      connect: () => connect(LibraryRef(temporary.path)),
      schedule: (_, _) => () {},
    );
    await catalog.open();
    if (catalog.state == CatalogState.ready && catalog.projects.isEmpty) {
      status = _renderFailed;
      await render(catalog);
      status = 0;
    }
  } catch (error, stack) {
    debugPrint('AssetWeave smoke test: $error\n$stack');
  } finally {
    try {
      // Do not delete files while an isolate may still hold SQLite open.
      await session?.close();
      session?.dispose();
      await library?.delete(recursive: true);
    } catch (error, stack) {
      debugPrint('AssetWeave smoke cleanup: $error\n$stack');
      status = _cleanupFailed;
    }
  }
  return status;
}

Future<int> runWindowSmoke(WidgetsBinding binding) async {
  final errorReported = Completer<void>();
  final frameworkError = FlutterError.onError;
  final dispatcher = binding.platformDispatcher;
  final engineError = dispatcher.onError;
  void reportError() {
    if (!errorReported.isCompleted) errorReported.complete();
  }

  Future<void> awaitFrameEvent(Future<void> event) async {
    await Future.any([event, errorReported.future]);
    if (errorReported.isCompleted) {
      throw StateError('The workbench reported a rendering error.');
    }
  }

  FlutterError.onError = (details) {
    reportError();
    frameworkError?.call(details);
  };
  dispatcher.onError = (error, stack) {
    reportError();
    return engineError?.call(error, stack) ?? false;
  };
  binding.deferFirstFrame();
  try {
    final status = await runDesktopSmoke(
      render: (session) async {
        final window = await WorkbenchWindow.configure(
          setMinimized: session.setMinimized,
          closeSession: session.close,
          closeOnRequest: false,
        );
        final mounted = Completer<void>();
        runApp(
          Builder(
            builder: (_) {
              binding.addPostFrameCallback((_) {
                if (!mounted.isCompleted) mounted.complete();
              });
              return AssetWeaveApp(session: session, setTitle: window.setTitle);
            },
          ),
        );
        await awaitFrameEvent(mounted.future);
        // Only a frame from the mounted workbench can reach the renderer.
        binding.allowFirstFrame();
        await awaitFrameEvent(binding.waitUntilFirstFrameRasterized);
        if (Platform.environment['ASSETWEAVE_FRAME_PROOF'] == '1') {
          final reported = Completer<void>();
          var blocked = false;
          startFrameProof(
            binding,
            '1',
            write: (line) {
              if (blocked && !reported.isCompleted) reported.complete();
              stderr.writeln(line);
            },
          );
          await binding.endOfFrame;
          // Exercise the diagnostic pipe separately from the real timings.
          sleep(const Duration(milliseconds: 300));
          blocked = true;
          await awaitFrameEvent(reported.future);
        }
        if (Platform.environment['ASSETWEAVE_MODEL_PROOF'] case final path?) {
          await awaitFrameEvent(
            session.withHost(
              (host) => runModelSmoke(binding, File(path), host, session),
            ),
          );
        }
      },
    );
    return status == 0 && errorReported.isCompleted ? _renderFailed : status;
  } finally {
    FlutterError.onError = frameworkError;
    dispatcher.onError = engineError;
  }
}
