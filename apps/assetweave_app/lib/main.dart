import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'src/catalog_session.dart';
import 'src/core_host.dart';
import 'src/desktop_smoke.dart';
import 'src/windows_window.dart';
import 'src/workbench.dart';

Future<void> main(List<String> arguments) async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  if (arguments.length == 1 && arguments.single == '--smoke') {
    exit(await runWindowSmoke(binding));
  }
  final session = CatalogSession(connect: IsolateCoreHost.open);
  final window = await WorkbenchWindow.configure(session);
  runApp(AssetWeaveApp(session: session, setTitle: window.setTitle));
  unawaited(session.open());
}
