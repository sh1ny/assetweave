import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';

Future<void> main(List<String> arguments) async {
  if (arguments.length != 1) {
    throw ArgumentError('Pass the absolute path for a new scratch catalog.');
  }
  final path = arguments.single;
  if (await FileSystemEntity.type(path, followLinks: false) !=
      FileSystemEntityType.notFound) {
    throw StateError('The scratch catalog path already exists.');
  }
  final catalog = await AssetWeave.open(
    LibraryRef(path),
    channel: Channel.app,
    clock: () => DateTime.utc(2026, 12, 4),
  );
  try {
    catalog.createProject(CreateProjectInput(name: 'Keep this project'));
  } finally {
    catalog.close();
  }
}
