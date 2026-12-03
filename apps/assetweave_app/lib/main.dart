import 'package:assetweave_core/assetweave_core.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  runApp(
    const MaterialApp(
      title: assetWeaveName,
      home: Scaffold(body: Center(child: Text(assetWeaveName))),
    ),
  );
}
