import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:trail_offline/core/tile_math.dart';
import 'package:trail_offline/core/trail.dart';
import 'package:trail_offline/data/maps.dart';
import 'package:trail_offline/data/recording_draft.dart';
import 'package:trail_offline/data/trails.dart';
import 'package:trail_offline/main.dart';
import 'package:trail_offline/ui/home.dart';
import 'package:trail_offline/ui/design.dart';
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

class _MemoryDraftStore extends RecordingDraftStore {
  RecordingDraft? draft;
  int writes = 0;

  @override
  Future<RecordingDraft?> load() async => draft;

  @override
  Future<void> save(RecordingDraft value) async {
    writes++;
    draft = value;
  }

  @override
  Future<void> clear() async => draft = null;
}

class _TestGeolocator extends GeolocatorPlatform {
  final _streams = <StreamController<Position>>[];

  StreamController<Position> get updates => _streams.last;

  Future<void> close() async {
    for (final stream in _streams) {
      await stream.close();
    }
  }

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.always;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    _streams.add(StreamController<Position>(sync: true, onCancel: () async {}));
    return updates.stream;
  }
}

class _TestLibrary extends TrailLibrary {
  _TestLibrary(this.trails);

  final List<Trail> trails;

  @override
  Future<List<Trail>> load() async => trails;
}

void _clearSnackBars(WidgetTester tester) {
  tester
      .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
      .clearSnackBars();
}

void main() {
  test('light and dark themes use one font with no field or sheet lines', () {
    for (final brightness in Brightness.values) {
      final theme = TrailDesign.theme(brightness);
      expect(theme.textTheme.bodyMedium?.fontFamily, 'Be Vietnam Pro');
      expect(theme.textTheme.titleLarge?.fontFamily, 'Be Vietnam Pro');
      final ios = theme.cupertinoOverrideTheme?.textTheme;
      expect(ios?.textStyle.fontFamily, 'Be Vietnam Pro');
      expect(ios?.actionTextStyle.fontFamily, 'Be Vietnam Pro');
      expect(theme.inputDecorationTheme.border, InputBorder.none);
      expect(theme.bottomSheetTheme.showDragHandle, isFalse);
      expect(theme.navigationBarTheme.elevation, 0);
    }
  });
  const recoveredTrail = Trail(
    name: 'Weekend hike',
    segments: [
      [TrailPoint(LatLng(46.85, -121.75))],
    ],
  );

  testWidgets('GPS centering stays tappable while recording in landscape', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(720, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final geolocator = _TestGeolocator();
    addTearDown(geolocator.close);
    await tester.pumpWidget(
      MaterialApp(
        home: TrailHome(
          tileStore: _TestTileStore(),
          recordingDraftStore: _MemoryDraftStore(),
          gps: GpsRecorder(geolocator: geolocator),
        ),
      ),
    );
    await tester.pumpAndSettle();
    _clearSnackBars(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();
    const fix = LatLng(46.86, -121.76);
    geolocator.updates.add(
      Position(
        longitude: fix.longitude,
        latitude: fix.latitude,
        timestamp: DateTime.utc(2026, 5, 8),
        accuracy: 1,
        altitude: 1050,
        altitudeAccuracy: 1,
        heading: 0,
        headingAccuracy: 1,
        speed: 0,
        speedAccuracy: 1,
      ),
    );
    await tester.pump();
    expect(find.text('Coordinates'), findsOneWidget);
    final center = find.byTooltip('Center on GPS').hitTestable();
    expect(center, findsOneWidget);
    await tester.tap(center);
    await tester.pump();
    final map = tester.widget<TrailMap>(find.byType(TrailMap));
    expect(map.controller.camera.center, fix);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('unchanged paused recordings are not repeatedly checkpointed', (
    tester,
  ) async {
    final drafts = _MemoryDraftStore()
      ..draft = const RecordingDraft(recoveredTrail, RecordingState.paused);
    final geolocator = _TestGeolocator();
    addTearDown(geolocator.close);
    await tester.pumpWidget(
      MaterialApp(
        home: TrailHome(
          tileStore: _TestTileStore(),
          recordingDraftStore: drafts,
          gps: GpsRecorder(geolocator: geolocator),
        ),
      ),
    );
    await tester.pumpAndSettle();
    _clearSnackBars(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resume recording'));
    await tester.pumpAndSettle();
    expect(drafts.draft?.state, RecordingState.recording);

    const nextFix = LatLng(46.851, -121.748);
    geolocator.updates.add(
      Position(
        longitude: nextFix.longitude,
        latitude: nextFix.latitude,
        timestamp: DateTime.utc(2026, 5, 8),
        accuracy: 1,
        altitude: 1050,
        altitudeAccuracy: 1,
        heading: 0,
        headingAccuracy: 1,
        speed: 0,
        speedAccuracy: 1,
      ),
    );
    await tester.pump();
    final displayed = tester.widget<TrailMap>(find.byType(TrailMap)).trail!;
    expect(displayed.segments.last.single.position, nextFix);
    await tester.pump(const Duration(seconds: 2));
    expect(drafts.draft?.trail.segments.map((s) => s.single.position), [
      recoveredTrail.points.single.position,
      nextFix,
    ]);

    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect(drafts.draft?.state, RecordingState.paused);
    final writes = drafts.writes;

    await tester.pump(const Duration(seconds: 6));
    expect(drafts.writes, writes);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('area selection overrides recovery actions until canceled', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: TrailHome(
          tileStore: _TestTileStore(),
          recordingDraftStore: _MemoryDraftStore()
            ..draft = const RecordingDraft(
              recoveredTrail,
              RecordingState.paused,
            ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    _clearSnackBars(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Offline'));
    await tester.pump();
    await tester.tap(find.text('Select area'));
    await tester.pump();
    expect(find.text('Choose zoom'), findsOneWidget);
    expect(find.text('Resume recording'), findsNothing);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(find.text('Resume recording'), findsOneWidget);
  });

  testWidgets('show on map selects a saved trail before the recovery preview', (
    tester,
  ) async {
    const saved = Trail(
      name: 'Saved walk',
      segments: [
        [TrailPoint(LatLng(46.86, -121.74))],
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: TrailHome(
          tileStore: _TestTileStore(),
          recordingDraftStore: _MemoryDraftStore()
            ..draft = const RecordingDraft(
              recoveredTrail,
              RecordingState.paused,
            ),
          library: _TestLibrary([saved]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    _clearSnackBars(tester);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TrailMap>(find.byType(TrailMap)).trail,
      recoveredTrail,
    );

    await tester.tap(find.text('Trails'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saved walk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show on map'));
    await tester.pumpAndSettle();

    expect(tester.widget<TrailMap>(find.byType(TrailMap)).trail, saved);
    expect(find.text('Recovered recording'), findsOneWidget);
  });

  testWidgets(
    'a recovered recording can still be retried or exported after save fails',
    (tester) async {
      final drafts = _MemoryDraftStore()
        ..draft = const RecordingDraft(recoveredTrail, RecordingState.paused);
      await tester.pumpWidget(
        MaterialApp(
          home: TrailHome(
            tileStore: _TestTileStore(),
            recordingDraftStore: drafts,
          ),
        ),
      );
      await tester.pumpAndSettle();
      _clearSnackBars(tester);
      await tester.pumpAndSettle();
      expect(find.text('Resume recording'), findsOneWidget);
      expect(find.text('Previously paused'), findsOneWidget);
      await tester.tap(find.text('Save recovered track'));
      await tester.pumpAndSettle();
      expect(find.text('Not saved'), findsOneWidget);
      expect(find.text('Export GPX'), findsOneWidget);
      expect(find.text('Record'), findsNothing);
      expect(drafts.draft?.state, RecordingState.idle);
      expect(
        drafts.draft?.trail.points.single.position,
        const LatLng(46.85, -121.75),
      );

      _clearSnackBars(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry save'));
      await tester.pumpAndSettle();
      expect(find.text('Not saved'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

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
    expect(find.text('Terrain map'), findsOneWidget);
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
    expect(find.widgetWithText(Metrics, 'Points'), findsOneWidget);
    expect(find.widgetWithText(Metrics, '1'), findsOneWidget);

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

    expect(find.widgetWithText(Metrics, 'Points'), findsOneWidget);
    expect(find.widgetWithText(Metrics, '1'), findsOneWidget);
    expect(find.text('TOPOGRAPHIC'), findsOneWidget);
  });

  testWidgets('opening a newly downloaded area preserves the route draft', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: TrailHome(
          tileStore: _TestTileStore(),
          recordingDraftStore: _MemoryDraftStore(),
        ),
      ),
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
    expect(find.widgetWithText(Metrics, 'Points'), findsOneWidget);
    expect(find.widgetWithText(Metrics, '1'), findsOneWidget);

    await tester.tap(find.text('Offline'));
    await tester.pump();
    await tester.tap(find.text('Select area'));
    await tester.pump();
    await tester.tap(find.text('Choose zoom'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download map'));
    await tester.pumpAndSettle();

    expect(find.text('OFFLINE MAP'), findsOneWidget);
    expect(find.widgetWithText(Metrics, 'Points'), findsOneWidget);
    expect(find.widgetWithText(Metrics, '1'), findsOneWidget);
  });
}
