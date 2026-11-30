import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:trail_offline/core/tile_math.dart';
import 'package:trail_offline/data/maps.dart';
import 'package:trail_offline/main.dart';
import 'package:trail_offline/ui/home.dart';
import 'package:trail_offline/ui/map_view.dart';

class _TestTileStore extends TileStore {
  final _regions = <OfflineRegion>[];

  @override
  Future<List<OfflineRegion>> regions() async => List.of(_regions);

  @override
  Future<Uint8List?> read(TileId tile) async => null;

  @override
  Future<void> download({
    required String name,
    required TileBounds bounds,
    required int minZoom,
    required int maxZoom,
    required bool pro,
    required void Function(int done, int total) onProgress,
  }) async {
    _regions.add(
      OfflineRegion(
        id: 1,
        name: name,
        bounds: bounds,
        minZoom: minZoom,
        maxZoom: maxZoom,
        tiles: 1,
        bytes: 100,
      ),
    );
    onProgress(1, 1);
  }
}

class _TestGeolocator extends GeolocatorPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.always;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      Stream.value(
        Position(
          longitude: -121.75,
          latitude: 46.85,
          timestamp: DateTime.utc(2026),
          accuracy: 1,
          altitude: 1000,
          altitudeAccuracy: 1,
          heading: 0,
          headingAccuracy: 1,
          speed: 0,
          speedAccuracy: 1,
        ),
      );
}

void main() {
  testWidgets('an unsaved GPS recording can be retried or exported', (
    tester,
  ) async {
    final geolocator = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = _TestGeolocator();
    addTearDown(() => GeolocatorPlatform.instance = geolocator);
    await tester.pumpWidget(const TrailApp());
    await tester.pumpAndSettle();
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .clearSnackBars();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(find.text('This recording has not been saved yet.'), findsOneWidget);
    expect(find.text('Export GPX'), findsOneWidget);
    expect(find.text('Record'), findsNothing);

    await tester.tap(find.text('Retry save'));
    await tester.pumpAndSettle();
    expect(find.text('This recording has not been saved yet.'), findsOneWidget);
  });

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
          store: _TestTileStore(),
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

  testWidgets('opening a newly downloaded area preserves the route draft', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: TrailHome(tileStore: _TestTileStore())),
    );
    await tester.pumpAndSettle();
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .clearSnackBars();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plan'));
    await tester.pump();
    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('1 points'), findsOneWidget);

    await tester.tap(find.text('Offline'));
    await tester.pump();
    await tester.tap(find.text('Select area'));
    await tester.pump();
    await tester.tap(find.text('Choose zoom'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download map'));
    await tester.pumpAndSettle();

    expect(find.text('OFFLINE MAP'), findsOneWidget);
    expect(find.textContaining('1 points'), findsOneWidget);
  });
}
