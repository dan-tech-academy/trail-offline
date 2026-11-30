import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

class TrailPoint {
  const TrailPoint(
    this.position, {
    this.elevation,
    this.time,
    this.name,
    this.photoPath,
  });

  final LatLng position;
  final double? elevation;
  final DateTime? time;
  final String? name;
  final String? photoPath;

  factory TrailPoint.fromJson(Map<String, dynamic> json) => TrailPoint(
    LatLng((json['lat'] as num).toDouble(), (json['lon'] as num).toDouble()),
    elevation: (json['ele'] as num?)?.toDouble(),
    time: DateTime.tryParse(json['time'] as String? ?? ''),
    name: json['name'] as String?,
    photoPath: json['photoPath'] as String?,
  );

  Map<String, Object?> toJson() => {
    'lat': position.latitude,
    'lon': position.longitude,
    'ele': elevation,
    'time': time?.toIso8601String(),
    'name': name,
    'photoPath': photoPath,
  };
}

class Trail {
  const Trail({
    required this.name,
    required this.segments,
    this.waypoints = const [],
    this.elapsed,
  });

  final String name;
  final List<List<TrailPoint>> segments;
  final List<TrailPoint> waypoints;
  final Duration? elapsed;

  Iterable<TrailPoint> get points => segments.expand((segment) => segment);

  factory Trail.fromJson(Map<String, dynamic> json) {
    List<TrailPoint> points(List<dynamic> values) => values
        .map((value) => TrailPoint.fromJson(value as Map<String, dynamic>))
        .toList();

    final elapsedMs = json['elapsed'] as int?;
    return Trail(
      name: json['name'] as String,
      segments: (json['segments'] as List<dynamic>)
          .map((segment) => points(segment as List<dynamic>))
          .toList(),
      waypoints: points(json['waypoints'] as List<dynamic>),
      elapsed: elapsedMs == null ? null : Duration(milliseconds: elapsedMs),
    );
  }

  Map<String, Object?> toJson() => {
    'name': name,
    'segments': [
      for (final segment in segments)
        [for (final point in segment) point.toJson()],
    ],
    'waypoints': [for (final point in waypoints) point.toJson()],
    'elapsed': elapsed?.inMilliseconds,
  };
}

class TrailStats {
  const TrailStats({
    required this.distance,
    required this.ascent,
    required this.descent,
    required this.duration,
  });

  final double distance;
  final double ascent;
  final double descent;
  final Duration duration;

  factory TrailStats.of(Trail trail) {
    const distanceBetween = DistanceHaversine();
    var distance = 0.0;
    var ascent = 0.0;
    var descent = 0.0;
    var duration = Duration.zero;
    for (final segment in trail.segments) {
      for (var i = 1; i < segment.length; i++) {
        final previous = segment[i - 1];
        final point = segment[i];
        distance += distanceBetween.distance(previous.position, point.position);
        final a = previous.elevation;
        final b = point.elevation;
        if (a != null && b != null) {
          ascent += math.max(0, b - a);
          descent += math.max(0, a - b);
        }
        final start = previous.time;
        final end = point.time;
        if (start != null && end != null && end.isAfter(start)) {
          duration += end.difference(start);
        }
      }
    }
    return TrailStats(
      distance: distance,
      ascent: ascent,
      descent: descent,
      duration: trail.elapsed ?? duration,
    );
  }
}
