import 'package:flutter_test/flutter_test.dart';

import 'package:trail_offline/main.dart';

void main() {
  testWidgets('offline tab opens the map area selector', (tester) async {
    await tester.pumpWidget(const TrailApp());
    expect(find.text('Explore the terrain'), findsOneWidget);
    await tester.tap(find.text('Offline'));
    await tester.pump();
    expect(find.text('Offline maps'), findsOneWidget);
    await tester.tap(find.text('Select area'));
    await tester.pump();
    expect(find.text('Frame your offline area'), findsOneWidget);
  });
}
