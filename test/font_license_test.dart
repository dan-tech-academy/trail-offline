import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trail_offline/main.dart' as app;

void main() {
  testWidgets('startup registers the bundled Be Vietnam Pro license', (
    tester,
  ) async {
    app.main();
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
