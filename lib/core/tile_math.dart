import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

typedef TileId = ({int x, int y, int z});

class TileBounds {
  const TileBounds(this.south, this.west, this.north, this.east);

  final double south;
  final double west;
  final double north;
  final double east;

  factory TileBounds.around(Iterable<LatLng> points, {double padding = .01}) {
    final list = points.toList();
    if (list.isEmpty) throw ArgumentError('No points for region');
    final longitudes = [
      for (final point in list) normalizeLongitude(point.longitude),
    ]..sort();
    var largestGap = -1.0;
    var gapIndex = 0;
    for (var i = 0; i < longitudes.length; i++) {
      final next = i + 1 == longitudes.length
          ? longitudes.first + 360
          : longitudes[i + 1];
      final gap = next - longitudes[i];
      if (gap > largestGap) {
        largestGap = gap;
        gapIndex = i;
      }
    }
    final fullWorld = 2 * padding >= largestGap;
    return TileBounds(
      (list.map((p) => p.latitude).reduce(math.min) - padding).clamp(-90, 90),
      fullWorld
          ? -180
          : normalizeLongitude(
              longitudes[(gapIndex + 1) % longitudes.length] - padding,
            ),
      (list.map((p) => p.latitude).reduce(math.max) + padding).clamp(-90, 90),
      fullWorld ? 180 : normalizeLongitude(longitudes[gapIndex] + padding),
    );
  }

  LatLng get center => LatLng(
    (south + north) / 2,
    normalizeLongitude(
      west + (east >= west ? east - west : east - west + 360) / 2,
    ),
  );

  static double normalizeLongitude(double value) =>
      value >= -180 && value <= 180 ? value : (value + 180) % 360 - 180;

  static TileId tileAt(LatLng point, int zoom) {
    final edge = 1 << zoom;
    final latitude = point.latitude.clamp(-85.05112878, 85.05112878);
    final radians = latitude * math.pi / 180;
    return (
      x: ((normalizeLongitude(point.longitude) + 180) / 360 * edge)
          .floor()
          .clamp(0, edge - 1),
      y:
          ((1 - math.log(math.tan(radians) + 1 / math.cos(radians)) / math.pi) /
                  2 *
                  edge)
              .floor()
              .clamp(0, edge - 1),
      z: zoom,
    );
  }

  Iterable<({int left, int right, int top, int bottom, int zoom})> _ranges(
    int minZoom,
    int maxZoom,
  ) sync* {
    if (minZoom < 0 || maxZoom > 22 || minZoom > maxZoom) {
      throw ArgumentError('Invalid zoom range');
    }
    final start = normalizeLongitude(west);
    final end = normalizeLongitude(east);
    for (var zoom = minZoom; zoom <= maxZoom; zoom++) {
      final nw = tileAt(LatLng(north, start), zoom);
      final se = tileAt(LatLng(south, end), zoom);
      if (start <= end) {
        yield (left: nw.x, right: se.x, top: nw.y, bottom: se.y, zoom: zoom);
      } else {
        yield (
          left: nw.x,
          right: (1 << zoom) - 1,
          top: nw.y,
          bottom: se.y,
          zoom: zoom,
        );
        if (se.x < nw.x) {
          yield (left: 0, right: se.x, top: nw.y, bottom: se.y, zoom: zoom);
        } else if (nw.x > 0) {
          yield (left: 0, right: nw.x - 1, top: nw.y, bottom: se.y, zoom: zoom);
        }
      }
    }
  }

  Iterable<TileId> tiles(int minZoom, int maxZoom) sync* {
    for (final range in _ranges(minZoom, maxZoom)) {
      for (var y = range.top; y <= range.bottom; y++) {
        for (var x = range.left; x <= range.right; x++) {
          yield (x: x, y: y, z: range.zoom);
        }
      }
    }
  }

  int count(int minZoom, int maxZoom) => _ranges(minZoom, maxZoom).fold(
    0,
    (sum, range) =>
        sum + (range.right - range.left + 1) * (range.bottom - range.top + 1),
  );
}
