import 'package:assetweave_app/src/capture_io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('assetweave/capture');
  final messages = <MethodCall>[];
  List<(String, CaptureFiles)> drops = [];
  List<CaptureHover?> hovers = [];
  late WindowsCaptureIo io;
  Object? picked;

  setUp(() {
    messages.clear();
    drops = [];
    hovers = [];
    picked = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      messages.add(call);
      return call.method == 'pick' ? picked : null;
    });
    io = WindowsCaptureIo();
    io.listen(
      (hover) => hovers.add(hover),
      (zone, files) => drops.add((zone, files)),
    );
  });
  tearDown(() {
    io.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'picker keeps the Windows order and reports cancellation separately',
    () async {
      expect(await io.pick(CaptureFilter.png), isNull);
      expect(messages.single.method, 'pick');
      expect(messages.single.arguments, 'png');
      picked = _files;
      final selection = (await io.pick(CaptureFilter.detect))!;
      expect(selection.files.map((file) => file.name), [
        'last.png',
        'first.png',
      ]);
      expect(selection.files.map((file) => file.byteCount), [12, 8]);
      expect(selection.skipped, ['folder', 'shortcut.lnk']);
    },
  );

  test('accepts files only for a current eligible drop region', () async {
    const regions = [
      CaptureDropRegion('content', Rect.fromLTWH(200, 80, 600, 400)),
      CaptureDropRegion(
        'project',
        Rect.fromLTWH(0, 60, 200, 40),
        refusal: CaptureDropRefusal.noDestination,
      ),
    ];
    await io.setRegions(regions);
    await _event(messenger, channel, 'hover', 'project');
    expect(hovers.last?.refusal, CaptureDropRefusal.noDestination);
    await _event(messenger, channel, 'drop', {'zone': 'project', ..._files});
    await _event(messenger, channel, 'drop', {'zone': 'old', ..._files});
    expect(drops, isEmpty);
    await _event(messenger, channel, 'hover', 'content');
    expect(hovers.last?.region, 'content');
    await _event(messenger, channel, 'drop', {'zone': 'content', ..._files});
    expect(drops.single.$1, 'content');
    expect(drops.single.$2.files.first.name, 'last.png');
    expect(hovers.last, isNull);

    await io.setRegions(regions, blocked: true);
    expect((messages.last.arguments as Map<Object?, Object?>)['blocked'], true);
    await _event(messenger, channel, 'hover', 'content');
    expect(hovers.last?.refusal, CaptureDropRefusal.busy);
    await _event(messenger, channel, 'drop', {'zone': 'content', ..._files});
    expect(drops, hasLength(1));
  });
}

const _files = {
  'files': [
    {'path': r'C:\local\last.png', 'name': 'last.png', 'size': 12},
    {'path': r'C:\local\first.png', 'name': 'first.png', 'size': 8},
  ],
  'skipped': ['folder', 'shortcut.lnk'],
};

Future<void> _event(
  TestDefaultBinaryMessenger messenger,
  MethodChannel channel,
  String method,
  Object? args,
) async {
  final data = const StandardMethodCodec().encodeMethodCall(
    MethodCall(method, args),
  );
  await messenger.handlePlatformMessage(channel.name, data, null);
}
