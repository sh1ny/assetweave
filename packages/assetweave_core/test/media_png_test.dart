import 'package:assetweave_core/src/media/media_png.dart' show pngCopyStart;
import 'package:test/test.dart';

void main() {
  test('allows PNG copies only from written bytes in the zlib window', () {
    const window = 32768;
    expect(() => pngCopyStart(0, 1, window), throwsFormatException);
    expect(() => pngCopyStart(7, 8, window), throwsFormatException);
    expect(
      () => pngCopyStart(window + 1, window + 1, window),
      throwsFormatException,
    );
    expect(pngCopyStart(7, 7, window), 0);
    expect(pngCopyStart(window + 1, window, window), 1);
  });
}
