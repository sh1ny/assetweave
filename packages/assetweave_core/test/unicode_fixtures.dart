import 'dart:io';
import 'dart:isolate';

Future<String> unicodeFixture(String name) async {
  final libraryUri = await Isolate.resolvePackageUri(
    Uri.parse('package:assetweave_core/assetweave_core.dart'),
  );
  return File.fromUri(libraryUri!.resolve('../test/vectors/$name'))
      .readAsString();
}
