import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../core/trail.dart';
import '../data/maps.dart';
import 'design.dart';

const rainier = LatLng(46.8502, -121.7527);

double minimumMapZoom(int? offlineMinZoom) =>
    math.max(3, (offlineMinZoom ?? 3) - 2).toDouble();

class TrailMap extends StatelessWidget {
  const TrailMap({
    super.key,
    required this.controller,
    required this.style,
    required this.store,
    required this.revision,
    required this.cacheOnly,
    required this.offlineMaxZoom,
    required this.offlineMinZoom,
    required this.onReady,
    required this.onTap,
    required this.position,
    required this.trail,
    required this.planning,
    required this.plan,
    required this.selecting,
  });

  final MapController controller;
  final MapStyle style;
  final TileStore store;
  final int revision;
  final bool cacheOnly;
  final int? offlineMaxZoom;
  final int? offlineMinZoom;
  final void Function() onReady;
  final void Function(LatLng) onTap;
  final Position? position;
  final Trail? trail;
  final bool planning;
  final List<LatLng> plan;
  final bool selecting;

  @override
  Widget build(BuildContext context) {
    final fix = position;
    final color = Theme.of(context).colorScheme.primary;
    final minZoom = minimumMapZoom(cacheOnly ? offlineMinZoom : null);
    final background = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF172019)
        : const Color(0xFFE5EBDD);
    return Stack(
      children: [
        FlutterMap(
          mapController: controller,
          options: MapOptions(
            initialCenter: rainier,
            initialZoom: math.max(12, minZoom),
            minZoom: minZoom,
            maxZoom: 19,
            backgroundColor: background,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
            onMapReady: onReady,
            onTap: (_, point) => onTap(point),
          ),
          children: [
            TileLayer(
              key: ValueKey((style, cacheOnly, revision)),
              urlTemplate: cacheOnly ? null : style.template,
              minNativeZoom: cacheOnly ? offlineMinZoom! : 0,
              maxNativeZoom: cacheOnly
                  ? offlineMaxZoom!
                  : style == MapStyle.topo
                  ? 17
                  : 19,
              userAgentPackageName: TileStore.userAgent,
              tileProvider: cacheOnly
                  ? OfflineTileProvider(store, revision)
                  : NetworkTileProvider(
                      headers: {'User-Agent': TileStore.userAgent},
                    ),
            ),
            PolylineLayer(
              polylines: [
                for (final segment in trail?.segments ?? <List<TrailPoint>>[])
                  if (segment.length > 1)
                    Polyline(
                      points: [for (final point in segment) point.position],
                      strokeWidth: 5,
                      color: const Color(0xFFAB392D),
                      borderColor: Colors.white,
                      borderStrokeWidth: 2,
                    ),
                if (plan.length > 1)
                  Polyline(
                    points: plan,
                    strokeWidth: 4,
                    color: color,
                    borderColor: Colors.white,
                    borderStrokeWidth: 2,
                  ),
              ],
            ),
            MarkerLayer(
              markers: [
                for (final segment in trail?.segments ?? <List<TrailPoint>>[])
                  if (segment.length == 1)
                    Marker(
                      point: segment.single.position,
                      width: 20,
                      height: 20,
                      child: const Tooltip(
                        message: 'Track point',
                        child: Icon(
                          Icons.circle,
                          color: Color(0xFFAB392D),
                          size: 15,
                        ),
                      ),
                    ),
                for (final waypoint in trail?.waypoints ?? <TrailPoint>[])
                  Marker(
                    point: waypoint.position,
                    child: Tooltip(
                      message: waypoint.name ?? 'Waypoint',
                      child: Icon(
                        CupertinoIcons.flag_circle_fill,
                        color: color,
                        size: 28,
                      ),
                    ),
                  ),
                if (planning)
                  for (var i = 0; i < plan.length; i++)
                    Marker(
                      point: plan[i],
                      width: 25,
                      height: 25,
                      child: CircleAvatar(
                        backgroundColor: color,
                        foregroundColor: Theme.of(context)
                            .colorScheme
                            .onPrimary,
                        child: Text(
                          '${i + 1}',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ),
                if (fix != null)
                  Marker(
                    point: LatLng(fix.latitude, fix.longitude),
                    width: 40,
                    height: 40,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        color: Color(0x40007AFF),
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: const BoxDecoration(
                            color: TrailDesign.gps,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x42004385),
                                blurRadius: 7,
                              ),
                            ],
                          ),
                          child:
                              fix.heading.isFinite &&
                                  fix.heading >= 0 &&
                                  fix.speed > .5
                              ? Transform.rotate(
                                  angle: fix.heading * math.pi / 180,
                                  child: const Icon(
                                    Icons.navigation,
                                    size: 13,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.circle,
                                  size: 8,
                                  color: Colors.white,
                                ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface
                      .withValues(alpha: .90),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(8),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  child: Text(
                    (cacheOnly ? MapStyle.usgs : style).credit,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        if (selecting)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _AreaFrame(color)),
            ),
          ),
      ],
    );
  }
}

class _AreaFrame extends CustomPainter {
  _AreaFrame(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: size.width * .72,
      height: size.height * .42,
    );
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRRect(RRect.fromRectAndRadius(frame, const Radius.circular(14))),
      Paint()..color = const Color(0x44000000),
    );
    final stroke = Paint()
      ..color = color
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (final (point, dx, dy) in [
      (frame.topLeft, 1, 1),
      (frame.topRight, -1, 1),
      (frame.bottomLeft, 1, -1),
      (frame.bottomRight, -1, -1),
    ]) {
      canvas.drawLine(point, point.translate(16.0 * dx, 0), stroke);
      canvas.drawLine(point, point.translate(0, 16.0 * dy), stroke);
    }
  }

  @override
  bool shouldRepaint(_AreaFrame oldDelegate) => oldDelegate.color != color;
}
