import 'package:assetweave_app/main.dart' as app;
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('first frame shows AssetWeave', (tester) async {
    app.main();
    await tester.pump();
    expect(find.text('AssetWeave'), findsOneWidget);
  });
}
