import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:trail_offline/core/gpx.dart';
import 'package:trail_offline/core/tile_math.dart';
import 'package:trail_offline/core/trail.dart';

void main() {
  test('GPX imports UTF-16 little- and big-endian files with a BOM', () {
    const xml = '<gpx><wpt lat="4" lon="5"><name>Đèo 🏔</name></wpt></gpx>';
    for (final littleEndian in [true, false]) {
      final bytes = [
        if (littleEndian) ...[0xFF, 0xFE] else ...[0xFE, 0xFF],
        for (final code in xml.codeUnits)
          if (littleEndian) ...[
            code & 0xFF,
            code >> 8,
          ] else ...[
            code >> 8,
            code & 0xFF,
          ],
      ];
      expect(Gpx.parseBytes(bytes).waypoints.single.name, 'Đèo 🏔');
    }
    expect(() => Gpx.parseBytes([0xFF, 0xFE, 0x61]), throwsFormatException);
  });

  test(
    'GPX parses namespaced tracks, routes and waypoints then round-trips',
    () {
      final trail = Gpx.parse('''
      <g:gpx xmlns:g="http://www.topografix.com/GPX/1/1">
        <g:metadata><g:name>Ridge &amp; Lake</g:name></g:metadata>
        <g:wpt lat="46.8" lon="-121.7"><g:name>Camp &lt;2&gt;</g:name></g:wpt>
        <g:trk><g:trkseg>
          <g:trkpt lat="46.81" lon="-121.71"><g:ele>100</g:ele>
            <g:time>2025-01-02T03:04:05Z</g:time></g:trkpt>
        </g:trkseg><g:trkseg>
          <g:trkpt lat="46.82" lon="-121.72"/>
        </g:trkseg></g:trk>
        <g:rte><g:rtept lat="46.83" lon="-121.73"/></g:rte>
      </g:gpx>
    ''');
      expect(trail.name, 'Ridge & Lake');
      expect(trail.segments.map((s) => s.length), [1, 1, 1]);
      expect(trail.points.first.elevation, 100);
      expect(trail.waypoints.single.name, 'Camp <2>');
      expect(Gpx.parse(Gpx.write(trail)).toJson(), trail.toJson());
    },
  );

  test('GPX rejects non-GPX, empty files and nonfinite coordinates', () {
    for (final value in [
      '<xml/>',
      '<gpx/>',
      '<gpx><wpt lat="NaN" lon="2"/></gpx>',
    ]) {
      expect(() => Gpx.parse(value), throwsFormatException);
    }
  });

  test('stats omit pause gaps and do not interpolate missing elevation', () {
    final start = DateTime.utc(2025);
    TrailPoint point(double lon, double? ele, int seconds) => TrailPoint(
      LatLng(0, lon),
      elevation: ele,
      time: start.add(Duration(seconds: seconds)),
    );
    final segments = [
      [point(0, 100, 0), point(.01, 120, 10), point(.02, 105, 20)],
      [point(1, 90, 45), point(1.01, null, 55)],
    ];
    final stats = TrailStats.of(Trail(name: 'Ridge', segments: segments));
    expect(stats.distance, closeTo(3336, 10));
    expect(stats.ascent, 20);
    expect(stats.descent, 15);
    expect(stats.duration, const Duration(seconds: 30));
  });

  test(
    'XYZ clamps Mercator edge and wraps antimeridian without duplicates',
    () {
      expect(TileBounds.tileAt(const LatLng(0, 0), 1), (x: 1, y: 1, z: 1));
      expect(TileBounds.tileAt(const LatLng(90, 180), 2), (x: 3, y: 0, z: 2));
      final wrapped = TileBounds.around([
        const LatLng(1, 179),
        const LatLng(2, -179),
      ], padding: 0);
      expect(wrapped.center.longitude.abs(), 180);
      expect(wrapped.tiles(0, 2).length, 5);
      expect(wrapped.tiles(0, 2).toSet(), hasLength(wrapped.count(0, 2)));
      expect(wrapped.tiles(2, 2), [(x: 3, y: 1, z: 2), (x: 0, y: 1, z: 2)]);
      expect(const TileBounds(-90, -180, 90, 180).center.longitude, 0);
    },
  );
}
