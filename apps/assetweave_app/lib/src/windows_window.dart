// ADR-022 pins the window_manager legacy API for the M1 shell.
// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/legacy.dart';

import 'catalog_session.dart';

final class WorkbenchWindow with WindowListener {
  WorkbenchWindow(this._session);

  static Future<WorkbenchWindow> configure(
    CatalogSession session, {
    bool closeOnRequest = true,
  }) async {
    await windowManager.ensureInitialized();
    final window = WorkbenchWindow(session);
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

  final CatalogSession _session;
  bool _closing = false;

  void setTitle(String title) => unawaited(windowManager.setTitle(title));

  @override
  void onWindowMinimize() => _session.setMinimized(true);

  @override
  void onWindowRestore() => _session.setMinimized(false);

  // Windows can restore a minimized window directly to its maximized size.
  @override
  void onWindowMaximize() => onWindowRestore();

  @override
  void onWindowClose() {
    if (_closing) return;
    _closing = true;
    unawaited(_close());
  }

  Future<void> _close() async {
    try {
      await _session.close();
    } finally {
      windowManager.removeListener(this);
      _session.dispose();
      await windowManager.destroy();
    }
  }
}
