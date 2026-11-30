import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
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

  testWidgets('canceling area selection preserves an in-progress route', (
    tester,
  ) async {
    await tester.pumpWidget(const TrailApp());
    await tester.tap(find.text('Plan'));
    await tester.pump();
    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('1 points'), findsOneWidget);

    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .removeCurrentSnackBar();
    await tester.pump();
    await tester.tap(find.text('Offline'));
    await tester.pump();
    await tester.tap(find.text('Select area'));
    await tester.pump();
    await tester.tap(find.text('Cancel'));
    await tester.pump();

    expect(find.textContaining('1 points'), findsOneWidget);
    expect(find.text('TOPOGRAPHIC'), findsOneWidget);
  });
}
