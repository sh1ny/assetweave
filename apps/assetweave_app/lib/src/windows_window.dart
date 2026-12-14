// ADR-022 pins the window_manager legacy API for the M1 shell.
// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/legacy.dart';

final class WorkbenchWindow with WindowListener {
  WorkbenchWindow({
    required this._setMinimized,
    required this._closeSession,
    this._onFocus,
    this._interceptClose,
    this._releaseOwnership,
  });

  static Future<WorkbenchWindow> configure({
    required void Function(bool) setMinimized,
    required Future<void> Function() closeSession,
    VoidCallback? onFocus,
    bool Function()? interceptClose,
    bool closeOnRequest = true,
    Future<void> Function()? releaseOwnership,
  }) async {
    await windowManager.ensureInitialized();
    final window = WorkbenchWindow(
      setMinimized: setMinimized,
      closeSession: closeSession,
      onFocus: onFocus,
      interceptClose: interceptClose,
      releaseOwnership: releaseOwnership,
    );
    if (closeOnRequest) windowManager.addListener(window);
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(
        title: assetWeaveName,
        titleBarStyle: TitleBarStyle.normal,
        size: Size(1440, 900),
        minimumSize: Size(960, 640),
        center: true,
      ),
    );
    await windowManager.setPreventClose(true);
    await windowManager.show();
    return window;
  }

  final void Function(bool) _setMinimized;
  final Future<void> Function() _closeSession;
  final bool Function()? _interceptClose;
  final VoidCallback? _onFocus;
  final Future<void> Function()? _releaseOwnership;
  bool _closing = false;

  void setTitle(String title) => unawaited(windowManager.setTitle(title));

  Future<void> focus() => _closing
      ? Future<void>.value()
      : restoreAndFocus(
          isMinimized: windowManager.isMinimized,
          restore: windowManager.restore,
          focus: windowManager.focus,
        );

  @override
  void onWindowMinimize() => _setMinimized(true);

  @override
  void onWindowRestore() => _setMinimized(false);

  // Windows can restore a minimized window directly to its maximized size.
  @override
  void onWindowMaximize() => onWindowRestore();

  @override
  void onWindowFocus() => _onFocus?.call();

  @override
  void onWindowClose() {
    if (_closing || _interceptClose?.call() == true) return;
    close();
  }

  void close() {
    if (_closing) return;
    _closing = true;
    unawaited(_close());
  }

  Future<void> _close() async {
    try {
      await _closeSession();
    } finally {
      windowManager.removeListener(this);
      try {
        // The retiring owner must no longer be visible when its lock is
        // released and another app can start.
        await windowManager.hide();
        await _releaseOwnership?.call();
      } finally {
        await windowManager.destroy();
      }
    }
  }
}

Future<void> restoreAndFocus({
  required Future<bool> Function() isMinimized,
  required Future<void> Function() restore,
  required Future<void> Function() focus,
}) async {
  if (await isMinimized()) await restore();
  await focus();
}
