import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'src/catalog_session.dart';
import 'src/core_host.dart';
import 'src/windows_window.dart';
import 'src/workbench.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final session = CatalogSession(connect: IsolateCoreHost.open);
  final window = await WorkbenchWindow.configure(session);
  runApp(AssetWeaveApp(session: session, setTitle: window.setTitle));
  unawaited(session.open());
}
