import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trail_offline/main.dart' as app;

void main() {
  testWidgets('startup requests portrait orientation', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final requests = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations') {
        requests.add(call.arguments);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await app.main();
    expect(requests, [
      ['DeviceOrientation.portraitUp'],
    ]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('startup registers the bundled Be Vietnam Pro license', (
    tester,
  ) async {
    await app.main();
    final license = await tester.runAsync(
      () => LicenseRegistry.licenses.firstWhere(
        (entry) => entry.packages.contains('Be Vietnam Pro'),
      ),
    );
    expect(
      license?.paragraphs.map((paragraph) => paragraph.text).join('\n'),
      contains('SIL OPEN FONT LICENSE Version 1.1'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
