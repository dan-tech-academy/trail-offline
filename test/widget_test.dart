import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trail_offline/data/maps.dart';
import 'package:trail_offline/main.dart';
import 'package:trail_offline/ui/map_view.dart';

void main() {
  testWidgets('offline camera cannot zoom far below the saved tiles', (
    tester,
  ) async {
    final controller = MapController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: TrailMap(
          controller: controller,
          style: MapStyle.usgs,
          store: TileStore(),
          revision: 0,
          cacheOnly: true,
          offlineMaxZoom: 16,
          offlineMinZoom: 16,
          onReady: () {},
          onTap: (_) {},
          position: null,
          trail: null,
          planning: false,
          plan: const [],
          selecting: false,
        ),
      ),
    );
    expect(controller.camera.zoom, 14);
    expect(controller.camera.clampZoom(3), 14);
    expect(tester.widget<TileLayer>(find.byType(TileLayer)).minNativeZoom, 16);
    await tester.pumpWidget(const SizedBox.shrink());
  });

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
